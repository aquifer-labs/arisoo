import ArisooCore
import Dispatch
import Foundation

/// Database limits and trusted startup SQL for an engine.
public struct EngineConfig: Sendable {
  public var databasePath: String?
  public var threads: Int
  public var memoryLimit: String
  public var poolSize: Int
  public var attachStatements: [String]
  public var sandboxExternalAccess: Bool
  public var allowedPaths: [String]

  /// Each startup array entry is one statement. Session settings and temporary objects are
  /// applied to every connection. Catalog attachments and other database changes run once.
  public init(
    databasePath: String? = nil,
    threads: Int = 2,
    memoryLimit: String = "512MB",
    poolSize: Int = 1,
    attachStatements: [String] = [],
    sandboxExternalAccess: Bool = false,
    allowedPaths: [String] = []
  ) {
    self.databasePath = databasePath
    self.threads = threads
    self.memoryLimit = memoryLimit
    self.poolSize = poolSize
    self.attachStatements = attachStatements
    self.sandboxExternalAccess = sandboxExternalAccess
    self.allowedPaths = allowedPaths
  }
}

/// Shared classifier for transient Postgres/DuckLake catalog startup & connection errors.
public enum CatalogErrorClassifier {
  public static let transientPatterns: [String] = [
    "connection refused",
    "consistent recovery state has not been yet reached",
    "the database system is starting up",
    "could not connect to server",
  ]

  public static func isTransient(_ message: String) -> Bool {
    let lower = message.lowercased()
    return transientPatterns.contains { lower.contains($0) }
  }
}

/// Runs DuckDB work on a bounded pool of independent sessions.
public actor ArisooEngine: QueryExecutor {
  public static let defaultStartupRetryDelays: [TimeInterval] = [1, 2, 4]
  private struct Waiter {
    let id: UUID
    let continuation: CheckedContinuation<DuckDBConnection, any Error>
  }

  private let showDiagnostics: Bool
  private var idle: [DuckDBConnection]
  private var waiters: [Waiter] = []
  private var active = 0
  private var closed = false
  private var closeWaiters: [CheckedContinuation<Void, Never>] = []

  /// Opens the pool, runs trusted startup statements, and optionally locks down external access.
  public init(config: EngineConfig = .init()) throws {
    try self.init(config: config, startupRetryDelays: Self.defaultStartupRetryDelays) { delay in
      Thread.sleep(forTimeInterval: delay)
    }
  }

  init(
    config: EngineConfig,
    startupRetryDelays: [TimeInterval],
    sleepHandler: (TimeInterval) -> Void
  ) throws {
    guard config.poolSize > 0 else {
      throw ArisooError.invalidConfig("DuckDB poolSize must be positive.")
    }

    let redactedSecrets = DuckDBErrorSanitizer.extractSecretLiterals(from: config.attachStatements)
    let database = try DuckDBDatabase(
      path: config.databasePath,
      threads: config.threads,
      memoryLimit: config.memoryLimit
    )
    var connections: [DuckDBConnection] = []
    for _ in 0..<config.poolSize {
      connections.append(try database.connect(redactedSecrets: redactedSecrets))
    }
    if config.sandboxExternalAccess {
      // Secret Manager settings must be locked before any ATTACH initializes the manager.
      try connections[0].execute(
        """
        SET allow_persistent_secrets = false;
        SET allow_unredacted_secrets = false;
        """,
        timeoutSeconds: 300,
        showDiagnostics: true
      )
    }
    for (index, statement) in config.attachStatements.enumerated() {
      let sql = statement.trimmingCharacters(in: .whitespacesAndNewlines)
      if sql.isEmpty || sql.hasPrefix("--") && !sql.contains(where: \.isNewline) { continue }
      let targets = Self.isSessionStatement(sql) ? connections[...] : connections.prefix(1)
      for connection in targets {
        var attempt = 0
        while true {
          do {
            try connection.execute(statement, timeoutSeconds: 300, showDiagnostics: true)
            break
          } catch {
            let detail = DuckDBErrorSanitizer.sanitize(
              error.localizedDescription, additionalSecrets: redactedSecrets
            )
            if CatalogErrorClassifier.isTransient(detail), attempt < startupRetryDelays.count {
              sleepHandler(startupRetryDelays[attempt])
              attempt += 1
              continue
            }
            throw ArisooError.databaseError("DuckDB startup statement \(index + 1) failed. \(detail)")
          }
        }
      }
    }

    if config.sandboxExternalAccess {
      var allowedFiles: [String] = []
      var allowedDirs: [String] = []
      let fm = FileManager.default
      for entry in config.allowedPaths {
        var isDir: ObjCBool = false
        if entry.hasSuffix("/") || (fm.fileExists(atPath: entry, isDirectory: &isDir) && isDir.boolValue) {
          allowedDirs.append(entry)
        } else {
          allowedFiles.append(entry)
        }
      }
      let filesSQL = allowedFiles.map(Self.sqlSingleQuoted).joined(separator: ", ")
      let dirsSQL = allowedDirs.map(Self.sqlSingleQuoted).joined(separator: ", ")
      try connections[0].execute(
        """
        SET allowed_paths = [\(filesSQL)];
        SET allowed_directories = [\(dirsSQL)];
        SET allow_community_extensions = false;
        SET autoinstall_known_extensions = false;
        SET enable_external_access = false;
        SET lock_configuration = true;
        """,
        timeoutSeconds: 300,
        showDiagnostics: true
      )
    }

    // Diagnostics are always enabled and redacted via DuckDBErrorSanitizer.
    showDiagnostics = true
    idle = connections
  }

  /// Runs one statement and returns budgeted results.
  public func query(
    _ sql: String,
    budget: QueryBudget = .internalDefault
  ) async throws -> QueryTable {
    let showDiagnostics = self.showDiagnostics
    return try await withConnection { connection in
      try connection.query(sql, budget: budget, showDiagnostics: showDiagnostics)
    }
  }

  /// Runs one prepared statement with positional parameters.
  public func query(
    _ sql: String, bindings: [CellValue], budget: QueryBudget = .internalDefault
  ) async throws -> QueryTable {
    let showDiagnostics = self.showDiagnostics
    return try await withConnection { connection in
      try connection.query(sql, budget: budget, showDiagnostics: showDiagnostics, bindings: bindings)
    }
  }

  /// Creates a temporary staging table, appends rows, and commits the supplied SQL as one lease.
  public func stageAndExecute(
    rows: [[CellValue]], stage: String, prepare: String, write: String,
    timeoutSeconds: Double = 60
  ) async throws {
    try await withConnection { connection in
      try connection.stageAndExecute(
        rows: rows, stage: stage, prepare: prepare, write: write, timeoutSeconds: timeoutSeconds)
    }
  }

  /// Executes SQL with a deadline for the active database work.
  public func execute(_ sql: String, timeoutSeconds: Double = 300) async throws {
    let showDiagnostics = self.showDiagnostics
    try await withConnection { connection in
      try connection.execute(sql, timeoutSeconds: timeoutSeconds, showDiagnostics: showDiagnostics)
    }
  }

  /// Rejects waiting and new requests, then waits for leased sessions to finish.
  public func close() async {
    closed = true
    idle.removeAll()
    for waiter in waiters {
      waiter.continuation.resume(throwing: Self.closedError)
    }
    waiters.removeAll()
    if active > 0 {
      await withCheckedContinuation { closeWaiters.append($0) }
    }
  }

  /// Quotes an SQL string literal, including embedded apostrophes.
  public static func sqlSingleQuoted(_ value: String) -> String {
    "'\(value.replacing("'", with: "''"))'"
  }

  /// Quotes an SQL identifier, including embedded double quotes.
  public static func sqlIdentifier(_ value: String) -> String {
    "\"\(value.replacing("\"", with: "\"\""))\""
  }

  private static var closedError: ArisooError { .databaseError("The DuckDB engine is closed.") }

  private static func isSessionStatement(_ sql: String) -> Bool {
    let pattern = #"""
      (?isx)\A
      (?:\s+|--[^\r\n]*(?:\r?\n|\z)|/\*.*?\*/)*
      (?:USE\b|(?:SET|RESET)\b(?!\s+GLOBAL\b)|PRAGMA\b|
         CREATE\s+(?:OR\s+REPLACE\s+)?TEMP(?:ORARY)?\b(?!\s+SECRET\b))
      """#
    return sql.range(of: pattern, options: .regularExpression) != nil
  }

  private func withConnection<T: Sendable>(
    _ body: @escaping @Sendable (DuckDBConnection) throws -> T
  ) async throws -> T {
    let connection = try await acquire()
    defer { release(connection) }
    try Task.checkCancellation()
    // The blocking C API must not occupy Swift's cooperative executor.
    return try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(with: Result { try body(connection) })
      }
    }
  }

  private func acquire() async throws -> DuckDBConnection {
    try Task.checkCancellation()
    guard !closed else { throw Self.closedError }
    if let connection = idle.popLast() {
      active += 1
      return connection
    }
    let id = UUID()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        waiters.append(Waiter(id: id, continuation: continuation))
      }
    } onCancel: {
      Task { await self.cancelWaiter(id) }
    }
  }

  private func cancelWaiter(_ id: UUID) {
    guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
    waiters.remove(at: index).continuation.resume(throwing: CancellationError())
  }

  private func release(_ connection: DuckDBConnection) {
    if !waiters.isEmpty {
      waiters.removeFirst().continuation.resume(returning: connection)
      return
    }

    active -= 1
    if !closed {
      idle.append(connection)
    } else if active == 0 {
      for waiter in closeWaiters {
        waiter.resume()
      }
      closeWaiters.removeAll()
    }
  }
}
