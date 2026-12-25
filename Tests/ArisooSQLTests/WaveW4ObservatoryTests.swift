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

    // A5: Tighten obsidian:// (no port, no extra path, no userinfo, vault traversal/slashes/control)
    #expect(WorkItemURLValidator.validate("obsidian://open/?vault=notes&file=projects/foo", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open:9000?vault=notes&file=a", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open:?vault=notes&file=a", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open/extra?vault=notes&file=a", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://user@open?vault=notes&file=a", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=..&file=a", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=../escape&file=a", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=a/b&file=a", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=a%2fb&file=a", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=a%5cb&file=a", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=notes%00&file=a", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=notes&file=a%00b", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=notes&file=a%0ab", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=notes&file=a%2f..%2fb", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=notes&file=/abs/path", policy: policy).isValid)
    #expect(!WorkItemURLValidator.validate("obsidian://open?vault=notes&file=a&heading=bad%7f", policy: policy).isValid)

    // A5: Reject percent-encoded ASCII control chars (0x00..=0x1F, 0x7F) in https://
    for ctrl in ["%00", "%09", "%0a", "%0D", "%1f", "%7F", "%2500"] {
      #expect(!WorkItemURLValidator.validate("https://jira.oktech.example/browse/T-1\(ctrl)", policy: policy).isValid)
      #expect(!WorkItemURLValidator.validate("https://jira.oktech.example/browse/T-1?x=\(ctrl)", policy: policy).isValid)
      #expect(!WorkItemURLValidator.validate("https://jira.oktech.example/browse/T-1#h\(ctrl)", policy: policy).isValid)
    }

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

  // MARK: - Cross-Review #2 Regression Tests (A2–A8)

  @Test
  func a6LocalTaskRefDoesNotTruncateLargeNumbers() {
    #expect(TaskRefHelper.parseCanonical("local:T-1")?.canonical == "local:T-001")
    #expect(TaskRefHelper.parseCanonical("local:T-42")?.canonical == "local:T-042")
    #expect(TaskRefHelper.parseCanonical("local:T-4294967297")?.canonical == "local:T-4294967297")
    #expect(TaskRefHelper.parseCanonical("local:T-999999999999")?.canonical == "local:T-999999999999")
    #expect(TaskRefHelper.parseCanonical("local:T-+1") == nil)
    #expect(TaskRefHelper.parseCanonical("local:T--1") == nil)
    #expect(TaskRefHelper.parseCanonical("local:T-") == nil)
  }

  @Test
  func a2OwnerQualifiedResolvedScopeIsolatesAliceAndBob() async throws {
    let points: [String] = [
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","project":"app","user_id":"alice","node_id":"work_item:local:T-001","task_id":"local:T-001","title":"Alice Task","content":"Alice task","metadata":{"owner":"alice","resolved_scope":"alice/app"}}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","project":"app","user_id":"alice","task_id":"local:T-001","title":"Alice Secret Note","content":"alice-only","created_at":"2026-12-25T10:00:00Z","metadata":{"owner":"alice","resolved_scope":"alice/app"}}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","project":"app","user_id":"bob","node_id":"work_item:local:T-001","task_id":"local:T-001","title":"Bob Task","content":"Bob task","metadata":{"owner":"bob","resolved_scope":"bob/app"}}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","project":"app","user_id":"bob","task_id":"local:T-001","title":"Bob Private Note","content":"bob-only","created_at":"2026-12-25T11:00:00Z","metadata":{"owner":"bob","resolved_scope":"bob/app"}}}"#,
    ]
    MockW4QdrantProtocol.reset { _, _ in
      let body = #"{"result":{"points":["# + points.joined(separator: ",") + #"],"next_page_offset":null}}"#
      return (200, Data(body.utf8))
    }
    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab"],
      session: makeW4MockSession()
    )

    let list = try await store.workItems(WorkItemQuery(collections: ["homelab"]))
    #expect(list.items.count == 2)
    #expect(Set(list.items.map(\.key.resolvedScope)) == ["alice/app", "bob/app"])

    // Omitting project throws ambiguity
    await #expect(throws: WorkItemAmbiguityError.self) {
      _ = try await store.workItemDetail(
        taskRef: "local:T-001", collection: "homelab", project: nil,
        allowedCollections: ["homelab"], includeLegacy: true, cursor: nil
      )
    }

    // Alice and Bob timelines are completely separate
    let alice = try await store.workItemDetail(
      taskRef: "local:T-001", collection: "homelab", project: "alice/app",
      allowedCollections: ["homelab"], includeLegacy: true, cursor: nil
    )
    #expect(alice.key.resolvedScope == "alice/app")
    #expect(alice.timeline.map(\.title) == ["Alice Secret Note"])

    let bob = try await store.workItemDetail(
      taskRef: "local:T-001", collection: "homelab", project: "bob/app",
      allowedCollections: ["homelab"], includeLegacy: true, cursor: nil
    )
    #expect(bob.key.resolvedScope == "bob/app")
    #expect(bob.timeline.map(\.title) == ["Bob Private Note"])
  }

  @Test
  func a3MultiCollectionExplicitProjectAndDagFocusAndIncompleteFailClosed() async throws {
    let pA = #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"shared/proj","node_id":"work_item:local:T-001","task_id":"local:T-001","title":"Col A Task","content":"A"}}"#
    let pB = #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"shared/proj","node_id":"work_item:local:T-001","task_id":"local:T-001","title":"Col B Task","content":"B"}}"#
    MockW4QdrantProtocol.reset { req, _ in
      if req.url?.path.contains("/col-a/") == true {
        return (200, Data((#"{"result":{"points":["# + pA + #"],"next_page_offset":null}}"#).utf8))
      }
      return (200, Data((#"{"result":{"points":["# + pB + #"],"next_page_offset":null}}"#).utf8))
    }
    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["col-a", "col-b"],
      session: makeW4MockSession()
    )

    // Explicit project across two collections MUST throw WorkItemAmbiguityError
    await #expect(throws: WorkItemAmbiguityError.self) {
      _ = try await store.workItemDetail(
        taskRef: "local:T-001", collection: nil, project: "shared/proj",
        allowedCollections: ["col-a", "col-b"], includeLegacy: true, cursor: nil
      )
    }

    // Ambiguous DAG focus MUST throw WorkItemAmbiguityError
    await #expect(throws: WorkItemAmbiguityError.self) {
      _ = try await store.workItemDAG(
        focusRef: "local:T-001", collection: nil, project: "shared/proj",
        allowedCollections: ["col-a", "col-b"], maxDepth: 4, includeMemories: false, cursor: nil
      )
    }

    // Incomplete scan MUST NOT assert uniqueness when collection or project is omitted
    MockW4QdrantProtocol.reset { _, body in
      let parsed = body.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
      let prev = parsed?.objectValue?["offset"]?.stringValue ?? "page-0"
      let n = Int(prev.replacingOccurrences(of: "page-", with: "")) ?? 0
      return (200, Data((#"{"result":{"points":["# + pA + #"],"next_page_offset":"page-\#(n + 1)"}}"#).utf8))
    }
    let incDetail = await #expect(throws: WorkItemAmbiguityError.self) {
      _ = try await store.workItemDetail(
        taskRef: "local:T-001", collection: nil, project: "shared/proj",
        allowedCollections: ["col-a"], includeLegacy: true, cursor: nil
      )
    }
    #expect(incDetail?.incomplete == true)
    #expect(incDetail?.nextCursor != nil)

    let incDag = await #expect(throws: WorkItemAmbiguityError.self) {
      _ = try await store.workItemDAG(
        focusRef: "local:T-001", collection: nil, project: "shared/proj",
        allowedCollections: ["col-a"], maxDepth: 4, includeMemories: false, cursor: nil
      )
    }
    #expect(incDag?.incomplete == true)
    #expect(incDag?.nextCursor != nil)
    #expect(!MockW4QdrantProtocol.requests().isEmpty)
  }

  @Test
  func a4ExcludesVersionedControlCompatAndStagedRetractedFromTimelines() async throws {
    let points: [String] = [
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/a","node_id":"work_item:local:T-001","task_id":"local:T-001","title":"Task 1","content":"Task 1"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"homelab/a","task_id":"local:T-001","title":"Visible Memory","content":"visible","state":"active","created_at":"2026-12-25T10:00:00Z"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"kind":"artesian.control.v1","namespace_path":"homelab/a","task_id":"local:T-001","title":"Control V1","content":"skip"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"kind":"artesian.compat.v1","namespace_path":"homelab/a","task_id":"local:T-001","title":"Compat V1","content":"skip"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"kind":"artesian.control.v2","namespace_path":"homelab/a","task_id":"local:T-001","title":"Control V2","content":"skip"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"metadata":{"kind":"artesian.compat.v1"},"namespace_path":"homelab/a","task_id":"local:T-001","title":"Meta Compat V1","content":"skip"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"homelab/a","task_id":"local:T-001","title":"Retracted Note","content":"gone","state":"retracted"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"homelab/a","task_id":"local:T-001","title":"Staged State Note","content":"draft","state":"staged"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"homelab/a","task_id":"local:T-001","title":"Staged Phase Note","content":"draft","state":"archived","metadata":{"artesian_revision_phase":"staged"}}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"memory","namespace_path":"homelab/a","task_id":"local:T-001","title":"Staged Dotted Phase Note","content":"draft","state":"active","metadata":{"artesian.revision.phase":"staged"}}}"#,
    ]
    MockW4QdrantProtocol.reset { _, _ in
      let body = #"{"result":{"points":["# + points.joined(separator: ",") + #"],"next_page_offset":null}}"#
      return (200, Data(body.utf8))
    }
    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab"],
      session: makeW4MockSession()
    )

    // Verify QdrantMemoryStore.isMemoryPlanePoint also rejects versioned control/compat kinds
    #expect(!QdrantMemoryStore.isMemoryPlanePoint(
      rawID: .string("1"),
      payload: ["kind": .string("artesian.control.v1")]
    ))
    #expect(!QdrantMemoryStore.isMemoryPlanePoint(
      rawID: .string("2"),
      payload: ["kind": .string("artesian.compat.v1")]
    ))
    #expect(!QdrantMemoryStore.isMemoryPlanePoint(
      rawID: .string("3"),
      payload: ["metadata": .object(["kind": .string("artesian.control.v2")])]
    ))

    let detail = try await store.workItemDetail(
      taskRef: "local:T-001", collection: "homelab", project: "homelab/a",
      allowedCollections: ["homelab"], includeLegacy: true, cursor: nil
    )
    #expect(detail.timeline.map(\.title) == ["Visible Memory"])
  }

  @Test
  func a7HonorsRelationSubjectForArtesianBlockers() async throws {
    // Artesian stores blocker edges on the BLOCKED task (T-002) with subject=T-001, object=T-002!
    let ext1 = #"{"v":2,"work_item":{"primary_ref":"local:T-001","provider":"local","status":"doing","title":"Blocker Task"}}"#
    let ext2 = #"{"v":2,"work_item":{"primary_ref":"local:T-002","provider":"local","status":"blocked","title":"Blocked Task"}}"#
    let points: [String] = [
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/a","node_id":"work_item:local:T-001","task_id":"local:T-001","content":"Blocker Task","metadata":{"artesian.v2.ext":\#(try jsonEscape(ext1))}}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/a","node_id":"work_item:local:T-002","task_id":"local:T-002","content":"Blocked Task","relations":[{"subject":"work_item:local:T-001","predicate":"blocks","object":"work_item:local:T-002","source_node_id":"work_item:local:T-002"}],"metadata":{"artesian.v2.ext":\#(try jsonEscape(ext2))}}}"#,
    ]
    MockW4QdrantProtocol.reset { _, _ in
      let body = #"{"result":{"points":["# + points.joined(separator: ",") + #"],"next_page_offset":null}}"#
      return (200, Data(body.utf8))
    }
    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab"],
      session: makeW4MockSession()
    )

    let dag = try await store.workItemDAG(
      focusRef: nil, collection: "homelab", project: "homelab/a",
      allowedCollections: ["homelab"], maxDepth: 4, includeMemories: false, cursor: nil
    )
    #expect(dag.edges.count == 1)
    #expect(dag.edges[0].from == "homelab|homelab/a|local:T-001")
    #expect(dag.edges[0].to == "homelab|homelab/a|local:T-002")
    #expect(dag.edges[0].predicate == "blocks")
    let n1 = try #require(dag.nodes.first { $0.key.canonicalTaskRef == "local:T-001" })
    let n2 = try #require(dag.nodes.first { $0.key.canonicalTaskRef == "local:T-002" })
    #expect(n1.blocksCount == 1)
    #expect(n1.isBlockerRoot == true)
    #expect(n2.blockedByCount == 1)

    let det2 = try await store.workItemDetail(
      taskRef: "local:T-002", collection: "homelab", project: "homelab/a",
      allowedCollections: ["homelab"], includeLegacy: true, cursor: nil
    )
    #expect(det2.outgoingEdges.isEmpty)
    #expect(det2.incomingEdges.contains { $0.predicate == "blocked_by" && $0.isComputedInverse && $0.toRef == "local:T-001" })

    let det1 = try await store.workItemDetail(
      taskRef: "local:T-001", collection: "homelab", project: "homelab/a",
      allowedCollections: ["homelab"], includeLegacy: true, cursor: nil
    )
    #expect(det1.outgoingEdges.contains { $0.predicate == "blocks" && $0.toRef == "local:T-002" })
  }

  @Test
  func a8ResultLimitTruncationAlwaysEmitsNextCursorForFullPagination() async throws {
    let points = (1...5).map { i -> String in
      let ref = String(format: "local:T-%03d", i)
      return #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/a","node_id":"work_item:\#(ref)","task_id":"\#(ref)","title":"Task \#(i)","content":"Task \#(i)","created_at":"2026-12-25T10:0\#(i):00Z"}}"#
    }
    MockW4QdrantProtocol.reset { _, _ in
      let body = #"{"result":{"points":["# + points.joined(separator: ",") + #"],"next_page_offset":null}}"#
      return (200, Data(body.utf8))
    }
    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://qdrant.test:6333")!,
      collections: ["homelab"],
      session: makeW4MockSession()
    )

    var collected: [String] = []
    var cursor: String? = nil
    var pages = 0
    while true {
      pages += 1
      #expect(pages <= 5)
      let res = try await store.workItems(WorkItemQuery(collections: ["homelab"], limit: 2, cursor: cursor))
      collected.append(contentsOf: res.items.map(\.key.canonicalTaskRef))
      if res.incomplete {
        let next = try #require(res.nextCursor)
        #expect(!next.isEmpty)
        cursor = next
      } else {
        #expect(res.nextCursor == nil)
        break
      }
    }
    #expect(pages == 3)
    #expect(collected.count == 5)
    #expect(Set(collected) == ["local:T-001", "local:T-002", "local:T-003", "local:T-004", "local:T-005"])

    // Combined mid-scan budget + result limit truncation must reach every item across pages
    let p1 = [
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/a","node_id":"work_item:local:T-001","task_id":"local:T-001","title":"T1","content":"T1","created_at":"2026-12-25T10:01:00Z"}}"#,
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/a","node_id":"work_item:local:T-002","task_id":"local:T-002","title":"T2","content":"T2","created_at":"2026-12-25T10:02:00Z"}}"#,
    ]
    let p2 = [
      #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/a","node_id":"work_item:local:T-003","task_id":"local:T-003","title":"T3","content":"T3","created_at":"2026-12-25T10:03:00Z"}}"#,
    ]
    MockW4QdrantProtocol.reset { _, body in
      let parsed = body.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
      if parsed?.objectValue?["offset"]?.stringValue == "page-2" {
        return (200, Data((#"{"result":{"points":["# + p2.joined(separator: ",") + #"],"next_page_offset":null}}"#).utf8))
      }
      return (200, Data((#"{"result":{"points":["# + p1.joined(separator: ",") + #"],"next_page_offset":"page-2"}}"#).utf8))
    }
    var combined: [String] = []
    cursor = nil
    pages = 0
    while true {
      pages += 1
      #expect(pages <= 5)
      let res = try await store.workItems(WorkItemQuery(collections: ["homelab"], limit: 1, cursor: cursor, maxScanPages: 1))
      combined.append(contentsOf: res.items.map(\.key.canonicalTaskRef))
      if res.incomplete {
        let next = try #require(res.nextCursor)
        #expect(!next.isEmpty)
        cursor = next
      } else {
        #expect(res.nextCursor == nil)
        break
      }
    }
    #expect(Set(combined) == ["local:T-001", "local:T-002", "local:T-003"])
  }

  @Test
  func qdrantTTLCacheInvalidationAndWorkItemPrefilter() async throws {
    // 1. Verify buildWorkItemScanFilter keeps must_not exclusions and adds indexed should pre-filter
    let filter = QdrantMemoryStore.buildWorkItemScanFilter(project: "homelab/a")
    let filterJSON = String(decoding: try JSONEncoder().encode(filter), as: UTF8.self)
    #expect(filterJSON.contains(#""task_id""#))
    #expect(filterJSON.contains(#""task_refs""#))
    #expect(filterJSON.contains(#""work_item""#))
    #expect(filterJSON.contains(#""must_not""#))
    #expect(filterJSON.contains(#""__artesian_compat""#))
    #expect(filterJSON.contains(#""staged""#))

    // 2. Verify TTL cache hits & invalidation for telemetry and workItems
    let session = makeW4MockSession()
    let store = QdrantMemoryStore(
      baseURL: URL(string: "http://127.0.0.1:6333")!,
      collections: ["homelab", "personal"],
      allowLoopbackHTTP: true,
      cacheTTL: 15,
      session: session
    )
    let wiPoint = #"{"id":"\#(UUID().uuidString.lowercased())","payload":{"entity_kind":"work_item","namespace_path":"homelab/a","node_id":"work_item:local:T-010","task_id":"local:T-010","title":"Cached Item","content":"Body","created_at":"2026-12-25T12:00:00Z"}}"#

    MockW4QdrantProtocol.reset { req, _ in
      let path = req.url?.path ?? ""
      if path.hasSuffix("/points/count") {
        return (200, Data(#"{"result":{"count":5}}"#.utf8))
      }
      if path.hasSuffix("/facet") {
        return (200, Data(#"{"result":{"hits":[{"value":"active","count":5}]}}"#.utf8))
      }
      if path.hasSuffix("/points/scroll") {
        return (200, Data((#"{"result":{"points":["# + wiPoint + #"],"next_page_offset":null}}"#).utf8))
      }
      return (404, Data())
    }

    // Telemetry: first call hits Qdrant, second call is served from 15s TTL cache
    let tel1 = try await store.telemetry(collections: ["homelab", "personal"])
    #expect(tel1.totalPoints == 10)
    let afterTel1 = MockW4QdrantProtocol.requests().count
    #expect(afterTel1 >= 10)

    let tel2 = try await store.telemetry(collections: ["personal", "homelab"])
    #expect(tel2.totalPoints == 10)
    #expect(MockW4QdrantProtocol.requests().count == afterTel1)

    // Work items: first call hits Qdrant, second call hits cache
    let wi1 = try await store.workItems(WorkItemQuery(collections: ["homelab"], project: "homelab/a", limit: 50))
    #expect(wi1.items.map(\.key.canonicalTaskRef) == ["local:T-010"])
    let afterWI1 = MockW4QdrantProtocol.requests().count
    #expect(afterWI1 > afterTel1)

    let wi2 = try await store.workItems(WorkItemQuery(collections: ["homelab"], project: "homelab/a", limit: 50))
    #expect(wi2.items.count == 1)
    #expect(MockW4QdrantProtocol.requests().count == afterWI1)

    // Invalidation forces fresh Qdrant calls
    await store.invalidateCaches()
    _ = try await store.telemetry(collections: ["homelab", "personal"])
    #expect(MockW4QdrantProtocol.requests().count > afterWI1)
    let afterTel3 = MockW4QdrantProtocol.requests().count
    _ = try await store.workItems(WorkItemQuery(collections: ["homelab"], project: "homelab/a", limit: 50))
    #expect(MockW4QdrantProtocol.requests().count > afterTel3)
  }

  private func jsonEscape(_ raw: String) throws -> String {
    let data = try JSONEncoder().encode(raw)
    return String(decoding: data, as: UTF8.self)
  }
}
