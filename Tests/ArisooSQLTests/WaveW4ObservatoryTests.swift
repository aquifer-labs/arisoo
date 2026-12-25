import ArisooCore
@testable import ArisooSQL
import Foundation
import Testing

private final class MockW4QdrantProtocol: URLProtocol, @unchecked Sendable {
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
      guard let fn else { throw NSError(domain: "MockW4Qdrant", code: 500) }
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

private func makeW4MockSession() -> URLSession {
  let cfg = URLSessionConfiguration.ephemeral
  cfg.protocolClasses = [MockW4QdrantProtocol.self]
  return URLSession(configuration: cfg)
}

@Suite(.serialized)
struct WaveW4ObservatoryTests {
  // MARK: - ARI-05 Telemetry Tests

  @Test
  func telemetryDirectoryPrecedenceAndFiles() throws {
    let dir1 = ArtesianTelemetryReader.resolveDirectory(environment: [
      "ARTESIAN_STATS_DIR": "/tmp/custom-stats",
      "XDG_STATE_HOME": "/tmp/xdg-state",
    ])
    #expect(dir1.path == "/tmp/custom-stats")

    let dir2 = ArtesianTelemetryReader.resolveDirectory(environment: [
      "XDG_STATE_HOME": "/tmp/xdg-state",
    ])
    #expect(dir2.path == "/tmp/xdg-state/artesian")

    let dir3 = ArtesianTelemetryReader.resolveDirectory(environment: [:])
    #expect(dir3.lastPathComponent == ".artesian")

    // Populate temp directory with upkeep-state*.json, qualify.jsonl, DREAMS.md, token_savings.json, telemetry_v2.json
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-w4-tel-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    try Data(#"{"status":"ok","last_run":"2026-12-25T10:00:00Z","scanned":500,"candidates":12,"archived":4,"errors":0}"#.utf8)
      .write(to: tmp.appendingPathComponent("upkeep-state-homelab.json"))
    try Data(#"{"status":"warn","scanned":200,"candidates":3,"expired":1,"errors":1}"#.utf8)
      .write(to: tmp.appendingPathComponent("upkeep-state-personal.json"))

    let qualifyJSONL = #"""
      {"ts":"2026-12-25T09:00:00Z","decision":"promote","score":0.82,"reason":"high signal Bearer topsecret999","node_id":"node-abc","baseline":"old claim","candidate":"new claim"}
      """#
    try Data(qualifyJSONL.utf8).write(to: tmp.appendingPathComponent("qualify.jsonl"))

    let dreamsMD = """
      # Dream Bundle
      ## Merge duplicate ClickHouse notes
      Combined two identical partitioning memories.
      ## Promote runbook
      Ready for human review.
      """
    try Data(dreamsMD.utf8).write(to: tmp.appendingPathComponent("DREAMS.md"))

    let savingsJSON = #"""
      {
        "calls": 50,
        "returned_total": 4000,
        "baseline_total": 5000,
        "saved_total": 1000,
        "judge_cost_total": 0.1234,
        "by_op": {"memory.context": {"calls": 30, "returned_total": 2500, "baseline_total": 3000, "saved_total": 500}},
        "by_session": {"sess-001": {"calls": 10, "returned_total": 800, "baseline_total": 1000, "saved_total": 200}},
        "by_judge": {"j-mini": {"calls": 5, "cost_total": 0.1234, "saved_total": 100, "tokens_total": 900}}
      }
      """#
    try Data(savingsJSON.utf8).write(to: tmp.appendingPathComponent("token_savings.json"))

    let tv2NullJSON = #"""
      {
        "recall_to_use_ratio": null,
        "read_calls_with_hits": 0,
        "mark_used_calls": 0,
        "write_calls": 7,
        "skip_calls": 3,
        "reject_calls": 1,
        "tokens_corpus_baseline": 120000,
        "candidate_queue_backlog": 14,
        "by_harness": {
          "pi": {"sessions_total": 40, "sessions_triggered": 28, "read_calls": 100, "write_calls": 15, "mark_used_calls": 20, "capability_status": "verified"}
        },
        "hook_latencies": {
          "UserPromptSubmit": {"p50_ms": 22.5, "p95_ms": 68.1, "count": 40}
        }
      }
      """#
    try Data(tv2NullJSON.utf8).write(to: tmp.appendingPathComponent("telemetry_v2.json"))

    let upkeep = ArtesianTelemetryReader.readUpkeepStates(in: tmp)
    #expect(upkeep.count == 2)
    #expect(upkeep[0].file == "upkeep-state-homelab.json")
    #expect(upkeep[0].scanned == 500)
    #expect(upkeep[1].errors == 1)

    let qualifyUnlocked = ArtesianTelemetryReader.readQualifySummary(in: tmp, redactPrivateDetails: false)
    #expect(qualifyUnlocked.available == true)
    #expect(qualifyUnlocked.total == 1)
    #expect(qualifyUnlocked.byDecision["promote"] == 1)
    #expect(qualifyUnlocked.recent.first?.candidateSnippet == "new claim")
    #expect(qualifyUnlocked.recent.first?.baselineSnippet == "old claim")
    #expect(!qualifyUnlocked.recent.description.contains("topsecret999"))

    let qualifyLocked = ArtesianTelemetryReader.readQualifySummary(in: tmp, redactPrivateDetails: true)
    #expect(qualifyLocked.recent.first?.candidateSnippet == nil)
    #expect(qualifyLocked.recent.first?.nodeID == nil)

    let dreams = ArtesianTelemetryReader.readDreamsSummary(in: tmp, redactPrivateDetails: false)
    #expect(dreams.available == true)
    #expect(dreams.entryCount == 2)
    #expect(dreams.entries.first?.proposalKind == "merge")

    let savings = ArtesianTelemetryReader.readTokenSavings(in: tmp)
    #expect(savings.bySession["sess-001"]?.calls == 10)
    #expect(savings.bySession["sess-001"]?.savedTotal == 200)
    #expect(savings.judgeCostTotal == 0.1234)
    #expect(savings.byJudge["j-mini"]?.tokensTotal == 900)

    let tv2 = ArtesianTelemetryReader.readTelemetryV2(in: tmp)
    #expect(tv2.available == true)
    #expect(tv2.recallToUseRatio == nil)
    #expect(tv2.recallToUseDisplay == "N/A")
    #expect(tv2.candidateQueueBacklog == 14)
    #expect(tv2.byHarness["pi"]?.sessionsTriggered == 28)
    #expect(tv2.hookLatencies["UserPromptSubmit"]?.p95Ms == 68.1)

    // Verify encoded JSON carries `"recall_to_use_display":"N/A"`
    let encoded = try JSONEncoder().encode(tv2)
    let jsonObj = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
    #expect(jsonObj?["recall_to_use_display"] as? String == "N/A")

    // Verify non-null recall_to_use_ratio formats as percentage
    let tv2NonNull = ArtesianTelemetryReader.parseTelemetryV2(
      data: Data(#"{"recall_to_use_ratio":0.425,"read_calls_with_hits":40,"mark_used_calls":17}"#.utf8)
    )
    #expect(tv2NonNull.recallToUseDisplay == "42.5%")
  }

  // MARK: - TASK-04 URL Validator (§5.1.1)

  @Test
  func urlValidatorRejectsAttacksAndEnforcesAllowlist() {
    let policy = WorkItemURLValidator.Policy(
      allowedOrigins: ["https://jira.oktech.example", "https://github.com"],
      allowLoopbackHTTP: false
    )

    // Allowed
    #expect(WorkItemURLValidator.validate("https://jira.oktech.example/browse/OKDWH-17540", policy: policy).isValid)
    #expect(WorkItemURLValidator.validate("https://github.com/org/repo/pull/42", policy: policy).isValid)
    #expect(WorkItemURLValidator.validate("obsidian://open?vault=notes&file=projects/foo&heading=T-12", policy: policy).isValid)

    // Rejected attack vectors
    #expect(!WorkItemURLValidator.validate("javascript:alert(1)", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("file:///etc/passwd", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("https://user:pass@jira.oktech.example/browse/T-1", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("https://jira.oktech.example/browse/%2e%2e/secret", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("https://jira.oktech.example/browse/T-1\r\nX-Inject:1", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("https://jira.oktech.example/browse/T-1\\bad", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://advanced-uri?vault=notes&eval=1", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=notes&file=../../etc/passwd", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("https://evil.example/browse/OKDWH-1", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("http://jira.oktech.example/browse/OKDWH-1", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("http://127.0.0.1:8080/browse/T-1", policy: policy).isValid)

    // Loopback HTTP allowed ONLY when explicitly enabled and origin allowlisted
    let devPolicy = WorkItemURLValidator.Policy(
      allowedOrigins: ["http://127.0.0.1:8080"],
      allowLoopbackHTTP: true
    )
    #expect(WorkItemURLValidator.validate("http://127.0.0.1:8080/browse/T-1", policy: devPolicy).isValid)
    #expect(!WorkItemURLValidator.validate("http://192.168.1.5:8080/browse/T-1", policy: devPolicy).isValid)
  }

  // MARK: - TASK-04 Qualified Identity Isolation, Fallbacks, Inverses & Cycle Detection

  @Test
  func workItemIsolationAmbiguityFallbacksInversesCyclesAndReadOnly() async throws {
    let extA = #"{"v":2,"work_item":{"primary_ref":"local:T-001","provider":"local","status":"doing","title":"Project A task 1","external_url":"javascript:alert(1)"}}"#
    let extB = #"{"v":2,"work_item":{"primary_ref":"local:T-001","provider":"local","status":"todo","title":"Project B task 1"}}"#
    let secRefs = (1...20).map { "\"gh:org/repo#\($0)\"" }.joined(separator: ",")
    let extMemSec = #"{"v":2,"work_item":{"primary_ref":"local:T-001","secondary_refs":["# + secRefs + #"]}}"#
    let extEpicChild = #"{"v":2,"work_item":{"primary_ref":"local:T-010","provider":"local","status":"todo","title":"Child past 64 rels","parent_ref":"local:T-001"}}"#
    let extCycle1 = #"{"v":2,"work_item":{"primary_ref":"local:T-020","provider":"local","status":"blocked","title":"Cycle A"}}"#
    let extCycle2 = #"{"v":2,"work_item":{"primary_ref":"local:T-021","provider":"local","status":"blocked","title":"Cycle B"}}"#

    let jsonPoints: [String] = [
      // Project A: local:T-001 (with invalid javascript: URL -> must be stripped!)
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/proj-a","node_id":"work_item:local:T-001","task_id":"local:T-001","content":"Project A task 1","metadata":{"artesian.v2.ext":\#(try jsonEscape(extA))}}}"#,
      // Project B: local:T-001 (same ref, DIFFERENT scope -> must stay isolated!)
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/proj-b","node_id":"work_item:local:T-001","task_id":"local:T-001","content":"Project B task 1","metadata":{"artesian.v2.ext":\#(try jsonEscape(extB))}}}"#,
      // Memory linked to Project A via primary + 20 secondary_refs (>16!) + part_of
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"homelab/proj-a","node_id":"mem:1","task_id":"local:T-001","title":"Note with 20 secondary refs","content":"body","created_at":"2026-12-25T10:00:00Z","relations":[{"subject":"mem:1","predicate":"part_of","object":"work_item:local:T-001"}],"metadata":{"artesian.v2.ext":\#(try jsonEscape(extMemSec))}}}"#,
      // Epic child via overflow parent_ref (not stored in parent relations[])
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/proj-a","node_id":"work_item:local:T-010","task_id":"local:T-010","content":"Child past 64 rels","relations":[{"subject":"work_item:local:T-010","predicate":"blocks","object":"work_item:local:T-001"}],"metadata":{"artesian.v2.ext":\#(try jsonEscape(extEpicChild))}}}"#,
      // Cycle T-020 <-> T-021
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/proj-a","node_id":"work_item:local:T-020","task_id":"local:T-020","content":"Cycle A","relations":[{"subject":"work_item:local:T-020","predicate":"blocks","object":"work_item:local:T-021"}],"metadata":{"artesian.v2.ext":\#(try jsonEscape(extCycle1))}}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/proj-a","node_id":"work_item:local:T-021","task_id":"local:T-021","content":"Cycle B","relations":[{"subject":"work_item:local:T-021","predicate":"blocks","object":"work_item:local:T-020"}],"metadata":{"artesian.v2.ext":\#(try jsonEscape(extCycle2))}}}"#,
      // Legacy unprefixed task_id
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"homelab/proj-a","task_id":"OKDWH-17405","title":"Legacy ticket note","content":"legacy"}}"#,
      // Control / compat / evidence_chunk MUST be excluded!
      #"{"id":"__artesian_compat","payload":{"entity_kind":"memory","namespace_path":"homelab/proj-a","task_id":"local:T-001","content":"compat"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"control","namespace_path":"homelab/proj-a","task_id":"local:T-001","content":"control"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"evidence_chunk","namespace_path":"homelab/proj-a","task_id":"local:T-001","content":"chunk"}}"#,
    ]

    MockW4QdrantProtocol.reset { req, _ in
      if req.url?.path.hasSuffix("/points/scroll") == true {
        let body = #"{"result":{"points":["# + jsonPoints.joined(separator: ",") + #"],"next_page_offset":null}}"#
        return (200, Data(body.utf8))
      }
      return (404, Data())
    }

    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab"],
      allowedOrigins: ["https://jira.oktech.example"],
      session: makeW4MockSession()
    )

    // 1. Both projects' local:T-001 stay isolated; secondary ref #20 discovered; legacy bucket populated
    let list = try await store.workItems(WorkItemQuery(collections: ["homelab"]))
    let t001Items = list.items.filter { $0.key.canonicalTaskRef == "local:T-001" }
    #expect(t001Items.count == 2)
    #expect(Set(t001Items.map(\.key.resolvedScope)) == ["homelab/proj-a", "homelab/proj-b"])
    // Unsafe javascript: URL must fail closed
    let projA = try #require(t001Items.first { $0.key.resolvedScope == "homelab/proj-a" })
    #expect(projA.externalURL == nil)
    #expect(projA.externalURLValid == false)
    // Secondary ref #20 (>16) must be discovered!
    #expect(list.items.contains { $0.key.canonicalTaskRef == "gh:org/repo#20" })
    // Legacy unprefixed bucket
    #expect(list.legacyItems.contains { $0.key.canonicalTaskRef == "OKDWH-17405" })
    #expect(list.incomplete == false)

    // 2. Omitting project when local:T-001 collides MUST throw WorkItemAmbiguityError (-> 409 Conflict)
    await #expect(throws: WorkItemAmbiguityError.self) {
      _ = try await store.workItemDetail(
        taskRef: "local:T-001", collection: "homelab", project: nil,
        allowedCollections: ["homelab"], includeLegacy: true, cursor: nil
      )
    }

    // 3. Explicit project returns isolated detail + computed inverses (blocked_by) + overflow parent_ref child
    let detail = try await store.workItemDetail(
      taskRef: "local:T-001", collection: "homelab", project: "homelab/proj-a",
      allowedCollections: ["homelab"], includeLegacy: true, cursor: nil
    )
    #expect(detail.key.resolvedScope == "homelab/proj-a")
    #expect(detail.incomingEdges.contains { $0.predicate == "blocked_by" && $0.isComputedInverse && $0.toRef == "local:T-010" })
    #expect(detail.outgoingEdges.contains { $0.predicate == "parent_of" && $0.source == "parent_ref" && $0.toRef == "local:T-010" })
    #expect(detail.timeline.count == 1)

    // 4. DAG detects cycle T-020 <-> T-021
    let dag = try await store.workItemDAG(
      focusRef: nil, collection: "homelab", project: "homelab/proj-a",
      allowedCollections: ["homelab"], maxDepth: 4, includeMemories: false, cursor: nil
    )
    #expect(dag.hasCycles == true)
    #expect(dag.nodes.filter(\.inCycle).count == 2)

    // 5. Strict read-only Qdrant check: ONLY POST .../points/scroll (ZERO PUT/DELETE/payload writes!)
    for req in MockW4QdrantProtocol.requests() {
      #expect(req.method == "POST")
      #expect(req.path.hasSuffix("/points/scroll"))
      #expect(!req.path.contains("/points/payload"))
    }
  }

  @Test
  func workItemScanBudgetSetsIncompleteFlagWithCursor() async throws {
    let point = #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/a","node_id":"work_item:local:T-001","task_id":"local:T-001","content":"Task"}}"#
    MockW4QdrantProtocol.reset { _, _ in
      let body = #"{"result":{"points":[\#(point)],"next_page_offset":"cursor-page-2"}}"#
      return (200, Data(body.utf8))
    }
    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab"],
      session: makeW4MockSession()
    )
    let res = try await store.workItems(WorkItemQuery(collections: ["homelab"], maxScanPages: 1))
    #expect(res.incomplete == true)
    #expect(res.nextCursor != nil)
  }

  private func jsonEscape(_ raw: String) throws -> String {
    let data = try JSONEncoder().encode(raw)
    return String(decoding: data, as: UTF8.self)
  }
}
