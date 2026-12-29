import ArisooCore

/// Outcome of applying one declarative rolling retention policy.
public struct RetentionResult: Sendable, Equatable {
  public let table: String
  public let keepDays: Int
  public let deletedRows: Int64

  public init(table: String, keepDays: Int, deletedRows: Int64) {
    self.table = table
    self.keepDays = keepDays
    self.deletedRows = deletedRows
  }
}

/// Operations completed by a DuckLake maintenance run.
public struct MaintenanceReport: Sendable, Equatable {
  public enum Step: String, Sendable {
    case flushInlinedData
    case rewriteDataFiles
    case mergeAdjacentFiles
    case expireSnapshots
    case cleanupOldFiles
  }

  public let alias: String
  public let completedSteps: [Step]
  public let usedDefaultDeleteThreshold: Bool
}

/// Comparison of table contents in two catalogs at the same snapshot.
public struct BackupVerificationReport: Sendable, Equatable {
  public struct Digest: Sendable, Equatable {
    public let rowCount: Int64
    public let rowHash: String
  }

  public struct Table: Sendable, Equatable {
    public let schema: String
    public let name: String
    public let live: Digest?
    public let restored: Digest?

    public var matches: Bool { live == restored }
  }

  public let snapshotVersion: Int64
  public let tables: [Table]

  public var matches: Bool { tables.allSatisfy(\.matches) }
}

/// Alias highlighting Arisoo's pluggable external catalog connector design.
public typealias CatalogConnector = DuckLakeManager

/// Generates trusted attachment SQL and manages external DuckLake, Iceberg, or DuckDB catalogs.
public struct DuckLakeManager: Sendable {
  /// Attaches a DuckLake catalog and sets the session time zone.
  /// Startup SQL may carry credentials for temporary PostgreSQL secrets.
  public static func attachStatements(
    for lake: LakeConfig,
    secretProvider: (any SecretProvider)?,
    readOnly: Bool = false
  ) throws -> [String] {
    try attachStatements(for: lake, secretProvider: secretProvider, readOnly: readOnly, pgUser: nil)
  }

  /// Generates attachment SQL for external catalogs and temporary Parquet views.
  public static func federationAttachStatements(
    for sources: [FederationSource],
    secretProvider: (any SecretProvider)?
  ) throws -> [String] {
    try sources.flatMap { source in
      let alias = identifier(source.name)
      let readOnly = source.readOnly ? ["READ_ONLY"] : []
      switch source.kind {
      case .ducklake:
        let lake = LakeConfig(
          alias: source.name,
          catalogDSN: source.uri,
          dataPath: source.dataPath ?? "",
          passwordSecret: source.passwordSecret
        )
        return try attachStatements(
          for: lake, secretProvider: secretProvider, readOnly: source.readOnly, pgUser: nil,
          setTimeZone: false
        )
      case .iceberg:
        let uri = source.uri.hasPrefix("iceberg:")
          ? String(source.uri.dropFirst("iceberg:".count))
          : source.uri
        let options = (["TYPE iceberg"] + readOnly).joined(separator: ", ")
        return ["LOAD iceberg", "ATTACH \(quote(uri)) AS \(alias) (\(options))"]
      case .postgres:
        let secret = try postgresSecret(
          alias: source.name, key: source.passwordSecret, provider: secretProvider
        )
        let dsn = source.uri.hasPrefix("postgres:") ? String(source.uri.dropFirst(9)) : source.uri
        let options = ["TYPE postgres"] + readOnly
          + (secret.map { ["SECRET \(quote($0.name))"] } ?? [])
        return ["LOAD postgres"] + (secret.map { [$0.sql] } ?? []) + [
          "ATTACH \(quote(dsn)) AS \(alias) (\(options.joined(separator: ", ")))"
        ]
      case .sqlite:
        let options = (["TYPE sqlite"] + readOnly).joined(separator: ", ")
        return ["LOAD sqlite", "ATTACH \(quote(source.uri)) AS \(alias) (\(options))"]
      case .parquet:
        return ["CREATE TEMP VIEW \(alias) AS SELECT * FROM read_parquet(\(quote(source.uri)))"]
      case .clickhouse:
        return ["-- ClickHouse federation requires an HTTP integration."]
      }
    }
  }

  /// Attaches the shared catalog read-only and selects the tenant catalog for this session.
  public static func tenantAttachStatements(
    shared: LakeConfig,
    tenant: TenantConfig,
    secretProvider: (any SecretProvider)?
  ) throws -> [String] {
    try tenantAttachStatements(
      shared: shared, tenant: tenant, secretProvider: secretProvider, readOnly: false,
      sharedReadOnly: true
    )
  }

  /// Sets the access mode of the tenant catalog while keeping the shared catalog read-only.
  public static func tenantAttachStatements(
    shared: LakeConfig,
    tenant: TenantConfig,
    secretProvider: (any SecretProvider)?,
    readOnly: Bool
  ) throws -> [String] {
    try tenantAttachStatements(
      shared: shared, tenant: tenant, secretProvider: secretProvider, readOnly: readOnly,
      sharedReadOnly: true
    )
  }

  /// Sets the access modes of both the tenant catalog and the shared catalog.
  public static func tenantAttachStatements(
    shared: LakeConfig,
    tenant: TenantConfig,
    secretProvider: (any SecretProvider)?,
    readOnly: Bool,
    sharedReadOnly: Bool = true
  ) throws -> [String] {
    var lake = shared
    lake.alias = tenant.catalogAlias
    lake.catalogDSN = tenant.catalogDSN
    lake.dataPath = tenant.dataPath
    lake.passwordSecret = tenant.passwordSecret
    return try attachStatements(
      for: shared, secretProvider: secretProvider, readOnly: sharedReadOnly
    )
      + attachStatements(
        for: lake, secretProvider: secretProvider, readOnly: readOnly, pgUser: tenant.pgUser,
        setTimeZone: false
      )
      + ["USE \(identifier(tenant.catalogAlias))"]
  }

  /// Runs maintenance in order and reports whether the catalog's rewrite threshold was used.
  public static func runMaintenance(
    engine: ArisooEngine,
    alias: String,
    deleteThreshold: Double = 0.25,
    expireDays: Int = 2
  ) async throws -> MaintenanceReport {
    guard (0...1).contains(deleteThreshold), expireDays >= 0 else {
      throw ArisooError.invalidConfig("Invalid DuckLake maintenance threshold or retention.")
    }

    let catalog = quote(alias)
    try await engine.execute("CALL ducklake_flush_inlined_data(\(catalog))")
    let rewrite = "CALL ducklake_rewrite_data_files"
    var usedDefaultDeleteThreshold = false
    do {
      try await engine.execute("\(rewrite)(\(catalog), delete_threshold => \(deleteThreshold))")
    } catch ArisooError.databaseError(let message)
      where message.contains("Binder Error")
        && (message.contains("delete_threshold") || message.hasPrefix("DuckDB Binder Error"))
    {
      try await engine.execute("\(rewrite)(\(catalog))")
      usedDefaultDeleteThreshold = true
    }

    try await engine.execute("CALL ducklake_merge_adjacent_files(\(catalog))")
    let cutoff = "older_than => now() - INTERVAL '\(expireDays) days'"
    try await engine.execute("CALL ducklake_expire_snapshots(\(catalog), \(cutoff))")
    try await engine.execute("CALL ducklake_cleanup_old_files(\(catalog), \(cutoff))")
    return MaintenanceReport(
      alias: alias,
      completedSteps: [
        .flushInlinedData, .rewriteDataFiles, .mergeAdjacentFiles, .expireSnapshots,
        .cleanupOldFiles,
      ],
      usedDefaultDeleteThreshold: usedDefaultDeleteThreshold
    )
  }

  /// Applies declarative rolling retention policies safely before compaction.
  public static func applyRetention(
    engine: ArisooEngine,
    alias: String,
    policies: [RetentionPolicy]
  ) async throws -> [RetentionResult] {
    guard !policies.isEmpty else { return [] }
    let catalogIdent = identifier(alias)
    var results: [RetentionResult] = []
    for policy in policies {
      guard policy.keepDays >= 1 else {
        throw ArisooError.invalidConfig(
          "Retention keep_days must be >= 1 for '\(policy.table)'."
        )
      }
      let tableParts = policy.table.split(separator: ".").map(String.init)
      guard tableParts.count == 2,
        tableParts.allSatisfy({ !$0.isEmpty })
      else {
        throw ArisooError.invalidConfig(
          "Retention table '\(policy.table)' must be in 'schema.table' format."
        )
      }
      let qualified = "\(catalogIdent).\(identifier(tableParts[0])).\(identifier(tableParts[1]))"
      let timeCol = identifier(policy.timeColumn)
      var predicate = "\(timeCol) < current_date - INTERVAL '\(policy.keepDays) DAYS'"
      if let extra = policy.whereClause?.trimmingCharacters(in: .whitespacesAndNewlines),
        !extra.isEmpty
      {
        guard !extra.contains(";"), !extra.contains("--"), !extra.contains("/*") else {
          throw ArisooError.invalidConfig(
            "Retention where clause for '\(policy.table)' must not contain ';' or SQL comments."
          )
        }
        predicate += " AND (\(extra))"
      }
      let countTable = try await engine.query(
        "SELECT count(*)::BIGINT FROM \(qualified) WHERE \(predicate)",
        budget: QueryBudget(maxRows: 1, maxBytes: 256, timeoutSeconds: 120)
      )
      let deletedCount: Int64
      if case .int64(let n) = countTable.rows.first?.first {
        deletedCount = n
      } else {
        deletedCount = 0
      }
      if deletedCount > 0 {
        try await engine.execute(
          "DELETE FROM \(qualified) WHERE \(predicate)",
          timeoutSeconds: 300
        )
      }
      results.append(
        RetentionResult(table: policy.table, keepDays: policy.keepDays, deletedRows: deletedCount)
      )
    }
    return results
  }

  /// Compares the active tables and their row counts and hashes at the requested snapshot.
  public static func verifyBackupRowHashes(
    liveEngine: ArisooEngine,
    liveAlias: String,
    restoredEngine: ArisooEngine,
    restoredAlias: String,
    snapshotVersion: Int64
  ) async throws -> BackupVerificationReport {
    guard snapshotVersion >= 0 else {
      throw ArisooError.invalidConfig("DuckLake snapshot versions must be nonnegative.")
    }
    let liveTables = try await activeTables(liveEngine, alias: liveAlias, version: snapshotVersion)
    let restoredTables = try await activeTables(
      restoredEngine, alias: restoredAlias, version: snapshotVersion
    )
    let names = liveTables.union(restoredTables).sorted {
      ($0.schema, $0.name) < ($1.schema, $1.name)
    }
    var tables: [BackupVerificationReport.Table] = []
    for table in names {
      let live = try await liveTables.contains(table)
        ? digest(liveEngine, alias: liveAlias, table: table, version: snapshotVersion)
        : nil
      let restored = try await restoredTables.contains(table)
        ? digest(restoredEngine, alias: restoredAlias, table: table, version: snapshotVersion)
        : nil
      tables.append(.init(schema: table.schema, name: table.name, live: live, restored: restored))
    }
    return BackupVerificationReport(snapshotVersion: snapshotVersion, tables: tables)
  }

  private struct TableName: Hashable {
    let schema: String
    let name: String
  }

  private static func activeTables(
    _ engine: ArisooEngine,
    alias: String,
    version: Int64
  ) async throws -> Set<TableName> {
    let snapshot = try await engine.query("""
      SELECT snapshot_id FROM ducklake_snapshots(\(quote(alias))) WHERE snapshot_id = \(version)
      """)
    guard snapshot.returnedRows == 1 else {
      throw ArisooError.notFound("DuckLake catalog \(alias) does not contain snapshot \(version).")
    }
    let catalog = identifier("__ducklake_metadata_\(alias)")
    let tables = try await engine.query("""
      SELECT s.schema_name, t.table_name
      FROM \(catalog).ducklake_table AS t
      JOIN \(catalog).ducklake_schema AS s USING (schema_id)
      WHERE t.begin_snapshot <= \(version)
        AND (t.end_snapshot IS NULL OR t.end_snapshot > \(version))
        AND s.begin_snapshot <= \(version)
        AND (s.end_snapshot IS NULL OR s.end_snapshot > \(version))
      """)
    guard !tables.truncated else {
      throw ArisooError.invalidData("DuckLake table listing exceeded the verification budget.")
    }
    return try Set(tables.rows.map { row in
      guard row.count == 2, case .string(let schema) = row[0], case .string(let name) = row[1]
      else {
        throw ArisooError.invalidData("DuckLake returned invalid table metadata.")
      }
      return TableName(schema: schema, name: name)
    })
  }

  private static func digest(
    _ engine: ArisooEngine,
    alias: String,
    table: TableName,
    version: Int64
  ) async throws -> BackupVerificationReport.Digest {
    let name = [alias, table.schema, table.name].map(identifier).joined(separator: ".")
    let result = try await engine.query("""
      SELECT count(*), coalesce(sum(hash(*COLUMNS(*))::HUGEINT), 0)::VARCHAR
      FROM (SELECT * FROM \(name) AT (VERSION => \(version))) AS row_data
      """)
    guard let row = result.rows.first, row.count == 2,
      case .int64(let count) = row[0], case .string(let hash) = row[1], !result.truncated
    else {
      throw ArisooError.invalidData("DuckLake returned an invalid digest for \(name).")
    }
    return .init(rowCount: count, rowHash: hash)
  }

  private static func attachStatements(
    for lake: LakeConfig,
    secretProvider: (any SecretProvider)?,
    readOnly: Bool,
    pgUser: String?,
    setTimeZone: Bool = true
  ) throws -> [String] {
    guard !lake.alias.isEmpty, !lake.catalogDSN.isEmpty else {
      throw ArisooError.invalidConfig("Invalid catalog alias or DSN.")
    }
    let alias = identifier(lake.alias)
    var statements: [String] = []
    switch lake.engine {
    case .ducklake:
      guard lake.inliningRowLimit >= 0 else {
        throw ArisooError.invalidConfig("Invalid DuckLake inlining limit.")
      }
      let dsn =
        lake.catalogDSN.hasPrefix("ducklake:") ? lake.catalogDSN : "ducklake:\(lake.catalogDSN)"
      statements.append("LOAD ducklake")
      var options = ["DATA_INLINING_ROW_LIMIT \(lake.inliningRowLimit)"]
      if !lake.dataPath.isEmpty { options.insert("DATA_PATH \(quote(lake.dataPath))", at: 0) }
      if dsn.hasPrefix("ducklake:postgres:") {
        statements.append("LOAD postgres")
        if let secret = try postgresSecret(
          alias: lake.alias, key: lake.passwordSecret, provider: secretProvider, user: pgUser
        ) {
          statements.append(secret.sql)
          options.append("META_SECRET \(quote(secret.name))")
        }
      }
      if readOnly { options.append("READ_ONLY") }
      if lake.automaticMigration { options.append("AUTOMATIC_MIGRATION true") }
      statements.append("ATTACH \(quote(dsn)) AS \(alias) (\(options.joined(separator: ", ")))")
    case .iceberg:
      let uri = lake.catalogDSN.hasPrefix("iceberg:")
        ? String(lake.catalogDSN.dropFirst("iceberg:".count))
        : lake.catalogDSN
      statements.append("LOAD iceberg")
      var options = ["TYPE iceberg"]
      if let key = lake.passwordSecret,
        let token = try (secretProvider ?? EnvSecretProvider()).secret(named: key),
        !token.isEmpty
      {
        let secretName = "arisoo_iceberg_\(lake.alias)"
        statements.append(
          "CREATE OR REPLACE TEMPORARY SECRET \(identifier(secretName)) "
            + "(TYPE iceberg, TOKEN \(quote(token)))"
        )
        options.append("SECRET \(quote(secretName))")
      }
      if readOnly { options.append("READ_ONLY") }
      statements.append("ATTACH \(quote(uri)) AS \(alias) (\(options.joined(separator: ", ")))")
    case .duckdb:
      let options = readOnly ? " (READ_ONLY)" : ""
      statements.append("ATTACH \(quote(lake.catalogDSN)) AS \(alias)\(options)")
    case .memory:
      statements.append("ATTACH ':memory:' AS \(alias)")
    }
    if setTimeZone {
      statements.append("USE \(alias)")
      statements.append("SET TimeZone = \(quote(lake.timezone))")
    }
    return statements
  }

  private static func postgresSecret(
    alias: String,
    key: String?,
    provider: (any SecretProvider)?,
    user: String? = nil
  ) throws -> (name: String, sql: String)? {
    var options = ["TYPE postgres"]
    if let user { options.append("USER \(quote(user))") }
    let lookup = key ?? "PGPASSWORD"
    let password: String? = try (provider ?? EnvSecretProvider()).secret(named: lookup)
    if let password, !password.isEmpty {
      options.append("PASSWORD \(quote(password))")
    } else if let key {
      throw ArisooError.secretNotFound(key)
    }
    guard options.count > 1 else { return nil }

    // An explicit secret per alias keeps credentials isolated without modifying process PGPASSWORD.
    let name = "arisoo_pg_\(alias)"
    let parameters = options.joined(separator: ", ")
    let sql = "CREATE OR REPLACE TEMPORARY SECRET \(identifier(name)) (\(parameters))"
    return (name, sql)
  }

  private static func quote(_ value: String) -> String { ArisooEngine.sqlSingleQuoted(value) }

  private static func identifier(_ value: String) -> String { ArisooEngine.sqlIdentifier(value) }
}
