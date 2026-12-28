import ArisooCore
import ArisooSQL
import Foundation

/// CLI handler for `arisoo mlx <status|health|unload|bench>`.
enum MLXCommand {
  static func run(args: [String]) async throws {
    let sub = args.first ?? "status"
    let rest = Array(args.dropFirst())
    let asJSON = rest.contains("--json")
    let config = try? loadOptionalConfig(from: rest)
    let explicitURL = flagValue("--url", in: rest)
    let model = flagValue("--model", in: rest) ?? config?.mlx.model
    let baseURL = MLXClient.resolveBaseURL(explicit: explicitURL, config: config)
    let client = MLXClient(
      baseURL: baseURL,
      defaultModel: model,
      timeoutSeconds: config?.mlx.timeoutSeconds ?? 30
    )

    switch sub {
    case "status":
      let report = await client.status()
      if asJSON {
        print(try encodeJSON(report))
      } else {
        print("arisoo-mlx: \(report.reachable ? "reachable" : "unreachable") (\(report.baseURL))")
        print("health: \(report.health.ok ? "ok" : "unavailable") (http \(report.health.statusCode))")
        if let active = report.activeModel { print("active model: \(active)") }
        if let mem = report.memoryMB { print(String(format: "memory: %.1f MB", mem)) }
        if !report.models.isEmpty {
          print("models: \(report.models.map(\.id).joined(separator: ", "))")
        }
      }
      if !report.reachable {
        throw ArisooError.executionFailed("arisoo-mlx is unreachable at \(report.baseURL).")
      }

    case "health":
      let report = await client.health()
      if asJSON {
        print(try encodeJSON(report))
      } else {
        print("health: \(report.ok ? "ok" : "unhealthy") (\(report.baseURL), http \(report.statusCode))")
        if let backend = report.backend { print("backend: \(backend)") }
        if let model = report.model { print("model: \(model)") }
        if let detail = report.detail { print("detail: \(detail)") }
      }
      if !report.ok {
        throw ArisooError.executionFailed("arisoo-mlx health check failed at \(report.baseURL).")
      }

    case "unload":
      let report = await client.unload(model: model)
      if asJSON {
        print(try encodeJSON(report))
      } else {
        print("unload: \(report.ok ? "ok" : "failed") (\(report.baseURL), http \(report.statusCode)) — \(report.message)")
      }
      if !report.ok {
        throw ArisooError.executionFailed("arisoo-mlx unload failed: \(report.message)")
      }

    case "bench":
      let prompt = flagValue("--prompt", in: rest) ?? "Translate to Russian: Local lakehouse ready."
      let maxTokens = flagValue("--max-tokens", in: rest).flatMap(Int.init) ?? 64
      let report = try await client.bench(prompt: prompt, maxTokens: maxTokens, model: model)
      if asJSON {
        print(try encodeJSON(report))
      } else {
        print("model: \(report.model)")
        print(String(format: "latency: %.1f ms", report.latencyMs))
        if let tps = report.tokensPerSecond { print(String(format: "throughput: %.1f tok/s", tps)) }
        if let c = report.completionTokens { print("completion tokens: \(c)") }
        if !report.sampleOutput.isEmpty { print("output: \(report.sampleOutput)") }
      }

    default:
      throw ArisooError.invalidConfig(
        "Usage: arisoo mlx <status|health|unload|bench> [--url URL] [--model name] [--prompt text] [--max-tokens n] [--json] [--config path]"
      )
    }
  }

  private static func loadOptionalConfig(from args: [String]) throws -> ArisooConfig {
    let path = flagValue("--config", in: args) ?? "arisoo.toml"
    return try ArisooConfig.load(from: path)
  }

  private static func flagValue(_ name: String, in args: [String]) -> String? {
    guard let idx = args.firstIndex(of: name), idx + 1 < args.count else { return nil }
    return args[idx + 1]
  }

  private static func encodeJSON<T: Encodable>(_ value: T) throws -> String {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try enc.encode(value)
    return String(decoding: data, as: UTF8.self)
  }
}
