import ArisooConnectors
import ArisooCore
import ArisooSQL
import ArisooWeb
import Darwin
import Foundation
import Testing

private actor MockSSEMemoryStore: MemoryStoreProvider {
  nonisolated var configuredCollections: [String] { ["personal"] }
  nonisolated var supportsLinkAndRetract: Bool { false }
  func search(namespace: String?, query: String, archived: Bool) async throws -> [MemoryEntry] { [] }
  func query(_ filter: MemoryQuery) async throws -> MemorySearchPage {
    MemorySearchPage(items: [], total: 0, hasMore: false, collections: [])
  }
  func facets(collections: [String]?) async throws -> MemoryFacets { MemoryFacets() }
  func create(_ req: MemoryCreateRequest) async throws -> MemoryEntry {
    throw ArisooError.executionFailed("stub")
  }
  func revise(id: UUID, revision: UUID, content: String?, archive: Bool) async throws -> MemoryEntry {
    throw ArisooError.executionFailed("stub")
  }
  func reviseExtended(_ req: MemoryReviseRequest, allowedCollections: [String]?) async throws -> MemoryEntry {
    throw ArisooError.executionFailed("stub")
  }
  func link(_ req: MemoryLinkRequest, allowedCollections: [String]?) async throws -> MemoryEntry {
    throw ArisooError.executionFailed("stub")
  }
  func retract(id: UUID, collection: String?, allowedCollections: [String]?) async throws -> MemoryEntry {
    throw ArisooError.executionFailed("stub")
  }
  func graph(_ req: MemoryGraphRequest) async throws -> MemoryGraph {
    MemoryGraph(nodes: [], edges: [], totalMemories: 0)
  }
  func streamCollectionCounts(collections: [String]?) async throws -> [String: Int] {
    try? await Task.sleep(for: .milliseconds(250))
    return ["personal": 3]
  }
}

private struct SSENoopExecutor: QueryExecutor {
  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }
  func execute(_ sql: String, timeoutSeconds: Double) async throws {}
}

private struct MockSSEBackend: ArisooWebBackend {
  let projectName = "sse-test"
  let executor: any QueryExecutor = SSENoopExecutor()
  let memoryStore: (any MemoryStoreProvider)? = MockSSEMemoryStore()
  let privateSessionDefaultOpen = true
  let artesianTelemetryDirectory = FileManager.default.temporaryDirectory
    .appendingPathComponent("missing-telemetry-\(UUID().uuidString)")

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
  func connectorOverview(id: String) async throws -> JSONValue {
    throw ConnectorConflictError(code: "local_scripts_unavailable", message: "Enable Local scripts")
  }
  func connectorThreads(id: String, agentID: String?, limit: Int) async throws -> JSONValue {
    .object(["connector_id": .string(id), "threads": .array([]), "limit": .integer(Int64(limit))])
  }
  func connectorThreadTranscript(id: String, threadID: String, limit: Int) async throws -> JSONValue {
    .object(["connector_id": .string(id), "threadID": .string(threadID), "limit": .integer(Int64(limit))])
  }
  func connectorRunDetail(id: String, runID: String) async throws -> JSONValue {
    .object(["connector_id": .string(id), "runID": .string(runID)])
  }
  func connectorWebhooks(id: String, limit: Int) async throws -> JSONValue {
    .object(["connector_id": .string(id), "receipts": .array([])])
  }
  func connectorTriggerRoutine(id: String, routineID: String, body: JSONValue) async throws -> JSONValue {
    .object(["connector_id": .string(id), "routineId": .string(routineID), "status": .string("queued")])
  }
  func connectorCreateAgent(id: String, parentAgentID: String, body: JSONValue) async throws -> JSONValue {
    .object(["connector_id": .string(id), "parentAgentID": .string(parentAgentID)])
  }
  func connectorCatalog(id: String) async throws -> JSONValue {
    .object(["connector_id": .string(id), "providers": .array([]), "efforts": .array([.string("low"), .string("medium"), .string("high")])])
  }
  func connectorUpdateMCPAccess(id: String, serverID: String, body: JSONValue) async throws -> JSONValue {
    .object(["connector_id": .string(id), "serverID": .string(serverID), "ok": .bool(true)])
  }
  func connectorTestMCPServer(id: String, serverID: String, body: JSONValue) async throws -> JSONValue {
    .object(["connector_id": .string(id), "serverID": .string(serverID), "ok": .bool(true), "latencyMs": .integer(12)])
  }
  func triggerJobAsync(id: String, params: [String: String]) async throws -> JobRunRecord {
    JobRunRecord(runID: "run-async-1", jobID: id, pool: .fast, trigger: "web", status: .running, startedAt: Date(timeIntervalSince1970: 1_700_000_000))
  }
  func jobDetail(id: String) async throws -> JSONValue {
    .object(["job": .object(["id": .string(id)]), "runs": .array([])])
  }
}

@Suite("Arisoo Web Server SSE & Connector Conflicts v0.5.3")
struct ArisooWebServerTests {
  @Test func memoryStreamFlushesConnectedCommentImmediatelyAndConflictReturns409() async throws {
    let backend = MockSSEBackend()
    let server = ArisooWebServer(backend: backend, bindAddress: "127.0.0.1", port: 0)
    let port = try server.start()
    defer { server.stop() }

    // 1. Verify SSE flushes `retry: 4000\n: connected\n\n` before snapshot resolves (~250ms).
    let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
    #expect(fd >= 0)
    defer { Darwin.close(fd) }
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
    let rc = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    #expect(rc == 0)
    let req = "GET /api/memory/stream HTTP/1.1\r\nHost: 127.0.0.1:\(port)\r\nConnection: close\r\n\r\n"
    _ = req.withCString { Darwin.send(fd, $0, strlen($0), 0) }
    let start = ContinuousClock.now
    var collected = Data()
    var buf = [UInt8](repeating: 0, count: 2048)
    while collected.count < 4096 {
      let n = Darwin.recv(fd, &buf, buf.count, 0)
      if n <= 0 { break }
      collected.append(contentsOf: buf.prefix(n))
      let s = String(decoding: collected, as: UTF8.self)
      if s.contains(": connected\n\n") { break }
    }
    let elapsed = ContinuousClock.now - start
    let chunk = String(decoding: collected, as: UTF8.self)
    #expect(chunk.contains("200 OK"))
    #expect(chunk.contains("retry: 4000\n: connected\n\n"))
    #expect(elapsed < .milliseconds(200))

    // 2. Verify ConnectorConflictError maps to HTTP 409 with `code`.
    let conflictURL = URL(string: "http://127.0.0.1:\(port)/api/connectors/openbot/overview")!
    let (data, resp) = try await URLSession.shared.data(from: conflictURL)
    let http = try #require(resp as? HTTPURLResponse)
    #expect(http.statusCode == 409)
    let obj = try JSONValue.parse(data: data).objectValue
    #expect(obj?["code"]?.stringValue == "local_scripts_unavailable")

    // 3. Verify deep OpenBot v0.5.4 routes dispatch cleanly.
    for path in [
      "/api/connectors/openbot/threads?limit=25",
      "/api/connectors/openbot/threads/thr-1?limit=40",
      "/api/connectors/openbot/runs/run-2",
      "/api/connectors/openbot/webhooks?limit=15",
    ] {
      let (d, r) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)\(path)")!)
      #expect((r as? HTTPURLResponse)?.statusCode == 200)
      #expect((try JSONValue.parse(data: d).objectValue)?["connector_id"]?.stringValue == "openbot")
    }
    var trigReq = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/connectors/openbot/routines/rt-1/trigger")!)
    trigReq.httpMethod = "POST"
    trigReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let (td, tr) = try await URLSession.shared.data(for: trigReq)
    #expect((tr as? HTTPURLResponse)?.statusCode == 200)
    #expect((try JSONValue.parse(data: td).objectValue)?["routineId"]?.stringValue == "rt-1")

    var createReq = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/connectors/openbot/agents/agent-1/agents")!)
    createReq.httpMethod = "POST"
    createReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
    createReq.httpBody = Data(#"{"name":"Helper","description":"Ops","initialMessage":"hi"}"#.utf8)
    let (cd, cr) = try await URLSession.shared.data(for: createReq)
    #expect((cr as? HTTPURLResponse)?.statusCode == 200)
    #expect((try JSONValue.parse(data: cd).objectValue)?["parentAgentID"]?.stringValue == "agent-1")

    // 4. Verify v0.5.5 binary favicons (ICO header 00 00 01 00 02 00 + PNG magic).
    let (icoData, icoResp) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/favicon.ico")!)
    let icoHTTP = try #require(icoResp as? HTTPURLResponse)
    #expect(icoHTTP.statusCode == 200)
    #expect(icoHTTP.value(forHTTPHeaderField: "Content-Type") == "image/x-icon")
    #expect(icoData.prefix(6) == Data([0x00, 0x00, 0x01, 0x00, 0x02, 0x00]))

    let (pngData, pngResp) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/favicon-32.png")!)
    let pngHTTP = try #require(pngResp as? HTTPURLResponse)
    #expect(pngHTTP.statusCode == 200)
    #expect(pngHTTP.value(forHTTPHeaderField: "Content-Type") == "image/png")
    #expect(pngData.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))

    // 5. Verify v0.5.5 path traversal rejection on /api/docs/open & /api/docs/resolve.
    let (_, travResp) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/api/docs/open?ref=../../etc/passwd")!)
    let travStatus = (travResp as? HTTPURLResponse)?.statusCode ?? 0
    #expect(travStatus == 400 || travStatus == 403)

    // 6. Verify v0.5.5 /api/memory/translate offline fallback.
    var trReq = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/memory/translate")!)
    trReq.httpMethod = "POST"
    trReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
    trReq.httpBody = Data(#"{"nodeId":"n1","lang":"ru","title":"Hi","content":"Body"}"#.utf8)
    let (trd, trr) = try await URLSession.shared.data(for: trReq)
    #expect((trr as? HTTPURLResponse)?.statusCode == 200)
    let trObj = try JSONValue.parse(data: trd).objectValue
    #expect(trObj?["available"]?.boolValue == false)
    #expect(trObj?["reason"]?.stringValue == "translator_unavailable")
    #expect(trObj?["detectedLang"]?.stringValue == "en")

    // 7. Verify v0.5.5 OpenBot catalog & MCP ACL/test routes.
    let (catD, catR) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/api/connectors/openbot/catalog")!)
    #expect((catR as? HTTPURLResponse)?.statusCode == 200)
    #expect((try JSONValue.parse(data: catD).objectValue)?["connector_id"]?.stringValue == "openbot")

    var aclReq = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/connectors/openbot/mcp-servers/srv-1/access")!)
    aclReq.httpMethod = "POST"
    aclReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
    aclReq.httpBody = Data(#"{"everyone":"use","agents":["a1"]}"#.utf8)
    let (aclD, aclR) = try await URLSession.shared.data(for: aclReq)
    #expect((aclR as? HTTPURLResponse)?.statusCode == 200)
    #expect((try JSONValue.parse(data: aclD).objectValue)?["serverID"]?.stringValue == "srv-1")

    var mcpTestReq = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/connectors/openbot/mcp-servers/srv-1/test")!)
    mcpTestReq.httpMethod = "POST"
    mcpTestReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let (mtD, mtR) = try await URLSession.shared.data(for: mcpTestReq)
    #expect((mtR as? HTTPURLResponse)?.statusCode == 200)
    #expect((try JSONValue.parse(data: mtD).objectValue)?["ok"]?.boolValue == true)

    // 8. Verify unescaped /api/jobs/riot/sync/trigger works and returns running status + nested run.
    var jobReq = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/api/jobs/riot/sync/trigger")!)
    jobReq.httpMethod = "POST"
    jobReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let (jd, jr) = try await URLSession.shared.data(for: jobReq)
    #expect((jr as? HTTPURLResponse)?.statusCode == 200)
    let jObj = try JSONValue.parse(data: jd).objectValue
    #expect(jObj?["jobID"]?.stringValue == "riot/sync")
    #expect(jObj?["status"]?.stringValue == "running")
    #expect(jObj?["run"]?.objectValue?["status"]?.stringValue == "running")

    // 9. Verify GET /api/jobs/:id/detail works for BOTH %2F-encoded and unescaped slash job IDs.
    for path in ["/api/jobs/riot%2Fsync/detail", "/api/jobs/riot/sync/detail", "/api/jobs/riot%2Fsync"] {
      let (dd, dr) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)\(path)")!)
      #expect((dr as? HTTPURLResponse)?.statusCode == 200)
      #expect((try JSONValue.parse(data: dd).objectValue)?["job"]?.objectValue?["id"]?.stringValue == "riot/sync")
    }
  }
}
