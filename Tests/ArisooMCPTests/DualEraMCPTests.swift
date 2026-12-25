import ArisooCore
import Darwin
import Dispatch
import Foundation
import Testing

@testable import ArisooMCP

@Suite
struct DualEraMCPTests {
  @Test
  func bareServerDiscoverReturnsMethodNotFoundForLegacyFallback() async throws {
    let server = ArisooMCPServer(backend: MinimalMCPBackend())
    let payload = Data(#"{"jsonrpc":"2.0","id":1,"method":"server/discover"}"#.utf8)
    let raw = try #require(await server.handle(payload))
    let json = try JSONValue.parse(data: raw).objectValue
    #expect(json?["error"]?.objectValue?["code"] == .integer(-32601))
  }

  @Test
  func modernServerDiscoverViaHeaderAndMeta() async throws {
    let server = ArisooMCPServer(backend: MinimalMCPBackend())
    let viaHeader = try #require(
      await server.handle(
        Data(#"{"jsonrpc":"2.0","id":2,"method":"server/discover"}"#.utf8),
        protocolVersionHeader: "2026-07-28"
      )
    )
    let headerResult = try JSONValue.parse(data: viaHeader).objectValue?["result"]?.objectValue
    #expect(headerResult?["protocolVersion"] == .string("2026-07-28"))
    #expect(headerResult?["supportedVersions"] == .array([.string("2026-07-28")]))
    #expect(headerResult?["capabilities"]?.objectValue?["skills"] != nil)
    #expect(headerResult?["capabilities"]?.objectValue?["tasks"] != nil)

    let metaPayload = Data(
      #"""
      {
        "jsonrpc": "2.0",
        "id": 3,
        "method": "server/discover",
        "params": {
          "_meta": {
            "io.modelcontextprotocol/protocolVersion": "2026-07-28",
            "io.modelcontextprotocol/clientCapabilities": {}
          }
        }
      }
      """#.utf8
    )
    let viaMeta = try #require(await server.handle(metaPayload))
    let metaResult = try JSONValue.parse(data: viaMeta).objectValue?["result"]?.objectValue
    #expect(metaResult?["protocolVersion"] == .string("2026-07-28"))
  }

  @Test
  func unknownProtocolVersionReturnsEraScopedMinus32022() async throws {
    let server = ArisooMCPServer(backend: MinimalMCPBackend())

    // Legacy era request with unknown header: supported MUST NOT include 2026-07-28.
    let legacyRaw = try #require(
      await server.handle(
        Data(#"{"jsonrpc":"2.0","id":10,"method":"ping"}"#.utf8),
        protocolVersionHeader: "2099-01-01"
      )
    )
    let legacyError = try JSONValue.parse(data: legacyRaw).objectValue?["error"]?.objectValue
    #expect(legacyError?["code"] == .integer(-32022))
    let legacySupported = legacyError?["data"]?.objectValue?["supported"]?.arrayValue?
      .compactMap(\.stringValue) ?? []
    #expect(legacySupported == ArisooMCPServer.legacyProtocolVersions)
    #expect(!legacySupported.contains("2026-07-28"))

    // Modern era claim with unknown _meta version: supported MUST be strictly ["2026-07-28"].
    let modernRaw = try #require(
      await server.handle(
        Data(
          #"""
          {
            "jsonrpc": "2.0",
            "id": 11,
            "method": "server/discover",
            "params": {
              "_meta": {
                "io.modelcontextprotocol/protocolVersion": "2026-99-99"
              }
            }
          }
          """#.utf8
        )
      )
    )
    let modernError = try JSONValue.parse(data: modernRaw).objectValue?["error"]?.objectValue
    #expect(modernError?["code"] == .integer(-32022))
    #expect(modernError?["data"]?.objectValue?["supported"] == .array([.string("2026-07-28")]))

    // Header vs _meta mismatch returns -32022 scoped to modern era.
    let mismatchRaw = try #require(
      await server.handle(
        Data(
          #"""
          {
            "jsonrpc": "2.0",
            "id": 12,
            "method": "server/discover",
            "params": {
              "_meta": {
                "io.modelcontextprotocol/protocolVersion": "2026-07-28"
              }
            }
          }
          """#.utf8
        ),
        protocolVersionHeader: "2025-11-25"
      )
    )
    let mismatchError = try JSONValue.parse(data: mismatchRaw).objectValue?["error"]?.objectValue
    #expect(mismatchError?["code"] == .integer(-32022))
    #expect(mismatchError?["data"]?.objectValue?["supported"] == .array([.string("2026-07-28")]))
  }

  @Test
  func skillsListGetAndResourceRead() async throws {
    let customSkill = MCPSkill(
      name: "demo-skill",
      description: "Demo skill summary.",
      content: "# Demo\nHello skill."
    )
    let server = ArisooMCPServer(backend: MinimalMCPBackend(), skills: [customSkill])

    let listRaw = try #require(
      await server.handle(
        Data(#"{"jsonrpc":"2.0","id":20,"method":"skills/list"}"#.utf8),
        protocolVersionHeader: "2026-07-28"
      )
    )
    let skills = try JSONValue.parse(data: listRaw)
      .objectValue?["result"]?.objectValue?["skills"]?.arrayValue
    #expect(skills?.count == 1)
    #expect(skills?[0].objectValue?["name"] == .string("demo-skill"))
    #expect(skills?[0].objectValue?["content"] == nil)

    let getRaw = try #require(
      await server.handle(
        Data(#"{"jsonrpc":"2.0","id":21,"method":"skills/get","params":{"name":"demo-skill"}}"#.utf8),
        protocolVersionHeader: "2026-07-28"
      )
    )
    let detail = try JSONValue.parse(data: getRaw).objectValue?["result"]?.objectValue
    #expect(detail?["content"] == .string("# Demo\nHello skill."))

    let readRaw = try #require(
      await server.handle(
        Data(
          #"""
          {"jsonrpc":"2.0","id":22,"method":"resources/read","params":{"uri":"skill://demo-skill/SKILL.md"}}
          """#.utf8
        ),
        protocolVersionHeader: "2026-07-28"
      )
    )
    let contents = try JSONValue.parse(data: readRaw)
      .objectValue?["result"]?.objectValue?["contents"]?.arrayValue
    #expect(contents?[0].objectValue?["text"] == .string("# Demo\nHello skill."))
  }

  @Test
  func tasksGetUpdateCancelLifecycle() async throws {
    let store = MCPTaskStore()
    await store.create(id: "t-1", method: "sync.notes", status: .pending, summary: "queued")
    let server = ArisooMCPServer(backend: MinimalMCPBackend(), taskStore: store)

    let getRaw = try #require(
      await server.handle(
        Data(#"{"jsonrpc":"2.0","id":30,"method":"tasks/get","params":{"id":"t-1"}}"#.utf8),
        protocolVersionHeader: "2026-07-28"
      )
    )
    #expect(
      try JSONValue.parse(data: getRaw).objectValue?["result"]?.objectValue?["status"]
        == .string("pending")
    )

    let updateRaw = try #require(
      await server.handle(
        Data(
          #"""
          {"jsonrpc":"2.0","id":31,"method":"tasks/update","params":{"id":"t-1","status":"running","summary":"decoding"}}
          """#.utf8
        ),
        protocolVersionHeader: "2026-07-28"
      )
    )
    let updated = try JSONValue.parse(data: updateRaw).objectValue?["result"]?.objectValue
    #expect(updated?["status"] == .string("running"))
    #expect(updated?["summary"] == .string("decoding"))

    let cancelRaw = try #require(
      await server.handle(
        Data(#"{"jsonrpc":"2.0","id":32,"method":"tasks/cancel","params":{"id":"t-1"}}"#.utf8),
        protocolVersionHeader: "2026-07-28"
      )
    )
    #expect(
      try JSONValue.parse(data: cancelRaw).objectValue?["result"]?.objectValue?["status"]
        == .string("cancelled")
    )

    let mutateTerminalRaw = try #require(
      await server.handle(
        Data(#"{"jsonrpc":"2.0","id":33,"method":"tasks/update","params":{"id":"t-1","status":"running"}}"#.utf8),
        protocolVersionHeader: "2026-07-28"
      )
    )
    #expect(
      try JSONValue.parse(data: mutateTerminalRaw).objectValue?["error"]?.objectValue?["code"]
        == .integer(-32602)
    )
  }

  @Test(arguments: ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"])
  func preservesLegacyInitializeNegotiation(_ version: String) async throws {
    let server = ArisooMCPServer(backend: MinimalMCPBackend())
    let payload = Data(
      #"{"jsonrpc":"2.0","id":40,"method":"initialize","params":{"protocolVersion":"\#(version)"}}"#
        .utf8
    )
    let raw = try #require(await server.handle(payload))
    let result = try JSONValue.parse(data: raw).objectValue?["result"]?.objectValue
    #expect(result?["protocolVersion"] == .string(version))
  }

  @Test
  func httpTransportPassesModernProtocolVersionHeader() async throws {
    var descriptors = [Int32](repeating: -1, count: 2)
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0)
    let remote = descriptors[0]
    let local = descriptors[1]
    let server = ArisooMCPServer(backend: MinimalMCPBackend())

    async let served: Void = {
      defer { close(local) }
      try? await server.serveHTTP(local, authorization: nil, requireAuth: false)
    }()

    let body = #"{"jsonrpc":"2.0","id":50,"method":"server/discover"}"#
    let httpRequest = [
      "POST /mcp HTTP/1.1",
      "Host: 127.0.0.1:8781",
      "Content-Type: application/json",
      "MCP-Protocol-Version: 2026-07-28",
      "Content-Length: \(body.utf8.count)",
      "",
      body,
    ].joined(separator: "\r\n")

    let response = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, any Error>) in
      DispatchQueue.global(qos: .utility).async {
        do {
          let handle = FileHandle(fileDescriptor: remote, closeOnDealloc: true)
          defer { try? handle.close() }
          try handle.write(contentsOf: Data(httpRequest.utf8))
          _ = shutdown(remote, SHUT_WR)
          let data = try handle.readToEnd() ?? Data()
          cont.resume(returning: String(decoding: data, as: UTF8.self))
        } catch {
          cont.resume(throwing: error)
        }
      }
    }
    _ = await served
    #expect(response.hasPrefix("HTTP/1.1 200 OK"))
    let responseBody = try #require(response.components(separatedBy: "\r\n\r\n").last)
    let result = try JSONValue.parse(data: Data(responseBody.utf8))
      .objectValue?["result"]?.objectValue
    #expect(result?["protocolVersion"] == .string("2026-07-28"))
  }
}

private struct MinimalExecutor: QueryExecutor {
  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }

  func execute(_ sql: String, timeoutSeconds: Double) async throws {}
}

private struct MinimalMCPBackend: ArisooMCPBackend {
  let tenant: TenantScope = .shared
  var executor: any QueryExecutor { MinimalExecutor() }

  func catalog(
    schema: String?, search: String?, includeColumns: Bool, includeFreshness: Bool
  ) async throws -> String { "" }

  func freshness(onlyStale: Bool, domain: String?) async throws -> [FreshnessStatus] { [] }

  func lineage(model: String, direction: String) async throws -> JSONValue { .object([:]) }

  func runs(job: String?, status: String?, limit: Int) async throws -> [JobRunRecord] { [] }

  func sources() async throws -> [FederationSource] { [] }

  func proposeModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue {
    .object([:])
  }

  func applyModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue {
    .object([:])
  }

  func triggerJob(jobID: String) async throws -> JobRunRecord {
    JobRunRecord(runID: "r", jobID: jobID, pool: .fast, trigger: "test", status: .succeeded, startedAt: .now)
  }
}
