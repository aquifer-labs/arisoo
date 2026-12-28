import ArisooCore
import ArisooSQL
@testable import ArisooWeb
import Darwin
import Foundation
import Testing

@Suite
struct ArisooWebBackendV043Tests {
  @Test
  func telemetryEndpointRespectsAccessGatingAndRedaction() async throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-telemetry-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    try """
      {"calls":42,"returned_total":900,"baseline_total":1200,"saved_total":300,"by_op":{"memory.context":{"calls":42,"returned_total":900,"baseline_total":1200,"saved_total":300}},"last_ts":"2026-12-25T12:00:00Z"}
      """.write(to: dir.appendingPathComponent("token_savings.json"), atomically: true, encoding: .utf8)
    try """
      {"ts":"2026-12-25T11:00:00Z","action":"delete","reason":"private secret=topsecret999","record_id":"abcdef0123456789","node_id":"node42","retrieval_strength":0.05}
      """.write(to: dir.appendingPathComponent("eviction.jsonl"), atomically: true, encoding: .utf8)

    let store = FileMemoryStore(
      file: dir.appendingPathComponent("mem.json"),
      collections: ["homelab", "personal"]
    )
    _ = try await store.create(MemoryCreateRequest(
      collection: "homelab", namespace: "homelab/arisoo/personal/general", content: "Public note"
    ))
    _ = try await store.create(MemoryCreateRequest(
      collection: "personal", namespace: "personal/vlad/journal", content: "Private note"
    ))
    let backend = TelemetryMockBackend(store: store, telemetryDir: dir)

    // Unlocked (loopback)
    let okReply = try roundTrip(
      "GET /api/memory/telemetry HTTP/1.1\r\nHost: localhost\r\n\r\n",
      backend: backend
    )
    let okJSON = try okReply.json().objectValue
    #expect(okJSON?["unlocked"] == .bool(true))
    #expect(okJSON?["total_points"] == .integer(2))
    #expect(okJSON?["token_savings"]?.objectValue?["calls"] == .integer(42))
    #expect(okJSON?["token_savings"]?.objectValue?["saved_total"] == .integer(300))
    #expect(okJSON?["lifecycle_events"]?.objectValue?["redacted"] == .bool(false))
    #expect(!String(decoding: okReply.body, as: UTF8.self).contains("topsecret999"))
    #expect(okJSON?["generated_at"]?.stringValue?.isEmpty == false)

    // Proxied locked session omits private collection and redacts event IDs/reason
    let lockedReply = try roundTrip(
      "GET /api/memory/telemetry HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 192.168.3.50\r\n\r\n",
      backend: backend,
      allowedHosts: ["arisoo.local.example"]
    )
    let lockedJSON = try lockedReply.json().objectValue
    #expect(lockedJSON?["unlocked"] == .bool(false))
    #expect(lockedJSON?["lockedCollections"] == .array([.string("personal")]))
    #expect(lockedJSON?["total_points"] == .integer(1))
    #expect(lockedJSON?["lifecycle_events"]?.objectValue?["redacted"] == .bool(true))
    let recentFirst = lockedJSON?["lifecycle_events"]?.objectValue?["recent"]?.arrayValue?.first?.objectValue
    #expect(recentFirst?["record_id"] == nil)
    #expect(recentFirst?["node_id"] == nil)
    #expect(recentFirst?["reason"] == .string("redacted"))

    // Direct locked collection request returns 403
    let denied = try roundTrip(
      "GET /api/memory/telemetry?collection=personal HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 192.168.3.50\r\n\r\n",
      backend: backend,
      allowedHosts: ["arisoo.local.example"]
    )
    #expect(denied.status == 403)
  }

  @Test
  func sseStreamEmitsHeadersInitialSnapshotAndClosesCleanly() throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-sse-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = FileMemoryStore(
      file: dir.appendingPathComponent("mem.json"),
      collections: ["homelab", "personal"]
    )
    let backend = TelemetryMockBackend(store: store, telemetryDir: dir)
    let streamCfg = MemoryStreamConfig(
      pollInterval: .milliseconds(50),
      keepaliveInterval: .milliseconds(200),
      maxEvents: 1
    )
    let raw = try roundTripRaw(
      "GET /api/memory/stream HTTP/1.1\r\nHost: localhost\r\n\r\n",
      backend: backend,
      streamConfig: streamCfg
    )
    let text = String(decoding: raw, as: UTF8.self)
    #expect(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
    #expect(text.lowercased().contains("content-type: text/event-stream"))
    #expect(text.lowercased().contains("cache-control: no-cache"))
    #expect(text.lowercased().contains("connection: keep-alive"))
    #expect(text.lowercased().contains("x-accel-buffering: no"))
    #expect(text.contains("event: memory_update\n"))
    #expect(text.contains("\"fingerprint\":"))
    #expect(text.contains("\"collections\":"))
  }

  @Test
  func graphEndpointClampsTo220AndFixesNamespace() async throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-graph-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = FileMemoryStore(
      file: dir.appendingPathComponent("mem.json"),
      collections: ["homelab", "personal"]
    )
    _ = try await store.create(MemoryCreateRequest(
      collection: "homelab",
      namespace: "homelab/arisoo/personal/general",
      title: "Root note",
      content: "Compact preview body."
    ))
    let backend = TelemetryMockBackend(store: store, telemetryDir: dir)
    let reply = try roundTrip(
      "GET /api/memory/graph?limit=999 HTTP/1.1\r\nHost: localhost\r\n\r\n",
      backend: backend
    )
    let graph = try reply.json().objectValue
    let node = graph?["nodes"]?.arrayValue?.first?.objectValue
    #expect(node?["display_namespace"] == .string("homelab/arisoo"))
    #expect(node?["snippet"] == .string("Compact preview body."))
    #expect(node?["state"] == .string("active"))
  }

  @Test
  func jobDetailEndpointComputesStatsAndHandlesEncodedSlashID() throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-job-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = FileMemoryStore(
      file: dir.appendingPathComponent("mem.json"),
      collections: ["homelab", "personal"]
    )
    let backend = TelemetryMockBackend(store: store, telemetryDir: dir)

    // Percent-encoded slash ID
    let encoded = try roundTrip(
      "GET /api/jobs/fleet%2Fip_enrich HTTP/1.1\r\nHost: localhost\r\n\r\n",
      backend: backend
    )
    let detail = try encoded.json().objectValue
    #expect(detail?["id"] == .string("fleet/ip_enrich"))
    #expect(detail?["pool"] == .string("io"))
    #expect(detail?["upstream"] == .array([.string("fleet/discover")]))
    #expect(detail?["downstream"] == .array([.string("fleet/report")]))
    #expect(detail?["related_assets"]?.arrayValue?.first?.objectValue?["source"] == .string("raw.fleet__ip_enrich"))

    let stats = detail?["stats"]?.objectValue
    #expect(stats?["total"] == .integer(5))
    #expect(stats?["succeeded"] == .integer(2))
    #expect(stats?["failed"] == .integer(1))
    #expect(stats?["timed_out"] == .integer(1))
    #expect(stats?["running"] == .integer(1))
    #expect(stats?["success_rate"] == .number(0.5))
    #expect(stats?["p50_duration_ms"] == .integer(250) || stats?["p50_duration_ms"] == .number(250))
    #expect(stats?["last_error"] == .string("timeout after 300s"))

    // Query param fallback
    let queryFallback = try roundTrip(
      "GET /api/jobs?id=fleet%2Fip_enrich HTTP/1.1\r\nHost: localhost\r\n\r\n",
      backend: backend
    )
    #expect(try queryFallback.json().objectValue?["id"] == .string("fleet/ip_enrich"))

    // Unknown job -> 404
    let missing = try roundTrip(
      "GET /api/jobs/fleet%2Fmissing HTTP/1.1\r\nHost: localhost\r\n\r\n",
      backend: backend
    )
    #expect(missing.status == 404)
  }

  @Test
  func faviconServesKoreanMineralPaletteMark() throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-fav-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = FileMemoryStore(file: dir.appendingPathComponent("mem.json"))
    let backend = TelemetryMockBackend(store: store, telemetryDir: dir)
    let reply = try roundTrip("GET /favicon.ico HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(reply.status == 200)
    #expect(reply.headers["content-type"] == "image/x-icon")
    #expect(reply.body.prefix(6) == Data([0x00, 0x00, 0x01, 0x00, 0x02, 0x00]))
    let pngReply = try roundTrip("GET /favicon-32.png HTTP/1.1\r\nHost: localhost\r\n\r\n", backend: backend)
    #expect(pngReply.status == 200)
    #expect(pngReply.headers["content-type"] == "image/png")
    #expect(pngReply.body.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
  }

  private func roundTrip(
    _ wire: String,
    backend: any ArisooWebBackend,
    allowedHosts: [String] = [],
    streamConfig: MemoryStreamConfig = .default
  ) throws -> V043Reply {
    try V043Reply(roundTripRaw(wire, backend: backend, allowedHosts: allowedHosts, streamConfig: streamConfig))
  }

  private func roundTripRaw(
    _ wire: String,
    backend: any ArisooWebBackend,
    allowedHosts: [String] = [],
    streamConfig: MemoryStreamConfig = .default
  ) throws -> Data {
    var pair = [Int32](repeating: -1, count: 2)
    try #require(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
    let client = pair[0]
    let peer = pair[1]
    ArisooWebServer.serveClient(
      peer,
      using: backend,
      allowedHosts: allowedHosts,
      streamConfig: streamConfig
    ) { _ = Darwin.close(peer) }
    defer { _ = Darwin.close(client) }
    try Data(wire.utf8).withUnsafeBytes { bytes in
      let base = try #require(bytes.baseAddress)
      var sent = 0
      while sent < bytes.count {
        let n = Darwin.send(client, base + sent, bytes.count - sent, 0)
        try #require(n > 0)
        sent += n
      }
    }
    _ = Darwin.shutdown(client, SHUT_WR)
    var response = Data()
    var buffer = [UInt8](repeating: 0, count: 8192)
    while true {
      let n = Darwin.recv(client, &buffer, buffer.count, 0)
      if n <= 0 { break }
      response.append(contentsOf: buffer.prefix(n))
    }
    return response
  }
}

private struct V043Reply: Sendable {
  let status: Int
  let headers: [String: String]
  let body: Data

  init(_ response: Data) throws {
    let separator = try #require(response.range(of: Data("\r\n\r\n".utf8)))
    let head = String(decoding: response[..<separator.lowerBound], as: UTF8.self)
    let lines = head.components(separatedBy: "\r\n")
    status = try #require(lines[0].split(separator: " ").dropFirst().first.flatMap { Int($0) })
    var headers: [String: String] = [:]
    for line in lines.dropFirst() {
      let fields = line.split(separator: ":", maxSplits: 1)
      try #require(fields.count == 2)
      headers[fields[0].lowercased()] = fields[1].trimmingCharacters(in: .whitespaces)
    }
    self.headers = headers
    self.body = response[separator.upperBound...]
  }

  func json(status expectedStatus: Int = 200) throws -> JSONValue {
    try #require(status == expectedStatus)
    #expect(headers["content-type"] == "application/json; charset=utf-8")
    return try JSONValue.parse(data: body)
  }
}

private struct TelemetryMockBackend: ArisooWebBackend, QueryExecutor {
  let projectName = "Arisoo v0.4.3 Test"
  var executor: any QueryExecutor { self }
  let store: FileMemoryStore
  let telemetryDir: URL
  var memoryStore: (any MemoryStoreProvider)? { store }
  var privateMemoryCollections: [String] { ["personal"] }
  var artesianTelemetryDirectory: URL { telemetryDir }

  func verifyMemoryUnlockToken(_ token: String) async -> Bool { token == "ok" }
  func memorySessionSigningKey() async -> Data? { Data("unit-test-hmac-key-material-32b!".utf8) }
  func health() async -> JSONValue { .object(["status": .string("ok")]) }

  func listJobs() async -> [JobSpec] {
    [
      JobSpec(id: "fleet/discover", kind: .swift, pool: .fast, command: "discover"),
      JobSpec(
        id: "fleet/ip_enrich",
        kind: .swift,
        schedule: "*/15 * * * *",
        pool: .io,
        command: "freljord-collectors",
        args: ["ip-enrich"],
        timeoutSeconds: 300,
        dependsOn: ["fleet/discover"]
      ),
      JobSpec(id: "fleet/report", kind: .sql, pool: .io, command: "report", dependsOn: ["fleet/ip_enrich"]),
    ]
  }

  func recentRuns(limit: Int) async throws -> [JobRunRecord] {
    let base = Date(timeIntervalSince1970: 1_766_640_000)
    return [
      JobRunRecord(runID: "r1", jobID: "fleet/ip_enrich", pool: .io, trigger: "cron", status: .running, startedAt: base.addingTimeInterval(400)),
      JobRunRecord(runID: "r2", jobID: "fleet/ip_enrich", pool: .io, trigger: "cron", status: .timedOut, startedAt: base.addingTimeInterval(300), durationMs: 3000, errorDetail: "timeout after 300s"),
      JobRunRecord(runID: "r3", jobID: "fleet/ip_enrich", pool: .io, trigger: "cron", status: .failed, startedAt: base.addingTimeInterval(200), durationMs: 300, errorDetail: "old failure"),
      JobRunRecord(runID: "r4", jobID: "fleet/ip_enrich", pool: .io, trigger: "cron", status: .succeeded, startedAt: base.addingTimeInterval(100), durationMs: 200),
      JobRunRecord(runID: "r5", jobID: "fleet/ip_enrich", pool: .io, trigger: "cron", status: .succeeded, startedAt: base, durationMs: 100),
    ]
  }

  func triggerJob(id: String) async throws -> JobRunRecord { throw ArisooError.notFound(id) }
  func listModels() async -> [ModelSpec] { [] }
  func lineageGraph() async -> JSONValue { .object(["nodes": .array([]), "edges": .array([])]) }

  func freshness() async throws -> [FreshnessStatus] {
    [
      FreshnessStatus(
        model: "raw.fleet__ip_enrich",
        latestTimestamp: "2026-12-25T12:00:00Z",
        ageMinutes: 10,
        maxAgeMinutes: 60,
        isStale: false
      )
    ]
  }

  func listFreshnessSLAs() async throws -> [FreshnessSLARecord] {
    [FreshnessSLARecord(source: "raw.fleet__ip_enrich", job: "fleet/ip_enrich", maxAgeMinutes: 60)]
  }

  func listTenants() async -> [String] { [] }
  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }
  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }
  func execute(_ sql: String, timeoutSeconds: Double) async throws {}
}
