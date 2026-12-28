import ArisooApple
import ArisooCore
import ArisooEngine
import ArisooMCP
import ArisooOrchestrator
import ArisooPolyglot
import ArisooSQL
import ArisooWeb
import CryptoKit
import Darwin
import Foundation
import Security

/// Live `ArisooMCPBackend` backed by `ArisooEngine`, `ArisooSQL`, and optional `Scheduler`.
struct LiveMCPBackend: ArisooMCPBackend {
  let config: ArisooConfig
  let tenant: TenantScope
  let executor: any QueryExecutor
  let scheduler: Scheduler?
  let catalogAlias: String
  let stateDir: String
  var allowSharedWrite: Bool = false

  func catalog(
    schema: String?, search: String?, includeColumns: Bool, includeFreshness: Bool
  ) async throws -> String {
    try await catalog(
      schema: schema, table: nil, search: search,
      includeColumns: includeColumns, includeFreshness: includeFreshness)
  }

  func catalog(
    schema: String?, table: String?, search: String?,
    includeColumns: Bool, includeFreshness: Bool
  ) async throws -> String {
    let models = loadModelsSafe()
    let modelMap = Dictionary(
      models.map { ("\($0.schemaName).\($0.tableName)".lowercased(), $0) },
      uniquingKeysWith: { first, _ in first }
    )
    let sharedSchemas: [String]
    if case .tenant(let id) = tenant {
      sharedSchemas = config.tenants[id]?.sharedAllowedSchemas.map { $0.lowercased() } ?? []
    } else {
      sharedSchemas = []
    }
    let quote = ArisooEngine.sqlSingleQuoted
    let local = "lower(t.table_catalog) = \(quote(catalogAlias.lowercased()))"
    let shared = sharedSchemas.isEmpty ? "" :
      " OR (lower(t.table_catalog) = \(quote(config.lake.alias.lowercased()))"
      + " AND lower(t.table_schema) IN (\(sharedSchemas.map(quote).joined(separator: ", "))))"
    let selection = catalogSelection(
      catalog: "(\(local)\(shared))", schema: schema, table: table, search: search,
      documented: modelMap.filter { _, model in
        search.map { model.doc?.localizedCaseInsensitiveContains($0) == true } ?? false
      }.keys.sorted(), documentCatalog: catalogAlias
    )
    let tableResult = try await executor.query(
      selection, budget: QueryBudget(maxRows: 500, maxBytes: 32_768, timeoutSeconds: 10))
    var columnMap: [[String]: [String]] = [:]
    if includeColumns, !tableResult.rows.isEmpty {
      let columns = try await executor.query(
        catalogColumns(for: tableResult.rows),
        budget: QueryBudget(maxRows: 5000, maxBytes: 262_144, timeoutSeconds: 10))
      for row in columns.rows {
        let values = row.map(\.textRepresentation)
        columnMap[Array(values.prefix(3)), default: []].append("\(values[3]):\(values[4])")
      }
    }

    var freshnessMap: [String: String] = [:]
    if includeFreshness {
      let selected = Set(tableResult.rows.compactMap { row -> String? in
        let parts = row.map(\.textRepresentation)
        guard parts[0].lowercased() == catalogAlias.lowercased() else { return nil }
        return "\(parts[1]).\(parts[2])".lowercased()
      })
      let candidates = modelMap.filter { selected.contains($0.key) }.values.map { $0 }
      let statuses = try await FreshnessChecker.check(
        models: candidates, executor: executor, catalogPrefix: catalogAlias)
      for status in statuses {
        freshnessMap[status.model.lowercased()] = status.isStale ? "stale" : "fresh"
      }
    }

    let graph = includeFreshness ? (try? LineageGraph(models: models)) : nil
    let visibleModels = Set(models.map { $0.name.lowercased() })
    var lines = ["catalog=\(catalogAlias) tenant=\(tenant.label)"]
    var length = lines[0].utf8.count
    for row in tableResult.rows {
      let parts = row.map(\.textRepresentation)
      let name = "\(parts[1]).\(parts[2])"
      let local = parts[0].lowercased() == catalogAlias.lowercased()
      let display = local ? name : "\(parts[0]).\(name)"
      let model = local ? modelMap[name.lowercased()] : nil
      var line = display + "\t" + (parts[3] == "VIEW" ? "V" : "T")
      if let doc = model?.doc {
        line += "\t#" + doc.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(80)
      }
      if let columns = columnMap[Array(parts.prefix(3))] {
        line += "\t[\(columns.joined(separator: ","))]"
      }
      if let model, includeFreshness {
        if let status = freshnessMap[model.name.lowercased()] { line += "\t" + status }
        let dependencies = (graph?.upstream(of: model.name) ?? model.dependencies)
          .filter { visibleModels.contains($0.lowercased()) }
        if !dependencies.isEmpty { line += "\tdepends_on=" + dependencies.joined(separator: ",") }
      }
      length += line.utf8.count + 1
      guard length <= 14_000 else {
        lines.append("... truncated=true hint=Filter with schema, table or search.")
        break
      }
      lines.append(line)
    }
    if tableResult.truncated, lines.last?.hasPrefix("... truncated") != true {
      lines.append("... truncated=true hint=Filter with schema, table or search.")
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
    guard tenant != .tenantTemplate else { return [] }
    let tenantID = if case .tenant(let id) = tenant { id } else { nil as String? }
    if let scheduler {
      return try await scheduler.recentRuns(
        jobID: job,
        status: status.flatMap(JobRunStatus.init(rawValue:)),
        limit: limit,
        tenant: tenantID
      )
    }
    let ledgerPath = URL(fileURLWithPath: config.resolvedPath(stateDir))
      .appendingPathComponent("runs.sqlite3").path
    guard FileManager.default.fileExists(atPath: ledgerPath) else { return [] }
    let ledger = try RunLedger(path: ledgerPath)
    return try await ledger.recentRuns(
      jobID: job,
      status: status.flatMap(JobRunStatus.init(rawValue:)),
      limit: limit,
      tenant: tenantID
    )
  }

  func sources() async throws -> [FederationSource] {
    config.sources
  }

  func proposeModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue {
    let (spec, models) = try modelUpdate(name: name, sql: sql, kind: kind, doc: doc)
    let report = try await ModelRunner.proposeModel(
      model: spec,
      audits: loadAudits(),
      existingModels: models,
      executor: executor,
      catalogPrefix: catalogAlias
    )
    return try JSONValue.from(report)
  }

  func applyModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue {
    let (spec, models) = try modelUpdate(name: name, sql: sql, kind: kind, doc: doc)
    let audits = try loadAudits()
    let rwEngine = try ArisooCLI.makeReadWriteEngine(
      for: config, tenant: tenant, includeFederation: true
    )
    let outcomes: [ModelRunOutcome]
    do {
      let proposal = try await ModelRunner.proposeModel(
        model: spec,
        audits: audits,
        existingModels: models,
        executor: rwEngine,
        catalogPrefix: catalogAlias
      )
      guard proposal.auditResults.allSatisfy(\.passed) else {
        throw ArisooError.executionFailed("Proposal failed audits; refusing to apply '\(name)'.")
      }

      let fileURL = URL(fileURLWithPath: spec.sourcePath)
      try FileManager.default.createDirectory(
        at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      outcomes = try await ModelRunner.apply(
        models: models.filter { $0.name.lowercased() != name.lowercased() } + [spec],
        audits: audits,
        executor: rwEngine,
        catalogPrefix: catalogAlias,
        onlyModels: [name]
      )
      let existingMode = try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.posixPermissions]
        as? NSNumber
      var formatted = SQLModelParser.formatModelFile(spec)
      if case .tenant(let id) = spec.scope, !formatted.hasPrefix("-- @scope:") {
        formatted = "-- @scope: tenant:\(id)\n" + formatted
      }
      try AtomicFile.write(
        Data(formatted.utf8), to: fileURL,
        permissions: existingMode?.uint16Value ?? 0o644)
      await rwEngine.close()
    } catch {
      await rwEngine.close()
      throw error
    }
    return try JSONValue.from(outcomes)
  }

  func executeWrite(sql: String, dryRun: Bool, reason: String) async throws -> JSONValue {
    let denied = config.tenants.values.filter { $0.catalogAlias != catalogAlias }.map(\.catalogAlias)
    let validated = try SQLWriteGuard.validate(
      sql,
      deniedCatalogPrefixes: denied,
      tenant: tenant,
      tenantCatalogAlias: catalogAlias,
      sharedCatalogAlias: config.lake.alias,
      allowSharedWrite: allowSharedWrite
    )
    let digest = SHA256.hash(data: Data(sql.utf8)).map { String(format: "%02x", $0) }.joined()
    try appendWriteAudit(
      tenant: tenant.label,
      reason: reason,
      sqlSHA256: digest,
      verb: validated.verb,
      dryRun: dryRun
    )
    if !dryRun {
      try await executor.execute(sql, timeoutSeconds: 60)
    }
    var result: [String: JSONValue] = [
      "ok": .bool(true),
      "dry_run": .bool(dryRun),
      "verb": .string(validated.verb),
      "sql_sha256": .string(digest),
    ]
    if let target = validated.target {
      result["target"] = .string(target)
    }
    return .object(result)
  }

  private func appendWriteAudit(
    tenant: String,
    reason: String,
    sqlSHA256: String,
    verb: String,
    dryRun: Bool
  ) throws {
    let dirURL = URL(fileURLWithPath: config.resolvedPath(stateDir), isDirectory: true)
    try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
    let auditURL = dirURL.appendingPathComponent("mcp-write-audit.jsonl")
    let entry: JSONValue = .object([
      "timestamp": .string(ISO8601DateFormatter().string(from: .now)),
      "tenant": .string(tenant),
      "reason": .string(reason),
      "sql_sha256": .string(sqlSHA256),
      "verb": .string(verb),
      "dry_run": .bool(dryRun),
    ])
    var line = try entry.encoded()
    line.append(0x0A)
    let fd = Darwin.open(auditURL.path, O_CREAT | O_APPEND | O_WRONLY | O_NOFOLLOW, 0o600)
    guard fd >= 0 else {
      throw ArisooError.executionFailed("Failed to open MCP write audit log (errno=\(errno)).")
    }
    defer { Darwin.close(fd) }
    _ = Darwin.fchmod(fd, 0o600)
    try line.withUnsafeBytes { raw in
      guard let base = raw.baseAddress else { return }
      var offset = 0
      while offset < raw.count {
        let written = Darwin.write(fd, base + offset, raw.count - offset)
        if written > 0 {
          offset += written
        } else if written < 0, errno == EINTR {
          continue
        } else {
          throw ArisooError.executionFailed("Failed to write MCP write audit log (errno=\(errno)).")
        }
      }
    }
  }

  private func modelUpdate(
    name: String, sql: String, kind: String, doc: String?
  ) throws -> (ModelSpec, [ModelSpec]) {
    let parts = name.split(separator: ".", omittingEmptySubsequences: false)
    guard (1...2).contains(parts.count),
      parts.allSatisfy({ $0.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) != nil }),
      tenant != .tenantTemplate
    else { throw ArisooError.invalidConfig("Expected a model name or schema.model.") }
    let directory = config.resolvedPath(config.lake.modelsDirectory)
    let models = try SQLModelParser.loadModels(from: directory)
    let matching = models.filter { $0.name.lowercased() == name.lowercased() }
    guard matching.count <= 1, matching.allSatisfy({ $0.scope == tenant }) else {
      throw ArisooError.tenantViolation("Model is outside the authoring scope or ambiguous.")
    }
    let existing = matching.first
    guard let modelKind = kind.isEmpty ? (existing?.kind ?? .view) : ModelKind(rawValue: kind) else {
      throw ArisooError.invalidConfig("Invalid model kind '\(kind)'.")
    }
    let compiled = try ArisooSQLCompiler.compile(sql, catalogPrefix: catalogAlias)
    let denied = config.tenants.values.filter { $0.catalogAlias != catalogAlias }.map(\.catalogAlias)
    try SQLReadOnlyGuard.validate(
      compiled.sql, deniedCatalogPrefixes: denied, tenant: tenant,
      tenantCatalogAlias: catalogAlias, sharedCatalogAlias: config.lake.alias,
      sharedAllowedSchemas: config.tenants[tenant.label]?.sharedAllowedSchemas ?? [])
    let visibleModels = models.filter { $0.scope == tenant }
    let baseURL: URL
    if case .tenant(let id) = tenant {
      baseURL = URL(fileURLWithPath: directory)
        .appending(path: "tenants")
        .appending(path: id)
    } else {
      baseURL = URL(fileURLWithPath: directory)
    }
    let url = parts.reduce(baseURL) { $0.appending(path: String($1)) }
      .appendingPathExtension("sql")
    if existing == nil, FileManager.default.fileExists(atPath: url.path) {
      throw ArisooError.invalidConfig("The target file already exists.")
    }
    let spec = ModelSpec(
      name: existing?.name ?? name,
      kind: modelKind,
      scope: existing?.scope ?? tenant,
      sourcePath: existing?.sourcePath ?? url.path,
      sqlBody: sql,
      doc: doc ?? existing?.doc,
      cron: existing?.cron,
      timeColumn: existing?.timeColumn,
      lookbackDays: existing?.lookbackDays,
      seedPath: existing?.seedPath,
      seedColumns: existing?.seedColumns ?? [],
      grain: existing?.grain ?? [],
      audits: existing?.audits ?? [],
      freshnessMaxAgeMinutes: existing?.freshnessMaxAgeMinutes,
      dependencies: existing?.dependencies ?? [],
      domain: existing?.domain
    )
    return (spec, visibleModels)
  }

  func triggerJob(jobID: String) async throws -> JobRunRecord {
    guard let scheduler else {
      throw ArisooError.executionFailed("Scheduler is not running in standalone MCP mode.")
    }
    guard tenant != .tenantTemplate else { throw ArisooError.notFound("Job \(jobID)") }
    let tenantID = if case .tenant(let id) = tenant { id } else { nil as String? }
    return try await scheduler.trigger(jobID: jobID, trigger: "mcp", tenant: tenantID)
  }

  private func loadModelsSafe() -> [ModelSpec] {
    let models = (try? SQLModelParser.loadModels(
      from: config.resolvedPath(config.lake.modelsDirectory))) ?? []
    let domains: Set<String>?
    if case .tenant(let id) = tenant, let configured = config.tenants[id]?.domains,
      !configured.isEmpty
    {
      domains = Set(configured.map { $0.lowercased() })
    } else {
      domains = nil
    }
    return LakeDriftChecker.expectedModels(allModels: models, scope: tenant, enabledDomains: domains)
  }

  private func loadAudits() throws -> [AuditSpec] {
    try SQLModelParser.loadAudits(from: config.resolvedPath(config.lake.auditsDirectory))
  }
}

/// Live `ArisooWebBackend` backed by `ArisooEngine`, `ArisooSQL`, and `Scheduler`.
struct LiveWebBackend: ArisooWebBackend {
  let config: ArisooConfig
  let executor: any QueryExecutor
  let scheduler: Scheduler?

  let memoryStore: (any MemoryStoreProvider)?
  let memoryProviderRegistry: MemoryProviderRegistry?
  private let ephemeralMemorySigningKey: Data
  private let translationCache: MemoryTranslationCache?
  private let workItemOverrideStore: WorkItemOverrideStore?
  private let docResolver: DocumentMediaResolver
  private let hostRegistry: HostServiceRegistry

  init(config: ArisooConfig, executor: any QueryExecutor, scheduler: Scheduler?) {
    self.config = config
    self.executor = executor
    self.scheduler = scheduler
    var keyBytes = [UInt8](repeating: 0, count: 32)
    _ = SecRandomCopyBytes(kSecRandomDefault, keyBytes.count, &keyBytes)
    self.ephemeralMemorySigningKey = Data(keyBytes)

    let ledgerPath = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
      .appendingPathComponent("runs.sqlite3").path
    let transCfg = config.memory?.translation ?? MemoryTranslationConfig()
    let transEndpoints = transCfg.endpoints.compactMap { raw -> MemoryTranslationCache.LocalEndpoint? in
      guard let url = URL(string: raw), let host = url.host else { return nil }
      let name = url.port == 1234 ? "lmstudio" : (url.port == 8080 ? "mlx" : (url.port == 11434 ? "ollama" : host))
      return MemoryTranslationCache.LocalEndpoint(name: name, baseURL: url)
    }
    self.translationCache = try? MemoryTranslationCache(
      sqlitePath: ledgerPath,
      endpoints: transEndpoints.isEmpty ? MemoryTranslationCache.defaultEndpoints : transEndpoints,
      geminiAPIKeyFile: transCfg.geminiAPIKeyFile,
      geminiModel: transCfg.geminiModel
    )
    self.workItemOverrideStore = try? WorkItemOverrideStore(sqlitePath: ledgerPath)

    var docRoots: [DocumentMediaResolver.Root] = []
    var seenRootPaths = Set<String>()
    func addRoot(label: String, path: String?) {
      guard let path = path?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else { return }
      let expanded = (path as NSString).expandingTildeInPath
      let resolved = config.resolvedPath(expanded)
      if seenRootPaths.insert(resolved).inserted,
        FileManager.default.fileExists(atPath: resolved)
      {
        docRoots.append(DocumentMediaResolver.Root(label: label, path: resolved))
      }
    }
    let wikiParentCAS = URL(fileURLWithPath: config.resolvedPath(config.wiki.vaultPath))
      .deletingLastPathComponent()
      .appendingPathComponent("media-cas").path
    addRoot(label: "media-cas", path: config.wiki.mediaCasPath)
    addRoot(label: "media-cas", path: wikiParentCAS)
    addRoot(label: "media-cas", path: "/Volumes/t7_ssd/homelab-storage/dwh/media-cas")
    addRoot(label: "documents", path: "/Volumes/t7_ssd/homelab-storage/dwh/documents")
    addRoot(label: "icloud_docs", path: config.wiki.icloudDocsRoot)
    self.docResolver = DocumentMediaResolver(roots: docRoots, catalogAlias: config.lake.alias)
    self.hostRegistry = HostServiceRegistry(config: config.hostServices)

    // Attach pluggable MemoryProviderRegistry; preserves 100% backward compatibility
    // when [[memory.providers]] is omitted.
    let fallbackStore = FileMemoryStore(file: URL(
      fileURLWithPath: config.resolvedPath(config.lake.stateDirectory)
    ).appending(path: "memory.json"))
    let registry = MemoryProviderRegistry.fromConfig(
      config,
      fallbackStore: fallbackStore,
      telemetryDir: ArtesianTelemetryReader.defaultDirectory
    )
    self.memoryProviderRegistry = registry
    self.memoryStore = registry.defaultProvider()?.store ?? fallbackStore
  }

  func artesianSchedulerStatus() async -> ArtesianSchedulerStatus? {
    await memoryProviderRegistry?.defaultProvider()?.schedulerStatus()
  }

  var privateMemoryCollections: [String] {
    config.memory?.privateCollections ?? []
  }

  var privateSessionDefaultOpen: Bool {
    config.webPrivateSessionDefaultOpen
  }

  private var privateSessionFileURL: URL {
    URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
      .appendingPathComponent("private-session.json")
  }

  func privateSessionSettings() async -> PrivateSessionSettings {
    let url = privateSessionFileURL
    guard let data = try? Data(contentsOf: url),
      let decoded = try? JSONDecoder().decode(PrivateSessionSettings.self, from: data)
    else {
      return PrivateSessionSettings()
    }
    let allowed = Set(privateMemoryCollections)
    let filtered = decoded.keptOpenCollections.filter { allowed.contains($0) }.sorted()
    return PrivateSessionSettings(
      keptOpenCollections: filtered,
      keepOpenEnabled: decoded.keepOpenEnabled && !filtered.isEmpty
    )
  }

  func updatePrivateSessionSettings(
    _ settings: PrivateSessionSettings
  ) async throws -> PrivateSessionSettings {
    let allowed = Set(privateMemoryCollections)
    let invalid = settings.keptOpenCollections.filter { !allowed.contains($0) }
    guard invalid.isEmpty else {
      throw ArisooError.invalidConfig(
        "Unknown private collection(s): \(invalid.sorted().joined(separator: ", "))."
      )
    }
    let cleanCols = Array(Set(settings.keptOpenCollections)).sorted()
    let normalized = PrivateSessionSettings(
      keptOpenCollections: cleanCols,
      keepOpenEnabled: settings.keepOpenEnabled && !cleanCols.isEmpty
    )
    let url = privateSessionFileURL
    let dir = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let data = try JSONEncoder().encode(normalized)
    try AtomicFile.write(data, to: url, permissions: 0o600)
    return normalized
  }

  func verifyMemoryUnlockToken(_ token: String) async -> Bool {
    guard let secretName = config.memory?.unlockSecret, !secretName.isEmpty else {
      return false
    }
    if let rawEntry = try? config.makeKeychainProvider().rawSecret(named: secretName) {
      return MacOSKeychainProvider.verifyUnlockToken(
        token,
        decoded: rawEntry.decoded,
        raw: rawEntry.raw,
        decodeBase64: rawEntry.decodeBase64
      )
    }
    guard let expected = try? config.makeSecretProvider().secret(named: secretName),
      !expected.isEmpty
    else {
      return false
    }
    return MacOSKeychainProvider.verifyUnlockToken(token, decoded: expected)
  }

  func memorySessionSigningKey() async -> Data? {
    if let secretName = config.memory?.unlockSecret, !secretName.isEmpty,
      let secret = try? config.makeSecretProvider().secret(named: secretName)
    {
      let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
      if !trimmed.isEmpty {
        return Data(SHA256.hash(data: Data(("arisoo-memory-session:" + trimmed).utf8)))
      }
    }
    return ephemeralMemorySigningKey
  }

  func memoryUnlockHint() async -> JSONValue? {
    guard let secretName = config.memory?.unlockSecret, !secretName.isEmpty else {
      return nil
    }
    let ns = config.makeKeychainProvider().defaultNamespace
    return .object([
      "keychain_item": .string("\(ns)/\(secretName)"),
      "cli_hint": .string("arisoo secrets get \(secretName)"),
    ])
  }

  var projectName: String { config.projectName }
  var sharedCatalogAlias: String { config.lake.alias }

  func health() async -> JSONValue {
    let memMB = MemoryHeadroom.availableMemoryMB()
    let models = loadModelsSafe()
    let catHealth: CatalogHealthSnapshot
    if let scheduler {
      catHealth = await scheduler.catalogHealth()
    } else {
      catHealth = CatalogHealthSnapshot(state: "healthy")
    }
    var obj: [String: JSONValue] = [
      "status": .string("ok"),
      "version": .string(ArisooVersion.current),
      "project": .string(config.projectName),
      "storage_engine": .string(config.lake.engine.rawValue),
      "catalog_alias": .string(config.lake.alias),
      "catalog_state": .string(catHealth.state),
      "deferred_count": .integer(Int64(catHealth.deferredCount)),
      "available_memory_mb": .integer(Int64(memMB)),
      "models_count": .integer(Int64(models.count)),
      "jobs_count": .integer(Int64(config.jobs.count)),
      "tenants_count": .integer(Int64(config.tenants.count)),
    ]
    if let reason = catHealth.degradedReason {
      obj["degraded_reason"] = .string(reason)
    }
    if let since = catHealth.degradedSince {
      obj["degraded_since"] = .string(since)
    }
    return .object(obj)
  }

  func listJobs() async -> [JobSpec] {
    if let scheduler {
      return await scheduler.listJobs()
    }
    return config.jobs
  }

  func jobDetail(id: String) async throws -> JSONValue {
    let jobs = await listJobs()
    guard let job = jobs.first(where: { $0.id == id }) else {
      throw ArisooError.notFound("Job '\(id)' not found.")
    }
    let runs = try await recentRuns(jobID: id, status: nil, limit: 50)
    let slas = (try? await listFreshnessSLAs()) ?? []
    let freshnessStatuses = (try? await freshness()) ?? []
    return JobDetailBuilder.buildJSON(
      job: job,
      allJobs: jobs,
      runs: runs,
      slas: slas,
      freshnessStatuses: freshnessStatuses,
      configuredSources: config.freshnessSources
    )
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

  func triggerJobAsync(id: String, params: [String: String]) async throws -> JobRunRecord {
    guard let scheduler else {
      throw ArisooError.executionFailed("Scheduler is not running in standalone UI mode.")
    }
    return try await scheduler.triggerAsync(jobID: id, trigger: "web", paramOverrides: params)
  }

  func runLogs(runID: String) async throws -> RunLogSnapshot? {
    if let scheduler {
      return try await scheduler.runLogs(runID: runID)
    }
    let ledger = try openLedger()
    guard let row = try await ledger.getRun(runID: runID) else { return nil }
    let elapsed = row.durationMs ?? max(0, Date.now.timeIntervalSince(row.startedAt) * 1000.0)
    return RunLogSnapshot(
      runID: row.runID,
      jobID: row.jobID,
      status: row.status,
      startedAt: row.startedAt,
      elapsedMs: elapsed,
      exitCode: row.exitCode,
      stdout: row.stdoutTail ?? "",
      stderr: row.stderrTail ?? "",
      live: row.status == .running,
      summary: row.summary,
      errorDetail: row.errorDetail
    )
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

  func listModelsWithCatalog(allowTenantCatalogs: Bool) async -> [JSONValue] {
    let models = loadModelsSafe()
    return models.compactMap { m in
      let catalogAlias: String
      switch m.scope {
      case .shared:
        catalogAlias = config.lake.alias
      case .tenant(let id):
        if !allowTenantCatalogs { return nil }
        catalogAlias = config.tenants[id]?.catalogAlias ?? "lake_\(id)"
      case .tenantTemplate:
        if !allowTenantCatalogs { return nil }
        catalogAlias = config.tenants.values.first?.catalogAlias ?? config.lake.alias
      }
      guard var obj = (try? JSONValue.from(m))?.objectValue else { return nil }
      obj["catalog"] = .string(catalogAlias)
      return .object(obj)
    }
  }

  func listAudits() async -> [AuditSpec] {
    (try? loadAudits()) ?? []
  }

  func listSemanticEntries() async -> [JSONValue] {
    await listSemanticEntries(unlocked: false)
  }

  func listSemanticEntries(unlocked: Bool) async -> [JSONValue] {
    let dir = URL(fileURLWithPath: config.resolvedPath("semantic"))
    guard let catalog = try? SemanticCatalog(directory: dir) else { return [] }
    return catalog.entries.compactMap { entry -> JSONValue? in
      if !unlocked && !(entry.tenant == "shared" && entry.classification == .public) {
        return nil
      }
      let targetCatalog: String
      if entry.tenant == "shared" {
        targetCatalog = config.lake.alias
      } else {
        targetCatalog = config.tenants[entry.tenant]?.catalogAlias ?? config.lake.alias
      }
      var obj: [String: JSONValue] = [
        "id": .string(entry.id),
        "name": .string(entry.id),
        "title": .string(entry.title),
        "domain": .string(entry.domain),
        "tenant": .string(entry.tenant),
        "classification": .string(entry.classification.rawValue),
        "description": .string(entry.description),
        "tags": .array([.string(entry.domain), .string(entry.classification.rawValue)]),
        "caveats": .array([]),
        "target_catalog": .string(targetCatalog),
      ]
      if let targetModel = entry.targetModel {
        obj["target_model"] = .string(targetModel)
      }
      if let model = entry.model {
        obj["model"] = .string(model)
      }
      if let freshnessSLAMinutes = entry.freshnessSLAMinutes {
        obj["freshness_sla_minutes"] = .integer(Int64(freshnessSLAMinutes))
      }
      if let ossieVersion = entry.ossieVersion {
        obj["ossie_version"] = .string(ossieVersion)
      }
      if let ossieModelName = entry.ossieModelName {
        obj["ossie_model_name"] = .string(ossieModelName)
      }
      if let sourceFormat = entry.sourceFormat {
        obj["source_format"] = .string(sourceFormat)
      }
      if let datasets = entry.datasets, let encoded = try? JSONValue.from(datasets) {
        obj["datasets"] = encoded
      }
      if let relationships = entry.relationships, let encoded = try? JSONValue.from(relationships) {
        obj["relationships"] = encoded
      }
      if let metrics = entry.metrics, let encoded = try? JSONValue.from(metrics) {
        obj["metrics"] = encoded
      }
      if let aiContext = entry.aiContext, let encoded = try? JSONValue.from(aiContext) {
        obj["ai_context"] = encoded
      }
      if let previewSQL = entry.previewSQL(catalogAlias: targetCatalog, limit: 100) {
        obj["preview_sql"] = .string(previewSQL)
      }
      if let sqlFile = entry.sqlFile { obj["sql_file"] = .string(sqlFile) }
      if let sha = entry.sqlSHA256 { obj["sql_sha256"] = .string(sha) }
      if let params = entry.parameters {
        obj["parameters"] = .array(params.map(JSONValue.string))
      }
      return .object(obj)
    }
  }

  func runAudits() async throws -> [AuditOutcome] {
    try await runAudits(allowTenantCatalogs: false)
  }

  func runAudits(allowTenantCatalogs: Bool) async throws -> [AuditOutcome] {
    let models = loadModelsSafe()
    let audits = try loadAudits()
    let sharedAudits = LakeDriftChecker.auditsForScope(audits, models: models, scope: .shared)
    let tenantAliases = config.tenants.values
      .map(\.catalogAlias)
      .filter { $0.lowercased() != config.lake.alias.lowercased() }
    var outcomes = await evaluateAudits(
      sharedAudits,
      catalogPrefix: config.lake.alias,
      executor: executor,
      deniedCatalogPrefixes: tenantAliases
    )
    guard allowTenantCatalogs else { return outcomes }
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
    namePrefix: String? = nil,
    deniedCatalogPrefixes: [String] = []
  ) async -> [AuditOutcome] {
    var outcomes: [AuditOutcome] = []
    for audit in audits {
      let displayName = namePrefix.map { "\($0) \(audit.name)" } ?? audit.name
      let sql = audit.sqlBody.replacingOccurrences(of: "{{this_model}}", with: audit.modelName ?? "")
      do {
        let compiled = try ArisooSQLCompiler.compile(sql, catalogPrefix: catalogPrefix)
        try SQLReadOnlyGuard.validate(compiled.sql, deniedCatalogPrefixes: deniedCatalogPrefixes)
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
    try await ModelRunner.plan(
      models: loadModelsSafe().filter { $0.scope == .shared }, executor: executor)
  }

  func applyModels(
    only: [String]?, startDS: String?, endDS: String?
  ) async throws -> [ModelRunOutcome] {
    let audits = try loadAudits()
    let models = try SQLModelParser.loadModels(from: config.resolvedPath(config.lake.modelsDirectory))
    let rwEngine = try ArisooCLI.makeReadWriteEngine(for: config, includeFederation: true)
    do {
      let outcomes = try await ModelRunner.apply(
        models: models,
        audits: audits,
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
      audits: loadAudits(),
      existingModels: loadModelsSafe(),
      executor: executor
    )
  }

  func lineageGraph() async -> JSONValue {
    let models = loadModelsSafe()
    let graph: LineageGraph
    do {
      graph = try LineageGraph(models: models)
    } catch {
      return .object([
        "nodes": .array([]),
        "edges": .array([]),
        "error": .string(error.localizedDescription),
      ])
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
      for up in graph.upstream(of: LineageGraph.modelKey(model)) {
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

  func compileSQL(_ sql: String, params: [String: String]) throws -> JSONValue {
    let compiled = try ArisooSQLCompiler.compile(sql, params: params, catalogPrefix: config.lake.alias)
    let formatted = ArisooSQLCompiler.format(compiled.sql, catalogPrefix: config.lake.alias)
    return .object([
      "sql": .string(formatted), "originalSql": .string(sql), "changed": .bool(sql != formatted),
      "usedFeatures": .array(compiled.usedFeatures.map(JSONValue.string)),
      "references": .array(compiled.references.map(JSONValue.string)),
    ])
  }

  func listCatalogs() async -> [JSONValue] {
    await listCatalogs(allowTenantCatalogs: false)
  }

  func listCatalogs(allowTenantCatalogs: Bool) async -> [JSONValue] {
    var result: [JSONValue] = [
      .object([
        "alias": .string(config.lake.alias),
        "tenant": .string("shared"),
        "label": .string("\(config.lake.alias) (shared)"),
        "default": .bool(true),
        "readOnly": .bool(true),
      ])
    ]
    if allowTenantCatalogs {
      for id in config.tenants.keys.sorted() {
        guard let t = config.tenants[id] else { continue }
        result.append(.object([
          "alias": .string(t.catalogAlias),
          "tenant": .string(t.id),
          "label": .string("\(t.catalogAlias) (\(t.id))"),
          "default": .bool(false),
          "readOnly": .bool(true),
        ]))
      }
    }
    return result
  }

  func catalogMetadata() async throws -> JSONValue {
    try await catalogMetadata(
      catalog: nil, schema: nil, table: nil, search: nil, includeDetails: nil,
      allowTenantCatalogs: false
    )
  }

  func catalogMetadata(
    schema: String?, table: String?, search: String?, includeDetails: Bool?
  ) async throws -> JSONValue {
    try await catalogMetadata(
      catalog: nil, schema: schema, table: table, search: search, includeDetails: includeDetails,
      allowTenantCatalogs: false
    )
  }

  func catalogMetadata(
    catalog requestedCatalog: String?, schema: String?, table: String?, search: String?,
    includeDetails: Bool?
  ) async throws -> JSONValue {
    try await catalogMetadata(
      catalog: requestedCatalog, schema: schema, table: table, search: search,
      includeDetails: includeDetails, allowTenantCatalogs: false
    )
  }

  func catalogMetadata(
    catalog requestedCatalog: String?, schema: String?, table: String?, search: String?,
    includeDetails: Bool?, allowTenantCatalogs: Bool
  ) async throws -> JSONValue {
    let target = try resolveWebCatalog(requestedCatalog, allowTenantCatalogs: allowTenantCatalogs)
    do {
      let value = try await queryCatalogMetadata(
        target: target, schema: schema, table: table, search: search, includeDetails: includeDetails,
        allowTenantCatalogs: allowTenantCatalogs
      )
      if let closeable = target.ownedEngine { await closeable.close() }
      return value
    } catch {
      if let closeable = target.ownedEngine { await closeable.close() }
      throw error
    }
  }

  private func queryCatalogMetadata(
    target: ResolvedWebCatalog, schema: String?, table: String?, search: String?,
    includeDetails: Bool?, allowTenantCatalogs: Bool
  ) async throws -> JSONValue {
    let alias = ArisooEngine.sqlSingleQuoted(target.alias.lowercased())
    let models = loadModelsSafe().filter { $0.scope == target.scope }
    let documented = models.compactMap { model -> String? in
      guard let search, model.doc?.localizedCaseInsensitiveContains(search) == true else {
        return nil
      }
      return "\(model.schemaName).\(model.tableName)".lowercased()
    }
    let selection = catalogSelection(
      catalog: "lower(t.table_catalog) = \(alias)", schema: schema, table: table, search: search,
      documented: documented, documentCatalog: target.alias
    )
    let tableResult = try await target.executor.query(
      selection, budget: QueryBudget(maxRows: 1000, maxBytes: 128_000, timeoutSeconds: 15))
    var tableTypes: [String: String] = [:]
    var schemas: [String: [String: [JSONValue]]] = [:]
    for row in tableResult.rows {
      let parts = row.map(\.textRepresentation)
      let name = "\(parts[1]).\(parts[2])"
      tableTypes[name] = parts[3] == "VIEW" ? "VIEW" : "TABLE"
      schemas[parts[1], default: [:]][parts[2]] = []
    }
    if includeDetails != false, !tableResult.rows.isEmpty {
      let columns = try await target.executor.query(
        catalogColumns(for: tableResult.rows),
        budget: QueryBudget(maxRows: 8000, maxBytes: 768_000, timeoutSeconds: 15))
      for row in columns.rows {
        let parts = row.map(\.textRepresentation)
        schemas[parts[1], default: [:]][parts[2], default: []].append(
          .object(["name": .string(parts[3]), "type": .string(parts[4])]))
      }
    }

    let modelMap = Dictionary(
      models.map { ("\($0.schemaName).\($0.tableName)".lowercased(), $0) },
      uniquingKeysWith: { first, _ in first }
    )
    let freshnessMap: [String: FreshnessStatus]
    let graph = includeDetails == false ? nil : (try? LineageGraph(models: models))
    let selectedModels = models.filter {
      tableTypes["\($0.schemaName).\($0.tableName)"] != nil
    }
    if target.scope == .shared, includeDetails != false,
      let statuses = try? await checkFreshnessWithTableFallback(
        models: selectedModels, config: config, executor: target.executor
      )
    {
      freshnessMap = Dictionary(
        statuses.map { ($0.model.lowercased(), $0) },
        uniquingKeysWith: { first, _ in first }
      )
    } else {
      freshnessMap = [:]
    }
    let stats = (target.scope == .shared && includeDetails != false)
      ? await loadDuckLakeStorageStats() : DuckLakeStorageStats()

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
          if let doc = m.doc {
            obj["doc"] = .string(includeDetails == false ? String(doc.prefix(80)) : doc)
          }
          if includeDetails != false {
            let dependencies = graph?.upstream(of: m.name) ?? m.dependencies
            obj["dependsOn"] = .array(dependencies.map(JSONValue.string))
          }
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
      "catalog": .string(target.alias),
      "catalogs": .array(await listCatalogs(allowTenantCatalogs: allowTenantCatalogs)),
      "summary": .object(summary),
      "schemas": .array(schemaList),
    ])
  }

  func explainSQL(_ sql: String, analyze: Bool) async throws -> JSONValue {
    try await explainSQL(sql, analyze: analyze, catalog: nil, allowTenantCatalogs: false)
  }

  func explainSQL(_ sql: String, analyze: Bool, catalog: String?) async throws -> JSONValue {
    try await explainSQL(sql, analyze: analyze, catalog: catalog, allowTenantCatalogs: false)
  }

  func explainSQL(
    _ sql: String, analyze: Bool, catalog: String?, allowTenantCatalogs: Bool
  ) async throws -> JSONValue {
    let explicitRequested = catalog?.trimmingCharacters(in: .whitespacesAndNewlines)
    let isImplicitOrShared = explicitRequested == nil
      || explicitRequested!.isEmpty
      || explicitRequested!.lowercased() == config.lake.alias.lowercased()
      || explicitRequested!.lowercased() == "shared"
    do {
      return try await executeExplainSQL(sql, analyze: analyze, catalog: catalog, allowTenantCatalogs: allowTenantCatalogs)
    } catch {
      guard allowTenantCatalogs, isImplicitOrShared, !config.tenants.isEmpty else {
        throw error
      }
      let msg = error.localizedDescription
      if let cat = TenantCatalogResolver.extractMissingCatalogName(from: msg),
        let match = config.tenants.values.first(where: {
          $0.catalogAlias.lowercased() == cat.lowercased() || $0.id.lowercased() == cat.lowercased()
        })
      {
        return try await executeExplainSQL(sql, analyze: analyze, catalog: match.catalogAlias, allowTenantCatalogs: true)
      }
      if let missingTable = TenantCatalogResolver.extractMissingTableName(from: msg) {
        let matches = await findMatchingTenantCatalogs(for: missingTable)
        if matches.count == 1 {
          return try await executeExplainSQL(sql, analyze: analyze, catalog: matches[0], allowTenantCatalogs: true)
        } else if matches.count > 1 {
          let qualified = matches.map { "\($0).\(missingTable)" }.joined(separator: ", ")
          throw ArisooError.invalidSQL(
            "Table '\(missingTable)' exists in multiple tenant catalogs. Qualify it as: \(qualified)."
          )
        }
      }
      throw error
    }
  }

  private func executeExplainSQL(
    _ sql: String, analyze: Bool, catalog: String?, allowTenantCatalogs: Bool
  ) async throws -> JSONValue {
    let target = try resolveWebCatalog(catalog, allowTenantCatalogs: allowTenantCatalogs)
    do {
      let compiled = try ArisooSQLCompiler.compile(sql, catalogPrefix: target.alias)
      let denied = allowTenantCatalogs ? [] : config.tenants.values.map(\.catalogAlias)
      try SQLReadOnlyGuard.validate(compiled.sql, deniedCatalogPrefixes: denied)
      let prefix = analyze ? "EXPLAIN (ANALYZE, FORMAT JSON) " : "EXPLAIN (FORMAT JSON) "
      let budget = QueryBudget.clampedMCP(maxRows: 50, maxBytes: 512_000, timeoutSeconds: 20)
      let table = try await target.executor.query(prefix + compiled.sql, budget: budget)
      let raw = table.rows.compactMap { $0.last?.textRepresentation }.joined(separator: "\n")
      let parsed = try? JSONDecoder().decode(JSONValue.self, from: Data(raw.utf8))
      var obj: [String: JSONValue] = [
        "mode": .string(analyze ? "analyze" : "explain"),
        "elapsedMs": .number(table.elapsedMs),
        "catalog": .string(target.alias),
      ]
      if let parsed { obj["plan"] = parsed } else { obj["rawText"] = .string(raw) }
      if !compiled.usedFeatures.isEmpty { obj["compiledSql"] = .string(compiled.sql) }
      if let closeable = target.ownedEngine { await closeable.close() }
      return .object(obj)
    } catch {
      if let closeable = target.ownedEngine { await closeable.close() }
      throw error
    }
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
      "auditsCount": .integer(Int64((try? loadAudits().count) ?? 0)),
      "jobsCount": .integer(Int64(config.jobs.count)),
      "tenantsCount": .integer(Int64(config.tenants.count)),
    ])
  }

  func freshness() async throws -> [FreshnessStatus] {
    var statuses = try await checkFreshnessWithTableFallback(
      models: loadModelsSafe(), config: config, executor: executor
    )
    if let ledger = try? openLedger(),
      let overrides = try? await ledger.listFreshnessSLAs(),
      !overrides.isEmpty
    {
      statuses = FreshnessChecker.mergeSLAOverrides(statuses: statuses, overrides: overrides)
    }
    return statuses
  }

  func listFreshnessSLAs() async throws -> [FreshnessSLARecord] {
    let overrides: [FreshnessSLARecord]
    if let ledger = try? openLedger(), let rows = try? await ledger.listFreshnessSLAs() {
      overrides = rows
    } else {
      overrides = []
    }
    if let rawTable = config.lake.freshnessExpectationsTable?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawTable.isEmpty
    {
      let qualified = try Self.qualifiedFreshnessTable(alias: config.lake.alias, table: rawTable)
      let sql = "SELECT source, job, max_age_minutes, note FROM \(qualified) ORDER BY source ASC"
      let result = try await executor.query(
        sql, budget: QueryBudget(maxRows: 1000, maxBytes: 128_000, timeoutSeconds: 10)
      )
      let base = result.rows.compactMap { row -> FreshnessSLARecord? in
        guard row.count >= 4, row[0] != .null else { return nil }
        let source = row[0].textRepresentation
        let job = row[1] == .null ? nil : row[1].textRepresentation
        let rawAge: Int? = row[2] == .null ? nil : Int(row[2].textRepresentation)
        let disabled = rawAge == nil || (rawAge ?? 0) <= 0
        let note = row[3] == .null ? nil : row[3].textRepresentation
        return FreshnessSLARecord(
          source: source, job: job, maxAgeMinutes: disabled ? 0 : (rawAge ?? 0),
          slaDisabled: disabled, note: note
        )
      }
      return FreshnessChecker.mergeSLARecords(base: base, overrides: overrides)
    }
    return overrides
  }

  func upsertFreshnessSLA(_ record: FreshnessSLARecord) async throws -> FreshnessSLARecord {
    let source = record.source.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !source.isEmpty else {
      throw ArisooError.invalidConfig("Freshness SLA source is required.")
    }
    let disabled = record.slaDisabled || record.maxAgeMinutes <= 0
    let normalized = FreshnessSLARecord(
      source: source,
      job: record.job,
      maxAgeMinutes: disabled ? 0 : record.maxAgeMinutes,
      slaDisabled: disabled,
      note: record.note
    )
    // ALWAYS persist authoritatively to SQLite ledger FIRST so overrides survive CSV/seed reloads.
    let ledger = try openLedger()
    try await ledger.upsertFreshnessSLA(normalized)

    if let rawTable = config.lake.freshnessExpectationsTable?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawTable.isEmpty
    {
      let qualified = try Self.qualifiedFreshnessTable(alias: config.lake.alias, table: rawTable)
      let q = ArisooEngine.sqlSingleQuoted
      let jobSQL = normalized.job.map(q) ?? "NULL"
      let maxAgeSQL = normalized.slaDisabled ? "NULL" : String(normalized.maxAgeMinutes)
      let noteSQL = normalized.note.map(q) ?? "NULL"
      do {
        let rwEngine = try ArisooCLI.makeReadWriteEngine(for: config, includeFederation: false)
        do {
          try await rwEngine.execute(
            "DELETE FROM \(qualified) WHERE lower(source) = lower(\(q(source)))",
            timeoutSeconds: 30
          )
          try await rwEngine.execute(
            "INSERT INTO \(qualified) (source, job, max_age_minutes, note) VALUES (\(q(source)), \(jobSQL), \(maxAgeSQL), \(noteSQL))",
            timeoutSeconds: 30
          )
          let opsFresh = "\(ArisooEngine.sqlIdentifier(config.lake.alias)).ops.data_freshness"
          let staleExpr = normalized.slaDisabled
            ? "FALSE"
            : "coalesce(age_minutes > \(normalized.maxAgeMinutes), TRUE)"
          try? await rwEngine.execute(
            "UPDATE \(opsFresh) SET max_age_minutes = \(maxAgeSQL), is_stale = \(staleExpr) WHERE lower(source) = lower(\(q(source)))",
            timeoutSeconds: 15
          )
          await rwEngine.close()
        } catch {
          await rwEngine.close()
          throw error
        }
      } catch {
        fputs("Warning: SLA '\(source)' saved durably to SQLite ledger, but mirroring to \(rawTable) failed: \(error.localizedDescription)\n", stderr)
      }
    }
    return normalized
  }

  private static func qualifiedFreshnessTable(alias: String, table: String) throws -> String {
    let parts = table.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    guard (1...2).contains(parts.count),
      parts.allSatisfy({ $0.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) != nil })
    else {
      throw ArisooError.invalidConfig("Invalid freshness_expectations_table '\(table)'.")
    }
    let all = [alias] + parts
    return all.map(ArisooEngine.sqlIdentifier).joined(separator: ".")
  }

  func listTenants() async -> [String] {
    ["shared"] + config.tenants.keys.sorted()
  }

  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    try await runReadOnlySQL(sql, maxRows: maxRows, catalog: nil, allowTenantCatalogs: false)
  }

  func runReadOnlySQL(_ sql: String, maxRows: Int, catalog: String?) async throws -> QueryTable {
    try await runReadOnlySQL(sql, maxRows: maxRows, catalog: catalog, allowTenantCatalogs: false)
  }

  func runReadOnlySQL(
    _ sql: String, maxRows: Int, catalog: String?, allowTenantCatalogs: Bool
  ) async throws -> QueryTable {
    let explicitRequested = catalog?.trimmingCharacters(in: .whitespacesAndNewlines)
    let isImplicitOrShared = explicitRequested == nil
      || explicitRequested!.isEmpty
      || explicitRequested!.lowercased() == config.lake.alias.lowercased()
      || explicitRequested!.lowercased() == "shared"
    do {
      return try await executeReadOnlySQL(sql, maxRows: maxRows, catalog: catalog, allowTenantCatalogs: allowTenantCatalogs)
    } catch {
      guard allowTenantCatalogs, isImplicitOrShared, !config.tenants.isEmpty else {
        throw error
      }
      let msg = error.localizedDescription
      if let cat = TenantCatalogResolver.extractMissingCatalogName(from: msg),
        let match = config.tenants.values.first(where: {
          $0.catalogAlias.lowercased() == cat.lowercased() || $0.id.lowercased() == cat.lowercased()
        })
      {
        return try await executeReadOnlySQL(sql, maxRows: maxRows, catalog: match.catalogAlias, allowTenantCatalogs: true)
      }
      if let missingTable = TenantCatalogResolver.extractMissingTableName(from: msg) {
        let matches = await findMatchingTenantCatalogs(for: missingTable)
        if matches.count == 1 {
          return try await executeReadOnlySQL(sql, maxRows: maxRows, catalog: matches[0], allowTenantCatalogs: true)
        } else if matches.count > 1 {
          let qualified = matches.map { "\($0).\(missingTable)" }.joined(separator: ", ")
          throw ArisooError.invalidSQL(
            "Table '\(missingTable)' exists in multiple tenant catalogs. Qualify it as: \(qualified)."
          )
        }
      }
      throw error
    }
  }

  private func executeReadOnlySQL(
    _ sql: String, maxRows: Int, catalog: String?, allowTenantCatalogs: Bool
  ) async throws -> QueryTable {
    let target = try resolveWebCatalog(catalog, allowTenantCatalogs: allowTenantCatalogs)
    do {
      let compiled = try ArisooSQLCompiler.compile(sql, catalogPrefix: target.alias)
      let denied = allowTenantCatalogs ? [] : config.tenants.values.map(\.catalogAlias)
      try SQLReadOnlyGuard.validate(compiled.sql, deniedCatalogPrefixes: denied)
      let budget = QueryBudget.clampedMCP(maxRows: maxRows, maxBytes: 65_536, timeoutSeconds: 15)
      let table = try await target.executor.query(compiled.sql, budget: budget)
      if let closeable = target.ownedEngine { await closeable.close() }
      return table
    } catch {
      if let closeable = target.ownedEngine { await closeable.close() }
      throw error
    }
  }

  private func findMatchingTenantCatalogs(for tableRef: String) async -> [String] {
    let parts = tableRef.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 2 || parts.count == 1 else { return [] }
    let targetSchema = parts.count == 2 ? parts[0].lowercased() : nil
    let targetTable = parts.last!.lowercased()
    var matched: [String] = []
    for id in config.tenants.keys.sorted() {
      guard let tenant = config.tenants[id] else { continue }
      guard let engine = try? ArisooCLI.makeReadOnlyEngine(
        for: config, tenant: .tenant(id), includeFederation: false
      ) else { continue }
      let q = ArisooEngine.sqlSingleQuoted
      let schemaClause = targetSchema.map { "AND lower(table_schema) = \(q($0))" } ?? ""
      let probeSQL = """
        SELECT 1 FROM information_schema.tables
        WHERE lower(table_catalog) = \(q(tenant.catalogAlias.lowercased()))
          \(schemaClause)
          AND lower(table_name) = \(q(targetTable))
        LIMIT 1
        """
      if let res = try? await engine.query(
        probeSQL, budget: QueryBudget(maxRows: 1, maxBytes: 256, timeoutSeconds: 5)
      ), !res.rows.isEmpty {
        matched.append(tenant.catalogAlias)
      }
      await engine.close()
    }
    return matched
  }

  private struct ResolvedWebCatalog {
    let alias: String
    let scope: TenantScope
    let executor: any QueryExecutor
    let ownedEngine: ArisooEngine?
  }

  private func resolveWebCatalog(
    _ requested: String?,
    allowTenantCatalogs: Bool = false
  ) throws -> ResolvedWebCatalog {
    guard let trimmed = requested?.trimmingCharacters(in: .whitespacesAndNewlines),
      !trimmed.isEmpty
    else {
      return ResolvedWebCatalog(
        alias: config.lake.alias, scope: .shared, executor: executor, ownedEngine: nil
      )
    }
    let lower = trimmed.lowercased()
    if lower == config.lake.alias.lowercased() || lower == "shared" {
      return ResolvedWebCatalog(
        alias: config.lake.alias, scope: .shared, executor: executor, ownedEngine: nil
      )
    }
    if let match = config.tenants.values.first(where: {
      $0.catalogAlias.lowercased() == lower || $0.id.lowercased() == lower
    }) {
      guard allowTenantCatalogs else {
        throw ArisooError.securityViolation(
          "Private session is locked. Unlock to access tenant catalog '\(match.catalogAlias)'."
        )
      }
      let tenantEngine = try ArisooCLI.makeReadOnlyEngine(
        for: config, tenant: .tenant(match.id), includeFederation: false
      )
      return ResolvedWebCatalog(
        alias: match.catalogAlias, scope: .tenant(match.id),
        executor: tenantEngine, ownedEngine: tenantEngine
      )
    }
    guard allowTenantCatalogs else {
      throw ArisooError.securityViolation(
        "Private session is locked. Only shared catalog '\(config.lake.alias)' is allowed."
      )
    }
    throw ArisooError.invalidConfig(
      "Unknown catalog '\(trimmed)'. Choose \(config.lake.alias) or a configured tenant catalog."
    )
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

  func revealSecret(name: String, namespace: String) async throws -> String {
    guard let value = try config.makeKeychainProvider().secret(named: name, namespace: namespace) else {
      throw ArisooError.notFound("Secret '\(name)' in '\(namespace)'")
    }
    return value
  }

  func setSecret(name: String, value: String, namespace: String) async throws {
    try config.makeKeychainProvider().setSecret(named: name, value: value, namespace: namespace)
  }

  func deleteSecret(name: String, namespace: String) async throws {
    try config.makeKeychainProvider().deleteSecret(named: name, namespace: namespace)
  }

  func listMCPProfiles() async -> [JSONValue] {
    config.mcpProfiles.values.sorted { $0.name < $1.name }.map(\.jsonValue)
  }

  func resolveDoc(ref: String) async throws -> DocResolveResult {
    try await docResolver.resolve(ref: ref, executor: executor)
  }

  func openDoc(ref: String, thumb: Bool) async throws -> DocOpenPayload {
    try await docResolver.open(ref: ref, thumb: thumb, executor: executor)
  }

  func translateMemory(
    nodeId: String, lang: String, title: String, content: String
  ) async throws -> MemoryTranslationResponse {
    if let cache = translationCache {
      return try await cache.translate(nodeId: nodeId, lang: lang, title: title, content: content)
    }
    let ledgerPath = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
      .appendingPathComponent("runs.sqlite3").path
    let transCfg = config.memory?.translation ?? MemoryTranslationConfig()
    let transEndpoints = transCfg.endpoints.compactMap { raw -> MemoryTranslationCache.LocalEndpoint? in
      guard let url = URL(string: raw), let host = url.host else { return nil }
      let name = url.port == 1234 ? "lmstudio" : (url.port == 8080 ? "mlx" : (url.port == 11434 ? "ollama" : host))
      return MemoryTranslationCache.LocalEndpoint(name: name, baseURL: url)
    }
    let cache = try MemoryTranslationCache(
      sqlitePath: ledgerPath,
      endpoints: transEndpoints.isEmpty ? MemoryTranslationCache.defaultEndpoints : transEndpoints,
      geminiAPIKeyFile: transCfg.geminiAPIKeyFile,
      geminiModel: transCfg.geminiModel
    )
    return try await cache.translate(nodeId: nodeId, lang: lang, title: title, content: content)
  }

  func workItemOverrides() async -> [String: String] {
    if let store = workItemOverrideStore {
      return await store.allOverrides()
    }
    let ledgerPath = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
      .appendingPathComponent("runs.sqlite3").path
    guard let store = try? WorkItemOverrideStore(sqlitePath: ledgerPath) else { return [:] }
    return await store.allOverrides()
  }

  func setWorkItemStatus(taskKey: String, status: String) async throws -> JSONValue {
    let store: WorkItemOverrideStore
    if let existing = workItemOverrideStore {
      store = existing
    } else {
      let ledgerPath = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
        .appendingPathComponent("runs.sqlite3").path
      store = try WorkItemOverrideStore(sqlitePath: ledgerPath)
    }
    let saved = try await store.setStatus(status, for: taskKey)
    return .object([
      "ok": .bool(true),
      "taskKey": .string(saved.taskKey),
      "status": .string(saved.status),
      "updatedAt": .string(saved.updatedAt),
    ])
  }

  func exportWorkItems(items: [WorkItemSummary], title: String, writeToDisk: Bool) async throws -> JSONValue {
    let exported = WorkItemMarkdownExporter.export(items: items, title: title)
    let filename = config.workItemsSync.filename
    var writtenPath: JSONValue = .null
    if writeToDisk, let rawDir = config.workItemsSync.directory?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawDir.isEmpty
    {
      let dirPath = config.resolvedPath(rawDir)
      let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
      try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
      let safeName = URL(fileURLWithPath: filename).lastPathComponent
      let fileURL = dirURL.appendingPathComponent(safeName.isEmpty ? "arisoo-work-items.md" : safeName)
      try AtomicFile.write(Data(exported.markdown.utf8), to: fileURL)
      writtenPath = .string(fileURL.path)
    }
    return .object([
      "ok": .bool(true),
      "filename": .string(filename),
      "markdown": .string(exported.markdown),
      "notion": exported.notion,
      "writtenPath": writtenPath,
      "count": .integer(Int64(items.count)),
    ])
  }

  func runMemoryUpkeep(dryRun: Bool) async throws -> JSONValue {
    var args = ["upkeep"]
    if dryRun { args.append("--dry-run") }
    return try await runArtesianSubcommand(args: args, dryRun: dryRun, label: "upkeep")
  }

  func runMemoryDream(dryRun: Bool) async throws -> JSONValue {
    let day = String(ISO8601DateFormatter().string(from: .now).prefix(10))
    let outDir = artesianTelemetryDirectory
      .appendingPathComponent("dreams", isDirectory: true)
      .appendingPathComponent("\(day)-arisoo", isDirectory: true)
    try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    var args = ["dream", "--out", outDir.path]
    if dryRun { args.append("--dry-run") }
    return try await runArtesianSubcommand(args: args, dryRun: dryRun, label: "dream")
  }

  func hostServices(
    kind: String?, contour: String?, state: String?, homelabOnly: Bool, query: String, refresh: Bool
  ) async throws -> JSONValue {
    let registry = hostRegistry
    let filter = HostServiceFilter(
      kind: kind, contour: contour, state: state, homelabOnly: homelabOnly, query: query
    )
    let items = await Task.detached(priority: .utility) {
      registry.listServices(filter: filter, refresh: refresh)
    }.value
    return .object([
      "services": try JSONValue.from(items),
      "total": .integer(Int64(items.count)),
    ])
  }

  func hostServiceDetail(id: String) async throws -> JSONValue {
    let registry = hostRegistry
    let detail = await Task.detached(priority: .utility) { registry.detail(id: id) }.value
    guard let detail else { throw ArisooError.notFound("Host service '\(id)' not found.") }
    return try JSONValue.from(detail)
  }

  func hostServiceLogs(id: String, stream: String, lines: Int) async throws -> JSONValue {
    let registry = hostRegistry
    let res = try await Task.detached(priority: .utility) {
      try registry.readLogs(id: id, stream: stream, lines: lines)
    }.value
    return try JSONValue.from(res)
  }

  func hostServiceAction(id: String, action: String, confirmProtected: Bool) async throws -> JSONValue {
    guard let parsed = HostServiceAction(rawValue: action.lowercased()) else {
      throw ArisooError.invalidData("Unsupported action '\(action)'.")
    }
    let registry = hostRegistry
    do {
      let msg = try await Task.detached(priority: .utility) {
        try registry.performAction(id: id, action: parsed, viaMCP: false, confirmProtected: confirmProtected)
      }.value
      if let ledger = try? openLedger() {
        try? await ledger.recordHostServiceAudit(
          serviceID: id, action: parsed.rawValue, actor: "web-admin", ok: true, detail: msg
        )
      }
      return .object(["ok": .bool(true), "id": .string(id), "action": .string(parsed.rawValue), "message": .string(msg)])
    } catch {
      if let ledger = try? openLedger() {
        try? await ledger.recordHostServiceAudit(
          serviceID: id, action: parsed.rawValue, actor: "web-admin", ok: false, detail: error.localizedDescription
        )
      }
      throw error
    }
  }

  func hostServiceUpsertPlist(label: String, plistXML: String, reload: Bool) async throws -> JSONValue {
    let registry = hostRegistry
    do {
      let path = try await Task.detached(priority: .utility) {
        try registry.upsertUserPlist(label: label, plistXML: plistXML, reload: reload)
      }.value
      if let ledger = try? openLedger() {
        try? await ledger.recordHostServiceAudit(
          serviceID: "launchd_user:\(label)", action: "upsert_plist", actor: "web-admin", ok: true, detail: path
        )
      }
      return .object(["ok": .bool(true), "label": .string(label), "path": .string(path)])
    } catch {
      if let ledger = try? openLedger() {
        try? await ledger.recordHostServiceAudit(
          serviceID: "launchd_user:\(label)", action: "upsert_plist", actor: "web-admin", ok: false, detail: error.localizedDescription
        )
      }
      throw error
    }
  }

  func hostPorts(port: Int?, proto: String?, state: String?) async throws -> JSONValue {
    let registry = hostRegistry
    let snap = await Task.detached(priority: .utility) { registry.snapshot(refresh: false) }.value
    let filtered = snap.ports.filter { b in
      if let port, b.port != port { return false }
      if let proto, !proto.isEmpty, proto != "all", b.proto.lowercased() != proto.lowercased() { return false }
      if let state, !state.isEmpty, state != "all", b.state.lowercased() != state.lowercased() { return false }
      return true
    }
    return .object([
      "ports": try JSONValue.from(filtered),
      "total": .integer(Int64(filtered.count)),
    ])
  }

  func hostDrift() async throws -> JSONValue {
    let registry = hostRegistry
    let snap = await Task.detached(priority: .utility) { registry.snapshot(refresh: false) }.value
    let auditRows: [JSONValue] = (try? await openLedger().listHostServiceAudit(limit: 100))?.map { row in
      .object(row.mapValues(JSONValue.string))
    } ?? []
    var obj = (try JSONValue.from(snap.drift)).objectValue ?? [:]
    obj["audit"] = .array(auditRows)
    return .object(obj)
  }

  private func runArtesianSubcommand(args: [String], dryRun: Bool, label: String) async throws -> JSONValue {
    let configured = config.memory?.cliCommand?.trimmingCharacters(in: .whitespacesAndNewlines)
    let binCandidates = [
      configured,
      "/opt/homebrew/bin/artesian",
      "/usr/local/bin/artesian",
      FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/artesian").path,
    ].compactMap { $0 }.filter { !$0.isEmpty }
    guard let executable = binCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
      throw ArisooError.notFound("artesian binary not found (checked configured cli_command and standard bin paths).")
    }

    let started = Date()
    let outcome = try await Task.detached(priority: .utility) { () -> (Int32, String, String, Bool) in
      let proc = Process()
      proc.executableURL = URL(fileURLWithPath: executable)
      proc.arguments = args
      let outPipe = Pipe()
      let errPipe = Pipe()
      proc.standardOutput = outPipe
      proc.standardError = errPipe
      try proc.run()

      let deadline = Date().addingTimeInterval(60)
      var timedOut = false
      while proc.isRunning {
        if Date() >= deadline {
          timedOut = true
          proc.terminate()
          break
        }
        try? await Task.sleep(for: .milliseconds(100))
      }
      proc.waitUntilExit()
      let stdoutData = outPipe.fileHandleForReading.readDataToEndOfFile()
      let stderrData = errPipe.fileHandleForReading.readDataToEndOfFile()
      let out = String(decoding: stdoutData.prefix(64_000), as: UTF8.self)
      let err = String(decoding: stderrData.prefix(16_000), as: UTF8.self)
      return (proc.terminationStatus, out, err, timedOut)
    }.value

    let durationMs = Date().timeIntervalSince(started) * 1000.0
    let ok = !outcome.3 && outcome.0 == 0
    let summary: String
    if outcome.3 {
      summary = "Timed out after 60s running artesian \(label)."
    } else if ok {
      summary = outcome.1.split(whereSeparator: \.isNewline).first.map(String.init)
        ?? "artesian \(label) completed (\(dryRun ? "dry-run" : "applied"))."
    } else {
      summary = outcome.2.split(whereSeparator: \.isNewline).first.map(String.init)
        ?? "artesian \(label) exited with status \(outcome.0)."
    }
    return .object([
      "ok": .bool(ok),
      "command": .string(([executable] + args).joined(separator: " ")),
      "action": .string(label),
      "dryRun": .bool(dryRun),
      "timedOut": .bool(outcome.3),
      "exitCode": .integer(Int64(outcome.0)),
      "durationMs": .number((durationMs * 10).rounded() / 10),
      "stdout": .string(outcome.1),
      "stderr": .string(outcome.2),
      "summary": .string(summary),
    ])
  }

  private func openLedger() throws -> RunLedger {
    let ledgerPath = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
      .appendingPathComponent("runs.sqlite3").path
    return try RunLedger(path: ledgerPath)
  }

  private func loadModelsSafe() -> [ModelSpec] {
    (try? SQLModelParser.loadModels(from: config.resolvedPath(config.lake.modelsDirectory))) ?? []
  }

  private func loadAudits() throws -> [AuditSpec] {
    try SQLModelParser.loadAudits(from: config.resolvedPath(config.lake.auditsDirectory))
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


private func catalogSelection(
  catalog: String, schema: String?, table: String?, search: String?,
  documented: [String], documentCatalog: String
) -> String {
  let quote = ArisooEngine.sqlSingleQuoted
  var filters = [catalog, "NOT starts_with(t.table_schema, 'sqlmesh__')"]
  if let schema, !schema.isEmpty {
    filters.append("lower(t.table_schema) = \(quote(schema.lowercased()))")
  }
  if let table, !table.isEmpty {
    let name = quote(table.lowercased())
    filters.append("""
      (lower(t.table_name) = \(name) OR lower(t.table_schema || '.' || t.table_name) = \(name)
        OR lower(t.table_catalog || '.' || t.table_schema || '.' || t.table_name) = \(name))
      """)
  }
  if let search, !search.isEmpty {
    let needle = quote(search.lowercased())
    let docs = documented.isEmpty ? "" :
      " OR (lower(t.table_catalog) = \(quote(documentCatalog.lowercased()))"
      + " AND lower(t.table_schema || '.' || t.table_name) IN ("
      + documented.map(quote).joined(separator: ", ") + "))"
    filters.append("""
      (contains(lower(t.table_catalog || '.' || t.table_schema || '.' || t.table_name), \(needle))
        OR EXISTS (
          SELECT 1 FROM information_schema.columns c
          WHERE (c.table_catalog, c.table_schema, c.table_name)
            = (t.table_catalog, t.table_schema, t.table_name)
            AND contains(lower(c.column_name || ':' || c.data_type), \(needle))
        )\(docs))
      """)
  }
  return """
    SELECT t.table_catalog, t.table_schema, t.table_name, t.table_type
    FROM information_schema.tables t
    WHERE \(filters.joined(separator: " AND "))
    ORDER BY t.table_catalog, t.table_schema, t.table_name
    """
}

private func catalogColumns(for rows: [[CellValue]]) -> String {
  let keys = rows.map { row in
    "(" + row.prefix(3).map { ArisooEngine.sqlSingleQuoted($0.textRepresentation) }
      .joined(separator: ", ") + ")"
  }
  return """
    SELECT table_catalog, table_schema, table_name, column_name, data_type
    FROM information_schema.columns
    WHERE (table_catalog, table_schema, table_name) IN (\(keys.joined(separator: ", ")))
    ORDER BY table_catalog, table_schema, table_name, ordinal_position
    """
}

/// Pure helper extracting missing DuckDB table/catalog references for tenant auto-resolution.
enum TenantCatalogResolver {
  static func extractMissingTableName(from message: String) -> String? {
    // Matches: `Table with name raw.clue__cycles does not exist!` or `Table with name "raw"."clue__cycles" does not exist!`
    let patterns = [
      #"Table with name\s+"?([A-Za-z_][A-Za-z0-9_]*)"?\."?([A-Za-z_][A-Za-z0-9_]*)"?\s+does not exist"#,
      #"Table with name\s+"?([A-Za-z_][A-Za-z0-9_]*)"?\s+does not exist"#,
    ]
    for (idx, pattern) in patterns.enumerated() {
      guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
      let range = NSRange(message.startIndex..., in: message)
      guard let match = regex.firstMatch(in: message, range: range) else { continue }
      if idx == 0,
        let r1 = Range(match.range(at: 1), in: message),
        let r2 = Range(match.range(at: 2), in: message)
      {
        return "\(message[r1]).\(message[r2])"
      }
      if idx == 1, let r1 = Range(match.range(at: 1), in: message) {
        return String(message[r1])
      }
    }
    return nil
  }

  static func extractMissingCatalogName(from message: String) -> String? {
    let pattern = #"Catalog with name\s+"?([A-Za-z_][A-Za-z0-9_]*)"?\s+does not exist"#
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
    let range = NSRange(message.startIndex..., in: message)
    guard let match = regex.firstMatch(in: message, range: range),
      let r1 = Range(match.range(at: 1), in: message)
    else { return nil }
    return String(message[r1])
  }

  static func ambiguousTableError(tableRef: String, matchingCatalogs: [String]) -> String {
    let qualified = matchingCatalogs.sorted().map { "\($0).\(tableRef)" }.joined(separator: ", ")
    return "Table '\(tableRef)' exists in multiple tenant catalogs. Qualify it as: \(qualified)."
  }
}
