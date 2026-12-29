@testable import ArisooConnectors
import ArisooCore
import ArisooEngine
import ArisooMCP
import ArisooSQL
@testable import ArisooWeb
@testable import arisoo
import Darwin
import Foundation
import SQLite3
import Testing

private struct V044WebMockBackend: ArisooWebBackend {
  let projectName = "Arisoo v0.4.4 Test"
  let executor: any QueryExecutor = V044NoopExecutor()
  let semanticEntries: [JSONValue]
  let connectorStatuses: JSONValue
  let signingKey: Data = Data(repeating: 0xAB, count: 32)

  func memorySessionSigningKey() async -> Data? { signingKey }
  func verifyMemoryUnlockToken(_ token: String) async -> Bool { token == "secret-unlock" }
  func health() async -> JSONValue { .object(["status": .string("ok")]) }
  func listJobs() async -> [JobSpec] { [] }
  func recentRuns(limit: Int) async throws -> [JobRunRecord] { [] }
  func triggerJob(id: String) async throws -> JobRunRecord { throw ArisooError.notFound(id) }
  func listModels() async -> [ModelSpec] { [] }
  func lineageGraph() async -> JSONValue { .object(["nodes": .array([]), "edges": .array([])]) }
  func freshness() async throws -> [FreshnessStatus] { [] }
  func listTenants() async -> [String] { [] }
  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }

  // Intentionally ignores `unlocked` to prove ArisooWebServer ALSO filters fail-closed.
  func listSemanticEntries() async -> [JSONValue] { semanticEntries }
  func listSemanticEntries(unlocked: Bool) async -> [JSONValue] { semanticEntries }

  func listConnectors() async -> JSONValue { connectorStatuses }
  func connectorAgents(id: String) async throws -> JSONValue {
    .object(["connector_id": .string(id), "agents": .array([.object(["id": .string("agent-1")])])])
  }
  func connectorRoutines(id: String, agentID: String?) async throws -> JSONValue {
    .object([
      "connector_id": .string(id),
      "routines": .array([.object(["id": .string("r-1"), "agent_id": .string(agentID ?? "agent-1")])]),
    ])
  }
  func wikiTree(unlocked: Bool) async throws -> JSONValue {
    .object(["pages": .array([.string("index.md")]), "unlocked": .bool(unlocked)])
  }
  func wikiPage(path: String, unlocked: Bool) async throws -> JSONValue {
    .object(["path": .string(path), "markdown": .string("# Hello"), "unlocked": .bool(unlocked)])
  }
  func wikiGraph(unlocked: Bool) async throws -> JSONValue {
    .object(["nodes": .array([]), "edges": .array([]), "unlocked": .bool(unlocked)])
  }
  func wikiLint(unlocked: Bool) async throws -> JSONValue {
    .object(["ok": .bool(true), "issues": .array([]), "unlocked": .bool(unlocked)])
  }
  func wikiRebuild() async throws -> JSONValue {
    .object(["rebuilt": .bool(true)])
  }
  func graphifySummary() async throws -> JSONValue {
    .object(["available": .bool(true), "node_count": .integer(3), "edge_count": .integer(2)])
  }
}

private struct V044NoopExecutor: QueryExecutor {
  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }
  func execute(_ sql: String, timeoutSeconds: Double) async throws {}
}

private struct RawHTTPResult {
  let status: Int
  let body: Data

  func json() throws -> JSONValue {
    try JSONValue.parse(data: body)
  }
}

private func webRoundTrip(
  _ request: String,
  backend: any ArisooWebBackend,
  allowedHosts: [String] = []
) throws -> RawHTTPResult {
  var fds = [Int32](repeating: -1, count: 2)
  guard socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0 else {
    throw ArisooError.executionFailed("socketpair failed")
  }
  let client = fds[0]
  let server = fds[1]
  let closed = DispatchSemaphore(value: 0)
  ArisooWebServer.serveClient(server, using: backend, allowedHosts: allowedHosts) {
    _ = Darwin.close(server)
    closed.signal()
  }
  defer { _ = Darwin.close(client) }
  let raw = Array(request.utf8)
  _ = raw.withUnsafeBytes { Darwin.send(client, $0.baseAddress, $0.count, 0) }
  _ = Darwin.shutdown(client, SHUT_WR)

  var response = Data()
  var buf = [UInt8](repeating: 0, count: 4096)
  while true {
    let n = Darwin.recv(client, &buf, buf.count, 0)
    if n > 0 { response.append(contentsOf: buf.prefix(n)) }
    else { break }
  }
  closed.wait()

  let sep = Data([13, 10, 13, 10])
  guard let range = response.range(of: sep) else {
    throw ArisooError.invalidData("Malformed HTTP response")
  }
  let head = String(decoding: response[..<range.lowerBound], as: UTF8.self)
  let first = head.components(separatedBy: "\r\n").first ?? ""
  let status = Int(first.split(separator: " ").dropFirst().first ?? "0") ?? 0
  return RawHTTPResult(status: status, body: Data(response[range.upperBound...]))
}

@Suite("Arisoo v0.4.4 Security & Connectors")
struct ArisooConnectorsV044Tests {
  @Test func versionIs044AndConfigParsesWikiConnectorsGraphify() throws {
    #expect(ArisooVersion.current == "0.5.10")

    let toml = """
      project_name = "v044-test"

      [wiki]
      enabled = true
      vault_path = "./vault"
      icloud_docs_root = "/tmp/icloud"
      allowed_subpaths = ["10. Medcard", "06. Дипломы"]
      duplicate_window_hours = 72
      rebuild_on_ingest = true

      [graphify]
      enabled = true
      graph_path = "./graphify-out/graph.json"

      [connectors.openbot]
      kind = "openbot"
      display_name = "Local OpenBot"
      enabled = true
      allow_sqlite_fallback = true
      allow_mutations = false
      allowed_agent_ids = ["bot-1"]

      [connectors.orca]
      kind = "orca"
      enabled = true
      """
    let cfg = try ArisooConfig.parse(toml: toml)
    #expect(cfg.wiki.enabled == true)
    #expect(cfg.wiki.vaultPath == "./vault")
    #expect(cfg.wiki.duplicateWindowHours == 72)
    #expect(cfg.wiki.allowedSubpaths == ["10. Medcard", "06. Дипломы"])
    #expect(cfg.graphify.enabled == true)
    #expect(cfg.graphify.graphPath == "./graphify-out/graph.json")
    #expect(cfg.connectors["openbot"]?.kind == "openbot")
    #expect(cfg.connectors["openbot"]?.allowMutations == false)
    #expect(cfg.connectors["openbot"]?.allowedAgentIDs == ["bot-1"])
    #expect(cfg.connectors["orca"]?.kind == "orca")

    let registry = ConnectorRegistry.from(config: cfg)
    #expect(registry.all().count == 2)
    #expect(registry.connector(id: "openbot")?.kind == .openbot)
    #expect(registry.connector(id: "orca")?.kind == .orca)
  }

  @Test func semanticEndpointFiltersToSharedPublicWhenLocked() throws {
    let entries: [JSONValue] = [
      .object(["id": .string("pub"), "tenant": .string("shared"), "classification": .string("public")]),
      .object(["id": .string("priv_shared"), "tenant": .string("shared"), "classification": .string("private")]),
      .object(["id": .string("nda_shared"), "tenant": .string("shared"), "classification": .string("restricted")]),
      .object(["id": .string("tenant_pub"), "tenant": .string("principalwater"), "classification": .string("public")]),
    ]
    let backend = V044WebMockBackend(
      semanticEntries: entries,
      connectorStatuses: .object(["connectors": .array([])])
    )

    // Non-loopback host WITHOUT X-Forwarded-For MUST be treated as locked!
    let locked = try webRoundTrip(
      "GET /api/semantic HTTP/1.1\r\nHost: arisoo.local.example\r\n\r\n",
      backend: backend,
      allowedHosts: ["arisoo.local.example"]
    )
    #expect(locked.status == 200)
    let lockedIDs = try locked.json().arrayValue?.compactMap { $0.objectValue?["id"]?.stringValue }
    #expect(lockedIDs == ["pub"])

    // Loopback with proxy header (X-Real-IP / Forwarded) MUST also be treated as locked!
    let proxied = try webRoundTrip(
      "GET /api/semantic HTTP/1.1\r\nHost: localhost\r\nForwarded: for=203.0.113.9\r\n\r\n",
      backend: backend
    )
    #expect(proxied.status == 200)
    let proxiedIDs = try proxied.json().arrayValue?.compactMap { $0.objectValue?["id"]?.stringValue }
    #expect(proxiedIDs == ["pub"])

    // Trusted local loopback sees all entries.
    let local = try webRoundTrip(
      "GET /api/semantic HTTP/1.1\r\nHost: localhost\r\n\r\n",
      backend: backend
    )
    #expect(local.status == 200)
    #expect(try local.json().arrayValue?.count == 4)
  }

  @Test func sensitiveWikiConnectorAndGraphifyRoutesEnforceAccess() throws {
    let backend = V044WebMockBackend(
      semanticEntries: [],
      connectorStatuses: .object(["connectors": .array([.object(["id": .string("openbot")])])])
    )

    // Locked (non-loopback Host, no X-Forwarded-For, no session cookie) -> 403 on connectors & wiki rebuild
    for req in [
      "GET /api/connectors HTTP/1.1\r\nHost: arisoo.local.example\r\n\r\n",
      "GET /api/connectors/openbot/agents HTTP/1.1\r\nHost: arisoo.local.example\r\n\r\n",
      "GET /api/connectors/openbot/routines HTTP/1.1\r\nHost: arisoo.local.example\r\n\r\n",
      "POST /api/wiki/rebuild HTTP/1.1\r\nHost: arisoo.local.example\r\nContent-Length: 0\r\n\r\n",
      "GET /api/secrets HTTP/1.1\r\nHost: arisoo.local.example\r\n\r\n",
      "GET /api/connectors HTTP/1.1\r\nHost: localhost\r\nSec-Fetch-Site: cross-site\r\n\r\n",
      "GET /api/connectors HTTP/1.1\r\nHost: localhost\r\nX-Real-IP: 10.0.0.5\r\n\r\n",
    ] {
      let res = try webRoundTrip(req, backend: backend, allowedHosts: ["arisoo.local.example"])
      #expect(res.status == 403, "Expected 403 for: \(req)")
    }

    // Trusted local loopback accesses all routes cleanly.
    let wikiTree = try webRoundTrip("GET /api/wiki/tree HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(wikiTree.status == 200)
    #expect(try wikiTree.json().objectValue?["unlocked"] == .bool(true))

    let wikiPage = try webRoundTrip("GET /api/wiki/page?path=index.md HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(wikiPage.status == 200)
    #expect(try wikiPage.json().objectValue?["path"] == .string("index.md"))

    let wikiGraph = try webRoundTrip("GET /api/wiki/graph HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(wikiGraph.status == 200)

    let wikiLint = try webRoundTrip("GET /api/wiki/lint HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(wikiLint.status == 200)

    let wikiRebuild = try webRoundTrip("POST /api/wiki/rebuild HTTP/1.1\r\nHost: localhost\r\nContent-Length: 0\r\n\r\n", backend: backend)
    #expect(wikiRebuild.status == 200)
    #expect(try wikiRebuild.json().objectValue?["rebuilt"] == .bool(true))

    let conns = try webRoundTrip("GET /api/connectors HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(conns.status == 200)

    let agents = try webRoundTrip("GET /api/connectors/openbot/agents HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(agents.status == 200)

    let routines = try webRoundTrip("GET /api/connectors/openbot/routines?agent_id=a1 HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(routines.status == 200)

    let graphify = try webRoundTrip("GET /api/graphify/summary HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(graphify.status == 200)
    #expect(try graphify.json().objectValue?["node_count"] == .integer(3))
  }

  @Test func openBotConnectorSQLiteFallbackIsReadOnlyAndRedactsWebhookSecrets() async throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-openbot-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let dbURL = dir.appendingPathComponent("openbot.db")
    var db: OpaquePointer?
    #expect(sqlite3_open(dbURL.path, &db) == SQLITE_OK)
    let schemaSQL = """
      PRAGMA journal_mode=WAL;
      CREATE TABLE projection_agents (agent_id TEXT, thread_id TEXT, model TEXT, updated_at TEXT, sort_order INTEGER, agent_json TEXT, last_event_sequence INTEGER);
      CREATE TABLE projection_agent_routines (routine_id TEXT, agent_id TEXT, name TEXT, instruction TEXT, active INTEGER, timezone TEXT, created_at TEXT, updated_at TEXT, last_event_sequence INTEGER, limit_policy TEXT, missed_policy TEXT, run_in TEXT, check_script TEXT, ends_at TEXT, ended_at TEXT, end_reason TEXT);
      CREATE TABLE projection_routine_triggers (trigger_id TEXT, routine_id TEXT, schedule_json TEXT, next_run_at TEXT, created_at TEXT, updated_at TEXT, last_event_sequence INTEGER);
      CREATE TABLE projection_routine_webhooks (routine_id TEXT, route_id TEXT, event_type TEXT, filters_json TEXT, secret_ciphertext TEXT, url TEXT, created_at TEXT, updated_at TEXT, last_event_sequence INTEGER);
      INSERT INTO projection_agents VALUES ('bot-allowed', 't1', 'claude', '2026-12-25T10:00:00Z', 1, '{"name":"Helper","provider":"anthropic"}', 1);
      INSERT INTO projection_agent_routines VALUES ('r1', 'bot-allowed', 'Morning', 'Check logs', 1, 'UTC', '2026-12-25', '2026-12-25', 1, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
      INSERT INTO projection_routine_triggers VALUES ('tr1', 'r1', '{"cron":"0 9 * * *"}', '2026-12-26T09:00:00Z', '2026-12-25', '2026-12-25', 1);
      INSERT INTO projection_routine_webhooks VALUES ('r1', 'wh1', 'push', '{}', 'TOP_SECRET_CIPHERTEXT', 'https://user:pass@example.com/hook?token=leak123#frag', '2026-12-25', '2026-12-25', 1);
      """
    #expect(sqlite3_exec(db, schemaSQL, nil, nil, nil) == SQLITE_OK)
    sqlite3_close(db)

    let accessURL = dir.appendingPathComponent("openbot-mcp-access-v1.json")
    try """
      {"version":1,"revision":3,"memberServersLimited":true,"servers":{"mcp-1":{"everyone":"deny","agents":["bot-allowed"],"roles":{"admin":"allow"}}}}
      """.write(to: accessURL, atomically: true, encoding: .utf8)

    let cfg = ConnectorConfig(
      id: "openbot",
      kind: "openbot",
      automationDir: dir.appendingPathComponent("missing-automation").path,
      mcpPort: 59999,
      dbPath: dbURL.path,
      mcpAccessPath: accessURL.path,
      allowSQLiteFallback: true,
      allowMutations: true,
      allowedAgentIDs: ["bot-allowed"]
    )
    let connector = OpenBotConnector(config: cfg)

    let status = await connector.status()
    #expect(status.available == true)
    #expect(status.mode == .sqliteReadOnly)
    #expect(status.readOnly == true) // Fallback is always read-only!

    let agents = try await connector.listAgents()
    #expect(agents.count == 1)
    #expect(agents[0].id == "bot-allowed")
    #expect(agents[0].name == "Helper")

    let routines = try await connector.listRoutines(agentID: "bot-allowed")
    #expect(routines.count == 1)
    #expect(routines[0].triggers.count == 1)
    #expect(routines[0].webhooks.count == 1)
    #expect(routines[0].webhooks[0].url == "https://example.com/hook")
    let encodedRoutines = String(decoding: try JSONEncoder().encode(routines), as: UTF8.self)
    #expect(!encodedRoutines.contains("TOP_SECRET_CIPHERTEXT"))
    #expect(!encodedRoutines.contains("leak123"))
    #expect(!encodedRoutines.contains("user:pass"))

    let access = try await connector.inspectMCPAccess()
    #expect(access.version == 1)
    #expect(access.revision == 3)
    #expect(access.servers.first?.serverID == "mcp-1")

    // Mutation denied for non-admin role
    await #expect(throws: ArisooError.self) {
      _ = try await connector.updateRoutine(
        agentID: "bot-allowed",
        routineID: "r1",
        update: ConnectorRoutineUpdate(active: false),
        callerRole: .author
      )
    }

    // Mutation denied for disallowed agent ID even when caller is .admin
    await #expect(throws: ArisooError.self) {
      _ = try await connector.updateRoutine(
        agentID: "bot-other",
        routineID: "r1",
        update: ConnectorRoutineUpdate(active: false),
        callerRole: .admin
      )
    }

    // Mutation denied when HTTP automation API is unavailable (NEVER writable SQLite!)
    await #expect(throws: ConnectorConflictError.self) {
      _ = try await connector.updateRoutine(
        agentID: "bot-allowed",
        routineID: "r1",
        update: ConnectorRoutineUpdate(active: false),
        callerRole: .admin
      )
    }

    // Mutation denied when allow_mutations = false even for .admin + allowed agent
    var roCfg = cfg
    roCfg.allowMutations = false
    let roConnector = OpenBotConnector(config: roCfg)
    await #expect(throws: ConnectorConflictError.self) {
      _ = try await roConnector.updateRoutine(
        agentID: "bot-allowed",
        routineID: "r1",
        update: ConnectorRoutineUpdate(active: false),
        callerRole: .admin
      )
    }
  }

  @Test func openBotRejectsRemoteEndpointsAndFailsClosedWithoutFallbackToken() async throws {
    // Loopback HTTP/HTTPS accepted.
    #expect(OpenBotConnector.validatedEndpointURL("http://127.0.0.1:8080") != nil)
    #expect(OpenBotConnector.validatedEndpointURL("http://localhost:8080") != nil)
    #expect(OpenBotConnector.validatedEndpointURL("http://[::1]:8080") != nil)
    #expect(OpenBotConnector.validatedEndpointURL("https://127.0.0.1:8443") != nil)
    // Arbitrary remote hosts (even HTTPS) MUST be rejected!
    #expect(OpenBotConnector.validatedEndpointURL("https://evil.example.com") == nil)
    #expect(OpenBotConnector.validatedEndpointURL("https://openbot.example.org/v1") == nil)
    #expect(OpenBotConnector.validatedEndpointURL("http://192.168.1.5:8080") == nil)
    #expect(OpenBotConnector.validatedEndpointURL("http://127.0.0.1:8080?token=x") == nil)

    // Start a tiny local HTTP listener to verify:
    // (1) Missing configured tokenSecret NEVER falls back to <automationDir>/token.
    // (2) MCP HTTP probe NEVER sends Authorization header (automation token).
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-openbot-loopback-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try "LOCAL_AUTO_SECRET_SHOULD_NOT_LEAK".write(
      to: dir.appendingPathComponent("token"), atomically: true, encoding: .utf8
    )

    final class CaptureServer: @unchecked Sendable {
      let fd: Int32
      let port: UInt16
      let lock = NSLock()
      var capturedHeaders: [String] = []

      init() throws {
        let sockFD = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard sockFD >= 0 else { throw ArisooError.executionFailed("socket failed") }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr = in_addr(s_addr: in_addr_t(INADDR_LOOPBACK).bigEndian)
        addr.sin_port = 0
        let b = withUnsafePointer(to: &addr) {
          $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.bind(sockFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
          }
        }
        guard b == 0, Darwin.listen(sockFD, 8) == 0 else {
          _ = Darwin.close(sockFD)
          throw ArisooError.executionFailed("bind/listen failed")
        }
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) {
          $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            getsockname(sockFD, $0, &len)
          }
        }
        self.fd = sockFD
        self.port = UInt16(bigEndian: addr.sin_port)
      }

      func serveOne() {
        DispatchQueue.global(qos: .utility).async {
          let client = Darwin.accept(self.fd, nil, nil)
          guard client >= 0 else { return }
          defer { _ = Darwin.close(client) }
          var buf = [UInt8](repeating: 0, count: 4096)
          let n = Darwin.recv(client, &buf, buf.count, 0)
          if n > 0 {
            let text = String(decoding: buf.prefix(n), as: UTF8.self)
            self.lock.lock()
            self.capturedHeaders.append(text)
            self.lock.unlock()
          }
          let body = #"{"ok":true}"#
          let resp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
          _ = Array(resp.utf8).withUnsafeBytes { Darwin.send(client, $0.baseAddress, $0.count, 0) }
        }
      }

      func close() { _ = Darwin.close(fd) }
    }

    struct EmptySecrets: SecretProvider {
      func secret(named key: String) throws -> String? { nil }
    }

    let srv = try CaptureServer()
    defer { srv.close() }
    try "http://127.0.0.1:\(srv.port)".write(
      to: dir.appendingPathComponent("url"), atomically: true, encoding: .utf8
    )

    // Case 1: tokenSecret configured but missing -> fail closed, no HTTP API call with local token.
    let failClosedCfg = ConnectorConfig(
      id: "openbot-secret",
      kind: "openbot",
      automationDir: dir.path,
      tokenSecret: "MISSING_OPENBOT_TOKEN",
      allowSQLiteFallback: false
    )
    let failClosedConnector = OpenBotConnector(config: failClosedCfg, secretProvider: EmptySecrets())
    let failStatus = await failClosedConnector.status()
    #expect(failStatus.available == false)
    #expect(failStatus.detail.contains("fail-closed"))
    let failCapturedCount = srv.lock.withLock { srv.capturedHeaders.count }
    #expect(failCapturedCount == 0)

    // Case 2: MCP probe MUST NOT send Authorization header even when automation token exists.
    srv.serveOne()
    let mcpProbeCfg = ConnectorConfig(
      id: "openbot-mcp",
      kind: "openbot",
      automationDir: dir.appendingPathComponent("no-url").path,
      mcpPort: Int(srv.port),
      allowSQLiteFallback: false
    )
    try FileManager.default.createDirectory(
      at: dir.appendingPathComponent("no-url"), withIntermediateDirectories: true
    )
    try "LOCAL_AUTO_SECRET_SHOULD_NOT_LEAK".write(
      to: dir.appendingPathComponent("no-url/token"), atomically: true, encoding: .utf8
    )
    let mcpConnector = OpenBotConnector(config: mcpProbeCfg)
    let mcpStatus = await mcpConnector.status()
    #expect(mcpStatus.available == true)
    #expect(mcpStatus.mode == .mcpHTTP)
    let captured = srv.lock.withLock { srv.capturedHeaders.joined(separator: "\n") }
    #expect(!captured.lowercased().contains("authorization:"))
    #expect(!captured.contains("LOCAL_AUTO_SECRET_SHOULD_NOT_LEAK"))
  }

  @Test func connectorsBackendEncodesCheckedAtAsISO8601() async throws {
    let cfg = try ArisooConfig.parse(toml: """
      project_name = "iso-test"
      [connectors.stub_orca]
      kind = "orca"
      enabled = true
      """)
    let backend = LiveWebBackend(config: cfg, executor: V044NoopExecutor(), scheduler: nil)
    let payload = await backend.listConnectors()
    let first = try #require(payload.objectValue?["connectors"]?.arrayValue?.first?.objectValue)
    let checkedAt = try #require(first["checkedAt"]?.stringValue)
    #expect(ISO8601DateFormatter().date(from: checkedAt) != nil)
  }

  @Test func metabaseOriginValidationPinsOriginAndRejectsUnsafeURLs() throws {
    let (_, origin) = try MetabaseGlossary.validatedEndpoint(baseURL: "https://bi.example.com/metabase")
    #expect(origin == MetabaseGlossary.Origin(scheme: "https", host: "bi.example.com", port: nil))

    let (same, _) = try MetabaseGlossary.validatedEndpoint(baseURL: "https://bi.example.com/api/glossary/42")
    try MetabaseGlossary.verifyPinnedOrigin(same, expected: origin)

    #expect(throws: ArisooError.self) {
      try MetabaseGlossary.verifyPinnedOrigin(
        URL(string: "https://evil.example.com/api/glossary/42")!,
        expected: origin
      )
    }
    #expect(throws: ArisooError.self) {
      _ = try MetabaseGlossary.validatedEndpoint(baseURL: "http://bi.example.com")
    }
    #expect(throws: ArisooError.self) {
      _ = try MetabaseGlossary.validatedEndpoint(baseURL: "https://user:pass@bi.example.com")
    }
    #expect(throws: ArisooError.self) {
      _ = try MetabaseGlossary.validatedEndpoint(baseURL: "https://bi.example.com?token=leak")
    }
  }

  @Test func wikiVaultSeparationSemanticFailClosedAndMultiDomainCompile() async throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-wiki-sep-\(UUID().uuidString)", isDirectory: true)
    let semanticDir = root.appendingPathComponent("semantic", isDirectory: true)
    let vaultRoot = root.appendingPathComponent("vault", isDirectory: true)
    try FileManager.default.createDirectory(at: semanticDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: vaultRoot, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    // Two shared semantic entries across distinct domains ("identity" and "docs") plus one tenant entry ("health").
    try """
      {"id":"identity_entity","title":"Identity Entity","description":"Shared identity term","tenant":"shared","domain":"identity","classification":"public"}
      """.write(to: semanticDir.appendingPathComponent("identity.json"), atomically: true, encoding: .utf8)
    try """
      {"id":"rag_chunk","title":"RAG Chunk","description":"Shared docs term","tenant":"shared","domain":"docs","classification":"public"}
      """.write(to: semanticDir.appendingPathComponent("docs.json"), atomically: true, encoding: .utf8)
    try """
      {"id":"sleep_score","title":"Sleep Score","description":"Tenant health term","tenant":"alice","domain":"health","classification":"internal"}
      """.write(to: semanticDir.appendingPathComponent("sleep.json"), atomically: true, encoding: .utf8)

    let cfg = ArisooConfig(
      projectName: "wiki-sep-test",
      tenants: [
        "alice": TenantConfig(
          id: "alice",
          catalogDSN: ":memory:",
          dataPath: root.path,
          domains: ["health"]
        )
      ],
      wiki: WikiConfig(enabled: true, vaultPath: vaultRoot.path),
      baseDirectory: root.path
    )

    // Physical separation: <root>/shared/ vs <root>/tenants/alice/
    let sharedURL = try WikiCommand.vaultURL(for: cfg, tenant: "shared")
    let aliceURL = try WikiCommand.vaultURL(for: cfg, tenant: "alice")
    #expect(sharedURL.lastPathComponent == "shared")
    #expect(aliceURL.path.hasSuffix("/tenants/alice"))
    #expect(!aliceURL.path.hasPrefix(sharedURL.path))

    // Compile shared vault -> compiles BOTH identity & docs entries (NOT hardcoded "shared" domain!)
    let identitySlug = WikiVault.semanticConceptSlug(domain: "identity", id: "identity_entity")
    let docsSlug = WikiVault.semanticConceptSlug(domain: "docs", id: "rag_chunk")
    let sleepSlug = WikiVault.semanticConceptSlug(domain: "health", id: "sleep_score")
    let sharedReport = try WikiCommand.compileVault(config: cfg, tenant: "shared")
    #expect(sharedReport.conceptCount == 2)
    #expect(FileManager.default.fileExists(atPath: sharedURL.appendingPathComponent("concepts/\(identitySlug).md").path))
    #expect(FileManager.default.fileExists(atPath: sharedURL.appendingPathComponent("concepts/\(docsSlug).md").path))
    #expect(!FileManager.default.fileExists(atPath: sharedURL.appendingPathComponent("concepts/\(sleepSlug).md").path))

    // Compile tenant vault -> uses configured domain ["health"] (NOT tenant name "alice")
    let aliceReport = try WikiCommand.compileVault(config: cfg, tenant: "alice")
    #expect(aliceReport.conceptCount == 1)
    #expect(FileManager.default.fileExists(atPath: aliceURL.appendingPathComponent("concepts/\(sleepSlug).md").path))

    // Place private note in shared/notes/ and secret in tenants/alice/notes/
    let sharedNotes = sharedURL.appendingPathComponent("notes", isDirectory: true)
    try FileManager.default.createDirectory(at: sharedNotes, withIntermediateDirectories: true)
    try "TOP_SECRET_SHARED_NOTE".write(
      to: sharedNotes.appendingPathComponent("secret.md"), atomically: true, encoding: .utf8
    )

    // Shared MCP backend MUST NOT read/search private notes/ or tenant vault!
    let sharedMCP = LiveMCPBackend(
      config: cfg, tenant: .shared, executor: V044NoopExecutor(),
      scheduler: nil, catalogAlias: "lake", stateDir: root.path
    )
    await #expect(throws: ArisooError.self) {
      _ = try await sharedMCP.wikiRead(path: "notes/secret.md")
    }
    await #expect(throws: ArisooError.self) {
      _ = try await sharedMCP.wikiRead(path: "tenants/alice/concepts/\(sleepSlug).md")
    }
    let searchHits = try await sharedMCP.wikiSearch(query: "TOP_SECRET_SHARED_NOTE", limit: 10)
    #expect(searchHits.arrayValue?.isEmpty == true)
    let tenantSearchHits = try await sharedMCP.wikiSearch(query: "Sleep Score", limit: 10)
    #expect(tenantSearchHits.arrayValue?.isEmpty == true)

    // Corrupt semantic manifest -> compileVault MUST throw and leave existing vault untouched!
    let markerPath = sharedURL.appendingPathComponent("concepts/\(identitySlug).md").path
    let before = try String(contentsOfFile: markerPath, encoding: .utf8)
    try "{broken json".write(
      to: semanticDir.appendingPathComponent("broken.json"), atomically: true, encoding: .utf8
    )
    #expect(throws: Error.self) {
      _ = try WikiCommand.compileVault(config: cfg, tenant: "shared")
    }
    let after = try String(contentsOfFile: markerPath, encoding: .utf8)
    #expect(after == before)

    // LiveMCPBackend.ingestApprove fails closed when ARISOO_INGEST_APPROVAL_TOKEN or caller token is missing.
    let adminProfile = MCPAccessProfile(name: "admin_op", mode: .admin, tenant: "shared", allowedTools: ["full"])
    await #expect(throws: ArisooError.self) {
      _ = try await sharedMCP.ingestApprove(
        arguments: [
          "proposal_id": .string("11111111-1111-1111-1111-111111111111"),
          "digest": .string("deadbeef"),
          "domain": .string("docs"),
        ],
        authenticatedApprover: "mcp:admin_op",
        profile: adminProfile
      )
    }
    await #expect(throws: ArisooError.self) {
      _ = try await sharedMCP.ingestApprove(arguments: [:])
    }
  }

  @Test func ingestDomainAllowlistAndSelfApprovalAndDocumentDigestRoundTrip() async throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-ingest-sec-\(UUID().uuidString)")
    let docsRoot = root.appendingPathComponent("docs", isDirectory: true)
    let medDir = docsRoot.appendingPathComponent("10. Medcard", isDirectory: true)
    try FileManager.default.createDirectory(at: medDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let sampleDoc = medDir.appendingPathComponent("cbc.txt")
    try "Hemoglobin 14.2 g/dL".write(to: sampleDoc, atomically: true, encoding: .utf8)

    let approvalSecret = "test-approval-secret-\(UUID().uuidString)"
    let tfvars = root.appendingPathComponent("secrets.tfvars")
    try "ARISOO_INGEST_APPROVAL_TOKEN = \"\(approvalSecret)\"\n".write(
      to: tfvars, atomically: true, encoding: .utf8
    )

    let engine = try ArisooEngine(config: .init(attachStatements: [
      "ATTACH ':memory:' AS lake_alice",
    ]))
    defer { Task { await engine.close() } }

    let cfg = ArisooConfig(
      projectName: "ingest-sec-test",
      tenants: [
        "alice": TenantConfig(
          id: "alice",
          catalogDSN: ":memory:",
          dataPath: root.path,
          domains: ["med"]
        )
      ],
      keychainNamespaces: [
        SecretNamespaceSpec(
          id: "nonexistent-arisoo-test",
          account: "arisoo-test",
          servicePrefix: "nonexistent-\(UUID().uuidString)/"
        )
      ],
      tfvarsPath: tfvars.path,
      wiki: WikiConfig(
        enabled: true,
        vaultPath: root.appendingPathComponent("vault").path,
        icloudDocsRoot: docsRoot.path,
        allowedSubpaths: ["10. Medcard"]
      ),
      baseDirectory: root.path
    )

    let backend = LiveMCPBackend(
      config: cfg, tenant: .tenant("alice"), executor: engine,
      scheduler: nil, catalogAlias: "lake_alice", stateDir: root.path
    )

    // Missing or blank proposer MUST fail closed on ingestDocument, ingestEvent, and semantic(.ingest).
    for badProposer in [nil, "", "   "] as [String?] {
      await #expect(throws: ArisooError.self) {
        _ = try await backend.ingestDocument(
          arguments: [
            "path": .string("10. Medcard/cbc.txt"),
            "domain": .string("med"),
            "phase": .string("proposed"),
          ],
          proposer: badProposer
        )
      }
      await #expect(throws: ArisooError.self) {
        _ = try await backend.ingestEvent(
          arguments: [
            "event_type": .string("med.lab_result"),
            "domain": .string("med"),
            "phase": .string("proposed"),
            "payload": .object([
              "subject": .string("alice"),
              "biomarker_code": .string("HGB"),
              "value": .number(14.2),
              "unit": .string("g/dL"),
              "event_date": .string("2026-12-20"),
            ]),
          ],
          proposer: badProposer
        )
      }
      await #expect(throws: ArisooError.self) {
        _ = try await backend.semantic(
          .ingest,
          arguments: [
            "domain": .string("med"),
            "key": .string("pref:units"),
            "phase": .string("proposed"),
            "value": .object(["system": .string("metric")]),
          ],
          proposer: badProposer
        )
      }
    }

    // Disallowed domain MUST fail BEFORE duplicate lookup or any table creation/proposal insert.
    await #expect(throws: ArisooError.self) {
      _ = try await backend.ingestEvent(
        arguments: [
          "event_type": .string("pet.medication_administration"),
          "domain": .string("pet"),
          "phase": .string("proposed"),
          "payload": .object(["medication": .string("Bravecto"), "event_date": .string("2026-12-01")]),
        ],
        proposer: "mcp:admin_a"
      )
    }
    await #expect(throws: ArisooError.self) {
      _ = try await backend.ingestDocument(
        arguments: [
          "path": .string("10. Medcard/cbc.txt"),
          "domain": .string("pet"),
          "phase": .string("proposed"),
        ],
        proposer: "mcp:admin_a"
      )
    }
    let auditTables = try await engine.query(
      "SELECT table_name FROM information_schema.tables WHERE table_catalog = 'lake_alice' AND table_name = 'ingest__audit'",
      budget: .mcpDefault
    )
    #expect(auditTables.returnedRows == 0)

    // Document proposed -> returns proposal_digest alongside document_digest.
    let adminA = MCPAccessProfile(name: "admin_a", mode: .admin, tenant: "alice", allowedTools: ["full"])
    let adminB = MCPAccessProfile(name: "admin_b", mode: .admin, tenant: "alice", allowedTools: ["full"])

    let docProposed = try await backend.ingestDocument(
      arguments: [
        "path": .string("10. Medcard/cbc.txt"),
        "domain": .string("med"),
        "phase": .string("proposed"),
      ],
      proposer: "mcp:\(adminA.name)"
    )
    let proposalID = try #require(docProposed.objectValue?["proposal"]?.stringValue)
    let proposalDigest = try #require(docProposed.objectValue?["proposal_digest"]?.stringValue)
    let documentDigest = try #require(docProposed.objectValue?["document_digest"]?.stringValue)
    #expect(!proposalDigest.isEmpty)
    #expect(!documentDigest.isEmpty)
    #expect(proposalDigest != documentDigest)

    // Same admin profile (admin_a) proposing & approving MUST fail (approver != proposer).
    await #expect(throws: ArisooError.self) {
      _ = try await backend.ingestApprove(
        arguments: [
          "proposal_id": .string(proposalID),
          "digest": .string(proposalDigest),
          "domain": .string("med"),
          "approval_token": .string(approvalSecret),
        ],
        authenticatedApprover: "mcp:\(adminA.name)",
        profile: adminA
      )
    }

    // Distinct admin profile (admin_b) approves using returned proposal_digest -> SUCCEEDS.
    let approved = try await backend.ingestApprove(
      arguments: [
        "proposal_id": .string(proposalID),
        "digest": .string(proposalDigest),
        "domain": .string("med"),
        "approval_token": .string(approvalSecret),
      ],
      authenticatedApprover: "mcp:\(adminB.name)",
      profile: adminB
    )
    #expect(approved.objectValue?["phase"]?.stringValue == "verified")

    // Event self-approval MUST fail when proposer and approver are the same admin profile.
    let eventProposed = try await backend.ingestEvent(
      arguments: [
        "event_type": .string("med.lab_result"),
        "domain": .string("med"),
        "phase": .string("proposed"),
        "payload": .object([
          "subject": .string("alice"),
          "biomarker_code": .string("HGB"),
          "value": .number(14.2),
          "unit": .string("g/dL"),
          "event_date": .string("2026-12-20"),
        ]),
      ],
      proposer: "mcp:\(adminA.name)"
    )
    let eventProposalID = try #require(eventProposed.objectValue?["proposal"]?.stringValue)
    let eventDigest = try #require(eventProposed.objectValue?["digest"]?.stringValue)
    await #expect(throws: ArisooError.self) {
      _ = try await backend.ingestApprove(
        arguments: [
          "proposal_id": .string(eventProposalID),
          "digest": .string(eventDigest),
          "domain": .string("med"),
          "approval_token": .string(approvalSecret),
        ],
        authenticatedApprover: "mcp:\(adminA.name)",
        profile: adminA
      )
    }

    // Upsert self-approval MUST fail when proposer and approver are the same admin profile.
    let upsertProposed = try await backend.semantic(
      .ingest,
      arguments: [
        "domain": .string("med"),
        "key": .string("pref:units"),
        "phase": .string("proposed"),
        "value": .object(["system": .string("metric")]),
      ],
      proposer: "mcp:\(adminA.name)"
    )
    let upsertProposalID = try #require(upsertProposed.objectValue?["proposal"]?.stringValue)
    let upsertDigest = try #require(upsertProposed.objectValue?["digest"]?.stringValue)
    await #expect(throws: ArisooError.self) {
      _ = try await backend.ingestApprove(
        arguments: [
          "proposal_id": .string(upsertProposalID),
          "digest": .string(upsertDigest),
          "domain": .string("med"),
          "approval_token": .string(approvalSecret),
        ],
        authenticatedApprover: "mcp:\(adminA.name)",
        profile: adminA
      )
    }
  }

  @Test func lockedAuditsRunExcludesTenantFindingsAndSampleRows() async throws {
    struct AuditSplitBackend: ArisooWebBackend {
      let projectName = "Audit Split Test"
      let executor: any QueryExecutor = V044NoopExecutor()
      func health() async -> JSONValue { .object([:]) }
      func listJobs() async -> [JobSpec] { [] }
      func recentRuns(limit: Int) async throws -> [JobRunRecord] { [] }
      func triggerJob(id: String) async throws -> JobRunRecord { throw ArisooError.notFound(id) }
      func listModels() async -> [ModelSpec] { [] }
      func lineageGraph() async -> JSONValue { .object([:]) }
      func freshness() async throws -> [FreshnessStatus] { [] }
      func listTenants() async -> [String] { ["alice"] }
      func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
        QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
      }
      func runAudits(allowTenantCatalogs: Bool) async throws -> [AuditOutcome] {
        var rows = [
          AuditOutcome(audit: "shared_ok", passed: true, failingRowCount: 0, sampleRows: [], error: nil)
        ]
        if allowTenantCatalogs {
          rows.append(AuditOutcome(
            audit: "[alice] secret_leak",
            passed: false,
            failingRowCount: 1,
            sampleRows: [[.string("PRIVATE_TENANT_VALUE")]],
            error: nil
          ))
        }
        return rows
      }
    }

    struct DefaultFailClosedAuditBackend: ArisooWebBackend {
      let projectName = "Default Audit Test"
      let executor: any QueryExecutor = V044NoopExecutor()
      func health() async -> JSONValue { .object([:]) }
      func listJobs() async -> [JobSpec] { [] }
      func recentRuns(limit: Int) async throws -> [JobRunRecord] { [] }
      func triggerJob(id: String) async throws -> JobRunRecord { throw ArisooError.notFound(id) }
      func listModels() async -> [ModelSpec] { [] }
      func lineageGraph() async -> JSONValue { .object([:]) }
      func freshness() async throws -> [FreshnessStatus] { [] }
      func listTenants() async -> [String] { ["alice"] }
      func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
        QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
      }
      func runAudits() async throws -> [AuditOutcome] {
        [AuditOutcome(audit: "[alice] legacy_unscoped", passed: false, failingRowCount: 1, sampleRows: [[.string("LEAK")]], error: nil)]
      }
    }

    // Proxied/locked request sees ONLY shared audits (no tenant findings or sample rows).
    let locked = try webRoundTrip(
      "POST /api/audits/run HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 10.0.0.5\r\nContent-Length: 0\r\n\r\n",
      backend: AuditSplitBackend(),
      allowedHosts: ["arisoo.local.example"]
    )
    #expect(locked.status == 200)
    let lockedText = String(decoding: locked.body, as: UTF8.self)
    #expect(lockedText.contains("shared_ok"))
    #expect(!lockedText.contains("[alice]"))
    #expect(!lockedText.contains("PRIVATE_TENANT_VALUE"))

    // Trusted local loopback sees tenant audits too.
    let local = try webRoundTrip(
      "POST /api/audits/run HTTP/1.1\r\nHost: localhost\r\nContent-Length: 0\r\n\r\n",
      backend: AuditSplitBackend()
    )
    #expect(local.status == 200)
    #expect(String(decoding: local.body, as: UTF8.self).contains("PRIVATE_TENANT_VALUE"))

    // Default ArisooWebBackend.runAudits(allowTenantCatalogs: false) fails closed!
    let fallbackLocked = try webRoundTrip(
      "POST /api/audits/run HTTP/1.1\r\nHost: arisoo.local.example\r\nContent-Length: 0\r\n\r\n",
      backend: DefaultFailClosedAuditBackend(),
      allowedHosts: ["arisoo.local.example"]
    )
    #expect(fallbackLocked.status == 200)
    let fallbackText = String(decoding: fallbackLocked.body, as: UTF8.self)
    #expect(!fallbackText.contains("LEAK"))
    #expect(try fallbackLocked.json().arrayValue?.isEmpty == true)

    // Real LiveWebBackend with shared + tenant audits returns zero tenant findings when locked.
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-audit-live-\(UUID().uuidString)")
    let modelsDir = root.appendingPathComponent("models", isDirectory: true)
    let auditsDir = root.appendingPathComponent("audits", isDirectory: true)
    try FileManager.default.createDirectory(at: modelsDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: auditsDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    try """
      -- @model(name: "raw.shared_item", kind: "table", scope: "shared")
      SELECT 1 AS id
      """.write(to: modelsDir.appendingPathComponent("shared_item.sql"), atomically: true, encoding: .utf8)
    try """
      -- @audit(name: "shared_audit", model: "raw.shared_item")
      SELECT id FROM lake.raw.shared_item WHERE id < 0
      """.write(to: auditsDir.appendingPathComponent("shared_audit.sql"), atomically: true, encoding: .utf8)
    try """
      -- @model(name: "raw.tenant_secret", kind: "table", scope: "tenant", domain: "med")
      SELECT 1 AS id
      """.write(to: modelsDir.appendingPathComponent("tenant_secret.sql"), atomically: true, encoding: .utf8)
    try """
      -- @audit(name: "tenant_audit", model: "raw.tenant_secret")
      SELECT 'SECRET_SAMPLE_ROW' AS note FROM lake_alice.raw.tenant_secret
      """.write(to: auditsDir.appendingPathComponent("tenant_audit.sql"), atomically: true, encoding: .utf8)

    let engine = try ArisooEngine(config: .init(attachStatements: [
      "ATTACH ':memory:' AS lake",
    ]))
    defer { Task { await engine.close() } }
    try await engine.execute("CREATE SCHEMA lake.raw; CREATE TABLE lake.raw.shared_item (id INT); INSERT INTO lake.raw.shared_item VALUES (1)")

    let liveCfg = ArisooConfig(
      projectName: "audit-live-test",
      tenants: [
        "alice": TenantConfig(
          id: "alice",
          catalogDSN: ":memory:",
          dataPath: root.path,
          domains: ["med"]
        )
      ],
      baseDirectory: root.path
    )
    let liveWeb = LiveWebBackend(config: liveCfg, executor: engine, scheduler: nil)
    let liveLocked = try await liveWeb.runAudits(allowTenantCatalogs: false)
    #expect(liveLocked.count == 1)
    #expect(liveLocked[0].audit == "shared_audit")
    #expect(liveLocked[0].passed == true)
    #expect(liveLocked.allSatisfy { !$0.audit.contains("[alice]") })
  }

  @Test func pluginsEndpointsPersistPinnedIDsAndRejectInvalidPlugin() async throws {
    actor VarStore {
      var map: [String: VariableRecord] = [:]
      func list() -> [VariableRecord] { Array(map.values) }
      func set(key: String, value: String, description: String?) {
        map[key] = VariableRecord(key: key, value: value, description: description)
      }
      func delete(key: String) { map.removeValue(forKey: key) }
    }
    struct PluginMockBackend: ArisooWebBackend {
      let projectName = "Plugin Test"
      let executor: any QueryExecutor = V044NoopExecutor()
      let vars = VarStore()
      func health() async -> JSONValue { .object(["status": .string("ok")]) }
      func listJobs() async -> [JobSpec] { [] }
      func recentRuns(limit: Int) async throws -> [JobRunRecord] { [] }
      func triggerJob(id: String) async throws -> JobRunRecord { throw ArisooError.notFound(id) }
      func listModels() async -> [ModelSpec] { [] }
      func lineageGraph() async -> JSONValue { .object(["nodes": .array([]), "edges": .array([])]) }
      func freshness() async throws -> [FreshnessStatus] { [] }
      func listTenants() async -> [String] { [] }
      func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
        QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
      }
      func listVariables() async throws -> [VariableRecord] { await vars.list() }
      func setVariable(key: String, value: String, description: String?) async throws {
        await vars.set(key: key, value: value, description: description)
      }
      func deleteVariable(key: String) async throws { await vars.delete(key: key) }
      func listConnectors() async -> JSONValue {
        .object([
          "connectors": .array([
            .object([
              "id": .string("openbot"),
              "kind": .string("openbot"),
              "available": .bool(true),
              "readOnly": .bool(true),
              "mode": .string("sqlite_readonly"),
            ]),
            .object([
              "id": .string("openbot-happyfox"),
              "kind": .string("openbot"),
              "available": .bool(true),
              "readOnly": .bool(true),
              "mode": .string("sqlite_readonly"),
            ]),
          ]),
        ])
      }
      func graphifySummary() async throws -> JSONValue {
        .object(["available": .bool(true), "node_count": .integer(12), "edge_count": .integer(18)])
      }
    }

    let backend = PluginMockBackend()

    // Initial GET /api/plugins: returns array with openbot + host pinned by default, graphify unpinned
    let initial = try webRoundTrip("GET /api/plugins HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(initial.status == 200)
    let plugins = try #require(try initial.json().arrayValue)
    #expect(plugins.count == 3)
    #expect(plugins.contains { $0.objectValue?["id"]?.stringValue == "host" })
    let ob = try #require(plugins.first { $0.objectValue?["id"]?.stringValue == "openbot" }?.objectValue)
    #expect(ob["pinned"] == .bool(true))
    #expect(ob["defaultPinned"] == .bool(true))
    #expect(ob["available"] == .bool(true))
    #expect(ob["readOnly"] == .bool(true))
    #expect(ob["instanceCount"] == .integer(2))
    #expect(ob["mode"] == .string("sqlite_readonly"))
    let gf = try #require(plugins.first { $0.objectValue?["id"]?.stringValue == "graphify" }?.objectValue)
    #expect(gf["pinned"] == .bool(false))
    #expect(gf["badgeCount"] == .integer(12))

    // Locked GET redacts live connector details; locked POST is 403
    let lockedGet = try webRoundTrip(
      "GET /api/plugins HTTP/1.1\r\nHost: arisoo.local.example\r\n\r\n",
      backend: backend,
      allowedHosts: ["arisoo.local.example"]
    )
    #expect(lockedGet.status == 200)
    let lockedOB = try #require(try lockedGet.json().arrayValue?.first?.objectValue)
    #expect(lockedOB["mode"] == .string("locked"))
    #expect(lockedOB["available"] == .bool(false))
    #expect(lockedOB["instanceCount"] == .integer(0))

    let pinBodyLocked = #"{"id":"graphify","pinned":true}"#
    let lockedPin = try webRoundTrip(
      "POST /api/plugins/pin HTTP/1.1\r\nHost: arisoo.local.example\r\nContent-Type: application/json\r\nContent-Length: \(pinBodyLocked.utf8.count)\r\n\r\n\(pinBodyLocked)",
      backend: backend,
      allowedHosts: ["arisoo.local.example"]
    )
    #expect(lockedPin.status == 403)

    // Invalid plugin ID rejected with 400
    let badBody = #"{"id":"nonexistent-plugin","pinned":true}"#
    let badPin = try webRoundTrip(
      "POST /api/plugins/pin HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\nContent-Length: \(badBody.utf8.count)\r\n\r\n\(badBody)",
      backend: backend
    )
    #expect(badPin.status == 400)

    // Valid pin persists in SQLite variables table under __arisoo_pinned_plugins
    let pinRes = try webRoundTrip(
      "POST /api/plugins/pin HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\nContent-Length: \(pinBodyLocked.utf8.count)\r\n\r\n\(pinBodyLocked)",
      backend: backend
    )
    #expect(pinRes.status == 200)
    let storedVars = try await backend.listVariables()
    let pinnedVar = try #require(storedVars.first { $0.key == "__arisoo_pinned_plugins" })
    #expect(pinnedVar.value.contains("openbot"))
    #expect(pinnedVar.value.contains("graphify"))

    // Subsequent GET reflects persisted pin state
    let after = try webRoundTrip("GET /api/plugins HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    let afterGF = try #require(try after.json().arrayValue?.first { $0.objectValue?["id"]?.stringValue == "graphify" }?.objectValue)
    #expect(afterGF["pinned"] == .bool(true))

    // Unpin openbot persists too
    let unpinBody = #"{"id":"openbot","pinned":false}"#
    let unpinRes = try webRoundTrip(
      "POST /api/plugins/pin HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\nContent-Length: \(unpinBody.utf8.count)\r\n\r\n\(unpinBody)",
      backend: backend
    )
    #expect(unpinRes.status == 200)
    let afterUnpin = try webRoundTrip("GET /api/plugins HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    let afterOB = try #require(try afterUnpin.json().arrayValue?.first { $0.objectValue?["id"]?.stringValue == "openbot" }?.objectValue)
    #expect(afterOB["pinned"] == .bool(false))
  }

  @Test func openBotSQLiteConnectorGracefullyHandlesOlderSchemasAndEnrichesFields() async throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-openbot-schema-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let dbURL = dir.appendingPathComponent("openbot.db")
    var db: OpaquePointer?
    #expect(sqlite3_open(dbURL.path, &db) == SQLITE_OK)
    // Intentionally minimal schema missing sort_order, limit_policy, missed_policy, run_in, last_run_at
    let sql = """
      CREATE TABLE projection_agents (agent_id TEXT, model TEXT, agent_json TEXT);
      CREATE TABLE projection_agent_routines (routine_id TEXT, agent_id TEXT, name TEXT, instruction TEXT, active INTEGER, timezone TEXT);
      CREATE TABLE projection_routine_triggers (trigger_id TEXT, routine_id TEXT, schedule_json TEXT, next_run_at TEXT);
      INSERT INTO projection_agents VALUES ('ag1', 'gpt-5', '{"name":"Ops","provider":"openai","workspace":"/work/ops","mcpCount":4,"status":"active"}');
      INSERT INTO projection_agent_routines VALUES ('rt1', 'ag1', 'Daily Check', 'Summarize status', 1, 'America/New_York');
      INSERT INTO projection_routine_triggers VALUES ('t1', 'rt1', '{"cron":"0 8 * * *"}', '2026-12-26T08:00:00Z');
      """
    #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
    sqlite3_close(db)

    let connector = OpenBotConnector(config: ConnectorConfig(
      id: "openbot-legacy",
      kind: "openbot",
      automationDir: dir.appendingPathComponent("missing").path,
      mcpPort: 59998,
      dbPath: dbURL.path,
      allowSQLiteFallback: true
    ))
    let agents = try await connector.listAgents()
    #expect(agents.count == 1)
    #expect(agents[0].workspace == "/work/ops")
    #expect(agents[0].mcpCount == 4)
    #expect(agents[0].status == "active")

    let routines = try await connector.listRoutines(agentID: nil)
    #expect(routines.count == 1)
    #expect(routines[0].enabled == true)
    #expect(routines[0].triggerCount == 1)
    #expect(routines[0].schedule == #"{"cron":"0 8 * * *"}"#)
    #expect(routines[0].timezone == "America/New_York")
  }
}
