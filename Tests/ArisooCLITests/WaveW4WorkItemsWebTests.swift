@testable import arisoo
import ArisooCore
import ArisooSQL
@testable import ArisooWeb
import Foundation
import os
import Testing

private final class W4MockWorkItemStore: MemoryStoreProvider, @unchecked Sendable {
  let configuredCollections = ["homelab", "private_mem"]
  let supportsLinkAndRetract = false

  func search(namespace: String?, query: String, archived: Bool) async throws -> [MemoryEntry] { [] }
  func revise(id: UUID, revision: UUID, content: String?, archive: Bool) async throws -> MemoryEntry {
    throw ArisooError.notFound("unused")
  }
  func query(_ filter: MemoryQuery) async throws -> MemorySearchPage {
    MemorySearchPage(items: [], total: 0, hasMore: false, collections: filter.collections ?? [])
  }
  func facets(collections: [String]?) async throws -> MemoryFacets { MemoryFacets() }
  func getItem(id: UUID, collection: String?, allowedCollections: [String]?) async throws -> MemoryDetail {
    throw ArisooError.notFound("unused")
  }
  func create(_ req: MemoryCreateRequest) async throws -> MemoryEntry {
    throw ArisooError.securityViolation("Disabled")
  }
  func reviseExtended(_ req: MemoryReviseRequest, allowedCollections: [String]?) async throws -> MemoryEntry {
    throw ArisooError.securityViolation("Disabled")
  }
  func link(_ req: MemoryLinkRequest, allowedCollections: [String]?) async throws -> MemoryEntry {
    throw ArisooError.securityViolation("Disabled")
  }
  func graph(_ req: MemoryGraphRequest) async throws -> MemoryGraph {
    MemoryGraph(nodes: [], edges: [], totalMemories: 0)
  }
  func telemetry(collections: [String]?) async throws -> MemoryStoreTelemetry {
    MemoryStoreTelemetry()
  }
  func streamCollectionCounts(collections: [String]?) async throws -> [String: Int] { [:] }

  func workItems(_ filter: WorkItemQuery) async throws -> WorkItemListResponse {
    WorkItemListResponse(
      items: [
        WorkItemSummary(
          key: WorkItemKey(collection: "homelab", resolvedScope: "homelab/a", canonicalTaskRef: "local:T-001"),
          provider: "local",
          status: "doing",
          title: "Task 1 A"
        ),
      ],
      collections: filter.collections ?? []
    )
  }

  func workItemDetail(
    taskRef: String,
    collection: String?,
    project: String?,
    allowedCollections: [String]?,
    includeLegacy: Bool,
    cursor: String?
  ) async throws -> WorkItemDetailResponse {
    if project == nil && taskRef == "local:T-001" {
      throw WorkItemAmbiguityError(
        taskRef: "local:T-001",
        candidates: [
          WorkItemKey(collection: "homelab", resolvedScope: "homelab/a", canonicalTaskRef: "local:T-001"),
          WorkItemKey(collection: "homelab", resolvedScope: "homelab/b", canonicalTaskRef: "local:T-001"),
        ]
      )
    }
    return WorkItemDetailResponse(
      key: WorkItemKey(collection: collection ?? "homelab", resolvedScope: project ?? "homelab/a", canonicalTaskRef: taskRef),
      title: "Resolved Task",
      provider: "local",
      status: "doing"
    )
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
    if project == nil && focusRef == "local:T-001" {
      throw WorkItemAmbiguityError(
        taskRef: "local:T-001",
        candidates: [
          WorkItemKey(collection: "homelab", resolvedScope: "homelab/a", canonicalTaskRef: "local:T-001"),
          WorkItemKey(collection: "homelab", resolvedScope: "homelab/b", canonicalTaskRef: "local:T-001"),
        ]
      )
    }
    return WorkItemDAGResponse(
      nodes: [
        WorkItemDAGNode(
          id: "homelab|homelab/a|local:T-001",
          key: WorkItemKey(collection: "homelab", resolvedScope: "homelab/a", canonicalTaskRef: "local:T-001"),
          label: "Task 1",
          inCycle: true
        ),
      ],
      edges: [],
      cycles: [["homelab|homelab/a|local:T-001"]],
      hasCycles: true,
      includeMemories: includeMemories
    )
  }
}

private final class W4TestBackend: ArisooWebBackend, @unchecked Sendable {
  let projectName = "W4 Test"
  let executor: any QueryExecutor = EmptyExecutor()
  let memoryStore: (any MemoryStoreProvider)? = W4MockWorkItemStore()
  let privateMemoryCollections: [String] = ["private_mem"]
  private let signingKey = Data("w4-signing-key-32-bytes-long-000".utf8)

  func verifyMemoryUnlockToken(_ token: String) async -> Bool { false }
  func memorySessionSigningKey() async -> Data? { signingKey }
  func privateSessionSettings() async -> PrivateSessionSettings { PrivateSessionSettings() }
  func health() async -> JSONValue { .object(["status": .string("ok")]) }
  func listJobs() async -> [JobSpec] { [] }
  func recentRuns(limit: Int) async throws -> [JobRunRecord] { [] }
  func triggerJob(id: String) async throws -> JobRunRecord { throw ArisooError.notFound(id) }
  func listModels() async -> [ModelSpec] { [] }
  func lineageGraph() async -> JSONValue { .object(["nodes": .array([]), "edges": .array([])]) }
  func freshness() async throws -> [FreshnessStatus] { [] }
  func listTenants() async -> [String] { ["shared"] }
  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0, estimatedBytes: 0)
  }
  func explainSQL(_ sql: String, analyze: Bool) async throws -> JSONValue { .object([:]) }

  private struct EmptyExecutor: QueryExecutor {
    func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
      QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0, estimatedBytes: 0)
    }
    func execute(_ sql: String, timeoutSeconds: Double) async throws {}
  }
}

@Suite(.serialized)
struct WaveW4WorkItemsWebTests {
  @Test
  func workItemRoutesEnforceGetOnly403LockedAnd409Ambiguity() throws {
    let backend = W4TestBackend()
    let server = ArisooWebServer(
      backend: backend,
      bindAddress: "127.0.0.1",
      port: 0,
      allowedHosts: ["arisoo.local.example"]
    )
    let port = try server.start()
    defer { server.stop() }

    func send(_ method: String, _ path: String, headers: [String: String] = [:]) throws -> (Int, Data) {
      let url = URL(string: "http://127.0.0.1:\(port)\(path)")!
      var req = URLRequest(url: url)
      req.httpMethod = method
      req.setValue("arisoo.local.example", forHTTPHeaderField: "Host")
      for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
      let box = OSAllocatedUnfairLock<(Int, Data)>(initialState: (0, Data()))
      let sem = DispatchSemaphore(value: 0)
      URLSession(configuration: .ephemeral).dataTask(with: req) { data, resp, _ in
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        box.withLock { $0 = (code, data ?? Data()) }
        sem.signal()
      }.resume()
      sem.wait()
      return box.withLock { $0 }
    }

    let proxied = ["X-Forwarded-For": "10.0.0.9"]

    // 1. Public collection GET succeeds
    let (stList, _) = try send("GET", "/api/memory/work-items?collection=homelab", headers: proxied)
    #expect(stList == 200)

    // 2. Locked private collection returns 403 on all 3 routes
    for path in [
      "/api/memory/work-items?collection=private_mem",
      "/api/memory/work-items/detail?collection=private_mem&task_ref=local:T-001",
      "/api/memory/work-items/dag?collection=private_mem",
    ] {
      let (st, _) = try send("GET", path, headers: proxied)
      #expect(st == 403)
    }

    // 3. Omitting project across colliding refs returns 409 Conflict with candidates
    let (stAmbig, ambigData) = try send(
      "GET",
      "/api/memory/work-items/detail?collection=homelab&task_ref=local:T-001",
      headers: proxied
    )
    #expect(stAmbig == 409)
    let ambigObj = try JSONSerialization.jsonObject(with: ambigData) as? [String: Any]
    let candidates = ambigObj?["candidates"] as? [[String: Any]]
    #expect(candidates?.count == 2)

    // 4. Explicit project resolves cleanly -> 200
    let (stDet, _) = try send(
      "GET",
      "/api/memory/work-items/detail?collection=homelab&project=homelab/a&task_ref=local:T-001",
      headers: proxied
    )
    #expect(stDet == 200)

    // 5. POST rejected with 405 Method Not Allowed (strictly read-only!)
    let (stPost, _) = try send("POST", "/api/memory/work-items", headers: proxied)
    #expect(stPost == 405)

    // 6. DAG returns cycle metadata
    let (stDag, dagData) = try send("GET", "/api/memory/work-items/dag?collection=homelab", headers: proxied)
    #expect(stDag == 200)
    let dagObj = try JSONSerialization.jsonObject(with: dagData) as? [String: Any]
    #expect(dagObj?["has_cycles"] as? Bool == true)

    // 7. A3: Ambiguous DAG focus returns 409 Conflict with candidates
    let (stDagAmbig, dagAmbigData) = try send(
      "GET",
      "/api/memory/work-items/dag?collection=homelab&focus_ref=local:T-001",
      headers: proxied
    )
    #expect(stDagAmbig == 409)
    let dagAmbigObj = try JSONSerialization.jsonObject(with: dagAmbigData) as? [String: Any]
    #expect((dagAmbigObj?["candidates"] as? [[String: Any]])?.count == 2)

    // 8. A1: Embedded UI clears work-item selection/state on lock and on unauthorized refresh
    let js = EmbeddedUIScript.js
    #expect(js.contains("function clearWorkItemState()"))
    #expect(js.contains("function isWiSelectedAuthorized(data)"))
    #expect(js.contains("clearWorkItemState();"))
    #expect(js.contains("if (!state.wiSelected || !isWiSelectedAuthorized(data))"))
  }
}
