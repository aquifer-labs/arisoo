import ArisooCore
import Foundation

/// Input shared by native and external job handlers.
public struct JobContext: Sendable, Codable {
  public let jobID: String
  public let runID: String
  public let tenant: String?
  public let configDir: String
  public let params: [String: String]
  public let args: [String]
  public let timestampUTC: String
  public let outputPath: String
  private let xcomPushHandler: (@Sendable (String, JSONValue) async throws -> Void)?
  private let xcomPullHandler: (@Sendable (String?, String) async throws -> JSONValue?)?
  private let stdoutLogHandler: (@Sendable (String) -> Void)?
  private let stderrLogHandler: (@Sendable (String) -> Void)?

  public init(
    jobID: String,
    runID: String,
    tenant: String? = nil,
    configDir: String,
    params: [String: String] = [:],
    args: [String] = [],
    timestampUTC: String = Date.now.ISO8601Format(),
    outputPath: String,
    xcomPush: (@Sendable (String, JSONValue) async throws -> Void)? = nil,
    xcomPull: (@Sendable (String?, String) async throws -> JSONValue?)? = nil,
    onStdout: (@Sendable (String) -> Void)? = nil,
    onStderr: (@Sendable (String) -> Void)? = nil
  ) {
    self.jobID = jobID
    self.runID = runID
    self.tenant = tenant
    self.configDir = configDir
    self.params = params
    self.args = args
    self.timestampUTC = timestampUTC
    self.outputPath = outputPath
    self.xcomPushHandler = xcomPush
    self.xcomPullHandler = xcomPull
    self.stdoutLogHandler = onStdout
    self.stderrLogHandler = onStderr
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    jobID = try values.decode(String.self, forKey: .jobID)
    runID = try values.decode(String.self, forKey: .runID)
    tenant = try values.decodeIfPresent(String.self, forKey: .tenant)
    configDir = try values.decode(String.self, forKey: .configDir)
    params = try values.decodeIfPresent([String: String].self, forKey: .params) ?? [:]
    args = try values.decodeIfPresent([String].self, forKey: .args) ?? []
    timestampUTC = try values.decode(String.self, forKey: .timestampUTC)
    outputPath = try values.decode(String.self, forKey: .outputPath)
    xcomPushHandler = nil
    xcomPullHandler = nil
    stdoutLogHandler = nil
    stderrLogHandler = nil
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(jobID, forKey: .jobID)
    try values.encode(runID, forKey: .runID)
    try values.encodeIfPresent(tenant, forKey: .tenant)
    try values.encode(configDir, forKey: .configDir)
    try values.encode(params, forKey: .params)
    try values.encode(args, forKey: .args)
    try values.encode(timestampUTC, forKey: .timestampUTC)
    try values.encode(outputPath, forKey: .outputPath)
  }

  /// Stores a structured XCom value for downstream tasks in the same DAG.
  public func pushXCom(key: String, value: JSONValue) async throws {
    guard let xcomPushHandler else {
      throw ArisooError.executionFailed("XCom store is not attached to this job context.")
    }
    try await xcomPushHandler(key, value)
  }

  /// Reads the latest XCom value pushed under `key`, optionally filtered by `taskID`.
  public func pullXCom(taskID: String? = nil, key: String) async throws -> JSONValue? {
    guard let xcomPullHandler else {
      return nil
    }
    return try await xcomPullHandler(taskID, key)
  }

  /// Appends an incremental stdout chunk to the active run's live log buffer.
  public func logStdout(_ text: String) {
    stdoutLogHandler?(text)
  }

  /// Appends an incremental stderr chunk to the active run's live log buffer.
  public func logStderr(_ text: String) {
    stderrLogHandler?(text)
  }

  private enum CodingKeys: String, CodingKey {
    case jobID = "job_id"
    case runID = "run_id"
    case tenant
    case configDir = "config_dir"
    case params
    case args
    case timestampUTC = "timestamp_utc"
    case outputPath = "output_path"
  }
}

/// Outcome and bounded diagnostics from a job attempt.
public struct JobExecutionResult: Sendable, Codable {
  public let ok: Bool
  public let exitCode: Int32
  public let summary: String?
  public let errorDetail: String?
  public let outputBytes: Int
  public let rowsProcessed: Int?
  public let stdoutTail: String
  public let stderrTail: String
  public let durationMs: Double

  public init(
    ok: Bool,
    exitCode: Int32,
    summary: String? = nil,
    errorDetail: String? = nil,
    outputBytes: Int = 0,
    rowsProcessed: Int? = nil,
    stdoutTail: String = "",
    stderrTail: String = "",
    durationMs: Double = 0
  ) {
    self.ok = ok
    self.exitCode = exitCode
    self.summary = summary
    self.errorDetail = errorDetail
    self.outputBytes = outputBytes
    self.rowsProcessed = rowsProcessed
    self.stdoutTail = stdoutTail
    self.stderrTail = stderrTail
    self.durationMs = durationMs
  }
}

/// An in-process job registered with the scheduler.
public protocol ArisooJob: Sendable {
  var id: String { get }

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult
}
