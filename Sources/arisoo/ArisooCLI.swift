import ArisooCore
import ArisooEngine
import ArisooMCP
import ArisooOrchestrator
import ArisooPolyglot
import ArisooSQL
import ArisooWeb
import Darwin
import Foundation

@main
struct ArisooCLI {
  static func main() async {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let command = args.first else {
      printUsage()
      return
    }
    let rest = Array(args.dropFirst())
    do {
      switch command {
      case "version", "--version", "-v":
        print("arisoo \(ArisooVersion.current)")
      case "help", "--help", "-h":
        printUsage()
      case "init":
        try runInit(args: rest)
      case "migrate-sqlmesh":
        try runMigrateSQLMesh(args: rest)
      case "sql":
        try await runSQL(args: rest)
      case "run":
        try await runJobs(args: rest)
      case "mcp":
        try await MCPCommand.run(args: rest)
      case "plugin":
        try await PluginCommand.run(args: rest)
      case "ui":
        try await runUI(args: rest)
      case "daemon":
        try await runDaemon(args: rest)
      case "maintenance":
        try await runMaintenance(args: rest)
      case "tenant":
        try await runTenant(args: rest)
      case "doctor":
        try await runDoctor(args: rest)
      case "icloud-sync":
        try runICloudSync(args: rest)
      case "doc-extract":
        guard let file = rest.first, !file.hasPrefix("-"), let tenant = flag("--tenant", in: rest),
          let domain = flag("--domain", in: rest)
        else { throw ArisooError.invalidConfig("Provide a document, tenant and domain.") }
        let config = try loadConfig(from: rest)
        guard let scope = config.tenants[tenant],
          scope.domains.isEmpty || scope.domains.contains(where: { $0.lowercased() == domain })
        else { throw ArisooError.tenantViolation("Document domain is not authorized.") }
        let url = URL(fileURLWithPath: file)
        let document = try DocumentExtractor.extract(url)
        let engine = try makeEngine(
          config: config, tenant: .tenant(tenant), poolSize: 1, includeFederation: false)
        do {
          try await DocumentEvidence.store(
            document, id: flag("--id", in: rest) ?? url.lastPathComponent, domain: domain,
            tenant: tenant, catalog: scope.catalogAlias, engine: engine)
        } catch {
          await engine.close()
          throw error
        }
        await engine.close()
        print("Stored \(document.chunks.count) evidence chunks.")
      case "connectors":
        try await ConnectorsCommand.run(args: rest)
      case "wiki":
        try await WikiCommand.run(args: rest)
      case "mlx":
        try await MLXCommand.run(args: rest)
      case "secrets":
        try runSecrets(args: rest)
      case "semantic":
        guard rest.first == "sync-metabase", let url = flag("--url", in: rest) else {
          throw ArisooError.invalidConfig("Usage: arisoo semantic sync-metabase --url <url> [--apply] [--config path]")
        }
        let apply = hasFlag("--apply", in: rest)
        let report = try await MetabaseGlossary.sync(
          config: loadConfig(from: rest),
          baseURL: url,
          apply: apply
        )
        print(try report.jsonString(prettyPrinted: true))
      case "oura":
        guard rest.first == "auth", let tenant = flag("--tenant", in: rest),
          let port = UInt16(flag("--port", in: rest) ?? "8765")
        else { throw ArisooError.invalidConfig("Usage: arisoo oura auth --tenant <tenant>") }
        let host = flag("--host", in: rest) ?? "127.0.0.1"
        guard host == "127.0.0.1" || host == "localhost" else {
          throw ArisooError.invalidConfig("Oura callback --host must be '127.0.0.1' or 'localhost'.")
        }
        let callback = OuraAuthorization(
          host: host, port: port, path: flag("--path", in: rest) ?? "/oura-callback")
        try await callback.authorize(config: loadConfig(from: rest), tenant: tenant)
      case "backup":
        try await runBackup(args: rest)
      case "deploy":
        try runDeploy(args: rest)
      default:
        fputs("Unknown command '\(command)'. Run 'arisoo help'.\n", stderr)
        exit(2)
      }
    } catch {
      fputs("Error: \(error.localizedDescription)\n", stderr)
      exit(1)
    }
  }

  private static func printUsage() {
    print("""
      arisoo \(ArisooVersion.current) — Native Swift 6.4 Data Lakehouse Engine

      Usage:
        arisoo init [dir]
        arisoo run <job-id|--all> [--config path]
        arisoo sql <plan|apply|audit|drift|freshness|lineage|query> [--config path] [--tenant id] [--schemas a,b] [sql|model]
        arisoo mcp [--stdio | --http host:port] [--profile name] [--config path] [--tenant id] [--mode readonly|author] [--allow-shared-write]
        arisoo plugin <install|status|uninstall> [--harness agy|claude|codex|pi|openbot|all] [--profile name] [--config path] [--dry-run] [--json]
        arisoo ui [--bind host:port] [--config path]
        arisoo daemon [--config path]
        arisoo maintenance [--delete-threshold 0.25] [--expire-days 2] [--config path]
        arisoo doc-extract <file> --tenant <tenant> --domain <domain> [--id id] [--config path]
        arisoo semantic sync-metabase --url <url> [--apply] [--config path]
        arisoo connectors <list|status|agents|routines> [--connector id] [--agent id] [--json] [--config path]
        arisoo wiki <build|lint|search> [--tenant id] [--query q] [--limit n] [--json] [--config path]
        arisoo mlx <status|health|unload|bench> [--url URL] [--model name] [--prompt text] [--max-tokens n] [--json] [--config path]
        arisoo secrets <get <name>|list> [--namespace ns] [--json] [--config path]
        arisoo oura auth --tenant <tenant> [--host 127.0.0.1|localhost] [--port 8765] [--path /oura-callback] [--config path]
        arisoo backup [--dest dir] [--pg-container name | --pg-dsn dsn] [--volume-uuid uuid] [--config path]
        arisoo tenant <list|verify|init|bootstrap> [--config path]
        arisoo deploy <status|generate> [--runtime native|apple-container|docker|orbstack] [--out dir] [--config path]
        arisoo doctor [--config path]
        arisoo icloud-sync --from <src> --to <dst> [--include <glob>] [--exclude <dir>] [--timeout <sec>]
        arisoo migrate-sqlmesh --from <sqlmesh-dir> --to <output-dir>
      """)
  }

  private static func runICloudSync(args: [String]) throws {
    guard let from = flag("--from", in: args), let to = flag("--to", in: args) else {
      throw ArisooError.invalidConfig("Usage: arisoo icloud-sync --from <src> --to <dst> [--include <glob>] [--exclude <dir>] [--timeout <sec>]")
    }
    var includes: [String] = []
    var excludes: [String] = []
    var i = 0
    while i < args.count {
      if args[i] == "--include", i + 1 < args.count {
        includes.append(args[i + 1])
        i += 2
        continue
      }
      if args[i] == "--exclude", i + 1 < args.count {
        excludes.append(args[i + 1])
        i += 2
        continue
      }
      i += 1
    }
    let timeout = flag("--timeout", in: args).flatMap(Double.init) ?? 45
    let report = try ICloudSync.sync(
      .init(
        from: from,
        to: to,
        includeGlobs: includes,
        excludeDirs: excludes,
        hydrateTimeoutSeconds: timeout
      )
    )
    print(
      "icloud-sync ok: \(report.copied) files copied "
        + "(hydrated=\(report.hydrated), skipped=\(report.skipped))"
    )
    for rel in report.copiedRelativePaths {
      print("  \(rel)")
    }
  }

  static func flag(_ name: String, in args: [String]) -> String? {
    guard let idx = args.firstIndex(of: name), idx + 1 < args.count else { return nil }
    return args[idx + 1]
  }

  static func hasFlag(_ name: String, in args: [String]) -> Bool {
    args.contains(name)
  }

  static func defaultConfigPath(
    from args: [String],
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> String {
    flag("--config", in: args)
      ?? environment["ARISOO_CONFIG"].flatMap { $0.isEmpty ? nil : $0 }
      ?? "arisoo.toml"
  }

  static func loadConfig(from args: [String]) throws -> ArisooConfig {
    try ArisooConfig.load(from: defaultConfigPath(from: args))
  }

  /// Implements `arisoo secrets <get <name>|list>` cleanly (values only on `get`, never on `list`).
  static func runSecrets(args: [String]) throws {
    guard let sub = args.first else {
      throw ArisooError.invalidConfig(
        "Usage: arisoo secrets <get <name>|list> [--namespace ns] [--json] [--config path]"
      )
    }
    let rest = Array(args.dropFirst())
    let config = try loadConfig(from: rest)
    let namespace = flag("--namespace", in: rest)
    let asJSON = hasFlag("--json", in: rest)

    switch sub {
    case "get":
      var skipNext = false
      var positional: String?
      for arg in rest {
        if skipNext { skipNext = false; continue }
        if arg == "--config" || arg == "--namespace" { skipNext = true; continue }
        if arg.hasPrefix("-") { continue }
        positional = arg
        break
      }
      guard let name = positional, !name.isEmpty else {
        throw ArisooError.invalidConfig(
          "Usage: arisoo secrets get <name> [--namespace ns] [--config path]"
        )
      }
      let value: String?
      if let namespace, !namespace.isEmpty {
        value = try config.makeKeychainProvider().secret(named: name, namespace: namespace)
      } else {
        value = try config.makeSecretProvider().secret(named: name)
      }
      guard let value, !value.isEmpty else {
        throw ArisooError.secretNotFound(name)
      }
      print(value)

    case "list":
      let all = try config.makeKeychainProvider().listSecretDescriptorsThrowing()
      let filtered = namespace.map { ns in all.filter { $0.namespace == ns } } ?? all
      if asJSON {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(filtered), as: UTF8.self))
      } else {
        for item in filtered {
          print("\(item.namespace)/\(item.name)")
        }
      }

    default:
      throw ArisooError.invalidConfig(
        "Unknown secrets subcommand '\(sub)'. Use: get, list."
      )
    }
  }

  static func makeReadWriteEngine(
    for config: ArisooConfig,
    tenant: TenantScope = .shared,
    includeFederation: Bool = true
  ) throws -> ArisooEngine {
    try makeEngine(
      config: config,
      tenant: tenant,
      readOnly: false,
      poolSize: 1,
      includeFederation: includeFederation
    )
  }

  static func makeReadOnlyEngine(
    for config: ArisooConfig,
    tenant: TenantScope = .shared,
    includeFederation: Bool = false
  ) throws -> ArisooEngine {
    try makeEngine(
      config: config,
      tenant: tenant,
      readOnly: true,
      poolSize: 1,
      includeFederation: includeFederation
    )
  }

  private static func makeEngine(
    config: ArisooConfig,
    tenant: TenantScope = .shared,
    readOnly: Bool = false,
    sandbox: Bool = false,
    poolSize: Int = 2,
    includeFederation: Bool = true
  ) throws -> ArisooEngine {
    let secrets = config.makeSecretProvider()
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
      var resolvedTenant = tenantCfg
      let tenantDataPath = config.resolvedPath(tenantCfg.dataPath)
      resolvedTenant = TenantConfig(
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
        readOnly: readOnly
      )
      allowedPaths.append(tenantDataPath)
    } else {
      attachStatements += try DuckLakeManager.attachStatements(
        for: lake,
        secretProvider: secrets,
        readOnly: readOnly
      )
    }

    if includeFederation, !config.sources.isEmpty {
      attachStatements += try DuckLakeManager.federationAttachStatements(
        for: config.sources,
        secretProvider: secrets
      )
    }

    return try ArisooEngine(
      config: EngineConfig(
        threads: 2,
        memoryLimit: "1GB",
        poolSize: poolSize,
        attachStatements: attachStatements,
        sandboxExternalAccess: sandbox,
        allowedPaths: allowedPaths
      )
    )
  }

  private static func runInit(args: [String]) throws {
    let dir = args.first { !$0.hasPrefix("-") } ?? "."
    let root = URL(fileURLWithPath: dir, isDirectory: true).standardizedFileURL
    let fm = FileManager.default
    for sub in ["models/raw", "models/mart", "audits", "data", ".arisoo"] {
      try fm.createDirectory(at: root.appendingPathComponent(sub), withIntermediateDirectories: true)
    }
    let tomlPath = root.appendingPathComponent("arisoo.toml")
    if !fm.fileExists(atPath: tomlPath.path) {
      let toml = """
        project_name = "\(root.lastPathComponent)"

        [lake]
        alias = "lake"
        catalog_dsn = "./.arisoo/catalog.ducklake"
        data_path = "./data"
        inlining_row_limit = 2000
        timezone = "UTC"
        models_dir = "./models"
        audits_dir = "./audits"
        state_dir = "./.arisoo"

        [pools]
        fast = 4
        io = 3
        heavy = 1
        backup = 1

        [mcp]
        host = "127.0.0.1"
        port = 8781

        [web]
        host = "127.0.0.1"
        port = 8780
        """
      try (toml + "\n").write(to: tomlPath, atomically: true, encoding: .utf8)
    }
    let sampleModel = root.appendingPathComponent("models/mart/hello_arisoo.sql")
    if !fm.fileExists(atPath: sampleModel.path) {
      try """
        -- @model(
        --   name: "mart.hello_arisoo",
        --   kind: view,
        --   scope: shared,
        --   doc: "Smoke-test view verifying Arisoo and DuckDB version."
        -- )
        SELECT version() AS duckdb_version, current_timestamp AS checked_at
        """.write(to: sampleModel, atomically: true, encoding: .utf8)
    }
    print("Initialized Arisoo lakehouse at \(root.path)")
    print("Next steps:")
    print("  cd \(root.path)")
    print("  arisoo sql apply")
    print("  arisoo ui")
    print("  arisoo mcp --stdio")
  }

  private static func runMigrateSQLMesh(args: [String]) throws {
    guard let fromDir = flag("--from", in: args), let toDir = flag("--to", in: args) else {
      throw ArisooError.invalidConfig("Usage: arisoo migrate-sqlmesh --from <dir> --to <dir>")
    }
    let report = try SQLMeshImporter.importDirectory(from: fromDir, to: toDir)
    print(
      "Migrated \(report.modelsImported) models and \(report.auditsImported) audits to \(report.outputDirectory)"
    )
  }

  private static func runSQL(args: [String]) async throws {
    guard let sub = args.first else {
      throw ArisooError.invalidConfig("Usage: arisoo sql <plan|apply|audit|freshness|lineage|query>")
    }
    let rest = Array(args.dropFirst())
    let config = try loadConfig(from: rest)
    let models = try SQLModelParser.loadModels(from: config.resolvedPath(config.lake.modelsDirectory))
    let audits = try SQLModelParser.loadAudits(from: config.resolvedPath(config.lake.auditsDirectory))

    let rawTenant = flag("--tenant", in: rest) ?? "shared"
    let tenant = try TenantScope(raw: rawTenant)
    let catalogAlias: String
    if case .tenant(let id) = tenant {
      guard let tenantCfg = config.tenants[id] else {
        throw ArisooError.tenantViolation("Unknown tenant '\(id)'.")
      }
      catalogAlias = tenantCfg.catalogAlias
    } else {
      catalogAlias = config.lake.alias
    }
    let scopedModels = models.filter { $0.scope == tenant }

    switch sub {
    case "plan":
      let engine = try makeEngine(config: config, tenant: tenant, readOnly: true, poolSize: 1)
      let lines = try await ModelRunner.plan(models: scopedModels, executor: engine)
      for line in lines { print(line) }
      await engine.close()
    case "apply":
      let engine = try makeEngine(config: config, tenant: tenant, readOnly: false, poolSize: 1)
      let only = flag("--only", in: rest).map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
      let onlySchemas = flag("--schemas", in: rest).map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
      let enabledDomains: Set<String>?
      if case .tenant(let tid) = tenant, let doms = config.tenants[tid]?.domains, !doms.isEmpty {
        enabledDomains = Set(doms.map { $0.lowercased() })
      } else {
        enabledDomains = nil
      }
      let outcomes = try await ModelRunner.apply(
        models: models,
        audits: audits,
        executor: engine,
        catalogPrefix: catalogAlias,
        startDS: flag("--start-ds", in: rest),
        endDS: flag("--end-ds", in: rest),
        onlyModels: only,
        onlySchemas: onlySchemas,
        onlyScope: tenant,
        enabledDomains: enabledDomains
      )
      var failedAudits = 0
      for outcome in outcomes {
        let auditFail = outcome.auditResults.filter(\.isBlockingFailure).count
        failedAudits += auditFail
        let warns = outcome.auditResults.filter { !$0.passed && $0.severity == .warn }.count
        let mark = auditFail == 0 ? (warns == 0 ? "OK" : "WARN(\(warns))") : "AUDIT_FAIL(\(auditFail))"
        print("\(outcome.status)\t\(mark)\t\(outcome.model)\t\(String(format: "%.1fms", outcome.elapsedMs))")
      }
      print("Applied \(outcomes.count) models (scope=\(rawTenant), catalog=\(catalogAlias)), failed audits: \(failedAudits)")
      await engine.close()
      if failedAudits > 0 { exit(1) }
    case "audit":
      let enabledDomains: Set<String>?
      if case .tenant(let tid) = tenant, let doms = config.tenants[tid]?.domains, !doms.isEmpty {
        enabledDomains = Set(doms.map { $0.lowercased() })
      } else {
        enabledDomains = nil
      }
      let scopedAudits = LakeDriftChecker.auditsForScope(
        audits,
        models: models,
        scope: tenant,
        enabledDomains: enabledDomains
      )
      let engine = try makeEngine(config: config, tenant: tenant, readOnly: true, poolSize: 1)
      var failed = 0
      do {
        for audit in scopedAudits {
          let sql = audit.sqlBody.replacingOccurrences(
            of: "{{this_model}}",
            with: audit.modelName ?? ""
          )
          let compiled = try ArisooSQLCompiler.compile(sql, catalogPrefix: catalogAlias)
          try SQLReadOnlyGuard.validate(compiled.sql)
          let table = try await engine.query(
            compiled.sql,
            budget: QueryBudget(maxRows: 10, maxBytes: 8192, timeoutSeconds: 60)
          )
          if table.returnedRows == 0 {
            print("PASS\t\(audit.name)")
          } else if audit.severity == .warn {
            print("WARN\t\(audit.name)\trows=\(table.returnedRows)")
          } else {
            failed += 1
            print("FAIL\t\(audit.name)\trows=\(table.returnedRows)")
          }
        }
        await engine.close()
      } catch {
        await engine.close()
        throw error
      }
      if failed > 0 { exit(1) }
    case "drift":
      let parseCSV: (String?) -> Set<String> = { raw in
        guard let raw, !raw.isEmpty else { return [] }
        return Set(
          raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        )
      }
      let strictSchemas = parseCSV(flag("--strict-schemas", in: rest))
      let tenantStrictSchemas = parseCSV(flag("--tenant-strict-schemas", in: rest))
      let ignoredObjects = parseCSV(flag("--ignore-objects", in: rest))
      let includeTenants = !hasFlag("--no-tenants", in: rest)
      var reports: [CatalogDriftReport] = []

      let sharedEngine = try makeEngine(config: config, tenant: .shared, readOnly: true, poolSize: 1, includeFederation: false)
      let sharedExpected = LakeDriftChecker.expectedModels(allModels: models, scope: .shared)
      reports.append(
        try await LakeDriftChecker.checkCatalog(
          alias: config.lake.alias,
          expectedModels: sharedExpected,
          executor: sharedEngine,
          strictSchemas: strictSchemas,
          ignoredObjects: ignoredObjects
        )
      )
      await sharedEngine.close()

      if includeTenants, !hasFlag("--tenant", in: rest) {
        for id in config.tenants.keys.sorted() {
          guard let tenantCfg = config.tenants[id] else { continue }
          let enabledDomains = tenantCfg.domains.isEmpty ? nil : Set(tenantCfg.domains.map { $0.lowercased() })
          let expected = LakeDriftChecker.expectedModels(
            allModels: models,
            scope: .tenant(id),
            enabledDomains: enabledDomains
          )
          let tenantEngine = try makeEngine(config: config, tenant: .tenant(id), readOnly: true, poolSize: 1, includeFederation: false)
          reports.append(
            try await LakeDriftChecker.checkCatalog(
              alias: tenantCfg.catalogAlias,
              expectedModels: expected,
              executor: tenantEngine,
              strictSchemas: tenantStrictSchemas,
              ignoredObjects: ignoredObjects
            )
          )
          await tenantEngine.close()
        }
      }

      let driftReport = LakeDriftReport(catalogs: reports)
      print(driftReport.compactSummary(maxLength: 2000))
      if !driftReport.isClean { exit(1) }
    case "freshness":
      let engine = try makeEngine(config: config, tenant: tenant, readOnly: true, poolSize: 1)
      let statuses = try await FreshnessChecker.check(models: scopedModels, executor: engine)
      for s in statuses {
        print("\(s.isStale ? "STALE" : "FRESH")\t\(s.model)\t\(s.latestTimestamp ?? "n/a")")
      }
      await engine.close()
    case "lineage":
      guard let model = rest.first(where: { !$0.hasPrefix("-") && $0 != flag("--config", in: rest) && $0 != flag("--tenant", in: rest) }) else {
        throw ArisooError.invalidConfig("Usage: arisoo sql lineage <model-name>")
      }
      let graph = try LineageGraph(models: scopedModels)
      print(try JSONValue.from(graph.lineage(for: model, direction: .both)).jsonString(prettyPrinted: true))
    case "query":
      guard let sql = rest.first(where: { !$0.hasPrefix("-") && $0 != flag("--config", in: rest) && $0 != flag("--tenant", in: rest) }) else {
        throw ArisooError.invalidConfig("Usage: arisoo sql query \"SELECT ...\"")
      }
      let engine = try makeEngine(config: config, tenant: tenant, readOnly: true, poolSize: 1)
      let table = try await engine.query(sql, budget: QueryBudget.clampedMCP(maxRows: 200, maxBytes: 65_536))
      print(try CompactFormatter.format(table, as: .tsv, maxBytes: 65_536))
      await engine.close()
    default:
      throw ArisooError.invalidConfig("Unknown sql subcommand '\(sub)'.")
    }
  }

  private static func runJobs(args: [String]) async throws {
    guard let target = args.first(where: { !$0.hasPrefix("-") }) else {
      throw ArisooError.invalidConfig("Usage: arisoo run <job-id|--all> [--config path]")
    }
    let config = try loadConfig(from: args)
    let stateDir = config.resolvedPath(config.lake.stateDirectory)
    try FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
    let scheduler = try makeScheduler(config: config)
    if target == "--all" || hasFlag("--all", in: args) {
      let runs = await scheduler.triggerAll()
      for run in runs {
        print("\(run.status.rawValue)\t\(run.jobID)\t\(String(format: "%.0fms", run.durationMs ?? 0))")
      }
      if runs.contains(where: { $0.status == .failed || $0.status == .timedOut }) { exit(1) }
    } else {
      let run = try await scheduler.trigger(jobID: target, trigger: "cli")
      print("\(run.status.rawValue)\t\(run.jobID)\t\(run.summary ?? run.errorDetail ?? "")")
      if run.status == .failed || run.status == .timedOut { exit(1) }
    }
  }

  private static func runUI(args: [String]) async throws {
    let config = try loadConfig(from: args)
    var host = config.webHost
    var port = UInt16(config.webPort)
    if let bind = flag("--bind", in: args) {
      let parts = bind.split(separator: ":", maxSplits: 1).map(String.init)
      if parts.count == 2 {
        host = parts[0]
        port = UInt16(parts[1]) ?? port
      }
    }
    let engine = try makeEngine(config: config, readOnly: true, sandbox: true, poolSize: 2)
    let backend = LiveWebBackend(config: config, executor: engine, scheduler: nil)
    let server = ArisooWebServer(
      backend: backend,
      bindAddress: host,
      port: port,
      allowedHosts: config.webAllowedHosts,
      allowNonLoopback: config.webAllowNonLoopback
    )
    let bound = try server.start()
    Task { await backend.memoryStore?.warmCaches() }
    print("Arisoo UI listening on http://\(host):\(bound)")
    try await Task.sleep(for: .seconds(365 * 86_400))
  }

  private static func runDaemon(args: [String]) async throws {
    let config = try loadConfig(from: args)
    let scheduler = try makeScheduler(config: config)
    let uiEngine = try makeEngine(config: config, readOnly: true, sandbox: true, poolSize: 2)
    let webBackend = LiveWebBackend(config: config, executor: uiEngine, scheduler: scheduler)
    let webServer = ArisooWebServer(
      backend: webBackend,
      bindAddress: config.webHost,
      port: UInt16(config.webPort),
      allowedHosts: config.webAllowedHosts,
      allowNonLoopback: config.webAllowNonLoopback
    )
    let reconciled = try await scheduler.reconcileOrphanedRuns()
    if reconciled > 0 {
      print("Reconciled \(reconciled) orphaned running job(s) from prior process.")
    }
    let bound = try webServer.start()
    Task { await webBackend.memoryStore?.warmCaches() }
    await scheduler.start()
    print("Arisoo daemon started (project=\(config.projectName), ui=http://\(config.webHost):\(bound))")
    await waitForShutdownSignal()
    webServer.stop()
    await scheduler.stop()
    await uiEngine.close()
  }

  private static func waitForShutdownSignal() async {
    let queue = DispatchQueue(label: "arisoo.signal-handler")
    Darwin.signal(SIGTERM, SIG_IGN)
    Darwin.signal(SIGINT, SIG_IGN)
    let stream = AsyncStream<Void> { continuation in
      let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: queue)
      let intSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: queue)
      let finish: @Sendable () -> Void = {
        termSource.cancel()
        intSource.cancel()
        continuation.finish()
      }
      termSource.setEventHandler(handler: finish)
      intSource.setEventHandler(handler: finish)
      continuation.onTermination = { _ in
        termSource.cancel()
        intSource.cancel()
      }
      termSource.resume()
      intSource.resume()
    }
    for await _ in stream {}
  }

  private static func runMaintenance(args: [String]) async throws {
    let config = try loadConfig(from: args)
    let threshold = flag("--delete-threshold", in: args).flatMap(Double.init) ?? 0.25
    let expireDays = flag("--expire-days", in: args).flatMap(Int.init) ?? 2
    let engine = try makeEngine(config: config, readOnly: false, poolSize: 1, includeFederation: false)
    let report = try await DuckLakeManager.runMaintenance(
      engine: engine,
      alias: config.lake.alias,
      deleteThreshold: threshold,
      expireDays: expireDays
    )
    print("Maintenance completed for '\(report.alias)': \(report.completedSteps.map(\.rawValue).joined(separator: ", "))")
    await engine.close()
  }

  static func runBackup(args: [String]) async throws {
    let config = try loadConfig(from: args)
    let destRoot = flag("--dest", in: args)
      ?? config.lake.backupDirectory
      ?? URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
      .appendingPathComponent("backups").path
    let pgContainer = flag("--pg-container", in: args)
      ?? ProcessInfo.processInfo.environment["ARISOO_PG_CONTAINER"]
    let pgDSN = flag("--pg-dsn", in: args) ?? config.lake.catalogDSN
    let isPostgres = pgDSN.hasPrefix("postgres:") || pgDSN.hasPrefix("ducklake:postgres:")

    let fm = FileManager.default
    let rootURL = URL(fileURLWithPath: config.resolvedPath(destRoot), isDirectory: true)
      .resolvingSymlinksInPath()
    let source = URL(fileURLWithPath: config.resolvedPath(config.lake.dataPath), isDirectory: true)
      .resolvingSymlinksInPath()
    let srcData = source.path
    guard rootURL.path != srcData, !rootURL.path.hasPrefix(srcData + "/") else {
      throw ArisooError.invalidConfig("Backup destination must be outside the source data directory.")
    }
    let components = rootURL.pathComponents
    if components.count >= 3, components[1] == "Volumes" {
      let mount = URL(fileURLWithPath: "/Volumes").appending(path: components[2], directoryHint: .isDirectory)
      guard let actualRoot = try? mount.resourceValues(forKeys: [.volumeURLKey]).volume,
        actualRoot.resolvingSymlinksInPath().path == mount.resolvingSymlinksInPath().path
      else { throw ArisooError.invalidData("Backup target volume is not mounted.") }
    }
    try fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
    func volumeID(_ url: URL) throws -> String {
      guard let uuid = try url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString else {
        throw ArisooError.invalidData("Backup target has no volume UUID.")
      }
      return uuid.lowercased()
    }
    let targetVolume = try volumeID(rootURL)
    if let expected = flag("--volume-uuid", in: args), expected.lowercased() != targetVolume {
      throw ArisooError.invalidData("Backup target volume UUID does not match.")
    }

    let previousData = (try? fm.contentsOfDirectory(
      at: rootURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
    ))?
      .filter { candidate in
        let marker = candidate.appending(path: ".complete")
        guard let data = try? Data(contentsOf: marker),
          let completed = try? JSONValue.parse(data: data)
        else { return false }
        let directory = candidate.appending(path: "data")
        return completed.objectValue?["volume_uuid"]?.stringValue == targetVolume
          && (try? volumeID(directory)) == targetVolume
      }
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
      .last?.appendingPathComponent("data").path

    let stamp = ISO8601DateFormatter().string(from: .now)
      .replacingOccurrences(of: ":", with: "")
      .replacingOccurrences(of: "-", with: "")
    let dest = rootURL.appendingPathComponent(stamp + "-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: dest, withIntermediateDirectories: false)
    guard try volumeID(dest) == targetVolume else {
      throw ArisooError.invalidData("Backup target volume changed.")
    }

    guard config.lake.engine == .ducklake else {
      throw ArisooError.invalidConfig("Backup requires a DuckLake catalog.")
    }
    let secrets = config.makeSecretProvider()
    let pgPassword = isPostgres
      ? try config.lake.passwordSecret.flatMap { try secrets.secret(named: $0) }
        ?? (try? secrets.secret(named: "PGPASSWORD"))
      : nil
    let pgConn = PostgresCLI.Connection.parse(dsn: pgDSN, container: pgContainer)
    let quote = ArisooEngine.sqlSingleQuoted
    let identifier = ArisooEngine.sqlIdentifier
    let catalogCopy = dest.appending(path: "catalog.ducklake")
    let liveEngine = try makeEngine(
      config: config, readOnly: false, poolSize: 1, includeFederation: false)
    let snap: Int64
    do {
      try await liveEngine.execute("CALL ducklake_flush_inlined_data(\(quote(config.lake.alias)))")
      let table = try await liveEngine.query(
        "SELECT max(snapshot_id) FROM ducklake_snapshots(\(quote(config.lake.alias)))",
        budget: QueryBudget(maxRows: 1, maxBytes: 128, timeoutSeconds: 15))
      guard case .int64(let snapshot) = table.rows.first?.first else {
        throw ArisooError.invalidData("The live catalog has no snapshot ID.")
      }
      snap = snapshot
      if !isPostgres {
        let metadata = identifier("__ducklake_metadata_" + config.lake.alias)
        try await liveEngine.execute("""
          ATTACH \(quote(catalogCopy.path)) AS backup_catalog;
          COPY FROM DATABASE \(metadata) TO backup_catalog;
          DETACH backup_catalog;
          """)
      }
    } catch {
      await liveEngine.close()
      throw error
    }
    await liveEngine.close()
    let dumpURL = dest.appending(path: "catalog.dump")
    if isPostgres {
      var dumpArgs = ["-Fc", "-U", pgConn.user, "-d", pgConn.dbname]
      if pgConn.container == nil {
        dumpArgs = ["-h", pgConn.host, "-p", pgConn.port] + dumpArgs
      }
      let dumpRes = try PostgresCLI.run(
        tool: "pg_dump",
        args: dumpArgs,
        conn: pgConn,
        password: pgPassword,
        stdoutToFile: dumpURL
      )
      guard dumpRes.exitCode == 0 else {
        throw ArisooError.executionFailed("pg_dump failed (rc=\(dumpRes.exitCode)): \(dumpRes.stderr.prefix(300))")
      }
      print("Dumped PostgreSQL catalog to \(dumpURL.path)")
    }

    let dstData = dest.appendingPathComponent("data").path
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/rsync")
    var rsyncArgs = ["-a", "--no-links", "--checksum"]
    if let previousData {
      rsyncArgs += ["--link-dest", previousData]
    }
    rsyncArgs += [srcData + "/", dstData + "/"]
    proc.arguments = rsyncArgs
    try proc.run()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else {
      throw ArisooError.executionFailed("rsync backup failed with exit code \(proc.terminationStatus).")
    }
    print("Backed up Parquet data to \(dstData)")

    var restoreStatements = [
      "LOAD ducklake",
      "ATTACH \(quote("ducklake:" + catalogCopy.path)) AS restored "
        + "(READ_ONLY, DATA_PATH \(quote(dstData + "/")), OVERRIDE_DATA_PATH true)",
    ]
    var restoreDatabase: String?
    defer {
      if let restoreDatabase {
        _ = try? PostgresCLI.queryScalar(
          "DROP DATABASE IF EXISTS \(restoreDatabase) WITH (FORCE);",
          conn: pgConn, password: pgPassword, dbnameOverride: "postgres")
      }
    }
    if isPostgres {
      let tempDB = "arisoo_verify_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
      _ = try PostgresCLI.queryScalar(
        "CREATE DATABASE \(tempDB);", conn: pgConn, password: pgPassword, dbnameOverride: "postgres"
      )
      restoreDatabase = tempDB
      var restoreArgs = ["--no-owner", "--no-privileges", "-U", pgConn.user, "-d", tempDB]
      if pgConn.container == nil {
        restoreArgs = ["-h", pgConn.host, "-p", pgConn.port] + restoreArgs
      }
      let restoreRes = try PostgresCLI.run(
        tool: "pg_restore", args: restoreArgs, conn: pgConn, password: pgPassword, stdinFile: dumpURL
      )
      guard restoreRes.exitCode == 0 else {
        throw ArisooError.executionFailed("pg_restore failed (rc=\(restoreRes.exitCode)): \(restoreRes.stderr.prefix(300))")
      }
      let quotedCopy = ArisooEngine.sqlSingleQuoted(dstData + "/")
      _ = try PostgresCLI.queryScalar(
        "UPDATE ducklake_metadata SET value = \(quotedCopy) WHERE key = 'data_path';",
        conn: pgConn, password: pgPassword, dbnameOverride: tempDB
      )

      var restoredLake = config.lake
      restoredLake.alias = "restored"
      restoredLake.catalogDSN = "postgres:dbname=\(tempDB) host=\(pgConn.host) port=\(pgConn.port) user=\(pgConn.user)"
      restoredLake.dataPath = dstData + "/"

      restoreStatements = try DuckLakeManager.attachStatements(
        for: restoredLake, secretProvider: secrets, readOnly: true)
    }

    let sourceEngine = try makeEngine(
      config: config, readOnly: true, poolSize: 1, includeFederation: false)
    let report: BackupVerificationReport
    do {
      let restored = try ArisooEngine(config: EngineConfig(
        threads: 2, memoryLimit: "1GB", poolSize: 1, attachStatements: restoreStatements,
        sandboxExternalAccess: true, allowedPaths: [dstData, catalogCopy.path]))
      do {
        let version = try await restored.query(
          "SELECT max(snapshot_id) FROM ducklake_snapshots('restored')",
          budget: QueryBudget(maxRows: 1, maxBytes: 128, timeoutSeconds: 15))
        guard version.rows.first?.first == .int64(snap) else {
          throw ArisooError.invalidData("Restored catalog snapshot ID differs from the backup.")
        }
        let paths = ["schema", "table", "data_file", "delete_file"].map { suffix in
          """
          SELECT 1 FROM __ducklake_metadata_restored.ducklake_\(suffix)
          WHERE begin_snapshot <= \(snap) AND (end_snapshot IS NULL OR end_snapshot > \(snap))
            AND (path_is_relative IS NOT TRUE OR regexp_matches(path, '(^|/)[.][.](/|$)'))
          """
        }
        let unsafe = try await restored.query(
          paths.joined(separator: " UNION ALL ") + " LIMIT 1",
          budget: QueryBudget(maxRows: 1, maxBytes: 128, timeoutSeconds: 15))
        guard unsafe.returnedRows == 0 else {
          throw ArisooError.invalidData("Restored catalog contains paths outside the backup.")
        }
        report = try await DuckLakeManager.verifyBackupRowHashes(
          liveEngine: sourceEngine, liveAlias: config.lake.alias, restoredEngine: restored,
          restoredAlias: "restored", snapshotVersion: snap)
      } catch {
        await restored.close()
        throw error
      }
      await restored.close()
    } catch {
      await sourceEngine.close()
      throw error
    }
    await sourceEngine.close()
    guard report.matches else {
      let bad = report.tables.filter { !$0.matches }.map { "\($0.schema).\($0.name)" }
      throw ArisooError.executionFailed(
        "Backup hash verification failed at snapshot \(snap): \(bad.joined(separator: ", "))")
    }
    print("Verified \(report.tables.count) table(s) at snapshot \(snap): all row hashes match")

    let verify = Process()
    verify.executableURL = proc.executableURL
    verify.arguments = ["-a", "--no-links", "--checksum", "--dry-run", "--itemize-changes",
      srcData + "/", dstData + "/"]
    let changes = Pipe()
    verify.standardOutput = changes
    try verify.run()
    let diff = changes.fileHandleForReading.readDataToEndOfFile()
    verify.waitUntilExit()
    guard verify.terminationStatus == 0, diff.isEmpty,
      try volumeID(dest) == targetVolume,
      try volumeID(URL(fileURLWithPath: dstData)) == targetVolume
    else { throw ArisooError.invalidData("Backup copy or target volume verification failed.") }
    let marker: JSONValue = .object([
      "verified_at": .string(Date.now.ISO8601Format()), "volume_uuid": .string(targetVolume),
      "snapshot_id": .integer(snap),
    ])
    try AtomicFile.write(marker.encoded(), to: dest.appendingPathComponent(".complete"))
    print("Marked backup complete at \(dest.appendingPathComponent(".complete").path)")
  }

  private static func runTenant(args: [String]) async throws {
    let sub = args.first ?? "list"
    let config = try loadConfig(from: Array(args.dropFirst()))
    switch sub {
    case "list":
      print("shared\t\(config.lake.alias)\t\(config.resolvedPath(config.lake.dataPath))")
      for id in config.tenants.keys.sorted() {
        let t = config.tenants[id]!
        print("\(t.id)\t\(t.catalogAlias)\t\(config.resolvedPath(t.dataPath))")
      }
    case "verify":
      var failures = 0
      for id in config.tenants.keys.sorted() {
        let t = config.tenants[id]!
        let resolved = TenantConfig(
          id: t.id,
          catalogAlias: t.catalogAlias,
          catalogDSN: t.catalogDSN,
          dataPath: config.resolvedPath(t.dataPath),
          expectedMode: t.expectedMode,
          pgUser: t.pgUser,
          passwordSecret: t.passwordSecret,
          ownerUID: t.ownerUID,
          readOnlyForShared: t.readOnlyForShared
        )
        do {
          try resolved.verifyDirectoryPermissions()
          print("OK\t\(id)\t\(resolved.dataPath)")
        } catch {
          failures += 1
          print("FAIL\t\(id)\t\(error.localizedDescription)")
        }
      }
      if failures > 0 { exit(1) }
    case "init":
      for id in config.tenants.keys.sorted() {
        let t = config.tenants[id]!
        let path = config.resolvedPath(t.dataPath)
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try FileManager.default.setAttributes(
          [.posixPermissions: Int(t.expectedMode)],
          ofItemAtPath: path
        )
        print("INIT\t\(id)\t\(path)\tmode=\(String(format: "%04o", t.expectedMode))")
      }
    case "bootstrap":
      let sharedEngine = try makeEngine(config: config, tenant: .shared, readOnly: false, poolSize: 1, includeFederation: false)
      do {
        let sharedIdent = ArisooEngine.sqlIdentifier(config.lake.alias)
        try await sharedEngine.execute("CREATE SCHEMA IF NOT EXISTS \(sharedIdent).\"sandbox\"")
        print("BOOTSTRAP\tshared\t\(config.lake.alias)\tsandbox")
      } catch {
        await sharedEngine.close()
        throw error
      }
      await sharedEngine.close()
      let tenantSchemas = ["raw", "stg", "core", "marts", "sandbox"]
      for id in config.tenants.keys.sorted() {
        let t = config.tenants[id]!
        let engine = try makeEngine(config: config, tenant: .tenant(id), readOnly: false, poolSize: 1, includeFederation: false)
        do {
          let aliasIdent = ArisooEngine.sqlIdentifier(t.catalogAlias)
          for schema in tenantSchemas {
            try await engine.execute("CREATE SCHEMA IF NOT EXISTS \(aliasIdent).\(ArisooEngine.sqlIdentifier(schema))")
          }
          print("BOOTSTRAP\t\(id)\t\(t.catalogAlias)\t\(tenantSchemas.joined(separator: ","))")
        } catch {
          await engine.close()
          throw error
        }
        await engine.close()
      }
    default:
      throw ArisooError.invalidConfig("Unknown tenant subcommand '\(sub)'. Use: list, verify, init, bootstrap.")
    }
  }

  private static func runDeploy(args: [String]) throws {
    let sub = args.first ?? "status"
    switch sub {
    case "status":
      for status in DeployGenerator.detectRuntimes() {
        let state = status.available ? "AVAILABLE" : "MISSING"
        let rec = status.runtime.isRecommendedPrimary ? " [RECOMMENDED]" : ""
        let ver = status.version.map { " (\($0))" } ?? ""
        print("\(status.runtime.rawValue)\t\(state)\(rec)\(ver)")
        for note in status.notes {
          print("  - \(note)")
        }
      }
    case "generate":
      let configPath = defaultConfigPath(from: args)
      let config = try ArisooConfig.load(from: configPath)
      let rawRuntime = flag("--runtime", in: args) ?? DeployRuntime.native.rawValue
      guard let runtime = DeployRuntime(rawValue: rawRuntime) else {
        throw ArisooError.invalidConfig(
          "Unknown runtime '\(rawRuntime)'. Use: native, apple-container, docker, orbstack."
        )
      }
      let outDir = flag("--out", in: args) ?? "./deploy/\(runtime.rawValue)"
      let outURL = URL(fileURLWithPath: outDir, isDirectory: true)
      try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)
      let artifacts = DeployGenerator.generate(
        runtime: runtime,
        config: config,
        configPath: URL(fileURLWithPath: configPath).standardizedFileURL.path,
        memoryLimit: flag("--memory", in: args) ?? "1g",
        cpus: flag("--cpus", in: args).flatMap(Int.init) ?? 2
      )
      for artifact in artifacts {
        let dest = outURL.appendingPathComponent(artifact.fileName)
        try artifact.content.write(to: dest, atomically: true, encoding: .utf8)
        if artifact.executable {
          try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: dest.path
          )
        }
        print("Wrote \(dest.path)")
      }
    default:
      throw ArisooError.invalidConfig("Unknown deploy subcommand '\(sub)'. Use: status, generate.")
    }
  }

  private static func runDoctor(args: [String]) async throws {
    let config = try loadConfig(from: args)
    print("project=\(config.projectName)")
    print("available_memory_mb=\(MemoryHeadroom.availableMemoryMB())")
    let engine = try makeEngine(config: config, readOnly: true, poolSize: 1, includeFederation: false)
    let ver = try await engine.query("SELECT version()", budget: QueryBudget(maxRows: 1, maxBytes: 128, timeoutSeconds: 5))
    print("duckdb_version=\(ver.rows.first?.first?.textRepresentation ?? "unknown")")
    let models = try SQLModelParser.loadModels(from: config.resolvedPath(config.lake.modelsDirectory))
    let audits = try SQLModelParser.loadAudits(from: config.resolvedPath(config.lake.auditsDirectory))
    print("models=\(models.count) audits=\(audits.count) jobs=\(config.jobs.count) tenants=\(config.tenants.count)")
    await engine.close()
  }

  private static func makeScheduler(config: ArisooConfig) throws -> Scheduler {
    let stateDir = config.resolvedPath(config.lake.stateDirectory)
    let secrets = config.makeSecretProvider()
    var poolConcurrency: [PoolName: Int] = [:]
    for pool in PoolName.allCases {
      poolConcurrency[pool] = config.concurrencyLimit(for: pool)
    }
    let engineFactory: @Sendable (Bool) throws -> ArisooEngine = { readOnly in
      try makeEngine(config: config, readOnly: readOnly, poolSize: 1, includeFederation: false)
    }
    let scopedEngineFactory: @Sendable (TenantScope, Bool) throws -> ArisooEngine = { scope, readOnly in
      try makeEngine(config: config, tenant: scope, readOnly: readOnly, poolSize: 1, includeFederation: false)
    }
    let swiftJobs: [any ArisooJob] = [
      MaintenanceJob(
        makeEngine: engineFactory,
        alias: config.lake.alias,
        retention: config.retention
      ),
      DataFreshnessJob(
        makeEngine: engineFactory,
        alias: config.lake.alias,
        sources: config.freshnessSources,
        expectationsTable: config.lake.freshnessExpectationsTable
      ),
      CatalogVacuumJob(
        catalogDSN: config.lake.catalogDSN,
        passwordSecret: config.lake.passwordSecret,
        defaultContainer: ProcessInfo.processInfo.environment["ARISOO_PG_CONTAINER"]
      ),
      OuraSyncJob(config: config, makeEngineForScope: scopedEngineFactory),
      HostMetricsJob(config: config, makeEngine: engineFactory),
      LakeBackupJob(
        config: config,
        configPath: URL(fileURLWithPath: config.baseDirectory)
          .appendingPathComponent("arisoo.toml").path),
      BudgetImportJob(config: config, makeEngine: engineFactory),
      ChangeWatchJob(config: config),
      EventKitSyncJob(config: config, makeEngineForScope: scopedEngineFactory),
      LakeDriftJob(
        config: config,
        makeEngineForScope: scopedEngineFactory
      ),
    ]
    return try Scheduler(
      jobs: config.jobs,
      configDir: config.baseDirectory,
      stateDir: stateDir,
      secrets: secrets,
      swiftJobs: swiftJobs,
      sqlHandler: { spec, context, _ in
        let start = ContinuousClock.now
        let rawTenant = context.params["tenant"] ?? spec.params["tenant"] ?? spec.tenant ?? "shared"
        if let configured = spec.tenant, rawTenant != configured {
          throw ArisooError.tenantViolation("Job target conflicts with its configured tenant.")
        }
        let tenant = try TenantScope(raw: rawTenant)
        let catalogAlias: String
        if case .tenant(let id) = tenant {
          guard let tenantCfg = config.tenants[id] else {
            throw ArisooError.tenantViolation("Unknown tenant '\(id)'.")
          }
          catalogAlias = tenantCfg.catalogAlias
        } else {
          catalogAlias = config.lake.alias
        }
        let engine = try makeEngine(config: config, tenant: tenant, readOnly: false, poolSize: 1)
        defer { Task { await engine.close() } }
        if spec.command == "sql_query", let rawSQL = context.params["sql"] ?? spec.params["sql"] {
          let compiled = try ArisooSQLCompiler.compile(
            rawSQL, params: context.params, catalogPrefix: catalogAlias
          )
          let table = try await engine.query(
            compiled.sql,
            budget: QueryBudget(maxRows: 1000, maxBytes: 262_144, timeoutSeconds: spec.timeoutSeconds)
          )
          let elapsed = start.duration(to: .now)
          let ms = Double(elapsed.components.seconds) * 1000
            + Double(elapsed.components.attoseconds) / 1e15
          return JobExecutionResult(
            ok: true,
            exitCode: 0,
            summary: "sql_query ok (\(table.returnedRows) rows)",
            outputBytes: table.estimatedBytes,
            rowsProcessed: table.returnedRows,
            durationMs: ms
          )
        }
        let models = try SQLModelParser.loadModels(from: config.resolvedPath(config.lake.modelsDirectory))
        let audits = try SQLModelParser.loadAudits(from: config.resolvedPath(config.lake.auditsDirectory))
        let parseCSV: (String?) -> [String]? = { raw in
          guard let raw, !raw.isEmpty else { return nil }
          let items = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
          return items.isEmpty ? nil : items
        }
        let onlyModels = parseCSV(context.params["only_models"] ?? spec.params["only_models"])
        let onlySchemas = parseCSV(context.params["only_schemas"] ?? spec.params["only_schemas"])
        let enabledDomains: Set<String>?
        if case .tenant(let tid) = tenant, let doms = config.tenants[tid]?.domains, !doms.isEmpty {
          enabledDomains = Set(doms.map { $0.lowercased() })
        } else {
          enabledDomains = nil
        }
        let outcomes = try await ModelRunner.apply(
          models: models,
          audits: audits,
          executor: engine,
          catalogPrefix: catalogAlias,
          onlyModels: onlyModels,
          onlySchemas: onlySchemas,
          onlyScope: tenant,
          enabledDomains: enabledDomains
        )
        let failedAudits = outcomes.flatMap(\.auditResults).filter { !$0.passed }.count
        let elapsed = start.duration(to: .now)
        let ms = Double(elapsed.components.seconds) * 1000
          + Double(elapsed.components.attoseconds) / 1e15
        return JobExecutionResult(
          ok: failedAudits == 0,
          exitCode: failedAudits == 0 ? 0 : 1,
          summary: "Applied \(outcomes.count) models [\(rawTenant)] (failed audits: \(failedAudits))",
          errorDetail: failedAudits == 0 ? nil : "\(failedAudits) audit(s) failed",
          outputBytes: 0,
          rowsProcessed: outcomes.count,
          stdoutTail: "",
          stderrTail: "",
          durationMs: ms
        )
      },
      poolConcurrency: poolConcurrency,
      onRunFinished: { record, spec in
        guard spec.kind == .sql || spec.kind == .swift else { return }
        if let id = record.tenant, let alias = config.tenants[id]?.catalogAlias {
          await mirrorJobRunToLake(record: record, catalogAlias: alias) { readOnly in
            try scopedEngineFactory(.tenant(id), readOnly)
          }
        } else if record.tenant == nil {
          await mirrorJobRunToLake(
            record: record, catalogAlias: config.lake.alias, makeEngine: engineFactory)
        }
      },
      catalogProbe: {
        await Task.detached(priority: .utility) {
          do {
            let probeEngine = try makeEngine(
              config: config, readOnly: true, poolSize: 1, includeFederation: false
            )
            defer { Task { await probeEngine.close() } }
            return nil
          } catch {
            return error.localizedDescription
          }
        }.value
      },
      catalogRecoveryIntervalSeconds: 20
    )
  }
}
