import ArisooCore
import Darwin
import Foundation

/// Normalizes internal Qdrant namespace paths for human-friendly UI display
/// while preserving raw `namespace` for exact Qdrant filtering.
public enum MemoryNamespaceFormatter {
  public static func display(_ raw: String, collection: String? = nil) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return raw }
    let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    if parts.count >= 4 && parts[0] == "homelab" && parts[1] == "shared" && parts[2] == "personal" {
      return (["homelab"] + parts[3...]).joined(separator: "/")
    }
    if parts.count >= 4 && parts[0] == "homelab"
      && parts[parts.count - 2] == "personal" && parts[parts.count - 1] == "general"
    {
      return parts.dropLast(2).joined(separator: "/")
    }
    if parts.count >= 4 && parts[0] == "bots" && parts[2] == "personal" {
      return ([parts[0], parts[1]] + parts[3...]).joined(separator: "/")
    }
    if parts.count >= 4 && parts[0] == "personal" && parts[2] == "personal" {
      return ([parts[0], parts[1]] + parts[3...]).joined(separator: "/")
    }
    if parts.count >= 5 && parts[0] == "personal" && parts[2] == "work" {
      return trimmed
    }
    return trimmed
  }

  public static func cluster(for raw: String, collection: String? = nil) -> (key: String, label: String) {
    let shown = display(raw, collection: collection)
    let parts = shown.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    guard !parts.isEmpty else {
      let fallback = collection?.isEmpty == false ? collection! : "general"
      return ("ns:\(fallback)", fallback)
    }
    let label: String
    if parts.count >= 4 && parts[0] == "personal" && parts[2] == "work" {
      label = parts.prefix(4).joined(separator: "/")
    } else if parts.count >= 3 && parts[0] == "bots" {
      label = parts.prefix(3).joined(separator: "/")
    } else if parts.count >= 2 {
      label = parts.prefix(2).joined(separator: "/")
    } else {
      label = parts[0]
    }
    return ("ns:\(label)", label)
  }
}

/// A typed relation triple attached to a memory entry.
public struct MemoryRelation: Sendable, Codable, Equatable {
  public var subject: String
  public var predicate: String
  public var object: String
  public var targetID: String?
  public var sourceNodeID: String?

  public init(
    subject: String,
    predicate: String,
    object: String,
    targetID: String? = nil,
    sourceNodeID: String? = nil
  ) {
    self.subject = subject
    self.predicate = predicate
    self.object = object
    self.targetID = targetID
    self.sourceNodeID = sourceNodeID
  }

  enum CodingKeys: String, CodingKey {
    case subject, predicate, object
    case targetID = "target_id"
    case sourceNodeID = "source_node_id"
  }
}

/// A revisable memory entry with optional metadata, relations, and evidence pointer.
public struct MemoryEntry: Sendable, Codable {
  public let id: UUID
  public var namespace: String
  public var title: String
  public var content: String
  public var evidenceRef: String?
  public var revision: UUID
  public var archived: Bool
  public var collection: String?
  public var tags: [String]
  public var recordKind: String?
  public var tier: String?
  public var scope: String?
  public var state: String?
  public var isDream: Bool
  public var createdAt: String?
  public var updatedAt: String?
  public var accessCount: Int?
  public var nodeID: String?
  public var supersedesID: String?
  public var relations: [MemoryRelation]
  public var okfType: String?
  public var okfTier: String?
  public var trustTier: String?
  public var staleAfter: String?
  public var expiresAt: String?
  public var eventStart: String?
  public var eventEnd: String?
  public var supersededBy: String?
  public var derivedFrom: String?
  public var revisionOf: String?
  public var taskID: String?
  public var sessionID: String?
  public var agentID: String?
  public var verified: [String]
  public var sources: [String]
  public var hasContradiction: Bool

  public init(
    id: UUID = UUID(),
    namespace: String,
    title: String,
    content: String,
    evidenceRef: String? = nil,
    revision: UUID = UUID(),
    archived: Bool = false,
    collection: String? = nil,
    tags: [String] = [],
    recordKind: String? = nil,
    tier: String? = nil,
    scope: String? = nil,
    state: String? = nil,
    isDream: Bool = false,
    createdAt: String? = nil,
    updatedAt: String? = nil,
    accessCount: Int? = nil,
    nodeID: String? = nil,
    supersedesID: String? = nil,
    relations: [MemoryRelation] = [],
    okfType: String? = nil,
    okfTier: String? = nil,
    trustTier: String? = nil,
    staleAfter: String? = nil,
    expiresAt: String? = nil,
    eventStart: String? = nil,
    eventEnd: String? = nil,
    supersededBy: String? = nil,
    derivedFrom: String? = nil,
    revisionOf: String? = nil,
    taskID: String? = nil,
    sessionID: String? = nil,
    agentID: String? = nil,
    verified: [String] = [],
    sources: [String] = [],
    hasContradiction: Bool = false
  ) {
    self.id = id
    self.namespace = namespace
    self.title = title
    self.content = content
    self.evidenceRef = evidenceRef
    self.revision = revision
    self.archived = archived
    self.collection = collection
    self.tags = tags
    self.recordKind = recordKind
    self.tier = tier
    self.scope = scope
    self.state = state
    self.isDream = isDream
    self.createdAt = createdAt
    self.updatedAt = updatedAt
    self.accessCount = accessCount
    self.nodeID = nodeID
    self.supersedesID = supersedesID
    self.relations = relations
    self.okfType = okfType
    self.okfTier = okfTier
    self.trustTier = trustTier
    self.staleAfter = staleAfter
    self.expiresAt = expiresAt
    self.eventStart = eventStart
    self.eventEnd = eventEnd
    self.supersededBy = supersededBy
    self.derivedFrom = derivedFrom
    self.revisionOf = revisionOf
    self.taskID = taskID
    self.sessionID = sessionID
    self.agentID = agentID
    self.verified = verified
    self.sources = sources
    self.hasContradiction = hasContradiction
  }

  public var displayNamespace: String {
    MemoryNamespaceFormatter.display(namespace, collection: collection)
  }

  enum CodingKeys: String, CodingKey {
    case id, namespace, title, content, revision, archived, collection, tags, tier, scope, state, relations, verified, sources
    case evidenceRef = "evidence_ref"
    case recordKind = "record_kind"
    case isDream = "is_dream"
    case createdAt = "created_at"
    case updatedAt = "updated_at"
    case accessCount = "access_count"
    case nodeID = "node_id"
    case supersedesID = "supersedes_id"
    case displayNamespace = "display_namespace"
    case okfType = "okf_type"
    case okfTier = "okf_tier"
    case trustTier = "trust_tier"
    case staleAfter = "stale_after"
    case expiresAt = "expires_at"
    case eventStart = "event_start"
    case eventEnd = "event_end"
    case supersededBy = "superseded_by"
    case derivedFrom = "derived_from"
    case revisionOf = "revision_of"
    case taskID = "task_id"
    case sessionID = "session_id"
    case agentID = "agent_id"
    case hasContradiction = "has_contradiction"
  }

  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(namespace, forKey: .namespace)
    try c.encode(displayNamespace, forKey: .displayNamespace)
    try c.encode(title, forKey: .title)
    try c.encode(content, forKey: .content)
    try c.encodeIfPresent(evidenceRef, forKey: .evidenceRef)
    try c.encode(revision, forKey: .revision)
    try c.encode(archived, forKey: .archived)
    try c.encodeIfPresent(collection, forKey: .collection)
    try c.encode(tags, forKey: .tags)
    try c.encodeIfPresent(recordKind, forKey: .recordKind)
    try c.encodeIfPresent(tier, forKey: .tier)
    try c.encodeIfPresent(scope, forKey: .scope)
    try c.encode(state ?? (archived ? "archived" : "active"), forKey: .state)
    try c.encode(isDream, forKey: .isDream)
    try c.encodeIfPresent(createdAt, forKey: .createdAt)
    try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    try c.encodeIfPresent(accessCount, forKey: .accessCount)
    try c.encodeIfPresent(nodeID, forKey: .nodeID)
    try c.encodeIfPresent(supersedesID, forKey: .supersedesID)
    try c.encode(relations, forKey: .relations)
    try c.encodeIfPresent(okfType, forKey: .okfType)
    try c.encodeIfPresent(okfTier, forKey: .okfTier)
    try c.encodeIfPresent(trustTier, forKey: .trustTier)
    try c.encodeIfPresent(staleAfter, forKey: .staleAfter)
    try c.encodeIfPresent(expiresAt, forKey: .expiresAt)
    try c.encodeIfPresent(eventStart, forKey: .eventStart)
    try c.encodeIfPresent(eventEnd, forKey: .eventEnd)
    try c.encodeIfPresent(supersededBy, forKey: .supersededBy)
    try c.encodeIfPresent(derivedFrom, forKey: .derivedFrom)
    try c.encodeIfPresent(revisionOf, forKey: .revisionOf)
    try c.encodeIfPresent(taskID, forKey: .taskID)
    try c.encodeIfPresent(sessionID, forKey: .sessionID)
    try c.encodeIfPresent(agentID, forKey: .agentID)
    if !verified.isEmpty { try c.encode(verified, forKey: .verified) }
    if !sources.isEmpty { try c.encode(sources, forKey: .sources) }
    if hasContradiction { try c.encode(hasContradiction, forKey: .hasContradiction) }
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(UUID.self, forKey: .id)
    namespace = try c.decode(String.self, forKey: .namespace)
    title = try c.decode(String.self, forKey: .title)
    content = try c.decode(String.self, forKey: .content)
    evidenceRef = try c.decodeIfPresent(String.self, forKey: .evidenceRef)
    revision = try c.decode(UUID.self, forKey: .revision)
    archived = try c.decodeIfPresent(Bool.self, forKey: .archived) ?? false
    collection = try c.decodeIfPresent(String.self, forKey: .collection)
    tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
    recordKind = try c.decodeIfPresent(String.self, forKey: .recordKind)
    tier = try c.decodeIfPresent(String.self, forKey: .tier)
    scope = try c.decodeIfPresent(String.self, forKey: .scope)
    state = try c.decodeIfPresent(String.self, forKey: .state)
    isDream = try c.decodeIfPresent(Bool.self, forKey: .isDream) ?? false
    createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
    updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
    accessCount = try c.decodeIfPresent(Int.self, forKey: .accessCount)
    nodeID = try c.decodeIfPresent(String.self, forKey: .nodeID)
    supersedesID = try c.decodeIfPresent(String.self, forKey: .supersedesID)
    relations = try c.decodeIfPresent([MemoryRelation].self, forKey: .relations) ?? []
    okfType = try c.decodeIfPresent(String.self, forKey: .okfType)
    okfTier = try c.decodeIfPresent(String.self, forKey: .okfTier)
    trustTier = try c.decodeIfPresent(String.self, forKey: .trustTier)
    staleAfter = try c.decodeIfPresent(String.self, forKey: .staleAfter)
    expiresAt = try c.decodeIfPresent(String.self, forKey: .expiresAt)
    eventStart = try c.decodeIfPresent(String.self, forKey: .eventStart)
    eventEnd = try c.decodeIfPresent(String.self, forKey: .eventEnd)
    supersededBy = try c.decodeIfPresent(String.self, forKey: .supersededBy)
    derivedFrom = try c.decodeIfPresent(String.self, forKey: .derivedFrom)
    revisionOf = try c.decodeIfPresent(String.self, forKey: .revisionOf)
    taskID = try c.decodeIfPresent(String.self, forKey: .taskID)
    sessionID = try c.decodeIfPresent(String.self, forKey: .sessionID)
    agentID = try c.decodeIfPresent(String.self, forKey: .agentID)
    verified = try c.decodeIfPresent([String].self, forKey: .verified) ?? []
    sources = try c.decodeIfPresent([String].self, forKey: .sources) ?? []
    hasContradiction = try c.decodeIfPresent(Bool.self, forKey: .hasContradiction) ?? false
  }
}

public struct MemoryQuery: Sendable, Codable {
  public var collections: [String]?
  public var namespace: String?
  public var tag: String?
  public var recordKind: String?
  public var tier: String?
  public var state: String
  public var query: String
  public var sort: String
  public var limit: Int
  public var offset: Int

  public init(
    collections: [String]? = nil,
    namespace: String? = nil,
    tag: String? = nil,
    recordKind: String? = nil,
    tier: String? = nil,
    state: String = "active",
    query: String = "",
    sort: String = "recent",
    limit: Int = 50,
    offset: Int = 0
  ) {
    self.collections = collections
    self.namespace = namespace
    self.tag = tag
    self.recordKind = recordKind
    self.tier = tier
    self.state = state
    self.query = query
    self.sort = sort
    self.limit = max(1, min(limit, 250))
    self.offset = max(0, offset)
  }
}

public struct MemorySearchPage: Sendable, Codable {
  public var items: [MemoryEntry]
  public var total: Int
  public var hasMore: Bool
  public var collections: [String]

  public init(items: [MemoryEntry], total: Int, hasMore: Bool, collections: [String]) {
    self.items = items
    self.total = total
    self.hasMore = hasMore
    self.collections = collections
  }

  enum CodingKeys: String, CodingKey {
    case items, total, collections
    case hasMore = "hasMore"
  }
}

public struct MemoryFacetBucket: Sendable, Codable, Equatable {
  public var value: String
  public var count: Int
  public var displayValue: String?

  public init(value: String, count: Int, displayValue: String? = nil) {
    self.value = value
    self.count = count
    self.displayValue = displayValue
  }

  enum CodingKeys: String, CodingKey {
    case value, count
    case displayValue = "display_value"
  }
}

public struct MemoryFacets: Sendable, Codable {
  public var total: Int
  public var collections: [MemoryFacetBucket]
  public var namespaces: [MemoryFacetBucket]
  public var tags: [MemoryFacetBucket]
  public var recordKinds: [MemoryFacetBucket]
  public var states: [MemoryFacetBucket]

  public init(
    total: Int = 0,
    collections: [MemoryFacetBucket] = [],
    namespaces: [MemoryFacetBucket] = [],
    tags: [MemoryFacetBucket] = [],
    recordKinds: [MemoryFacetBucket] = [],
    states: [MemoryFacetBucket] = []
  ) {
    self.total = total
    self.collections = collections
    self.namespaces = namespaces
    self.tags = tags
    self.recordKinds = recordKinds
    self.states = states
  }

  enum CodingKeys: String, CodingKey {
    case total, collections, namespaces, tags, states
    case recordKinds = "record_kinds"
  }
}

public struct MemoryNeighborSummary: Sendable, Codable {
  public var id: String
  public var kind: String
  public var label: String
  public var relation: String
  public var direction: String

  public init(id: String, kind: String, label: String, relation: String, direction: String) {
    self.id = id
    self.kind = kind
    self.label = label
    self.relation = relation
    self.direction = direction
  }
}

public struct MemoryDetail: Sendable, Codable {
  public var entry: MemoryEntry
  public var neighbors: [MemoryNeighborSummary]

  public init(entry: MemoryEntry, neighbors: [MemoryNeighborSummary] = []) {
    self.entry = entry
    self.neighbors = neighbors
  }
}

public struct MemoryCreateRequest: Sendable, Codable {
  public var collection: String?
  public var namespace: String
  public var title: String?
  public var content: String
  public var tags: [String]
  public var recordKind: String?
  public var tier: String?
  public var evidenceRef: String?

  public init(
    collection: String? = nil,
    namespace: String,
    title: String? = nil,
    content: String,
    tags: [String] = [],
    recordKind: String? = nil,
    tier: String? = nil,
    evidenceRef: String? = nil
  ) {
    self.collection = collection
    self.namespace = namespace
    self.title = title
    self.content = content
    self.tags = tags
    self.recordKind = recordKind
    self.tier = tier
    self.evidenceRef = evidenceRef
  }

  enum CodingKeys: String, CodingKey {
    case collection, namespace, title, content, tags, tier
    case recordKind = "record_kind"
    case evidenceRef = "evidence_ref"
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    collection = try c.decodeIfPresent(String.self, forKey: .collection)
    namespace = try c.decode(String.self, forKey: .namespace)
    title = try c.decodeIfPresent(String.self, forKey: .title)
    content = try c.decode(String.self, forKey: .content)
    tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
    recordKind = try c.decodeIfPresent(String.self, forKey: .recordKind)
    tier = try c.decodeIfPresent(String.self, forKey: .tier)
    evidenceRef = try c.decodeIfPresent(String.self, forKey: .evidenceRef)
  }
}

public struct MemoryReviseRequest: Sendable, Codable {
  public var id: UUID
  public var revision: UUID?
  public var collection: String?
  public var title: String?
  public var content: String?
  public var namespace: String?
  public var tags: [String]?
  public var recordKind: String?
  public var evidenceRef: String?
  public var archive: Bool?

  public init(
    id: UUID,
    revision: UUID? = nil,
    collection: String? = nil,
    title: String? = nil,
    content: String? = nil,
    namespace: String? = nil,
    tags: [String]? = nil,
    recordKind: String? = nil,
    evidenceRef: String? = nil,
    archive: Bool? = nil
  ) {
    self.id = id
    self.revision = revision
    self.collection = collection
    self.title = title
    self.content = content
    self.namespace = namespace
    self.tags = tags
    self.recordKind = recordKind
    self.evidenceRef = evidenceRef
    self.archive = archive
  }

  enum CodingKeys: String, CodingKey {
    case id, revision, collection, title, content, namespace, tags, archive
    case recordKind = "record_kind"
    case evidenceRef = "evidence_ref"
  }
}

public struct MemoryLinkRequest: Sendable, Codable {
  public var id: UUID
  public var collection: String?
  public var subject: String?
  public var predicate: String
  public var object: String
  public var targetID: String?
  public var remove: Bool

  public init(
    id: UUID,
    collection: String? = nil,
    subject: String? = nil,
    predicate: String,
    object: String,
    targetID: String? = nil,
    remove: Bool = false
  ) {
    self.id = id
    self.collection = collection
    self.subject = subject
    self.predicate = predicate
    self.object = object
    self.targetID = targetID
    self.remove = remove
  }

  enum CodingKeys: String, CodingKey {
    case id, collection, subject, predicate, object, remove
    case targetID = "target_id"
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(UUID.self, forKey: .id)
    collection = try c.decodeIfPresent(String.self, forKey: .collection)
    subject = try c.decodeIfPresent(String.self, forKey: .subject)
    predicate = try c.decode(String.self, forKey: .predicate)
    object = try c.decode(String.self, forKey: .object)
    targetID = try c.decodeIfPresent(String.self, forKey: .targetID)
    remove = try c.decodeIfPresent(Bool.self, forKey: .remove) ?? false
  }
}

public struct MemoryGraphRequest: Sendable, Codable {
  public var collections: [String]?
  public var namespace: String?
  public var query: String
  public var focusID: UUID?
  public var focusHops: Int
  public var includeSharedTags: Bool
  public var includeClusters: Bool?
  public var limit: Int

  public init(
    collections: [String]? = nil,
    namespace: String? = nil,
    query: String = "",
    focusID: UUID? = nil,
    focusHops: Int = 1,
    includeSharedTags: Bool = false,
    includeClusters: Bool? = nil,
    limit: Int = 80
  ) {
    self.collections = collections
    self.namespace = namespace
    self.query = query
    self.focusID = focusID
    self.focusHops = max(1, min(focusHops, 2))
    self.includeSharedTags = includeSharedTags
    self.includeClusters = includeClusters
    self.limit = max(1, min(limit, 220))
  }
}

public struct MemoryGraphCluster: Sendable, Codable, Equatable {
  public var key: String
  public var label: String
  public var count: Int

  public init(key: String, label: String, count: Int) {
    self.key = key
    self.label = label
    self.count = count
  }
}

public struct MemoryGraphNode: Sendable, Codable, Equatable {
  public var id: String
  public var kind: String  // "memory", "evidence", "entity", "cluster"
  public var label: String
  public var namespace: String?
  public var displayNamespace: String?
  public var collection: String?
  public var recordKind: String?
  public var archived: Bool
  public var tags: [String]
  public var degree: Int
  public var clusterKey: String?
  public var clusterLabel: String?
  public var accessCount: Int?
  public var state: String?
  public var isDream: Bool?
  public var createdAt: String?
  public var updatedAt: String?
  public var supersedesID: String?
  public var snippet: String?
  public var tier: String?
  public var okfType: String?
  public var okfTier: String?
  public var trustTier: String?
  public var staleAfter: String?
  public var expiresAt: String?
  public var hasContradiction: Bool?

  public init(
    id: String,
    kind: String,
    label: String,
    namespace: String? = nil,
    displayNamespace: String? = nil,
    collection: String? = nil,
    recordKind: String? = nil,
    archived: Bool = false,
    tags: [String] = [],
    degree: Int = 0,
    clusterKey: String? = nil,
    clusterLabel: String? = nil,
    accessCount: Int? = nil,
    state: String? = nil,
    isDream: Bool? = nil,
    createdAt: String? = nil,
    updatedAt: String? = nil,
    supersedesID: String? = nil,
    snippet: String? = nil,
    tier: String? = nil,
    okfType: String? = nil,
    okfTier: String? = nil,
    trustTier: String? = nil,
    staleAfter: String? = nil,
    expiresAt: String? = nil,
    hasContradiction: Bool? = nil
  ) {
    self.id = id
    self.kind = kind
    self.label = label
    self.namespace = namespace
    self.displayNamespace = displayNamespace
    self.collection = collection
    self.recordKind = recordKind
    self.archived = archived
    self.tags = tags
    self.degree = degree
    self.clusterKey = clusterKey
    self.clusterLabel = clusterLabel
    self.accessCount = accessCount
    self.state = state
    self.isDream = isDream
    self.createdAt = createdAt
    self.updatedAt = updatedAt
    self.supersedesID = supersedesID
    self.snippet = snippet
    self.tier = tier
    self.okfType = okfType
    self.okfTier = okfTier
    self.trustTier = trustTier
    self.staleAfter = staleAfter
    self.expiresAt = expiresAt
    self.hasContradiction = hasContradiction
  }

  enum CodingKeys: String, CodingKey {
    case id, kind, label, namespace, collection, archived, tags, degree, state, snippet, tier
    case displayNamespace = "display_namespace"
    case recordKind = "record_kind"
    case clusterKey = "cluster_key"
    case clusterLabel = "cluster_label"
    case accessCount = "access_count"
    case isDream = "is_dream"
    case createdAt = "created_at"
    case updatedAt = "updated_at"
    case supersedesID = "supersedes_id"
    case okfType = "okf_type"
    case okfTier = "okf_tier"
    case trustTier = "trust_tier"
    case staleAfter = "stale_after"
    case expiresAt = "expires_at"
    case hasContradiction = "has_contradiction"
  }
}

public struct MemoryGraphEdge: Sendable, Codable, Equatable {
  public var from: String
  public var to: String
  public var kind: String  // "supersedes", "revision_of", "relation", "evidence", "shared_tag", "cluster"
  public var label: String

  public init(from: String, to: String, kind: String, label: String) {
    self.from = from
    self.to = to
    self.kind = kind
    self.label = label
  }
}

public struct MemoryGraph: Sendable, Codable {
  public var nodes: [MemoryGraphNode]
  public var edges: [MemoryGraphEdge]
  public var clusters: [MemoryGraphCluster]
  public var totalMemories: Int
  public var autoSharedTags: Bool
  public var autoClusters: Bool

  public init(
    nodes: [MemoryGraphNode],
    edges: [MemoryGraphEdge],
    clusters: [MemoryGraphCluster] = [],
    totalMemories: Int,
    autoSharedTags: Bool = false,
    autoClusters: Bool = false
  ) {
    self.nodes = nodes
    self.edges = edges
    self.clusters = clusters
    self.totalMemories = totalMemories
    self.autoSharedTags = autoSharedTags
    self.autoClusters = autoClusters
  }
}

public struct MemoryCommunityReport: Sendable, Codable, Equatable {
  public let id: UUID
  public let collection: String
  public let namespace: String
  public let communityID: String
  public let level: Int
  public let title: String
  public let summary: String
  public let memberCount: Int
  public let topEntities: [String]
  public let memberNodeIDs: [String]

  public init(
    id: UUID,
    collection: String,
    namespace: String,
    communityID: String,
    level: Int,
    title: String,
    summary: String,
    memberCount: Int,
    topEntities: [String] = [],
    memberNodeIDs: [String] = []
  ) {
    self.id = id
    self.collection = collection
    self.namespace = namespace
    self.communityID = communityID
    self.level = level
    self.title = title
    self.summary = summary
    self.memberCount = memberCount
    self.topEntities = topEntities
    self.memberNodeIDs = memberNodeIDs
  }
}

/// Resolves memory for an already-authorized control-plane session.
public protocol MemoryStoreProvider: Sendable {
  var configuredCollections: [String] { get }
  var supportsLinkAndRetract: Bool { get }
  func search(namespace: String?, query: String, archived: Bool) async throws -> [MemoryEntry]
  func revise(id: UUID, revision: UUID, content: String?, archive: Bool) async throws -> MemoryEntry
  func query(_ filter: MemoryQuery) async throws -> MemorySearchPage
  func facets(collections: [String]?) async throws -> MemoryFacets
  func getItem(id: UUID, collection: String?, allowedCollections: [String]?) async throws -> MemoryDetail
  func create(_ req: MemoryCreateRequest) async throws -> MemoryEntry
  func reviseExtended(_ req: MemoryReviseRequest, allowedCollections: [String]?) async throws -> MemoryEntry
  func link(_ req: MemoryLinkRequest, allowedCollections: [String]?) async throws -> MemoryEntry
  func retract(id: UUID, collection: String?, allowedCollections: [String]?) async throws -> MemoryEntry
  func graph(_ req: MemoryGraphRequest) async throws -> MemoryGraph
  func communities(collections: [String]?) async throws -> [MemoryCommunityReport]
  func telemetry(collections: [String]?) async throws -> MemoryStoreTelemetry
  func invalidateCaches() async
  func warmCaches() async
  func streamCollectionCounts(collections: [String]?) async throws -> [String: Int]
  func workItems(_ filter: WorkItemQuery) async throws -> WorkItemListResponse
  func workItemDetail(
    taskRef: String,
    collection: String?,
    project: String?,
    allowedCollections: [String]?,
    includeLegacy: Bool,
    cursor: String?
  ) async throws -> WorkItemDetailResponse
  func workItemDAG(
    focusRef: String?,
    collection: String?,
    project: String?,
    allowedCollections: [String]?,
    maxDepth: Int,
    includeMemories: Bool,
    cursor: String?
  ) async throws -> WorkItemDAGResponse
}

public extension MemoryStoreProvider {
  var configuredCollections: [String] { [] }
  var supportsLinkAndRetract: Bool { true }
  func invalidateCaches() async {}
  func warmCaches() async {}
  func communities(collections: [String]?) async throws -> [MemoryCommunityReport] { [] }
  func retract(
    id: UUID, collection: String?, allowedCollections: [String]?
  ) async throws -> MemoryEntry {
    throw ArisooError.securityViolation(
      "Memory retraction is disabled until journal-backed CAS is enabled."
    )
  }
  func query(_ filter: MemoryQuery) async throws -> MemorySearchPage {
    let wantArchived: [Bool] = switch filter.state.lowercased() {
    case "archived": [true]
    case "all": [false, true]
    default: [false]
    }
    var combined: [MemoryEntry] = []
    for flag in wantArchived {
      combined.append(contentsOf: try await search(
        namespace: filter.namespace, query: filter.query, archived: flag
      ))
    }
    let filtered = combined.filter { entry in
      (filter.collections == nil || filter.collections?.isEmpty == true
        || (entry.collection.map { filter.collections?.contains($0) == true } ?? true))
        && (filter.tag == nil || filter.tag?.isEmpty == true || entry.tags.contains(filter.tag ?? ""))
        && (filter.recordKind == nil || filter.recordKind?.isEmpty == true
          || entry.recordKind == filter.recordKind)
    }
    let slice = Array(filtered.dropFirst(filter.offset).prefix(filter.limit))
    return MemorySearchPage(
      items: slice,
      total: filtered.count,
      hasMore: filter.offset + slice.count < filtered.count,
      collections: Array(Set(filtered.compactMap(\.collection))).sorted()
    )
  }

  func facets(collections: [String]?) async throws -> MemoryFacets {
    let page = try await query(MemoryQuery(
      collections: collections, state: "all", limit: 250, offset: 0
    ))
    var nsCounts: [String: Int] = [:]
    var tagCounts: [String: Int] = [:]
    var kindCounts: [String: Int] = [:]
    var stateCounts: [String: Int] = [:]
    var colCounts: [String: Int] = [:]
    for entry in page.items {
      nsCounts[entry.namespace, default: 0] += 1
      stateCounts[entry.archived ? "archived" : "active", default: 0] += 1
      if let col = entry.collection { colCounts[col, default: 0] += 1 }
      if let rk = entry.recordKind, !rk.isEmpty { kindCounts[rk, default: 0] += 1 }
      for tag in entry.tags { tagCounts[tag, default: 0] += 1 }
    }
    func buckets(_ map: [String: Int], limit: Int = 80) -> [MemoryFacetBucket] {
      map.map { MemoryFacetBucket(value: $0.key, count: $0.value) }
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0.value < $1.value }
        .prefix(limit)
        .map { $0 }
    }
    return MemoryFacets(
      total: page.total,
      collections: buckets(colCounts),
      namespaces: buckets(nsCounts, limit: 120).map {
        MemoryFacetBucket(
          value: $0.value, count: $0.count,
          displayValue: MemoryNamespaceFormatter.display($0.value)
        )
      },
      tags: buckets(tagCounts, limit: 60),
      recordKinds: buckets(kindCounts),
      states: buckets(stateCounts)
    )
  }

  func getItem(
    id: UUID, collection: String?, allowedCollections: [String]?
  ) async throws -> MemoryDetail {
    let page = try await query(MemoryQuery(
      collections: allowedCollections, state: "all", limit: 250
    ))
    guard let entry = page.items.first(where: { $0.id == id }) else {
      throw ArisooError.notFound("Memory entry not found.")
    }
    return MemoryDetail(entry: entry, neighbors: MemoryGraphBuilder.neighbors(for: entry, among: page.items))
  }

  func create(_ req: MemoryCreateRequest) async throws -> MemoryEntry {
    throw ArisooError.executionFailed("Memory creation is not supported by this provider.")
  }

  func reviseExtended(
    _ req: MemoryReviseRequest, allowedCollections: [String]?
  ) async throws -> MemoryEntry {
    guard let rev = req.revision else {
      throw ArisooError.invalidData("Memory revision UUID is required.")
    }
    return try await revise(
      id: req.id, revision: rev, content: req.content, archive: req.archive ?? false
    )
  }

  func link(
    _ req: MemoryLinkRequest, allowedCollections: [String]?
  ) async throws -> MemoryEntry {
    throw ArisooError.executionFailed("Memory linking is not supported by this provider.")
  }

  func graph(_ req: MemoryGraphRequest) async throws -> MemoryGraph {
    let page = try await query(MemoryQuery(
      collections: req.collections, namespace: req.namespace,
      state: "all", query: req.query, limit: req.limit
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

  func telemetry(collections: [String]?) async throws -> MemoryStoreTelemetry {
    let page = try await query(MemoryQuery(
      collections: collections, state: "all", limit: 250, offset: 0
    ))
    var colCounts: [String: Int] = [:]
    var stateCounts: [String: Int] = [:]
    var kindCounts: [String: Int] = [:]
    var scopeCounts: [String: Int] = [:]
    var tiers: [String: Int] = [:]
    var dreamCount = 0
    for entry in page.items {
      let col = entry.collection ?? "local"
      colCounts[col, default: 0] += 1
      let st = (entry.state ?? (entry.archived ? "archived" : "active")).lowercased()
      stateCounts[st, default: 0] += 1
      if let rk = entry.recordKind, !rk.isEmpty { kindCounts[rk, default: 0] += 1 }
      if let sc = entry.scope, !sc.isEmpty { scopeCounts[sc, default: 0] += 1 }
      if let tier = entry.tier, !tier.isEmpty { tiers[tier, default: 0] += 1 }
      if entry.isDream || entry.tier?.lowercased() == "dream" { dreamCount += 1 }
    }
    func toBuckets(_ map: [String: Int]) -> [MemoryFacetBucket] {
      map.map { MemoryFacetBucket(value: $0.key, count: $0.value) }
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0.value < $1.value }
    }
    let activeCols = collections ?? (configuredCollections.isEmpty ? colCounts.keys.sorted() : configuredCollections)
    return MemoryStoreTelemetry(
      collections: activeCols,
      collectionCounts: colCounts,
      totalPoints: page.total,
      facets: MemoryTelemetryFacets(
        state: toBuckets(stateCounts),
        recordKind: toBuckets(kindCounts),
        entityKind: [MemoryFacetBucket(value: "memory", count: page.total)],
        scope: toBuckets(scopeCounts)
      ),
      summary: MemoryTelemetrySummary(
        active: stateCounts["active", default: 0],
        archived: stateCounts["archived", default: 0],
        retracted: stateCounts["retracted", default: 0],
        dreamSampled: dreamCount,
        sampleSize: page.items.count,
        tiersSampled: tiers
      )
    )
  }

  func streamCollectionCounts(collections: [String]?) async throws -> [String: Int] {
    let page = try await query(MemoryQuery(
      collections: collections, state: "all", limit: 250, offset: 0
    ))
    var counts: [String: Int] = [:]
    for col in (collections ?? configuredCollections) { counts[col] = 0 }
    for entry in page.items {
      counts[entry.collection ?? "local", default: 0] += 1
    }
    return counts
  }

  func workItems(_ filter: WorkItemQuery) async throws -> WorkItemListResponse {
    WorkItemListResponse(items: [], legacyItems: [], legacyCount: 0, collections: filter.collections ?? configuredCollections)
  }

  func workItemDetail(
    taskRef: String,
    collection: String?,
    project: String?,
    allowedCollections: [String]?,
    includeLegacy: Bool,
    cursor: String?
  ) async throws -> WorkItemDetailResponse {
    throw ArisooError.notFound("Work item '\(taskRef)' not found.")
  }

  func workItemDAG(
    focusRef: String?,
    collection: String?,
    project: String?,
    allowedCollections: [String]?,
    maxDepth: Int,
    includeMemories: Bool,
    cursor: String?
  ) async throws -> WorkItemDAGResponse {
    WorkItemDAGResponse(nodes: [], edges: [], includeMemories: includeMemories)
  }
}

/// Deterministic bounded graph builder shared by `FileMemoryStore` and `QdrantMemoryStore`.
public enum MemoryGraphBuilder {
  public static func build(
    entries: [MemoryEntry],
    focusID: UUID? = nil,
    focusHops: Int = 1,
    includeSharedTags: Bool = false,
    includeClusters: Bool? = nil,
    limit: Int = 80
  ) -> MemoryGraph {
    let effectiveLimit = max(1, min(limit, 220))
    let capped = Array(entries.prefix(effectiveLimit))
    guard !capped.isEmpty else {
      return MemoryGraph(nodes: [], edges: [], clusters: [], totalMemories: 0)
    }

    var nodes: [String: MemoryGraphNode] = [:]
    var edges: [MemoryGraphEdge] = []
    var seenEdges = Set<String>()
    var byID: [String: String] = [:]
    var byNodeID: [String: String] = [:]
    var clusterCounts: [String: (label: String, members: [String])] = [:]

    for entry in capped {
      let key = entry.id.uuidString
      byID[key] = key
      byID[key.lowercased()] = key
      if let nid = entry.nodeID, !nid.isEmpty { byNodeID[nid] = key }
      let dispNS = MemoryNamespaceFormatter.display(entry.namespace, collection: entry.collection)
      let cluster = MemoryNamespaceFormatter.cluster(for: entry.namespace, collection: entry.collection)
      clusterCounts[cluster.key, default: (label: cluster.label, members: [])].members.append(key)
      let nodeState = entry.state ?? (entry.archived ? "archived" : "active")
      let dreamFlag = entry.isDream
        || entry.tier?.lowercased() == "dream"
        || entry.tags.contains { $0.lowercased() == "dream" }
      nodes[key] = MemoryGraphNode(
        id: key,
        kind: "memory",
        label: entry.title,
        namespace: entry.namespace,
        displayNamespace: dispNS,
        collection: entry.collection,
        recordKind: entry.recordKind,
        archived: entry.archived,
        tags: entry.tags,
        clusterKey: cluster.key,
        clusterLabel: cluster.label,
        accessCount: entry.accessCount,
        state: nodeState,
        isDream: dreamFlag,
        createdAt: entry.createdAt,
        updatedAt: entry.updatedAt,
        supersedesID: entry.supersedesID,
        snippet: ArtesianTelemetryReader.cleanSnippet(entry.content, maxLength: 180),
        tier: entry.tier,
        okfType: entry.okfType,
        trustTier: entry.trustTier,
        staleAfter: entry.staleAfter,
        expiresAt: entry.expiresAt,
        hasContradiction: entry.hasContradiction || entry.relations.contains { $0.predicate.lowercased() == "contradicts" }
      )
    }

    func addEdge(from: String, to: String, kind: String, label: String) {
      guard from != to else { return }
      let sig = "\(from)|\(to)|\(kind)|\(label)"
      guard seenEdges.insert(sig).inserted else { return }
      edges.append(MemoryGraphEdge(from: from, to: to, kind: kind, label: label))
    }

    var extraCount = 0
    let maxExtras = 40
    for entry in capped {
      let from = entry.id.uuidString
      if let sup = entry.supersedesID, !sup.isEmpty {
        if let target = resolveReference(sup, byNodeID: byNodeID, byID: byID) {
          addEdge(from: from, to: target, kind: "supersedes", label: "supersedes")
        }
      }
      if let ev = entry.evidenceRef, !ev.isEmpty {
        let evKey = "ev:" + ev
        if nodes[evKey] == nil, extraCount < maxExtras {
          extraCount += 1
          nodes[evKey] = MemoryGraphNode(id: evKey, kind: "evidence", label: ev)
        }
        if nodes[evKey] != nil {
          addEdge(from: from, to: evKey, kind: "evidence", label: "evidence")
        }
      }
      for rel in entry.relations {
        if let target = resolveRelationTarget(rel, byNodeID: byNodeID, byID: byID) {
          addEdge(from: from, to: target, kind: "relation", label: rel.predicate)
        } else if !rel.object.isEmpty {
          let trimmedObj = rel.object.trimmingCharacters(in: .whitespacesAndNewlines)
          if trimmedObj.lowercased().hasPrefix("node:") { continue }
          let label = String(trimmedObj.prefix(42))
          let entKey = "ent:" + label.lowercased()
          if nodes[entKey] == nil, extraCount < maxExtras {
            extraCount += 1
            nodes[entKey] = MemoryGraphNode(id: entKey, kind: "entity", label: label)
          }
          if nodes[entKey] != nil {
            addEdge(from: from, to: entKey, kind: "relation", label: rel.predicate)
          }
        }
      }
    }

    let explicitEdgeCount = edges.count
    let autoSharedTags = !includeSharedTags && explicitEdgeCount == 0
    let shouldEmitSharedTags = includeSharedTags || autoSharedTags

    if shouldEmitSharedTags {
      var byTag: [String: [String]] = [:]
      for entry in capped {
        let entryKey = entry.id.uuidString
        for rawTag in Set(entry.tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        where !rawTag.isEmpty {
          byTag[rawTag, default: []].append(entryKey)
        }
      }
      let maxTagShareCount = capped.count >= 5 ? Int(floor(Double(capped.count) * 0.40)) : capped.count
      let maxTagDegreePerNode = 4
      let maxTotalTagEdges = 80
      var tagDegree: [String: Int] = [:]
      var tagEdges = 0

      // Sort rarest tags first for higher-signal edges.
      let sortedTags = byTag.sorted {
        if $0.value.count != $1.value.count { return $0.value.count < $1.value.count }
        return $0.key < $1.key
      }
      for (tag, rawIDs) in sortedTags {
        let ids = rawIDs.sorted()
        guard ids.count >= 2, ids.count <= max(2, maxTagShareCount) else { continue }
        for i in 0..<(ids.count - 1) {
          let a = ids[i]
          let b = ids[i + 1]
          guard tagDegree[a, default: 0] < maxTagDegreePerNode,
            tagDegree[b, default: 0] < maxTagDegreePerNode
          else { continue }
          let prev = edges.count
          addEdge(from: a, to: b, kind: "shared_tag", label: "#" + tag)
          if edges.count > prev {
            tagDegree[a, default: 0] += 1
            tagDegree[b, default: 0] += 1
            tagEdges += 1
            if tagEdges >= maxTotalTagEdges { break }
          }
        }
        if tagEdges >= maxTotalTagEdges { break }
      }
    }

    let autoClusters = (includeClusters == nil) && explicitEdgeCount == 0
    let shouldEmitClusterEdges = includeClusters ?? autoClusters
    if shouldEmitClusterEdges {
      for (clusterKey, info) in clusterCounts.sorted(by: { $0.key < $1.key })
      where info.members.count >= 2 {
        let hubID = "cluster:" + clusterKey
        if nodes[hubID] == nil {
          nodes[hubID] = MemoryGraphNode(
            id: hubID,
            kind: "cluster",
            label: info.label,
            clusterKey: clusterKey,
            clusterLabel: info.label
          )
        }
        for member in info.members {
          addEdge(from: member, to: hubID, kind: "cluster", label: info.label)
        }
      }
    }

    if let focusID {
      let fKey = focusID.uuidString
      if nodes[fKey] != nil {
        let maxHops = max(1, min(focusHops, 2))
        var adj: [String: Set<String>] = [:]
        for edge in edges where edge.kind != "cluster" {
          adj[edge.from, default: []].insert(edge.to)
          adj[edge.to, default: []].insert(edge.from)
        }
        var keep = Set<String>([fKey])
        var frontier = Set<String>([fKey])
        for _ in 0..<maxHops {
          var nextFrontier = Set<String>()
          for node in frontier {
            for nbr in adj[node, default: []] where !keep.contains(nbr) {
              keep.insert(nbr)
              nextFrontier.insert(nbr)
            }
          }
          frontier = nextFrontier
          if frontier.isEmpty { break }
        }
        edges = edges.filter { $0.kind != "cluster" && keep.contains($0.from) && keep.contains($0.to) }
        nodes = nodes.filter { keep.contains($0.key) }
      }
    }

    var deg: [String: Int] = [:]
    for edge in edges {
      deg[edge.from, default: 0] += 1
      deg[edge.to, default: 0] += 1
    }
    let finalNodes = nodes.values.map { n -> MemoryGraphNode in
      var copy = n
      copy.degree = deg[n.id, default: 0]
      return copy
    }.sorted { $0.degree != $1.degree ? $0.degree > $1.degree : $0.id < $1.id }

    var finalClusterCounts: [String: (label: String, count: Int)] = [:]
    for node in finalNodes where node.kind == "memory" {
      if let ck = node.clusterKey, let cl = node.clusterLabel {
        finalClusterCounts[ck] = (label: cl, count: (finalClusterCounts[ck]?.count ?? 0) + 1)
      }
    }
    let clusters = finalClusterCounts.map {
      MemoryGraphCluster(key: $0.key, label: $0.value.label, count: $0.value.count)
    }.sorted { $0.count != $1.count ? $0.count > $1.count : $0.label < $1.label }

    return MemoryGraph(
      nodes: finalNodes,
      edges: edges,
      clusters: clusters,
      totalMemories: capped.count,
      autoSharedTags: autoSharedTags,
      autoClusters: autoClusters
    )
  }

  private static func resolveReference(
    _ raw: String,
    byNodeID: [String: String],
    byID: [String: String]
  ) -> String? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    var candidates = [trimmed]
    if trimmed.hasPrefix("node:") {
      let stripped = String(trimmed.dropFirst(5))
      if !stripped.isEmpty { candidates.append(stripped) }
    }
    for cand in candidates {
      if let hit = byNodeID[cand] ?? byID[cand] ?? byID[cand.lowercased()] {
        return hit
      }
    }
    return nil
  }

  private static func resolveRelationTarget(
    _ rel: MemoryRelation,
    byNodeID: [String: String],
    byID: [String: String]
  ) -> String? {
    if let tid = rel.targetID, let hit = resolveReference(tid, byNodeID: byNodeID, byID: byID) {
      return hit
    }
    if !rel.object.isEmpty, let hit = resolveReference(rel.object, byNodeID: byNodeID, byID: byID) {
      return hit
    }
    return nil
  }

  public static func neighbors(
    for entry: MemoryEntry, among all: [MemoryEntry]
  ) -> [MemoryNeighborSummary] {
    var out: [MemoryNeighborSummary] = []
    var seen = Set<String>()
    func appendUnique(_ item: MemoryNeighborSummary) {
      let sig = "\(item.id)|\(item.relation)|\(item.direction)"
      if seen.insert(sig).inserted { out.append(item) }
    }

    var byID: [String: MemoryEntry] = [:]
    var byIDKey: [String: String] = [:]
    var byNode: [String: MemoryEntry] = [:]
    var byNodeKey: [String: String] = [:]
    for candidate in all {
      let key = candidate.id.uuidString
      let lower = key.lowercased()
      if byID[lower] == nil {
        byID[lower] = candidate
        byIDKey[key] = key
        byIDKey[lower] = key
      }
      if let nid = candidate.nodeID, !nid.isEmpty, byNode[nid] == nil {
        byNode[nid] = candidate
        byNodeKey[nid] = key
      }
    }

    if let ev = entry.evidenceRef, !ev.isEmpty {
      appendUnique(MemoryNeighborSummary(
        id: ev, kind: "evidence", label: ev, relation: "evidence", direction: "out"
      ))
    }
    if let sup = entry.supersedesID, !sup.isEmpty {
      let resolvedKey = resolveReference(sup, byNodeID: byNodeKey, byID: byIDKey)
      let t = resolvedKey.flatMap { byID[$0.lowercased()] }
      appendUnique(MemoryNeighborSummary(
        id: t?.id.uuidString ?? sup, kind: "memory",
        label: t?.title ?? sup, relation: "supersedes", direction: "out"
      ))
    }
    for rel in entry.relations {
      let resolvedKey = resolveRelationTarget(rel, byNodeID: byNodeKey, byID: byIDKey)
      let t = resolvedKey.flatMap { byID[$0.lowercased()] }
      appendUnique(MemoryNeighborSummary(
        id: t?.id.uuidString ?? rel.object,
        kind: t == nil ? "entity" : "memory",
        label: t?.title ?? rel.object,
        relation: rel.predicate,
        direction: "out"
      ))
    }

    // Incoming (bidirectional) neighbors: any other entry pointing to `entry`.
    let selfKey = entry.id.uuidString
    for other in all where other.id != entry.id {
      if let sup = other.supersedesID, !sup.isEmpty,
        resolveReference(sup, byNodeID: byNodeKey, byID: byIDKey) == selfKey
      {
        appendUnique(MemoryNeighborSummary(
          id: other.id.uuidString, kind: "memory",
          label: other.title, relation: "supersedes", direction: "in"
        ))
      }
      for rel in other.relations {
        if resolveRelationTarget(rel, byNodeID: byNodeKey, byID: byIDKey) == selfKey {
          appendUnique(MemoryNeighborSummary(
            id: other.id.uuidString, kind: "memory",
            label: other.title, relation: rel.predicate, direction: "in"
          ))
        }
      }
    }
    return out
  }
}

/// Uses a project-local JSON store with atomic revision and cross-process writer exclusion.
public actor FileMemoryStore: MemoryStoreProvider {
  private let file: URL
  public nonisolated let configuredCollections: [String]

  public init(file: URL, collections: [String] = []) {
    self.file = file
    self.configuredCollections = collections
  }

  public func search(namespace: String?, query: String, archived: Bool) async throws -> [MemoryEntry] {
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

  public static func matchesTier(
    _ requested: String?,
    tier: String?,
    trustTier: String?,
    okfTier: String? = nil,
    isDream: Bool = false
  ) -> Bool {
    guard let raw = requested?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
      return true
    }
    let want = raw.lowercased()
    let t = (tier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let tt = (trustTier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let ot = (okfTier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if t == want || tt == want || ot == want { return true }
    let candidates = [t, tt, ot]
    func anyMatches(_ predicate: (String) -> Bool) -> Bool {
      candidates.contains { !$0.isEmpty && predicate($0) }
    }
    switch want {
    case "t0", "l0":
      return anyMatches {
        $0.hasPrefix("t0") || $0.hasPrefix("l0")
          || $0 == "raw" || $0 == "ephemeral" || $0 == "scratch"
      }
    case "t1", "l1":
      return anyMatches {
        $0.hasPrefix("t1") || $0.hasPrefix("l1")
          || $0 == "working" || $0 == "short_term" || $0 == "session"
      }
    case "t2", "l2":
      return isDream || anyMatches {
        $0.hasPrefix("t2") || $0.hasPrefix("l2")
          || $0 == "long_term" || $0 == "episodic" || $0 == "semantic" || $0 == "dream"
      }
    case "t3", "l3":
      return anyMatches {
        $0.hasPrefix("t3") || $0.hasPrefix("l3")
          || $0 == "okf" || $0 == "verified" || $0 == "procedural"
          || $0 == "canonical" || $0.contains("canonical")
      }
    case "t4", "l4":
      return anyMatches {
        $0.hasPrefix("t4") || $0.hasPrefix("l4")
          || $0 == "archived" || $0 == "cold" || $0 == "evicted"
      }
    default:
      return anyMatches { $0.hasPrefix(want) }
    }
  }

  public func query(_ filter: MemoryQuery) async throws -> MemorySearchPage {
    guard filter.query.utf8.count <= 1024, filter.namespace?.utf8.count ?? 0 <= 256 else {
      throw ArisooError.invalidData("Memory search limit exceeded.")
    }
    let want = filter.state.lowercased()
    var matched = try entries().filter { entry in
      let stateOK = want == "all" || (want == "archived" ? entry.archived : !entry.archived)
      let nsOK = filter.namespace == nil || filter.namespace?.isEmpty == true
        || entry.namespace == filter.namespace
        || entry.namespace.hasPrefix((filter.namespace ?? "") + "/")
      let tagOK = filter.tag == nil || filter.tag?.isEmpty == true
        || entry.tags.contains(filter.tag ?? "")
      let kindOK = filter.recordKind == nil || filter.recordKind?.isEmpty == true
        || entry.recordKind == filter.recordKind
      let tierOK = Self.matchesTier(
        filter.tier, tier: entry.tier, trustTier: entry.trustTier,
        okfTier: entry.okfTier, isDream: entry.isDream
      )
      let colOK = filter.collections == nil || filter.collections?.isEmpty == true
        || (entry.collection.map { filter.collections?.contains($0) == true } ?? true)
      let qOK = filter.query.isEmpty
        || ([entry.title, entry.content, entry.namespace] + entry.tags).contains {
          $0.localizedCaseInsensitiveContains(filter.query)
        }
      return stateOK && nsOK && tagOK && kindOK && tierOK && colOK && qOK
    }
    switch filter.sort {
    case "used":
      matched.sort { ($0.accessCount ?? 0, $0.title) > ($1.accessCount ?? 0, $1.title) }
    case "namespace":
      matched.sort { ($0.namespace, $0.title) < ($1.namespace, $1.title) }
    default:
      matched.sort { ($0.createdAt ?? "", $0.title) > ($1.createdAt ?? "", $1.title) }
    }
    let slice = Array(matched.dropFirst(filter.offset).prefix(filter.limit))
    return MemorySearchPage(
      items: slice,
      total: matched.count,
      hasMore: filter.offset + slice.count < matched.count,
      collections: Array(Set(matched.compactMap(\.collection))).sorted()
    )
  }

  public func create(_ req: MemoryCreateRequest) async throws -> MemoryEntry {
    let content = req.content.trimmingCharacters(in: .whitespacesAndNewlines)
    let ns = req.namespace.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !content.isEmpty, content.utf8.count <= 16_384, !ns.isEmpty, ns.utf8.count <= 256 else {
      throw ArisooError.invalidData("Memory namespace and content are required.")
    }
    return try withLock {
      var list = try entries()
      let derivedTitle = (req.title?.trimmingCharacters(in: .whitespacesAndNewlines))
        .flatMap { $0.isEmpty ? nil : $0 }
        ?? String(content.split(whereSeparator: \.isNewline).first?.prefix(88) ?? Substring(ns))
      let entry = MemoryEntry(
        namespace: ns,
        title: derivedTitle,
        content: content,
        evidenceRef: req.evidenceRef,
        collection: req.collection ?? "local",
        tags: req.tags,
        recordKind: req.recordKind ?? "record",
        tier: req.tier ?? "long_term",
        createdAt: Date.now.ISO8601Format(),
        accessCount: 0
      )
      list.append(entry)
      try persist(list)
      return entry
    }
  }

  public func revise(
    id: UUID, revision: UUID, content: String?, archive: Bool
  ) async throws -> MemoryEntry {
    try await reviseExtended(
      MemoryReviseRequest(id: id, revision: revision, content: content, archive: archive),
      allowedCollections: nil
    )
  }

  public func reviseExtended(
    _ req: MemoryReviseRequest, allowedCollections: [String]?
  ) async throws -> MemoryEntry {
    if let content = req.content {
      guard content.utf8.count <= 16_384 else {
        throw ArisooError.invalidData("Memory revision is too large.")
      }
      if req.archive == false, content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        throw ArisooError.invalidData("Memory revision cannot be empty.")
      }
    }
    return try withLock {
      var list = try entries()
      guard let index = list.firstIndex(where: { $0.id == req.id }) else {
        throw ArisooError.notFound("Memory entry not found.")
      }
      if let rev = req.revision, list[index].revision != rev {
        throw ArisooError.invalidData("Memory entry changed. Reload and retry.")
      }
      if let title = req.title { list[index].title = title }
      if let content = req.content { list[index].content = content }
      if let ns = req.namespace, !ns.isEmpty { list[index].namespace = ns }
      if let tags = req.tags { list[index].tags = tags }
      if let rk = req.recordKind { list[index].recordKind = rk }
      if let ev = req.evidenceRef { list[index].evidenceRef = ev.isEmpty ? nil : ev }
      if let archive = req.archive { list[index].archived = archive }
      list[index].revision = UUID()
      try persist(list)
      return list[index]
    }
  }

  public func link(
    _ req: MemoryLinkRequest, allowedCollections: [String]?
  ) async throws -> MemoryEntry {
    return try withLock {
      var list = try entries()
      guard let index = list.firstIndex(where: { $0.id == req.id }) else {
        throw ArisooError.notFound("Memory entry not found.")
      }
      let rel = MemoryRelation(
        subject: req.subject ?? list[index].title,
        predicate: req.predicate,
        object: req.object,
        targetID: req.targetID
      )
      if req.remove {
        list[index].relations.removeAll {
          $0.predicate == rel.predicate && $0.object == rel.object
        }
        if req.predicate == "supersedes", list[index].supersedesID == (req.targetID ?? req.object) {
          list[index].supersedesID = nil
        }
      } else {
        if !list[index].relations.contains(rel) { list[index].relations.append(rel) }
        if req.predicate == "supersedes" {
          list[index].supersedesID = req.targetID ?? req.object
        }
      }
      list[index].revision = UUID()
      try persist(list)
      return list[index]
    }
  }

  private func withLock<T>(_ body: () throws -> T) throws -> T {
    let lock = open(file.appendingPathExtension("lock").path,
      O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
    guard lock >= 0 else { throw ArisooError.executionFailed("Memory revision lock is unavailable.") }
    defer { close(lock) }
    guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
      throw ArisooError.executionFailed("Memory is being revised. Reload and retry.")
    }
    return try body()
  }

  private func persist(_ list: [MemoryEntry]) throws {
    let data = try JSONEncoder().encode(list)
    guard data.count <= 8 * 1024 * 1024 else { throw ArisooError.invalidData("Memory store is full.") }
    try AtomicFile.write(data, to: file)
  }

  private func entries() throws -> [MemoryEntry] {
    do {
      let attributes = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
      guard attributes.isRegularFile == true, let size = attributes.fileSize, size <= 8 * 1024 * 1024
      else { throw ArisooError.invalidData("Memory store exceeds its size limit.") }
      return try JSONDecoder().decode([MemoryEntry].self, from: Data(contentsOf: file))
    } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
      return []
    }
  }
}
