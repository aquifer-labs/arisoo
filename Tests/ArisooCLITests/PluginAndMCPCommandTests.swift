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

  @Test func effectiveSharedWriteMatrix() {
    let writableLake = LakeConfig(
      alias: "lake",
      catalogDSN: "ducklake:postgres:host=localhost user=homelab dbname=lake",
      dataPath: "/tmp/lake",
      passwordSecret: "PG_HOMELAB_PASSWORD"
    )
    let roLakeDSN = LakeConfig(
      alias: "lake",
      catalogDSN: "ducklake:postgres:host=localhost user=metabase_ro dbname=lake",
      dataPath: "/tmp/lake",
      passwordSecret: "PG_PASSWORD"
    )
    let roLakeSecret = LakeConfig(
      alias: "lake",
      catalogDSN: "ducklake:postgres:host=localhost user=reader dbname=lake",
      dataPath: "/tmp/lake",
      passwordSecret: "METABASE_RO_PASSWORD"
    )

    // principalwater_author (readOnly=false, allowSharedWrite=true) on writable DSN -> true
    #expect(MCPCommand.effectiveSharedWrite(readOnly: false, allowSharedWrite: true, lake: writableLake) == true)
    // principalwater_admin (readOnly=false, allowSharedWrite=true) on writable DSN -> true
    #expect(MCPCommand.effectiveSharedWrite(readOnly: false, allowSharedWrite: true, lake: writableLake) == true)
    // principalwater_ro (readOnly=true, allowSharedWrite=false) -> false
    #expect(MCPCommand.effectiveSharedWrite(readOnly: true, allowSharedWrite: false, lake: writableLake) == false)
    // principalwater_ro even if flag were true -> false
    #expect(MCPCommand.effectiveSharedWrite(readOnly: true, allowSharedWrite: true, lake: writableLake) == false)
    // happyfox_author with metabase_ro DSN -> false
    #expect(MCPCommand.effectiveSharedWrite(readOnly: false, allowSharedWrite: true, lake: roLakeDSN) == false)
    // happyfox_author with metabase_ro secret -> false
    #expect(MCPCommand.effectiveSharedWrite(readOnly: false, allowSharedWrite: true, lake: roLakeSecret) == false)
    // explicit allowSharedWrite=false on writable DSN -> false
    #expect(MCPCommand.effectiveSharedWrite(readOnly: false, allowSharedWrite: false, lake: writableLake) == false)

    #expect(MCPCommand.sharedCatalogIsReadOnly(lake: writableLake) == false)
    #expect(MCPCommand.sharedCatalogIsReadOnly(lake: roLakeDSN) == true)
    #expect(MCPCommand.sharedCatalogIsReadOnly(lake: roLakeSecret) == true)
  }
}
