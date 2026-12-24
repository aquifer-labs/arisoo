import ArisooCore
import Foundation

/// Output of lowering YQL/dbt/SQLMesh conveniences into native DuckDB SQL.
public struct CompiledSQL: Sendable, Equatable {
  public let sql: String
  public let usedFeatures: [String]
  public let references: [String]

  public init(sql: String, usedFeatures: [String] = [], references: [String] = []) {
    self.sql = sql
    self.usedFeatures = usedFeatures
    self.references = references
  }
}

/// Compiles YQL-inspired named expressions, `DECLARE`, `DEFINE SUBQUERY`, `WITHOUT`,
/// and dbt-style `ref()` / `source()` into native DuckDB SQL while leaving plain DuckDB
/// statements untouched.
public enum ArisooSQLCompiler {
  private struct SubqueryMacro {
    let params: [String]
    let body: String
  }

  /// Compiles ArisooSQL extensions into a single executable DuckDB SQL statement.
  public static func compile(
    _ input: String,
    params: [String: String] = [:],
    catalogPrefix: String? = nil
  ) throws -> CompiledSQL {
    let trimmed = trimmedSQL(input)
    guard !trimmed.isEmpty else {
      return CompiledSQL(sql: "")
    }

    let quickLower = trimmed.lowercased()
    let mightUseExtensions = quickLower.contains("$")
      || quickLower.contains("declare ")
      || quickLower.contains("define ")
      || quickLower.contains("without")
      || quickLower.contains("ref(")
      || quickLower.contains("source(")
    if !mightUseExtensions {
      return CompiledSQL(sql: trimmed)
    }

    var features: Set<String> = []
    var references: Set<String> = []
    var declaredScalars: [String: String] = [:]
    var queryBindings: [(name: String, sql: String)] = []
    var macros: [String: SubqueryMacro] = [:]
    var finalStatements: [String] = []

    let statements = splitTopLevelStatements(trimmed)
    for rawStmt in statements {
      let stmt = trimmedSQL(rawStmt)
      if stmt.isEmpty { continue }

      if let macro = try parseDefineSubquery(stmt) {
        macros[macro.name.lowercased()] = macro.macro
        features.insert("define_subquery")
        continue
      }

      if let decl = try parseDeclare(stmt, params: params) {
        declaredScalars[decl.name.lowercased()] = decl.valueSQL
        features.insert("declare")
        continue
      }

      if let binding = try parseNamedExpression(stmt) {
        let lowerName = binding.name.lowercased()
        let isQuery = startsWithQueryKeyword(binding.expr)
          || binding.expr.hasPrefix("(")
            && startsWithQueryKeyword(stripOuterParens(binding.expr))
        if isQuery {
          let rawBody = binding.expr.hasPrefix("(") && hasSingleOuterParens(binding.expr)
            ? trimmedSQL(stripOuterParens(binding.expr))
            : binding.expr
          let expanded = try rewriteExpression(
            rawBody,
            macros: macros,
            scalars: declaredScalars,
            queryNames: Set(queryBindings.map { $0.name.lowercased() }),
            catalogPrefix: catalogPrefix,
            features: &features,
            references: &references
          )
          queryBindings.append((name: binding.name, sql: expanded))
          features.insert("named_query")
        } else {
          let expanded = try rewriteExpression(
            binding.expr,
            macros: macros,
            scalars: declaredScalars,
            queryNames: Set(queryBindings.map { $0.name.lowercased() }),
            catalogPrefix: catalogPrefix,
            features: &features,
            references: &references
          )
          declaredScalars[lowerName] = expanded
          features.insert("named_scalar")
        }
        continue
      }

      let rewritten = try rewriteExpression(
        stmt,
        macros: macros,
        scalars: declaredScalars,
        queryNames: Set(queryBindings.map { $0.name.lowercased() }),
        catalogPrefix: catalogPrefix,
        features: &features,
        references: &references
      )
      finalStatements.append(rewritten)
    }

    if finalStatements.isEmpty {
      if let last = queryBindings.popLast() {
        finalStatements = [last.sql]
      } else {
        throw ArisooError.invalidSQL("ArisooSQL script contains no executable query.")
      }
    }

    let body = finalStatements.joined(separator: ";\n")
    let combined: String
    if queryBindings.isEmpty {
      combined = body
    } else {
      let ctes = queryBindings.map { "\($0.name) AS (\n\($0.sql)\n)" }.joined(separator: ",\n")
      if let withRange = leadingWithKeywordRange(in: body) {
        let afterWith = trimmedSQL(String(body[withRange.upperBound...]))
        if afterWith.uppercased().hasPrefix("RECURSIVE ") {
          let rest = trimmedSQL(String(afterWith.dropFirst("RECURSIVE ".count)))
          combined = "WITH RECURSIVE \(ctes),\n\(rest)"
        } else {
          combined = "WITH \(ctes),\n\(afterWith)"
        }
      } else {
        combined = "WITH \(ctes)\n\(body)"
      }
    }

    if features.isEmpty {
      return CompiledSQL(sql: trimmed)
    }
    return CompiledSQL(
      sql: combined,
      usedFeatures: features.sorted(),
      references: references.sorted()
    )
  }

  /// Formats executable SQL for review and qualifies two-part relations when a catalog is given.
  public static func format(_ sql: String, catalogPrefix: String? = nil) -> String {
    let source = trimmedSQL(sql)
    let tokens = SQLSyntax.tokens(source, includingComments: true)
    guard !tokens.isEmpty, !tokens.contains(where: { $0.kind == .invalid }) else { return source }
    var output = ""
    var depth = 0
    var prior: SQLToken?
    var previousWord = ""
    var projectionDepth: Int?
    for (index, token) in tokens.enumerated() {
      let next = index + 1 < tokens.count ? tokens[index + 1] : nil
      let closes = token.isSymbol(")")
      if closes { depth = max(0, depth - 1) }
      let raw = String(source[token.range])
      let word = token.kind == .word ? token.value.uppercased() : ""
      let keyword = formatKeywords.contains(word)
        && prior?.isSymbol(".") != true && next?.isSymbol(".") != true
      let rawGap = prior.map { source[$0.range.upperBound..<token.range.lowerBound] }
      let lineBreak = prior?.kind == .comment && prior?.value.hasPrefix("--") == true
        || keyword && formatClauses.contains(word)
          && !["LEFT", "RIGHT", "FULL", "INNER", "OUTER", "CROSS", "SEMI", "ANTI"].contains(previousWord)
        || prior?.isSymbol(",") == true && projectionDepth == depth
        || prior?.isSymbol(";") == true
      if prior != nil, lineBreak {
        let indent = depth + (prior?.isSymbol(",") == true && projectionDepth == depth ? 1 : 0)
        output += "\n" + String(repeating: "  ", count: indent)
      } else if let rawGap, !rawGap.isEmpty {
        output += " "
      }
      if let catalogPrefix, previousWord == "FROM" || previousWord == "JOIN",
        token.isIdentifier, next?.isSymbol(".") == true,
        index + 2 < tokens.count, tokens[index + 2].isIdentifier,
        index + 3 >= tokens.count
          || (!tokens[index + 3].isSymbol(".") && !tokens[index + 3].isSymbol("("))
      {
        output += "\"\(catalogPrefix.replacing("\"", with: "\"\""))\"."
      }
      output += keyword ? word : raw
      if keyword && word == "SELECT" { projectionDepth = depth }
      if (keyword && formatClauses.contains(word) && word != "SELECT") || closes {
        if let active = projectionDepth, active >= depth { projectionDepth = nil }
      }
      if token.isSymbol("(") { depth += 1 }
      previousWord = word
      prior = token
    }
    return output
  }

  /// Refuses volatile expressions in registered deterministic metric queries.
  public static func validateDeterministicMetric(_ sql: String) throws {
    let volatile: Set<String> = [
      "random", "uuid", "uuidv4", "uuidv7", "gen_random_uuid", "current_date", "current_time",
      "current_timestamp", "localtimestamp", "localtime", "now", "today", "get_current_timestamp",
      "transaction_timestamp", "nextval", "currval", "current_query", "current_setting", "setseed",
    ]
    let tokens = SQLSyntax.tokens(sql)
    guard !tokens.contains(where: { $0.isIdentifier && volatile.contains($0.value.lowercased()) })
    else { throw ArisooError.invalidSQL("Metric SQL must use explicit inputs for volatile values.") }
  }

  private static let formatClauses: Set<String> = [
    "SELECT", "FROM", "WHERE", "JOIN", "GROUP", "HAVING", "QUALIFY", "ORDER", "LIMIT", "OFFSET",
    "UNION", "INTERSECT", "EXCEPT", "WITH",
  ]
  private static let formatKeywords = formatClauses.union([
    "ALL", "AND", "AS", "ASC", "BETWEEN", "BY", "CASE", "CROSS", "DESC", "DISTINCT",
    "ELSE", "END", "EXISTS", "FALSE", "FILTER", "FULL", "IN", "INNER", "IS", "LEFT", "LIKE",
    "ILIKE", "NOT", "NULL", "NULLS", "ON", "OR", "OUTER", "OVER", "PARTITION", "RECURSIVE",
    "RIGHT", "THEN", "TRUE", "USING", "VALUES", "WHEN",
  ])

  // MARK: - Top-level statement parsing

  private static func splitTopLevelStatements(_ sql: String) -> [String] {
    let tokens = SQLSyntax.tokens(sql)
    var parts: [String] = []
    var start = sql.startIndex
    var depth = 0
    var inDefine = false
    for (index, token) in tokens.enumerated() {
      if token.isWord("DEFINE"), index + 1 < tokens.count, tokens[index + 1].isWord("SUBQUERY") {
        inDefine = true
      } else if inDefine, token.isWord("END"),
        index + 1 < tokens.count, tokens[index + 1].isWord("DEFINE")
      {
        inDefine = false
      } else if token.isSymbol("(") {
        depth += 1
      } else if token.isSymbol(")") {
        depth = max(0, depth - 1)
      } else if token.isSymbol(";"), depth == 0, !inDefine {
        parts.append(String(sql[start..<token.range.lowerBound]))
        start = token.range.upperBound
      }
    }
    if start < sql.endIndex {
      parts.append(String(sql[start...]))
    }
    return parts
  }

  private static func parseDeclare(
    _ stmt: String,
    params: [String: String]
  ) throws -> (name: String, valueSQL: String)? {
    let tokens = SQLSyntax.tokens(stmt)
    guard tokens.count >= 4, tokens[0].isWord("DECLARE"),
      tokens[1].isSymbol("$"), tokens[2].kind == .word
    else { return nil }
    let name = tokens[2].value
    guard tokens.indices.contains(3), tokens[3].isWord("AS") else {
      throw ArisooError.invalidSQL("Expected 'AS <type>' in DECLARE $\(name).")
    }
    let eqIndex = tokens.dropFirst(4).firstIndex { $0.isSymbol("=") }
    let typeEnd = eqIndex ?? tokens.endIndex
    let typeTokens = tokens[4..<typeEnd]
    let typeName = typeTokens.map(\.value).joined(separator: " ").uppercased()
    guard !typeName.isEmpty else {
      throw ArisooError.invalidSQL("Missing type in DECLARE $\(name).")
    }

    if let provided = params[name] ?? params["$\(name)"] ?? params[name.lowercased()] {
      return (name, formatTypedLiteral(provided, typeName: typeName))
    }
    if let eqIndex, eqIndex + 1 < tokens.count {
      let defaultStart = tokens[eqIndex + 1].range.lowerBound
      return (name, trimmedSQL(String(stmt[defaultStart...])))
    }
    throw ArisooError.invalidSQL("Missing required parameter '$\(name)' (\(typeName)).")
  }

  private static func formatTypedLiteral(_ raw: String, typeName: String) -> String {
    let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if typeName.contains("INT") || typeName.contains("DOUBLE")
      || typeName.contains("FLOAT") || typeName.contains("DECIMAL")
      || typeName.contains("NUMERIC") || typeName.contains("BOOL")
    {
      if Double(clean) != nil || ["true", "false"].contains(clean.lowercased()) {
        return clean
      }
    }
    if typeName.contains("TIMESTAMP") {
      return "TIMESTAMPTZ \(SQLSyntax.literal(clean))"
    }
    if typeName.contains("DATE") {
      return "DATE \(SQLSyntax.literal(clean))"
    }
    return SQLSyntax.literal(clean)
  }

  private static func parseDefineSubquery(
    _ stmt: String
  ) throws -> (name: String, macro: SubqueryMacro)? {
    let tokens = SQLSyntax.tokens(stmt)
    guard tokens.count >= 6,
      tokens[0].isWord("DEFINE"),
      tokens[1].isWord("SUBQUERY"),
      tokens[2].isSymbol("$"),
      tokens[3].kind == .word
    else { return nil }
    let name = tokens[3].value
    guard tokens.indices.contains(4),
      let closeParen = SQLSyntax.closingParenthesis(in: tokens, at: 4)
    else {
      throw ArisooError.invalidSQL("Malformed parameter list in DEFINE SUBQUERY $\(name).")
    }
    var paramNames: [String] = []
    for part in SQLSyntax.commaSeparated(tokens[5..<closeParen]) {
      if part.count == 2, part[part.startIndex].isSymbol("$"),
        part[part.startIndex + 1].kind == .word
      {
        paramNames.append(part[part.startIndex + 1].value.lowercased())
      } else if part.count == 1, part[part.startIndex].kind == .word {
        paramNames.append(part[part.startIndex].value.lowercased())
      } else {
        throw ArisooError.invalidSQL("Invalid parameter in DEFINE SUBQUERY $\(name).")
      }
    }
    guard closeParen + 1 < tokens.count, tokens[closeParen + 1].isWord("AS") else {
      throw ArisooError.invalidSQL("Expected AS in DEFINE SUBQUERY $\(name).")
    }
    guard tokens.count >= 2,
      tokens[tokens.count - 2].isWord("END"),
      tokens[tokens.count - 1].isWord("DEFINE")
    else {
      throw ArisooError.invalidSQL("Expected END DEFINE closing DEFINE SUBQUERY $\(name).")
    }
    let bodyStart = tokens[closeParen + 1].range.upperBound
    let bodyEnd = tokens[tokens.count - 2].range.lowerBound
    let body = trimmedSQL(String(stmt[bodyStart..<bodyEnd]))
    return (name, SubqueryMacro(params: paramNames, body: body))
  }

  private static func parseNamedExpression(_ stmt: String) throws -> (name: String, expr: String)? {
    let tokens = SQLSyntax.tokens(stmt)
    guard tokens.count >= 4,
      tokens[0].isSymbol("$"),
      tokens[1].kind == .word,
      tokens[2].isSymbol("=")
    else { return nil }
    let name = tokens[1].value
    let expr = trimmedSQL(String(stmt[tokens[2].range.upperBound...]))
    guard !expr.isEmpty else {
      throw ArisooError.invalidSQL("Empty right-hand side for named expression '$\(name)'.")
    }
    return (name, expr)
  }

  // MARK: - Expression rewriting

  private static func rewriteExpression(
    _ sql: String,
    macros: [String: SubqueryMacro],
    scalars: [String: String],
    queryNames: Set<String>,
    catalogPrefix: String?,
    features: inout Set<String>,
    references: inout Set<String>,
    depth: Int = 0
  ) throws -> String {
    guard depth < 8 else {
      throw ArisooError.invalidSQL("Subquery macro expansion exceeded maximum depth.")
    }
    let tokens = SQLSyntax.tokens(sql)
    var out = ""
    var cursor = sql.startIndex
    var index = 0

    while index < tokens.count {
      let token = tokens[index]

      // Rewrite YQL `WITHOUT (...)` or `WITHOUT col` -> DuckDB `EXCLUDE (...)`
      if token.isWord("WITHOUT") {
        let next = index + 1 < tokens.count ? tokens[index + 1] : nil
        let afterNext = index + 2 < tokens.count ? tokens[index + 2] : nil
        let isTimeZone = next?.isWord("TIME") == true && afterNext?.isWord("ZONE") == true
        if !isTimeZone, let next {
          out += sql[cursor..<token.range.lowerBound]
          if next.isSymbol("("), let close = SQLSyntax.closingParenthesis(in: tokens, at: index + 1) {
            out += "EXCLUDE \(sql[next.range.lowerBound..<tokens[close].range.upperBound])"
            cursor = tokens[close].range.upperBound
            index = close + 1
            features.insert("without_exclude")
            continue
          } else if next.isIdentifier {
            out += "EXCLUDE (\(sql[next.range]))"
            cursor = next.range.upperBound
            index += 2
            features.insert("without_exclude")
            continue
          }
        }
      }

      // Rewrite `ref('schema.model')` and `source('schema', 'table')`
      if (token.isWord("REF") || token.isWord("SOURCE")),
        index + 1 < tokens.count,
        tokens[index + 1].isSymbol("("),
        let close = SQLSyntax.closingParenthesis(in: tokens, at: index + 1)
      {
        let args = SQLSyntax.commaSeparated(tokens[(index + 2)..<close])
        if token.isWord("REF"), args.count == 1,
          let first = args[0].first, args[0].count == 1, first.kind == .string
        {
          let parts = try SQLSyntax.modelParts(first.value, catalogPrefix: catalogPrefix)
          let quoted = try parts.map(SQLSyntax.identifier).joined(separator: ".")
          references.insert(first.value.lowercased())
          out += sql[cursor..<token.range.lowerBound] + quoted
          cursor = tokens[close].range.upperBound
          index = close + 1
          features.insert("ref")
          continue
        }
        if token.isWord("SOURCE"), args.count == 2,
          let schema = args[0].first, args[0].count == 1, schema.kind == .string,
          let table = args[1].first, args[1].count == 1, table.kind == .string
        {
          let raw = "\(schema.value).\(table.value)"
          let quoted = "\(try SQLSyntax.identifier(schema.value)).\(try SQLSyntax.identifier(table.value))"
          references.insert(raw.lowercased())
          out += sql[cursor..<token.range.lowerBound] + quoted
          cursor = tokens[close].range.upperBound
          index = close + 1
          features.insert("source")
          continue
        }
      }

      // Rewrite `$macro(...)`, `$named_query`, or `$scalar`
      if token.isSymbol("$"), index + 1 < tokens.count, tokens[index + 1].kind == .word {
        let name = tokens[index + 1].value
        let lower = name.lowercased()

        if let macro = macros[lower],
          index + 2 < tokens.count,
          tokens[index + 2].isSymbol("("),
          let close = SQLSyntax.closingParenthesis(in: tokens, at: index + 2)
        {
          let callArgs = SQLSyntax.commaSeparated(tokens[(index + 3)..<close]).map { slice -> String in
            guard let first = slice.first, let last = slice.last else { return "" }
            return trimmedSQL(String(sql[first.range.lowerBound..<last.range.upperBound]))
          }
          guard callArgs.count == macro.params.count else {
            throw ArisooError.invalidSQL(
              "Subquery macro $\(name) expects \(macro.params.count) argument(s), got \(callArgs.count)."
            )
          }
          var macroScalars = scalars
          for (pName, argSQL) in zip(macro.params, callArgs) {
            macroScalars[pName] = argSQL
          }
          let expanded = try rewriteExpression(
            macro.body,
            macros: macros,
            scalars: macroScalars,
            queryNames: queryNames,
            catalogPrefix: catalogPrefix,
            features: &features,
            references: &references,
            depth: depth + 1
          )
          out += sql[cursor..<token.range.lowerBound] + "(\(expanded))"
          cursor = tokens[close].range.upperBound
          index = close + 1
          features.insert("define_subquery")
          continue
        }

        if queryNames.contains(lower) {
          out += sql[cursor..<token.range.lowerBound] + name
          cursor = tokens[index + 1].range.upperBound
          index += 2
          features.insert("named_query")
          continue
        }

        if let scalarValue = scalars[lower] {
          out += sql[cursor..<token.range.lowerBound] + scalarValue
          cursor = tokens[index + 1].range.upperBound
          index += 2
          continue
        }
      }

      index += 1
    }

    out += sql[cursor...]
    return out
  }

  private static func startsWithQueryKeyword(_ expr: String) -> Bool {
    guard let first = SQLSyntax.tokens(expr).first else { return false }
    return ["SELECT", "WITH", "FROM", "VALUES"].contains(where: first.isWord)
  }

  private static func hasSingleOuterParens(_ expr: String) -> Bool {
    let tokens = SQLSyntax.tokens(expr)
    guard tokens.first?.isSymbol("(") == true,
      let close = SQLSyntax.closingParenthesis(in: tokens, at: 0)
    else { return false }
    return close == tokens.count - 1
  }

  private static func stripOuterParens(_ expr: String) -> String {
    guard expr.hasPrefix("("), expr.hasSuffix(")"), expr.count >= 2 else { return expr }
    return String(expr.dropFirst().dropLast())
  }

  private static func leadingWithKeywordRange(in sql: String) -> Range<String.Index>? {
    guard let first = SQLSyntax.tokens(sql).first, first.isWord("WITH") else { return nil }
    return first.range
  }
}
