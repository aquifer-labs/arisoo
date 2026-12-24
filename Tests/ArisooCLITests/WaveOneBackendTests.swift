import ArisooCore
import ArisooEngine
import ArisooOrchestrator
import ArisooSQL
import Foundation
import Testing

@testable import arisoo

@Suite
struct WaveOneBackendTests {
  @Test
  func mcpAndWebRejectMalformedAudits() async throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    try "-- @audit(\nSELECT 1".write(
      to: root.appending(path: "audits/bad.sql"), atomically: true, encoding: .utf8)
    let engine = try ArisooEngine()
    let config = ArisooConfig(baseDirectory: root.path)
    let mcp = backend(config, engine: engine)
    let web = LiveWebBackend(config: config, executor: engine, scheduler: nil)
    await #expect(throws: ArisooError.self) {
      try await mcp.applyModel(name: "raw.test", sql: "SELECT 1 AS id", kind: "view", doc: nil)
    }
    await #expect(throws: ArisooError.self) {
      try await web.proposeModel(name: "raw.test", kind: "view", sql: "SELECT 1 AS id", doc: nil)
    }
    await #expect(throws: ArisooError.self) {
      try await web.applyModels(only: nil, startDS: nil, endDS: nil)
    }
    #expect(try SQLModelParser.loadModels(from: root.appending(path: "models")).isEmpty)
    await engine.close()
  }

  @Test
  func mcpUsesOriginalPathAndPreservesModelMetadata() async throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "models/legacy_name.sql")
    let original = ModelSpec(
      name: "raw.history", kind: .table, sqlBody: "SELECT 1 AS id", doc: "Original doc",
      cron: "0 0 * * *", timeColumn: "id", lookbackDays: 2, grain: ["id"], audits: ["no_nulls"],
      freshnessMaxAgeMinutes: 45, dependencies: ["raw.input"], domain: "reports")
    try SQLModelParser.formatModelFile(original).write(to: file, atomically: true, encoding: .utf8)
    let audit = AuditSpec(
      name: "no_nulls", sqlBody: "SELECT * FROM {{this_model}} WHERE id IS NULL")
    try SQLModelParser.formatAuditFile(audit).write(
      to: root.appending(path: "audits/no_nulls.sql"), atomically: true, encoding: .utf8)
    let engine = try ArisooEngine(config: .init(attachStatements: ["ATTACH ':memory:' AS lake"]))
    let mcp = backend(ArisooConfig(baseDirectory: root.path), engine: engine)
    _ = try await mcp.applyModel(name: "raw.history", sql: "SELECT 2 AS id", kind: "", doc: nil)
    let updated = try SQLModelParser.parseModel(String(contentsOf: file, encoding: .utf8))
    #expect(updated.name == original.name)
    #expect(updated.kind == original.kind)
    #expect(updated.scope == original.scope)
    #expect(updated.doc == original.doc)
    #expect(updated.grain == original.grain)
    #expect(updated.dependencies == original.dependencies)
    #expect(updated.domain == original.domain)
    #expect(updated.cron == original.cron)
    #expect(updated.timeColumn == original.timeColumn)
    #expect(updated.lookbackDays == original.lookbackDays)
    #expect(updated.audits == original.audits)
    #expect(updated.freshnessMaxAgeMinutes == original.freshnessMaxAgeMinutes)
    #expect(updated.sqlBody == "SELECT 2 AS id")
    await engine.close()
  }

  @Test
  func tenantScopeFiltersBeforeLimitAndCannotReadOldOrOtherRuns() async throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let config = ArisooConfig(baseDirectory: root.path)
    let state = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
    try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)
    let ledger = try RunLedger(path: state.appending(path: "runs.sqlite3").path)
    for (index, tenant) in ["alpha", "beta", nil].enumerated() {
      try await ledger.recordFinish(JobRunRecord(
        runID: "test-\(index)", jobID: "same-job", pool: .io, trigger: "manual", status: .succeeded,
        startedAt: .init(timeIntervalSince1970: Double(index)), summary: tenant,
        stdoutTail: tenant, stderrTail: tenant, tenant: tenant))
    }
    let engine = try ArisooEngine()
    let mcp = backend(config, engine: engine, tenant: .tenant("alpha"))
    let runs = try await mcp.runs(job: "same-job", status: "succeeded", limit: 1)
    #expect(runs.map(\.runID) == ["test-0"])
    #expect(runs.map(\.stdoutTail) == ["alpha"])
    #expect(runs.map(\.stderrTail) == ["alpha"])
    await engine.close()
  }

  @Test
  func catalogPushesColumnFiltersAndProgressiveSelectionAheadOfLimits() async throws {
    let root = try makeRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let engine = try ArisooEngine(config: .init(attachStatements: ["ATTACH ':memory:' AS lake"]))
    try await engine.execute("CREATE SCHEMA lake.raw")
    let fixtures = (0..<505).map {
      "CREATE TABLE lake.raw.a\($0) (generic INT)"
    }.joined(separator: "; ")
    try await engine.execute(fixtures + "; CREATE TABLE lake.raw.z_target (needle INT)")
    let mcp = backend(ArisooConfig(baseDirectory: root.path), engine: engine)
    let discovery = try await mcp.catalog(
      schema: "raw", search: "needle", includeColumns: false, includeFreshness: false)
    #expect(discovery.contains("raw.z_target"))
    #expect(!discovery.contains("needle"))
    let details = try await mcp.catalog(
      schema: "raw", table: "z_target", search: nil, includeColumns: true, includeFreshness: true)
    #expect(details.contains("needle:INTEGER"))
    await engine.close()
  }

  @Test
  func preservesOuraReversionsAndMissingIdentities() async throws {
    let engine = try ArisooEngine(config: .init(poolSize: 2, attachStatements: ["ATTACH ':memory:' AS lake"]))
    func batch(_ docs: [(String?, String)]) -> [[CellValue]] {
      docs.enumerated().map { index, document in
        [.int64(Int64(index + 1)), .string("sleep"), document.0.map(CellValue.string) ?? .null,
          .string(document.1), .string(document.1)]
      }
    }
    try await OuraSyncJob.write(
      batch([("x", "A")]), alias: "lake", engine: engine, heartrate: false)
    try await OuraSyncJob.write(
      batch([("x", "A"), ("x", "B"), ("x", "A"), (nil, "X"), (nil, "X")]),
      alias: "lake", engine: engine, heartrate: false)
    let result = try await engine.query("SELECT digest FROM lake.raw.oura__documents ORDER BY version_order")
    #expect(result.rows.flatMap { $0 } == [.string("A"), .string("B"), .string("A"), .string("X"), .string("X")])
    await engine.close()
  }

  private func backend(
    _ config: ArisooConfig, engine: ArisooEngine, tenant: TenantScope = .shared
  ) -> LiveMCPBackend {
    LiveMCPBackend(
      config: config, tenant: tenant, executor: engine, scheduler: nil,
      catalogAlias: config.lake.alias, stateDir: config.lake.stateDirectory)
  }

  private func makeRoot() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appending(path: "arisoo-wave1-\(UUID())")
    for directory in ["models", "audits"] {
      try FileManager.default.createDirectory(
        at: root.appending(path: directory), withIntermediateDirectories: true)
    }
    return root
  }
}
