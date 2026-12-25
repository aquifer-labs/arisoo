import ArisooCore
import Foundation
import Testing

@testable import arisoo

private struct FailingSecretProvider: SecretProvider {
  func secret(named key: String) throws -> String? {
    throw ArisooError.executionFailed("Keychain unavailable for non-owner user")
  }
}

private struct StaticSecretProvider: SecretProvider {
  let values: [String: String]
  func secret(named key: String) throws -> String? {
    values[key]
  }
}

@Suite
struct PluginAndMCPCommandTests {
  private var repoPluginDir: URL {
    URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("plugin", isDirectory: true)
  }

  @Test func pluginBundleManifestsAreValid() throws {
    let issues = try PluginCommand.validateBundle(at: repoPluginDir)
    #expect(issues.isEmpty, "Unexpected plugin bundle issues: \(issues)")
  }

  @Test func pluginStatusAndOpenBotEntryGeneration() throws {
    let fakeHome = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-plugin-test-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: fakeHome) }

    let status = PluginCommand.statusReport(home: fakeHome, pluginSource: repoPluginDir)
    #expect(status.objectValue?["bundle_valid"]?.boolValue == true)
    let harnesses = try #require(status.objectValue?["harnesses"]?.objectValue)
    #expect(harnesses["agy"]?.objectValue?["installed"]?.boolValue == false)
    #expect(harnesses["claude"]?.objectValue?["installed"]?.boolValue == false)
    #expect(harnesses["codex"]?.objectValue?["installed"]?.boolValue == false)
    #expect(harnesses["pi"]?.objectValue?["installed"]?.boolValue == false)
    #expect(harnesses["openbot"]?.objectValue?["installed"]?.boolValue == false)

    let entry = PluginCommand.buildOpenBotEntryJSON(
      profile: "ron",
      configPath: "/Users/example/arisoo.toml"
    )
    let obj = try #require(entry.objectValue)
    #expect(obj["command"]?.stringValue == "/usr/local/bin/arisoo")
    #expect(
      obj["args"] == .array([
        .string("mcp"), .string("--stdio"), .string("--profile"), .string("ron"),
        .string("--config"), .string("/Users/example/arisoo.toml"),
      ])
    )
  }

  @Test func mcpProfileResolutionRejectsConflictingOverrides() throws {
    let config = ArisooConfig(
      mcpProfiles: [
        "ron": MCPAccessProfile(name: "ron", mode: .readonly, tenant: "shared")
      ]
    )
    let ok = try MCPCommand.resolveProfile(config: config, args: ["--stdio", "--profile", "ron"])
    #expect(ok.profile?.name == "ron")
    #expect(ok.mode == .readOnly)

    #expect(throws: ArisooError.self) {
      try MCPCommand.resolveProfile(config: config, args: ["--profile", "missing"])
    }
    #expect(throws: ArisooError.self) {
      try MCPCommand.resolveProfile(config: config, args: ["--profile", "ron", "--mode", "author"])
    }
    #expect(throws: ArisooError.self) {
      try MCPCommand.resolveProfile(config: config, args: ["--profile", "ron", "--tenant", "other"])
    }
    #expect(throws: ArisooError.self) {
      try MCPCommand.resolveProfile(config: config, args: ["--profile", "ron", "--allow-shared-write"])
    }
  }

  @Test func bestEffortSecretProviderFallsBackWhenKeychainFails() throws {
    let chain = ChainedSecretProvider([
      BestEffortSecretProvider(base: FailingSecretProvider()),
      StaticSecretProvider(values: ["PG_PW": "fallback-value"]),
    ])
    #expect(try chain.secret(named: "PG_PW") == "fallback-value")
  }
}
