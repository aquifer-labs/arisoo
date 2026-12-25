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

  @Test
  func displayNamespaceNormalizesExpectedPrefixes() {
    #expect(MemoryNamespaceFormatter.display("homelab/shared/personal/macray") == "homelab/macray")
    #expect(MemoryNamespaceFormatter.display("homelab/shared/personal/infra/dns") == "homelab/infra/dns")
    #expect(MemoryNamespaceFormatter.display("bots/tadashi/personal/notes") == "bots/tadashi/notes")
    #expect(MemoryNamespaceFormatter.display("personal/vlad/personal/journal") == "personal/vlad/journal")
    #expect(MemoryNamespaceFormatter.display("personal/vlad/work/acme/proj") == "personal/vlad/work/acme/proj")
    #expect(MemoryNamespaceFormatter.display("homelab/arisoo") == "homelab/arisoo")
  }

  @Test
  func graphBuilderNeverEmptyAutoClustersRarityTagsAndMultiHopFocus() {
    var entries: [MemoryEntry] = []
    for i in 0..<6 {
      var tags = ["common"] // appears on 100% of nodes (>40%) -> ignored
      if i < 2 { tags.append("rare-pair") } // 33% -> kept
      entries.append(MemoryEntry(
        namespace: i < 3 ? "homelab/shared/personal/macray" : "bots/tadashi/personal/ops",
        title: "Note \(i)",
        content: "Body \(i)",
        collection: i < 3 ? "homelab" : "bots",
        tags: tags
      ))
    }

    let autoGraph = MemoryGraphBuilder.build(entries: entries, limit: 160)
    #expect(!autoGraph.nodes.isEmpty)
    #expect(autoGraph.nodes.filter { $0.kind == "memory" }.count == 6)
    #expect(autoGraph.autoSharedTags == true)
    #expect(autoGraph.autoClusters == true)
    #expect(autoGraph.edges.contains { $0.kind == "shared_tag" && $0.label == "#rare-pair" })
    #expect(!autoGraph.edges.contains { $0.label == "#common" })
    #expect(autoGraph.edges.contains { $0.kind == "cluster" })
    #expect(autoGraph.nodes.contains { $0.displayNamespace == "homelab/macray" })
    #expect(autoGraph.nodes.contains { $0.displayNamespace == "bots/tadashi/ops" })
    #expect(autoGraph.clusters.count == 2)

    // 2-hop focus chain: A -> B -> C -> D
    let a = MemoryEntry(namespace: "homelab/a", title: "A", content: "A")
    let b = MemoryEntry(namespace: "homelab/b", title: "B", content: "B", supersedesID: a.id.uuidString)
    let c = MemoryEntry(namespace: "homelab/c", title: "C", content: "C", supersedesID: b.id.uuidString)
    let d = MemoryEntry(namespace: "homelab/d", title: "D", content: "D", supersedesID: c.id.uuidString)
    let oneHop = MemoryGraphBuilder.build(entries: [a, b, c, d], focusID: a.id, focusHops: 1)
    #expect(Set(oneHop.nodes.map(\.id)) == Set([a.id.uuidString, b.id.uuidString]))
    let twoHop = MemoryGraphBuilder.build(entries: [a, b, c, d], focusID: a.id, focusHops: 2)
    #expect(Set(twoHop.nodes.map(\.id)) == Set([a.id.uuidString, b.id.uuidString, c.id.uuidString]))
  }

  @Test
  func semanticCatalogPreviewSQLQualifiesBackingModel() throws {
    let dir = FileManager.default.temporaryDirectory
      .resolvingSymlinksInPath()
      .appendingPathComponent("arisoo-sem-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    try """
      {
        "id": "rag_document_chunk",
        "title": "RAG Chunk",
        "description": "Versioned chunk. Model: raw.docs__chunks.",
        "tenant": "shared",
        "domain": "docs",
        "classification": "public"
      }
      """.write(to: dir.appendingPathComponent("rag.json"), atomically: true, encoding: .utf8)

    let catalog = try SemanticCatalog(directory: dir)
    let entry = try #require(catalog.entries.first)
    #expect(entry.targetModel == "raw.docs__chunks")
    #expect(entry.previewSQL(catalogAlias: "lake") == "SELECT * FROM lake.raw.docs__chunks LIMIT 100;")
    #expect(entry.previewSQL(catalogAlias: "lake_principalwater", limit: 25) == "SELECT * FROM lake_principalwater.raw.docs__chunks LIMIT 25;")
  }

  @Test
  func freshnessCheckerTreatsNullZeroAndNegativeAsDisabledSLA() async throws {
    struct StaticExecutor: QueryExecutor {
      func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
        QueryTable(
          columns: [
            ColumnMeta(name: "source", type: "VARCHAR"),
            ColumnMeta(name: "max_age_minutes", type: "INTEGER"),
            ColumnMeta(name: "last_seen", type: "VARCHAR"),
            ColumnMeta(name: "age_minutes", type: "DOUBLE"),
            ColumnMeta(name: "is_stale", type: "BOOLEAN"),
          ],
          rows: [
            [.string("raw.budget__cells"), .null, .string("2026-12-01T00:00:00Z"), .double(9999), .bool(true)],
            [.string("raw.manual__csv"), .int64(0), .null, .null, .bool(true)],
            [.string("raw.archive__tbl"), .int64(-5), .null, .null, .bool(true)],
            [.string("ops.live"), .int64(30), .string("2026-12-25T12:00:00Z"), .double(120), .bool(true)],
          ],
          truncated: false,
          elapsedMs: 1
        )
      }
      func execute(_ sql: String, timeoutSeconds: Double) async throws {}
    }

    let statuses = try await FreshnessChecker.check(
      models: [],
      executor: StaticExecutor(),
      expectationsQuery: "SELECT * FROM ref.freshness_expectations"
    )
    let byName = Dictionary(uniqueKeysWithValues: statuses.map { ($0.model, $0) })
    for disabled in ["raw.budget__cells", "raw.manual__csv", "raw.archive__tbl"] {
      let st = try #require(byName[disabled])
      #expect(st.slaDisabled == true)
      #expect(st.isStale == false)
      #expect(st.maxAgeMinutes == 0)
    }
    let live = try #require(byName["ops.live"])
    #expect(live.slaDisabled == false)
    #expect(live.isStale == true)
    #expect(live.maxAgeMinutes == 30)
  }
}
