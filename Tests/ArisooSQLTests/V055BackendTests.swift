import ArisooCore
import ArisooSQL
import Foundation
import Testing
#if canImport(ImageIO) && canImport(UniformTypeIdentifiers)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#endif

private final class V055MockURLProtocol: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, Data))?
  nonisolated(unsafe) static var callCount = 0
  private static let lock = NSLock()

  static func reset(_ fn: @escaping (URLRequest) throws -> (Int, Data)) {
    lock.lock()
    defer { lock.unlock() }
    callCount = 0
    handler = fn
  }

  static func requestsCount() -> Int {
    lock.lock()
    defer { lock.unlock() }
    return callCount
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    Self.lock.lock()
    Self.callCount += 1
    let fn = Self.handler
    Self.lock.unlock()
    do {
      guard let fn else { throw URLError(.cannotConnectToHost) }
      let (status, data) = try fn(request)
      let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
      client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: data)
      client?.urlProtocolDidFinishLoading(self)
    } catch {
      client?.urlProtocol(self, didFailWithError: error)
    }
  }

  override func stopLoading() {}
}

private func makeV055Session() -> URLSession {
  let cfg = URLSessionConfiguration.ephemeral
  cfg.protocolClasses = [V055MockURLProtocol.self]
  return URLSession(configuration: cfg)
}

@Suite("Arisoo v0.5.5 Backend Tests")
struct V055BackendTests {
  @Test("Durable SLA override survives seed reload")
  func durableSLAOverrideSurvivesReload() {
    // Simulate ref.freshness_expectations reloaded from stale CSV with raw.budget__cells = 120
    let reloadedSeed = [
      FreshnessSLARecord(source: "raw.budget__cells", job: "raw/budget_import", maxAgeMinutes: 120, slaDisabled: false, note: "seed"),
      FreshnessSLARecord(source: "ops.host__metrics", job: nil, maxAgeMinutes: 30, slaDisabled: false, note: "seed"),
    ]
    let sqliteOverrides = [
      FreshnessSLARecord(source: "raw.budget__cells", job: "raw/budget_import", maxAgeMinutes: 0, slaDisabled: true, note: "disabled by user"),
    ]
    let mergedSLAs = FreshnessChecker.mergeSLARecords(base: reloadedSeed, overrides: sqliteOverrides)
    let budgetSLA = mergedSLAs.first { $0.source == "raw.budget__cells" }
    #expect(budgetSLA?.slaDisabled == true)
    #expect(budgetSLA?.maxAgeMinutes == 0)
    #expect(budgetSLA?.note == "disabled by user")

    let hostSLA = mergedSLAs.first { $0.source == "ops.host__metrics" }
    #expect(hostSLA?.slaDisabled == false)
    #expect(hostSLA?.maxAgeMinutes == 30)

    let evaluated = [
      FreshnessStatus(model: "raw.budget__cells", latestTimestamp: "2026-12-01T00:00:00Z", ageMinutes: 9999, maxAgeMinutes: 120, isStale: true),
      FreshnessStatus(model: "ops.host__metrics", latestTimestamp: "2026-12-28T00:00:00Z", ageMinutes: 5, maxAgeMinutes: 30, isStale: false),
    ]
    let mergedStatuses = FreshnessChecker.mergeSLAOverrides(statuses: evaluated, overrides: sqliteOverrides)
    let budgetStatus = mergedStatuses.first { $0.model == "raw.budget__cells" }
    #expect(budgetStatus?.slaDisabled == true)
    #expect(budgetStatus?.isStale == false)
    #expect(budgetStatus?.maxAgeMinutes == 0)
  }

  @Test("Cross-project Jira work items merge within collection, stay isolated across collections")
  func crossProjectWorkItemDedupAndIsolation() async throws {
    let homelabPoints = [
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","project":"dwh-analytics","task_id":"OKDWH-17642","task_refs":["jira:OKDWH-17642"],"title":"Analytics note 1","content":"c1","created_at":"2026-12-28T10:00:00Z"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","project":"dwh-analytics","task_refs":["jira:OKDWH-17642"],"title":"Analytics note 2","content":"c2","created_at":"2026-12-28T11:00:00Z"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","project":"dwh-common-config","task_refs":["jira:OKDWH-17642"],"title":"Common config note","content":"c3","created_at":"2026-12-28T12:00:00Z"}}"#,
    ]
    let personalPoints = [
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","project":"personal-notes","task_refs":["jira:OKDWH-17642"],"title":"Personal note","content":"p1","created_at":"2026-12-28T12:30:00Z"}}"#,
    ]
    V055MockURLProtocol.reset { req in
      if req.url?.path.contains("/homelab/") == true {
        return (200, Data((#"{"result":{"points":["# + homelabPoints.joined(separator: ",") + #"],"next_page_offset":null}}"#).utf8))
      }
      return (200, Data((#"{"result":{"points":["# + personalPoints.joined(separator: ",") + #"],"next_page_offset":null}}"#).utf8))
    }

    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab", "personal"],
      swrFreshTTL: 30,
      swrStaleTTL: 600,
      session: makeV055Session()
    )

    let list = try await store.workItems(WorkItemQuery(collections: ["homelab", "personal"]))
    // Should be 2 items: 1 merged in homelab, 1 separate in personal
    let jiraItems = list.items.filter { $0.key.canonicalTaskRef == "jira:OKDWH-17642" }
    #expect(jiraItems.count == 2)
    #expect(list.legacyItems.isEmpty)

    let homelabItem = try #require(jiraItems.first { $0.key.collection == "homelab" })
    #expect(homelabItem.associatedCount == 3)
    #expect(homelabItem.projects.count == 2)
    #expect(homelabItem.projects.first?.project == "dwh-analytics")
    #expect(homelabItem.projects.first?.assocCount == 2)
    #expect(homelabItem.projects.last?.project == "dwh-common-config")
    #expect(homelabItem.projects.last?.assocCount == 1)

    let personalItem = try #require(jiraItems.first { $0.key.collection == "personal" })
    #expect(personalItem.associatedCount == 1)
    #expect(personalItem.projects.count == 1)

    // Verify SWR cache serves second workItems call with ZERO extra HTTP requests!
    let countAfterFirst = V055MockURLProtocol.requestsCount()
    _ = try await store.workItems(WorkItemQuery(collections: ["homelab", "personal"]))
    #expect(V055MockURLProtocol.requestsCount() == countAfterFirst)
  }

  @Test("DocumentMediaResolver enforces realpath containment and builds JPEG thumbnail")
  func documentResolverSecurityAndThumbnail() async throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-docs-root-\(UUID().uuidString)")
    let outside = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-docs-out-\(UUID().uuidString)")
    defer {
      try? FileManager.default.removeItem(at: root)
      try? FileManager.default.removeItem(at: outside)
    }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    let secretFile = outside.appendingPathComponent("secret.txt")
    try Data("top-secret".utf8).write(to: secretFile)
    let symlinkURL = root.appendingPathComponent("escape.txt")
    try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: secretFile)

    let resolver = DocumentMediaResolver(roots: [DocumentMediaResolver.Root(label: "media-cas", path: root.path)])

    // Traversal attempts must fail closed
    for bad in ["../../etc/passwd", "../secret.txt", "%2e%2e/secret.txt", "/etc/passwd", "a\\b.txt"] {
      await #expect(throws: ArisooError.self) {
        _ = try await resolver.open(ref: bad, thumb: false)
      }
    }
    // Symlink escaping root must fail closed
    await #expect(throws: ArisooError.self) {
      _ = try await resolver.open(ref: "escape.txt", thumb: false)
    }

    #if canImport(ImageIO) && canImport(UniformTypeIdentifiers)
    // Generate a 1200x900 PNG inside root and verify thumb=1 produces JPEG <= 640px
    let imgURL = root.appendingPathComponent("IMG_TEST.png")
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = try #require(CGContext(
      data: nil, width: 1200, height: 900, bitsPerComponent: 8, bytesPerRow: 0,
      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    ctx.setFillColor(red: 0.1, green: 0.4, blue: 0.8, alpha: 1.0)
    ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 900))
    let cg = try #require(ctx.makeImage())
    let dest = try #require(CGImageDestinationCreateWithURL(imgURL as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(dest, cg, nil)
    #expect(CGImageDestinationFinalize(dest))

    let resolved = try await resolver.resolve(ref: "IMG_TEST.png")
    #expect(resolved.found == true)
    #expect(resolved.source == "media-cas")
    #expect(resolved.thumbUrl != nil)

    let thumb = try await resolver.open(ref: "IMG_TEST.png", thumb: true)
    #expect(thumb.contentType == "image/jpeg")
    #expect(thumb.data.prefix(3) == Data([0xFF, 0xD8, 0xFF]))
    let thumbSrc = try #require(CGImageSourceCreateWithData(thumb.data as CFData, nil))
    let props = try #require(CGImageSourceCopyPropertiesAtIndex(thumbSrc, 0, nil) as? [CFString: Any])
    let w = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
    let h = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0
    #expect(max(w, h) <= 640)
    #endif
  }

  @Test("MemoryTranslationCache returns offline fallback and serves cached entries")
  func memoryTranslationCacheRoundTrip() async throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-tr-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let sqlitePath = dir.appendingPathComponent("runs.sqlite3").path

    let cache = try MemoryTranslationCache(
      sqlitePath: sqlitePath,
      endpoints: [MemoryTranslationCache.LocalEndpoint(name: "offline", baseURL: URL(string: "http://127.0.0.1:1")!)],
      geminiAPIKeyFile: "/nonexistent/test-gemini.key",
      session: makeV055Session()
    )
    V055MockURLProtocol.reset { _ in throw URLError(.cannotConnectToHost) }

    let miss = try await cache.translate(nodeId: "mem-1", lang: "ru", title: "Hello", content: "World")
    #expect(miss.available == false)
    #expect(miss.cached == false)
    #expect(miss.reason == "translator_unavailable")
    #expect(miss.title == "Hello")

    let hash = MemoryTranslationCache.contentHash(title: "Hello", content: "World")
    try await cache.store(nodeId: "mem-1", lang: "ru", title: "Привет", content: "Мир", contentHash: hash, provider: "test")
    let hit = try await cache.translate(nodeId: "mem-1", lang: "ru", title: "Hello", content: "World")
    #expect(hit.available == true)
    #expect(hit.cached == true)
    #expect(hit.title == "Привет")
    #expect(hit.content == "Мир")
  }
}
