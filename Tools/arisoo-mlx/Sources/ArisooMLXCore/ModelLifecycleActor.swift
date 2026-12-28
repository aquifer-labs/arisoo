import Dispatch
import Foundation
import HuggingFace
import MLX
import MLXLLM
import MLXLMCommon

/// Result metrics emitted after a completed generation run.
public struct GenerationMetrics: Sendable {
  public let promptTokens: Int
  public let completionTokens: Int
  public let promptTime: TimeInterval
  public let generateTime: TimeInterval
  public let finishReason: String
}

/// Errors raised during model resolution, loading, or generation.
public enum ModelLifecycleError: Error, CustomStringConvertible, Sendable {
  case unloadedForMemoryPressure
  case emptyMessages

  public var description: String {
    switch self {
    case .unloadedForMemoryPressure:
      return "Model unloaded due to system memory pressure"
    case .emptyMessages:
      return "Request must contain at least one message"
    }
  }
}

/// No-op downloader that returns a pre-verified local directory without network access.
private struct LocalDirectoryDownloader: Downloader {
  let directory: URL

  func download(
    id: String,
    revision: String?,
    matching patterns: [String],
    useLatest: Bool,
    progressHandler: @Sendable @escaping (Progress) -> Void
  ) async throws -> URL {
    directory
  }
}

/// Manages lazy loading, idle unloading, memory-pressure eviction, and serial GPU inference.
public actor ModelLifecycleActor {
  private let options: CLIOptions
  private let hardwareGuard: HardwareGuard

  private var container: ModelContainer?
  private var lastActivity: Date = .now
  private var activeRequests = 0
  private var isSerialBusy = false
  private var serialWaiters: [CheckedContinuation<Void, Never>] = []
  private var idleTask: Task<Void, Never>?
  private var currentGenerationTask: Task<Void, Error>?

  public init(options: CLIOptions, hardwareGuard: HardwareGuard) {
    self.options = options
    self.hardwareGuard = hardwareGuard
  }

  /// Starts periodic idle-unload checking and memory-pressure eviction monitoring.
  public func startMonitoring() {
    hardwareGuard.startMemoryPressureMonitor { [weak self] event in
      guard let self else { return }
      let label = event.contains(.critical) ? "critical" : "warning"
      Task {
        await self.handleMemoryPressure(level: label)
      }
    }

    if options.idleUnloadSecs > 0 {
      idleTask?.cancel()
      let intervalSecs = max(1.0, min(15.0, options.idleUnloadSecs / 4.0))
      idleTask = Task { [weak self] in
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(intervalSecs))
          await self?.unloadIfIdle()
        }
      }
    }
  }

  /// Stops background monitoring and releases any loaded model buffers.
  public func shutdown() async {
    idleTask?.cancel()
    idleTask = nil
    currentGenerationTask?.cancel()
    _ = await forceUnload(reason: "shutdown")
  }

  /// Current health snapshot without triggering model load.
  public func healthStatus() -> HealthResponse {
    let snap = hardwareGuard.snapshot()
    let idleSecs = max(0, Date().timeIntervalSince(lastActivity))
    return HealthResponse(
      status: snap.isThermallyCritical ? "degraded" : "ok",
      loaded: container != nil,
      model: options.model,
      freeRAMMB: snap.freeRAMMB,
      rssMB: HardwareGuard.residentMemoryMB(),
      thermalState: snap.thermalState,
      idleSecs: (idleSecs * 10).rounded() / 10,
      activeRequests: activeRequests
    )
  }

  /// Explicitly unloads the model after waiting for any active request to release the GPU.
  public func unload() async -> UnloadResponse {
    await acquireSerialSlot()
    defer { releaseSerialSlot() }
    let didUnload = releaseContainer(reason: "manual")
    return UnloadResponse(unloaded: didUnload, rssMB: HardwareGuard.residentMemoryMB())
  }

  /// Runs a single chat completion serially on the Metal GPU, streaming deltas via `onEvent`.
  public func generateChat(
    request: ChatCompletionRequest,
    onContent: @escaping @Sendable (String) -> Void,
    onReasoning: @escaping @Sendable (String) -> Void
  ) async throws -> GenerationMetrics {
    guard !request.messages.isEmpty else {
      throw ModelLifecycleError.emptyMessages
    }

    activeRequests += 1
    defer {
      activeRequests -= 1
      lastActivity = .now
    }

    await acquireSerialSlot()
    defer {
      lastActivity = .now
      releaseSerialSlot()
    }

    try hardwareGuard.checkCanInfer()
    let loaded = try await ensureLoaded()
    lastActivity = .now

    let promptMessages = normalizedPromptMessages(from: request)

    let temperature = Float(request.temperature ?? 0.7)
    let topP = Float(request.topP ?? 0.95)
    let maxTokens = request.maxTokens ?? 1024
    let parameters = GenerateParameters(
      maxTokens: maxTokens,
      temperature: temperature,
      topP: topP
    )

    let metricsBox = MetricsBox()
    let runTask: Task<Void, Error> = Task {
      try await loaded.perform { context in
        let messages = promptMessages.map { role, content in
          Chat.Message(role: Self.chatRole(role), content: content)
        }
        let userInput = UserInput(chat: messages)
        let lmInput = try await context.processor.prepare(input: userInput)
        let stream = try generate(
          input: lmInput,
          parameters: parameters,
          context: context
        )
        for await event in stream {
          try Task.checkCancellation()
          switch event {
          case .chunk(let text):
            if !text.isEmpty {
              onContent(text)
            }
          case .reasoning(let thought):
            if !thought.isEmpty {
              onReasoning(thought)
            }
          case .info(let info):
            metricsBox.set(
              GenerationMetrics(
                promptTokens: info.promptTokenCount,
                completionTokens: info.generationTokenCount,
                promptTime: info.promptTime,
                generateTime: info.generateTime,
                finishReason: info.stopReason == .length ? "length" : "stop"
              )
            )
          case .toolCall, .rejectedToolCall, .steering:
            break
          }
        }
      }
    }
    currentGenerationTask = runTask
    defer { currentGenerationTask = nil }

    do {
      try await runTask.value
    } catch is CancellationError {
      throw ModelLifecycleError.unloadedForMemoryPressure
    }

    return metricsBox.value ?? GenerationMetrics(
      promptTokens: 0,
      completionTokens: 0,
      promptTime: 0,
      generateTime: 0,
      finishReason: "stop"
    )
  }

  // MARK: - Loading & eviction

  private func ensureLoaded() async throws -> ModelContainer {
    if let container {
      return container
    }

    try hardwareGuard.checkCanLoad()
    let started = ContinuousClock.now
    let localDir = Self.resolveLocalModelDirectory(model: options.model, cacheDir: options.cacheDir)
    let extraEOS: Set<String> = ["<turn|>", "<end_of_turn>"]

    let loaded: ModelContainer
    if let localDir {
      Self.log("loading local model from \(localDir.path)")
      let config = ModelConfiguration(directory: localDir, extraEOSTokens: extraEOS)
      loaded = try await LLMModelFactory.shared.loadContainer(
        from: LocalDirectoryDownloader(directory: localDir),
        using: HuggingFaceTokenizerLoader(),
        configuration: config
      )
    } else {
      Self.log("loading hub model \(options.model) into cache \(options.cacheDir.path)")
      try FileManager.default.createDirectory(
        at: options.cacheDir,
        withIntermediateDirectories: true
      )
      let hubCache = HubCache(cacheDirectory: options.cacheDir)
      let hubClient = HubClient(cache: hubCache)
      let config = ModelConfiguration(id: options.model, extraEOSTokens: extraEOS)
      loaded = try await LLMModelFactory.shared.loadContainer(
        from: HubDownloader(hubClient),
        using: HuggingFaceTokenizerLoader(),
        configuration: config
      )
    }

    let elapsed = started.duration(to: .now)
    let elapsedSecs =
      Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    self.container = loaded
    self.lastActivity = .now
    Self.log(
      String(
        format: "loaded %@ in %.2fs (rss=%d MB, free=%d MB)",
        options.model,
        elapsedSecs,
        HardwareGuard.residentMemoryMB(),
        HardwareGuard.availableMemoryMB()
      )
    )
    return loaded
  }

  private func unloadIfIdle() {
    guard options.idleUnloadSecs > 0 else { return }
    guard container != nil, activeRequests == 0, !isSerialBusy else { return }
    let idle = Date().timeIntervalSince(lastActivity)
    if idle >= options.idleUnloadSecs {
      _ = releaseContainer(reason: String(format: "idle %.0fs", idle))
    }
  }

  private func handleMemoryPressure(level: String) {
    Self.log("memory pressure (\(level)) received; evicting model")
    currentGenerationTask?.cancel()
    _ = releaseContainer(reason: "memory-pressure-\(level)")
  }

  private func forceUnload(reason: String) async -> Bool {
    currentGenerationTask?.cancel()
    return releaseContainer(reason: reason)
  }

  private func releaseContainer(reason: String) -> Bool {
    guard container != nil else { return false }
    let beforeRSS = HardwareGuard.residentMemoryMB()
    container = nil
    Memory.clearCache()
    let afterRSS = HardwareGuard.residentMemoryMB()
    Self.log("unloaded model (\(reason)): rss \(beforeRSS) MB -> \(afterRSS) MB")
    return true
  }

  // MARK: - Serial GPU slot

  private func acquireSerialSlot() async {
    if !isSerialBusy {
      isSerialBusy = true
      return
    }
    await withCheckedContinuation { continuation in
      serialWaiters.append(continuation)
    }
  }

  private func releaseSerialSlot() {
    if serialWaiters.isEmpty {
      isSerialBusy = false
    } else {
      let next = serialWaiters.removeFirst()
      next.resume()
    }
  }

  // MARK: - Helpers

  static func resolveLocalModelDirectory(model: String, cacheDir: URL) -> URL? {
    let fm = FileManager.default
    let expanded = (model as NSString).expandingTildeInPath
    let direct = URL(fileURLWithPath: expanded, isDirectory: true)
    if isCompleteModelDir(direct, fileManager: fm) {
      return direct
    }
    if let slug = model.split(separator: "/").last {
      let cached = cacheDir.appendingPathComponent(String(slug), isDirectory: true)
      if isCompleteModelDir(cached, fileManager: fm) {
        return cached
      }
    }
    return nil
  }

  private static func isCompleteModelDir(_ url: URL, fileManager: FileManager) -> Bool {
    let configURL = url.appendingPathComponent("config.json")
    guard fileManager.fileExists(atPath: configURL.path) else { return false }
    let contents = (try? fileManager.contentsOfDirectory(atPath: url.path)) ?? []
    return contents.contains { $0.hasSuffix(".safetensors") }
  }

  private static func chatRole(_ raw: String) -> Chat.Message.Role {
    switch raw {
    case "system": return .system
    case "assistant": return .assistant
    case "tool": return .tool
    default: return .user
    }
  }

  private static func log(_ message: String) {
    let line = "[arisoo-mlx] \(message)\n"
    FileHandle.standardError.write(Data(line.utf8))
  }
}

private final class MetricsBox: @unchecked Sendable {
  private let lock = NSLock()
  private var storage: GenerationMetrics?

  var value: GenerationMetrics? {
    lock.lock()
    defer { lock.unlock() }
    return storage
  }

  func set(_ metrics: GenerationMetrics) {
    lock.lock()
    storage = metrics
    lock.unlock()
  }
}
