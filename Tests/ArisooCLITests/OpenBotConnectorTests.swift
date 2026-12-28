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
    CREATE TABLE projection_threads (
      thread_id TEXT PRIMARY KEY, agent_id TEXT, title TEXT, active_turn_id TEXT,
      created_at TEXT, updated_at TEXT, last_event_sequence INTEGER
    );
    CREATE TABLE projection_thread_messages (
      thread_id TEXT, message_id TEXT, turn_id TEXT, author TEXT, status TEXT,
      item_type TEXT, created_at TEXT, ordinal INTEGER, message_json TEXT,
      last_event_sequence INTEGER, PRIMARY KEY(thread_id, message_id)
    );
    CREATE TABLE projection_turns (
      turn_id TEXT PRIMARY KEY, thread_id TEXT, provider_session_id TEXT,
      status TEXT, started_at TEXT, completed_at TEXT, last_event_sequence INTEGER
    );
    CREATE TABLE projection_thread_activities (
      activity_id TEXT PRIMARY KEY, thread_id TEXT, turn_id TEXT,
      activity_type TEXT, payload_json TEXT, created_at TEXT, last_event_sequence INTEGER
    );
    CREATE TABLE thread_context_usage (
      thread_id TEXT PRIMARY KEY, external_session_id TEXT, usage_json TEXT
    );
    CREATE TABLE thread_file_history (
      thread_id TEXT PRIMARY KEY, agent_id TEXT, paths_json TEXT, folders_json TEXT, updated_at TEXT
    );
    CREATE TABLE routine_flow_steps (
      step_id TEXT PRIMARY KEY, run_id TEXT, agent_id TEXT, delivery_id TEXT,
      input TEXT, output TEXT, status TEXT, error TEXT, created_at TEXT, updated_at TEXT
    );
    CREATE TABLE projection_webhook_receipts (
      receipt_id TEXT PRIMARY KEY, owner_kind TEXT, routine_id TEXT, delivery_id TEXT,
      event_type TEXT, status TEXT, reason TEXT, run_id TEXT, received_at TEXT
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
    INSERT INTO projection_threads VALUES ('thr-1', 'agent-1', 'Check host', 'turn-1', '\(now)', '\(now)', 10);
    INSERT INTO projection_threads VALUES ('thr-2', 'agent-1', 'Subthread', NULL, '\(now)', '\(now)', 11);
    INSERT INTO projection_thread_messages VALUES (
      'thr-1', 'msg-1', 'turn-1', 'user', 'completed', 'routine', '2026-12-26T10:00:01Z', 1,
      '{"text":"Run check with Bearer super-secret-jwt-token and sk-abcdef1234567890","delivery":{"id":"d2","status":"completed"},"attachments":[{"id":"a1"}]}', 1
    );
    INSERT INTO projection_thread_messages VALUES (
      'thr-1', 'msg-2', 'turn-1', 'assistant', 'completed', 'final_answer', '2026-12-26T10:00:05Z', 2,
      '{"text":"All clear. password=my_secret_pw"}', 2
    );
    INSERT INTO projection_turns VALUES ('turn-1', 'thr-1', NULL, 'completed', '2026-12-26T10:00:00Z', '2026-12-26T10:00:06Z', 2);
    INSERT INTO projection_thread_activities VALUES (
      'act-1', 'thr-1', 'turn-1', 'routine.run-failed',
      '{"runId":"run-2","routineName":"Healthcheck","error":"api_key=leak999 failed"}', '2026-12-26T10:00:04Z', 3
    );
    INSERT INTO thread_context_usage VALUES (
      'thr-1', 'ext-1',
      '{"usage":{"usedTokens":80386,"windowTokens":500000,"nativeManaged":false,"autoCompactAt":0.6,"estimated":true},"providerLimit":null}'
    );
    INSERT INTO thread_file_history VALUES ('thr-1', 'agent-1', '["/tmp/a.md"]', '["/tmp"]', '\(now)');
    INSERT INTO routine_flow_steps VALUES (
      'step-1', 'run-2', 'agent-1', 'd2', 'Check token=secret_in_input', 'Result sk-1234567890abcdef',
      'failed', 'boom Bearer deadbeef', '2026-12-26T10:00:02Z', '2026-12-26T10:00:06Z'
    );
    INSERT INTO projection_webhook_receipts VALUES (
      'rec-1', 'agent', 'rt-1', 'wp-123', 'peer-ping', 'started', NULL, 'run-2', '2026-12-26T10:00:00Z'
    );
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

@Suite("OpenBot Connector v0.5.3", .serialized)
struct OpenBotConnectorTests {
  @Test func enrichedSQLiteQueriesAndStrictSecretRedaction() async throws {
    let fixture = try makeTempOpenBotFixture()
    defer { try? FileManager.default.removeItem(at: fixture.dir) }

    let cfg = ConnectorConfig(
      id: "openbot-test",
      kind: "openbot",
      enabled: true,
      automationDir: fixture.dir.appendingPathComponent("missing-automation").path,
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
    #expect(overview.counts.threads == 2)
    #expect(overview.counts.webhookReceipts == 1)
    #expect(overview.messagingConnections.first?.provider == "telegram")
    #expect(overview.workflows.first?.enabled == true)
    #expect(overview.followUpsCount == 1)
    #expect(overview.agentMemoriesCount == 1)
    #expect(overview.threads.count == 2)
    #expect(overview.webhookReceipts.count == 1)
    #expect(overview.webhookReceipts.first?.eventType == "peer-ping")
    #expect(overview.httpAPIConnected == false)
    #expect(overview.localScriptsReady == false)
    #expect(overview.mutationsEnabled == false)
    #expect(overview.controlState == "local_scripts_off")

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

  @Test func threadsTranscriptRunFlowStepsWebhooksAndRedaction() async throws {
    let fixture = try makeTempOpenBotFixture()
    defer { try? FileManager.default.removeItem(at: fixture.dir) }

    let cfg = ConnectorConfig(
      id: "openbot-deep",
      kind: "openbot",
      enabled: true,
      dbPath: fixture.dbPath,
      mcpAccessPath: fixture.accessPath,
      allowSQLiteFallback: true,
      allowMutations: false,
      allowedAgentIDs: []
    )
    let connector = OpenBotConnector(config: cfg)

    let threads = try await connector.listThreads(agentID: "agent-1", limit: 20)
    #expect(threads.count == 2)
    let thr1 = try #require(threads.first(where: { $0.id == "thr-1" }))
    #expect(thr1.activeTurnID == "turn-1")
    #expect(thr1.messageCount == 2)
    #expect(thr1.contextUsage?.usedTokens == 80_386)
    #expect(thr1.contextUsage?.windowTokens == 500_000)
    #expect(thr1.lastMessagePreview?.contains("my_secret_pw") == false)
    let thrJSON = String(decoding: try JSONEncoder().encode(thr1), as: UTF8.self)
    #expect(thrJSON.contains("\"threadID\":\"thr-1\""))

    let transcript = try await connector.threadTranscript(threadID: "thr-1", limit: 50)
    #expect(transcript.messages.count == 2)
    #expect(transcript.messages.first?.id == "msg-1")
    #expect(transcript.messages.first?.deliveryID == "d2")
    #expect(transcript.messages.first?.attachmentsCount == 1)
    #expect(transcript.turns.count == 1)
    #expect(transcript.activities.count == 1)
    #expect(transcript.fileHistory?.paths == ["/tmp/a.md"])
    #expect(transcript.contextUsage?.autoCompactAt == 0.6)
    let tJSON = String(decoding: try JSONEncoder().encode(transcript), as: UTF8.self)
    #expect(!tJSON.contains("super-secret-jwt-token"))
    #expect(!tJSON.contains("sk-abcdef1234567890"))
    #expect(!tJSON.contains("my_secret_pw"))
    #expect(!tJSON.contains("leak999"))
    #expect(tJSON.contains("[REDACTED]"))

    let detail = try await connector.runDetail(runID: "run-2")
    #expect(detail.run.id == "run-2")
    #expect(detail.threadID == "thr-1")
    #expect(detail.flowSteps.count == 1)
    #expect(detail.flowSteps.first?.agentName == "Scout")
    let rJSON = String(decoding: try JSONEncoder().encode(detail), as: UTF8.self)
    #expect(!rJSON.contains("secret_in_input"))
    #expect(!rJSON.contains("sk-1234567890abcdef"))
    #expect(!rJSON.contains("deadbeef"))

    let receipts = try await connector.listWebhookReceipts(limit: 10)
    #expect(receipts.count == 1)
    #expect(receipts.first?.runID == "run-2")
    #expect(receipts.first?.deliveryID == "wp-123")
  }

  @Test func transportVsControlStateWildcardAllowlistTriggerAndCreateAgent() async throws {
    let fixture = try makeTempOpenBotFixture()
    defer { try? FileManager.default.removeItem(at: fixture.dir) }
    let autoDir = fixture.dir.appendingPathComponent("auto2", isDirectory: true)
    try FileManager.default.createDirectory(at: autoDir, withIntermediateDirectories: true)
    try "http://127.0.0.1:42000".write(to: autoDir.appendingPathComponent("url"), atomically: true, encoding: .utf8)
    try "tok".write(to: autoDir.appendingPathComponent("token"), atomically: true, encoding: .utf8)

    MockOpenBotURLProtocol.reset { req in
      let path = req.url?.path ?? ""
      if req.httpMethod == "GET", path == "/v1/agents" {
        return (200, Data(#"[{"id":"agent-1","name":"Scout","queuedMessages":0,"routines":[]}]"#.utf8))
      }
      if req.httpMethod == "GET", path == "/v1/agents/agent-1/routines" {
        return (200, Data(#"[{"id":"rt-live","agentId":"agent-1","name":"Live","instruction":"run","active":true,"trigger":{"id":"t1","schedule":{"kind":"custom","expression":"0 19 * * 0,3"},"nextRunAt":"2026-12-27T16:00:00Z"}}]"#.utf8))
      }
      if req.httpMethod == "POST", path == "/v1/agents/agent-1/messages" {
        return (200, Data(#"{"messageId":"m9","deliveries":[{"id":"d9","recipientAgentId":"agent-1","status":"queued"}]}"#.utf8))
      }
      if req.httpMethod == "POST", path == "/v1/agents/agent-1/agents" {
        return (200, Data(#"{"id":"agent-2","name":"Helper","provider":"pi","model":"gpt-6-sol","localScripts":false}"#.utf8))
      }
      return (404, Data(#"{"error":"nope"}"#.utf8))
    }

    // 1. HTTP API live + allow_mutations = false -> localScriptsReady = true, mutationsEnabled = false
    let roCfg = ConnectorConfig(
      id: "ob-ro",
      kind: "openbot",
      enabled: true,
      automationDir: autoDir.path,
      dbPath: fixture.dbPath,
      allowSQLiteFallback: true,
      allowMutations: false,
      allowedAgentIDs: []
    )
    let roConn = OpenBotConnector(config: roCfg, session: makeMockSession())
    let roOv = try await roConn.overview()
    #expect(roOv.httpAPIConnected == true)
    #expect(roOv.localScriptsReady == true)
    #expect(roOv.mutationsEnabled == false)
    #expect(roOv.controlState == "mutations_disabled")

    // Live singular `trigger` dict decoded cleanly
    let liveRoutines = try await roConn.listRoutines(agentID: "agent-1")
    #expect(liveRoutines.first?.triggers.count == 1)
    #expect(liveRoutines.first?.schedule?.contains("0 19 * * 0,3") == true)
    #expect(liveRoutines.first?.triggers.first?.nextRunAt == "2026-12-27T16:00:00Z")

    // 2. Wildcard allowlist ["*"] + allow_mutations = true -> live_control + trigger & createAgent work
    let rwCfg = ConnectorConfig(
      id: "ob-rw",
      kind: "openbot",
      enabled: true,
      automationDir: autoDir.path,
      dbPath: fixture.dbPath,
      allowSQLiteFallback: true,
      allowMutations: true,
      allowedAgentIDs: ["*"]
    )
    let rwConn = OpenBotConnector(config: rwCfg, session: makeMockSession())
    let rwOv = try await rwConn.overview()
    #expect(rwOv.httpAPIConnected == true)
    #expect(rwOv.localScriptsReady == true)
    #expect(rwOv.mutationsEnabled == true)
    #expect(rwOv.controlState == "live_control")
    #expect(ConnectorStatus.isAgentAllowed("any-agent", allowlist: ["*"]) == true)
    #expect(ConnectorStatus.isAgentAllowed("any-agent", allowlist: []) == true)
    #expect(ConnectorStatus.isAgentAllowed("other", allowlist: ["agent-1"]) == false)

    let triggered = try await rwConn.triggerRoutine(
      routineID: "rt-1",
      agentID: nil,
      instruction: nil,
      clientMessageID: nil,
      callerRole: .admin
    )
    #expect(triggered.objectValue?["deliveryId"]?.stringValue == "d9")
    #expect(triggered.objectValue?["messageId"]?.stringValue == "m9")
    #expect(triggered.objectValue?["status"]?.stringValue == "queued")

    let teammate = try await rwConn.createAgent(
      parentAgentID: "agent-1",
      create: ConnectorAgentCreate(name: "Helper", description: "Ops", initialMessage: "hi"),
      callerRole: .admin
    )
    #expect(teammate.objectValue?["id"]?.stringValue == "agent-2")
  }

  @Test func modelCatalogGroupingVisibilityAndZeroSecrets() async throws {
    let fixture = try makeTempOpenBotFixture()
    defer { try? FileManager.default.removeItem(at: fixture.dir) }

    // Add routine/thread model tables to exercise all DB catalog sources.
    var db: OpaquePointer?
    #expect(sqlite3_open(fixture.dbPath, &db) == SQLITE_OK)
    defer { sqlite3_close(db) }
    let extraSQL = """
      CREATE TABLE agent_routine_models (
        routine_id TEXT PRIMARY KEY, provider TEXT, model TEXT
      );
      CREATE TABLE agent_thread_models (
        thread_id TEXT PRIMARY KEY, provider TEXT, model TEXT
      );
      INSERT INTO agent_routine_models VALUES ('rt-1', 'codex', 'gpt-6.2-sol');
      INSERT INTO agent_thread_models VALUES ('thr-1', 'antigravity', 'gemini-4-neon');
      """
    #expect(sqlite3_exec(db, extraSQL, nil, nil, nil) == SQLITE_OK)

    try #"{"version":1,"off":["opencode"]}"#
      .write(to: fixture.dir.appendingPathComponent("openbot-provider-use-v1.json"), atomically: true, encoding: .utf8)
    try #"{"version":1,"providers":{"opencode":{"hidden":["opencode/big-pickle"]},"google":{"hidden":["gemini-old"]}}}"#
      .write(to: fixture.dir.appendingPathComponent("openbot-model-visibility-v1.json"), atomically: true, encoding: .utf8)
    try #"{"version":1,"defaultProvider":"google","defaultModel":"gemini-4-helium"}"#
      .write(to: fixture.dir.appendingPathComponent("openbot-agent-defaults-v1.json"), atomically: true, encoding: .utf8)

    let piModelsPath = fixture.dir.appendingPathComponent("pi-models.json").path
    let piModels = """
      {
        "providers": {
          "google": {
            "apiKey": "SECRET_PI_KEY_MUST_NOT_LEAK",
            "headers": {"Authorization": "Bearer TOP_SECRET_HEADER"},
            "models": [
              {"id": "gemini-4-helium", "name": "[API] Gemini 4 Helium", "apiKey": "INLINE_SECRET"},
              {"id": "gemini-old", "name": "Gemini Old"}
            ],
            "modelOverrides": {
              "gemini-4-pro": {"name": "[API] Gemini 4 Pro"}
            }
          },
          "opencode": {
            "models": [{"id": "opencode/big-pickle", "name": "Big Pickle"}]
          }
        }
      }
      """
    try piModels.write(toFile: piModelsPath, atomically: true, encoding: .utf8)

    let cfg = ConnectorConfig(
      id: "openbot-cat",
      kind: "openbot",
      enabled: true,
      dbPath: fixture.dbPath,
      mcpAccessPath: fixture.accessPath,
      allowSQLiteFallback: true,
      allowMutations: false,
      allowedAgentIDs: []
    )
    let connector = OpenBotConnector(config: cfg, piModelsPath: piModelsPath)
    let catalog = try await connector.modelCatalog()

    #expect(catalog.efforts == ["low", "medium", "high", "xhigh"])
    #expect(catalog.defaultProvider == "google")
    #expect(catalog.defaultModel == "gemini-4-helium")

    let google = try #require(catalog.providers.first(where: { $0.id == "google" }))
    #expect(google.enabled == true)
    #expect(google.models.first(where: { $0.id == "gemini-4-helium" })?.visible == true)
    #expect(google.models.first(where: { $0.id == "gemini-4-pro" })?.label == "[API] Gemini 4 Pro")
    #expect(google.models.first(where: { $0.id == "gemini-old" })?.visible == false)

    let opencode = try #require(catalog.providers.first(where: { $0.id == "opencode" }))
    #expect(opencode.enabled == false)
    #expect(opencode.models.first(where: { $0.id == "opencode/big-pickle" })?.visible == false)

    #expect(catalog.providers.contains(where: { $0.id == "pi" }))
    #expect(catalog.providers.contains(where: { $0.id == "codex" }))
    #expect(catalog.providers.contains(where: { $0.id == "antigravity" }))

    let json = String(decoding: try JSONEncoder().encode(catalog), as: UTF8.self)
    #expect(!json.contains("SECRET_PI_KEY_MUST_NOT_LEAK"))
    #expect(!json.contains("TOP_SECRET_HEADER"))
    #expect(!json.contains("INLINE_SECRET"))
  }

  @Test func atomicMCPAccessUpdateValidationBackupAndPerms() async throws {
    let fixture = try makeTempOpenBotFixture()
    defer { try? FileManager.default.removeItem(at: fixture.dir) }

    // Seed access file with unknown top-level and per-server keys to ensure preservation.
    let initialAccess = """
      {"version":1,"revision":7,"memberServersLimited":true,"customTop":"keep-me","servers":{"mcp-stale":{"everyone":"use","agents":["agent-1"],"roles":{"role-ops":"manage"},"customServer":"stay"}}}
      """
    try initialAccess.write(toFile: fixture.accessPath, atomically: true, encoding: .utf8)

    let roCfg = ConnectorConfig(
      id: "ob-acl-ro",
      kind: "openbot",
      enabled: true,
      dbPath: fixture.dbPath,
      mcpAccessPath: fixture.accessPath,
      allowSQLiteFallback: true,
      allowMutations: false,
      allowedAgentIDs: []
    )
    let roConn = OpenBotConnector(config: roCfg, piModelsPath: "")
    let report = try await roConn.listMCPServers()
    #expect(report.capabilities.canEditACL == true)
    #expect(report.capabilities.canTestServer == true)
    #expect(report.capabilities.canToggleServer == false)

    do {
      _ = try await roConn.updateMCPAccess(serverID: "mcp-stale", everyone: "none", agents: [], callerRole: .admin)
      Issue.record("Expected ConnectorConflictError when allow_mutations = false")
    } catch let err as ConnectorConflictError {
      #expect(err.code == "mutations_disabled")
    }

    var rwCfg = roCfg
    rwCfg.allowMutations = true
    let rwConn = OpenBotConnector(config: rwCfg, piModelsPath: "")

    // Validation failures
    await #expect(throws: ArisooError.self) {
      _ = try await rwConn.updateMCPAccess(serverID: "mcp-stale", everyone: "admin", agents: ["agent-1"], callerRole: .admin)
    }
    await #expect(throws: ArisooError.self) {
      _ = try await rwConn.updateMCPAccess(serverID: "mcp-does-not-exist", everyone: "use", agents: [], callerRole: .admin)
    }
    await #expect(throws: ArisooError.self) {
      _ = try await rwConn.updateMCPAccess(serverID: "mcp-stale", everyone: "use", agents: ["agent-ghost"], callerRole: .admin)
    }
    await #expect(throws: ArisooError.self) {
      _ = try await rwConn.updateMCPAccess(serverID: "mcp-stale", everyone: "none", agents: [], callerRole: .readonly)
    }

    // Valid first write: bumps revision 7 -> 8, creates .bak once with original revision 7.
    let updated1 = try await rwConn.updateMCPAccess(
      serverID: "mcp-stale",
      everyone: "none",
      agents: ["agent-1", "agent-1"],
      callerRole: .admin
    )
    #expect(updated1.revision == 8)
    #expect(updated1.memberServersLimited == true)
    #expect(updated1.servers.first(where: { $0.serverID == "mcp-stale" })?.everyone == "none")
    #expect(updated1.servers.first(where: { $0.serverID == "mcp-stale" })?.agents == ["agent-1"])
    #expect(updated1.servers.first(where: { $0.serverID == "mcp-stale" })?.roles["role-ops"] == "manage")

    // Second write: bumps 8 -> 9, leaves .bak at original revision 7.
    let updated2 = try await rwConn.updateMCPAccess(
      serverID: "mcp-stale",
      everyone: "manage",
      agents: [],
      callerRole: .admin
    )
    #expect(updated2.revision == 9)

    let rawUpdated = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: fixture.accessPath))) as? [String: Any]
    #expect(rawUpdated?["version"] as? Int == 1)
    #expect(rawUpdated?["revision"] as? Int == 9)
    #expect(rawUpdated?["memberServersLimited"] as? Bool == true)
    #expect(rawUpdated?["customTop"] as? String == "keep-me")
    let rawSrv = (rawUpdated?["servers"] as? [String: Any])?["mcp-stale"] as? [String: Any]
    #expect(rawSrv?["customServer"] as? String == "stay")
    #expect((rawSrv?["roles"] as? [String: Any])?["role-ops"] as? String == "manage")

    let bakPath = fixture.accessPath + ".bak"
    #expect(FileManager.default.fileExists(atPath: bakPath))
    let rawBak = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: bakPath))) as? [String: Any]
    #expect(rawBak?["revision"] as? Int == 7)

    let targetAttrs = try FileManager.default.attributesOfItem(atPath: fixture.accessPath)
    let targetPerms = (targetAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
    #expect(targetPerms == 0o600)
    let bakAttrs = try FileManager.default.attributesOfItem(atPath: bakPath)
    let bakPerms = (bakAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
    #expect(bakPerms == 0o600)
  }

  @Test func mcpServerTestProbeStdioAndHTTPSafeErrors() async throws {
    let fixture = try makeTempOpenBotFixture()
    defer { try? FileManager.default.removeItem(at: fixture.dir) }

    // Create a minimal executable stdio mock MCP script (uses Python stdlib).
    let mockScriptURL = fixture.dir.appendingPathComponent("mock-mcp.py")
    let mockScript = """
      #!/usr/bin/env python3
      import json, sys
      for line in sys.stdin:
          msg = json.loads(line)
          mid = msg.get("id")
          if msg.get("method") == "initialize":
              print(json.dumps({"jsonrpc":"2.0","id":mid,"result":{"protocolVersion":"2024-11-05","serverInfo":{"name":"mock-srv","version":"1.2.3"}}}), flush=True)
          elif msg.get("method") == "tools/list":
              print(json.dumps({"jsonrpc":"2.0","id":mid,"result":{"tools":[{"name":"a"},{"name":"b"}]}}), flush=True)
      """
    try mockScript.write(to: mockScriptURL, atomically: true, encoding: .utf8)
    #expect(chmod(mockScriptURL.path, 0o755) == 0)

    let noToolsURL = fixture.dir.appendingPathComponent("mock-mcp-notools.py")
    let noToolsScript = """
      #!/usr/bin/env python3
      import json, sys
      for line in sys.stdin:
          msg = json.loads(line)
          mid = msg.get("id")
          if msg.get("method") == "initialize":
              print(json.dumps({"jsonrpc":"2.0","id":mid,"result":{"protocolVersion":"2024-11-05","serverInfo":{"name":"no-tools","version":"0.1"}}}), flush=True)
          elif msg.get("method") == "tools/list":
              print(json.dumps({"jsonrpc":"2.0","id":mid,"error":{"code":-32601,"message":"not supported"}}), flush=True)
      """
    try noToolsScript.write(to: noToolsURL, atomically: true, encoding: .utf8)
    #expect(chmod(noToolsURL.path, 0o755) == 0)

    var db: OpaquePointer?
    #expect(sqlite3_open(fixture.dbPath, &db) == SQLITE_OK)
    defer { sqlite3_close(db) }
    let insertSQL = """
      INSERT INTO projection_mcp_servers VALUES (
        'mcp-ok', 'mock-ok', 'stdio', 1, '\(mockScriptURL.path)',
        '[]', '{"SECRET_TOKEN":"NEVER_RETURN_THIS"}', '', '[]'
      );
      INSERT INTO projection_mcp_servers VALUES (
        'mcp-notools', 'mock-notools', 'stdio', 1, '\(noToolsURL.path)',
        '[]', '[]', '', '[]'
      );
      INSERT INTO projection_mcp_servers VALUES (
        'mcp-http', 'mock-http', 'http', 1, '',
        '[]', '[]', 'https://example.invalid/mcp', '{"Authorization":"Bearer HTTP_SECRET_VALUE"}'
      );
      """
    #expect(sqlite3_exec(db, insertSQL, nil, nil, nil) == SQLITE_OK)

    final class Counter: @unchecked Sendable {
      private let lock = NSLock()
      private var value = 0
      func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let v = value
        value += 1
        return v
      }
    }
    let httpCounter = Counter()
    MockOpenBotURLProtocol.reset { _ in
      if httpCounter.next() == 0 {
        return (200, Data(#"{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2024-11-05","serverInfo":{"name":"http-srv","version":"2.0"}}}"#.utf8))
      }
      return (200, Data(#"{"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"t1"}]}}"#.utf8))
    }

    let cfg = ConnectorConfig(
      id: "ob-probe",
      kind: "openbot",
      enabled: true,
      dbPath: fixture.dbPath,
      mcpAccessPath: fixture.accessPath,
      allowSQLiteFallback: true,
      allowMutations: false,
      allowedAgentIDs: []
    )
    let connector = OpenBotConnector(config: cfg, session: makeMockSession(), piModelsPath: "")

    let okRes = try await connector.testMCPServer(serverID: "mcp-ok")
    #expect(okRes.ok == true)
    #expect(okRes.serverName == "mock-srv")
    #expect(okRes.serverVersion == "1.2.3")
    #expect(okRes.toolCount == 2)
    #expect(!String(decoding: try JSONEncoder().encode(okRes), as: UTF8.self).contains("NEVER_RETURN_THIS"))

    let noToolsRes = try await connector.testMCPServer(serverID: "mcp-notools")
    #expect(noToolsRes.ok == true)
    #expect(noToolsRes.serverName == "no-tools")
    #expect(noToolsRes.toolCount == nil)

    let staleRes = try await connector.testMCPServer(serverID: "mcp-stale")
    #expect(staleRes.ok == false)
    #expect(staleRes.error != nil)

    let httpRes = try await connector.testMCPServer(serverID: "mcp-http")
    #expect(httpRes.ok == true)
    #expect(httpRes.serverName == "http-srv")
    #expect(httpRes.toolCount == 1)
    #expect(!String(decoding: try JSONEncoder().encode(httpRes), as: UTF8.self).contains("HTTP_SECRET_VALUE"))

    // HTTP 401 returns safe error without leaking header value
    MockOpenBotURLProtocol.reset { _ in (401, Data(#"{"error":"denied"}"#.utf8)) }
    let deniedRes = try await connector.testMCPServer(serverID: "mcp-http")
    #expect(deniedRes.ok == false)
    #expect(deniedRes.error?.contains("401") == true)
    #expect(deniedRes.error?.contains("HTTP_SECRET_VALUE") == false)
  }
}
