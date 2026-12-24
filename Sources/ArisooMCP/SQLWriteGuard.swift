import ArisooCore

/// Metadata extracted from a validated governed write statement.
public struct ValidatedWriteStatement: Sendable, Equatable {
  public let verb: String
  public let target: String?

  public init(verb: String, target: String? = nil) {
    self.verb = verb
    self.target = target
  }
}

/// Fail-closed SQL write validator for governed `author` MCP authoring sessions.
public enum SQLWriteGuard {
  private static let hardBlockedKeywords: Set<String> = [
    "drop", "truncate", "attach", "detach", "install", "load", "pragma", "reset",
    "copy", "export", "import", "call", "vacuum", "checkpoint", "use", "httpfs",
  ]
  private static let unsafeFunctions: Set<String> = [
    "read_csv", "read_csv_auto", "read_parquet", "read_json", "read_json_auto", "read_ndjson",
    "read_text", "read_blob", "glob", "sniff_csv", "parquet_scan", "query_table", "iceberg_scan",
    "delta_scan", "sqlite_scan", "postgres_scan", "mysql_scan", "http_get", "httpfs",
    "query", "read_json_objects", "read_ndjson_auto", "read_ndjson_objects",
  ]

  /// Validates one governed write statement against statement allowlist and catalog boundaries.
  @discardableResult
  public static func validate(
    _ sql: String,
    deniedCatalogPrefixes: [String] = [],
    tenant: TenantScope? = nil,
    tenantCatalogAlias: String? = nil,
    sharedCatalogAlias: String = "lake",
    allowSharedWrite: Bool = false
  ) throws -> ValidatedWriteStatement {
    let sharedAlias = sharedCatalogAlias.lowercased()
    let denied = Set(deniedCatalogPrefixes.filter { !$0.isEmpty }.map { $0.lowercased() })
    let ownCatalog: String?
    var writableCatalogs: Set<String> = []

    if case .tenant(let identifier) = tenant {
      try SQLReadOnlyGuard.validateTenantIdentifier(identifier)
      let alias = (tenantCatalogAlias ?? "lake_\(identifier)").lowercased()
      ownCatalog = alias
      writableCatalogs.insert(alias)
      if allowSharedWrite {
        writableCatalogs.insert(sharedAlias)
      }
    } else if tenant == .tenantTemplate {
      throw ArisooError.tenantViolation("Template scope cannot execute writes.")
    } else {
      ownCatalog = sharedAlias
      writableCatalogs.insert(sharedAlias)
    }

    var lexer = SQLLexer(sql)
    var tokens: [SQLLexer.Token] = []
    while let token = try lexer.next() {
      tokens.append(token)
    }
    guard !tokens.isEmpty else {
      throw ArisooError.invalidSQL("Expected a governed write SQL statement.")
    }

    // Reject multi-statement batches (semicolon followed by any token).
    if let semiIndex = tokens.firstIndex(of: .punctuation(59)) {
      guard semiIndex == tokens.count - 1 else {
        throw ArisooError.invalidSQL("Only one SQL statement is allowed.")
      }
      tokens.removeLast()
    }
    guard !tokens.isEmpty else {
      throw ArisooError.invalidSQL("Expected a governed write SQL statement.")
    }

    let (verb, targetIndex, targetIsSchema, requiresWhere, allowSetInStatement, alterOffset) =
      try classifyStatement(tokens)

    let (targetParts, afterTarget) = readObjectName(tokens, startingAt: targetIndex)
    let targetName = targetParts.isEmpty ? nil : targetParts.joined(separator: ".")

    if verb == "ALTER TABLE" {
      try validateAlterTableAction(tokens, from: afterTarget + alterOffset)
    }

    // Enforce target catalog scope (fail-closed).
    if targetIsSchema {
      guard !targetParts.isEmpty else {
        throw ArisooError.invalidSQL("CREATE SCHEMA requires a schema name.")
      }
      if targetParts.count >= 2 {
        try validateWritableCatalog(
          targetParts[0],
          writableCatalogs: writableCatalogs,
          denied: denied
        )
      }
    } else if targetParts.count >= 3 {
      try validateWritableCatalog(
        targetParts[0],
        writableCatalogs: writableCatalogs,
        denied: denied
      )
    } else if targetParts.count == 2,
      targetParts[0] == sharedAlias || denied.contains(where: { targetParts[0].hasPrefix($0) })
    {
      if verb != "COMMENT ON" {
        try validateWritableCatalog(
          targetParts[0],
          writableCatalogs: writableCatalogs,
          denied: denied
        )
      }
    }

    // Scan entire token stream for hard-blocked keywords, unsafe functions, SET abuse, and WHERE.
    var parenDepth = 0
    var sawTopLevelWhere = false
    var previousWord: String?
    var previousIdentifier: String?

    for token in tokens {
      switch token {
      case .punctuation(40):
        if let name = previousIdentifier, unsafeFunctions.contains(name) {
          throw ArisooError.securityViolation("Function \(name) is unavailable in writes.")
        }
        parenDepth += 1
        previousWord = nil
        previousIdentifier = nil
      case .punctuation(41):
        parenDepth = max(0, parenDepth - 1)
        previousWord = nil
        previousIdentifier = nil
      case .word(let word):
        if hardBlockedKeywords.contains(word) {
          throw ArisooError.securityViolation("Keyword \(word) is blocked in governed writes.")
        }
        if word == "set" {
          let allowedUpdateSet = allowSetInStatement
            || (verb == "INSERT INTO" && previousWord == "update")
          if !allowedUpdateSet {
            throw ArisooError.securityViolation("Keyword set is blocked in governed writes.")
          }
        }
        if word == "where", parenDepth == 0 {
          sawTopLevelWhere = true
        }
        if let ownCatalog, word != ownCatalog {
          try validateReferencedIdentifier(
            word,
            ownCatalog: ownCatalog,
            sharedAlias: sharedAlias,
            denied: denied,
            tenantIsScoped: tenant != nil && tenant != .shared
          )
        }
        previousWord = word
        previousIdentifier = word
      case .quotedIdentifier(let name):
        if let ownCatalog, name != ownCatalog {
          try validateReferencedIdentifier(
            name,
            ownCatalog: ownCatalog,
            sharedAlias: sharedAlias,
            denied: denied,
            tenantIsScoped: tenant != nil && tenant != .shared
          )
        }
        previousWord = nil
        previousIdentifier = name
      default:
        previousWord = nil
        if token != .punctuation(46) {
          previousIdentifier = nil
        }
      }
    }

    if requiresWhere, !sawTopLevelWhere {
      throw ArisooError.securityViolation("\(verb) requires a top-level WHERE clause.")
    }

    return ValidatedWriteStatement(verb: verb, target: targetName)
  }

  private static func classifyStatement(
    _ tokens: [SQLLexer.Token]
  ) throws -> (
    verb: String,
    targetIndex: Int,
    targetIsSchema: Bool,
    requiresWhere: Bool,
    allowSet: Bool,
    alterOffset: Int
  ) {
    guard case .word(let first) = tokens[0] else {
      throw ArisooError.invalidSQL("Expected a governed write SQL statement.")
    }
    let second = tokens.count > 1 ? word(tokens[1]) : nil
    let third = tokens.count > 2 ? word(tokens[2]) : nil
    let fourth = tokens.count > 3 ? word(tokens[3]) : nil

    switch first {
    case "create":
      var idx = 1
      if second == "or", third == "replace" {
        idx = 3
      }
      guard idx < tokens.count, let objectKind = word(tokens[idx]) else {
        throw ArisooError.invalidSQL("Malformed CREATE statement.")
      }
      idx += 1
      switch objectKind {
      case "schema":
        if wordAt(tokens, idx) == "if", wordAt(tokens, idx + 1) == "not",
          wordAt(tokens, idx + 2) == "exists"
        {
          idx += 3
        }
        return ("CREATE SCHEMA", idx, true, false, false, 0)
      case "table":
        if wordAt(tokens, idx) == "if", wordAt(tokens, idx + 1) == "not",
          wordAt(tokens, idx + 2) == "exists"
        {
          idx += 3
        }
        return ("CREATE TABLE", idx, false, false, false, 0)
      case "view":
        return ("CREATE VIEW", idx, false, false, false, 0)
      default:
        throw ArisooError.securityViolation("CREATE \(objectKind) is not allowed.")
      }
    case "alter":
      guard second == "table" else {
        throw ArisooError.securityViolation("Only ALTER TABLE is allowed.")
      }
      return ("ALTER TABLE", 2, false, false, false, 0)
    case "insert":
      guard second == "into" else {
        throw ArisooError.invalidSQL("Expected INSERT INTO.")
      }
      return ("INSERT INTO", 2, false, false, false, 0)
    case "update":
      return ("UPDATE", 1, false, true, true, 0)
    case "delete":
      guard second == "from" else {
        throw ArisooError.invalidSQL("Expected DELETE FROM.")
      }
      return ("DELETE FROM", 2, false, true, false, 0)
    case "merge":
      guard second == "into" else {
        throw ArisooError.invalidSQL("Expected MERGE INTO.")
      }
      return ("MERGE INTO", 2, false, false, true, 0)
    case "comment":
      guard second == "on" else {
        throw ArisooError.invalidSQL("Expected COMMENT ON.")
      }
      let targetStart = (third == "column" || fourth == "is") ? 3 : 3
      return ("COMMENT ON", targetStart, false, false, false, 0)
    default:
      throw ArisooError.securityViolation(
        "Statement '\(first)' is not permitted in governed writes."
      )
    }
  }

  private static func validateAlterTableAction(_ tokens: [SQLLexer.Token], from index: Int) throws {
    guard let action = wordAt(tokens, index) else {
      throw ArisooError.invalidSQL("Expected ALTER TABLE action.")
    }
    switch action {
    case "add":
      return
    case "rename":
      guard wordAt(tokens, index + 1) == "column" else {
        throw ArisooError.securityViolation("Only ALTER TABLE RENAME COLUMN is allowed.")
      }
    case "alter":
      return
    default:
      throw ArisooError.securityViolation("ALTER TABLE \(action) is not allowed.")
    }
  }

  private static func validateWritableCatalog(
    _ catalog: String,
    writableCatalogs: Set<String>,
    denied: Set<String>
  ) throws {
    let lower = catalog.lowercased()
    if denied.contains(where: { lower.hasPrefix($0) }) {
      throw ArisooError.tenantViolation("Catalog '\(catalog)' is outside this session's scope.")
    }
    guard writableCatalogs.contains(lower) else {
      throw ArisooError.tenantViolation(
        "Writes to catalog '\(catalog)' are not permitted in this session."
      )
    }
  }

  private static func validateReferencedIdentifier(
    _ name: String,
    ownCatalog: String,
    sharedAlias: String,
    denied: Set<String>,
    tenantIsScoped: Bool
  ) throws {
    let lower = name.lowercased()
    if denied.contains(where: { lower.hasPrefix($0) }) {
      throw ArisooError.tenantViolation("Catalog identifier '\(name)' is denied.")
    }
    if tenantIsScoped, lower.hasPrefix("lake_"), lower != ownCatalog,
      lower != "lake_shared", lower != sharedAlias
    {
      throw ArisooError.tenantViolation("Catalog identifier '\(name)' is outside this session's scope.")
    }
  }

  private static func readObjectName(
    _ tokens: [SQLLexer.Token],
    startingAt start: Int
  ) -> (parts: [String], nextIndex: Int) {
    var parts: [String] = []
    var index = start
    while index < tokens.count {
      guard let identifier = tokens[index].identifier else { break }
      parts.append(identifier.lowercased())
      index += 1
      if index < tokens.count, tokens[index] == .punctuation(46) {
        index += 1
      } else {
        break
      }
    }
    return (parts, index)
  }

  private static func word(_ token: SQLLexer.Token) -> String? {
    guard case .word(let value) = token else { return nil }
    return value
  }

  private static func wordAt(_ tokens: [SQLLexer.Token], _ index: Int) -> String? {
    guard index >= 0, index < tokens.count else { return nil }
    return word(tokens[index])
  }
}
