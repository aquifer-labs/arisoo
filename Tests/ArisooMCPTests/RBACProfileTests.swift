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

private final class ApproveCaptureBackend: ArisooMCPBackend, @unchecked Sendable {
  let tenant: TenantScope = .shared
  let executor: any QueryExecutor = RBACStubExecutor()
  var capturedArgs: [String: JSONValue] = [:]
  var capturedApprover: String?
  var capturedProposer: String?
  var capturedProfileMode: MCPAccessMode?
  var capturedDocProposer: String?
  var capturedEventProposer: String?
  var capturedUpsertProposer: String?

  func catalog(schema: String?, search: String?, includeColumns: Bool, includeFreshness: Bool) async throws -> String { "" }
  func freshness(onlyStale: Bool, domain: String?) async throws -> [FreshnessStatus] { [] }
  func lineage(model: String, direction: String) async throws -> JSONValue { .object([:]) }
  func runs(job: String?, status: String?, limit: Int) async throws -> [JobRunRecord] { [] }
  func sources() async throws -> [FederationSource] { [] }
  func proposeModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue { .object([:]) }
  func applyModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue { .object([:]) }
  func triggerJob(jobID: String) async throws -> JobRunRecord {
    JobRunRecord(runID: "r", jobID: jobID, pool: .fast, trigger: "mcp", status: .succeeded, startedAt: .now)
  }
  func ingestDocument(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue {
    capturedArgs = arguments
    capturedDocProposer = proposer
    return .object(["proposer": proposer.map(JSONValue.string) ?? .null])
  }
  func ingestEvent(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue {
    capturedArgs = arguments
    capturedEventProposer = proposer
    return .object(["proposer": proposer.map(JSONValue.string) ?? .null])
  }
  func semantic(
    _ operation: SemanticOperation,
    arguments: [String: JSONValue],
    proposer: String?
  ) async throws -> JSONValue {
    capturedArgs = arguments
    if operation == .ingest {
      capturedUpsertProposer = proposer
    }
    return .object(["proposer": proposer.map(JSONValue.string) ?? .null])
  }
  func ingestApprove(
    arguments: [String: JSONValue],
    authenticatedApprover: String,
    profile: MCPAccessProfile
  ) async throws -> JSONValue {
    capturedArgs = arguments
    capturedApprover = authenticatedApprover
    capturedProfileMode = profile.mode
    return .object(["approved_by": .string(authenticatedApprover)])
  }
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

  @Test func authorCannotAccessAdminOnlyConnectorOrApprovalTools() async throws {
    let authorProfile = MCPAccessProfile(
      name: "author-full",
      mode: .author,
      tenant: "shared",
      allowedTools: ["full"] // Mode .author MUST clamp out all admin-only tools!
    )
    let adminProfile = MCPAccessProfile(
      name: "admin-full",
      mode: .admin,
      tenant: "shared",
      allowedTools: ["full"]
    )
    let backend = RBACStubBackend(tenant: .shared, catalogOutput: sampleCatalog)
    let authorServer = ArisooMCPServer(backend: backend, profile: authorProfile)
    let adminServer = ArisooMCPServer(backend: backend, profile: adminProfile)

    let authorTools = toolNames(from: try await sendRPC(authorServer, method: "tools/list"))
    #expect(authorTools.contains("arisoo_ingest_document"))
    #expect(authorTools.contains("arisoo_ingest_event"))
    #expect(authorTools.contains("arisoo_wiki_search"))
    #expect(authorTools.contains("arisoo_wiki_read"))
    #expect(authorTools.contains("arisoo_wiki_lint"))
    #expect(authorTools.contains("arisoo_graphify_context"))
    #expect(!authorTools.contains("arisoo_connector_list"))
    #expect(!authorTools.contains("arisoo_connector_inspect"))
    #expect(!authorTools.contains("arisoo_connector_routine_update"))
    #expect(!authorTools.contains("arisoo_ingest_approve"))

    let adminTools = toolNames(from: try await sendRPC(adminServer, method: "tools/list"))
    #expect(adminTools.contains("arisoo_connector_list"))
    #expect(adminTools.contains("arisoo_connector_inspect"))
    #expect(adminTools.contains("arisoo_connector_routine_update"))
    #expect(adminTools.contains("arisoo_ingest_approve"))

    for denied in [
      ("arisoo_connector_list", [String: JSONValue]()),
      ("arisoo_connector_inspect", ["connector_id": .string("openbot")]),
      ("arisoo_connector_routine_update", [
        "connector_id": .string("openbot"),
        "agent_id": .string("bot-1"),
        "routine_id": .string("r-1"),
        "update": .object(["active": .bool(false)]),
      ]),
      ("arisoo_ingest_approve", [
        "proposal_id": .string("p-1"),
        "digest": .string("sha256:abc"),
        "domain": .string("med"),
        "key": .string("k1"),
        "value": .object([:]),
        "approver": .string("admin-1"),
      ]),
    ] {
      let reply = try await sendRPC(
        authorServer,
        method: "tools/call",
        params: ["name": .string(denied.0), "arguments": .object(denied.1)]
      )
      #expect(reply.objectValue?["error"]?.objectValue?["code"]?.intValue == -32003)
    }

    // Author CANNOT self-verify ingest_document / ingest_event / ingest_upsert.
    let verifiedCalls: [(String, [String: JSONValue])] = [
      ("arisoo_ingest_document", ["path": .string("10. Medcard/a.pdf"), "domain": .string("med"), "phase": .string("verified")]),
      ("arisoo_ingest_event", ["event_type": .string("pet.medication_administration"), "domain": .string("pet"), "payload": .object([:]), "phase": .string("verified")]),
      ("arisoo_ingest_upsert", ["domain": .string("health"), "key": .string("k"), "value": .object([:]), "phase": .string("verified")]),
    ]
    for verifiedCall in verifiedCalls {
      let reply = try await sendRPC(
        authorServer,
        method: "tools/call",
        params: ["name": .string(verifiedCall.0), "arguments": .object(verifiedCall.1)]
      )
      #expect(reply.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true)
    }

    // Unknown phases MUST be rejected on ingest_document and ingest_event.
    for unknownPhaseCall in [
      ("arisoo_ingest_document", ["path": JSONValue.string("10. Medcard/a.pdf"), "domain": .string("med"), "phase": .string("approved")]),
      ("arisoo_ingest_event", ["event_type": .string("pet.medication_administration"), "domain": .string("pet"), "payload": .object([:]), "phase": .string("auto")]),
    ] {
      let reply = try await sendRPC(
        authorServer,
        method: "tools/call",
        params: ["name": .string(unknownPhaseCall.0), "arguments": .object(unknownPhaseCall.1)]
      )
      #expect(reply.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true)
    }
  }

  @Test func governedTablesBlockedForNonAdminWriteSQLAndApplyModel() async throws {
    let unrestrictedAuthor = MCPAccessProfile(
      name: "author-wide",
      mode: .author,
      tenant: "shared",
      allowedTools: ["full"]
    )
    let rwProfile = MCPAccessProfile(
      name: "rw-wide",
      mode: .readwrite,
      tenant: "shared",
      allowedTools: ["full"]
    )
    let backend = RBACStubBackend(tenant: .shared, catalogOutput: sampleCatalog)
    let authorServer = ArisooMCPServer(backend: backend, allowSharedWrite: true, profile: unrestrictedAuthor)
    let rwServer = ArisooMCPServer(backend: backend, allowSharedWrite: true, profile: rwProfile)
    let noProfileAuthor = ArisooMCPServer(backend: backend, mode: .author, allowSharedWrite: true)

    let governed = [
      "ingest__records", "ingest__audit", "ingest__outbox",
      "docs__evidence", "docs__chunks", "docs__heads",
      "rag_index_state", "rag_outbox",
      "pet__treatments", "pet__schedules", "med__lab_results", "profile__facts",
    ]
    for tbl in governed {
      for sql in [
        "INSERT INTO lake.raw.\(tbl) VALUES (1)",
        "UPDATE lake.ops.\(tbl) SET x = 1",
        "DELETE FROM lake.raw.\(tbl) WHERE id = 1",
        "DROP TABLE lake.raw.\(tbl)",
        "TRUNCATE TABLE lake.raw.\(tbl)",
        "COMMENT ON TABLE lake.raw.\(tbl) IS 'tamper'",
        "COMMENT ON VIEW lake.raw.\(tbl) IS 'tamper'",
        "COMMENT ON COLUMN lake.raw.\(tbl).id IS 'tamper'",
        "COMMENT ON COLUMN raw.\(tbl).id IS 'tamper'",
      ] {
        #expect(throws: ArisooError.self) {
          try SQLScopeGuard.validateGovernedTablesWrite(sql, callerMode: .author)
        }
        #expect(throws: ArisooError.self) {
          try SQLScopeGuard.validateGovernedTablesWrite(sql, callerMode: .readwrite)
        }
      }
      for server in [authorServer, rwServer, noProfileAuthor] {
        let reply = try await sendRPC(
          server,
          method: "tools/call",
          params: [
            "name": .string("arisoo_execute_write"),
            "arguments": .object([
              "sql": .string("DELETE FROM lake.raw.\(tbl) WHERE 1=1"),
              "dry_run": .bool(true),
              "reason": .string("attempt bypass"),
            ]),
          ]
        )
        #expect(
          reply.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true,
          "Expected governed table block for \(tbl)"
        )
      }
      // apply_model targeting every governed table blocked for non-admin.
      let modelReply = try await sendRPC(
        authorServer,
        method: "tools/call",
        params: [
          "name": .string("arisoo_apply_model"),
          "arguments": .object([
            "name": .string("raw.\(tbl)"),
            "sql": .string("SELECT 1"),
          ]),
        ]
      )
      #expect(
        modelReply.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true,
        "Expected apply_model block for \(tbl)"
      )
    }
  }

  @Test func ingestToolsDeriveProposerFromMCPProfileAndStripSpoofedProposer() async throws {
    let adminProfile = MCPAccessProfile(
      name: "operator_admin",
      mode: .admin,
      tenant: "shared",
      allowedTools: ["full"]
    )
    let capture = ApproveCaptureBackend()
    let server = ArisooMCPServer(backend: capture, profile: adminProfile)

    let docReply = try await sendRPC(
      server,
      method: "tools/call",
      params: [
        "name": .string("arisoo_ingest_document"),
        "arguments": .object([
          "path": .string("10. Medcard/lab.pdf"),
          "domain": .string("med"),
          "phase": .string("proposed"),
          "proposer": .string("spoofed-user"),
        ]),
      ]
    )
    #expect(docReply.objectValue?["result"]?.objectValue?["isError"]?.boolValue != true)
    #expect(capture.capturedDocProposer == "mcp:operator_admin")
    #expect(capture.capturedArgs["proposer"] == nil)

    let eventReply = try await sendRPC(
      server,
      method: "tools/call",
      params: [
        "name": .string("arisoo_ingest_event"),
        "arguments": .object([
          "event_type": .string("pet.medication_administration"),
          "domain": .string("pet"),
          "phase": .string("proposed"),
          "payload": .object(["medication": .string("Bravecto")]),
          "proposer": .string("spoofed-user"),
        ]),
      ]
    )
    #expect(eventReply.objectValue?["result"]?.objectValue?["isError"]?.boolValue != true)
    #expect(capture.capturedEventProposer == "mcp:operator_admin")
    #expect(capture.capturedArgs["proposer"] == nil)

    let upsertReply = try await sendRPC(
      server,
      method: "tools/call",
      params: [
        "name": .string("arisoo_ingest_upsert"),
        "arguments": .object([
          "domain": .string("health"),
          "key": .string("k1"),
          "phase": .string("proposed"),
          "value": .object(["v": .integer(1)]),
          "proposer": .string("spoofed-user"),
        ]),
      ]
    )
    #expect(upsertReply.objectValue?["result"]?.objectValue?["isError"]?.boolValue != true)
    #expect(capture.capturedUpsertProposer == "mcp:operator_admin")
    #expect(capture.capturedArgs["proposer"] == nil)
  }

  @Test func ingestApproveStripsSpoofedFieldsAndDerivesAuthenticatedApprover() async throws {
    let adminProfile = MCPAccessProfile(
      name: "operator_admin",
      mode: .admin,
      tenant: "shared",
      allowedTools: ["full"]
    )
    let capture = ApproveCaptureBackend()
    let server = ArisooMCPServer(backend: capture, profile: adminProfile)
    let reply = try await sendRPC(
      server,
      method: "tools/call",
      params: [
        "name": .string("arisoo_ingest_approve"),
        "arguments": .object([
          "proposal_id": .string("11111111-1111-1111-1111-111111111111"),
          "digest": .string("deadbeef"),
          "approval_token": .string("tok-123"),
          "approver": .string("spoofed-root"),
          "proposer": .string("spoofed-proposer"),
          "expected_token_sha256": .string("0000"),
          "expected_approval_token_sha256": .string("0000"),
          "is_operator_approved": .bool(true),
        ]),
      ]
    )
    #expect(reply.objectValue?["result"]?.objectValue?["isError"]?.boolValue != true)
    #expect(capture.capturedApprover == "mcp:operator_admin")
    #expect(capture.capturedProfileMode == .admin)
    #expect(capture.capturedArgs["approver"] == nil)
    #expect(capture.capturedArgs["proposer"] == nil)
    #expect(capture.capturedArgs["expected_token_sha256"] == nil)
    #expect(capture.capturedArgs["expected_approval_token_sha256"] == nil)
    #expect(capture.capturedArgs["is_operator_approved"] == nil)
  }

  @Test func ingestToolsRejectMissingProfileFailClosed() async throws {
    let capture = ApproveCaptureBackend()
    let authorNoProfile = ArisooMCPServer(backend: capture, mode: .author, allowSharedWrite: true)

    let calls: [(String, [String: JSONValue])] = [
      ("arisoo_ingest_document", [
        "path": .string("10. Medcard/lab.pdf"),
        "domain": .string("med"),
        "phase": .string("proposed"),
      ]),
      ("arisoo_ingest_event", [
        "event_type": .string("pet.medication_administration"),
        "domain": .string("pet"),
        "phase": .string("proposed"),
        "payload": .object(["medication": .string("Bravecto")]),
      ]),
      ("arisoo_ingest_upsert", [
        "domain": .string("health"),
        "key": .string("k1"),
        "phase": .string("proposed"),
        "value": .object(["v": .integer(1)]),
      ]),
    ]

    for (name, args) in calls {
      let reply = try await sendRPC(
        authorNoProfile,
        method: "tools/call",
        params: ["name": .string(name), "arguments": .object(args)]
      )
      #expect(
        reply.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true,
        "Expected \(name) to fail closed when MCP profile is nil"
      )
    }
    #expect(capture.capturedDocProposer == nil)
    #expect(capture.capturedEventProposer == nil)
    #expect(capture.capturedUpsertProposer == nil)
  }

  @Test func commentOnGovernedTableBlockedViaExecuteWrite() async throws {
    let authorProfile = MCPAccessProfile(
      name: "author-wide",
      mode: .author,
      tenant: "shared",
      allowedTools: ["full"]
    )
    let rwProfile = MCPAccessProfile(
      name: "rw-wide",
      mode: .readwrite,
      tenant: "shared",
      allowedTools: ["full"]
    )
    let backend = RBACStubBackend(tenant: .shared, catalogOutput: sampleCatalog)
    let authorServer = ArisooMCPServer(backend: backend, allowSharedWrite: true, profile: authorProfile)
    let rwServer = ArisooMCPServer(backend: backend, allowSharedWrite: true, profile: rwProfile)

    for sql in [
      "COMMENT ON TABLE lake.raw.pet__schedules IS 'spoofed'",
      "COMMENT ON VIEW lake.raw.pet__treatments IS 'spoofed'",
      "COMMENT ON COLUMN lake.raw.pet__schedules.next_due_date IS 'spoofed'",
    ] {
      for server in [authorServer, rwServer] {
        let reply = try await sendRPC(
          server,
          method: "tools/call",
          params: [
            "name": .string("arisoo_execute_write"),
            "arguments": .object([
              "sql": .string(sql),
              "dry_run": .bool(true),
              "reason": .string("attempt comment tamper"),
            ]),
          ]
        )
        #expect(
          reply.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true,
          "Expected COMMENT ON block for \(sql)"
        )
      }
    }

    // Verify relation extraction strips column component for COMMENT ON COLUMN.
    let refs = try SQLScopeGuard.extractReferences(
      "COMMENT ON COLUMN lake.raw.pet__schedules.next_due_date IS 'note'"
    )
    #expect(refs == [SQLRelationReference(catalog: "lake", schema: "raw", table: "pet__schedules")])
  }

  @Test func explicitAllowSharedWriteFalseOverridesProfileTrue() async throws {
    let profile = MCPAccessProfile(
      name: "happyfox_author",
      mode: .author,
      tenant: "happyfox",
      allowSharedWrite: true,
      allowedTools: ["author"]
    )
    let backend = RBACStubBackend(tenant: .tenant("happyfox"), catalogOutput: sampleCatalog)
    let forcedROServer = ArisooMCPServer(
      backend: backend,
      deniedCatalogPrefixes: ["lake_principalwater"],
      tenantCatalogAlias: "lake_happyfox",
      sharedCatalogAlias: "lake",
      allowSharedWrite: false,
      profile: profile
    )
    let blocked = try await sendRPC(
      forcedROServer,
      method: "tools/call",
      params: [
        "name": .string("arisoo_execute_write"),
        "arguments": .object([
          "sql": .string("INSERT INTO lake.marts.notes VALUES (1)"),
          "dry_run": .bool(true),
          "reason": .string("should be blocked when shared DSN is metabase_ro"),
        ]),
      ]
    )
    #expect(blocked.objectValue?["result"]?.objectValue?["isError"]?.boolValue == true)

    let defaultFromProfileServer = ArisooMCPServer(
      backend: backend,
      deniedCatalogPrefixes: ["lake_principalwater"],
      tenantCatalogAlias: "lake_happyfox",
      sharedCatalogAlias: "lake",
      profile: profile
    )
    let allowed = try await sendRPC(
      defaultFromProfileServer,
      method: "tools/call",
      params: [
        "name": .string("arisoo_execute_write"),
        "arguments": .object([
          "sql": .string("INSERT INTO lake.marts.notes VALUES (1)"),
          "dry_run": .bool(true),
          "reason": .string("omitted allowSharedWrite falls back to profile.allowSharedWrite"),
        ]),
      ]
    )
    #expect(allowed.objectValue?["result"]?.objectValue?["isError"]?.boolValue != true)
  }
}
