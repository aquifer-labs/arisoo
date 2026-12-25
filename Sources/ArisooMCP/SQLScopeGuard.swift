import ArisooCore
import Foundation

/// Relation reference parsed from a SQL statement (`catalog.schema.table`, `schema.table`, or `table`).
public struct SQLRelationReference: Sendable, Equatable {
  public let catalog: String?
  public let schema: String?
  public let table: String

  public init(catalog: String? = nil, schema: String? = nil, table: String) {
    self.catalog = catalog?.lowercased()
    self.schema = schema?.lowercased()
    self.table = table.lowercased()
  }

  public init?(parts: [String]) {
    let cleaned = parts.map { $0.lowercased() }.filter { !$0.isEmpty }
    switch cleaned.count {
    case 1:
      self.init(catalog: nil, schema: nil, table: cleaned[0])
    case 2:
      self.init(catalog: nil, schema: cleaned[0], table: cleaned[1])
    case 3:
      self.init(catalog: cleaned[0], schema: cleaned[1], table: cleaned[2])
    default:
      return nil
    }
  }

  public var displayName: String {
    [catalog, schema, table].compactMap { $0 }.joined(separator: ".")
  }
}

/// Strict fail-closed SQL and catalog scope enforcer for `MCPAccessProfile`.
public enum SQLScopeGuard {
  private static let introspectionSchemas: Set<String> = [
    "information_schema", "pg_catalog", "duckdb_catalog",
  ]

  private static let introspectionFunctions: Set<String> = [
    "duckdb_tables", "duckdb_columns", "duckdb_schemas", "duckdb_databases",
    "duckdb_views", "duckdb_types", "duckdb_functions", "duckdb_constraints",
    "duckdb_indexes", "duckdb_secrets", "duckdb_settings", "duckdb_extensions",
    "duckdb_memories", "duckdb_temporary_files", "duckdb_external_file_cache",
    "ducklake_snapshots", "ducklake_table_info", "ducklake_list_files",
    "ducklake_metadata", "show_tables", "show_tables_expanded",
  ]

  private static let clauseTerminators: Set<String> = [
    "where", "group", "having", "order", "limit", "offset", "qualify", "window",
    "union", "intersect", "except", "on", "using", "set", "inner", "left",
    "right", "full", "cross", "natural", "semi", "anti", "join", "lateral",
    "asof", "positional", "returning", "values", "select", "with", "fetch",
    "for", "settings", "pivot", "unpivot", "into", "when", "then", "else", "end",
  ]

  private static let fromClauseNonRelationKeywords: Set<String> = [
    "select", "with", "values", "lateral", "only", "unnest", "table", "function",
  ]

  private static let functionsWithFromKeyword: Set<String> = [
    "extract", "trim", "substring", "overlay", "position", "similar",
  ]

  private static let dmlOnlyWriteVerbs: Set<String> = [
    "INSERT INTO", "UPDATE", "DELETE FROM", "MERGE INTO",
  ]

  /// Validates a read-only SQL statement against an access profile's catalog, schema, and table rules.
  public static func validateReadSQL(
    _ sql: String,
    profile: MCPAccessProfile,
    defaultCatalog: String? = nil
  ) throws {
    guard profile.hasScopeRestrictions else { return }
    let tokens = try tokenize(sql)
    guard !tokens.isEmpty else { return }

    // Block unrestricted SHOW statements when a restricted allowlist/denylist is active.
    if case .word(let first) = tokens[0], first == "show" {
      throw ArisooError.securityViolation(
        "SHOW statements are blocked under restricted MCP profile '\(profile.name)'."
      )
    }

    let analysis = analyze(tokens)
    try validateAnalysis(analysis, profile: profile, defaultCatalog: defaultCatalog)
  }

  /// Governed metadata/evidence/domain tables that non-admin profiles may never mutate via direct SQL.
  public static let governedTables: Set<String> = [
    "ingest__records",
    "ingest__audit",
    "ingest__outbox",
    "docs__evidence",
    "docs__chunks",
    "docs__heads",
    "rag_index_state",
    "rag_outbox",
    "pet__treatments",
    "pet__schedules",
    "med__lab_results",
    "profile__facts",
  ]

  /// Rejects direct SQL DML/DDL targeting governed tables for non-admin callers.
  public static func validateGovernedTablesWrite(
    _ sql: String,
    callerMode: MCPAccessMode,
    profileName: String? = nil
  ) throws {
    guard callerMode != .admin else { return }
    let tokens = try tokenize(sql)
    let analysis = analyze(tokens)
    for relation in analysis.relations {
      let lowerTable = relation.table.lowercased()
      if governedTables.contains(lowerTable) {
        let who = profileName.map { "MCP profile '\($0)'" } ?? "mode '\(callerMode.rawValue)'"
        throw ArisooError.securityViolation(
          "Direct write to governed table '\(relation.displayName)' is forbidden for \(who); use governed ingest/approval tools."
        )
      }
    }
  }

  /// Validates a governed write SQL statement against an access profile's mode and scope rules.
  public static func validateWriteSQL(
    _ sql: String,
    profile: MCPAccessProfile,
    defaultCatalog: String? = nil,
    validatedVerb: String? = nil
  ) throws {
    guard profile.mode.allowsWrites else {
      throw ArisooError.securityViolation(
        "Write operations are forbidden under readonly profile '\(profile.name)'."
      )
    }
    if !profile.mode.allowsDDL, let verb = validatedVerb, !dmlOnlyWriteVerbs.contains(verb) {
      throw ArisooError.securityViolation(
        "Statement '\(verb)' requires author or admin mode (profile '\(profile.name)' is \(profile.mode.rawValue))."
      )
    }
    // Enforce governed-table protection even when a non-admin profile has no scope restrictions.
    try validateGovernedTablesWrite(sql, callerMode: profile.mode, profileName: profile.name)
    guard profile.hasScopeRestrictions else { return }
    let tokens = try tokenize(sql)
    // Check CREATE [OR REPLACE] SCHEMA [IF NOT EXISTS] [catalog.]schema explicitly.
    if validatedVerb == "CREATE SCHEMA" || (tokens.count >= 2 && isWord(at: tokens, 0, "create")
      && (isWord(at: tokens, 1, "schema")
        || (tokens.count >= 4 && isWord(at: tokens, 1, "or") && isWord(at: tokens, 2, "replace")
          && isWord(at: tokens, 3, "schema"))))
    {
      var idx = isWord(at: tokens, 1, "or") ? 4 : 2
      if isWord(at: tokens, idx, "if"),
        isWord(at: tokens, idx + 1, "not"),
        isWord(at: tokens, idx + 2, "exists")
      {
        idx += 3
      }
      let (parts, _) = readRelationName(tokens, startingAt: idx)
      if parts.count >= 2 {
        guard profile.allowsSchema(parts[1], catalog: parts[0]) else {
          throw ArisooError.securityViolation(
            "Schema '\(parts.joined(separator: "."))' is outside MCP profile '\(profile.name)' scope."
          )
        }
      } else if let schema = parts.first {
        guard profile.allowsSchema(schema, catalog: defaultCatalog) else {
          throw ArisooError.securityViolation(
            "Schema '\(schema)' is outside MCP profile '\(profile.name)' scope."
          )
        }
      }
    }
    let analysis = analyze(tokens)
    try validateAnalysis(analysis, profile: profile, defaultCatalog: defaultCatalog)
  }

  /// Validates a RAG / semantic domain against the access profile.
  public static func validateDomain(_ domain: String, profile: MCPAccessProfile) throws {
    guard profile.allowsDomain(domain) else {
      throw ArisooError.securityViolation(
        "Domain '\(domain)' is outside MCP profile '\(profile.name)' scope."
      )
    }
  }

  /// Filters tab-separated `arisoo_catalog` output so forbidden schemas and tables are invisible.
  public static func filterCatalogOutput(
    _ output: String,
    profile: MCPAccessProfile,
    defaultCatalog: String? = nil
  ) -> String {
    guard profile.hasScopeRestrictions else { return output }
    let lines = output.components(separatedBy: "\n")
    var kept: [String] = []
    for line in lines {
      if line.isEmpty { continue }
      if line.hasPrefix("catalog=") || line.hasPrefix("... truncated") {
        kept.append(line)
        continue
      }
      let display = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)[0]
      let parts = display.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
      guard let relation = SQLRelationReference(parts: parts) else { continue }
      let effectiveCatalog = relation.catalog ?? defaultCatalog
      if profile.allowsTable(
        catalog: effectiveCatalog,
        schema: relation.schema,
        table: relation.table
      ) {
        kept.append(line)
      }
    }
    return kept.joined(separator: "\n")
  }

  /// Extracts base relation references and introspection calls for inspection and testing.
  public static func extractReferences(_ sql: String) throws -> [SQLRelationReference] {
    try analyze(tokenize(sql)).relations
  }

  private struct Analysis {
    var relations: [SQLRelationReference] = []
    var introspectionCalls: [String] = []
    var cteNames: Set<String> = []
  }

  private static func validateAnalysis(
    _ analysis: Analysis,
    profile: MCPAccessProfile,
    defaultCatalog: String?
  ) throws {
    for fn in analysis.introspectionCalls {
      throw ArisooError.securityViolation(
        "Metadata function '\(fn)()' is blocked under restricted MCP profile '\(profile.name)'."
      )
    }

    for relation in analysis.relations {
      let lowerSchema = relation.schema?.lowercased()
      if let lowerCatalog = relation.catalog?.lowercased(),
        lowerCatalog.hasPrefix("__ducklake_metadata_")
      {
        throw ArisooError.securityViolation(
          "Catalog metadata '\(relation.displayName)' is blocked under profile '\(profile.name)'."
        )
      }
      if let lowerSchema, introspectionSchemas.contains(lowerSchema) {
        let explicitlyAllowed = profile.allowedSchemas.contains(lowerSchema)
          || profile.allowedTables.contains { $0.hasPrefix("\(lowerSchema).") }
        if !explicitlyAllowed {
          throw ArisooError.securityViolation(
            "Introspection schema '\(lowerSchema)' is blocked under restricted MCP profile '\(profile.name)'."
          )
        }
      }
      // If SQL omitted catalog, evaluate against defaultCatalog so catalog allowlists/denylists still apply.
      let effectiveCatalog = relation.catalog ?? defaultCatalog
      guard profile.allowsTable(
        catalog: effectiveCatalog,
        schema: relation.schema,
        table: relation.table
      ) else {
        throw ArisooError.securityViolation(
          "Relation '\(relation.displayName)' is outside MCP profile '\(profile.name)' scope."
        )
      }
    }
  }

  private static func tokenize(_ sql: String) throws -> [SQLLexer.Token] {
    var lexer = SQLLexer(sql)
    var tokens: [SQLLexer.Token] = []
    while let token = try lexer.next() {
      tokens.append(token)
    }
    return tokens
  }

  private static func analyze(_ tokens: [SQLLexer.Token]) -> Analysis {
    var analysis = Analysis()
    // First pass: collect CTE names defined at the top-level or nested WITH clauses.
    analysis.cteNames = collectCTENames(tokens)

    // Stack saves parenthesized FROM-list state and whether the group belongs to a function like EXTRACT(... FROM ...).
    struct ParenFrame {
      var isFromFunction: Bool
      var expectingFromTableList: Bool
      var fromListParenDepth: Int
      var inFromAliasOrGap: Bool
    }
    var parenStack: [ParenFrame] = []
    var index = 0
    var expectingFromTableList = false
    var fromListParenDepth = 0
    var inFromAliasOrGap = false

    func currentIsFromFunction() -> Bool {
      parenStack.last?.isFromFunction == true
    }

    func tokenIsWord(_ token: SQLLexer.Token, _ expected: String) -> Bool {
      if case .word(let w) = token { return w == expected }
      return false
    }

    while index < tokens.count {
      let token = tokens[index]

      // Detect blocked introspection function calls anywhere in the query.
      if let ident = token.identifier?.lowercased(),
        index + 1 < tokens.count,
        tokens[index + 1] == .punctuation(40)
      {
        if introspectionFunctions.contains(ident) || ident.hasPrefix("pragma_") {
          analysis.introspectionCalls.append(ident)
        }
      }

      switch token {
      case .punctuation(40): // (
        let prevIdent = index > 0 ? tokens[index - 1].identifier?.lowercased() : nil
        let isFromFn = prevIdent.map { functionsWithFromKeyword.contains($0) } ?? false
        let wasExpectingFrom = expectingFromTableList && !inFromAliasOrGap
        parenStack.append(
          ParenFrame(
            isFromFunction: isFromFn,
            expectingFromTableList: expectingFromTableList,
            fromListParenDepth: fromListParenDepth,
            inFromAliasOrGap: inFromAliasOrGap
          )
        )
        if wasExpectingFrom {
          // Support parenthesized table expressions like `FROM (a JOIN b ON ...)`.
          fromListParenDepth = parenStack.count
        }
        inFromAliasOrGap = false
        index += 1
        continue

      case .punctuation(41): // )
        if let frame = parenStack.popLast() {
          expectingFromTableList = frame.expectingFromTableList
          fromListParenDepth = frame.fromListParenDepth
          // A parenthesized expression inside a FROM list occupies that slot; expect alias/comma next.
          inFromAliasOrGap = frame.expectingFromTableList ? true : frame.inFromAliasOrGap
        } else {
          expectingFromTableList = false
          inFromAliasOrGap = false
        }
        index += 1
        continue

      case .punctuation(59): // ;
        expectingFromTableList = false
        inFromAliasOrGap = false
        index += 1
        continue

      case .punctuation(44): // ,
        if expectingFromTableList, parenStack.count == fromListParenDepth {
          // Next token begins another table reference in the same FROM list.
          inFromAliasOrGap = false
          index += 1
          continue
        }
        index += 1
        continue

      default:
        break
      }

      if case .word(let w) = token {
        // Inside EXTRACT(x FROM y), reset once we see SELECT/WITH.
        if w == "select" || w == "with" {
          if !parenStack.isEmpty, parenStack[parenStack.count - 1].isFromFunction {
            parenStack[parenStack.count - 1].isFromFunction = false
          }
          expectingFromTableList = false
          inFromAliasOrGap = false
          index += 1
          continue
        }

        // Write targets: INSERT INTO, MERGE INTO, UPDATE, CREATE/ALTER TABLE/VIEW, DESCRIBE, SUMMARIZE.
        if w == "into", index > 0,
          tokenIsWord(tokens[index - 1], "insert") || tokenIsWord(tokens[index - 1], "merge")
        {
          let (parts, next) = readRelationName(tokens, startingAt: index + 1)
          recordRelation(parts, into: &analysis)
          index = next
          continue
        }

        if w == "update",
          index == 0
            || tokens[index - 1] == .punctuation(59)
            || tokenIsWord(tokens[index - 1], "do") == false && isTopLevelUpdate(tokens, at: index)
        {
          let (parts, next) = readRelationName(tokens, startingAt: index + 1)
          recordRelation(parts, into: &analysis)
          index = next
          continue
        }

        if (w == "table" || w == "view" || w == "column"),
          index >= 2,
          tokenIsWord(tokens[index - 2], "comment"),
          tokenIsWord(tokens[index - 1], "on")
        {
          let (rawParts, next) = readRelationName(tokens, startingAt: index + 1)
          let relationParts: [String]
          if w == "column" {
            // Strip trailing column component: [catalog.][schema.]table.column -> [catalog.][schema.]table
            relationParts = rawParts.count >= 2 ? Array(rawParts.dropLast()) : []
          } else {
            relationParts = rawParts
          }
          recordRelation(relationParts, into: &analysis)
          index = next
          continue
        }

        if w == "table" || w == "view", index > 0,
          tokenIsWord(tokens[index - 1], "create")
            || tokenIsWord(tokens[index - 1], "replace")
            || tokenIsWord(tokens[index - 1], "alter")
            || tokenIsWord(tokens[index - 1], "drop")
            || tokenIsWord(tokens[index - 1], "truncate")
            || tokenIsWord(tokens[index - 1], "describe")
            || tokenIsWord(tokens[index - 1], "desc")
            || tokenIsWord(tokens[index - 1], "summarize")
        {
          var targetIdx = index + 1
          if isWord(at: tokens, targetIdx, "if"),
            isWord(at: tokens, targetIdx + 1, "not"),
            isWord(at: tokens, targetIdx + 2, "exists")
          {
            targetIdx += 3
          } else if isWord(at: tokens, targetIdx, "if"),
            isWord(at: tokens, targetIdx + 1, "exists")
          {
            targetIdx += 2
          }
          let (parts, next) = readRelationName(tokens, startingAt: targetIdx)
          recordRelation(parts, into: &analysis)
          index = next
          continue
        }

        if w == "truncate", index + 1 < tokens.count, !tokenIsWord(tokens[index + 1], "table") {
          let (parts, next) = readRelationName(tokens, startingAt: index + 1)
          recordRelation(parts, into: &analysis)
          index = next
          continue
        }

        if (w == "describe" || w == "desc" || w == "summarize"),
          index + 1 < tokens.count,
          !tokenIsWord(tokens[index + 1], "select"),
          !tokenIsWord(tokens[index + 1], "with"),
          !tokenIsWord(tokens[index + 1], "table")
        {
          let (parts, next) = readRelationName(tokens, startingAt: index + 1)
          recordRelation(parts, into: &analysis)
          index = next
          continue
        }

        if w == "from", !currentIsFromFunction() {
          expectingFromTableList = true
          fromListParenDepth = parenStack.count
          inFromAliasOrGap = false
          index += 1
          continue
        }

        if w == "join" {
          let (parts, next) = readRelationName(tokens, startingAt: index + 1)
          if next < tokens.count, tokens[next] == .punctuation(40) {
            // Table function call after JOIN; advance to `(` so its args are inspected.
            index = next
          } else {
            recordRelation(parts, into: &analysis)
            index = next
          }
          continue
        }

        if expectingFromTableList, parenStack.count == fromListParenDepth, clauseTerminators.contains(w) {
          expectingFromTableList = false
          inFromAliasOrGap = false
          index += 1
          continue
        }
      }

      if expectingFromTableList, parenStack.count == fromListParenDepth, !inFromAliasOrGap {
        if case .word(let w) = token, fromClauseNonRelationKeywords.contains(w) {
          index += 1
          continue
        }
        if token.identifier != nil {
          let (parts, next) = readRelationName(tokens, startingAt: index)
          if next < tokens.count, tokens[next] == .punctuation(40) {
            // Function call in FROM clause (e.g. `FROM duckdb_tables()` or `FROM range(10)`).
            // Check schema-qualified introspection calls like `main.duckdb_tables()`.
            if let last = parts.last?.lowercased(),
              introspectionFunctions.contains(last) || last.hasPrefix("pragma_")
            {
              analysis.introspectionCalls.append(last)
            }
            inFromAliasOrGap = true
            index = next
          } else {
            recordRelation(parts, into: &analysis)
            inFromAliasOrGap = true
            index = next
          }
          continue
        }
      }

      index += 1
    }

    return analysis
  }

  private static func isTopLevelUpdate(_ tokens: [SQLLexer.Token], at index: Int) -> Bool {
    guard index > 0 else { return true }
    if isWord(at: tokens, index - 1, "do") { return false }
    if isWord(at: tokens, index - 1, "for") { return false }
    if isWord(at: tokens, index - 1, "on") { return false }
    return true
  }

  private static func isWord(at tokens: [SQLLexer.Token], _ index: Int, _ expected: String) -> Bool {
    guard index >= 0, index < tokens.count else { return false }
    if case .word(let w) = tokens[index] { return w == expected }
    return false
  }

  private static func collectCTENames(_ tokens: [SQLLexer.Token]) -> Set<String> {
    var names: Set<String> = []
    var i = 0
    while i < tokens.count {
      guard isWord(at: tokens, i, "with") else {
        i += 1
        continue
      }
      i += 1
      if isWord(at: tokens, i, "recursive") { i += 1 }
      while i < tokens.count {
        guard let cteName = tokens[i].identifier?.lowercased() else { break }
        i += 1
        // Skip optional column list: cte_name (c1, c2)
        if i < tokens.count, tokens[i] == .punctuation(40) {
          i = skipBalancedParens(tokens, from: i)
        }
        guard isWord(at: tokens, i, "as") else { break }
        i += 1
        // Skip optional MATERIALIZED / NOT MATERIALIZED
        if isWord(at: tokens, i, "not") { i += 1 }
        if isWord(at: tokens, i, "materialized") { i += 1 }
        guard i < tokens.count, tokens[i] == .punctuation(40) else { break }
        names.insert(cteName)
        i = skipBalancedParens(tokens, from: i)
        if i < tokens.count, tokens[i] == .punctuation(44) {
          i += 1
          continue
        }
        break
      }
    }
    return names
  }

  private static func skipBalancedParens(_ tokens: [SQLLexer.Token], from start: Int) -> Int {
    var depth = 0
    var i = start
    while i < tokens.count {
      if tokens[i] == .punctuation(40) {
        depth += 1
      } else if tokens[i] == .punctuation(41) {
        depth -= 1
        if depth == 0 { return i + 1 }
      }
      i += 1
    }
    return tokens.count
  }

  private static func readRelationName(
    _ tokens: [SQLLexer.Token],
    startingAt start: Int
  ) -> (parts: [String], nextIndex: Int) {
    var parts: [String] = []
    var i = start
    while i < tokens.count {
      guard let ident = tokens[i].identifier?.lowercased() else { break }
      parts.append(ident)
      i += 1
      if i < tokens.count, tokens[i] == .punctuation(46) {
        i += 1
      } else {
        break
      }
    }
    return (parts, i)
  }

  private static func recordRelation(_ parts: [String], into analysis: inout Analysis) {
    guard let ref = SQLRelationReference(parts: parts) else { return }
    // Skip references to CTE names (single-part identifier matching a declared CTE).
    if ref.catalog == nil, ref.schema == nil, analysis.cteNames.contains(ref.table) {
      return
    }
    analysis.relations.append(ref)
  }
}
