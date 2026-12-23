import Foundation
import Testing

import ArisooCore
import ArisooSQL

private struct MockCatalogExecutor: QueryExecutor {
  let rows: [[CellValue]]

  func execute(_ sql: String, timeoutSeconds: Double) async throws {}

  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    QueryTable(
      columns: [
        ColumnMeta(name: "table_schema", type: "VARCHAR"),
        ColumnMeta(name: "table_name", type: "VARCHAR"),
        ColumnMeta(name: "table_type", type: "VARCHAR"),
      ],
      rows: rows,
      truncated: false,
      elapsedMs: 1.0,
      estimatedBytes: 0
    )
  }
}

struct LakeDriftCheckerTests {
  @Test func reportsCleanWhenTablesAndViewsMatch() async throws {
    let expected = [
      ModelSpec(name: "fin.cashflow", kind: .table),
      ModelSpec(name: "stg.orders", kind: .view),
      ModelSpec(name: "mart.daily_metrics", kind: .incremental),
    ]
    let executor = MockCatalogExecutor(rows: [
      [.string("fin"), .string("cashflow"), .string("BASE TABLE")],
      [.string("stg"), .string("orders"), .string("VIEW")],
      [.string("mart"), .string("daily_metrics"), .string("BASE TABLE")],
      [.string("raw"), .string("events"), .string("BASE TABLE")],
    ])

    let report = try await LakeDriftChecker.checkCatalog(
      alias: "lake",
      expectedModels: expected,
      executor: executor,
      strictSchemas: ["fin", "stg"]
    )
    #expect(report.isClean)
    #expect(report.checkedModels == 3)
    #expect(report.missing.isEmpty)
    #expect(report.typeMismatches.isEmpty)
    #expect(report.unexpected.isEmpty)
  }

  @Test func detectsMissingTypeMismatchAndStrictUnexpected() async throws {
    let expected = [
      ModelSpec(name: "fin.summary", kind: .table),
      ModelSpec(name: "stg.clean", kind: .view),
      ModelSpec(name: "mart.missing_tbl", kind: .table),
    ]
    let executor = MockCatalogExecutor(rows: [
      [.string("fin"), .string("summary"), .string("VIEW")],
      [.string("stg"), .string("clean"), .string("VIEW")],
      [.string("fin"), .string("legacy_extra"), .string("BASE TABLE")],
      [.string("fin"), .string("ignored_extra"), .string("BASE TABLE")],
      [.string("ops"), .string("untracked_table"), .string("BASE TABLE")],
    ])

    let report = try await LakeDriftChecker.checkCatalog(
      alias: "lake",
      expectedModels: expected,
      executor: executor,
      strictSchemas: ["fin", "stg"],
      ignoredObjects: ["fin.ignored_extra"]
    )
    #expect(!report.isClean)
    #expect(report.missing == ["mart.missing_tbl"])
    #expect(report.typeMismatches == [
      DriftMismatch(object: "fin.summary", expected: "TABLE", actual: "VIEW")
    ])
    #expect(report.unexpected == ["fin.legacy_extra"])

    let wrapped = LakeDriftReport(catalogs: [report])
    let summary = wrapped.compactSummary()
    #expect(summary.contains("missing=[mart.missing_tbl]"))
    #expect(summary.contains("type_mismatch=[fin.summary:TABLE!=VIEW]"))
    #expect(summary.contains("unexpected=[fin.legacy_extra]"))
  }

  @Test func filtersExpectedModelsByTenantBlueprintAndDomain() {
    let models = [
      ModelSpec(name: "fin.ledger", kind: .table, scope: .shared),
      ModelSpec(name: "marts.health_daily", kind: .view, scope: .tenantTemplate, domain: "health"),
      ModelSpec(name: "marts.media_top", kind: .view, scope: .tenantTemplate, domain: "media"),
      ModelSpec(name: "marts.games_stats", kind: .view, scope: .tenantTemplate, domain: "games"),
      ModelSpec(name: "marts.health_daily", kind: .table, scope: .tenant("alice"), domain: "health"),
      ModelSpec(name: "marts.cycle_daily", kind: .view, scope: .tenant("alice"), domain: "cycle"),
    ]

    let shared = LakeDriftChecker.expectedModels(allModels: models, scope: .shared)
    #expect(shared.map(\.name) == ["fin.ledger"])

    let alice = LakeDriftChecker.expectedModels(
      allModels: models,
      scope: .tenant("alice"),
      enabledDomains: ["health", "media"]
    )
    #expect(alice.count == 3)
    let byName = Dictionary(uniqueKeysWithValues: alice.map { ($0.name, $0) })
    #expect(byName["marts.health_daily"]?.kind == .table)
    #expect(byName["marts.cycle_daily"] != nil)
    #expect(byName["marts.media_top"] != nil)
    #expect(byName["marts.games_stats"] == nil)
  }
}
