import ArisooCore
import ArisooEngine
import ArisooMCP
import ArisooOrchestrator
import ArisooPolyglot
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
    let sharedAllowed: [String]
    if case .tenant(let tid) = tenant {
      sharedAllowed = (config.tenants[tid]?.sharedAllowedSchemas ?? [])
        .map { $0.lowercased() }.filter { !$0.isEmpty }
    } else {
      sharedAllowed = []
    }
    let sharedAlias = config.lake.alias
    var catalogCond: String
    if !sharedAllowed.isEmpty {
      let quotedSchemas = sharedAllowed.map(ArisooEngine.sqlSingleQuoted).joined(separator: ", ")
      catalogCond =
        "(lower(table_catalog) = \(ArisooEngine.sqlSingleQuoted(catalogAlias.lowercased()))"
        + " OR (lower(table_catalog) = \(ArisooEngine.sqlSingleQuoted(sharedAlias.lowercased()))"
        + " AND lower(table_schema) IN (\(quotedSchemas))))"
    } else {
      catalogCond = "table_catalog = \(ArisooEngine.sqlSingleQuoted(catalogAlias))"
    }
    var whereClauses = [
      catalogCond,
      "table_schema NOT LIKE 'sqlmesh__%'",
    ]
    if let schema, !schema.isEmpty {
      whereClauses.append("lower(table_schema) = \(ArisooEngine.sqlSingleQuoted(schema.lowercased()))")
    }
    let sql = """
      SELECT table_catalog, table_schema, table_name, table_type
      FROM information_schema.tables
      WHERE \(whereClauses.joined(separator: " AND "))
      ORDER BY table_catalog, table_schema, table_name
      """
    let table = try await executor.query(sql, budget: QueryBudget(maxRows: 500, maxBytes: 32_768, timeoutSeconds: 10))
    let needle = search?.lowercased()

    var columnMap: [String: [String]] = [:]
    if includeColumns {
      let colSQL = """
        SELECT table_catalog, table_schema, table_name, column_name, data_type
        FROM information_schema.columns
        WHERE \(whereClauses.joined(separator: " AND "))
        ORDER BY table_catalog, table_schema, table_name, ordinal_position
        """
      if let colTable = try? await executor.query(
        colSQL,
        budget: QueryBudget(maxRows: 5000, maxBytes: 262_144, timeoutSeconds: 10)
      ) {
        for row in colTable.rows where row.count >= 5 {
          let key = "\(row[0].textRepresentation).\(row[1].textRepresentation).\(row[2].textRepresentation)"
          columnMap[key, default: []].append("\(row[3].textRepresentation):\(row[4].textRepresentation)")
        }
      }
    }

    var freshnessMap: [String: String] = [:]
    if includeFreshness, !models.isEmpty {
      if let statuses = try? await checkFreshnessWithTableFallback(
        models: models, config: config, executor: executor
      ) {
        for item in statuses {
          freshnessMap[item.model.lowercased()] = item.isStale ? "stale" : "fresh"
        }
      }
    }

    var lines = ["catalog=\(catalogAlias) tenant=\(tenant.label)"]
    if !sharedAllowed.isEmpty {
      lines[0] += " shared_schemas=\(sharedAllowed.joined(separator: ","))"
    }
    for row in table.rows where row.count >= 4 {
      let cName = row[0].textRepresentation
      let sName = row[1].textRepresentation
      let tName = row[2].textRepresentation
      let tType = row[3].textRepresentation == "VIEW" ? "V" : "T"
      let shortName = "\(sName).\(tName)"
      let colKey = "\(cName).\(shortName)"
      let display = cName.lowercased() == catalogAlias.lowercased() ? shortName : "\(cName).\(shortName)"
      let doc = modelDocs[shortName.lowercased()] ?? ""
      if let needle, !needle.isEmpty {
        let matchesName = display.lowercased().contains(needle)
        let matchesDoc = doc.lowercased().contains(needle)
        let matchesCol = columnMap[colKey]?.contains { $0.lowercased().contains(needle) } ?? false
        if !matchesName && !matchesDoc && !matchesCol { continue }
      }
      var line = "\(display)\t\(tType)"
      if includeFreshness, let f = freshnessMap[shortName.lowercased()] {
        line += "\t\(f)"
      }
      if !doc.isEmpty {
        let shortDoc = doc.replacingOccurrences(of: "\n", with: " ").prefix(80)
        line += "\t#\(shortDoc)"
      }
      if includeColumns, let cols = columnMap[colKey], !cols.isEmpty {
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
    var statuses = try await checkFreshnessWithTableFallback(
      models: models, config: config, executor: executor
    )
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
      "version": .string(ArisooVersion.current),
      "project": .string(config.projectName),
      "storage_engine": .string(config.lake.engine.rawValue),
      "catalog_alias": .string(config.lake.alias),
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
    try await recentRuns(jobID: nil, status: nil, limit: limit)
  }

  func recentRuns(jobID: String?, status: String?, limit: Int) async throws -> [JobRunRecord] {
    let parsedStatus = status.flatMap(JobRunStatus.init(rawValue:))
    if let scheduler {
      return try await scheduler.recentRuns(jobID: jobID, status: parsedStatus, limit: limit)
    }
    let ledgerPath = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
      .appendingPathComponent("runs.sqlite3").path
    guard FileManager.default.fileExists(atPath: ledgerPath) else { return [] }
    let ledger = try RunLedger(path: ledgerPath)
    return try await ledger.recentRuns(jobID: jobID, status: parsedStatus, limit: limit)
  }

  func triggerJob(id: String) async throws -> JobRunRecord {
    try await triggerJob(id: id, params: [:])
  }

  func triggerJob(id: String, params: [String: String]) async throws -> JobRunRecord {
    guard let scheduler else {
      throw ArisooError.executionFailed("Scheduler is not running in standalone UI mode.")
    }
    return try await scheduler.trigger(jobID: id, trigger: "web", paramOverrides: params)
  }

  func toggleJob(id: String, enabled: Bool) async throws -> JobSpec {
    guard let scheduler else {
      throw ArisooError.executionFailed("Scheduler is not running in standalone UI mode.")
    }
    return try await scheduler.setJobEnabled(id, enabled: enabled)
  }

  func triggerAllJobs() async throws -> [JobRunRecord] {
    guard let scheduler else {
      throw ArisooError.executionFailed("Scheduler is not running in standalone UI mode.")
    }
    return await scheduler.triggerAll()
  }

  func listModels() async -> [ModelSpec] {
    loadModelsSafe()
  }

  func listAudits() async -> [AuditSpec] {
    loadAuditsSafe()
  }

  func runAudits() async throws -> [AuditOutcome] {
    let models = loadModelsSafe()
    let audits = loadAuditsSafe()
    let sharedAudits = LakeDriftChecker.auditsForScope(audits, models: models, scope: .shared)
    var outcomes = await evaluateAudits(
      sharedAudits,
      catalogPrefix: config.lake.alias,
      executor: executor
    )
    for id in config.tenants.keys.sorted() {
      guard let tenantCfg = config.tenants[id] else { continue }
      let enabledDomains = tenantCfg.domains.isEmpty
        ? nil
        : Set(tenantCfg.domains.map { $0.lowercased() })
      let tenantAudits = LakeDriftChecker.auditsForScope(
        audits,
        models: models,
        scope: .tenant(id),
        enabledDomains: enabledDomains
      )
      guard !tenantAudits.isEmpty else { continue }
      let prefix = "[\(id)]"
      do {
        let tenantEngine = try ArisooCLI.makeReadOnlyEngine(
          for: config,
          tenant: .tenant(id),
          includeFederation: false
        )
        outcomes += await evaluateAudits(
          tenantAudits,
          catalogPrefix: tenantCfg.catalogAlias,
          executor: tenantEngine,
          namePrefix: prefix
        )
        await tenantEngine.close()
      } catch {
        for audit in tenantAudits {
          outcomes.append(AuditOutcome(
            audit: "\(prefix) \(audit.name)",
            passed: false,
            failingRowCount: 0,
            sampleRows: [],
            error: error.localizedDescription,
            dimension: audit.dimension,
            severity: audit.severity
          ))
        }
      }
    }
    return outcomes
  }

  private func evaluateAudits(
    _ audits: [AuditSpec],
    catalogPrefix: String,
    executor: any QueryExecutor,
    namePrefix: String? = nil
  ) async -> [AuditOutcome] {
    var outcomes: [AuditOutcome] = []
    for audit in audits {
      let displayName = namePrefix.map { "\($0) \(audit.name)" } ?? audit.name
      let sql = audit.sqlBody.replacingOccurrences(of: "{{this_model}}", with: audit.modelName ?? "")
      do {
        let compiled = try ArisooSQLCompiler.compile(sql, catalogPrefix: catalogPrefix)
        try SQLReadOnlyGuard.validate(compiled.sql)
        let table = try await executor.query(
          compiled.sql, budget: QueryBudget(maxRows: 5, maxBytes: 16_384, timeoutSeconds: 30)
        )
        outcomes.append(AuditOutcome(
          audit: displayName,
          passed: table.returnedRows == 0,
          failingRowCount: table.returnedRows,
          sampleRows: table.rows.map { $0.map(\.jsonValue) },
          error: nil,
          dimension: audit.dimension,
          severity: audit.severity
        ))
      } catch {
        outcomes.append(AuditOutcome(
          audit: displayName,
          passed: false,
          failingRowCount: 0,
          sampleRows: [],
          error: error.localizedDescription,
          dimension: audit.dimension,
          severity: audit.severity
        ))
      }
    }
    return outcomes
  }

  func planModels() async throws -> [String] {
    try await ModelRunner.plan(models: loadModelsSafe(), executor: executor)
  }

  func applyModels(
    only: [String]?, startDS: String?, endDS: String?
  ) async throws -> [ModelRunOutcome] {
    let rwEngine = try ArisooCLI.makeReadWriteEngine(for: config, includeFederation: true)
    do {
      let outcomes = try await ModelRunner.apply(
        models: loadModelsSafe(),
        audits: loadAuditsSafe(),
        executor: rwEngine,
        catalogPrefix: config.lake.alias,
        startDS: startDS,
        endDS: endDS,
        onlyModels: only
      )
      await rwEngine.close()
      return outcomes
    } catch {
      await rwEngine.close()
      throw error
    }
  }

  func proposeModel(
    name: String, kind: String, sql: String, doc: String?
  ) async throws -> ModelProposalReport {
    guard let modelKind = ModelKind(rawValue: kind) else {
      throw ArisooError.invalidConfig("Invalid model kind '\(kind)'.")
    }
    let spec = ModelSpec(name: name, kind: modelKind, scope: .shared, sqlBody: sql, doc: doc)
    return try await ModelRunner.proposeModel(
      model: spec,
      audits: loadAuditsSafe(),
      existingModels: loadModelsSafe(),
      executor: executor
    )
  }

  func lineageGraph() async -> JSONValue {
    let models = loadModelsSafe()
    guard let graph = try? LineageGraph(models: models) else {
      return .object(["nodes": .array([]), "edges": .array([])])
    }
    let stats = await loadDuckLakeStorageStats()
    let freshnessMap: [String: FreshnessStatus]
    if let statuses = try? await checkFreshnessWithTableFallback(
      models: models, config: config, executor: executor
    ) {
      freshnessMap = Dictionary(
        statuses.map { ($0.model.lowercased(), $0) },
        uniquingKeysWith: { first, _ in first }
      )
    } else {
      freshnessMap = [:]
    }
    let modelMap = Dictionary(
      models.map { ($0.name.lowercased(), $0) },
      uniquingKeysWith: { first, _ in first }
    )
    var nodeIDs = Set(models.map(\.name))
    var edges: [JSONValue] = []
    for model in models {
      for up in graph.upstream(of: model.name) {
        edges.append(.object(["from": .string(up), "to": .string(model.name)]))
        nodeIDs.insert(up)
      }
    }
    let nodes = nodeIDs.sorted().map { id -> JSONValue in
      if let m = modelMap[id.lowercased()] {
        var obj: [String: JSONValue] = [
          "id": .string(m.name),
          "label": .string(m.name),
          "kind": .string(m.kind.rawValue),
          "schema": .string(m.schemaName),
          "layer": .string(Self.medallionLayer(schema: m.schemaName, scope: m.scope.label)),
          "scope": .string(m.scope.label),
          "audits": .array(m.audits.map(JSONValue.string)),
          "sql": .string(m.sqlBody),
        ]
        if let doc = m.doc { obj["doc"] = .string(doc) }
        if let f = freshnessMap[m.name.lowercased()] {
          obj["freshness"] = .string(f.isStale ? "stale" : "fresh")
          if let age = f.ageMinutes { obj["ageMinutes"] = .number(age) }
        }
        if let st = stats.tables[m.name.lowercased()] {
          obj["rowCount"] = .integer(st.rows)
          obj["sizeMB"] = .number(st.sizeMB)
          obj["dataFiles"] = .integer(st.dataFiles)
          obj["deleteFiles"] = .integer(st.deleteFiles)
        }
        return .object(obj)
      }
      let parts = id.split(separator: ".")
      let schema = parts.count >= 2 ? String(parts[parts.count - 2]) : "external"
      var obj: [String: JSONValue] = [
        "id": .string(id),
        "label": .string(id),
        "kind": .string("source"),
        "schema": .string(schema),
        "layer": .string(Self.medallionLayer(schema: schema, scope: "shared")),
        "scope": .string("external"),
        "audits": .array([]),
      ]
      if let st = stats.tables[id.lowercased()] {
        obj["rowCount"] = .integer(st.rows)
        obj["sizeMB"] = .number(st.sizeMB)
        obj["dataFiles"] = .integer(st.dataFiles)
        obj["deleteFiles"] = .integer(st.deleteFiles)
      }
      return .object(obj)
    }
    return .object(["nodes": .array(nodes), "edges": .array(edges)])
  }

  func catalogMetadata() async throws -> JSONValue {
    let alias = ArisooEngine.sqlSingleQuoted(config.lake.alias)
    let tblSQL = """
      SELECT table_schema, table_name, table_type
      FROM information_schema.tables
      WHERE table_catalog = \(alias)
        AND table_schema NOT LIKE 'sqlmesh__%'
      ORDER BY table_schema, table_name
      """
    let colSQL = """
      SELECT table_schema, table_name, column_name, data_type
      FROM information_schema.columns
      WHERE table_catalog = \(alias)
        AND table_schema NOT LIKE 'sqlmesh__%'
      ORDER BY table_schema, table_name, ordinal_position
      """
    let tblMeta = try await executor.query(
      tblSQL, budget: QueryBudget(maxRows: 1000, maxBytes: 128_000, timeoutSeconds: 15)
    )
    let colTable = try await executor.query(
      colSQL, budget: QueryBudget(maxRows: 8000, maxBytes: 768_000, timeoutSeconds: 15)
    )
    var tableTypes: [String: String] = [:]
    for row in tblMeta.rows where row.count >= 3 {
      let key = "\(row[0].textRepresentation).\(row[1].textRepresentation)"
      tableTypes[key] = row[2].textRepresentation == "VIEW" ? "VIEW" : "TABLE"
    }
    var schemas: [String: [String: [JSONValue]]] = [:]
    for row in colTable.rows where row.count >= 4 {
      let s = row[0].textRepresentation
      let t = row[1].textRepresentation
      let c = row[2].textRepresentation
      let ty = row[3].textRepresentation
      schemas[s, default: [:]][t, default: []].append(
        .object(["name": .string(c), "type": .string(ty)])
      )
    }

    let models = loadModelsSafe()
    let modelMap = Dictionary(
      models.map { ($0.name.lowercased(), $0) },
      uniquingKeysWith: { first, _ in first }
    )
    let freshnessMap: [String: FreshnessStatus]
    if let statuses = try? await checkFreshnessWithTableFallback(
      models: models, config: config, executor: executor
    ) {
      freshnessMap = Dictionary(
        statuses.map { ($0.model.lowercased(), $0) },
        uniquingKeysWith: { first, _ in first }
      )
    } else {
      freshnessMap = [:]
    }
    let stats = await loadDuckLakeStorageStats()

    var totalObjects = 0
    var totalTables = 0
    var totalViews = 0
    var totalRows: Int64 = 0
    var totalSizeMB = 0.0
    var compactionAlerts = 0

    let schemaList = schemas.keys.sorted().map { s -> JSONValue in
      let tables = (schemas[s] ?? [:]).keys.sorted().map { t -> JSONValue in
        let full = "\(s).\(t)"
        let key = full.lowercased()
        let tType = tableTypes[full] ?? "TABLE"
        totalObjects += 1
        if tType == "VIEW" { totalViews += 1 } else { totalTables += 1 }
        let m = modelMap[key]
        let f = freshnessMap[key]
        let st = stats.tables[key]
        let avgFileMB = (st?.dataFiles ?? 0) > 0
          ? (st?.sizeMB ?? 0) / Double(st!.dataFiles) : 0
        let needsCompaction = (st?.deleteFiles ?? 0) > 0
          || ((st?.dataFiles ?? 0) > 10 && avgFileMB < 2.0)
        if needsCompaction { compactionAlerts += 1 }
        if let st {
          totalRows += st.rows
          totalSizeMB += st.sizeMB
        }
        var obj: [String: JSONValue] = [
          "name": .string(t),
          "fullName": .string(full),
          "type": .string(tType),
          "layer": .string(Self.medallionLayer(schema: s, scope: m?.scope.label ?? "shared")),
          "managed": .bool(m != nil),
          "needsCompaction": .bool(needsCompaction),
          "columns": .array(schemas[s]?[t] ?? []),
          "columnCount": .integer(Int64((schemas[s]?[t] ?? []).count)),
        ]
        if let m {
          obj["kind"] = .string(m.kind.rawValue)
          obj["scope"] = .string(m.scope.label)
          obj["auditsCount"] = .integer(Int64(m.audits.count))
          if let doc = m.doc { obj["doc"] = .string(doc) }
        }
        if let f {
          obj["freshness"] = .string(f.isStale ? "stale" : "fresh")
          if let age = f.ageMinutes { obj["ageMinutes"] = .number(age) }
        }
        if let st {
          obj["rowCount"] = .integer(st.rows)
          obj["sizeMB"] = .number((st.sizeMB * 100).rounded() / 100)
          obj["dataFiles"] = .integer(st.dataFiles)
          obj["deleteFiles"] = .integer(st.deleteFiles)
          obj["partitioned"] = .bool(st.partitioned)
          obj["sorted"] = .bool(st.sorted)
        }
        return .object(obj)
      }
      return .object(["name": .string(s), "tables": .array(tables)])
    }

    let summary: [String: JSONValue] = [
      "totalObjects": .integer(Int64(totalObjects)),
      "totalTables": .integer(Int64(totalTables)),
      "totalViews": .integer(Int64(totalViews)),
      "totalRows": .integer(totalRows),
      "totalSizeMB": .number((totalSizeMB * 10).rounded() / 10),
      "activeDataFiles": .integer(stats.activeDataFiles),
      "activeDeleteFiles": .integer(stats.activeDeleteFiles),
      "snapshotsCount": .integer(stats.snapshotsCount),
      "partitionedTables": .integer(stats.partitionedTables),
      "sortedTables": .integer(stats.sortedTables),
      "compactionAlerts": .integer(Int64(compactionAlerts)),
    ]
    return .object([
      "catalog": .string(config.lake.alias),
      "summary": .object(summary),
      "schemas": .array(schemaList),
    ])
  }

  func explainSQL(_ sql: String, analyze: Bool) async throws -> JSONValue {
    let compiled = try ArisooSQLCompiler.compile(sql, catalogPrefix: config.lake.alias)
    try SQLReadOnlyGuard.validate(compiled.sql)
    let prefix = analyze ? "EXPLAIN (ANALYZE, FORMAT JSON) " : "EXPLAIN (FORMAT JSON) "
    let budget = QueryBudget.clampedMCP(maxRows: 50, maxBytes: 512_000, timeoutSeconds: 20)
    let table = try await executor.query(prefix + compiled.sql, budget: budget)
    let raw = table.rows.compactMap { $0.last?.textRepresentation }.joined(separator: "\n")
    let parsed = try? JSONDecoder().decode(JSONValue.self, from: Data(raw.utf8))
    var obj: [String: JSONValue] = [
      "mode": .string(analyze ? "analyze" : "explain"),
      "elapsedMs": .number(table.elapsedMs),
    ]
    if let parsed { obj["plan"] = parsed } else { obj["rawText"] = .string(raw) }
    if !compiled.usedFeatures.isEmpty { obj["compiledSql"] = .string(compiled.sql) }
    return .object(obj)
  }

  private struct TableStorageStats: Sendable {
    let rows: Int64
    let sizeMB: Double
    let dataFiles: Int64
    let deleteFiles: Int64
    let partitioned: Bool
    let sorted: Bool
  }

  private struct DuckLakeStorageStats: Sendable {
    var tables: [String: TableStorageStats] = [:]
    var activeDataFiles: Int64 = 0
    var activeDeleteFiles: Int64 = 0
    var snapshotsCount: Int64 = 0
    var partitionedTables: Int64 = 0
    var sortedTables: Int64 = 0
  }

  private func loadDuckLakeStorageStats() async -> DuckLakeStorageStats {
    guard config.lake.engine == .ducklake else { return DuckLakeStorageStats() }
    let meta = ArisooEngine.sqlIdentifier("__ducklake_metadata_\(config.lake.alias)")
    var result = DuckLakeStorageStats()
    let tableSQL = """
      SELECT s.schema_name, t.table_name,
             coalesce(st.record_count, 0)::BIGINT,
             coalesce(df.cnt, 0)::BIGINT,
             coalesce(del.cnt, 0)::BIGINT,
             coalesce(df.bytes, 0)::BIGINT,
             (p.table_id IS NOT NULL),
             (sr.table_id IS NOT NULL)
      FROM \(meta).ducklake_table t
      JOIN \(meta).ducklake_schema s ON s.schema_id = t.schema_id AND s.end_snapshot IS NULL
      LEFT JOIN \(meta).ducklake_table_stats st ON st.table_id = t.table_id
      LEFT JOIN (
        SELECT table_id, count(*)::BIGINT AS cnt, coalesce(sum(file_size_bytes), 0)::BIGINT AS bytes
        FROM \(meta).ducklake_data_file WHERE end_snapshot IS NULL GROUP BY table_id
      ) df ON df.table_id = t.table_id
      LEFT JOIN (
        SELECT table_id, count(*)::BIGINT AS cnt
        FROM \(meta).ducklake_delete_file WHERE end_snapshot IS NULL GROUP BY table_id
      ) del ON del.table_id = t.table_id
      LEFT JOIN (
        SELECT DISTINCT table_id FROM \(meta).ducklake_partition_info WHERE end_snapshot IS NULL
      ) p ON p.table_id = t.table_id
      LEFT JOIN (
        SELECT DISTINCT table_id FROM \(meta).ducklake_sort_info WHERE end_snapshot IS NULL
      ) sr ON sr.table_id = t.table_id
      WHERE t.end_snapshot IS NULL
      """
    if let tbl = try? await executor.query(
      tableSQL, budget: QueryBudget(maxRows: 1000, maxBytes: 262_144, timeoutSeconds: 8)
    ) {
      for row in tbl.rows where row.count >= 8 {
        let key = "\(row[0].textRepresentation).\(row[1].textRepresentation)".lowercased()
        let rows = Self.int64(row[2])
        let dataFiles = Self.int64(row[3])
        let delFiles = Self.int64(row[4])
        let bytes = Self.int64(row[5])
        let partitioned = Self.boolVal(row[6])
        let sorted = Self.boolVal(row[7])
        result.tables[key] = TableStorageStats(
          rows: rows, sizeMB: Double(bytes) / 1_048_576.0,
          dataFiles: dataFiles, deleteFiles: delFiles,
          partitioned: partitioned, sorted: sorted
        )
        result.activeDataFiles += dataFiles
        result.activeDeleteFiles += delFiles
        if partitioned { result.partitionedTables += 1 }
        if sorted { result.sortedTables += 1 }
      }
    }
    let snapSQL = "SELECT count(*)::BIGINT FROM \(meta).ducklake_snapshot"
    if let snapTbl = try? await executor.query(
      snapSQL, budget: QueryBudget(maxRows: 1, maxBytes: 128, timeoutSeconds: 5)
    ), let first = snapTbl.rows.first?.first {
      result.snapshotsCount = Self.int64(first)
    }
    return result
  }

  private static func int64(_ cell: CellValue) -> Int64 {
    switch cell {
    case .int64(let v): v
    case .double(let v): Int64(v)
    case .string(let s): Int64(s) ?? 0
    default: 0
    }
  }

  private static func boolVal(_ cell: CellValue) -> Bool {
    switch cell {
    case .bool(let b): b
    case .string(let s): s.lowercased() == "true"
    default: false
    }
  }

  private static func medallionLayer(schema: String, scope: String) -> String {
    if scope != "shared" && scope != "external" { return "tenant" }
    switch schema.lowercased() {
    case "raw", "external": return "raw"
    case "ref", "dim": return "ref"
    case "stg": return "stg"
    case "fin", "ops", "macray": return "dds"
    case "mart", "marts": return "mart"
    case "sandbox": return "sandbox"
    default: return "other"
    }
  }

  func listSources() async -> [FederationSource] {
    config.sources
  }

  func systemInfo() async throws -> JSONValue {
    let runtimes = DeployGenerator.detectRuntimes().map { st -> JSONValue in
      .object([
        "runtime": .string(st.runtime.rawValue),
        "available": .bool(st.available),
        "recommended": .bool(st.runtime.isRecommendedPrimary),
        "version": st.version.map(JSONValue.string) ?? .null,
        "notes": .array(st.notes.map(JSONValue.string)),
      ])
    }
    var pools: [String: JSONValue] = [:]
    for pool in PoolName.allCases {
      pools[pool.rawValue] = .integer(Int64(config.concurrencyLimit(for: pool)))
    }
    return .object([
      "version": .string(ArisooVersion.current),
      "project": .string(config.projectName),
      "storageEngine": .string(config.lake.engine.rawValue),
      "catalogAlias": .string(config.lake.alias),
      "timezone": .string(config.lake.timezone),
      "availableMemoryMB": .integer(Int64(MemoryHeadroom.availableMemoryMB())),
      "webHost": .string(config.webHost),
      "webPort": .integer(Int64(config.webPort)),
      "allowedHosts": .array(config.webAllowedHosts.map(JSONValue.string)),
      "pools": .object(pools),
      "runtimes": .array(runtimes),
      "modelsCount": .integer(Int64(loadModelsSafe().count)),
      "auditsCount": .integer(Int64(loadAuditsSafe().count)),
      "jobsCount": .integer(Int64(config.jobs.count)),
      "tenantsCount": .integer(Int64(config.tenants.count)),
    ])
  }

  func freshness() async throws -> [FreshnessStatus] {
    try await checkFreshnessWithTableFallback(
      models: loadModelsSafe(), config: config, executor: executor
    )
  }

  func listTenants() async -> [String] {
    ["shared"] + config.tenants.keys.sorted()
  }

  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    let compiled = try ArisooSQLCompiler.compile(sql, catalogPrefix: config.lake.alias)
    try SQLReadOnlyGuard.validate(compiled.sql)
    let budget = QueryBudget.clampedMCP(maxRows: maxRows, maxBytes: 65_536, timeoutSeconds: 15)
    return try await executor.query(compiled.sql, budget: budget)
  }

  func runMaintenance(deleteThreshold: Double, expireDays: Int) async throws -> JSONValue {
    let rwEngine = try ArisooCLI.makeReadWriteEngine(for: config, includeFederation: false)
    do {
      let report = try await DuckLakeManager.runMaintenance(
        engine: rwEngine,
        alias: config.lake.alias,
        deleteThreshold: deleteThreshold,
        expireDays: expireDays
      )
      await rwEngine.close()
      return .object([
        "alias": .string(report.alias),
        "steps": .array(report.completedSteps.map { .string($0.rawValue) }),
      ])
    } catch {
      await rwEngine.close()
      throw error
    }
  }

  func runCatalogVacuum() async throws -> JSONValue {
    let job = CatalogVacuumJob(
      catalogDSN: config.lake.catalogDSN,
      passwordSecret: config.lake.passwordSecret,
      defaultContainer: ProcessInfo.processInfo.environment["ARISOO_PG_CONTAINER"]
    )
    let ctx = JobContext(
      jobID: "arisoo:catalog_vacuum",
      runID: UUID().uuidString,
      configDir: config.baseDirectory,
      outputPath: ""
    )
    let result = try await job.run(context: ctx, secrets: config.makeSecretProvider())
    return .object([
      "ok": .bool(result.ok),
      "summary": .string(result.summary ?? ""),
      "durationMs": .number(result.durationMs),
    ])
  }

  func listDAGs() async -> [DAGMetadata] {
    if let scheduler {
      return await scheduler.listDAGs()
    }
    var grouped: [String: [JobSpec]] = [:]
    for spec in config.jobs {
      let domain = spec.id.split(separator: "/").first.map(String.init) ?? "core"
      grouped[domain, default: []].append(spec)
    }
    return grouped.keys.sorted().map { domain in
      let specs = (grouped[domain] ?? []).sorted { $0.id < $1.id }
      return DAGMetadata(
        id: domain,
        domain: domain,
        description: "Grouped jobs under \(domain)/",
        owner: "arisoo",
        tags: [domain],
        schedule: specs.first?.schedule,
        timezone: specs.first?.timezone ?? config.lake.timezone,
        tasks: specs.map {
          DAGTaskSummary(
            id: $0.id, kind: $0.kind, pool: $0.pool,
            dependsOn: $0.dependsOn, schedule: $0.schedule, enabled: $0.enabled
          )
        }
      )
    }
  }

  func listXCom(dagID: String?, runID: String?, limit: Int) async throws -> [XComEntry] {
    if let scheduler {
      return try await scheduler.listXCom(dagID: dagID, runID: runID, limit: limit)
    }
    let ledger = try openLedger()
    return try await ledger.listXCom(dagID: dagID, runID: runID, limit: limit)
  }

  func pushXCom(_ entry: XComEntry) async throws {
    if let scheduler {
      try await scheduler.pushXCom(entry)
      return
    }
    let ledger = try openLedger()
    try await ledger.pushXCom(entry)
  }

  func deleteXCom(dagID: String, runID: String, taskID: String, key: String) async throws {
    if let scheduler {
      try await scheduler.deleteXCom(dagID: dagID, runID: runID, taskID: taskID, key: key)
      return
    }
    let ledger = try openLedger()
    try await ledger.deleteXCom(dagID: dagID, runID: runID, taskID: taskID, key: key)
  }

  func listVariables() async throws -> [VariableRecord] {
    if let scheduler {
      return try await scheduler.listVariables()
    }
    let ledger = try openLedger()
    return try await ledger.listVariables()
  }

  func setVariable(key: String, value: String, description: String?) async throws {
    if let scheduler {
      try await scheduler.setVariable(key: key, value: value, description: description)
      return
    }
    let ledger = try openLedger()
    try await ledger.setVariable(key: key, value: value, description: description)
  }

  func deleteVariable(key: String) async throws {
    if let scheduler {
      try await scheduler.deleteVariable(key: key)
      return
    }
    let ledger = try openLedger()
    try await ledger.deleteVariable(key: key)
  }

  func secretNamespaces() async -> [String] {
    config.makeKeychainProvider().namespaces.map(\.id)
  }

  func listSecrets() async -> [SecretDescriptor] {
    config.makeKeychainProvider().listSecretDescriptors()
  }

  func setSecret(name: String, value: String, namespace: String) async throws {
    try config.makeKeychainProvider().setSecret(named: name, value: value, namespace: namespace)
  }

  func deleteSecret(name: String, namespace: String) async throws {
    try config.makeKeychainProvider().deleteSecret(named: name, namespace: namespace)
  }

  private func openLedger() throws -> RunLedger {
    let ledgerPath = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
      .appendingPathComponent("runs.sqlite3").path
    return try RunLedger(path: ledgerPath)
  }

  private func loadModelsSafe() -> [ModelSpec] {
    (try? SQLModelParser.loadModels(from: config.resolvedPath(config.lake.modelsDirectory))) ?? []
  }

  private func loadAuditsSafe() -> [AuditSpec] {
    (try? SQLModelParser.loadAudits(from: config.resolvedPath(config.lake.auditsDirectory))) ?? []
  }
}

/// Evaluates freshness from `<alias>.ops.data_freshness` when `[[freshness]]` is configured,
/// falling back cleanly to model-level `FreshnessChecker` if the table is not populated yet.
func checkFreshnessWithTableFallback(
  models: [ModelSpec],
  config: ArisooConfig,
  executor: any QueryExecutor
) async throws -> [FreshnessStatus] {
  if !config.freshnessSources.isEmpty {
    let alias = ArisooEngine.sqlIdentifier(config.lake.alias)
    let expectationsQuery =
      "SELECT source AS model, max_age_minutes, last_seen, age_minutes, is_stale FROM \(alias).ops.data_freshness"
    if let statuses = try? await FreshnessChecker.check(
      models: models,
      executor: executor,
      expectationsQuery: expectationsQuery,
      catalogPrefix: config.lake.alias
    ) {
      return statuses
    }
  }
  return try await FreshnessChecker.check(
    models: models, executor: executor, catalogPrefix: config.lake.alias
  )
}
