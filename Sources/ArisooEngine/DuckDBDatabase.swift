import ArisooCore
import CDuckDB
import Dispatch
import Foundation
import Synchronization

/// Redacts credentials from DuckDB diagnostics while preserving actionable SQL error details.
public enum DuckDBErrorSanitizer {
  private static let rules: [(regex: NSRegularExpression, template: String)] = {
    let defs: [(String, String)] = [
      // URI credentials: postgres://user:pass@host/db
      (#"(?i)([a-z][a-z0-9+.-]*://[^/\s:@'"]+:)[^@/\s'"]+@"#, "$1[REDACTED]@"),
      // Key/value credentials: password=..., secret: ..., token='...', PGPASSWORD=...
      (
        #"(?i)\b(password|passwd|pgpassword|secret|token|api_key|apikey|access_key_id|secret_access_key|secret_key|access_key|client_secret)\s*([=:])\s*('(?:''|[^'])*'|"(?:""|[^"])*"|[^\s,;)]+)"#,
        "$1$2[REDACTED]"
      ),
      // DuckDB SQL clause credentials: PASSWORD '...', TOKEN '...'
      (
        #"(?i)\b(password|passwd|pgpassword|token|api_key|apikey|access_key_id|secret_access_key|client_secret)\s+('(?:''|[^'])*'|"(?:""|[^"])*")(?=\s|,|\)|;|$)"#,
        "$1 '[REDACTED]'"
      ),
      // Bearer tokens
      (#"(?i)\b(bearer)\s+[A-Za-z0-9\-._~+/]+=*"#, "$1 [REDACTED]"),
    ]
    return defs.compactMap { pattern, template in
      (try? NSRegularExpression(pattern: pattern)).map { ($0, template) }
    }
  }()

  private static let secretLiteralRegex = try? NSRegularExpression(
    pattern: #"(?i)\b(?:password|passwd|pgpassword|token|api_key|apikey|access_key_id|secret_access_key|client_secret)\s*(?:=|\s)\s*'((?:''|[^'])*)'"#
  )

  /// Extracts quoted literal credential values from startup SQL statements for extra scrubbing.
  public static func extractSecretLiterals(from statements: [String]) -> [String] {
    guard let regex = secretLiteralRegex else { return [] }
    var secrets: Set<String> = []
    for sql in statements {
      let ns = sql as NSString
      let range = NSRange(location: 0, length: ns.length)
      for match in regex.matches(in: sql, range: range) where match.numberOfRanges >= 2 {
        let raw = ns.substring(with: match.range(at: 1))
        let unescaped = raw.replacing("''", with: "'")
        if !unescaped.isEmpty { secrets.insert(unescaped) }
        if !raw.isEmpty { secrets.insert(raw) }
      }
    }
    return secrets.sorted { $0.utf8.count > $1.utf8.count }
  }

  /// Sanitizes a DuckDB error message, redacting credentials while keeping error types and line info.
  public static func sanitize(_ message: String, additionalSecrets: [String] = []) -> String {
    var result = message
    for secret in additionalSecrets where !secret.isEmpty {
      result = result.replacing(secret, with: "[REDACTED]")
    }
    for (regex, template) in rules {
      let range = NSRange(result.startIndex..., in: result)
      result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: template)
    }
    return result
  }
}

/// Owns the DuckDB database. Each connection retains its database until it disconnects.
public final class DuckDBDatabase: @unchecked Sendable {
  // DuckDB supports connecting to the same database from multiple threads.
  private let handle: duckdb_database

  /// Opens a database with explicit worker and memory limits.
  public init(path: String? = nil, threads: Int = 2, memoryLimit: String = "512MB") throws {
    guard threads > 0, path?.utf8.contains(0) != true, !memoryLimit.utf8.contains(0) else {
      throw ArisooError.invalidConfig("Invalid DuckDB path, thread count, or memory limit.")
    }

    var config: duckdb_config?
    defer { duckdb_destroy_config(&config) }
    guard duckdb_create_config(&config) == DuckDBSuccess else {
      throw ArisooError.databaseError("Could not allocate DuckDB configuration.")
    }
    guard duckdb_set_config(config, "threads", String(threads)) == DuckDBSuccess,
      duckdb_set_config(config, "memory_limit", memoryLimit) == DuckDBSuccess
    else {
      throw ArisooError.invalidConfig("Invalid DuckDB thread count or memory limit.")
    }

    var database: duckdb_database?
    var diagnostic: UnsafeMutablePointer<CChar>?
    defer { duckdb_free(diagnostic) }
    guard duckdb_open_ext(path ?? ":memory:", &database, config, &diagnostic) == DuckDBSuccess,
      let database
    else {
      duckdb_close(&database)
      let message = diagnostic.map { String(cString: $0) } ?? "Could not open DuckDB."
      throw ArisooError.databaseError(message)
    }
    handle = database
  }

  deinit {
    var database: duckdb_database? = handle
    duckdb_close(&database)
  }

  /// Opens an independent session on this database.
  public func connect(redactedSecrets: [String] = []) throws -> DuckDBConnection {
    var connection: duckdb_connection?
    guard duckdb_connect(handle, &connection) == DuckDBSuccess, let connection else {
      duckdb_disconnect(&connection)
      throw ArisooError.databaseError("Could not open a DuckDB connection.")
    }
    return DuckDBConnection(database: self, connection: connection, redactedSecrets: redactedSecrets)
  }
}

/// Serializes statements on a DuckDB session. Only interruption may overlap a statement.
public final class DuckDBConnection: @unchecked Sendable {
  private let database: DuckDBDatabase
  private let handle: duckdb_connection
  private let statementLock = NSLock()
  private let redactedSecrets: [String]

  fileprivate init(
    database: DuckDBDatabase,
    connection: duckdb_connection,
    redactedSecrets: [String] = []
  ) {
    self.database = database
    handle = connection
    self.redactedSecrets = redactedSecrets
  }

  deinit {
    var connection: duckdb_connection? = handle
    duckdb_disconnect(&connection)
  }

  /// Asks DuckDB to interrupt the current statement.
  public func interrupt() {
    duckdb_interrupt(handle)
  }

  /// Runs one statement and returns rows within the given byte, row, and time limits.
  public func query(_ sql: String, budget: QueryBudget = .internalDefault) throws -> QueryTable {
    try query(sql, budget: budget, showDiagnostics: true)
  }

  /// Executes SQL and discards any result.
  public func execute(_ sql: String) throws {
    try execute(sql, timeoutSeconds: 300, showDiagnostics: true)
  }

  func query(
    _ sql: String, budget: QueryBudget, showDiagnostics: Bool, bindings: [CellValue] = []
  ) throws -> QueryTable {
    try run(sql, timeoutSeconds: budget.timeoutSeconds) { start, checkTimeout in
      var statement: duckdb_prepared_statement?
      defer { duckdb_destroy_prepare(&statement) }
      guard duckdb_prepare(handle, sql, &statement) == DuckDBSuccess else {
        throw statementError(duckdb_prepare_error(statement), showDiagnostics: showDiagnostics)
      }

      guard duckdb_nparams(statement) == bindings.count else {
        throw ArisooError.invalidSQL("Incorrect number of SQL parameters.")
      }
      for (offset, binding) in bindings.enumerated() {
        let index = idx_t(offset + 1)
        let status: duckdb_state
        switch binding {
        case .null: status = duckdb_bind_null(statement, index)
        case .bool(let value): status = duckdb_bind_boolean(statement, index, value)
        case .int64(let value): status = duckdb_bind_int64(statement, index, value)
        case .double(let value): status = duckdb_bind_double(statement, index, value)
        case .string(let value):
          status = duckdb_bind_varchar_length(statement, index, value, idx_t(value.utf8.count))
        }
        guard status == DuckDBSuccess else {
          throw statementError(duckdb_prepare_error(statement), showDiagnostics: showDiagnostics)
        }
      }

      let types = (0..<duckdb_prepared_statement_column_count(statement)).map {
        duckdb_prepared_statement_column_type(statement, $0)
      }
      var projection: duckdb_prepared_statement?
      defer { duckdb_destroy_prepare(&projection) }
      // Bind casts by position to preserve queries with duplicate output names.
      if bindings.isEmpty,
        duckdb_prepared_statement_type(statement) == DUCKDB_STATEMENT_TYPE_SELECT,
        types.contains(where: { !$0.supportsDirectDecoding })
      {
        let aliases = types.indices.map { "c\($0)" }
        let expressions = zip(types, aliases).map { type, alias in
          type.supportsDirectDecoding ? alias : "CAST(\(alias) AS VARCHAR)"
        }
        let source = ArisooEngine.sqlSingleQuoted(sql)
        let castSQL = """
          SELECT \(expressions.joined(separator: ", "))
          FROM query(\(source)) AS result(\(aliases.joined(separator: ", ")))
          """
        try checkTimeout()
        guard duckdb_prepare(handle, castSQL, &projection) == DuckDBSuccess else {
          throw statementError(duckdb_prepare_error(projection), showDiagnostics: showDiagnostics)
        }
      }

      var result = duckdb_result()
      defer { duckdb_destroy_result(&result) }
      try checkTimeout()
      guard duckdb_execute_prepared_streaming(projection ?? statement, &result) == DuckDBSuccess
      else {
        throw resultError(&result, showDiagnostics: showDiagnostics)
      }

      let columns = (0..<duckdb_column_count(&result)).map { index in
        let name: UnsafePointer<CChar>?
        if projection != nil {
          name = duckdb_prepared_statement_column_name(statement, index)
        } else {
          name = duckdb_column_name(&result, index)
        }
        defer {
          // The prepared-statement name API allocates its result. The result API borrows it.
          if projection != nil { duckdb_free(UnsafeMutableRawPointer(mutating: name)) }
        }
        let type = projection == nil ? duckdb_column_type(&result, index) : types[Int(index)]
        return ColumnMeta(name: name.map { String(cString: $0) } ?? "", type: type.columnName)
      }
      var rows: [[CellValue]] = []
      var bytes = 0
      var truncated = false

      // One lookahead is needed at an exact chunk boundary to distinguish EOF from a row cap.
      chunks: while let next = duckdb_fetch_chunk(result) {
        var chunk: duckdb_data_chunk? = next
        defer { duckdb_destroy_data_chunk(&chunk) }
        try checkTimeout()
        let count = duckdb_data_chunk_get_size(chunk)
        let vectors = try columns.indices.map {
          try ResultVector(result: &result, chunk: chunk, index: $0)
        }
        for index in 0..<count {
          guard rows.count < budget.maxRows else {
            truncated = true
            break chunks
          }
          var row: [CellValue] = []
          row.reserveCapacity(vectors.count)
          var remaining = budget.maxBytes - bytes
          for vector in vectors {
            guard let cell = try vector.cell(at: index, remaining: &remaining) else {
              truncated = true
              break chunks
            }
            row.append(cell)
          }
          bytes = budget.maxBytes - remaining
          rows.append(row)
        }
      }
      if !truncated, duckdb_result_error(&result) != nil {
        throw resultError(&result, showDiagnostics: showDiagnostics)
      }
      let elapsed = start.duration(to: .now).components
      return QueryTable(
        columns: columns,
        rows: rows,
        truncated: truncated,
        elapsedMs: Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15,
        estimatedBytes: bytes
      )
    }
  }

  func execute(_ sql: String, timeoutSeconds: Double, showDiagnostics: Bool) throws {
    try run(sql, timeoutSeconds: timeoutSeconds) { _, _ in
      var result = duckdb_result()
      defer { duckdb_destroy_result(&result) }
      guard duckdb_query(handle, sql, &result) == DuckDBSuccess else {
        throw resultError(&result, showDiagnostics: showDiagnostics)
      }
    }
  }

  func stageAndExecute(
    rows: [[CellValue]], stage: String, prepare: String, write: String, timeoutSeconds: Double
  ) throws {
    try run(write, timeoutSeconds: timeoutSeconds, checkAfterCompletion: false) { _, checkTime in
      func execute(_ sql: String) throws {
        guard !sql.utf8.contains(0) else { throw ArisooError.invalidSQL("Invalid batch SQL.") }
        var result = duckdb_result()
        defer { duckdb_destroy_result(&result) }
        guard duckdb_query(handle, sql, &result) == DuckDBSuccess else {
          throw resultError(&result, showDiagnostics: true)
        }
      }

      try execute("BEGIN TRANSACTION")
      do {
        try execute(prepare)
        try append(rows, to: stage, checkTime: checkTime)
        try execute(write)
        try execute("DROP TABLE temp.main.\(ArisooEngine.sqlIdentifier(stage))")
        try checkTime()
        try execute("COMMIT")
      } catch {
        try execute("ROLLBACK")
        throw error
      }
    }
  }

  private func append(
    _ rows: [[CellValue]], to table: String, checkTime: () throws -> Void
  ) throws {
    guard !table.isEmpty, !table.utf8.contains(0) else {
      throw ArisooError.invalidConfig("Invalid appender table.")
    }
    var appender: duckdb_appender?
    let created = duckdb_appender_create_ext(handle, "temp", "main", table, &appender)
    func check(_ status: duckdb_state) throws {
      guard status == DuckDBSuccess else {
        throw ArisooError.databaseError("DuckDB appender rejected the batch.")
      }
    }
    do {
      try check(created)
      let width = duckdb_appender_column_count(appender)
      for row in rows {
        try checkTime()
        guard row.count == width else {
          throw ArisooError.invalidData("Appender row does not match the staging schema.")
        }
        for cell in row {
          switch cell {
          case .null: try check(duckdb_append_null(appender))
          case .bool(let value): try check(duckdb_append_bool(appender, value))
          case .int64(let value): try check(duckdb_append_int64(appender, value))
          case .double(let value): try check(duckdb_append_double(appender, value))
          case .string(let value):
            try check(duckdb_append_varchar_length(appender, value, idx_t(value.utf8.count)))
          }
        }
        try check(duckdb_appender_end_row(appender))
      }
      try check(duckdb_appender_close(appender))
    } catch {
      if appender != nil {
        let destroyed = duckdb_appender_destroy(&appender)
        if destroyed != DuckDBSuccess {
          throw ArisooError.databaseError("DuckDB discarded a failed appender batch.")
        }
      }
      throw error
    }
    try check(duckdb_appender_destroy(&appender))
  }

  private func run<T>(
    _ sql: String,
    timeoutSeconds: Double,
    checkAfterCompletion: Bool = true,
    body: (ContinuousClock.Instant, () throws -> Void) throws -> T
  ) throws -> T {
    guard !sql.utf8.contains(0) else {
      throw ArisooError.invalidSQL("SQL cannot contain a NUL byte.")
    }
    guard timeoutSeconds.isFinite, timeoutSeconds > 0,
      timeoutSeconds < Double(Int64.max) / 1e9
    else {
      throw ArisooError.invalidConfig("Invalid DuckDB statement timeout.")
    }

    return try statementLock.withLock {
      let start = ContinuousClock.now
      let deadline = start.advanced(by: .seconds(timeoutSeconds))
      let finished = Mutex(false)
      let timer = DispatchSource.makeTimerSource()
      timer.schedule(
        deadline: .now() + timeoutSeconds,
        repeating: .milliseconds(10),
        leeway: .milliseconds(1)
      )
      timer.setEventHandler { [self] in
        finished.withLock { done in
          if !done { interrupt() }
        }
      }
      timer.activate()
      defer {
        finished.withLock { $0 = true }
        timer.cancel()
      }
      func checkTimeout() throws {
        if ContinuousClock.now >= deadline {
          throw ArisooError.timeout("DuckDB statement exceeded \(timeoutSeconds) seconds.")
        }
      }
      let result = Result { try body(start, checkTimeout) }
      if checkAfterCompletion { try checkTimeout() }
      return try result.get()
    }
  }

  private func statementError(
    _ message: UnsafePointer<CChar>?,
    showDiagnostics: Bool
  ) -> ArisooError {
    let details = showDiagnostics ? message.map { String(cString: $0) } : nil
    let sanitized = details.map {
      DuckDBErrorSanitizer.sanitize($0, additionalSecrets: redactedSecrets)
    }
    return .databaseError(sanitized ?? "DuckDB could not prepare the statement.")
  }

  private func resultError(
    _ result: inout duckdb_result,
    showDiagnostics: Bool
  ) -> ArisooError {
    let details = showDiagnostics ? duckdb_result_error(&result).map { String(cString: $0) } : nil
    if let details {
      return .databaseError(
        DuckDBErrorSanitizer.sanitize(details, additionalSecrets: redactedSecrets)
      )
    }
    let kind = duckdb_result_error_type(&result)
    let category = kind == DUCKDB_ERROR_BINDER ? "Binder Error" : "Error \(kind.rawValue)"
    return .databaseError("DuckDB \(category) while executing the statement.")
  }
}
