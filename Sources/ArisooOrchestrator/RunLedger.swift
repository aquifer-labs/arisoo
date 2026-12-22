import ArisooCore
import Foundation
import SQLite3

/// Persistent history of job attempts, serialized through one SQLite connection.
public actor RunLedger {
  private let database: Connection

  public init(path: String) throws {
    let database = try Connection(path: path)
    try database.execute("PRAGMA journal_mode = WAL")
    try database.execute("""
      CREATE TABLE IF NOT EXISTS job_runs (
        run_id TEXT NOT NULL PRIMARY KEY,
        job_id TEXT NOT NULL,
        pool TEXT NOT NULL,
        trigger TEXT NOT NULL,
        status TEXT NOT NULL,
        started_at REAL NOT NULL,
        finished_at REAL,
        duration_ms REAL,
        attempt INTEGER NOT NULL,
        exit_code INTEGER,
        summary TEXT,
        error_detail TEXT,
        stdout_tail TEXT,
        stderr_tail TEXT
      );
      CREATE INDEX IF NOT EXISTS job_runs_started ON job_runs (started_at);
      CREATE INDEX IF NOT EXISTS job_runs_job_started ON job_runs (job_id, started_at);
      """)
    try Self.migrateColumns(on: database)
    self.database = database
  }

  /// Inserts an attempt before dispatching its handler.
  public func recordStart(_ record: JobRunRecord) throws {
    try write(record, onConflict: "")
  }

  /// Completes an attempt, or inserts a terminal record for a skipped job.
  public func recordFinish(_ record: JobRunRecord) throws {
    try write(record, onConflict: """
      ON CONFLICT(run_id) DO UPDATE SET
        status = excluded.status, finished_at = excluded.finished_at,
        duration_ms = excluded.duration_ms, exit_code = excluded.exit_code,
        summary = excluded.summary, error_detail = excluded.error_detail,
        stdout_tail = excluded.stdout_tail, stderr_tail = excluded.stderr_tail
      """)
  }

  /// Returns the newest attempts matching the optional filters.
  public func recentRuns(
    jobID: String? = nil,
    status: JobRunStatus? = nil,
    limit: Int = 100
  ) throws -> [JobRunRecord] {
    guard limit > 0 else { return [] }
    var conditions: [String] = []
    var bindings: [Value] = []
    if let jobID {
      conditions.append("job_id = ?")
      bindings.append(.text(jobID))
    }
    if let status {
      conditions.append("status = ?")
      bindings.append(.text(status.rawValue))
    }
    let filter = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
    bindings.append(.integer(Int64(limit)))
    return try database.statement("""
      SELECT run_id, job_id, pool, trigger, status, started_at, finished_at,
        duration_ms, attempt, exit_code, summary, error_detail, stdout_tail, stderr_tail
      FROM job_runs \(filter)
      ORDER BY started_at DESC, rowid DESC
      LIMIT ?
      """, bindings: bindings) { statement in
      var runs: [JobRunRecord] = []
      while try database.step(statement) == SQLITE_ROW {
        guard let runID = Self.text(statement, 0), let jobID = Self.text(statement, 1),
          let pool = Self.text(statement, 2).flatMap(PoolName.init(rawValue:)),
          let trigger = Self.text(statement, 3),
          let status = Self.text(statement, 4).flatMap(JobRunStatus.init(rawValue:))
        else { throw ArisooError.invalidData("Invalid job run in ledger") }
        runs.append(JobRunRecord(
          runID: runID,
          jobID: jobID,
          pool: pool,
          trigger: trigger,
          status: status,
          startedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5)),
          finishedAt: Self.real(statement, 6).map(Date.init(timeIntervalSince1970:)),
          durationMs: Self.real(statement, 7),
          attempt: Int(sqlite3_column_int64(statement, 8)),
          exitCode: sqlite3_column_type(statement, 9) == SQLITE_NULL
            ? nil : sqlite3_column_int(statement, 9),
          summary: Self.text(statement, 10),
          errorDetail: Self.text(statement, 11),
          stdoutTail: Self.text(statement, 12),
          stderrTail: Self.text(statement, 13)
        ))
      }
      return runs
    }
  }

  /// Returns the most recent attempt for one job.
  public func lastRun(for jobID: String) throws -> JobRunRecord? {
    try recentRuns(jobID: jobID, limit: 1).first
  }

  /// Removes terminal attempts older than the age limit and returns the number removed.
  @discardableResult
  public func pruneOlderThan(days: Int) throws -> Int {
    guard days >= 0 else { throw ArisooError.invalidConfig("Ledger retention must be nonnegative") }
    let cutoff = Date.now.timeIntervalSince1970 - Double(days) * 86_400
    return try database.statement(
      "DELETE FROM job_runs WHERE started_at < ? AND status <> 'running'",
      bindings: [.real(cutoff)]
    ) { statement in
      _ = try database.step(statement)
      return Int(sqlite3_changes(database.handle))
    }
  }

  private func write(_ record: JobRunRecord, onConflict: String) throws {
    try database.statement("""
      INSERT INTO job_runs (
        run_id, job_id, pool, trigger, status, started_at, finished_at,
        duration_ms, attempt, exit_code, summary, error_detail, stdout_tail, stderr_tail
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      \(onConflict)
      """, bindings: [
        .text(record.runID), .text(record.jobID), .text(record.pool.rawValue),
        .text(record.trigger), .text(record.status.rawValue),
        .real(record.startedAt.timeIntervalSince1970),
        record.finishedAt.map { .real($0.timeIntervalSince1970) } ?? .null,
        record.durationMs.map(Value.real) ?? .null, .integer(Int64(record.attempt)),
        record.exitCode.map { .integer(Int64($0)) } ?? .null,
        record.summary.map(Value.text) ?? .null, record.errorDetail.map(Value.text) ?? .null,
        record.stdoutTail.map { .text(Self.truncateTail($0)) } ?? .null,
        record.stderrTail.map { .text(Self.truncateTail($0)) } ?? .null,
      ]) { statement in
        _ = try database.step(statement)
      }
  }

  private static let maxTailBytes = 8 * 1024

  private static func truncateTail(_ value: String) -> String {
    let utf8 = value.utf8
    guard utf8.count > maxTailBytes else { return value }
    let start = utf8.index(utf8.endIndex, offsetBy: -maxTailBytes)
    let validStart = utf8[start...].firstIndex { $0 & 0xC0 != 0x80 } ?? utf8.endIndex
    return String(decoding: utf8[validStart...], as: UTF8.self)
  }

  private static func migrateColumns(on database: Connection) throws {
    var existing: Set<String> = []
    try database.statement("PRAGMA table_info(job_runs)", bindings: []) { statement in
      while try database.step(statement) == SQLITE_ROW {
        if let name = text(statement, 1) {
          existing.insert(name)
        }
      }
    }
    if !existing.contains("stdout_tail") {
      try database.execute("ALTER TABLE job_runs ADD COLUMN stdout_tail TEXT")
    }
    if !existing.contains("stderr_tail") {
      try database.execute("ALTER TABLE job_runs ADD COLUMN stderr_tail TEXT")
    }
  }

  private static func text(_ statement: OpaquePointer, _ column: Int32) -> String? {
    guard let bytes = sqlite3_column_text(statement, column) else { return nil }
    let count = Int(sqlite3_column_bytes(statement, column))
    return String(decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self)
  }

  private static func real(_ statement: OpaquePointer, _ column: Int32) -> Double? {
    sqlite3_column_type(statement, column) == SQLITE_NULL
      ? nil : sqlite3_column_double(statement, column)
  }

  private enum Value {
    case text(String)
    case integer(Int64)
    case real(Double)
    case null
  }

  // Owned by the ledger actor. The connection closes even if schema initialization fails.
  private final class Connection {
    let handle: OpaquePointer

    init(path: String) throws {
      var connection: OpaquePointer?
      let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
      guard sqlite3_open_v2(path, &connection, flags, nil) == SQLITE_OK, let connection else {
        let message = connection.map { String(cString: sqlite3_errmsg($0)) }
        sqlite3_close(connection)
        throw ArisooError.databaseError(message ?? "Cannot open run ledger")
      }
      handle = connection
      try check(sqlite3_busy_timeout(handle, 5_000))
    }

    deinit { sqlite3_close(handle) }

    func execute(_ sql: String) throws {
      try check(sqlite3_exec(handle, sql, nil, nil, nil))
    }

    func statement<T>(
      _ sql: String,
      bindings: [Value],
      body: (OpaquePointer) throws -> T
    ) throws -> T {
      var prepared: OpaquePointer?
      try check(sqlite3_prepare_v2(handle, sql, -1, &prepared, nil))
      guard let prepared else { throw ArisooError.databaseError("Empty ledger statement") }
      defer { sqlite3_finalize(prepared) }
      for (offset, value) in bindings.enumerated() {
        let index = Int32(offset + 1)
        let result: Int32
        switch value {
        case .text(let text):
          // SQLITE_TRANSIENT requests that SQLite copy the bytes before withCString returns.
          let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
          result = text.withCString {
            sqlite3_bind_text64(
              prepared, index, $0, UInt64(text.utf8.count), transient, UInt8(SQLITE_UTF8)
            )
          }
        case .integer(let integer):
          result = sqlite3_bind_int64(prepared, index, integer)
        case .real(let real):
          result = sqlite3_bind_double(prepared, index, real)
        case .null:
          result = sqlite3_bind_null(prepared, index)
        }
        try check(result)
      }
      return try body(prepared)
    }

    func step(_ statement: OpaquePointer) throws -> Int32 {
      let result = sqlite3_step(statement)
      if result != SQLITE_DONE && result != SQLITE_ROW { try check(result) }
      return result
    }

    private func check(_ result: Int32) throws {
      guard result == SQLITE_OK else {
        throw ArisooError.databaseError(String(cString: sqlite3_errmsg(handle)))
      }
    }
  }
}
