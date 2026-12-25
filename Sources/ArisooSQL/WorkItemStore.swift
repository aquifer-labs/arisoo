import ArisooCore
import Foundation

/// Qualified unique identity for a work item across collections and scopes.
/// Two projects can independently mint `local:T-001` without colliding.
public struct WorkItemKey: Sendable, Codable, Hashable, Equatable {
  public var collection: String
  public var resolvedScope: String
  public var canonicalTaskRef: String

  public init(collection: String, resolvedScope: String, canonicalTaskRef: String) {
    self.collection = collection
    self.resolvedScope = resolvedScope
    self.canonicalTaskRef = canonicalTaskRef
  }

  public var nodeID: String {
    "work_item:\(canonicalTaskRef)"
  }

  public var compositeID: String {
    "\(collection)|\(resolvedScope)|\(canonicalTaskRef)"
  }

  enum CodingKeys: String, CodingKey {
    case collection
    case resolvedScope = "resolved_scope"
    case canonicalTaskRef = "canonical_task_ref"
  }
}

/// Thrown when `project`/`resolved_scope` is omitted and multiple authorized work items collide.
public struct WorkItemAmbiguityError: Error, Sendable {
  public let taskRef: String
  public let candidates: [WorkItemKey]

  public init(taskRef: String, candidates: [WorkItemKey]) {
    self.taskRef = taskRef
    self.candidates = candidates
  }

  public var localizedDescription: String {
    "Ambiguous work item '\(taskRef)' matches \(candidates.count) authorized scopes. Specify project and/or collection."
  }
}

/// Deterministic helpers for canonical `task_ref` parsing and classification.
public enum TaskRefHelper {
  public static let maxNodeIDChars = 128
  public static let maxTaskRefChars = 118
  public static let knownProviders: Set<String> = [
    "jira", "asana", "notion", "linear", "trello", "gh", "gh-pr", "obs", "local",
  ]
  public static let layer2Predicates: Set<String> = [
    "blocks", "parent_of", "relates_to", "duplicates", "implemented_by",
  ]
  public static let readTimeInverseMap: [String: String] = [
    "blocks": "blocked_by",
    "parent_of": "subtask_of",
    "implemented_by": "implements",
    "duplicates": "duplicated_by",
    "relates_to": "relates_to",
  ]

  /// Normalizes a canonical `<provider>:<key>` reference if valid; returns `nil` for legacy/unprefixed values.
  public static func parseCanonical(_ raw: String) -> (canonical: String, provider: String)? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.unicodeScalars.count <= maxTaskRefChars else { return nil }
    // Reject control chars, whitespace, quotes, query fragments inside task_ref
    for scalar in trimmed.unicodeScalars {
      if scalar.value < 0x21 || scalar.value == 0x7F || scalar == "?" || scalar == "&"
        || scalar == "\"" || scalar == "'"
      {
        return nil
      }
    }
    guard let colon = trimmed.firstIndex(of: ":") else { return nil }
    let rawProvider = String(trimmed[..<colon]).lowercased()
    let rawKey = String(trimmed[trimmed.index(after: colon)...])
    guard !rawProvider.isEmpty, !rawKey.isEmpty, isValidProvider(rawProvider) else { return nil }

    let normalizedKey: String
    switch rawProvider {
    case "local":
      let upper = rawKey.uppercased()
      if upper.hasPrefix("T-"), let num = Int(upper.dropFirst(2)), num >= 0 {
        normalizedKey = String(format: "T-%03d", num)
      } else {
        return nil
      }
    case "jira", "asana", "notion", "linear", "trello":
      normalizedKey = rawKey.uppercased()
    case "gh", "gh-pr":
      guard let hash = rawKey.firstIndex(of: "#") else { return nil }
      let repoPart = String(rawKey[..<hash]).lowercased()
      let numPart = String(rawKey[rawKey.index(after: hash)...])
      guard repoPart.contains("/"), !numPart.isEmpty, numPart.allSatisfy(\.isNumber) else { return nil }
      normalizedKey = "\(repoPart)#\(numPart)"
    case "obs":
      guard !rawKey.contains("\\"), !rawKey.contains(".."), !rawKey.hasPrefix("/") else { return nil }
      normalizedKey = rawKey
    default:
      normalizedKey = rawKey
    }

    let canonical = "\(rawProvider):\(normalizedKey)"
    guard canonical.unicodeScalars.count <= maxTaskRefChars,
      ("work_item:\(canonical)").unicodeScalars.count <= maxNodeIDChars
    else { return nil }
    return (canonical, rawProvider)
  }

  /// Strips an optional `work_item:` prefix and normalizes if canonical.
  public static func normalizeInputRef(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let stripped = trimmed.hasPrefix("work_item:") ? String(trimmed.dropFirst(10)) : trimmed
    return parseCanonical(stripped)?.canonical ?? stripped
  }

  private static func isValidProvider(_ provider: String) -> Bool {
    if knownProviders.contains(provider) { return true }
    guard let first = provider.first, first.isLowercase || first.isNumber else { return false }
    var prevDash = false
    for ch in provider {
      if ch.isLowercase || ch.isNumber {
        prevDash = false
      } else if ch == "-" && !prevDash {
        prevDash = true
      } else {
        return false
      }
    }
    return !prevDash
  }
}

/// Final-parsed-URL validator implementing `spec_task_spine.md` §5.1.1.
public enum WorkItemURLValidator {
  public struct Policy: Sendable, Equatable {
    public var allowedOrigins: [String]
    public var allowLoopbackHTTP: Bool

    public init(allowedOrigins: [String] = [], allowLoopbackHTTP: Bool = false) {
      self.allowedOrigins = allowedOrigins
      self.allowLoopbackHTTP = allowLoopbackHTTP
    }
  }

  public struct ValidationResult: Sendable, Equatable {
    public let url: String?
    public let isValid: Bool
    public let reason: String?

    public static func valid(_ url: String) -> ValidationResult {
      ValidationResult(url: url, isValid: true, reason: nil)
    }

    public static func invalid(_ reason: String) -> ValidationResult {
      ValidationResult(url: nil, isValid: false, reason: reason)
    }
  }

  private static let allowedObsidianQueryKeys: Set<String> = ["vault", "file", "heading"]
  private static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost", "::1", "[::1]"]

  /// Strictly validates a candidate final URL after any template interpolation.
  /// Returns `ValidationResult.invalid(...)` on any policy violation so callers degrade to inert text.
  public static func validate(
    _ raw: String?,
    policy: Policy = Policy()
  ) -> ValidationResult {
    guard let raw else { return .invalid("empty") }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .invalid("empty") }

    // 1. Reject control characters and backslashes on raw input.
    for scalar in raw.unicodeScalars {
      if scalar.value < 0x20 || scalar.value == 0x7F {
        return .invalid("control character")
      }
    }
    if trimmed.contains("\\") {
      return .invalid("backslash")
    }
    let lowerRaw = trimmed.lowercased()
    if lowerRaw.contains("%2e%2e") || lowerRaw.contains("%2f..") || lowerRaw.contains("..%2f") {
      return .invalid("encoded traversal")
    }
    if lowerRaw.contains("%5c") {
      return .invalid("encoded backslash")
    }

    guard let components = URLComponents(string: trimmed),
      let scheme = components.scheme?.lowercased(),
      !scheme.isEmpty
    else {
      return .invalid("malformed url")
    }

    // Reject userinfo (`user:pass@` or `user@`).
    if components.user != nil || components.password != nil
      || components.percentEncodedUser != nil || components.percentEncodedPassword != nil
    {
      return .invalid("userinfo forbidden")
    }

    // Check raw and decoded path traversal segments.
    let decodedPath = components.path
    if containsTraversalSegment(components.percentEncodedPath) || containsTraversalSegment(decodedPath) {
      return .invalid("path traversal")
    }

    if scheme == "obsidian" {
      guard let host = components.host?.lowercased(), host == "open" else {
        return .invalid("obsidian action not allowed")
      }
      let items = components.queryItems ?? []
      for item in items {
        let key = item.name.lowercased()
        guard allowedObsidianQueryKeys.contains(key) else {
          return .invalid("obsidian query key not allowed")
        }
        if key == "file", let fileVal = item.value {
          if fileVal.hasPrefix("/") || fileVal.contains("\\")
            || fileVal.lowercased().contains("%2e%2e")
            || containsTraversalSegment(fileVal)
          {
            return .invalid("obsidian file path invalid")
          }
        }
      }
      guard let parsed = components.url else { return .invalid("obsidian url invalid") }
      return .valid(parsed.absoluteString)
    }

    guard scheme == "https" || scheme == "http" else {
      return .invalid("disallowed scheme")
    }
    guard let host = components.host?.lowercased(), !host.isEmpty else {
      return .invalid("missing host")
    }

    let isLoopback = loopbackHosts.contains(host)
    if scheme == "http" {
      guard policy.allowLoopbackHTTP && isLoopback else {
        return .invalid("plaintext http forbidden")
      }
    }

    let effectivePort = components.port ?? (scheme == "https" ? 443 : 80)
    let allowedSet = policy.allowedOrigins.compactMap { parseOrigin($0, allowLoopbackHTTP: policy.allowLoopbackHTTP) }
    guard !allowedSet.isEmpty else {
      return .invalid("no allowed origins configured")
    }
    guard allowedSet.contains(where: { $0.scheme == scheme && $0.host == host && $0.port == effectivePort }) else {
      return .invalid("origin not allowlisted")
    }
    guard let parsed = components.url else { return .invalid("invalid url") }
    return .valid(parsed.absoluteString)
  }

  /// Strict RFC 3986 path-segment percent encoding for template substitutions.
  public static func encodePathSegment(_ raw: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
  }

  private static func containsTraversalSegment(_ path: String) -> Bool {
    path.split(separator: "/").contains { seg in
      let s = seg.lowercased()
      return s == ".." || s == "%2e%2e" || s == ".%2e" || s == "%2e."
    }
  }

  private static func parseOrigin(
    _ raw: String,
    allowLoopbackHTTP: Bool
  ) -> (scheme: String, host: String, port: Int)? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let comps = URLComponents(string: trimmed),
      let scheme = comps.scheme?.lowercased(),
      let host = comps.host?.lowercased(),
      !host.isEmpty,
      comps.user == nil, comps.password == nil
    else { return nil }
    if scheme == "http" && !(allowLoopbackHTTP && loopbackHosts.contains(host)) {
      return nil
    }
    guard scheme == "https" || scheme == "http" else { return nil }
    let port = comps.port ?? (scheme == "https" ? 443 : 80)
    return (scheme, host, port)
  }
}

/// Summary row for `GET /api/memory/work-items`.
public struct WorkItemSummary: Sendable, Codable, Equatable {
  public var key: WorkItemKey
  public var provider: String
  public var status: String
  public var title: String
  public var externalURL: String?
  public var externalURLValid: Bool
  public var sourceLocator: String?
  public var secondaryRefs: [String]
  public var parentRef: String?
  public var partOfCount: Int
  public var associatedCount: Int
  public var edgeCount: Int
  public var hasContradictions: Bool
  public var lastActivityAt: String?
  public var isLegacy: Bool
  public var hasWorkItemRecord: Bool

  public init(
    key: WorkItemKey,
    provider: String,
    status: String = "todo",
    title: String,
    externalURL: String? = nil,
    externalURLValid: Bool = false,
    sourceLocator: String? = nil,
    secondaryRefs: [String] = [],
    parentRef: String? = nil,
    partOfCount: Int = 0,
    associatedCount: Int = 0,
    edgeCount: Int = 0,
    hasContradictions: Bool = false,
    lastActivityAt: String? = nil,
    isLegacy: Bool = false,
    hasWorkItemRecord: Bool = false
  ) {
    self.key = key
    self.provider = provider
    self.status = status
    self.title = title
    self.externalURL = externalURL
    self.externalURLValid = externalURLValid
    self.sourceLocator = sourceLocator
    self.secondaryRefs = secondaryRefs
    self.parentRef = parentRef
    self.partOfCount = partOfCount
    self.associatedCount = associatedCount
    self.edgeCount = edgeCount
    self.hasContradictions = hasContradictions
    self.lastActivityAt = lastActivityAt
    self.isLegacy = isLegacy
    self.hasWorkItemRecord = hasWorkItemRecord
  }

  enum CodingKeys: String, CodingKey {
    case key, provider, status, title
    case externalURL = "external_url"
    case externalURLValid = "external_url_valid"
    case sourceLocator = "source_locator"
    case secondaryRefs = "secondary_refs"
    case parentRef = "parent_ref"
    case partOfCount = "part_of_count"
    case associatedCount = "associated_count"
    case edgeCount = "edge_count"
    case hasContradictions = "has_contradictions"
    case lastActivityAt = "last_activity_at"
    case isLegacy = "is_legacy"
    case hasWorkItemRecord = "has_work_item_record"
  }
}

/// Response envelope for `GET /api/memory/work-items`.
public struct WorkItemListResponse: Sendable, Codable, Equatable {
  public var items: [WorkItemSummary]
  public var legacyItems: [WorkItemSummary]
  public var legacyCount: Int
  public var collections: [String]
  public var nextCursor: String?
  public var incomplete: Bool
  public var totalScanned: Int

  public init(
    items: [WorkItemSummary],
    legacyItems: [WorkItemSummary] = [],
    legacyCount: Int = 0,
    collections: [String] = [],
    nextCursor: String? = nil,
    incomplete: Bool = false,
    totalScanned: Int = 0
  ) {
    self.items = items
    self.legacyItems = legacyItems
    self.legacyCount = legacyCount
    self.collections = collections
    self.nextCursor = nextCursor
    self.incomplete = incomplete
    self.totalScanned = totalScanned
  }

  enum CodingKeys: String, CodingKey {
    case items, collections, incomplete
    case legacyItems = "legacy_items"
    case legacyCount = "legacy_count"
    case nextCursor = "next_cursor"
    case totalScanned = "total_scanned"
  }
}

/// Layer 2 edge (forward stored or read-time computed inverse).
public struct WorkItemEdge: Sendable, Codable, Equatable {
  public var from: WorkItemKey
  public var to: WorkItemKey?
  public var toRef: String
  public var predicate: String
  public var direction: String
  public var isComputedInverse: Bool
  public var source: String

  public init(
    from: WorkItemKey,
    to: WorkItemKey? = nil,
    toRef: String,
    predicate: String,
    direction: String,
    isComputedInverse: Bool = false,
    source: String = "relation"
  ) {
    self.from = from
    self.to = to
    self.toRef = toRef
    self.predicate = predicate
    self.direction = direction
    self.isComputedInverse = isComputedInverse
    self.source = source
  }

  enum CodingKeys: String, CodingKey {
    case from, to, predicate, direction, source
    case toRef = "to_ref"
    case isComputedInverse = "is_computed_inverse"
  }
}

/// Chronological cross-session traceability row for a work item.
public struct WorkItemTimelineEvent: Sendable, Codable, Equatable {
  public var id: UUID
  public var nodeID: String?
  public var collection: String
  public var scope: String
  public var title: String
  public var content: String
  public var timestamp: String?
  public var eventStart: String?
  public var eventEnd: String?
  public var sessionID: String?
  public var agentID: String?
  public var recordKind: String?
  public var okfType: String?
  public var linkKind: String
  public var supersedesID: String?
  public var hasContradiction: Bool
  public var evidenceRef: String?
  public var sources: [String]
  public var verified: [String]

  public init(
    id: UUID,
    nodeID: String? = nil,
    collection: String,
    scope: String,
    title: String,
    content: String,
    timestamp: String? = nil,
    eventStart: String? = nil,
    eventEnd: String? = nil,
    sessionID: String? = nil,
    agentID: String? = nil,
    recordKind: String? = nil,
    okfType: String? = nil,
    linkKind: String,
    supersedesID: String? = nil,
    hasContradiction: Bool = false,
    evidenceRef: String? = nil,
    sources: [String] = [],
    verified: [String] = []
  ) {
    self.id = id
    self.nodeID = nodeID
    self.collection = collection
    self.scope = scope
    self.title = title
    self.content = content
    self.timestamp = timestamp
    self.eventStart = eventStart
    self.eventEnd = eventEnd
    self.sessionID = sessionID
    self.agentID = agentID
    self.recordKind = recordKind
    self.okfType = okfType
    self.linkKind = linkKind
    self.supersedesID = supersedesID
    self.hasContradiction = hasContradiction
    self.evidenceRef = evidenceRef
    self.sources = sources
    self.verified = verified
  }

  enum CodingKeys: String, CodingKey {
    case id, collection, scope, title, content, timestamp, sources, verified
    case nodeID = "node_id"
    case eventStart = "event_start"
    case eventEnd = "event_end"
    case sessionID = "session_id"
    case agentID = "agent_id"
    case recordKind = "record_kind"
    case okfType = "okf_type"
    case linkKind = "link_kind"
    case supersedesID = "supersedes_id"
    case hasContradiction = "has_contradiction"
    case evidenceRef = "evidence_ref"
  }
}

/// Response envelope for `GET /api/memory/work-items/detail`.
public struct WorkItemDetailResponse: Sendable, Codable, Equatable {
  public var key: WorkItemKey
  public var title: String?
  public var provider: String
  public var status: String?
  public var externalURL: String?
  public var externalURLValid: Bool
  public var sourceLocator: String?
  public var secondaryRefs: [String]
  public var parentRef: String?
  public var hasWorkItemRecord: Bool
  public var outgoingEdges: [WorkItemEdge]
  public var incomingEdges: [WorkItemEdge]
  public var timeline: [WorkItemTimelineEvent]
  public var nextCursor: String?
  public var incomplete: Bool

  public init(
    key: WorkItemKey,
    title: String? = nil,
    provider: String,
    status: String? = nil,
    externalURL: String? = nil,
    externalURLValid: Bool = false,
    sourceLocator: String? = nil,
    secondaryRefs: [String] = [],
    parentRef: String? = nil,
    hasWorkItemRecord: Bool = false,
    outgoingEdges: [WorkItemEdge] = [],
    incomingEdges: [WorkItemEdge] = [],
    timeline: [WorkItemTimelineEvent] = [],
    nextCursor: String? = nil,
    incomplete: Bool = false
  ) {
    self.key = key
    self.title = title
    self.provider = provider
    self.status = status
    self.externalURL = externalURL
    self.externalURLValid = externalURLValid
    self.sourceLocator = sourceLocator
    self.secondaryRefs = secondaryRefs
    self.parentRef = parentRef
    self.hasWorkItemRecord = hasWorkItemRecord
    self.outgoingEdges = outgoingEdges
    self.incomingEdges = incomingEdges
    self.timeline = timeline
    self.nextCursor = nextCursor
    self.incomplete = incomplete
  }

  enum CodingKeys: String, CodingKey {
    case key, title, provider, status, timeline, incomplete
    case externalURL = "external_url"
    case externalURLValid = "external_url_valid"
    case sourceLocator = "source_locator"
    case secondaryRefs = "secondary_refs"
    case parentRef = "parent_ref"
    case hasWorkItemRecord = "has_work_item_record"
    case outgoingEdges = "outgoing_edges"
    case incomingEdges = "incoming_edges"
    case nextCursor = "next_cursor"
  }
}

/// Node in `GET /api/memory/work-items/dag`.
public struct WorkItemDAGNode: Sendable, Codable, Equatable {
  public var id: String
  public var key: WorkItemKey
  public var kind: String
  public var label: String
  public var provider: String?
  public var status: String?
  public var externalURL: String?
  public var blockedByCount: Int
  public var blocksCount: Int
  public var inCycle: Bool
  public var isBlockerRoot: Bool
  public var isLegacy: Bool
  public var memoryID: String?
  public var satelliteTruncatedCount: Int

  public init(
    id: String,
    key: WorkItemKey,
    kind: String = "work_item",
    label: String,
    provider: String? = nil,
    status: String? = nil,
    externalURL: String? = nil,
    blockedByCount: Int = 0,
    blocksCount: Int = 0,
    inCycle: Bool = false,
    isBlockerRoot: Bool = false,
    isLegacy: Bool = false,
    memoryID: String? = nil,
    satelliteTruncatedCount: Int = 0
  ) {
    self.id = id
    self.key = key
    self.kind = kind
    self.label = label
    self.provider = provider
    self.status = status
    self.externalURL = externalURL
    self.blockedByCount = blockedByCount
    self.blocksCount = blocksCount
    self.inCycle = inCycle
    self.isBlockerRoot = isBlockerRoot
    self.isLegacy = isLegacy
    self.memoryID = memoryID
    self.satelliteTruncatedCount = satelliteTruncatedCount
  }

  enum CodingKeys: String, CodingKey {
    case id, key, kind, label, provider, status
    case externalURL = "external_url"
    case blockedByCount = "blocked_by_count"
    case blocksCount = "blocks_count"
    case inCycle = "in_cycle"
    case isBlockerRoot = "is_blocker_root"
    case isLegacy = "is_legacy"
    case memoryID = "memory_id"
    case satelliteTruncatedCount = "satellite_truncated_count"
  }
}

/// Directed edge in `GET /api/memory/work-items/dag`.
public struct WorkItemDAGEdge: Sendable, Codable, Equatable {
  public var from: String
  public var to: String
  public var predicate: String
  public var layer: Int
  public var fromParentRef: Bool

  public init(from: String, to: String, predicate: String, layer: Int = 2, fromParentRef: Bool = false) {
    self.from = from
    self.to = to
    self.predicate = predicate
    self.layer = layer
    self.fromParentRef = fromParentRef
  }

  enum CodingKeys: String, CodingKey {
    case from, to, predicate, layer
    case fromParentRef = "from_parent_ref"
  }
}

/// Response envelope for `GET /api/memory/work-items/dag`.
public struct WorkItemDAGResponse: Sendable, Codable, Equatable {
  public var nodes: [WorkItemDAGNode]
  public var edges: [WorkItemDAGEdge]
  public var cycles: [[String]]
  public var hasCycles: Bool
  public var focusKey: WorkItemKey?
  public var includeMemories: Bool
  public var nextCursor: String?
  public var incomplete: Bool

  public init(
    nodes: [WorkItemDAGNode],
    edges: [WorkItemDAGEdge],
    cycles: [[String]] = [],
    hasCycles: Bool = false,
    focusKey: WorkItemKey? = nil,
    includeMemories: Bool = false,
    nextCursor: String? = nil,
    incomplete: Bool = false
  ) {
    self.nodes = nodes
    self.edges = edges
    self.cycles = cycles
    self.hasCycles = hasCycles
    self.focusKey = focusKey
    self.includeMemories = includeMemories
    self.nextCursor = nextCursor
    self.incomplete = incomplete
  }

  enum CodingKeys: String, CodingKey {
    case nodes, edges, cycles
    case hasCycles = "has_cycles"
    case focusKey = "focus_key"
    case includeMemories = "include_memories"
    case nextCursor = "next_cursor"
    case incomplete
  }
}

/// Query parameters for `workItems(...)`.
public struct WorkItemQuery: Sendable {
  public var collections: [String]?
  public var project: String?
  public var provider: String?
  public var status: String?
  public var query: String
  public var limit: Int
  public var cursor: String?
  public var maxScanPages: Int

  public init(
    collections: [String]? = nil,
    project: String? = nil,
    provider: String? = nil,
    status: String? = nil,
    query: String = "",
    limit: Int = 100,
    cursor: String? = nil,
    maxScanPages: Int = 40
  ) {
    self.collections = collections
    self.project = project
    self.provider = provider
    self.status = status
    self.query = query
    self.limit = max(1, min(limit, 500))
    self.cursor = cursor
    self.maxScanPages = max(1, min(maxScanPages, 200))
  }
}

/// Cycle detection helper for Layer 2 `blocks` and `parent_of` edges (checked independently so a child blocking its parent epic is not a false cycle).
public enum WorkItemGraphAnalyzer {
  public static func detectCycles(nodes: [String], edges: [WorkItemDAGEdge]) -> (cycles: [[String]], cycleNodes: Set<String>) {
    var cycles: [[String]] = []
    var cycleNodes = Set<String>()
    var seenCycleSigs = Set<String>()

    for targetPredicate in ["blocks", "parent_of"] {
      var adj: [String: [String]] = [:]
      for e in edges where e.layer == 2 && e.predicate == targetPredicate {
        adj[e.from, default: []].append(e.to)
      }
      var state: [String: Int] = [:] // 0 = unvisited, 1 = visiting, 2 = done
      var stack: [String] = []

      func dfs(_ u: String) {
        state[u] = 1
        stack.append(u)
        for v in adj[u, default: []] {
          let st = state[v, default: 0]
          if st == 1 {
            if let idx = stack.firstIndex(of: v) {
              let cyc = Array(stack[idx...])
              let sig = targetPredicate + ":" + cyc.sorted().joined(separator: "->")
              if seenCycleSigs.insert(sig).inserted {
                cycles.append(cyc)
              }
              for n in cyc { cycleNodes.insert(n) }
            }
          } else if st == 0 {
            dfs(v)
          }
        }
        stack.removeLast()
        state[u] = 2
      }

      for n in nodes.sorted() where state[n, default: 0] == 0 {
        dfs(n)
      }
    }
    return (cycles, cycleNodes)
  }
}

/// Internal parsed projection of a Qdrant point for work-item aggregation & traceability.
struct WorkItemRecordProjection: Sendable {
  let id: UUID
  let collection: String
  let resolvedScope: String
  let entityKind: String?
  let nodeID: String?
  let taskID: String?
  let primaryRef: String?
  let secondaryRefs: [String]
  let parentRef: String?
  let provider: String?
  let status: String?
  let title: String
  let content: String
  let externalURL: String?
  let sourceLocator: String?
  let sessionID: String?
  let agentID: String?
  let recordKind: String?
  let okfType: String?
  let createdAt: String?
  let eventStart: String?
  let eventEnd: String?
  let supersedesID: String?
  let evidenceRef: String?
  let sources: [String]
  let verified: [String]
  let hasContradiction: Bool
  let relations: [MemoryRelation]

  static func decode(from point: JSONValue, collection: String) -> WorkItemRecordProjection? {
    guard case .object(let obj) = point,
      let rawID = obj["id"],
      case .object(let payload) = obj["payload"]
    else { return nil }

    let rawIDStr = idString(rawID).trimmingCharacters(in: .whitespacesAndNewlines)
    if rawIDStr == "__artesian_compat" { return nil }
    if payload["node_id"]?.stringValue == "__artesian_compat" { return nil }
    if payload["id"]?.stringValue == "__artesian_compat" { return nil }
    let kind = payload["kind"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if let kind, ["artesian.compat", "control", "evidence_chunk"].contains(kind) { return nil }
    let entityKind = payload["entity_kind"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if let entityKind, !entityKind.isEmpty,
      !["memory", "okf_concept", "work_item"].contains(entityKind)
    {
      return nil
    }

    let scope = payload["namespace_path"]?.stringValue
      ?? payload["project"]?.stringValue
      ?? payload["scope"]?.stringValue
      ?? collection
    let metaObj = payload["metadata"]?.objectValue
    let extDict = parseExtV2(metaObj?["artesian.v2.ext"])
    let wiObj = extDict?["work_item"]?.objectValue

    let content = payload["content"]?.stringValue ?? ""
    let title = wiObj?["title"]?.stringValue
      ?? payload["title"]?.stringValue
      ?? metaObj?["title"]?.stringValue
      ?? deriveTitle(from: content, fallback: collection)
    let taskID = payload["task_id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    let primaryRef = (wiObj?["primary_ref"]?.stringValue ?? taskID)
      .flatMap { $0.isEmpty ? nil : $0 }
    let secondaryRefs = (wiObj?["secondary_refs"]?.arrayValue ?? [])
      .compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    let parentRef = (wiObj?["parent_ref"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines))
      .flatMap { $0.isEmpty ? nil : $0 }
    let provider = (wiObj?["provider"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines))
      .flatMap { $0.isEmpty ? nil : $0.lowercased() }
    let status = (wiObj?["status"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines))
      .flatMap { $0.isEmpty ? nil : $0.lowercased() }
    let externalURL = wiObj?["external_url"]?.stringValue
      ?? payload["external_url"]?.stringValue
    let sourceLocator = wiObj?["source_locator"]?.stringValue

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
    let verified = (payload["verified"]?.arrayValue ?? extDict?["verified"]?.arrayValue ?? [])
      .compactMap { item -> String? in
        if let s = item.stringValue { return s }
        if let by = item.objectValue?["by"]?.stringValue { return by }
        return nil
      }
    let sources = (payload["sources"]?.arrayValue ?? extDict?["sources"]?.arrayValue ?? [])
      .compactMap { item -> String? in
        if let s = item.stringValue { return s }
        if let r = item.objectValue?["resource"]?.stringValue { return r }
        return nil
      }
    let evidenceRef = payload["evidence_ref"]?.stringValue
      ?? metaObj?["evidence_ref"]?.stringValue
      ?? payload["source"]?.stringValue

    return WorkItemRecordProjection(
      id: uuidFromID(rawIDStr),
      collection: collection,
      resolvedScope: scope,
      entityKind: entityKind,
      nodeID: payload["node_id"]?.stringValue,
      taskID: taskID?.isEmpty == true ? nil : taskID,
      primaryRef: primaryRef,
      secondaryRefs: secondaryRefs,
      parentRef: parentRef,
      provider: provider,
      status: status,
      title: title,
      content: content,
      externalURL: externalURL,
      sourceLocator: sourceLocator,
      sessionID: payload["session_id"]?.stringValue,
      agentID: payload["agent_id"]?.stringValue,
      recordKind: payload["record_kind"]?.stringValue,
      okfType: payload["okf_type"]?.stringValue ?? metaObj?["okf_type"]?.stringValue,
      createdAt: payload["created_at"]?.stringValue ?? payload["timestamp"]?.stringValue,
      eventStart: payload["event_start"]?.stringValue ?? extDict?["event_start"]?.stringValue,
      eventEnd: payload["event_end"]?.stringValue ?? extDict?["event_end"]?.stringValue,
      supersedesID: payload["supersedes_id"]?.stringValue,
      evidenceRef: evidenceRef,
      sources: sources,
      verified: verified,
      hasContradiction: hasContradiction,
      relations: relations
    )
  }

  private static func parseExtV2(_ value: JSONValue?) -> [String: JSONValue]? {
    guard let value else { return nil }
    if let obj = value.objectValue { return obj }
    if let str = value.stringValue,
      let data = str.data(using: .utf8),
      let decoded = try? JSONDecoder().decode(JSONValue.self, from: data)
    {
      return decoded.objectValue
    }
    return nil
  }

  private static func idString(_ value: JSONValue) -> String {
    switch value {
    case .string(let s): s
    case .integer(let i): String(i)
    case .number(let d): String(d)
    default: String(describing: value)
    }
  }

  private static func deriveTitle(from content: String, fallback: String) -> String {
    let first = content.split(whereSeparator: \.isNewline).first?.trimmingCharacters(in: .whitespaces) ?? ""
    guard !first.isEmpty else { return fallback }
    return first.count > 88 ? String(first.prefix(87)) + "…" : first
  }

  private static func uuidFromID(_ raw: String) -> UUID {
    if let parsed = UUID(uuidString: raw) { return parsed }
    let bytes = Array(raw.utf8.prefix(16))
    var padded = [UInt8](repeating: 0, count: 16)
    for (i, b) in bytes.enumerated() { padded[i] = b }
    return UUID(uuid: (
      padded[0], padded[1], padded[2], padded[3],
      padded[4], padded[5], (padded[6] & 0x0F) | 0x50, padded[7],
      (padded[8] & 0x3F) | 0x80, padded[9], padded[10], padded[11],
      padded[12], padded[13], padded[14], padded[15]
    ))
  }
}

/// Aggregates parsed record projections into WorkItem summaries, details, and Layer 2 DAGs.
enum WorkItemAggregator {
  static func buildList(
    records: [WorkItemRecordProjection],
    query: WorkItemQuery,
    collections: [String],
    nextCursor: String?,
    incomplete: Bool,
    urlPolicy: WorkItemURLValidator.Policy
  ) -> WorkItemListResponse {
    var canonicalBuckets: [WorkItemKey: MutableBucket] = [:]
    var legacyBuckets: [WorkItemKey: MutableBucket] = [:]

    func ensureBucket(key: WorkItemKey, isLegacy: Bool) -> MutableBucket {
      if isLegacy {
        if let existing = legacyBuckets[key] { return existing }
        let b = MutableBucket(key: key, provider: "legacy", isLegacy: true)
        legacyBuckets[key] = b
        return b
      } else {
        if let existing = canonicalBuckets[key] { return existing }
        let prov = TaskRefHelper.parseCanonical(key.canonicalTaskRef)?.provider ?? "unknown"
        let b = MutableBucket(key: key, provider: prov, isLegacy: false)
        canonicalBuckets[key] = b
        return b
      }
    }

    for rec in records {
      if let scopeFilter = query.project, !scopeFilter.isEmpty, rec.resolvedScope != scopeFilter {
        continue
      }
      if rec.entityKind == "work_item" {
        let rawRef = rec.primaryRef ?? rec.nodeID.map { TaskRefHelper.normalizeInputRef($0) } ?? rec.taskID ?? ""
        guard !rawRef.isEmpty else { continue }
        let parsed = TaskRefHelper.parseCanonical(rawRef)
        let ref = parsed?.canonical ?? rawRef
        let key = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: ref)
        let b = ensureBucket(key: key, isLegacy: parsed == nil)
        b.absorbWorkItemRecord(rec, providerOverride: parsed?.provider ?? rec.provider, urlPolicy: urlPolicy)
        // Ensure referenced secondary refs also appear inside same scope
        for sec in rec.secondaryRefs {
          if let sp = TaskRefHelper.parseCanonical(sec) {
            let sk = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: sp.canonical)
            let sb = ensureBucket(key: sk, isLegacy: false)
            sb.noteActivity(rec.createdAt)
          }
        }
        continue
      }

      // Memory / OKF concept record
      var seenForRecord = Set<String>()
      if let pref = rec.primaryRef, !pref.isEmpty {
        let parsed = TaskRefHelper.parseCanonical(pref)
        let ref = parsed?.canonical ?? pref
        let key = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: ref)
        let b = ensureBucket(key: key, isLegacy: parsed == nil)
        b.associatedCount += 1
        b.noteActivity(rec.createdAt)
        if rec.hasContradiction { b.hasContradictions = true }
        seenForRecord.insert(ref)
      }
      for sec in rec.secondaryRefs {
        let parsed = TaskRefHelper.parseCanonical(sec)
        let ref = parsed?.canonical ?? sec
        guard seenForRecord.insert(ref).inserted else { continue }
        let key = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: ref)
        let b = ensureBucket(key: key, isLegacy: parsed == nil)
        b.associatedCount += 1
        b.noteActivity(rec.createdAt)
        if rec.hasContradiction { b.hasContradictions = true }
      }
      for rel in rec.relations where rel.predicate.lowercased() == "part_of" {
        let obj = rel.object.trimmingCharacters(in: .whitespacesAndNewlines)
        guard obj.hasPrefix("work_item:") || obj.hasPrefix("task:") else { continue }
        let stripped = obj.hasPrefix("work_item:") ? String(obj.dropFirst(10)) : String(obj.dropFirst(5))
        let parsed = TaskRefHelper.parseCanonical(stripped)
        let ref = parsed?.canonical ?? stripped
        let key = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: ref)
        let b = ensureBucket(key: key, isLegacy: parsed == nil)
        b.partOfCount += 1
        b.noteActivity(rec.createdAt)
        if rec.hasContradiction { b.hasContradictions = true }
      }
    }

    let needle = query.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    func matches(_ s: WorkItemSummary) -> Bool {
      if let p = query.provider?.lowercased(), !p.isEmpty, s.provider.lowercased() != p { return false }
      if let st = query.status?.lowercased(), !st.isEmpty, s.status.lowercased() != st { return false }
      if !needle.isEmpty {
        let hay = [s.key.canonicalTaskRef, s.title, s.key.resolvedScope, s.provider] + s.secondaryRefs
        if !hay.contains(where: { $0.lowercased().contains(needle) }) { return false }
      }
      return true
    }

    let canonical = canonicalBuckets.values.map { $0.freeze() }
      .filter(matches)
      .sorted { ($0.lastActivityAt ?? "", $0.key.canonicalTaskRef) > ($1.lastActivityAt ?? "", $1.key.canonicalTaskRef) }
    let legacy = legacyBuckets.values.map { $0.freeze() }
      .filter(matches)
      .sorted { ($0.lastActivityAt ?? "", $0.key.canonicalTaskRef) > ($1.lastActivityAt ?? "", $1.key.canonicalTaskRef) }

    let capped = Array(canonical.prefix(query.limit))
    let truncatedByLimit = canonical.count > query.limit
    return WorkItemListResponse(
      items: capped,
      legacyItems: legacy,
      legacyCount: legacy.count,
      collections: collections,
      nextCursor: nextCursor,
      incomplete: incomplete || truncatedByLimit,
      totalScanned: records.count
    )
  }

  static func buildDetail(
    records: [WorkItemRecordProjection],
    taskRef rawRef: String,
    collection: String?,
    project: String?,
    includeLegacy: Bool,
    nextCursor: String?,
    incomplete: Bool,
    urlPolicy: WorkItemURLValidator.Policy
  ) throws -> WorkItemDetailResponse {
    let targetRef = TaskRefHelper.normalizeInputRef(rawRef)
    let isCanonical = TaskRefHelper.parseCanonical(targetRef) != nil
    let targetNodeID = "work_item:\(targetRef)"

    // Discover all matching (collection, scope) candidates.
    var candidateKeys = Set<WorkItemKey>()
    for rec in records {
      if let col = collection, !col.isEmpty, rec.collection != col { continue }
      if let proj = project, !proj.isEmpty, rec.resolvedScope != proj { continue }
      if !includeLegacy && !isCanonical { continue }
      if recordMatchesRef(rec, targetRef: targetRef, targetNodeID: targetNodeID) {
        candidateKeys.insert(WorkItemKey(
          collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: targetRef
        ))
      }
    }

    if candidateKeys.count > 1 && (project == nil || project?.isEmpty == true) {
      throw WorkItemAmbiguityError(
        taskRef: targetRef,
        candidates: candidateKeys.sorted { $0.compositeID < $1.compositeID }
      )
    }

    guard let key = candidateKeys.sorted(by: { $0.compositeID < $1.compositeID }).first else {
      throw ArisooError.notFound("Work item '\(targetRef)' not found.")
    }

    // Strict partition isolation: only inspect records in the resolved (collection, resolvedScope).
    let scoped = records.filter { $0.collection == key.collection && $0.resolvedScope == key.resolvedScope }
    var wiRecord: WorkItemRecordProjection?
    var outgoing: [WorkItemEdge] = []
    var incoming: [WorkItemEdge] = []
    var seenEdge = Set<String>()
    var timeline: [WorkItemTimelineEvent] = []
    var seenTimeline = Set<UUID>()

    func appendEdge(_ edge: WorkItemEdge, to list: inout [WorkItemEdge]) {
      let sig = "\(edge.from.compositeID)|\(edge.toRef)|\(edge.predicate)|\(edge.direction)|\(edge.source)"
      if seenEdge.insert(sig).inserted { list.append(edge) }
    }

    for rec in scoped {
      if rec.entityKind == "work_item" {
        let recRef = TaskRefHelper.normalizeInputRef(rec.primaryRef ?? rec.nodeID ?? rec.taskID ?? "")
        if recRef == targetRef {
          wiRecord = rec
          // Outgoing Layer 2 edges stored on this work item
          for rel in rec.relations {
            let pred = rel.predicate.lowercased()
            guard TaskRefHelper.layer2Predicates.contains(pred) else { continue }
            let dstRef = TaskRefHelper.normalizeInputRef(rel.object)
            let dstKey = WorkItemKey(collection: key.collection, resolvedScope: key.resolvedScope, canonicalTaskRef: dstRef)
            appendEdge(WorkItemEdge(
              from: key, to: dstKey, toRef: dstRef, predicate: pred,
              direction: "out", isComputedInverse: false, source: "relation"
            ), to: &outgoing)
          }
          // Convenience parent_ref (computed read-time subtask_of inverse)
          if let pref = rec.parentRef {
            let pNorm = TaskRefHelper.normalizeInputRef(pref)
            let pKey = WorkItemKey(collection: key.collection, resolvedScope: key.resolvedScope, canonicalTaskRef: pNorm)
            appendEdge(WorkItemEdge(
              from: key, to: pKey, toRef: pNorm, predicate: "subtask_of",
              direction: "in", isComputedInverse: true, source: "parent_ref"
            ), to: &incoming)
          }
        } else {
          // Check incoming Layer 2 edges pointing to targetRef -> compute read-time inverse!
          let otherKey = WorkItemKey(collection: key.collection, resolvedScope: key.resolvedScope, canonicalTaskRef: recRef)
          for rel in rec.relations {
            let pred = rel.predicate.lowercased()
            guard TaskRefHelper.layer2Predicates.contains(pred) else { continue }
            let dstRef = TaskRefHelper.normalizeInputRef(rel.object)
            if dstRef == targetRef {
              let inversePred = TaskRefHelper.readTimeInverseMap[pred] ?? pred
              appendEdge(WorkItemEdge(
                from: otherKey, to: key, toRef: recRef, predicate: inversePred,
                direction: "in", isComputedInverse: true, source: "relation"
              ), to: &incoming)
            }
          }
          // Overflow parent_ref fallback (>64 relations on epic!)
          if let pref = rec.parentRef, TaskRefHelper.normalizeInputRef(pref) == targetRef {
            appendEdge(WorkItemEdge(
              from: otherKey, to: key, toRef: recRef, predicate: "parent_of",
              direction: "out", isComputedInverse: true, source: "parent_ref"
            ), to: &outgoing)
          }
        }
        continue
      }

      // Memory / OKF concept record -> traceability timeline
      var linkKind: String?
      if rec.relations.contains(where: {
        $0.predicate.lowercased() == "part_of"
          && TaskRefHelper.normalizeInputRef($0.object) == targetRef
      }) {
        linkKind = "part_of"
      } else if rec.primaryRef.map({ TaskRefHelper.normalizeInputRef($0) }) == targetRef {
        linkKind = isCanonical ? "primary_task_id" : "legacy_task_id"
      } else if rec.secondaryRefs.contains(where: { TaskRefHelper.normalizeInputRef($0) == targetRef }) {
        linkKind = "secondary_ref"
      }
      if let lk = linkKind, seenTimeline.insert(rec.id).inserted {
        timeline.append(WorkItemTimelineEvent(
          id: rec.id,
          nodeID: rec.nodeID,
          collection: rec.collection,
          scope: rec.resolvedScope,
          title: rec.title,
          content: rec.content,
          timestamp: rec.createdAt,
          eventStart: rec.eventStart,
          eventEnd: rec.eventEnd,
          sessionID: rec.sessionID,
          agentID: rec.agentID,
          recordKind: rec.recordKind,
          okfType: rec.okfType,
          linkKind: lk,
          supersedesID: rec.supersedesID,
          hasContradiction: rec.hasContradiction,
          evidenceRef: rec.evidenceRef,
          sources: rec.sources,
          verified: rec.verified
        ))
      }
    }

    timeline.sort { ($0.eventStart ?? $0.timestamp ?? "") > ($1.eventStart ?? $1.timestamp ?? "") }
    let prov = wiRecord?.provider ?? TaskRefHelper.parseCanonical(targetRef)?.provider ?? (isCanonical ? "unknown" : "legacy")
    let urlCheck = WorkItemURLValidator.validate(wiRecord?.externalURL, policy: urlPolicy)

    return WorkItemDetailResponse(
      key: key,
      title: wiRecord?.title,
      provider: prov,
      status: wiRecord?.status,
      externalURL: urlCheck.url,
      externalURLValid: urlCheck.isValid,
      sourceLocator: wiRecord?.sourceLocator,
      secondaryRefs: wiRecord?.secondaryRefs ?? [],
      parentRef: wiRecord?.parentRef,
      hasWorkItemRecord: wiRecord != nil,
      outgoingEdges: outgoing,
      incomingEdges: incoming,
      timeline: timeline,
      nextCursor: nextCursor,
      incomplete: incomplete
    )
  }

  static func buildDAG(
    records: [WorkItemRecordProjection],
    focusRef: String?,
    collection: String?,
    project: String?,
    maxDepth: Int,
    includeMemories: Bool,
    nextCursor: String?,
    incomplete: Bool,
    urlPolicy: WorkItemURLValidator.Policy
  ) -> WorkItemDAGResponse {
    var nodes: [String: WorkItemDAGNode] = [:]
    var edges: [WorkItemDAGEdge] = []
    var seenEdges = Set<String>()

    func ensureNode(key: WorkItemKey, label: String? = nil, status: String? = nil, externalURL: String? = nil) -> String {
      let id = key.compositeID
      let parsed = TaskRefHelper.parseCanonical(key.canonicalTaskRef)
      if nodes[id] == nil {
        nodes[id] = WorkItemDAGNode(
          id: id,
          key: key,
          kind: "work_item",
          label: label ?? key.canonicalTaskRef,
          provider: parsed?.provider ?? "legacy",
          status: status,
          externalURL: externalURL,
          isLegacy: parsed == nil
        )
      } else if let label, nodes[id]?.label == key.canonicalTaskRef {
        nodes[id]?.label = label
      }
      if let status { nodes[id]?.status = status }
      if let externalURL { nodes[id]?.externalURL = externalURL }
      return id
    }

    func addEdge(from: String, to: String, predicate: String, layer: Int, fromParentRef: Bool = false) {
      guard from != to else { return }
      let sig = "\(from)|\(to)|\(predicate)|\(layer)"
      if seenEdges.insert(sig).inserted {
        edges.append(WorkItemDAGEdge(from: from, to: to, predicate: predicate, layer: layer, fromParentRef: fromParentRef))
      }
    }

    let filtered = records.filter { rec in
      if let col = collection, !col.isEmpty, rec.collection != col { return false }
      if let proj = project, !proj.isEmpty, rec.resolvedScope != proj { return false }
      return true
    }

    for rec in filtered where rec.entityKind == "work_item" {
      let ref = TaskRefHelper.normalizeInputRef(rec.primaryRef ?? rec.nodeID ?? rec.taskID ?? "")
      guard !ref.isEmpty else { continue }
      let key = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: ref)
      let urlCheck = WorkItemURLValidator.validate(rec.externalURL, policy: urlPolicy)
      let fromID = ensureNode(key: key, label: rec.title, status: rec.status, externalURL: urlCheck.url)

      for rel in rec.relations {
        let pred = rel.predicate.lowercased()
        guard TaskRefHelper.layer2Predicates.contains(pred) else { continue }
        let dstRef = TaskRefHelper.normalizeInputRef(rel.object)
        let dstKey = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: dstRef)
        let toID = ensureNode(key: dstKey)
        addEdge(from: fromID, to: toID, predicate: pred, layer: 2, fromParentRef: false)
      }
      // Fallback overflow parent_ref edge (parent --parent_of--> child)
      if let pref = rec.parentRef {
        let pNorm = TaskRefHelper.normalizeInputRef(pref)
        let pKey = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: pNorm)
        let pID = ensureNode(key: pKey)
        addEdge(from: pID, to: fromID, predicate: "parent_of", layer: 2, fromParentRef: true)
      }
    }

    // Focus BFS filtering (bounded by maxDepth = 1...16)
    var resolvedFocusKey: WorkItemKey?
    if let focusRef, !focusRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let norm = TaskRefHelper.normalizeInputRef(focusRef)
      let matching = nodes.values.filter { $0.key.canonicalTaskRef == norm }
      if let first = matching.sorted(by: { $0.id < $1.id }).first {
        resolvedFocusKey = first.key
        let depthCap = max(1, min(maxDepth, 16))
        var adj: [String: Set<String>] = [:]
        for e in edges {
          adj[e.from, default: []].insert(e.to)
          adj[e.to, default: []].insert(e.from)
        }
        var keep = Set<String>([first.id])
        var frontier = Set<String>([first.id])
        for _ in 0..<depthCap {
          var next = Set<String>()
          for u in frontier {
            for v in adj[u, default: []] where keep.insert(v).inserted {
              next.insert(v)
            }
          }
          frontier = next
          if frontier.isEmpty { break }
        }
        nodes = nodes.filter { keep.contains($0.key) }
        edges = edges.filter { keep.contains($0.from) && keep.contains($0.to) }
      }
    }

    // Optional Layer 1 `part_of` satellite overlay ONLY around focused work item (cap 40)
    if includeMemories, let focus = resolvedFocusKey {
      let focusID = focus.compositeID
      let satellites = filtered.filter { rec in
        rec.entityKind != "work_item"
          && rec.collection == focus.collection
          && rec.resolvedScope == focus.resolvedScope
          && rec.relations.contains {
            $0.predicate.lowercased() == "part_of"
              && TaskRefHelper.normalizeInputRef($0.object) == focus.canonicalTaskRef
          }
      }
      let cap = 40
      let shown = Array(satellites.prefix(cap))
      if satellites.count > cap {
        nodes[focusID]?.satelliteTruncatedCount = satellites.count - cap
      }
      for mem in shown {
        let mid = "mem:\(mem.collection)|\(mem.id.uuidString)"
        nodes[mid] = WorkItemDAGNode(
          id: mid,
          key: focus,
          kind: "memory",
          label: mem.title,
          memoryID: mem.id.uuidString
        )
        addEdge(from: mid, to: focusID, predicate: "part_of", layer: 1)
      }
    }

    // Compute blocked_by / blocks counts & blocker-root flag
    var blockedByCounts: [String: Int] = [:]
    var blocksCounts: [String: Int] = [:]
    for e in edges where e.layer == 2 && e.predicate == "blocks" {
      blocksCounts[e.from, default: 0] += 1
      blockedByCounts[e.to, default: 0] += 1
    }

    let analysis = WorkItemGraphAnalyzer.detectCycles(nodes: Array(nodes.keys), edges: edges)
    let finalNodes = nodes.values.map { n -> WorkItemDAGNode in
      var copy = n
      let bb = blockedByCounts[n.id, default: 0]
      let bl = blocksCounts[n.id, default: 0]
      copy.blockedByCount = bb
      copy.blocksCount = bl
      copy.inCycle = analysis.cycleNodes.contains(n.id)
      copy.isBlockerRoot = n.kind == "work_item" && bb == 0 && bl > 0 && n.status != "done"
      return copy
    }.sorted { $0.id < $1.id }

    return WorkItemDAGResponse(
      nodes: finalNodes,
      edges: edges,
      cycles: analysis.cycles,
      hasCycles: !analysis.cycles.isEmpty,
      focusKey: resolvedFocusKey,
      includeMemories: includeMemories,
      nextCursor: nextCursor,
      incomplete: incomplete
    )
  }

  private static func recordMatchesRef(
    _ rec: WorkItemRecordProjection,
    targetRef: String,
    targetNodeID: String
  ) -> Bool {
    if let p = rec.primaryRef, TaskRefHelper.normalizeInputRef(p) == targetRef { return true }
    if let t = rec.taskID, TaskRefHelper.normalizeInputRef(t) == targetRef { return true }
    if rec.nodeID == targetNodeID { return true }
    if rec.secondaryRefs.contains(where: { TaskRefHelper.normalizeInputRef($0) == targetRef }) { return true }
    if let pref = rec.parentRef, TaskRefHelper.normalizeInputRef(pref) == targetRef { return true }
    if rec.relations.contains(where: {
      TaskRefHelper.normalizeInputRef($0.object) == targetRef
    }) { return true }
    return false
  }

  private final class MutableBucket {
    let key: WorkItemKey
    var provider: String
    var status: String = "todo"
    var title: String
    var externalURL: String?
    var externalURLValid: Bool = false
    var sourceLocator: String?
    var secondaryRefs: Set<String> = []
    var parentRef: String?
    var partOfCount: Int = 0
    var associatedCount: Int = 0
    var edgeCount: Int = 0
    var hasContradictions: Bool = false
    var lastActivityAt: String?
    var isLegacy: Bool
    var hasWorkItemRecord: Bool = false

    init(key: WorkItemKey, provider: String, isLegacy: Bool) {
      self.key = key
      self.provider = provider
      self.title = key.canonicalTaskRef
      self.isLegacy = isLegacy
    }

    func absorbWorkItemRecord(
      _ rec: WorkItemRecordProjection,
      providerOverride: String?,
      urlPolicy: WorkItemURLValidator.Policy
    ) {
      hasWorkItemRecord = true
      if let p = providerOverride, !p.isEmpty { provider = p }
      if let st = rec.status, !st.isEmpty { status = st }
      if !rec.title.isEmpty { title = rec.title }
      if let sl = rec.sourceLocator, !sl.isEmpty { sourceLocator = sl }
      if let pr = rec.parentRef, !pr.isEmpty { parentRef = pr }
      for sec in rec.secondaryRefs { secondaryRefs.insert(sec) }
      edgeCount += rec.relations.filter { TaskRefHelper.layer2Predicates.contains($0.predicate.lowercased()) }.count
      if rec.hasContradiction { hasContradictions = true }
      let check = WorkItemURLValidator.validate(rec.externalURL, policy: urlPolicy)
      externalURL = check.url
      externalURLValid = check.isValid
      noteActivity(rec.createdAt)
    }

    func noteActivity(_ ts: String?) {
      guard let ts, !ts.isEmpty else { return }
      if let existing = lastActivityAt {
        if ts > existing { lastActivityAt = ts }
      } else {
        lastActivityAt = ts
      }
    }

    func freeze() -> WorkItemSummary {
      WorkItemSummary(
        key: key,
        provider: provider,
        status: status,
        title: title,
        externalURL: externalURL,
        externalURLValid: externalURLValid,
        sourceLocator: sourceLocator,
        secondaryRefs: Array(secondaryRefs).sorted(),
        parentRef: parentRef,
        partOfCount: partOfCount,
        associatedCount: associatedCount,
        edgeCount: edgeCount,
        hasContradictions: hasContradictions,
        lastActivityAt: lastActivityAt,
        isLegacy: isLegacy,
        hasWorkItemRecord: hasWorkItemRecord
      )
    }
  }
}
