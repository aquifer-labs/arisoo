import ArisooConnectors
import ArisooCore
import ArisooMCP
@testable import ArisooSQL
@testable import ArisooWeb
@testable import arisoo
import Foundation
import Testing

private final class V056MockURLProtocol: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, Data))?
  private static let lock = NSLock()

  static func setHandler(_ fn: @escaping (URLRequest) throws -> (Int, Data)) {
    lock.lock()
    defer { lock.unlock() }
    handler = fn
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    Self.lock.lock()
    let fn = Self.handler
    Self.lock.unlock()
    do {
      guard let fn else { throw URLError(.cannotConnectToHost) }
      let (status, data) = try fn(request)
      let resp = HTTPURLResponse(
        url: request.url!,
        statusCode: status,
        httpVersion: nil,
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

private func makeMockSession() -> URLSession {
  let cfg = URLSessionConfiguration.ephemeral
  cfg.protocolClasses = [V056MockURLProtocol.self]
  return URLSession(configuration: cfg)
}

@Suite("Arisoo v0.5.6 Backend Tests", .serialized)
struct V056BackendTests {
  @Test("Version is 0.5.10 and PWA service worker cache is arisoo-shell-v14")
  func versionAndPWACache() {
    #expect(ArisooVersion.current == "0.5.10")
    #expect(PWAAssets.serviceWorkerJS.contains("arisoo-shell-v14"))
  }

  @Test("Language detection handles ru, en, mixed, and native short-circuit")
  func languageDetectionAndNativeShortCircuit() async throws {
    #expect(MemoryTranslationCache.detectLanguage(title: "Привет мир", content: "Проверка перевода на русский язык") == "ru")
    #expect(MemoryTranslationCache.detectLanguage(title: "Hello world", content: "English technical record for DuckLake") == "en")
    #expect(MemoryTranslationCache.detectLanguage(title: "Привет", content: "Hello!") == "mixed")

    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("v056-trans-\(UUID().uuidString).sqlite3").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let cache = try MemoryTranslationCache(sqlitePath: tmp, endpoints: [], session: makeMockSession())

    let nativeRU = try await cache.translate(
      nodeId: "n-ru",
      lang: "ru",
      title: "Отчёт за неделю",
      content: "Все задачи выполнены без ошибок."
    )
    #expect(nativeRU.available == true)
    #expect(nativeRU.cached == true)
    #expect(nativeRU.provider == "native")
    #expect(nativeRU.reason == "already_in_target_language")
    #expect(nativeRU.detectedLang == "ru")

    // Mixed node with >=35% Cyrillic requested in "ru" returns native without failing.
    let mixedRU = try await cache.translate(
      nodeId: "n-mixed-ru",
      lang: "ru",
      title: "Проверка API",
      content: "DuckLake Arisoo Qdrant запуск задачи без ошибок"
    )
    #expect(mixedRU.available == true)
    #expect(mixedRU.provider == "native")
    #expect(mixedRU.reason == "already_in_target_language")

    // Tier alias matching covers both tN and lN (e.g. l1-atom, l2-scenario).
    #expect(FileMemoryStore.matchesTier("t1", tier: "l1-atom", trustTier: "inferred") == true)
    #expect(FileMemoryStore.matchesTier("t2", tier: "l2-scenario", trustTier: "inferred") == true)
    #expect(FileMemoryStore.matchesTier("t2", tier: "l1-atom", trustTier: "inferred") == false)
    #expect(FileMemoryStore.matchesTier("t4", tier: "archived", trustTier: nil) == true)
  }

  @Test("Translation cache invalidates on content_hash change and falls back to Gemini")
  func translationCacheHashAndGeminiFallback() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("v056-gem-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let keyFile = dir.appendingPathComponent("gemini.key")
    try Data("test-gemini-placeholder-key-123456".utf8).write(to: keyFile)
    let dbPath = dir.appendingPathComponent("cache.sqlite3").path

    var calls = 0
    V056MockURLProtocol.setHandler { req in
      calls += 1
      let absURL = req.url?.absoluteString ?? ""
      #expect(absURL.contains(":generateContent"))
      #expect(!absURL.contains("%3AgenerateContent"))
      #expect(req.value(forHTTPHeaderField: "x-goog-api-key") != nil)
      if absURL.contains("gemini-2.5-flash-lite") {
        return (404, Data(#"{"error":{"code":404,"message":"model retired"}}"#.utf8))
      }
      let body = """
        {"candidates":[{"content":{"parts":[{"text":"{\\"title\\":\\"Перевод \(calls)\\",\\"content\\":\\"Содержимое \(calls)\\"}"}]}}]}
        """
      return (200, Data(body.utf8))
    }

    let cache = try MemoryTranslationCache(
      sqlitePath: dbPath,
      endpoints: [],
      geminiAPIKeyFile: keyFile.path,
      geminiModel: "gemini-2.5-flash-lite",
      session: makeMockSession()
    )

    let first = try await cache.translate(nodeId: "n1", lang: "ru", title: "Alpha", content: "Original English text")
    #expect(first.available == true)
    #expect(first.cached == false)
    #expect(first.provider == "gemini:gemini-3.5-flash-lite")
    #expect(first.detectedLang == "en")
    #expect(calls == 2)

    // Same content -> SQLite cache hit (no extra network call).
    let second = try await cache.translate(nodeId: "n1", lang: "ru", title: "Alpha", content: "Original English text")
    #expect(second.cached == true)
    #expect(second.title == first.title)
    #expect(calls == 2)

    // Edited content -> content_hash mismatch invalidates cache and refreshes.
    let third = try await cache.translate(nodeId: "n1", lang: "ru", title: "Alpha", content: "Updated English text body")
    #expect(third.cached == false)
    #expect(calls == 4)
    #expect(third.title != first.title)
  }

  @Test("OpenBot pending/prompt/approval routes and strict RBAC guards")
  func openBotInteractiveAndRBAC() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("v056-ob-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    try Data("http://127.0.0.1:49999".utf8).write(to: dir.appendingPathComponent("url"))
    try Data("tok-test-openbot".utf8).write(to: dir.appendingPathComponent("token"))

    var capturedPaths: [String] = []
    V056MockURLProtocol.setHandler { req in
      let path = req.url?.path ?? ""
      capturedPaths.append("\(req.httpMethod ?? "GET") \(path)")
      if path == "/v1/agents/a1/pending" {
        return (200, Data(#"{"prompts":[{"id":"p1","header":"Need info"}],"approvals":[{"id":"ap1"}]}"#.utf8))
      }
      if path == "/v1/agents/a1/prompts/p1" {
        return (200, Data(#"{"ok":true}"#.utf8))
      }
      if path == "/v1/agents/a1/approvals/ap1" {
        return (200, Data(#"{"ok":true}"#.utf8))
      }
      if path == "/v1/agents/a1/deliveries/d1" {
        return (200, Data(#"{"id":"d1","status":"completed"}"#.utf8))
      }
      return (404, Data(#"{"error":"not found"}"#.utf8))
    }

    let rwCfg = ConnectorConfig(
      id: "openbot",
      kind: "openbot",
      baseURL: "http://127.0.0.1:49999",
      automationDir: dir.path,
      allowMutations: true,
      allowedAgentIDs: ["a1"]
    )
    let connector = OpenBotConnector(config: rwCfg, session: makeMockSession())

    let pending = try await connector.listPending(agentID: "a1")
    #expect(pending.objectValue?["prompts"]?.arrayValue?.count == 1)
    #expect(pending.objectValue?["approvals"]?.arrayValue?.count == 1)

    let delivery = try await connector.getDelivery(agentID: "a1", deliveryID: "d1")
    #expect(delivery.objectValue?["status"]?.stringValue == "completed")

    // Non-admin rejected for prompt/approval mutations.
    await #expect(throws: Error.self) {
      _ = try await connector.answerPrompt(agentID: "a1", requestID: "p1", answers: ["q1": ["yes"]], callerRole: .author)
    }
    await #expect(throws: Error.self) {
      _ = try await connector.answerApproval(agentID: "a1", requestID: "ap1", decision: "allow", callerRole: .readonly)
    }

    // Disallowed agent rejected even for admin.
    await #expect(throws: Error.self) {
      _ = try await connector.answerApproval(agentID: "a2", requestID: "ap1", decision: "allow", callerRole: .admin)
    }

    // Admin + allow_mutations + allowed_agent_ids succeeds.
    _ = try await connector.answerPrompt(agentID: "a1", requestID: "p1", answers: ["q1": ["optA"]], callerRole: .admin)
    _ = try await connector.answerApproval(agentID: "a1", requestID: "ap1", decision: "allow", callerRole: .admin)
    #expect(capturedPaths.contains("POST /v1/agents/a1/prompts/p1"))
    #expect(capturedPaths.contains("POST /v1/agents/a1/approvals/ap1"))

    // allow_mutations = false blocks mutations even for admin.
    let roCfg = ConnectorConfig(
      id: "openbot-ro",
      kind: "openbot",
      baseURL: "http://127.0.0.1:49999",
      automationDir: dir.path,
      allowMutations: false,
      allowedAgentIDs: ["a1"]
    )
    let roConnector = OpenBotConnector(config: roCfg, session: makeMockSession())
    await #expect(throws: Error.self) {
      _ = try await roConnector.answerPrompt(agentID: "a1", requestID: "p1", answers: ["q1": ["x"]], callerRole: .admin)
    }
  }

  @Test("Work Items filters, session exclusion, status inference, SQLite overrides, and export")
  func workItemsUpgrades() async throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("v056-wi-\(UUID().uuidString).sqlite3").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let overrides = try WorkItemOverrideStore(sqlitePath: tmp)
    let saved = try await overrides.setStatus("doing", for: "jira:OKDWH-101")
    #expect(saved.status == "doing")
    #expect(await overrides.status(for: "jira:OKDWH-101") == "doing")

    #expect(WorkItemStatusInferrer.infer(explicitStatus: nil, title: "Done migration [x]", content: "", hasContradiction: false, state: "active") == "done")
    #expect(WorkItemStatusInferrer.infer(explicitStatus: nil, title: "Deploy API", content: "blocked by firewall rule", hasContradiction: false, state: "active") == "blocked")
    #expect(WorkItemStatusInferrer.infer(explicitStatus: nil, title: "Work in progress", content: "", hasContradiction: false, state: "active") == "doing")
    #expect(WorkItemStatusInferrer.infer(explicitStatus: nil, title: "Clean up logs", content: "", hasContradiction: false, state: "active") == "todo")

    let sessionPoint = JSONValue.object([
      "id": .string("11111111-1111-1111-1111-111111111111"),
      "payload": .object([
        "entity_kind": .string("memory"),
        "namespace_path": .string("homelab/_sessions"),
        "task_id": .string("jira:OKDWH-999"),
        "title": .string("Raw session dump"),
        "content": .string("{\"events\":[]}"),
      ]),
    ])
    let realPoint = JSONValue.object([
      "id": .string("22222222-2222-2222-2222-222222222222"),
      "payload": .object([
        "entity_kind": .string("memory"),
        "namespace_path": .string("personal/principalwater/work/oktech"),
        "owner": .string("principalwater"),
        "task_id": .string("jira:OKDWH-101"),
        "title": .string("Fix DWH cycle ingestion"),
        "content": .string("Working on SQL fix in progress"),
        "state": .string("active"),
      ]),
    ])
    let recs = [sessionPoint, realPoint].compactMap { WorkItemRecordProjection.decode(from: $0, collection: "personal") }
    let filtered = WorkItemAggregator.buildList(
      records: recs,
      query: WorkItemQuery(namespace: "personal/principalwater", owner: "principalwater", state: "active", includeSessions: false),
      collections: ["personal"],
      nextCursor: nil,
      incomplete: false,
      urlPolicy: WorkItemURLValidator.Policy()
    )
    #expect(filtered.items.count == 1)
    #expect(filtered.items[0].key.canonicalTaskRef == "jira:OKDWH-101")
    #expect(filtered.items[0].status == "doing")
    #expect(filtered.items[0].namespace == "personal/principalwater/work/oktech")
    #expect(filtered.items[0].owner == "principalwater")
    #expect(filtered.items[0].memoryNodes.count == 1)

    let exported = WorkItemMarkdownExporter.export(items: filtered.items, title: "Test Board")
    #expect(exported.markdown.contains("## Doing"))
    #expect(exported.markdown.contains("jira:OKDWH-101"))
    #expect(exported.notion.objectValue?["count"]?.intValue == 1)
  }

  @Test("TenantCatalogResolver extracts missing table/catalog and formats ambiguity errors")
  func tenantCatalogResolution() {
    #expect(TenantCatalogResolver.extractMissingTableName(
      from: "Catalog Error: Table with name raw.clue__cycles does not exist!"
    ) == "raw.clue__cycles")
    #expect(TenantCatalogResolver.extractMissingTableName(
      from: "Catalog Error: Table with name \"raw\".\"clue__cycles\" does not exist!"
    ) == "raw.clue__cycles")
    #expect(TenantCatalogResolver.extractMissingCatalogName(
      from: "Catalog Error: Catalog with name lake_happyfox does not exist!"
    ) == "lake_happyfox")
    let msg = TenantCatalogResolver.ambiguousTableError(
      tableRef: "raw.clue__cycles",
      matchingCatalogs: ["lake_principalwater", "lake_happyfox"]
    )
    #expect(msg.contains("lake_happyfox.raw.clue__cycles"))
    #expect(msg.contains("lake_principalwater.raw.clue__cycles"))
  }

  @Test("CLI subcommands, PluginCommand, and MCP RBAC gate read vs write OpenBot tools")
  func cliAndMCPRBAC() throws {
    for sub in [
      "overview", "runs", "threads", "mcp", "usage", "pending", "catalog",
      "send", "answer-prompt", "answer-approval",
      "routine-create", "routine-update", "routine-delete",
      "agent-settings", "agent-profile", "agent-instructions",
      "mcp-acl-set", "mcp-test",
    ] {
      #expect(ConnectorsCommand.supportedSubcommands.contains(sub))
    }
    let answers = try ConnectorsCommand.parseAnswersMap(#"{"q1":["a","b"],"q2":"c"}"#)
    #expect(answers["q1"] == ["a", "b"])
    #expect(answers["q2"] == ["c"])

    let opsProfile = MCPAccessProfile(name: "ops", mode: .readonly, allowedTools: ["ops_readonly"])
    #expect(opsProfile.allowsTool("arisoo_plugins_list"))
    #expect(opsProfile.allowsTool("arisoo_openbot_overview"))
    #expect(opsProfile.allowsTool("arisoo_openbot_pending"))
    #expect(!opsProfile.allowsTool("arisoo_openbot_send_message"))
    #expect(!opsProfile.allowsTool("arisoo_plugin_pin"))

    let adminProfile = MCPAccessProfile(name: "admin", mode: .admin)
    #expect(adminProfile.allowsTool("arisoo_openbot_send_message"))
    #expect(adminProfile.allowsTool("arisoo_openbot_answer_prompt"))
    #expect(adminProfile.allowsTool("arisoo_openbot_answer_approval"))
    #expect(adminProfile.allowsTool("arisoo_openbot_routine_create"))
    #expect(adminProfile.allowsTool("arisoo_openbot_mcp_acl_set"))
    #expect(adminProfile.allowsTool("arisoo_plugin_pin"))
  }
}
