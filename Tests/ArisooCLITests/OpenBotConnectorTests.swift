import ArisooConnectors
import ArisooCore
import Foundation
import SQLite3
import Testing

private final class MockOpenBotURLProtocol: URLProtocol, @unchecked Sendable {
  struct RecordedRequest: Sendable {
    let method: String
    let path: String
    let body: Data?
    let authHeader: String?
  }

  nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, Data))?
  nonisolated(unsafe) static var recorded: [RecordedRequest] = []
  private static let lock = NSLock()

  static func reset(_ handler: @escaping (URLRequest) throws -> (Int, Data)) {
    lock.lock()
    defer { lock.unlock() }
    self.recorded = []
    self.handler = handler
  }

  static func requests() -> [RecordedRequest] {
    lock.lock()
    defer { lock.unlock() }
    return recorded
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    var bodyData = request.httpBody
    if bodyData == nil, let stream = request.httpBodyStream {
      stream.open()
      defer { stream.close() }
      var buf = [UInt8](repeating: 0, count: 4096)
      var collected = Data()
      while stream.hasBytesAvailable {
        let n = stream.read(&buf, maxLength: buf.count)
        if n <= 0 { break }
        collected.append(buf, count: n)
      }
      bodyData = collected
    }
    Self.lock.lock()
    Self.recorded.append(RecordedRequest(
      method: request.httpMethod ?? "GET",
      path: request.url?.path ?? "",
      body: bodyData,
      authHeader: request.value(forHTTPHeaderField: "Authorization")
    ))
    let fn = Self.handler
    Self.lock.unlock()

    guard let fn else {
      client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
      return
    }
    do {
      let (status, data) = try fn(request)
      let resp = HTTPURLResponse(
        url: request.url!,
        statusCode: status,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "application/json"]
      )!
      client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: data)
      client?.urlProtocolDidFinishLoading(self)
    } catch {
      client?.urlProtocol(self, didFailWithError: error)
    }
  }

  override func stopLoading() {}
}

private func makeMockSession() -> URLSession {
  let cfg = URLSessionConfiguration.ephemeral
  cfg.protocolClasses = [MockOpenBotURLProtocol.self]
  return URLSession(configuration: cfg)
}

private func makeTempOpenBotFixture() throws -> (dir: URL, dbPath: String, accessPath: String) {
  let dir = FileManager.default.temporaryDirectory
    .appendingPathComponent("openbot-v053-\(UUID().uuidString)", isDirectory: true)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  let dbPath = dir.appendingPathComponent("openbot.db").path
  let accessPath = dir.appendingPathComponent("openbot-mcp-access-v1.json").path

  var db: OpaquePointer?
  #expect(sqlite3_open(dbPath, &db) == SQLITE_OK)
  guard let db else { throw ArisooError.executionFailed("open temp db failed") }
  defer { sqlite3_close(db) }

  let now = ISO8601DateFormatter().string(from: .now)
  let sql = """
    CREATE TABLE projection_agents (
      agent_id TEXT PRIMARY KEY, thread_id TEXT, model TEXT, updated_at TEXT,
      sort_order INTEGER, agent_json TEXT
    );
    CREATE TABLE projection_agent_routines (
      routine_id TEXT PRIMARY KEY, agent_id TEXT, name TEXT, instruction TEXT,
      active INTEGER, timezone TEXT, limit_policy TEXT, missed_policy TEXT,
      run_in TEXT, created_at TEXT, updated_at TEXT, last_run_at TEXT
    );
    CREATE TABLE projection_routine_triggers (
      trigger_id TEXT PRIMARY KEY, routine_id TEXT, schedule_json TEXT, next_run_at TEXT
    );
    CREATE TABLE projection_routine_webhooks (
      routine_id TEXT PRIMARY KEY, route_id TEXT, event_type TEXT,
      secret_ciphertext TEXT, url TEXT
    );
    CREATE TABLE projection_routine_runs (
      run_id TEXT PRIMARY KEY, routine_id TEXT, agent_id TEXT, trigger_id TEXT,
      run_kind TEXT, scheduled_for TEXT, routine_name TEXT, instruction TEXT,
      delivery_id TEXT, status TEXT, error TEXT, created_at TEXT, updated_at TEXT,
      missed_count INTEGER, run_source TEXT
    );
    CREATE TABLE projection_messaging_connections (
      connection_id TEXT PRIMARY KEY, platform TEXT, workspace_name TEXT,
      enabled INTEGER, last_error_code TEXT, updated_at TEXT
    );
    CREATE TABLE workflows (
      workflow_id TEXT PRIMARY KEY, title TEXT, paused INTEGER, updated_at TEXT
    );
    CREATE TABLE projection_agent_threads (
      thread_id TEXT PRIMARY KEY, agent_id TEXT, origin TEXT, title TEXT,
      outcome TEXT, updated_at TEXT
    );
    CREATE TABLE projection_agent_memories (memory_id TEXT PRIMARY KEY, agent_id TEXT, text TEXT);
    CREATE TABLE proactive_follow_ups (member_id TEXT PRIMARY KEY, state_json TEXT, next_due_at TEXT);
    CREATE TABLE projection_mcp_servers (
      mcp_server_id TEXT PRIMARY KEY, name TEXT, transport TEXT, enabled INTEGER,
      command TEXT, args_json TEXT, env_json TEXT, url TEXT, headers_json TEXT
    );
    CREATE TABLE agent_usage_records (
      agent_id TEXT, record_id TEXT, provider TEXT, model TEXT,
      occurred_at TEXT, tokens_json TEXT, estimated_cost_usd REAL
    );
    CREATE TABLE agent_usage_skill_loads (
      agent_id TEXT, load_id TEXT, skill TEXT, tokens INTEGER,
      estimated_cost_usd REAL, occurred_at TEXT
    );
    CREATE TABLE agent_usage_activity (
      agent_id TEXT, activity_id TEXT, kind TEXT, occurred_at TEXT
    );

    INSERT INTO projection_agents VALUES (
      'agent-1', 'thr-1', 'gpt-6-sol', '\(now)', 0,
      '{"name":"Scout","provider":"pi","title":"Ops","reasoningEffort":"high","computerUse":true,"memory":false,"notifications":true,"access":"full","preview":"ready","backupModels":{"order":[{"provider":"google","model":"gemini-4","reasoningEffort":"low"}]}}'
    );
    INSERT INTO projection_agent_routines VALUES (
      'rt-1', 'agent-1', 'Healthcheck', 'check health', 1, 'Europe/Moscow',
      'wait', 'skip', 'chat', '\(now)', '\(now)', '\(now)'
    );
    INSERT INTO projection_routine_triggers VALUES ('tg-1', 'rt-1', '{"kind":"daily","time":"09:00"}', '\(now)');
    INSERT INTO projection_routine_webhooks VALUES ('rt-1', 'wh-1', 'cron', 'TOP_SECRET_CIPHER', 'https://user:pw@example.com/hook?tok=leak');
    INSERT INTO projection_routine_runs VALUES ('run-1', 'rt-1', 'agent-1', 'tg-1', 'scheduled', '\(now)', 'Healthcheck', 'check', 'd1', 'succeeded', NULL, '2026-12-25T10:00:00Z', '2026-12-25T10:00:10Z', NULL, NULL);
    INSERT INTO projection_routine_runs VALUES ('run-2', 'rt-1', 'agent-1', 'tg-1', 'scheduled', '\(now)', 'Healthcheck', 'check', 'd2', 'failed', 'boom', '2026-12-26T10:00:00Z', '2026-12-26T10:00:10Z', 1, 'test');
    INSERT INTO projection_messaging_connections VALUES ('mc-1', 'telegram', 'Ops Room', 1, NULL, '\(now)');
    INSERT INTO workflows VALUES ('wf-1', 'Deploy Check', 0, '\(now)');
    INSERT INTO projection_agent_threads VALUES ('thr-1', 'agent-1', 'user', 'Check host', 'completed', '\(now)');
    INSERT INTO projection_agent_memories VALUES ('m1', 'agent-1', 'mem');
    INSERT INTO proactive_follow_ups VALUES ('f1', '{}', '\(now)');
    INSERT INTO projection_mcp_servers VALUES (
      'mcp-stale', 'artesian-old', 'stdio', 1, '/opt/homebrew/opt/artesian/bin/artesian-mcp',
      '["--stdio"]', '[{"name":"API_SECRET_KEY","value":"SUPER_SECRET_VALUE"}]', '',
      '[{"name":"X-Auth","value":"HEADER_SECRET_VALUE"}]'
    );
    INSERT INTO agent_usage_records VALUES (
      'agent-1', 'u1', 'pi', 'gpt-6-sol', '\(now)',
      '{"uncachedInput":100,"cachedInput":200,"output":50}', 0.25
    );
    INSERT INTO agent_usage_skill_loads VALUES ('agent-1', 's1', 'graphify', 500, 0.05, '\(now)');
    INSERT INTO agent_usage_activity VALUES ('agent-1', 'a1', 'turn', '\(now)');
    INSERT INTO agent_usage_activity VALUES ('agent-1', 'a2', 'user', '\(now)');
    """
  #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)

  let access = """
    {"version":1,"revision":7,"servers":{"mcp-stale":{"everyone":"use","agents":["agent-1"],"roles":{}}}}
    """
  try access.write(toFile: accessPath, atomically: true, encoding: .utf8)
  return (dir, dbPath, accessPath)
}

@Suite("OpenBot Connector v0.5.3")
struct OpenBotConnectorTests {
  @Test func enrichedSQLiteQueriesAndStrictSecretRedaction() async throws {
    let fixture = try makeTempOpenBotFixture()
    defer { try? FileManager.default.removeItem(at: fixture.dir) }

    let cfg = ConnectorConfig(
      id: "openbot-test",
      kind: "openbot",
      enabled: true,
      dbPath: fixture.dbPath,
      mcpAccessPath: fixture.accessPath,
      allowSQLiteFallback: true,
      allowMutations: false,
      allowedAgentIDs: []
    )
    let connector = OpenBotConnector(config: cfg)

    let overview = try await connector.overview()
    #expect(overview.counts.agents == 1)
    #expect(overview.counts.routines == 1)
    #expect(overview.counts.failedRuns == 1)
    #expect(overview.counts.staleMcpWarnings == 1)
    #expect(overview.messagingConnections.first?.provider == "telegram")
    #expect(overview.workflows.first?.enabled == true)
    #expect(overview.followUpsCount == 1)
    #expect(overview.agentMemoriesCount == 1)
    #expect(overview.threads.count == 1)
    #expect(overview.localScriptsReady == false)

    let agents = try await connector.listAgents()
    #expect(agents.first?.reasoningEffort == "high")
    #expect(agents.first?.backupModels?.first?.model == "gemini-4")
    #expect(agents.first?.computerUse == true)
    #expect(agents.first?.memoryEnabled == false)
    #expect(agents.first?.accessMode == "full")
    #expect(agents.first?.activeRoutineCount == 1)
    #expect(agents.first?.totalRunCount == 2)

    let routines = try await connector.listRoutines(agentID: nil)
    #expect(routines.first?.lastRunStatus == "failed")
    #expect(routines.first?.lastRunError == "boom")
    #expect(routines.first?.recentStatuses == ["succeeded", "failed"])
    let rtJSON = String(decoding: try JSONEncoder().encode(routines), as: UTF8.self)
    #expect(!rtJSON.contains("TOP_SECRET_CIPHER"))
    #expect(!rtJSON.contains("leak"))

    let runs = try await connector.listRuns(routineID: "rt-1", agentID: "agent-1", limit: 10)
    #expect(runs.count == 2)
    #expect(runs.first?.status == "failed")
    #expect(runs.first?.agentName == "Scout")

    let mcp = try await connector.listMCPServers()
    #expect(mcp.revision == 7)
    #expect(mcp.servers.first?.envKeys == ["API_SECRET_KEY"])
    #expect(mcp.servers.first?.headerKeys == ["X-Auth"])
    #expect(mcp.servers.first?.staleBinaryWarning != nil)
    let mcpJSON = String(decoding: try JSONEncoder().encode(mcp), as: UTF8.self)
    #expect(!mcpJSON.contains("SUPER_SECRET_VALUE"))
    #expect(!mcpJSON.contains("HEADER_SECRET_VALUE"))

    let usage = try await connector.usage(days: 30)
    #expect(usage.windows["24h"]?.requestCount == 1)
    #expect(usage.windows["24h"]?.inputTokens == 100)
    #expect(usage.windows["24h"]?.cacheReadTokens == 200)
    #expect(usage.windows["24h"]?.outputTokens == 50)
    #expect(usage.byAgent.first?.agentName == "Scout")
    #expect(usage.byModel.first?.model == "gpt-6-sol")
    #expect(usage.topSkills.first?.skill == "graphify")
    #expect(usage.recentActivity.turns == 1)
    #expect(usage.recentActivity.userMessages == 1)
  }

  @Test func mutationsUsePOSTEnforceACLAndReturnConflictWhenDisabled() async throws {
    let fixture = try makeTempOpenBotFixture()
    defer { try? FileManager.default.removeItem(at: fixture.dir) }
    let autoDir = fixture.dir.appendingPathComponent("auto", isDirectory: true)
    try FileManager.default.createDirectory(at: autoDir, withIntermediateDirectories: true)
    try "http://127.0.0.1:41999".write(to: autoDir.appendingPathComponent("url"), atomically: true, encoding: .utf8)
    try "mock-token".write(to: autoDir.appendingPathComponent("token"), atomically: true, encoding: .utf8)

    MockOpenBotURLProtocol.reset { req in
      let path = req.url?.path ?? ""
      if path.hasSuffix("/routines/rt-1") {
        return (200, Data(#"{"id":"rt-1","agentId":"agent-1","name":"Healthcheck","instruction":"check","active":false}"#.utf8))
      }
      if path.hasSuffix("/routines") {
        return (200, Data(#"{"id":"rt-2","agentId":"agent-1","name":"New","instruction":"go","active":true}"#.utf8))
      }
      if path.hasSuffix("/routines/rt-1/delete") || path.hasSuffix("/context/clear") {
        return (200, Data(#"{"ok":true}"#.utf8))
      }
      if path.hasSuffix("/instructions") {
        return (200, Data(#"{"fileName":"AGENTS.md","text":"hello"}"#.utf8))
      }
      if path.hasSuffix("/messages") {
        return (200, Data(#"{"messageId":"m1","deliveries":[{"id":"d1","recipientAgentId":"agent-1","status":"queued"}]}"#.utf8))
      }
      return (200, Data(#"{"id":"agent-1","name":"Scout"}"#.utf8))
    }

    let cfg = ConnectorConfig(
      id: "openbot-rw",
      kind: "openbot",
      enabled: true,
      automationDir: autoDir.path,
      allowSQLiteFallback: false,
      allowMutations: true,
      allowedAgentIDs: ["agent-1"]
    )
    let connector = OpenBotConnector(config: cfg, session: makeMockSession())

    _ = try await connector.updateRoutine(
      agentID: "agent-1",
      routineID: "rt-1",
      update: ConnectorRoutineUpdate(active: false),
      callerRole: .admin
    )
    _ = try await connector.createRoutine(
      agentID: "agent-1",
      create: ConnectorRoutineCreate(
        name: "New",
        instruction: "go",
        schedule: .object(["kind": .string("daily"), "time": .string("09:00")])
      ),
      callerRole: .admin
    )
    try await connector.deleteRoutine(agentID: "agent-1", routineID: "rt-1", callerRole: .admin)
    _ = try await connector.updateAgentSettings(
      agentID: "agent-1",
      update: ConnectorAgentSettingsUpdate(model: "gpt-6-sol", reasoningEffort: "high"),
      callerRole: .admin
    )
    _ = try await connector.updateAgentProfile(
      agentID: "agent-1",
      update: ConnectorAgentProfileUpdate(title: "Lead"),
      callerRole: .admin
    )
    _ = try await connector.setAgentInstructions(agentID: "agent-1", text: "hi", callerRole: .admin)
    _ = try await connector.sendAgentMessage(agentID: "agent-1", text: "ping", clientMessageID: nil, callerRole: .admin)
    try await connector.clearAgentContext(agentID: "agent-1", callerRole: .admin)

    let reqs = MockOpenBotURLProtocol.requests()
    #expect(reqs.count == 8)
    for r in reqs {
      #expect(r.method == "POST")
      #expect(r.authHeader == "Bearer mock-token")
    }

    // Path traversal rejected
    await #expect(throws: ArisooError.self) {
      _ = try await connector.getDelivery(agentID: "agent-1", deliveryID: "../secret")
    }

    // allow_mutations = false throws ConnectorConflictError (HTTP 409)
    var roCfg = cfg
    roCfg.allowMutations = false
    let ro = OpenBotConnector(config: roCfg, session: makeMockSession())
    do {
      _ = try await ro.updateRoutine(
        agentID: "agent-1",
        routineID: "rt-1",
        update: ConnectorRoutineUpdate(active: false),
        callerRole: .admin
      )
      Issue.record("Expected ConnectorConflictError")
    } catch let err as ConnectorConflictError {
      #expect(err.code == "mutations_disabled")
    }
  }
}
