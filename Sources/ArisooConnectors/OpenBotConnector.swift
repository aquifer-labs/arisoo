import ArisooCore
import Foundation
import SQLite3

/// Native read-only-by-default OpenBot runtime connector.
///
/// Transport preference:
/// 1. Official local HTTP automation API (`automation/url` + `automation/token`, Bearer auth).
/// 2. Streamable HTTP MCP probe (`mcp/port` + client token).
/// 3. Operator-only WAL-aware read-only SQLite fallback (`SQLITE_OPEN_READONLY | SQLITE_OPEN_URI`)
///    when `allow_sqlite_fallback = true`.
///
/// Mutations (`updateRoutine`) strictly require:
/// - Caller role `.admin`
/// - Config `allow_mutations = true`
/// - Exact `agentID` present in non-empty `allowed_agent_ids`
/// - Official local HTTP automation API (NEVER writable SQLite!)
///
/// Never exposes generic HTTP forwarding, arbitrary CLI args, grant creation, token export,
/// or webhook `secret_ciphertext`.
public struct OpenBotConnector: AgentRuntimeConnector {
  public let id: String
  public let kind: ConnectorKind = .openbot
  public let displayName: String
  public let config: ConnectorConfig
  private let baseDirectory: String
  private let secretProvider: (any SecretProvider)?
  private let injectedSession: URLSession?
  private let piModelsPath: String?

  public static let defaultSupportDirectory =
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support/OpenBot", isDirectory: true).path
  public static let defaultPiModelsPath =
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent(".pi/profiles/personal/models.json").path

  private static let maxResponseBytes = 4 * 1024 * 1024
  private static let validMCPEveryoneLevels: Set<String> = ["none", "use", "manage"]
  private static let supportedEfforts = ["low", "medium", "high", "xhigh"]
  private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  private static let localScriptsHintUnavailable =
    "Enable Local scripts on an agent in OpenBot Settings to unlock live controls (currently in read-only SQLite fallback)."
  private static let localScriptsHintDisabled =
    "Connector mutations are disabled in arisoo.toml (set allow_mutations = true and list allowed_agent_ids)."
  private static let mcpCapabilitiesNote =
    "OpenBot Local Scripts HTTP API does not expose /v1/mcp-servers/toggle; ACL edits update openbot-mcp-access-v1.json atomically."

  public init(
    config: ConnectorConfig,
    baseDirectory: String = ".",
    secretProvider: (any SecretProvider)? = nil,
    session: URLSession? = nil,
    piModelsPath: String? = nil
  ) {
    self.id = config.id
    self.displayName = config.displayName ?? ConnectorKind.openbot.defaultDisplayName
    self.config = config
    self.baseDirectory = baseDirectory
    self.secretProvider = secretProvider
    self.injectedSession = session
    self.piModelsPath = piModelsPath
  }

  public func status() async -> ConnectorStatus {
    let readOnly = !config.allowMutations
    let configuredTokenSecret = config.tokenSecret?.trimmingCharacters(in: .whitespacesAndNewlines)
    let hasConfiguredSecret = configuredTokenSecret.map { !$0.isEmpty } ?? false
    let resolvedToken = resolvedAutomationToken()
    if let endpoint = resolvedAutomationURL(), let token = resolvedToken {
      if await probeHTTPAPI(baseURL: endpoint, token: token) {
        return ConnectorStatus(
          id: id,
          kind: kind,
          displayName: displayName,
          available: true,
          mode: .httpAPI,
          readOnly: readOnly,
          allowMutations: config.allowMutations,
          allowedAgentIDs: config.allowedAgentIDs,
          detail: "Connected via local HTTP automation API."
        )
      }
    }

    if let mcpURL = resolvedMCPURL() {
      if await probeMCPHTTP(url: mcpURL) {
        return ConnectorStatus(
          id: id,
          kind: kind,
          displayName: displayName,
          available: true,
          mode: .mcpHTTP,
          readOnly: true,
          allowMutations: false,
          allowedAgentIDs: config.allowedAgentIDs,
          detail: "Streamable HTTP MCP reachable; automation API unavailable."
        )
      }
    }

    if config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    {
      do {
        _ = try withReadOnlySQLite(path: dbPath) { _ in true }
        return ConnectorStatus(
          id: id,
          kind: kind,
          displayName: displayName,
          available: true,
          mode: .sqliteReadOnly,
          readOnly: true,
          allowMutations: false,
          allowedAgentIDs: config.allowedAgentIDs,
          detail: "Operator-only read-only SQLite fallback active (WAL-aware)."
        )
      } catch {
        return ConnectorStatus(
          id: id,
          kind: kind,
          displayName: displayName,
          available: false,
          mode: .unavailable,
          readOnly: true,
          allowMutations: false,
          allowedAgentIDs: config.allowedAgentIDs,
          detail: "SQLite fallback failed: \(error.localizedDescription)"
        )
      }
    }

    let unavailableDetail: String
    if hasConfiguredSecret, resolvedToken == nil, let secretName = configuredTokenSecret {
      unavailableDetail = "Configured token_secret '\(secretName)' is unavailable (fail-closed; no fallback token used)."
    } else {
      unavailableDetail = "OpenBot automation API unavailable and SQLite fallback disabled or missing."
    }
    return ConnectorStatus(
      id: id,
      kind: kind,
      displayName: displayName,
      available: false,
      mode: .unavailable,
      readOnly: readOnly,
      allowMutations: config.allowMutations,
      allowedAgentIDs: config.allowedAgentIDs,
      detail: unavailableDetail
    )
  }

  public func listAgents() async throws -> [ConnectorAgent] {
    if let endpoint = resolvedAutomationURL(), let token = resolvedAutomationToken() {
      do {
        let data = try await httpRequest(
          method: "GET",
          baseURL: endpoint,
          path: "/v1/agents",
          token: token,
          body: nil
        )
        let liveAgents = try Self.parseAgentsResponse(data)
        guard config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
          FileManager.default.fileExists(atPath: dbPath),
          let dbAgents = try? readAgentsFromSQLite(path: dbPath)
        else { return liveAgents }
        let byID = Dictionary(uniqueKeysWithValues: dbAgents.map { ($0.id, $0) })
        return liveAgents.map { live in
          guard var merged = byID[live.id] else { return live }
          merged.name = live.name
          merged.status = live.status ?? merged.status
          merged.model = live.model ?? merged.model
          merged.provider = live.provider ?? merged.provider
          merged.title = live.title ?? merged.title
          merged.description = live.description ?? merged.description
          merged.workspace = live.workspace ?? merged.workspace
          merged.mcpCount = live.mcpCount ?? merged.mcpCount
          merged.threadID = live.threadID ?? merged.threadID
          merged.updatedAt = live.updatedAt ?? merged.updatedAt
          merged.source = .httpAPI
          return merged
        }
      } catch {
        if !config.allowSQLiteFallback {
          throw error
        }
      }
    }

    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath() else {
      throw ArisooError.executionFailed(
        "OpenBot connector '\(id)' cannot list agents: HTTP automation API unavailable and SQLite fallback disabled."
      )
    }
    return try readAgentsFromSQLite(path: dbPath)
  }

  public func listRoutines(agentID: String?) async throws -> [ConnectorRoutine] {
    if let agentID {
      try Self.validateIdentifierSegment(agentID, label: "agentID")
      if let endpoint = resolvedAutomationURL(), let token = resolvedAutomationToken() {
        do {
          let data = try await httpRequest(
            method: "GET",
            baseURL: endpoint,
            path: "/v1/agents/\(agentID)/routines",
            token: token,
            body: nil
          )
          return try Self.parseRoutinesResponse(data, filterAgentID: agentID)
        } catch {
          if !config.allowSQLiteFallback { throw error }
        }
      }
    }

    // OpenBot's local HTTP API has no GET /v1/routines endpoint (404), so when querying all agents
    // prefer the richer WAL-aware RO SQLite projection when enabled; otherwise fan out per agent.
    if config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    {
      return try readRoutinesFromSQLite(path: dbPath, filterAgentID: agentID)
    }

    if agentID == nil, let endpoint = resolvedAutomationURL(), let token = resolvedAutomationToken() {
      let agentsData = try await httpRequest(
        method: "GET", baseURL: endpoint, path: "/v1/agents", token: token, body: nil
      )
      let agents = try Self.parseAgentsResponse(agentsData)
      var collected: [ConnectorRoutine] = []
      for agent in agents {
        guard (try? Self.validateIdentifierSegment(agent.id, label: "agentID")) != nil else { continue }
        if let rData = try? await httpRequest(
          method: "GET", baseURL: endpoint, path: "/v1/agents/\(agent.id)/routines", token: token, body: nil
        ), let list = try? Self.parseRoutinesResponse(rData, filterAgentID: agent.id) {
          collected.append(contentsOf: list)
        }
      }
      return collected
    }

    throw ArisooError.executionFailed(
      "OpenBot connector '\(id)' cannot list routines: HTTP automation API unavailable and SQLite fallback disabled."
    )
  }

  public func inspectMCPAccess() async throws -> ConnectorMCPAccessReport {
    guard let accessPath = resolvedMCPAccessPath(),
      FileManager.default.fileExists(atPath: accessPath)
    else {
      throw ArisooError.notFound("OpenBot MCP access file not found for connector '\(id)'.")
    }
    let attrs = try FileManager.default.attributesOfItem(atPath: accessPath)
    let fileSize = (attrs[.size] as? NSNumber)?.intValue ?? 0
    guard fileSize <= Self.maxResponseBytes else {
      throw ArisooError.invalidData("OpenBot MCP access file exceeds size limit.")
    }
    let data = try Data(contentsOf: URL(fileURLWithPath: accessPath))
    let json = try JSONValue.parse(data: data)
    guard let root = json.objectValue else {
      throw ArisooError.invalidData("Invalid openbot-mcp-access-v1.json structure.")
    }

    var servers: [ConnectorMCPAccessEntry] = []
    if let rawServers = root["servers"]?.objectValue {
      for serverID in rawServers.keys.sorted() {
        guard let entry = rawServers[serverID]?.objectValue else { continue }
        let everyone = entry["everyone"]?.stringValue
        let agents = entry["agents"]?.arrayValue?.compactMap(\.stringValue) ?? []
        var roles: [String: String] = [:]
        if let rawRoles = entry["roles"]?.objectValue {
          for (rk, rv) in rawRoles {
            if let s = rv.stringValue {
              roles[rk] = s
            }
          }
        }
        servers.append(
          ConnectorMCPAccessEntry(
            serverID: serverID,
            everyone: everyone,
            agents: agents.sorted(),
            roles: roles
          )
        )
      }
    }

    return ConnectorMCPAccessReport(
      version: root["version"]?.intValue,
      revision: root["revision"]?.intValue,
      memberServersLimited: root["memberServersLimited"]?.boolValue,
      servers: servers,
      source: URL(fileURLWithPath: accessPath).lastPathComponent
    )
  }

  public func updateRoutine(
    agentID: String,
    routineID: String,
    update: ConnectorRoutineUpdate,
    callerRole: MCPAccessMode
  ) async throws -> ConnectorRoutine {
    let (endpoint, token) = try requireMutationEndpoint(agentID: agentID, callerRole: callerRole)
    try Self.validateIdentifierSegment(routineID, label: "routineID")
    guard !update.isEmpty else {
      throw ArisooError.invalidData("Routine update must specify at least one mutable field.")
    }
    let bodyData = try JSONEncoder().encode(update)
    // OpenBot Local HTTP Automation API uses POST (not PATCH) for ALL mutations.
    let data = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/routines/\(routineID)",
      token: token,
      body: bodyData
    )
    return try Self.parseSingleRoutineResponse(data)
  }

  public func overview() async throws -> ConnectorOverview {
    let st = await status()
    let localScriptsReady = st.mode == .httpAPI
    let mutationsEnabled = st.mutationsEnabled
    let hint: String
    if st.mode != .httpAPI {
      hint = Self.localScriptsHintUnavailable
    } else if !st.allowMutations {
      hint = Self.localScriptsHintDisabled
    } else {
      hint = "Local scripts automation API connected; live controls enabled."
    }
    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    else {
      return ConnectorOverview(
        status: st,
        counts: ConnectorOverviewCounts(),
        httpAPIConnected: st.httpAPIConnected,
        localScriptsReady: localScriptsReady,
        mutationsEnabled: mutationsEnabled,
        controlState: st.controlState,
        localScriptsHint: hint
      )
    }
    let mcpReport = (try? await listMCPServers()) ?? ConnectorMCPReport()
    let staleCount = mcpReport.servers.filter { $0.staleBinaryWarning != nil }.count
    return try withReadOnlySQLite(path: dbPath) { db in
      let names = Self.agentNameMap(db: db)
      let agentsCount = Self.scalarInt(db: db, sql: "SELECT COUNT(*) FROM projection_agents")
      let routinesCount = Self.scalarInt(db: db, sql: "SELECT COUNT(*) FROM projection_agent_routines")
      let activeRoutines = Self.scalarInt(db: db, sql: "SELECT COUNT(*) FROM projection_agent_routines WHERE active != 0")
      let runsCount = Self.scalarInt(db: db, sql: "SELECT COUNT(*) FROM projection_routine_runs")
      let failedRuns = Self.scalarInt(db: db, sql: "SELECT COUNT(*) FROM projection_routine_runs WHERE status IN ('failed','interrupted')")
      let hasProjThreads = Self.tableColumns(db: db, table: "projection_threads").contains("thread_id")
      let threadsCount = Self.scalarInt(
        db: db,
        sql: hasProjThreads ? "SELECT COUNT(*) FROM projection_threads" : "SELECT COUNT(*) FROM projection_agent_threads"
      )
      let workflowsCount = Self.scalarInt(db: db, sql: "SELECT COUNT(*) FROM workflows")
      let memoriesCount = Self.scalarInt(db: db, sql: "SELECT COUNT(*) FROM projection_agent_memories")
      let followUpsCount = Self.scalarInt(db: db, sql: "SELECT COUNT(*) FROM proactive_follow_ups")
      let webhookCount = Self.scalarInt(db: db, sql: "SELECT COUNT(*) FROM projection_webhook_receipts")

      // Messaging connections — intentionally NEVER selects token/secret/cipher columns.
      let msgCols = Self.tableColumns(db: db, table: "projection_messaging_connections")
      let messaging: [ConnectorMessagingConnection] = msgCols.contains("connection_id")
        ? Self.queryRows(
          db: db,
          sql: """
            SELECT connection_id,
                   \(Self.colOrNull(msgCols, "platform")),
                   \(Self.colOrNull(msgCols, "workspace_name")),
                   \(Self.colOrNull(msgCols, "enabled")),
                   \(Self.colOrNull(msgCols, "last_error_code")),
                   \(Self.colOrNull(msgCols, "updated_at"))
            FROM projection_messaging_connections
            ORDER BY updated_at DESC
            LIMIT 50
            """
        ) { stmt in
          guard let cid = Self.columnText(stmt, 0) else { return nil }
          let enabled = sqlite3_column_type(stmt, 3) != SQLITE_NULL && sqlite3_column_int(stmt, 3) != 0
          return ConnectorMessagingConnection(
            id: cid,
            provider: Self.columnText(stmt, 1) ?? "unknown",
            label: Self.columnText(stmt, 2) ?? cid,
            status: enabled ? "enabled" : "disabled",
            lastErrorCode: Self.columnText(stmt, 4),
            updatedAt: Self.columnText(stmt, 5)
          )
        } : []

      let wfCols = Self.tableColumns(db: db, table: "workflows")
      let workflows: [ConnectorWorkflowSummary] = wfCols.contains("workflow_id")
        ? Self.queryRows(
          db: db,
          sql: """
            SELECT workflow_id,
                   \(Self.colOrNull(wfCols, "title")),
                   \(Self.colOrNull(wfCols, "paused")),
                   \(Self.colOrNull(wfCols, "updated_at"))
            FROM workflows
            ORDER BY updated_at DESC
            LIMIT 50
            """
        ) { stmt in
          guard let wid = Self.columnText(stmt, 0) else { return nil }
          let paused = sqlite3_column_type(stmt, 2) != SQLITE_NULL && sqlite3_column_int(stmt, 2) != 0
          return ConnectorWorkflowSummary(
            id: wid,
            name: Self.columnText(stmt, 1) ?? wid,
            enabled: !paused,
            updatedAt: Self.columnText(stmt, 3)
          )
        } : []

      let threads = Self.readThreads(db: db, names: names, agentID: nil, limit: 20)
      let webhookReceipts = Self.readWebhookReceipts(db: db, limit: 20)

      return ConnectorOverview(
        status: st,
        counts: ConnectorOverviewCounts(
          agents: agentsCount,
          routines: routinesCount,
          activeRoutines: activeRoutines,
          runs: runsCount,
          failedRuns: failedRuns,
          mcpServers: mcpReport.servers.count,
          staleMcpWarnings: staleCount,
          threads: threadsCount,
          workflows: workflowsCount,
          agentMemories: memoriesCount,
          followUps: followUpsCount,
          webhookReceipts: webhookCount
        ),
        messagingConnections: messaging,
        workflows: workflows,
        followUpsCount: followUpsCount,
        agentMemoriesCount: memoriesCount,
        threads: threads,
        webhookReceipts: webhookReceipts,
        httpAPIConnected: st.httpAPIConnected,
        localScriptsReady: localScriptsReady,
        mutationsEnabled: mutationsEnabled,
        controlState: st.controlState,
        localScriptsHint: hint
      )
    }
  }

  public func listRuns(
    routineID: String?,
    agentID: String?,
    limit: Int
  ) async throws -> [ConnectorRoutineRun] {
    if let routineID, !routineID.isEmpty {
      try Self.validateIdentifierSegment(routineID, label: "routineID")
    }
    if let agentID, !agentID.isEmpty {
      try Self.validateIdentifierSegment(agentID, label: "agentID")
    }
    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    else { return [] }
    let clampedLimit = max(1, min(limit, 500))
    return try withReadOnlySQLite(path: dbPath) { db in
      let cols = Self.tableColumns(db: db, table: "projection_routine_runs")
      guard cols.contains("run_id") else { return [] }
      let names = Self.agentNameMap(db: db)
      var clauses: [String] = []
      var binds: [String] = []
      if let routineID, !routineID.isEmpty {
        binds.append(routineID)
        clauses.append("routine_id = ?\(binds.count)")
      }
      if let agentID, !agentID.isEmpty {
        binds.append(agentID)
        clauses.append("agent_id = ?\(binds.count)")
      }
      let whereSQL = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
      let sql = """
        SELECT run_id,
               \(Self.colOrNull(cols, "routine_id")),
               \(Self.colOrNull(cols, "routine_name")),
               \(Self.colOrNull(cols, "agent_id")),
               \(Self.colOrNull(cols, "status")),
               \(Self.colOrNull(cols, "error")),
               \(Self.colOrNull(cols, "run_kind")),
               \(Self.colOrNull(cols, "run_source")),
               \(Self.colOrNull(cols, "scheduled_for")),
               \(Self.colOrNull(cols, "created_at")),
               \(Self.colOrNull(cols, "missed_count"))
        FROM projection_routine_runs
        \(whereSQL)
        ORDER BY created_at DESC
        LIMIT \(clampedLimit)
        """
      return Self.queryRows(db: db, sql: sql, bind: { stmt in
        for (idx, val) in binds.enumerated() {
          sqlite3_bind_text(stmt, Int32(idx + 1), val, -1, Self.sqliteTransient)
        }
      }) { stmt in
        guard let runID = Self.columnText(stmt, 0) else { return nil }
        let rid = Self.columnText(stmt, 1) ?? ""
        let aid = Self.columnText(stmt, 3) ?? ""
        let missed: Int? = sqlite3_column_type(stmt, 10) != SQLITE_NULL
          ? Int(sqlite3_column_int(stmt, 10)) : nil
        return ConnectorRoutineRun(
          id: runID,
          routineID: rid,
          routineName: Self.columnText(stmt, 2) ?? rid,
          agentID: aid,
          agentName: names[aid],
          status: Self.columnText(stmt, 4) ?? "unknown",
          error: Self.columnText(stmt, 5),
          runKind: Self.columnText(stmt, 6),
          runSource: Self.columnText(stmt, 7),
          scheduledFor: Self.columnText(stmt, 8),
          createdAt: Self.columnText(stmt, 9),
          missedCount: missed
        )
      }
    }
  }

  public func listMCPServers() async throws -> ConnectorMCPReport {
    let caps = ConnectorMCPCapabilities(
      canEditACL: true,
      canTestServer: true,
      canToggleServer: false,
      note: Self.mcpCapabilitiesNote
    )
    let access = try? await inspectMCPAccess()
    var accessByServer: [String: ConnectorMCPAccessEntry] = [:]
    for entry in access?.servers ?? [] {
      accessByServer[entry.serverID] = entry
    }
    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    else {
      return ConnectorMCPReport(revision: access?.revision, servers: [], capabilities: caps)
    }
    return try withReadOnlySQLite(path: dbPath) { db in
      let cols = Self.tableColumns(db: db, table: "projection_mcp_servers")
      guard cols.contains("mcp_server_id") else {
        return ConnectorMCPReport(revision: access?.revision, servers: [], capabilities: caps)
      }
      // NOTE: env_json and headers_json are decoded strictly to extract KEY names ONLY;
      // values are discarded immediately and never returned or logged.
      let sql = """
        SELECT mcp_server_id,
               \(Self.colOrNull(cols, "name")),
               \(Self.colOrNull(cols, "transport")),
               \(Self.colOrNull(cols, "enabled")),
               \(Self.colOrNull(cols, "command")),
               \(Self.colOrNull(cols, "args_json")),
               \(Self.colOrNull(cols, "url")),
               \(Self.colOrNull(cols, "env_json")),
               \(Self.colOrNull(cols, "headers_json"))
        FROM projection_mcp_servers
        ORDER BY name ASC, mcp_server_id ASC
        """
      let servers: [ConnectorMCPServerSummary] = Self.queryRows(db: db, sql: sql) { stmt in
        guard let serverID = Self.columnText(stmt, 0) else { return nil }
        let transport = Self.columnText(stmt, 2) ?? "stdio"
        let enabled = sqlite3_column_type(stmt, 3) != SQLITE_NULL && sqlite3_column_int(stmt, 3) != 0
        let command = Self.columnText(stmt, 4) ?? ""
        let rawArgs = Self.columnText(stmt, 5)
        let args: [String] = rawArgs.flatMap {
          (try? JSONValue.parse(data: Data($0.utf8)))?.arrayValue?.compactMap(\.stringValue)
        } ?? []
        let url = Self.redactURL(Self.columnText(stmt, 6)) ?? ""
        let envKeys = Self.extractJSONKeys(from: Self.columnText(stmt, 7))
        let headerKeys = Self.extractJSONKeys(from: Self.columnText(stmt, 8))
        let grant = accessByServer[serverID]
        return ConnectorMCPServerSummary(
          id: serverID,
          name: Self.columnText(stmt, 1) ?? serverID,
          transport: transport,
          enabled: enabled,
          command: command,
          args: args,
          url: url,
          envKeys: envKeys,
          headerKeys: headerKeys,
          everyone: grant?.everyone,
          allowedAgentIDs: grant?.agents ?? [],
          staleBinaryWarning: Self.staleBinaryWarning(transport: transport, command: command, args: args)
        )
      }
      return ConnectorMCPReport(revision: access?.revision, servers: servers, capabilities: caps)
    }
  }

  public func usage(days: Int) async throws -> ConnectorUsageReport {
    let clampedDays = max(1, min(days, 365))
    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    else { return ConnectorUsageReport(days: clampedDays) }
    return try withReadOnlySQLite(path: dbPath) { db in
      let cols = Self.tableColumns(db: db, table: "agent_usage_records")
      let names = Self.agentNameMap(db: db)
      let now = Date()
      let isoFormatter = ISO8601DateFormatter()
      isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      let isoFallback = ISO8601DateFormatter()
      func parseDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        return isoFormatter.date(from: raw) ?? isoFallback.date(from: raw)
      }
      let cutoff24h = now.addingTimeInterval(-86_400)
      let cutoff7d = now.addingTimeInterval(-7 * 86_400)
      let cutoff30d = now.addingTimeInterval(-30 * 86_400)
      let cutoffSelected = now.addingTimeInterval(-Double(clampedDays) * 86_400)

      var win24h = ConnectorUsageTotals()
      var win7d = ConnectorUsageTotals()
      var win30d = ConnectorUsageTotals()
      var byAgent: [String: ConnectorAgentUsage] = [:]
      var byModel: [String: ConnectorModelUsage] = [:]

      func add(_ t: inout ConnectorUsageTotals, cost: Double, inp: Int, out: Int, cache: Int) {
        t.costUsd += cost
        t.inputTokens += inp
        t.outputTokens += out
        t.cacheReadTokens += cache
        t.requestCount += 1
      }

      if cols.contains("agent_id"), cols.contains("tokens_json") {
        let sql = """
          SELECT agent_id,
                 \(Self.colOrNull(cols, "provider")),
                 \(Self.colOrNull(cols, "model")),
                 \(Self.colOrNull(cols, "occurred_at")),
                 tokens_json,
                 \(Self.colOrNull(cols, "estimated_cost_usd"))
          FROM agent_usage_records
          WHERE occurred_at >= ?1
          """
        let earliest = isoFallback.string(from: min(cutoff30d, cutoffSelected))
        let rows: [(String, String, String, String?, String?, Double)] = Self.queryRows(
          db: db,
          sql: sql,
          bind: { stmt in
            sqlite3_bind_text(stmt, 1, earliest, -1, Self.sqliteTransient)
          }
        ) { stmt in
          guard let aid = Self.columnText(stmt, 0) else { return nil }
          let cost = sqlite3_column_type(stmt, 5) != SQLITE_NULL ? sqlite3_column_double(stmt, 5) : 0
          return (
            aid,
            Self.columnText(stmt, 1) ?? "unknown",
            Self.columnText(stmt, 2) ?? "unknown",
            Self.columnText(stmt, 3),
            Self.columnText(stmt, 4),
            cost
          )
        }
        for (aid, provider, model, occ, tokJSON, cost) in rows {
          guard let date = parseDate(occ) else { continue }
          let tokObj = tokJSON.flatMap { (try? JSONValue.parse(data: Data($0.utf8)))?.objectValue }
          let inp = tokObj?["uncachedInput"]?.intValue ?? tokObj?["input"]?.intValue ?? 0
          let cache = tokObj?["cachedInput"]?.intValue ?? tokObj?["cacheRead"]?.intValue ?? 0
          let out = tokObj?["output"]?.intValue ?? 0
          if date >= cutoff24h { add(&win24h, cost: cost, inp: inp, out: out, cache: cache) }
          if date >= cutoff7d { add(&win7d, cost: cost, inp: inp, out: out, cache: cache) }
          if date >= cutoff30d { add(&win30d, cost: cost, inp: inp, out: out, cache: cache) }
          if date >= cutoffSelected {
            var ag = byAgent[aid] ?? ConnectorAgentUsage(agentID: aid, agentName: names[aid])
            ag.costUsd += cost
            ag.inputTokens += inp
            ag.outputTokens += out
            ag.cacheReadTokens += cache
            ag.requestCount += 1
            byAgent[aid] = ag

            let mKey = "\(provider)\u{1F}\(model)"
            var md = byModel[mKey] ?? ConnectorModelUsage(provider: provider, model: model)
            md.costUsd += cost
            md.inputTokens += inp
            md.outputTokens += out
            md.cacheReadTokens += cache
            md.requestCount += 1
            byModel[mKey] = md
          }
        }
      }

      let skillCols = Self.tableColumns(db: db, table: "agent_usage_skill_loads")
      let selectedISO = isoFallback.string(from: cutoffSelected)
      let topSkills: [ConnectorSkillUsage] = skillCols.contains("skill")
        ? Self.queryRows(
          db: db,
          sql: """
            SELECT skill, COUNT(*), COALESCE(SUM(tokens), 0), COALESCE(SUM(estimated_cost_usd), 0)
            FROM agent_usage_skill_loads
            WHERE occurred_at >= ?1
            GROUP BY skill
            ORDER BY COUNT(*) DESC, skill ASC
            LIMIT 20
            """,
          bind: { stmt in
            sqlite3_bind_text(stmt, 1, selectedISO, -1, Self.sqliteTransient)
          }
        ) { stmt in
          guard let skill = Self.columnText(stmt, 0) else { return nil }
          return ConnectorSkillUsage(
            skill: skill,
            loads: Int(sqlite3_column_int(stmt, 1)),
            tokens: Int(sqlite3_column_int64(stmt, 2)),
            costUsd: sqlite3_column_double(stmt, 3)
          )
        } : []

      let actCols = Self.tableColumns(db: db, table: "agent_usage_activity")
      var activity = ConnectorActivitySummary()
      if actCols.contains("kind") {
        let pairs: [(String, Int, String?)] = Self.queryRows(
          db: db,
          sql: """
            SELECT kind, COUNT(*), MAX(occurred_at)
            FROM agent_usage_activity
            WHERE occurred_at >= ?1
            GROUP BY kind
            """,
          bind: { stmt in
            sqlite3_bind_text(stmt, 1, selectedISO, -1, Self.sqliteTransient)
          }
        ) { stmt in
          guard let kind = Self.columnText(stmt, 0) else { return nil }
          return (kind, Int(sqlite3_column_int(stmt, 1)), Self.columnText(stmt, 2))
        }
        for (kind, count, maxAt) in pairs {
          switch kind {
          case "turn": activity.turns = count
          case "user": activity.userMessages = count
          case "assistant": activity.assistantMessages = count
          default: break
          }
          if let maxAt, (activity.lastOccurredAt ?? "") < maxAt {
            activity.lastOccurredAt = maxAt
          }
        }
      }

      return ConnectorUsageReport(
        days: clampedDays,
        windows: ["24h": win24h, "7d": win7d, "30d": win30d],
        byAgent: byAgent.values.sorted { $0.costUsd > $1.costUsd },
        byModel: byModel.values.sorted { $0.costUsd > $1.costUsd },
        topSkills: topSkills,
        recentActivity: activity
      )
    }
  }

  public func createRoutine(
    agentID: String,
    create: ConnectorRoutineCreate,
    callerRole: MCPAccessMode
  ) async throws -> ConnectorRoutine {
    let (endpoint, token) = try requireMutationEndpoint(agentID: agentID, callerRole: callerRole)
    let name = create.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, !create.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw ArisooError.invalidData("Routine name and instruction are required.")
    }
    let bodyData = try JSONEncoder().encode(create)
    let data = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/routines",
      token: token,
      body: bodyData
    )
    return try Self.parseSingleRoutineResponse(data)
  }

  public func deleteRoutine(
    agentID: String,
    routineID: String,
    callerRole: MCPAccessMode
  ) async throws {
    let (endpoint, token) = try requireMutationEndpoint(agentID: agentID, callerRole: callerRole)
    try Self.validateIdentifierSegment(routineID, label: "routineID")
    _ = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/routines/\(routineID)/delete",
      token: token,
      body: nil
    )
  }

  public func updateAgentSettings(
    agentID: String,
    update: ConnectorAgentSettingsUpdate,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    let (endpoint, token) = try requireMutationEndpoint(agentID: agentID, callerRole: callerRole)
    guard !update.isEmpty else {
      throw ArisooError.invalidData("Agent settings update must specify at least one field.")
    }
    let data = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/settings",
      token: token,
      body: try JSONEncoder().encode(update)
    )
    return try JSONValue.parse(data: data)
  }

  public func updateAgentProfile(
    agentID: String,
    update: ConnectorAgentProfileUpdate,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    let (endpoint, token) = try requireMutationEndpoint(agentID: agentID, callerRole: callerRole)
    guard !update.isEmpty else {
      throw ArisooError.invalidData("Agent profile update must specify at least one field.")
    }
    let data = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/profile",
      token: token,
      body: try JSONEncoder().encode(update)
    )
    return try JSONValue.parse(data: data)
  }

  public func getAgentInstructions(agentID: String) async throws -> ConnectorInstructions {
    let (endpoint, token) = try requireHTTPAPIEndpoint(agentID: agentID)
    let data = try await httpRequest(
      method: "GET",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/instructions",
      token: token,
      body: nil
    )
    let obj = try JSONValue.parse(data: data).objectValue
    return ConnectorInstructions(
      agentID: agentID,
      fileName: obj?["fileName"]?.stringValue ?? "AGENTS.md",
      text: obj?["text"]?.stringValue ?? ""
    )
  }

  public func setAgentInstructions(
    agentID: String,
    text: String,
    callerRole: MCPAccessMode
  ) async throws -> ConnectorInstructions {
    let (endpoint, token) = try requireMutationEndpoint(agentID: agentID, callerRole: callerRole)
    let body = try JSONEncoder().encode(JSONValue.object(["text": .string(text)]))
    let data = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/instructions",
      token: token,
      body: body
    )
    let obj = try JSONValue.parse(data: data).objectValue
    return ConnectorInstructions(
      agentID: agentID,
      fileName: obj?["fileName"]?.stringValue ?? "AGENTS.md",
      text: obj?["text"]?.stringValue ?? text
    )
  }

  public func sendAgentMessage(
    agentID: String,
    text: String,
    clientMessageID: String?,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    let (endpoint, token) = try requireMutationEndpoint(agentID: agentID, callerRole: callerRole)
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw ArisooError.invalidData("Message text cannot be empty.")
    }
    let cid = clientMessageID?.trimmingCharacters(in: .whitespacesAndNewlines)
    let msgID = (cid?.isEmpty == false ? cid! : "arisoo-\(UUID().uuidString.lowercased())")
    let body = try JSONEncoder().encode(JSONValue.object([
      "clientMessageId": .string(msgID),
      "text": .string(text),
    ]))
    let data = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/messages",
      token: token,
      body: body
    )
    return try JSONValue.parse(data: data)
  }

  public func getDelivery(agentID: String, deliveryID: String) async throws -> JSONValue {
    let (endpoint, token) = try requireHTTPAPIEndpoint(agentID: agentID)
    try Self.validateIdentifierSegment(deliveryID, label: "deliveryID")
    let data = try await httpRequest(
      method: "GET",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/deliveries/\(deliveryID)",
      token: token,
      body: nil
    )
    return try JSONValue.parse(data: data)
  }

  public func getPending(agentID: String) async throws -> JSONValue {
    try await listPending(agentID: agentID)
  }

  public func listPending(agentID: String) async throws -> JSONValue {
    let (endpoint, token) = try requireHTTPAPIEndpoint(agentID: agentID)
    let data = try await httpRequest(
      method: "GET",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/pending",
      token: token,
      body: nil
    )
    let parsed = try JSONValue.parse(data: data)
    guard var obj = parsed.objectValue else {
      return .object(["prompts": .array([]), "approvals": .array([])])
    }
    if obj["prompts"] == nil { obj["prompts"] = .array([]) }
    if obj["approvals"] == nil { obj["approvals"] = .array([]) }
    return .object(obj)
  }

  public func answerPrompt(
    agentID: String,
    requestID: String,
    answers: [String: [String]],
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    let (endpoint, token) = try requireMutationEndpoint(agentID: agentID, callerRole: callerRole)
    try Self.validateIdentifierSegment(requestID, label: "requestID")
    let payload: [String: Any] = ["answers": answers]
    let bodyData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    let data = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/prompts/\(requestID)",
      token: token,
      body: bodyData
    )
    return data.isEmpty ? .object(["ok": .bool(true)]) : try JSONValue.parse(data: data)
  }

  public func answerApproval(
    agentID: String,
    requestID: String,
    decision: String,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    let (endpoint, token) = try requireMutationEndpoint(agentID: agentID, callerRole: callerRole)
    try Self.validateIdentifierSegment(requestID, label: "requestID")
    let cleanDecision = decision.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanDecision.isEmpty else {
      throw ArisooError.invalidData("Approval decision cannot be empty.")
    }
    let bodyData = try JSONEncoder().encode(JSONValue.object(["decision": .string(cleanDecision)]))
    let data = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/approvals/\(requestID)",
      token: token,
      body: bodyData
    )
    return data.isEmpty ? .object(["ok": .bool(true)]) : try JSONValue.parse(data: data)
  }

  public func clearAgentContext(agentID: String, callerRole: MCPAccessMode) async throws {
    let (endpoint, token) = try requireMutationEndpoint(agentID: agentID, callerRole: callerRole)
    _ = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/context/clear",
      token: token,
      body: nil
    )
  }

  public func listThreads(agentID: String?, limit: Int) async throws -> [ConnectorThreadSummary] {
    if let agentID, !agentID.isEmpty {
      try Self.validateIdentifierSegment(agentID, label: "agentID")
    }
    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    else { return [] }
    let clamped = max(1, min(limit, 200))
    return try withReadOnlySQLite(path: dbPath) { db in
      let names = Self.agentNameMap(db: db)
      return Self.readThreads(db: db, names: names, agentID: agentID, limit: clamped)
    }
  }

  public func threadTranscript(threadID: String, limit: Int) async throws -> ConnectorThreadTranscript {
    try Self.validateIdentifierSegment(threadID, label: "threadID")
    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    else {
      throw ArisooError.notFound("OpenBot SQLite database unavailable for thread '\(threadID)'.")
    }
    let clamped = max(1, min(limit, 200))
    return try withReadOnlySQLite(path: dbPath) { db in
      let names = Self.agentNameMap(db: db)
      let allMatches = Self.readThreads(db: db, names: names, agentID: nil, limit: 1, threadID: threadID)
      guard let thread = allMatches.first else {
        throw ArisooError.notFound("Thread '\(threadID)' not found.")
      }

      // Messages: fetch latest `clamped` descending, then return chronologically ascending.
      var messages: [ConnectorThreadMessage] = []
      let msgCols = Self.tableColumns(db: db, table: "projection_thread_messages")
      if msgCols.contains("message_id"), msgCols.contains("message_json") {
        let msgSQL = """
          SELECT message_id, turn_id, author, status, item_type, created_at, ordinal, message_json
          FROM projection_thread_messages
          WHERE thread_id = ?1
          ORDER BY created_at DESC, ordinal DESC
          LIMIT \(clamped)
          """
        let desc = Self.queryRows(db: db, sql: msgSQL, bind: { stmt in
          sqlite3_bind_text(stmt, 1, threadID, -1, Self.sqliteTransient)
        }) { stmt -> ConnectorThreadMessage? in
          guard let mid = Self.columnText(stmt, 0) else { return nil }
          let obj = Self.columnText(stmt, 7).flatMap { (try? JSONValue.parse(data: Data($0.utf8)))?.objectValue }
          let rawText = obj?["text"]?.stringValue ?? ""
          let delivery = obj?["delivery"]?.objectValue
          let attachCount = obj?["attachments"]?.arrayValue?.count ?? 0
          let hasPlan = (obj?["plan"] != nil && obj?["plan"] != .null)
          return ConnectorThreadMessage(
            id: mid,
            turnID: Self.columnText(stmt, 1),
            author: Self.columnText(stmt, 2) ?? "unknown",
            status: Self.columnText(stmt, 3) ?? "unknown",
            itemType: Self.columnText(stmt, 4),
            text: Self.redactSecrets(rawText),
            createdAt: Self.columnText(stmt, 5) ?? "",
            ordinal: Int(sqlite3_column_int(stmt, 6)),
            deliveryID: delivery?["id"]?.stringValue,
            deliveryStatus: delivery?["status"]?.stringValue,
            attachmentsCount: attachCount,
            hasPlan: hasPlan
          )
        }
        messages = desc.reversed()
      }

      var turns: [ConnectorThreadTurn] = []
      if Self.tableColumns(db: db, table: "projection_turns").contains("turn_id") {
        turns = Self.queryRows(
          db: db,
          sql: """
            SELECT turn_id, status, started_at, completed_at
            FROM projection_turns
            WHERE thread_id = ?1
            ORDER BY started_at DESC
            LIMIT 40
            """,
          bind: { sqlite3_bind_text($0, 1, threadID, -1, Self.sqliteTransient) }
        ) { stmt in
          guard let tid = Self.columnText(stmt, 0) else { return nil }
          return ConnectorThreadTurn(
            id: tid,
            status: Self.columnText(stmt, 1) ?? "unknown",
            startedAt: Self.columnText(stmt, 2) ?? "",
            completedAt: Self.columnText(stmt, 3)
          )
        }.reversed()
      }

      var activities: [ConnectorThreadActivity] = []
      if Self.tableColumns(db: db, table: "projection_thread_activities").contains("activity_id") {
        let actLimit = min(clamped, 80)
        activities = Self.queryRows(
          db: db,
          sql: """
            SELECT activity_id, turn_id, activity_type, payload_json, created_at
            FROM projection_thread_activities
            WHERE thread_id = ?1
            ORDER BY created_at DESC, last_event_sequence DESC
            LIMIT \(actLimit)
            """,
          bind: { sqlite3_bind_text($0, 1, threadID, -1, Self.sqliteTransient) }
        ) { stmt in
          guard let aid = Self.columnText(stmt, 0) else { return nil }
          let aType = Self.columnText(stmt, 2) ?? "event"
          let summary = Self.summarizeActivity(type: aType, payloadJSON: Self.columnText(stmt, 3))
          return ConnectorThreadActivity(
            id: aid,
            turnID: Self.columnText(stmt, 1),
            activityType: aType,
            summary: summary,
            createdAt: Self.columnText(stmt, 4) ?? ""
          )
        }.reversed()
      }

      var fileHistory: ConnectorThreadFileHistory?
      if Self.tableColumns(db: db, table: "thread_file_history").contains("thread_id") {
        fileHistory = Self.queryRows(
          db: db,
          sql: "SELECT paths_json, folders_json, updated_at FROM thread_file_history WHERE thread_id = ?1 LIMIT 1",
          bind: { sqlite3_bind_text($0, 1, threadID, -1, Self.sqliteTransient) }
        ) { stmt in
          let paths = Self.columnText(stmt, 0).flatMap {
            (try? JSONValue.parse(data: Data($0.utf8)))?.arrayValue?.compactMap(\.stringValue)
          } ?? []
          let folders = Self.columnText(stmt, 1).flatMap {
            (try? JSONValue.parse(data: Data($0.utf8)))?.arrayValue?.compactMap(\.stringValue)
          } ?? []
          return ConnectorThreadFileHistory(
            paths: paths,
            folders: folders,
            updatedAt: Self.columnText(stmt, 2)
          )
        }.first
      }

      return ConnectorThreadTranscript(
        thread: thread,
        messages: messages,
        turns: turns,
        activities: activities,
        fileHistory: fileHistory,
        contextUsage: thread.contextUsage
      )
    }
  }

  public func runDetail(runID: String) async throws -> ConnectorRunDetail {
    try Self.validateIdentifierSegment(runID, label: "runID")
    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    else {
      throw ArisooError.notFound("OpenBot SQLite database unavailable for run '\(runID)'.")
    }
    return try withReadOnlySQLite(path: dbPath) { db in
      let names = Self.agentNameMap(db: db)
      let cols = Self.tableColumns(db: db, table: "projection_routine_runs")
      guard cols.contains("run_id") else {
        throw ArisooError.notFound("Run '\(runID)' not found.")
      }
      let match = Self.queryRows(
        db: db,
        sql: """
          SELECT run_id,
                 \(Self.colOrNull(cols, "routine_id")),
                 \(Self.colOrNull(cols, "routine_name")),
                 \(Self.colOrNull(cols, "agent_id")),
                 \(Self.colOrNull(cols, "status")),
                 \(Self.colOrNull(cols, "error")),
                 \(Self.colOrNull(cols, "run_kind")),
                 \(Self.colOrNull(cols, "run_source")),
                 \(Self.colOrNull(cols, "scheduled_for")),
                 \(Self.colOrNull(cols, "created_at")),
                 \(Self.colOrNull(cols, "missed_count")),
                 \(Self.colOrNull(cols, "delivery_id"))
          FROM projection_routine_runs
          WHERE run_id = ?1
          LIMIT 1
          """,
        bind: { sqlite3_bind_text($0, 1, runID, -1, Self.sqliteTransient) }
      ) { stmt -> (ConnectorRoutineRun, String?)? in
        guard let id = Self.columnText(stmt, 0) else { return nil }
        let rid = Self.columnText(stmt, 1) ?? ""
        let aid = Self.columnText(stmt, 3) ?? ""
        let missed: Int? = sqlite3_column_type(stmt, 10) != SQLITE_NULL
          ? Int(sqlite3_column_int(stmt, 10)) : nil
        let run = ConnectorRoutineRun(
          id: id,
          routineID: rid,
          routineName: Self.columnText(stmt, 2) ?? rid,
          agentID: aid,
          agentName: names[aid],
          status: Self.columnText(stmt, 4) ?? "unknown",
          error: Self.columnText(stmt, 5).map(Self.redactSecrets),
          runKind: Self.columnText(stmt, 6),
          runSource: Self.columnText(stmt, 7),
          scheduledFor: Self.columnText(stmt, 8),
          createdAt: Self.columnText(stmt, 9),
          missedCount: missed
        )
        return (run, Self.columnText(stmt, 11))
      }.first
      guard let (run, deliveryID) = match else {
        throw ArisooError.notFound("Run '\(runID)' not found.")
      }

      var flowSteps: [ConnectorFlowStep] = []
      if Self.tableColumns(db: db, table: "routine_flow_steps").contains("step_id") {
        flowSteps = Self.queryRows(
          db: db,
          sql: """
            SELECT step_id, run_id, agent_id, delivery_id, input, output, status, error, created_at, updated_at
            FROM routine_flow_steps
            WHERE run_id = ?1
            ORDER BY created_at ASC, step_id ASC
            """,
          bind: { sqlite3_bind_text($0, 1, runID, -1, Self.sqliteTransient) }
        ) { stmt in
          guard let sid = Self.columnText(stmt, 0) else { return nil }
          let aid = Self.columnText(stmt, 2) ?? ""
          return ConnectorFlowStep(
            stepID: sid,
            runID: Self.columnText(stmt, 1) ?? runID,
            agentID: aid,
            agentName: names[aid],
            deliveryID: Self.columnText(stmt, 3),
            input: Self.redactSecrets(Self.columnText(stmt, 4) ?? ""),
            output: Self.columnText(stmt, 5).map(Self.redactSecrets),
            status: Self.columnText(stmt, 6) ?? "unknown",
            error: Self.columnText(stmt, 7).map(Self.redactSecrets),
            createdAt: Self.columnText(stmt, 8) ?? "",
            updatedAt: Self.columnText(stmt, 9) ?? ""
          )
        }
      }

      var linkedThreadID: String?
      if let deliveryID, !deliveryID.isEmpty,
        Self.tableColumns(db: db, table: "projection_thread_messages").contains("message_json")
      {
        linkedThreadID = Self.queryRows(
          db: db,
          sql: """
            SELECT thread_id FROM projection_thread_messages
            WHERE json_extract(message_json, '$.delivery.id') = ?1
            LIMIT 1
            """,
          bind: { sqlite3_bind_text($0, 1, deliveryID, -1, Self.sqliteTransient) },
          map: { Self.columnText($0, 0) }
        ).first
      }
      if linkedThreadID == nil,
        Self.tableColumns(db: db, table: "projection_thread_activities").contains("payload_json")
      {
        linkedThreadID = Self.queryRows(
          db: db,
          sql: """
            SELECT thread_id FROM projection_thread_activities
            WHERE json_extract(payload_json, '$.runId') = ?1
            ORDER BY created_at DESC
            LIMIT 1
            """,
          bind: { sqlite3_bind_text($0, 1, runID, -1, Self.sqliteTransient) },
          map: { Self.columnText($0, 0) }
        ).first
      }

      return ConnectorRunDetail(run: run, threadID: linkedThreadID, flowSteps: flowSteps)
    }
  }

  public func listWebhookReceipts(limit: Int) async throws -> [ConnectorWebhookReceipt] {
    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    else { return [] }
    let clamped = max(1, min(limit, 200))
    return try withReadOnlySQLite(path: dbPath) { db in
      Self.readWebhookReceipts(db: db, limit: clamped)
    }
  }

  public func triggerRoutine(
    routineID: String,
    agentID: String?,
    instruction: String?,
    clientMessageID: String?,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    try Self.validateIdentifierSegment(routineID, label: "routineID")
    var resolvedAgentID = agentID?.trimmingCharacters(in: .whitespacesAndNewlines)
    var resolvedInstruction = instruction?.trimmingCharacters(in: .whitespacesAndNewlines)
    var routineName: String?

    if (resolvedAgentID?.isEmpty != false || resolvedInstruction?.isEmpty != false),
      config.allowSQLiteFallback,
      let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    {
      if let found = try? withReadOnlySQLite(path: dbPath, { db -> (String, String, String)? in
        guard Self.tableColumns(db: db, table: "projection_agent_routines").contains("routine_id") else {
          return nil
        }
        return Self.queryRows(
          db: db,
          sql: "SELECT agent_id, name, instruction FROM projection_agent_routines WHERE routine_id = ?1 LIMIT 1",
          bind: { sqlite3_bind_text($0, 1, routineID, -1, Self.sqliteTransient) }
        ) { stmt in
          guard let aid = Self.columnText(stmt, 0) else { return nil }
          return (aid, Self.columnText(stmt, 1) ?? routineID, Self.columnText(stmt, 2) ?? "")
        }.first
      }) {
        if resolvedAgentID?.isEmpty != false { resolvedAgentID = found.0 }
        routineName = found.1
        if resolvedInstruction?.isEmpty != false { resolvedInstruction = found.2 }
      }
    }

    guard let targetAgentID = resolvedAgentID, !targetAgentID.isEmpty else {
      throw ArisooError.notFound("Routine '\(routineID)' not found or missing agentID.")
    }
    guard let text = resolvedInstruction, !text.isEmpty else {
      throw ArisooError.invalidData("Routine '\(routineID)' has no instruction to dispatch.")
    }
    let prefix = routineName.map { "[Routine: \($0)]\n" } ?? ""
    let receipt = try await sendAgentMessage(
      agentID: targetAgentID,
      text: prefix + text,
      clientMessageID: clientMessageID ?? "arisoo-rt-\(routineID)-\(UUID().uuidString.prefix(8).lowercased())",
      callerRole: callerRole
    )
    var out: [String: JSONValue] = [
      "routineId": .string(routineID),
      "agentId": .string(targetAgentID),
    ]
    if let obj = receipt.objectValue {
      if let mid = obj["messageId"] { out["messageId"] = mid }
      if let deliveries = obj["deliveries"]?.arrayValue,
        let matched = deliveries.first(where: { $0.objectValue?["recipientAgentId"]?.stringValue == targetAgentID })
          ?? deliveries.first
      {
        if let did = matched.objectValue?["id"] { out["deliveryId"] = did }
        if let st = matched.objectValue?["status"] { out["status"] = st }
      }
    }
    return .object(out)
  }

  public func createAgent(
    parentAgentID: String,
    create: ConnectorAgentCreate,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    let (endpoint, token) = try requireMutationEndpoint(agentID: parentAgentID, callerRole: callerRole)
    let name = create.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let desc = create.description.trimmingCharacters(in: .whitespacesAndNewlines)
    let initMsg = create.initialMessage.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, !desc.isEmpty, !initMsg.isEmpty else {
      throw ArisooError.invalidData("Teammate name, description, and initialMessage are required.")
    }
    var payload = create
    payload.name = name
    payload.description = desc
    payload.initialMessage = initMsg
    if payload.operationId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
      payload.operationId = "arisoo-\(UUID().uuidString.lowercased())"
    }
    let data = try await httpRequest(
      method: "POST",
      baseURL: endpoint,
      path: "/v1/agents/\(parentAgentID)/agents",
      token: token,
      body: try JSONEncoder().encode(payload)
    )
    return try JSONValue.parse(data: data)
  }

  private func requireHTTPAPIEndpoint(agentID: String) throws -> (URL, String) {
    try Self.validateIdentifierSegment(agentID, label: "agentID")
    guard let endpoint = resolvedAutomationURL(), let token = resolvedAutomationToken() else {
      throw ConnectorConflictError(
        code: "local_scripts_unavailable",
        message: Self.localScriptsHintUnavailable
      )
    }
    return (endpoint, token)
  }

  private func requireMutationEndpoint(
    agentID: String,
    callerRole: MCPAccessMode
  ) throws -> (URL, String) {
    guard callerRole == .admin else {
      throw ArisooError.securityViolation(
        "Mutation on connector '\(id)' requires caller role 'admin' (got '\(callerRole.rawValue)')."
      )
    }
    guard config.allowMutations else {
      throw ConnectorConflictError(
        code: "mutations_disabled",
        message: Self.localScriptsHintDisabled
      )
    }
    guard ConnectorStatus.isAgentAllowed(agentID, allowlist: config.allowedAgentIDs) else {
      throw ArisooError.securityViolation(
        "Agent '\(agentID)' is not in the explicit allowed_agent_ids allowlist for connector '\(id)'."
      )
    }
    return try requireHTTPAPIEndpoint(agentID: agentID)
  }

  // MARK: - Path & Secret Resolution (never logs or exports token values)

  private func resolvePath(_ raw: String) -> String {
    if raw.hasPrefix("/") { return raw }
    if raw.hasPrefix("~/") { return (raw as NSString).expandingTildeInPath }
    return URL(fileURLWithPath: baseDirectory)
      .appendingPathComponent(raw)
      .standardizedFileURL.path
  }

  private func resolvedAutomationDir() -> String? {
    if let dir = config.automationDir, !dir.isEmpty {
      return resolvePath(dir)
    }
    return URL(fileURLWithPath: Self.defaultSupportDirectory)
      .appendingPathComponent("automation", isDirectory: true).path
  }

  private func resolvedAutomationURL() -> URL? {
    if let raw = config.baseURL, !raw.isEmpty {
      return Self.validatedEndpointURL(raw)
    }
    guard let dir = resolvedAutomationDir() else { return nil }
    let file = URL(fileURLWithPath: dir).appendingPathComponent("url")
    guard let content = try? String(contentsOf: file, encoding: .utf8) else { return nil }
    return Self.validatedEndpointURL(content.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private func resolvedAutomationToken() -> String? {
    if let rawSecret = config.tokenSecret?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawSecret.isEmpty
    {
      // Fail closed when an explicit token_secret is configured: never fall back to local token file.
      guard let token = try? secretProvider?.secret(named: rawSecret),
        !token.isEmpty
      else {
        return nil
      }
      return token
    }
    guard let dir = resolvedAutomationDir() else { return nil }
    let file = URL(fileURLWithPath: dir).appendingPathComponent("token")
    guard let raw = try? String(contentsOf: file, encoding: .utf8) else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private func resolvedMCPURL() -> URL? {
    if let port = config.mcpPort, (1...65_535).contains(port) {
      return Self.validatedEndpointURL("http://127.0.0.1:\(port)/mcp")
    }
    let portFile = URL(fileURLWithPath: Self.defaultSupportDirectory)
      .appendingPathComponent("mcp/port")
    if let raw = try? String(contentsOf: portFile, encoding: .utf8),
      let port = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
      (1...65_535).contains(port)
    {
      return Self.validatedEndpointURL("http://127.0.0.1:\(port)/mcp")
    }
    return nil
  }

  private func resolvedDBPath() -> String? {
    if let db = config.dbPath, !db.isEmpty {
      return resolvePath(db)
    }
    return URL(fileURLWithPath: Self.defaultSupportDirectory)
      .appendingPathComponent("openbot.db").path
  }

  private func resolvedMCPAccessPath() -> String? {
    if let p = config.mcpAccessPath, !p.isEmpty {
      return resolvePath(p)
    }
    return URL(fileURLWithPath: Self.defaultSupportDirectory)
      .appendingPathComponent("openbot-mcp-access-v1.json").path
  }

  private func resolvedSupportDirectory() -> String {
    if let accessPath = config.mcpAccessPath, !accessPath.isEmpty {
      return URL(fileURLWithPath: resolvePath(accessPath)).deletingLastPathComponent().path
    }
    if let dbPath = config.dbPath, !dbPath.isEmpty {
      return URL(fileURLWithPath: resolvePath(dbPath)).deletingLastPathComponent().path
    }
    return Self.defaultSupportDirectory
  }

  private func resolvedPiModelsPath() -> String? {
    if let override = piModelsPath {
      return override.isEmpty ? nil : resolvePath(override)
    }
    let tmpPrefix = FileManager.default.temporaryDirectory.standardizedFileURL.path
    if let dbPath = config.dbPath, !dbPath.isEmpty {
      let stdDB = URL(fileURLWithPath: resolvePath(dbPath)).standardizedFileURL.path
      if stdDB.hasPrefix(tmpPrefix) || stdDB.hasPrefix("/tmp/") || stdDB.hasPrefix("/private/tmp/") {
        return nil
      }
    }
    return Self.defaultPiModelsPath
  }

  // MARK: - Model / Provider / Effort Catalog (strictly zero secrets)

  public func modelCatalog() async throws -> ConnectorModelCatalog {
    let supportDir = URL(fileURLWithPath: resolvedSupportDirectory())
    var sources: [String] = []
    var disabledProviders = Set<String>()
    var hiddenByProvider: [String: Set<String>] = [:]
    var defaultProvider: String?
    var defaultModel: String?

    // providerID -> (modelID -> label)
    var modelsByProvider: [String: [String: String]] = [:]
    var providerLabels: [String: String] = [:]
    var dbUsageCounts: [String: Int] = [:]

    func addModel(provider rawProvider: String, model rawModel: String, label rawLabel: String? = nil) {
      let pid = rawProvider.trimmingCharacters(in: .whitespacesAndNewlines)
      let mid = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !pid.isEmpty, !mid.isEmpty else { return }
      if providerLabels[pid] == nil {
        providerLabels[pid] = Self.humanProviderLabel(pid)
      }
      var bucket = modelsByProvider[pid] ?? [:]
      let cleanLabel = rawLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
      if let cleanLabel, !cleanLabel.isEmpty {
        bucket[mid] = cleanLabel
      } else if bucket[mid] == nil {
        bucket[mid] = mid
      }
      modelsByProvider[pid] = bucket
    }

    // 1. openbot-provider-use-v1.json
    let providerUseURL = supportDir.appendingPathComponent("openbot-provider-use-v1.json")
    if let json = Self.readSafeJSON(at: providerUseURL)?.objectValue {
      sources.append("openbot-provider-use-v1.json")
      for off in json["off"]?.arrayValue?.compactMap(\.stringValue) ?? [] {
        let trimmed = off.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { disabledProviders.insert(trimmed) }
      }
    }

    // 2. openbot-model-visibility-v1.json
    let visibilityURL = supportDir.appendingPathComponent("openbot-model-visibility-v1.json")
    if let json = Self.readSafeJSON(at: visibilityURL)?.objectValue {
      sources.append("openbot-model-visibility-v1.json")
      if let rawProviders = json["providers"]?.objectValue {
        for (pid, pVal) in rawProviders {
          let hidden = Set(pVal.objectValue?["hidden"]?.arrayValue?.compactMap(\.stringValue) ?? [])
          if !hidden.isEmpty {
            hiddenByProvider[pid, default: []].formUnion(hidden)
          }
        }
      }
    }

    // 3. openbot-agent-defaults-v1.json
    let defaultsURL = supportDir.appendingPathComponent("openbot-agent-defaults-v1.json")
    if let json = Self.readSafeJSON(at: defaultsURL)?.objectValue {
      sources.append("openbot-agent-defaults-v1.json")
      defaultProvider = json["defaultProvider"]?.stringValue ?? json["provider"]?.stringValue
      defaultModel = json["defaultModel"]?.stringValue ?? json["model"]?.stringValue
    }

    // 4. Local models.json manifests (instance-local + ~/.pi/profiles/personal/models.json)
    // Intentionally extracts ONLY provider id, model id/name, and modelOverrides id/name.
    var manifestCandidates: [(String, URL)] = [
      ("models.json", supportDir.appendingPathComponent("models.json")),
    ]
    if let piPath = resolvedPiModelsPath() {
      manifestCandidates.append(("pi-models.json", URL(fileURLWithPath: piPath)))
    }
    for (label, url) in manifestCandidates {
      guard let root = Self.readSafeJSON(at: url)?.objectValue,
        let rawProviders = root["providers"]?.objectValue
      else { continue }
      sources.append(label)
      for (pid, pVal) in rawProviders {
        guard let pObj = pVal.objectValue else { continue }
        if let pName = pObj["name"]?.stringValue, !pName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          providerLabels[pid] = pName.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for mItem in pObj["models"]?.arrayValue ?? [] {
          guard let mo = mItem.objectValue, let mid = mo["id"]?.stringValue else { continue }
          addModel(provider: pid, model: mid, label: mo["name"]?.stringValue)
        }
        if let overrides = pObj["modelOverrides"]?.objectValue {
          for (mid, oVal) in overrides {
            addModel(provider: pid, model: mid, label: oVal.objectValue?["name"]?.stringValue)
          }
        }
      }
    }

    // 5. Read-only openbot.db distinct provider/model pairs
    if config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    {
      try? withReadOnlySQLite(path: dbPath) { db in
        sources.append("openbot.db")
        let agentCols = Self.tableColumns(db: db, table: "projection_agents")
        if agentCols.contains("agent_json") {
          for (colModel, rawJSON) in Self.queryRows(
            db: db,
            sql: "SELECT \(Self.colOrNull(agentCols, "model")), agent_json FROM projection_agents",
            map: { (Self.columnText($0, 0), Self.columnText($0, 1)) }
          ) {
            let obj = rawJSON.flatMap { (try? JSONValue.parse(data: Data($0.utf8)))?.objectValue }
            let prov = obj?["provider"]?.stringValue
            let mod = obj?["model"]?.stringValue ?? colModel
            if let prov, let mod {
              addModel(provider: prov, model: mod)
              dbUsageCounts["\(prov)\u{1F}\(mod)", default: 0] += 1
            } else if let mod {
              let parts = mod.split(separator: "/", maxSplits: 1).map(String.init)
              if parts.count == 2 {
                addModel(provider: parts[0], model: mod)
              } else {
                addModel(provider: "default", model: mod)
              }
            }
            let backupArr = obj?["backupModels"]?.objectValue?["order"]?.arrayValue
              ?? obj?["backupModels"]?.arrayValue
              ?? []
            for bItem in backupArr {
              guard let bo = bItem.objectValue,
                let bp = bo["provider"]?.stringValue,
                let bm = bo["model"]?.stringValue
              else { continue }
              addModel(provider: bp, model: bm)
            }
          }
        }
        for table in ["agent_routine_models", "agent_thread_models"] {
          let cols = Self.tableColumns(db: db, table: table)
          guard cols.contains("provider"), cols.contains("model") else { continue }
          for (prov, mod) in Self.queryRows(
            db: db,
            sql: "SELECT DISTINCT provider, model FROM \(table) WHERE provider IS NOT NULL AND model IS NOT NULL",
            map: { stmt -> (String, String)? in
              guard let p = Self.columnText(stmt, 0), let m = Self.columnText(stmt, 1) else { return nil }
              return (p, m)
            }
          ) {
            addModel(provider: prov, model: mod)
          }
        }
      }
    }

    // Ensure disabled providers appear even if they have no live models yet
    for off in disabledProviders where providerLabels[off] == nil {
      providerLabels[off] = Self.humanProviderLabel(off)
      modelsByProvider[off] = [:]
    }

    func isVisible(provider pid: String, model mid: String) -> Bool {
      let hidden = hiddenByProvider[pid] ?? []
      if hidden.contains(mid) || hidden.contains("\(pid)/\(mid)") {
        return false
      }
      // Also check suffix match when model id is provider-prefixed (e.g. "opencode/big-pickle")
      let parts = mid.split(separator: "/", maxSplits: 1).map(String.init)
      if parts.count == 2, let nestedHidden = hiddenByProvider[parts[0]],
        nestedHidden.contains(mid) || nestedHidden.contains(parts[1])
      {
        return false
      }
      return true
    }

    let providers: [ConnectorCatalogProvider] = modelsByProvider.keys.map { pid in
      let enabled = !disabledProviders.contains(pid)
      let rawModels = modelsByProvider[pid] ?? [:]
      let models = rawModels.keys.map { mid in
        ConnectorCatalogModel(
          id: mid,
          label: rawModels[mid] ?? mid,
          visible: isVisible(provider: pid, model: mid)
        )
      }.sorted { lhs, rhs in
        if lhs.visible != rhs.visible { return lhs.visible }
        let cmp = lhs.label.localizedCaseInsensitiveCompare(rhs.label)
        return cmp == .orderedSame ? lhs.id < rhs.id : cmp == .orderedAscending
      }
      return ConnectorCatalogProvider(
        id: pid,
        label: providerLabels[pid] ?? Self.humanProviderLabel(pid),
        enabled: enabled,
        models: models
      )
    }.sorted { lhs, rhs in
      if lhs.enabled != rhs.enabled { return lhs.enabled }
      let cmp = lhs.label.localizedCaseInsensitiveCompare(rhs.label)
      return cmp == .orderedSame ? lhs.id < rhs.id : cmp == .orderedAscending
    }

    if (defaultProvider?.isEmpty != false || defaultModel?.isEmpty != false),
      let top = dbUsageCounts.max(by: { lhs, rhs in
        lhs.value == rhs.value ? lhs.key > rhs.key : lhs.value < rhs.value
      })?.key
    {
      let parts = top.split(separator: "\u{1F}", maxSplits: 1).map(String.init)
      if parts.count == 2 {
        if defaultProvider?.isEmpty != false { defaultProvider = parts[0] }
        if defaultModel?.isEmpty != false { defaultModel = parts[1] }
      }
    }
    if defaultProvider?.isEmpty != false, let firstEnabled = providers.first(where: { $0.enabled && !$0.models.isEmpty }) ?? providers.first {
      defaultProvider = firstEnabled.id
      if defaultModel?.isEmpty != false {
        defaultModel = firstEnabled.models.first(where: \.visible)?.id ?? firstEnabled.models.first?.id
      }
    }

    return ConnectorModelCatalog(
      providers: providers,
      efforts: Self.supportedEfforts,
      defaultProvider: defaultProvider,
      defaultModel: defaultModel,
      sources: sources
    )
  }

  private static func readSafeJSON(at url: URL) -> JSONValue? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
      ((attrs[.size] as? NSNumber)?.intValue ?? 0) <= maxResponseBytes,
      let data = try? Data(contentsOf: url)
    else { return nil }
    return try? JSONValue.parse(data: data)
  }

  private static func humanProviderLabel(_ id: String) -> String {
    switch id.lowercased() {
    case "pi": return "Pi"
    case "codex": return "Codex"
    case "openai-codex": return "OpenAI Codex"
    case "google": return "Google"
    case "google-ai-ultra": return "Google AI Ultra"
    case "antigravity": return "Antigravity"
    case "anthropic", "claude": return "Claude"
    case "lmstudio": return "LM Studio"
    case "opencode": return "OpenCode"
    case "grok": return "Grok"
    default: return id
    }
  }

  // MARK: - Interactive Atomic MCP ACL Update (`openbot-mcp-access-v1.json`)

  public func updateMCPAccess(
    serverID: String,
    everyone: String,
    agents: [String],
    callerRole: MCPAccessMode
  ) async throws -> ConnectorMCPAccessReport {
    guard callerRole == .admin else {
      throw ArisooError.securityViolation(
        "MCP ACL mutation on connector '\(id)' requires caller role 'admin' (got '\(callerRole.rawValue)')."
      )
    }
    guard config.allowMutations else {
      throw ConnectorConflictError(
        code: "mutations_disabled",
        message: Self.localScriptsHintDisabled
      )
    }
    try Self.validateIdentifierSegment(serverID, label: "serverID")
    let level = everyone.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard Self.validMCPEveryoneLevels.contains(level) else {
      throw ArisooError.invalidData("Invalid 'everyone' ACL level '\(everyone)'. Expected 'none', 'use', or 'manage'.")
    }
    let cleanedAgents = Array(Set(agents.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
    for aid in cleanedAgents {
      try Self.validateIdentifierSegment(aid, label: "agentID")
    }

    guard let dbPath = resolvedDBPath(), FileManager.default.fileExists(atPath: dbPath) else {
      throw ArisooError.notFound("OpenBot SQLite database unavailable to validate MCP server and agents.")
    }
    try withReadOnlySQLite(path: dbPath) { db in
      guard Self.tableColumns(db: db, table: "projection_mcp_servers").contains("mcp_server_id") else {
        throw ArisooError.notFound("projection_mcp_servers table unavailable in openbot.db.")
      }
      let serverExists = Self.queryRows(
        db: db,
        sql: "SELECT 1 FROM projection_mcp_servers WHERE mcp_server_id = ?1 LIMIT 1",
        bind: { sqlite3_bind_text($0, 1, serverID, -1, Self.sqliteTransient) },
        map: { _ in true }
      ).first ?? false
      guard serverExists else {
        throw ArisooError.notFound("MCP server '\(serverID)' does not exist in OpenBot.")
      }

      if !cleanedAgents.isEmpty {
        guard Self.tableColumns(db: db, table: "projection_agents").contains("agent_id") else {
          throw ArisooError.notFound("projection_agents table unavailable in openbot.db.")
        }
        let knownAgents = Set(Self.queryRows(
          db: db,
          sql: "SELECT agent_id FROM projection_agents",
          map: { Self.columnText($0, 0) }
        ))
        for aid in cleanedAgents where !knownAgents.contains(aid) {
          throw ArisooError.invalidData("Unknown agentID '\(aid)' in MCP ACL update.")
        }
      }
    }

    guard let accessPath = resolvedMCPAccessPath(),
      FileManager.default.fileExists(atPath: accessPath)
    else {
      throw ArisooError.notFound("OpenBot MCP access file not found for connector '\(id)'.")
    }
    let attrs = try FileManager.default.attributesOfItem(atPath: accessPath)
    let fileSize = (attrs[.size] as? NSNumber)?.intValue ?? 0
    guard fileSize <= Self.maxResponseBytes else {
      throw ArisooError.invalidData("OpenBot MCP access file exceeds size limit.")
    }
    let rawData = try Data(contentsOf: URL(fileURLWithPath: accessPath))
    guard var root = (try JSONSerialization.jsonObject(with: rawData, options: [])) as? [String: Any] else {
      throw ArisooError.invalidData("Invalid openbot-mcp-access-v1.json structure.")
    }

    // Write one-time atomic backup (0600) before first modification.
    let backupPath = accessPath + ".bak"
    if !FileManager.default.fileExists(atPath: backupPath) {
      try Self.atomicWriteFile0600(data: rawData, toPath: backupPath)
    }

    let currentRevision = (root["revision"] as? Int) ?? ((root["revision"] as? NSNumber)?.intValue ?? 0)
    root["revision"] = currentRevision + 1

    var servers = (root["servers"] as? [String: Any]) ?? [:]
    var entry = (servers[serverID] as? [String: Any]) ?? [:]
    entry["everyone"] = level
    entry["agents"] = cleanedAgents
    if entry["roles"] == nil {
      entry["roles"] = [String: String]()
    }
    servers[serverID] = entry
    root["servers"] = servers

    let outData = try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys, .prettyPrinted])
    try Self.atomicWriteFile0600(data: outData, toPath: accessPath)
    return try await inspectMCPAccess()
  }

  private static func atomicWriteFile0600(data: Data, toPath targetPath: String) throws {
    let targetURL = URL(fileURLWithPath: targetPath)
    let dirURL = targetURL.deletingLastPathComponent()
    let tmpURL = dirURL.appendingPathComponent(".\(targetURL.lastPathComponent).tmp.\(UUID().uuidString)")
    let tmpPath = tmpURL.path

    let fd = open(tmpPath, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
    guard fd >= 0 else {
      let err = String(cString: strerror(errno))
      throw ArisooError.executionFailed("Could not create temp file for MCP ACL update: \(err)")
    }
    var closed = false
    defer {
      if !closed { _ = close(fd) }
    }
    do {
      try data.withUnsafeBytes { rawBuf in
        guard let base = rawBuf.baseAddress else { return }
        var written = 0
        while written < rawBuf.count {
          let n = write(fd, base.advanced(by: written), rawBuf.count - written)
          if n < 0 {
            if errno == EINTR { continue }
            throw ArisooError.executionFailed("Failed writing temp MCP ACL file: \(String(cString: strerror(errno)))")
          }
          written += n
        }
      }
      _ = fchmod(fd, S_IRUSR | S_IWUSR)
      _ = fsync(fd)
      _ = close(fd)
      closed = true
      guard rename(tmpPath, targetPath) == 0 else {
        let err = String(cString: strerror(errno))
        throw ArisooError.executionFailed("Atomic rename failed for MCP ACL file: \(err)")
      }
    } catch {
      try? FileManager.default.removeItem(atPath: tmpPath)
      throw error
    }
  }

  // MARK: - Safe MCP Server JSON-RPC Probe (never logs or returns env/header values)

  public func testMCPServer(serverID: String) async throws -> ConnectorMCPTestResult {
    try Self.validateIdentifierSegment(serverID, label: "serverID")
    guard let dbPath = resolvedDBPath(), FileManager.default.fileExists(atPath: dbPath) else {
      throw ArisooError.notFound("OpenBot SQLite database unavailable for MCP server '\(serverID)'.")
    }
    struct ProbeSpec: Sendable {
      let transport: String
      let command: String
      let args: [String]
      let url: String
      let env: [String: String]
      let headers: [String: String]
    }
    let spec: ProbeSpec = try withReadOnlySQLite(path: dbPath) { db in
      let cols = Self.tableColumns(db: db, table: "projection_mcp_servers")
      guard cols.contains("mcp_server_id") else {
        throw ArisooError.notFound("projection_mcp_servers table unavailable.")
      }
      let sql = """
        SELECT \(Self.colOrNull(cols, "transport")),
               \(Self.colOrNull(cols, "command")),
               \(Self.colOrNull(cols, "args_json")),
               \(Self.colOrNull(cols, "url")),
               \(Self.colOrNull(cols, "env_json")),
               \(Self.colOrNull(cols, "headers_json"))
        FROM projection_mcp_servers
        WHERE mcp_server_id = ?1
        LIMIT 1
        """
      guard let found = Self.queryRows(
        db: db,
        sql: sql,
        bind: { sqlite3_bind_text($0, 1, serverID, -1, Self.sqliteTransient) },
        map: { stmt -> ProbeSpec? in
          let transport = (Self.columnText(stmt, 0) ?? "stdio").lowercased()
          let command = Self.columnText(stmt, 1) ?? ""
          let args = Self.columnText(stmt, 2).flatMap {
            (try? JSONValue.parse(data: Data($0.utf8)))?.arrayValue?.compactMap(\.stringValue)
          } ?? []
          let url = Self.columnText(stmt, 3) ?? ""
          // Strictly in-memory only; never logged or returned.
          let env = Self.parseSecretPairs(from: Self.columnText(stmt, 4))
          let headers = Self.parseSecretPairs(from: Self.columnText(stmt, 5))
          return ProbeSpec(transport: transport, command: command, args: args, url: url, env: env, headers: headers)
        }
      ).first else {
        throw ArisooError.notFound("MCP server '\(serverID)' not found.")
      }
      return found
    }

    let start = ContinuousClock.now
    func elapsedMs() -> Int {
      let d = start.duration(to: .now)
      let secs = Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
      return max(0, Int((secs * 1000.0).rounded()))
    }

    switch spec.transport {
    case "stdio":
      return await Self.probeStdioMCP(
        serverID: serverID,
        command: spec.command,
        args: spec.args,
        extraEnv: spec.env,
        timeoutSeconds: 5.0,
        elapsedMs: elapsedMs
      )
    case "http", "sse", "streamable_http", "streamable-http":
      return await probeHTTPMCPServer(
        serverID: serverID,
        transport: spec.transport,
        rawURL: spec.url,
        headers: spec.headers,
        timeoutSeconds: 5.0,
        elapsedMs: elapsedMs
      )
    default:
      return ConnectorMCPTestResult(
        ok: false,
        serverID: serverID,
        transport: spec.transport,
        latencyMs: elapsedMs(),
        error: "Unsupported MCP transport '\(spec.transport)'."
      )
    }
  }

  /// Parses JSON object (`{"K":"V"}`) or array (`[{"name":"K","value":"V"}]`) strictly in-memory for probes.
  private static func parseSecretPairs(from raw: String?) -> [String: String] {
    guard let raw, !raw.isEmpty,
      let parsed = try? JSONValue.parse(data: Data(raw.utf8))
    else { return [:] }
    var out: [String: String] = [:]
    if let dict = parsed.objectValue {
      for (k, v) in dict {
        if let s = v.stringValue { out[k] = s }
      }
    } else if let arr = parsed.arrayValue {
      for item in arr {
        guard let obj = item.objectValue,
          let k = obj["name"]?.stringValue ?? obj["key"]?.stringValue,
          let v = obj["value"]?.stringValue
        else { continue }
        out[k] = v
      }
    }
    return out
  }

  private static func probeStdioMCP(
    serverID: String,
    command: String,
    args: [String],
    extraEnv: [String: String],
    timeoutSeconds: TimeInterval,
    elapsedMs: () -> Int
  ) async -> ConnectorMCPTestResult {
    let trimmedCmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedCmd.isEmpty else {
      return ConnectorMCPTestResult(
        ok: false, serverID: serverID, transport: "stdio", latencyMs: elapsedMs(),
        error: "MCP stdio server has no command configured."
      )
    }
    if trimmedCmd.hasPrefix("/") && !FileManager.default.isExecutableFile(atPath: trimmedCmd) {
      return ConnectorMCPTestResult(
        ok: false, serverID: serverID, transport: "stdio", latencyMs: elapsedMs(),
        error: "Executable not found or not executable: \(trimmedCmd)"
      )
    }

    let result: ConnectorMCPTestResult = await withCheckedContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        let proc = Process()
        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe
        if trimmedCmd.hasPrefix("/") {
          proc.executableURL = URL(fileURLWithPath: trimmedCmd)
          proc.arguments = args
        } else {
          proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
          proc.arguments = [trimmedCmd] + args
        }
        var env = ProcessInfo.processInfo.environment
        for (k, v) in extraEnv { env[k] = v }
        proc.environment = env

        let start = Date()
        func ms() -> Int { max(0, Int(Date().timeIntervalSince(start) * 1000.0)) }
        let timedOutFlag = NSLock()
        var didTimeout = false
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + timeoutSeconds)
        timer.setEventHandler {
          timedOutFlag.lock()
          didTimeout = true
          timedOutFlag.unlock()
          if proc.isRunning {
            proc.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.25) {
              if proc.isRunning { kill(proc.processIdentifier, SIGKILL) }
            }
          }
          try? stdinPipe.fileHandleForWriting.close()
        }
        defer {
          timer.cancel()
          if proc.isRunning {
            proc.terminate()
            usleep(100_000)
            if proc.isRunning { kill(proc.processIdentifier, SIGKILL) }
          }
          try? stdinPipe.fileHandleForWriting.close()
          try? stdoutPipe.fileHandleForReading.close()
          try? stderrPipe.fileHandleForReading.close()
          proc.waitUntilExit()
        }

        do {
          try proc.run()
        } catch {
          continuation.resume(returning: ConnectorMCPTestResult(
            ok: false, serverID: serverID, transport: "stdio", latencyMs: ms(),
            error: redactSecrets(String(error.localizedDescription.prefix(240)))
          ))
          return
        }
        timer.resume()

        let initReq = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"arisoo-probe","version":"0.5.6"}}}"# + "\n"
        do {
          try stdinPipe.fileHandleForWriting.write(contentsOf: Data(initReq.utf8))
        } catch {
          continuation.resume(returning: ConnectorMCPTestResult(
            ok: false, serverID: serverID, transport: "stdio", latencyMs: ms(),
            error: "Failed sending initialize request."
          ))
          return
        }

        var buffer = Data()
        var initResult: [String: JSONValue]?
        var toolCount: Int?
        var rpcError: String?
        var finishedList = false
        let outHandle = stdoutPipe.fileHandleForReading

        while true {
          let chunk = outHandle.availableData
          if chunk.isEmpty { break }
          buffer.append(chunk)
          if buffer.count > 2 * 1024 * 1024 {
            rpcError = "MCP server stdout exceeded probe buffer limit."
            break
          }
          while let nl = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let lineObj = (try? JSONValue.parse(data: lineData))?.objectValue else { continue }
            let msgID = lineObj["id"]?.intValue
            if msgID == 1 {
              if let errObj = lineObj["error"]?.objectValue {
                rpcError = errObj["message"]?.stringValue ?? "JSON-RPC initialize error."
                break
              }
              initResult = lineObj["result"]?.objectValue
              let notif = #"{"jsonrpc":"2.0","method":"notifications/initialized"}"# + "\n"
              let listReq = #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"# + "\n"
              try? stdinPipe.fileHandleForWriting.write(contentsOf: Data((notif + listReq).utf8))
            } else if msgID == 2 {
              if let tools = lineObj["result"]?.objectValue?["tools"]?.arrayValue {
                toolCount = tools.count
              }
              finishedList = true
              break
            }
          }
          if rpcError != nil || finishedList { break }
        }

        timedOutFlag.lock()
        let wasTimeout = didTimeout
        timedOutFlag.unlock()

        if let initResult {
          let info = initResult["serverInfo"]?.objectValue
          continuation.resume(returning: ConnectorMCPTestResult(
            ok: true,
            serverID: serverID,
            transport: "stdio",
            latencyMs: ms(),
            serverName: info?["name"]?.stringValue,
            serverVersion: info?["version"]?.stringValue,
            protocolVersion: initResult["protocolVersion"]?.stringValue,
            toolCount: toolCount
          ))
        } else if wasTimeout {
          continuation.resume(returning: ConnectorMCPTestResult(
            ok: false, serverID: serverID, transport: "stdio", latencyMs: ms(),
            error: "Timed out after \(Int(timeoutSeconds))s waiting for MCP initialize response."
          ))
        } else {
          let errText = rpcError ?? "MCP server exited before responding to initialize."
          continuation.resume(returning: ConnectorMCPTestResult(
            ok: false, serverID: serverID, transport: "stdio", latencyMs: ms(),
            error: redactSecrets(String(errText.prefix(240)))
          ))
        }
      }
    }
    return result
  }

  private func probeHTTPMCPServer(
    serverID: String,
    transport: String,
    rawURL: String,
    headers: [String: String],
    timeoutSeconds: TimeInterval,
    elapsedMs: () -> Int
  ) async -> ConnectorMCPTestResult {
    guard let url = URL(string: rawURL),
      let scheme = url.scheme?.lowercased(),
      (scheme == "http" || scheme == "https"),
      url.host != nil
    else {
      return ConnectorMCPTestResult(
        ok: false, serverID: serverID, transport: transport, latencyMs: elapsedMs(),
        error: "Invalid MCP server URL."
      )
    }

    let session = injectedSession ?? URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    defer { if injectedSession == nil { session.finishTasksAndInvalidate() } }

    func makePost(body: String, sessionID: String?) -> URLRequest {
      var req = URLRequest(url: url, timeoutInterval: timeoutSeconds)
      req.httpMethod = "POST"
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
      if let sessionID, !sessionID.isEmpty {
        req.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
      }
      for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
      req.httpBody = Data(body.utf8)
      return req
    }

    let initBody = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"arisoo-probe","version":"0.5.6"}}}"#
    do {
      let (data, response) = try await session.data(for: makePost(body: initBody, sessionID: nil))
      guard let http = response as? HTTPURLResponse else {
        return ConnectorMCPTestResult(
          ok: false, serverID: serverID, transport: transport, latencyMs: elapsedMs(),
          error: "Invalid HTTP response from MCP server."
        )
      }
      if http.statusCode == 401 || http.statusCode == 403 {
        return ConnectorMCPTestResult(
          ok: false, serverID: serverID, transport: transport, latencyMs: elapsedMs(),
          error: "Authentication required (HTTP \(http.statusCode))."
        )
      }
      guard (200...299).contains(http.statusCode) else {
        return ConnectorMCPTestResult(
          ok: false, serverID: serverID, transport: transport, latencyMs: elapsedMs(),
          error: "MCP HTTP probe returned status \(http.statusCode)."
        )
      }
      guard let initObj = Self.extractRPCObject(from: data),
        let initResult = initObj["result"]?.objectValue
      else {
        let errMsg = Self.extractRPCObject(from: data)?["error"]?.objectValue?["message"]?.stringValue
          ?? "Invalid JSON-RPC initialize response."
        return ConnectorMCPTestResult(
          ok: false, serverID: serverID, transport: transport, latencyMs: elapsedMs(),
          error: Self.redactSecrets(String(errMsg.prefix(240)))
        )
      }

      let mcpSessionID = http.value(forHTTPHeaderField: "Mcp-Session-Id")
      var toolCount: Int?
      let listBody = #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#
      if let (listData, listResp) = try? await session.data(for: makePost(body: listBody, sessionID: mcpSessionID)),
        let listHTTP = listResp as? HTTPURLResponse,
        (200...299).contains(listHTTP.statusCode),
        let tools = Self.extractRPCObject(from: listData)?["result"]?.objectValue?["tools"]?.arrayValue
      {
        toolCount = tools.count
      }

      let info = initResult["serverInfo"]?.objectValue
      return ConnectorMCPTestResult(
        ok: true,
        serverID: serverID,
        transport: transport,
        latencyMs: elapsedMs(),
        serverName: info?["name"]?.stringValue,
        serverVersion: info?["version"]?.stringValue,
        protocolVersion: initResult["protocolVersion"]?.stringValue,
        toolCount: toolCount
      )
    } catch {
      return ConnectorMCPTestResult(
        ok: false, serverID: serverID, transport: transport, latencyMs: elapsedMs(),
        error: Self.redactSecrets(String(error.localizedDescription.prefix(240)))
      )
    }
  }

  /// Extracts a JSON-RPC object from either a plain JSON body or an SSE `data: {...}` frame.
  private static func extractRPCObject(from data: Data) -> [String: JSONValue]? {
    if let direct = (try? JSONValue.parse(data: data))?.objectValue {
      return direct
    }
    guard let text = String(data: data, encoding: .utf8) else { return nil }
    for line in text.split(separator: "\n") {
      let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
      guard trimmed.hasPrefix("data:") else { continue }
      let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
      if let obj = (try? JSONValue.parse(data: Data(payload.utf8)))?.objectValue {
        return obj
      }
    }
    return nil
  }

  /// Validates that an endpoint URL is strictly loopback-only (`127.0.0.1`, `localhost`, `::1`),
  /// HTTP or HTTPS, with no userinfo, query, or fragment.
  public static func validatedEndpointURL(_ raw: String) -> URL? {
    guard var components = URLComponents(string: raw),
      let scheme = components.scheme?.lowercased(),
      let host = components.host?.lowercased(),
      components.user == nil,
      components.password == nil,
      components.query == nil,
      components.fragment == nil
    else { return nil }
    let isLoopback = ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host)
    guard isLoopback, (scheme == "http" || scheme == "https") else { return nil }
    components.scheme = scheme
    return components.url
  }

  private static func validateIdentifierSegment(_ value: String, label: String) throws {
    guard !value.isEmpty, value.count <= 128,
      !value.contains("/"), !value.contains("\\"), !value.contains(".."),
      !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    else {
      throw ArisooError.invalidData("Invalid \(label) identifier.")
    }
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.:"))
    guard value.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
      throw ArisooError.invalidData("Invalid characters in \(label) identifier.")
    }
  }

  /// Strips userinfo, query parameters, and fragments from webhook URLs so no embedded secret leaks.
  public static func redactURL(_ raw: String?) -> String? {
    guard let raw, !raw.isEmpty,
      var components = URLComponents(string: raw),
      let scheme = components.scheme, let host = components.host
    else { return nil }
    components.user = nil
    components.password = nil
    components.query = nil
    components.fragment = nil
    let port = components.port.map { ":\($0)" } ?? ""
    return "\(scheme)://\(host)\(port)\(components.path)"
  }

  // MARK: - HTTP Transport (NoRedirect, Ephemeral)

  private func probeHTTPAPI(baseURL: URL, token: String) async -> Bool {
    guard let _ = try? await httpRequest(
      method: "GET",
      baseURL: baseURL,
      path: "/v1/agents",
      token: token,
      body: nil
    ) else {
      return false
    }
    return true
  }

  private func probeMCPHTTP(url: URL) async -> Bool {
    // Never send the automation bearer token when probing an MCP endpoint.
    var req = URLRequest(url: url, timeoutInterval: min(3, config.timeoutSeconds))
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8)
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    guard let (_, response) = try? await session.data(for: req),
      let http = response as? HTTPURLResponse
    else { return false }
    // 200/202/401/403 all prove a live MCP endpoint is listening on loopback.
    return [200, 202, 401, 403].contains(http.statusCode)
  }

  private func httpRequest(
    method: String,
    baseURL: URL,
    path: String,
    token: String,
    body: Data?
  ) async throws -> Data {
    guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
      throw ArisooError.invalidConfig("Invalid OpenBot endpoint URL.")
    }
    let prefix = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let suffix = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    components.path = "/" + [prefix, suffix].filter { !$0.isEmpty }.joined(separator: "/")
    guard let endpoint = components.url else {
      throw ArisooError.invalidConfig("Could not construct OpenBot endpoint URL.")
    }

    var request = URLRequest(url: endpoint, timeoutInterval: config.timeoutSeconds)
    request.httpMethod = method
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if let body {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = body
    }

    let session = injectedSession ?? URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    defer { if injectedSession == nil { session.finishTasksAndInvalidate() } }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else {
      throw ArisooError.executionFailed("Invalid response from OpenBot endpoint.")
    }
    guard (200...299).contains(http.statusCode) else {
      if http.statusCode == 401 || http.statusCode == 403 {
        throw ArisooError.securityViolation(
          "OpenBot API denied request (HTTP \(http.statusCode))."
        )
      }
      if http.statusCode == 404 {
        throw ArisooError.notFound("OpenBot resource not found (HTTP 404).")
      }
      throw ArisooError.executionFailed("OpenBot API returned HTTP \(http.statusCode).")
    }
    guard data.count <= Self.maxResponseBytes else {
      throw ArisooError.invalidData("OpenBot API response exceeds size limit.")
    }
    return data
  }

  private static func parseAgentsResponse(_ data: Data) throws -> [ConnectorAgent] {
    let json = try JSONValue.parse(data: data)
    guard let items = json.arrayValue ?? json.objectValue?["agents"]?.arrayValue
      ?? json.objectValue?["data"]?.arrayValue
    else {
      throw ArisooError.invalidData("Unexpected OpenBot agents response payload.")
    }
    return items.compactMap { item -> ConnectorAgent? in
      guard let obj = item.objectValue,
        let id = obj["agent_id"]?.stringValue ?? obj["id"]?.stringValue
      else { return nil }
      let name = obj["name"]?.stringValue ?? obj["displayName"]?.stringValue ?? id
      return ConnectorAgent(
        id: id,
        name: name,
        model: obj["model"]?.stringValue,
        provider: obj["provider"]?.stringValue,
        title: obj["title"]?.stringValue,
        description: obj["description"]?.stringValue,
        workspace: obj["workspace"]?.stringValue
          ?? obj["workspace_path"]?.stringValue
          ?? obj["workspacePath"]?.stringValue
          ?? obj["cwd"]?.stringValue,
        mcpCount: obj["mcp_count"]?.intValue
          ?? obj["mcpCount"]?.intValue
          ?? obj["mcp_servers"]?.arrayValue?.count
          ?? obj["mcpServers"]?.arrayValue?.count,
        status: obj["status"]?.stringValue,
        threadID: obj["thread_id"]?.stringValue ?? obj["threadId"]?.stringValue,
        updatedAt: obj["updated_at"]?.stringValue ?? obj["updatedAt"]?.stringValue,
        source: .httpAPI
      )
    }
  }

  private static func parseRoutinesResponse(
    _ data: Data,
    filterAgentID: String?
  ) throws -> [ConnectorRoutine] {
    let json = try JSONValue.parse(data: data)
    guard let items = json.arrayValue ?? json.objectValue?["routines"]?.arrayValue
      ?? json.objectValue?["data"]?.arrayValue
    else {
      throw ArisooError.invalidData("Unexpected OpenBot routines response payload.")
    }
    return items.compactMap { item -> ConnectorRoutine? in
      guard let routine = parseRoutineObject(item.objectValue, source: .httpAPI) else { return nil }
      if let filterAgentID, routine.agentID != filterAgentID { return nil }
      return routine
    }
  }

  private static func parseSingleRoutineResponse(_ data: Data) throws -> ConnectorRoutine {
    let json = try JSONValue.parse(data: data)
    let obj = json.objectValue?["routine"]?.objectValue ?? json.objectValue
    guard let routine = parseRoutineObject(obj, source: .httpAPI) else {
      throw ArisooError.invalidData("Unexpected OpenBot routine update response payload.")
    }
    return routine
  }

  private static func parseRoutineObject(
    _ obj: [String: JSONValue]?,
    source: ConnectorTransportMode
  ) -> ConnectorRoutine? {
    guard let obj,
      let id = obj["routine_id"]?.stringValue ?? obj["id"]?.stringValue,
      let agentID = obj["agent_id"]?.stringValue ?? obj["agentId"]?.stringValue
    else { return nil }
    let active: Bool = obj["active"]?.boolValue
      ?? (obj["active"]?.intValue.map { $0 != 0 } ?? false)
    var triggers = (obj["triggers"]?.arrayValue ?? []).compactMap { t -> ConnectorTriggerSummary? in
      guard let to = t.objectValue,
        let tid = to["trigger_id"]?.stringValue ?? to["id"]?.stringValue
      else { return nil }
      return ConnectorTriggerSummary(
        triggerID: tid,
        scheduleJSON: Self.scheduleJSONString(to["schedule_json"] ?? to["schedule"]),
        nextRunAt: to["next_run_at"]?.stringValue ?? to["nextRunAt"]?.stringValue
      )
    }
    // Live OpenBot HTTP API (`GET /v1/agents/:id/routines`) returns a singular `trigger` object.
    if triggers.isEmpty, let to = obj["trigger"]?.objectValue,
      let tid = to["trigger_id"]?.stringValue ?? to["id"]?.stringValue
    {
      triggers.append(ConnectorTriggerSummary(
        triggerID: tid,
        scheduleJSON: Self.scheduleJSONString(to["schedule_json"] ?? to["schedule"]),
        nextRunAt: to["next_run_at"]?.stringValue ?? to["nextRunAt"]?.stringValue
      ))
    }
    let webhooks = (obj["webhooks"]?.arrayValue ?? []).compactMap { w -> ConnectorWebhookSummary? in
      guard let wo = w.objectValue,
        let rid = wo["route_id"]?.stringValue ?? wo["id"]?.stringValue
      else { return nil }
      return ConnectorWebhookSummary(
        routeID: rid,
        eventType: wo["event_type"]?.stringValue ?? wo["eventType"]?.stringValue,
        url: redactURL(wo["url"]?.stringValue)
      )
    }
    let rawSchedule = obj["schedule"]?.stringValue
      ?? triggers.first?.scheduleJSON
    let rawTriggerCount = obj["trigger_count"]?.intValue
      ?? obj["triggerCount"]?.intValue
      ?? triggers.count
    let rawLastRunAt = obj["last_run_at"]?.stringValue
      ?? obj["lastRunAt"]?.stringValue
    return ConnectorRoutine(
      id: id,
      agentID: agentID,
      name: obj["name"]?.stringValue ?? id,
      instruction: obj["instruction"]?.stringValue ?? "",
      active: active,
      enabled: obj["enabled"]?.boolValue ?? active,
      schedule: rawSchedule,
      triggerCount: rawTriggerCount,
      lastRunAt: rawLastRunAt,
      timezone: obj["timezone"]?.stringValue,
      limitPolicy: obj["limit_policy"]?.stringValue ?? obj["limitPolicy"]?.stringValue,
      missedPolicy: obj["missed_policy"]?.stringValue ?? obj["missedPolicy"]?.stringValue,
      runIn: obj["run_in"]?.stringValue ?? obj["runIn"]?.stringValue,
      triggers: triggers,
      webhooks: webhooks,
      updatedAt: obj["updated_at"]?.stringValue ?? obj["updatedAt"]?.stringValue,
      source: source
    )
  }

  // MARK: - Operator-Only WAL-Aware Read-Only SQLite Fallback

  private func withReadOnlySQLite<T>(
    path: String,
    _ body: (OpaquePointer) throws -> T
  ) throws -> T {
    guard FileManager.default.fileExists(atPath: path) else {
      throw ArisooError.notFound("SQLite database not found at \(path).")
    }
    let encodedPath = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
    // WAL-aware read-only URI — intentionally omits immutable=1 so recent WAL commits are visible.
    let uri = "file:\(encodedPath)?mode=ro"
    var db: OpaquePointer?
    let rc = sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
    guard rc == SQLITE_OK, let db else {
      let msg = db.map { String(cString: sqlite3_errmsg($0)) } ?? "sqlite error \(rc)"
      if let db { sqlite3_close(db) }
      throw ArisooError.executionFailed("Could not open OpenBot SQLite read-only: \(msg)")
    }
    defer { sqlite3_close(db) }
    sqlite3_busy_timeout(db, 2000)
    return try body(db)
  }

  private static func tableColumns(db: OpaquePointer, table: String) -> Set<String> {
    var cols = Set<String>()
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table))", -1, &stmt, nil) == SQLITE_OK,
      let stmt
    else { return cols }
    defer { sqlite3_finalize(stmt) }
    while sqlite3_step(stmt) == SQLITE_ROW {
      if let name = columnText(stmt, 1) {
        cols.insert(name.lowercased())
      }
    }
    return cols
  }

  private static func colOrNull(_ cols: Set<String>, _ name: String) -> String {
    cols.contains(name.lowercased()) ? name : "NULL"
  }

  /// Shared DRY SQLite row-mapping helper (eliminates repeated prepare/step/finalize boilerplate).
  private static func queryRows<T>(
    db: OpaquePointer,
    sql: String,
    bind: ((OpaquePointer) -> Void)? = nil,
    map: (OpaquePointer) -> T?
  ) -> [T] {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
    defer { sqlite3_finalize(stmt) }
    bind?(stmt)
    var out: [T] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      if let item = map(stmt) { out.append(item) }
    }
    return out
  }

  private static func scalarInt(db: OpaquePointer, sql: String) -> Int {
    queryRows(db: db, sql: sql) { stmt in Int(sqlite3_column_int(stmt, 0)) }.first ?? 0
  }

  private static func agentNameMap(db: OpaquePointer) -> [String: String] {
    let cols = tableColumns(db: db, table: "projection_agents")
    guard cols.contains("agent_id"), cols.contains("agent_json") else { return [:] }
    var out: [String: String] = [:]
    for (aid, name) in queryRows(
      db: db,
      sql: "SELECT agent_id, agent_json FROM projection_agents",
      map: { stmt -> (String, String)? in
        guard let aid = columnText(stmt, 0) else { return nil }
        let obj = columnText(stmt, 1).flatMap { (try? JSONValue.parse(data: Data($0.utf8)))?.objectValue }
        return (aid, obj?["name"]?.stringValue ?? aid)
      }
    ) {
      out[aid] = name
    }
    return out
  }

  /// Extracts ONLY key names from JSON object (`{"KEY":"val"}`) or JSON array (`[{"name":"KEY"}]`).
  /// Values are discarded immediately so secrets can never leak.
  static func extractJSONKeys(from raw: String?) -> [String] {
    guard let raw, !raw.isEmpty,
      let parsed = try? JSONValue.parse(data: Data(raw.utf8))
    else { return [] }
    if let dict = parsed.objectValue {
      return dict.keys.sorted()
    }
    if let arr = parsed.arrayValue {
      return arr.compactMap { item -> String? in
        guard let obj = item.objectValue else { return nil }
        return obj["name"]?.stringValue ?? obj["key"]?.stringValue
      }.sorted()
    }
    return []
  }

  /// Flags stale Homebrew Artesian paths or missing local stdio executables.
  static func staleBinaryWarning(transport: String, command: String, args: [String]) -> String? {
    guard transport.lowercased() == "stdio", !command.isEmpty else { return nil }
    let full = ([command] + args).joined(separator: " ")
    if full.contains("/opt/homebrew/opt/artesian/") {
      return "Points to stale /opt/homebrew/opt/artesian/ binary; repoint to /usr/local/bin/artesian-mcp."
    }
    if command.hasPrefix("/") && !FileManager.default.isExecutableFile(atPath: command) {
      return "Missing or non-executable local binary: \(command)"
    }
    return nil
  }

  private func readAgentsFromSQLite(path: String) throws -> [ConnectorAgent] {
    try withReadOnlySQLite(path: path) { db in
      let cols = Self.tableColumns(db: db, table: "projection_agents")
      let orderBy = cols.contains("sort_order") ? "sort_order ASC, agent_id ASC" : "agent_id ASC"

      // Aggregate active routines and run counts per agent.
      var activeRoutinesByAgent: [String: Int] = [:]
      for (aid, cnt) in Self.queryRows(
        db: db,
        sql: "SELECT agent_id, COUNT(*) FROM projection_agent_routines WHERE active != 0 GROUP BY agent_id",
        map: { stmt -> (String, Int)? in
          guard let aid = Self.columnText(stmt, 0) else { return nil }
          return (aid, Int(sqlite3_column_int(stmt, 1)))
        }
      ) {
        activeRoutinesByAgent[aid] = cnt
      }

      var runStatsByAgent: [String: (Int, String?)] = [:]
      for (aid, cnt, lastAt) in Self.queryRows(
        db: db,
        sql: "SELECT agent_id, COUNT(*), MAX(created_at) FROM projection_routine_runs GROUP BY agent_id",
        map: { stmt -> (String, Int, String?)? in
          guard let aid = Self.columnText(stmt, 0) else { return nil }
          return (aid, Int(sqlite3_column_int(stmt, 1)), Self.columnText(stmt, 2))
        }
      ) {
        runStatsByAgent[aid] = (cnt, lastAt)
      }

      let sql = """
        SELECT agent_id, \(Self.colOrNull(cols, "thread_id")), \(Self.colOrNull(cols, "model")),
               \(Self.colOrNull(cols, "updated_at")), \(Self.colOrNull(cols, "agent_json")),
               \(Self.colOrNull(cols, "provider")), \(Self.colOrNull(cols, "workspace")),
               \(Self.colOrNull(cols, "status"))
        FROM projection_agents
        ORDER BY \(orderBy)
        """
      return Self.queryRows(db: db, sql: sql) { stmt in
        guard let agentID = Self.columnText(stmt, 0) else { return nil }
        let threadID = Self.columnText(stmt, 1)
        let model = Self.columnText(stmt, 2)
        let updatedAt = Self.columnText(stmt, 3)
        let rawJSON = Self.columnText(stmt, 4)
        let colProvider = Self.columnText(stmt, 5)
        let colWorkspace = Self.columnText(stmt, 6)
        let colStatus = Self.columnText(stmt, 7)
        let parsed = rawJSON.flatMap { (try? JSONValue.parse(data: Data($0.utf8)))?.objectValue }
        let mcpCount = parsed?["mcpCount"]?.intValue
          ?? parsed?["mcp_count"]?.intValue
          ?? parsed?["mcpServers"]?.arrayValue?.count
          ?? parsed?["mcp_servers"]?.arrayValue?.count
        let workspace = colWorkspace
          ?? parsed?["workspace"]?.stringValue
          ?? parsed?["workspacePath"]?.stringValue
          ?? parsed?["workspace_path"]?.stringValue
          ?? parsed?["cwd"]?.stringValue
        let backupArr = parsed?["backupModels"]?.objectValue?["order"]?.arrayValue
          ?? parsed?["backupModels"]?.arrayValue
        let backups: [ConnectorBackupModel]? = backupArr?.compactMap { item in
          guard let bo = item.objectValue, let bm = bo["model"]?.stringValue else { return nil }
          return ConnectorBackupModel(
            provider: bo["provider"]?.stringValue,
            model: bm,
            reasoningEffort: bo["reasoningEffort"]?.stringValue
          )
        }
        let stats = runStatsByAgent[agentID]
        return ConnectorAgent(
          id: agentID,
          name: parsed?["name"]?.stringValue ?? agentID,
          model: model ?? parsed?["model"]?.stringValue,
          provider: colProvider ?? parsed?["provider"]?.stringValue,
          title: parsed?["title"]?.stringValue,
          description: parsed?["description"]?.stringValue,
          workspace: workspace,
          mcpCount: mcpCount,
          status: colStatus ?? parsed?["status"]?.stringValue,
          threadID: threadID ?? parsed?["threadId"]?.stringValue,
          updatedAt: updatedAt ?? parsed?["updatedAt"]?.stringValue,
          source: .sqliteReadOnly,
          reasoningEffort: parsed?["reasoningEffort"]?.stringValue,
          backupModels: backups,
          computerUse: parsed?["computerUse"]?.boolValue,
          memoryEnabled: parsed?["memory"]?.boolValue ?? parsed?["memoryEnabled"]?.boolValue,
          notifications: parsed?["notifications"]?.boolValue,
          accessMode: parsed?["access"]?.stringValue ?? parsed?["accessMode"]?.stringValue,
          preview: parsed?["preview"]?.stringValue,
          activeRoutineCount: activeRoutinesByAgent[agentID] ?? 0,
          totalRunCount: stats?.0 ?? 0,
          lastActiveAt: stats?.1 ?? updatedAt ?? parsed?["updatedAt"]?.stringValue
        )
      }
    }
  }

  private func readRoutinesFromSQLite(
    path: String,
    filterAgentID: String?
  ) throws -> [ConnectorRoutine] {
    try withReadOnlySQLite(path: path) { db in
      var triggersByRoutine: [String: [ConnectorTriggerSummary]] = [:]
      let trigCols = Self.tableColumns(db: db, table: "projection_routine_triggers")
      if trigCols.contains("trigger_id"), trigCols.contains("routine_id") {
        let trigSQL = """
          SELECT trigger_id, routine_id, \(Self.colOrNull(trigCols, "schedule_json")),
                 \(Self.colOrNull(trigCols, "next_run_at"))
          FROM projection_routine_triggers
          """
        for (rid, trig) in Self.queryRows(db: db, sql: trigSQL, map: { stmt -> (String, ConnectorTriggerSummary)? in
          guard let tid = Self.columnText(stmt, 0), let rid = Self.columnText(stmt, 1) else { return nil }
          return (rid, ConnectorTriggerSummary(
            triggerID: tid,
            scheduleJSON: Self.columnText(stmt, 2),
            nextRunAt: Self.columnText(stmt, 3)
          ))
        }) {
          triggersByRoutine[rid, default: []].append(trig)
        }
      }

      // Intentionally NEVER selects secret_ciphertext from projection_routine_webhooks!
      var webhooksByRoutine: [String: [ConnectorWebhookSummary]] = [:]
      let hookCols = Self.tableColumns(db: db, table: "projection_routine_webhooks")
      if hookCols.contains("routine_id"), hookCols.contains("route_id") {
        let hookSQL = """
          SELECT routine_id, route_id, \(Self.colOrNull(hookCols, "event_type")),
                 \(Self.colOrNull(hookCols, "url"))
          FROM projection_routine_webhooks
          """
        for (rid, hook) in Self.queryRows(db: db, sql: hookSQL, map: { stmt -> (String, ConnectorWebhookSummary)? in
          guard let rid = Self.columnText(stmt, 0), let routeID = Self.columnText(stmt, 1) else { return nil }
          return (rid, ConnectorWebhookSummary(
            routeID: routeID,
            eventType: Self.columnText(stmt, 2),
            url: Self.redactURL(Self.columnText(stmt, 3))
          ))
        }) {
          webhooksByRoutine[rid, default: []].append(hook)
        }
      }

      // Last 14 routine runs per routine (oldest -> newest for sparkline strip).
      var runsByRoutine: [String: [(String, String?, String?)]] = [:]
      let runCols = Self.tableColumns(db: db, table: "projection_routine_runs")
      if runCols.contains("routine_id"), runCols.contains("status") {
        let runSQL = """
          SELECT routine_id, status, \(Self.colOrNull(runCols, "error")), \(Self.colOrNull(runCols, "created_at"))
          FROM projection_routine_runs
          ORDER BY created_at DESC
          """
        for (rid, status, err, at) in Self.queryRows(db: db, sql: runSQL, map: { stmt -> (String, String, String?, String?)? in
          guard let rid = Self.columnText(stmt, 0), let st = Self.columnText(stmt, 1) else { return nil }
          return (rid, st, Self.columnText(stmt, 2), Self.columnText(stmt, 3))
        }) {
          if (runsByRoutine[rid]?.count ?? 0) < 14 {
            runsByRoutine[rid, default: []].append((status, err, at))
          }
        }
      }

      let rCols = Self.tableColumns(db: db, table: "projection_agent_routines")
      let whereClause = filterAgentID != nil ? "WHERE agent_id = ?1" : ""
      let orderClause = filterAgentID != nil ? "ORDER BY routine_id ASC" : "ORDER BY agent_id ASC, routine_id ASC"
      let sql = """
        SELECT routine_id, agent_id, \(Self.colOrNull(rCols, "name")), \(Self.colOrNull(rCols, "instruction")),
               \(Self.colOrNull(rCols, "active")), \(Self.colOrNull(rCols, "timezone")),
               \(Self.colOrNull(rCols, "limit_policy")), \(Self.colOrNull(rCols, "missed_policy")),
               \(Self.colOrNull(rCols, "run_in")), \(Self.colOrNull(rCols, "updated_at")),
               \(Self.colOrNull(rCols, "last_run_at"))
        FROM projection_agent_routines
        \(whereClause)
        \(orderClause)
        """
      return Self.queryRows(db: db, sql: sql, bind: { stmt in
        if let filterAgentID {
          sqlite3_bind_text(stmt, 1, filterAgentID, -1, Self.sqliteTransient)
        }
      }) { stmt in
        guard let rid = Self.columnText(stmt, 0), let aid = Self.columnText(stmt, 1) else { return nil }
        let isActive = sqlite3_column_type(stmt, 4) != SQLITE_NULL && sqlite3_column_int(stmt, 4) != 0
        let triggers = triggersByRoutine[rid] ?? []
        let webhooks = webhooksByRoutine[rid] ?? []
        let runsDesc = runsByRoutine[rid] ?? []
        let latestRun = runsDesc.first
        return ConnectorRoutine(
          id: rid,
          agentID: aid,
          name: Self.columnText(stmt, 2) ?? rid,
          instruction: Self.columnText(stmt, 3) ?? "",
          active: isActive,
          enabled: isActive,
          schedule: triggers.first?.scheduleJSON,
          triggerCount: triggers.count,
          lastRunAt: Self.columnText(stmt, 10) ?? latestRun?.2,
          timezone: Self.columnText(stmt, 5),
          limitPolicy: Self.columnText(stmt, 6),
          missedPolicy: Self.columnText(stmt, 7),
          runIn: Self.columnText(stmt, 8),
          triggers: triggers,
          webhooks: webhooks,
          updatedAt: Self.columnText(stmt, 9),
          source: .sqliteReadOnly,
          lastRunStatus: latestRun?.0,
          lastRunError: latestRun?.1,
          recentStatuses: runsDesc.reversed().map(\.0)
        )
      }
    }
  }

  private static func scheduleJSONString(_ value: JSONValue?) -> String? {
    guard let value, value != .null else { return nil }
    if let s = value.stringValue { return s }
    guard let data = try? JSONEncoder().encode(value) else { return nil }
    return String(data: data, encoding: .utf8)
  }

  private static let secretPatterns: [NSRegularExpression] = [
    #"(?i)(bearer\s+)[A-Za-z0-9\-._~+/]+=*"#,
    #"\b(sk-[A-Za-z0-9_\-]{12,}|ghp_[A-Za-z0-9]{16,}|gho_[A-Za-z0-9]{16,}|xox[baprs]-[A-Za-z0-9\-]{12,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z\-_]{20,})\b"#,
    #"(?i)\b(password|passwd|secret|api[_-]?key|access[_-]?token|auth[_-]?token|token)\s*[:=]\s*["']?([^\s"',;}]+)"#,
  ].compactMap { try? NSRegularExpression(pattern: $0) }

  /// Redacts bearer tokens, well-known API key prefixes, and inline secret assignments from text.
  static func redactSecrets(_ text: String) -> String {
    guard !text.isEmpty else { return text }
    var out = text
    for (idx, regex) in secretPatterns.enumerated() {
      let range = NSRange(out.startIndex..., in: out)
      if idx == 0 {
        out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "$1[REDACTED]")
      } else if idx == 1 {
        out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "[REDACTED]")
      } else {
        out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "$1=[REDACTED]")
      }
    }
    return out
  }

  private static func parseContextUsage(_ rawJSON: String?) -> ConnectorContextUsage? {
    guard let rawJSON,
      let root = (try? JSONValue.parse(data: Data(rawJSON.utf8)))?.objectValue
    else { return nil }
    let u = root["usage"]?.objectValue ?? root
    guard let used = u["usedTokens"]?.intValue,
      let window = u["windowTokens"]?.intValue
    else { return nil }
    return ConnectorContextUsage(
      usedTokens: used,
      windowTokens: window,
      autoCompactAt: u["autoCompactAt"]?.doubleValue,
      estimated: u["estimated"]?.boolValue,
      nativeManaged: u["nativeManaged"]?.boolValue
    )
  }

  private static func summarizeActivity(type: String, payloadJSON: String?) -> String {
    guard let payloadJSON,
      let obj = (try? JSONValue.parse(data: Data(payloadJSON.utf8)))?.objectValue
    else { return type }
    var parts: [String] = []
    for key in ["action", "routineName", "skill", "status", "model", "provider", "error", "reason", "title"] {
      if let v = obj[key]?.stringValue, !v.isEmpty {
        parts.append(redactSecrets(String(v.prefix(120))))
      }
    }
    if parts.isEmpty { return type }
    return parts.joined(separator: " · ")
  }

  private static func readWebhookReceipts(db: OpaquePointer, limit: Int) -> [ConnectorWebhookReceipt] {
    let cols = tableColumns(db: db, table: "projection_webhook_receipts")
    guard cols.contains("receipt_id") else { return [] }
    return queryRows(
      db: db,
      sql: """
        SELECT receipt_id, owner_kind, routine_id, delivery_id, event_type, status, reason, run_id, received_at
        FROM projection_webhook_receipts
        ORDER BY received_at DESC, receipt_id DESC
        LIMIT \(limit)
        """
    ) { stmt in
      guard let rid = columnText(stmt, 0) else { return nil }
      return ConnectorWebhookReceipt(
        id: rid,
        ownerKind: columnText(stmt, 1) ?? "agent",
        routineID: columnText(stmt, 2) ?? "",
        deliveryID: columnText(stmt, 3) ?? "",
        eventType: columnText(stmt, 4) ?? "",
        status: columnText(stmt, 5) ?? "",
        reason: columnText(stmt, 6),
        runID: columnText(stmt, 7),
        receivedAt: columnText(stmt, 8) ?? ""
      )
    }
  }

  private static func readThreads(
    db: OpaquePointer,
    names: [String: String],
    agentID: String?,
    limit: Int,
    threadID: String? = nil
  ) -> [ConnectorThreadSummary] {
    let hasProj = tableColumns(db: db, table: "projection_threads").contains("thread_id")
    let hasAgentThreads = tableColumns(db: db, table: "projection_agent_threads").contains("thread_id")
    let hasMsgs = tableColumns(db: db, table: "projection_thread_messages").contains("message_json")
    let hasCtx = tableColumns(db: db, table: "thread_context_usage").contains("usage_json")
    guard hasProj || hasAgentThreads else { return [] }

    var msgStats: [String: (Int, String?)] = [:]
    if hasMsgs {
      let statsSQL = """
        SELECT thread_id, COUNT(*), (
          SELECT json_extract(m2.message_json, '$.text')
          FROM projection_thread_messages m2
          WHERE m2.thread_id = m.thread_id
          ORDER BY m2.created_at DESC, m2.ordinal DESC
          LIMIT 1
        )
        FROM projection_thread_messages m
        GROUP BY thread_id
        """
      for (tid, cnt, lastText) in queryRows(db: db, sql: statsSQL, map: { stmt -> (String, Int, String?)? in
        guard let tid = columnText(stmt, 0) else { return nil }
        let preview = columnText(stmt, 2).map { raw -> String in
          let clean = redactSecrets(raw.replacingOccurrences(of: "\n", with: " "))
          return clean.count > 160 ? String(clean.prefix(160)) + "…" : clean
        }
        return (tid, Int(sqlite3_column_int(stmt, 1)), preview)
      }) {
        msgStats[tid] = (cnt, lastText)
      }
    }

    var ctxByThread: [String: ConnectorContextUsage] = [:]
    if hasCtx {
      for (tid, usage) in queryRows(
        db: db,
        sql: "SELECT thread_id, usage_json FROM thread_context_usage",
        map: { stmt -> (String, ConnectorContextUsage)? in
          guard let tid = columnText(stmt, 0), let cu = parseContextUsage(columnText(stmt, 1)) else { return nil }
          return (tid, cu)
        }
      ) {
        ctxByThread[tid] = usage
      }
    }

    var clauses: [String] = []
    var binds: [String] = []
    let alias = hasProj ? "t" : "a"
    if let threadID, !threadID.isEmpty {
      binds.append(threadID)
      clauses.append("\(alias).thread_id = ?\(binds.count)")
    }
    if let agentID, !agentID.isEmpty {
      binds.append(agentID)
      clauses.append("\(alias).agent_id = ?\(binds.count)")
    }
    let whereSQL = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")

    let sql: String
    if hasProj && hasAgentThreads {
      sql = """
        SELECT t.thread_id, t.agent_id, COALESCE(NULLIF(a.title, ''), t.title),
               t.active_turn_id, a.origin, a.outcome, t.updated_at
        FROM projection_threads t
        LEFT JOIN projection_agent_threads a ON a.thread_id = t.thread_id
        \(whereSQL)
        ORDER BY t.updated_at DESC
        LIMIT \(limit)
        """
    } else if hasProj {
      sql = """
        SELECT t.thread_id, t.agent_id, t.title, t.active_turn_id, NULL, NULL, t.updated_at
        FROM projection_threads t
        \(whereSQL)
        ORDER BY t.updated_at DESC
        LIMIT \(limit)
        """
    } else {
      sql = """
        SELECT a.thread_id, a.agent_id, a.title, NULL, a.origin, a.outcome, a.updated_at
        FROM projection_agent_threads a
        \(whereSQL)
        ORDER BY a.updated_at DESC
        LIMIT \(limit)
        """
    }
    return queryRows(db: db, sql: sql, bind: { stmt in
      for (idx, val) in binds.enumerated() {
        sqlite3_bind_text(stmt, Int32(idx + 1), val, -1, sqliteTransient)
      }
    }) { stmt in
      guard let tid = columnText(stmt, 0) else { return nil }
      let aid = columnText(stmt, 1) ?? ""
      let stats = msgStats[tid]
      return ConnectorThreadSummary(
        id: tid,
        agentID: aid,
        agentName: names[aid],
        title: columnText(stmt, 2) ?? tid,
        activeTurnID: columnText(stmt, 3),
        messageCount: stats?.0,
        lastMessagePreview: stats?.1,
        origin: columnText(stmt, 4),
        outcome: columnText(stmt, 5),
        updatedAt: columnText(stmt, 6),
        contextUsage: ctxByThread[tid]
      )
    }
  }

  private static func columnText(_ stmt: OpaquePointer, _ index: Int32) -> String? {
    guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
      let ptr = sqlite3_column_text(stmt, index)
    else { return nil }
    return String(cString: ptr)
  }

  private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession,
      task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse,
      newRequest request: URLRequest,
      completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
      completionHandler(nil)
    }
  }
}
