import ArisooCore
import ArisooEngine
import Foundation
import Testing

struct ArisooEngineTests {
  @Test func inMemorySelect() async throws {
    let engine = try ArisooEngine()
    let table = try await engine.query("SELECT 42 AS answer, 'hi' AS greeting")
    #expect(table.columns == [
      .init(name: "answer", type: "INTEGER"), .init(name: "greeting", type: "VARCHAR"),
    ])
    #expect(table.rows == [[.int64(42), .string("hi")]])
    #expect(table.returnedRows == 1)
    #expect(!table.truncated)
    await engine.close()
  }

  @Test func decodesTypedVectors() async throws {
    let engine = try ArisooEngine(config: .init(attachStatements: ["SET TimeZone = 'UTC'"]))
    let table = try await engine.query("""
      SELECT true, -12::TINYINT, -130::SMALLINT, -70000::INTEGER, -3000000000::BIGINT,
             255::UTINYINT, 65535::USMALLINT, 4294967295::UINTEGER,
             18446744073709551615::UBIGINT, 1.5::FLOAT, -3.25::DOUBLE,
             'abcdefghijkl' AS duplicate, '13+ bytes: café and ☃' AS duplicate,
             'ab' || chr(0) || 'cd', NULL::VARCHAR, DATE '1999-12-31',
             TIMESTAMP '2024-01-02 03:04:05.001', TIMESTAMPTZ '2024-01-02 03:04:05+00',
             -12.3400::DECIMAL(9,4), 1234567890123456789012345::HUGEINT,
             INTERVAL '2 months 3 days', UUID '00112233-4455-6677-8899-aabbccddeeff',
             [1, NULL, 3], {'x': 7}
      """)
    #expect(table.rows == [[
      .bool(true), .int64(-12), .int64(-130), .int64(-70000), .int64(-3000000000),
      .int64(255), .int64(65535), .int64(4294967295), .string("18446744073709551615"),
      .double(1.5), .double(-3.25), .string("abcdefghijkl"), .string("13+ bytes: café and ☃"),
      .string("ab\0cd"), .null, .string("1999-12-31"), .string("2024-01-02 03:04:05.001"),
      .string("2024-01-02 03:04:05+00"), .string("-12.3400"), .string("1234567890123456789012345"),
      .string("2 months 3 days"), .string("00112233-4455-6677-8899-aabbccddeeff"),
      .string("[1, NULL, 3]"), .string("{'x': 7}"),
    ]])
    #expect(table.columns[11].name == "duplicate")
    #expect(table.columns[12].name == "duplicate")
    #expect(table.columns[15].type == "DATE")
    #expect(table.columns[18].type == "DECIMAL")
    await engine.close()
  }

  @Test func decodesReturningValues() async throws {
    let engine = try ArisooEngine()
    try await engine.execute("""
      CREATE TABLE typed(id UUID, amount DECIMAL(38,4), day DATE, duration INTERVAL)
      """)
    let table = try await engine.query("""
      INSERT INTO typed VALUES (
        '80112233-4455-6677-8899-aabbccddeeff', -1234567890123456789012.3456,
        DATE '2024-02-29', INTERVAL '1 day'
      ) RETURNING *
      """)
    #expect(table.rows == [[
      .string("80112233-4455-6677-8899-aabbccddeeff"),
      .string("-1234567890123456789012.3456"), .string("2024-02-29"), .string("1 day"),
    ]])
    await engine.close()
  }

  @Test func rowBudgetAndExactBoundary() async throws {
    let engine = try ArisooEngine()
    let budget = QueryBudget(maxRows: 2050, maxBytes: 32_000, timeoutSeconds: 5)
    let table = try await engine.query("SELECT range FROM range(1000000000)", budget: budget)
    #expect(table.returnedRows == 2050)
    #expect(table.rows.last == [.int64(2049)])
    #expect(table.truncated)

    let exact = QueryBudget(maxRows: 2048, maxBytes: 32_000, timeoutSeconds: 5)
    let full = try await engine.query("SELECT range FROM range(2048)", budget: exact)
    #expect(full.returnedRows == 2048)
    #expect(!full.truncated)
    await engine.close()
  }

  @Test func byteBudgetStopsBeforePartialRow() async throws {
    let engine = try ArisooEngine()
    let budget = QueryBudget(maxRows: 20, maxBytes: 128, timeoutSeconds: 5)
    let table = try await engine.query(
      "SELECT repeat('é', 15) AS value FROM range(10000)", budget: budget
    )
    #expect(table.rows.count == 4)
    #expect(table.estimatedBytes == 124)
    #expect(table.truncated)

    let oversized = try await engine.query("SELECT repeat('x', 129)", budget: budget)
    #expect(oversized.rows.isEmpty)
    #expect(oversized.estimatedBytes == 0)
    #expect(oversized.truncated)
    await engine.close()
  }

  @Test func timeoutInterruptsAndReleasesConnection() async throws {
    let engine = try ArisooEngine(config: .init(threads: 1))
    let budget = QueryBudget(maxRows: 1, maxBytes: 128, timeoutSeconds: 0.1)
    await #expect(throws: ArisooError.timeout("DuckDB statement exceeded 0.1 seconds.")) {
      try await engine.query(
        "SELECT sum(a.i * b.i) FROM range(1000000) a(i) CROSS JOIN range(1000000) b(i)",
        budget: budget
      )
    }
    let recovered = try await engine.query("SELECT 1")
    #expect(recovered.rows == [[.int64(1)]])
    await engine.close()
  }

  @Test func blocksExternalAccessAfterStartup() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let csv = root.appending(path: "allowed.csv")
    try "value\n7\n".write(to: csv, atomically: false, encoding: .utf8)

    let engine = try ArisooEngine(config: .init(
      poolSize: 2,
      attachStatements: ["ATTACH ':memory:' AS startup_catalog"],
      sandboxExternalAccess: true,
      allowedPaths: [csv.path]
    ))
    let catalog = try await engine.query("""
      SELECT database_name FROM duckdb_databases() WHERE database_name = 'startup_catalog'
      """)
    #expect(catalog.rows == [[.string("startup_catalog")]])
    let allowed = try await engine.query("""
      SELECT value FROM read_csv(\(ArisooEngine.sqlSingleQuoted(csv.path)))
      """)
    #expect(allowed.rows == [[.int64(7)]])
    do {
      _ = try await engine.query("SELECT * FROM read_csv('/etc/hosts')")
      Issue.record("The sandbox allowed an unauthorized external file.")
    } catch ArisooError.databaseError(let message) {
      #expect(message.contains("disabled by configuration"))
    }
    await #expect(throws: ArisooError.self) {
      try await engine.execute("SET enable_external_access = true")
    }
    await engine.close()
  }

  @Test func sessionStartupAndClose() async throws {
    let engine = try ArisooEngine(config: .init(
      poolSize: 2,
      attachStatements: [
        "ATTACH ':memory:' AS startup_catalog",
        "USE startup_catalog",
        "CREATE TEMP VIEW sample AS SELECT 7 AS value",
        "SET TimeZone = 'UTC'",
      ]
    ))
    let results = try await withThrowingTaskGroup(of: QueryTable.self) { group in
      for _ in 0..<4 {
        group.addTask {
          try await engine.query("""
            SELECT current_database(), current_setting('TimeZone'), value FROM sample
            """)
        }
      }
      var results: [QueryTable] = []
      for try await result in group { results.append(result) }
      return results
    }
    #expect(results.count == 4)
    #expect(results.allSatisfy {
      $0.rows == [[.string("startup_catalog"), .string("UTC"), .int64(7)]]
    })
    await engine.close()
    await #expect(throws: ArisooError.self) { try await engine.query("SELECT 1") }
  }

  @Test func generatesDuckLakeSQLAndQuotes() throws {
    #expect(ArisooEngine.sqlSingleQuoted("O'Reilly") == "'O''Reilly'")
    #expect(ArisooEngine.sqlIdentifier("a\"b") == "\"a\"\"b\"")
    let local = LakeConfig(
      alias: "local\"lake", catalogDSN: "a'b.ducklake", dataPath: "data", automaticMigration: true
    )
    let statements = try DuckLakeManager.attachStatements(
      for: local, secretProvider: nil, readOnly: true
    )
    #expect(statements == [
      "LOAD ducklake",
      """
      ATTACH 'ducklake:a''b.ducklake' AS "local""lake" \
      (DATA_PATH 'data', DATA_INLINING_ROW_LIMIT 2000, READ_ONLY, AUTOMATIC_MIGRATION true)
      """,
      "USE \"local\"\"lake\"",
      "SET TimeZone = 'UTC'",
    ])

    for dsn in ["postgres:dbname=mydb", "ducklake:postgres:dbname=mydb"] {
      let pg = LakeConfig(alias: "pg", catalogDSN: dsn, passwordSecret: "PGPASSWORD")
      let startup = try DuckLakeManager.attachStatements(for: pg, secretProvider: TestSecrets())
      #expect(startup[0...1] == ["LOAD ducklake", "LOAD postgres"])
      #expect(startup[2].contains("TEMPORARY SECRET \"arisoo_pg_pg\""))
      #expect(startup[2].contains("PASSWORD 'example''secret'"))
      #expect(startup[3].contains("ATTACH 'ducklake:postgres:dbname=mydb'"))
      #expect(startup[3].contains("META_SECRET 'arisoo_pg_pg'"))
      #expect(!startup[3].contains("example"))
    }
    let defaults = try DuckLakeManager.attachStatements(
      for: LakeConfig(catalogDSN: "postgres:dbname=mydb"), secretProvider: TestSecrets()
    )
    #expect(defaults.contains { $0.contains("PASSWORD 'example''secret'") })

    let iceberg = LakeConfig(
      engine: .iceberg,
      alias: "ice",
      catalogDSN: "iceberg:https://rest.example.org/v1",
      passwordSecret: "ICEBERG_TOKEN"
    )
    let icebergSQL = try DuckLakeManager.attachStatements(
      for: iceberg, secretProvider: TestSecrets(), readOnly: true
    )
    #expect(icebergSQL[0] == "LOAD iceberg")
    #expect(icebergSQL[1].contains("TYPE iceberg, TOKEN"))
    #expect(icebergSQL[2].contains("ATTACH 'https://rest.example.org/v1' AS \"ice\""))
    #expect(icebergSQL[2].contains("TYPE iceberg"))
    #expect(icebergSQL[2].contains("READ_ONLY"))

    let duckdb = LakeConfig(engine: .duckdb, alias: "local_db", catalogDSN: "sample.duckdb")
    let duckdbSQL = try DuckLakeManager.attachStatements(
      for: duckdb, secretProvider: nil, readOnly: true
    )
    #expect(duckdbSQL == [
      "ATTACH 'sample.duckdb' AS \"local_db\" (READ_ONLY)",
      "USE \"local_db\"",
      "SET TimeZone = 'UTC'",
    ])
  }

  @Test func federationAndTenantSQL() throws {
    let sources: [FederationSource] = [
      .init(name: "pg-source", kind: .postgres, uri: "dbname=test", passwordSecret: "PGPASSWORD"),
      .init(name: "sqlite", kind: .sqlite, uri: "events.db"),
      .init(name: "ducklake", kind: .ducklake, uri: "events.ducklake"),
      .init(name: "parquet", kind: .parquet, uri: "events.parquet"),
      .init(name: "iceberg-src", kind: .iceberg, uri: "https://rest.example.org/iceberg"),
      .init(name: "clickhouse", kind: .clickhouse, uri: "http://localhost"),
    ]
    let statements = try DuckLakeManager.federationAttachStatements(
      for: sources, secretProvider: TestSecrets()
    )
    #expect(statements.contains {
      $0.contains("TYPE postgres, READ_ONLY, SECRET 'arisoo_pg_pg-source'")
    })
    #expect(statements.contains { $0.contains("TYPE sqlite, READ_ONLY") })
    #expect(statements.contains { $0.contains("ATTACH 'ducklake:events.ducklake'") })
    #expect(statements.contains { $0.hasPrefix("CREATE TEMP VIEW \"parquet\"") })
    #expect(statements.contains { $0.contains("TYPE iceberg, READ_ONLY") })
    #expect(statements.last?.hasPrefix("--") == true)

    let tenant = TenantConfig(id: "alpha", catalogDSN: "tenant.ducklake", dataPath: "tenant-data")
    let startup = try DuckLakeManager.tenantAttachStatements(
      shared: LakeConfig(alias: "shared"), tenant: tenant, secretProvider: nil
    )
    let attaches = startup.filter { $0.hasPrefix("ATTACH") }
    #expect(attaches.count == 2)
    #expect(attaches.first?.contains("READ_ONLY") == true)
    #expect(attaches.last?.contains("READ_ONLY") == false)
    #expect(startup.last == "USE \"lake_alpha\"")
  }

  @Test func suppressesSensitiveStartupErrors() throws {
    do {
      _ = try ArisooEngine(config: .init(
        attachStatements: ["CREATE SECRET test (TYPE nonexistent, PASSWORD 'example-secret')"]
      ))
      Issue.record("An invalid secret was accepted.")
    } catch {
      let msg = String(describing: error)
      #expect(!msg.contains("example-secret"))
      #expect(msg.contains("DuckDB startup statement 1 failed."))
      #expect(msg.lowercased().contains("secret") || msg.lowercased().contains("nonexistent"))
    }
  }

  @Test func sanitizerRedactsCredentialsWhilePreservingDiagnostics() throws {
    let raw = """
      Catalog Error: Table with name rag_document_chunk does not exist!
      LINE 1: SELECT * FROM docs.rag_document_chunk
      Connection postgres://homelab:s3cr3tPass@127.0.0.1:5433/db failed with password=foo_bar secret='my_secret' token="tok123" PGPASSWORD=envpw
      CREATE SECRET x (TYPE postgres, PASSWORD 'duck''pw', USER 'homelab')
      """
    let clean = DuckDBErrorSanitizer.sanitize(raw, additionalSecrets: ["duck'pw"])
    #expect(clean.contains("Catalog Error: Table with name rag_document_chunk does not exist!"))
    #expect(clean.contains("LINE 1: SELECT * FROM docs.rag_document_chunk"))
    #expect(clean.contains("postgres://homelab:[REDACTED]@127.0.0.1:5433/db"))
    #expect(clean.contains("USER 'homelab'"))
    #expect(!clean.contains("s3cr3tPass"))
    #expect(!clean.contains("foo_bar"))
    #expect(!clean.contains("my_secret"))
    #expect(!clean.contains("tok123"))
    #expect(!clean.contains("envpw"))
    #expect(!clean.contains("duck''pw"))
    #expect(!clean.contains("duck'pw"))
  }

  @Test func diagnosticsRemainActionableWhenPostgresSecretConfigured() async throws {
    let engine = try ArisooEngine(config: .init(
      attachStatements: ["CREATE OR REPLACE TEMPORARY SECRET arisoo_pg_test (TYPE postgres, PASSWORD 'top-secret-value')"]
    ))
    defer { Task { await engine.close() } }
    do {
      _ = try await engine.query("SELECT * FROM docs.nonexistent_table_check LIMIT 10")
      Issue.record("Expected Catalog Error for missing table.")
    } catch ArisooError.databaseError(let message) {
      #expect(message.contains("Catalog Error") || message.contains("does not exist"))
      #expect(!message.contains("top-secret-value"))
    }
  }

  @Test(.enabled(if: try duckLakeIsInstalled()))
  func localDuckLakeMaintenanceAndBackup() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let live = try makeLake(alias: "live", root: root)
    let restored = try makeLake(alias: "restored", root: root)
    try await live.execute("CREATE TABLE live.main.events AS SELECT 1 AS row_data, 42 AS value")
    try await restored.execute("""
      CREATE TABLE restored.main.events AS SELECT 1 AS row_data, 42 AS value
      """)
    try await live.execute("DROP TABLE live.main.events")
    let version: Int64 = 1
    let match = try await DuckLakeManager.verifyBackupRowHashes(
      liveEngine: live, liveAlias: "live", restoredEngine: restored, restoredAlias: "restored",
      snapshotVersion: version
    )
    #expect(match.matches)
    #expect(match.tables.first?.live?.rowCount == 1)

    let different = try makeLake(alias: "different", root: root)
    try await different.execute("""
      CREATE TABLE different.main.events AS SELECT 1 AS row_data, 43 AS value
      """)
    let mismatch = try await DuckLakeManager.verifyBackupRowHashes(
      liveEngine: live, liveAlias: "live", restoredEngine: different, restoredAlias: "different",
      snapshotVersion: version
    )
    #expect(!mismatch.matches)
    #expect(mismatch.tables.first?.matches == false)

    let maintenance = try await DuckLakeManager.runMaintenance(engine: restored, alias: "restored")
    #expect(maintenance.completedSteps == [
      .flushInlinedData, .rewriteDataFiles, .mergeAdjacentFiles, .expireSnapshots, .cleanupOldFiles,
    ])
    let data = try await restored.query("SELECT value FROM restored.main.events")
    #expect(data.rows == [[.int64(42)]])
    await live.close()
    await restored.close()
    await different.close()
  }

  @Test func reportsDuckDBVersion() async throws {
    let engine = try ArisooEngine()
    let version = try await engine.query("SELECT version()")
    let cell = try #require(version.rows.first?.first)
    #expect(cell.textRepresentation.first == "v")
    #expect(cell.textRepresentation.split(separator: ".").count >= 3)
    await engine.close()
  }

  private func makeLake(alias: String, root: URL) throws -> ArisooEngine {
    let lake = LakeConfig(
      alias: alias,
      catalogDSN: root.appending(path: "\(alias).ducklake").path,
      dataPath: root.appending(path: "\(alias)-data").path
    )
    return try ArisooEngine(config: .init(
      attachStatements: DuckLakeManager.attachStatements(for: lake, secretProvider: nil)
    ))
  }

  @Test func applyRetentionDeletesExpiredRowsAndValidatesInput() async throws {
    let dir = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let dbURL = dir.appending(path: "ret.duckdb")
    let lake = LakeConfig(engine: .duckdb, alias: "lake", catalogDSN: dbURL.path, dataPath: dir.path)
    let engine = try ArisooEngine(config: .init(
      poolSize: 1,
      attachStatements: DuckLakeManager.attachStatements(for: lake, secretProvider: nil)
    ))
    do {
      try await engine.execute("CREATE SCHEMA lake.raw")
      try await engine.execute("""
        CREATE TABLE lake.raw.events AS
        SELECT current_date - INTERVAL '45 DAYS' AS day, 1 AS id
        UNION ALL
        SELECT current_date - INTERVAL '5 DAYS' AS day, 2 AS id
        """)
      let results = try await DuckLakeManager.applyRetention(
        engine: engine,
        alias: "lake",
        policies: [RetentionPolicy(table: "raw.events", timeColumn: "day", keepDays: 30)]
      )
      #expect(results == [RetentionResult(table: "raw.events", keepDays: 30, deletedRows: 1)])
      let remaining = try await engine.query("SELECT count(*)::BIGINT FROM lake.raw.events")
      #expect(remaining.rows.first == [.int64(1)])
      await #expect(throws: ArisooError.self) {
        _ = try await DuckLakeManager.applyRetention(
          engine: engine,
          alias: "lake",
          policies: [RetentionPolicy(table: "raw.events", timeColumn: "day", keepDays: 30, whereClause: "1=1; DROP TABLE x")]
        )
      }
      await engine.close()
    } catch {
      await engine.close()
      throw error
    }
  }

  @Test
  func postgresSecretPropagatesNonSecretNotFoundErrors() {
    let pg = LakeConfig(alias: "pg", catalogDSN: "postgres:dbname=mydb", passwordSecret: "LOCKED")
    let expected = ArisooError.executionFailed(
      "Keychain interaction not allowed (OSStatus -25308)."
    )
    #expect(throws: expected) {
      try DuckLakeManager.attachStatements(for: pg, secretProvider: FailingSecrets(error: expected))
    }
  }

  private func makeTemporaryDirectory() throws -> URL {
    let base = ProcessInfo.processInfo.environment["ARISOO_ENGINE_TEST_ROOT"]
      .map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.temporaryDirectory
    let root = base.appending(path: "arisoo-engine-\(UUID())", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
  }
}

private func duckLakeIsInstalled() throws -> Bool {
  let connection = try DuckDBDatabase().connect()
  let result = try connection.query("""
    SELECT installed FROM duckdb_extensions() WHERE extension_name = 'ducklake'
    """)
  return result.rows.first == [.bool(true)]
}

private struct TestSecrets: SecretProvider {
  func secret(named key: String) throws -> String? {
    switch key {
    case "PGPASSWORD": "example'secret"
    case "ICEBERG_TOKEN": "iceberg'token"
    default: nil
    }
  }
}

private struct FailingSecrets: SecretProvider {
  let error: ArisooError

  func secret(named key: String) throws -> String? {
    throw error
  }
}
