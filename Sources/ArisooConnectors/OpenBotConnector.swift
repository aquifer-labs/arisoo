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

  public static let defaultSupportDirectory =
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support/OpenBot", isDirectory: true).path

  private static let maxResponseBytes = 4 * 1024 * 1024

  public init(
    config: ConnectorConfig,
    baseDirectory: String = ".",
    secretProvider: (any SecretProvider)? = nil
  ) {
    self.id = config.id
    self.displayName = config.displayName ?? ConnectorKind.openbot.defaultDisplayName
    self.config = config
    self.baseDirectory = baseDirectory
    self.secretProvider = secretProvider
  }

  public func status() async -> ConnectorStatus {
    let readOnly = !config.allowMutations || config.allowedAgentIDs.isEmpty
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
        return try Self.parseAgentsResponse(data)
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
    }
    if let endpoint = resolvedAutomationURL(), let token = resolvedAutomationToken() {
      do {
        let path = agentID.map { "/v1/agents/\($0)/routines" } ?? "/v1/routines"
        let data = try await httpRequest(
          method: "GET",
          baseURL: endpoint,
          path: path,
          token: token,
          body: nil
        )
        return try Self.parseRoutinesResponse(data, filterAgentID: agentID)
      } catch {
        if !config.allowSQLiteFallback {
          throw error
        }
      }
    }

    guard config.allowSQLiteFallback, let dbPath = resolvedDBPath() else {
      throw ArisooError.executionFailed(
        "OpenBot connector '\(id)' cannot list routines: HTTP automation API unavailable and SQLite fallback disabled."
      )
    }
    return try readRoutinesFromSQLite(path: dbPath, filterAgentID: agentID)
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
    guard callerRole == .admin else {
      throw ArisooError.securityViolation(
        "Routine update on connector '\(id)' requires caller role 'admin' (got '\(callerRole.rawValue)')."
      )
    }
    guard config.allowMutations else {
      throw ArisooError.securityViolation(
        "Connector '\(id)' is read-only (allow_mutations = false)."
      )
    }
    guard !config.allowedAgentIDs.isEmpty, config.allowedAgentIDs.contains(agentID) else {
      throw ArisooError.securityViolation(
        "Agent '\(agentID)' is not in the explicit allowed_agent_ids allowlist for connector '\(id)'."
      )
    }
    try Self.validateIdentifierSegment(agentID, label: "agentID")
    try Self.validateIdentifierSegment(routineID, label: "routineID")
    guard !update.isEmpty else {
      throw ArisooError.invalidData("Routine update must specify at least one mutable field.")
    }
    guard let endpoint = resolvedAutomationURL(), let token = resolvedAutomationToken() else {
      throw ArisooError.executionFailed(
        "Routine update on connector '\(id)' requires the official local HTTP automation API; writable SQLite is never permitted."
      )
    }

    let bodyData = try JSONEncoder().encode(update)
    let data = try await httpRequest(
      method: "PATCH",
      baseURL: endpoint,
      path: "/v1/agents/\(agentID)/routines/\(routineID)",
      token: token,
      body: bodyData
    )
    let parsed = try Self.parseSingleRoutineResponse(data)
    return parsed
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

    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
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
    let triggers = (obj["triggers"]?.arrayValue ?? []).compactMap { t -> ConnectorTriggerSummary? in
      guard let to = t.objectValue,
        let tid = to["trigger_id"]?.stringValue ?? to["id"]?.stringValue
      else { return nil }
      return ConnectorTriggerSummary(
        triggerID: tid,
        scheduleJSON: to["schedule_json"]?.stringValue ?? to["schedule"]?.stringValue,
        nextRunAt: to["next_run_at"]?.stringValue ?? to["nextRunAt"]?.stringValue
      )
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

  private func readAgentsFromSQLite(path: String) throws -> [ConnectorAgent] {
    try withReadOnlySQLite(path: path) { db in
      let cols = Self.tableColumns(db: db, table: "projection_agents")
      func colOrNull(_ name: String) -> String {
        cols.contains(name.lowercased()) ? name : "NULL"
      }
      let orderBy = cols.contains("sort_order") ? "sort_order ASC, agent_id ASC" : "agent_id ASC"
      let sql = """
        SELECT agent_id, \(colOrNull("thread_id")), \(colOrNull("model")), \(colOrNull("updated_at")),
               \(colOrNull("agent_json")), \(colOrNull("provider")), \(colOrNull("workspace")),
               \(colOrNull("status"))
        FROM projection_agents
        ORDER BY \(orderBy)
        """
      var stmt: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
        throw ArisooError.executionFailed(
          "SQLite prepare failed: \(String(cString: sqlite3_errmsg(db)))"
        )
      }
      defer { sqlite3_finalize(stmt) }
      var agents: [ConnectorAgent] = []
      while sqlite3_step(stmt) == SQLITE_ROW {
        guard let agentID = Self.columnText(stmt, 0) else { continue }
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
        agents.append(
          ConnectorAgent(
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
            source: .sqliteReadOnly
          )
        )
      }
      return agents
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
        let schedExpr = trigCols.contains("schedule_json") ? "schedule_json" : "NULL"
        let nextExpr = trigCols.contains("next_run_at") ? "next_run_at" : "NULL"
        let trigSQL = "SELECT trigger_id, routine_id, \(schedExpr), \(nextExpr) FROM projection_routine_triggers"
        var trigStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, trigSQL, -1, &trigStmt, nil) == SQLITE_OK, let trigStmt {
          defer { sqlite3_finalize(trigStmt) }
          while sqlite3_step(trigStmt) == SQLITE_ROW {
            guard let tid = Self.columnText(trigStmt, 0),
              let rid = Self.columnText(trigStmt, 1)
            else { continue }
            triggersByRoutine[rid, default: []].append(
              ConnectorTriggerSummary(
                triggerID: tid,
                scheduleJSON: Self.columnText(trigStmt, 2),
                nextRunAt: Self.columnText(trigStmt, 3)
              )
            )
          }
        }
      }

      // Intentionally NEVER selects secret_ciphertext from projection_routine_webhooks!
      var webhooksByRoutine: [String: [ConnectorWebhookSummary]] = [:]
      let hookCols = Self.tableColumns(db: db, table: "projection_routine_webhooks")
      if hookCols.contains("routine_id"), hookCols.contains("route_id") {
        let evExpr = hookCols.contains("event_type") ? "event_type" : "NULL"
        let urlExpr = hookCols.contains("url") ? "url" : "NULL"
        let hookSQL = "SELECT routine_id, route_id, \(evExpr), \(urlExpr) FROM projection_routine_webhooks"
        var hookStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, hookSQL, -1, &hookStmt, nil) == SQLITE_OK, let hookStmt {
          defer { sqlite3_finalize(hookStmt) }
          while sqlite3_step(hookStmt) == SQLITE_ROW {
            guard let rid = Self.columnText(hookStmt, 0),
              let routeID = Self.columnText(hookStmt, 1)
            else { continue }
            webhooksByRoutine[rid, default: []].append(
              ConnectorWebhookSummary(
                routeID: routeID,
                eventType: Self.columnText(hookStmt, 2),
                url: Self.redactURL(Self.columnText(hookStmt, 3))
              )
            )
          }
        }
      }

      let rCols = Self.tableColumns(db: db, table: "projection_agent_routines")
      func rColOrNull(_ name: String) -> String {
        rCols.contains(name.lowercased()) ? name : "NULL"
      }
      let whereClause = filterAgentID != nil ? "WHERE agent_id = ?1" : ""
      let orderClause = filterAgentID != nil ? "ORDER BY routine_id ASC" : "ORDER BY agent_id ASC, routine_id ASC"
      let sql = """
        SELECT routine_id, agent_id, \(rColOrNull("name")), \(rColOrNull("instruction")),
               \(rColOrNull("active")), \(rColOrNull("timezone")),
               \(rColOrNull("limit_policy")), \(rColOrNull("missed_policy")),
               \(rColOrNull("run_in")), \(rColOrNull("updated_at")),
               \(rColOrNull("last_run_at"))
        FROM projection_agent_routines
        \(whereClause)
        \(orderClause)
        """
      var stmt: OpaquePointer?
      guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
        throw ArisooError.executionFailed(
          "SQLite prepare failed: \(String(cString: sqlite3_errmsg(db)))"
        )
      }
      defer { sqlite3_finalize(stmt) }
      if let filterAgentID {
        sqlite3_bind_text(stmt, 1, filterAgentID, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
      }

      var routines: [ConnectorRoutine] = []
      while sqlite3_step(stmt) == SQLITE_ROW {
        guard let rid = Self.columnText(stmt, 0),
          let aid = Self.columnText(stmt, 1)
        else { continue }
        let isActive = sqlite3_column_type(stmt, 4) != SQLITE_NULL && sqlite3_column_int(stmt, 4) != 0
        let triggers = triggersByRoutine[rid] ?? []
        let webhooks = webhooksByRoutine[rid] ?? []
        routines.append(
          ConnectorRoutine(
            id: rid,
            agentID: aid,
            name: Self.columnText(stmt, 2) ?? rid,
            instruction: Self.columnText(stmt, 3) ?? "",
            active: isActive,
            enabled: isActive,
            schedule: triggers.first?.scheduleJSON,
            triggerCount: triggers.count,
            lastRunAt: Self.columnText(stmt, 10),
            timezone: Self.columnText(stmt, 5),
            limitPolicy: Self.columnText(stmt, 6),
            missedPolicy: Self.columnText(stmt, 7),
            runIn: Self.columnText(stmt, 8),
            triggers: triggers,
            webhooks: webhooks,
            updatedAt: Self.columnText(stmt, 9),
            source: .sqliteReadOnly
          )
        )
      }
      return routines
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
