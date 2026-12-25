import ArisooCore
import CryptoKit
import Foundation

/// Reads, searches, facets, links, and updates memory entries in Qdrant over REST
/// without third-party dependencies.
public actor QdrantMemoryStore: MemoryStoreProvider {
  private struct PointRef: Sendable {
    let collection: String
    let pointID: JSONValue
    let entry: MemoryEntry
  }

  private let baseURL: URL
  private let collections: [String]
  private let apiKeyEnv: String?
  private let apiKeyFile: String?
  private let cliCommand: String?
  private struct TierSampleCache: Sendable {
    let fetchedAt: Date
    let dreamCount: Int
    let sampleSize: Int
    let tiers: [String: Int]
  }

  private let session: URLSession
  private var cache: [UUID: PointRef] = [:]
  private var tierSampleCache: [String: TierSampleCache] = [:]

  public nonisolated var configuredCollections: [String] { collections }

  public init(
    baseURL: URL,
    collections: [String],
    apiKeyEnv: String? = nil,
    apiKeyFile: String? = nil,
    cliCommand: String? = nil,
    timeoutSeconds: TimeInterval = 5
  ) {
    self.baseURL = baseURL
    self.collections = collections
    self.apiKeyEnv = apiKeyEnv
    self.apiKeyFile = apiKeyFile
    self.cliCommand = cliCommand
    let cfg = URLSessionConfiguration.ephemeral
    cfg.timeoutIntervalForRequest = timeoutSeconds
    cfg.timeoutIntervalForResource = timeoutSeconds * 2
    self.session = URLSession(configuration: cfg)
  }

  public func search(
    namespace: String?,
    query: String,
    archived: Bool
  ) async throws -> [MemoryEntry] {
    let page = try await self.query(MemoryQuery(
      namespace: namespace,
      state: archived ? "archived" : "active",
      query: query,
      sort: "namespace",
      limit: 250,
      offset: 0
    ))
    return page.items
  }

  public func query(_ filter: MemoryQuery) async throws -> MemorySearchPage {
    guard filter.query.utf8.count <= 1024, filter.namespace?.utf8.count ?? 0 <= 256 else {
      throw ArisooError.invalidData("Memory search limit exceeded.")
    }
    let apiKey = resolveAPIKey()
    let targetCols = resolvedCollections(filter.collections)
    let wantTrim = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
    let perColFetch = max(filter.limit + filter.offset + 20, 80)
    var collected: [MemoryEntry] = []
    var totalEstimate = 0
    var usedTextFallback = false

    for collection in targetCols {
      let qFilter = Self.buildQdrantFilter(
        namespace: filter.namespace,
        tag: filter.tag,
        recordKind: filter.recordKind,
        state: filter.state,
        textQuery: wantTrim.isEmpty ? nil : wantTrim
      )
      let points: [JSONValue]
      do {
        points = try await scrollMemoryPoints(
          collection: collection,
          filter: qFilter,
          limit: min(perColFetch, 250),
          apiKey: apiKey
        )
        if wantTrim.isEmpty {
          totalEstimate += (try? await countMemoryPoints(
            collection: collection, filter: qFilter, apiKey: apiKey
          )) ?? points.count
        }
      } catch {
        // Fallback when Qdrant rejects match.text (missing text index) or complex filter.
        guard !wantTrim.isEmpty else { throw error }
        usedTextFallback = true
        let baseFilter = Self.buildQdrantFilter(
          namespace: filter.namespace,
          tag: filter.tag,
          recordKind: filter.recordKind,
          state: filter.state,
          textQuery: nil
        )
        points = try await scrollMemoryPoints(
          collection: collection,
          filter: baseFilter,
          limit: 250,
          apiKey: apiKey
        )
      }

      for point in points {
        guard let (entry, rawID) = decodePoint(point, collection: collection) else { continue }
        if usedTextFallback || !wantTrim.isEmpty {
          let hit = ([entry.title, entry.content, entry.namespace] + entry.tags).contains {
            $0.localizedCaseInsensitiveContains(wantTrim)
          }
          if !wantTrim.isEmpty && !hit && !usedTextFallback {
            // Qdrant full-text matched normalized tokens; keep it!
          } else if !wantTrim.isEmpty && usedTextFallback && !hit {
            continue
          }
        }
        cache[entry.id] = PointRef(collection: collection, pointID: rawID, entry: entry)
        collected.append(entry)
      }
    }

    switch filter.sort {
    case "used":
      collected.sort { ($0.accessCount ?? 0, $0.title) > ($1.accessCount ?? 0, $1.title) }
    case "namespace":
      collected.sort { ($0.namespace, $0.title) < ($1.namespace, $1.title) }
    default:
      collected.sort { ($0.createdAt ?? "", $0.title) > ($1.createdAt ?? "", $1.title) }
    }

    let finalTotal = wantTrim.isEmpty ? max(totalEstimate, collected.count) : collected.count
    let slice = Array(collected.dropFirst(filter.offset).prefix(filter.limit))
    return MemorySearchPage(
      items: slice,
      total: finalTotal,
      hasMore: filter.offset + slice.count < collected.count
        || (wantTrim.isEmpty && filter.offset + slice.count < finalTotal),
      collections: targetCols
    )
  }

  public func facets(collections requested: [String]?) async throws -> MemoryFacets {
    let apiKey = resolveAPIKey()
    let targetCols = resolvedCollections(requested)
    let baseFilter = Self.buildQdrantFilter(
      namespace: nil, tag: nil, recordKind: nil, state: "all", textQuery: nil
    )
    var total = 0
    var colBuckets: [MemoryFacetBucket] = []
    var nsMap: [String: Int] = [:]
    var tagMap: [String: Int] = [:]
    var kindMap: [String: Int] = [:]
    var stateMap: [String: Int] = [:]

    for col in targetCols {
      let c = (try? await countMemoryPoints(collection: col, filter: baseFilter, apiKey: apiKey)) ?? 0
      total += c
      colBuckets.append(MemoryFacetBucket(value: col, count: c))

      if let nsHits = try? await facet(col, key: "namespace_path", limit: 120, filter: baseFilter, apiKey: apiKey) {
        for (v, n) in nsHits { nsMap[v, default: 0] += n }
      }
      if let tagHits = try? await facet(col, key: "tags", limit: 80, filter: baseFilter, apiKey: apiKey) {
        for (v, n) in tagHits { tagMap[v, default: 0] += n }
      }
      if let rkHits = try? await facet(col, key: "record_kind", limit: 20, filter: baseFilter, apiKey: apiKey) {
        for (v, n) in rkHits { kindMap[v, default: 0] += n }
      }
      if let stHits = try? await facet(col, key: "state", limit: 10, filter: baseFilter, apiKey: apiKey) {
        for (v, n) in stHits { stateMap[v.lowercased(), default: 0] += n }
      }
    }

    // Fallback when Qdrant lacks keyword facet index on a collection.
    if nsMap.isEmpty && total > 0 {
      for col in targetCols {
        let pts = (try? await scrollMemoryPoints(
          collection: col, filter: baseFilter, limit: 250, apiKey: apiKey
        )) ?? []
        for p in pts {
          guard let (e, _) = decodePoint(p, collection: col) else { continue }
          nsMap[e.namespace, default: 0] += 1
          stateMap[e.archived ? "archived" : "active", default: 0] += 1
          if let rk = e.recordKind, !rk.isEmpty { kindMap[rk, default: 0] += 1 }
          for t in e.tags { tagMap[t, default: 0] += 1 }
        }
      }
    }

    func toBuckets(_ map: [String: Int], limit: Int = 80) -> [MemoryFacetBucket] {
      map.map { MemoryFacetBucket(value: $0.key, count: $0.value) }
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0.value < $1.value }
        .prefix(limit)
        .map { $0 }
    }

    return MemoryFacets(
      total: total,
      collections: colBuckets.sorted { $0.value < $1.value },
      namespaces: toBuckets(nsMap, limit: 120).map {
        MemoryFacetBucket(
          value: $0.value, count: $0.count,
          displayValue: MemoryNamespaceFormatter.display($0.value)
        )
      },
      tags: toBuckets(tagMap, limit: 60),
      recordKinds: toBuckets(kindMap, limit: 20),
      states: toBuckets(stateMap, limit: 10)
    )
  }

  public func getItem(
    id: UUID,
    collection: String?,
    allowedCollections: [String]?
  ) async throws -> MemoryDetail {
    let allowed = resolvedCollections(allowedCollections)
    guard let ref = try await resolvePoint(id: id, preferredCollection: collection, allowed: allowed) else {
      throw ArisooError.notFound("Memory entry not found.")
    }
    let scopeCols = [ref.collection]
    let page = try? await query(MemoryQuery(
      collections: scopeCols, namespace: ref.entry.namespace, state: "all", limit: 60
    ))
    let neighbors = MemoryGraphBuilder.neighbors(for: ref.entry, among: page?.items ?? [ref.entry])
    return MemoryDetail(entry: ref.entry, neighbors: neighbors)
  }

  public func create(_ req: MemoryCreateRequest) async throws -> MemoryEntry {
    let content = req.content.trimmingCharacters(in: .whitespacesAndNewlines)
    let ns = req.namespace.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !content.isEmpty, content.utf8.count <= 16_384, !ns.isEmpty, ns.utf8.count <= 256 else {
      throw ArisooError.invalidData("Memory namespace and content are required.")
    }
    guard let collection = req.collection.flatMap({ collections.contains($0) ? $0 : nil })
      ?? collections.first
    else {
      throw ArisooError.invalidConfig("No writable memory collection is configured.")
    }
    let title = (req.title?.trimmingCharacters(in: .whitespacesAndNewlines))
      .flatMap { $0.isEmpty ? nil : $0 }
      ?? Self.deriveTitle(from: content, fallback: collection)

    if let cli = cliCommand, !cli.isEmpty {
      let id = try runCLIStore(
        cli: cli, namespace: ns, title: title, content: content,
        tags: req.tags, recordKind: req.recordKind, evidenceRef: req.evidenceRef
      )
      let entry = MemoryEntry(
        id: id ?? UUID(),
        namespace: ns,
        title: title,
        content: content,
        evidenceRef: req.evidenceRef,
        revision: UUID(),
        archived: false,
        collection: collection,
        tags: req.tags,
        recordKind: req.recordKind ?? "record",
        tier: req.tier ?? "long_term",
        createdAt: Date.now.ISO8601Format(),
        accessCount: 0
      )
      cache[entry.id] = PointRef(collection: collection, pointID: .string(entry.id.uuidString), entry: entry)
      return entry
    }

    let id = UUID()
    let nowISO = Date.now.ISO8601Format()
    var payload: [String: JSONValue] = [
      "entity_kind": .string("memory"),
      "namespace_path": .string(ns),
      "project": .string(ns),
      "title": .string(title),
      "content": .string(content),
      "state": .string("active"),
      "archived": .bool(false),
      "tags": .array(req.tags.map(JSONValue.string)),
      "record_kind": .string(req.recordKind ?? "record"),
      "tier": .string(req.tier ?? "long_term"),
      "created_at": .string(nowISO),
      "access_count": .integer(0),
      "relations": .array([]),
    ]
    if let ev = req.evidenceRef, !ev.isEmpty {
      payload["evidence_ref"] = .string(ev)
    }
    let body = JSONValue.object([
      "points": .array([
        .object([
          "id": .string(id.uuidString.lowercased()),
          "vector": .object([:]),
          "payload": .object(payload),
        ]),
      ]),
    ])
    try await sendJSON(
      method: "PUT",
      path: "collections/\(encodePath(collection))/points?wait=true",
      body: body,
      apiKey: resolveAPIKey(),
      errorPrefix: "Qdrant memory upsert failed"
    )
    let entry = MemoryEntry(
      id: id,
      namespace: ns,
      title: title,
      content: content,
      evidenceRef: req.evidenceRef,
      revision: Self.uuid(for: "rev:\(id.uuidString):\(content)"),
      archived: false,
      collection: collection,
      tags: req.tags,
      recordKind: req.recordKind ?? "record",
      tier: req.tier ?? "long_term",
      createdAt: nowISO,
      accessCount: 0
    )
    cache[entry.id] = PointRef(
      collection: collection,
      pointID: .string(id.uuidString.lowercased()),
      entry: entry
    )
    return entry
  }

  public func revise(
    id: UUID,
    revision: UUID,
    content: String?,
    archive: Bool
  ) async throws -> MemoryEntry {
    try await reviseExtended(
      MemoryReviseRequest(id: id, revision: revision, content: content, archive: archive),
      allowedCollections: nil
    )
  }

  public func reviseExtended(
    _ req: MemoryReviseRequest,
    allowedCollections: [String]?
  ) async throws -> MemoryEntry {
    if let content = req.content {
      guard content.utf8.count <= 16_384 else {
        throw ArisooError.invalidData("Memory revision is too large.")
      }
      if req.archive == false, content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        throw ArisooError.invalidData("Memory revision cannot be empty.")
      }
    }
    let allowed = resolvedCollections(allowedCollections)
    guard let ref = try await resolvePoint(id: req.id, preferredCollection: req.collection, allowed: allowed) else {
      throw ArisooError.notFound("Memory entry not found. Reload and retry.")
    }
    if let rev = req.revision, ref.entry.revision != rev {
      throw ArisooError.invalidData("Memory entry changed. Reload and retry.")
    }

    var updated = ref.entry
    var payloadSet: [String: JSONValue] = [:]
    if let archive = req.archive {
      updated.archived = archive
      payloadSet["state"] = .string(archive ? "archived" : "active")
      payloadSet["archived"] = .bool(archive)
    }
    if let content = req.content {
      updated.content = content
      payloadSet["content"] = .string(content)
    }
    if let title = req.title {
      updated.title = title
      payloadSet["title"] = .string(title)
    }
    if let ns = req.namespace, !ns.isEmpty {
      updated.namespace = ns
      payloadSet["namespace_path"] = .string(ns)
    }
    if let tags = req.tags {
      updated.tags = tags
      payloadSet["tags"] = .array(tags.map(JSONValue.string))
    }
    if let rk = req.recordKind {
      updated.recordKind = rk
      payloadSet["record_kind"] = .string(rk)
    }
    if let ev = req.evidenceRef {
      updated.evidenceRef = ev.isEmpty ? nil : ev
      payloadSet["evidence_ref"] = ev.isEmpty ? .null : .string(ev)
    }
    guard !payloadSet.isEmpty else { return updated }

    let body = JSONValue.object([
      "payload": .object(payloadSet),
      "points": .array([ref.pointID]),
    ])
    try await sendJSON(
      method: "POST",
      path: "collections/\(encodePath(ref.collection))/points/payload",
      body: body,
      apiKey: resolveAPIKey(),
      errorPrefix: "Qdrant payload update failed"
    )
    updated.revision = UUID()
    cache[updated.id] = PointRef(collection: ref.collection, pointID: ref.pointID, entry: updated)
    return updated
  }

  public func link(
    _ req: MemoryLinkRequest,
    allowedCollections: [String]?
  ) async throws -> MemoryEntry {
    let allowed = resolvedCollections(allowedCollections)
    guard let ref = try await resolvePoint(id: req.id, preferredCollection: req.collection, allowed: allowed) else {
      throw ArisooError.notFound("Memory entry not found.")
    }
    var updated = ref.entry
    let rel = MemoryRelation(
      subject: req.subject ?? updated.title,
      predicate: req.predicate,
      object: req.object,
      targetID: req.targetID
    )
    if req.remove {
      updated.relations.removeAll { $0.predicate == rel.predicate && $0.object == rel.object }
      if req.predicate == "supersedes", updated.supersedesID == (req.targetID ?? req.object) {
        updated.supersedesID = nil
      }
    } else {
      if !updated.relations.contains(rel) { updated.relations.append(rel) }
      if req.predicate == "supersedes" {
        updated.supersedesID = req.targetID ?? req.object
      }
    }

    var payloadSet: [String: JSONValue] = [
      "relations": .array(updated.relations.map { r in
        var obj: [String: JSONValue] = [
          "subject": .string(r.subject),
          "predicate": .string(r.predicate),
          "object": .string(r.object),
        ]
        if let tid = r.targetID { obj["source_node_id"] = .string(tid) }
        return .object(obj)
      }),
    ]
    if req.predicate == "supersedes" {
      payloadSet["supersedes_id"] = updated.supersedesID.map(JSONValue.string) ?? .null
    }
    try await sendJSON(
      method: "POST",
      path: "collections/\(encodePath(ref.collection))/points/payload",
      body: .object(["payload": .object(payloadSet), "points": .array([ref.pointID])]),
      apiKey: resolveAPIKey(),
      errorPrefix: "Qdrant relation update failed"
    )
    updated.revision = UUID()
    cache[updated.id] = PointRef(collection: ref.collection, pointID: ref.pointID, entry: updated)
    return updated
  }

  public func graph(_ req: MemoryGraphRequest) async throws -> MemoryGraph {
    let page = try await query(MemoryQuery(
      collections: req.collections,
      namespace: req.namespace,
      state: "all",
      query: req.query,
      limit: req.limit,
      offset: 0
    ))
    return MemoryGraphBuilder.build(
      entries: page.items,
      focusID: req.focusID,
      focusHops: req.focusHops,
      includeSharedTags: req.includeSharedTags,
      includeClusters: req.includeClusters,
      limit: req.limit
    )
  }

  public func telemetry(collections requested: [String]?) async throws -> MemoryStoreTelemetry {
    let apiKey = resolveAPIKey()
    let targetCols = resolvedCollections(requested).sorted()
    let allFilter = JSONValue.object([:])
    var colCounts: [String: Int] = [:]
    var totalPoints = 0
    var stateMap: [String: Int] = [:]
    var recordKindMap: [String: Int] = [:]
    var entityKindMap: [String: Int] = [:]
    var scopeMap: [String: Int] = [:]
    var dreamSampled = 0
    var sampleSize = 0
    var tiersSampled: [String: Int] = [:]

    // Only call /facet on indexed payload fields (never `tier`).
    for col in targetCols {
      let count = (try? await countMemoryPoints(collection: col, filter: allFilter, apiKey: apiKey)) ?? 0
      colCounts[col] = count
      totalPoints += count

      if let hits = try? await facet(col, key: "state", limit: 16, filter: allFilter, apiKey: apiKey) {
        for (v, n) in hits { stateMap[v.lowercased(), default: 0] += n }
      }
      if let hits = try? await facet(col, key: "record_kind", limit: 24, filter: allFilter, apiKey: apiKey) {
        for (v, n) in hits { recordKindMap[v, default: 0] += n }
      }
      if let hits = try? await facet(col, key: "entity_kind", limit: 16, filter: allFilter, apiKey: apiKey) {
        for (v, n) in hits { entityKindMap[v, default: 0] += n }
      }
      if let hits = try? await facet(col, key: "scope", limit: 24, filter: allFilter, apiKey: apiKey) {
        for (v, n) in hits { scopeMap[v, default: 0] += n }
      }

      let sample = await sampleTierAndDream(collection: col, apiKey: apiKey)
      dreamSampled += sample.dreamCount
      sampleSize += sample.sampleSize
      for (tier, n) in sample.tiers {
        tiersSampled[tier, default: 0] += n
      }
    }

    func toBuckets(_ map: [String: Int]) -> [MemoryFacetBucket] {
      map.map { MemoryFacetBucket(value: $0.key, count: $0.value) }
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0.value < $1.value }
    }

    return MemoryStoreTelemetry(
      collections: targetCols,
      collectionCounts: colCounts,
      totalPoints: totalPoints,
      facets: MemoryTelemetryFacets(
        state: toBuckets(stateMap),
        recordKind: toBuckets(recordKindMap),
        entityKind: toBuckets(entityKindMap),
        scope: toBuckets(scopeMap)
      ),
      summary: MemoryTelemetrySummary(
        active: stateMap["active", default: 0],
        archived: stateMap["archived", default: 0],
        retracted: stateMap["retracted", default: 0],
        dreamSampled: dreamSampled,
        sampleSize: sampleSize,
        tiersSampled: tiersSampled
      )
    )
  }

  public func streamCollectionCounts(collections requested: [String]?) async throws -> [String: Int] {
    let apiKey = resolveAPIKey()
    let targetCols = resolvedCollections(requested).sorted()
    let allFilter = JSONValue.object([:])
    var counts: [String: Int] = [:]
    for col in targetCols {
      counts[col] = (try? await countMemoryPoints(collection: col, filter: allFilter, apiKey: apiKey)) ?? 0
    }
    return counts
  }

  private func sampleTierAndDream(collection: String, apiKey: String?) async -> TierSampleCache {
    let now = Date()
    if let cached = tierSampleCache[collection], now.timeIntervalSince(cached.fetchedAt) < 30 {
      return cached
    }
    let body = JSONValue.object([
      "limit": .integer(200),
      "with_payload": .array([
        .string("tier"), .string("is_dream"), .string("tags"), .string("metadata"),
      ]),
      "with_vector": .bool(false),
      "filter": .object([
        "must": .array([
          .object(["key": .string("entity_kind"), "match": .object(["value": .string("memory")])]),
        ]),
      ]),
    ])
    var tiers: [String: Int] = [:]
    var dreams = 0
    var sampled = 0
    if let data = try? await sendJSON(
      method: "POST",
      path: "collections/\(encodePath(collection))/points/scroll",
      body: body,
      apiKey: apiKey,
      errorPrefix: "Qdrant sample scroll failed for '\(collection)'"
    ),
    let decoded = try? JSONDecoder().decode(JSONValue.self, from: data),
    let points = decoded.objectValue?["result"]?.objectValue?["points"]?.arrayValue
    {
      sampled = points.count
      for point in points {
        guard let payload = point.objectValue?["payload"]?.objectValue else { continue }
        let tier = payload["tier"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let tier, !tier.isEmpty { tiers[tier, default: 0] += 1 }
        let meta = payload["metadata"]?.objectValue
        let tags = payload["tags"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let isDream = payload["is_dream"]?.boolValue == true
          || meta?["is_dream"]?.boolValue == true
          || tier?.lowercased() == "dream"
          || tags.contains { $0.lowercased() == "dream" }
        if isDream { dreams += 1 }
      }
    }
    let entry = TierSampleCache(fetchedAt: now, dreamCount: dreams, sampleSize: sampled, tiers: tiers)
    tierSampleCache[collection] = entry
    return entry
  }

  // MARK: - Helpers

  private func resolvedCollections(_ requested: [String]?) -> [String] {
    guard let requested else { return collections }
    return collections.filter { requested.contains($0) }
  }

  private func resolvePoint(
    id: UUID,
    preferredCollection: String?,
    allowed: [String]
  ) async throws -> PointRef? {
    if let hit = cache[id], allowed.contains(hit.collection) {
      return hit
    }
    let searchOrder: [String]
    if let preferredCollection, allowed.contains(preferredCollection) {
      searchOrder = [preferredCollection] + allowed.filter { $0 != preferredCollection }
    } else {
      searchOrder = allowed
    }
    let apiKey = resolveAPIKey()
    let idStr = id.uuidString.lowercased()
    for col in searchOrder {
      let body = JSONValue.object([
        "ids": .array([.string(idStr)]),
        "with_payload": .bool(true),
        "with_vector": .bool(false),
      ])
      guard let data = try? await sendJSON(
        method: "POST",
        path: "collections/\(encodePath(col))/points",
        body: body,
        apiKey: apiKey,
        errorPrefix: "Qdrant point lookup failed"
      ),
      let decoded = try? JSONDecoder().decode(JSONValue.self, from: data),
      let first = decoded.objectValue?["result"]?.arrayValue?.first,
      let (entry, rawID) = decodePoint(first, collection: col)
      else { continue }
      let ref = PointRef(collection: col, pointID: rawID, entry: entry)
      cache[entry.id] = ref
      return ref
    }
    return nil
  }

  private static func buildQdrantFilter(
    namespace: String?,
    tag: String?,
    recordKind: String?,
    state: String,
    textQuery: String?
  ) -> JSONValue {
    var must: [JSONValue] = [
      .object(["key": .string("entity_kind"), "match": .object(["value": .string("memory")])]),
    ]
    var mustNot: [JSONValue] = []
    switch state.lowercased() {
    case "archived":
      must.append(.object(["key": .string("state"), "match": .object(["value": .string("archived")])]))
    case "active":
      mustNot.append(.object(["key": .string("state"), "match": .object(["value": .string("archived")])]))
    default:
      break
    }
    if let namespace, !namespace.isEmpty {
      must.append(.object([
        "key": .string("namespace_path"),
        "match": .object(["value": .string(namespace)]),
      ]))
    }
    if let tag, !tag.isEmpty {
      must.append(.object([
        "key": .string("tags"),
        "match": .object(["value": .string(tag)]),
      ]))
    }
    if let recordKind, !recordKind.isEmpty {
      must.append(.object([
        "key": .string("record_kind"),
        "match": .object(["value": .string(recordKind)]),
      ]))
    }
    if let textQuery, !textQuery.isEmpty {
      must.append(.object([
        "key": .string("content"),
        "match": .object(["text": .string(textQuery)]),
      ]))
    }
    var obj: [String: JSONValue] = ["must": .array(must)]
    if !mustNot.isEmpty { obj["must_not"] = .array(mustNot) }
    return .object(obj)
  }

  private func scrollMemoryPoints(
    collection: String,
    filter: JSONValue,
    limit: Int,
    apiKey: String?
  ) async throws -> [JSONValue] {
    let body = JSONValue.object([
      "limit": .integer(Int64(limit)),
      "with_payload": .bool(true),
      "with_vector": .bool(false),
      "filter": filter,
    ])
    let data = try await sendJSON(
      method: "POST",
      path: "collections/\(encodePath(collection))/points/scroll",
      body: body,
      apiKey: apiKey,
      errorPrefix: "Qdrant scroll failed for '\(collection)'"
    )
    let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
    return decoded.objectValue?["result"]?.objectValue?["points"]?.arrayValue ?? []
  }

  private func countMemoryPoints(
    collection: String,
    filter: JSONValue,
    apiKey: String?
  ) async throws -> Int {
    let body = JSONValue.object(["filter": filter, "exact": .bool(true)])
    let data = try await sendJSON(
      method: "POST",
      path: "collections/\(encodePath(collection))/points/count",
      body: body,
      apiKey: apiKey,
      errorPrefix: "Qdrant count failed for '\(collection)'"
    )
    let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
    return decoded.objectValue?["result"]?.objectValue?["count"]?.intValue ?? 0
  }

  private func facet(
    _ collection: String,
    key: String,
    limit: Int,
    filter: JSONValue,
    apiKey: String?
  ) async throws -> [(String, Int)] {
    let body = JSONValue.object([
      "key": .string(key),
      "limit": .integer(Int64(limit)),
      "filter": filter,
    ])
    let data = try await sendJSON(
      method: "POST",
      path: "collections/\(encodePath(collection))/facet",
      body: body,
      apiKey: apiKey,
      errorPrefix: "Qdrant facet failed for '\(collection)'"
    )
    let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
    let hits = decoded.objectValue?["result"]?.objectValue?["hits"]?.arrayValue ?? []
    return hits.compactMap { hit in
      guard let obj = hit.objectValue,
        let v = obj["value"]?.stringValue,
        let c = obj["count"]?.intValue
      else { return nil }
      return (v, c)
    }
  }

  private func decodePoint(_ point: JSONValue, collection: String) -> (MemoryEntry, JSONValue)? {
    guard case .object(let obj) = point,
      let rawID = obj["id"],
      case .object(let payload) = obj["payload"]
    else { return nil }
    let content = payload["content"]?.stringValue ?? ""
    let ns = payload["namespace_path"]?.stringValue
      ?? payload["project"]?.stringValue
      ?? collection
    let rawState = payload["state"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let isArchived = rawState == "archived" || payload["archived"]?.boolValue == true
    let state = (rawState?.isEmpty == false ? rawState : nil) ?? (isArchived ? "archived" : "active")
    let metaObj = payload["metadata"]?.objectValue
    let title = payload["title"]?.stringValue
      ?? metaObj?["title"]?.stringValue
      ?? Self.deriveTitle(from: content, fallback: collection)
    let id = Self.uuid(for: Self.idString(rawID))
    let digestSource = payload["point_digest"]?.stringValue ?? Self.idString(rawID) + ":" + content
    let revision = Self.uuid(for: "rev:" + digestSource)
    let evidence = payload["evidence_ref"]?.stringValue
      ?? metaObj?["evidence_ref"]?.stringValue
      ?? payload["source"]?.stringValue
    let tags = payload["tags"]?.arrayValue?.compactMap(\.stringValue) ?? []
    let recordKind = payload["record_kind"]?.stringValue
    let tier = payload["tier"]?.stringValue
    let scope = payload["scope"]?.stringValue
    let isDream = payload["is_dream"]?.boolValue == true
      || metaObj?["is_dream"]?.boolValue == true
      || tier?.lowercased() == "dream"
      || tags.contains { $0.lowercased() == "dream" }
    let createdAt = payload["created_at"]?.stringValue ?? payload["timestamp"]?.stringValue
    let updatedAt = payload["updated_at"]?.stringValue
      ?? metaObj?["updated_at"]?.stringValue
      ?? payload["last_access"]?.stringValue
    let accessCount = payload["access_count"]?.intValue
    let nodeID = payload["node_id"]?.stringValue ?? payload["source_node_id"]?.stringValue
    let supersedesID = payload["supersedes_id"]?.stringValue
    let relations: [MemoryRelation] = (payload["relations"]?.arrayValue ?? []).compactMap { item in
      guard let ro = item.objectValue,
        let pred = ro["predicate"]?.stringValue,
        let objVal = ro["object"]?.stringValue
      else { return nil }
      return MemoryRelation(
        subject: ro["subject"]?.stringValue ?? title,
        predicate: pred,
        object: objVal,
        targetID: ro["source_node_id"]?.stringValue ?? ro["target_id"]?.stringValue
      )
    }
    let entry = MemoryEntry(
      id: id,
      namespace: ns,
      title: title,
      content: content,
      evidenceRef: evidence,
      revision: revision,
      archived: isArchived,
      collection: collection,
      tags: tags,
      recordKind: recordKind,
      tier: tier,
      scope: scope,
      state: state,
      isDream: isDream,
      createdAt: createdAt,
      updatedAt: updatedAt,
      accessCount: accessCount,
      nodeID: nodeID,
      supersedesID: supersedesID,
      relations: relations
    )
    return (entry, rawID)
  }

  private func runCLIStore(
    cli: String,
    namespace: String,
    title: String,
    content: String,
    tags: [String],
    recordKind: String?,
    evidenceRef: String?
  ) throws -> UUID? {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: cli)
    var args = ["memory", "store", "--project", namespace, "--title", title]
    for tag in tags where !tag.isEmpty {
      args += ["--tag", tag]
    }
    if let recordKind, !recordKind.isEmpty {
      args += ["--concept-type", recordKind]
    }
    if let evidenceRef, !evidenceRef.isEmpty {
      args += ["--source", evidenceRef]
    }
    let defaultCfg = ("~/.config/artesian/artesian.toml" as NSString).expandingTildeInPath
    if FileManager.default.fileExists(atPath: defaultCfg) {
      args += ["--config", defaultCfg]
    }
    args.append(content)
    proc.arguments = args
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardOutput = outPipe
    proc.standardError = errPipe
    try proc.run()
    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else {
      let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
      throw ArisooError.executionFailed(msg.isEmpty ? "Memory CLI store failed." : msg)
    }
    let text = String(decoding: outData, as: UTF8.self)
    if let json = try? JSONDecoder().decode(JSONValue.self, from: outData),
      let idStr = json.objectValue?["id"]?.stringValue,
      let uuid = UUID(uuidString: idStr)
    {
      return uuid
    }
    return text.split(whereSeparator: { $0.isWhitespace || $0 == "\"" || $0 == "'" })
      .compactMap { UUID(uuidString: String($0)) }.first
  }

  @discardableResult
  private func sendJSON(
    method: String,
    path: String,
    body: JSONValue,
    apiKey: String?,
    errorPrefix: String
  ) async throws -> Data {
    guard let url = URL(string: path, relativeTo: baseURL.appending(path: "")) else {
      throw ArisooError.invalidConfig("Invalid Qdrant endpoint URL.")
    }
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let apiKey, !apiKey.isEmpty {
      request.setValue(apiKey, forHTTPHeaderField: "api-key")
    }
    request.httpBody = try JSONEncoder().encode(body)
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
      let code = (response as? HTTPURLResponse)?.statusCode ?? 0
      throw ArisooError.executionFailed("\(errorPrefix) (HTTP \(code)).")
    }
    return data
  }

  private func encodePath(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
  }

  private func resolveAPIKey() -> String? {
    if let env = apiKeyEnv, let value = ProcessInfo.processInfo.environment[env], !value.isEmpty {
      return value
    }
    guard let apiKeyFile else { return nil }
    let expanded = apiKeyFile.hasPrefix("~/")
      ? (apiKeyFile as NSString).expandingTildeInPath
      : apiKeyFile
    guard let text = try? String(contentsOfFile: expanded, encoding: .utf8) else { return nil }
    let keyName = apiKeyEnv ?? "QDRANT__SERVICE__API_KEY"
    for rawLine in text.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.isEmpty || line.hasPrefix("#") { continue }
      let stripped = line.hasPrefix("export ") ? String(line.dropFirst(7)) : line
      guard let eq = stripped.firstIndex(of: "=") else { continue }
      let name = stripped[..<eq].trimmingCharacters(in: .whitespaces)
      guard name == keyName else { continue }
      var value = stripped[stripped.index(after: eq)...].trimmingCharacters(in: .whitespaces)
      if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
        value = String(value.dropFirst().dropLast())
      } else if value.hasPrefix("'"), value.hasSuffix("'"), value.count >= 2 {
        value = String(value.dropFirst().dropLast())
      }
      return value.isEmpty ? nil : value
    }
    return nil
  }

  private static func deriveTitle(from content: String, fallback: String) -> String {
    let first = content
      .split(whereSeparator: \.isNewline)
      .first?
      .trimmingCharacters(in: .whitespaces) ?? ""
    guard !first.isEmpty else { return fallback }
    return first.count > 88 ? String(first.prefix(87)) + "..." : first
  }

  private static func idString(_ value: JSONValue) -> String {
    switch value {
    case .string(let s): s
    case .integer(let i): String(i)
    case .number(let d): String(d)
    default: String(describing: value)
    }
  }

  private static func uuid(for raw: String) -> UUID {
    if let parsed = UUID(uuidString: raw) { return parsed }
    let bytes = Array(SHA256.hash(data: Data(raw.utf8)).prefix(16))
    return UUID(uuid: (
      bytes[0], bytes[1], bytes[2], bytes[3],
      bytes[4], bytes[5], (bytes[6] & 0x0F) | 0x50, bytes[7],
      (bytes[8] & 0x3F) | 0x80, bytes[9], bytes[10], bytes[11],
      bytes[12], bytes[13], bytes[14], bytes[15]
    ))
  }
}
