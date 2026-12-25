import Foundation

/// Snapshot of live or persisted logs for a single job execution.
public struct RunLogSnapshot: Sendable, Codable, Equatable {
  public let runID: String
  public let jobID: String
  public let status: JobRunStatus
  public let startedAt: Date
  public let elapsedMs: Double
  public let exitCode: Int32?
  public let stdout: String
  public let stderr: String
  public let live: Bool
  public let summary: String?
  public let errorDetail: String?

  public init(
    runID: String,
    jobID: String,
    status: JobRunStatus,
    startedAt: Date,
    elapsedMs: Double,
    exitCode: Int32? = nil,
    stdout: String = "",
    stderr: String = "",
    live: Bool,
    summary: String? = nil,
    errorDetail: String? = nil
  ) {
    self.runID = runID
    self.jobID = jobID
    self.status = status
    self.startedAt = startedAt
    self.elapsedMs = elapsedMs
    self.exitCode = exitCode
    self.stdout = stdout
    self.stderr = stderr
    self.live = live
    self.summary = summary
    self.errorDetail = errorDetail
  }

  enum CodingKeys: String, CodingKey {
    case runID = "run_id"
    case jobID = "job_id"
    case status
    case startedAt = "started_at"
    case elapsedMs = "elapsed_ms"
    case exitCode = "exit_code"
    case stdout
    case stderr
    case live
    case summary
    case errorDetail = "error_detail"
  }
}

/// Thread-safe bounded ring buffer capturing incremental stdout/stderr per active `run_id`.
public final class LiveRunLogBuffer: @unchecked Sendable {
  public static let defaultStreamCapacityBytes = 64 * 1024
  public static let defaultMaxRetainedFinished = 64

  private struct Entry {
    let runID: String
    let jobID: String
    let startedAt: Date
    var finishedAt: Date?
    var status: JobRunStatus
    var exitCode: Int32?
    var summary: String?
    var errorDetail: String?
    var stdout = Data()
    var stderr = Data()
    var live: Bool
    var lastTouched: Date
  }

  private let lock = NSLock()
  private let streamCapacity: Int
  private let maxRetainedFinished: Int
  private var entries: [String: Entry] = [:]

  public init(
    streamCapacityBytes: Int = LiveRunLogBuffer.defaultStreamCapacityBytes,
    maxRetainedFinished: Int = LiveRunLogBuffer.defaultMaxRetainedFinished
  ) {
    self.streamCapacity = max(1024, streamCapacityBytes)
    self.maxRetainedFinished = max(1, maxRetainedFinished)
  }

  public func register(runID: String, jobID: String, startedAt: Date = .now) {
    lock.lock()
    defer { lock.unlock() }
    entries[runID] = Entry(
      runID: runID,
      jobID: jobID,
      startedAt: startedAt,
      finishedAt: nil,
      status: .running,
      exitCode: nil,
      summary: nil,
      errorDetail: nil,
      live: true,
      lastTouched: startedAt
    )
    pruneLocked()
  }

  public func appendStdout(runID: String, bytes: ArraySlice<UInt8>) {
    guard !bytes.isEmpty else { return }
    lock.lock()
    defer { lock.unlock() }
    guard var entry = entries[runID] else { return }
    Self.appendBounded(bytes, to: &entry.stdout, capacity: streamCapacity)
    entry.lastTouched = .now
    entries[runID] = entry
  }

  public func appendStderr(runID: String, bytes: ArraySlice<UInt8>) {
    guard !bytes.isEmpty else { return }
    lock.lock()
    defer { lock.unlock() }
    guard var entry = entries[runID] else { return }
    Self.appendBounded(bytes, to: &entry.stderr, capacity: streamCapacity)
    entry.lastTouched = .now
    entries[runID] = entry
  }

  public func appendStdout(runID: String, text: String) {
    guard !text.isEmpty else { return }
    var bytes = Array(text.utf8)
    appendStdout(runID: runID, bytes: bytes[...])
    bytes.removeAll(keepingCapacity: false)
  }

  public func appendStderr(runID: String, text: String) {
    guard !text.isEmpty else { return }
    var bytes = Array(text.utf8)
    appendStderr(runID: runID, bytes: bytes[...])
    bytes.removeAll(keepingCapacity: false)
  }

  public func finish(
    runID: String,
    status: JobRunStatus,
    finishedAt: Date = .now,
    exitCode: Int32? = nil,
    stdoutTail: String? = nil,
    stderrTail: String? = nil,
    summary: String? = nil,
    errorDetail: String? = nil
  ) {
    lock.lock()
    defer { lock.unlock() }
    guard var entry = entries[runID] else { return }
    entry.status = status
    entry.finishedAt = finishedAt
    entry.exitCode = exitCode
    entry.summary = summary
    entry.errorDetail = errorDetail
    entry.live = false
    entry.lastTouched = finishedAt
    if entry.stdout.isEmpty, let stdoutTail, !stdoutTail.isEmpty {
      entry.stdout = Data(stdoutTail.utf8)
      if entry.stdout.count > streamCapacity {
        entry.stdout.removeFirst(entry.stdout.count - streamCapacity)
      }
    }
    if entry.stderr.isEmpty, let stderrTail, !stderrTail.isEmpty {
      entry.stderr = Data(stderrTail.utf8)
      if entry.stderr.count > streamCapacity {
        entry.stderr.removeFirst(entry.stderr.count - streamCapacity)
      }
    }
    entries[runID] = entry
    pruneLocked()
  }

  public func snapshot(runID: String, now: Date = .now) -> RunLogSnapshot? {
    lock.lock()
    defer { lock.unlock() }
    guard let entry = entries[runID] else { return nil }
    let end = entry.finishedAt ?? now
    let elapsedMs = max(0, end.timeIntervalSince(entry.startedAt) * 1000.0)
    return RunLogSnapshot(
      runID: entry.runID,
      jobID: entry.jobID,
      status: entry.status,
      startedAt: entry.startedAt,
      elapsedMs: elapsedMs,
      exitCode: entry.exitCode,
      stdout: Self.decodeValidUTF8Tail(entry.stdout),
      stderr: Self.decodeValidUTF8Tail(entry.stderr),
      live: entry.live,
      summary: entry.summary,
      errorDetail: entry.errorDetail
    )
  }

  private static func appendBounded(_ bytes: ArraySlice<UInt8>, to buffer: inout Data, capacity: Int) {
    if bytes.count >= capacity {
      buffer = Data(bytes.suffix(capacity))
      return
    }
    buffer.append(contentsOf: bytes)
    if buffer.count > capacity {
      buffer.removeFirst(buffer.count - capacity)
    }
  }

  private static func decodeValidUTF8Tail(_ data: Data) -> String {
    guard !data.isEmpty else { return "" }
    var idx = data.startIndex
    var skipped = 0
    while idx < data.endIndex && skipped < 3 && (data[idx] & 0xC0) == 0x80 {
      idx = data.index(after: idx)
      skipped += 1
    }
    return String(decoding: data[idx...], as: UTF8.self)
  }

  private func pruneLocked() {
    let finished = entries.values.filter { !$0.live }.sorted { $0.lastTouched < $1.lastTouched }
    let overflow = finished.count - maxRetainedFinished
    guard overflow > 0 else { return }
    for item in finished.prefix(overflow) {
      entries.removeValue(forKey: item.runID)
    }
  }
}
