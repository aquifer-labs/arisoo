import Foundation
import Testing

import ArisooCore
import ArisooSQL

struct ArisooSQLTests {
  @Test(arguments: ModelKind.allCases)
  func parsesAndRoundTripsNativeModel(_ kind: ModelKind) throws {
    let source = """
      -- @model(
      --   name: fin.cashflow, kind: \(kind.rawValue), scope: alice,
      --   cron: "*/15 * * * *", time_column: day, lookback_days: 2, -- previous days
      --   seed_path: "../seeds/cash,flow.csv", grain: [day, "entity"],
      --   audits: [not_null, "rule: amount"], freshness_max_age_minutes: 60,
      --   depends_on: [raw.entries, ref.accounts],
      --   doc: "Commas, parentheses (and ""quotes"")"
      -- )

      -- Explain the statement.
      SELECT * FROM raw.entries;
      """
    let path = "/project/models/cashflow.sql"
    let model = try SQLModelParser.parseModel(source, sourcePath: path)
    #expect(model.name == "fin.cashflow")
    #expect(model.kind == kind)
    #expect(model.scope == .tenant("alice"))
    #expect(model.cron == "*/15 * * * *")
    #expect(model.timeColumn == "day")
    #expect(model.lookbackDays == 2)
    #expect(model.seedPath == "../seeds/cash,flow.csv")
    #expect(model.grain == ["day", "entity"])
    #expect(model.audits == ["not_null", "rule: amount"])
    #expect(model.freshnessMaxAgeMinutes == 60)
    #expect(model.dependencies == ["raw.entries", "ref.accounts"])
    #expect(model.doc == "Commas, parentheses (and \"quotes\")")
    #expect(model.sqlBody == "-- Explain the statement.\nSELECT * FROM raw.entries;")
    let formatted = SQLModelParser.formatModelFile(model)
    #expect(try SQLModelParser.parseModel(formatted, sourcePath: path) == model)
  }

  @Test func parsesAndRoundTripsNativeAudit() throws {
    let audit = try SQLModelParser.parseAudit("""
      /* Audit rationale before the metadata.
         Preserve the full annotation. */
      -- @audit(name: positive_amount, model: fin.entries, doc: 'It isn''t zero, ever.')
      SELECT id FROM {{this_model}} WHERE amount <= 0
      """)
    #expect(audit.name == "positive_amount")
    #expect(audit.modelName == "fin.entries")
    #expect(audit.doc == "It isn't zero, ever.")
    #expect(audit.sqlBody.hasPrefix("/* Audit rationale"))
    #expect(try SQLModelParser.parseAudit(SQLModelParser.formatAuditFile(audit)) == audit)
  }

  @Test func loadsNestedNativeFiles() throws {
    try withTemporaryDirectory { directory in
      try write("-- @model(name: a.z, kind: table)\nSELECT 1", to: "z.sql", under: directory)
      try write("-- @model(name: a.a, kind: view)\nSELECT 1", to: "deep/a.sql", under: directory)
      try write("-- @audit(name: no_rows)\nSELECT 1 WHERE FALSE", to: "deep/audit.sql",
                under: directory)
      try write("SELECT 1", to: "other.sql", under: directory)
      #expect(try SQLModelParser.loadModels(from: directory).map(\.name) == ["a.a", "a.z"])
      #expect(try SQLModelParser.loadAudits(from: directory.path).map(\.name) == ["no_rows"])
    }
  }

  @Test func rejectsInvalidNativeMetadata() {
    #expect(throws: ArisooError.self) {
      try SQLModelParser.parseModel("-- @model(name: a.b, kind: missing)\nSELECT 1")
    }
    #expect(throws: ArisooError.self) {
      try SQLModelParser.parseModel("-- @model(name: a.b, name: a.c, kind: view)\nSELECT 1")
    }
    #expect(throws: ArisooError.self) {
      try SQLModelParser.parseModel("-- @model(name: a.b, kind: view, grain: nope)\nSELECT 1")
    }
  }

  @Test func importsSQLMeshViewAndFull() throws {
    let view = try SQLMeshImporter.importModel("""
      -- The customer's comment before the declaration.
      MODEL (
        name stg.sensors__documents_latest,
        kind VIEW,
        -- Keep the most recent document.
        description 'Latest update, including the ''first loaded'' timestamp.',
        grain (endpoint, id),
        audits (valid_document)
      ); -- Explain the view.
      SELECT id, '@start_ds' AS literal FROM ducklake.raw.sensors__documents
      """)
    #expect(view.kind == .view)
    #expect(view.grain == ["endpoint", "id"])
    #expect(view.audits == ["valid_document"])
    #expect(view.doc == "Latest update, including the 'first loaded' timestamp.")
    #expect(view.sqlBody.contains("-- The customer's comment"))
    #expect(view.sqlBody.contains("-- Keep the most recent document."))
    #expect(view.sqlBody.contains("-- Explain the view."))
    #expect(view.sqlBody.contains("'@start_ds'"))
    let full = try SQLMeshImporter.importModel("MODEL (name fin.all_rows, kind FULL); SELECT 1")
    #expect(full.kind == .table)
  }

  @Test func importsSQLMeshSeedPathsAndColumns() throws {
    let file = """
      MODEL (
        name ref.freshness_expectations,
        kind SEED (path '../../seeds/freshness_expectations.csv'),
        columns (source VARCHAR, job VARCHAR, max_age_minutes INTEGER, cap DECIMAL(12, 2)),
        description 'Expected refresh rates.'
      );
      -- Add a row here when onboarding a source.
      """
    let seed = try SQLMeshImporter.importModel(
      file, sourcePath: "/mesh/models/ref/freshness_expectations.sql")
    #expect(seed.kind == .seed)
    #expect(seed.seedPath == "/mesh/seeds/freshness_expectations.csv")
    #expect(seed.seedColumns == [
      ColumnMeta(name: "source", type: "VARCHAR"), ColumnMeta(name: "job", type: "VARCHAR"),
      ColumnMeta(name: "max_age_minutes", type: "INTEGER"),
      ColumnMeta(name: "cap", type: "DECIMAL(12, 2)"),
    ])
    #expect(seed.sqlBody == "-- Add a row here when onboarding a source.")
    #expect(try SQLModelParser.parseModel(SQLModelParser.formatModelFile(seed),
                                         sourcePath: seed.sourcePath) == seed)
    let rooted = try SQLMeshImporter.importModel(
      "MODEL (name ref.r, kind SEED (path '$root/seeds/r.csv', columns (id INT)));",
      sqlmeshRoot: "/mesh")
    #expect(rooted.seedPath == "/mesh/seeds/r.csv")
    #expect(rooted.seedColumns == [ColumnMeta(name: "id", type: "INT")])
  }

  @Test func importsSQLMeshIncrementalAndAudit() throws {
    let model = try SQLMeshImporter.importModel("""
      MODEL (
        name mart.proxy_daily_tags,
        kind INCREMENTAL_BY_TIME_RANGE (
          time_column day,
          -- Reprocess delayed rows; @start_ds is documented here.
          lookback 2,
          batch_size 31
        ),
        cron '@daily',
        start '2026-07-26',
        grains (day, tag)
      );
      SELECT day, tag FROM raw.proxy
      WHERE day BETWEEN @start_ds AND @end_ds
      """)
    #expect(model.kind == .incremental)
    #expect(model.timeColumn == "day")
    #expect(model.lookbackDays == 2)
    #expect(model.cron == "@daily")
    #expect(model.grain == ["day", "tag"])
    #expect(model.sqlBody.contains("-- Reprocess delayed rows; @start_ds is documented here."))
    #expect(model.sqlBody.contains("WHERE day BETWEEN {{start_ds}} AND {{end_ds}}"))

    let audit = try SQLMeshImporter.importAudit("""
      AUDIT (name positive_expense_is_refund, description 'Watch expense signs.');
      -- The underlying assertion checks refunds.
      SELECT id FROM @this_model WHERE amount > 0 AND NOT is_refund
      """)
    #expect(audit.name == "positive_expense_is_refund")
    #expect(audit.doc == "Watch expense signs.")
    #expect(audit.sqlBody == """
      -- The underlying assertion checks refunds.
      SELECT id FROM {{this_model}} WHERE amount > 0 AND NOT is_refund
      """)
  }

  @Test func importsDirectoryAndMaterializesParameterizedAuditDefinitions() throws {
    try withTemporaryDirectory { directory in
      try write("""
        MODEL (
          name fin.transactions,
          kind VIEW,
          audits (
            unique_values(columns := (id)),
            not_null(columns := (id, kind)),
            accepted_values(column := kind, is_in := ('income', 'expense', 'transfer')),
            positive_expense_is_refund
          )
        );
        SELECT * FROM stg.transactions
        """, to: "source/models/fin/transactions.sql", under: directory)
      try write("""
        AUDIT (name positive_expense_is_refund);
        SELECT id FROM @this_model WHERE amount > 0 AND NOT is_refund
        """, to: "source/audits/finance/refund.sql", under: directory)
      let destination = directory.appendingPathComponent("destination")
      let report = try SQLMeshImporter.importDirectory(
        from: directory.appendingPathComponent("source").path, to: destination.path)
      #expect(report.modelsImported == 1)
      #expect(report.auditsImported == 4)
      let models = try SQLModelParser.loadModels(from: destination.appendingPathComponent("models"))
      let audits = try SQLModelParser.loadAudits(from: destination.appendingPathComponent("audits"))
      let model = try #require(models.first)
      #expect(Set(model.audits) == Set(audits.map(\.name)))
      #expect(audits.filter { $0.modelName == model.name }.count == 3)
      #expect(audits.contains { $0.sqlBody.contains("NOT IN ('income', 'expense', 'transfer')") })
      #expect(audits.allSatisfy { $0.sqlBody.contains("{{this_model}}") })
    }
  }

  @Test func extractsRelationsAndBuildsDeterministicLineage() throws {
    let sql = """
      -- FROM ignored.line
      WITH cte(id) AS (SELECT id FROM "raw"."events"),
           other AS (SELECT id FROM cte JOIN ref.ids USING (id))
      SELECT 'FROM ignored.literal''s', $$JOIN ignored.dollar$$, other.id
      FROM other, ref.currencies AS c
      /* JOIN ignored.block /* FROM ignored.nested */ */
      LEFT JOIN warehouse.stg.session USING (id)
      WHERE EXISTS (SELECT 1 FROM raw.nested)
      """
    #expect(LineageGraph.extractReferences(from: sql)
      == ["raw.events", "raw.nested", "ref.currencies", "ref.ids", "warehouse.stg.session"])
    let source = ModelSpec(name: "raw.events", kind: .seed)
    let stage = ModelSpec(name: "stg.session", kind: .view, sqlBody: "SELECT * FROM raw.events")
    let final = ModelSpec(name: "mart.final", kind: .table, sqlBody: sql)
    let graph = try LineageGraph(models: [final, stage, source])
    #expect(try graph.topologicalOrder().map(\.name) == [source.name, stage.name, final.name])
    #expect(try LineageGraph(models: [source, stage, final]).topologicalOrder()
      == graph.topologicalOrder())
    #expect(graph.upstream(of: final.name)
      == ["raw.events", "raw.nested", "ref.currencies", "ref.ids", "stg.session"])
    #expect(graph.downstream(of: source.name) == ["mart.final", "stg.session"])
    #expect(graph.lineage(for: source.name, direction: .downstream) == [
      "raw.events": ["mart.final", "stg.session"], "stg.session": ["mart.final"], "mart.final": [],
    ])
    #expect(graph.lineage(for: final.name, direction: .upstream)["raw.nested"] == ["mart.final"])
  }

  @Test func detectsCyclesIncludingDeclaredDependencies() throws {
    let a = ModelSpec(name: "app.a", kind: .view, sqlBody: "SELECT * FROM app.b")
    let b = ModelSpec(name: "app.b", kind: .view, sqlBody: "SELECT 1", dependencies: ["APP.A"])
    let graph = try LineageGraph(models: [a, b])
    #expect(throws: ArisooError.invalidConfig("Model dependency cycle blocks: app.a, app.b.")) {
      try graph.topologicalOrder()
    }
  }

  @Test func appliesModelsInOrderWithTransactionalWindowAndAuditFindings() async throws {
    let increment = ModelSpec(
      name: "mart.daily", kind: .incremental,
      sqlBody: "SELECT * FROM mart.events WHERE day BETWEEN {{start_ds}} AND {{end_ds}};",
      timeColumn: "day", audits: ["no_gaps"])
    let view = ModelSpec(
      name: "mart.events", kind: .view, sqlBody: "SELECT * FROM ref.events")
    let table = ModelSpec(name: "ref.events", kind: .table, sqlBody: "SELECT CURRENT_DATE AS day")
    let pass = AuditSpec(name: "no_gaps", sqlBody: "SELECT * FROM {{this_model}} WHERE FALSE")
    let fail = AuditSpec(
      name: "valid_date", modelName: increment.name, sqlBody: "SELECT day FROM {{this_model}}")
    let executor = RecordingExecutor { sql, budget in
      #expect(sql.contains("FROM \"lake_a\".\"mart\".\"daily\""))
      #expect(budget.maxRows == 5)
      return sql.contains("WHERE FALSE") ? result() : result([[.int64(12), .string("2026-07-26")]])
    }
    let outcomes = try await ModelRunner.apply(
      models: [increment, view, table], audits: [fail, pass], executor: executor,
      catalogPrefix: "lake_a", startDS: "2026-07-26", endDS: "2026-07-27")
    #expect(outcomes.map(\.model) == ["ref.events", "mart.events", "mart.daily"])
    #expect(outcomes.map(\.status) == ["succeeded", "succeeded", "failed"])
    let auditResults = try #require(outcomes.last).auditResults
    #expect(auditResults.map(\.passed) == [true, false])
    #expect(auditResults.map(\.failingRowCount) == [0, 12])
    #expect(auditResults[1].sampleRows == [[.string("2026-07-26")]])

    let commands = await executor.commands
    try #require(commands.count == 8)
    #expect(commands[0] == .execute("CREATE SCHEMA IF NOT EXISTS \"lake_a\".\"ref\""))
    #expect(commands[1] == .execute("""
      CREATE OR REPLACE TABLE "lake_a"."ref"."events" AS
      SELECT CURRENT_DATE AS day
      """))
    #expect(commands[2] == .execute("CREATE SCHEMA IF NOT EXISTS \"lake_a\".\"mart\""))
    #expect(commands[3] == .execute("""
      CREATE OR REPLACE VIEW "lake_a"."mart"."events" AS
      SELECT * FROM ref.events
      """))
    #expect(commands[4] == .execute("CREATE SCHEMA IF NOT EXISTS \"lake_a\".\"ops\""))
    guard case .execute(let batch) = commands[5] else {
      Issue.record("Expected an incremental transaction.")
      return
    }
    #expect(batch == """
      BEGIN TRANSACTION;
      CREATE TABLE IF NOT EXISTS "lake_a"."ops"."arisoo_watermarks" (
        model VARCHAR NOT NULL, start_ds DATE NOT NULL, end_ds DATE NOT NULL,
        updated_at TIMESTAMPTZ NOT NULL
      );
      CREATE TABLE IF NOT EXISTS "lake_a"."mart"."daily" AS
      SELECT * FROM (
      SELECT * FROM mart.events WHERE day BETWEEN '2026-07-26' AND '2026-07-27'
      ) AS initial_model WHERE 1=0;
      DELETE FROM "lake_a"."mart"."daily"
      WHERE "day" >= DATE '2026-07-26' AND "day" < DATE '2026-07-27' + INTERVAL 1 DAY;
      INSERT INTO "lake_a"."mart"."daily"
      SELECT * FROM mart.events WHERE day BETWEEN '2026-07-26' AND '2026-07-27'
      ;
      INSERT INTO "lake_a"."ops"."arisoo_watermarks" (model, start_ds, end_ds, updated_at)
      VALUES ('mart.daily', DATE '2026-07-26', DATE '2026-07-27', CURRENT_TIMESTAMP);
      COMMIT;
      """)
    #expect(commands.suffix(2).allSatisfy { $0.isQuery })
  }

  @Test func resolvesRelativeTypedSeedAndAppliesOnlySelectedModels() async throws {
    let seed = ModelSpec(
      name: "ref.events", kind: .seed, sourcePath: "/project/models/ref/events.sql",
      seedPath: "../../seeds/a'b.csv", seedColumns: [ColumnMeta(name: "day", type: "DATE")])
    let view = ModelSpec(name: "mart.view", kind: .view, sqlBody: "SELECT * FROM ref.events")
    let executor = RecordingExecutor()
    let outcomes = try await ModelRunner.apply(
      models: [view, seed], audits: [], executor: executor, onlyModels: ["REF.EVENTS"])
    #expect(outcomes.map(\.model) == ["ref.events"])
    #expect(await executor.commands == [
      .execute("CREATE SCHEMA IF NOT EXISTS \"ref\""),
      .execute("""
        CREATE OR REPLACE TABLE "ref"."events" AS
        SELECT * FROM read_csv_auto('/project/seeds/a''b.csv', columns = {'day': 'DATE'})
        """),
    ])
  }

  @Test func explainsModelsWithoutMutatingAndExpandsDates() async throws {
    let input = ModelSpec(name: "raw.input", kind: .view, sqlBody: "SELECT 1 AS day")
    let table = ModelSpec(name: "stg.table", kind: .table, sqlBody: "SELECT * FROM raw.input;")
    let range = ModelSpec(
      name: "mart.daily", kind: .incremental,
      sqlBody: "SELECT * FROM stg.table WHERE day BETWEEN {{start_ds}} AND {{end_ds}}",
      timeColumn: "day", lookbackDays: 2)
    let executor = RecordingExecutor { sql, _ in
      #expect(sql.hasPrefix("EXPLAIN SELECT "))
      #expect(!sql.contains("{{"))
      #expect(!["CREATE", "INSERT", "DELETE"].contains { sql.contains($0) })
      return result([[.string("physical_plan"), .string("projection")]])
    }
    let plan = try await ModelRunner.plan(models: [range, table, input], executor: executor)
    #expect(plan == [
      "EXPLAIN raw.input (view)", "projection",
      "EXPLAIN stg.table (table)", "projection",
      "EXPLAIN mart.daily (incremental)", "projection",
    ])
    #expect(await executor.commands.count == 3)
    #expect(await executor.commands.allSatisfy(\.isQuery))
  }

  @Test func defaultsIncrementalLookbackRelativeToRequestedEnd() async throws {
    let model = ModelSpec(
      name: "mart.days", kind: .incremental, sqlBody: "SELECT DATE {{start_ds}} AS day",
      timeColumn: "day", lookbackDays: 2)
    let executor = RecordingExecutor()
    _ = try await ModelRunner.apply(
      models: [model], audits: [], executor: executor, endDS: "2024-03-01")
    let commands = await executor.commands
    guard case .execute(let batch) = commands.last else {
      Issue.record("Expected an incremental transaction.")
      return
    }
    #expect(batch.contains("SELECT DATE '2024-02-28' AS day"))
    #expect(batch.contains("DATE '2024-03-01' + INTERVAL 1 DAY"))
  }

  @Test func previewsAuditsAgainstProposedRowsWithoutDDL() async throws {
    let model = ModelSpec(name: "fin.proposed", kind: .table, sqlBody: "SELECT -1 AS amount")
    let audit = AuditSpec(
      name: "negative", modelName: model.name,
      sqlBody: "SELECT amount FROM {{this_model}} WHERE amount < 0;")
    let executor = RecordingExecutor { sql, _ in
      if sql.hasPrefix("EXPLAIN") { return result() }
      #expect(sql.contains("WITH __arisoo_proposed AS (\nSELECT -1 AS amount"))
      #expect(sql.contains("FROM __arisoo_proposed WHERE amount < 0"))
      return result([[.int64(1), .int64(-1)]])
    }
    let report = try await ModelRunner.proposeModel(
      model: model, audits: [audit], existingModels: [], executor: executor)
    #expect(report.model == model.name)
    #expect(report.auditResults.first?.passed == false)
    #expect(report.auditResults.first?.sampleRows == [[.integer(-1)]])
    #expect(await executor.commands.allSatisfy(\.isQuery))
  }

  @Test func rejectsMultiStatementQueriesBeforeExecution() async {
    let model = ModelSpec(name: "app.x", kind: .table, sqlBody: "SELECT 1; DELETE FROM app.y;")
    let executor = RecordingExecutor()
    await #expect(throws: ArisooError.self) {
      try await ModelRunner.plan(models: [model], executor: executor)
    }
    await #expect(throws: ArisooError.self) {
      try await ModelRunner.proposeModel(
        model: model, audits: [], existingModels: [], executor: executor)
    }
    #expect(await executor.commands.isEmpty)
  }

  @Test func sortsFreshnessUsingModelThresholdsAndExpectationMeasurements() async throws {
    let models = [
      ModelSpec(name: "app.recent", kind: .table, timeColumn: "ts", freshnessMaxAgeMinutes: 60),
      ModelSpec(name: "app.old", kind: .table, freshnessMaxAgeMinutes: 30),
    ]
    let executor = RecordingExecutor { sql, _ in
      if sql.contains("ops.data_freshness") {
        return result([
          [.string("app.old"), .string("2026-07-26T00:00:00Z"), .int64(60), .double(45),
           .bool(false)],
          [.string("raw.missing"), .null, .int64(45), .null, .bool(true)],
        ], columns: ["source", "last_seen", "max_age_minutes", "age_minutes", "is_stale"])
      }
      #expect(sql.contains("MAX(CAST(\"ts\" AS TIMESTAMPTZ))"))
      #expect(sql.contains("FROM \"app\".\"recent\""))
      return result([[.string("2026-07-26T00:35:00Z"), .double(10)]])
    }
    let statuses = try await FreshnessChecker.check(
      models: models, executor: executor, expectationsQuery: "SELECT * FROM ops.data_freshness")
    #expect(statuses.map(\.model) == ["app.old", "raw.missing", "app.recent"])
    #expect(statuses.map(\.isStale) == [true, true, false])
    #expect(statuses.map(\.maxAgeMinutes) == [30, 45, 60])
  }

  @Test func fallsBackToRunWatermarksForExpectationOnlySources() async throws {
    let executor = RecordingExecutor { sql, _ in
      if sql.contains("ref.freshness_expectations") {
        return result([[.string("mart.daily"), .int64(120)]],
                      columns: ["source", "max_age_minutes"])
      }
      if sql.contains("information_schema.tables") { return result([[.int64(1)]]) }
      #expect(sql.contains("FROM \"lake_shared\".\"ops\".\"arisoo_watermarks\""))
      #expect(sql.contains("model = 'mart.daily'"))
      return result([[.string("2026-07-26T00:00:00Z"), .double(120)]])
    }
    let statuses = try await FreshnessChecker.check(
      models: [], executor: executor, expectationsQuery: "SELECT * FROM ref.freshness_expectations",
      catalogPrefix: "lake_shared")
    let status = try #require(statuses.first)
    #expect(status.ageMinutes == 120)
    #expect(!status.isStale)
  }

  @Test func compilesYQLNamedExpressionsDeclareWithoutAndRef() throws {
    let sql = """
      DECLARE $days AS INT = 7;
      DEFINE SUBQUERY $recent($src) AS
        SELECT * FROM $src WHERE age_days <= $days
      END DEFINE;
      $raw = SELECT id, age_days, secret FROM ref('stg.events');
      $clean = SELECT * WITHOUT (secret) FROM $recent($raw);
      SELECT * FROM $clean JOIN source('raw', 'lookup') USING (id)
      """
    let compiled = try ArisooSQLCompiler.compile(sql, params: ["days": "14"], catalogPrefix: "lake")
    #expect(compiled.sql.contains("WITH raw AS"))
    #expect(compiled.sql.contains("clean AS"))
    #expect(compiled.sql.contains("EXCLUDE (secret)"))
    #expect(compiled.sql.contains("age_days <= 14"))
    #expect(compiled.sql.contains("\"lake\".\"stg\".\"events\""))
    #expect(compiled.sql.contains("\"raw\".\"lookup\""))
    #expect(compiled.references == ["raw.lookup", "stg.events"])
    #expect(compiled.usedFeatures.contains("declare"))
    #expect(compiled.usedFeatures.contains("named_query"))
    #expect(compiled.usedFeatures.contains("without_exclude"))
    #expect(compiled.usedFeatures.contains("define_subquery"))
    #expect(compiled.usedFeatures.contains("ref"))
    #expect(compiled.usedFeatures.contains("source"))

    // Timestamp WITHOUT TIME ZONE must stay untouched.
    let ts = "SELECT CAST('2026-12-22 10:00:00' AS TIMESTAMP WITHOUT TIME ZONE)"
    let tsCompiled = try ArisooSQLCompiler.compile(ts)
    #expect(tsCompiled.sql == ts)
    #expect(tsCompiled.usedFeatures.isEmpty)

    // Plain DuckDB SQL passes through unchanged.
    let plain = "SELECT 1 AS a, 2 AS b"
    let plainCompiled = try ArisooSQLCompiler.compile(plain)
    #expect(plainCompiled.sql == plain)
    #expect(plainCompiled.usedFeatures.isEmpty)

    // LineageGraph picks up ref() and $named queries automatically.
    let refs = LineageGraph.extractReferences(from: """
      $base = SELECT * FROM ref('stg.orders');
      SELECT * FROM $base JOIN source('dim', 'users') USING (user_id)
      """)
    #expect(refs.contains("stg.orders"))
    #expect(refs.contains("dim.users"))
  }

  @Test func sparkStyleSessionDataFrameAndFloatMatrix() async throws {
    struct MetricRow: ArisooModel, Equatable {
      static let tableName = "ops.metrics"
      let host: String
      let value: Double
    }
    let executor = RecordingExecutor { sql, _ in
      if sql.hasPrefix("SELECT \"value\"") {
        return result([[.double(42.5)]], columns: ["value"])
      }
      return result([[.string("studio-node"), .double(42.5)]], columns: ["host", "value"])
    }
    let session = try ArisooSession.builder.engine(executor).catalog("lake").build()
    let df = session.table("fin.tx")
      .filter(col("amount") > 100 && col("category").isNotNull)
      .groupBy("category")
      .agg(.sum("amount", alias: "total"), .count())
      .orderBy("total", descending: true)
      .limit(10)
    let sql = try df.buildSQL()
    #expect(sql == """
      SELECT "category", SUM("amount") AS "total", COUNT(*) AS "count" \
      FROM "lake"."fin"."tx" \
      WHERE ("amount" > 100 AND "category" IS NOT NULL) \
      GROUP BY "category" ORDER BY "total" DESC LIMIT 10
      """)

    let excludedSQL = try session.table("raw.events").excluding("secret").buildSQL()
    #expect(excludedSQL == "SELECT * EXCLUDE (\"secret\") FROM \"lake\".\"raw\".\"events\"")

    let rows = try await session.table(MetricRow.self).collect(as: MetricRow.self)
    #expect(rows == [MetricRow(host: "studio-node", value: 42.5)])

    let matrix = try await session.table("ops.metrics").toFloatMatrix(columns: ["value"])
    #expect(matrix.rowCount == 1)
    #expect(matrix.columnCount == 1)
    #expect(matrix[0, 0] == 42.5)
    #expect(matrix.withUnsafeBufferPointer { $0.count == 1 && $0[0] == 42.5 })
  }

  @Test func transitionsViewToTableAndTableToViewAndFiltersSchemas() async throws {
    let stg = ModelSpec(name: "stg.events", kind: .table, sqlBody: "SELECT 1 AS id")
    let fin = ModelSpec(name: "fin.summary", kind: .view, sqlBody: "SELECT * FROM stg.events")
    let executor = RecordingExecutor(executeError: { sql in
      if sql.hasPrefix("CREATE OR REPLACE TABLE \"stg\".\"events\"") {
        throw ArisooError.executionFailed(
          "Catalog Error: Existing object events is of type View, trying to replace with type Table")
      }
      if sql.hasPrefix("CREATE OR REPLACE VIEW \"fin\".\"summary\"") {
        throw ArisooError.executionFailed(
          "Catalog Error: Existing object summary is of type Table, trying to replace with type View")
      }
    }, failOnce: true)

    let outcomes = try await ModelRunner.apply(
      models: [fin, stg], audits: [], executor: executor, onlySchemas: ["STG", "FIN"])
    #expect(outcomes.map(\.model) == ["stg.events", "fin.summary"])
    let commands = await executor.commands
    #expect(commands.contains(.execute("DROP VIEW IF EXISTS \"stg\".\"events\"")))
    #expect(commands.contains(.execute("DROP TABLE IF EXISTS \"fin\".\"summary\"")))

    let stgOnly = try await ModelRunner.apply(
      models: [fin, stg], audits: [], executor: RecordingExecutor(), onlySchemas: ["stg"])
    #expect(stgOnly.map(\.model) == ["stg.events"])

    // Redacted engine error ("DuckDB Error 13") falls back to information_schema probe.
    let redacted = RecordingExecutor(
      response: { sql, _ in
        if sql.contains("information_schema.tables") {
          return result([[.string("VIEW")]], columns: ["table_type"])
        }
        return result()
      },
      executeError: { sql in
        if sql.hasPrefix("CREATE OR REPLACE TABLE \"stg\".\"events\"") {
          throw ArisooError.databaseError("DuckDB Error 13 while executing the statement.")
        }
      },
      failOnce: true
    )
    let redactedOut = try await ModelRunner.apply(
      models: [stg], audits: [], executor: redacted)
    #expect(redactedOut.map(\.model) == ["stg.events"])
    let redactedCmds = await redacted.commands
    #expect(redactedCmds.contains(.execute("DROP VIEW IF EXISTS \"stg\".\"events\"")))

    // Scope isolation: shared and tenant graphs never cross-contaminate.
    let partnerModel = ModelSpec(
      name: "marts.partner_days", kind: .view, scope: .tenant("partner"),
      sqlBody: "SELECT 1 AS day")
    let sharedOnly = try await ModelRunner.apply(
      models: [stg, fin, partnerModel], audits: [], executor: RecordingExecutor(), onlyScope: .shared)
    #expect(sharedOnly.map(\.model) == ["stg.events", "fin.summary"])
    let partnerOnly = try await ModelRunner.apply(
      models: [stg, fin, partnerModel], audits: [], executor: RecordingExecutor(),
      catalogPrefix: "lake_partner", onlyScope: .tenant("partner"))
    #expect(partnerOnly.map(\.model) == ["marts.partner_days"])
  }

  @Test func tenantBlueprintsFilterByDomainAndAllowOverride() async throws {
    let healthBP = ModelSpec(
      name: "mart.health_daily", kind: .view, scope: .tenantTemplate,
      sqlBody: "SELECT 1 AS d", domain: "health")
    let gamesBP = ModelSpec(
      name: "mart.games_daily", kind: .view, scope: .tenantTemplate,
      sqlBody: "SELECT 2 AS d", domain: "games")
    let overrideHealth = ModelSpec(
      name: "mart.health_daily", kind: .view, scope: .tenant("partner"),
      sqlBody: "SELECT 99 AS d", domain: "health")
    let partnerOwn = ModelSpec(
      name: "marts.cycle_days", kind: .view, scope: .tenant("partner"),
      sqlBody: "SELECT 3 AS d", domain: "cycle")

    // Partner enables health+cycle -> gets overrideHealth + partnerOwn, NOT gamesBP.
    let partnerOut = try await ModelRunner.apply(
      models: [healthBP, gamesBP, overrideHealth, partnerOwn],
      audits: [],
      executor: RecordingExecutor(),
      catalogPrefix: "lake_partner",
      onlyScope: .tenant("partner"),
      enabledDomains: ["health", "cycle"]
    )
    #expect(Set(partnerOut.map(\.model)) == ["mart.health_daily", "marts.cycle_days"])

    // Owner enables health+games -> gets healthBP + gamesBP, NOT partnerOwn.
    let ownerOut = try await ModelRunner.apply(
      models: [healthBP, gamesBP, overrideHealth, partnerOwn],
      audits: [],
      executor: RecordingExecutor(),
      catalogPrefix: "lake_owner",
      onlyScope: .tenant("owner"),
      enabledDomains: ["health", "games"]
    )
    #expect(Set(ownerOut.map(\.model)) == ["mart.health_daily", "mart.games_daily"])

    // Shared run skips all blueprints and tenant models.
    let sharedOut = try await ModelRunner.apply(
      models: [healthBP, gamesBP, overrideHealth, partnerOwn],
      audits: [],
      executor: RecordingExecutor(),
      onlyScope: .shared
    )
    #expect(sharedOut.isEmpty)
  }

  @Test func auditDimensionAndWarnSeverityDoNotFailApply() async throws {
    let auditSQL = """
      -- @audit(
      --   name: "events.fresh_warn",
      --   model: "stg.events",
      --   dimension: "timeliness",
      --   severity: "warn",
      --   doc: "Warn when stale rows appear."
      -- )
      SELECT 1 AS id FROM {{this_model}}
      """
    let parsed = try SQLModelParser.parseAudit(auditSQL)
    #expect(parsed.dimension == .timeliness)
    #expect(parsed.severity == .warn)
    let formatted = SQLModelParser.formatAuditFile(parsed)
    let reparsed = try SQLModelParser.parseAudit(formatted)
    #expect(reparsed.dimension == .timeliness)
    #expect(reparsed.severity == .warn)

    let model = ModelSpec(name: "stg.events", kind: .view, sqlBody: "SELECT 1 AS id")
    let executor = RecordingExecutor(response: { sql, _ in
      if sql.contains("__arisoo_failing_count") {
        return result([[.int64(2), .int64(1)]], columns: ["__arisoo_failing_count", "id"])
      }
      return result()
    })
    let outcomes = try await ModelRunner.apply(
      models: [model], audits: [parsed], executor: executor)
    #expect(outcomes.count == 1)
    #expect(outcomes[0].status == "succeeded")
    #expect(outcomes[0].auditResults.first?.severity == .warn)
    #expect(outcomes[0].auditResults.first?.dimension == .timeliness)
    #expect(outcomes[0].auditResults.first?.isBlockingFailure == false)
    #expect(outcomes[0].auditResults.first?.failingRowCount == 2)
  }
}

private actor RecordingExecutor: QueryExecutor {
  enum Command: Sendable, Equatable {
    case query(String)
    case execute(String)

    var isQuery: Bool {
      if case .query = self { return true }
      return false
    }
  }

  private let response: @Sendable (String, QueryBudget) throws -> QueryTable
  private let executeError: (@Sendable (String) throws -> Void)?
  private let failOnce: Bool
  private var failedSQL: Set<String> = []
  private(set) var commands: [Command] = []

  init(
    response: @escaping @Sendable (String, QueryBudget) throws -> QueryTable = { _, _ in
      result()
    },
    executeError: (@Sendable (String) throws -> Void)? = nil,
    failOnce: Bool = false
  ) {
    self.executeError = executeError
    self.failOnce = failOnce
    self.response = response
  }

  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    commands.append(.query(sql))
    return try response(sql, budget)
  }

  func execute(_ sql: String, timeoutSeconds: Double) async throws {
    commands.append(.execute(sql))
    if let executeError, !(failOnce && failedSQL.contains(sql)) {
      do {
        try executeError(sql)
      } catch {
        failedSQL.insert(sql)
        throw error
      }
    }
  }
}

private func result(_ rows: [[CellValue]] = [], columns: [String] = []) -> QueryTable {
  QueryTable(
    columns: columns.map { ColumnMeta(name: $0, type: "") },
    rows: rows, truncated: false, elapsedMs: 0)
}

private func withTemporaryDirectory(_ body: (URL) throws -> Void) throws {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: directory) }
  try body(directory)
}

private func write(_ text: String, to path: String, under directory: URL) throws {
  let file = directory.appendingPathComponent(path)
  try FileManager.default.createDirectory(
    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
  try text.write(to: file, atomically: true, encoding: .utf8)
}
