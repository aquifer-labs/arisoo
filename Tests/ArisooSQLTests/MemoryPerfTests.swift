import ArisooCore
@testable import ArisooSQL
import Foundation
import Testing

private final class MockPerfQdrantProtocol: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var handler: (@Sendable (URLRequest, Data?) throws -> (Int, Data))?
  nonisolated(unsafe) static var recordedCount: Int = 0
  private static let lock = NSLock()

  static func reset(_ handler: @escaping @Sendable (URLRequest, Data?) throws -> (Int, Data)) {
    lock.lock()
    defer { lock.unlock() }
    self.recordedCount = 0
    self.handler = handler
  }

  static func count() -> Int {
    lock.lock()
    defer { lock.unlock() }
    return recordedCount
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    var bodyData = request.httpBody
    if bodyData == nil, let stream = request.httpBodyStream {
      stream.open()
      defer { stream.close() }
      var buf = [UInt8](repeating: 0, count: 4096)
      var data = Data()
      while stream.hasBytesAvailable {
        let n = stream.read(&buf, maxLength: buf.count)
        if n > 0 { data.append(buf, count: n) } else { break }
      }
      bodyData = data
    }
    Self.lock.lock()
    Self.recordedCount += 1
    let fn = Self.handler
    Self.lock.unlock()

    do {
      guard let fn else { throw NSError(domain: "MockPerfQdrant", code: 500) }
      let (status, data) = try fn(request, bodyData)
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

private func makePerfSession() -> URLSession {
  let cfg = URLSessionConfiguration.ephemeral
  cfg.protocolClasses = [MockPerfQdrantProtocol.self]
  return URLSession(configuration: cfg)
}

@Suite(.serialized)
struct MemoryPerfTests {
  @Test
  func swrReturnsStaleImmediatelyAndDeduplicatesBackgroundRefresh() async throws {
    let lock = NSLock()
    nonisolated(unsafe) var phase = 1
    nonisolated(unsafe) var facetCalls = 0

    MockPerfQdrantProtocol.reset { req, _ in
      let path = req.url?.path ?? ""
      if path.hasSuffix("/points/count") {
        let total = lock.withLock { phase == 1 ? 10 : 25 }
        return (200, Data(#"{"result":{"count":\#(total)}}"#.utf8))
      }
      if path.hasSuffix("/facet") {
        let shouldDelay = lock.withLock {
          facetCalls += 1
          return phase == 2
        }
        if shouldDelay {
          Thread.sleep(forTimeInterval: 0.06)
        }
        return (200, Data(#"{"result":{"hits":[{"value":"active","count":10}]}}"#.utf8))
      }
      if path.hasSuffix("/points/scroll") {
        return (200, Data(#"{"result":{"points":[],"next_page_offset":null}}"#.utf8))
      }
      return (404, Data())
    }

    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant-swr.test:6333")!,
      collections: ["homelab"],
      swrFreshTTL: 0.05,
      swrStaleTTL: 60,
      session: makePerfSession()
    )

    // Cold fetch populates cache with total=10
    let first = try await store.facets(collections: ["homelab"])
    #expect(first.total == 10)
    let callsAfterFirst = lock.withLock { facetCalls }
    #expect(callsAfterFirst == 4)

    // Advance past freshTTL, still within staleTTL
    try await Task.sleep(for: .milliseconds(80))
    lock.withLock { phase = 2 }

    // Two concurrent stale reads must both return 10 immediately and trigger only ONE refresh batch
    let start = Date()
    async let s1 = store.facets(collections: ["homelab"])
    async let s2 = store.facets(collections: ["homelab"])
    let (r1, r2) = try await (s1, s2)
    let elapsed = Date().timeIntervalSince(start)
    #expect(r1.total == 10)
    #expect(r2.total == 10)
    #expect(elapsed < 0.08)

    // Wait (up to 2s) for deduplicated background refresh to finish
    var refreshed = r1
    let deadline = Date().addingTimeInterval(2.0)
    while Date() < deadline {
      refreshed = try await store.facets(collections: ["homelab"])
      if refreshed.total == 25 { break }
      try await Task.sleep(for: .milliseconds(30))
    }
    #expect(refreshed.total == 25)
    let totalFacetCalls = lock.withLock { facetCalls }
    #expect(totalFacetCalls == 8)

    // warmCaches warms telemetry without throwing
    await store.warmCaches()
    let tel = try await store.telemetry(collections: ["homelab"])
    #expect(tel.totalPoints == 25)
  }

  @Test
  func telemetryV2TagsDiagnosticHarnessesAndMapsLiveFields() throws {
    let raw = Data(#"""
      {
        "read_calls_with_hits": 120,
        "mark_used_calls": 9,
        "write_calls": 50,
        "write_rejected_qualify": 4,
        "hook_invocations": 300,
        "hook_skipped": 250,
        "hook_latency_ms_p50": 18.5,
        "hook_latency_ms_p95": 92.0,
        "tokens_corpus_baseline": 50000,
        "recall_to_use_ratio": 0.075,
        "last_ts": "2026-12-27T10:58:00Z",
        "by_harness": {
          "agy": {"read_calls": 100, "read_calls_with_hits": 95, "write_calls": 40, "mark_used_calls": 9, "hook_skipped": 240, "write_rejected_qualify": 3},
          "codex": {"read_calls": 10, "hook_invocations": 1},
          "openbot": {"read_calls": 4},
          "pi": {"write_calls": 2},
          "unknown": {"read_calls": 6},
          "check": {"read_calls": 1},
          "probe": {"read_calls": 4},
          "qa": {"read_calls": 2},
          "qa-084-find": {"read_calls": 1},
          "telemt-ops": {"write_calls": 1},
          "verifier-e2e": {"read_calls": 22},
          "fleet-auditor": {"write_calls": 1},
          "verify-smoke": {"read_calls": 3}
        }
      }
      """#.utf8)

    let parsed = ArtesianTelemetryReader.parseTelemetryV2(data: raw)
    #expect(parsed.available == true)
    #expect(parsed.skipCalls == 250)
    #expect(parsed.rejectCalls == 4)
    #expect(parsed.generatedAt == "2026-12-27T10:58:00Z")
    #expect(parsed.hookLatencies["all"]?.p50Ms == 18.5)
    #expect(parsed.hookLatencies["all"]?.p95Ms == 92.0)
    #expect(parsed.hookLatencies["all"]?.count == 300)

    for prod in ["agy", "codex", "openbot", "pi", "unknown"] {
      #expect(parsed.byHarness[prod]?.diagnostic == nil)
    }
    for diag in ["check", "probe", "qa", "qa-084-find", "telemt-ops", "verifier-e2e", "fleet-auditor", "verify-smoke"] {
      #expect(parsed.byHarness[diag]?.diagnostic == true)
    }
    #expect(parsed.byHarness["agy"]?.skipCalls == 240)
    #expect(parsed.byHarness["agy"]?.rejectCalls == 3)
  }

  @Test
  func egoHopFocusSkipsSyntheticClusterHubs() {
    // Same cluster, no explicit relations: only shared rare tag connects A -> B -> C; D is isolated in same cluster.
    let a = MemoryEntry(namespace: "homelab/shared", title: "A", content: "A", tags: ["t1"])
    let b = MemoryEntry(namespace: "homelab/shared", title: "B", content: "B", tags: ["t1", "t2"])
    let c = MemoryEntry(namespace: "homelab/shared", title: "C", content: "C", tags: ["t2"])
    let d = MemoryEntry(namespace: "homelab/shared", title: "D", content: "D", tags: ["isolated"])

    // Without focus, auto-clusters create a cluster hub linking A, B, C, D.
    let full = MemoryGraphBuilder.build(entries: [a, b, c, d], limit: 20)
    #expect(full.edges.contains { $0.kind == "cluster" })

    // With ego focus at 1 hop, only A and B are kept (not cluster hub, not D, not C).
    let hop1 = MemoryGraphBuilder.build(entries: [a, b, c, d], focusID: a.id, focusHops: 1, limit: 20)
    #expect(Set(hop1.nodes.map(\.id)) == Set([a.id.uuidString, b.id.uuidString]))
    #expect(!hop1.edges.contains { $0.kind == "cluster" })

    // With ego focus at 2 hops, A, B, C are kept; D is still excluded!
    let hop2 = MemoryGraphBuilder.build(entries: [a, b, c, d], focusID: a.id, focusHops: 2, limit: 20)
    #expect(Set(hop2.nodes.map(\.id)) == Set([a.id.uuidString, b.id.uuidString, c.id.uuidString]))
    #expect(!hop2.nodes.contains { $0.id == d.id.uuidString })
    #expect(!hop2.edges.contains { $0.kind == "cluster" })
  }

  @Test
  func wikiReadPageDetailComputesBacklinksAndRelatedMemoryIDs() throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-wiki-bl-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let vault = try WikiVault(rootURL: dir)
    _ = try vault.compile(WikiVault.CompileInput(
      tenant: "shared",
      scope: "homelab",
      entities: [
        WikiVault.EntityInput(
          slug: "macray",
          title: "MacRay",
          summary: "Routing box.",
          evidenceRefs: ["node:abc123", "doc:net"],
          relatedSlugs: ["dns"]
        ),
        WikiVault.EntityInput(
          slug: "dns",
          title: "DNS",
          summary: "Resolver.",
          relatedSlugs: []
        ),
      ],
      artesianSummaries: [
        WikiVault.ArtesianSummary(
          slug: "routing-rule",
          title: "Routing Rule",
          body: "Links back to [[macray]].",
          evidenceRefs: ["memory:mem-99"]
        ),
      ]
    ))

    let macrayDetail = try vault.readPageDetail(path: "entities/macray.md")
    #expect(macrayDetail.title == "MacRay")
    #expect(macrayDetail.type == "entity")
    #expect(macrayDetail.wikilinks == ["entities/dns.md"])
    #expect(macrayDetail.backlinks.contains("index.md"))
    #expect(macrayDetail.backlinks.contains { $0.hasPrefix("concepts/routing-rule-") })
    #expect(macrayDetail.relatedMemoryIDs == ["node:abc123"])

    let dnsDetail = try vault.readPageDetail(path: "entities/dns.md")
    #expect(dnsDetail.backlinks.contains("entities/macray.md"))
    #expect(dnsDetail.backlinks.contains("index.md"))
    #expect(dnsDetail.wikilinks.isEmpty)

    // Summary page extracts artesian: source and memory: evidence_ref
    let summaryPaths = try vault.search(query: "Routing Rule")
    let summaryPath = try #require(summaryPaths.first { $0.path.hasPrefix("concepts/") }?.path)
    let summaryDetail = try vault.readPageDetail(path: summaryPath)
    #expect(summaryDetail.relatedMemoryIDs.contains("memory:mem-99"))
    #expect(summaryDetail.relatedMemoryIDs.contains { $0.hasPrefix("artesian:") })
    #expect(summaryDetail.wikilinks == ["entities/macray.md"])
  }
}
