import ArisooCore
import ArisooEngine
import ArisooOrchestrator
import ArisooPolyglot
import ArisooSQL
import Foundation

/// Shared PostgreSQL CLI helper that works via local libpq binaries or `docker exec <container>`.
enum PostgresCLI {
  struct Connection: Sendable {
    let host: String
    let port: String
    let dbname: String
    let user: String
    let container: String?

    static func parse(dsn: String, container: String?) -> Connection {
      let raw = dsn.hasPrefix("ducklake:") ? String(dsn.dropFirst("ducklake:".count)) : dsn
      let body = raw.hasPrefix("postgres:") ? String(raw.dropFirst("postgres:".count)) : raw
      var kv: [String: String] = [:]
      for part in body.split(whereSeparator: { $0.isWhitespace }) {
        let pair = part.split(separator: "=", maxSplits: 1)
        if pair.count == 2 {
          kv[String(pair[0])] = String(pair[1])
        }
      }
      return Connection(
        host: kv["host"] ?? "127.0.0.1",
        port: kv["port"] ?? "5432",
        dbname: kv["dbname"] ?? "postgres",
        user: kv["user"] ?? "postgres",
        container: container?.isEmpty == false ? container : nil
      )
    }
  }

  static func findDocker() -> String? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let candidates = [
      "\(home)/.orbstack/bin/docker",
      "/opt/homebrew/bin/docker",
      "/usr/local/bin/docker",
      "/usr/bin/docker",
    ]
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  static func findTool(_ name: String) -> String? {
    let candidates = [
      "/opt/homebrew/opt/libpq/bin/\(name)",
      "/opt/homebrew/bin/\(name)",
      "/usr/local/bin/\(name)",
      "/usr/bin/\(name)",
    ]
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  static func run(
    tool: String,
    args: [String],
    conn: Connection,
    password: String?,
    pgOptions: String? = nil,
    stdoutToFile: URL? = nil,
    stdinFile: URL? = nil
  ) throws -> (exitCode: Int32, stdout: String, stderr: String) {
    let proc = Process()
    var env = ProcessInfo.processInfo.environment
    if let password { env["PGPASSWORD"] = password }
    if let pgOptions { env["PGOPTIONS"] = pgOptions }

    if let container = conn.container {
      guard let docker = findDocker() else {
        throw ArisooError.executionFailed("docker executable not found for container '\(container)'.")
      }
      proc.executableURL = URL(fileURLWithPath: docker)
      var execArgs = ["exec"]
      if stdinFile != nil { execArgs.append("-i") }
      if let pgOptions {
        execArgs += ["-e", "PGOPTIONS=\(pgOptions)"]
      }
      if let password {
        execArgs += ["-e", "PGPASSWORD=\(password)"]
      }
      execArgs += [container, tool] + args
      proc.arguments = execArgs
    } else {
      guard let bin = findTool(tool) else {
        throw ArisooError.executionFailed(
          "\(tool) not found locally and no --pg-container / ARISOO_PG_CONTAINER specified."
        )
      }
      proc.executableURL = URL(fileURLWithPath: bin)
      proc.arguments = args
    }
    proc.environment = env

    let outPipe = Pipe()
    let errPipe = Pipe()
    var fileOutHandle: FileHandle?
    if let stdoutToFile {
      FileManager.default.createFile(atPath: stdoutToFile.path, contents: nil)
      fileOutHandle = try FileHandle(forWritingTo: stdoutToFile)
      proc.standardOutput = fileOutHandle
    } else {
      proc.standardOutput = outPipe
    }
    if let stdinFile {
      proc.standardInput = try FileHandle(forReadingFrom: stdinFile)
    }
    proc.standardError = errPipe

    try proc.run()
    let outData = stdoutToFile == nil ? outPipe.fileHandleForReading.readDataToEndOfFile() : Data()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    try? fileOutHandle?.close()
    return (
      proc.terminationStatus,
      String(decoding: outData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
      String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    )
  }

  static func queryScalar(
    _ sql: String,
    conn: Connection,
    password: String?,
    dbnameOverride: String? = nil,
    pgOptions: String? = "-c lock_timeout=3000 -c statement_timeout=120000"
  ) throws -> String {
    let db = dbnameOverride ?? conn.dbname
    var args = ["-v", "ON_ERROR_STOP=1", "-qtAX", "-U", conn.user, "-d", db, "-c", sql]
    if conn.container == nil {
      args = ["-h", conn.host, "-p", conn.port] + args
    }
    let res = try run(tool: "psql", args: args, conn: conn, password: password, pgOptions: pgOptions)
    guard res.exitCode == 0 else {
      throw ArisooError.executionFailed("psql failed (rc=\(res.exitCode)): \(res.stderr.prefix(300))")
    }
    return res.stdout
  }
}

/// Built-in Swift job: runs DuckLake flush, compaction, snapshot expiration, and cleanup.
struct MaintenanceJob: ArisooJob {
  let id = "arisoo:maintenance"
  let makeEngine: @Sendable (Bool) throws -> ArisooEngine
  let alias: String
  var retention: [RetentionPolicy] = []

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    let start = ContinuousClock.now
    let threshold = context.params["delete_threshold"].flatMap(Double.init) ?? 0.25
    let expireDays = context.params["expire_days"].flatMap(Int.init) ?? 2
    let engine = try makeEngine(false)
    let retentionResults: [RetentionResult]
    let report: MaintenanceReport
    do {
      retentionResults = try await DuckLakeManager.applyRetention(
        engine: engine,
        alias: alias,
        policies: retention
      )
      report = try await DuckLakeManager.runMaintenance(
        engine: engine,
        alias: alias,
        deleteThreshold: threshold,
        expireDays: expireDays
      )
    } catch {
      await engine.close()
      throw error
    }
    await engine.close()
    let elapsed = start.duration(to: .now).components
    let ms = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
    let totalDeleted = retentionResults.reduce(Int64(0)) { $0 + $1.deletedRows }
    let retNote = retentionResults.isEmpty
      ? ""
      : " retention_deleted=\(totalDeleted)"
    return JobExecutionResult(
      ok: true,
      exitCode: 0,
      summary: "maintenance(\(report.alias)): \(report.completedSteps.map(\.rawValue).joined(separator: ","))\(retNote)",
      rowsProcessed: totalDeleted > 0 ? Int(totalDeleted) : nil,
      durationMs: ms
    )
  }
}

/// Built-in Swift job: vacuums DuckLake PostgreSQL metadata catalog tables safely.
struct CatalogVacuumJob: ArisooJob {
  let id = "arisoo:catalog_vacuum"
  let catalogDSN: String
  let passwordSecret: String?
  let defaultContainer: String?

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    let start = ContinuousClock.now
    let container = context.params["pg_container"]
      ?? ProcessInfo.processInfo.environment["ARISOO_PG_CONTAINER"]
      ?? defaultContainer
    let conn = PostgresCLI.Connection.parse(dsn: catalogDSN, container: container)
    let password = try passwordSecret.flatMap { try secrets.secret(named: $0) }
      ?? (try? secrets.secret(named: "PGPASSWORD"))

    let beforeStr = try PostgresCLI.queryScalar(
      "SELECT pg_database_size(current_database());", conn: conn, password: password
    )
    guard let beforeBytes = Int64(beforeStr) else {
      throw ArisooError.executionFailed("Invalid catalog size returned: '\(beforeStr)'")
    }

    let tables = [
      "ducklake_snapshot",
      "ducklake_snapshot_changes",
      "ducklake_files_scheduled_for_deletion",
    ]
    for table in tables {
      _ = try PostgresCLI.queryScalar(
        "VACUUM (ANALYZE) \(table);", conn: conn, password: password
      )
    }

    let bloatedRaw = try PostgresCLI.queryScalar(
      """
      SELECT relname FROM pg_stat_user_tables
      WHERE n_dead_tup > 100000 AND n_dead_tup > n_live_tup / 5
        AND relname IN ('ducklake_snapshot', 'ducklake_snapshot_changes', 'ducklake_files_scheduled_for_deletion');
      """,
      conn: conn,
      password: password
    )
    let bloated = bloatedRaw.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
    for table in bloated {
      guard tables.contains(table) else { continue }
      _ = try PostgresCLI.queryScalar(
        "VACUUM (FULL, ANALYZE) \(table);", conn: conn, password: password
      )
    }

    let afterStr = try PostgresCLI.queryScalar(
      "SELECT pg_database_size(current_database());", conn: conn, password: password
    )
    let snapsStr = try PostgresCLI.queryScalar(
      "SELECT count(*) FROM ducklake_snapshot;", conn: conn, password: password
    )
    let afterBytes = Int64(afterStr) ?? beforeBytes
    let freedMB = Double(beforeBytes - afterBytes) / 1_048_576.0
    let afterMB = Double(afterBytes) / 1_048_576.0
    let elapsed = start.duration(to: .now).components
    let ms = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
    let fullNote = bloated.isEmpty ? "none" : bloated.joined(separator: ",")
    return JobExecutionResult(
      ok: true,
      exitCode: 0,
      summary: String(
        format: "vacuum ok freed=%.1fMB catalog=%.1fMB snapshots=%@ full=%@",
        freedMB, afterMB, snapsStr, fullNote
      ),
      rowsProcessed: Int(snapsStr),
      durationMs: ms
    )
  }
}

/// Built-in Swift job: materializes `<alias>.ops.data_freshness` from declarative `[[freshness]]` config.
struct DataFreshnessJob: ArisooJob {
  let id = "arisoo:data_freshness"
  let makeEngine: @Sendable (Bool) throws -> ArisooEngine
  let alias: String
  let sources: [FreshnessSourceSpec]
  let expectationsTable: String?
  var ledgerPath: String? = nil

  private func resolveLedgerPath(configDir: String) -> String? {
    if let explicit = ledgerPath, !explicit.isEmpty { return explicit }
    let tomlURL = URL(fileURLWithPath: configDir).appendingPathComponent("arisoo.toml")
    if let data = try? Data(contentsOf: tomlURL),
      let text = String(data: data, encoding: .utf8),
      let cfg = try? ArisooConfig.parse(toml: text, baseDirectory: configDir)
    {
      let candidate = URL(fileURLWithPath: cfg.resolvedPath(cfg.lake.stateDirectory))
        .appendingPathComponent("runs.sqlite3").path
      if FileManager.default.fileExists(atPath: candidate) { return candidate }
    }
    let fallback = URL(fileURLWithPath: configDir)
      .appendingPathComponent("state/runs.sqlite3").path
    return FileManager.default.fileExists(atPath: fallback) ? fallback : nil
  }

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    guard !sources.isEmpty else {
      return JobExecutionResult(
        ok: true,
        exitCode: 0,
        summary: "data_freshness skipped: no [[freshness]] sources configured",
        rowsProcessed: 0,
        durationMs: 0
      )
    }
    let start = ContinuousClock.now
    let ident = ArisooEngine.sqlIdentifier(alias)
    let q = ArisooEngine.sqlSingleQuoted
    let target = "\(ident).ops.data_freshness"
    let unionSQL = sources.enumerated().map { idx, entry in
      let prefix = idx == 0 ? "SELECT" : "UNION ALL SELECT"
      return "\(prefix) \(q(entry.source)) AS source, (SELECT \(entry.timestampExpr) FROM \(ident).\(entry.source)) AS last_data"
    }.joined(separator: "\n")

    let createSQL: String
    if let expTable = expectationsTable?.trimmingCharacters(in: .whitespacesAndNewlines),
      !expTable.isEmpty
    {
      let expParts = expTable.split(separator: ".").map(String.init)
      let qualifiedExp = expParts.map(ArisooEngine.sqlIdentifier).joined(separator: ".")
      createSQL = """
        CREATE OR REPLACE TABLE \(target) AS
        WITH src AS (
        \(unionSQL)
        ),
        runs AS (
            SELECT r.job, max(r.ts) AS last_ok
            FROM \(ident).ops.job__runs r
            WHERE r.status = 'ok'
              AND r.ts > now() - INTERVAL 30 DAY
              AND r.job IN (SELECT job FROM \(ident).\(qualifiedExp))
            GROUP BY r.job
        ),
        seen AS (
            SELECT e.source, e.job, e.max_age_minutes, s.last_data,
                   greatest(s.last_data, r.last_ok) AS last_seen
            FROM \(ident).\(qualifiedExp) e
            LEFT JOIN src s ON s.source = e.source
            LEFT JOIN runs r ON r.job = e.job
        )
        SELECT source,
               job,
               last_seen,
               last_data,
               max_age_minutes,
               round(epoch(now() - last_seen) / 60.0, 1)                         AS age_minutes,
               CASE
                 WHEN max_age_minutes IS NULL OR max_age_minutes <= 0 THEN FALSE
                 ELSE coalesce(epoch(now() - last_seen) / 60.0 > max_age_minutes, TRUE)
               END                                                               AS is_stale
        FROM seen
        """
    } else {
      let metaRows = sources.enumerated().map { idx, entry in
        let prefix = idx == 0 ? "SELECT" : "UNION ALL SELECT"
        let jobSQL = entry.job.map(q) ?? "NULL::VARCHAR"
        let maxAgeSQL = entry.maxAgeMinutes.map(String.init) ?? "1440"
        return "\(prefix) \(q(entry.source)) AS source, \(jobSQL) AS job, \(maxAgeSQL)::INT AS max_age_minutes"
      }.joined(separator: "\n")
      createSQL = """
        CREATE OR REPLACE TABLE \(target) AS
        WITH cfg AS (
        \(metaRows)
        ),
        src AS (
        \(unionSQL)
        ),
        seen AS (
            SELECT c.source, c.job, c.max_age_minutes, s.last_data, s.last_data AS last_seen
            FROM cfg c
            LEFT JOIN src s ON s.source = c.source
        )
        SELECT source,
               job,
               last_seen,
               last_data,
               max_age_minutes,
               round(epoch(now() - last_seen) / 60.0, 1)                         AS age_minutes,
               CASE
                 WHEN max_age_minutes IS NULL OR max_age_minutes <= 0 THEN FALSE
                 ELSE coalesce(epoch(now() - last_seen) / 60.0 > max_age_minutes, TRUE)
               END                                                               AS is_stale
        FROM seen
        """
    }

    let engine = try makeEngine(false)
    let total: Int
    let stale: Int
    do {
      do {
        try await engine.execute(createSQL, timeoutSeconds: 180)
      } catch {
        let lower = error.localizedDescription.lowercased()
        var isView = lower.contains("type view") || lower.contains("is a view")
          || lower.contains("existing view")
        if !isView, lower.contains("error 13") || lower.contains("catalog error") {
          let probe = """
            SELECT table_type FROM information_schema.tables
            WHERE lower(table_catalog) = \(q(alias.lowercased()))
              AND lower(table_schema) = 'ops'
              AND lower(table_name) = 'data_freshness'
            LIMIT 1
            """
          if let info = try? await engine.query(
            probe, budget: QueryBudget(maxRows: 1, maxBytes: 128, timeoutSeconds: 10)),
            case .string(let tableType) = info.rows.first?.first
          {
            isView = tableType.uppercased() == "VIEW"
          }
        }
        guard isView else { throw error }
        try await engine.execute("DROP VIEW IF EXISTS \(target)", timeoutSeconds: 30)
        try await engine.execute(createSQL, timeoutSeconds: 180)
      }
      // Authoritative durable SLA overrides from SQLite ledger survive CSV/seed reloads.
      if let sqlitePath = resolveLedgerPath(configDir: context.configDir),
        let ledger = try? RunLedger(path: sqlitePath),
        let overrides = try? await ledger.listFreshnessSLAs(),
        !overrides.isEmpty
      {
        for ov in overrides {
          let disabled = ov.slaDisabled || ov.maxAgeMinutes <= 0
          let maxAgeSQL = disabled ? "NULL" : String(ov.maxAgeMinutes)
          let staleExpr = disabled
            ? "FALSE"
            : "coalesce(age_minutes > \(ov.maxAgeMinutes), TRUE)"
          var sets = ["max_age_minutes = \(maxAgeSQL)", "is_stale = \(staleExpr)"]
          if let job = ov.job?.trimmingCharacters(in: .whitespacesAndNewlines), !job.isEmpty {
            sets.append("job = \(q(job))")
          }
          try? await engine.execute(
            "UPDATE \(target) SET \(sets.joined(separator: ", ")) WHERE lower(source) = lower(\(q(ov.source)))",
            timeoutSeconds: 15
          )
        }
      }
      let summaryTable = try await engine.query(
        "SELECT count(*)::BIGINT, coalesce(sum(CASE WHEN is_stale THEN 1 ELSE 0 END), 0)::BIGINT FROM \(target)",
        budget: QueryBudget(maxRows: 1, maxBytes: 256, timeoutSeconds: 30)
      )
      if case .int64(let n) = summaryTable.rows.first?[0] { total = Int(n) } else { total = 0 }
      if case .int64(let s) = summaryTable.rows.first?[1] { stale = Int(s) } else { stale = 0 }
    } catch {
      await engine.close()
      throw error
    }
    await engine.close()
    let elapsed = start.duration(to: .now).components
    let ms = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
    return JobExecutionResult(
      ok: true,
      exitCode: 0,
      summary: "data_freshness ok: \(total) sources, \(stale) stale",
      rowsProcessed: total,
      durationMs: ms
    )
  }
}

/// Built-in Swift job: compares declared Arisoo SQL models against live DuckLake catalog objects.
struct LakeDriftJob: ArisooJob {
  let id = "arisoo:lake_drift"
  let config: ArisooConfig
  let makeEngineForScope: @Sendable (TenantScope, Bool) throws -> ArisooEngine

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    let start = ContinuousClock.now
    let strictSchemas = Self.parseCSVSet(context.params["strict_schemas"])
    let tenantStrictSchemas = Self.parseCSVSet(context.params["tenant_strict_schemas"])
    let ignoredObjects = Self.parseCSVSet(context.params["ignore_objects"])
    let includeTenants = Self.parseBool(context.params["include_tenants"], default: true)

    let models = try SQLModelParser.loadModels(from: config.resolvedPath(config.lake.modelsDirectory))
    var reports: [CatalogDriftReport] = []

    let sharedExpected = LakeDriftChecker.expectedModels(allModels: models, scope: .shared)
    let sharedEngine = try makeEngineForScope(.shared, true)
    do {
      reports.append(
        try await LakeDriftChecker.checkCatalog(
          alias: config.lake.alias,
          expectedModels: sharedExpected,
          executor: sharedEngine,
          strictSchemas: strictSchemas,
          ignoredObjects: ignoredObjects
        )
      )
    } catch {
      await sharedEngine.close()
      throw error
    }
    await sharedEngine.close()

    if includeTenants {
      for id in config.tenants.keys.sorted() {
        guard let tenantCfg = config.tenants[id] else { continue }
        let enabledDomains: Set<String>? = tenantCfg.domains.isEmpty
          ? nil
          : Set(tenantCfg.domains.map { $0.lowercased() })
        let expected = LakeDriftChecker.expectedModels(
          allModels: models,
          scope: .tenant(id),
          enabledDomains: enabledDomains
        )
        let tenantEngine = try makeEngineForScope(.tenant(id), true)
        do {
          reports.append(
            try await LakeDriftChecker.checkCatalog(
              alias: tenantCfg.catalogAlias,
              expectedModels: expected,
              executor: tenantEngine,
              strictSchemas: tenantStrictSchemas,
              ignoredObjects: ignoredObjects
            )
          )
        } catch {
          await tenantEngine.close()
          throw error
        }
        await tenantEngine.close()
      }
    }

    let report = LakeDriftReport(catalogs: reports)
    let summary = report.compactSummary()
    let elapsed = start.duration(to: .now).components
    let ms = Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
    return JobExecutionResult(
      ok: report.isClean,
      exitCode: report.isClean ? 0 : 1,
      summary: summary,
      errorDetail: report.isClean ? nil : summary,
      rowsProcessed: report.totalChecked,
      durationMs: ms
    )
  }

  private static func parseCSVSet(_ raw: String?) -> Set<String> {
    guard let raw, !raw.isEmpty else { return [] }
    return Set(
      raw.split(separator: ",")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        .filter { !$0.isEmpty }
    )
  }

  private static func parseBool(_ raw: String?, default defaultValue: Bool) -> Bool {
    guard let raw else { return defaultValue }
    switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
    case "1", "true", "yes", "on": return true
    case "0", "false", "no", "off": return false
    default: return defaultValue
    }
  }
}

/// Best-effort mirroring of completed native SQL/Swift runs into `<alias>.ops.job__runs`.
func mirrorJobRunToLake(
  record: JobRunRecord,
  catalogAlias: String,
  makeEngine: @Sendable (Bool) throws -> ArisooEngine
) async {
  let status: String
  switch record.status {
  case .succeeded: status = "ok"
  case .failed, .timedOut: status = "error"
  case .skipped: status = "skipped"
  case .running: return
  }
  let q = ArisooEngine.sqlSingleQuoted
  let alias = ArisooEngine.sqlIdentifier(catalogAlias)
  let detail = (record.summary ?? record.errorDetail ?? "").prefix(400)
  let ts = record.startedAt.ISO8601Format()
  let durationMs = Int64(record.durationMs ?? 0)
  let sql = """
    CREATE SCHEMA IF NOT EXISTS \(alias).ops;
    CREATE TABLE IF NOT EXISTS \(alias).ops.job__runs (
      ts TIMESTAMPTZ, job VARCHAR, status VARCHAR, rows_out BIGINT, duration_ms BIGINT, detail VARCHAR
    );
    INSERT INTO \(alias).ops.job__runs (ts, job, status, rows_out, duration_ms, detail)
    VALUES (TIMESTAMPTZ \(q(ts)), \(q(record.jobID)), \(q(status)), 0, \(durationMs), \(q(String(detail))))
    """
  do {
    let engine = try makeEngine(false)
    do {
      try await engine.execute(sql)
    } catch {
      await engine.close()
      throw error
    }
    await engine.close()
  } catch {
    fputs("Warning: failed to mirror job run '\(record.jobID)' to ops.job__runs: \(error.localizedDescription)\n", stderr)
  }
}
