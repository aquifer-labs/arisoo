import Foundation

import ArisooCore

/// Reads and writes native Arisoo model and audit SQL files.
public enum SQLModelParser {
  /// Parses one model, retaining its source path for relative seed resolution.
  public static func parseModel(_ text: String, sourcePath: String = "") throws -> ModelSpec {
    let (header, body) = try parseHeader("@model", in: text, sourcePath: sourcePath)
    let name = try header.required("name")
    _ = try SQLSyntax.qualifiedName(name)
    let rawKind = try header.required("kind")
    guard let kind = ModelKind(rawValue: rawKind.lowercased()) else {
      throw ArisooError.invalidConfig("Unknown model kind '\(rawKind)' in \(sourcePath).")
    }
    let columns = try header.array("seed_columns").map { item in
      let parts = item.split(separator: ":", maxSplits: 1)
      guard parts.count == 2, !trimmedSQL(String(parts[1])).isEmpty else {
        throw ArisooError.invalidConfig("Expected a seed column in 'name: type' form.")
      }
      return ColumnMeta(name: trimmedSQL(String(parts[0])), type: trimmedSQL(String(parts[1])))
    }
    return try ModelSpec(
      name: name,
      kind: kind,
      scope: TenantScope(raw: header.scalar("scope") ?? "shared"),
      sourcePath: sourcePath,
      sqlBody: body,
      doc: header.scalar("doc"),
      cron: header.scalar("cron"),
      timeColumn: header.scalar("time_column"),
      lookbackDays: header.integer("lookback_days"),
      seedPath: header.scalar("seed_path"),
      seedColumns: columns,
      grain: header.array("grain"),
      audits: header.array("audits"),
      freshnessMaxAgeMinutes: header.integer("freshness_max_age_minutes"),
      dependencies: header.array("depends_on"),
      domain: header.scalar("domain")?.lowercased()
    )
  }

  /// Parses one audit. A model association is optional for reusable audits.
  public static func parseAudit(_ text: String, sourcePath: String = "") throws -> AuditSpec {
    let (header, body) = try parseHeader("@audit", in: text, sourcePath: sourcePath)
    let rawDim = try header.scalar("dimension")?.lowercased()
    let dimension: AuditDimension?
    if let rawDim, !rawDim.isEmpty {
      guard let parsed = AuditDimension(rawValue: rawDim) else {
        throw ArisooError.invalidConfig(
          "Unknown audit dimension '\(rawDim)' in \(sourcePath). "
            + "Use: completeness, uniqueness, validity, accuracy, consistency, timeliness."
        )
      }
      dimension = parsed
    } else {
      dimension = nil
    }
    let rawSeverity = try header.scalar("severity")?.lowercased()
    let severity: AuditSeverity
    if let rawSeverity, !rawSeverity.isEmpty {
      guard let parsed = AuditSeverity(rawValue: rawSeverity) else {
        throw ArisooError.invalidConfig(
          "Unknown audit severity '\(rawSeverity)' in \(sourcePath). Use: error, warn."
        )
      }
      severity = parsed
    } else {
      severity = .error
    }
    return try AuditSpec(
      name: header.required("name"),
      modelName: header.scalar("model"),
      sourcePath: sourcePath,
      sqlBody: body,
      doc: header.scalar("doc"),
      dimension: dimension,
      severity: severity
    )
  }

  /// Loads native models from SQL files recursively, in path order.
  public static func loadModels(from directory: String) throws -> [ModelSpec] {
    try loadModels(from: URL(fileURLWithPath: directory, isDirectory: true))
  }

  /// Loads native models from a model directory.
  public static func loadModels(from directory: URL) throws -> [ModelSpec] {
    try load(from: directory, marker: "@model", parse: parseModel)
  }

  /// Loads native audits from SQL files recursively, in path order.
  public static func loadAudits(from directory: String) throws -> [AuditSpec] {
    try loadAudits(from: URL(fileURLWithPath: directory, isDirectory: true))
  }

  /// Loads native audits from an audit directory.
  public static func loadAudits(from directory: URL) throws -> [AuditSpec] {
    try load(from: directory, marker: "@audit", parse: parseAudit)
  }

  /// Formats metadata and body as a complete native model file.
  public static func formatModelFile(_ model: ModelSpec) -> String {
    var fields = ["name: \(quoted(model.name))", "kind: \(model.kind.rawValue)"]
    fields.append("scope: \(quoted(model.scope.label))")
    append("cron", model.cron, to: &fields)
    append("time_column", model.timeColumn, to: &fields)
    if let lookback = model.lookbackDays { fields.append("lookback_days: \(lookback)") }
    append("seed_path", model.seedPath, to: &fields)
    append("seed_columns", model.seedColumns.map { "\($0.name): \($0.type)" }, to: &fields)
    append("grain", model.grain, to: &fields)
    append("audits", model.audits, to: &fields)
    if let maxAge = model.freshnessMaxAgeMinutes {
      fields.append("freshness_max_age_minutes: \(maxAge)")
    }
    append("depends_on", model.dependencies, to: &fields)
    append("domain", model.domain, to: &fields)
    append("doc", model.doc, to: &fields)
    return format("@model", fields: fields, body: model.sqlBody)
  }

  /// Formats metadata and body as a complete native audit file.
  public static func formatAuditFile(_ audit: AuditSpec) -> String {
    var fields = ["name: \(quoted(audit.name))"]
    append("model", audit.modelName, to: &fields)
    append("dimension", audit.dimension?.rawValue, to: &fields)
    if audit.severity != .error {
      append("severity", audit.severity.rawValue, to: &fields)
    }
    append("doc", audit.doc, to: &fields)
    return format("@audit", fields: fields, body: audit.sqlBody)
  }

  private static func load<T>(
    from directory: URL,
    marker: String,
    parse: (String, String) throws -> T
  ) throws -> [T] {
    try sqlFiles(in: directory).compactMap { file in
      let source = try String(contentsOf: file, encoding: .utf8)
      guard try headerLines(marker, in: source) != nil else { return nil }
      return try parse(source, file.path)
    }
  }

  private static func parseHeader(
    _ marker: String,
    in text: String,
    sourcePath: String
  ) throws -> (Header, String) {
    guard let (metadata, before, after) = try headerLines(marker, in: text) else {
      throw ArisooError.invalidConfig("Missing \(marker) header in \(sourcePath).")
    }
    let tokens = SQLSyntax.tokens(metadata)
    guard let end = SQLSyntax.closingParenthesis(in: tokens, at: 1),
      !tokens[1...end].contains(where: { $0.kind == .invalid })
    else { throw ArisooError.invalidConfig("Malformed \(marker) header in \(sourcePath).") }

    var fields: [String: String] = [:]
    for part in SQLSyntax.commaSeparated(tokens[2..<end]) {
      guard part.count >= 3, let key = part.first, key.kind == .word,
        part[part.startIndex + 1].isSymbol(":"), let last = part.last
      else { throw ArisooError.invalidConfig("Invalid \(marker) field in \(sourcePath).") }
      let value = metadata[part[part.startIndex + 2].range.lowerBound..<last.range.upperBound]
      guard fields.updateValue(String(value), forKey: key.value.lowercased()) == nil else {
        throw ArisooError.invalidConfig("Duplicate \(marker) field '\(key.value)'.")
      }
    }
    return (Header(fields: fields), trimmedSQL(before + after))
  }

  private static func headerLines(
    _ marker: String,
    in text: String
  ) throws -> (metadata: String, before: String, after: String)? {
    let comments = SQLSyntax.tokens(text, includingComments: true, leadingCommentsOnly: true)
    guard let start = comments.firstIndex(where: { token in
      guard token.value.hasPrefix("--") else { return false }
      let candidate = token.value.dropFirst(2).drop(while: \.isWhitespace)
      guard candidate.hasPrefix(marker) else { return false }
      let suffix = candidate.dropFirst(marker.count)
      return suffix.first.map { $0.isWhitespace || $0 == "(" } == true
    }) else { return nil }

    var lines: [String] = []
    for index in start..<comments.count {
      let comment = comments[index]
      guard comment.value.hasPrefix("--") else { break }
      if index > start {
        let gap = text[comments[index - 1].range.upperBound..<comment.range.lowerBound]
        guard gap.count(where: \.isNewline) == 1 else { break }
      }
      let content = comment.value.dropFirst(2)
      lines.append(String(content.first == " " ? content.dropFirst() : content))
    }
    let metadata = lines.joined(separator: "\n")
    let tokens = SQLSyntax.tokens(metadata)
    guard let end = SQLSyntax.closingParenthesis(in: tokens, at: 1) else {
      throw ArisooError.invalidConfig("Unclosed \(marker) header.")
    }
    let closingLine = start + metadata[..<tokens[end].range.upperBound].count(where: \.isNewline)
    let before = String(text[..<comments[start].range.lowerBound])
    let after = String(text[comments[closingLine].range.upperBound...])
    return (metadata, before, after)
  }

  private static func quoted(_ value: String) -> String {
    "\"\(value.replacing("\"", with: "\"\""))\""
  }

  private static func append(_ key: String, _ value: String?, to fields: inout [String]) {
    if let value { fields.append("\(key): \(quoted(value))") }
  }

  private static func append(_ key: String, _ values: [String], to fields: inout [String]) {
    if !values.isEmpty { fields.append("\(key): [\(values.map(quoted).joined(separator: ", "))]") }
  }

  private static func format(_ marker: String, fields: [String], body: String) -> String {
    let bodyLines = fields.map { "  " + $0 }.joined(separator: ",\n")
    let metadata = "\(marker)(\n\(bodyLines)\n)"
    let header = metadata.components(separatedBy: "\n").map { "-- " + $0 }
      .joined(separator: "\n")
    let body = trimmedSQL(body)
    return body.isEmpty ? header + "\n" : header + "\n\n" + body + "\n"
  }

  private struct Header {
    let fields: [String: String]

    func required(_ key: String) throws -> String {
      guard let value = try scalar(key), !trimmedSQL(value).isEmpty else {
        throw ArisooError.invalidConfig("Missing required SQL header field '\(key)'.")
      }
      return value
    }

    func scalar(_ key: String) throws -> String? {
      guard let raw = fields[key] else { return nil }
      return try Self.scalar(SQLSyntax.tokens(raw)[...], field: key)
    }

    func integer(_ key: String) throws -> Int? {
      guard let raw = try scalar(key) else { return nil }
      guard let value = Int(raw), value >= 0 else {
        throw ArisooError.invalidConfig("Expected a nonnegative integer for '\(key)'.")
      }
      return value
    }

    func array(_ key: String) throws -> [String] {
      guard let raw = fields[key] else { return [] }
      let tokens = SQLSyntax.tokens(raw)
      guard tokens.first?.isSymbol("[") == true, tokens.last?.isSymbol("]") == true else {
        throw ArisooError.invalidConfig("Expected an array for '\(key)'.")
      }
      return try SQLSyntax.commaSeparated(tokens.dropFirst().dropLast()).map {
        try Self.scalar($0, field: key)
      }
    }

    private static func scalar(_ tokens: ArraySlice<SQLToken>, field: String) throws -> String {
      if tokens.count == 1, let token = tokens.first,
        token.kind == .string || token.kind == .identifier || token.kind == .word
      {
        return token.value
      }
      guard !tokens.isEmpty, tokens.allSatisfy({
        $0.kind == .word || $0.isSymbol(".") || $0.isSymbol("/") || $0.isSymbol("-")
          || $0.isSymbol("$") || ($0.kind == .symbol && $0.value.hasPrefix("@"))
      }) else { throw ArisooError.invalidConfig("Expected a scalar value for '\(field)'.") }
      return tokens.map(\.value).joined()
    }
  }
}
