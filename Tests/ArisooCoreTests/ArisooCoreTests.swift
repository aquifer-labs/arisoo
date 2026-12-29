import Foundation
import Security
import Testing

@testable import ArisooCore

@Suite("ArisooCore Tests")
struct ArisooCoreTests {
  @Test("Parses complete arisoo.toml with tenants, sources, pools, and jobs")
  func parseConfig() throws {
    let toml = """
      project_name = "demo-lake"

      [lake]
      alias = "lake_shared"
      catalog_dsn = "postgres:dbname=lake host=127.0.0.1 port=5433 user=arisoo"
      data_path = "/tmp/lake"
      inlining_row_limit = 2000
      timezone = "Europe/Moscow"
      automatic_migration = true

      [pools]
      fast = 4
      heavy = 1

      [tenants.alice]
      catalog_dsn = "postgres:dbname=lake_alice host=127.0.0.1 port=5433 user=alice"
      data_path = "/tmp/alice"
      expected_mode = "0700"

      [sources.media_pg]
      kind = "postgres"
      uri = "host=127.0.0.1 port=5432 dbname=media"
      read_only = true

      [[jobs]]
      id = "ops/host_metrics"
      kind = "swift"
      schedule = "0 * * * * *"
      pool = "fast"
      command = "host_metrics"
      args = ["--compact"]
      secrets = ["API_TOKEN=u/admin/api_token"]
      params = ["mode=fast"]
      enabled = true
      """
    let config = try ArisooConfig.parse(toml: toml, baseDirectory: "/tmp/proj")
    #expect(config.projectName == "demo-lake")
    #expect(config.lake.alias == "lake_shared")
    #expect(config.lake.automaticMigration == true)
    #expect(config.concurrencyLimit(for: .fast) == 4)
    #expect(config.concurrencyLimit(for: .heavy) == 1)
    #expect(config.tenants["alice"]?.catalogAlias == "lake_alice")
    #expect(config.tenants["alice"]?.expectedMode == 0o700)
    #expect(config.sources.first?.name == "media_pg")
    #expect(config.jobs.count == 1)
    #expect(config.jobs[0].secretEnvMap["API_TOKEN"] == "u/admin/api_token")
    #expect(config.jobs[0].params["mode"] == "fast")
  }

  @Test("Rejects invalid tenant identifiers")
  func tenantValidation() {
    #expect(TenantScope.isValidIdentifier("team_alpha"))
    #expect(TenantScope.isValidIdentifier("alice_2"))
    #expect(!TenantScope.isValidIdentifier("../etc"))
    #expect(!TenantScope.isValidIdentifier("Alice"))
    #expect(!TenantScope.isValidIdentifier(""))
  }

  @Test("Verifies tenant directory POSIX 0700 enforcement")
  func tenantDirectoryPermissions() throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-tenant-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
    let tenant = TenantConfig(id: "bob", catalogDSN: "local", dataPath: dir.path)
    #expect(throws: ArisooError.self) {
      try tenant.verifyDirectoryPermissions()
    }
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
    try tenant.verifyDirectoryPermissions()
  }

  @Test("FileSecretProvider parses tfvars and env syntax")
  func fileSecretProvider() throws {
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-secrets-\(UUID().uuidString).tfvars")
    defer { try? FileManager.default.removeItem(at: file) }
    try """
      # comment
      postgres_password = "super-secret-value"
      plain_key = raw123
      """.write(to: file, atomically: true, encoding: .utf8)
    let provider = FileSecretProvider(path: file.path)
    #expect(try provider.secret(named: "postgres_password") == "super-secret-value")
    #expect(try provider.secret(named: "plain_key") == "raw123")
    #expect(try provider.secret(named: "missing") == nil)
  }

  @Test("QueryBudget clamps MCP values to hard limits")
  func queryBudgetClamping() {
    let clamped = QueryBudget.clampedMCP(maxRows: 9999, maxBytes: 1_000_000, timeoutSeconds: 999)
    #expect(clamped.maxRows == QueryBudget.mcpMaxRows)
    #expect(clamped.maxBytes == QueryBudget.mcpMaxBytes)
    #expect(clamped.timeoutSeconds == 60)
  }

  @Test("Parses pluggable catalog engine and web allowed_hosts")
  func parsePluggableEngineAndWebHosts() throws {
    let toml = """
      [lake]
      engine = "iceberg"
      alias = "warehouse"
      catalog_dsn = "https://catalog.example.org/iceberg"

      [web]
      host = "127.0.0.1"
      port = 8780
      allowed_hosts = ["arisoo.local.example"]
      allow_non_loopback = false

      [[retention]]
      table = "raw.events"
      time_column = "day"
      keep_days = 30

      [[freshness]]
      source = "raw.events"
      timestamp_expr = "max(ts)"
      job = "events/sync"
      max_age_minutes = 60
      """
    let config = try ArisooConfig.parse(toml: toml)
    #expect(config.lake.engine == .iceberg)
    #expect(config.webAllowedHosts == ["arisoo.local.example"])
    #expect(config.webPrivateSessionDefaultOpen == false)
    let openCfg = try ArisooConfig.parse(toml: "[web]\nprivate_session_default_open = true\n")
    #expect(openCfg.webPrivateSessionDefaultOpen == true)
    let cache = TTLMemoryCache<String, Int>(ttl: 60)
    cache.set("k", value: 42)
    #expect(cache.get("k") == 42)
    cache.removeAll()
    #expect(cache.get("k") == nil)
    #expect(config.retention == [RetentionPolicy(table: "raw.events", timeColumn: "day", keepDays: 30)])
    #expect(config.freshnessSources == [
      FreshnessSourceSpec(source: "raw.events", timestampExpr: "max(ts)", job: "events/sync", maxAgeMinutes: 60)
    ])
    #expect(ArisooVersion.current == "0.5.10")
  }

  @Test("Parses configurable keychain namespaces and rejects unconfigured ones")
  func parseAndEnforceSecretNamespaces() throws {
    let singleTOML = """
      [secrets]
      keychain_account = "ops"
      keychain_namespace = "org/arisoo"
      """
    let single = try ArisooConfig.parse(toml: singleTOML)
    #expect(single.keychainNamespaces == [
      SecretNamespaceSpec(id: "org/arisoo", account: "arisoo", servicePrefix: "org/arisoo/", decodeBase64: true)
    ])

    let multiTOML = """
      [[secrets.namespaces]]
      id = "primary"
      account = "svc"
      service_prefix = "acme/primary"
      decode_base64 = true
      trusted_apps = ["/usr/bin/security"]

      [[secrets.namespaces]]
      id = "secondary"
      account = "legacy"
      service_prefix = "acme/legacy/"
      decode_base64 = false
      """
    let multi = try ArisooConfig.parse(toml: multiTOML)
    let provider = multi.makeKeychainProvider()
    #expect(provider.namespaces.map(\.id) == ["primary", "secondary"])
    #expect(provider.namespaces[0].serviceName(for: "db_pass") == "acme/primary/db_pass")
    #expect(provider.namespaces[0].trustedApps == ["/usr/bin/security"])
    #expect(provider.namespaces[1].serviceName(for: "db_pass") == "acme/legacy/db_pass")
    #expect(provider.namespaces[1].trustedApps.isEmpty)
    #expect(MacOSKeychainProvider.buildAccess(label: "test", trustedApps: []) == nil)
    #expect(MacOSKeychainProvider.buildAccess(label: "test", trustedApps: ["/usr/bin/security"]) != nil)
    #expect(throws: ArisooError.self) {
      try provider.resolveNamespace("unconfigured")
    }
    let query = MacOSKeychainProvider.baseQuery(account: "svc", service: "acme/primary/db_pass")
    #expect((query[kSecUseAuthenticationUI as String] as? String) == (kSecUseAuthenticationUIFail as String))
  }

  @Test("Parses [memory] Qdrant config cleanly")
  func parseMemoryConfig() throws {
    let toml = """
      [memory]
      qdrant_url = "http://127.0.0.1:6333"
      api_key_env = "QDRANT_KEY"
      api_key_file = "~/.config/qdrant.env"
      collections = ["shared", "personal"]
      """
    let config = try ArisooConfig.parse(toml: toml)
    #expect(config.memory == MemoryConfig(
      qdrantURL: "http://127.0.0.1:6333",
      collections: ["shared", "personal"],
      apiKeyEnv: "QDRANT_KEY",
      apiKeyFile: "~/.config/qdrant.env"
    ))
  }

  @Test func iCloudSyncCopiesSkipsAndExcludesAdditively() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("arisoo-icloud-\(UUID().uuidString)")
    let src = root.appendingPathComponent("src")
    let dst = root.appendingPathComponent("dst")
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: src.appendingPathComponent("Daily"), withIntermediateDirectories: true)
    try fm.createDirectory(at: src.appendingPathComponent("Automations"), withIntermediateDirectories: true)
    try fm.createDirectory(at: dst, withIntermediateDirectories: true)

    let dataFile = src.appendingPathComponent("Daily/HealthAutoExport-2026-52.json")
    try Data(#"{"ok":true}"#.utf8).write(to: dataFile)
    try Data("secret".utf8).write(to: src.appendingPathComponent("Automations/skip.json"))
    try Data("other".utf8).write(to: src.appendingPathComponent("Daily/notes.txt"))
    try Data("keep".utf8).write(to: dst.appendingPathComponent("old-archive.json"))

    let opts = ICloudSync.Options(
      from: src.path,
      to: dst.path,
      includeGlobs: ["HealthAutoExport-*.json"],
      excludeDirs: ["Automations"]
    )
    let first = try ICloudSync.sync(opts)
    #expect(first.copied == 1)
    #expect(first.skipped == 0)
    #expect(fm.fileExists(atPath: dst.appendingPathComponent("Daily/HealthAutoExport-2026-52.json").path))
    #expect(!fm.fileExists(atPath: dst.appendingPathComponent("Automations/skip.json").path))
    #expect(!fm.fileExists(atPath: dst.appendingPathComponent("Daily/notes.txt").path))
    #expect(fm.fileExists(atPath: dst.appendingPathComponent("old-archive.json").path))

    let second = try ICloudSync.sync(opts)
    #expect(second.copied == 0)
    #expect(second.skipped == 1)
  }

  @Test func tenantParsesDomainsAndSharedAllowedSchemas() throws {
    let toml = """
      [tenants.partner]
      catalog_dsn = "postgres:dbname=lake_partner host=127.0.0.1 port=5433 user=partner"
      data_path = "/tmp/partner"
      domains = ["health", "media", "cycle"]
      shared_allowed_schemas = ["fin", "ref", "dim"]
      """
    let config = try ArisooConfig.parse(toml: toml)
    #expect(config.tenants["partner"]?.domains == ["health", "media", "cycle"])
    #expect(config.tenants["partner"]?.sharedAllowedSchemas == ["fin", "ref", "dim"])
    #expect(try TenantScope(raw: "tenant") == .tenantTemplate)
    #expect(try TenantScope(raw: "template") == .tenantTemplate)
    #expect(TenantScope.tenantTemplate.label == "tenant")
    #expect(!config.webAllowNonLoopback)
    #expect(CatalogEngineKind.infer(from: "lake.ducklake") == .ducklake)
    #expect(CatalogEngineKind.infer(from: "local.duckdb") == .duckdb)
    #expect(CatalogEngineKind.infer(from: ":memory:") == .memory)
    #expect(throws: ArisooError.self) {
      try ArisooConfig.parse(toml: "[lake]\nengine = \"unknown\"\n")
    }
  }

  @Test("Packs QueryTable into Arrow C Data Interface compatible columnar buffers")
  func arrowColumnarBatch() {
    let table = QueryTable(
      columns: [
        ColumnMeta(name: "id", type: "BIGINT"),
        ColumnMeta(name: "score", type: "DOUBLE"),
        ColumnMeta(name: "ok", type: "BOOLEAN"),
        ColumnMeta(name: "label", type: "VARCHAR"),
      ],
      rows: [
        [.int64(1), .double(2.5), .bool(true), .string("아리수")],
        [.null, .double(4.0), .null, .null],
      ],
      truncated: false,
      elapsedMs: 1.0
    )
    let batch = table.toColumnarBatch()
    #expect(batch.rowCount == 2)
    #expect(batch.fields.map(\.arrowFormat) == ["l", "g", "b", "u"])
    #expect(batch.fields.map(\.nullable) == [true, false, true, true])
    #expect(batch.columns[0].nullCount == 1)
    #expect(batch.columns[0].isValid(at: 0))
    #expect(!batch.columns[0].isValid(at: 1))
    #expect(batch.columns[2].isValid(at: 0))
    #expect(!batch.columns[2].isValid(at: 1))
    #expect(batch.string(at: 0, column: 3) == "아리수")
    #expect(batch.string(at: 1, column: 3) == nil)
    if case .utf8(let offsets, let bytes, _, _) = batch.columns[3] {
      #expect(Array(offsets) == [0, 9, 9])
      #expect(bytes.count == 9)
    } else {
      Issue.record("Expected UTF-8 column buffer")
    }
  }

  @Test("Retries transient Keychain internal errors up to two times with backoff")
  func keychainTransientRetry() {
    #expect(MacOSKeychainProvider.isTransientInternalError(errSecInternalError))
    #expect(MacOSKeychainProvider.isTransientInternalError(errSecInternalComponent))
    #expect(!MacOSKeychainProvider.isTransientInternalError(errSecAuthFailed))

    var attempts = 0
    var sleeps: [UInt32] = []
    let recovered = MacOSKeychainProvider.retryOnTransientError(
      sleep: { sleeps.append($0) },
      operation: {
        attempts += 1
        return attempts < 3 ? errSecInternalError : errSecSuccess
      }
    )
    #expect(recovered == errSecSuccess)
    #expect(attempts == 3)
    #expect(sleeps == [50, 150])

    var nonTransientAttempts = 0
    var nonTransientSleeps: [UInt32] = []
    let immediateFailure = MacOSKeychainProvider.retryOnTransientError(
      sleep: { nonTransientSleeps.append($0) },
      operation: {
        nonTransientAttempts += 1
        return errSecInteractionNotAllowed
      }
    )
    #expect(immediateFailure == errSecInteractionNotAllowed)
    #expect(nonTransientAttempts == 1)
    #expect(nonTransientSleeps.isEmpty)

    var exhaustedAttempts = 0
    let exhausted = MacOSKeychainProvider.retryOnTransientError(
      sleep: { _ in },
      operation: {
        exhaustedAttempts += 1
        return errSecInternalError
      }
    )
    #expect(exhausted == errSecInternalError)
    #expect(exhaustedAttempts == 3)
  }
}
