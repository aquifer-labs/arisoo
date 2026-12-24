import ArisooCore
import ArisooSQL
import Foundation
import Testing

@Suite
struct MemoryStoreTests {
  @Test
  func fileMemoryStoreSupportsRichCRUDFacetsLinkAndGraph() async throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-mem-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = FileMemoryStore(file: dir.appendingPathComponent("memory.json"))
    let first = try await store.create(MemoryCreateRequest(
      collection: "ops",
      namespace: "ops/infra",
      title: "Cache policy",
      content: "Use **300s** TTL for dashboards.",
      tags: ["cache", "sla"],
      recordKind: "state",
      evidenceRef: "doc:runbook-1"
    ))
    let second = try await store.create(MemoryCreateRequest(
      collection: "ops",
      namespace: "ops/db",
      title: "Index notes",
      content: "Add text index on content field.",
      tags: ["cache", "search"],
      recordKind: "record"
    ))

    // Link & graph
    _ = try await store.link(
      MemoryLinkRequest(
        id: second.id, predicate: "supersedes", object: first.title, targetID: first.id.uuidString
      ),
      allowedCollections: nil
    )
    let page = try await store.query(MemoryQuery(tag: "cache", state: "active", sort: "namespace"))
    #expect(page.total == 2)
    #expect(!page.hasMore)

    let facets = try await store.facets(collections: nil)
    #expect(facets.total == 2)
    #expect(facets.tags.contains { $0.value == "cache" && $0.count == 2 })

    let graph = try await store.graph(MemoryGraphRequest(includeSharedTags: true, limit: 20))
    #expect(graph.nodes.contains { $0.kind == "evidence" && $0.label == "doc:runbook-1" })
    #expect(graph.edges.contains { $0.kind == "supersedes" })
    #expect(graph.edges.contains { $0.kind == "shared_tag" && $0.label == "#cache" })

    // Archive and restore
    let archived = try await store.reviseExtended(
      MemoryReviseRequest(id: first.id, revision: first.revision, archive: true),
      allowedCollections: nil
    )
    #expect(archived.archived == true)
    let restored = try await store.reviseExtended(
      MemoryReviseRequest(id: first.id, revision: archived.revision, title: "Cache policy v2", archive: false),
      allowedCollections: nil
    )
    #expect(restored.archived == false)
    #expect(restored.title == "Cache policy v2")

    // Remove link
    let unlinked = try await store.link(
      MemoryLinkRequest(
        id: second.id, predicate: "supersedes", object: first.title,
        targetID: first.id.uuidString, remove: true
      ),
      allowedCollections: nil
    )
    #expect(unlinked.supersedesID == nil)
  }
}
