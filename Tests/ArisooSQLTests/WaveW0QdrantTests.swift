import ArisooCore
import ArisooEngine
@testable import ArisooSQL
import Foundation
import Testing

private final class MockQdrantProtocol: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var handler: (@Sendable (URLRequest, Data?) throws -> (Int, Data))?
  nonisolated(unsafe) static var recordedRequests: [(method: String, path: String, body: Data?)] = []
  private static let lock = NSLock()

  static func reset(_ handler: @escaping @Sendable (URLRequest, Data?) throws -> (Int, Data)) {
    lock.lock()
    defer { lock.unlock() }
    self.recordedRequests = []
    self.handler = handler
  }

  static func requests() -> [(method: String, path: String, body: Data?)] {
    lock.lock()
    defer { lock.unlock() }
    return recordedRequests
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
    Self.recordedRequests.append((
      method: request.httpMethod ?? "GET",
      path: request.url?.path ?? "",
      body: bodyData
    ))
    let fn = Self.handler
    Self.lock.unlock()

    do {
      guard let fn else {
        throw NSError(domain: "MockQdrant", code: 500)
      }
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

private func makeMockSession() -> URLSession {
  let cfg = URLSessionConfiguration.ephemeral
  cfg.protocolClasses = [MockQdrantProtocol.self]
  return URLSession(configuration: cfg)
}

@Suite(.serialized)
struct WaveW0QdrantTests {
  @Test
  func pre02RejectsMissingAndDisallowedCollectionAndScopesCacheByCollection() async throws {
    let sharedUUID = UUID()
    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab", "personal"],
      session: makeMockSession()
    )

    // Missing collection must fail (never fall back to collections.first)
    await #expect(throws: ArisooError.self) {
      _ = try await store.create(MemoryCreateRequest(
        collection: nil, namespace: "homelab/a", content: "hello"
      ))
    }

    // Disallowed collection must fail closed
    await #expect(throws: ArisooError.self) {
      _ = try await store.create(MemoryCreateRequest(
        collection: "bots", namespace: "bots/a", content: "hello"
      ))
    }

    // Two collections containing the same UUID must cache independently
    MockQdrantProtocol.reset { req, _ in
      let path = req.url?.path ?? ""
      if path.contains("/collections/homelab/points") {
        let json = """
        {"result":[{"id":"\(sharedUUID.uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"homelab/a","title":"Homelab Entry","content":"from homelab","state":"active"}}]}
        """
        return (200, Data(json.utf8))
      }
      if path.contains("/collections/personal/points") {
        let json = """
        {"result":[{"id":"\(sharedUUID.uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"personal/a","title":"Personal Entry","content":"from personal","state":"active"}}]}
        """
        return (200, Data(json.utf8))
      }
      return (404, Data(#"{"result":[]}"#.utf8))
    }

    let hl = try await store.getItem(
      id: sharedUUID, collection: "homelab", allowedCollections: ["homelab", "personal"]
    )
    let pers = try await store.getItem(
      id: sharedUUID, collection: "personal", allowedCollections: ["homelab", "personal"]
    )
    #expect(hl.entry.title == "Homelab Entry")
    #expect(hl.entry.collection == "homelab")
    #expect(pers.entry.title == "Personal Entry")
    #expect(pers.entry.collection == "personal")

    // Disallowed preferred collection must fail closed even if cached
    await #expect(throws: ArisooError.self) {
      _ = try await store.getItem(
        id: sharedUUID, collection: "personal", allowedCollections: ["homelab"]
      )
    }
  }

  @Test
  func ari01SourceNodeIDNotConflatedWithTargetAndNeighborsAreBidirectional() async throws {
    let idA = UUID()
    let idB = UUID()
    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab"],
      session: makeMockSession()
    )

    MockQdrantProtocol.reset { req, _ in
      let path = req.url?.path ?? ""
      if path.hasSuffix("/points/scroll") {
        let json = """
        {"result":{"points":[
          {"id":"\(idA.uuidString.lowercased())","payload":{
            "entity_kind":"memory","namespace_path":"homelab/a","node_id":"abc123","title":"Node A","content":"alpha","state":"active",
            "relations":[{"subject":"Node A","predicate":"depends_on","object":"node:def456","source_node_id":"abc123"}]
          }},
          {"id":"\(idB.uuidString.lowercased())","payload":{
            "entity_kind":"memory","namespace_path":"homelab/a","node_id":"def456","title":"Node B","content":"beta","state":"active"
          }}
        ],"next_page_offset":null}}
        """
        return (200, Data(json.utf8))
      }
      if path.hasSuffix("/points/count") {
        return (200, Data(#"{"result":{"count":2}}"#.utf8))
      }
      return (404, Data())
    }

    let page = try await store.query(MemoryQuery(collections: ["homelab"], state: "all", limit: 10))
    let entryA = try #require(page.items.first { $0.nodeID == "abc123" })
    let entryB = try #require(page.items.first { $0.nodeID == "def456" })
    let rel = try #require(entryA.relations.first)
    #expect(rel.sourceNodeID == "abc123")
    #expect(rel.targetID == nil)

    // Graph builder resolves `node:def456` stripped candidate -> Node B
    let graph = MemoryGraphBuilder.build(entries: page.items, limit: 20)
    #expect(graph.edges.contains { $0.from == entryA.id.uuidString && $0.to == entryB.id.uuidString && $0.label == "depends_on" })

    // Bidirectional neighbors on Node B shows incoming edge from Node A
    let nbrsB = MemoryGraphBuilder.neighbors(for: entryB, among: page.items)
    #expect(nbrsB.contains { $0.id == entryA.id.uuidString && $0.direction == "in" && $0.relation == "depends_on" })

    // Outgoing neighbors on Node A resolves `node:def456` -> Node B
    let nbrsA = MemoryGraphBuilder.neighbors(for: entryA, among: page.items)
    #expect(nbrsA.contains { $0.id == entryB.id.uuidString && $0.direction == "out" && $0.relation == "depends_on" })
  }

  @Test
  func ari02NoDirectQdrantMutationsAndCLIStorePreserves64HexID() async throws {
    let hexID = String(repeating: "ab", count: 32)
    let tmpDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-fake-cli-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    let argsLog = tmpDir.appendingPathComponent("args.txt")
    let fakeCLI = tmpDir.appendingPathComponent("artesian-fake.sh")
    let script = """
    #!/bin/sh
    printf '%s\n' "$@" > "\(argsLog.path)"
    echo '{"memory_id":"\(hexID)"}'
    """
    try script.write(to: fakeCLI, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeCLI.path)

    MockQdrantProtocol.reset { _, _ in
      (500, Data(#"{"error":"must never call Qdrant for writes"}"#.utf8))
    }

    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab"],
      cliCommand: fakeCLI.path,
      session: makeMockSession()
    )

    let created = try await store.create(MemoryCreateRequest(
      collection: "homelab",
      namespace: "homelab/ops",
      title: "CLI test",
      content: "Stored via Artesian CLI",
      tags: ["w0"],
      recordKind: "decision",
      tier: "long_term",
      evidenceRef: "doc:r1"
    ))
    #expect(created.nodeID == hexID)
    #expect(created.collection == "homelab")
    #expect(MockQdrantProtocol.requests().isEmpty)

    let recordedArgs = try String(contentsOf: argsLog, encoding: .utf8)
    #expect(recordedArgs.contains("--collection\nhomelab"))
    #expect(recordedArgs.contains("--record-kind\ndecision"))
    #expect(recordedArgs.contains("--evidence-ref\ndoc:r1"))
    // artesian 0.8.3 CLI dropped --tier and uses `--` before positional content.
    #expect(!recordedArgs.contains("--tier"))
    #expect(recordedArgs.contains("--\nStored via Artesian CLI"))

    // link and retract fail closed
    await #expect(throws: ArisooError.self) {
      _ = try await store.link(
        MemoryLinkRequest(id: created.id, collection: "homelab", predicate: "related_to", object: "x"),
        allowedCollections: ["homelab"]
      )
    }
    await #expect(throws: ArisooError.self) {
      _ = try await store.retract(id: created.id, collection: "homelab", allowedCollections: ["homelab"])
    }
    #expect(store.supportsLinkAndRetract == false)
    #expect(MockQdrantProtocol.requests().isEmpty)
  }

  @Test
  func ari03PlaneFilteringRetractedExcludedFacetErrorsSurfacedAndPaginationPast250() async throws {
    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab"],
      session: makeMockSession()
    )

    // 1. Plane filtering + retracted exclusion + pagination past 250
    let page1Points = (0..<250).map { i -> String in
      """
      {"id":"\(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"homelab/a","title":"M\(i)","content":"c\(i)","state":"active"}}
      """
    }
    let page2Points: [String] = [
      """
      {"id":"\(UUID().uuidString.lowercased())","payload":{"entity_kind":"okf_concept","namespace_path":"homelab/a","title":"Concept 1","content":"okf","state":"active"}}
      """,
      """
      {"id":"\(UUID().uuidString.lowercased())","payload":{"namespace_path":"homelab/a","title":"Legacy 1","content":"legacy","state":"active"}}
      """,
      """
      {"id":"__artesian_compat","payload":{"entity_kind":"memory","namespace_path":"homelab/a","title":"CompatByID","content":"skip","state":"active"}}
      """,
      """
      {"id":"\(UUID().uuidString.lowercased())","payload":{"kind":"artesian.compat","namespace_path":"homelab/a","title":"CompatByKind","content":"skip","state":"active"}}
      """,
      """
      {"id":"\(UUID().uuidString.lowercased())","payload":{"entity_kind":"control","namespace_path":"homelab/a","title":"Control","content":"skip","state":"active"}}
      """,
      """
      {"id":"\(UUID().uuidString.lowercased())","payload":{"entity_kind":"evidence_chunk","namespace_path":"homelab/a","title":"Chunk","content":"skip","state":"active"}}
      """,
      """
      {"id":"\(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"homelab/a","title":"Retracted","content":"gone","state":"retracted"}}
      """,
    ]

    MockQdrantProtocol.reset { req, body in
      let path = req.url?.path ?? ""
      if path.hasSuffix("/points/scroll") {
        let parsed = body.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
        if parsed?.objectValue?["offset"]?.stringValue == "page-2" {
          let json = #"{"result":{"points":["# + page2Points.joined(separator: ",") + #"],"next_page_offset":null}}"#
          return (200, Data(json.utf8))
        }
        let json = #"{"result":{"points":["# + page1Points.joined(separator: ",") + #"],"next_page_offset":"page-2"}}"#
        return (200, Data(json.utf8))
      }
      if path.hasSuffix("/points/count") {
        return (200, Data(#"{"result":{"count":252}}"#.utf8))
      }
      if path.hasSuffix("/facet") {
        return (500, Data(#"{"status":{"error":"facet backend down"}}"#.utf8))
      }
      return (404, Data())
    }

    let page = try await store.query(MemoryQuery(
      collections: ["homelab"], state: "active", limit: 250, offset: 0
    ))
    // 250 memories + okf_concept + legacy = 252 (compat/control/evidence_chunk/retracted excluded!)
    #expect(page.total == 252)

    let page2 = try await store.query(MemoryQuery(
      collections: ["homelab"], state: "active", limit: 10, offset: 250
    ))
    #expect(page2.items.count == 2)
    let titles = Set(page2.items.map(\.title))
    #expect(titles.contains("Concept 1"))
    #expect(titles.contains("Legacy 1"))
    #expect(!titles.contains("CompatByID"))
    #expect(!titles.contains("CompatByKind"))
    #expect(!titles.contains("Control"))
    #expect(!titles.contains("Chunk"))
    #expect(!titles.contains("Retracted"))

    // 2. /facet errors must be surfaced (not swallowed with try?)
    await #expect(throws: ArisooError.self) {
      _ = try await store.facets(collections: ["homelab"])
    }
  }

  @Test
  func ari04EvidenceSearchUsesExplicitScopeBindingWithoutFabricatingLakePrefix() throws {
    let bindings = [
      EvidenceScopeBinding(scope: "work_main", tenant: "acme", domain: "ops", catalog: "custom_cat"),
    ]
    let resolved = try EvidenceSearch.resolveScopeBinding(scope: "work_main", bindings: bindings)
    #expect(resolved.catalog == "custom_cat")
    #expect(resolved.tenant == "acme")
    #expect(resolved.domain == "ops")

    #expect(throws: ArisooError.self) {
      _ = try EvidenceSearch.resolveScopeBinding(scope: "unknown_tenant", bindings: bindings)
    }
  }
}
