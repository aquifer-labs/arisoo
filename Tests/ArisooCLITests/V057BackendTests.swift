import ArisooCore
@testable import ArisooSQL
@testable import ArisooWeb
@testable import arisoo
import Foundation
import Testing

private final class V057MockURLProtocol: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, Data))?
  private static let lock = NSLock()

  static func setHandler(_ fn: @escaping (URLRequest) throws -> (Int, Data)) {
    lock.lock()
    defer { lock.unlock() }
    handler = fn
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    Self.lock.lock()
    let fn = Self.handler
    Self.lock.unlock()
    do {
      guard let fn else { throw URLError(.cannotConnectToHost) }
      let (status, data) = try fn(request)
      let resp = HTTPURLResponse(
        url: request.url!,
        statusCode: status,
        httpVersion: nil,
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

private func makeV057MockSession() -> URLSession {
  let cfg = URLSessionConfiguration.ephemeral
  cfg.protocolClasses = [V057MockURLProtocol.self]
  return URLSession(configuration: cfg)
}

private struct V057TestBackend: ArisooWebBackend {
  let projectName = "v057-test"
  let executor: any QueryExecutor = V057StubExecutor()
  let memoryStore: (any MemoryStoreProvider)?
  let memoryProviderRegistry: MemoryProviderRegistry?

  func health() async -> JSONValue { .object(["ok": .bool(true)]) }
  func listJobs() async -> [JobSpec] { [] }
  func triggerJob(id: String) async throws -> JobRunRecord { throw ArisooError.notFound("no job") }
  func recentRuns(limit: Int) async throws -> [JobRunRecord] { [] }
  func listModels() async -> [ModelSpec] { [] }
  func lineageGraph() async -> JSONValue { .object(["nodes": .array([]), "edges": .array([])]) }
  func freshness() async throws -> [FreshnessStatus] { [] }
  func listTenants() async -> [String] { [] }
  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }
}

private struct V057StubExecutor: QueryExecutor {
  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }
  func execute(_ sql: String, timeoutSeconds: Double) async throws {}
}

private func httpGet(_ url: URL) async throws -> (Int, JSONValue) {
  let (data, resp) = try await URLSession.shared.data(from: url)
  let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
  return (code, try JSONValue.parse(data: data))
}

private func httpPost(_ url: URL, body: Data) async throws -> (Int, Data) {
  var req = URLRequest(url: url)
  req.httpMethod = "POST"
  req.setValue("application/json", forHTTPHeaderField: "Content-Type")
  req.setValue("http://127.0.0.1:\(url.port ?? 80)", forHTTPHeaderField: "Origin")
  req.httpBody = body
  let (data, resp) = try await URLSession.shared.data(for: req)
  return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
}

@Suite("Arisoo v0.5.7 Pluggable Memory & MLX Tests", .serialized)
struct V057BackendTests {
  @Test("Version is 0.5.10, PWA cache is v14, and arisoo-mlx :8080 leads translation chain")
  func versionAndTranslationPriority() {
    #expect(ArisooVersion.current == "0.5.10")
    #expect(PWAAssets.serviceWorkerJS.contains("arisoo-shell-v14"))
    #expect(MemoryTranslationCache.defaultEndpoints.first?.name == "mlx")
    #expect(MemoryTranslationCache.defaultEndpoints.first?.baseURL.port == 8080)
    #expect(MemoryTranslationConfig.defaultEndpoints.first == "http://127.0.0.1:8080")
    #expect(MemoryTranslationCache.localRequestTimeoutSeconds >= 45)
  }

  @Test("okf_tier <-> tier filter matches T3_canonical in both matcher and Qdrant filter builder")
  func okfTierFilterMatching() {
    #expect(FileMemoryStore.matchesTier("t3", tier: nil, trustTier: nil, okfTier: "T3_canonical"))
    #expect(FileMemoryStore.matchesTier("T3", tier: "long_term", trustTier: "verified", okfTier: "T3_canonical"))
    #expect(FileMemoryStore.matchesTier("t3", tier: "T3_canonical", trustTier: nil, okfTier: nil))
    #expect(FileMemoryStore.matchesTier("t2", tier: nil, trustTier: nil, okfTier: "T3_canonical") == false)
    #expect(FileMemoryStore.matchesTier("t0", tier: nil, trustTier: nil, okfTier: "T0_raw"))
    #expect(FileMemoryStore.matchesTier("t4", tier: nil, trustTier: nil, okfTier: "T4_cold"))

    let t3Vals = QdrantMemoryStore.tierMatchValues(for: "t3") ?? []
    #expect(t3Vals.contains("T3_canonical"))
    #expect(t3Vals.contains("t3_canonical"))

    let filter = QdrantMemoryStore.buildQdrantFilter(
      namespace: nil, tag: nil, recordKind: nil, state: "active", textQuery: nil, tierValues: t3Vals
    )
    let encoded = (try? JSONEncoder().encode(filter)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    #expect(encoded.contains("\"okf_tier\""))
    #expect(encoded.contains("\"tier\""))
    #expect(encoded.contains("\"trust_tier\""))
    #expect(encoded.contains("T3_canonical"))
  }

  @Test("MemoryProviderRegistry parses [[memory.providers]] and preserves legacy backward compat")
  func providerRegistryConfigAndBackwardCompat() async throws {
    let legacyTOML = """
      project_name = "legacy"
      [memory]
      qdrant_url = "http://127.0.0.1:6333"
      collections = ["homelab"]
      """
    let legacyCfg = try ArisooConfig.parse(toml: legacyTOML)
    let legacyReg = MemoryProviderRegistry.fromConfig(legacyCfg)
    let legacyList = await legacyReg.listDescriptors()
    #expect(legacyList.count == 1)
    #expect(legacyList[0].kind == "artesian-qdrant")
    #expect(legacyList[0].recommended == true)
    #expect(legacyList[0].isDefault == true)

    let multiTOML = """
      project_name = "multi"
      [mlx]
      base_url = "http://127.0.0.1:8080"
      model = "gemma-4-e4b"

      [[memory.providers]]
      id = "primary"
      kind = "artesian-qdrant"
      default = true
      base_url = "http://127.0.0.1:6333"
      collections = ["homelab"]

      [[memory.providers]]
      id = "claw"
      kind = "openclaw-markdown"
      root_path = "/tmp/openclaw-missing"

      [[memory.providers]]
      id = "mem0"
      kind = "mem0-rest"
      base_url = "http://127.0.0.1:9001"
      """
    let multiCfg = try ArisooConfig.parse(toml: multiTOML)
    #expect(multiCfg.mlx.model == "gemma-4-e4b")
    let multiReg = MemoryProviderRegistry.fromConfig(multiCfg)
    let multiList = await multiReg.listDescriptors()
    #expect(multiList.count == 3)
    #expect(multiReg.defaultProviderID == "primary")
    #expect(multiReg.resolve(id: "claw")?.kind == "openclaw-markdown")
    #expect(multiReg.resolve(id: "mem0")?.kind == "mem0-rest")
    #expect(multiReg.resolve(id: "nonexistent") == nil)
  }

  @Test("OpenClawMarkdownProvider parses MEMORY.md, daily logs, and DREAMS.md")
  func openClawMarkdownParsing() async throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("v057-claw-\(UUID().uuidString)", isDirectory: true)
    let memSub = dir.appendingPathComponent("memory", isDirectory: true)
    try FileManager.default.createDirectory(at: memSub, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: dir.path) }

    try Data("""
      # Workspace Memory
      ## DuckLake Policy
      Keep lakehouse snapshots local. #storage #lakehouse
      """.utf8).write(to: dir.appendingPathComponent("MEMORY.md"))
    try Data("""
      ## Daily Note
      Verified Swift 6.4.4 build. #swift
      """.utf8).write(to: memSub.appendingPathComponent("2026-12-28.md"))
    try Data("""
      ## Promote DuckLake Note
      Candidate dream consolidation summary.
      """.utf8).write(to: dir.appendingPathComponent("DREAMS.md"))

    let store = OpenClawMarkdownStore(rootURL: dir)
    let page = try await store.query(MemoryQuery(limit: 50))
    #expect(page.total == 3)
    #expect(page.items.contains { $0.title == "DuckLake Policy" && $0.tags.contains("storage") })
    #expect(page.items.contains { $0.recordKind == "daily" && $0.createdAt == "2026-12-28T00:00:00Z" })
    #expect(page.items.contains { $0.isDream && $0.recordKind == "dream" })
  }

  @Test("Server exposes /api/memory/providers and gates unsupported capabilities cleanly")
  func capabilityGatedRoutes() async throws {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("v057-srv-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: tmp.path) }

    let fileStore = FileMemoryStore(file: tmp.appendingPathComponent("mem.json"), collections: ["local"])
    let extStore = ExternalMemoryStore(
      kind: .mem0REST,
      baseURL: URL(string: "http://127.0.0.1:49998")!,
      session: makeV057MockSession()
    )
    let readOnlyClaw = OpenClawMarkdownProvider(
      id: "claw",
      store: OpenClawMarkdownStore(rootURL: tmp)
    )
    let registry = MemoryProviderRegistry(providers: [
      StoreMemoryProviderAdapter(id: "local", displayName: "Local", recommended: true, store: fileStore),
      readOnlyClaw,
      ExternalMemoryProvider(id: "mem0", kind: "mem0-rest", displayName: "Mem0", store: extStore),
    ], defaultProviderID: "local")

    let backend = V057TestBackend(memoryStore: fileStore, memoryProviderRegistry: registry)
    let server = ArisooWebServer(backend: backend, bindAddress: "127.0.0.1", port: 0)
    let port = try server.start()
    defer { server.stop() }
    let base = "http://127.0.0.1:\(port)"

    let (pCode, pJSON) = try await httpGet(URL(string: "\(base)/api/memory/providers")!)
    #expect(pCode == 200)
    #expect(pJSON.objectValue?["active"]?.stringValue == "local")
    #expect(pJSON.objectValue?["providers"]?.arrayValue?.count == 3)

    // Unknown provider returns 404.
    let (uCode, _) = try await httpGet(URL(string: "\(base)/api/memory?provider=nope")!)
    #expect(uCode == 404)

    // Capability-gated routes return clean empty responses instead of errors.
    let (gCode, gJSON) = try await httpGet(URL(string: "\(base)/api/memory/graph?provider=mem0")!)
    #expect(gCode == 200)
    #expect(gJSON.objectValue?["nodes"]?.arrayValue?.isEmpty == true)

    let (wiCode, wiJSON) = try await httpGet(URL(string: "\(base)/api/memory/work-items?provider=claw")!)
    #expect(wiCode == 200)
    #expect(wiJSON.objectValue?["items"]?.arrayValue?.isEmpty == true)

    let (okfCode, okfJSON) = try await httpGet(URL(string: "\(base)/api/memory/nodes?provider=claw&okf_tier=t3")!)
    #expect(okfCode == 200)
    #expect(okfJSON.objectValue?["items"]?.arrayValue?.isEmpty == true)

    // Write on read-only OpenClaw provider returns 403.
    let storeBody = Data(#"{"collection":"openclaw","namespace":"openclaw","content":"nope"}"#.utf8)
    let (wCode, _) = try await httpPost(URL(string: "\(base)/api/memory/store?provider=claw")!, body: storeBody)
    #expect(wCode == 403)
  }

  @Test("MLXClient serializes bench payload and parses health/status/unload/bench")
  func mlxClientSerialization() async throws {
    let reqBody = MLXClient.buildBenchRequestBody(model: "gemma-4-e4b", prompt: "ping", maxTokens: 32)
    #expect(reqBody.objectValue?["model"]?.stringValue == "gemma-4-e4b")
    #expect(reqBody.objectValue?["max_tokens"]?.intValue == 32)
    #expect(reqBody.objectValue?["messages"]?.arrayValue?.count == 1)

    V057MockURLProtocol.setHandler { req in
      switch req.url?.path {
      case "/health":
        return (200, Data(#"{"ok":true,"backend":"mlx","model":"gemma-4-e4b"}"#.utf8))
      case "/v1/models":
        return (200, Data(#"{"data":[{"id":"gemma-4-e4b","owned_by":"local"}]}"#.utf8))
      case "/v1/status":
        return (200, Data(#"{"active_model":"gemma-4-e4b","memory_mb":4200.5}"#.utf8))
      case "/v1/models/unload":
        return (200, Data(#"{"ok":true,"message":"unloaded"}"#.utf8))
      case "/v1/chat/completions":
        return (200, Data(#"{"model":"gemma-4-e4b","usage":{"prompt_tokens":8,"completion_tokens":12},"choices":[{"message":{"content":"Локальное озеро готово."}}]}"#.utf8))
      default:
        return (404, Data(#"{"error":"not found"}"#.utf8))
      }
    }

    let client = MLXClient(
      baseURL: URL(string: "http://127.0.0.1:8080")!,
      session: makeV057MockSession()
    )
    let st = await client.status()
    #expect(st.reachable == true)
    #expect(st.activeModel == "gemma-4-e4b")
    #expect(st.memoryMB == 4200.5)

    let ul = await client.unload(model: "gemma-4-e4b")
    #expect(ul.ok == true)
    #expect(ul.message == "unloaded")

    let bench = try await client.bench(prompt: "Translate", maxTokens: 32, model: "gemma-4-e4b")
    #expect(bench.ok == true)
    #expect(bench.completionTokens == 12)
    #expect(bench.sampleOutput.contains("Локальное"))
  }

  @Test("ArtesianSchedulerReader parses launchd/systemd status JSON")
  func schedulerStatusParsing() {
    let raw = Data(#"{"backend":"launchd","active":true,"label":"ai.artesian.upkeep","interval":"6h","next_run":"2026-12-29T02:00:00Z","last_receipt":{"ts":"2026-12-28T20:00:00Z","status":"ok"}}"#.utf8)
    let parsed = ArtesianSchedulerReader.parseStatus(data: raw)
    #expect(parsed.available == true)
    #expect(parsed.backend == "launchd")
    #expect(parsed.active == true)
    #expect(parsed.label == "ai.artesian.upkeep")
    #expect(parsed.interval == "6h")
    #expect(parsed.lastStatus == "ok")
  }
}
