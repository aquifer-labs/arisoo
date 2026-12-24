import Testing
@testable import arisoo

@Suite("ConfigPathResolution")
struct ConfigPathTests {
  @Test("--config flag overrides ARISOO_CONFIG env var")
  func flagOverridesEnv() {
    let resolved = ArisooCLI.defaultConfigPath(
      from: ["--config", "/custom/flag.toml"],
      environment: ["ARISOO_CONFIG": "/custom/env.toml"]
    )
    #expect(resolved == "/custom/flag.toml")
  }

  @Test("ARISOO_CONFIG env var overrides default arisoo.toml")
  func envOverridesDefault() {
    let resolved = ArisooCLI.defaultConfigPath(
      from: [],
      environment: ["ARISOO_CONFIG": "/custom/env.toml"]
    )
    #expect(resolved == "/custom/env.toml")
  }

  @Test("Empty ARISOO_CONFIG falls back to arisoo.toml")
  func emptyEnvFallsBackToDefault() {
    let resolved = ArisooCLI.defaultConfigPath(
      from: [],
      environment: ["ARISOO_CONFIG": ""]
    )
    #expect(resolved == "arisoo.toml")
  }

  @Test("Missing --config and ARISOO_CONFIG falls back to arisoo.toml")
  func missingFallsBackToDefault() {
    let resolved = ArisooCLI.defaultConfigPath(from: [], environment: [:])
    #expect(resolved == "arisoo.toml")
  }
}
