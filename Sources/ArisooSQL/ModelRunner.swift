import Foundation

import ArisooCore

/// Result of a completed model materialization and its audits.
public struct ModelRunOutcome: Sendable, Codable, Equatable {
  public let model: String
  public let kind: ModelKind
  public let status: String
  public let elapsedMs: Double
  public let detail: String?
  public let auditResults: [AuditOutcome]
}

/// Number and bounded sample of failing rows from one audit.
public struct AuditOutcome: Sendable, Codable, Equatable {
  public let audit: String
  public let passed: Bool
  public let failingRowCount: Int
  public let sampleRows: [[JSONValue]]
  public let error: String?
  public let dimension: AuditDimension?
  public let severity: AuditSeverity

  public var isBlockingFailure: Bool { !passed && severity == .error }

  public init(
    audit: String,
    passed: Bool,
    failingRowCount: Int,
    sampleRows: [[JSONValue]],
    error: String?,
    dimension: AuditDimension? = nil,
    severity: AuditSeverity = .error
  ) {
    self.audit = audit
    self.passed = passed
    self.failingRowCount = failingRowCount
    self.sampleRows = sampleRows
    self.error = error
    self.dimension = dimension
    self.severity = severity
  }
}

/// Read-only explanation and audit preview for a proposed model.
public struct ModelProposalReport: Sendable, Codable, Equatable {
  public let model: String
  public let kind: ModelKind
  public let plan: [String]
  public let auditResults: [AuditOutcome]
}

/// Plans and materializes models through the shared query executor.
public enum ModelRunner {
  /// Explains model queries in dependency order without creating catalog objects.
  public static func plan(
    models: [ModelSpec],
    executor: any QueryExecutor
  ) async throws -> [String] {
    let order = try LineageGraph(models: models).topologicalOrder()
    let prepared = try order.map { try prepare($0, now: .now) }
    var lines: [String] = []
    for model in prepared {
      try Task.checkCancellation()
      if model.spec.kind == .seed {
        lines.append("\(model.spec.name) (seed): \(model.query)")
      } else {
        lines += try await explain(model, executor: executor)
      }
    }
    return lines
  }

  /// Materializes selected models in dependency order. Existing inputs outside the selection
  /// are used as-is. SQL execution errors stop the run, while audit findings are returned.
  ///
  /// The executor must run each transaction batch on one connection and roll back that
  /// connection after a failed batch before returning it to a pool.
  public static func apply(
    models: [ModelSpec],
    audits: [AuditSpec],
    executor: any QueryExecutor,
    catalogPrefix: String? = nil,
    startDS: String? = nil,
    endDS: String? = nil,
    onlyModels: [String]? = nil,
    onlySchemas: [String]? = nil,
    onlyScope: TenantScope? = nil,
    enabledDomains: Set<String>? = nil
  ) async throws -> [ModelRunOutcome] {
    let scopedModels: [ModelSpec]
    switch onlyScope {
    case .none:
      scopedModels = models
    case .shared:
      scopedModels = models.filter { $0.scope == .shared }
    case .tenantTemplate:
      scopedModels = models.filter { $0.scope == .tenantTemplate }
    case .tenant(let id):
      let explicit = models.filter { $0.scope == .tenant(id) }
      let explicitNames = Set(explicit.map { $0.name.lowercased() })
      let allowedDomains = enabledDomains.map { Set($0.map { $0.lowercased() }) }
      let blueprints = models.filter { model in
        guard model.scope == .tenantTemplate else { return false }
        guard !explicitNames.contains(model.name.lowercased()) else { return false }
        if let allowedDomains, !allowedDomains.isEmpty, let dom = model.domain?.lowercased() {
          return allowedDomains.contains(dom)
        }
        return true
      }
      scopedModels = explicit + blueprints
    }
    let order = try LineageGraph(models: scopedModels).topologicalOrder()
    let modelSelection = onlyModels.map { Set($0.map { $0.lowercased() }) }
    if let modelSelection {
      let missing = modelSelection.subtracting(order.map { $0.name.lowercased() })
      guard missing.isEmpty else {
        throw ArisooError.notFound("Unknown models: \(missing.sorted().joined(separator: ", ")).")
      }
    }
    let schemaSelection = onlySchemas.map { Set($0.map { $0.lowercased() }) }
    let selected = order.filter { model in
      if let modelSelection, !modelSelection.contains(model.name.lowercased()) {
        return false
      }
      if let schemaSelection {
        let parts = model.name.lowercased().split(separator: ".").map(String.init)
        let schema = parts.count >= 2 ? parts[parts.count - 2] : ""
        if !schemaSelection.contains(schema) { return false }
      }
      return true
    }
    if let schemaSelection, selected.isEmpty {
      throw ArisooError.notFound(
        "No models found in schema(s): \(schemaSelection.sorted().joined(separator: ", ")).")
    }
    let auditIndex = try indexAudits(audits)
    let now = Date.now
    let prepared = try selected.map {
      let model = try prepare(
        $0, catalogPrefix: catalogPrefix, startDS: startDS, endDS: endDS, now: now)
      let attached = try attachedAudits(to: model.spec, in: auditIndex)
      return (model, attached)
    }

    var schemas: Set<String> = []
    var outcomes: [ModelRunOutcome] = []
    for (model, attached) in prepared {
      try Task.checkCancellation()
      let started = ContinuousClock.now
      if schemas.insert(model.schema).inserted {
        try await execute("CREATE SCHEMA IF NOT EXISTS \(model.schema)", using: executor)
      }

      switch model.spec.kind {
      case .seed, .table:
        try await replaceObject(
          parts: model.parts, target: model.target, kind: "TABLE",
          query: model.query, using: executor)
      case .view:
        try await replaceObject(
          parts: model.parts, target: model.target, kind: "VIEW",
          query: model.query, using: executor)
      case .incremental:
        if schemas.insert(model.opsSchema).inserted {
          try await execute("CREATE SCHEMA IF NOT EXISTS \(model.opsSchema)", using: executor)
        }
        try await execute(try incrementalBatch(model), using: executor)
      }

      var results: [AuditOutcome] = []
      for (audit, body) in attached {
        try Task.checkCancellation()
        let sql = SQLSyntax.replacing(["{{this_model}}": model.target], in: body)
        results.append(try await evaluate(audit: audit, sql: sql, executor: executor))
      }
      let blockingFailed = results.count { $0.isBlockingFailure }
      let warnings = results.count { !$0.passed && $0.severity == .warn }
      let detail: String?
      if blockingFailed > 0 {
        detail = "\(blockingFailed) audit(s) failed" + (warnings > 0 ? ", \(warnings) warning(s)." : ".")
      } else if warnings > 0 {
        detail = "\(warnings) audit warning(s)."
      } else {
        detail = nil
      }
      let elapsed = started.duration(to: .now).components
      outcomes.append(ModelRunOutcome(
        model: model.spec.name,
        kind: model.spec.kind,
        status: blockingFailed == 0 ? "succeeded" : "failed",
        elapsedMs: Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15,
        detail: detail,
        auditResults: results
      ))
    }
    return outcomes
  }

  /// Validates a proposed model and previews audits with the proposal as the audit input.
  /// The audit placeholder refers to a query-local relation for the proposed rows.
  public static func proposeModel(
    model: ModelSpec,
    audits: [AuditSpec],
    existingModels: [ModelSpec],
    executor: any QueryExecutor
  ) async throws -> ModelProposalReport {
    let otherModels = existingModels.filter { $0.name.lowercased() != model.name.lowercased() }
    _ = try LineageGraph(models: otherModels + [model]).topologicalOrder()
    let prepared = try prepare(model, now: .now)
    let attached = try attachedAudits(to: model, in: indexAudits(audits))
    let lines = try await explain(prepared, executor: executor)
    var results: [AuditOutcome] = []
    for (audit, body) in attached {
      try Task.checkCancellation()
      let identifiers = Set(
        SQLSyntax.tokens(body).filter(\.isIdentifier).map { $0.value.lowercased() })
      var alias = "__arisoo_proposed"
      while identifiers.contains(alias) { alias += "_" }
      let expanded = SQLSyntax.replacing(["{{this_model}}": alias], in: body)
      let sql = """
        WITH \(alias) AS (
        \(prepared.query)
        )
        SELECT * FROM (
        \(expanded)
        ) AS proposed_audit
        """
      results.append(try await evaluate(audit: audit, sql: sql, executor: executor))
    }
    return ModelProposalReport(
      model: model.name, kind: model.kind, plan: lines, auditResults: results)
  }

  private struct PreparedModel {
    let spec: ModelSpec
    let parts: [String]
    let schema: String
    let target: String
    let opsSchema: String
    let query: String
    let window: Window?
  }

  private struct Window {
    let start: String
    let end: String
    let timeColumn: String
  }

  private static func prepare(
    _ model: ModelSpec,
    catalogPrefix: String? = nil,
    startDS: String? = nil,
    endDS: String? = nil,
    now: Date
  ) throws -> PreparedModel {
    let parts = try SQLSyntax.modelParts(model.name, catalogPrefix: catalogPrefix)
    let quoted = try parts.map(SQLSyntax.identifier)
    let schema = quoted.dropLast().joined(separator: ".")
    let target = quoted.joined(separator: ".")
    let opsSchema = (Array(quoted.dropLast(2)) + ["\"ops\""]).joined(separator: ".")
    var window: Window?
    var query: String
    if model.kind == .seed {
      query = try seedQuery(model)
    } else {
      let compiled = try ArisooSQLCompiler.compile(model.sqlBody, catalogPrefix: catalogPrefix)
      query = try SQLSyntax.readQuery(compiled.sql)
      if model.kind == .incremental {
        let dates = try dateWindow(startDS, endDS, lookback: model.lookbackDays ?? 0, now: now)
        guard let column = model.timeColumn, !column.isEmpty else {
          throw ArisooError.invalidConfig("Incremental model '\(model.name)' requires time_column.")
        }
        window = try Window(start: dates.start, end: dates.end,
                            timeColumn: SQLSyntax.identifier(column))
        query = SQLSyntax.replacing([
          "{{start_ds}}": SQLSyntax.literal(dates.start),
          "{{end_ds}}": SQLSyntax.literal(dates.end),
        ], in: query)
      }
      query = SQLSyntax.replacing(["{{this_model}}": target], in: query)
    }
    return PreparedModel(
      spec: model, parts: parts, schema: schema, target: target, opsSchema: opsSchema,
      query: query, window: window)
  }

  private static func seedQuery(_ model: ModelSpec) throws -> String {
    guard let path = model.seedPath, !path.isEmpty, !path.utf8.contains(0) else {
      throw ArisooError.invalidConfig("Seed model '\(model.name)' requires a valid seed_path.")
    }
    let resolved: URL
    if path.hasPrefix("/") {
      resolved = URL(fileURLWithPath: path)
    } else {
      let directory = model.sourcePath.isEmpty
        ? URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        : URL(fileURLWithPath: model.sourcePath).deletingLastPathComponent()
      resolved = directory.appendingPathComponent(path)
    }
    let csv = SQLSyntax.literal(resolved.standardizedFileURL.path)
    guard !model.seedColumns.isEmpty else { return "SELECT * FROM read_csv_auto(\(csv))" }
    var names: Set<String> = []
    let columns = try model.seedColumns.map { column in
      guard !column.name.isEmpty, !column.type.isEmpty,
        !column.name.utf8.contains(0), !column.type.utf8.contains(0),
        names.insert(column.name.lowercased()).inserted
      else { throw ArisooError.invalidConfig("Invalid CSV column for '\(model.name)'.") }
      return "\(SQLSyntax.literal(column.name)): \(SQLSyntax.literal(column.type))"
    }.joined(separator: ", ")
    return "SELECT * FROM read_csv_auto(\(csv), columns = {\(columns)})"
  }

  private static func dateWindow(
    _ start: String?,
    _ end: String?,
    lookback: Int,
    now: Date
  ) throws -> (start: String, end: String) {
    let format = Date.ISO8601FormatStyle().year().month().day()
    func parse(_ value: String) throws -> Date {
      guard value.wholeMatch(of: /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/) != nil,
        !value.hasPrefix("0000"),
        let date = try? format.parse(value), format.format(date) == value
      else { throw ArisooError.invalidConfig("Invalid date boundary '\(value)'.") }
      return date
    }

    let endDay = end ?? format.format(now)
    let endDate = try parse(endDay)
    let startDay: String
    if let start {
      _ = try parse(start)
      startDay = start
    } else {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = .gmt
      guard (0...3_652_058).contains(lookback),
        let date = calendar.date(byAdding: .day, value: -lookback, to: endDate),
        calendar.component(.era, from: date) == 1
      else { throw ArisooError.invalidConfig("Invalid lookback_days '\(lookback)'.") }
      startDay = format.format(date)
      _ = try parse(startDay)
    }
    guard startDay <= endDay else {
      throw ArisooError.invalidConfig("The start date must be on or before the end date.")
    }
    return (startDay, endDay)
  }

  private static func incrementalBatch(_ model: PreparedModel) throws -> String {
    guard let window = model.window else {
      throw ArisooError.invalidConfig("Missing incremental window for '\(model.spec.name)'.")
    }
    let start = "DATE \(SQLSyntax.literal(window.start))"
    let end = "DATE \(SQLSyntax.literal(window.end))"
    let watermarks = "\(model.opsSchema).\"arisoo_watermarks\""
    let modelName = SQLSyntax.literal(model.spec.name.lowercased())
    // Keep the data and its watermark in one catalog and one transaction batch.
    return """
      BEGIN TRANSACTION;
      CREATE TABLE IF NOT EXISTS \(watermarks) (
        model VARCHAR NOT NULL, start_ds DATE NOT NULL, end_ds DATE NOT NULL,
        updated_at TIMESTAMPTZ NOT NULL
      );
      CREATE TABLE IF NOT EXISTS \(model.target) AS
      SELECT * FROM (
      \(model.query)
      ) AS initial_model WHERE 1=0;
      DELETE FROM \(model.target)
      WHERE \(window.timeColumn) >= \(start) AND \(window.timeColumn) < \(end) + INTERVAL 1 DAY;
      INSERT INTO \(model.target)
      \(model.query)
      ;
      INSERT INTO \(watermarks) (model, start_ds, end_ds, updated_at)
      VALUES (\(modelName), \(start), \(end), CURRENT_TIMESTAMP);
      COMMIT;
      """
  }

  private static func execute(_ sql: String, using executor: any QueryExecutor) async throws {
    try await executor.execute(sql, timeoutSeconds: QueryBudget.internalDefault.timeoutSeconds)
  }

  private static func replaceObject(
    parts: [String],
    target: String,
    kind: String,
    query: String,
    using executor: any QueryExecutor
  ) async throws {
    let sql = "CREATE OR REPLACE \(kind) \(target) AS\n\(query)"
    do {
      try await execute(sql, using: executor)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      let lower = error.localizedDescription.lowercased()
      let other = kind == "TABLE" ? "view" : "table"
      var mismatch = lower.contains("type \(other)") || lower.contains("is a \(other)")
        || lower.contains("existing \(other)")
      if !mismatch, lower.contains("error 13") || lower.contains("catalog error") {
        let catalog = parts.count >= 3 ? parts[parts.count - 3] : nil
        let schema = parts.count >= 2 ? parts[parts.count - 2] : ""
        let name = parts.last ?? ""
        var conds = [
          "lower(table_schema) = \(SQLSyntax.literal(schema.lowercased()))",
          "lower(table_name) = \(SQLSyntax.literal(name.lowercased()))",
        ]
        if let catalog {
          conds.append("lower(table_catalog) = \(SQLSyntax.literal(catalog.lowercased()))")
        }
        let probe =
          "SELECT table_type FROM information_schema.tables WHERE \(conds.joined(separator: " AND ")) LIMIT 1"
        if let table = try? await executor.query(
          probe, budget: QueryBudget(maxRows: 1, maxBytes: 128, timeoutSeconds: 10)),
          case .string(let existingType) = table.rows.first?.first
        {
          let t = existingType.uppercased()
          mismatch = (kind == "TABLE" && t == "VIEW") || (kind == "VIEW" && t.contains("TABLE"))
        }
      }
      guard mismatch else { throw error }
      try await execute("DROP \(other.uppercased()) IF EXISTS \(target)", using: executor)
      try await execute(sql, using: executor)
    }
  }

  private static func explain(
    _ model: PreparedModel,
    executor: any QueryExecutor
  ) async throws -> [String] {
    let table = try await executor.query("EXPLAIN \(model.query)", budget: .mcpDefault)
    let label = "EXPLAIN \(model.spec.name) (\(model.spec.kind.rawValue))"
    return [label] + table.rows.compactMap { $0.last?.textRepresentation }
  }

  private static func indexAudits(_ audits: [AuditSpec]) throws -> [String: AuditSpec] {
    var index: [String: AuditSpec] = [:]
    for audit in audits {
      let key = audit.name.lowercased()
      guard !key.isEmpty, index.updateValue(audit, forKey: key) == nil else {
        throw ArisooError.invalidConfig("Empty or duplicate audit name '\(audit.name)'.")
      }
    }
    return index
  }

  private static func attachedAudits(
    to model: ModelSpec,
    in index: [String: AuditSpec]
  ) throws -> [(AuditSpec, String)] {
    let modelName = model.name.lowercased()
    let named = model.audits.map { $0.lowercased() }
    let associated = index.keys.filter { index[$0]?.modelName?.lowercased() == modelName }.sorted()
    var seen: Set<String> = []
    return try (named + associated).filter { seen.insert($0).inserted }.map { name in
      guard let audit = index[name] else { throw ArisooError.notFound("Audit '\(name)'.") }
      if let target = audit.modelName, target.lowercased() != modelName {
        throw ArisooError.invalidConfig("Audit '\(audit.name)' is assigned to '\(target)'.")
      }
      return (audit, try SQLSyntax.readQuery(audit.sqlBody))
    }
  }

  private static func evaluate(
    audit: AuditSpec,
    sql: String,
    executor: any QueryExecutor
  ) async throws -> AuditOutcome {
    let budget = QueryBudget(maxRows: 5, maxBytes: 16_384, timeoutSeconds: 30)
    let sampleSQL = """
      SELECT COUNT(*) OVER () AS "__arisoo_failing_count", audit_rows.*
      FROM (
      \(sql)
      ) AS audit_rows
      LIMIT \(budget.maxRows)
      """
    do {
      let table = try await executor.query(sampleSQL, budget: budget)
      let count: Int
      if let first = table.rows.first {
        count = try auditCount(first.first)
      } else if table.truncated {
        let countSQL = "SELECT COUNT(*) FROM (\n\(sql)\n) AS audit_rows"
        let counts = try await executor.query(countSQL, budget: budget)
        count = try auditCount(counts.rows.first?.first)
      } else {
        count = 0
      }
      return AuditOutcome(
        audit: audit.name,
        passed: count == 0,
        failingRowCount: count,
        sampleRows: table.rows.map { $0.dropFirst().map(\.jsonValue) },
        error: nil,
        dimension: audit.dimension,
        severity: audit.severity
      )
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()
      return AuditOutcome(
        audit: audit.name, passed: false, failingRowCount: 0, sampleRows: [],
        error: error.localizedDescription, dimension: audit.dimension, severity: audit.severity)
    }
  }

  private static func auditCount(_ cell: CellValue?) throws -> Int {
    guard case .int64(let value) = cell, let count = Int(exactly: value), count >= 0 else {
      throw ArisooError.invalidData("Audit query returned an invalid failing row count.")
    }
    return count
  }
}
