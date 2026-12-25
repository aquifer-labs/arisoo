import ArisooCore
import Foundation
import Testing

@testable import ArisooMCP

private struct RBACStubExecutor: QueryExecutor {
  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    QueryTable(
      columns: [.init(name: "ok", type: "BIGINT")],
      rows: [[.int64(1)]],
      truncated: false,
      elapsedMs: 0.5
    )
  }

  func query(_ sql: String, bindings: [CellValue], budget: QueryBudget) async throws -> QueryTable {
    try await query(sql, budget: budget)
  }

  func execute(_ sql: String, timeoutSeconds: Double) async throws {}
}

private struct RBACStubBackend: ArisooMCPBackend {
  let tenant: TenantScope
  let executor: any QueryExecutor = RBACStubExecutor()
  let catalogOutput: String
  var metricSQL: String = "SELECT * FROM marts.health__nights"

  func semantic(_ operation: SemanticOperation, arguments: [String: JSONValue]) async throws
    -> JSONValue
  {
    switch operation {
    case .rag:
      return .object([
        "domain": arguments["domain"] ?? .null,
        "hits": .array([]),
      ])
    case .get:
      return .object([
        "sql": .string(metricSQL),
      ])
    case .metric:
      return .object([
        "rows": .array([]),
      ])
    case .ingest:
      return .object(["ok": .bool(true)])
    case .search:
      return .array([])
    }
  }

  func catalog(
    schema: String?, search: String?, includeColumns: Bool, includeFreshness: Bool
  ) async throws -> String {
    catalogOutput
  }

  func freshness(onlyStale: Bool, domain: String?) async throws -> [FreshnessStatus] { [] }
  func lineage(model: String, direction: String) async throws -> JSONValue { .object([:]) }
  func runs(job: String?, status: String?, limit: Int) async throws -> [JobRunRecord] { [] }
  func sources() async throws -> [FederationSource] { [] }

  func proposeModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue {
    .object(["proposed": .string(name)])
  }

  func applyModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue {
    .object(["applied": .string(name)])
  }

  func executeWrite(sql: String, dryRun: Bool, reason: String) async throws -> JSONValue {
    .object(["ok": .bool(true), "dry_run": .bool(dryRun)])
  }

  func triggerJob(jobID: String) async throws -> JobRunRecord {
    JobRunRecord(
      runID: "run-1",
      jobID: jobID,
      pool: .fast,
      trigger: "mcp",
      status: .succeeded,
      startedAt: Date(timeIntervalSince1970: 0)
    )
  }
}

private func sendRPC(_ server: ArisooMCPServer, id: Int64 = 1, method: String, params: [String: JSONValue] = [:]) async throws -> JSONValue {
  let payload: JSONValue = .object([
    "jsonrpc": .string("2.0"),
    "id": .integer(id),
    "method": .string(method),
    "params": .object(params),
  ])
  let raw = try await server.handle(payload.encoded())
  let data = try #require(raw)
  return try JSONValue.parse(data: data)
}

private func toolNames(from listResponse: JSONValue) -> Set<String> {
  let tools = listResponse.objectValue?["result"]?.objectValue?["tools"]?.arrayValue ?? []
  return Set(tools.compactMap { $0.objectValue?["name"]?.stringValue })
}

@Suite
struct RBACProfileTests {
  private let sampleCatalog = """
    catalog=lake tenant=shared
    marts.health__nights\tT\t#Sleep sessions
    marts.profile__summary\tV\t#User profile
    marts.pet__logs\tT\t#Pet care logs
    marts.finance__summary\tT\t#Financial rollup
    fin.transactions\tT\t#Transactions
    ops.job__runs\tT\t#Job runs
    raw.zenmoney__transactions\tT\t#Raw ZenMoney
    """

  @Test func parsesMCPProfilesFromTOML() throws {
    let toml = """
      project_name = "test-lake"

      [lake]
      alias = "lake"
      catalog_dsn = ":memory:"
      data_path = "./data"

      [mcp.profiles.ron]
      mode = "readonly"
      tenant = "shared"
      allowed_tables = ["marts.health__*", "marts.profile__*", "marts.pet__*"]
      denied_schemas = ["fin", "ops", "raw"]
      allowed_tools = ["data_readonly"]
      compat_ducklake_ro = true
      description = "Restricted household health & pet assistant."

      [mcp.profiles.pw-author]
      mode = "author"
      tenant = "principalwater"
      allow_shared_write = false
      allowed_tools = ["author"]
      """

    let config = try ArisooConfig.parse(toml: toml)
    let ron = try #require(config.mcpProfiles["ron"])
    #expect(ron.mode == .readonly)
    #expect(ron.tenant == "shared")
    #expect(ron.allowedTables == ["marts.health__*", "marts.profile__*", "marts.pet__*"])
    #expect(ron.deniedSchemas == ["fin", "ops", "raw"])
    #expect(ron.compatDucklakeRO == true)
    #expect(ron.allowsTool("arisoo_query"))
    #expect(ron.allowsTool("execute_query"))
    #expect(!ron.allowsTool("arisoo_runs"))
    #expect(!ron.allowsTool("arisoo_execute_write"))
    #expect(!ron.allowsTool("arisoo_apply_model"))
    #expect(!ron.allowsTool("arisoo_trigger"))

    let author = try #require(config.mcpProfiles["pw-author"])
    #expect(author.mode == .author)
    #expect(author.tenant == "principalwater")
    #expect(author.allowSharedWrite == false)
    #expect(author.allowsTool("arisoo_execute_write"))
    #expect(author.allowsTool("arisoo_apply_model"))
  }

  @Test func readonlyProfileBlocksAllWritesInToolsListCallAndQuery() async throws {
    let profile = MCPAccessProfile(
      name: "ro",
      mode: .readonly,
      tenant: "shared",
      allowedTools: ["full"] // Mode readonly MUST still clamp out all write tools!
    )
    let backend = RBACStubBackend(tenant: .shared, catalogOutput: sampleCatalog)
    let server = ArisooMCPServer(backend: backend, profile: profile)

    let listed = toolNames(from: try await sendRPC(server, method: "tools/list"))
    #expect(listed.contains("arisoo_catalog"))
    #expect(listed.contains("arisoo_query"))
    #expect(!listed.contains("arisoo_execute_write"))
    #expect(!listed.contains("arisoo_apply_model"))
    #expect(!listed.contains("arisoo_propose_model"))
    #expect(!listed.contains("arisoo_trigger"))
    #expect(!listed.contains("arisoo_ingest_upsert"))

    for writeCall in [
      ("arisoo_execute_write", ["sql": JSONValue.string("INSERT INTO marts.x VALUES (1)"), "reason": .string("test")]),
      ("arisoo_apply_model", ["name": .string("marts.x"), "sql": .string("SELECT 1")]),
      ("arisoo_propose_model", ["name": .string("marts.x"), "sql": .string("SELECT 1")]),
      ("arisoo_trigger", ["job_id": .string("job-1")]),
      ("arisoo_ingest_upsert", ["domain": .string("health"), "key": .string("k"), "value": .object([:]), "phase": .string("dry_run")]),
    ] {
      let reply = try await sendRPC(
        server,
        method: "tools/call",
        params: ["name": .string(writeCall.0), "arguments": .object(writeCall.1)]
      )
      let err = try #require(reply.objectValue?["error"]?.objectValue)
      #expect(err["code"]?.intValue == -32003)
      #expect(err["message"]?.stringValue?.contains("Forbidden") == true)
    }

    for ddl in [
      "CREATE TABLE marts.bad (id INT)",
      "INSERT INTO marts.health__nights VALUES (1)",
      "DELETE FROM marts.health__nights WHERE id = 1",
      "DROP TABLE marts.health__nights",
    ] {
      let reply = try await sendRPC(
        server,
        method: "tools/call",
        params: ["name": .string("arisoo_query"), "arguments": .object(["sql": .string(ddl)])]
      )
      #expect(reply.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true)
    }
  }

  @Test func ronRestrictedProfileEnforcesTablesSchemasCatalogAndRAG() async throws {
    let profile = MCPAccessProfile(
      name: "ron",
      mode: .readonly,
      tenant: "shared",
      deniedSchemas: ["fin", "ops", "raw"],
      allowedTables: ["marts.health__*", "marts.profile__*", "marts.pet__*"],
      allowedTools: ["data_readonly"],
      compatDucklakeRO: true
    )
    let backend = RBACStubBackend(tenant: .shared, catalogOutput: sampleCatalog)
    let server = ArisooMCPServer(backend: backend, profile: profile)

    // Catalog hides forbidden schemas and non-matching marts tables.
    let catalogReply = try await sendRPC(
      server,
      method: "tools/call",
      params: ["name": .string("arisoo_catalog"), "arguments": .object([:])]
    )
    let catalogText = try #require(
      catalogReply.objectValue?["result"]?.objectValue?["content"]?.arrayValue?.first?
        .objectValue?["text"]?.stringValue
    )
    #expect(catalogText.contains("marts.health__nights"))
    #expect(catalogText.contains("marts.profile__summary"))
    #expect(catalogText.contains("marts.pet__logs"))
    #expect(!catalogText.contains("fin.transactions"))
    #expect(!catalogText.contains("ops.job__runs"))
    #expect(!catalogText.contains("raw.zenmoney__transactions"))
    #expect(!catalogText.contains("marts.finance__summary"))

    // Legacy alias list_tables is also filtered.
    let legacyList = try await sendRPC(
      server,
      method: "tools/call",
      params: ["name": .string("list_tables"), "arguments": .object([:])]
    )
    let legacyText = try #require(
      legacyList.objectValue?["result"]?.objectValue?["content"]?.arrayValue?.first?
        .objectValue?["text"]?.stringValue
    )
    #expect(legacyText.contains("marts.health__nights"))
    #expect(!legacyText.contains("fin.transactions"))

    // Allowed queries succeed.
    for allowedSQL in [
      "SELECT * FROM marts.health__nights LIMIT 10",
      "SELECT * FROM lake.marts.health__nights",
      "WITH h AS (SELECT * FROM marts.health__nights) SELECT * FROM h",
      "SELECT extract(day FROM ts) FROM marts.health__nights",
    ] {
      let reply = try await sendRPC(
        server,
        method: "tools/call",
        params: ["name": .string("arisoo_query"), "arguments": .object(["sql": .string(allowedSQL)])]
      )
      #expect(reply.objectValue?["result"]?.objectValue?["isError"]?.boolValue != true, "Expected allowed: \(allowedSQL)")
    }

    // Forbidden queries fail closed.
    for forbiddenSQL in [
      "SELECT * FROM fin.transactions",
      "SELECT * FROM raw.zenmoney__transactions",
      "SELECT * FROM information_schema.tables",
      "SELECT * FROM pg_catalog.pg_tables",
      "SELECT * FROM duckdb_tables()",
      "SELECT * FROM pragma_table_info('fin.transactions')",
      "SHOW TABLES",
      "SELECT * FROM marts.health__nights, fin.transactions",
      "SELECT (SELECT count(*) FROM fin.transactions) FROM marts.health__nights",
      "SELECT * FROM (SELECT 1) AS x, fin.transactions",
      "SELECT * FROM marts.finance__summary",
      "SELECT * FROM \"fin\".\"transactions\"",
    ] {
      let reply = try await sendRPC(
        server,
        method: "tools/call",
        params: ["name": .string("arisoo_query"), "arguments": .object(["sql": .string(forbiddenSQL)])]
      )
      #expect(reply.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true, "Expected rejected: \(forbiddenSQL)")
    }

    // RAG respects profile domain restrictions.
    let ragAllowed = try await sendRPC(
      server,
      method: "tools/call",
      params: ["name": .string("arisoo_rag_search"), "arguments": .object(["domain": .string("health")])]
    )
    #expect(ragAllowed.objectValue?["result"]?.objectValue?["isError"]?.boolValue != true)

    for deniedDomain in ["fin", "ops", "raw", "finance"] {
      let ragDenied = try await sendRPC(
        server,
        method: "tools/call",
        params: ["name": .string("arisoo_rag_search"), "arguments": .object(["domain": .string(deniedDomain)])]
      )
      #expect(ragDenied.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true)
    }

    // Tool not in allowed_tools preset (`arisoo_runs` is ops_readonly, not data_readonly).
    let opsCall = try await sendRPC(
      server,
      method: "tools/call",
      params: ["name": .string("arisoo_runs"), "arguments": .object([:])]
    )
    #expect(opsCall.objectValue?["error"]?.objectValue?["code"]?.intValue == -32003)
  }

  @Test func authorProfileAllowsScopedWritesAndBlocksCrossTenantAccess() async throws {
    let profile = MCPAccessProfile(
      name: "pw-author",
      mode: .author,
      tenant: "principalwater",
      allowSharedWrite: false,
      allowedTools: ["author"]
    )
    let backend = RBACStubBackend(tenant: .tenant("principalwater"), catalogOutput: sampleCatalog)
    let server = ArisooMCPServer(
      backend: backend,
      deniedCatalogPrefixes: ["lake_happyfox"],
      tenantCatalogAlias: "lake_principalwater",
      sharedCatalogAlias: "lake",
      profile: profile
    )

    let ownWrite = try await sendRPC(
      server,
      method: "tools/call",
      params: [
        "name": .string("arisoo_execute_write"),
        "arguments": .object([
          "sql": .string("INSERT INTO lake_principalwater.marts.health__notes VALUES (1)"),
          "dry_run": .bool(true),
          "reason": .string("Scoped tenant write"),
        ]),
      ]
    )
    #expect(ownWrite.objectValue?["result"]?.objectValue?["isError"]?.boolValue != true)

    let crossTenantWrite = try await sendRPC(
      server,
      method: "tools/call",
      params: [
        "name": .string("arisoo_execute_write"),
        "arguments": .object([
          "sql": .string("INSERT INTO lake_happyfox.marts.health__notes VALUES (1)"),
          "dry_run": .bool(true),
          "reason": .string("Should fail"),
        ]),
      ]
    )
    #expect(crossTenantWrite.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true)

    let sharedWrite = try await sendRPC(
      server,
      method: "tools/call",
      params: [
        "name": .string("arisoo_execute_write"),
        "arguments": .object([
          "sql": .string("INSERT INTO lake.fin.transactions VALUES (1)"),
          "dry_run": .bool(true),
          "reason": .string("Shared write disallowed"),
        ]),
      ]
    )
    #expect(sharedWrite.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true)

    let crossTenantRead = try await sendRPC(
      server,
      method: "tools/call",
      params: [
        "name": .string("arisoo_query"),
        "arguments": .object([
          "sql": .string("SELECT * FROM lake_happyfox.marts.health__nights"),
        ]),
      ]
    )
    #expect(crossTenantRead.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true)
  }

  @Test func readwriteModeAllowsDMLAndBlocksDDL() throws {
    let profile = MCPAccessProfile(
      name: "rw-notes",
      mode: .readwrite,
      tenant: "shared",
      deniedSchemas: ["fin"],
      allowedTables: ["marts.notes__*"]
    )
    try SQLScopeGuard.validateWriteSQL(
      "INSERT INTO marts.notes__items VALUES (1)",
      profile: profile,
      defaultCatalog: "lake",
      validatedVerb: "INSERT INTO"
    )
    #expect(throws: ArisooError.self) {
      try SQLScopeGuard.validateWriteSQL(
        "CREATE TABLE marts.notes__new (id INT)",
        profile: profile,
        defaultCatalog: "lake",
        validatedVerb: "CREATE TABLE"
      )
    }
    #expect(throws: ArisooError.self) {
      try SQLScopeGuard.validateWriteSQL(
        "CREATE SCHEMA fin",
        profile: MCPAccessProfile(name: "a", mode: .author, deniedSchemas: ["fin"]),
        defaultCatalog: "lake",
        validatedVerb: "CREATE SCHEMA"
      )
    }
    #expect(throws: ArisooError.self) {
      try SQLScopeGuard.validateWriteSQL(
        "INSERT INTO fin.transactions VALUES (1)",
        profile: profile,
        defaultCatalog: "lake",
        validatedVerb: "INSERT INTO"
      )
    }
  }
}
