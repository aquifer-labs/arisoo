import Foundation

import ArisooCore

/// Counts written files and identifies their destination.
public struct ImportReport: Sendable, Codable, Equatable {
  public let modelsImported: Int
  public let auditsImported: Int
  public let outputDirectory: String
}

/// Translates SQLMesh model and audit files to native Arisoo SQL.
public enum SQLMeshImporter {
  /// Translates a single model. Pass the project root to resolve paths beginning with
  /// the SQLMesh root token.
  public static func importModel(
    _ text: String,
    sourcePath: String = "",
    sqlmeshRoot: String? = nil
  ) throws -> ModelSpec {
    try translateModel(text, sourcePath: sourcePath, sqlmeshRoot: sqlmeshRoot).model
  }

  /// Translates one audit and expands its SQLMesh macro syntax to native placeholders.
  public static func importAudit(_ text: String, sourcePath: String = "") throws -> AuditSpec {
    let header = try Header("AUDIT", text: text)
    return try AuditSpec(
      name: header.required("name"),
      modelName: header.scalar("model"),
      sourcePath: sourcePath,
      sqlBody: rewriteMacros(header.body(consuming: ["name", "model", "description"])),
      doc: header.scalar("description")
    )
  }

  /// Recursively imports models and audits, preserving their relative SQL paths.
  /// Seed references continue to point to the source project's CSV files.
  public static func importDirectory(
    from sqlmeshDir: String,
    to outputDir: String
  ) throws -> ImportReport {
    let root = URL(fileURLWithPath: sqlmeshDir, isDirectory: true).standardizedFileURL
    let output = URL(fileURLWithPath: outputDir, isDirectory: true).standardizedFileURL
    let models = root.appendingPathComponent("models", isDirectory: true)
    let audits = root.appendingPathComponent("audits", isDirectory: true)
    let outputPath = output.resolvingSymlinksInPath().path
    let inputPath = root.resolvingSymlinksInPath().path
    guard outputPath != inputPath,
      !outputPath.hasPrefix(models.resolvingSymlinksInPath().path + "/"),
      !outputPath.hasPrefix(audits.resolvingSymlinksInPath().path + "/"),
      outputPath != models.resolvingSymlinksInPath().path,
      outputPath != audits.resolvingSymlinksInPath().path
    else { throw ArisooError.invalidConfig("Import output overlaps the SQLMesh source files.") }

    var files: [(path: String, text: String)] = []
    var modelCount = 0
    var names: Set<String> = []
    var auditNames: Set<String> = []
    func appendAudit(_ audit: AuditSpec, path: String) throws {
      guard auditNames.insert(audit.name.lowercased()).inserted else {
        throw ArisooError.invalidConfig("Duplicate SQLMesh audit '\(audit.name)'.")
      }
      files.append((path, SQLModelParser.formatAuditFile(audit)))
    }

    for file in try sqlFiles(in: models) {
      let text = try String(contentsOf: file, encoding: .utf8)
      let (model, inlineAudits) = try translateModel(
        text, sourcePath: file.path, sqlmeshRoot: root.path)
      guard names.insert(model.name.lowercased()).inserted else {
        throw ArisooError.invalidConfig("Duplicate SQLMesh model '\(model.name)'.")
      }
      modelCount += 1
      files.append(("models/" + relativePath(file, under: models),
                    SQLModelParser.formatModelFile(model)))
      for audit in inlineAudits {
        try appendAudit(audit, path: "audits/_generated/\(audit.name).sql")
      }
    }
    if FileManager.default.fileExists(atPath: audits.path) {
      for file in try sqlFiles(in: audits) {
        let text = try String(contentsOf: file, encoding: .utf8)
        let audit = try importAudit(text, sourcePath: file.path)
        try appendAudit(audit, path: "audits/" + relativePath(file, under: audits))
      }
    }

    let filePaths = files.map(\.path)
    guard Set(filePaths).count == filePaths.count else {
      throw ArisooError.invalidConfig("Imported SQL files would have conflicting paths.")
    }
    let destinations = try files.map { file in
      let destination = output.appendingPathComponent(file.path)
      guard destination.resolvingSymlinksInPath().path.hasPrefix(outputPath + "/") else {
        throw ArisooError.invalidConfig("Import path escapes its output directory: \(file.path).")
      }
      return (destination, file.text)
    }
    for (destination, text) in destinations {
      try FileManager.default.createDirectory(
        at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
      try text.write(to: destination, atomically: true, encoding: .utf8)
    }
    for folder in ["models", "audits"] {
      try FileManager.default.createDirectory(
        at: output.appendingPathComponent(folder), withIntermediateDirectories: true)
    }
    return ImportReport(
      modelsImported: modelCount, auditsImported: auditNames.count, outputDirectory: output.path)
  }

  private static func translateModel(
    _ text: String,
    sourcePath: String,
    sqlmeshRoot: String?
  ) throws -> (model: ModelSpec, audits: [AuditSpec]) {
    let header = try Header("MODEL", text: text)
    let name = try header.required("name")
    _ = try SQLSyntax.qualifiedName(name)
    let kindTokens = header.fields["kind"] ?? []
    let kind: ModelKind
    switch kindTokens.first?.value.uppercased() {
    case "VIEW": kind = .view
    case "FULL": kind = .table
    case "SEED": kind = .seed
    case "INCREMENTAL_BY_TIME_RANGE": kind = .incremental
    default: throw ArisooError.invalidConfig("Unsupported SQLMesh kind for '\(name)'.")
    }

    let options = try Header.properties(in: try unwrapped(kindTokens.dropFirst()))
    let seedPath: String?
    if kind == .seed {
      guard let path = options["path"]?.only?.value, !path.isEmpty else {
        throw ArisooError.invalidConfig("Missing SQLMesh seed path for '\(name)'.")
      }
      seedPath = try resolveSeedPath(path, sourcePath: sourcePath, root: sqlmeshRoot)
    } else {
      seedPath = nil
    }
    let columns = kind == .seed
      ? try parseColumns(header.fields["columns"] ?? options["columns"] ?? [], in: text) : []
    let timeColumn = options["time_column"].flatMap { tokens in
      tokens.first?.isSymbol("(") == true ? tokens.dropFirst().first?.value : tokens.only?.value
    }
    let lookback: Int?
    if let tokens = options["lookback"] {
      guard let token = tokens.only, let days = Int(token.value), days >= 0 else {
        throw ArisooError.invalidConfig("Invalid SQLMesh lookback for '\(name)'.")
      }
      lookback = days
    } else {
      lookback = nil
    }

    var auditNames: [String] = []
    var inlineAudits: [AuditSpec] = []
    for item in SQLSyntax.commaSeparated(try unwrapped(header.fields["audits"] ?? [])) {
      guard let auditName = item.first?.value else {
        throw ArisooError.invalidConfig("Empty SQLMesh audit for '\(name)'.")
      }
      if item.count > 1 {
        let suffix = inlineAudits.count + 1
        let audit = try builtInAudit(auditName, arguments: item.dropFirst(), model: name,
                                     index: suffix)
        inlineAudits.append(audit)
        auditNames.append(audit.name)
      } else {
        auditNames.append(auditName)
      }
    }

    let grain = try SQLSyntax.commaSeparated(
      unwrapped(header.fields["grain"] ?? header.fields["grains"] ?? [])
    ).map { try Header.scalar($0) }
    var consumed: Set<String> = ["name", "kind", "cron", "description", "grain", "grains", "audits"]
    if kind == .seed { consumed.insert("columns") }
    let body = rewriteMacros(header.body(consuming: consumed))
    let model = try ModelSpec(
      name: name,
      kind: kind,
      sourcePath: sourcePath,
      sqlBody: body,
      doc: header.scalar("description"),
      cron: header.scalar("cron"),
      timeColumn: timeColumn,
      lookbackDays: lookback,
      seedPath: seedPath,
      seedColumns: columns,
      grain: grain,
      audits: auditNames
    )
    return (model, inlineAudits)
  }

  private static func builtInAudit(
    _ name: String,
    arguments: ArraySlice<SQLToken>,
    model: String,
    index: Int
  ) throws -> AuditSpec {
    var values: [String: ArraySlice<SQLToken>] = [:]
    for argument in SQLSyntax.commaSeparated(try unwrapped(arguments)) {
      guard argument.count >= 4, let keyword = argument.first,
        argument[argument.startIndex + 1].isSymbol(":"),
        argument[argument.startIndex + 2].isSymbol("=")
      else { throw ArisooError.invalidConfig("Invalid SQLMesh audit argument for '\(name)'.") }
      values[keyword.value.lowercased()] = argument.dropFirst(3)
    }

    let relation = "{{this_model}}"
    let sql: String
    switch name.lowercased() {
    case "not_null", "unique_values", "unique_combination_of_columns":
      let fields = try SQLSyntax.commaSeparated(unwrapped(values["columns"] ?? [])).map {
        try SQLSyntax.identifier(Header.scalar($0))
      }
      guard !fields.isEmpty else {
        throw ArisooError.invalidConfig("Missing columns for SQLMesh audit '\(name)'.")
      }
      if name.lowercased() == "not_null" {
        let conditions = fields.map { "\($0) IS NULL" }.joined(separator: " OR ")
        sql = "SELECT * FROM \(relation) WHERE \(conditions)"
      } else if name.lowercased() == "unique_values" {
        sql = fields.map {
          "SELECT \($0) FROM \(relation) WHERE \($0) IS NOT NULL GROUP BY \($0) HAVING COUNT(*) > 1"
        }.enumerated().map { index, query in
          // Different input columns can have unrelated SQL types.
          "SELECT \(index + 1) AS column_index, CAST(v AS VARCHAR) AS value "
            + "FROM (\(query)) AS duplicates(v)"
        }.joined(separator: "\nUNION ALL\n")
      } else {
        let columns = fields.joined(separator: ", ")
        sql = "SELECT \(columns) FROM \(relation) GROUP BY \(columns) HAVING COUNT(*) > 1"
      }
    case "accepted_values":
      let column = try SQLSyntax.identifier(Header.scalar(values["column"] ?? []))
      let accepted = try SQLSyntax.commaSeparated(unwrapped(values["is_in"] ?? [])).map {
        part -> String in
        let value = try Header.scalar(part)
        if part.first?.kind == .string { return SQLSyntax.literal(value) }
        guard Double(value)?.isFinite == true || ["true", "false"].contains(value.lowercased())
        else { throw ArisooError.invalidConfig("Invalid accepted value for SQLMesh audit.") }
        return value
      }
      guard !accepted.isEmpty else {
        throw ArisooError.invalidConfig("Empty accepted_values audit for '\(model)'.")
      }
      sql = "SELECT * FROM \(relation) WHERE \(column) NOT IN (\(accepted.joined(separator: ", ")))"
    default:
      throw ArisooError.invalidConfig("Unsupported parameterized SQLMesh audit '\(name)'.")
    }
    return AuditSpec(name: "\(model).\(name)_\(index)", modelName: model, sqlBody: sql)
  }

  private static func resolveSeedPath(_ path: String, sourcePath: String, root: String?) throws
    -> String
  {
    if path.hasPrefix("/") { return URL(fileURLWithPath: path).standardizedFileURL.path }
    if path.hasPrefix("$root/") {
      let source = URL(fileURLWithPath: sourcePath).deletingLastPathComponent()
      let components = source.pathComponents
      let modelIndex = sourcePath.isEmpty ? nil : components.lastIndex(of: "models")
      let inferredRoot = modelIndex.map { "/" + components.dropFirst().prefix($0 - 1)
        .joined(separator: "/") }
      guard let root = root ?? inferredRoot else {
        throw ArisooError.invalidConfig("A SQLMesh project root is required for '\(path)'.")
      }
      return URL(fileURLWithPath: root, isDirectory: true)
        .appendingPathComponent(String(path.dropFirst(6))).standardizedFileURL.path
    }
    guard !sourcePath.isEmpty else { return path }
    return URL(fileURLWithPath: sourcePath).deletingLastPathComponent()
      .appendingPathComponent(path).standardizedFileURL.path
  }

  private static func relativePath(_ file: URL, under directory: URL) -> String {
    file.pathComponents.dropFirst(directory.pathComponents.count).joined(separator: "/")
  }

  private static func rewriteMacros(_ text: String) -> String {
    SQLSyntax.replacing([
      "@start_ds": "{{start_ds}}", "@end_ds": "{{end_ds}}", "@this_model": "{{this_model}}",
    ], in: text)
  }

  private static func parseColumns(_ tokens: ArraySlice<SQLToken>, in text: String) throws
    -> [ColumnMeta]
  {
    try SQLSyntax.commaSeparated(unwrapped(tokens)).map { part in
      guard part.count >= 2, let first = part.first, first.isIdentifier, let last = part.last else {
        throw ArisooError.invalidConfig("Malformed SQLMesh seed column.")
      }
      let type = text[part[part.startIndex + 1].range.lowerBound..<last.range.upperBound]
      return ColumnMeta(name: first.value, type: String(type))
    }
  }

  private static func unwrapped(_ tokens: ArraySlice<SQLToken>) throws -> ArraySlice<SQLToken> {
    guard !tokens.isEmpty else { return tokens }
    if tokens.first?.isSymbol("(") == true, tokens.last?.isSymbol(")") == true {
      return tokens.dropFirst().dropLast()
    }
    if tokens.count == 1 {
      return tokens
    }
    throw ArisooError.invalidConfig("Expected a parenthesized SQLMesh property.")
  }

  private struct Header {
    let text: String
    let fields: [String: ArraySlice<SQLToken>]
    let comments: [SQLToken]
    let start: String.Index
    let end: String.Index

    init(_ kind: String, text: String) throws {
      let all = SQLSyntax.tokens(text, includingComments: true)
      let tokens = all.filter { $0.kind != .comment }
      guard tokens.first?.isWord(kind) == true,
        let closing = SQLSyntax.closingParenthesis(in: tokens, at: 1)
      else { throw ArisooError.invalidConfig("Missing or malformed SQLMesh \(kind) header.") }
      self.text = text
      fields = try Self.properties(in: tokens[2..<closing])
      let start = tokens[0].range.lowerBound
      let end = tokens.dropFirst(closing + 1).first.flatMap {
        $0.isSymbol(";") ? $0.range.upperBound : nil
      } ?? tokens[closing].range.upperBound
      self.start = start
      self.end = end
      comments = all.filter {
        $0.kind == .comment && $0.range.lowerBound >= start && $0.range.upperBound <= end
      }
    }

    static func properties(
      in tokens: ArraySlice<SQLToken>
    ) throws -> [String: ArraySlice<SQLToken>] {
      var result: [String: ArraySlice<SQLToken>] = [:]
      for part in SQLSyntax.commaSeparated(tokens) {
        guard let key = part.first, key.kind == .word, part.count >= 2,
          result.updateValue(part.dropFirst(), forKey: key.value.lowercased()) == nil
        else { throw ArisooError.invalidConfig("Invalid or duplicate SQLMesh property.") }
      }
      return result
    }

    func required(_ key: String) throws -> String {
      guard let value = try scalar(key), !trimmedSQL(value).isEmpty else {
        throw ArisooError.invalidConfig("Missing SQLMesh property '\(key)'.")
      }
      return value
    }

    func scalar(_ key: String) throws -> String? {
      try fields[key].map(Self.scalar)
    }

    static func scalar(_ tokens: ArraySlice<SQLToken>) throws -> String {
      if let token = tokens.only, token.kind != .symbol && token.kind != .invalid {
        return token.value
      }
      guard !tokens.isEmpty, tokens.allSatisfy({
        $0.isIdentifier || $0.isSymbol(".") || $0.isSymbol("-")
      }) else { throw ArisooError.invalidConfig("Invalid SQLMesh property value.") }
      return tokens.map(\.value).joined()
    }

    func body(consuming keys: Set<String>) -> String {
      var parts = [String(text[..<start])]
      parts += comments.map { String(text[$0.range]) }
      for key in fields.keys.sorted() where !keys.contains(key) {
        guard let values = fields[key], let first = values.first, let last = values.last else {
          continue
        }
        let raw = text[first.range.lowerBound..<last.range.upperBound]
        let note = "SQLMesh \(key) \(raw)"
        let commented = note.components(separatedBy: .newlines).map { "-- " + $0 }
        parts.append(commented.joined(separator: "\n"))
      }
      parts.append(String(text[end...]))
      return parts.map(trimmedSQL).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
  }
}

private extension Collection {
  var only: Element? { count == 1 ? first : nil }
}
