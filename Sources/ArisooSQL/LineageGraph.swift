import ArisooCore

/// Direction of traversal from a model.
public enum LineageDirection: String, Sendable, Codable {
  case upstream
  case downstream
  case both
}

/// Dependency graph of managed models and the external relations they reference.
public struct LineageGraph: Sendable {
  private let models: [String: ModelSpec]
  private let inputs: [String: Set<String>]
  private let consumers: [String: Set<String>]

  /// Builds case-insensitive model edges from declared dependencies and SQL relation references.
  public init(models: [ModelSpec]) throws {
    var definitions: [String: ModelSpec] = [:]
    for model in models {
      _ = try SQLSyntax.qualifiedName(model.name)
      guard definitions.updateValue(model, forKey: model.name.lowercased()) == nil else {
        throw ArisooError.invalidConfig("Duplicate model '\(model.name)'.")
      }
    }

    var upstream: [String: Set<String>] = [:]
    var downstream: [String: Set<String>] = [:]
    for model in models {
      let name = model.name.lowercased()
      let references = Self.extractReferences(from: model.sqlBody) + model.dependencies
      for reference in references {
        let key = reference.lowercased()
        let suffix = key.split(separator: ".").suffix(2).joined(separator: ".")
        let resolved = definitions[key] != nil || definitions[suffix] == nil ? key : suffix
        upstream[name, default: []].insert(resolved)
        downstream[resolved, default: []].insert(name)
      }
    }
    self.models = definitions
    inputs = upstream
    consumers = downstream
  }

  /// Finds schema-qualified relations in FROM and JOIN clauses, including nested queries.
  /// Unqualified CTE names and table functions do not introduce relation edges.
  public static func extractReferences(from sql: String) -> [String] {
    let compiled = (try? ArisooSQLCompiler.compile(sql))
    let source = compiled?.sql ?? sql
    let tokens = SQLSyntax.tokens(source)
    enum Clause {
      case other, query, from
    }
    var clauses: [Clause] = [.other]
    var references: Set<String> = Set(compiled?.references ?? [])
    var index = 0

    while index < tokens.count {
      let token = tokens[index]
      let previous = index > 0 ? tokens[index - 1] : nil
      let level = clauses.count - 1
      if token.isSymbol("(") {
        clauses.append(.other)
      } else if token.isSymbol(")") {
        if clauses.count > 1 { clauses.removeLast() }
      } else if token.isWord("SELECT") || token.isWord("WITH") {
        clauses[level] = .query
      } else if token.kind == .word, [
        "WHERE", "GROUP", "HAVING", "QUALIFY", "WINDOW", "ORDER", "LIMIT", "OFFSET", "UNION",
        "EXCEPT", "INTERSECT", "RETURNING",
      ].contains(token.value.uppercased()) {
        clauses[level] = .query
      } else {
        let startsFrom = token.isWord("FROM") && previous?.isWord("DISTINCT") != true
          && (clauses[level] != .other || previous == nil || previous?.isSymbol("(") == true)
        let startsRelation = startsFrom
          || (clauses[level] == .from && (token.isWord("JOIN") || token.isSymbol(",")))
        if startsRelation {
          clauses[level] = .from
          var next = index + 1
          if next < tokens.count, tokens[next].isWord("LATERAL") { next += 1 }
          var parts: [String] = []
          while next < tokens.count, tokens[next].isIdentifier {
            parts.append(tokens[next].value)
            next += 1
            guard next + 1 < tokens.count, tokens[next].isSymbol("."),
              tokens[next + 1].isIdentifier
            else { break }
            next += 1
          }
          if parts.count >= 2, next == tokens.count || !tokens[next].isSymbol("(") {
            references.insert(parts.joined(separator: ".").lowercased())
          }
          if !parts.isEmpty { index = next - 1 }
        }
      }
      index += 1
    }
    return references.sorted()
  }

  /// Orders managed models with dependencies first. Cycles throw invalidConfig.
  public func topologicalOrder() throws -> [ModelSpec] {
    var pending: [String: Int] = [:]
    for key in models.keys {
      pending[key] = inputs[key, default: []].count { models[$0] != nil }
    }
    var ready = pending.keys.filter { pending[$0] == 0 }.sorted()
    var index = 0
    var order: [ModelSpec] = []
    while index < ready.count {
      let key = ready[index]
      index += 1
      if let model = models[key] { order.append(model) }
      for dependent in consumers[key, default: []].sorted() {
        pending[dependent, default: 0] -= 1
        if pending[dependent] == 0 { ready.append(dependent) }
      }
    }
    guard order.count == models.count else {
      let blocked = pending.keys.filter { pending[$0, default: 0] > 0 }.sorted()
      throw ArisooError.invalidConfig(
        "Model dependency cycle blocks: \(blocked.joined(separator: ", ")).")
    }
    return order
  }

  /// Returns the immediate dependencies of a model in name order.
  public func upstream(of model: String) -> [String] {
    inputs[model.lowercased(), default: []].sorted().map(displayName)
  }

  /// Returns the immediate consumers of a model or external relation in name order.
  public func downstream(of model: String) -> [String] {
    consumers[model.lowercased(), default: []].sorted().map(displayName)
  }

  /// Returns the selected subgraph as dependency-to-consumer adjacency lists.
  public func lineage(
    for model: String,
    direction: LineageDirection = .both
  ) -> [String: [String]] {
    let name = model.lowercased()
    guard models[name] != nil || consumers[name] != nil else { return [:] }
    var nodes: Set<String> = [name]
    if direction != .downstream { nodes.formUnion(reachable(from: name, through: inputs)) }
    if direction != .upstream { nodes.formUnion(reachable(from: name, through: consumers)) }
    return Dictionary(uniqueKeysWithValues: nodes.map { key in
      let adjacent = consumers[key, default: []].intersection(nodes).sorted().map(displayName)
      return (displayName(key), adjacent)
    })
  }

  private func displayName(_ name: String) -> String {
    models[name]?.name ?? name
  }

  private func reachable(from root: String, through edges: [String: Set<String>]) -> Set<String> {
    var visited: Set<String> = []
    var pending = [root]
    while let name = pending.popLast() {
      if visited.insert(name).inserted { pending.append(contentsOf: edges[name, default: []]) }
    }
    return visited
  }
}
