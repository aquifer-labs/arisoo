import ArisooCore
import Darwin
import Dispatch
import Foundation
import Synchronization

/// Runs external jobs with an isolated process group and bounded output capture.
public struct PolyglotRunner: Sendable {
  private static let tailLimit = 16 * 1024
  private let sdkDirectory: String?

  public init(sdkDirectory: String? = nil) {
    self.sdkDirectory = sdkDirectory
  }

  /// Executes one job. Timeout and cancellation terminate its process group before returning.
  public func run(
    _ spec: JobSpec,
    context: JobContext,
    secrets: any SecretProvider
  ) async throws -> JobExecutionResult {
    try await run(spec, context: context, secrets: secrets, onStdout: nil, onStderr: nil)
  }

  /// Executes one job, optionally streaming sanitized stdout/stderr chunks as they arrive.
  public func run(
    _ spec: JobSpec,
    context: JobContext,
    secrets: any SecretProvider,
    onStdout: (@Sendable (String) -> Void)?,
    onStderr: (@Sendable (String) -> Void)?
  ) async throws -> JobExecutionResult {
    let cancellation = Cancellation()
    let qos: DispatchQoS.QoSClass = spec.pool.qosClass == .background ? .background : .utility
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global(qos: qos).async {
          continuation.resume(with: Result {
            try execute(
              spec,
              context: context,
              secrets: secrets,
              cancellation: cancellation,
              onStdout: onStdout,
              onStderr: onStderr
            )
          })
        }
      }
    } onCancel: {
      cancellation.cancel()
    }
  }

  private func execute(
    _ spec: JobSpec,
    context: JobContext,
    secrets: any SecretProvider,
    cancellation: Cancellation,
    onStdout: (@Sendable (String) -> Void)?,
    onStderr: (@Sendable (String) -> Void)?
  ) throws -> JobExecutionResult {
    guard !cancellation.isCancelled else { throw CancellationError() }
    guard spec.timeoutSeconds.isFinite, spec.timeoutSeconds > 0 else {
      throw ArisooError.invalidConfig("External job timeout must be finite and positive")
    }
    let configDirectory = URL(filePath: context.configDir, directoryHint: .isDirectory)
    let workingDirectory = URL(
      filePath: spec.workingDirectory ?? ".", directoryHint: .isDirectory,
      relativeTo: configDirectory
    ).standardizedFileURL.path
    let arguments = try launchArguments(spec)
    guard arguments.allSatisfy({ !$0.utf8.contains(0) }),
      !context.configDir.utf8.contains(0), spec.workingDirectory?.utf8.contains(0) != true
    else { throw ArisooError.invalidConfig("Invalid external command or working directory") }

    var environment = ProcessInfo.processInfo.environment
    if spec.kind == .python, let sdkPath = pythonSDK(context, workingDirectory: workingDirectory) {
      let pythonPath = environment["PYTHONPATH"].flatMap { $0.isEmpty ? nil : $0 }
      environment["PYTHONPATH"] = [sdkPath, pythonPath].compactMap { $0 }.joined(separator: ":")
    }
    var secretValues: [String] = []
    for (variable, name) in spec.secretEnvMap {
      guard !variable.isEmpty, !variable.utf8.contains(0), !variable.contains("="),
        variable != "ARISOO_CONTEXT_JSON"
      else { throw ArisooError.invalidConfig("Invalid secret environment variable name") }
      let value: String?
      do {
        value = try secrets.secret(named: name)
      } catch {
        throw ArisooError.executionFailed("Could not resolve a job secret")
      }
      guard let value else { throw ArisooError.secretNotFound(name) }
      guard !value.utf8.contains(0) else {
        throw ArisooError.invalidData("A job secret contains a NUL byte")
      }
      environment[variable] = value
      if !value.isEmpty { secretValues.append(value) }
    }
    environment["ARISOO_CONTEXT_JSON"] = String(
      decoding: try JSONEncoder().encode(context),
      as: UTF8.self
    )

    let redactor = Redactor(secrets: secretValues)
    let clock = ContinuousClock()
    let started = clock.now
    let child = try ChildProcess(
      arguments: arguments,
      environment: environment,
      workingDirectory: workingDirectory
    )
    let capture = try child.collect(
      started: started,
      timeout: spec.timeoutSeconds,
      tailCapacity: Self.tailLimit + redactor.overlap,
      onStdout: onStdout.map { handler in
        { chunk in
          let text = redactor.clean(String(decoding: chunk, as: UTF8.self))
          if !text.isEmpty { handler(text) }
        }
      },
      onStderr: onStderr.map { handler in
        { chunk in
          let text = redactor.clean(String(decoding: chunk, as: UTF8.self))
          if !text.isEmpty { handler(text) }
        }
      },
      isCancelled: { cancellation.isCancelled }
    )

    let metadata = capture.resultLine.flatMap { try? JSONDecoder().decode(Metadata.self, from: $0) }
    let outputSize = try? URL(filePath: context.outputPath).resourceValues(forKeys: [.fileSizeKey])
    let elapsed = started.duration(to: clock.now).components
    return JobExecutionResult(
      ok: capture.exitCode == 0 && (metadata?.ok ?? true),
      exitCode: capture.exitCode,
      summary: metadata?.summary.map(redactor.clean),
      errorDetail: metadata?.errorDetail.map(redactor.clean),
      outputBytes: outputSize?.fileSize ?? 0,
      rowsProcessed: metadata?.rowsProcessed,
      stdoutTail: redactor.tail(capture.stdout),
      stderrTail: redactor.tail(capture.stderr),
      durationMs: Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15
    )
  }

  private func launchArguments(_ spec: JobSpec) throws -> [String] {
    guard !spec.command.isEmpty, !spec.command.hasPrefix("-") else {
      throw ArisooError.invalidConfig("External job requires a command")
    }
    switch spec.kind {
    case .python:
      return ["python3", "-u", spec.command] + spec.args
    case .rust, .exec:
      return [spec.command] + spec.args
    case .java:
      if URL(filePath: spec.command).lastPathComponent == "java" {
        return [spec.command] + spec.args
      }
      return ["java", spec.command] + spec.args
    case .swift, .sql:
      throw ArisooError.invalidConfig("Job kind requires an in-process handler")
    }
  }

  private func pythonSDK(_ context: JobContext, workingDirectory: String) -> String? {
    let roots = [context.configDir, workingDirectory, FileManager.default.currentDirectoryPath]
    var directories = roots.map { URL(filePath: $0).appending(path: "sdks/python").path }
    if let sdkDirectory {
      directories.insert(URL(filePath: sdkDirectory).appending(path: "python").path, at: 0)
    }
    return directories.first { path in
      var isDirectory: ObjCBool = false
      return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        && isDirectory.boolValue
    }
  }

  private struct Metadata: Decodable {
    let ok: Bool
    let summary: String?
    let rowsProcessed: Int?
    let errorDetail: String?
  }

  private final class Cancellation: Sendable {
    private let value = Mutex(false)

    var isCancelled: Bool { value.withLock { $0 } }

    func cancel() {
      value.withLock { $0 = true }
    }
  }

  private struct Redactor {
    let values: [String]
    let overlap: Int

    init(secrets: [String]) {
      let encoder = JSONEncoder()
      encoder.outputFormatting = .withoutEscapingSlashes
      let escaped = secrets.flatMap { value -> [String] in
        guard let data = try? encoder.encode(value) else { return [value] }
        let json = String(decoding: data.dropFirst().dropLast(), as: UTF8.self)
        return [value, json, json.replacingOccurrences(of: "/", with: "\\/")]
      }
      values = Set(escaped).sorted { $0.utf8.count > $1.utf8.count }
      overlap = max(0, (values.first?.utf8.count ?? 1) - 1)
    }

    func clean(_ input: String) -> String {
      var text = input
      for secret in values {
        text = text.replacingOccurrences(of: secret, with: "[REDACTED]")
      }
      // A replacement may itself contain a short secret.
      return values.contains(where: { text.contains($0) }) ? "" : text
    }

    func tail(_ bytes: Data) -> String {
      var text = clean(String(decoding: bytes, as: UTF8.self))
      let utf8 = text.utf8
      if utf8.count > PolyglotRunner.tailLimit {
        let start = utf8.index(utf8.endIndex, offsetBy: -PolyglotRunner.tailLimit)
        let validStart = utf8[start...].firstIndex { $0 & 0xC0 != 0x80 } ?? utf8.endIndex
        text = String(decoding: utf8[validStart...], as: UTF8.self)
      }
      return text
    }
  }
}
