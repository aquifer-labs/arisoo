import ArisooCore
import ArisooSQL
@testable import ArisooWeb
import Darwin
import Foundation
import Testing

@Suite
struct EngineBackendWebTests {
  @Test
  func secretsRevealAndEditGatedWithSharedAPICookieAndUnlockHint() async throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-sec-web-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = FileMemoryStore(file: dir.appendingPathComponent("mem.json"))
    let backend = FullFeatureMockBackend(store: store)

    func roundTrip(_ wire: String) throws -> (Int, [String: String], Data) {
      var pair = [Int32](repeating: -1, count: 2)
      try #require(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
      let client = pair[0], peer = pair[1]
      ArisooWebServer.serveClient(peer, using: backend, allowedHosts: ["arisoo.local.example"]) {
        _ = Darwin.close(peer)
      }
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
      var data = Data()
      var buf = [UInt8](repeating: 0, count: 8192)
      while true {
        let n = Darwin.recv(client, &buf, buf.count, 0)
        if n <= 0 { break }
        data.append(contentsOf: buf.prefix(n))
      }
      let sep = try #require(data.range(of: Data("\r\n\r\n".utf8)))
      let head = String(decoding: data[..<sep.lowerBound], as: UTF8.self)
      let lines = head.components(separatedBy: "\r\n")
      let status = try #require(lines[0].split(separator: " ").dropFirst().first.flatMap { Int($0) })
      var headers: [String: String] = [:]
      for line in lines.dropFirst() {
        let parts = line.split(separator: ":", maxSplits: 1)
        if parts.count == 2 {
          let k = parts[0].lowercased()
          let v = parts[1].trimmingCharacters(in: .whitespaces)
          headers[k] = headers[k].map { $0 + "\n" + v } ?? v
        }
      }
      return (status, headers, data[sep.upperBound...])
    }

    // Unlock hint metadata on /api/memory/status and /api/secrets/namespaces (never returns token value)
    let (memSt, _, memBody) = try roundTrip(
      "GET /api/memory/status HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 10.0.0.2\r\n\r\n"
    )
    #expect(memSt == 200)
    let memJSON = try JSONValue.parse(data: memBody).objectValue
    #expect(memJSON?["unlocked"] == .bool(false))
    #expect(memJSON?["unlock_hint"]?.objectValue?["keychain_item"] == .string("homelab/arisoo/arisoo_web_memory_token"))
    #expect(!String(decoding: memBody, as: UTF8.self).contains("secret-token-value"))

    let (nsSt, _, nsBody) = try roundTrip(
      "GET /api/secrets/namespaces HTTP/1.1\r\nHost: arisoo.local.example\r\n\r\n"
    )
    #expect(nsSt == 200)
    let nsJSON = try JSONValue.parse(data: nsBody).objectValue
    #expect(nsJSON?["namespaces"] == .array([.string("homelab/arisoo")]))
    #expect(nsJSON?["unlock_hint"]?.objectValue?["cli_hint"] == .string("arisoo secrets get arisoo_web_memory_token"))

    // Direct loopback allows reveal
    let revBody = #"{"name":"api_key","namespace":"homelab/arisoo"}"#
    let (revLoopSt, revLoopHdrs, revLoopData) = try roundTrip(
      "POST /api/secrets/reveal HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(revBody.utf8.count)\r\n\r\n" + revBody
    )
    #expect(revLoopSt == 200)
    #expect(revLoopHdrs["cache-control"] == "no-store")
    #expect(try JSONValue.parse(data: revLoopData).objectValue?["value"] == .string("revealed-val"))

    // Proxied without cookie -> 403 on reveal, set, delete
    for (path, body) in [
      ("/api/secrets/reveal", revBody),
      ("/api/secrets", #"{"name":"api_key","value":"new"}"#),
      ("/api/secrets/delete", #"{"name":"api_key"}"#),
    ] {
      let (st, _, _) = try roundTrip(
        "POST \(path) HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 10.0.0.2\r\nContent-Length: \(body.utf8.count)\r\n\r\n" + body
      )
      #expect(st == 403)
    }

    // Unlock sets Path=/api cookie
    let unlockBody = #"{"token":"secret-token-value"}"#
    let (uSt, uHdrs, _) = try roundTrip(
      "POST /api/memory/unlock HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 10.0.0.2\r\nContent-Length: \(unlockBody.utf8.count)\r\n\r\n" + unlockBody
    )
    #expect(uSt == 200)
    let setCookie = try #require(uHdrs["set-cookie"])
    #expect(setCookie.contains("Path=/api;"))
    let pairCookie = String(setCookie.split(separator: ";").first ?? "")

    // Proxied WITH cookie -> 200 on reveal
    let (revAuthSt, _, _) = try roundTrip(
      "POST /api/secrets/reveal HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 10.0.0.2\r\nCookie: \(pairCookie)\r\nContent-Length: \(revBody.utf8.count)\r\n\r\n" + revBody
    )
    #expect(revAuthSt == 200)

    // Lock expires both /api and /api/memory
    let (lockSt, lockHdrs, _) = try roundTrip(
      "POST /api/memory/lock HTTP/1.1\r\nHost: arisoo.local.example\r\n\r\n"
    )
    #expect(lockSt == 200)
    let lockCookies = try #require(lockHdrs["set-cookie"])
    #expect(lockCookies.contains("Path=/api; Max-Age=0"))
    #expect(lockCookies.contains("Path=/api/memory; Max-Age=0"))

    // Freshness SLAs GET/POST
    let slaBody = #"{"source":"raw.budget__cells","disabled":true,"note":"manual sheet"}"#
    let (slaPostSt, _, slaPostData) = try roundTrip(
      "POST /api/freshness/slas HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(slaBody.utf8.count)\r\n\r\n" + slaBody
    )
    #expect(slaPostSt == 200)
    let slaJSON = try JSONValue.parse(data: slaPostData).objectValue
    #expect(slaJSON?["slaDisabled"] == .bool(true))
    #expect(slaJSON?["maxAgeMinutes"] == .integer(0))

    // /api/runs/:id/logs
    let (logSt, _, logData) = try roundTrip(
      "GET /api/runs/run-123/logs HTTP/1.1\r\nHost: localhost\r\n\r\n"
    )
    #expect(logSt == 200)
    let logJSON = try JSONValue.parse(data: logData).objectValue
    #expect(logJSON?["run_id"] == .string("run-123"))
    #expect(logJSON?["live"] == .bool(true))
    #expect(logJSON?["stdout"] == .string("chunk-1\n"))

    // /api/schemas and /api/sql/query catalog forwarding
    let (schSt, _, schData) = try roundTrip(
      "GET /api/schemas?catalog=lake_principalwater HTTP/1.1\r\nHost: localhost\r\n\r\n"
    )
    #expect(schSt == 200)
    let schJSON = try JSONValue.parse(data: schData).objectValue
    #expect(schJSON?["catalog"] == .string("lake_principalwater"))
    #expect(schJSON?["catalogs"]?.arrayValue?.count == 2)

    let qBody = #"{"sql":"SELECT 1","catalog":"lake_principalwater","max_rows":5}"#
    let (qSt, _, qData) = try roundTrip(
      "POST /api/sql/query HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(qBody.utf8.count)\r\n\r\n" + qBody
    )
    #expect(qSt == 200)
    #expect(try JSONValue.parse(data: qData).objectValue?["catalog"] == .string("lake_principalwater"))

    // /api/mcp/profiles
    let (mcpSt, _, mcpData) = try roundTrip(
      "GET /api/mcp/profiles HTTP/1.1\r\nHost: localhost\r\n\r\n"
    )
    #expect(mcpSt == 200)
    #expect(try JSONValue.parse(data: mcpData).arrayValue?.first?.objectValue?["name"] == .string("pw-ro"))

    // /api/jobs/:id/trigger returns running immediately with snake_case keys
    let (trgSt, _, trgData) = try roundTrip(
      "POST /api/jobs/ops%2Ffast/trigger HTTP/1.1\r\nHost: localhost\r\n\r\n"
    )
    #expect(trgSt == 200)
    let trgJSON = try JSONValue.parse(data: trgData).objectValue
    #expect(trgJSON?["run_id"] == .string("run-123"))
    #expect(trgJSON?["job_id"] == .string("ops/fast"))
    #expect(trgJSON?["status"] == .string("running"))
    #expect(trgJSON?["started_at"] != nil)
  }
}

private struct FullFeatureMockBackend: ArisooWebBackend, QueryExecutor {
  let projectName = "Full Feature Test"
  var executor: any QueryExecutor { self }
  let store: FileMemoryStore
  var memoryStore: (any MemoryStoreProvider)? { store }
  var privateMemoryCollections: [String] { ["personal"] }

  func verifyMemoryUnlockToken(_ token: String) async -> Bool { token == "secret-token-value" }
  func memorySessionSigningKey() async -> Data? { Data("0123456789abcdef0123456789abcdef".utf8) }
  func memoryUnlockHint() async -> JSONValue? {
    .object([
      "keychain_item": .string("homelab/arisoo/arisoo_web_memory_token"),
      "cli_hint": .string("arisoo secrets get arisoo_web_memory_token"),
    ])
  }
  func health() async -> JSONValue { .object(["status": .string("ok")]) }
  func listJobs() async -> [JobSpec] { [] }
  func recentRuns(limit: Int) async throws -> [JobRunRecord] { [] }
  func triggerJob(id: String) async throws -> JobRunRecord {
    JobRunRecord(runID: "run-123", jobID: id, pool: .fast, trigger: "web", status: .running, startedAt: .now)
  }
  func runLogs(runID: String) async throws -> RunLogSnapshot? {
    guard runID == "run-123" else { return nil }
    return RunLogSnapshot(
      runID: runID, jobID: "ops/fast", status: .running, startedAt: .now,
      elapsedMs: 250, stdout: "chunk-1\n", stderr: "", live: true
    )
  }
  func listModels() async -> [ModelSpec] { [] }
  func lineageGraph() async -> JSONValue { .object(["nodes": .array([]), "edges": .array([])]) }
  func freshness() async throws -> [FreshnessStatus] { [] }
  func upsertFreshnessSLA(_ record: FreshnessSLARecord) async throws -> FreshnessSLARecord { record }
  func listTenants() async -> [String] { ["shared", "principalwater"] }
  func listCatalogs() async -> [JSONValue] {
    [
      .object(["alias": .string("lake"), "tenant": .string("shared"), "default": .bool(true)]),
      .object(["alias": .string("lake_principalwater"), "tenant": .string("principalwater"), "default": .bool(false)]),
    ]
  }
  func catalogMetadata(
    catalog: String?, schema: String?, table: String?, search: String?, includeDetails: Bool?
  ) async throws -> JSONValue {
    .object(["catalog": .string(catalog ?? "lake"), "schemas": .array([])])
  }
  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    QueryTable(columns: [ColumnMeta(name: "ok", type: "INTEGER")], rows: [[.int64(1)]], truncated: false, elapsedMs: 1)
  }
  func secretNamespaces() async -> [String] { ["homelab/arisoo"] }
  func listSecrets() async -> [SecretDescriptor] { [] }
  func revealSecret(name: String, namespace: String) async throws -> String { "revealed-val" }
  func setSecret(name: String, value: String, namespace: String) async throws {}
  func deleteSecret(name: String, namespace: String) async throws {}
  func listMCPProfiles() async -> [JSONValue] { [.object(["name": .string("pw-ro")])] }
  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }
  func execute(_ sql: String, timeoutSeconds: Double) async throws {}
}
