import Foundation

/// Parsed command-line configuration for the `arisoo-mlx` gateway.
public struct CLIOptions: Sendable, Equatable {
  public static let defaultHost = "127.0.0.1"
  public static let defaultPort: UInt16 = 8080
  public static let defaultModel = "mlx-community/gemma-4-e4b-it-4bit"
  public static let defaultCacheDir = "/Volumes/t7_ssd/build-cache/mlx-models"
  public static let defaultIdleUnloadSecs: Double = 180
  public static let defaultMinFreeRAMMB: Int = 7500

  public let host: String
  public let port: UInt16
  public let model: String
  public let cacheDir: URL
  public let idleUnloadSecs: Double
  public let minFreeRAMMB: Int

  public init(
    host: String = defaultHost,
    port: UInt16 = defaultPort,
    model: String = defaultModel,
    cacheDir: URL = URL(fileURLWithPath: defaultCacheDir, isDirectory: true),
    idleUnloadSecs: Double = defaultIdleUnloadSecs,
    minFreeRAMMB: Int = defaultMinFreeRAMMB
  ) {
    self.host = host
    self.port = port
    self.model = model
    self.cacheDir = cacheDir
    self.idleUnloadSecs = idleUnloadSecs
    self.minFreeRAMMB = minFreeRAMMB
  }

  /// Parses CLI arguments, throwing `CLIError` on invalid flags or values.
  public static func parse(arguments: [String]) throws -> CLIOptions {
    var host = defaultHost
    var port = defaultPort
    var model = defaultModel
    var cacheDirPath = defaultCacheDir
    var idleUnloadSecs = defaultIdleUnloadSecs
    var minFreeRAMMB = defaultMinFreeRAMMB

    var index = 0
    while index < arguments.count {
      let flag = arguments[index]
      if flag == "--help" || flag == "-h" {
        throw CLIError.helpRequested
      }
      guard index + 1 < arguments.count else {
        throw CLIError.missingValue(flag)
      }
      let value = arguments[index + 1]
      index += 2

      switch flag {
      case "--host":
        guard !value.isEmpty else { throw CLIError.invalidValue(flag, value) }
        host = value
      case "--port":
        guard let parsed = UInt16(value), parsed > 0 else {
          throw CLIError.invalidValue(flag, value)
        }
        port = parsed
      case "--model":
        guard !value.isEmpty else { throw CLIError.invalidValue(flag, value) }
        model = value
      case "--cache-dir":
        guard !value.isEmpty else { throw CLIError.invalidValue(flag, value) }
        cacheDirPath = value
      case "--idle-unload-secs":
        guard let parsed = Double(value), parsed >= 0 else {
          throw CLIError.invalidValue(flag, value)
        }
        idleUnloadSecs = parsed
      case "--min-free-ram-mb":
        guard let parsed = Int(value), parsed >= 0 else {
          throw CLIError.invalidValue(flag, value)
        }
        minFreeRAMMB = parsed
      default:
        throw CLIError.unknownFlag(flag)
      }
    }

    let expanded = (cacheDirPath as NSString).expandingTildeInPath
    return CLIOptions(
      host: host,
      port: port,
      model: model,
      cacheDir: URL(fileURLWithPath: expanded, isDirectory: true),
      idleUnloadSecs: idleUnloadSecs,
      minFreeRAMMB: minFreeRAMMB
    )
  }

  public static var usageText: String {
    """
    Usage: arisoo-mlx [options]
      --host <addr>              Loopback bind address (default: \(defaultHost))
      --port <port>              TCP port (default: \(defaultPort))
      --model <id-or-path>       HF MLX model ID or local dir (default: \(defaultModel))
      --cache-dir <path>         Model weight cache dir (default: \(defaultCacheDir))
      --idle-unload-secs <secs>  Idle timeout before unload; 0 disables (default: 180)
      --min-free-ram-mb <mb>     Min free+reclaimable RAM to load (default: \(defaultMinFreeRAMMB))
    """
  }
}

public enum CLIError: Error, CustomStringConvertible, Equatable {
  case helpRequested
  case unknownFlag(String)
  case missingValue(String)
  case invalidValue(String, String)

  public var description: String {
    switch self {
    case .helpRequested:
      return CLIOptions.usageText
    case .unknownFlag(let flag):
      return "Unknown flag: \(flag)\n\(CLIOptions.usageText)"
    case .missingValue(let flag):
      return "Missing value for flag: \(flag)\n\(CLIOptions.usageText)"
    case .invalidValue(let flag, let value):
      return "Invalid value '\(value)' for flag: \(flag)\n\(CLIOptions.usageText)"
    }
  }
}
