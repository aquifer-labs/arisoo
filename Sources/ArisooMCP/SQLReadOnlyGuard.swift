import ArisooCore

/// Checks statement shape and catalog names before sending SQL to a scoped executor.
public enum SQLReadOnlyGuard {
  private static let leading: Set<String> = [
    "select", "with", "show", "describe", "desc", "summarize", "explain", "values", "from",
    "pivot", "unpivot",
  ]
  private static let forbidden: Set<String> = [
    "attach", "detach", "copy", "export", "import", "install", "load", "pragma", "set", "reset",
    "create", "drop", "alter", "insert", "update", "delete", "merge", "truncate", "call", "vacuum",
    "checkpoint", "use",
  ]
  private static let unsafeFunctions: Set<String> = [
    "read_csv", "read_csv_auto", "read_parquet", "read_json", "read_json_auto", "read_ndjson",
    "read_text", "read_blob", "glob", "sniff_csv", "parquet_scan", "query_table", "iceberg_scan",
    "delta_scan", "sqlite_scan", "postgres_scan", "mysql_scan", "http_get",
    "query", "read_json_objects", "read_ndjson_auto", "read_ndjson_objects",
  ]

  /// Rejects names outside Arisoo's tenant identifier syntax.
  public static func validateTenantIdentifier(_ identifier: String) throws {
    guard TenantScope.isValidIdentifier(identifier) else {
      throw ArisooError.tenantViolation("Invalid tenant identifier.")
    }
  }

  /// Accepts one read-only statement. Catalog prefixes match identifiers case-insensitively.
  /// A supplied scope permits only its own reserved lake catalog and the shared lake.
  public static func validate(
    _ sql: String,
    deniedCatalogPrefixes: [String] = [],
    tenant: TenantScope? = nil,
    tenantCatalogAlias: String? = nil,
    sharedCatalogAlias: String = "lake",
    sharedAllowedSchemas: [String] = []
  ) throws {
    let ownCatalog: String?
    if case .tenant(let identifier) = tenant {
      try validateTenantIdentifier(identifier)
      ownCatalog = (tenantCatalogAlias ?? "lake_\(identifier)").lowercased()
    } else {
      ownCatalog = nil
    }
    let denied = deniedCatalogPrefixes.filter { !$0.isEmpty }.map { $0.lowercased() }
    let sharedAlias = sharedCatalogAlias.lowercased()
    let allowedShared = Set(sharedAllowedSchemas.filter { !$0.isEmpty }.map { $0.lowercased() })
    var lexer = SQLLexer(sql)
    guard case .word(let first) = try lexer.next(), leading.contains(first) else {
      throw ArisooError.invalidSQL("Expected a read-only SQL statement.")
    }

    var previousIdentifier: String?
    var expectSharedSchema = false
    while let token = try lexer.next() {
      switch token {
      case .punctuation(59):
        guard try lexer.next() == nil else {
          throw ArisooError.invalidSQL("Only one SQL statement is allowed.")
        }
        return
      case .punctuation(40):
        expectSharedSchema = false
        if let name = previousIdentifier, unsafeFunctions.contains(name) {
          throw ArisooError.securityViolation("Function \(name) is unavailable in queries.")
        }
      case .punctuation(46):
        expectSharedSchema =
          !allowedShared.isEmpty && previousIdentifier?.lowercased() == sharedAlias
        continue
      case .word(let word):
        if expectSharedSchema {
          let schema = word.lowercased()
          expectSharedSchema = false
          if !allowedShared.contains(schema) {
            throw ArisooError.tenantViolation(
              "Shared schema '\(schema)' is outside this tenant's scope."
            )
          }
        }
        if forbidden.contains(word) {
          throw ArisooError.securityViolation("Keyword \(word) is unavailable in queries.")
        }
      case .quotedIdentifier(let name):
        if expectSharedSchema {
          let schema = name.lowercased()
          expectSharedSchema = false
          if !allowedShared.contains(schema) {
            throw ArisooError.tenantViolation(
              "Shared schema '\(schema)' is outside this tenant's scope."
            )
          }
        }
      default:
        expectSharedSchema = false
      }

      previousIdentifier = token.identifier
      if let name = previousIdentifier, name != ownCatalog,
        denied.contains(where: { name.hasPrefix($0) })
          || (tenant != nil && name.hasPrefix("lake_") && name != "lake_shared" && name != sharedAlias)
      {
        throw ArisooError.tenantViolation("Catalog identifier is outside this session's scope.")
      }
    }
  }
}

private struct SQLLexer {
  enum Token: Equatable {
    case word(String)
    case quotedIdentifier(String)
    case literal
    case punctuation(UInt8)

    var identifier: String? {
      switch self {
      case .word(let name), .quotedIdentifier(let name): name
      default: nil
      }
    }
  }

  private let bytes: [UInt8]
  private var offset = 0

  init(_ sql: String) {
    bytes = Array(sql.utf8)
  }

  mutating func next() throws -> Token? {
    while offset < bytes.count {
      let byte = bytes[offset]
      switch byte {
      case 9...13, 32:
        offset += 1
      case 45 where matches(45, 45):
        offset += 2
        while offset < bytes.count, bytes[offset] != 10, bytes[offset] != 13 {
          try rejectNUL()
          offset += 1
        }
      case 47 where matches(47, 42):
        try skipBlockComment()
      case 34, 39:
        offset += 1
        return try quoted(byte)
      case _ where matches(69, 39) || matches(101, 39):
        offset += 2
        return try quoted(39, backslashEscapes: true)
      case 36:
        if try skipDollarString() { return .literal }
        offset += 1
        return .punctuation(byte)
      case _ where Self.isIdentifierStart(byte):
        return word()
      default:
        try rejectNUL()
        offset += 1
        return .punctuation(byte)
      }
    }
    return nil
  }

  private func matches(_ first: UInt8, _ second: UInt8) -> Bool {
    offset + 1 < bytes.count && bytes[offset] == first && bytes[offset + 1] == second
  }

  private func rejectNUL() throws {
    guard bytes[offset] != 0 else {
      throw ArisooError.invalidSQL("SQL cannot contain NUL bytes.")
    }
  }

  private mutating func skipBlockComment() throws {
    offset += 2
    var depth = 1
    while offset < bytes.count {
      if matches(47, 42) {
        depth += 1
        offset += 2
      } else if matches(42, 47) {
        depth -= 1
        offset += 2
        if depth == 0 { return }
      } else {
        try rejectNUL()
        offset += 1
      }
    }
    throw ArisooError.invalidSQL("Unterminated block comment.")
  }

  private mutating func quoted(_ quote: UInt8, backslashEscapes: Bool = false) throws -> Token {
    var identifier: [UInt8] = []
    while offset < bytes.count {
      try rejectNUL()
      let byte = bytes[offset]
      if byte == quote {
        let doubled = matches(quote, quote)
        offset += doubled ? 2 : 1
        if !doubled {
          if quote == 39 { return .literal }
          return .quotedIdentifier(String(decoding: identifier, as: UTF8.self).lowercased())
        }
      } else if backslashEscapes, byte == 92, offset + 1 < bytes.count {
        offset += 1
        try rejectNUL()
        offset += 1
      } else {
        offset += 1
      }
      if quote == 34 { identifier.append(byte) }
    }
    throw ArisooError.invalidSQL("Unterminated quoted SQL token.")
  }

  private mutating func skipDollarString() throws -> Bool {
    var end = offset + 1
    if end < bytes.count, Self.isIdentifierStart(bytes[end]) {
      end += 1
      while end < bytes.count, Self.isTagByte(bytes[end]) { end += 1 }
    }
    guard end < bytes.count, bytes[end] == 36 else { return false }
    let delimiter = bytes[offset...end]
    offset = end + 1
    while offset < bytes.count {
      try rejectNUL()
      if bytes[offset] == 36, bytes[offset...].starts(with: delimiter) {
        offset += delimiter.count
        return true
      }
      offset += 1
    }
    throw ArisooError.invalidSQL("Unterminated dollar-quoted SQL literal.")
  }

  private mutating func word() -> Token {
    let start = offset
    offset += 1
    while offset < bytes.count, Self.isTagByte(bytes[offset]) || bytes[offset] == 36 {
      offset += 1
    }
    return .word(String(decoding: bytes[start..<offset], as: UTF8.self).lowercased())
  }

  private static func isIdentifierStart(_ byte: UInt8) -> Bool {
    switch byte {
    case 65...90, 95, 97...122, 128...255: true
    default: false
    }
  }

  private static func isTagByte(_ byte: UInt8) -> Bool {
    isIdentifierStart(byte) || (48...57).contains(byte)
  }
}
