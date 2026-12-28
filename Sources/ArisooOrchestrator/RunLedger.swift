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
        stderr_tail TEXT,
        tenant TEXT
      );
      CREATE INDEX IF NOT EXISTS job_runs_started ON job_runs (started_at);
      CREATE INDEX IF NOT EXISTS job_runs_job_started ON job_runs (job_id, started_at);
      CREATE TABLE IF NOT EXISTS xcom_entries (
        dag_id TEXT NOT NULL,
        run_id TEXT NOT NULL,
        task_id TEXT NOT NULL,
        key TEXT NOT NULL,
        value_json TEXT NOT NULL,
        created_at REAL NOT NULL,
        PRIMARY KEY (dag_id, run_id, task_id, key)
      );
      CREATE INDEX IF NOT EXISTS xcom_dag_created ON xcom_entries (dag_id, created_at DESC);
      CREATE TABLE IF NOT EXISTS variables (
        key TEXT NOT NULL PRIMARY KEY,
        value TEXT NOT NULL,
        description TEXT,
        updated_at REAL NOT NULL
      );
      CREATE TABLE IF NOT EXISTS freshness_slas (
        source TEXT NOT NULL PRIMARY KEY,
        job TEXT,
        max_age_minutes INTEGER,
        disabled INTEGER NOT NULL DEFAULT 0,
        note TEXT,
        updated_at REAL NOT NULL
      );
      CREATE TABLE IF NOT EXISTS host_service_audit (
        id TEXT NOT NULL PRIMARY KEY,
        timestamp TEXT NOT NULL,
        service_id TEXT NOT NULL,
        action TEXT NOT NULL,
        actor TEXT NOT NULL,
        ok INTEGER NOT NULL,
        detail TEXT NOT NULL,
        created_at REAL NOT NULL
      );
      CREATE INDEX IF NOT EXISTS host_service_audit_created ON host_service_audit (created_at DESC);
      """)
    try database.execute("BEGIN IMMEDIATE")
    do {
      try Self.migrateColumns(on: database)
      try database.execute("""
        CREATE INDEX IF NOT EXISTS job_runs_tenant_started ON job_runs (tenant, started_at);
        COMMIT;
        """)
    } catch {
      try? database.execute("ROLLBACK")
      throw error
    }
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
      WHERE job_runs.tenant IS excluded.tenant
      """)
  }

  /// Returns the newest attempts matching the optional filters.
  public func recentRuns(
    jobID: String? = nil,
    status: JobRunStatus? = nil,
    limit: Int = 100,
    tenant: String? = nil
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
    if let tenant {
      conditions.append("tenant = ?")
      bindings.append(.text(tenant))
    }
    let filter = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
    bindings.append(.integer(Int64(limit)))
    return try database.statement("""
      SELECT run_id, job_id, pool, trigger, status, started_at, finished_at,
        duration_ms, attempt, exit_code, summary, error_detail, stdout_tail, stderr_tail, tenant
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
          stderrTail: Self.text(statement, 13),
          tenant: Self.text(statement, 14)
        ))
      }
      return runs
    }
  }

  /// Returns the most recent attempt for one job.
  public func lastRun(for jobID: String) throws -> JobRunRecord? {
    try recentRuns(jobID: jobID, limit: 1).first
  }

  /// Looks up a single job attempt by `run_id`.
  public func getRun(runID: String) throws -> JobRunRecord? {
    try database.statement("""
      SELECT run_id, job_id, pool, trigger, status, started_at, finished_at,
        duration_ms, attempt, exit_code, summary, error_detail, stdout_tail, stderr_tail, tenant
      FROM job_runs WHERE run_id = ? LIMIT 1
      """, bindings: [.text(runID)]) { statement in
      guard try database.step(statement) == SQLITE_ROW else { return nil }
      guard let foundID = Self.text(statement, 0), let jobID = Self.text(statement, 1),
        let pool = Self.text(statement, 2).flatMap(PoolName.init(rawValue:)),
        let trigger = Self.text(statement, 3),
        let status = Self.text(statement, 4).flatMap(JobRunStatus.init(rawValue:))
      else { throw ArisooError.invalidData("Invalid job run in ledger") }
      return JobRunRecord(
        runID: foundID,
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
        stderrTail: Self.text(statement, 13),
        tenant: Self.text(statement, 14)
      )
    }
  }

  /// Lists persisted SQLite fallback freshness SLA overrides.
  public func listFreshnessSLAs() throws -> [FreshnessSLARecord] {
    try database.statement("""
      SELECT source, job, max_age_minutes, disabled, note
      FROM freshness_slas ORDER BY source ASC
      """, bindings: []) { statement in
      var out: [FreshnessSLARecord] = []
      while try database.step(statement) == SQLITE_ROW {
        guard let source = Self.text(statement, 0) else { continue }
        let disabled = sqlite3_column_int64(statement, 3) != 0
        let rawMaxAge: Int? = sqlite3_column_type(statement, 2) == SQLITE_NULL
          ? nil : Int(sqlite3_column_int64(statement, 2))
        let isDisabled = disabled || rawMaxAge == nil || (rawMaxAge ?? 0) <= 0
        out.append(FreshnessSLARecord(
          source: source,
          job: Self.text(statement, 1),
          maxAgeMinutes: isDisabled ? 0 : (rawMaxAge ?? 0),
          slaDisabled: isDisabled,
          note: Self.text(statement, 4)
        ))
      }
      return out
    }
  }

  /// Inserts or updates a freshness SLA expectation in SQLite fallback storage.
  public func upsertFreshnessSLA(_ record: FreshnessSLARecord) throws {
    let source = record.source.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !source.isEmpty else {
      throw ArisooError.invalidConfig("Freshness SLA source must not be empty.")
    }
    let disabled = record.slaDisabled || record.maxAgeMinutes <= 0
    try database.statement("""
      INSERT INTO freshness_slas (source, job, max_age_minutes, disabled, note, updated_at)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(source) DO UPDATE SET
        job = excluded.job,
        max_age_minutes = excluded.max_age_minutes,
        disabled = excluded.disabled,
        note = excluded.note,
        updated_at = excluded.updated_at
      """, bindings: [
        .text(source),
        record.job.map(Value.text) ?? .null,
        disabled ? .null : .integer(Int64(record.maxAgeMinutes)),
        .integer(disabled ? 1 : 0),
        record.note.map(Value.text) ?? .null,
        .real(Date.now.timeIntervalSince1970),
      ]) { statement in
        _ = try database.step(statement)
      }
  }

  /// Transitions orphaned running attempts to failed without skewing duration metrics.
  @discardableResult
  public func markInterrupted(
    runIDs: [String],
    finishedAt: Date = .now,
    detail: String = "Interrupted: process terminated before run completed"
  ) throws -> Int {
    guard !runIDs.isEmpty else { return 0 }
    try database.execute("BEGIN IMMEDIATE")
    do {
      var updated = 0
      for runID in runIDs {
        updated += try database.statement("""
          UPDATE job_runs
          SET status = ?, finished_at = ?, duration_ms = NULL, error_detail = ?
          WHERE run_id = ? AND status = ?
          """, bindings: [
            .text(JobRunStatus.failed.rawValue),
            .real(finishedAt.timeIntervalSince1970),
            .text(detail),
            .text(runID),
            .text(JobRunStatus.running.rawValue),
          ]) { statement in
            _ = try database.step(statement)
            return Int(sqlite3_changes(database.handle))
          }
      }
      try database.execute("COMMIT")
      return updated
    } catch {
      try? database.execute("ROLLBACK")
      throw error
    }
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

  /// Stores or replaces an XCom entry for a task attempt.
  public func pushXCom(_ entry: XComEntry) throws {
    let encoded = try String(decoding: JSONEncoder().encode(entry.value), as: UTF8.self)
    try database.statement("""
      INSERT INTO xcom_entries (dag_id, run_id, task_id, key, value_json, created_at)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(dag_id, run_id, task_id, key) DO UPDATE SET
        value_json = excluded.value_json,
        created_at = excluded.created_at
      """, bindings: [
        .text(entry.dagID), .text(entry.runID), .text(entry.taskID),
        .text(entry.key), .text(encoded), .real(entry.createdAt.timeIntervalSince1970),
      ]) { statement in
        _ = try database.step(statement)
      }
  }

  /// Reads the newest matching XCom value for a DAG.
  public func pullXCom(
    dagID: String,
    runID: String? = nil,
    taskID: String? = nil,
    key: String
  ) throws -> JSONValue? {
    var conditions = ["dag_id = ?", "key = ?"]
    var bindings: [Value] = [.text(dagID), .text(key)]
    if let runID, !runID.isEmpty {
      conditions.append("run_id = ?")
      bindings.append(.text(runID))
    }
    if let taskID, !taskID.isEmpty {
      conditions.append("task_id = ?")
      bindings.append(.text(taskID))
    }
    return try database.statement("""
      SELECT value_json FROM xcom_entries
      WHERE \(conditions.joined(separator: " AND "))
      ORDER BY created_at DESC LIMIT 1
      """, bindings: bindings) { statement in
      guard try database.step(statement) == SQLITE_ROW,
        let raw = Self.text(statement, 0),
        let data = raw.data(using: .utf8)
      else { return nil }
      return try JSONValue.parse(data: data)
    }
  }

  /// Lists recent XCom entries optionally scoped by DAG or run ID.
  public func listXCom(dagID: String? = nil, runID: String? = nil, limit: Int = 100) throws -> [XComEntry] {
    guard limit > 0 else { return [] }
    var conditions: [String] = []
    var bindings: [Value] = []
    if let dagID, !dagID.isEmpty {
      conditions.append("dag_id = ?")
      bindings.append(.text(dagID))
    }
    if let runID, !runID.isEmpty {
      conditions.append("run_id = ?")
      bindings.append(.text(runID))
    }
    let whereSQL = conditions.isEmpty ? "" : "WHERE " + conditions.joined(separator: " AND ")
    bindings.append(.integer(Int64(limit)))
    return try database.statement("""
      SELECT dag_id, run_id, task_id, key, value_json, created_at
      FROM xcom_entries \(whereSQL)
      ORDER BY created_at DESC
      LIMIT ?
      """, bindings: bindings) { statement in
      var items: [XComEntry] = []
      while try database.step(statement) == SQLITE_ROW {
        guard let d = Self.text(statement, 0), let r = Self.text(statement, 1),
          let t = Self.text(statement, 2), let k = Self.text(statement, 3),
          let raw = Self.text(statement, 4), let data = raw.data(using: .utf8),
          let val = try? JSONValue.parse(data: data)
        else { continue }
        items.append(XComEntry(
          dagID: d, runID: r, taskID: t, key: k, value: val,
          createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5))
        ))
      }
      return items
    }
  }

  /// Appends a control-plane or MCP host service action to `host_service_audit`.
  public func recordHostServiceAudit(
    id: String = UUID().uuidString,
    timestamp: String = ISO8601DateFormatter().string(from: .now),
    serviceID: String,
    action: String,
    actor: String,
    ok: Bool,
    detail: String
  ) throws {
    try database.statement("""
      INSERT INTO host_service_audit (id, timestamp, service_id, action, actor, ok, detail, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      """, bindings: [
      .text(id), .text(timestamp), .text(serviceID), .text(action),
      .text(actor), .integer(ok ? 1 : 0), .text(detail), .real(Date.now.timeIntervalSince1970),
    ]) { statement in
      _ = try database.step(statement)
    }
  }

  /// Lists recent host service audit entries newest-first.
  public func listHostServiceAudit(limit: Int = 100) throws -> [[String: String]] {
    let bounded = max(1, min(limit, 500))
    return try database.statement("""
      SELECT id, timestamp, service_id, action, actor, ok, detail
      FROM host_service_audit
      ORDER BY created_at DESC
      LIMIT ?
      """, bindings: [.integer(Int64(bounded))]) { statement in
      var out: [[String: String]] = []
      while try database.step(statement) == SQLITE_ROW {
        out.append([
          "id": Self.text(statement, 0) ?? "",
          "timestamp": Self.text(statement, 1) ?? "",
          "service_id": Self.text(statement, 2) ?? "",
          "action": Self.text(statement, 3) ?? "",
          "actor": Self.text(statement, 4) ?? "",
          "ok": sqlite3_column_int64(statement, 5) == 1 ? "true" : "false",
          "detail": Self.text(statement, 6) ?? "",
        ])
      }
      return out
    }
  }

  /// Removes a single XCom entry by primary key.
  @discardableResult
  public func deleteXCom(dagID: String, runID: String, taskID: String, key: String) throws -> Int {
    try database.statement(
      "DELETE FROM xcom_entries WHERE dag_id = ? AND run_id = ? AND task_id = ? AND key = ?",
      bindings: [.text(dagID), .text(runID), .text(taskID), .text(key)]
    ) { statement in
      _ = try database.step(statement)
      return Int(sqlite3_changes(database.handle))
    }
  }

  /// Lists all non-secret variables sorted by key.
  public func listVariables() throws -> [VariableRecord] {
    try database.statement(
      "SELECT key, value, description, updated_at FROM variables ORDER BY key ASC",
      bindings: []
    ) { statement in
      var out: [VariableRecord] = []
      while try database.step(statement) == SQLITE_ROW {
        guard let key = Self.text(statement, 0), let value = Self.text(statement, 1) else { continue }
        out.append(VariableRecord(
          key: key,
          value: value,
          description: Self.text(statement, 2),
          updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))
        ))
      }
      return out
    }
  }

  /// Reads one variable by key.
  public func getVariable(key: String) throws -> VariableRecord? {
    try database.statement(
      "SELECT key, value, description, updated_at FROM variables WHERE key = ? LIMIT 1",
      bindings: [.text(key)]
    ) { statement in
      guard try database.step(statement) == SQLITE_ROW,
        let found = Self.text(statement, 0), let value = Self.text(statement, 1)
      else { return nil }
      return VariableRecord(
        key: found,
        value: value,
        description: Self.text(statement, 2),
        updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))
      )
    }
  }

  /// Inserts or updates a runtime configuration variable.
  public func setVariable(key: String, value: String, description: String? = nil) throws {
    guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw ArisooError.invalidConfig("Variable key must not be empty.")
    }
    try database.statement("""
      INSERT INTO variables (key, value, description, updated_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(key) DO UPDATE SET
        value = excluded.value,
        description = COALESCE(excluded.description, variables.description),
        updated_at = excluded.updated_at
      """, bindings: [
        .text(key), .text(value), description.map(Value.text) ?? .null,
        .real(Date.now.timeIntervalSince1970),
      ]) { statement in
        _ = try database.step(statement)
      }
  }

  /// Deletes a variable by key.
  @discardableResult
  public func deleteVariable(key: String) throws -> Int {
    try database.statement(
      "DELETE FROM variables WHERE key = ?",
      bindings: [.text(key)]
    ) { statement in
      _ = try database.step(statement)
      return Int(sqlite3_changes(database.handle))
    }
  }

  private func write(_ record: JobRunRecord, onConflict: String) throws {
    try database.statement("""
      INSERT INTO job_runs (
        run_id, job_id, pool, trigger, status, started_at, finished_at,
        duration_ms, attempt, exit_code, summary, error_detail, stdout_tail, stderr_tail, tenant
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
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
        record.tenant.map(Value.text) ?? .null,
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
    if !existing.contains("tenant") {
      // Older attempts have no trustworthy ownership when job IDs are reassigned.
      try database.execute("ALTER TABLE job_runs ADD COLUMN tenant TEXT")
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
