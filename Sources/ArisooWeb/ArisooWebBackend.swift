import ArisooCore
import ArisooSQL
import Foundation

/// Persisted keep-open allowlist for private memory collections (`0600` local state file).
public struct PrivateSessionSettings: Sendable, Codable, Equatable {
  public var keptOpenCollections: [String]
  public var keepOpenEnabled: Bool

  public init(keptOpenCollections: [String] = [], keepOpenEnabled: Bool = false) {
    self.keptOpenCollections = keptOpenCollections
    self.keepOpenEnabled = keepOpenEnabled
  }

  enum CodingKeys: String, CodingKey {
    case keptOpenCollections = "kept_open_collections"
    case keepOpenEnabled = "keep_open_enabled"
  }
}

/// Supplies project data and control-plane operations for the Arisoo web server.
public protocol ArisooWebBackend: Sendable {
  var projectName: String { get }
  var sharedCatalogAlias: String { get }
  var executor: any QueryExecutor { get }
  var memoryStore: (any MemoryStoreProvider)? { get }
  var memoryProviderRegistry: MemoryProviderRegistry? { get }
  func artesianSchedulerStatus() async -> ArtesianSchedulerStatus?
  var privateMemoryCollections: [String] { get }
  var privateSessionDefaultOpen: Bool { get }
  var artesianTelemetryDirectory: URL { get }
  func verifyMemoryUnlockToken(_ token: String) async -> Bool
  func memorySessionSigningKey() async -> Data?
  func memoryUnlockHint() async -> JSONValue?
  func privateSessionSettings() async -> PrivateSessionSettings
  func updatePrivateSessionSettings(_ settings: PrivateSessionSettings) async throws -> PrivateSessionSettings
  func health() async -> JSONValue
  func listJobs() async -> [JobSpec]
  func jobDetail(id: String) async throws -> JSONValue
  func recentRuns(limit: Int) async throws -> [JobRunRecord]
  func triggerJob(id: String) async throws -> JobRunRecord
  func listModels() async -> [ModelSpec]
  func listModelsWithCatalog(allowTenantCatalogs: Bool) async -> [JSONValue]

  /// Returns a graph with `nodes` (IDs or metadata objects) and `edges` (`from` and `to` IDs).
  func lineageGraph() async -> JSONValue

  func freshness() async throws -> [FreshnessStatus]
  func listTenants() async -> [String]

  /// Enforces the project's read-only SQL policy and applies the requested row limit.
  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable
  func runReadOnlySQL(_ sql: String, maxRows: Int, catalog: String?) async throws -> QueryTable
  func runReadOnlySQL(
    _ sql: String, maxRows: Int, catalog: String?, allowTenantCatalogs: Bool
  ) async throws -> QueryTable

  /// Returns a structured DuckDB JSON execution plan (`EXPLAIN [ANALYZE] (FORMAT JSON)`).
  func explainSQL(_ sql: String, analyze: Bool) async throws -> JSONValue
  func explainSQL(_ sql: String, analyze: Bool, catalog: String?) async throws -> JSONValue
  func explainSQL(
    _ sql: String, analyze: Bool, catalog: String?, allowTenantCatalogs: Bool
  ) async throws -> JSONValue

  // Extended Airflow/Dagster-grade control-plane methods with default implementations
  // so lightweight mocks and existing conformances remain source-compatible.
  func toggleJob(id: String, enabled: Bool) async throws -> JobSpec
  func triggerJob(id: String, params: [String: String]) async throws -> JobRunRecord
  func triggerJobAsync(id: String, params: [String: String]) async throws -> JobRunRecord
  func triggerAllJobs() async throws -> [JobRunRecord]
  func recentRuns(jobID: String?, status: String?, limit: Int) async throws -> [JobRunRecord]
  func runLogs(runID: String) async throws -> RunLogSnapshot?
  func listAudits() async -> [AuditSpec]
  func listSemanticEntries() async -> [JSONValue]
  func listSemanticEntries(unlocked: Bool) async -> [JSONValue]
  func runAudits() async throws -> [AuditOutcome]
  func runAudits(allowTenantCatalogs: Bool) async throws -> [AuditOutcome]
  func planModels() async throws -> [String]
  func applyModels(only: [String]?, startDS: String?, endDS: String?) async throws -> [ModelRunOutcome]
  func proposeModel(
    name: String, kind: String, sql: String, doc: String?
  ) async throws -> ModelProposalReport
  func listCatalogs() async -> [JSONValue]
  func listCatalogs(allowTenantCatalogs: Bool) async -> [JSONValue]
  func catalogMetadata() async throws -> JSONValue
  func catalogMetadata(
    schema: String?, table: String?, search: String?, includeDetails: Bool?
  ) async throws -> JSONValue
  func catalogMetadata(
    catalog: String?, schema: String?, table: String?, search: String?, includeDetails: Bool?
  ) async throws -> JSONValue
  func catalogMetadata(
    catalog: String?, schema: String?, table: String?, search: String?, includeDetails: Bool?,
    allowTenantCatalogs: Bool
  ) async throws -> JSONValue
  func listFreshnessSLAs() async throws -> [FreshnessSLARecord]
  func upsertFreshnessSLA(_ record: FreshnessSLARecord) async throws -> FreshnessSLARecord

  func listSources() async -> [FederationSource]
  func systemInfo() async throws -> JSONValue
  func compileSQL(_ sql: String, params: [String: String]) throws -> JSONValue
  func runMaintenance(deleteThreshold: Double, expireDays: Int) async throws -> JSONValue
  func runCatalogVacuum() async throws -> JSONValue
  func listDAGs() async -> [DAGMetadata]
  func listXCom(dagID: String?, runID: String?, limit: Int) async throws -> [XComEntry]
  func pushXCom(_ entry: XComEntry) async throws
  func deleteXCom(dagID: String, runID: String, taskID: String, key: String) async throws
  func listVariables() async throws -> [VariableRecord]
  func setVariable(key: String, value: String, description: String?) async throws
  func deleteVariable(key: String) async throws
  func secretNamespaces() async -> [String]
  func listSecrets() async -> [SecretDescriptor]
  func revealSecret(name: String, namespace: String) async throws -> String
  func setSecret(name: String, value: String, namespace: String) async throws
  func deleteSecret(name: String, namespace: String) async throws
  func listMCPProfiles() async -> [JSONValue]

  // v0.4.4 LLM Wiki, Pluggable Connectors, and Read-Only Graphify routes
  func wikiTree(unlocked: Bool) async throws -> JSONValue
  func wikiPage(path: String, unlocked: Bool) async throws -> JSONValue
  func wikiGraph(unlocked: Bool) async throws -> JSONValue
  func wikiLint(unlocked: Bool) async throws -> JSONValue
  func wikiRebuild() async throws -> JSONValue
  func listConnectors() async -> JSONValue
  func connectorAgents(id: String) async throws -> JSONValue
  func connectorRoutines(id: String, agentID: String?) async throws -> JSONValue
  func connectorOverview(id: String) async throws -> JSONValue
  func connectorRuns(id: String, routineID: String?, agentID: String?, limit: Int) async throws -> JSONValue
  func connectorMCP(id: String) async throws -> JSONValue
  func connectorUsage(id: String, days: Int) async throws -> JSONValue
  func connectorCreateRoutine(id: String, body: JSONValue) async throws -> JSONValue
  func connectorUpdateRoutine(id: String, routineID: String, body: JSONValue) async throws -> JSONValue
  func connectorDeleteRoutine(id: String, routineID: String, agentID: String) async throws -> JSONValue
  func connectorUpdateAgentSettings(id: String, agentID: String, body: JSONValue) async throws -> JSONValue
  func connectorUpdateAgentProfile(id: String, agentID: String, body: JSONValue) async throws -> JSONValue
  func connectorGetAgentInstructions(id: String, agentID: String) async throws -> JSONValue
  func connectorSetAgentInstructions(id: String, agentID: String, text: String) async throws -> JSONValue
  func connectorSendAgentMessage(id: String, agentID: String, body: JSONValue) async throws -> JSONValue
  func connectorGetDelivery(id: String, agentID: String, deliveryID: String) async throws -> JSONValue
  func connectorGetPending(id: String, agentID: String) async throws -> JSONValue
  func connectorAnswerPrompt(
    id: String, agentID: String, requestID: String, answers: [String: [String]]
  ) async throws -> JSONValue
  func connectorAnswerApproval(
    id: String, agentID: String, requestID: String, decision: String
  ) async throws -> JSONValue
  func connectorClearAgentContext(id: String, agentID: String) async throws -> JSONValue
  func connectorThreads(id: String, agentID: String?, limit: Int) async throws -> JSONValue
  func connectorThreadTranscript(id: String, threadID: String, limit: Int) async throws -> JSONValue
  func connectorRunDetail(id: String, runID: String) async throws -> JSONValue
  func connectorWebhooks(id: String, limit: Int) async throws -> JSONValue
  func connectorTriggerRoutine(id: String, routineID: String, body: JSONValue) async throws -> JSONValue
  func connectorCreateAgent(id: String, parentAgentID: String, body: JSONValue) async throws -> JSONValue
  func connectorCatalog(id: String) async throws -> JSONValue
  func connectorUpdateMCPAccess(id: String, serverID: String, body: JSONValue) async throws -> JSONValue
  func connectorTestMCPServer(id: String, serverID: String, body: JSONValue) async throws -> JSONValue
  func graphifySummary() async throws -> JSONValue

  // v0.5.5 Multimodal Docs Resolver & Zero-Bloat Translation Cache
  func resolveDoc(ref: String) async throws -> DocResolveResult
  func openDoc(ref: String, thumb: Bool) async throws -> DocOpenPayload
  func translateMemory(nodeId: String, lang: String, title: String, content: String) async throws -> MemoryTranslationResponse

  // v0.5.1 Official Arisoo Plugin System
  func listPlugins(unlocked: Bool) async -> JSONValue
  func setPluginPinned(id: String, pinned: Bool) async throws -> JSONValue

  // v0.5.6 Work Items overrides/export & Artesian upkeep/dream triggers
  func workItemOverrides() async -> [String: String]
  func setWorkItemStatus(taskKey: String, status: String) async throws -> JSONValue
  func exportWorkItems(items: [WorkItemSummary], title: String, writeToDisk: Bool) async throws -> JSONValue
  func runMemoryUpkeep(dryRun: Bool) async throws -> JSONValue
  func runMemoryDream(dryRun: Bool) async throws -> JSONValue

  // v0.5.8 macOS Host Services, Daemons & Port Registry
  func hostServices(
    kind: String?, contour: String?, state: String?, homelabOnly: Bool, query: String, refresh: Bool
  ) async throws -> JSONValue
  func hostServiceDetail(id: String) async throws -> JSONValue
  func hostServiceLogs(id: String, stream: String, lines: Int) async throws -> JSONValue
  func hostServiceAction(id: String, action: String, confirmProtected: Bool) async throws -> JSONValue
  func hostServiceUpsertPlist(label: String, plistXML: String, reload: Bool) async throws -> JSONValue
  func hostPorts(port: Int?, proto: String?, state: String?) async throws -> JSONValue
  func hostDrift() async throws -> JSONValue
}

/// Shared constants and helpers for the official Arisoo plugin registry.
public enum ArisooPluginRegistry {
  public static let pinnedVariableKey = "__arisoo_pinned_plugins"
  public static let knownPluginIDs: [String] = ["openbot", "graphify", "host"]
  public static let defaultPinnedIDs: Set<String> = ["openbot", "host"]

  public static func parsePinnedIDs(from raw: String?) -> Set<String> {
    guard let raw, let data = raw.data(using: .utf8),
      let list = try? JSONDecoder().decode([String].self, from: data)
    else {
      return defaultPinnedIDs
    }
    let valid = Set(knownPluginIDs)
    return Set(list.map { $0.lowercased() }.filter { valid.contains($0) })
  }

  public static func encodePinnedIDs(_ ids: Set<String>) -> String {
    let valid = Set(knownPluginIDs)
    let sorted = ids.filter { valid.contains($0) }.sorted()
    guard let data = try? JSONEncoder().encode(sorted),
      let str = String(data: data, encoding: .utf8)
    else { return #"["openbot"]"# }
    return str
  }

  public static func buildCatalog(
    pinnedIDs: Set<String>,
    connectorsPayload: JSONValue,
    graphifyPayload: JSONValue,
    unlocked: Bool
  ) -> JSONValue {
    let rawConnectors = connectorsPayload.objectValue?["connectors"]?.arrayValue ?? []
    let openbotInstances = rawConnectors.compactMap { item -> [String: JSONValue]? in
      guard let obj = item.objectValue else { return nil }
      let kind = (obj["kind"]?.stringValue ?? "").lowercased()
      let id = (obj["id"]?.stringValue ?? "").lowercased()
      guard kind == "openbot" || id.hasPrefix("openbot") else { return nil }
      return obj
    }
    let obAvailableCount = openbotInstances.filter { $0["available"]?.boolValue == true }.count
    let obMode: String = {
      if !unlocked { return "locked" }
      if openbotInstances.isEmpty { return "unconfigured" }
      let modes = openbotInstances.compactMap { $0["mode"]?.stringValue }
      if modes.contains("http_api") { return "http_api" }
      if modes.contains("mcp_http") { return "mcp_http" }
      if modes.contains("sqlite_readonly") { return "sqlite_readonly" }
      return modes.first ?? "unavailable"
    }()
    let obAllReadOnly = openbotInstances.isEmpty || openbotInstances.allSatisfy {
      $0["readOnly"]?.boolValue != false
    }

    let gObj = graphifyPayload.objectValue ?? [:]
    let gAvailable = unlocked && (gObj["available"]?.boolValue == true)
    let gNodes = gObj["nodeCount"]?.intValue ?? gObj["node_count"]?.intValue ?? 0

    let openbot: JSONValue = .object([
      "id": .string("openbot"),
      "name": .string("OpenBot"),
      "description": .string("Official read-only workspace for OpenBot agents, routines, schedules, and prompts."),
      "category": .string("agents"),
      "icon": .string("bot"),
      "pinned": .bool(pinnedIDs.contains("openbot")),
      "defaultPinned": .bool(true),
      "available": .bool(unlocked && obAvailableCount > 0),
      "readOnly": .bool(obAllReadOnly),
      "mode": .string(obMode),
      "badgeCount": .integer(Int64(unlocked ? openbotInstances.count : 0)),
      "capabilities": .array([
        .string("agents"), .string("routines"), .string("prompts"), .string("schedules"),
      ]),
      "instanceCount": .integer(Int64(unlocked ? openbotInstances.count : 0)),
    ])

    let graphify: JSONValue = .object([
      "id": .string("graphify"),
      "name": .string("Graphify"),
      "description": .string("Read-only knowledge graph bridge powering WikiVault communities, hubs, and cross-cluster links."),
      "category": .string("knowledge"),
      "icon": .string("graph"),
      "pinned": .bool(pinnedIDs.contains("graphify")),
      "defaultPinned": .bool(false),
      "available": .bool(gAvailable),
      "readOnly": .bool(true),
      "mode": .string(unlocked ? (gAvailable ? "read_only" : "unavailable") : "locked"),
      "badgeCount": .integer(Int64(gAvailable ? gNodes : 0)),
      "capabilities": .array([
        .string("graph"), .string("communities"), .string("hubs"),
      ]),
      "instanceCount": .integer(Int64(gAvailable ? 1 : 0)),
    ])

    let hostPlugin: JSONValue = .object([
      "id": .string("host"),
      "name": .string("Host & Ports"),
      "description": .string("macOS LaunchAgents, LaunchDaemons (read-only), cron, Docker containers, and TCP/UDP port registry."),
      "category": .string("infrastructure"),
      "icon": .string("server"),
      "pinned": .bool(pinnedIDs.contains("host")),
      "defaultPinned": .bool(true),
      "available": .bool(true),
      "readOnly": .bool(false),
      "mode": .string("phase1_tier1"),
      "badgeCount": .integer(0),
      "capabilities": .array([
        .string("services"), .string("ports"), .string("cron"), .string("drift"),
      ]),
      "instanceCount": .integer(1),
    ])

    return .array([openbot, graphify, hostPlugin])
  }
}

public extension ArisooWebBackend {
  var sharedCatalogAlias: String { "lake" }
  var memoryStore: (any MemoryStoreProvider)? { nil }
  var memoryProviderRegistry: MemoryProviderRegistry? { nil }
  func artesianSchedulerStatus() async -> ArtesianSchedulerStatus? { nil }
  var privateMemoryCollections: [String] { [] }
  var privateSessionDefaultOpen: Bool { false }
  var artesianTelemetryDirectory: URL { ArtesianTelemetryReader.defaultDirectory }
  func verifyMemoryUnlockToken(_ token: String) async -> Bool { false }
  func memorySessionSigningKey() async -> Data? { nil }
  func memoryUnlockHint() async -> JSONValue? { nil }
  func privateSessionSettings() async -> PrivateSessionSettings { PrivateSessionSettings() }
  func updatePrivateSessionSettings(
    _ settings: PrivateSessionSettings
  ) async throws -> PrivateSessionSettings {
    settings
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
      freshnessStatuses: freshnessStatuses
    )
  }

  func listModelsWithCatalog(allowTenantCatalogs: Bool) async -> [JSONValue] {
    let models = await listModels()
    return models.compactMap { m in
      guard var obj = (try? JSONValue.from(m))?.objectValue else { return nil }
      if obj["catalog"] == nil {
        obj["catalog"] = .string(sharedCatalogAlias)
      }
      return .object(obj)
    }
  }

  func workItemOverrides() async -> [String: String] { [:] }

  func setWorkItemStatus(taskKey: String, status: String) async throws -> JSONValue {
    let normalized = WorkItemStatusInferrer.normalizeStatus(status)
    guard WorkItemOverrideStore.validStatuses.contains(normalized) else {
      throw ArisooError.invalidData("Invalid status '\(status)'. Use: todo, doing, blocked, done.")
    }
    return .object([
      "ok": .bool(true),
      "taskKey": .string(taskKey),
      "status": .string(normalized),
      "updatedAt": .string(ISO8601DateFormatter().string(from: .now)),
    ])
  }

  func exportWorkItems(items: [WorkItemSummary], title: String, writeToDisk: Bool) async throws -> JSONValue {
    let exported = WorkItemMarkdownExporter.export(items: items, title: title)
    return .object([
      "ok": .bool(true),
      "filename": .string("arisoo-work-items.md"),
      "markdown": .string(exported.markdown),
      "notion": exported.notion,
      "writtenPath": .null,
      "count": .integer(Int64(items.count)),
    ])
  }

  func runMemoryUpkeep(dryRun: Bool) async throws -> JSONValue {
    throw ArisooError.executionFailed("Memory upkeep is not supported by this backend.")
  }

  func runMemoryDream(dryRun: Bool) async throws -> JSONValue {
    throw ArisooError.executionFailed("Memory dream is not supported by this backend.")
  }

  func hostServices(
    kind: String?, contour: String?, state: String?, homelabOnly: Bool, query: String, refresh: Bool
  ) async throws -> JSONValue {
    .object(["services": .array([]), "total": .integer(0)])
  }

  func hostServiceDetail(id: String) async throws -> JSONValue {
    throw ArisooError.notFound("Host service '\(id)' not found.")
  }

  func hostServiceLogs(id: String, stream: String, lines: Int) async throws -> JSONValue {
    throw ArisooError.notFound("Host service logs unavailable for '\(id)'.")
  }

  func hostServiceAction(id: String, action: String, confirmProtected: Bool) async throws -> JSONValue {
    throw ArisooError.executionFailed("Host service control is unavailable on this backend.")
  }

  func hostServiceUpsertPlist(label: String, plistXML: String, reload: Bool) async throws -> JSONValue {
    throw ArisooError.executionFailed("Host service plist upsert is unavailable on this backend.")
  }

  func hostPorts(port: Int?, proto: String?, state: String?) async throws -> JSONValue {
    .object(["ports": .array([]), "total": .integer(0)])
  }

  func hostDrift() async throws -> JSONValue {
    .object([
      "unregistered_ports": .array([]),
      "declared_down_ports": .array([]),
      "conflicts": .array([]),
      "dead_units": .array([]),
      "audit": .array([]),
    ])
  }

  func toggleJob(id: String, enabled: Bool) async throws -> JobSpec {
    throw ArisooError.executionFailed("Job toggling is not supported by this backend.")
  }

  func triggerJob(id: String, params: [String: String]) async throws -> JobRunRecord {
    try await triggerJob(id: id)
  }

  func triggerJobAsync(id: String, params: [String: String]) async throws -> JobRunRecord {
    try await triggerJob(id: id, params: params)
  }

  func triggerAllJobs() async throws -> [JobRunRecord] {
    throw ArisooError.executionFailed("Bulk job triggering is not supported by this backend.")
  }

  func recentRuns(jobID: String?, status: String?, limit: Int) async throws -> [JobRunRecord] {
    let all = try await recentRuns(limit: limit)
    return all.filter { run in
      (jobID == nil || run.jobID == jobID)
        && (status == nil || run.status.rawValue == status)
    }
  }

  func runLogs(runID: String) async throws -> RunLogSnapshot? {
    let all = try await recentRuns(limit: 200)
    guard let match = all.first(where: { $0.runID == runID }) else { return nil }
    let elapsed = match.durationMs ?? max(0, Date.now.timeIntervalSince(match.startedAt) * 1000.0)
    return RunLogSnapshot(
      runID: match.runID,
      jobID: match.jobID,
      status: match.status,
      startedAt: match.startedAt,
      elapsedMs: elapsed,
      exitCode: match.exitCode,
      stdout: match.stdoutTail ?? "",
      stderr: match.stderrTail ?? "",
      live: match.status == .running,
      summary: match.summary,
      errorDetail: match.errorDetail
    )
  }

  func listAudits() async -> [AuditSpec] { [] }

  func listSemanticEntries() async -> [JSONValue] { [] }

  func listSemanticEntries(unlocked: Bool) async -> [JSONValue] {
    let entries = await listSemanticEntries()
    if unlocked { return entries }
    return entries.filter { item in
      guard let obj = item.objectValue else { return false }
      return obj["tenant"]?.stringValue == "shared"
        && obj["classification"]?.stringValue == "public"
    }
  }

  func runAudits() async throws -> [AuditOutcome] { [] }

  func runAudits(allowTenantCatalogs: Bool) async throws -> [AuditOutcome] {
    guard allowTenantCatalogs else { return [] }
    return try await runAudits()
  }

  func planModels() async throws -> [String] { [] }

  func applyModels(
    only: [String]?, startDS: String?, endDS: String?
  ) async throws -> [ModelRunOutcome] {
    throw ArisooError.executionFailed("Model apply is not supported by this backend.")
  }

  func proposeModel(
    name: String, kind: String, sql: String, doc: String?
  ) async throws -> ModelProposalReport {
    throw ArisooError.executionFailed("Model proposal is not supported by this backend.")
  }

  func listCatalogs() async -> [JSONValue] { [] }

  func listCatalogs(allowTenantCatalogs: Bool) async -> [JSONValue] {
    let all = await listCatalogs()
    if allowTenantCatalogs { return all }
    return all.filter { item in
      guard let obj = item.objectValue else { return false }
      return obj["tenant"]?.stringValue == "shared"
    }
  }

  func catalogMetadata() async throws -> JSONValue {
    .object(["schemas": .array([])])
  }

  func catalogMetadata(
    schema: String?, table: String?, search: String?, includeDetails: Bool?
  ) async throws -> JSONValue {
    try await catalogMetadata()
  }

  func catalogMetadata(
    catalog: String?, schema: String?, table: String?, search: String?, includeDetails: Bool?
  ) async throws -> JSONValue {
    try await catalogMetadata(
      schema: schema, table: table, search: search, includeDetails: includeDetails
    )
  }

  func catalogMetadata(
    catalog: String?, schema: String?, table: String?, search: String?, includeDetails: Bool?,
    allowTenantCatalogs: Bool
  ) async throws -> JSONValue {
    if !allowTenantCatalogs, let catalog, !catalog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let lower = catalog.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if lower != "shared" && lower != sharedCatalogAlias.lowercased() {
        throw ArisooError.securityViolation(
          "Private session is locked. Unlock to inspect tenant catalog '\(catalog)'."
        )
      }
    }
    return try await catalogMetadata(
      catalog: catalog, schema: schema, table: table, search: search, includeDetails: includeDetails
    )
  }

  func listFreshnessSLAs() async throws -> [FreshnessSLARecord] {
    try await freshness().map {
      FreshnessSLARecord(
        source: $0.model,
        job: nil,
        maxAgeMinutes: $0.slaDisabled ? 0 : ($0.maxAgeMinutes ?? 0),
        slaDisabled: $0.slaDisabled,
        note: $0.detail
      )
    }
  }

  func upsertFreshnessSLA(_ record: FreshnessSLARecord) async throws -> FreshnessSLARecord {
    throw ArisooError.executionFailed("Freshness SLA updates are not supported by this backend.")
  }

  func runReadOnlySQL(_ sql: String, maxRows: Int, catalog: String?) async throws -> QueryTable {
    try await runReadOnlySQL(sql, maxRows: maxRows)
  }

  func runReadOnlySQL(
    _ sql: String, maxRows: Int, catalog: String?, allowTenantCatalogs: Bool
  ) async throws -> QueryTable {
    if !allowTenantCatalogs, let catalog, !catalog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let lower = catalog.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if lower != "shared" && lower != sharedCatalogAlias.lowercased() {
        throw ArisooError.securityViolation(
          "Private session is locked. Unlock to query tenant catalog '\(catalog)'."
        )
      }
    }
    return try await runReadOnlySQL(sql, maxRows: maxRows, catalog: catalog)
  }

  func explainSQL(_ sql: String, analyze: Bool) async throws -> JSONValue {
    let prefix = analyze ? "EXPLAIN (ANALYZE, FORMAT JSON) " : "EXPLAIN (FORMAT JSON) "
    let table = try await runReadOnlySQL(prefix + sql, maxRows: 50)
    let raw = table.rows.compactMap { $0.last?.textRepresentation }.joined(separator: "\n")
    let parsed = (try? JSONDecoder().decode(JSONValue.self, from: Data(raw.utf8)))
    var obj: [String: JSONValue] = [
      "mode": .string(analyze ? "analyze" : "explain"),
      "elapsedMs": .number(table.elapsedMs),
    ]
    if let parsed { obj["plan"] = parsed } else { obj["rawText"] = .string(raw) }
    return .object(obj)
  }

  func explainSQL(_ sql: String, analyze: Bool, catalog: String?) async throws -> JSONValue {
    try await explainSQL(sql, analyze: analyze)
  }

  func explainSQL(
    _ sql: String, analyze: Bool, catalog: String?, allowTenantCatalogs: Bool
  ) async throws -> JSONValue {
    if !allowTenantCatalogs, let catalog, !catalog.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let lower = catalog.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if lower != "shared" && lower != sharedCatalogAlias.lowercased() {
        throw ArisooError.securityViolation(
          "Private session is locked. Unlock to explain against tenant catalog '\(catalog)'."
        )
      }
    }
    return try await explainSQL(sql, analyze: analyze, catalog: catalog)
  }

  func listSources() async -> [FederationSource] { [] }

  func systemInfo() async throws -> JSONValue {
    .object(["project": .string(projectName), "version": .string(ArisooVersion.current)])
  }

  func compileSQL(_ sql: String, params: [String: String]) throws -> JSONValue {
    let compiled = try ArisooSQLCompiler.compile(sql, params: params)
    return .object([
      "sql": .string(compiled.sql),
      "usedFeatures": .array(compiled.usedFeatures.map(JSONValue.string)),
      "references": .array(compiled.references.map(JSONValue.string)),
    ])
  }

  func runMaintenance(deleteThreshold: Double, expireDays: Int) async throws -> JSONValue {
    throw ArisooError.executionFailed("Maintenance is not supported by this backend.")
  }

  func runCatalogVacuum() async throws -> JSONValue {
    throw ArisooError.executionFailed("Catalog vacuum is not supported by this backend.")
  }

  func listDAGs() async -> [DAGMetadata] { [] }

  func listXCom(dagID: String?, runID: String?, limit: Int) async throws -> [XComEntry] { [] }

  func pushXCom(_ entry: XComEntry) async throws {
    throw ArisooError.executionFailed("XCom storage is not supported by this backend.")
  }

  func deleteXCom(dagID: String, runID: String, taskID: String, key: String) async throws {
    throw ArisooError.executionFailed("XCom storage is not supported by this backend.")
  }

  func listVariables() async throws -> [VariableRecord] { [] }

  func setVariable(key: String, value: String, description: String?) async throws {
    throw ArisooError.executionFailed("Variables storage is not supported by this backend.")
  }

  func deleteVariable(key: String) async throws {
    throw ArisooError.executionFailed("Variables storage is not supported by this backend.")
  }

  func secretNamespaces() async -> [String] { [SecretNamespaceSpec.defaultArisoo.id] }

  func listSecrets() async -> [SecretDescriptor] { [] }

  func revealSecret(name: String, namespace: String) async throws -> String {
    throw ArisooError.executionFailed("Keychain secrets reveal is not supported by this backend.")
  }

  func setSecret(name: String, value: String, namespace: String) async throws {
    throw ArisooError.executionFailed("Keychain secrets management is not supported by this backend.")
  }

  func deleteSecret(name: String, namespace: String) async throws {
    throw ArisooError.executionFailed("Keychain secrets management is not supported by this backend.")
  }

  func listMCPProfiles() async -> [JSONValue] { [] }

  func wikiTree(unlocked: Bool) async throws -> JSONValue {
    .object(["pages": .array([]), "unlocked": .bool(unlocked)])
  }

  func wikiPage(path: String, unlocked: Bool) async throws -> JSONValue {
    throw ArisooError.notFound("Wiki page '\(path)' not found.")
  }

  func wikiGraph(unlocked: Bool) async throws -> JSONValue {
    .object([
      "nodes": .array([]),
      "edges": .array([]),
      "communities": .array([]),
      "insights": .object(["hubs": .array([]), "cross_cluster_links": .array([]), "orphans": .array([])]),
      "unlocked": .bool(unlocked),
    ])
  }

  func wikiLint(unlocked: Bool) async throws -> JSONValue {
    .object(["issues": .array([]), "ok": .bool(true), "unlocked": .bool(unlocked)])
  }

  func wikiRebuild() async throws -> JSONValue {
    throw ArisooError.executionFailed("Wiki rebuild is not supported by this backend.")
  }

  func listConnectors() async -> JSONValue {
    .object(["connectors": .array([])])
  }

  func connectorAgents(id: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorRoutines(id: String, agentID: String?) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorOverview(id: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorRuns(id: String, routineID: String?, agentID: String?, limit: Int) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorMCP(id: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorUsage(id: String, days: Int) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorCreateRoutine(id: String, body: JSONValue) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorUpdateRoutine(id: String, routineID: String, body: JSONValue) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorDeleteRoutine(id: String, routineID: String, agentID: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorUpdateAgentSettings(id: String, agentID: String, body: JSONValue) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorUpdateAgentProfile(id: String, agentID: String, body: JSONValue) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorGetAgentInstructions(id: String, agentID: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorSetAgentInstructions(id: String, agentID: String, text: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorSendAgentMessage(id: String, agentID: String, body: JSONValue) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorGetDelivery(id: String, agentID: String, deliveryID: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorGetPending(id: String, agentID: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorAnswerPrompt(
    id: String, agentID: String, requestID: String, answers: [String: [String]]
  ) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorAnswerApproval(
    id: String, agentID: String, requestID: String, decision: String
  ) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorClearAgentContext(id: String, agentID: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorThreads(id: String, agentID: String?, limit: Int) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorThreadTranscript(id: String, threadID: String, limit: Int) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorRunDetail(id: String, runID: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorWebhooks(id: String, limit: Int) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorTriggerRoutine(id: String, routineID: String, body: JSONValue) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorCreateAgent(id: String, parentAgentID: String, body: JSONValue) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorCatalog(id: String) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorUpdateMCPAccess(id: String, serverID: String, body: JSONValue) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func connectorTestMCPServer(id: String, serverID: String, body: JSONValue) async throws -> JSONValue {
    throw ArisooError.notFound("Connector '\(id)' not found.")
  }

  func resolveDoc(ref: String) async throws -> DocResolveResult {
    _ = try DocumentMediaResolver.validateRef(ref)
    return DocResolveResult(found: false, ref: ref, source: nil, reason: "not_configured")
  }

  func openDoc(ref: String, thumb: Bool) async throws -> DocOpenPayload {
    _ = try DocumentMediaResolver.validateRef(ref)
    throw ArisooError.notFound("Document '\(ref)' not found.")
  }

  func translateMemory(nodeId: String, lang: String, title: String, content: String) async throws -> MemoryTranslationResponse {
    let detected = MemoryTranslationCache.detectLanguage(title: title, content: content)
    if detected == lang.lowercased() {
      return MemoryTranslationResponse(
        available: true,
        cached: true,
        nodeId: nodeId,
        lang: lang.lowercased(),
        title: title,
        content: content,
        provider: "native",
        reason: "already_in_target_language",
        detectedLang: detected
      )
    }
    return MemoryTranslationResponse(
      available: false,
      cached: false,
      nodeId: nodeId,
      lang: lang.lowercased(),
      title: title,
      content: content,
      reason: "translator_unavailable",
      detectedLang: detected
    )
  }

  func graphifySummary() async throws -> JSONValue {
    .object(["available": .bool(false), "node_count": .integer(0), "edge_count": .integer(0), "communities": .array([])])
  }

  func listPlugins(unlocked: Bool) async -> JSONValue {
    let vars = (try? await listVariables()) ?? []
    let rawPinned = vars.first(where: { $0.key == ArisooPluginRegistry.pinnedVariableKey })?.value
    let pinnedIDs = ArisooPluginRegistry.parsePinnedIDs(from: rawPinned)
    let connectors = unlocked ? await listConnectors() : .object(["connectors": .array([])])
    let graphify = unlocked
      ? ((try? await graphifySummary()) ?? .object(["available": .bool(false)]))
      : .object(["available": .bool(false)])
    return ArisooPluginRegistry.buildCatalog(
      pinnedIDs: pinnedIDs,
      connectorsPayload: connectors,
      graphifyPayload: graphify,
      unlocked: unlocked
    )
  }

  func setPluginPinned(id: String, pinned: Bool) async throws -> JSONValue {
    let normalized = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard ArisooPluginRegistry.knownPluginIDs.contains(normalized) else {
      throw ArisooError.invalidData("Unknown plugin id '\(id)'.")
    }
    let vars = (try? await listVariables()) ?? []
    let rawPinned = vars.first(where: { $0.key == ArisooPluginRegistry.pinnedVariableKey })?.value
    var pinnedIDs = ArisooPluginRegistry.parsePinnedIDs(from: rawPinned)
    if pinned {
      pinnedIDs.insert(normalized)
    } else {
      pinnedIDs.remove(normalized)
    }
    let encoded = ArisooPluginRegistry.encodePinnedIDs(pinnedIDs)
    try await setVariable(
      key: ArisooPluginRegistry.pinnedVariableKey,
      value: encoded,
      description: "Pinned Arisoo UI rail plugins"
    )
    return .object([
      "ok": .bool(true),
      "id": .string(normalized),
      "pinned": .bool(pinned),
      "pinnedIds": .array(pinnedIDs.sorted().map(JSONValue.string)),
    ])
  }
}
