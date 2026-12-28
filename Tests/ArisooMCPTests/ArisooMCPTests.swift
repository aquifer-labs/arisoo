import ArisooCore
import Darwin
import Dispatch
import Foundation
import Testing

@testable import ArisooMCP

@Suite
struct ArisooMCPTests {
  @Test(arguments: [
    "SELECT 1",
    "WiTh data AS (SELECT 1) SELECT * FROM data;",
    "SHOW TABLES",
    "DESCRIBE sample",
    "DESC sample",
    "SUMMARIZE sample",
    "EXPLAIN ANALYZE SELECT 1",
    "VALUES (1)",
    "FROM sample",
    "PIVOT sample ON label USING sum(amount)",
    "UNPIVOT sample ON price INTO NAME label VALUE amount",
    "-- DROP\nSELECT 'INSERT; it''s safe', \"UPDATE\", \"quoted\"\"name\"; -- ATTACH",
    "/* COPY /* DETACH */ IMPORT */ SELECT $$DROP; PRAGMA$$, $tag_1$LOAD; INSTALL$tag_1$",
    #"SELECT E'escaped \'semicolon; DROP', e'escaped \'quote'"#,
    "SELECT 'read_parquet', 'lake_other.secret', 'CREATE' AS \"quoted;name\"",
  ])
  func allowsReadOnlySQL(_ sql: String) throws {
    try SQLReadOnlyGuard.validate(sql)
  }

  @Test func enforcesSharedAllowedSchemasForTenant() throws {
    let allowed = ["fin", "ref", "dim"]
    try SQLReadOnlyGuard.validate(
      "SELECT * FROM lake.fin.cashflow_monthly",
      tenant: .tenant("partner"),
      sharedCatalogAlias: "lake",
      sharedAllowedSchemas: allowed
    )
    try SQLReadOnlyGuard.validate(
      "SELECT * FROM lake_partner.marts.health_daily",
      tenant: .tenant("partner"),
      sharedCatalogAlias: "lake",
      sharedAllowedSchemas: allowed
    )
    #expect(throws: ArisooError.self) {
      try SQLReadOnlyGuard.validate(
        "SELECT * FROM lake.mart.health_nights",
        tenant: .tenant("partner"),
        sharedCatalogAlias: "lake",
        sharedAllowedSchemas: allowed
      )
    }
    #expect(throws: ArisooError.self) {
      try SQLReadOnlyGuard.validate(
        "SELECT * FROM lake.\"raw\".events",
        tenant: .tenant("partner"),
        sharedCatalogAlias: "lake",
        sharedAllowedSchemas: allowed
      )
    }
    #expect(throws: ArisooError.self) {
      try SQLReadOnlyGuard.validate(
        "SELECT * FROM lake_owner.marts.private_table",
        tenant: .tenant("partner"),
        sharedCatalogAlias: "lake",
        sharedAllowedSchemas: allowed
      )
    }
  }

  @Test(arguments: [
    "ATTACH", "DETACH", "COPY", "EXPORT", "IMPORT", "INSTALL", "LOAD", "PRAGMA", "SET", "RESET",
    "CREATE", "DROP", "ALTER", "INSERT", "UPDATE", "DELETE", "MERGE", "TRUNCATE", "CALL", "VACUUM",
    "CHECKPOINT", "USE",
  ])
  func rejectsKeywordsAnywhere(_ keyword: String) {
    #expect(throws: ArisooError.self) { try SQLReadOnlyGuard.validate("\(keyword) thing") }
    #expect(throws: ArisooError.self) {
      try SQLReadOnlyGuard.validate("EXPLAIN \(keyword.lowercased()) thing")
    }
  }

  @Test(arguments: [
    "read_csv", "read_csv_auto", "read_parquet", "read_json", "read_json_auto", "read_ndjson",
    "read_text", "read_blob", "glob", "sniff_csv", "parquet_scan", "query_table", "iceberg_scan",
    "delta_scan", "sqlite_scan", "postgres_scan", "mysql_scan", "http_get", "query",
    "read_json_objects", "read_ndjson_auto", "read_ndjson_objects",
  ])
  func rejectsUnsafeFunctionCalls(_ function: String) {
    #expect(throws: ArisooError.self) {
      try SQLReadOnlyGuard.validate("SELECT * FROM \(function.uppercased()) /* comment */ ('x')")
    }
    #expect(throws: ArisooError.self) {
      try SQLReadOnlyGuard.validate("SELECT * FROM main.\"\(function)\"('x')")
    }
  }

  @Test(arguments: [
    "SELECT 1; DROP TABLE x", "SELECT 1; SELECT 2", "SELECT 1;;", "SELECT 1; 'x'",
    "SELECT 1; /* comment */ 2", "-- comment only", " \n", "'SELECT' 1", "TABLE sample",
    "SELECT /* unfinished", "SELECT 'unfinished", "SELECT \"unfinished", "SELECT $test$unfinished",
    "SELECT 1\0; SELECT 2", "SELECT '\0'", "SELECT 1; -- \0",
  ])
  func rejectsInvalidStatementFrames(_ sql: String) {
    #expect(throws: ArisooError.self) { try SQLReadOnlyGuard.validate(sql) }
  }

  @Test
  func tenantIdentifiersAndCatalogs() throws {
    try SQLReadOnlyGuard.validateTenantIdentifier("alice_1")
    let invalid = ["", " alice", "Alice", "22alice", "a-l", "a.b", "ál"]
      + [String(repeating: "a", count: 49)]
    for identifier in invalid {
      #expect(throws: ArisooError.self) {
        try SQLReadOnlyGuard.validateTenantIdentifier(identifier)
      }
    }
    for catalog in ["lake_other.secret", "\"LaKe_Other\" /* catalog */ .\"secret\""] {
      #expect(throws: ArisooError.self) {
        try SQLReadOnlyGuard.validate(
          "SELECT * FROM \(catalog)", deniedCatalogPrefixes: ["LAKE_OTHER"]
        )
      }
      #expect(throws: ArisooError.self) {
        try SQLReadOnlyGuard.validate("SELECT * FROM \(catalog)", tenant: .tenant("alice"))
      }
    }
    #expect(throws: ArisooError.self) {
      try SQLReadOnlyGuard.validate("SELECT * FROM lake_alice2.secret", tenant: .tenant("alice"))
    }
    #expect(throws: ArisooError.self) {
      try SQLReadOnlyGuard.validate("SELECT * FROM lake_alice.secret", tenant: .shared)
    }
    try SQLReadOnlyGuard.validate(
      "SELECT 'lake_other.secret' FROM lake_alice.public JOIN lake_shared.ref USING (id)",
      tenant: .tenant("alice")
    )
  }

  @Test
  func formatsAndEscapesCells() throws {
    let table = QueryTable(
      columns: [
        .init(name: "label|detail", type: "VARCHAR"), .init(name: "amount", type: "BIGINT"),
      ],
      rows: [[.string("x\tleft\r\nright|\\path"), .int64(42)], [.null, .int64(43)]],
      truncated: false, elapsedMs: 1.25
    )
    let tsv = try CompactFormatter.format(table)
    #expect(tsv == "label|detail\tamount\nx\\tleft\\r\\nright|\\\\path\t42\n\t43")

    let json = try parse(CompactFormatter.format(table, as: .compactJSON))
    #expect(json.objectValue?["cols"] == .array([.string("label|detail"), .string("amount")]))
    #expect(json.objectValue?["rows"] == .array([
      .array([.string("x\tleft\r\nright|\\path"), .integer(42)]),
      .array([.null, .integer(43)]),
    ]))
    #expect(json.objectValue?["truncated"] == .bool(false))

    let markdown = try CompactFormatter.format(table, as: .markdown)
    #expect(markdown == """
      | label\\|detail | amount |
      | --- | --- |
      | x\tleft<br>right\\|\\\\path | 42 |
      |  | 43 |
      """)
  }

  @Test(arguments: OutputFormat.allCases)
  func formattingBudgetUsesUTF8AndIncludesMetadata(_ format: OutputFormat) throws {
    let sized = String(repeating: "é", count: 50)
    let table = makeTable(rows: [[.string("first")], [.string(sized)], [.string(sized)]])
    let output = try CompactFormatter.format(table, as: format, maxBytes: 190)
    #expect(output.utf8.count <= 190)
    #expect(output.contains("first"))
    #expect(!output.contains(sized))
    #expect(output.contains("Narrow with WHERE/GROUP BY/LIMIT or raise max_rows (cap 500)."))

    if format == .compactJSON {
      let result = try parse(output)
      #expect(result.objectValue?["rows"] == .array([.array([.string("first")])]))
      #expect(result.objectValue?["returned"] == .integer(1))
      #expect(result.objectValue?["truncated"] == .bool(true))
    } else {
      #expect(output.split(separator: "\n").last?.hasPrefix("truncated=true returned=1 ") == true)
    }
  }

  @Test
  func executorTruncationAndWideHeaders() throws {
    let output = try CompactFormatter.format(makeTable(rows: [[.int64(1)]], truncated: true))
    #expect(output.contains("truncated=true returned=1 elapsed_ms=2.0"))
    let wide = QueryTable(
      columns: [.init(name: String(repeating: "é", count: 1_000), type: "VARCHAR")],
      rows: [[.string("value")]], truncated: false, elapsedMs: 2
    )
    for format in OutputFormat.allCases {
      let output = try CompactFormatter.format(wide, as: format, maxBytes: 200)
      #expect(output.utf8.count <= 200)
      #expect(output.contains("Narrow with"))
      #expect(!output.contains("value"))
      #expect(throws: ArisooError.self) {
        try CompactFormatter.format(wide, as: format, maxBytes: 8)
      }
    }
  }

  @Test
  func compactFormatsHaveSmallerFootprint() throws {
    let columns = ["customer_id", "order_count", "recent_returns", "total_value", "region_number"]
    let rows = (1...50).map { number in columns.map { _ in CellValue.int64(Int64(number)) } }
    let table = QueryTable(
      columns: columns.map { .init(name: $0, type: "BIGINT") },
      rows: rows, truncated: false, elapsedMs: 2
    )
    let naive = try JSONValue.array(rows.map { row in
      .object(Dictionary(uniqueKeysWithValues: zip(columns, row.map(\.jsonValue))))
    }).jsonString()
    let tsv = try CompactFormatter.format(table)
    let compact = try CompactFormatter.format(table, as: .compactJSON)
    // Count lexical units as a stable, model-independent proxy for tokenizer work.
    let tokens = /[A-Za-z_]+|[0-9]+|[^\s]/
    #expect(tsv.matches(of: tokens).count * 3 < naive.matches(of: tokens).count)
    #expect(compact.matches(of: tokens).count * 2 < naive.matches(of: tokens).count)
    #expect(tsv.utf8.count * 3 < naive.utf8.count)
  }

  @Test(arguments: ["2025-03-26", "2024-11-05", "9999-12-31"])
  func negotiatesInitialize(_ requested: String) async throws {
    let result = try await request(
      "initialize", params: ["protocolVersion": .string(requested)]
    )
    let expected = requested == "9999-12-31" ? "2025-03-26" : requested
    #expect(result.objectValue?["protocolVersion"] == .string(expected))
    #expect(result.objectValue?["serverInfo"]?.objectValue?["name"] == .string("arisoo"))
    #expect(result.objectValue?["capabilities"]?.objectValue?["tools"] != nil)
  }

  @Test
  func pingAndJSONRPCErrors() async throws {
    let server = ArisooMCPServer(backend: TestBackend())
    #expect(try await request("ping", server: server) == .object([:]))
    let malformed = try #require(await server.handle(Data("{".utf8)))
    let parseError = try JSONValue.parse(data: malformed).objectValue?["error"]?.objectValue
    #expect(parseError?["code"] == .integer(-32700))
    let badMethod = Data(#"{"jsonrpc":"2.0","id":"unknown","method":"nope"}"#.utf8)
    let response = try JSONValue.parse(data: #require(await server.handle(badMethod)))
    #expect(response.objectValue?["id"] == .string("unknown"))
    #expect(response.objectValue?["error"]?.objectValue?["code"] == .integer(-32601))
  }

  @Test
  func notificationsHaveNoResponseOrSideEffects() async throws {
    let backend = TestBackend()
    let server = ArisooMCPServer(backend: backend, mode: .author)
    for notification in [
      #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#,
      #"{"jsonrpc":"2.0","method":"ping"}"#,
      #"""
        {"jsonrpc":"2.0","method":"tools/call",
        "params":{"name":"arisoo_query","arguments":{"sql":"SELECT 1"}}}
        """#,
      #"""
        [{"jsonrpc":"2.0","method":"ping"},{"jsonrpc":"2.0","method":"notifications/initialized"}]
        """#,
    ] {
      #expect(await server.handle(Data(notification.utf8)) == nil)
    }
    #expect(await backend.recorder.calls.isEmpty)
    let batch = #"[{"jsonrpc":"2.0","method":"ping"},{"jsonrpc":"2.0","id":9,"method":"ping"}]"#
    let response = try #require(await server.handle(Data(batch.utf8)))
    #expect(try JSONValue.parse(data: response).arrayValue == [
      .object(["jsonrpc": .string("2.0"), "id": .integer(9), "result": .object([:])]),
    ])
  }

  @Test(arguments: [MCPMode.readOnly, .author])
  func listsToolsForMode(_ mode: MCPMode) async throws {
    let server = ArisooMCPServer(backend: TestBackend(), mode: mode)
    let result = try await request("tools/list", server: server)
    let tools = try #require(result.objectValue?["tools"]?.arrayValue)
    let names = tools.compactMap { $0.objectValue?["name"]?.stringValue }
    let discovery = [
      "arisoo_catalog", "arisoo_query", "arisoo_freshness", "arisoo_lineage", "arisoo_runs",
      "arisoo_sources",
    ]
    let author = ["arisoo_propose_model", "arisoo_apply_model", "arisoo_execute_write", "arisoo_trigger"]
    let semantic = ["arisoo_semantic_search", "arisoo_semantic_get", "arisoo_metric_query",
      "arisoo_rag_search"]
    let wikiRead = [
      "arisoo_wiki_search", "arisoo_wiki_read", "arisoo_wiki_lint", "arisoo_graphify_context",
    ]
    let openbotRead = [
      "arisoo_plugins_list", "arisoo_openbot_overview", "arisoo_openbot_agents",
      "arisoo_openbot_routines", "arisoo_openbot_runs", "arisoo_openbot_threads",
      "arisoo_openbot_pending", "arisoo_openbot_mcp_list", "arisoo_openbot_catalog",
    ]
    let hostRead = [
      "arisoo_host_services", "arisoo_host_service_inspect",
      "arisoo_host_service_logs", "arisoo_host_ports",
    ]
    let ingestAuthor = ["arisoo_ingest_document", "arisoo_ingest_media", "arisoo_ingest_event"]
    #expect(names == (mode == .readOnly
      ? discovery + semantic + wikiRead + openbotRead + hostRead
      : discovery + semantic + author + ["arisoo_ingest_upsert"] + ingestAuthor + wikiRead + openbotRead + hostRead))
    #expect(!names.contains("arisoo_host_service_control"))
    #expect(!names.contains("arisoo_host_service_upsert"))
    #expect(!names.contains("arisoo_connector_list"))
    #expect(!names.contains("arisoo_connector_inspect"))
    #expect(!names.contains("arisoo_connector_routine_update"))
    #expect(!names.contains("arisoo_ingest_approve"))
    #expect(!names.contains("arisoo_openbot_send_message"))
    #expect(!names.contains("arisoo_plugin_pin"))
    let query = try #require(tools.first { $0.objectValue?["name"] == .string("arisoo_query") })
    let properties = query.objectValue?["inputSchema"]?.objectValue?["properties"]?.objectValue
    #expect(properties?["max_rows"]?.objectValue?["default"] == .integer(50))
    #expect(properties?["timeout_sec"]?.objectValue?["maximum"] == .integer(60))
  }

  @Test
  func queryGuardAndBudget() async throws {
    let backend = TestBackend()
    let server = ArisooMCPServer(backend: backend, deniedCatalogPrefixes: ["blocked"])
    for sql in [
      "SELECT 1; DROP TABLE sample", "SELECT * FROM lake_bob.secret",
      "SELECT * FROM blocked.t", "SELECT * FROM read_parquet('x')",
    ] {
      let result = try await call("arisoo_query", ["sql": .string(sql)], server: server)
      #expect(result.objectValue?["isError"] == .bool(true))
    }
    #expect(await backend.recorder.calls.isEmpty)
    let sql = "SELECT 1 FROM lake_alice.sample"
    let basic = try await call("arisoo_query", ["sql": .string(sql)], server: server)
    #expect(toolText(basic) == "value\n1")
    let capped = try await call(
      "arisoo_query",
      ["sql": .string(sql), "max_rows": .integer(3_000), "timeout_sec": .number(100.5),
       "format": .string("compact_json")],
      server: server
    )
    #expect(try parse(#require(toolText(capped))).objectValue?["returned"] == .integer(1))
    let calls = await backend.recorder.calls
    #expect(calls == [
      .init(sql: sql, budget: .mcpDefault),
      .init(sql: sql, budget: .clampedMCP(maxRows: 500, timeoutSeconds: 60)),
    ])
  }

  @Test(arguments: ["arisoo_propose_model", "arisoo_apply_model", "arisoo_trigger"])
  func authorToolsAreRejectedBeforeArgumentsAreRead(_ name: String) async throws {
    let reply = try await request(
      "tools/call", params: ["name": .string(name), "arguments": .string("invalid")]
    )
    #expect(reply.objectValue?["isError"] == .bool(true))
    #expect(toolText(reply) == "Tool requires author mode.")
  }

  @Test
  func compactCatalogResponseAndFilters() async throws {
    let reply = try await call("arisoo_catalog", [
      "schema": .string("ops"), "search": .string("daily"),
      "include_columns": .bool(true), "include_freshness": .bool(false),
    ])
    #expect(toolText(reply) == "ops.daily\tday DATE\tDaily job totals")
  }

  @Test
  func remainingToolsDispatchToBackend() async throws {
    let server = ArisooMCPServer(backend: TestBackend(), mode: .author)
    let lineage = try await call(
      "arisoo_lineage", ["model": .string("ops.daily"), "direction": .string("upstream")],
      server: server
    )
    #expect(toolText(lineage) == #"{"direction":"upstream","model":"ops.daily"}"#)
    let freshness = try await call(
      "arisoo_freshness", ["only_stale": .bool(true), "domain": .string("ops")], server: server
    )
    let entries = try parse(#require(toolText(freshness))).arrayValue
    #expect(entries?.first?.objectValue?["isStale"] == .bool(true))
    let runs = try await call(
      "arisoo_runs", ["job": .string("daily"), "status": .string("success"), "limit": .integer(4)],
      server: server
    )
    let firstRun = try parse(#require(toolText(runs))).arrayValue?.first?.objectValue
    #expect(firstRun?["jobID"] == .string("daily"))
    let sources = try await call("arisoo_sources", [:], server: server)
    #expect(toolText(sources) == #"[{"kind":"postgres","name":"orders","readonly":true}]"#)
    let modelArgs: [String: JSONValue] = [
      "name": .string("ops.daily"), "sql": .string("SELECT 1"),
      "kind": .string("table"), "doc": .string("summary"),
    ]
    let proposal = try await call("arisoo_propose_model", modelArgs, server: server)
    #expect(toolText(proposal) == #"{"proposed":"ops.daily:SELECT 1:table:summary"}"#)
    let applied = try await call("arisoo_apply_model", modelArgs, server: server)
    #expect(toolText(applied) == #"{"applied":"ops.daily:SELECT 1:table:summary"}"#)
    let triggered = try await call("arisoo_trigger", ["job_id": .string("daily")], server: server)
    #expect(try parse(#require(toolText(triggered))).objectValue?["jobID"] == .string("daily"))
  }

  @Test
  func stdioBuffersFramesAndSilencesNotifications() async throws {
    let input = Pipe()
    let output = Pipe()
    let server = ArisooMCPServer(backend: TestBackend())
    async let serve: Void = serveStdio(server, input: input, output: output)
    let data = try await testIO {
      let writer = input.fileHandleForWriting
      try writer.write(contentsOf: Data((String(repeating: " ", count: 24_000) + ping).utf8))
      try writer.write(contentsOf: Data(("\n" + notification + "\n" + ping + "\n").utf8))
      try writer.close()
      return try output.fileHandleForReading.readToEnd() ?? Data()
    }
    try await serve
    let lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
    #expect(lines.count == 2)
    for line in lines {
      #expect(try parse(String(line)).objectValue?["id"] == .integer(7))
    }
  }

  @Test
  func stdioRejectsOversizedFrame() async throws {
    let input = Pipe()
    let output = Pipe()
    let server = ArisooMCPServer(backend: TestBackend())
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask {
        await #expect(throws: ArisooError.self) {
          try await serveStdio(server, input: input, output: output)
        }
      }
      try await testIO {
        let handle = input.fileHandleForWriting
        defer { try? handle.close() }
        _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
        let data = Data(repeating: 32, count: ArisooMCPServer.maximumMessageBytes + 1)
        try handle.write(contentsOf: data)
      }
      try await group.waitForAll()
    }
  }

  @Test
  func httpFailsClosedWithoutBearerTokenByDefault() async throws {
    var descriptors = [Int32](repeating: -1, count: 2)
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0)
    let remote = descriptors[0]
    let local = descriptors[1]
    let server = ArisooMCPServer(backend: TestBackend())
    async let served: Void = {
      defer { close(local) }
      try await server.serveHTTP(local, authorization: nil) // default requireAuth: true
    }()
    let fixture = HTTPFixture(401, bearer: nil)
    let response = try await testIO { try exchange(fixture.request, on: remote) }
    try await served
    try verifyHTTP(response, fixture)
  }

  @Test
  func httpRefusesNonLoopbackBind() async {
    let server = ArisooMCPServer(backend: TestBackend())
    await #expect(throws: ArisooError.self) {
      try await server.runHTTP(host: "0.0.0.0", port: 0)
    }
  }

  @Test(arguments: httpCases)
  private func httpFramingAndSecurityOverSocketPair(_ fixture: HTTPFixture) async throws {
    var descriptors = [Int32](repeating: -1, count: 2)
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0)
    let remote = descriptors[0]
    let local = descriptors[1]
    let server = ArisooMCPServer(backend: TestBackend())
    async let served: Void = serveDescriptor(server, fd: local)
    let response = try await testIO { try exchange(fixture.request, on: remote) }
    try await served
    try verifyHTTP(response, fixture)
  }

  @Test(.enabled(if: loopbackPermitted(), "The test sandbox denies loopback TCP bind."))
  func loopbackHTTPTransport() async throws {
    let server = ArisooMCPServer(backend: TestBackend())
    let (ports, ready) = AsyncStream<Int>.makeStream()
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask {
        defer { ready.finish() }
        try await server.runHTTP(host: "127.0.0.1", port: 0, bearerToken: token) { port in
          ready.yield(port)
        }
      }
      defer { group.cancelAll() }
      var iterator = ports.makeAsyncIterator()
      guard let port = await iterator.next() else {
        try await group.waitForAll()
        Issue.record("Server exited before binding a port.")
        return
      }
      for fixture in httpCases {
        let response = try await testIO { try loopbackRequest(fixture.request, port: port) }
        try verifyHTTP(response, fixture)
      }
    }
  }
}

private func makeTable(rows: [[CellValue]], truncated: Bool = false) -> QueryTable {
  QueryTable(
    columns: [.init(name: "value", type: "BIGINT")], rows: rows, truncated: truncated, elapsedMs: 2
  )
}

private func parse(_ json: String) throws -> JSONValue {
  try JSONValue.parse(data: Data(json.utf8))
}

private func request(
  _ method: String,
  params: [String: JSONValue] = [:],
  server: ArisooMCPServer = .init(backend: TestBackend())
) async throws -> JSONValue {
  let payload: JSONValue = .object([
    "jsonrpc": .string("2.0"), "id": .integer(7), "method": .string(method),
    "params": .object(params),
  ])
  let response = try #require(await server.handle(try payload.encoded()))
  let envelope = try JSONValue.parse(data: response)
  #expect(envelope.objectValue?["id"] == .integer(7))
  return try #require(envelope.objectValue?["result"])
}

private func call(
  _ name: String,
  _ arguments: [String: JSONValue],
  server: ArisooMCPServer = .init(backend: TestBackend())
) async throws -> JSONValue {
  try await request(
    "tools/call", params: ["name": .string(name), "arguments": .object(arguments)], server: server
  )
}

private func toolText(_ result: JSONValue) -> String? {
  result.objectValue?["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue
}

private actor RecordingExecutor: QueryExecutor {
  struct Call: Equatable {
    let sql: String
    let budget: QueryBudget
  }

  private(set) var calls: [Call] = []

  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    calls.append(.init(sql: sql, budget: budget))
    return makeTable(rows: [[.int64(1)]])
  }

  func execute(_ sql: String, timeoutSeconds: Double) async throws {
    throw ArisooError.executionFailed("Unexpected mutation through QueryExecutor")
  }
}

private struct TestBackend: ArisooMCPBackend {
  let tenant: TenantScope = .tenant("alice")
  let recorder = RecordingExecutor()
  var executor: any QueryExecutor { recorder }

  func catalog(
    schema: String?, search: String?, includeColumns: Bool, includeFreshness: Bool
  ) async throws -> String {
    #expect(schema == "ops")
    #expect(search == "daily")
    #expect(includeColumns)
    #expect(!includeFreshness)
    return "ops.daily\tday DATE\tDaily job totals"
  }

  func freshness(onlyStale: Bool, domain: String?) async throws -> [FreshnessStatus] {
    #expect(domain == "ops")
    return [.init(
      model: "ops.daily", latestTimestamp: nil, ageMinutes: nil, maxAgeMinutes: 60,
      isStale: onlyStale
    )]
  }

  func lineage(model: String, direction: String) async throws -> JSONValue {
    .object(["model": .string(model), "direction": .string(direction)])
  }

  func runs(job: String?, status: String?, limit: Int) async throws -> [JobRunRecord] {
    #expect(status == "success")
    #expect(limit == 4)
    return [try await triggerJob(jobID: #require(job))]
  }

  func sources() async throws -> [FederationSource] {
    [.init(name: "orders", kind: .postgres, uri: "postgres://private", passwordSecret: "private")]
  }

  func proposeModel(
    name: String, sql: String, kind: String, doc: String?
  ) async throws -> JSONValue {
    .object(["proposed": .string("\(name):\(sql):\(kind):\(doc ?? "")")])
  }

  func applyModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue {
    .object(["applied": .string("\(name):\(sql):\(kind):\(doc ?? "")")])
  }

  func triggerJob(jobID: String) async throws -> JobRunRecord {
    .init(
      runID: "test-run", jobID: jobID, pool: .fast, trigger: "test",
      status: .succeeded, startedAt: .now
    )
  }
}

private let token = "local-test"
private let ping = #"{"jsonrpc":"2.0","id":7,"method":"ping"}"#
private let notification = #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#

private struct HTTPFixture: Sendable, CustomStringConvertible {
  let status: Int
  let request: String

  var description: String { "HTTP \(status) for \(request.utf8.count)-byte request" }

  init(
    _ status: Int, method: String = "POST", path: String = "/mcp",
    host: String = "127.0.0.1:8781", bearer: String? = token,
    type: String = "application/json", headers: [String] = [],
    contentLength: String? = nil, body: String = ping
  ) {
    self.status = status
    var fields = [
      "\(method) \(path) HTTP/1.1", "Host: \(host)", "Content-Type: \(type)",
      "Content-Length: \(contentLength ?? String(body.utf8.count))",
    ]
    if let bearer { fields.append("Authorization: Bearer \(bearer)") }
    fields.append(contentsOf: headers)
    request = fields.joined(separator: "\r\n") + "\r\n\r\n" + body
  }
}

private let httpCases: [HTTPFixture] = [
  .init(200, type: "application/json; charset=utf-8", headers: ["Origin: http://127.0.0.1:8781"]),
  .init(200, host: "[::1]:8781", headers: ["Origin: http://[::1]:8781"]),
  .init(200, body: String(repeating: " ", count: 24_000) + ping),
  .init(202, body: notification),
  .init(403, host: "external.example"),
  .init(403, headers: ["Origin: http://external.example:8781"]),
  .init(403, headers: ["Origin: http://127.0.0.1:8782"]),
  .init(403, headers: ["Host: 127.0.0.1:8781"]),
  .init(401, bearer: "bad-token!"),
  .init(401, bearer: nil),
  .init(405, method: "GET"),
  .init(404, path: "/"),
  .init(415, type: "text/plain"),
  .init(400, headers: ["Content-Length: \(ping.utf8.count)"]),
  .init(400, headers: ["Transfer-Encoding: chunked"]),
  .init(400, headers: ["MCP-Protocol-Version: 9999-12-31"]),
  .init(400, contentLength: String(ping.utf8.count + 1)),
  .init(413, contentLength: String(ArisooMCPServer.maximumMessageBytes + 1)),
]

private func verifyHTTP(_ response: String, _ fixture: HTTPFixture) throws {
  #expect(response.hasPrefix("HTTP/1.1 \(fixture.status) "))
  if fixture.status == 200 {
    let body = try #require(response.components(separatedBy: "\r\n\r\n").last)
    #expect(try parse(body).objectValue?["id"] == .integer(7))
  } else if fixture.status == 202 {
    #expect(response.hasSuffix("Content-Length: 0\r\n\r\n"))
  }
}

private func testIO<T: Sendable>(_ operation: @escaping @Sendable () throws -> T)
  async throws -> T
{
  try await withCheckedThrowingContinuation { continuation in
    DispatchQueue.global(qos: .utility).async {
      continuation.resume(with: Result(catching: operation))
    }
  }
}

private func serveStdio(_ server: ArisooMCPServer, input: Pipe, output: Pipe) async throws {
  defer {
    try? input.fileHandleForReading.close()
    try? output.fileHandleForWriting.close()
  }
  try await server.runStdio(
    input: input.fileHandleForReading.fileDescriptor,
    output: output.fileHandleForWriting.fileDescriptor
  )
}

private func serveDescriptor(_ server: ArisooMCPServer, fd: Int32) async throws {
  defer { close(fd) }
  try await server.serveHTTP(fd, authorization: token)
}

private func exchange(_ request: String, on fd: Int32) throws -> String {
  let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
  defer { try? handle.close() }
  _ = fcntl(fd, F_SETNOSIGPIPE, 1)
  try handle.write(contentsOf: Data(request.utf8))
  guard shutdown(fd, SHUT_WR) == 0 else { throw socketError() }
  let response = try handle.readToEnd() ?? Data()
  return String(decoding: response, as: UTF8.self)
}

private func loopbackRequest(_ request: String, port: Int) throws -> String {
  let fd = socket(AF_INET, SOCK_STREAM, 0)
  guard fd >= 0 else { throw socketError() }
  var address = ipv4Address(port: port)
  let result = withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
    }
  }
  guard result == 0 else {
    let error = socketError()
    close(fd)
    throw error
  }
  return try exchange(request, on: fd)
}

private func loopbackPermitted() -> Bool {
  let fd = socket(AF_INET, SOCK_STREAM, 0)
  guard fd >= 0 else { return errno != EPERM && errno != EACCES }
  defer { close(fd) }
  var address = ipv4Address(port: 0)
  let result = withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
    }
  }
  return result == 0 || (errno != EPERM && errno != EACCES)
}

private func ipv4Address(port: Int) -> sockaddr_in {
  var address = sockaddr_in()
  address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
  address.sin_family = sa_family_t(AF_INET)
  address.sin_port = UInt16(port).bigEndian
  address.sin_addr = in_addr(s_addr: INADDR_LOOPBACK.bigEndian)
  return address
}

private func socketError() -> POSIXError {
  POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
}
