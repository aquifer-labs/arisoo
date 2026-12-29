import ArisooCore
import ArisooEngine
import ArisooMCP
import Foundation

/// Wraps a `SecretProvider` so unavailable Keychains (e.g. isolated non-owner Unix users)
/// fall back cleanly to environment or file providers instead of aborting startup.
struct BestEffortSecretProvider: SecretProvider {
  let base: any SecretProvider

  func secret(named key: String) -> String? {
    try? base.secret(named: key)
  }
}

/// Handles `arisoo mcp` with declarative `[mcp.profiles.<name>]` RBAC and Keychain-first secrets.
enum MCPCommand {
  /// Builds a secret provider chain that prefers Keychain over env/file to prevent stale `.env` drift.
  static func makeKeychainFirstSecretProvider(for config: ArisooConfig) -> ChainedSecretProvider {
    var providers: [any SecretProvider] = [
      BestEffortSecretProvider(base: config.makeKeychainProvider()),
      EnvSecretProvider(),
    ]
    if let tfvarsPath = config.tfvarsPath {
      providers.append(FileSecretProvider(path: config.resolvedPath(tfvarsPath)))
    }
    return ChainedSecretProvider(providers)
  }

  /// Resolves the effective profile (if requested) and validates conflicting CLI overrides fail-closed.
  static func resolveProfile(
    config: ArisooConfig,
    args: [String]
  ) throws -> (profile: MCPAccessProfile?, tenant: TenantScope, mode: MCPMode, allowSharedWrite: Bool, compatLegacy: Bool) {
    if let profileName = ArisooCLI.flag("--profile", in: args) {
      guard let profile = config.mcpProfiles[profileName] else {
        let available = config.mcpProfiles.keys.sorted().joined(separator: ", ")
        let hint = available.isEmpty ? "none configured in arisoo.toml" : available
        throw ArisooError.invalidConfig(
          "Unknown MCP profile '\(profileName)'. Available profiles: \(hint)."
        )
      }
      if let explicitTenant = ArisooCLI.flag("--tenant", in: args),
        explicitTenant != profile.tenant
      {
        throw ArisooError.invalidConfig(
          "Flag --tenant '\(explicitTenant)' conflicts with profile '\(profileName)' tenant '\(profile.tenant)'."
        )
      }
      if let explicitMode = ArisooCLI.flag("--mode", in: args),
        explicitMode.lowercased() != profile.mode.rawValue
      {
        throw ArisooError.invalidConfig(
          "Flag --mode '\(explicitMode)' conflicts with profile '\(profileName)' mode '\(profile.mode.rawValue)'."
        )
      }
      if ArisooCLI.hasFlag("--allow-shared-write", in: args), !profile.allowSharedWrite {
        throw ArisooError.invalidConfig(
          "Flag --allow-shared-write is not permitted by profile '\(profileName)'."
        )
      }
      let tenant = try profile.resolvedTenantScope()
      let mode: MCPMode = profile.mode.allowsAuthorTools ? .author : .readOnly
      let compat = profile.compatDucklakeRO || ArisooCLI.hasFlag("--compat-ducklake-ro", in: args)
      return (profile, tenant, mode, profile.allowSharedWrite, compat)
    }

    let rawTenant = ArisooCLI.flag("--tenant", in: args) ?? "shared"
    let tenant = try TenantScope(raw: rawTenant)
    let rawMode = ArisooCLI.flag("--mode", in: args) ?? "readonly"
    guard let mode = MCPMode(rawValue: rawMode) else {
      throw ArisooError.invalidConfig(
        "Unknown MCP mode '\(rawMode)'. Use: readonly, author, or --profile <name>."
      )
    }
    let allowSharedWrite = ArisooCLI.hasFlag("--allow-shared-write", in: args)
    let compat = ArisooCLI.hasFlag("--compat-ducklake-ro", in: args)
    return (nil, tenant, mode, allowSharedWrite, compat)
  }

  /// Returns true when the shared catalog DSN or password secret is bound to the read-only role.
  static func sharedCatalogIsReadOnly(lake: LakeConfig) -> Bool {
    lake.catalogDSN.lowercased().contains("metabase_ro")
      || (lake.passwordSecret?.lowercased().contains("metabase_ro") ?? false)
  }

  /// Determines whether the shared catalog may be attached and written to for this MCP session.
  static func effectiveSharedWrite(
    readOnly: Bool,
    allowSharedWrite: Bool,
    lake: LakeConfig
  ) -> Bool {
    !readOnly && allowSharedWrite && !sharedCatalogIsReadOnly(lake: lake)
  }

  static func run(args: [String]) async throws {
    let config = try ArisooCLI.loadConfig(from: args)
    let resolved = try resolveProfile(config: config, args: args)
    let tenant = resolved.tenant
    let isReadOnly = resolved.profile.map { !$0.mode.allowsWrites } ?? (resolved.mode == .readOnly)
    let effectiveAllowSharedWrite = Self.effectiveSharedWrite(
      readOnly: isReadOnly,
      allowSharedWrite: resolved.allowSharedWrite,
      lake: config.lake
    )

    let catalogAlias: String
    var deniedPrefixes: [String] = []
    if case .tenant(let id) = tenant {
      guard let tenantCfg = config.tenants[id] else {
        throw ArisooError.tenantViolation("Unknown tenant '\(id)'.")
      }
      catalogAlias = tenantCfg.catalogAlias
      deniedPrefixes = config.tenants.values
        .filter { $0.id != id }
        .map { $0.catalogAlias }
    } else {
      catalogAlias = config.lake.alias
    }

    let secrets = makeKeychainFirstSecretProvider(for: config)
    let engine = try makeMCPEngine(
      config: config,
      tenant: tenant,
      readOnly: isReadOnly,
      sharedReadOnly: !effectiveAllowSharedWrite,
      secrets: secrets
    )
    defer {
      Task { await engine.close() }
    }

    let backend = LiveMCPBackend(
      config: config,
      tenant: tenant,
      executor: engine,
      scheduler: nil,
      catalogAlias: catalogAlias,
      stateDir: config.lake.stateDirectory,
      allowSharedWrite: effectiveAllowSharedWrite
    )
    let sharedAllowedSchemas: [String]
    if case .tenant(let tid) = tenant {
      sharedAllowedSchemas = config.tenants[tid]?.sharedAllowedSchemas ?? []
    } else {
      sharedAllowedSchemas = []
    }

    let server = ArisooMCPServer(
      backend: backend,
      mode: resolved.mode,
      deniedCatalogPrefixes: deniedPrefixes,
      tenantCatalogAlias: catalogAlias,
      sharedCatalogAlias: config.lake.alias,
      sharedAllowedSchemas: sharedAllowedSchemas,
      compatLegacyTools: resolved.compatLegacy,
      allowSharedWrite: effectiveAllowSharedWrite,
      profile: resolved.profile
    )

    if let httpBind = ArisooCLI.flag("--http", in: args) {
      let parts = httpBind.split(separator: ":", maxSplits: 1).map(String.init)
      let host = parts.count == 2 ? parts[0] : config.mcpHost
      let port = parts.count == 2 ? (Int(parts[1]) ?? config.mcpPort) : config.mcpPort
      let token = try secrets.secret(named: "ARISOO_MCP_TOKEN")
      let allowInsecureLoopback = ArisooCLI.hasFlag("--insecure-no-auth", in: args)
      if !allowInsecureLoopback, (token ?? "").isEmpty {
        throw ArisooError.invalidConfig(
          "MCP HTTP transport is fail-closed and requires ARISOO_MCP_TOKEN. Set ARISOO_MCP_TOKEN in Keychain/environment."
        )
      }
      try await server.runHTTP(
        host: host,
        port: port,
        bearerToken: token,
        requireAuth: !allowInsecureLoopback
      )
    } else {
      try await server.runStdio()
    }
  }

  private static func makeMCPEngine(
    config: ArisooConfig,
    tenant: TenantScope,
    readOnly: Bool,
    sharedReadOnly: Bool,
    secrets: any SecretProvider
  ) throws -> ArisooEngine {
    var lake = config.lake
    lake.dataPath = config.resolvedPath(lake.dataPath)
    var attachStatements: [String] = []
    var allowedPaths: [String] = [lake.dataPath]
    if !lake.catalogDSN.hasPrefix("postgres:"), !lake.catalogDSN.hasPrefix("ducklake:postgres:") {
      let rawPath =
        lake.catalogDSN.hasPrefix("ducklake:")
        ? String(lake.catalogDSN.dropFirst("ducklake:".count))
        : lake.catalogDSN
      let resolvedDSN = config.resolvedPath(rawPath)
      lake.catalogDSN = "ducklake:\(resolvedDSN)"
      allowedPaths.append(URL(fileURLWithPath: resolvedDSN).deletingLastPathComponent().path)
    }

    if case .tenant(let tenantID) = tenant {
      guard let tenantCfg = config.tenants[tenantID] else {
        throw ArisooError.tenantViolation("Unknown tenant '\(tenantID)'.")
      }
      let tenantDataPath = config.resolvedPath(tenantCfg.dataPath)
      let resolvedTenant = TenantConfig(
        id: tenantCfg.id,
        catalogAlias: tenantCfg.catalogAlias,
        catalogDSN: tenantCfg.catalogDSN,
        dataPath: tenantDataPath,
        expectedMode: tenantCfg.expectedMode,
        pgUser: tenantCfg.pgUser,
        passwordSecret: tenantCfg.passwordSecret,
        ownerUID: tenantCfg.ownerUID,
        readOnlyForShared: tenantCfg.readOnlyForShared
      )
      try resolvedTenant.verifyDirectoryPermissions()
      attachStatements += try DuckLakeManager.tenantAttachStatements(
        shared: lake,
        tenant: resolvedTenant,
        secretProvider: secrets,
        readOnly: readOnly,
        sharedReadOnly: sharedReadOnly
      )
      allowedPaths.append(tenantDataPath)
    } else {
      attachStatements += try DuckLakeManager.attachStatements(
        for: lake,
        secretProvider: secrets,
        readOnly: readOnly
      )
    }

    if !config.sources.isEmpty {
      attachStatements += try DuckLakeManager.federationAttachStatements(
        for: config.sources,
        secretProvider: secrets
      )
    }

    return try ArisooEngine(
      config: EngineConfig(
        threads: 2,
        memoryLimit: "1GB",
        poolSize: 2,
        attachStatements: attachStatements,
        sandboxExternalAccess: true,
        allowedPaths: allowedPaths
      )
    )
  }
}
