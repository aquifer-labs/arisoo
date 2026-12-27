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

  public static let defaultSupportDirectory =
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support/OpenBot", isDirectory: true).path

  private static let maxResponseBytes = 4 * 1024 * 1024
  private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  private static let localScriptsHintUnavailable =
    "Enable Local scripts on an agent in OpenBot Settings to unlock live controls (currently in read-only SQLite fallback)."
  private static let localScriptsHintDisabled =
    "Connector mutations are disabled in arisoo.toml (set allow_mutations = true and list allowed_agent_ids)."

  public init(
    config: ConnectorConfig,
    baseDirectory: String = ".",
    secretProvider: (any SecretProvider)? = nil,
    session: URLSession? = nil
  ) {
    self.id = config.id
    self.displayName = config.displayName ?? ConnectorKind.openbot.defaultDisplayName
    self.config = config
    self.baseDirectory = baseDirectory
    self.secretProvider = secretProvider
    self.injectedSession = session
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
    let access = try? await inspectMCPAccess()
    var accessByServer: [String: ConnectorMCPAccessEntry] = [:]
    for entry in access?.servers ?? [] {
      accessByServer[entry.serverID] = entry
    }
    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath(),
      FileManager.default.fileExists(atPath: dbPath)
    else {
      return ConnectorMCPReport(revision: access?.revision, servers: [])
    }
    return try withReadOnlySQLite(path: dbPath) { db in
      let cols = Self.tableColumns(db: db, table: "projection_mcp_servers")
      guard cols.contains("mcp_server_id") else {
        return ConnectorMCPReport(revision: access?.revision, servers: [])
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
      return ConnectorMCPReport(revision: access?.revision, servers: servers)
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
    let (endpoint, token) = try requireHTTPAPIEndpoint(agentID: agentID)
    let data = try await httpRequest(
      method: "GET",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/pending",
      token: token,
      body: nil
    )
    return try JSONValue.parse(data: data)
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
