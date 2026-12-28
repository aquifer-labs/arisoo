import ArisooCore
import ArisooOrchestrator
import ArisooWeb
import Foundation

/// Installs, inspects, and uninstalls the unified multi-harness Arisoo plugin bundle.
public enum PluginCommand {
  public enum Harness: String, CaseIterable, Sendable {
    case agy
    case claude
    case codex
    case pi
    case openbot
  }

  public static let allowedAntigravityManifestKeys: Set<String> = [
    "name", "displayName", "version", "description", "logo",
    "author", "homepage", "repository", "suggestedPrompts",
  ]

  public static func defaultBinaryPath() -> String {
    "/usr/local/bin/arisoo"
  }

  public static func defaultPluginSourceDirectory() -> URL {
    let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let local = cwd.appendingPathComponent("plugin", isDirectory: true)
    if FileManager.default.fileExists(atPath: local.path) {
      return local
    }
    let home = FileManager.default.homeDirectoryForCurrentUser
    let repoPlugin = home.appendingPathComponent("Documents/git/arisoo/plugin", isDirectory: true)
    return repoPlugin
  }

  public static func installDirectory(for harness: Harness, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
    switch harness {
    case .agy:
      home.appendingPathComponent(".gemini/config/plugins/arisoo", isDirectory: true)
    case .claude:
      home.appendingPathComponent(".claude/plugins/arisoo", isDirectory: true)
    case .codex:
      home.appendingPathComponent(".codex/plugins/arisoo", isDirectory: true)
    case .pi:
      home.appendingPathComponent(".pi/agent/extensions/arisoo", isDirectory: true)
    case .openbot:
      home.appendingPathComponent(".config/arisoo/openbot-mcp-arisoo.json", isDirectory: false)
    }
  }

  public static func mcpLaunchArgs(profile: String, configPath: String) -> [String] {
    ["mcp", "--stdio", "--profile", profile, "--config", configPath]
  }

  public static func buildMCPConfigJSON(
    binaryPath: String = defaultBinaryPath(),
    profile: String,
    configPath: String,
    serverName: String = "arisoo"
  ) -> JSONValue {
    .object([
      "mcpServers": .object([
        serverName: .object([
          "command": .string(binaryPath),
          "args": .array(mcpLaunchArgs(profile: profile, configPath: configPath).map(JSONValue.string)),
        ]),
      ]),
    ])
  }

  public static func buildOpenBotEntryJSON(
    binaryPath: String = defaultBinaryPath(),
    profile: String,
    configPath: String,
    serverName: String = "arisoo"
  ) -> JSONValue {
    .object([
      "name": .string(serverName),
      "transport": .string("stdio"),
      "command": .string(binaryPath),
      "args": .array(mcpLaunchArgs(profile: profile, configPath: configPath).map(JSONValue.string)),
      "profile": .string(profile),
      "config": .string(configPath),
      "note": .string("Dry-run OpenBot server entry. Do not mutate live openbot.db without Wave 2 cutover."),
    ])
  }

  /// Validates the plugin bundle manifests and required files.
  public static func validateBundle(at directory: URL) throws -> [String] {
    let fm = FileManager.default
    let required = [
      "plugin.json",
      ".claude-plugin/plugin.json",
      ".codex-plugin/plugin.json",
      "package.json",
      "pi/index.ts",
      "mcp.json",
      "mcp_config.json",
      "skills/arisoo/SKILL.md",
    ]
    var issues: [String] = []
    for rel in required {
      let url = directory.appendingPathComponent(rel)
      guard fm.fileExists(atPath: url.path) else {
        issues.append("Missing required plugin file: \(rel)")
        continue
      }
      if rel.hasSuffix(".json") {
        let data = try Data(contentsOf: url)
        let parsed = try JSONValue.parse(data: data)
        guard let obj = parsed.objectValue else {
          issues.append("Expected JSON object in \(rel)")
          continue
        }
        if rel == "plugin.json" {
          let unexpected = Set(obj.keys).subtracting(allowedAntigravityManifestKeys)
          if !unexpected.isEmpty {
            issues.append(
              "Disallowed Antigravity manifest key(s) in plugin.json: \(unexpected.sorted().joined(separator: ", "))"
            )
          }
          if obj["name"]?.stringValue == nil || obj["version"]?.stringValue == nil {
            issues.append("plugin.json requires string 'name' and 'version' fields.")
          }
        }
      }
    }
    return issues
  }

  public static func statusReport(
    home: URL = FileManager.default.homeDirectoryForCurrentUser,
    pluginSource: URL = defaultPluginSourceDirectory()
  ) -> JSONValue {
    let fm = FileManager.default
    var harnesses: [String: JSONValue] = [:]
    for harness in Harness.allCases {
      let target = installDirectory(for: harness, home: home)
      let exists = fm.fileExists(atPath: target.path)
      var entry: [String: JSONValue] = [
        "path": .string(target.path),
        "installed": .bool(exists),
      ]
      if exists, harness != .openbot {
        let cfgURL = target.appendingPathComponent(harness == .agy ? "mcp_config.json" : "mcp.json")
        entry["mcp_config_present"] = .bool(fm.fileExists(atPath: cfgURL.path))
      }
      harnesses[harness.rawValue] = .object(entry)
    }
    let issues = (try? validateBundle(at: pluginSource)) ?? ["Plugin bundle unreadable at \(pluginSource.path)"]
    return .object([
      "source": .string(pluginSource.path),
      "bundle_valid": .bool(issues.isEmpty),
      "issues": .array(issues.map(JSONValue.string)),
      "harnesses": .object(harnesses),
    ])
  }

  static func run(args: [String]) async throws {
    guard let sub = args.first else {
      throw ArisooError.invalidConfig(
        "Usage: arisoo plugin <list|status|pin|unpin|install|uninstall> [id] [--harness agy|claude|codex|pi|openbot|all] [--profile name] [--config path] [--dry-run] [--json]"
      )
    }
    let rest = Array(args.dropFirst())
    let asJSON = ArisooCLI.hasFlag("--json", in: rest)
    let dryRun = ArisooCLI.hasFlag("--dry-run", in: rest)
    let sourceDir = ArisooCLI.flag("--plugin-dir", in: rest).map { URL(fileURLWithPath: $0, isDirectory: true) }
      ?? defaultPluginSourceDirectory()

    switch sub {
    case "list":
      let config = try ArisooCLI.loadConfig(from: rest)
      let ledgerPath = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
        .appendingPathComponent("runs.sqlite3").path
      let ledger = try RunLedger(path: ledgerPath)
      let vars = try await ledger.listVariables()
      let rawPinned = vars.first(where: { $0.key == ArisooPluginRegistry.pinnedVariableKey })?.value
      let pinnedIDs = ArisooPluginRegistry.parsePinnedIDs(from: rawPinned)
      let items: [JSONValue] = ArisooPluginRegistry.knownPluginIDs.map { pid in
        .object([
          "id": .string(pid),
          "pinned": .bool(pinnedIDs.contains(pid)),
          "defaultPinned": .bool(ArisooPluginRegistry.defaultPinnedIDs.contains(pid)),
        ])
      }
      if asJSON {
        print(try JSONValue.object(["plugins": .array(items), "pinnedIds": .array(pinnedIDs.sorted().map(JSONValue.string))]).jsonString(prettyPrinted: true))
      } else {
        for pid in ArisooPluginRegistry.knownPluginIDs {
          print("\(pid)\t\(pinnedIDs.contains(pid) ? "pinned" : "unpinned")")
        }
      }

    case "pin", "unpin":
      guard let rawID = rest.first(where: { !$0.hasPrefix("-") }),
        !rawID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      else {
        throw ArisooError.invalidConfig("Usage: arisoo plugin \(sub) <id> [--config path] [--json]")
      }
      let normalized = rawID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      guard ArisooPluginRegistry.knownPluginIDs.contains(normalized) else {
        throw ArisooError.invalidData(
          "Unknown plugin id '\(rawID)'. Known plugins: \(ArisooPluginRegistry.knownPluginIDs.joined(separator: ", "))."
        )
      }
      let config = try ArisooCLI.loadConfig(from: rest)
      let ledgerPath = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
        .appendingPathComponent("runs.sqlite3").path
      let ledger = try RunLedger(path: ledgerPath)
      let vars = try await ledger.listVariables()
      let rawPinned = vars.first(where: { $0.key == ArisooPluginRegistry.pinnedVariableKey })?.value
      var pinnedIDs = ArisooPluginRegistry.parsePinnedIDs(from: rawPinned)
      let pin = (sub == "pin")
      if pin { pinnedIDs.insert(normalized) } else { pinnedIDs.remove(normalized) }
      try await ledger.setVariable(
        key: ArisooPluginRegistry.pinnedVariableKey,
        value: ArisooPluginRegistry.encodePinnedIDs(pinnedIDs),
        description: "Pinned Arisoo UI rail plugins"
      )
      let out = JSONValue.object([
        "ok": .bool(true),
        "id": .string(normalized),
        "pinned": .bool(pin),
        "pinnedIds": .array(pinnedIDs.sorted().map(JSONValue.string)),
      ])
      if asJSON {
        print(try out.jsonString(prettyPrinted: true))
      } else {
        print("\(normalized)\t\(pin ? "pinned" : "unpinned")")
      }

    case "status":
      let report = statusReport(pluginSource: sourceDir)
      if asJSON {
        print(try report.jsonString(prettyPrinted: true))
      } else {
        print("source=\(sourceDir.path) valid=\(report.objectValue?["bundle_valid"]?.boolValue ?? false)")
        if let issues = report.objectValue?["issues"]?.arrayValue?.compactMap(\.stringValue), !issues.isEmpty {
          for issue in issues {
            print("  issue: \(issue)")
          }
        }
        if let harnesses = report.objectValue?["harnesses"]?.objectValue {
          for key in Harness.allCases.map(\.rawValue) {
            let info = harnesses[key]?.objectValue
            let installed = info?["installed"]?.boolValue == true ? "installed" : "not-installed"
            let path = info?["path"]?.stringValue ?? ""
            print("  \(key)\t\(installed)\t\(path)")
          }
        }
      }

    case "install":
      let rawHarness = ArisooCLI.flag("--harness", in: rest) ?? "all"
      let targets = try parseHarnesses(rawHarness)
      let profile = ArisooCLI.flag("--profile", in: rest) ?? "readonly"
      let rawConfig = ArisooCLI.defaultConfigPath(from: rest)
      let configPath = (rawConfig as NSString).expandingTildeInPath
      let binaryPath = ArisooCLI.flag("--binary", in: rest) ?? defaultBinaryPath()

      let issues = try validateBundle(at: sourceDir)
      guard issues.isEmpty else {
        throw ArisooError.invalidConfig("Invalid plugin bundle: \(issues.joined(separator: "; "))")
      }

      var results: [JSONValue] = []
      let fm = FileManager.default
      let mcpJSONData = try buildMCPConfigJSON(
        binaryPath: binaryPath,
        profile: profile,
        configPath: configPath
      ).encoded(prettyPrinted: true)

      for harness in targets {
        let dest = installDirectory(for: harness)
        if harness == .openbot {
          let entry = buildOpenBotEntryJSON(
            binaryPath: binaryPath,
            profile: profile,
            configPath: configPath
          )
          results.append(.object([
            "harness": .string(harness.rawValue),
            "action": .string("dry_run_entry"),
            "path": .string(dest.path),
            "entry": entry,
          ]))
          continue
        }
        if !dryRun {
          if fm.fileExists(atPath: dest.path) {
            try fm.removeItem(at: dest)
          }
          try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
          try fm.copyItem(at: sourceDir, to: dest)
          try mcpJSONData.write(to: dest.appendingPathComponent("mcp.json"), options: .atomic)
          try mcpJSONData.write(to: dest.appendingPathComponent("mcp_config.json"), options: .atomic)
          if harness == .claude {
            try mcpJSONData.write(to: dest.appendingPathComponent(".mcp.json"), options: .atomic)
          }
        }
        results.append(.object([
          "harness": .string(harness.rawValue),
          "action": .string(dryRun ? "would_install" : "installed"),
          "path": .string(dest.path),
          "profile": .string(profile),
          "config": .string(configPath),
        ]))
      }

      if asJSON {
        print(try JSONValue.object(["results": .array(results)]).jsonString(prettyPrinted: true))
      } else {
        for item in results {
          let obj = item.objectValue ?? [:]
          let h = obj["harness"]?.stringValue ?? ""
          let action = obj["action"]?.stringValue ?? ""
          let path = obj["path"]?.stringValue ?? ""
          print("\(action)\t\(h)\t\(path)")
          if h == "openbot", let entry = obj["entry"] {
            print(try entry.jsonString(prettyPrinted: true))
          }
        }
      }

    case "uninstall":
      let rawHarness = ArisooCLI.flag("--harness", in: rest) ?? "all"
      let targets = try parseHarnesses(rawHarness)
      let fm = FileManager.default
      var results: [JSONValue] = []
      for harness in targets {
        let dest = installDirectory(for: harness)
        if harness == .openbot {
          results.append(.object([
            "harness": .string(harness.rawValue),
            "action": .string("manual_review"),
            "path": .string(dest.path),
            "note": .string("Live OpenBot DB is not modified automatically."),
          ]))
          continue
        }
        let exists = fm.fileExists(atPath: dest.path)
        if exists, !dryRun {
          try fm.removeItem(at: dest)
        }
        results.append(.object([
          "harness": .string(harness.rawValue),
          "action": .string(exists ? (dryRun ? "would_remove" : "removed") : "absent"),
          "path": .string(dest.path),
        ]))
      }
      if asJSON {
        print(try JSONValue.object(["results": .array(results)]).jsonString(prettyPrinted: true))
      } else {
        for item in results {
          let obj = item.objectValue ?? [:]
          print("\(obj["action"]?.stringValue ?? "")\t\(obj["harness"]?.stringValue ?? "")\t\(obj["path"]?.stringValue ?? "")")
        }
      }

    default:
      throw ArisooError.invalidConfig("Unknown plugin subcommand '\(sub)'. Use: list, status, pin, unpin, install, uninstall.")
    }
  }

  private static func parseHarnesses(_ raw: String) throws -> [Harness] {
    let lower = raw.lowercased()
    if lower == "all" { return Harness.allCases }
    guard let harness = Harness(rawValue: lower) else {
      throw ArisooError.invalidConfig(
        "Unknown harness '\(raw)'. Use: agy, claude, codex, pi, openbot, all."
      )
    }
    return [harness]
  }
}
