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
    #expect(MemoryNamespaceFormatter.display("homelab/arisoo/personal/general") == "homelab/arisoo")
    #expect(MemoryNamespaceFormatter.display("homelab/infra/dns/personal/general") == "homelab/infra/dns")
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
  func semanticCatalogVisibleIncludesSharedWithoutCrossTenantLeak() throws {
    let dir = FileManager.default.temporaryDirectory
      .resolvingSymlinksInPath()
      .appendingPathComponent("arisoo-sem-vis-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    try """
      [
        {"id":"rag_chunk","title":"RAG","description":"Shared public","tenant":"shared","domain":"docs","classification":"public"},
        {"id":"cashflow","title":"Cashflow","description":"Shared internal","tenant":"shared","domain":"finance","classification":"internal"},
        {"id":"nda_metric","title":"NDA","description":"Shared nda","tenant":"shared","domain":"finance","classification":"nda"},
        {"id":"pw_health","title":"PW Health","description":"PW only","tenant":"principalwater","domain":"health","classification":"internal"},
        {"id":"hf_cycle","title":"HF Cycle","description":"HF only","tenant":"happyfox","domain":"cycle","classification":"internal"},
        {"id":"override_me","title":"Shared Default","description":"Shared","tenant":"shared","domain":"health","classification":"public"},
        {"id":"override_me","title":"PW Override","description":"PW wins","tenant":"principalwater","domain":"health","classification":"internal"}
      ]
      """.write(to: dir.appendingPathComponent("defs.json"), atomically: true, encoding: .utf8)

    let catalog = try SemanticCatalog(directory: dir)
    #expect(catalog.visible(tenant: "principalwater", domain: "docs").map(\.id) == ["rag_chunk"])
    #expect(catalog.visible(tenant: "principalwater", domain: "finance").map(\.id) == ["cashflow"])
    #expect(catalog.visible(tenant: "principalwater", domain: "cycle").isEmpty)
    #expect(catalog.visible(tenant: "happyfox", domain: "health").map(\.id) == ["override_me"])
    #expect(catalog.visible(tenant: "happyfox", domain: "health").first?.tenant == "shared")
    let pwHealth = catalog.visible(tenant: "principalwater", domain: "health")
    #expect(pwHealth.map(\.id) == ["override_me", "pw_health"])
    #expect(pwHealth.first?.tenant == "principalwater")
    #expect(catalog.visible(tenant: "shared", domain: "finance").map(\.id) == ["cashflow", "nda_metric"])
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

  @Test
  func graphEnrichmentLimit220AndLowercaseSupersedes() {
    let baseID = UUID()
    let longContent = String(repeating: "Signal processing note with extra detail. ", count: 8)
    let older = MemoryEntry(
      id: baseID,
      namespace: "homelab/arisoo/personal/general",
      title: "Older",
      content: longContent,
      collection: "homelab",
      state: "retracted",
      isDream: true,
      createdAt: "2026-12-20T00:00:00Z",
      updatedAt: "2026-12-21T00:00:00Z",
      accessCount: 7
    )
    let newer = MemoryEntry(
      namespace: "homelab/arisoo",
      title: "Newer",
      content: "Updated guidance.",
      collection: "homelab",
      createdAt: "2026-12-22T00:00:00Z",
      accessCount: 2,
      supersedesID: baseID.uuidString.lowercased()
    )
    let graph = MemoryGraphBuilder.build(entries: [older, newer], limit: 220)
    #expect(graph.edges.contains { $0.kind == "supersedes" && $0.label == "supersedes" })
    let olderNode = graph.nodes.first { $0.id == baseID.uuidString }
    #expect(olderNode?.displayNamespace == "homelab/arisoo")
    #expect(olderNode?.state == "retracted")
    #expect(olderNode?.isDream == true)
    #expect(olderNode?.accessCount == 7)
    #expect(olderNode?.createdAt == "2026-12-20T00:00:00Z")
    #expect(olderNode?.updatedAt == "2026-12-21T00:00:00Z")
    #expect((olderNode?.snippet?.count ?? 0) <= 180)
    #expect(olderNode?.snippet?.hasSuffix("…") == true)

    let many = (0..<240).map { i in
      MemoryEntry(namespace: "homelab/batch", title: "N\(i)", content: "Body \(i)")
    }
    let req = MemoryGraphRequest(limit: 500)
    #expect(req.limit == 220)
    let capped = MemoryGraphBuilder.build(entries: many, limit: 500)
    #expect(capped.totalMemories == 220)
    #expect(capped.nodes.filter { $0.kind == "memory" }.count == 220)
  }

  @Test
  func graphSuppressesGhostEntityStubsForOffPageNodeTargets() {
    let source = MemoryEntry(
      namespace: "homelab/arisoo",
      title: "Source",
      content: "Links to an off-page memory node and an external project entity.",
      collection: "homelab",
      relations: [
        MemoryRelation(subject: "node:source", predicate: "extends", object: "node:offpage-hash-123"),
        MemoryRelation(subject: "node:source", predicate: "part_of", object: "project:macray"),
      ]
    )
    let graph = MemoryGraphBuilder.build(entries: [source], limit: 20)
    #expect(!graph.nodes.contains { $0.id.hasPrefix("ent:node:") })
    #expect(graph.nodes.contains { $0.id == "ent:project:macray" && $0.kind == "entity" })
    #expect(graph.edges.contains { $0.to == "ent:project:macray" && $0.label == "part_of" })
  }

  @Test
  func artesianTelemetryParsingAndEvictionRedaction() {
    let validSavings = Data(#"""
      {
        "calls": 120,
        "returned_total": 8000,
        "baseline_total": 10000,
        "saved_total": 2000,
        "last_ts": "2026-12-25T10:00:00Z",
        "by_op": {
          "memory.find": {"calls": 100, "returned_total": 7000, "baseline_total": 8500, "saved_total": 1500}
        }
      }
      """#.utf8)
    let parsed = ArtesianTelemetryReader.parseTokenSavings(data: validSavings)
    #expect(parsed.available == true)
    #expect(parsed.calls == 120)
    #expect(parsed.savedTotal == 2000)
    #expect(parsed.savingsRatio == 0.2)
    #expect(parsed.byOp["memory.find"]?.calls == 100)
    #expect(parsed.lastTs == "2026-12-25T10:00:00Z")

    let malformed = ArtesianTelemetryReader.parseTokenSavings(data: Data("{broken".utf8))
    #expect(malformed.available == false)
    #expect(malformed.calls == 0)

    let jsonl = Data(#"""
      {"ts":"2026-12-24T10:00:00Z","action":"delete","reason":"ttl expired Bearer supersecretvalue123","record_id":"0123456789abcdef0123456789abcdef","node_id":"node-12345","retrieval_strength":0.1,"content":"PRIVATE TEXT MUST NOT APPEAR"}
      {"ts":"2026-12-24T11:00:00Z","action":"archive","reason":"personal note about vlad@example.com api_key=abc123def","record_id":"fedcba9876543210","node_id":"node-99","retrieval_strength":0.4}
      {not-json}
      """#.utf8)

    let unlocked = ArtesianTelemetryReader.parseLifecycleEvents(data: jsonl, redactPrivateDetails: false)
    #expect(unlocked.available == true)
    #expect(unlocked.total == 2)
    #expect(unlocked.redacted == false)
    #expect(unlocked.byAction["delete"] == 1)
    #expect(unlocked.byAction["archive"] == 1)
    #expect(!unlocked.recent.description.contains("supersecretvalue123"))
    #expect(!unlocked.recent.description.contains("vlad@example.com"))
    #expect(!unlocked.recent.description.contains("abc123def"))
    #expect(!unlocked.recent.description.contains("PRIVATE TEXT"))
    #expect(unlocked.recent.first?.recordID == "fedcba987654…")

    let locked = ArtesianTelemetryReader.parseLifecycleEvents(data: jsonl, redactPrivateDetails: true)
    #expect(locked.redacted == true)
    #expect(locked.recent.allSatisfy { $0.recordID == nil && $0.nodeID == nil && $0.redacted })
    #expect(locked.recent.contains { $0.reason == "ttl expired" })
    #expect(locked.recent.contains { $0.reason == "redacted" })
  }

  @Test
  func sseFingerprintDetectsChangesDeterministically() {
    let fp1 = MemoryStreamFingerprint.compute(
      collections: ["homelab": 100, "bots": 20],
      tokenSavingsMtime: 1000,
      tokenSavingsSize: 512,
      evictionMtime: 900,
      evictionSize: 2048
    )
    let fp1Repeat = MemoryStreamFingerprint.compute(
      collections: ["bots": 20, "homelab": 100],
      tokenSavingsMtime: 1000,
      tokenSavingsSize: 512,
      evictionMtime: 900,
      evictionSize: 2048
    )
    let fp2 = MemoryStreamFingerprint.compute(
      collections: ["homelab": 101, "bots": 20],
      tokenSavingsMtime: 1000,
      tokenSavingsSize: 512,
      evictionMtime: 900,
      evictionSize: 2048
    )
    let fp3 = MemoryStreamFingerprint.compute(
      collections: ["homelab": 100, "bots": 20],
      tokenSavingsMtime: 1005,
      tokenSavingsSize: 512,
      evictionMtime: 900,
      evictionSize: 2048
    )
    #expect(fp1 == fp1Repeat)
    #expect(MemoryStreamFingerprint.hasChanged(previous: nil, current: fp1))
    #expect(!MemoryStreamFingerprint.hasChanged(previous: fp1, current: fp1Repeat))
    #expect(MemoryStreamFingerprint.hasChanged(previous: fp1, current: fp2))
    #expect(MemoryStreamFingerprint.hasChanged(previous: fp1, current: fp3))
  }
}
