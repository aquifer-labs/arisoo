import ArisooCore
import ArisooEngine
import ArisooMCP
import ArisooOrchestrator
import ArisooSQL
import ArisooWeb
import Foundation

/// Live `ArisooMCPBackend` backed by `ArisooEngine`, `ArisooSQL`, and optional `Scheduler`.
struct LiveMCPBackend: ArisooMCPBackend {
  let config: ArisooConfig
  let tenant: TenantScope
  let executor: any QueryExecutor
  let scheduler: Scheduler?
  let catalogAlias: String
  let stateDir: String

  func catalog(
    schema: String?,
    search: String?,
    includeColumns: Bool,
    includeFreshness: Bool
  ) async throws -> String {
    let models = loadModelsSafe()
    let modelDocs = Dictionary(
      models.compactMap { m in m.doc.map { (m.name.lowercased(), $0) } },
      uniquingKeysWith: { first, _ in first }
    )
    var whereClauses = [
      "table_catalog = \(ArisooEngine.sqlSingleQuoted(catalogAlias))",
      "table_schema NOT LIKE 'sqlmesh__%'",
    ]
    if let schema, !schema.isEmpty {
      whereClauses.append("table_schema = \(ArisooEngine.sqlSingleQuoted(schema))")
    }
    let sql = """
      SELECT table_schema, table_name, table_type
      FROM information_schema.tables
      WHERE \(whereClauses.joined(separator: " AND "))
      ORDER BY table_schema, table_name
      """
    let table = try await executor.query(sql, budget: QueryBudget(maxRows: 500, maxBytes: 32_768, timeoutSeconds: 10))
    let needle = search?.lowercased()

    var columnMap: [String: [String]] = [:]
    if includeColumns {
      let colSQL = """
        SELECT table_schema, table_name, column_name, data_type
        FROM information_schema.columns
        WHERE \(whereClauses.joined(separator: " AND "))
        ORDER BY table_schema, table_name, ordinal_position
        """
      if let colTable = try? await executor.query(
        colSQL,
        budget: QueryBudget(maxRows: 5000, maxBytes: 262_144, timeoutSeconds: 10)
      ) {
        for row in colTable.rows where row.count >= 4 {
          let key = "\(row[0].textRepresentation).\(row[1].textRepresentation)"
          columnMap[key, default: []].append("\(row[2].textRepresentation):\(row[3].textRepresentation)")
        }
      }
    }

    var freshnessMap: [String: String] = [:]
    if includeFreshness, !models.isEmpty {
      if let statuses = try? await FreshnessChecker.check(models: models, executor: executor) {
        for item in statuses {
          freshnessMap[item.model.lowercased()] = item.isStale ? "stale" : "fresh"
        }
      }
    }

    var lines = ["catalog=\(catalogAlias) tenant=\(tenant.label)"]
    for row in table.rows where row.count >= 3 {
      let sName = row[0].textRepresentation
      let tName = row[1].textRepresentation
      let tType = row[2].textRepresentation == "VIEW" ? "V" : "T"
      let full = "\(sName).\(tName)"
      let doc = modelDocs[full.lowercased()] ?? ""
      if let needle, !needle.isEmpty {
        let matchesName = full.lowercased().contains(needle)
        let matchesDoc = doc.lowercased().contains(needle)
        let matchesCol = columnMap[full]?.contains { $0.lowercased().contains(needle) } ?? false
        if !matchesName && !matchesDoc && !matchesCol { continue }
      }
      var line = "\(full)\t\(tType)"
      if includeFreshness, let f = freshnessMap[full.lowercased()] {
        line += "\t\(f)"
      }
      if !doc.isEmpty {
        let shortDoc = doc.replacingOccurrences(of: "\n", with: " ").prefix(80)
        line += "\t#\(shortDoc)"
      }
      if includeColumns, let cols = columnMap[full], !cols.isEmpty {
        line += "\t[\(cols.prefix(20).joined(separator: ","))]"
      }
      lines.append(line)
      if lines.joined(separator: "\n").utf8.count > 14_000 {
        lines.append("... truncated=true hint=\"Filter with schema or search.\"")
        break
      }
    }
    return lines.joined(separator: "\n")
  }

  func freshness(onlyStale: Bool, domain: String?) async throws -> [FreshnessStatus] {
    let models = loadModelsSafe()
    var statuses = try await FreshnessChecker.check(models: models, executor: executor)
    if let domain, !domain.isEmpty {
      let prefix = domain.lowercased() + "."
      statuses = statuses.filter { $0.model.lowercased().hasPrefix(prefix) }
    }
    if onlyStale {
      statuses = statuses.filter(\.isStale)
    }
    return statuses
  }

  func lineage(model: String, direction: String) async throws -> JSONValue {
    let models = loadModelsSafe()
    let graph = try LineageGraph(models: models)
    let dir = LineageDirection(rawValue: direction) ?? .both
    return try JSONValue.from(graph.lineage(for: model, direction: dir))
  }

  func runs(job: String?, status: String?, limit: Int) async throws -> [JobRunRecord] {
    if let scheduler {
      return try await scheduler.recentRuns(
        jobID: job,
        status: status.flatMap(JobRunStatus.init(rawValue:)),
        limit: limit
      )
    }
    let ledgerPath = URL(fileURLWithPath: config.resolvedPath(stateDir))
      .appendingPathComponent("runs.sqlite3").path
    guard FileManager.default.fileExists(atPath: ledgerPath) else { return [] }
    let ledger = try RunLedger(path: ledgerPath)
    return try await ledger.recentRuns(
      jobID: job,
      status: status.flatMap(JobRunStatus.init(rawValue:)),
      limit: limit
    )
  }

  func sources() async throws -> [FederationSource] {
    config.sources
  }

  func proposeModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue {
    guard let modelKind = ModelKind(rawValue: kind) else {
      throw ArisooError.invalidConfig("Invalid model kind '\(kind)'.")
    }
    let spec = ModelSpec(name: name, kind: modelKind, scope: tenant, sqlBody: sql, doc: doc)
    let report = try await ModelRunner.proposeModel(
      model: spec,
      audits: loadAuditsSafe(),
      existingModels: loadModelsSafe(),
      executor: executor
    )
    return try JSONValue.from(report)
  }

  func applyModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue {
    guard let modelKind = ModelKind(rawValue: kind) else {
      throw ArisooError.invalidConfig("Invalid model kind '\(kind)'.")
    }
    let modelsDir = URL(fileURLWithPath: config.resolvedPath(config.lake.modelsDirectory))
    let parts = name.split(separator: ".").map(String.init)
    let targetDir = parts.count >= 2 ? modelsDir.appendingPathComponent(parts[0]) : modelsDir
    let fileName = (parts.last ?? name) + ".sql"
    let fileURL = targetDir.appendingPathComponent(fileName)
    let spec = ModelSpec(
      name: name,
      kind: modelKind,
      scope: tenant,
      sourcePath: fileURL.path,
      sqlBody: sql,
      doc: doc
    )
    let audits = loadAuditsSafe()
    let proposal = try await ModelRunner.proposeModel(
      model: spec,
      audits: audits,
      existingModels: loadModelsSafe(),
      executor: executor
    )
    guard proposal.auditResults.allSatisfy(\.passed) else {
      throw ArisooError.executionFailed("Proposal failed audits; refusing to apply '\(name)'.")
    }
    try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
    try SQLModelParser.formatModelFile(spec).write(to: fileURL, atomically: true, encoding: .utf8)
    let allModels = loadModelsSafe()
    let outcomes = try await ModelRunner.apply(
      models: allModels,
      audits: audits,
      executor: executor,
      onlyModels: [name]
    )
    return try JSONValue.from(outcomes)
  }

  func triggerJob(jobID: String) async throws -> JobRunRecord {
    guard let scheduler else {
      throw ArisooError.executionFailed("Scheduler is not running in standalone MCP mode.")
    }
    return try await scheduler.trigger(jobID: jobID, trigger: "mcp")
  }

  private func loadModelsSafe() -> [ModelSpec] {
    (try? SQLModelParser.loadModels(from: config.resolvedPath(config.lake.modelsDirectory))) ?? []
  }

  private func loadAuditsSafe() -> [AuditSpec] {
    (try? SQLModelParser.loadAudits(from: config.resolvedPath(config.lake.auditsDirectory))) ?? []
  }
}

/// Live `ArisooWebBackend` backed by `ArisooEngine`, `ArisooSQL`, and `Scheduler`.
struct LiveWebBackend: ArisooWebBackend {
  let config: ArisooConfig
  let executor: any QueryExecutor
  let scheduler: Scheduler?

  var projectName: String { config.projectName }

  func health() async -> JSONValue {
    let memMB = MemoryHeadroom.availableMemoryMB()
    let models = loadModelsSafe()
    return .object([
      "status": .string("ok"),
      "project": .string(config.projectName),
      "available_memory_mb": .integer(Int64(memMB)),
      "models_count": .integer(Int64(models.count)),
      "jobs_count": .integer(Int64(config.jobs.count)),
      "tenants_count": .integer(Int64(config.tenants.count)),
    ])
  }

  func listJobs() async -> [JobSpec] {
    if let scheduler {
      return await scheduler.listJobs()
    }
    return config.jobs
  }

  func recentRuns(limit: Int) async throws -> [JobRunRecord] {
    if let scheduler {
      return try await scheduler.recentRuns(limit: limit)
    }
    let ledgerPath = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
      .appendingPathComponent("runs.sqlite3").path
    guard FileManager.default.fileExists(atPath: ledgerPath) else { return [] }
    let ledger = try RunLedger(path: ledgerPath)
    return try await ledger.recentRuns(limit: limit)
  }

  func triggerJob(id: String) async throws -> JobRunRecord {
    guard let scheduler else {
      throw ArisooError.executionFailed("Scheduler is not running in standalone UI mode.")
    }
    return try await scheduler.trigger(jobID: id, trigger: "web")
  }

  func listModels() async -> [ModelSpec] {
    loadModelsSafe()
  }

  func lineageGraph() async -> JSONValue {
    let models = loadModelsSafe()
    guard let graph = try? LineageGraph(models: models) else {
      return .object(["nodes": .array([]), "edges": .array([])])
    }
    let nodes = models.map { JSONValue.string($0.name) }
    var edges: [JSONValue] = []
    for model in models {
      for up in graph.upstream(of: model.name) {
        edges.append(.object(["from": .string(up), "to": .string(model.name)]))
      }
    }
    return .object(["nodes": .array(nodes), "edges": .array(edges)])
  }

  func freshness() async throws -> [FreshnessStatus] {
    try await FreshnessChecker.check(models: loadModelsSafe(), executor: executor)
  }

  func listTenants() async -> [String] {
    ["shared"] + config.tenants.keys.sorted()
  }

  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    try SQLReadOnlyGuard.validate(sql)
    let budget = QueryBudget.clampedMCP(maxRows: maxRows, maxBytes: 65_536, timeoutSeconds: 15)
    return try await executor.query(sql, budget: budget)
  }

  private func loadModelsSafe() -> [ModelSpec] {
    (try? SQLModelParser.loadModels(from: config.resolvedPath(config.lake.modelsDirectory))) ?? []
  }
}
