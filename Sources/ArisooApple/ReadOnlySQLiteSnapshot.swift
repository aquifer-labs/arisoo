import ArisooCore
import Darwin
import Foundation
import SQLite3

/// Consistent, ephemeral read-only SQLite snapshot created via `sqlite3_backup`.
///
/// Opens the source database strictly read-only, copies pages into a private `0600` file
/// inside a `0700` temporary directory, reopens that snapshot with
/// `SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX`, and unlinks all temp files on close.
final class ReadOnlySQLiteSnapshot: @unchecked Sendable {
  private(set) var handle: OpaquePointer?
  private let tempDirectory: URL
  private let snapshotURL: URL
  private var closed = false

  private init(handle: OpaquePointer, tempDirectory: URL, snapshotURL: URL) {
    self.handle = handle
    self.tempDirectory = tempDirectory
    self.snapshotURL = snapshotURL
  }

  deinit {
    close()
  }

  /// Creates and opens a read-only point-in-time snapshot of `sourceURL`.
  static func open(sourceURL: URL) throws -> ReadOnlySQLiteSnapshot {
    let fileManager = FileManager.default
    var isDirectory: ObjCBool = false
    guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory),
      !isDirectory.boolValue
    else {
      throw ArisooError.notFound("SQLite database not found at \(sourceURL.path)")
    }

    let sourceURI = try makeReadOnlyURI(for: sourceURL)
    var sourceDB: OpaquePointer?
    let sourceFlags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
    let sourceStatus = sqlite3_open_v2(sourceURI, &sourceDB, sourceFlags, nil)
    guard sourceStatus == SQLITE_OK, let sourceDB else {
      let message = sourceDB.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
      if let sourceDB { sqlite3_close(sourceDB) }
      throw ArisooError.databaseError("Read-only SQLite open failed: \(message)")
    }
    defer { sqlite3_close(sourceDB) }
    sqlite3_busy_timeout(sourceDB, 5_000)

    let tempDirectory = try createPrivateTempDirectory()
    let snapshotURL = tempDirectory.appendingPathComponent("snapshot.sqlite")
    var cleanupTemp = true
    defer {
      if cleanupTemp {
        try? fileManager.removeItem(at: tempDirectory)
      }
    }

    // Create the destination file atomically with 0600 permissions and no symlink following.
    let fd = Darwin.open(snapshotURL.path, O_CREAT | O_EXCL | O_RDWR | O_NOFOLLOW, 0o600)
    guard fd >= 0 else {
      throw ArisooError.executionFailed("Failed to create snapshot file (errno=\(errno)).")
    }
    Darwin.close(fd)

    try performBackup(from: sourceDB, to: snapshotURL)

    var readOnlyDB: OpaquePointer?
    let snapshotFlags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
    let snapshotStatus = sqlite3_open_v2(snapshotURL.path, &readOnlyDB, snapshotFlags, nil)
    guard snapshotStatus == SQLITE_OK, let readOnlyDB else {
      let message = readOnlyDB.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
      if let readOnlyDB { sqlite3_close(readOnlyDB) }
      throw ArisooError.databaseError("Snapshot read-only reopen failed: \(message)")
    }

    cleanupTemp = false
    return ReadOnlySQLiteSnapshot(
      handle: readOnlyDB, tempDirectory: tempDirectory, snapshotURL: snapshotURL
    )
  }

  /// Closes the SQLite handle and removes the snapshot directory.
  func close() {
    guard !closed else { return }
    closed = true
    if let handle {
      sqlite3_close(handle)
      self.handle = nil
    }
    _ = Darwin.unlink(snapshotURL.path)
    try? FileManager.default.removeItem(at: tempDirectory)
  }

  /// Returns `true` when `tableName` exists in `sqlite_master`.
  func tableExists(_ tableName: String) throws -> Bool {
    try validateIdentifier(tableName)
    let sql = "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?1 LIMIT 1"
    var exists = false
    try query(sql, bindings: [.text(tableName)]) { _ in
      exists = true
    }
    return exists
  }

  /// Discovers column names for `tableName` via `PRAGMA table_info`.
  func tableColumns(_ tableName: String) throws -> [String] {
    try validateIdentifier(tableName)
    var columns: [String] = []
    try query("PRAGMA table_info(\(tableName))") { statement in
      if let name = Self.columnText(statement, index: 1) {
        columns.append(name)
      }
    }
    return columns
  }

  /// Lists table names matching a SQL `LIKE` pattern.
  func tableNames(like pattern: String) throws -> [String] {
    var names: [String] = []
    let sql = "SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE ?1 ORDER BY name"
    try query(sql, bindings: [.text(pattern)]) { statement in
      if let name = Self.columnText(statement, index: 0) {
        names.append(name)
      }
    }
    return names
  }

  /// Executes a parameterized read query and invokes `onRow` for each result row.
  func query(
    _ sql: String,
    bindings: [SQLiteBinding] = [],
    onRow: (OpaquePointer) throws -> Void
  ) throws {
    guard let handle else {
      throw ArisooError.databaseError("SQLite snapshot is already closed.")
    }
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
      let message = String(cString: sqlite3_errmsg(handle))
      throw ArisooError.databaseError("SQLite prepare failed: \(message)")
    }
    defer { sqlite3_finalize(statement) }

    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    for (offset, binding) in bindings.enumerated() {
      let index = Int32(offset + 1)
      let status: Int32
      switch binding {
      case .text(let value):
        status = sqlite3_bind_text(statement, index, value, -1, transient)
      case .int64(let value):
        status = sqlite3_bind_int64(statement, index, value)
      }
      guard status == SQLITE_OK else {
        throw ArisooError.databaseError("SQLite bind failed at index \(index).")
      }
    }

    while true {
      let step = sqlite3_step(statement)
      if step == SQLITE_ROW {
        try onRow(statement)
      } else if step == SQLITE_DONE {
        return
      } else {
        let message = String(cString: sqlite3_errmsg(handle))
        throw ArisooError.databaseError("SQLite step failed: \(message)")
      }
    }
  }

  static func columnText(_ statement: OpaquePointer, index: Int32) -> String? {
    guard sqlite3_column_type(statement, index) != SQLITE_NULL,
      let pointer = sqlite3_column_text(statement, index)
    else {
      return nil
    }
    return String(cString: pointer)
  }

  static func columnInt64(_ statement: OpaquePointer, index: Int32) -> Int64? {
    guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
    return sqlite3_column_int64(statement, index)
  }

  static func columnDouble(_ statement: OpaquePointer, index: Int32) -> Double? {
    guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
    return sqlite3_column_double(statement, index)
  }

  static func columnBlob(_ statement: OpaquePointer, index: Int32) -> Data? {
    guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
    let byteCount = Int(sqlite3_column_bytes(statement, index))
    guard byteCount > 0, let pointer = sqlite3_column_blob(statement, index) else {
      return byteCount == 0 ? Data() : nil
    }
    return Data(bytes: pointer, count: byteCount)
  }

  private static func performBackup(from sourceDB: OpaquePointer, to snapshotURL: URL) throws {
    // Open the freshly created 0600 temp file (never the source database) for backup writing.
    var destDB: OpaquePointer?
    let openStatus = sqlite3_open(snapshotURL.path, &destDB)
    guard openStatus == SQLITE_OK, let destDB else {
      let message = destDB.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
      if let destDB { sqlite3_close(destDB) }
      throw ArisooError.databaseError("Snapshot destination open failed: \(message)")
    }
    defer { sqlite3_close(destDB) }

    guard let backup = sqlite3_backup_init(destDB, "main", sourceDB, "main") else {
      let message = String(cString: sqlite3_errmsg(destDB))
      throw ArisooError.databaseError("sqlite3_backup_init failed: \(message)")
    }
    defer { _ = sqlite3_backup_finish(backup) }

    while true {
      let status = sqlite3_backup_step(backup, 256)
      if status == SQLITE_DONE {
        break
      }
      if status == SQLITE_OK || status == SQLITE_BUSY || status == SQLITE_LOCKED {
        sqlite3_sleep(5)
        continue
      }
      let message = String(cString: sqlite3_errmsg(destDB))
      throw ArisooError.databaseError("sqlite3_backup_step failed (\(status)): \(message)")
    }
  }

  private static func createPrivateTempDirectory() throws -> URL {
    let base = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-sqlite-\(UUID().uuidString)")
    try FileManager.default.createDirectory(
      at: base,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    _ = Darwin.chmod(base.path, 0o700)
    return base
  }

  private static func makeReadOnlyURI(for url: URL) throws -> String {
    var allowed = CharacterSet.urlPathAllowed
    allowed.remove(charactersIn: "?#%")
    guard let encoded = url.path.addingPercentEncoding(withAllowedCharacters: allowed) else {
      throw ArisooError.invalidData("Could not encode SQLite path as URI.")
    }
    return "file:\(encoded)?mode=ro"
  }

  private func validateIdentifier(_ name: String) throws {
    guard !name.isEmpty,
      name.utf8.allSatisfy({ byte in
        (65...90).contains(byte) || (97...122).contains(byte)
          || (48...57).contains(byte) || byte == 95
      })
    else {
      throw ArisooError.invalidSQL("Unsafe SQLite identifier '\(name)'.")
    }
  }
}

enum SQLiteBinding {
  case text(String)
  case int64(Int64)
}
