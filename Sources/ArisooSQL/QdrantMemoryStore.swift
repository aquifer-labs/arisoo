import ArisooCore
import Foundation

/// Reads, searches, facets, and builds graphs over memory entries in Qdrant over REST
/// (strictly read-only against Qdrant). Mutations route through the configured Artesian CLI;
/// direct `PUT /points` and `POST /points/payload` calls are disabled.
public actor QdrantMemoryStore: MemoryStoreProvider {
  private struct CacheKey: Hashable, Sendable {
    let collection: String
    let id: UUID
  }

  private struct PointRef: Sendable {
    let collection: String
    let pointID: JSONValue
    let rawGenerationID: String
    let rawProject: String?
    let entry: MemoryEntry
  }

  private let baseURL: URL
  private let collections: [String]
  private let apiKeyEnv: String?
  private let apiKeyFile: String?
  private let cliCommand: String?
  private let urlPolicy: WorkItemURLValidator.Policy
  private struct TierSampleCache: Sendable {
    let fetchedAt: Date
    let dreamCount: Int
    let sampleSize: Int
    let tiers: [String: Int]
  }

  private struct WorkItemsCacheKey: Hashable, Sendable {
    let collections: [String]
    let project: String?
    let namespace: String?
    let owner: String?
    let provider: String?
    let state: String?
    let status: String?
    let includeSessions: Bool
    let query: String
    let cursor: String?
    let limit: Int
    let maxScanPages: Int
  }

  public static let defaultCacheTTL: TimeInterval = ArisooConstants.defaultCacheTTL
  public static let defaultSWRFreshTTL: TimeInterval = 30
  public static let defaultSWRStaleTTL: TimeInterval = 600

  private struct SWREntry<Value: Sendable>: Sendable {
    let fetchedAt: Date
    let value: Value
  }

  private struct MemoryGraphCacheKey: Hashable, Sendable {
    let collections: [String]
    let namespace: String?
    let query: String
    let focusID: UUID?
    let focusHops: Int
    let includeSharedTags: Bool
    let includeClusters: Bool?
    let limit: Int
  }

  private let session: URLSession
  private var cache: [CacheKey: PointRef] = [:]
  private var tierSampleCache: [String: TierSampleCache] = [:]
  private let cacheTTL: TimeInterval
  private let swrFreshTTL: TimeInterval
  private let swrStaleTTL: TimeInterval
  private var cacheGeneration: UInt64 = 0
  private var telemetrySWR: [String: SWREntry<MemoryStoreTelemetry>] = [:]
  private var facetsSWR: [String: SWREntry<MemoryFacets>] = [:]
  private struct WorkItemScanCacheKey: Hashable, Sendable {
    let collections: [String]
    let project: String?
    let maxPages: Int
  }

  private struct WorkItemScanSnapshot: Sendable {
    let records: [WorkItemRecordProjection]
    let nextCursor: String?
    let incomplete: Bool
    let windowStartColIndex: Int
    let windowStartOffset: JSONValue?
  }

  private var workItemsSWR: [WorkItemsCacheKey: SWREntry<WorkItemListResponse>] = [:]
  private var workItemScanSWR: [WorkItemScanCacheKey: SWREntry<WorkItemScanSnapshot>] = [:]
  private var memoryGraphSWR: [MemoryGraphCacheKey: SWREntry<MemoryGraph>] = [:]
  private var inFlightTelemetryRefresh: [String: Task<Void, Never>] = [:]
  private var inFlightFacetsRefresh: [String: Task<Void, Never>] = [:]
  private var inFlightWorkItemsRefresh: [WorkItemsCacheKey: Task<Void, Never>] = [:]
  private var inFlightMemoryGraphRefresh: [MemoryGraphCacheKey: Task<Void, Never>] = [:]
  private let workItemsCache: TTLMemoryCache<WorkItemsCacheKey, WorkItemListResponse>
  private let communitiesCache: TTLMemoryCache<String, [MemoryCommunityReport]>

  public nonisolated var configuredCollections: [String] { collections }
  public nonisolated var supportsLinkAndRetract: Bool { false }

  public init(
    baseURL: URL,
    collections: [String],
    apiKeyEnv: String? = nil,
    apiKeyFile: String? = nil,
    cliCommand: String? = nil,
    allowedOrigins: [String] = [],
    allowLoopbackHTTP: Bool = false,
    timeoutSeconds: TimeInterval = 20,
    cacheTTL: TimeInterval = QdrantMemoryStore.defaultCacheTTL,
    swrFreshTTL: TimeInterval = QdrantMemoryStore.defaultSWRFreshTTL,
    swrStaleTTL: TimeInterval = QdrantMemoryStore.defaultSWRStaleTTL,
    session: URLSession? = nil
  ) {
    self.baseURL = baseURL
    self.collections = collections
    self.apiKeyEnv = apiKeyEnv
    self.apiKeyFile = apiKeyFile
    self.cliCommand = cliCommand
    self.cacheTTL = cacheTTL
    self.swrFreshTTL = max(0, swrFreshTTL)
    self.swrStaleTTL = max(self.swrFreshTTL, swrStaleTTL)
    self.workItemsCache = TTLMemoryCache(ttl: cacheTTL)
    self.communitiesCache = TTLMemoryCache(ttl: cacheTTL)
    self.urlPolicy = WorkItemURLValidator.Policy(
      allowedOrigins: allowedOrigins,
      allowLoopbackHTTP: allowLoopbackHTTP
    )
    if let session {
      self.session = session
    } else {
      let cfg = URLSessionConfiguration.ephemeral
      cfg.timeoutIntervalForRequest = timeoutSeconds
      cfg.timeoutIntervalForResource = timeoutSeconds * 2
      self.session = URLSession(configuration: cfg)
    }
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
    let wantState = filter.state.lowercased()
    let wantTier = filter.tier?.trimmingCharacters(in: .whitespacesAndNewlines)
    let hasTierFilter = (wantTier?.isEmpty == false)
    let tierValues = Self.tierMatchValues(for: wantTier)
    let perColFetch = hasTierFilter ? max(filter.limit + filter.offset + 50, 500) : max(filter.limit + filter.offset + 20, 80)

    struct ColQueryResult: Sendable {
      let collection: String
      let points: [JSONValue]
      let totalEstimate: Int
      let usedTextFallback: Bool
    }

    let results: [ColQueryResult] = try await withThrowingTaskGroup(
      of: ColQueryResult.self
    ) { group in
      for collection in targetCols {
        group.addTask { [self] in
          let qFilter = Self.buildQdrantFilter(
            namespace: filter.namespace,
            tag: filter.tag,
            recordKind: filter.recordKind,
            state: filter.state,
            textQuery: wantTrim.isEmpty ? nil : wantTrim,
            tierValues: tierValues
          )
          var points: [JSONValue] = []
          var colTotal = 0
          var fallback = false
          do {
            async let scrolled = self.scrollMemoryPoints(
              collection: collection,
              filter: qFilter,
              limit: perColFetch,
              apiKey: apiKey
            )
            if wantTrim.isEmpty {
              async let counted = self.countMemoryPoints(
                collection: collection, filter: qFilter, apiKey: apiKey
              )
              points = try await scrolled
              colTotal = try await counted
            } else {
              points = try await scrolled
            }
          } catch {
            // Fallback when Qdrant rejects match.text (missing text index) or complex tier filter.
            guard !wantTrim.isEmpty || hasTierFilter else { throw error }
            fallback = !wantTrim.isEmpty
            let baseFilter = Self.buildQdrantFilter(
              namespace: filter.namespace,
              tag: filter.tag,
              recordKind: filter.recordKind,
              state: filter.state,
              textQuery: nil,
              tierValues: nil
            )
            points = try await self.scrollMemoryPoints(
              collection: collection,
              filter: baseFilter,
              limit: max(perColFetch, 1000),
              apiKey: apiKey
            )
          }
          return ColQueryResult(
            collection: collection, points: points, totalEstimate: colTotal, usedTextFallback: fallback
          )
        }
      }
      var out: [ColQueryResult] = []
      for try await r in group { out.append(r) }
      return out
    }

    var collected: [MemoryEntry] = []
    var totalEstimate = 0
    for r in results {
      totalEstimate += r.totalEstimate
      for point in r.points {
        guard let (entry, rawID, rawGenID, rawProject) = decodePoint(point, collection: r.collection) else { continue }
        let entryState = (entry.state ?? (entry.archived ? "archived" : "active")).lowercased()
        switch wantState {
        case "active":
          if entry.archived || entryState == "archived" || entryState == "retracted" { continue }
        case "archived":
          if !entry.archived && entryState != "archived" { continue }
        case "retracted":
          if entryState != "retracted" { continue }
        default:
          break
        }
        if !FileMemoryStore.matchesTier(
          wantTier, tier: entry.tier, trustTier: entry.trustTier,
          okfTier: entry.okfTier, isDream: entry.isDream
        ) {
          continue
        }
        if r.usedTextFallback || !wantTrim.isEmpty {
          let hit = ([entry.title, entry.content, entry.namespace] + entry.tags).contains {
            $0.localizedCaseInsensitiveContains(wantTrim)
          }
          if !wantTrim.isEmpty && r.usedTextFallback && !hit {
            continue
          }
        }
        cache[CacheKey(collection: r.collection, id: entry.id)] = PointRef(
          collection: r.collection, pointID: rawID, rawGenerationID: rawGenID, rawProject: rawProject, entry: entry
        )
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

    let finalTotal = (wantTrim.isEmpty && !hasTierFilter) ? max(totalEstimate, collected.count) : collected.count
    let slice = Array(collected.dropFirst(filter.offset).prefix(filter.limit))
    return MemorySearchPage(
      items: slice,
      total: finalTotal,
      hasMore: filter.offset + slice.count < collected.count
        || (wantTrim.isEmpty && !hasTierFilter && filter.offset + slice.count < finalTotal),
      collections: targetCols
    )
  }

  private struct CollectionFacetsSnapshot: Sendable {
    let collection: String
    let count: Int
    let nsHits: [(String, Int)]
    let tagHits: [(String, Int)]
    let rkHits: [(String, Int)]
    let stHits: [(String, Int)]
  }

  private enum FacetsTaskResult: Sendable {
    case count(Int)
    case facet(String, [(String, Int)])
  }

  public func facets(collections requested: [String]?) async throws -> MemoryFacets {
    let targetCols = resolvedCollections(requested).sorted()
    let cacheKey = targetCols.joined(separator: "\u{1F}")
    let now = Date()
    if let entry = facetsSWR[cacheKey] {
      let age = now.timeIntervalSince(entry.fetchedAt)
      if age < swrFreshTTL {
        return entry.value
      }
      if age < swrStaleTTL {
        scheduleFacetsRefresh(cacheKey: cacheKey, targetCols: targetCols)
        return entry.value
      }
    }
    let gen = cacheGeneration
    let result = try await fetchFacets(targetCols: targetCols)
    if gen == cacheGeneration {
      facetsSWR[cacheKey] = SWREntry(fetchedAt: Date(), value: result)
    }
    return result
  }

  private func scheduleFacetsRefresh(cacheKey: String, targetCols: [String]) {
    guard inFlightFacetsRefresh[cacheKey] == nil else { return }
    let gen = cacheGeneration
    inFlightFacetsRefresh[cacheKey] = Task { [weak self] in
      guard let self else { return }
      if let refreshed = try? await self.fetchFacets(targetCols: targetCols) {
        await self.storeFacetsRefresh(cacheKey: cacheKey, value: refreshed, expectedGeneration: gen)
      } else {
        await self.clearFacetsInFlight(cacheKey: cacheKey, expectedGeneration: gen)
      }
    }
  }

  private func storeFacetsRefresh(cacheKey: String, value: MemoryFacets, expectedGeneration: UInt64) {
    guard expectedGeneration == cacheGeneration else { return }
    facetsSWR[cacheKey] = SWREntry(fetchedAt: Date(), value: value)
    inFlightFacetsRefresh.removeValue(forKey: cacheKey)
  }

  private func clearFacetsInFlight(cacheKey: String, expectedGeneration: UInt64) {
    guard expectedGeneration == cacheGeneration else { return }
    inFlightFacetsRefresh.removeValue(forKey: cacheKey)
  }

  private func fetchFacets(targetCols: [String]) async throws -> MemoryFacets {
    let apiKey = resolveAPIKey()
    let baseFilter = Self.buildQdrantFilter(
      namespace: nil, tag: nil, recordKind: nil, state: "all", textQuery: nil
    )

    let snapshots: [CollectionFacetsSnapshot] = try await withThrowingTaskGroup(
      of: CollectionFacetsSnapshot.self
    ) { group in
      for col in targetCols {
        group.addTask { [self] in
          var count = 0
          var nsHits: [(String, Int)] = []
          var tagHits: [(String, Int)] = []
          var rkHits: [(String, Int)] = []
          var stHits: [(String, Int)] = []
          try await withThrowingTaskGroup(of: FacetsTaskResult.self) { inner in
            inner.addTask {
              .count(try await self.countMemoryPoints(collection: col, filter: baseFilter, apiKey: apiKey))
            }
            for (key, limit) in [("namespace_path", 120), ("tags", 80), ("record_kind", 20), ("state", 10)] {
              inner.addTask {
                .facet(key, try await self.facet(col, key: key, limit: limit, filter: baseFilter, apiKey: apiKey))
              }
            }
            for try await res in inner {
              switch res {
              case .count(let c): count = c
              case .facet("namespace_path", let h): nsHits = h
              case .facet("tags", let h): tagHits = h
              case .facet("record_kind", let h): rkHits = h
              case .facet("state", let h): stHits = h
              case .facet: break
              }
            }
          }
          return CollectionFacetsSnapshot(
            collection: col, count: count, nsHits: nsHits, tagHits: tagHits, rkHits: rkHits, stHits: stHits
          )
        }
      }
      var out: [CollectionFacetsSnapshot] = []
      for try await snap in group { out.append(snap) }
      return out
    }

    var total = 0
    var colBuckets: [MemoryFacetBucket] = []
    var nsMap: [String: Int] = [:]
    var tagMap: [String: Int] = [:]
    var kindMap: [String: Int] = [:]
    var stateMap: [String: Int] = [:]

    for snap in snapshots {
      total += snap.count
      colBuckets.append(MemoryFacetBucket(value: snap.collection, count: snap.count))
      for (v, n) in snap.nsHits { nsMap[v, default: 0] += n }
      for (v, n) in snap.tagHits { tagMap[v, default: 0] += n }
      for (v, n) in snap.rkHits { kindMap[v, default: 0] += n }
      for (v, n) in snap.stHits { stateMap[v.lowercased(), default: 0] += n }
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
    guard let rawCol = req.collection?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawCol.isEmpty
    else {
      throw ArisooError.invalidConfig("Memory collection is required.")
    }
    guard collections.contains(rawCol) else {
      throw ArisooError.securityViolation("Memory collection '\(rawCol)' is not permitted.")
    }
    let collection = rawCol
    let title = (req.title?.trimmingCharacters(in: .whitespacesAndNewlines))
      .flatMap { $0.isEmpty ? nil : $0 }
      ?? Self.deriveTitle(from: content, fallback: collection)

    guard let cli = cliCommand, !cli.isEmpty else {
      throw ArisooError.securityViolation(
        "Direct Qdrant writes are disabled. Configure cli_command to route writes through Artesian."
      )
    }
    let receipt = try runCLIStore(
      cli: cli,
      collection: collection,
      namespace: ns,
      title: title,
      content: content,
      tags: req.tags,
      recordKind: req.recordKind,
      evidenceRef: req.evidenceRef
    )
    let resolvedRawID = receipt.id?.trimmingCharacters(in: .whitespacesAndNewlines)
    let idSource = (resolvedRawID?.isEmpty == false ? resolvedRawID! : UUID().uuidString.lowercased())
    let cachedNodeID = receipt.nodeID.map(Self.normalizeNodeID) ?? resolvedRawID
    let entryID = Self.uuid(for: idSource)
    let entry = MemoryEntry(
      id: entryID,
      namespace: ns,
      title: title,
      content: content,
      evidenceRef: req.evidenceRef,
      revision: Self.uuid(for: "rev:\(idSource):\(content)"),
      archived: false,
      collection: collection,
      tags: req.tags,
      recordKind: req.recordKind ?? "record",
      tier: req.tier ?? "long_term",
      createdAt: Date.now.ISO8601Format(),
      accessCount: 0,
      nodeID: cachedNodeID
    )
    cache[CacheKey(collection: collection, id: entry.id)] = PointRef(
      collection: collection, pointID: .string(idSource), rawGenerationID: idSource, rawProject: nil, entry: entry
    )
    invalidateTTLCaches()
    clearSWRCaches()
    tierSampleCache.removeValue(forKey: collection)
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
    if req.archive != nil {
      throw ArisooError.securityViolation(
        "Direct archive/retract mutations via Qdrant are disabled until Artesian journal-backed CAS is enabled."
      )
    }
    let allowed = resolvedCollections(allowedCollections)
    if let col = req.collection, !col.isEmpty, !allowed.contains(col) {
      throw ArisooError.securityViolation("Memory collection '\(col)' is not permitted.")
    }
    guard let ref = try await resolvePoint(id: req.id, preferredCollection: req.collection, allowed: allowed) else {
      throw ArisooError.notFound("Memory entry not found. Reload and retry.")
    }
    if let rev = req.revision, ref.entry.revision != rev {
      throw ArisooError.invalidData("Memory entry changed. Reload and retry.")
    }
    guard let cli = cliCommand, !cli.isEmpty else {
      throw ArisooError.securityViolation(
        "Direct Qdrant writes are disabled. Configure cli_command to route revisions through Artesian."
      )
    }
    guard let content = req.content else {
      throw ArisooError.securityViolation(
        "Metadata-only direct Qdrant payload updates are disabled; supply full content to revise via Artesian."
      )
    }
    // When revising a freshly-stored cached entry (rawProject == nil), read the ground-truth
    // `node_id` and expanded `project` (e.g. `.../personal/general`) from Qdrant once.
    var liveNodeID: String?
    var liveProject: String?
    if ref.rawProject == nil {
      let lookup = await fetchPointRevisionMeta(collection: ref.collection, pointID: ref.pointID)
      liveNodeID = lookup.nodeID
      liveProject = lookup.project
    }
    let nodeID = Self.normalizeNodeID(liveNodeID ?? ref.entry.nodeID ?? Self.idString(ref.pointID))
    let storedProject = liveProject ?? ref.rawProject
    let project: String
    if let reqNS = req.namespace, !reqNS.isEmpty, reqNS != ref.entry.namespace {
      project = reqNS
    } else {
      project = storedProject ?? req.namespace ?? ref.entry.namespace
    }
    let expected = ref.rawGenerationID
    let returnedGenID = try runCLIRevise(
      cli: cli,
      collection: ref.collection,
      nodeID: nodeID,
      expected: expected,
      content: content,
      namespace: project
    )
    var updated = ref.entry
    updated.content = content
    updated.nodeID = nodeID
    if let title = req.title { updated.title = title }
    if let ns = req.namespace, !ns.isEmpty { updated.namespace = ns }
    if let tags = req.tags { updated.tags = tags }
    if let rk = req.recordKind { updated.recordKind = rk }
    if let ev = req.evidenceRef { updated.evidenceRef = ev.isEmpty ? nil : ev }
    let nextGenID = (returnedGenID?.isEmpty == false ? returnedGenID! : expected)
    updated.revision = Self.uuid(for: "rev:\(nodeID):\(nextGenID):\(content)")
    cache[CacheKey(collection: ref.collection, id: updated.id)] = PointRef(
      collection: ref.collection, pointID: ref.pointID, rawGenerationID: nextGenID, rawProject: storedProject, entry: updated
    )
    invalidateTTLCaches()
    clearSWRCaches()
    tierSampleCache.removeValue(forKey: ref.collection)
    return updated
  }

  public func link(
    _ req: MemoryLinkRequest,
    allowedCollections: [String]?
  ) async throws -> MemoryEntry {
    throw ArisooError.securityViolation(
      "Memory link mutations are disabled on read-only Qdrant until Artesian journal-backed CAS is enabled."
    )
  }

  public func retract(
    id: UUID,
    collection: String?,
    allowedCollections: [String]?
  ) async throws -> MemoryEntry {
    throw ArisooError.securityViolation(
      "Memory retract mutations are disabled on read-only Qdrant until Artesian journal-backed CAS is enabled."
    )
  }

  public func graph(_ req: MemoryGraphRequest) async throws -> MemoryGraph {
    let targetCols = resolvedCollections(req.collections).sorted()
    let cacheKey = MemoryGraphCacheKey(
      collections: targetCols,
      namespace: req.namespace,
      query: req.query,
      focusID: req.focusID,
      focusHops: req.focusHops,
      includeSharedTags: req.includeSharedTags,
      includeClusters: req.includeClusters,
      limit: req.limit
    )
    let now = Date()
    if let entry = memoryGraphSWR[cacheKey] {
      let age = now.timeIntervalSince(entry.fetchedAt)
      if age < swrFreshTTL {
        return entry.value
      }
      if age < swrStaleTTL {
        scheduleMemoryGraphRefresh(cacheKey: cacheKey, req: req)
        return entry.value
      }
    }
    let gen = cacheGeneration
    let result = try await fetchMemoryGraph(req)
    if gen == cacheGeneration {
      memoryGraphSWR[cacheKey] = SWREntry(fetchedAt: Date(), value: result)
    }
    return result
  }

  private func fetchMemoryGraph(_ req: MemoryGraphRequest) async throws -> MemoryGraph {
    let page = try await query(MemoryQuery(
      collections: req.collections,
      namespace: req.namespace,
      state: "active",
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

  private func scheduleMemoryGraphRefresh(cacheKey: MemoryGraphCacheKey, req: MemoryGraphRequest) {
    guard inFlightMemoryGraphRefresh[cacheKey] == nil else { return }
    let gen = cacheGeneration
    inFlightMemoryGraphRefresh[cacheKey] = Task { [weak self] in
      guard let self else { return }
      if let refreshed = try? await self.fetchMemoryGraph(req) {
        await self.storeMemoryGraphRefresh(cacheKey: cacheKey, value: refreshed, expectedGeneration: gen)
      } else {
        await self.clearMemoryGraphInFlight(cacheKey: cacheKey, expectedGeneration: gen)
      }
    }
  }

  private func storeMemoryGraphRefresh(
    cacheKey: MemoryGraphCacheKey, value: MemoryGraph, expectedGeneration: UInt64
  ) {
    guard expectedGeneration == cacheGeneration else { return }
    memoryGraphSWR[cacheKey] = SWREntry(fetchedAt: Date(), value: value)
    inFlightMemoryGraphRefresh.removeValue(forKey: cacheKey)
  }

  private func clearMemoryGraphInFlight(cacheKey: MemoryGraphCacheKey, expectedGeneration: UInt64) {
    guard expectedGeneration == cacheGeneration else { return }
    inFlightMemoryGraphRefresh.removeValue(forKey: cacheKey)
  }

  public nonisolated func invalidateTTLCaches() {
    workItemsCache.removeAll()
    communitiesCache.removeAll()
  }

  private func clearSWRCaches() {
    cacheGeneration &+= 1
    telemetrySWR.removeAll()
    facetsSWR.removeAll()
    workItemsSWR.removeAll()
    workItemScanSWR.removeAll()
    memoryGraphSWR.removeAll()
    for task in inFlightTelemetryRefresh.values { task.cancel() }
    inFlightTelemetryRefresh.removeAll()
    for task in inFlightFacetsRefresh.values { task.cancel() }
    inFlightFacetsRefresh.removeAll()
    for task in inFlightWorkItemsRefresh.values { task.cancel() }
    inFlightWorkItemsRefresh.removeAll()
    for task in inFlightMemoryGraphRefresh.values { task.cancel() }
    inFlightMemoryGraphRefresh.removeAll()
  }

  public func invalidateCaches() async {
    invalidateTTLCaches()
    clearSWRCaches()
    tierSampleCache.removeAll()
  }

  /// Concurrently pre-warms facets, telemetry, workItems, and default memoryGraph SWR caches on startup.
  public func warmCaches() async {
    async let f: MemoryFacets? = try? facets(collections: nil)
    async let t: MemoryStoreTelemetry? = try? telemetry(collections: nil)
    async let w: WorkItemListResponse? = try? workItems(WorkItemQuery(collections: nil))
    async let g: MemoryGraph? = try? graph(MemoryGraphRequest(collections: nil, limit: 120))
    _ = await (f, t, w, g)
  }

  private struct CollectionTelemetrySnapshot: Sendable {
    let collection: String
    let count: Int
    let stateHits: [(String, Int)]
    let recordKindHits: [(String, Int)]
    let entityKindHits: [(String, Int)]
    let scopeHits: [(String, Int)]
    let sample: TierSampleCache
  }

  private enum TelemetryTaskResult: Sendable {
    case count(Int)
    case facet(String, [(String, Int)])
    case sample(TierSampleCache)
  }

  public func telemetry(collections requested: [String]?) async throws -> MemoryStoreTelemetry {
    let targetCols = resolvedCollections(requested).sorted()
    let cacheKey = targetCols.joined(separator: "\u{1F}")
    let now = Date()
    if let entry = telemetrySWR[cacheKey] {
      let age = now.timeIntervalSince(entry.fetchedAt)
      if age < swrFreshTTL {
        return entry.value
      }
      if age < swrStaleTTL {
        scheduleTelemetryRefresh(cacheKey: cacheKey, targetCols: targetCols)
        return entry.value
      }
    }
    let gen = cacheGeneration
    let result = try await fetchTelemetry(targetCols: targetCols, now: now)
    if gen == cacheGeneration {
      telemetrySWR[cacheKey] = SWREntry(fetchedAt: Date(), value: result)
    }
    return result
  }

  private func scheduleTelemetryRefresh(cacheKey: String, targetCols: [String]) {
    guard inFlightTelemetryRefresh[cacheKey] == nil else { return }
    let gen = cacheGeneration
    inFlightTelemetryRefresh[cacheKey] = Task { [weak self] in
      guard let self else { return }
      if let refreshed = try? await self.fetchTelemetry(targetCols: targetCols, now: Date()) {
        await self.storeTelemetryRefresh(cacheKey: cacheKey, value: refreshed, expectedGeneration: gen)
      } else {
        await self.clearTelemetryInFlight(cacheKey: cacheKey, expectedGeneration: gen)
      }
    }
  }

  private func storeTelemetryRefresh(
    cacheKey: String, value: MemoryStoreTelemetry, expectedGeneration: UInt64
  ) {
    guard expectedGeneration == cacheGeneration else { return }
    telemetrySWR[cacheKey] = SWREntry(fetchedAt: Date(), value: value)
    inFlightTelemetryRefresh.removeValue(forKey: cacheKey)
  }

  private func clearTelemetryInFlight(cacheKey: String, expectedGeneration: UInt64) {
    guard expectedGeneration == cacheGeneration else { return }
    inFlightTelemetryRefresh.removeValue(forKey: cacheKey)
  }

  private func fetchTelemetry(targetCols: [String], now: Date) async throws -> MemoryStoreTelemetry {
    let apiKey = resolveAPIKey()
    let baseFilter = Self.buildQdrantFilter(
      namespace: nil, tag: nil, recordKind: nil, state: "all", textQuery: nil
    )

    // Parallelize per-collection and per-facet Qdrant HTTP requests via structured TaskGroups.
    let snapshots: [CollectionTelemetrySnapshot] = try await withThrowingTaskGroup(
      of: CollectionTelemetrySnapshot.self
    ) { group in
      for col in targetCols {
        let cachedSample = tierSampleCache[col]
        group.addTask { [self] in
          var count = 0
          var stateHits: [(String, Int)] = []
          var recordKindHits: [(String, Int)] = []
          var entityKindHits: [(String, Int)] = []
          var scopeHits: [(String, Int)] = []
          var sample = cachedSample ?? TierSampleCache(
            fetchedAt: now, dreamCount: 0, sampleSize: 0, tiers: [:]
          )

          try await withThrowingTaskGroup(of: TelemetryTaskResult.self) { inner in
            inner.addTask {
              .count(try await self.countMemoryPoints(collection: col, filter: baseFilter, apiKey: apiKey))
            }
            for key in ["state", "record_kind", "entity_kind", "scope"] {
              let limit = key == "record_kind" || key == "scope" ? 24 : 16
              inner.addTask {
                .facet(
                  key,
                  try await self.facet(col, key: key, limit: limit, filter: baseFilter, apiKey: apiKey)
                )
              }
            }
            let needSample = cachedSample.map { now.timeIntervalSince($0.fetchedAt) >= 30 } ?? true
            if needSample {
              inner.addTask {
                .sample(await self.fetchTierAndDreamSample(collection: col, apiKey: apiKey, now: now))
              }
            }
            for try await res in inner {
              switch res {
              case .count(let c):
                count = c
              case .facet("state", let hits):
                stateHits = hits
              case .facet("record_kind", let hits):
                recordKindHits = hits
              case .facet("entity_kind", let hits):
                entityKindHits = hits
              case .facet("scope", let hits):
                scopeHits = hits
              case .facet:
                break
              case .sample(let s):
                sample = s
              }
            }
          }

          return CollectionTelemetrySnapshot(
            collection: col,
            count: count,
            stateHits: stateHits,
            recordKindHits: recordKindHits,
            entityKindHits: entityKindHits,
            scopeHits: scopeHits,
            sample: sample
          )
        }
      }

      var out: [CollectionTelemetrySnapshot] = []
      for try await snap in group {
        out.append(snap)
      }
      return out
    }

    var colCounts: [String: Int] = [:]
    var totalPoints = 0
    var stateMap: [String: Int] = [:]
    var recordKindMap: [String: Int] = [:]
    var entityKindMap: [String: Int] = [:]
    var scopeMap: [String: Int] = [:]
    var dreamSampled = 0
    var sampleSize = 0
    var tiersSampled: [String: Int] = [:]

    for snap in snapshots {
      tierSampleCache[snap.collection] = snap.sample
      colCounts[snap.collection] = snap.count
      totalPoints += snap.count
      for (v, n) in snap.stateHits { stateMap[v.lowercased(), default: 0] += n }
      for (v, n) in snap.recordKindHits { recordKindMap[v, default: 0] += n }
      for (v, n) in snap.entityKindHits { entityKindMap[v, default: 0] += n }
      for (v, n) in snap.scopeHits { scopeMap[v, default: 0] += n }
      dreamSampled += snap.sample.dreamCount
      sampleSize += snap.sample.sampleSize
      for (tier, n) in snap.sample.tiers { tiersSampled[tier, default: 0] += n }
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
    let baseFilter = Self.buildQdrantFilter(
      namespace: nil, tag: nil, recordKind: nil, state: "all", textQuery: nil
    )
    var counts: [String: Int] = [:]
    for col in targetCols {
      counts[col] = try await countMemoryPoints(collection: col, filter: baseFilter, apiKey: apiKey)
    }
    return counts
  }

  // MARK: - TASK-04 Read-Only Work-Item Queries (ZERO Qdrant writes!)

  static func buildWorkItemScanFilter(project: String?) -> JSONValue {
    var must: [JSONValue] = [
      .object([
        "should": .array([
          .object([
            "key": .string("entity_kind"),
            "match": .object(["any": .array([.string("memory"), .string("okf_concept"), .string("work_item")])]),
          ]),
          .object(["is_empty": .object(["key": .string("entity_kind")])]),
        ]),
      ]),
      // Indexed pre-filter: avoid scanning plain memories with no work-item metadata or task refs.
      .object([
        "should": .array([
          .object([
            "key": .string("entity_kind"),
            "match": .object(["value": .string("work_item")]),
          ]),
          .object([
            "must_not": .array([.object(["is_empty": .object(["key": .string("task_id")])])]),
          ]),
          .object([
            "must_not": .array([.object(["is_empty": .object(["key": .string("task_refs")])])]),
          ]),
        ]),
      ]),
    ]
    let mustNot: [JSONValue] = [
      .object([
        "key": .string("entity_kind"),
        "match": .object(["any": .array([
          .string("control"),
          .string("compat"),
          .string("pending_op"),
          .string("evidence_chunk"),
          .string("artesian.compat"),
          .string("artesian.compat.v1"),
          .string("artesian.control"),
          .string("artesian.control.v1"),
        ])]),
      ]),
      .object([
        "key": .string("kind"),
        "match": .object(["any": .array([
          .string("artesian.compat"),
          .string("artesian.compat.v1"),
          .string("artesian.control"),
          .string("artesian.control.v1"),
          .string("control"),
          .string("compat"),
          .string("pending_op"),
          .string("evidence_chunk"),
        ])]),
      ]),
      .object([
        "key": .string("metadata.kind"),
        "match": .object(["any": .array([
          .string("artesian.compat"),
          .string("artesian.compat.v1"),
          .string("artesian.control"),
          .string("artesian.control.v1"),
          .string("control"),
          .string("compat"),
        ])]),
      ]),
      .object([
        "key": .string("state"),
        "match": .object(["any": .array([.string("retracted"), .string("staged")])]),
      ]),
      .object([
        "key": .string("metadata.artesian_revision_phase"),
        "match": .object(["value": .string("staged")]),
      ]),
      .object([
        "key": .string("metadata.artesian.revision.phase"),
        "match": .object(["value": .string("staged")]),
      ]),
      .object(["key": .string("id"), "match": .object(["value": .string("__artesian_compat")])]),
      .object(["key": .string("node_id"), "match": .object(["value": .string("__artesian_compat")])]),
    ]
    if let project, !project.isEmpty {
      var scopeMatches: [JSONValue] = [
        .object(["key": .string("namespace_path"), "match": .object(["value": .string(project)])]),
        .object(["key": .string("resolved_scope"), "match": .object(["value": .string(project)])]),
        .object(["key": .string("metadata.resolved_scope"), "match": .object(["value": .string(project)])]),
        .object(["key": .string("project"), "match": .object(["value": .string(project)])]),
      ]
      if let slash = project.firstIndex(of: "/") {
        let ownerPart = String(project[..<slash])
        let projPart = String(project[project.index(after: slash)...])
        if !ownerPart.isEmpty, !projPart.isEmpty {
          scopeMatches.append(.object(["must": .array([
            .object(["key": .string("user_id"), "match": .object(["value": .string(ownerPart)])]),
            .object(["key": .string("project"), "match": .object(["value": .string(projPart)])]),
          ])]))
          scopeMatches.append(.object(["must": .array([
            .object(["key": .string("metadata.owner"), "match": .object(["value": .string(ownerPart)])]),
            .object(["key": .string("project"), "match": .object(["value": .string(projPart)])]),
          ])]))
          scopeMatches.append(.object(["must": .array([
            .object(["key": .string("owner"), "match": .object(["value": .string(ownerPart)])]),
            .object(["key": .string("project"), "match": .object(["value": .string(projPart)])]),
          ])]))
          scopeMatches.append(.object(["must": .array([
            .object(["key": .string("user_id"), "match": .object(["value": .string(ownerPart)])]),
            .object(["key": .string("namespace_path"), "match": .object(["value": .string(projPart)])]),
          ])]))
          scopeMatches.append(.object(["must": .array([
            .object(["key": .string("metadata.owner"), "match": .object(["value": .string(ownerPart)])]),
            .object(["key": .string("namespace_path"), "match": .object(["value": .string(projPart)])]),
          ])]))
        }
      }
      must.append(.object(["should": .array(scopeMatches)]))
    }
    return .object(["must": .array(must), "must_not": .array(mustNot)])
  }

  private func scanWorkItemRecords(
    collections targetCols: [String],
    project: String?,
    cursor: String?,
    maxPages: Int,
    bypassCache: Bool = false
  ) async throws -> (
    records: [WorkItemRecordProjection],
    nextCursor: String?,
    incomplete: Bool,
    windowStart: (colIndex: Int, offset: JSONValue?)
  ) {
    let apiKey = resolveAPIKey()
    let sortedCols = targetCols.sorted()
    guard !sortedCols.isEmpty else { return ([], nil, false, (0, nil)) }

    let canUseScanCache = (cursor == nil || cursor?.isEmpty == true)
    let scanCacheKey = WorkItemScanCacheKey(collections: sortedCols, project: project, maxPages: maxPages)
    if canUseScanCache, !bypassCache, let cached = workItemScanSWR[scanCacheKey] {
      let age = Date().timeIntervalSince(cached.fetchedAt)
      if age < swrStaleTTL {
        let s = cached.value
        return (s.records, s.nextCursor, s.incomplete, (s.windowStartColIndex, s.windowStartOffset))
      }
    }
    let gen = cacheGeneration
    let start = WorkItemCursorCodec.decode(cursor)
    let startColIndex = max(0, start?.colIndex ?? 0)
    let startOffset = start?.offset
    var colIndex = startColIndex
    var nextOffset = startOffset
    var pagesUsed = 0
    var records: [WorkItemRecordProjection] = []
    let filter = Self.buildWorkItemScanFilter(project: project)

    while colIndex < sortedCols.count {
      let col = sortedCols[colIndex]
      var seenOffsets = Set<String>()
      var finishedCol = false
      while pagesUsed < maxPages {
        pagesUsed += 1
        var reqObj: [String: JSONValue] = [
          "limit": .integer(250),
          "with_payload": .bool(true),
          "with_vector": .bool(false),
          "filter": filter,
        ]
        if let nextOffset, nextOffset != .null {
          reqObj["offset"] = nextOffset
        }
        let data = try await sendJSON(
          method: "POST",
          path: "collections/\(encodePath(col))/points/scroll",
          body: .object(reqObj),
          apiKey: apiKey,
          errorPrefix: "Qdrant work-item scroll failed for '\(col)'"
        )
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        let resultObj = decoded.objectValue?["result"]?.objectValue
        let points = resultObj?["points"]?.arrayValue ?? []
        for point in points {
          if let rec = WorkItemRecordProjection.decode(from: point, collection: col) {
            records.append(rec)
          }
        }
        guard let pageCursor = resultObj?["next_page_offset"], pageCursor != .null else {
          finishedCol = true
          nextOffset = nil
          break
        }
        let cKey = Self.idString(pageCursor)
        guard seenOffsets.insert(cKey).inserted else {
          finishedCol = true
          nextOffset = nil
          break
        }
        nextOffset = pageCursor
      }
      if finishedCol {
        colIndex += 1
      } else {
        // Page budget reached mid-scan: return resume cursor + incomplete: true (zero silent truncation!)
        let resume = WorkItemCursorCodec.encode(WorkItemScanCursor(colIndex: colIndex, offset: nextOffset))
        if canUseScanCache, gen == cacheGeneration {
          workItemScanSWR[scanCacheKey] = SWREntry(
            fetchedAt: Date(),
            value: WorkItemScanSnapshot(
              records: records, nextCursor: resume, incomplete: true,
              windowStartColIndex: startColIndex, windowStartOffset: startOffset
            )
          )
        }
        return (records, resume, true, (startColIndex, startOffset))
      }
    }
    if canUseScanCache, gen == cacheGeneration {
      workItemScanSWR[scanCacheKey] = SWREntry(
        fetchedAt: Date(),
        value: WorkItemScanSnapshot(
          records: records, nextCursor: nil, incomplete: false,
          windowStartColIndex: startColIndex, windowStartOffset: startOffset
        )
      )
    }
    return (records, nil, false, (startColIndex, startOffset))
  }

  public func workItems(_ filter: WorkItemQuery) async throws -> WorkItemListResponse {
    let targetCols = resolvedCollections(filter.collections).sorted()
    let cacheKey = WorkItemsCacheKey(
      collections: targetCols,
      project: filter.project,
      namespace: filter.namespace,
      owner: filter.owner,
      provider: filter.provider,
      state: filter.state,
      status: filter.status,
      includeSessions: filter.includeSessions,
      query: filter.query,
      cursor: filter.cursor,
      limit: filter.limit,
      maxScanPages: filter.maxScanPages
    )
    let now = Date()
    if let entry = workItemsSWR[cacheKey] {
      let age = now.timeIntervalSince(entry.fetchedAt)
      if age < swrFreshTTL {
        return entry.value
      }
      if age < swrStaleTTL {
        scheduleWorkItemsRefresh(cacheKey: cacheKey, targetCols: targetCols, filter: filter)
        return entry.value
      }
    }
    let gen = cacheGeneration
    let result = try await fetchWorkItems(targetCols: targetCols, filter: filter)
    if gen == cacheGeneration {
      workItemsSWR[cacheKey] = SWREntry(fetchedAt: Date(), value: result)
    }
    return result
  }

  private func fetchWorkItems(
    targetCols: [String],
    filter: WorkItemQuery
  ) async throws -> WorkItemListResponse {
    let scan = try await scanWorkItemRecords(
      collections: targetCols,
      project: filter.project,
      cursor: filter.cursor,
      maxPages: filter.maxScanPages,
      bypassCache: true
    )
    return WorkItemAggregator.buildList(
      records: scan.records,
      query: filter,
      collections: targetCols,
      nextCursor: scan.nextCursor,
      incomplete: scan.incomplete,
      urlPolicy: urlPolicy,
      scanWindowStart: scan.windowStart
    )
  }

  private func scheduleWorkItemsRefresh(
    cacheKey: WorkItemsCacheKey,
    targetCols: [String],
    filter: WorkItemQuery
  ) {
    guard inFlightWorkItemsRefresh[cacheKey] == nil else { return }
    let gen = cacheGeneration
    inFlightWorkItemsRefresh[cacheKey] = Task { [weak self] in
      guard let self else { return }
      if let refreshed = try? await self.fetchWorkItems(targetCols: targetCols, filter: filter) {
        await self.storeWorkItemsRefresh(cacheKey: cacheKey, value: refreshed, expectedGeneration: gen)
      } else {
        await self.clearWorkItemsInFlight(cacheKey: cacheKey, expectedGeneration: gen)
      }
    }
  }

  private func storeWorkItemsRefresh(
    cacheKey: WorkItemsCacheKey, value: WorkItemListResponse, expectedGeneration: UInt64
  ) {
    guard expectedGeneration == cacheGeneration else { return }
    workItemsSWR[cacheKey] = SWREntry(fetchedAt: Date(), value: value)
    inFlightWorkItemsRefresh.removeValue(forKey: cacheKey)
  }

  private func clearWorkItemsInFlight(cacheKey: WorkItemsCacheKey, expectedGeneration: UInt64) {
    guard expectedGeneration == cacheGeneration else { return }
    inFlightWorkItemsRefresh.removeValue(forKey: cacheKey)
  }

  public func workItemDetail(
    taskRef: String,
    collection: String?,
    project: String?,
    allowedCollections: [String]?,
    includeLegacy: Bool,
    cursor: String?
  ) async throws -> WorkItemDetailResponse {
    var allowed = resolvedCollections(allowedCollections)
    if let col = collection, !col.isEmpty {
      guard allowed.contains(col) else {
        throw ArisooError.securityViolation("Private memory collection '\(col)' is locked or not permitted.")
      }
      allowed = [col]
    }
    let scan = try await scanWorkItemRecords(
      collections: allowed,
      project: project,
      cursor: cursor,
      maxPages: 40
    )
    return try WorkItemAggregator.buildDetail(
      records: scan.records,
      taskRef: taskRef,
      collection: collection,
      project: project,
      includeLegacy: includeLegacy,
      nextCursor: scan.nextCursor,
      incomplete: scan.incomplete,
      urlPolicy: urlPolicy
    )
  }

  public func workItemDAG(
    focusRef: String?,
    collection: String?,
    project: String?,
    allowedCollections: [String]?,
    maxDepth: Int,
    includeMemories: Bool,
    cursor: String?
  ) async throws -> WorkItemDAGResponse {
    var allowed = resolvedCollections(allowedCollections)
    if let col = collection, !col.isEmpty {
      guard allowed.contains(col) else {
        throw ArisooError.securityViolation("Private memory collection '\(col)' is locked or not permitted.")
      }
      allowed = [col]
    }
    let scan = try await scanWorkItemRecords(
      collections: allowed,
      project: project,
      cursor: cursor,
      maxPages: 40
    )
    return try WorkItemAggregator.buildDAG(
      records: scan.records,
      focusRef: focusRef,
      collection: collection,
      project: project,
      maxDepth: maxDepth,
      includeMemories: includeMemories,
      nextCursor: scan.nextCursor,
      incomplete: scan.incomplete,
      urlPolicy: urlPolicy
    )
  }

  private func fetchTierAndDreamSample(
    collection: String,
    apiKey: String?,
    now: Date
  ) async -> TierSampleCache {
    let body = JSONValue.object([
      "limit": .integer(200),
      "with_payload": .array([
        .string("tier"), .string("okf_tier"), .string("trust_tier"),
        .string("is_dream"), .string("tags"), .string("metadata"),
        .string("entity_kind"), .string("kind"), .string("node_id"),
      ]),
      "with_vector": .bool(false),
      "filter": Self.buildQdrantFilter(
        namespace: nil, tag: nil, recordKind: nil, state: "all", textQuery: nil
      ),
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
      for point in points {
        guard case .object(let obj) = point,
          let rawID = obj["id"],
          case .object(let payload) = obj["payload"],
          Self.isMemoryPlanePoint(rawID: rawID, payload: payload)
        else { continue }
        sampled += 1
        let meta = payload["metadata"]?.objectValue
        let okfTier = payload["okf_tier"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
          ?? meta?["okf_tier"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let tier = payload["tier"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trustTier = payload["trust_tier"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let bucketTier = [okfTier, tier, trustTier].compactMap { $0 }.first { !$0.isEmpty }
        if let bucketTier { tiers[bucketTier, default: 0] += 1 }
        let tags = payload["tags"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let isDream = payload["is_dream"]?.boolValue == true
          || meta?["is_dream"]?.boolValue == true
          || tier?.lowercased() == "dream"
          || okfTier?.lowercased() == "dream"
          || tags.contains { $0.lowercased() == "dream" }
        if isDream { dreams += 1 }
      }
    }
    return TierSampleCache(fetchedAt: now, dreamCount: dreams, sampleSize: sampled, tiers: tiers)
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
    if let preferredCollection, !preferredCollection.isEmpty {
      guard allowed.contains(preferredCollection) else { return nil }
      if let hit = cache[CacheKey(collection: preferredCollection, id: id)] {
        return hit
      }
    } else {
      for col in allowed {
        if let hit = cache[CacheKey(collection: col, id: id)] {
          return hit
        }
      }
    }

    let searchOrder: [String]
    if let preferredCollection, !preferredCollection.isEmpty {
      searchOrder = [preferredCollection]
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
      let (entry, rawID, rawGenID, rawProject) = decodePoint(first, collection: col)
      else { continue }
      let ref = PointRef(collection: col, pointID: rawID, rawGenerationID: rawGenID, rawProject: rawProject, entry: entry)
      cache[CacheKey(collection: col, id: entry.id)] = ref
      return ref
    }
    return nil
  }

  private func fetchPointRevisionMeta(
    collection: String,
    pointID: JSONValue
  ) async -> (nodeID: String?, project: String?) {
    let apiKey = resolveAPIKey()
    let body: JSONValue = .object([
      "ids": .array([pointID]),
      "with_payload": .bool(true),
      "with_vector": .bool(false),
    ])
    guard let data = try? await sendJSON(
      method: "POST",
      path: "collections/\(encodePath(collection))/points",
      body: body,
      apiKey: apiKey,
      errorPrefix: "Qdrant point metadata lookup failed"
    ),
      let decoded = try? JSONDecoder().decode(JSONValue.self, from: data),
      let payload = decoded.objectValue?["result"]?.arrayValue?.first?.objectValue?["payload"]?.objectValue
    else { return (nil, nil) }
    let rawNode = payload["node_id"]?.stringValue ?? payload["source_node_id"]?.stringValue
    return (rawNode.map(Self.normalizeNodeID), payload["project"]?.stringValue)
  }

  /// Includes `entity_kind` in `{"memory", "okf_concept"}` (or legacy absent `entity_kind`),
  /// while excluding `__artesian_compat`, `artesian.compat*`, `artesian.control*`, `control`, and `evidence_chunk`.
  static func isMemoryPlanePoint(rawID: JSONValue, payload: [String: JSONValue]) -> Bool {
    let rawIDStr = idString(rawID).trimmingCharacters(in: .whitespacesAndNewlines)
    if rawIDStr == "__artesian_compat" { return false }
    if payload["node_id"]?.stringValue == "__artesian_compat" { return false }
    if payload["id"]?.stringValue == "__artesian_compat" { return false }

    if WorkItemRecordProjection.isExcludedKind(payload["kind"]?.stringValue) { return false }
    if WorkItemRecordProjection.isExcludedKind(payload["metadata"]?.objectValue?["kind"]?.stringValue) {
      return false
    }

    let entityKind = payload["entity_kind"]?.stringValue?
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    if WorkItemRecordProjection.isExcludedKind(entityKind) { return false }
    if let entityKind, !entityKind.isEmpty {
      return entityKind == "memory" || entityKind == "okf_concept"
    }
    return true
  }

  static func tierMatchValues(for requested: String?) -> [String]? {
    guard let raw = requested?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
      !raw.isEmpty
    else { return nil }
    switch raw {
    case "t0", "l0":
      return [
        "t0", "T0", "t0_raw", "T0_raw", "t0_ephemeral", "T0_ephemeral",
        "t0_working", "T0_working", "l0", "l0-raw", "raw", "ephemeral", "scratch",
      ]
    case "t1", "l1":
      return [
        "t1", "T1", "t1_atom", "T1_atom", "t1_short_term", "T1_short_term",
        "t1_working", "T1_working", "l1", "l1-atom", "working", "short_term", "session",
      ]
    case "t2", "l2":
      return [
        "t2", "T2", "t2_scenario", "T2_scenario", "t2_long_term", "T2_long_term",
        "t2_episodic", "T2_episodic", "t2_semantic", "T2_semantic",
        "l2", "l2-scenario", "long_term", "episodic", "semantic", "dream",
      ]
    case "t3", "l3":
      return [
        "t3", "T3", "t3_canonical", "T3_canonical", "t3_okf", "T3_okf",
        "t3_project", "T3_project", "t3_verified", "T3_verified",
        "l3", "l3-concept", "l3-project", "l3-okf", "okf", "verified", "procedural", "canonical",
      ]
    case "t4", "l4":
      return [
        "t4", "T4", "t4_cold", "T4_cold", "t4_archived", "T4_archived",
        "t4_evicted", "T4_evicted", "l4", "archived", "cold", "evicted",
      ]
    default:
      let trimmed = requested!.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed == raw ? [raw] : [raw, trimmed]
    }
  }

  static func buildQdrantFilter(
    namespace: String?,
    tag: String?,
    recordKind: String?,
    state: String,
    textQuery: String?,
    tierValues: [String]? = nil
  ) -> JSONValue {
    var must: [JSONValue] = [
      .object([
        "should": .array([
          .object([
            "key": .string("entity_kind"),
            "match": .object(["any": .array([.string("memory"), .string("okf_concept")])]),
          ]),
          .object(["is_empty": .object(["key": .string("entity_kind")])]),
        ]),
      ]),
    ]
    var mustNot: [JSONValue] = [
      .object([
        "key": .string("entity_kind"),
        "match": .object(["any": .array([
          .string("control"),
          .string("compat"),
          .string("pending_op"),
          .string("evidence_chunk"),
          .string("artesian.compat"),
          .string("artesian.compat.v1"),
          .string("artesian.control"),
          .string("artesian.control.v1"),
        ])]),
      ]),
      .object([
        "key": .string("kind"),
        "match": .object(["any": .array([
          .string("artesian.compat"),
          .string("artesian.compat.v1"),
          .string("artesian.control"),
          .string("artesian.control.v1"),
          .string("control"),
          .string("compat"),
          .string("pending_op"),
          .string("evidence_chunk"),
        ])]),
      ]),
      .object([
        "key": .string("metadata.kind"),
        "match": .object(["any": .array([
          .string("artesian.compat"),
          .string("artesian.compat.v1"),
          .string("artesian.control"),
          .string("artesian.control.v1"),
          .string("control"),
          .string("compat"),
        ])]),
      ]),
      .object(["key": .string("id"), "match": .object(["value": .string("__artesian_compat")])]),
      .object(["key": .string("node_id"), "match": .object(["value": .string("__artesian_compat")])]),
    ]
    switch state.lowercased() {
    case "archived":
      must.append(.object(["key": .string("state"), "match": .object(["value": .string("archived")])]))
    case "retracted":
      must.append(.object(["key": .string("state"), "match": .object(["value": .string("retracted")])]))
    case "active":
      mustNot.append(.object([
        "key": .string("state"),
        "match": .object(["any": .array([.string("archived"), .string("retracted")])]),
      ]))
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
    if let tierValues, !tierValues.isEmpty {
      let arr = JSONValue.array(tierValues.map(JSONValue.string))
      must.append(.object([
        "should": .array([
          .object(["key": .string(QdrantField.okfTier), "match": .object(["any": arr])]),
          .object(["key": .string("tier"), "match": .object(["any": arr])]),
          .object(["key": .string("trust_tier"), "match": .object(["any": arr])]),
        ]),
      ]))
    }
    if let textQuery, !textQuery.isEmpty {
      must.append(.object([
        "key": .string("content"),
        "match": .object(["text": .string(textQuery)]),
      ]))
    }
    return .object(["must": .array(must), "must_not": .array(mustNot)])
  }

  private func scrollMemoryPoints(
    collection: String,
    filter: JSONValue,
    limit: Int,
    apiKey: String?
  ) async throws -> [JSONValue] {
    let target = max(1, limit)
    var collected: [JSONValue] = []
    var nextOffset: JSONValue? = nil
    var seenOffsets = Set<String>()
    let maxPages = 100

    for _ in 0..<maxPages {
      let remaining = target - collected.count
      guard remaining > 0 else { break }
      let pageSize = min(remaining, 250)
      var reqObj: [String: JSONValue] = [
        "limit": .integer(Int64(pageSize)),
        "with_payload": .bool(true),
        "with_vector": .bool(false),
        "filter": filter,
      ]
      if let nextOffset, nextOffset != .null {
        reqObj["offset"] = nextOffset
      }
      let data = try await sendJSON(
        method: "POST",
        path: "collections/\(encodePath(collection))/points/scroll",
        body: .object(reqObj),
        apiKey: apiKey,
        errorPrefix: "Qdrant scroll failed for '\(collection)'"
      )
      let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
      let resultObj = decoded.objectValue?["result"]?.objectValue
      let points = resultObj?["points"]?.arrayValue ?? []
      if points.isEmpty { break }
      collected.append(contentsOf: points)
      guard let cursor = resultObj?["next_page_offset"], cursor != .null else { break }
      let cursorKey = Self.idString(cursor)
      guard seenOffsets.insert(cursorKey).inserted else { break }
      nextOffset = cursor
    }
    return collected
  }

  private func countMemoryPoints(
    collection: String,
    filter: JSONValue,
    apiKey: String?
  ) async throws -> Int {
    let body = JSONValue.object(["filter": filter, "exact": .bool(false)])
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

  private func decodePoint(_ point: JSONValue, collection: String) -> (MemoryEntry, JSONValue, String, String?)? {
    guard case .object(let obj) = point,
      let rawID = obj["id"],
      case .object(let payload) = obj["payload"],
      Self.isMemoryPlanePoint(rawID: rawID, payload: payload)
    else { return nil }
    let content = payload["content"]?.stringValue ?? ""
    let rawProject = payload["project"]?.stringValue
    let ns = payload["namespace_path"]?.stringValue
      ?? rawProject
      ?? collection
    let rawState = payload["state"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let isArchived = rawState == "archived" || payload["archived"]?.boolValue == true
    let state = (rawState?.isEmpty == false ? rawState : nil) ?? (isArchived ? "archived" : "active")
    let metaObj = payload["metadata"]?.objectValue
    let rawTitle = payload["title"]?.stringValue
      ?? metaObj?["heading"]?.stringValue
      ?? metaObj?["title"]?.stringValue
    let cleanedTitle = rawTitle.map { QdrantHelpers.cleanDisplayTitle($0) } ?? ""
    let title = cleanedTitle.isEmpty ? Self.deriveTitle(from: content, fallback: collection) : cleanedTitle
    let rawIDString = Self.idString(rawID)
    let rawGenerationID = payload["generation_id"]?.stringValue
      ?? payload["memory_id"]?.stringValue
      ?? rawIDString
    let id = Self.uuid(for: rawIDString)
    let digestSource = payload["point_digest"]?.stringValue ?? rawIDString + ":" + content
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
    let extDict: [String: JSONValue]? = {
      guard let rawExt = metaObj?["artesian.v2.ext"] else { return nil }
      if let obj = rawExt.objectValue { return obj }
      if let str = rawExt.stringValue, let data = str.data(using: .utf8),
        let dec = try? JSONDecoder().decode(JSONValue.self, from: data)
      {
        return dec.objectValue
      }
      return nil
    }()
    let okfType = payload["okf_type"]?.stringValue ?? metaObj?["okf_type"]?.stringValue
    let okfTier = payload[QdrantField.okfTier]?.stringValue
      ?? metaObj?[QdrantField.okfTier]?.stringValue
      ?? extDict?[QdrantField.okfTier]?.stringValue
    let trustTier = payload["trust_tier"]?.stringValue ?? extDict?["trust_tier"]?.stringValue
    let staleAfter = payload["stale_after"]?.stringValue ?? extDict?["stale_after"]?.stringValue
    let expiresAt = payload["expires_at"]?.stringValue ?? extDict?["expires_at"]?.stringValue
    let eventStart = payload["event_start"]?.stringValue ?? extDict?["event_start"]?.stringValue
    let eventEnd = payload["event_end"]?.stringValue ?? extDict?["event_end"]?.stringValue
    let supersededBy = payload["superseded_by"]?.stringValue ?? extDict?["superseded_by"]?.stringValue
    let derivedFrom = payload["derived_from"]?.stringValue ?? extDict?["derived_from"]?.stringValue
    let revisionOf = payload["revision_of"]?.stringValue ?? extDict?["revision_of"]?.stringValue
    let taskID = payload["task_id"]?.stringValue
    let sessionID = payload["session_id"]?.stringValue
    let agentID = payload["agent_id"]?.stringValue
    let verified = (payload["verified"]?.arrayValue ?? extDict?["verified"]?.arrayValue ?? []).compactMap { item -> String? in
      item.stringValue ?? item.objectValue?["by"]?.stringValue
    }
    let sources = (payload["sources"]?.arrayValue ?? extDict?["sources"]?.arrayValue ?? []).compactMap { item -> String? in
      item.stringValue ?? item.objectValue?["resource"]?.stringValue
    }
    // ARI-01: `source_node_id` is the asserting source, NOT `target_id`.
    let relations: [MemoryRelation] = (payload["relations"]?.arrayValue ?? []).compactMap { item in
      guard let ro = item.objectValue,
        let pred = ro["predicate"]?.stringValue,
        let objVal = ro["object"]?.stringValue
      else { return nil }
      return MemoryRelation(
        subject: ro["subject"]?.stringValue ?? title,
        predicate: pred,
        object: objVal,
        targetID: ro["target_id"]?.stringValue,
        sourceNodeID: ro["source_node_id"]?.stringValue
      )
    }
    let hasContradiction = relations.contains { $0.predicate.lowercased() == "contradicts" }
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
      relations: relations,
      okfType: okfType,
      okfTier: okfTier,
      trustTier: trustTier,
      staleAfter: staleAfter,
      expiresAt: expiresAt,
      eventStart: eventStart,
      eventEnd: eventEnd,
      supersededBy: supersededBy,
      derivedFrom: derivedFrom,
      revisionOf: revisionOf,
      taskID: taskID,
      sessionID: sessionID,
      agentID: agentID,
      verified: verified,
      sources: sources,
      hasContradiction: hasContradiction
    )
    return (entry, rawID, rawGenerationID, rawProject)
  }

  /// Parsed receipt from `artesian memory store` stdout (`stored memory id=<id> node_id=<node_id>` or JSON).
  public struct CLIStoreReceipt: Sendable, Equatable {
    public let id: String?
    public let nodeID: String?

    public init(id: String?, nodeID: String?) {
      self.id = id
      self.nodeID = nodeID
    }
  }

  /// Ensures Artesian qualified node IDs always carry the `node:` prefix (`artesian 0.8.3` requires it).
  public static func normalizeNodeID(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return trimmed }
    if trimmed.lowercased().hasPrefix("node:") {
      return "node:" + trimmed.dropFirst(5)
    }
    return "node:" + trimmed
  }

  /// Builds exact `artesian 0.8.3 memory revise` CLI arguments with normalized `node:` prefix.
  public static func buildCLIReviseArgs(
    collection: String,
    nodeID: String,
    expected: String,
    content: String,
    namespace: String,
    requestID: String = UUID().uuidString.lowercased(),
    configPath: String? = ("~/.config/artesian/artesian.toml" as NSString).expandingTildeInPath
  ) -> [String] {
    var args = [
      "memory", "revise",
      "--collection", collection,
      "--project", namespace,
      "--expected", expected,
      "--request-id", requestID,
    ]
    if let configPath, FileManager.default.fileExists(atPath: configPath) {
      args += ["--config", configPath]
    }
    args += ["--", normalizeNodeID(nodeID), content]
    return args
  }

  private func runCLIStore(
    cli: String,
    collection: String,
    namespace: String,
    title: String,
    content: String,
    tags: [String],
    recordKind: String?,
    evidenceRef: String?
  ) throws -> CLIStoreReceipt {
    // Matches `artesian 0.8.3` CLI verbatim (`--tier` is not accepted; `--` guards leading-dash content).
    var args = ["memory", "store", "--collection", collection, "--project", namespace, "--title", title]
    for tag in tags where !tag.isEmpty {
      args += ["--tag", tag]
    }
    if let recordKind, !recordKind.isEmpty {
      args += ["--record-kind", recordKind]
    }
    if let evidenceRef, !evidenceRef.isEmpty {
      args += ["--evidence-ref", evidenceRef]
    }
    let defaultCfg = ("~/.config/artesian/artesian.toml" as NSString).expandingTildeInPath
    if FileManager.default.fileExists(atPath: defaultCfg) {
      args += ["--config", defaultCfg]
    }
    args += ["--", content]
    let outData = try executeCLI(cli: cli, args: args, errorPrefix: "Memory CLI store failed.")
    return Self.extractCLIStoreReceipt(from: outData)
  }

  private func runCLIRevise(
    cli: String,
    collection: String,
    nodeID: String,
    expected: String,
    content: String,
    namespace: String
  ) throws -> String? {
    let args = Self.buildCLIReviseArgs(
      collection: collection,
      nodeID: nodeID,
      expected: expected,
      content: content,
      namespace: namespace
    )
    do {
      let outData = try executeCLI(cli: cli, args: args, errorPrefix: "Memory CLI revise failed.")
      return Self.extractGenerationID(from: outData) ?? Self.extractRawMemoryID(from: outData)
    } catch {
      let msg = error.localizedDescription
      let lower = msg.lowercased()
      if lower.contains("conflict") || lower.contains("expected") || lower.contains("mismatch")
        || lower.contains("stale") || lower.contains("generation_id")
      {
        throw ArisooError.invalidData("Memory revision conflict: reload entry and retry. (\(msg))")
      }
      throw error
    }
  }

  private func executeCLI(cli: String, args: [String], errorPrefix: String) throws -> Data {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: cli)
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
      throw ArisooError.executionFailed(msg.isEmpty ? errorPrefix : msg)
    }
    return outData
  }

  /// Extracts both `id` and `node_id` from `artesian memory store` stdout (`stored memory id=... node_id=node:...`) or JSON.
  public static func extractCLIStoreReceipt(from data: Data) -> CLIStoreReceipt {
    if let json = try? JSONDecoder().decode(JSONValue.self, from: data),
      let obj = json.objectValue
    {
      let id = ["memory_id", "id"].compactMap {
        obj[$0]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
      }.first { !$0.isEmpty }
      let rawNodeID = obj["node_id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
      let nodeID = (rawNodeID?.isEmpty == false) ? normalizeNodeID(rawNodeID!) : nil
      return CLIStoreReceipt(id: id, nodeID: nodeID)
    }
    let text = String(decoding: data, as: UTF8.self)
    var foundID: String?
    var foundNodeID: String?
    if let idRange = text.range(of: #"\bid=([A-Fa-f0-9]{64}|[A-Fa-f0-9\-]{36})"#, options: .regularExpression) {
      foundID = String(text[idRange]).replacingOccurrences(of: "id=", with: "").lowercased()
    }
    if let nodeRange = text.range(of: #"\bnode_id=([^\s,"']+)"#, options: .regularExpression) {
      let rawNode = String(text[nodeRange]).replacingOccurrences(of: "node_id=", with: "")
      foundNodeID = normalizeNodeID(rawNode)
    }
    if foundID == nil {
      foundID = extractRawMemoryID(from: data)
    }
    return CLIStoreReceipt(id: foundID, nodeID: foundNodeID)
  }

  /// Extracts `generation_id` from an `artesian memory revise` JSON receipt or key=value text.
  static func extractGenerationID(from data: Data) -> String? {
    if let json = try? JSONDecoder().decode(JSONValue.self, from: data),
      let gen = json.objectValue?["generation_id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
      !gen.isEmpty
    {
      return gen
    }
    let text = String(decoding: data, as: UTF8.self)
    if let range = text.range(of: #"generation_id=([A-Za-z0-9\-]+)"#, options: .regularExpression) {
      return String(text[range]).replacingOccurrences(of: "generation_id=", with: "")
    }
    return nil
  }

  /// Preserves raw 64-hex `MemoryId` or UUID strings without coercing via `UUID(uuidString:)`.
  static func extractRawMemoryID(from data: Data) -> String? {
    if let json = try? JSONDecoder().decode(JSONValue.self, from: data),
      let obj = json.objectValue
    {
      for key in ["memory_id", "node_id", "id"] {
        if let idStr = obj[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
          !idStr.isEmpty
        {
          return idStr
        }
      }
    }
    let text = String(decoding: data, as: UTF8.self)
    if let range = text.range(of: #"\bid=([A-Fa-f0-9]{64}|[A-Fa-f0-9\-]{36})"#, options: .regularExpression) {
      return String(text[range]).replacingOccurrences(of: "id=", with: "").lowercased()
    }
    for token in text.split(whereSeparator: { $0.isWhitespace || $0 == "\"" || $0 == "'" || $0 == "," }) {
      let s = String(token)
      if s.count == 64 && s.allSatisfy(\.isHexDigit) {
        return s.lowercased()
      }
      if UUID(uuidString: s) != nil {
        return s.lowercased()
      }
    }
    return nil
  }

  public func communities(collections requested: [String]?) async throws -> [MemoryCommunityReport] {
    let targetCols = resolvedCollections(requested).sorted()
    let cacheKey = targetCols.joined(separator: "\u{1F}")
    let now = Date()
    if let cached = communitiesCache.get(cacheKey, now: now) {
      return cached
    }
    let apiKey = resolveAPIKey()
    let filter: JSONValue = .object([
      "must": .array([
        .object([
          "key": .string(QdrantField.entityKind),
          "match": .object(["value": .string(QdrantField.communityReportKind)]),
        ]),
      ]),
    ])
    var reports: [MemoryCommunityReport] = []
    for col in targetCols {
      let body: JSONValue = .object([
        "filter": filter,
        "limit": .integer(100),
        "with_payload": .bool(true),
        "with_vector": .bool(false),
      ])
      guard let data = try? await sendJSON(
        method: "POST",
        path: "collections/\(encodePath(col))/points/scroll",
        body: body,
        apiKey: apiKey,
        errorPrefix: "Failed to scroll community reports in \(col)"
      ),
        let decoded = try? JSONDecoder().decode(JSONValue.self, from: data),
        let points = decoded.objectValue?["result"]?.objectValue?["points"]?.arrayValue
      else { continue }
      for point in points {
        guard let obj = point.objectValue,
          let rawID = obj["id"],
          let payload = obj["payload"]?.objectValue
        else { continue }
        let meta = payload[QdrantField.metadata]?.objectValue
        let content = payload[QdrantField.content]?.stringValue ?? ""
        let rawTitle = payload[QdrantField.title]?.stringValue
          ?? meta?[QdrantField.title]?.stringValue
          ?? QdrantHelpers.deriveTitle(from: content, fallback: "Community")
        let title = QdrantHelpers.cleanDisplayTitle(rawTitle)
        let commID = payload[QdrantField.communityID]?.stringValue
          ?? meta?[QdrantField.communityID]?.stringValue
          ?? QdrantHelpers.idString(rawID)
        let level = payload[QdrantField.communityLevel]?.intValue
          ?? meta?[QdrantField.communityLevel]?.intValue
          ?? 0
        let memberCount = payload[QdrantField.memberCount]?.intValue
          ?? meta?[QdrantField.memberCount]?.intValue
          ?? (payload[QdrantField.memberNodeIDs]?.arrayValue?.count ?? 0)
        let topEntities = (payload[QdrantField.topEntities]?.arrayValue
          ?? meta?[QdrantField.topEntities]?.arrayValue ?? []).compactMap(\.stringValue)
        let memberNodeIDs = (payload[QdrantField.memberNodeIDs]?.arrayValue
          ?? meta?[QdrantField.memberNodeIDs]?.arrayValue ?? []).compactMap(\.stringValue)
        let ns = payload[QdrantField.namespacePath]?.stringValue
          ?? payload[QdrantField.project]?.stringValue
          ?? col
        reports.append(MemoryCommunityReport(
          id: QdrantHelpers.deterministicUUID(for: QdrantHelpers.idString(rawID)),
          collection: col,
          namespace: ns,
          communityID: commID,
          level: level,
          title: title.isEmpty ? "Community \(commID)" : title,
          summary: content,
          memberCount: memberCount,
          topEntities: topEntities,
          memberNodeIDs: memberNodeIDs
        ))
      }
    }
    reports.sort {
      if $0.level != $1.level { return $0.level > $1.level }
      return $0.memberCount > $1.memberCount
    }
    communitiesCache.set(cacheKey, value: reports, now: now)
    return reports
  }

  @discardableResult
  private func sendJSON(
    method: String,
    path: String,
    body: JSONValue,
    apiKey: String?,
    errorPrefix: String
  ) async throws -> Data {
    try await QdrantHelpers.sendJSON(
      session: session,
      baseURL: baseURL,
      method: method,
      path: path,
      body: body,
      apiKey: apiKey,
      errorPrefix: errorPrefix
    )
  }

  private func encodePath(_ value: String) -> String {
    QdrantHelpers.encodePath(value)
  }

  private func resolveAPIKey() -> String? {
    QdrantHelpers.resolveAPIKey(env: apiKeyEnv, file: apiKeyFile)
  }

  private static func deriveTitle(from content: String, fallback: String) -> String {
    QdrantHelpers.deriveTitle(from: content, fallback: fallback)
  }

  private static func idString(_ value: JSONValue) -> String {
    QdrantHelpers.idString(value)
  }

  private static func uuid(for raw: String) -> UUID {
    QdrantHelpers.deterministicUUID(for: raw)
  }
}
