import Foundation

/// Single source of truth for the Arisoo package, CLI, Web UI, and MCP version.
public enum ArisooVersion {
  public static let current = "0.5.10"
}

/// Declarative rolling retention policy applied before DuckLake maintenance compaction.
public struct RetentionPolicy: Sendable, Codable, Equatable {
  public var table: String
  public var timeColumn: String
  public var keepDays: Int
  public var whereClause: String?

  public init(table: String, timeColumn: String, keepDays: Int, whereClause: String? = nil) {
    self.table = table
    self.timeColumn = timeColumn
    self.keepDays = keepDays
    self.whereClause = whereClause
  }
}

/// Declarative freshness observation source for `arisoo:data_freshness`.
public struct FreshnessSourceSpec: Sendable, Codable, Equatable {
  public var source: String
  public var timestampExpr: String
  public var job: String?
  public var maxAgeMinutes: Int?

  public init(
    source: String,
    timestampExpr: String,
    job: String? = nil,
    maxAgeMinutes: Int? = nil
  ) {
    self.source = source
    self.timestampExpr = timestampExpr
    self.job = job
    self.maxAgeMinutes = maxAgeMinutes
  }
}

/// Pluggable external lakehouse catalog engine attached by DuckDB.
public enum CatalogEngineKind: String, Sendable, Codable, CaseIterable {
  case ducklake
  case iceberg
  case duckdb
  case memory

  public static func infer(from dsn: String) -> CatalogEngineKind {
    let lower = dsn.lowercased()
    if lower == ":memory:" {
      return .memory
    }
    if lower.hasPrefix("ducklake:") || lower.hasPrefix("postgres:") || lower.hasSuffix(".ducklake") {
      return .ducklake
    }
    if lower.hasPrefix("iceberg:") || lower.contains("/iceberg") {
      return .iceberg
    }
    return .duckdb
  }
}

/// Lakehouse storage & catalog attachment settings.
public struct LakeConfig: Sendable, Codable, Equatable {
  public var engine: CatalogEngineKind
  public var alias: String
  public var catalogDSN: String
  public var dataPath: String
  public var inliningRowLimit: Int
  public var timezone: String
  public var passwordSecret: String?
  public var automaticMigration: Bool
  public var modelsDirectory: String
  public var auditsDirectory: String
  public var stateDirectory: String
  public var backupDirectory: String?
  public var freshnessExpectationsTable: String?

  public init(
    engine: CatalogEngineKind? = nil,
    alias: String = "lake",
    catalogDSN: String = "local.ducklake",
    dataPath: String = "./data",
    inliningRowLimit: Int = 2000,
    timezone: String = "UTC",
    passwordSecret: String? = nil,
    automaticMigration: Bool = false,
    modelsDirectory: String = "./models",
    auditsDirectory: String = "./audits",
    stateDirectory: String = "./.arisoo",
    backupDirectory: String? = nil,
    freshnessExpectationsTable: String? = nil
  ) {
    self.engine = engine ?? .infer(from: catalogDSN)
    self.alias = alias
    self.catalogDSN = catalogDSN
    self.dataPath = dataPath
    self.inliningRowLimit = inliningRowLimit
    self.timezone = timezone
    self.passwordSecret = passwordSecret
    self.automaticMigration = automaticMigration
    self.modelsDirectory = modelsDirectory
    self.auditsDirectory = auditsDirectory
    self.stateDirectory = stateDirectory
    self.backupDirectory = backupDirectory
    self.freshnessExpectationsTable = freshnessExpectationsTable
  }
}

/// Optional translation provider configuration under `[memory.translation]`.
public struct MemoryTranslationConfig: Sendable, Codable, Equatable {
  public var geminiAPIKeyFile: String?
  public var geminiModel: String
  public var endpoints: [String]

  public static let defaultGeminiModel = "gemini-3.5-flash-lite"
  public static let defaultEndpoints: [String] = [
    "http://127.0.0.1:8080",
    "http://127.0.0.1:1234",
    "http://127.0.0.1:11434",
  ]

  public init(
    geminiAPIKeyFile: String? = nil,
    geminiModel: String = MemoryTranslationConfig.defaultGeminiModel,
    endpoints: [String] = MemoryTranslationConfig.defaultEndpoints
  ) {
    self.geminiAPIKeyFile = geminiAPIKeyFile
    self.geminiModel = geminiModel.isEmpty ? Self.defaultGeminiModel : geminiModel
    self.endpoints = endpoints.isEmpty ? Self.defaultEndpoints : endpoints
  }
}

/// Optional Work Items Markdown/Obsidian/Bear sync configuration under `[work_items.sync]`.
public struct WorkItemsSyncConfig: Sendable, Codable, Equatable {
  public var enabled: Bool
  public var directory: String?
  public var filename: String

  public init(enabled: Bool = false, directory: String? = nil, filename: String = "arisoo-work-items.md") {
    self.enabled = enabled
    self.directory = directory
    self.filename = filename.isEmpty ? "arisoo-work-items.md" : filename
  }
}

/// Optional local `arisoo-mlx` gateway settings under `[mlx]`.
public struct MLXConfig: Sendable, Codable, Equatable {
  public var baseURL: String
  public var model: String?
  public var timeoutSeconds: Double

  public static let defaultBaseURL = "http://127.0.0.1:8080"

  public init(
    baseURL: String = MLXConfig.defaultBaseURL,
    model: String? = nil,
    timeoutSeconds: Double = 30
  ) {
    let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    self.baseURL = trimmed.isEmpty ? Self.defaultBaseURL : trimmed
    self.model = model
    self.timeoutSeconds = max(1, min(timeoutSeconds, 300))
  }
}

/// Optional pluggable memory backend entry under `[[memory.providers]]`.
public struct MemoryProviderConfig: Sendable, Codable, Equatable {
  public var id: String
  public var kind: String
  public var displayName: String?
  public var enabled: Bool
  public var isDefault: Bool
  public var baseURL: String?
  public var collections: [String]
  public var privateCollections: [String]
  public var apiKeyEnv: String?
  public var apiKeyFile: String?
  public var cliCommand: String?
  public var backend: String?
  public var rootPath: String?
  public var sqlitePath: String?
  public var timeoutSeconds: Double

  public init(
    id: String,
    kind: String,
    displayName: String? = nil,
    enabled: Bool = true,
    isDefault: Bool = false,
    baseURL: String? = nil,
    collections: [String] = [],
    privateCollections: [String] = [],
    apiKeyEnv: String? = nil,
    apiKeyFile: String? = nil,
    cliCommand: String? = nil,
    backend: String? = nil,
    rootPath: String? = nil,
    sqlitePath: String? = nil,
    timeoutSeconds: Double = 20
  ) {
    self.id = id
    self.kind = kind.lowercased()
    self.displayName = displayName
    self.enabled = enabled
    self.isDefault = isDefault
    self.baseURL = baseURL
    self.collections = collections
    self.privateCollections = privateCollections
    self.apiKeyEnv = apiKeyEnv
    self.apiKeyFile = apiKeyFile
    self.cliCommand = cliCommand
    self.backend = backend
    self.rootPath = rootPath
    self.sqlitePath = sqlitePath
    self.timeoutSeconds = max(1, min(timeoutSeconds, 120))
  }
}

/// Optional Qdrant-backed and pluggable memory store configuration under `[memory]`.
public struct MemoryConfig: Sendable, Codable, Equatable {
  public var qdrantURL: String
  public var collections: [String]
  public var privateCollections: [String]
  public var apiKeyEnv: String?
  public var apiKeyFile: String?
  public var unlockSecret: String?
  public var cliCommand: String?
  public var allowedOrigins: [String]
  public var allowLoopbackHTTP: Bool
  public var translation: MemoryTranslationConfig
  public var defaultProviderID: String?
  public var providers: [MemoryProviderConfig]

  public init(
    qdrantURL: String,
    collections: [String] = [],
    privateCollections: [String] = [],
    apiKeyEnv: String? = nil,
    apiKeyFile: String? = nil,
    unlockSecret: String? = nil,
    cliCommand: String? = nil,
    allowedOrigins: [String] = [],
    allowLoopbackHTTP: Bool = false,
    translation: MemoryTranslationConfig = MemoryTranslationConfig(),
    defaultProviderID: String? = nil,
    providers: [MemoryProviderConfig] = []
  ) {
    self.qdrantURL = qdrantURL
    self.collections = collections
    self.privateCollections = privateCollections
    self.apiKeyEnv = apiKeyEnv
    self.apiKeyFile = apiKeyFile
    self.unlockSecret = unlockSecret
    self.cliCommand = cliCommand
    self.allowedOrigins = allowedOrigins
    self.allowLoopbackHTTP = allowLoopbackHTTP
    self.translation = translation
    self.defaultProviderID = defaultProviderID
    self.providers = providers
  }
}

/// Optional LLM Wiki and governed ingest configuration under `[wiki]`.
public struct WikiConfig: Sendable, Codable, Equatable {
  public var enabled: Bool
  public var vaultPath: String
  public var icloudDocsRoot: String?
  public var mediaCasPath: String?
  public var mediaSourceRoots: [String]
  public var allowedSubpaths: [String]
  public var duplicateWindowHours: Int
  public var rebuildOnIngest: Bool

  public init(
    enabled: Bool = true,
    vaultPath: String = "./wiki",
    icloudDocsRoot: String? = nil,
    mediaCasPath: String? = nil,
    mediaSourceRoots: [String] = [],
    allowedSubpaths: [String] = [],
    duplicateWindowHours: Int = 48,
    rebuildOnIngest: Bool = false
  ) {
    self.enabled = enabled
    self.vaultPath = vaultPath
    self.icloudDocsRoot = icloudDocsRoot
    self.mediaCasPath = mediaCasPath
    self.mediaSourceRoots = mediaSourceRoots
    self.allowedSubpaths = allowedSubpaths
    self.duplicateWindowHours = max(1, duplicateWindowHours)
    self.rebuildOnIngest = rebuildOnIngest
  }
}

/// Optional read-only Graphify bridge configuration under `[graphify]`.
public struct GraphifyConfig: Sendable, Codable, Equatable {
  public var enabled: Bool
  public var graphPath: String?

  public init(enabled: Bool = false, graphPath: String? = nil) {
    self.enabled = enabled
    self.graphPath = graphPath
  }
}

/// Optional pluggable agent runtime connector configuration under `[connectors.<id>]`.
public struct ConnectorConfig: Sendable, Codable, Equatable {
  public var id: String
  public var kind: String
  public var displayName: String?
  public var enabled: Bool
  public var baseURL: String?
  public var automationDir: String?
  public var mcpPort: Int?
  public var tokenSecret: String?
  public var dbPath: String?
  public var mcpAccessPath: String?
  public var allowSQLiteFallback: Bool
  public var allowMutations: Bool
  public var allowedAgentIDs: [String]
  public var timeoutSeconds: Double

  public init(
    id: String,
    kind: String,
    displayName: String? = nil,
    enabled: Bool = true,
    baseURL: String? = nil,
    automationDir: String? = nil,
    mcpPort: Int? = nil,
    tokenSecret: String? = nil,
    dbPath: String? = nil,
    mcpAccessPath: String? = nil,
    allowSQLiteFallback: Bool = false,
    allowMutations: Bool = false,
    allowedAgentIDs: [String] = [],
    timeoutSeconds: Double = 10
  ) {
    self.id = id
    self.kind = kind.lowercased()
    self.displayName = displayName
    self.enabled = enabled
    self.baseURL = baseURL
    self.automationDir = automationDir
    self.mcpPort = mcpPort
    self.tokenSecret = tokenSecret
    self.dbPath = dbPath
    self.mcpAccessPath = mcpAccessPath
    self.allowSQLiteFallback = allowSQLiteFallback
    self.allowMutations = allowMutations
    self.allowedAgentIDs = allowedAgentIDs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    self.timeoutSeconds = max(1, min(timeoutSeconds, 60))
  }
}

/// Optional macOS host service, daemon, and port registry configuration under `[host_services]`.
public struct HostServicesConfig: Sendable, Codable, Equatable {
  public var enabled: Bool
  public var caddyfilePath: String
  public var inventoryPath: String
  public var allowedMutablePrefixes: [String]
  public var extraProtectedLabels: [String]

  public static let defaultCaddyfilePath = "/usr/local/var/homelab-network/configs/caddy/Caddyfile"
  public static let defaultInventoryPath = "~/Documents/homelab/core/inventory.yaml"
  public static let defaultAllowedMutablePrefixes: [String] = [
    "com.homelab.", "io.aquiferlabs.", "local.",
  ]

  public init(
    enabled: Bool = true,
    caddyfilePath: String = HostServicesConfig.defaultCaddyfilePath,
    inventoryPath: String = HostServicesConfig.defaultInventoryPath,
    allowedMutablePrefixes: [String] = HostServicesConfig.defaultAllowedMutablePrefixes,
    extraProtectedLabels: [String] = []
  ) {
    self.enabled = enabled
    self.caddyfilePath = caddyfilePath
    self.inventoryPath = inventoryPath
    self.allowedMutablePrefixes = allowedMutablePrefixes.isEmpty
      ? Self.defaultAllowedMutablePrefixes : allowedMutablePrefixes
    self.extraProtectedLabels = extraProtectedLabels
  }
}

/// Top-level Arisoo project configuration loaded from `arisoo.toml`.
public struct ArisooConfig: Sendable, Codable, Equatable {
  public var projectName: String
  public var lake: LakeConfig
  public var tenants: [String: TenantConfig]
  public var sources: [FederationSource]
  public var poolLimits: [PoolName: Int]
  public var jobs: [JobSpec]
  public var retention: [RetentionPolicy]
  public var freshnessSources: [FreshnessSourceSpec]
  public var mcpHost: String
  public var mcpPort: Int
  public var mcpProfiles: [String: MCPAccessProfile]
  public var webHost: String
  public var webPort: Int
  public var webAllowedHosts: [String]
  public var webAllowNonLoopback: Bool
  public var webPrivateSessionDefaultOpen: Bool
  public var keychainAccount: String
  public var keychainNamespaces: [SecretNamespaceSpec]
  public var keychainPath: String?
  public var keychainUnlockItem: String?
  public var tfvarsPath: String?
  public var evidenceProjectionPath: String?
  public var memory: MemoryConfig?
  public var workItemsSync: WorkItemsSyncConfig
  public var wiki: WikiConfig
  public var connectors: [String: ConnectorConfig]
  public var graphify: GraphifyConfig
  public var mlx: MLXConfig
  public var hostServices: HostServicesConfig
  public var baseDirectory: String

  public init(
    projectName: String = "arisoo-lake",
    lake: LakeConfig = LakeConfig(),
    tenants: [String: TenantConfig] = [:],
    sources: [FederationSource] = [],
    poolLimits: [PoolName: Int] = [:],
    jobs: [JobSpec] = [],
    retention: [RetentionPolicy] = [],
    freshnessSources: [FreshnessSourceSpec] = [],
    mcpHost: String = "127.0.0.1",
    mcpPort: Int = 8781,
    mcpProfiles: [String: MCPAccessProfile] = [:],
    webHost: String = "127.0.0.1",
    webPort: Int = 8780,
    webAllowedHosts: [String] = [],
    webAllowNonLoopback: Bool = false,
    webPrivateSessionDefaultOpen: Bool = false,
    keychainAccount: String = "arisoo",
    keychainNamespaces: [SecretNamespaceSpec] = [.defaultArisoo],
    keychainPath: String? = nil,
    keychainUnlockItem: String? = nil,
    tfvarsPath: String? = nil,
    evidenceProjectionPath: String? = nil,
    memory: MemoryConfig? = nil,
    workItemsSync: WorkItemsSyncConfig = WorkItemsSyncConfig(),
    wiki: WikiConfig = WikiConfig(),
    connectors: [String: ConnectorConfig] = [:],
    graphify: GraphifyConfig = GraphifyConfig(),
    mlx: MLXConfig = MLXConfig(),
    hostServices: HostServicesConfig = HostServicesConfig(),
    baseDirectory: String = "."
  ) {
    self.projectName = projectName
    self.lake = lake
    self.tenants = tenants
    self.sources = sources
    self.poolLimits = poolLimits
    self.jobs = jobs
    self.retention = retention
    self.freshnessSources = freshnessSources
    self.mcpHost = mcpHost
    self.mcpPort = mcpPort
    self.mcpProfiles = mcpProfiles
    self.webHost = webHost
    self.webPort = webPort
    self.webAllowedHosts = webAllowedHosts
    self.webAllowNonLoopback = webAllowNonLoopback
    self.webPrivateSessionDefaultOpen = webPrivateSessionDefaultOpen
    self.keychainAccount = keychainAccount
    self.keychainNamespaces = keychainNamespaces.isEmpty ? [.defaultArisoo] : keychainNamespaces
    self.keychainPath = keychainPath
    self.keychainUnlockItem = keychainUnlockItem
    self.tfvarsPath = tfvarsPath
    self.evidenceProjectionPath = evidenceProjectionPath
    self.memory = memory
    self.workItemsSync = workItemsSync
    self.wiki = wiki
    self.connectors = connectors
    self.graphify = graphify
    self.mlx = mlx
    self.hostServices = hostServices
    self.baseDirectory = baseDirectory
  }

  public func resolvedPath(_ relativeOrAbsolute: String) -> String {
    if relativeOrAbsolute.hasPrefix("/") {
      return relativeOrAbsolute
    }
    if relativeOrAbsolute.hasPrefix("~/") {
      return (relativeOrAbsolute as NSString).expandingTildeInPath
    }
    return URL(fileURLWithPath: baseDirectory)
      .appendingPathComponent(relativeOrAbsolute)
      .standardizedFileURL.path
  }

  public func concurrencyLimit(for pool: PoolName) -> Int {
    max(1, poolLimits[pool] ?? pool.defaultConcurrency)
  }

  public func makeKeychainProvider() -> MacOSKeychainProvider {
    MacOSKeychainProvider(
      account: keychainAccount,
      namespaces: keychainNamespaces,
      keychainPath: keychainPath.map(resolvedPath),
      unlockPasswordSystemItem: keychainUnlockItem
    )
  }

  public func makeSecretProvider() -> ChainedSecretProvider {
    var providers: [any SecretProvider] = [EnvSecretProvider()]
    if let tfvarsPath {
      providers.append(FileSecretProvider(path: resolvedPath(tfvarsPath)))
    }
    providers.append(makeKeychainProvider())
    return ChainedSecretProvider(providers)
  }

  /// Loads and parses an `arisoo.toml` file from disk.
  public static func load(from path: String) throws -> ArisooConfig {
    let url = URL(fileURLWithPath: path).standardizedFileURL
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw ArisooError.invalidConfig("Config file not found at \(url.path)")
    }
    let contents = try String(contentsOf: url, encoding: .utf8)
    return try parse(toml: contents, baseDirectory: url.deletingLastPathComponent().path)
  }

  /// Parses an Arisoo TOML document using a minimal zero-dependency TOML parser.
  public static func parse(toml: String, baseDirectory: String = ".") throws -> ArisooConfig {
    let doc = try MinimalTOMLParser.parse(toml)
    var config = ArisooConfig(baseDirectory: baseDirectory)
    if let name = doc.root["project_name"]?.stringValue {
      config.projectName = name
    }

    if let lake = doc.tables["lake"] {
      let catalogDSN = lake["catalog_dsn"]?.stringValue ?? "local.ducklake"
      let explicitEngine = lake["engine"]?.stringValue.flatMap(CatalogEngineKind.init(rawValue:))
      if let rawEngine = lake["engine"]?.stringValue, explicitEngine == nil {
        throw ArisooError.invalidConfig(
          "Unknown [lake] engine '\(rawEngine)'. Use: ducklake, iceberg, duckdb, memory."
        )
      }
      config.lake = LakeConfig(
        engine: explicitEngine ?? .infer(from: catalogDSN),
        alias: lake["alias"]?.stringValue ?? "lake",
        catalogDSN: catalogDSN,
        dataPath: lake["data_path"]?.stringValue ?? "./data",
        inliningRowLimit: lake["inlining_row_limit"]?.intValue ?? 2000,
        timezone: lake["timezone"]?.stringValue ?? "UTC",
        passwordSecret: lake["password_secret"]?.stringValue,
        automaticMigration: lake["automatic_migration"]?.boolValue ?? false,
        modelsDirectory: lake["models_dir"]?.stringValue ?? "./models",
        auditsDirectory: lake["audits_dir"]?.stringValue ?? "./audits",
        stateDirectory: lake["state_dir"]?.stringValue ?? "./.arisoo",
        backupDirectory: lake["backup_dir"]?.stringValue,
        freshnessExpectationsTable: lake["freshness_expectations_table"]?.stringValue
      )
    }

    if let pools = doc.tables["pools"] {
      for pool in PoolName.allCases {
        if let limit = pools[pool.rawValue]?.intValue {
          config.poolLimits[pool] = max(1, limit)
        }
      }
    }

    if let mcp = doc.tables["mcp"] {
      config.mcpHost = mcp["host"]?.stringValue ?? config.mcpHost
      config.mcpPort = mcp["port"]?.intValue ?? config.mcpPort
    }
    config.mcpProfiles = try MCPAccessProfile.parseProfiles(from: doc.tables)

    config.evidenceProjectionPath = doc.tables["rag"]?["projection_path"]?.stringValue

    var parsedMemoryProviders: [MemoryProviderConfig] = []
    for rawProv in doc.arrays["memory.providers"] ?? [] {
      guard let id = rawProv["id"]?.stringValue, !id.isEmpty,
        let kind = rawProv["kind"]?.stringValue, !kind.isEmpty
      else {
        throw ArisooError.invalidConfig(
          "Each [[memory.providers]] entry requires id and kind."
        )
      }
      parsedMemoryProviders.append(MemoryProviderConfig(
        id: id,
        kind: kind,
        displayName: rawProv["display_name"]?.stringValue,
        enabled: rawProv["enabled"]?.boolValue ?? true,
        isDefault: rawProv["default"]?.boolValue ?? false,
        baseURL: rawProv["base_url"]?.stringValue ?? rawProv["url"]?.stringValue ?? rawProv["qdrant_url"]?.stringValue,
        collections: rawProv["collections"]?.arrayValue?.compactMap(\.stringValue) ?? [],
        privateCollections: rawProv["private_collections"]?.arrayValue?.compactMap(\.stringValue) ?? [],
        apiKeyEnv: rawProv["api_key_env"]?.stringValue,
        apiKeyFile: rawProv["api_key_file"]?.stringValue,
        cliCommand: rawProv["cli_command"]?.stringValue,
        backend: rawProv["backend"]?.stringValue,
        rootPath: rawProv["root_path"]?.stringValue ?? rawProv["path"]?.stringValue,
        sqlitePath: rawProv["sqlite_path"]?.stringValue,
        timeoutSeconds: rawProv["timeout_seconds"]?.doubleValue ?? 20
      ))
    }

    if let memory = doc.tables["memory"] {
      let qdrantURL = memory["qdrant_url"]?.stringValue ?? ""
      if !qdrantURL.isEmpty || !parsedMemoryProviders.isEmpty {
        let transTable = doc.tables["memory.translation"] ?? [:]
        let transConfig = MemoryTranslationConfig(
          geminiAPIKeyFile: transTable["gemini_api_key_file"]?.stringValue,
          geminiModel: transTable["gemini_model"]?.stringValue ?? MemoryTranslationConfig.defaultGeminiModel,
          endpoints: transTable["endpoints"]?.arrayValue?.compactMap(\.stringValue)
            ?? MemoryTranslationConfig.defaultEndpoints
        )
        config.memory = MemoryConfig(
          qdrantURL: qdrantURL,
          collections: memory["collections"]?.arrayValue?.compactMap(\.stringValue) ?? [],
          privateCollections: memory["private_collections"]?.arrayValue?.compactMap(\.stringValue) ?? [],
          apiKeyEnv: memory["api_key_env"]?.stringValue,
          apiKeyFile: memory["api_key_file"]?.stringValue,
          unlockSecret: memory["unlock_secret"]?.stringValue,
          cliCommand: memory["cli_command"]?.stringValue,
          allowedOrigins: memory["allowed_origins"]?.arrayValue?.compactMap(\.stringValue) ?? [],
          allowLoopbackHTTP: memory["allow_loopback_http"]?.boolValue ?? false,
          translation: transConfig,
          defaultProviderID: memory["default_provider"]?.stringValue,
          providers: parsedMemoryProviders
        )
      }
    } else if !parsedMemoryProviders.isEmpty {
      let transTable = doc.tables["memory.translation"] ?? [:]
      let transConfig = MemoryTranslationConfig(
        geminiAPIKeyFile: transTable["gemini_api_key_file"]?.stringValue,
        geminiModel: transTable["gemini_model"]?.stringValue ?? MemoryTranslationConfig.defaultGeminiModel,
        endpoints: transTable["endpoints"]?.arrayValue?.compactMap(\.stringValue)
          ?? MemoryTranslationConfig.defaultEndpoints
      )
      config.memory = MemoryConfig(
        qdrantURL: "",
        translation: transConfig,
        providers: parsedMemoryProviders
      )
    }

    if let mlx = doc.tables["mlx"] {
      config.mlx = MLXConfig(
        baseURL: mlx["base_url"]?.stringValue ?? mlx["url"]?.stringValue ?? MLXConfig.defaultBaseURL,
        model: mlx["model"]?.stringValue,
        timeoutSeconds: mlx["timeout_seconds"]?.doubleValue ?? 30
      )
    }

    if let hs = doc.tables["host_services"] {
      config.hostServices = HostServicesConfig(
        enabled: hs["enabled"]?.boolValue ?? true,
        caddyfilePath: hs["caddyfile_path"]?.stringValue ?? HostServicesConfig.defaultCaddyfilePath,
        inventoryPath: hs["inventory_path"]?.stringValue ?? HostServicesConfig.defaultInventoryPath,
        allowedMutablePrefixes: hs["allowed_mutable_prefixes"]?.arrayValue?.compactMap(\.stringValue)
          ?? HostServicesConfig.defaultAllowedMutablePrefixes,
        extraProtectedLabels: hs["extra_protected_labels"]?.arrayValue?.compactMap(\.stringValue) ?? []
      )
    }

    if let wiSync = doc.tables["work_items.sync"] {
      let dir = wiSync["directory"]?.stringValue ?? wiSync["dir"]?.stringValue
      config.workItemsSync = WorkItemsSyncConfig(
        enabled: wiSync["enabled"]?.boolValue ?? (dir != nil && !(dir?.isEmpty ?? true)),
        directory: dir,
        filename: wiSync["filename"]?.stringValue ?? "arisoo-work-items.md"
      )
    }

    if let wiki = doc.tables["wiki"] {
      let dupWindow = wiki["duplicate_window_hours"]?.intValue ?? 48
      guard dupWindow >= 1 else {
        throw ArisooError.invalidConfig("[wiki] duplicate_window_hours must be >= 1.")
      }
      config.wiki = WikiConfig(
        enabled: wiki["enabled"]?.boolValue ?? true,
        vaultPath: wiki["vault_path"]?.stringValue ?? "./wiki",
        icloudDocsRoot: wiki["icloud_docs_root"]?.stringValue,
        mediaCasPath: wiki["media_cas_path"]?.stringValue,
        mediaSourceRoots: wiki["media_source_roots"]?.arrayValue?.compactMap(\.stringValue) ?? [],
        allowedSubpaths: wiki["allowed_subpaths"]?.arrayValue?.compactMap(\.stringValue) ?? [],
        duplicateWindowHours: dupWindow,
        rebuildOnIngest: wiki["rebuild_on_ingest"]?.boolValue ?? false
      )
    }

    if let graphify = doc.tables["graphify"] {
      let graphPath = graphify["graph_path"]?.stringValue
      config.graphify = GraphifyConfig(
        enabled: graphify["enabled"]?.boolValue ?? (graphPath != nil && !(graphPath?.isEmpty ?? true)),
        graphPath: graphPath
      )
    }

    if let web = doc.tables["web"] {
      config.webHost = web["host"]?.stringValue ?? config.webHost
      config.webPort = web["port"]?.intValue ?? config.webPort
      config.webAllowedHosts = web["allowed_hosts"]?.arrayValue?.compactMap(\.stringValue) ?? []
      config.webAllowNonLoopback = web["allow_non_loopback"]?.boolValue ?? false
      config.webPrivateSessionDefaultOpen = web["private_session_default_open"]?.boolValue ?? false
    }

    if let secrets = doc.tables["secrets"] {
      config.keychainAccount = secrets["keychain_account"]?.stringValue ?? config.keychainAccount
      config.keychainPath = secrets["keychain_path"]?.stringValue
      config.keychainUnlockItem = secrets["keychain_unlock_item"]?.stringValue
      config.tfvarsPath = secrets["tfvars_path"]?.stringValue
      if let ns = secrets["keychain_namespace"]?.stringValue, !ns.isEmpty {
        let trimmed = ns.hasSuffix("/") ? String(ns.dropLast()) : ns
        let acct = secrets["keychain_secret_account"]?.stringValue ?? "arisoo"
        let trusted = secrets["trusted_apps"]?.arrayValue?.compactMap(\.stringValue) ?? []
        config.keychainNamespaces = [
          SecretNamespaceSpec(
            id: trimmed, account: acct, servicePrefix: "\(trimmed)/",
            decodeBase64: true, trustedApps: trusted
          )
        ]
      }
    }

    if let rawNamespaces = doc.arrays["secrets.namespaces"], !rawNamespaces.isEmpty {
      var parsed: [SecretNamespaceSpec] = []
      for item in rawNamespaces {
        guard let id = item["id"]?.stringValue, !id.isEmpty,
          let account = item["account"]?.stringValue, !account.isEmpty,
          let prefix = item["service_prefix"]?.stringValue, !prefix.isEmpty
        else {
          throw ArisooError.invalidConfig(
            "Each [[secrets.namespaces]] entry requires id, account, and service_prefix."
          )
        }
        parsed.append(
          SecretNamespaceSpec(
            id: id,
            account: account,
            servicePrefix: prefix,
            decodeBase64: item["decode_base64"]?.boolValue ?? true,
            trustedApps: item["trusted_apps"]?.arrayValue?.compactMap(\.stringValue) ?? []
          )
        )
      }
      config.keychainNamespaces = parsed
    }

    for (section, values) in doc.tables {
      if section.hasPrefix("tenants.") {
        let tenantID = String(section.dropFirst("tenants.".count))
        guard TenantScope.isValidIdentifier(tenantID) else {
          throw ArisooError.invalidConfig("Invalid tenant id '\(tenantID)'.")
        }
        guard let dsn = values["catalog_dsn"]?.stringValue,
          let dataPath = values["data_path"]?.stringValue
        else {
          throw ArisooError.invalidConfig(
            "Tenant '\(tenantID)' requires catalog_dsn and data_path."
          )
        }
        let modeString = values["expected_mode"]?.stringValue
        let mode =
          modeString.flatMap { UInt16($0, radix: 8) }
          ?? UInt16(values["expected_mode"]?.intValue ?? 0o700)
        config.tenants[tenantID] = TenantConfig(
          id: tenantID,
          catalogAlias: values["catalog_alias"]?.stringValue ?? "lake_\(tenantID)",
          catalogDSN: dsn,
          dataPath: dataPath,
          expectedMode: mode,
          pgUser: values["pg_user"]?.stringValue,
          passwordSecret: values["password_secret"]?.stringValue,
          ownerUID: values["owner_uid"]?.intValue.map { UInt32($0) },
          readOnlyForShared: values["read_only_for_shared"]?.boolValue ?? true,
          domains: values["domains"]?.arrayValue?.compactMap(\.stringValue) ?? [],
          sharedAllowedSchemas:
            values["shared_allowed_schemas"]?.arrayValue?.compactMap(\.stringValue) ?? []
        )
      } else if section.hasPrefix("connectors.") {
        let connectorID = String(section.dropFirst("connectors.".count))
        guard MCPAccessProfile.isValidProfileName(connectorID) else {
          throw ArisooError.invalidConfig(
            "Invalid connector id '\(connectorID)'. Use letters, digits, '_', or '-'."
          )
        }
        let kind = values["kind"]?.stringValue ?? connectorID
        let mcpPort = values["mcp_port"]?.intValue
        if let mcpPort, !(1...65_535).contains(mcpPort) {
          throw ArisooError.invalidConfig(
            "Invalid mcp_port '\(mcpPort)' in [connectors.\(connectorID)]."
          )
        }
        config.connectors[connectorID] = ConnectorConfig(
          id: connectorID,
          kind: kind,
          displayName: values["display_name"]?.stringValue,
          enabled: values["enabled"]?.boolValue ?? true,
          baseURL: values["base_url"]?.stringValue ?? values["automation_url"]?.stringValue,
          automationDir: values["automation_dir"]?.stringValue,
          mcpPort: mcpPort,
          tokenSecret: values["token_secret"]?.stringValue,
          dbPath: values["db_path"]?.stringValue,
          mcpAccessPath: values["mcp_access_path"]?.stringValue,
          allowSQLiteFallback: values["allow_sqlite_fallback"]?.boolValue ?? false,
          allowMutations: values["allow_mutations"]?.boolValue ?? false,
          allowedAgentIDs: values["allowed_agent_ids"]?.arrayValue?.compactMap(\.stringValue) ?? [],
          timeoutSeconds: values["timeout_seconds"]?.doubleValue ?? 10
        )
      } else if section.hasPrefix("sources.") {
        let name = String(section.dropFirst("sources.".count))
        guard let rawKind = values["kind"]?.stringValue,
          let kind = FederationSourceKind(rawValue: rawKind),
          let uri = values["uri"]?.stringValue
        else {
          throw ArisooError.invalidConfig("Source '\(name)' requires valid kind and uri.")
        }
        config.sources.append(
          FederationSource(
            name: name,
            kind: kind,
            uri: uri,
            readOnly: values["read_only"]?.boolValue ?? true,
            passwordSecret: values["password_secret"]?.stringValue,
            dataPath: values["data_path"]?.stringValue
          )
        )
      }
    }

    config.sources.sort { $0.name < $1.name }

    for rawJob in doc.arrays["jobs"] ?? [] {
      guard let id = rawJob["id"]?.stringValue,
        let rawKind = rawJob["kind"]?.stringValue,
        let kind = JobKind(rawValue: rawKind),
        let command = rawJob["command"]?.stringValue
      else {
        throw ArisooError.invalidConfig("Each [[jobs]] entry requires id, kind, and command.")
      }
      let poolName =
        rawJob["pool"]?.stringValue.flatMap(PoolName.init(rawValue:)) ?? .io
      var secretMap: [String: String] = [:]
      if let envPairs = rawJob["secrets"]?.arrayValue {
        for pair in envPairs.compactMap(\.stringValue) {
          let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
          if parts.count == 2 {
            secretMap[parts[0]] = parts[1]
          } else {
            secretMap[parts[0]] = parts[0]
          }
        }
      }
      var paramsMap: [String: String] = [:]
      if let paramPairs = rawJob["params"]?.arrayValue {
        for pair in paramPairs.compactMap(\.stringValue) {
          let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
          if parts.count == 2 {
            paramsMap[parts[0]] = parts[1]
          }
        }
      }
      config.jobs.append(
        JobSpec(
          id: id,
          kind: kind,
          schedule: rawJob["schedule"]?.stringValue,
          timezone: rawJob["timezone"]?.stringValue ?? config.lake.timezone,
          pool: poolName,
          command: command,
          args: rawJob["args"]?.arrayValue?.compactMap(\.stringValue) ?? [],
          workingDirectory: rawJob["working_dir"]?.stringValue,
          timeoutSeconds: rawJob["timeout_seconds"]?.doubleValue ?? 300,
          maxRetries: rawJob["max_retries"]?.intValue ?? 1,
          retryBackoffSeconds: rawJob["retry_backoff_seconds"]?.doubleValue ?? 5,
          jitterSeconds: rawJob["jitter_seconds"]?.doubleValue ?? 0,
          secretEnvMap: secretMap,
          params: paramsMap,
          dependsOn: rawJob["depends_on"]?.arrayValue?.compactMap(\.stringValue) ?? [],
          tenant: rawJob["tenant"]?.stringValue,
          enabled: rawJob["enabled"]?.boolValue ?? true,
          minFreeMemoryMB: rawJob["min_free_memory_mb"]?.intValue
        )
      )
    }

    for rawRet in doc.arrays["retention"] ?? [] {
      guard let table = rawRet["table"]?.stringValue,
        let timeColumn = rawRet["time_column"]?.stringValue,
        let keepDays = rawRet["keep_days"]?.intValue, keepDays >= 1
      else {
        throw ArisooError.invalidConfig(
          "Each [[retention]] entry requires table, time_column, and keep_days >= 1."
        )
      }
      config.retention.append(
        RetentionPolicy(
          table: table,
          timeColumn: timeColumn,
          keepDays: keepDays,
          whereClause: rawRet["where"]?.stringValue
        )
      )
    }

    for rawFresh in doc.arrays["freshness"] ?? [] {
      guard let source = rawFresh["source"]?.stringValue,
        let expr = rawFresh["timestamp_expr"]?.stringValue,
        !source.isEmpty, !expr.isEmpty
      else {
        throw ArisooError.invalidConfig(
          "Each [[freshness]] entry requires source and timestamp_expr."
        )
      }
      let maxAge = rawFresh["max_age_minutes"]?.intValue
      if let maxAge, maxAge < 0 {
        throw ArisooError.invalidConfig(
          "Freshness max_age_minutes must be non-negative for '\(source)'."
        )
      }
      config.freshnessSources.append(
        FreshnessSourceSpec(
          source: source,
          timestampExpr: expr,
          job: rawFresh["job"]?.stringValue,
          maxAgeMinutes: maxAge
        )
      )
    }

    return config
  }
}

/// Minimal zero-dependency TOML parser supporting sections, array tables, scalars, and arrays.
enum MinimalTOMLParser {
  struct Document: Sendable {
    var root: [String: JSONValue] = [:]
    var tables: [String: [String: JSONValue]] = [:]
    var arrays: [String: [[String: JSONValue]]] = [:]
  }

  static func parse(_ input: String) throws -> Document {
    var doc = Document()
    enum Target {
      case root
      case table(String)
      case arrayTable(String, Int)
    }
    var target: Target = .root

    for (index, rawLine) in input.components(separatedBy: .newlines).enumerated() {
      let lineNumber = index + 1
      let line = stripComment(rawLine).trimmingCharacters(in: .whitespaces)
      if line.isEmpty { continue }

      if line.hasPrefix("[["), line.hasSuffix("]]") {
        let name = String(line.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else {
          throw ArisooError.invalidConfig("Empty array table header at line \(lineNumber).")
        }
        var items = doc.arrays[name] ?? []
        items.append([:])
        doc.arrays[name] = items
        target = .arrayTable(name, items.count - 1)
        continue
      }

      if line.hasPrefix("["), line.hasSuffix("]") {
        let name = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else {
          throw ArisooError.invalidConfig("Empty table header at line \(lineNumber).")
        }
        if doc.tables[name] == nil {
          doc.tables[name] = [:]
        }
        target = .table(name)
        continue
      }

      guard let eq = line.firstIndex(of: "=") else {
        throw ArisooError.invalidConfig("Expected key = value at line \(lineNumber).")
      }
      let key = line[..<eq].trimmingCharacters(in: .whitespaces)
      let rawValue = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
      let value = try parseValue(rawValue, lineNumber: lineNumber)

      switch target {
      case .root:
        doc.root[key] = value
      case .table(let name):
        doc.tables[name, default: [:]][key] = value
      case .arrayTable(let name, let idx):
        doc.arrays[name, default: []][idx][key] = value
      }
    }
    return doc
  }

  private static func stripComment(_ line: String) -> String {
    var inDouble = false
    var inSingle = false
    var escaped = false
    var result = ""
    for ch in line {
      if escaped {
        result.append(ch)
        escaped = false
        continue
      }
      if inDouble {
        if ch == "\\" { escaped = true }
        if ch == "\"" { inDouble = false }
        result.append(ch)
        continue
      }
      if inSingle {
        if ch == "'" { inSingle = false }
        result.append(ch)
        continue
      }
      if ch == "\"" {
        inDouble = true
        result.append(ch)
      } else if ch == "'" {
        inSingle = true
        result.append(ch)
      } else if ch == "#" {
        break
      } else {
        result.append(ch)
      }
    }
    return result
  }

  private static func parseValue(_ raw: String, lineNumber: Int) throws -> JSONValue {
    if raw == "true" { return .bool(true) }
    if raw == "false" { return .bool(false) }

    if raw.hasPrefix("\""), raw.hasSuffix("\""), raw.count >= 2 {
      return .string(unescapeDoubleQuoted(String(raw.dropFirst().dropLast())))
    }
    if raw.hasPrefix("'"), raw.hasSuffix("'"), raw.count >= 2 {
      return .string(String(raw.dropFirst().dropLast()))
    }
    if raw.hasPrefix("["), raw.hasSuffix("]") {
      let inner = String(raw.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
      if inner.isEmpty { return .array([]) }
      let parts = splitArray(inner)
      return .array(try parts.map { try parseValue($0, lineNumber: lineNumber) })
    }
    let cleanNum = raw.replacingOccurrences(of: "_", with: "")
    if let intVal = Int64(cleanNum) {
      return .integer(intVal)
    }
    if let doubleVal = Double(cleanNum) {
      return .number(doubleVal)
    }
    throw ArisooError.invalidConfig("Unsupported TOML value '\(raw)' at line \(lineNumber).")
  }

  private static func unescapeDoubleQuoted(_ input: String) -> String {
    var output = ""
    var escaping = false
    for ch in input {
      if escaping {
        switch ch {
        case "n": output.append("\n")
        case "t": output.append("\t")
        case "r": output.append("\r")
        case "\"": output.append("\"")
        case "\\": output.append("\\")
        default: output.append(ch)
        }
        escaping = false
      } else if ch == "\\" {
        escaping = true
      } else {
        output.append(ch)
      }
    }
    return output
  }

  private static func splitArray(_ inner: String) -> [String] {
    var items: [String] = []
    var current = ""
    var inDouble = false
    var inSingle = false
    var escaped = false
    for ch in inner {
      if escaped {
        current.append(ch)
        escaped = false
        continue
      }
      if inDouble {
        if ch == "\\" { escaped = true }
        if ch == "\"" { inDouble = false }
        current.append(ch)
      } else if inSingle {
        if ch == "'" { inSingle = false }
        current.append(ch)
      } else if ch == "\"" {
        inDouble = true
        current.append(ch)
      } else if ch == "'" {
        inSingle = true
        current.append(ch)
      } else if ch == "," {
        let trimmed = current.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { items.append(trimmed) }
        current = ""
      } else {
        current.append(ch)
      }
    }
    let trimmed = current.trimmingCharacters(in: .whitespaces)
    if !trimmed.isEmpty { items.append(trimmed) }
    return items
  }
}
