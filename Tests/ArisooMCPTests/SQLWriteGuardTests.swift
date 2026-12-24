import ArisooCore
import Foundation
import Testing

@testable import ArisooMCP

@Suite
struct SQLWriteGuardTests {
  @Test(arguments: [
    "CREATE SCHEMA IF NOT EXISTS lake_tenant_a.sandbox",
    "CREATE TABLE IF NOT EXISTS lake_tenant_a.sandbox.events (id INT, note VARCHAR)",
    "CREATE OR REPLACE TABLE lake_tenant_a.sandbox.events AS SELECT 1 AS id",
    "CREATE OR REPLACE VIEW lake_tenant_a.sandbox.v_events AS SELECT * FROM lake_tenant_a.sandbox.events",
    "ALTER TABLE lake_tenant_a.sandbox.events ADD COLUMN tag VARCHAR",
    "ALTER TABLE lake_tenant_a.sandbox.events RENAME COLUMN tag TO label",
    "ALTER TABLE lake_tenant_a.sandbox.events ALTER COLUMN label TYPE TEXT",
    "INSERT INTO lake_tenant_a.sandbox.events (id, label) VALUES (1, 'ok')",
    "UPDATE lake_tenant_a.sandbox.events SET label = 'updated' WHERE id = 1",
    "DELETE FROM lake_tenant_a.sandbox.events WHERE id = 1",
    "MERGE INTO lake_tenant_a.sandbox.events AS t USING (SELECT 1 AS id) AS s ON t.id = s.id WHEN MATCHED THEN UPDATE SET label = 'm'",
    "COMMENT ON TABLE lake_tenant_a.sandbox.events IS 'ok'",
  ])
  func allowsGovernedTenantWrites(_ sql: String) throws {
    let result = try SQLWriteGuard.validate(
      sql,
      deniedCatalogPrefixes: ["lake_tenant_b"],
      tenant: .tenant("tenant_a"),
      tenantCatalogAlias: "lake_tenant_a",
      sharedCatalogAlias: "lake",
      allowSharedWrite: false
    )
    #expect(!result.verb.isEmpty)
  }

  @Test(arguments: [
    "INSERT INTO lake_tenant_b.sandbox.events VALUES (1)",
    "CREATE TABLE lake_tenant_b.sandbox.x (id INT)",
    "CREATE TABLE lake.sandbox.x (id INT)",
    "INSERT INTO lake.fin.cashflow VALUES (1)",
    "DROP TABLE lake_tenant_a.sandbox.events",
    "DROP SCHEMA lake_tenant_a.sandbox",
    "DROP DATABASE lake_tenant_a",
    "TRUNCATE lake_tenant_a.sandbox.events",
    "ATTACH 'other.db' AS other",
    "DETACH other",
    "INSTALL httpfs",
    "LOAD httpfs",
    "PRAGMA database_list",
    "SET memory_limit = '1GB'",
    "COPY lake_tenant_a.sandbox.events TO '/tmp/out.parquet'",
    "EXPORT DATABASE '/tmp/out'",
    "IMPORT DATABASE '/tmp/in'",
    "CALL ducklake_flush_inlined_data('lake')",
    "DELETE FROM lake_tenant_a.sandbox.events",
    "DELETE FROM (SELECT 1 WHERE 1 = 1)",
    "UPDATE lake_tenant_a.sandbox.events SET label = 'all'",
    "INSERT INTO lake_tenant_a.sandbox.events SELECT * FROM read_parquet('/etc/passwd')",
    "INSERT INTO lake_tenant_a.sandbox.events SELECT * FROM read_csv('/etc/passwd')",
    "INSERT INTO lake_tenant_a.sandbox.events SELECT * FROM read_json('/etc/passwd')",
    "INSERT INTO lake_tenant_a.sandbox.events SELECT * FROM glob('/*')",
    "INSERT INTO lake_tenant_a.sandbox.events VALUES (1); DROP TABLE lake_tenant_a.sandbox.events",
    "ALTER TABLE lake_tenant_a.sandbox.events DROP COLUMN label",
    "SELECT 1",
  ])
  func rejectsUnsafeOrOutOfScopeWrites(_ sql: String) {
    #expect(throws: (any Error).self) {
      try SQLWriteGuard.validate(
        sql,
        deniedCatalogPrefixes: ["lake_tenant_b"],
        tenant: .tenant("tenant_a"),
        tenantCatalogAlias: "lake_tenant_a",
        sharedCatalogAlias: "lake",
        allowSharedWrite: false
      )
    }
  }

  @Test
  func allowSharedWriteUnlocksSharedCatalog() throws {
    try SQLWriteGuard.validate(
      "CREATE TABLE lake.sandbox.shared_notes (id INT)",
      deniedCatalogPrefixes: ["lake_tenant_b"],
      tenant: .tenant("tenant_a"),
      tenantCatalogAlias: "lake_tenant_a",
      sharedCatalogAlias: "lake",
      allowSharedWrite: true
    )
    #expect(throws: ArisooError.self) {
      try SQLWriteGuard.validate(
        "CREATE TABLE lake_tenant_b.sandbox.nope (id INT)",
        deniedCatalogPrefixes: ["lake_tenant_b"],
        tenant: .tenant("tenant_a"),
        tenantCatalogAlias: "lake_tenant_a",
        sharedCatalogAlias: "lake",
        allowSharedWrite: true
      )
    }
  }

  @Test
  func readOnlyModeHidesAndRejectsAuthorWriteTools() async throws {
    let backend = WriteTestBackend()
    let server = ArisooMCPServer(
      backend: backend,
      mode: .readOnly,
      deniedCatalogPrefixes: ["lake_tenant_b"],
      tenantCatalogAlias: "lake_tenant_a"
    )

    let listRaw = try #require(
      await server.handle(Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#.utf8))
    )
    let toolNames = try JSONValue.parse(data: listRaw)
      .objectValue?["result"]?.objectValue?["tools"]?.arrayValue?
      .compactMap { $0.objectValue?["name"]?.stringValue } ?? []
    #expect(!toolNames.contains("arisoo_execute_write"))

    // arisoo_execute_write MUST return JSON-RPC -32602 in readonly mode.
    let writeRaw = try #require(
      await server.handle(
        Data(
          #"""
          {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"arisoo_execute_write","arguments":{"sql":"CREATE TABLE lake_tenant_a.sandbox.t (id INT)","reason":"test"}}}
          """#.utf8
        )
      )
    )
    let writeError = try JSONValue.parse(data: writeRaw).objectValue?["error"]?.objectValue
    #expect(writeError?["code"] == .integer(-32602))

    // Other author tools remain rejected in readonly mode.
    for name in [
      "arisoo_apply_model", "arisoo_propose_model", "arisoo_ingest_upsert", "arisoo_trigger",
    ] {
      let raw = try #require(
        await server.handle(
          Data(
            #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"\#(name)","arguments":{}}}"#
              .utf8
          )
        )
      )
      let result = try JSONValue.parse(data: raw).objectValue?["result"]?.objectValue
      #expect(result?["isError"] == .bool(true))
    }
    #expect(await backend.writes.isEmpty)
  }

  @Test
  func authorModeExecutesValidatedWritesAndRejectsViolations() async throws {
    let backend = WriteTestBackend()
    let server = ArisooMCPServer(
      backend: backend,
      mode: .author,
      deniedCatalogPrefixes: ["lake_tenant_b"],
      tenantCatalogAlias: "lake_tenant_a",
      sharedCatalogAlias: "lake",
      allowSharedWrite: false
    )

    let okRaw = try #require(
      await server.handle(
        Data(
          #"""
          {"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"arisoo_execute_write","arguments":{"sql":"INSERT INTO lake_tenant_a.sandbox.events VALUES (1)","dry_run":true,"reason":"verify insert"}}}
          """#.utf8
        )
      )
    )
    let okResult = try JSONValue.parse(data: okRaw).objectValue?["result"]?.objectValue
    #expect(okResult?["isError"] == nil)
    #expect(await backend.writes.count == 1)

    for badSQL in [
      "DROP TABLE lake_tenant_a.sandbox.events",
      "DELETE FROM lake_tenant_a.sandbox.events",
      "CREATE TABLE lake.sandbox.nope (id INT)",
      "CREATE TABLE lake_tenant_b.sandbox.nope (id INT)",
      "ATTACH 'x.db' AS x",
      "INSERT INTO lake_tenant_a.sandbox.events SELECT * FROM read_parquet('/etc/passwd')",
    ] {
      let encoded = try JSONValue.object([
        "jsonrpc": .string("2.0"),
        "id": .integer(11),
        "method": .string("tools/call"),
        "params": .object([
          "name": .string("arisoo_execute_write"),
          "arguments": .object([
            "sql": .string(badSQL),
            "reason": .string("negative test"),
          ]),
        ]),
      ]).encoded()
      let raw = try #require(await server.handle(encoded))
      let result = try JSONValue.parse(data: raw).objectValue?["result"]?.objectValue
      #expect(result?["isError"] == .bool(true))
    }
    #expect(await backend.writes.count == 1)
  }
}

private actor WriteRecorder {
  private(set) var items: [(sql: String, dryRun: Bool, reason: String)] = []

  func record(sql: String, dryRun: Bool, reason: String) {
    items.append((sql: sql, dryRun: dryRun, reason: reason))
  }

  var count: Int { items.count }
  var isEmpty: Bool { items.isEmpty }
}

private struct WriteTestExecutor: QueryExecutor {
  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }

  func execute(_ sql: String, timeoutSeconds: Double) async throws {}
}

private struct WriteTestBackend: ArisooMCPBackend {
  let tenant: TenantScope = .tenant("tenant_a")
  let writes = WriteRecorder()
  var executor: any QueryExecutor { WriteTestExecutor() }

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

  func executeWrite(sql: String, dryRun: Bool, reason: String) async throws -> JSONValue {
    await writes.record(sql: sql, dryRun: dryRun, reason: reason)
    return .object(["ok": .bool(true), "dry_run": .bool(dryRun)])
  }

  func triggerJob(jobID: String) async throws -> JobRunRecord {
    JobRunRecord(runID: "r", jobID: jobID, pool: .fast, trigger: "test", status: .succeeded, startedAt: .now)
  }
}
