import Foundation

import ArisooCore

/// Evaluates model and external source freshness in a read-only database session.
public enum FreshnessChecker {
  /// Evaluates configured SLAs, returning stale entries first, then sorting by model name.
  ///
  /// The optional query returns a model or source name and max_age_minutes. It may also return
  /// last_seen or latest_timestamp, age_minutes, is_stale, and detail or note. Without an
  /// observation in the query, the checker uses the model's time_column or its run watermark.
  public static func check(
    models: [ModelSpec],
    executor: any QueryExecutor,
    expectationsQuery: String? = nil,
    catalogPrefix: String? = nil,
    now: Date = .now
  ) async throws -> [FreshnessStatus] {
    var entries: [String: Expectation] = [:]
    if let query = expectationsQuery {
      // The public query is wrapped as a relation so a statement cannot escape read-only use.
      let readOnlyQuery = try SQLSyntax.readQuery(query)
      let table = try await executor.query(
        "SELECT * FROM (\n\(readOnlyQuery)\n) AS freshness_expectations", budget: .internalDefault)
      guard !table.truncated else {
        throw ArisooError.invalidData("Freshness expectations exceeded the query budget.")
      }
      entries = try expectations(from: table)
    }

    var specs: [String: ModelSpec] = [:]
    var scopeKeyByName: [String: String] = [:]
    for model in models {
      let name = model.name.lowercased()
      let scopeKey = LineageGraph.modelKey(model)
      guard specs.updateValue(model, forKey: scopeKey) == nil else {
        throw ArisooError.invalidConfig(
          "Duplicate freshness model '\(model.name)' in scope '\(model.scope.label)'.")
      }
      if scopeKeyByName[name] == nil || model.scope == .shared {
        scopeKeyByName[name] = scopeKey
      }
      if let limit = model.freshnessMaxAgeMinutes {
        let disabled = limit <= 0
        let normalizedLimit = disabled ? 0 : limit
        let prior = entries[name]
        entries[name] = Expectation(
          name: model.name,
          maxAge: normalizedLimit,
          slaDisabled: disabled,
          observation: prior?.observation,
          stale: disabled ? false : (prior?.maxAge == normalizedLimit ? prior?.stale : nil),
          detail: prior?.detail
        )
      }
    }

    var observations: [FreshnessStatus] = []
    var hasWatermarks: [String: Bool] = [:]
    for key in entries.keys.sorted() {
      try Task.checkCancellation()
      guard let entry = entries[key] else { continue }
      let observation: Observation
      if let reported = entry.observation {
        observation = reported
      } else {
        let target = try SQLSyntax.modelParts(entry.name, catalogPrefix: catalogPrefix)
        let catalog = target.count == 3 ? target[0] : nil
        let matchedSpec = scopeKeyByName[key].flatMap { specs[$0] }
        if let column = matchedSpec?.timeColumn {
          let relation = try target.map(SQLSyntax.identifier).joined(separator: ".")
          observation = try await latest(
            from: relation, expression: SQLSyntax.identifier(column), executor: executor)
        } else {
          let catalogKey = catalog?.lowercased() ?? ""
          if hasWatermarks[catalogKey] == nil {
            hasWatermarks[catalogKey] = try await watermarkTableExists(
              catalog: catalog, executor: executor)
          }
          if hasWatermarks[catalogKey] == true {
            let relation = try ([catalog].compactMap { $0 } + ["ops", "arisoo_watermarks"])
              .map(SQLSyntax.identifier).joined(separator: ".")
            let filter = "model = \(SQLSyntax.literal(key))"
            observation = try await latest(
              from: relation, expression: "updated_at", where: filter, executor: executor)
          } else {
            observation = Observation(timestamp: nil, age: nil)
          }
        }
      }

      let age = observation.age ?? observation.timestamp.flatMap { ageMinutes($0, now: now) }
      if entry.slaDisabled {
        let detail = entry.detail ?? "SLA disabled (job status monitored only)"
        observations.append(FreshnessStatus(
          model: entry.name,
          latestTimestamp: observation.timestamp,
          ageMinutes: age,
          maxAgeMinutes: 0,
          isStale: false,
          detail: detail,
          slaDisabled: true
        ))
      } else {
        let stale = entry.stale ?? age.map { $0 > Double(entry.maxAge) } ?? true
        let detail = entry.detail ?? (age == nil ? "No usable freshness observation." : nil)
        observations.append(FreshnessStatus(
          model: entry.name,
          latestTimestamp: observation.timestamp,
          ageMinutes: age,
          maxAgeMinutes: entry.maxAge,
          isStale: stale,
          detail: detail,
          slaDisabled: false
        ))
      }
    }
    return observations.sorted {
      if $0.isStale != $1.isStale { return $0.isStale }
      return $0.model < $1.model
    }
  }

  private struct Observation {
    let timestamp: String?
    let age: Double?
  }

  private struct Expectation {
    let name: String
    let maxAge: Int
    let slaDisabled: Bool
    let observation: Observation?
    let stale: Bool?
    let detail: String?
  }

  private static func expectations(from table: QueryTable) throws -> [String: Expectation] {
    let columns = table.columns.map { $0.name.lowercased() }
    guard let model = columns.firstIndex(of: "model") ?? columns.firstIndex(of: "source"),
      let limit = columns.firstIndex(of: "max_age_minutes")
    else {
      throw ArisooError.invalidData("Freshness expectations require model and max_age_minutes.")
    }

    let timestamp =
      columns.firstIndex(of: "latest_timestamp") ?? columns.firstIndex(of: "last_seen")
    let age = columns.firstIndex(of: "age_minutes")
    let stale = columns.firstIndex(of: "is_stale")
    let disabledCol = columns.firstIndex(of: "disabled") ?? columns.firstIndex(of: "sla_disabled")
    let detail = columns.firstIndex(of: "detail") ?? columns.firstIndex(of: "note")
    var result: [String: Expectation] = [:]
    for row in table.rows {
      func cell(_ index: Int?) -> CellValue? {
        guard let index, row.indices.contains(index), row[index] != .null else { return nil }
        return row[index]
      }
      guard let name = cell(model)?.textRepresentation, !name.isEmpty else {
        throw ArisooError.invalidData("Invalid freshness expectation row.")
      }
      let explicitDisabled: Bool
      if let dCell = cell(disabledCol) {
        switch dCell {
        case .bool(let flag): explicitDisabled = flag
        case .int64(let num): explicitDisabled = num != 0
        default:
          let text = dCell.textRepresentation.lowercased()
          explicitDisabled = text == "true" || text == "1" || text == "yes"
        }
      } else {
        explicitDisabled = false
      }
      let parsedLimit: Int?
      if let rawCell = cell(limit) {
        let rawText = rawCell.textRepresentation.trimmingCharacters(in: .whitespaces)
        if let intVal = Int(rawText) {
          parsedLimit = intVal
        } else if let doubleVal = Double(rawText), doubleVal.isFinite {
          parsedLimit = Int(doubleVal)
        } else {
          throw ArisooError.invalidData("Invalid freshness expectation row.")
        }
      } else {
        parsedLimit = nil
      }
      let slaDisabled = explicitDisabled || parsedLimit == nil || (parsedLimit ?? 0) <= 0
      let maxAge = slaDisabled ? 0 : (parsedLimit ?? 0)
      let observation = timestamp != nil || age != nil || stale != nil
        ? Observation(timestamp: cell(timestamp)?.textRepresentation, age: number(cell(age)))
        : nil
      let isStale: Bool?
      if slaDisabled {
        isStale = false
      } else if case .bool(let value) = cell(stale) {
        isStale = value
      } else {
        isStale = nil
      }
      let entry = Expectation(
        name: name, maxAge: maxAge, slaDisabled: slaDisabled, observation: observation,
        stale: isStale, detail: cell(detail)?.textRepresentation)
      guard result.updateValue(entry, forKey: name.lowercased()) == nil else {
        throw ArisooError.invalidData("Duplicate freshness expectation for '\(name)'.")
      }
    }
    return result
  }

  private static func latest(
    from relation: String,
    expression: String,
    where condition: String? = nil,
    executor: any QueryExecutor
  ) async throws -> Observation {
    let filter = condition.map { " WHERE " + $0 } ?? ""
    let sql = """
      SELECT CAST(latest AS VARCHAR), epoch(CURRENT_TIMESTAMP - latest) / 60.0
      FROM (SELECT MAX(CAST(\(expression) AS TIMESTAMPTZ)) AS latest FROM \(relation)\(filter))
      """
    let table = try await executor.query(sql, budget: .mcpDefault)
    guard let row = table.rows.first, row.count == 2, !table.truncated else {
      throw ArisooError.invalidData("Invalid freshness timestamp result for \(relation).")
    }
    return Observation(timestamp: row[0] == .null ? nil : row[0].textRepresentation,
                       age: number(row[1]))
  }

  private static func watermarkTableExists(
    catalog: String?,
    executor: any QueryExecutor
  ) async throws -> Bool {
    let catalogExpression = catalog.map(SQLSyntax.literal) ?? "current_catalog()"
    let sql = """
      SELECT 1 FROM information_schema.tables
      WHERE lower(table_catalog) = lower(\(catalogExpression))
        AND table_schema = 'ops' AND table_name = 'arisoo_watermarks'
      LIMIT 1
      """
    let table = try await executor.query(sql, budget: .mcpDefault)
    return !table.rows.isEmpty
  }

  private static func number(_ cell: CellValue?) -> Double? {
    guard let cell, let value = Double(cell.textRepresentation), value.isFinite else { return nil }
    return value
  }

  private static func ageMinutes(_ timestamp: String, now: Date) -> Double? {
    let normalized = timestamp.replacing(" ", with: "T", maxReplacements: 1)
    if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(normalized) {
      return now.timeIntervalSince(date) / 60
    }
    if let date = try? Date.ISO8601FormatStyle().parse(normalized) {
      return now.timeIntervalSince(date) / 60
    }
    return nil
  }

  /// Merges authoritative durable SLA overrides (from SQLite `runs.sqlite3`) over seed/table rows.
  public static func mergeSLARecords(
    base: [FreshnessSLARecord],
    overrides: [FreshnessSLARecord]
  ) -> [FreshnessSLARecord] {
    guard !overrides.isEmpty else { return base }
    var byKey: [String: FreshnessSLARecord] = [:]
    for rec in base {
      byKey[rec.source.lowercased()] = rec
    }
    for ov in overrides {
      let key = ov.source.lowercased()
      if let existing = byKey[key] {
        let disabled = ov.slaDisabled || ov.maxAgeMinutes <= 0
        byKey[key] = FreshnessSLARecord(
          source: existing.source,
          job: ov.job ?? existing.job,
          maxAgeMinutes: disabled ? 0 : ov.maxAgeMinutes,
          slaDisabled: disabled,
          note: ov.note ?? existing.note
        )
      } else {
        byKey[key] = ov
      }
    }
    return byKey.values.sorted { $0.source.lowercased() < $1.source.lowercased() }
  }

  /// Merges authoritative durable SLA overrides over evaluated `FreshnessStatus` entries.
  public static func mergeSLAOverrides(
    statuses: [FreshnessStatus],
    overrides: [FreshnessSLARecord]
  ) -> [FreshnessStatus] {
    guard !overrides.isEmpty else { return statuses }
    let map = Dictionary(
      overrides.map { ($0.source.lowercased(), $0) },
      uniquingKeysWith: { _, latest in latest }
    )
    return statuses.map { st in
      guard let ov = map[st.model.lowercased()] else { return st }
      if ov.slaDisabled || ov.maxAgeMinutes <= 0 {
        return FreshnessStatus(
          model: st.model,
          latestTimestamp: st.latestTimestamp,
          ageMinutes: st.ageMinutes,
          maxAgeMinutes: 0,
          isStale: false,
          detail: ov.note ?? "SLA disabled (job status monitored only)",
          slaDisabled: true
        )
      }
      let stale = st.ageMinutes.map { $0 > Double(ov.maxAgeMinutes) } ?? true
      return FreshnessStatus(
        model: st.model,
        latestTimestamp: st.latestTimestamp,
        ageMinutes: st.ageMinutes,
        maxAgeMinutes: ov.maxAgeMinutes,
        isStale: stale,
        detail: ov.note ?? st.detail,
        slaDisabled: false
      )
    }.sorted {
      if $0.isStale != $1.isStale { return $0.isStale }
      return $0.model < $1.model
    }
  }
}
