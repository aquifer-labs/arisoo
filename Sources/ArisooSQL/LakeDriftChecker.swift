import Foundation

import ArisooCore

/// Type mismatch between an expected model materialization and the live catalog object.
public struct DriftMismatch: Sendable, Codable, Equatable {
  public let object: String
  public let expected: String
  public let actual: String

  public init(object: String, expected: String, actual: String) {
    self.object = object
    self.expected = expected
    self.actual = actual
  }
}

/// Drift report for one DuckLake catalog.
public struct CatalogDriftReport: Sendable, Codable, Equatable {
  public let catalog: String
  public let checkedModels: Int
  public let missing: [String]
  public let typeMismatches: [DriftMismatch]
  public let unexpected: [String]

  public var isClean: Bool {
    missing.isEmpty && typeMismatches.isEmpty && unexpected.isEmpty
  }

  public init(
    catalog: String,
    checkedModels: Int,
    missing: [String],
    typeMismatches: [DriftMismatch],
    unexpected: [String]
  ) {
    self.catalog = catalog
    self.checkedModels = checkedModels
    self.missing = missing
    self.typeMismatches = typeMismatches
    self.unexpected = unexpected
  }
}

/// Aggregated drift report across shared and tenant catalogs.
public struct LakeDriftReport: Sendable, Codable, Equatable {
  public let catalogs: [CatalogDriftReport]

  public var totalChecked: Int {
    catalogs.reduce(0) { $0 + $1.checkedModels }
  }

  public var isClean: Bool {
    catalogs.allSatisfy(\.isClean)
  }

  public init(catalogs: [CatalogDriftReport]) {
    self.catalogs = catalogs
  }

  public func compactSummary(maxLength: Int = 400) -> String {
    if isClean {
      return "lake_drift ok: checked=\(totalChecked) catalogs=\(catalogs.count) drift=0"
    }
    var parts: [String] = []
    for report in catalogs where !report.isClean {
      var details: [String] = []
      if !report.missing.isEmpty {
        details.append("missing=[\(report.missing.joined(separator: ","))]")
      }
      if !report.typeMismatches.isEmpty {
        let items = report.typeMismatches.map { "\($0.object):\($0.expected)!=\($0.actual)" }
        details.append("type_mismatch=[\(items.joined(separator: ","))]")
      }
      if !report.unexpected.isEmpty {
        details.append("unexpected=[\(report.unexpected.joined(separator: ","))]")
      }
      parts.append("\(report.catalog) \(details.joined(separator: " "))")
    }
    let text = "lake_drift FAILED: " + parts.joined(separator: "; ")
    return text.count <= maxLength ? text : String(text.prefix(maxLength - 3)) + "..."
  }
}

/// Compares declared Arisoo SQL models against live `information_schema.tables`.
public enum LakeDriftChecker {
  /// Returns the models active for the given scope using the same blueprint and domain rules as `ModelRunner.apply`.
  public static func expectedModels(
    allModels: [ModelSpec],
    scope: TenantScope,
    enabledDomains: Set<String>? = nil
  ) -> [ModelSpec] {
    switch scope {
    case .shared:
      return allModels.filter { $0.scope == .shared }
    case .tenantTemplate:
      return allModels.filter { $0.scope == .tenantTemplate }
    case .tenant(let id):
      let explicit = allModels.filter { $0.scope == .tenant(id) }
      let explicitNames = Set(explicit.map { $0.name.lowercased() })
      let allowedDomains = enabledDomains.map { Set($0.map { $0.lowercased() }) }
      let blueprints = allModels.filter { model in
        guard model.scope == .tenantTemplate else { return false }
        guard !explicitNames.contains(model.name.lowercased()) else { return false }
        if let allowedDomains, !allowedDomains.isEmpty, let domain = model.domain?.lowercased() {
          return allowedDomains.contains(domain)
        }
        return true
      }
      return explicit + blueprints
    }
  }

  /// Returns audits that should run against the catalog for `scope`.
  /// For `.shared`, preserves audits attached to shared models, standalone audits referencing
  /// undeclared runtime/raw/ops tables, and truly unattached audits.
  public static func auditsForScope(
    _ audits: [AuditSpec],
    models: [ModelSpec],
    scope: TenantScope,
    enabledDomains: Set<String>? = nil
  ) -> [AuditSpec] {
    let expected = expectedModels(
      allModels: models,
      scope: scope,
      enabledDomains: enabledDomains
    )
    let expectedModelNames = Set(expected.map { $0.name.lowercased() })
    let expectedAuditNames = Set(expected.flatMap(\.audits).map { $0.lowercased() })

    switch scope {
    case .shared:
      let allDeclaredModelNames = Set(models.map { $0.name.lowercased() })
      let allModelAttachedAuditNames = Set(models.flatMap(\.audits).map { $0.lowercased() })
      return audits.filter { audit in
        let auditKey = audit.name.lowercased()
        if expectedAuditNames.contains(auditKey) { return true }
        let modelKey = audit.modelName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if !modelKey.isEmpty {
          return expectedModelNames.contains(modelKey) || !allDeclaredModelNames.contains(modelKey)
        }
        return !allModelAttachedAuditNames.contains(auditKey)
      }
    case .tenant, .tenantTemplate:
      return audits.filter { audit in
        if expectedAuditNames.contains(audit.name.lowercased()) { return true }
        let modelKey = audit.modelName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return !modelKey.isEmpty && expectedModelNames.contains(modelKey)
      }
    }
  }

  /// Checks one catalog alias against expected models, flagging missing objects, TABLE/VIEW mismatches,
  /// and unexpected objects inside `strictSchemas` (unless listed in `ignoredObjects`).
  public static func checkCatalog(
    alias: String,
    expectedModels: [ModelSpec],
    executor: any QueryExecutor,
    strictSchemas: Set<String> = [],
    ignoredObjects: Set<String> = []
  ) async throws -> CatalogDriftReport {
    let escapedAlias = alias.lowercased().replacingOccurrences(of: "'", with: "''")
    let sql = """
      SELECT lower(table_schema), lower(table_name), upper(table_type)
      FROM information_schema.tables
      WHERE lower(table_catalog) = '\(escapedAlias)'
      """
    let table = try await executor.query(
      sql,
      budget: QueryBudget(maxRows: 10_000, maxBytes: 4 * 1_048_576, timeoutSeconds: 60)
    )

    var actual: [String: String] = [:]
    for row in table.rows {
      guard row.count >= 3 else { continue }
      let schema = row[0].textRepresentation.lowercased()
      let name = row[1].textRepresentation.lowercased()
      guard !schema.isEmpty, !name.isEmpty else { continue }
      actual["\(schema).\(name)"] = normalizeTableType(row[2].textRepresentation)
    }

    let normalizedIgnored = Set(ignoredObjects.map { $0.lowercased() })
    let normalizedStrict = Set(strictSchemas.map { $0.lowercased() })
    var expectedKeys: Set<String> = []
    var missing: [String] = []
    var mismatches: [DriftMismatch] = []

    for model in expectedModels.sorted(by: { $0.name.lowercased() < $1.name.lowercased() }) {
      let key = "\(model.schemaName.lowercased()).\(model.tableName.lowercased())"
      expectedKeys.insert(key)
      let want = expectedObjectType(for: model.kind)
      guard let got = actual[key] else {
        missing.append(key)
        continue
      }
      if got != want {
        mismatches.append(DriftMismatch(object: key, expected: want, actual: got))
      }
    }

    let unexpected = actual.keys
      .filter { key in
        guard !expectedKeys.contains(key), !normalizedIgnored.contains(key) else { return false }
        guard let dot = key.firstIndex(of: ".") else { return false }
        let schema = String(key[..<dot])
        return normalizedStrict.contains(schema)
      }
      .sorted()

    return CatalogDriftReport(
      catalog: alias,
      checkedModels: expectedModels.count,
      missing: missing,
      typeMismatches: mismatches,
      unexpected: unexpected
    )
  }

  private static func expectedObjectType(for kind: ModelKind) -> String {
    switch kind {
    case .view: "VIEW"
    case .table, .incremental, .seed: "TABLE"
    }
  }

  private static func normalizeTableType(_ raw: String) -> String {
    let upper = raw.uppercased()
    if upper.contains("VIEW") { return "VIEW" }
    if upper.contains("TABLE") { return "TABLE" }
    return upper
  }
}
