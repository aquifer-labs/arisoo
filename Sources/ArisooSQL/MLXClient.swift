import ArisooCore
import Foundation

/// Health payload returned by `arisoo-mlx` (`GET /health`).
public struct MLXHealthReport: Sendable, Codable, Equatable {
  public var ok: Bool
  public var baseURL: String
  public var statusCode: Int
  public var backend: String?
  public var model: String?
  public var detail: String?

  public init(
    ok: Bool,
    baseURL: String,
    statusCode: Int,
    backend: String? = nil,
    model: String? = nil,
    detail: String? = nil
  ) {
    self.ok = ok
    self.baseURL = baseURL
    self.statusCode = statusCode
    self.backend = backend
    self.model = model
    self.detail = detail
  }

  enum CodingKeys: String, CodingKey {
    case ok, backend, model, detail
    case baseURL = "base_url"
    case statusCode = "status_code"
  }
}

/// Model descriptor returned by OpenAI-compatible `GET /v1/models`.
public struct MLXModelInfo: Sendable, Codable, Equatable {
  public var id: String
  public var ownedBy: String?

  public init(id: String, ownedBy: String? = nil) {
    self.id = id
    self.ownedBy = ownedBy
  }

  enum CodingKeys: String, CodingKey {
    case id
    case ownedBy = "owned_by"
  }
}

/// Aggregated gateway status returned by `arisoo mlx status`.
public struct MLXStatusReport: Sendable, Codable, Equatable {
  public var reachable: Bool
  public var baseURL: String
  public var health: MLXHealthReport
  public var models: [MLXModelInfo]
  public var activeModel: String?
  public var memoryMB: Double?
  public var rawStatus: JSONValue?

  public init(
    reachable: Bool,
    baseURL: String,
    health: MLXHealthReport,
    models: [MLXModelInfo] = [],
    activeModel: String? = nil,
    memoryMB: Double? = nil,
    rawStatus: JSONValue? = nil
  ) {
    self.reachable = reachable
    self.baseURL = baseURL
    self.health = health
    self.models = models
    self.activeModel = activeModel
    self.memoryMB = memoryMB
    self.rawStatus = rawStatus
  }

  enum CodingKeys: String, CodingKey {
    case reachable, health, models
    case baseURL = "base_url"
    case activeModel = "active_model"
    case memoryMB = "memory_mb"
    case rawStatus = "raw_status"
  }
}

/// Result returned by `arisoo mlx unload`.
public struct MLXUnloadReport: Sendable, Codable, Equatable {
  public var ok: Bool
  public var baseURL: String
  public var statusCode: Int
  public var model: String?
  public var message: String

  public init(ok: Bool, baseURL: String, statusCode: Int, model: String? = nil, message: String) {
    self.ok = ok
    self.baseURL = baseURL
    self.statusCode = statusCode
    self.model = model
    self.message = message
  }

  enum CodingKeys: String, CodingKey {
    case ok, model, message
    case baseURL = "base_url"
    case statusCode = "status_code"
  }
}

/// Result returned by `arisoo mlx bench`.
public struct MLXBenchReport: Sendable, Codable, Equatable {
  public var ok: Bool
  public var baseURL: String
  public var model: String
  public var latencyMs: Double
  public var promptTokens: Int?
  public var completionTokens: Int?
  public var tokensPerSecond: Double?
  public var sampleOutput: String

  public init(
    ok: Bool,
    baseURL: String,
    model: String,
    latencyMs: Double,
    promptTokens: Int? = nil,
    completionTokens: Int? = nil,
    tokensPerSecond: Double? = nil,
    sampleOutput: String
  ) {
    self.ok = ok
    self.baseURL = baseURL
    self.model = model
    self.latencyMs = latencyMs
    self.promptTokens = promptTokens
    self.completionTokens = completionTokens
    self.tokensPerSecond = tokensPerSecond
    self.sampleOutput = sampleOutput
  }

  enum CodingKeys: String, CodingKey {
    case ok, model
    case baseURL = "base_url"
    case latencyMs = "latency_ms"
    case promptTokens = "prompt_tokens"
    case completionTokens = "completion_tokens"
    case tokensPerSecond = "tokens_per_second"
    case sampleOutput = "sample_output"
  }
}

/// Minimal HTTP client for the local `arisoo-mlx` OpenAI-compatible gateway (`127.0.0.1:8080`).
public struct MLXClient: Sendable {
  public let baseURL: URL
  public let defaultModel: String?
  private let session: URLSession

  public init(
    baseURL: URL = URL(string: MLXConfig.defaultBaseURL)!,
    defaultModel: String? = nil,
    timeoutSeconds: TimeInterval = 30,
    session: URLSession? = nil
  ) {
    self.baseURL = baseURL
    self.defaultModel = defaultModel
    if let session {
      self.session = session
    } else {
      let cfg = URLSessionConfiguration.ephemeral
      cfg.timeoutIntervalForRequest = max(1, timeoutSeconds)
      cfg.timeoutIntervalForResource = max(2, timeoutSeconds * 2)
      self.session = URLSession(configuration: cfg)
    }
  }

  /// Resolves the gateway URL from explicit `--url`, `[mlx]`, `[memory.translation]`, or default `:8080`.
  public static func resolveBaseURL(explicit: String?, config: ArisooConfig?) -> URL {
    if let explicit = explicit?.trimmingCharacters(in: .whitespacesAndNewlines),
      !explicit.isEmpty, let url = URL(string: explicit)
    {
      return url
    }
    if let cfgURL = config?.mlx.baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
      !cfgURL.isEmpty, let url = URL(string: cfgURL)
    {
      if cfgURL != MLXConfig.defaultBaseURL {
        return url
      }
    }
    if let endpoints = config?.memory?.translation.endpoints {
      for raw in endpoints {
        guard let url = URL(string: raw) else { continue }
        if url.port == 8080 || raw.lowercased().contains("mlx") {
          return url
        }
      }
    }
    return URL(string: MLXConfig.defaultBaseURL)!
  }

  /// Builds the exact OpenAI-compatible `/v1/chat/completions` JSON body used by `bench()`.
  public static func buildBenchRequestBody(
    model: String,
    prompt: String,
    maxTokens: Int
  ) -> JSONValue {
    .object([
      "model": .string(model),
      "temperature": .number(0.0),
      "max_tokens": .integer(Int64(max(1, min(maxTokens, 2048)))),
      "messages": .array([
        .object([
          "role": .string("user"),
          "content": .string(prompt),
        ]),
      ]),
    ])
  }

  public func health() async -> MLXHealthReport {
    let url = endpoint("health")
    var req = URLRequest(url: url)
    req.timeoutInterval = 3
    do {
      let (data, resp) = try await session.data(for: req)
      let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
      let parsed = try? JSONValue.parse(data: data).objectValue
      let ok = (200...299).contains(code) && (parsed?["ok"]?.boolValue ?? (parsed?["status"]?.stringValue != "error"))
      let model = parsed?["model"]?.stringValue ?? parsed?["loaded_model"]?.stringValue
      let backend = parsed?["backend"]?.stringValue ?? parsed?["engine"]?.stringValue
      let detail = parsed?["status"]?.stringValue ?? parsed?["message"]?.stringValue
      return MLXHealthReport(
        ok: ok,
        baseURL: baseURL.absoluteString,
        statusCode: code,
        backend: backend,
        model: model,
        detail: detail
      )
    } catch {
      return MLXHealthReport(
        ok: false,
        baseURL: baseURL.absoluteString,
        statusCode: 0,
        detail: error.localizedDescription
      )
    }
  }

  public func status() async -> MLXStatusReport {
    async let h = health()
    async let m = listModels()
    async let raw = fetchStatusJSON()
    let (healthReport, models, rawJSON) = await (h, m, raw)
    let rawObj = rawJSON?.objectValue
    let activeModel = rawObj?["active_model"]?.stringValue
      ?? rawObj?["loaded_model"]?.stringValue
      ?? rawObj?["model"]?.stringValue
      ?? healthReport.model
      ?? models.first?.id
    let memoryMB = rawObj?["memory_mb"]?.doubleValue
      ?? rawObj?["rss_mb"]?.doubleValue
      ?? rawObj?["memory_bytes"]?.doubleValue.map { $0 / (1024 * 1024) }
    let reachable = healthReport.statusCode > 0 || !models.isEmpty || rawJSON != nil
    return MLXStatusReport(
      reachable: reachable,
      baseURL: baseURL.absoluteString,
      health: healthReport,
      models: models,
      activeModel: activeModel,
      memoryMB: memoryMB,
      rawStatus: rawJSON
    )
  }

  public func unload(model: String? = nil) async -> MLXUnloadReport {
    let targetModel = model ?? defaultModel
    let bodyObj: [String: JSONValue] = targetModel.map { ["model": .string($0)] } ?? [:]
    let body = (try? JSONEncoder().encode(JSONValue.object(bodyObj))) ?? Data("{}".utf8)
    for path in ["v1/models/unload", "unload"] {
      var req = URLRequest(url: endpoint(path))
      req.httpMethod = "POST"
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.httpBody = body
      do {
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 && path != "unload" { continue }
        let parsed = try? JSONValue.parse(data: data).objectValue
        let ok = (200...299).contains(code)
        let msg = parsed?["message"]?.stringValue
          ?? parsed?["status"]?.stringValue
          ?? (ok ? "Unload requested." : "HTTP \(code)")
        return MLXUnloadReport(
          ok: ok,
          baseURL: baseURL.absoluteString,
          statusCode: code,
          model: targetModel,
          message: msg
        )
      } catch {
        if path != "unload" { continue }
        return MLXUnloadReport(
          ok: false,
          baseURL: baseURL.absoluteString,
          statusCode: 0,
          model: targetModel,
          message: error.localizedDescription
        )
      }
    }
    return MLXUnloadReport(
      ok: false,
      baseURL: baseURL.absoluteString,
      statusCode: 404,
      model: targetModel,
      message: "Unload endpoint not found."
    )
  }

  public func bench(
    prompt: String = "Translate to Russian: Local lakehouse ready.",
    maxTokens: Int = 64,
    model: String? = nil
  ) async throws -> MLXBenchReport {
    let resolvedModel: String
    if let explicit = model?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
      resolvedModel = explicit
    } else if let def = defaultModel?.trimmingCharacters(in: .whitespacesAndNewlines), !def.isEmpty {
      resolvedModel = def
    } else {
      resolvedModel = await listModels().first?.id ?? "default"
    }

    var req = URLRequest(url: endpoint("v1/chat/completions"))
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let payload = Self.buildBenchRequestBody(model: resolvedModel, prompt: prompt, maxTokens: maxTokens)
    req.httpBody = try JSONEncoder().encode(payload)

    let started = ContinuousClock.now
    let (data, resp) = try await session.data(for: req)
    let elapsed = started.duration(to: .now)
    let latencyMs = Double(elapsed.components.seconds) * 1000.0
      + Double(elapsed.components.attoseconds) / 1e15
    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
    guard (200...299).contains(code) else {
      throw ArisooError.executionFailed("arisoo-mlx bench failed (HTTP \(code)).")
    }
    let parsed = try JSONValue.parse(data: data).objectValue ?? [:]
    let usage = parsed["usage"]?.objectValue
    let promptTokens = usage?["prompt_tokens"]?.intValue
    let completionTokens = usage?["completion_tokens"]?.intValue
    let text = parsed["choices"]?.arrayValue?.first?
      .objectValue?["message"]?.objectValue?["content"]?.stringValue ?? ""
    let tps = completionTokens.flatMap { tokens -> Double? in
      guard latencyMs > 0 else { return nil }
      return ((Double(tokens) / (latencyMs / 1000.0)) * 10).rounded() / 10
    }
    let responseModel = parsed["model"]?.stringValue ?? resolvedModel
    return MLXBenchReport(
      ok: true,
      baseURL: baseURL.absoluteString,
      model: responseModel,
      latencyMs: (latencyMs * 10).rounded() / 10,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
      tokensPerSecond: tps,
      sampleOutput: String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
    )
  }

  private func listModels() async -> [MLXModelInfo] {
    var req = URLRequest(url: endpoint("v1/models"))
    req.timeoutInterval = 3
    guard let (data, resp) = try? await session.data(for: req),
      (resp as? HTTPURLResponse)?.statusCode == 200,
      let parsed = try? JSONValue.parse(data: data).objectValue,
      let items = parsed["data"]?.arrayValue
    else { return [] }
    return items.compactMap { item in
      guard let obj = item.objectValue, let id = obj["id"]?.stringValue, !id.isEmpty else {
        return nil
      }
      return MLXModelInfo(id: id, ownedBy: obj["owned_by"]?.stringValue)
    }
  }

  private func fetchStatusJSON() async -> JSONValue? {
    for path in ["v1/status", "status"] {
      var req = URLRequest(url: endpoint(path))
      req.timeoutInterval = 3
      guard let (data, resp) = try? await session.data(for: req),
        (resp as? HTTPURLResponse)?.statusCode == 200,
        let parsed = try? JSONValue.parse(data: data)
      else { continue }
      return parsed
    }
    return nil
  }

  private func endpoint(_ path: String) -> URL {
    let base = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    return URL(string: "\(base)/\(clean)") ?? baseURL
  }
}
