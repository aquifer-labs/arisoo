@testable import arisoo
import ArisooCore
import ArisooSQL
@testable import ArisooWeb
import Foundation
import os
import Testing

private final class W0ReadOnlyQdrantMock: MemoryStoreProvider, @unchecked Sendable {
  let configuredCollections: [String]
  let supportsLinkAndRetract = false
  private let lock = OSAllocatedUnfairLock(initialState: [MemoryEntry]())

  init(collections: [String]) {
    self.configuredCollections = collections
  }

  func search(namespace: String?, query: String, archived: Bool) async throws -> [MemoryEntry] { [] }
  func revise(id: UUID, revision: UUID, content: String?, archive: Bool) async throws -> MemoryEntry {
    throw ArisooError.securityViolation("Disabled in test")
  }
  func query(_ filter: MemoryQuery) async throws -> MemorySearchPage {
    MemorySearchPage(items: [], total: 0, hasMore: false, collections: filter.collections ?? [])
  }
  func facets(collections: [String]?) async throws -> MemoryFacets { MemoryFacets() }
  func getItem(id: UUID, collection: String?, allowedCollections: [String]?) async throws -> MemoryDetail {
    throw ArisooError.notFound("Not found")
  }
  func create(_ req: MemoryCreateRequest) async throws -> MemoryEntry {
    guard let col = req.collection, !col.isEmpty else {
      throw ArisooError.invalidConfig("Collection required")
    }
    let entry = MemoryEntry(namespace: req.namespace, title: req.title ?? "T", content: req.content, collection: col)
    lock.withLock { $0.append(entry) }
    return entry
  }
  func reviseExtended(_ req: MemoryReviseRequest, allowedCollections: [String]?) async throws -> MemoryEntry {
    throw ArisooError.securityViolation("Disabled")
  }
  func link(_ req: MemoryLinkRequest, allowedCollections: [String]?) async throws -> MemoryEntry {
    throw ArisooError.securityViolation("Disabled")
  }
  func graph(_ req: MemoryGraphRequest) async throws -> MemoryGraph {
    MemoryGraph(nodes: [], edges: [], totalMemories: 0)
  }
  func telemetry(collections: [String]?) async throws -> MemoryStoreTelemetry {
    MemoryStoreTelemetry()
  }
  func streamCollectionCounts(collections: [String]?) async throws -> [String: Int] { [:] }
}

private final class W0TestBackend: ArisooWebBackend, @unchecked Sendable {
  let projectName = "W0 Test"
  let executor: any QueryExecutor = EmptyExecutor()
  let memoryStore: (any MemoryStoreProvider)?
  let privateMemoryCollections: [String]
  let privateSessionDefaultOpen: Bool
  private let signingKey = Data("w0-signing-key-32-bytes-long-000".utf8)
  private let state = OSAllocatedUnfairLock(initialState: PrivateSessionSettings())

  init(
    collections: [String],
    privateCollections: [String],
    privateSessionDefaultOpen: Bool = false
  ) {
    self.memoryStore = W0ReadOnlyQdrantMock(collections: collections)
    self.privateMemoryCollections = privateCollections
    self.privateSessionDefaultOpen = privateSessionDefaultOpen
  }

  func verifyMemoryUnlockToken(_ token: String) async -> Bool {
    MacOSKeychainProvider.verifyUnlockToken(
      token,
      decoded: "decoded-token-value",
      raw: Data("decoded-token-value".utf8).base64EncodedString() + "\n",
      decodeBase64: true
    )
  }
  func memorySessionSigningKey() async -> Data? { signingKey }
  func privateSessionSettings() async -> PrivateSessionSettings {
    state.withLock { $0 }
  }
  func updatePrivateSessionSettings(_ settings: PrivateSessionSettings) async throws -> PrivateSessionSettings {
    let allowed = Set(privateMemoryCollections)
    let invalid = settings.keptOpenCollections.filter { !allowed.contains($0) }
    guard invalid.isEmpty else {
      throw ArisooError.invalidConfig("Unknown private collection")
    }
    state.withLock { $0 = settings }
    return settings
  }

  func health() async -> JSONValue { .object(["status": .string("ok")]) }
  func listJobs() async -> [JobSpec] { [] }
  func recentRuns(limit: Int) async throws -> [JobRunRecord] { [] }
  func triggerJob(id: String) async throws -> JobRunRecord { throw ArisooError.notFound(id) }
  func listModels() async -> [ModelSpec] { [] }
  func lineageGraph() async -> JSONValue { .object(["nodes": .array([]), "edges": .array([])]) }
  func freshness() async throws -> [FreshnessStatus] { [] }
  func listTenants() async -> [String] { ["shared"] }
  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0, estimatedBytes: 0)
  }
  func explainSQL(_ sql: String, analyze: Bool) async throws -> JSONValue { .object([:]) }

  private struct EmptyExecutor: QueryExecutor {
    func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
      QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0, estimatedBytes: 0)
    }
    func execute(_ sql: String, timeoutSeconds: Double) async throws {}
  }
}

@Suite
struct WaveW0UnlockAndPrivateSessionTests {
  @Test
  func verifyUnlockTokenAcceptsTrimmedDecodedAndRawBase64() {
    let decoded = "my-secret-43-byte-token-value-1234567890abc"
    let raw = Data(decoded.utf8).base64EncodedString() + "\n"

    #expect(MacOSKeychainProvider.verifyUnlockToken(decoded, decoded: decoded, raw: raw, decodeBase64: true))
    #expect(MacOSKeychainProvider.verifyUnlockToken("  \(decoded)\n", decoded: decoded, raw: raw, decodeBase64: true))
    #expect(MacOSKeychainProvider.verifyUnlockToken(raw, decoded: decoded, raw: raw, decodeBase64: true))
    #expect(MacOSKeychainProvider.verifyUnlockToken(raw.trimmingCharacters(in: .whitespacesAndNewlines), decoded: decoded, raw: raw, decodeBase64: true))

    // Wrong token rejected
    #expect(!MacOSKeychainProvider.verifyUnlockToken("wrong-token", decoded: decoded, raw: raw, decodeBase64: true))
    #expect(!MacOSKeychainProvider.verifyUnlockToken("   ", decoded: decoded, raw: raw, decodeBase64: true))

    // Raw base64 must NOT be accepted when decodeBase64 == false
    #expect(!MacOSKeychainProvider.verifyUnlockToken(raw, decoded: decoded, raw: raw, decodeBase64: false))
  }

  @Test
  func persistentUnlockCookiePrivateSessionSettingsAndFailClosedRoutes() async throws {
    let backend = W0TestBackend(
      collections: ["homelab", "personal", "bots"],
      privateCollections: ["personal", "bots"]
    )
    let server = ArisooWebServer(
      backend: backend,
      bindAddress: "127.0.0.1",
      port: 0,
      allowedHosts: ["arisoo.local.example"]
    )
    let port = try server.start()
    defer { server.stop() }

    func send(_ method: String, _ path: String, body: String = "", headers: [String: String] = [:]) throws -> (Int, [String: String], Data) {
      let url = URL(string: "http://127.0.0.1:\(port)\(path)")!
      var req = URLRequest(url: url)
      req.httpMethod = method
      req.setValue("arisoo.local.example", forHTTPHeaderField: "Host")
      for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
      if !body.isEmpty {
        req.httpBody = Data(body.utf8)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      }
      let box = OSAllocatedUnfairLock<(Int, [String: String], Data)>(initialState: (0, [:], Data()))
      let sem = DispatchSemaphore(value: 0)
      URLSession(configuration: .ephemeral).dataTask(with: req) { data, resp, _ in
        let http = resp as? HTTPURLResponse
        var hdrs: [String: String] = [:]
        http?.allHeaderFields.forEach { k, v in
          hdrs[String(describing: k).lowercased()] = String(describing: v)
        }
        let hdrsCopy = hdrs
        box.withLock { $0 = (http?.statusCode ?? 0, hdrsCopy, data ?? Data()) }
        sem.signal()
      }.resume()
      sem.wait()
      return box.withLock { $0 }
    }

    let proxied = ["X-Forwarded-For": "10.0.0.9"]

    // 1. PRE-02: missing collection on /api/memory/store -> 400; disallowed/locked -> 403
    let (stMissing, _, _) = try send(
      "POST", "/api/memory/store",
      body: #"{"namespace":"homelab/a","content":"hi"}"#,
      headers: proxied
    )
    #expect(stMissing == 400)
    let (stLockedStore, _, _) = try send(
      "POST", "/api/memory/store",
      body: #"{"collection":"personal","namespace":"p/a","content":"hi"}"#,
      headers: proxied
    )
    #expect(stLockedStore == 403)

    // 2. ARI-02: link and retract fail closed with 501 on read-only Qdrant
    let dummyID = UUID().uuidString
    let (stLink, _, _) = try send(
      "POST", "/api/memory/link",
      body: "{\"id\":\"\(dummyID)\",\"collection\":\"homelab\",\"predicate\":\"related_to\",\"object\":\"x\"}",
      headers: proxied
    )
    #expect(stLink == 501)
    let (stRetract, _, _) = try send(
      "POST", "/api/memory/retract",
      body: "{\"id\":\"\(dummyID)\",\"collection\":\"homelab\"}",
      headers: proxied
    )
    #expect(stRetract == 501)

    // 3. GET /api/settings/private-session requires auth when proxied
    let (stPSLocked, _, _) = try send("GET", "/api/settings/private-session", headers: proxied)
    #expect(stPSLocked == 403)

    // 4. POST /api/memory/unlock with remember:true sets Max-Age=31536000 (also accepts raw base64!)
    let rawB64 = Data("decoded-token-value".utf8).base64EncodedString() + "\\n"
    let (stRemember, hdrsRemember, _) = try send(
      "POST", "/api/memory/unlock",
      body: "{\"token\":\"\(rawB64)\",\"remember\":true}",
      headers: proxied
    )
    #expect(stRemember == 200)
    let cookieRemember = try #require(hdrsRemember["set-cookie"])
    #expect(cookieRemember.contains("Max-Age=31536000"))
    #expect(cookieRemember.contains("HttpOnly"))
    #expect(cookieRemember.contains("SameSite=Strict"))
    let authCookie = String(cookieRemember.split(separator: ";").first ?? "")

    // 5. remember:false omits Max-Age (session cookie)
    let (stSession, hdrsSession, _) = try send(
      "POST", "/api/memory/unlock",
      body: #"{"token":"decoded-token-value","remember":false}"#,
      headers: proxied
    )
    #expect(stSession == 200)
    let cookieSession = try #require(hdrsSession["set-cookie"])
    #expect(!cookieSession.contains("Max-Age="))

    // 6. POST /api/settings/private-session persists kept-open ["personal"] while keeping "bots" locked
    let (stPSSave, _, _) = try send(
      "POST", "/api/settings/private-session",
      body: #"{"keep_open_enabled":true,"kept_open_collections":["personal"]}"#,
      headers: ["X-Forwarded-For": "10.0.0.9", "Cookie": authCookie]
    )
    #expect(stPSSave == 200)

    // Now WITHOUT cookie: personal is accessible (200), bots stays locked (403)!
    let (stPersonal, _, _) = try send("GET", "/api/memory?collection=personal", headers: proxied)
    #expect(stPersonal == 200)
    let (stBots, _, _) = try send("GET", "/api/memory?collection=bots", headers: proxied)
    #expect(stBots == 403)

    // 7. POST /api/memory/lock clears persisted keep-open state
    let (stLock, _, _) = try send("POST", "/api/memory/lock", headers: proxied)
    #expect(stLock == 200)
    let (stPersonalAfterLock, _, _) = try send("GET", "/api/memory?collection=personal", headers: proxied)
    #expect(stPersonalAfterLock == 403)
  }

  @Test
  func privateSessionDefaultOpenUnlocksAllowedHostsAndRespectsManualLock() async throws {
    let backend = W0TestBackend(
      collections: ["homelab", "personal", "bots"],
      privateCollections: ["personal", "bots"],
      privateSessionDefaultOpen: true
    )
    let server = ArisooWebServer(
      backend: backend,
      bindAddress: "127.0.0.1",
      port: 0,
      allowedHosts: ["arisoo.local.example"]
    )
    let port = try server.start()
    defer { server.stop() }

    func send(_ method: String, _ path: String, body: String = "", headers: [String: String] = [:]) throws -> (Int, [String: String], Data) {
      let url = URL(string: "http://127.0.0.1:\(port)\(path)")!
      var req = URLRequest(url: url)
      req.httpMethod = method
      req.setValue("arisoo.local.example", forHTTPHeaderField: "Host")
      for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
      if !body.isEmpty {
        req.httpBody = Data(body.utf8)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      }
      let box = OSAllocatedUnfairLock<(Int, [String: String], Data)>(initialState: (0, [:], Data()))
      let sem = DispatchSemaphore(value: 0)
      URLSession(configuration: .ephemeral).dataTask(with: req) { data, resp, _ in
        let http = resp as? HTTPURLResponse
        var hdrs: [String: String] = [:]
        http?.allHeaderFields.forEach { k, v in
          hdrs[String(describing: k).lowercased()] = String(describing: v)
        }
        let hdrsCopy = hdrs
        box.withLock { $0 = (http?.statusCode ?? 0, hdrsCopy, data ?? Data()) }
        sem.signal()
      }.resume()
      sem.wait()
      return box.withLock { $0 }
    }

    let proxied = ["X-Forwarded-For": "10.0.0.9"]

    // Default open unlocks private collections for allowed hosts
    let (stOpen, _, _) = try send("GET", "/api/memory?collection=personal", headers: proxied)
    #expect(stOpen == 200)
    let (stPS, _, psData) = try send("GET", "/api/settings/private-session", headers: proxied)
    #expect(stPS == 200)
    #expect(String(data: psData, encoding: .utf8)?.contains("default_open") == true)
    let (stComm, _, _) = try send("GET", "/api/memory/communities", headers: proxied)
    #expect(stComm == 200)

    // Clicking Lock sets arisoo_mem_locked=1 cookie
    let (stLock, lockHdrs, _) = try send("POST", "/api/memory/lock", headers: proxied)
    #expect(stLock == 200)
    let lockSetCookie = try #require(lockHdrs["set-cookie"])
    #expect(lockSetCookie.contains("arisoo_mem_locked=1"))

    // Manual lock cookie overrides default_open -> 403!
    let (stLocked, _, _) = try send(
      "GET", "/api/memory?collection=personal",
      headers: ["X-Forwarded-For": "10.0.0.9", "Cookie": "arisoo_mem_locked=1"]
    )
    #expect(stLocked == 403)

    // Unlock clears arisoo_mem_locked and restores access
    let (stUnlock, unlockHdrs, _) = try send(
      "POST", "/api/memory/unlock",
      body: #"{"token":"decoded-token-value","remember":false}"#,
      headers: ["X-Forwarded-For": "10.0.0.9", "Cookie": "arisoo_mem_locked=1"]
    )
    #expect(stUnlock == 200)
    #expect(unlockHdrs["set-cookie"]?.contains("arisoo_mem_locked=;") == true)
  }

  @Test
  func uiContainsPersistentUnlockPrivateSessionAndSQLUnlock() {
    let html = EmbeddedUI.page(projectName: "W0 UI")
    #expect(html.contains("Keep unlocked in this browser (1 year)"))
    #expect(html.contains("data-sec=\"private-session\""))
    #expect(html.contains("Keep unlocked collections open until manually locked"))
    #expect(html.contains("Catalog locked"))
    #expect(html.contains("settings/private-session"))
    #expect(!html.contains("innerHTML"))
    #expect(!html.contains("<select"))
  }

  @Test
  func ari04WikiCommandBuildsRealInputsFromConfigAndTelemetry() throws {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-w0-wiki-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let telemetryDir = tmp.appendingPathComponent("telemetry")
    try FileManager.default.createDirectory(at: telemetryDir, withIntermediateDirectories: true)
    let savingsJSON = #"{"calls":4,"returned_total":100,"baseline_total":400,"saved_total":300,"by_op":{}}"#
    try Data(savingsJSON.utf8).write(to: telemetryDir.appendingPathComponent("token_savings.json"))

    let cfg = ArisooConfig(
      projectName: "test",
      sources: [FederationSource(name: "pg_main", kind: .postgres, uri: "postgres://localhost/db")],
      freshnessSources: [
        FreshnessSourceSpec(source: "raw.events", timestampExpr: "ts", maxAgeMinutes: 60),
      ],
      memory: MemoryConfig(
        qdrantURL: "http://127.0.0.1:6333",
        collections: ["homelab", "personal"],
        privateCollections: ["personal"]
      ),
      connectors: [
        "openbot": ConnectorConfig(id: "openbot", kind: "openbot", displayName: "OpenBot"),
      ],
      baseDirectory: tmp.path
    )
    let entities = WikiCommand.configuredEntitiesForVault(config: cfg, tenant: "shared", entries: [])
    #expect(entities.contains { $0.slug == "connector-openbot" })
    let sources = WikiCommand.configuredSourcesForVault(config: cfg, tenant: "shared")
    #expect(sources.contains { $0.title == "pg_main" })
    #expect(sources.contains { $0.title == "raw.events" })
    let summaries = WikiCommand.artesianSummariesForVault(
      config: cfg, tenant: "shared", telemetryDir: telemetryDir
    )
    #expect(summaries.contains { $0.slug == "artesian-token-savings" })
    #expect(summaries.contains { $0.slug == "artesian-collections" && $0.body.contains("homelab") && !$0.body.contains("personal") })
  }
}
