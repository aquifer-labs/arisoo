import ArisooCore
import Foundation

/// Strictly read-only reader over a Graphify `graphify-out/graph.json` artifact.
///
/// Performs zero filesystem writes and maintains zero coupling with DuckLake,
/// WikiVault, or Artesian data stores.
public struct GraphifyBridge: Sendable {
  public struct Node: Codable, Sendable, Equatable {
    public let id: String
    public let label: String
    public let community: Int?
    public let communityName: String?
    public let fileType: String?
    public let sourceFile: String?
    public let sourceLocation: String?
  }

  public struct Edge: Codable, Sendable, Equatable {
    public let source: String
    public let target: String
    public let relation: String
    public let confidence: String?
    public let weight: Double?
    public let sourceFile: String?
    public let sourceLocation: String?
  }

  public struct CommunitySummary: Codable, Sendable, Equatable {
    public let id: Int
    public let name: String?
    public let nodeCount: Int
  }

  public struct Summary: Codable, Sendable, Equatable {
    public let directed: Bool
    public let multigraph: Bool
    public let builtAtCommit: String?
    public let nodeCount: Int
    public let edgeCount: Int
    public let communityCount: Int
    public let fileTypeCounts: [String: Int]
    public let topRelations: [String: Int]
    public let topCommunities: [CommunitySummary]
  }

  public struct NeighborEntry: Codable, Sendable, Equatable {
    public let node: Node
    public let relation: String
    public let direction: String
    public let weight: Double?
  }

  public struct NeighborsResult: Codable, Sendable, Equatable {
    public let node: Node
    public let neighbors: [NeighborEntry]
    public let truncated: Bool
  }

  public struct CommunityDetail: Codable, Sendable, Equatable {
    public let id: Int
    public let name: String?
    public let nodeCount: Int
    public let nodes: [Node]
    public let truncated: Bool
  }

  public let graphURL: URL
  public let directed: Bool
  public let multigraph: Bool
  public let builtAtCommit: String?

  private let nodesByID: [String: Node]
  private let orderedNodes: [Node]
  private let adjacency: [String: [(edge: Edge, direction: String, neighborID: String)]]
  private let edgeCount: Int
  private let communityNodes: [Int: [Node]]
  private let communityNames: [Int: String]
  private let relationCounts: [String: Int]
  private let fileTypeCounts: [String: Int]

  public init(
    graphFileURL: URL,
    allowedRoot: URL? = nil,
    maxFileBytes: Int = 64 * 1024 * 1024
  ) throws {
    let rawPath = graphFileURL.path
    guard !rawPath.isEmpty, !rawPath.utf8.contains(0) else {
      throw ArisooError.invalidConfig("Invalid Graphify graph path.")
    }
    var st = stat()
    guard lstat(rawPath, &st) == 0 else {
      throw ArisooError.notFound("Graphify graph file not found: \(graphFileURL.lastPathComponent)")
    }
    guard (st.st_mode & S_IFMT) != S_IFLNK else {
      throw ArisooError.securityViolation("Graphify graph file must not be a symlink.")
    }
    guard (st.st_mode & S_IFMT) == S_IFREG else {
      throw ArisooError.invalidConfig("Graphify graph path must be a regular file.")
    }
    guard st.st_size >= 0 && Int64(st.st_size) <= Int64(maxFileBytes) else {
      throw ArisooError.invalidData("Graphify graph file exceeds maxFileBytes limit.")
    }

    let resolved = graphFileURL.resolvingSymlinksInPath().standardizedFileURL
    if let allowedRoot {
      let rootResolved = allowedRoot.resolvingSymlinksInPath().standardizedFileURL
      guard resolved.path.hasPrefix(rootResolved.path + "/") else {
        throw ArisooError.securityViolation("Graphify graph path escapes allowedRoot.")
      }
    }

    let data = try Data(contentsOf: resolved, options: [.mappedIfSafe])
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw ArisooError.invalidData("Graphify graph.json must be a JSON object.")
    }

    self.graphURL = resolved
    self.directed = (root["directed"] as? Bool) ?? false
    self.multigraph = (root["multigraph"] as? Bool) ?? false
    self.builtAtCommit = root["built_at_commit"] as? String

    guard let rawNodes = root["nodes"] as? [[String: Any]] else {
      throw ArisooError.invalidData("Graphify graph.json is missing 'nodes' array.")
    }
    let rawEdges = (root["links"] as? [[String: Any]]) ?? (root["edges"] as? [[String: Any]]) ?? []

    var nodeMap: [String: Node] = [:]
    nodeMap.reserveCapacity(rawNodes.count)
    var nodeList: [Node] = []
    nodeList.reserveCapacity(rawNodes.count)
    var commNodes: [Int: [Node]] = [:]
    var commNames: [Int: String] = [:]
    var ftCounts: [String: Int] = [:]

    for obj in rawNodes {
      guard let id = Self.stringField(obj["id"]), !id.isEmpty else { continue }
      let label = Self.stringField(obj["label"]) ?? id
      let comm = Self.intField(obj["community"])
      let commName = Self.stringField(obj["community_name"])
      let fileType = Self.stringField(obj["file_type"])
      let node = Node(
        id: id,
        label: label,
        community: comm,
        communityName: commName,
        fileType: fileType,
        sourceFile: Self.stringField(obj["source_file"]),
        sourceLocation: Self.stringField(obj["source_location"])
      )
      nodeMap[id] = node
      nodeList.append(node)
      if let comm {
        commNodes[comm, default: []].append(node)
        if let commName, !commName.isEmpty, commNames[comm] == nil {
          commNames[comm] = commName
        }
      }
      if let fileType, !fileType.isEmpty {
        ftCounts[fileType, default: 0] += 1
      }
    }

    var adj: [String: [(edge: Edge, direction: String, neighborID: String)]] = [:]
    var relCounts: [String: Int] = [:]
    var validEdgeCount = 0

    for obj in rawEdges {
      guard let source = Self.stringField(obj["source"]),
        let target = Self.stringField(obj["target"]),
        !source.isEmpty, !target.isEmpty
      else { continue }
      let relation = Self.stringField(obj["relation"]) ?? "related"
      let edge = Edge(
        source: source,
        target: target,
        relation: relation,
        confidence: Self.stringField(obj["confidence"]),
        weight: Self.doubleField(obj["weight"]),
        sourceFile: Self.stringField(obj["source_file"]),
        sourceLocation: Self.stringField(obj["source_location"])
      )
      validEdgeCount += 1
      relCounts[relation, default: 0] += 1
      adj[source, default: []].append((edge, directed ? "out" : "peer", target))
      if target != source {
        adj[target, default: []].append((edge, directed ? "in" : "peer", source))
      }
    }

    self.nodesByID = nodeMap
    self.orderedNodes = nodeList.sorted { $0.id < $1.id }
    self.adjacency = adj
    self.edgeCount = validEdgeCount
    self.communityNodes = commNodes
    self.communityNames = commNames
    self.relationCounts = relCounts
    self.fileTypeCounts = ftCounts
  }

  public func summary(topLimit: Int = 10) -> Summary {
    let cap = max(1, min(100, topLimit))
    let topComms = communityNodes.map { id, nodes in
      CommunitySummary(id: id, name: communityNames[id], nodeCount: nodes.count)
    }
    .sorted { lhs, rhs in
      if lhs.nodeCount != rhs.nodeCount { return lhs.nodeCount > rhs.nodeCount }
      return lhs.id < rhs.id
    }
    .prefix(cap)

    var topRels: [String: Int] = [:]
    for pair in relationCounts.sorted(by: { $0.value > $1.value }).prefix(cap) {
      topRels[pair.key] = pair.value
    }
    return Summary(
      directed: directed,
      multigraph: multigraph,
      builtAtCommit: builtAtCommit,
      nodeCount: orderedNodes.count,
      edgeCount: edgeCount,
      communityCount: communityNodes.count,
      fileTypeCounts: fileTypeCounts,
      topRelations: topRels,
      topCommunities: Array(topComms)
    )
  }

  public func node(id: String) -> Node? {
    nodesByID[id]
  }

  public func searchNodes(query: String, limit: Int = 20, fileType: String? = nil) -> [Node] {
    let cap = max(1, min(200, limit))
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    var hits: [Node] = []
    hits.reserveCapacity(min(cap, 32))
    for node in orderedNodes {
      if let fileType, node.fileType != fileType { continue }
      if !needle.isEmpty {
        let matches = node.label.lowercased().contains(needle)
          || node.id.lowercased().contains(needle)
          || (node.sourceFile?.lowercased().contains(needle) ?? false)
          || (node.communityName?.lowercased().contains(needle) ?? false)
        if !matches { continue }
      }
      hits.append(node)
      if hits.count >= cap { break }
    }
    return hits
  }

  public func neighbors(
    of nodeID: String, relation: String? = nil, limit: Int = 50
  ) -> NeighborsResult? {
    guard let origin = nodesByID[nodeID] else { return nil }
    let cap = max(1, min(500, limit))
    let raw = adjacency[nodeID] ?? []
    var entries: [NeighborEntry] = []
    var truncated = false
    for item in raw {
      if let relation, item.edge.relation != relation { continue }
      guard let neighbor = nodesByID[item.neighborID] else { continue }
      if entries.count >= cap {
        truncated = true
        break
      }
      entries.append(NeighborEntry(
        node: neighbor, relation: item.edge.relation,
        direction: item.direction, weight: item.edge.weight
      ))
    }
    return NeighborsResult(node: origin, neighbors: entries, truncated: truncated)
  }

  public func listCommunities(limit: Int = 50) -> [CommunitySummary] {
    let cap = max(1, min(500, limit))
    return communityNodes.map { id, nodes in
      CommunitySummary(id: id, name: communityNames[id], nodeCount: nodes.count)
    }
    .sorted { lhs, rhs in
      if lhs.nodeCount != rhs.nodeCount { return lhs.nodeCount > rhs.nodeCount }
      return lhs.id < rhs.id
    }
    .prefix(cap)
    .map { $0 }
  }

  public func community(_ id: Int, limit: Int = 100) -> CommunityDetail? {
    guard let nodes = communityNodes[id] else { return nil }
    let cap = max(1, min(1000, limit))
    let sorted = nodes.sorted { $0.id < $1.id }
    let slice = Array(sorted.prefix(cap))
    return CommunityDetail(
      id: id, name: communityNames[id], nodeCount: sorted.count,
      nodes: slice, truncated: sorted.count > cap
    )
  }

  private static func stringField(_ raw: Any?) -> String? {
    if let s = raw as? String { return s }
    if let n = raw as? NSNumber { return n.stringValue }
    return nil
  }

  private static func intField(_ raw: Any?) -> Int? {
    if let i = raw as? Int { return i }
    if let n = raw as? NSNumber { return n.intValue }
    if let s = raw as? String { return Int(s) }
    return nil
  }

  private static func doubleField(_ raw: Any?) -> Double? {
    if let d = raw as? Double, d.isFinite { return d }
    if let n = raw as? NSNumber, n.doubleValue.isFinite { return n.doubleValue }
    if let s = raw as? String, let d = Double(s), d.isFinite { return d }
    return nil
  }
}
