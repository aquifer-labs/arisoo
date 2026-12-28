import ArisooCore
import ArisooEngine
import ArisooMCP
import ArisooSQL
import ArisooWeb
import CryptoKit
import Foundation

/// Implements `arisoo wiki build|lint|search` and bridges `WikiVault`, `GovernedIngest`,
/// and read-only `GraphifyBridge` into `LiveMCPBackend` and `LiveWebBackend`.
enum WikiCommand {
  static func vaultURL(for config: ArisooConfig, tenant: String = "shared") throws -> URL {
    let base = URL(fileURLWithPath: config.resolvedPath(config.wiki.vaultPath), isDirectory: true)
    return try WikiVault.vaultURL(baseRoot: base, tenant: tenant)
  }

  static func makeSemanticCatalog(for config: ArisooConfig) throws -> SemanticCatalog? {
    let dir = URL(fileURLWithPath: config.resolvedPath("semantic"), isDirectory: true)
    guard FileManager.default.fileExists(atPath: dir.path) else {
      return nil
    }
    // Fail cleanly on invalid/corrupted semantic manifests rather than wiping managed pages.
    return try SemanticCatalog(directory: dir)
  }

  static func allowedSemanticDomains(for config: ArisooConfig, tenant: String, catalog: SemanticCatalog?) -> [String] {
    guard let catalog else { return [] }
    if tenant == "shared" {
      return Array(Set(catalog.entries.filter { $0.tenant == "shared" }.map(\.domain))).sorted()
    }
    let configured = config.tenants[tenant]?.domains.map { $0.lowercased() } ?? []
    if !configured.isEmpty {
      return Array(Set(configured)).sorted()
    }
    return Array(Set(catalog.entries.filter { $0.tenant == tenant }.map(\.domain))).sorted()
  }

  static func semanticEntriesForVault(
    config: ArisooConfig,
    tenant: String,
    catalog: SemanticCatalog?
  ) -> (domains: [String], entries: [SemanticCatalog.Entry]) {
    guard let catalog else { return ([], []) }
    let domains = allowedSemanticDomains(for: config, tenant: tenant, catalog: catalog)
    var seen = Set<[String]>()
    var out: [SemanticCatalog.Entry] = []
    for domain in domains {
      for entry in catalog.visible(tenant: tenant, domain: domain) {
        if tenant == "shared", entry.tenant != "shared" { continue }
        let key = [entry.tenant, entry.domain, entry.id]
        if seen.insert(key).inserted {
          out.append(entry)
        }
      }
    }
    out.sort { ($0.id, $0.tenant, $0.domain) < ($1.id, $1.tenant, $1.domain) }
    return (domains, out)
  }

  static func configuredEntitiesForVault(
    config: ArisooConfig,
    tenant: String,
    entries: [SemanticCatalog.Entry]
  ) -> [WikiVault.EntityInput] {
    var out: [WikiVault.EntityInput] = []
    var seen = Set<String>()

    func appendEntity(_ entity: WikiVault.EntityInput) {
      guard seen.insert(entity.slug).inserted else { return }
      out.append(entity)
    }

    if tenant == "shared" {
      for id in config.connectors.keys.sorted() {
        guard let conn = config.connectors[id], conn.enabled else { continue }
        let title = conn.displayName ?? conn.id
        appendEntity(WikiVault.EntityInput(
          slug: "connector-\(conn.id.lowercased())",
          title: title,
          summary: "Configured \(conn.kind) connector (read-only: \(!conn.allowMutations)).",
          tags: ["connector", conn.kind.lowercased()]
        ))
      }
      for id in config.tenants.keys.sorted() {
        guard let tc = config.tenants[id] else { continue }
        let doms = tc.domains.sorted().joined(separator: ", ")
        appendEntity(WikiVault.EntityInput(
          slug: "tenant-\(id.lowercased())",
          title: id,
          summary: "Tenant catalog '\(tc.catalogAlias)'\(doms.isEmpty ? "" : " (domains: \(doms))").",
          tags: ["tenant"] + tc.domains.map { $0.lowercased() }
        ))
      }
    } else if let tc = config.tenants[tenant] {
      for domain in tc.domains.sorted() {
        appendEntity(WikiVault.EntityInput(
          slug: "domain-\(domain.lowercased())",
          title: domain,
          summary: "Configured domain '\(domain)' in tenant '\(tenant)' (catalog '\(tc.catalogAlias)').",
          tags: ["domain", domain.lowercased()]
        ))
      }
    }

    for entry in entries {
      let dsList = entry.datasets ?? []
      for ds in dsList {
        let slug = "dataset-\(entry.domain.lowercased())-\(ds.name.lowercased())"
        let desc = ds.description ?? "Ossie dataset '\(ds.name)' from semantic entry '\(entry.id)'."
        let srcName = ds.source.qualifiedTableName
        appendEntity(WikiVault.EntityInput(
          slug: slug,
          title: ds.name,
          summary: desc,
          tags: ["dataset", entry.domain.lowercased()],
          sources: srcName.map { [$0] } ?? []
        ))
      }
    }

    out.sort { $0.slug < $1.slug }
    return out
  }

  static func configuredSourcesForVault(
    config: ArisooConfig,
    tenant: String
  ) -> [WikiVault.SourceInput] {
    guard tenant == "shared" else { return [] }
    var out: [WikiVault.SourceInput] = []
    var seen = Set<String>()

    for src in config.sources {
      let slug = "source-\(src.name.lowercased())"
      guard seen.insert(slug).inserted else { continue }
      out.append(WikiVault.SourceInput(
        slug: slug,
        title: src.name,
        kind: src.kind.rawValue,
        digest: "config:\(src.name):\(src.kind.rawValue)",
        excerpt: "Federated source '\(src.name)' (\(src.kind.rawValue), readOnly=\(src.readOnly)).",
        tags: ["federated", src.kind.rawValue]
      ))
    }

    for spec in config.freshnessSources {
      let clean = spec.source.replacingOccurrences(of: ".", with: "-").lowercased()
      let slug = "freshness-\(clean)"
      guard seen.insert(slug).inserted else { continue }
      let slaText = spec.maxAgeMinutes.map { "\($0)m SLA" } ?? "no SLA"
      out.append(WikiVault.SourceInput(
        slug: slug,
        title: spec.source,
        kind: "freshness_source",
        digest: "freshness:\(spec.source)",
        excerpt: "Observed source '\(spec.source)' (\(slaText)\(spec.job.map { ", job: \($0)" } ?? "")).",
        tags: ["freshness"]
      ))
    }

    out.sort { $0.slug < $1.slug }
    return out
  }

  static func artesianSummariesForVault(
    config: ArisooConfig,
    tenant: String,
    telemetryDir: URL? = nil
  ) -> [WikiVault.ArtesianSummary] {
    guard tenant == "shared" else { return [] }
    var out: [WikiVault.ArtesianSummary] = []

    let resolvedTelemetryDir: URL? = telemetryDir ?? {
      let local = URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
        .appendingPathComponent("telemetry")
      if FileManager.default.fileExists(atPath: local.path) { return local }
      return config.memory != nil ? ArtesianTelemetryReader.defaultDirectory : nil
    }()

    if let dir = resolvedTelemetryDir {
      let savings = ArtesianTelemetryReader.readTokenSavings(in: dir)
      if savings.available {
        let pct = Int((savings.savingsRatio * 100.0).rounded())
        out.append(WikiVault.ArtesianSummary(
          slug: "artesian-token-savings",
          title: "Artesian Token Savings",
          body: "Recorded \(savings.calls) calls, saving \(savings.savedTotal) of \(savings.baselineTotal) tokens (\(pct)%).",
          tags: ["artesian", "telemetry"]
        ))
      }

      let lifecycle = ArtesianTelemetryReader.readLifecycleEvents(
        in: dir,
        redactPrivateDetails: true,
        recentLimit: 5
      )
      if lifecycle.available {
        out.append(WikiVault.ArtesianSummary(
          slug: "artesian-lifecycle",
          title: "Artesian Memory Lifecycle",
          body: "Recorded \(lifecycle.total) lifecycle events across \(lifecycle.byAction.count) action types.",
          tags: ["artesian", "lifecycle"]
        ))
      }
    }

    if let mem = config.memory, !mem.collections.isEmpty {
      let priv = Set(mem.privateCollections)
      let visible = mem.collections.filter { !priv.contains($0) }.sorted()
      if !visible.isEmpty {
        out.append(WikiVault.ArtesianSummary(
          slug: "artesian-collections",
          title: "Configured Memory Collections",
          body: "Shared memory collections: \(visible.joined(separator: ", ")).",
          tags: ["artesian", "memory"]
        ))
      }
    }

    return out
  }

  static func compileVault(config: ArisooConfig, tenant: String = "shared") throws -> WikiVault.CompileReport {
    let url = try vaultURL(for: config, tenant: tenant)
    let vault = try WikiVault(rootURL: url)
    let catalog = try makeSemanticCatalog(for: config)
    let (domains, entries) = semanticEntriesForVault(config: config, tenant: tenant, catalog: catalog)
    let scope = tenant == "shared" ? "shared" : (domains.first ?? tenant)
    let entities = configuredEntitiesForVault(config: config, tenant: tenant, entries: entries)
    let sources = configuredSourcesForVault(config: config, tenant: tenant)
    let artesianSummaries = artesianSummariesForVault(config: config, tenant: tenant)
    let input = WikiVault.CompileInput(
      tenant: tenant,
      scope: scope,
      entities: entities,
      sources: sources,
      semanticCatalog: catalog,
      semanticEntries: entries,
      artesianSummaries: artesianSummaries
    )
    return try vault.compile(input)
  }

  static func listRelativePages(in vaultURL: URL, includeNotes: Bool = true) -> [String] {
    let fm = FileManager.default
    guard fm.fileExists(atPath: vaultURL.path),
      let enumerator = fm.enumerator(
        at: vaultURL,
        includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey],
        options: [.skipsHiddenFiles]
      )
    else { return [] }
    let rootPath = vaultURL.resolvingSymlinksInPath().standardizedFileURL.path
    var pages: [String] = []
    for case let fileURL as URL in enumerator {
      guard let vals = try? fileURL.resourceValues(
        forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
      ) else { continue }
      if vals.isSymbolicLink == true {
        if vals.isDirectory == true { enumerator.skipDescendants() }
        continue
      }
      let path = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
      guard path.hasPrefix(rootPath + "/") else {
        if vals.isDirectory == true { enumerator.skipDescendants() }
        continue
      }
      let relative = String(path.dropFirst(rootPath.count + 1))
      let topDir = relative.split(separator: "/").first.map(String.init)
      if topDir == "tenants" || (!includeNotes && topDir == "notes") {
        if vals.isDirectory == true { enumerator.skipDescendants() }
        continue
      }
      guard vals.isRegularFile == true, fileURL.pathExtension.lowercased() == "md" else { continue }
      pages.append(relative)
    }
    return pages.sorted()
  }

  static func makeGraphifyBridge(for config: ArisooConfig) throws -> GraphifyBridge? {
    guard config.graphify.enabled, let rawPath = config.graphify.graphPath, !rawPath.isEmpty else {
      return nil
    }
    let resolved = URL(fileURLWithPath: config.resolvedPath(rawPath))
    return try GraphifyBridge(graphFileURL: resolved)
  }

  static func run(args: [String]) async throws {
    guard let sub = args.first else {
      throw ArisooError.invalidConfig(
        "Usage: arisoo wiki <build|lint|search> [--tenant id] [--query q] [--limit n] [--json] [--config path]"
      )
    }
    let rest = Array(args.dropFirst())
    let config = try ArisooCLI.loadConfig(from: rest)
    let tenant = ArisooCLI.flag("--tenant", in: rest) ?? "shared"
    guard TenantScope.isValidIdentifier(tenant) else {
      throw ArisooError.tenantViolation("Invalid tenant identifier '\(tenant)'.")
    }
    let asJSON = ArisooCLI.hasFlag("--json", in: rest)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

    switch sub {
    case "build":
      let report = try compileVault(config: config, tenant: tenant)
      if asJSON {
        print(String(decoding: try encoder.encode(report), as: UTF8.self))
      } else {
        print(
          "Built wiki vault at \(report.vaultPath): \(report.pagesWritten) pages "
            + "(entities=\(report.entityCount), concepts=\(report.conceptCount), "
            + "sources=\(report.sourceCount), notes_preserved=\(report.humanNotesPreserved))"
        )
      }

    case "lint":
      let vault = try WikiVault(rootURL: vaultURL(for: config, tenant: tenant))
      let report = try vault.lint()
      if asJSON {
        print(String(decoding: try encoder.encode(report), as: UTF8.self))
      } else {
        print(
          "wiki lint: healthy=\(report.isHealthy) pages=\(report.totalPages) "
            + "broken=\(report.brokenLinks.count) orphans=\(report.orphanPages.count) "
            + "duplicates=\(report.duplicateTitles.count) missing_fm=\(report.missingFrontmatter.count) "
            + "stale=\(report.staleClaims.count) contradictions=\(report.contradictions.count)"
        )
      }
      if !report.isHealthy { exit(1) }

    case "search":
      guard let query = ArisooCLI.flag("--query", in: rest)
        ?? rest.first(where: { !$0.hasPrefix("-") && $0 != ArisooCLI.flag("--config", in: rest) && $0 != ArisooCLI.flag("--tenant", in: rest) })
      else {
        throw ArisooError.invalidConfig("Usage: arisoo wiki search --query <text> [--limit n] [--tenant id]")
      }
      let limit = max(1, min(ArisooCLI.flag("--limit", in: rest).flatMap(Int.init) ?? 20, 100))
      let vault = try WikiVault(rootURL: vaultURL(for: config, tenant: tenant))
      let hits = try vault.search(query: query, limit: limit)
      if asJSON {
        print(String(decoding: try encoder.encode(hits), as: UTF8.self))
      } else if hits.isEmpty {
        print("No wiki pages matched '\(query)'.")
      } else {
        for hit in hits {
          print("\(hit.score)\t\(hit.path)\t\(hit.title)\t\(hit.snippet)")
        }
      }

    default:
      throw ArisooError.invalidConfig(
        "Unknown wiki subcommand '\(sub)'. Use: build, lint, search."
      )
    }
  }
}

extension LiveMCPBackend {
  private func validateTenantDomain(_ domain: String) throws {
    guard tenant != .tenantTemplate else {
      throw ArisooError.tenantViolation("An authorized domain is required.")
    }
    if case .tenant(let tid) = tenant,
      let tenantDomains = config.tenants[tid]?.domains, !tenantDomains.isEmpty,
      !tenantDomains.contains(where: { $0.lowercased() == domain.lowercased() })
    {
      throw ArisooError.tenantViolation("Domain '\(domain)' is outside tenant '\(tid)' scope.")
    }
  }

  private func resolvedProposer(_ explicit: String?) throws -> String {
    guard let trimmed = explicit?.trimmingCharacters(in: .whitespacesAndNewlines),
      !trimmed.isEmpty
    else {
      throw ArisooError.securityViolation(
        "An explicit non-empty authenticated proposer is required for governed ingest."
      )
    }
    return trimmed
  }

  func ingestDocument(arguments: [String: JSONValue]) async throws -> JSONValue {
    try await ingestDocument(arguments: arguments, proposer: nil)
  }

  func ingestDocument(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue {
    let authenticatedProposer = try resolvedProposer(proposer)
    guard let path = arguments["path"]?.stringValue, !path.isEmpty,
      let domain = arguments["domain"]?.stringValue, TenantScope.isValidIdentifier(domain)
    else { throw ArisooError.invalidData("Expected non-empty path and domain.") }
    try validateTenantDomain(domain)
    let phaseRaw = arguments["phase"]?.stringValue ?? "dry_run"
    guard let phase = IngestUpsert.Phase(rawValue: phaseRaw) else {
      throw ArisooError.invalidData(
        "Invalid document ingest phase '\(phaseRaw)'. Expected dry_run, proposed, or verified."
      )
    }
    if phase == .verified {
      throw ArisooError.securityViolation(
        "Document ingest phase 'verified' requires explicit admin approval via arisoo_ingest_approve."
      )
    }
    guard let root = config.wiki.icloudDocsRoot, !root.isEmpty else {
      throw ArisooError.invalidConfig("[wiki] icloud_docs_root must be configured for document ingest.")
    }
    let allowedPrefixes = config.wiki.allowedSubpaths.isEmpty
      ? DocumentIngestService.Config.defaultSubpathPrefixes
      : config.wiki.allowedSubpaths
    let service = DocumentIngestService(
      config: .init(
        allowedRoots: [URL(fileURLWithPath: config.resolvedPath(root))],
        allowedSubpathPrefixes: allowedPrefixes
      )
    )
    guard let engine = executor as? ArisooEngine else {
      throw ArisooError.executionFailed("A DuckDB engine is required for document ingest.")
    }
    let result = try await service.ingest(
      DocumentIngestService.Request(
        path: path,
        tenant: tenant.label,
        domain: domain,
        phase: phase,
        documentID: arguments["document_id"]?.stringValue,
        writeOutbox: phase != .dryRun,
        proposer: authenticatedProposer
      ),
      catalog: catalogAlias,
      engine: engine
    )
    var payload = try JSONValue.from(result).objectValue ?? [:]
    payload["document_digest"] = .string(result.digest)
    if let proposalDigest = result.proposalDigest, !proposalDigest.isEmpty {
      payload["proposal_digest"] = .string(proposalDigest)
    } else if phase == .proposed, let proposalID = result.proposal,
      let stored = try? await IngestUpsert.fetchProposal(
        proposalID: proposalID,
        tenant: tenant.label,
        domain: domain,
        keyPrefix: "doc:",
        catalog: catalogAlias,
        engine: engine
      )
    {
      payload["proposal_digest"] = .string(stored.digest)
    }
    return .object(payload)
  }

  func ingestMedia(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue {
    let authenticatedProposer = try resolvedProposer(proposer)
    guard let path = arguments["path"]?.stringValue, !path.isEmpty,
      let domain = arguments["domain"]?.stringValue, TenantScope.isValidIdentifier(domain),
      let title = arguments["title"]?.stringValue, !title.isEmpty
    else {
      throw ArisooError.invalidData("Expected non-empty path, domain, and title.")
    }
    try validateTenantDomain(domain)
    guard let engine = executor as? ArisooEngine else {
      throw ArisooError.executionFailed("A DuckDB engine is required for media ingest.")
    }

    let wikiParentCAS = URL(fileURLWithPath: config.resolvedPath(config.wiki.vaultPath))
      .deletingLastPathComponent()
      .appendingPathComponent("media-cas").path
    let mediaCasPath: String
    if let configured = config.wiki.mediaCasPath?.trimmingCharacters(in: .whitespacesAndNewlines),
      !configured.isEmpty
    {
      mediaCasPath = config.resolvedPath(configured)
    } else if FileManager.default.fileExists(atPath: "/Volumes/t7_ssd/homelab-storage/dwh/media-cas") {
      mediaCasPath = "/Volumes/t7_ssd/homelab-storage/dwh/media-cas"
    } else {
      mediaCasPath = wikiParentCAS
    }

    var allowedRoots: [String] = config.wiki.mediaSourceRoots.map { config.resolvedPath($0) }
    if let icloud = config.wiki.icloudDocsRoot?.trimmingCharacters(in: .whitespacesAndNewlines),
      !icloud.isEmpty
    {
      allowedRoots.append(config.resolvedPath(icloud))
    }
    allowedRoots.append(mediaCasPath)
    if allowedRoots.isEmpty {
      throw ArisooError.invalidConfig("[wiki] media_source_roots or media_cas_path must be configured.")
    }

    let tags: [String]
    if let arr = arguments["tags"]?.arrayValue {
      tags = arr.compactMap(\.stringValue)
    } else {
      tags = []
    }

    // Target writable catalog: `lake_happyfox` (or tenant catalog when shared `lake` DSN is
    // read-only `metabase_ro`); for `principalwater`, write directly to `lake.raw.docs__*`.
    let sharedDSNIsRO = config.lake.catalogDSN.lowercased().contains("metabase_ro")
      || (config.lake.passwordSecret?.lowercased().contains("metabase_ro") ?? false)
    let targetCatalog: String
    if case .tenant(let tid) = tenant {
      if tid.lowercased() == "happyfox" || (sharedDSNIsRO && catalogAlias != config.lake.alias) {
        targetCatalog = catalogAlias
      } else {
        targetCatalog = config.lake.alias
      }
    } else {
      targetCatalog = config.lake.alias
    }

    let service = MediaIngestService(allowedSourceRoots: allowedRoots, mediaCasPath: mediaCasPath)
    return try await service.ingest(
      MediaIngestService.Request(
        path: path,
        tenant: tenant.label,
        domain: domain,
        title: title,
        description: arguments["description"]?.stringValue,
        tags: tags,
        docDate: arguments["doc_date"]?.stringValue,
        language: arguments["language"]?.stringValue ?? "en",
        dryRun: arguments["dry_run"]?.boolValue ?? false,
        proposer: authenticatedProposer
      ),
      catalog: targetCatalog,
      engine: engine
    )
  }

  func ingestEvent(arguments: [String: JSONValue]) async throws -> JSONValue {
    try await ingestEvent(arguments: arguments, proposer: nil)
  }

  func ingestEvent(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue {
    let authenticatedProposer = try resolvedProposer(proposer)
    guard let rawEventType = arguments["event_type"]?.stringValue,
      let eventType = DomainEventIngestService.EventType(rawValue: rawEventType),
      let domain = arguments["domain"]?.stringValue, TenantScope.isValidIdentifier(domain),
      let phaseRaw = arguments["phase"]?.stringValue,
      let phase = IngestUpsert.Phase(rawValue: phaseRaw),
      var payload = arguments["payload"]?.objectValue
    else { throw ArisooError.invalidData("Expected valid event_type, domain, phase, and payload object.") }

    try validateTenantDomain(domain)
    if phase == .verified {
      throw ArisooError.securityViolation(
        "Event ingest phase 'verified' requires explicit admin approval via arisoo_ingest_approve."
      )
    }
    if let subject = arguments["subject"]?.stringValue, payload["subject"] == nil {
      payload["subject"] = .string(subject)
    }
    if let occurredAt = arguments["occurred_at"]?.stringValue, payload["event_date"] == nil {
      payload["event_date"] = .string(occurredAt)
    }
    guard let engine = executor as? ArisooEngine else {
      throw ArisooError.executionFailed("A DuckDB engine is required for event ingest.")
    }
    let service = DomainEventIngestService()
    let result = try await service.ingest(
      DomainEventIngestService.Request(
        phase: phase,
        tenant: tenant.label,
        domain: domain,
        eventType: eventType,
        payload: payload,
        idempotencyKey: arguments["idempotency_key"]?.stringValue,
        proposer: authenticatedProposer,
        duplicateWindowHours: Double(config.wiki.duplicateWindowHours)
      ),
      catalog: catalogAlias,
      engine: engine
    )
    return try JSONValue.from(result)
  }

  func ingestApprove(arguments: [String: JSONValue]) async throws -> JSONValue {
    throw ArisooError.securityViolation(
      "Ingest approval requires an authenticated admin MCP profile and server-side ARISOO_INGEST_APPROVAL_TOKEN."
    )
  }

  func ingestApprove(
    arguments: [String: JSONValue],
    authenticatedApprover: String,
    profile: MCPAccessProfile
  ) async throws -> JSONValue {
    guard profile.mode == .admin else {
      throw ArisooError.securityViolation("Ingest approval requires an admin MCP profile.")
    }
    guard let proposalID = arguments["proposal_id"]?.stringValue,
      UUID(uuidString: proposalID) != nil,
      let digest = arguments["digest"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
      !digest.isEmpty
    else { throw ArisooError.invalidData("Expected valid proposal_id UUID and non-empty digest.") }

    // Fail closed if server-side approval secret or caller token is missing.
    let secrets = MCPCommand.makeKeychainFirstSecretProvider(for: config)
    guard let serverSecret = try secrets.secret(named: "ARISOO_INGEST_APPROVAL_TOKEN"),
      !serverSecret.isEmpty
    else {
      throw ArisooError.securityViolation(
        "Server-side ARISOO_INGEST_APPROVAL_TOKEN is not configured; MCP ingest approval fails closed."
      )
    }
    guard let callerToken = arguments["approval_token"]?.stringValue, !callerToken.isEmpty else {
      throw ArisooError.securityViolation(
        "approval_token is required for MCP ingest approval (auto-approval is disabled)."
      )
    }
    let expectedTokenSHA256 = SHA256.hash(data: Data(serverSecret.utf8))
      .map { String(format: "%02x", $0) }.joined()
    let callerTokenSHA256 = SHA256.hash(data: Data(callerToken.utf8))
      .map { String(format: "%02x", $0) }.joined()
    guard Self.constantTimeHexEqual(callerTokenSHA256, expectedTokenSHA256) else {
      throw ArisooError.securityViolation("Invalid approval_token for ingest approval.")
    }

    guard let domain = arguments["domain"]?.stringValue, TenantScope.isValidIdentifier(domain) else {
      throw ArisooError.invalidData("Expected valid domain for ingest approval.")
    }
    guard profile.allowsDomain(domain) else {
      throw ArisooError.securityViolation(
        "Proposal domain '\(domain)' is outside MCP profile '\(profile.name)' allowed domains."
      )
    }
    try validateTenantDomain(domain)
    guard let engine = executor as? ArisooEngine else {
      throw ArisooError.executionFailed("A DuckDB engine is required for ingest approval.")
    }

    let stored = try await IngestUpsert.fetchProposal(
      proposalID: proposalID,
      tenant: tenant.label,
      domain: domain,
      catalog: catalogAlias,
      engine: engine
    )
    // Re-check domain from the stored proposal scope ("tenant:domain") as well as caller digest.
    let storedDomain = stored.scope.split(separator: ":", maxSplits: 1).dropFirst().first.map(String.init) ?? domain
    guard profile.allowsDomain(storedDomain) else {
      throw ArisooError.securityViolation(
        "Stored proposal domain '\(storedDomain)' is outside MCP profile '\(profile.name)' allowed domains."
      )
    }
    try validateTenantDomain(storedDomain)
    guard Self.constantTimeHexEqual(stored.digest.lowercased(), digest.lowercased()) else {
      throw ArisooError.securityViolation("Proposal digest does not match stored proposal.")
    }

    let explicitKind = arguments["kind"]?.stringValue
    if stored.recordKey.hasPrefix("doc:") || explicitKind == "document" {
      guard let root = config.wiki.icloudDocsRoot, !root.isEmpty else {
        throw ArisooError.invalidConfig("[wiki] icloud_docs_root must be configured for document approval.")
      }
      let allowedPrefixes = config.wiki.allowedSubpaths.isEmpty
        ? DocumentIngestService.Config.defaultSubpathPrefixes
        : config.wiki.allowedSubpaths
      let service = DocumentIngestService(
        config: .init(
          allowedRoots: [URL(fileURLWithPath: config.resolvedPath(root))],
          allowedSubpathPrefixes: allowedPrefixes
        )
      )
      let result = try await service.approve(
        DocumentIngestService.ApprovalRequest(
          proposalID: proposalID,
          tenant: tenant.label,
          domain: storedDomain,
          approver: authenticatedApprover,
          expectedDigest: digest,
          approvalToken: callerToken,
          expectedApprovalTokenSHA256: expectedTokenSHA256,
          isOperatorApproved: false
        ),
        catalog: catalogAlias,
        engine: engine
      )
      return try JSONValue.from(result)
    }

    if stored.recordKey.hasPrefix("event:") || explicitKind == "event" {
      let service = DomainEventIngestService()
      let result = try await service.approve(
        DomainEventIngestService.ApprovalRequest(
          proposalID: proposalID,
          tenant: tenant.label,
          domain: storedDomain,
          approver: authenticatedApprover,
          expectedDigest: digest,
          approvalToken: callerToken,
          expectedApprovalTokenSHA256: expectedTokenSHA256,
          isOperatorApproved: false,
          duplicateWindowHours: Double(config.wiki.duplicateWindowHours)
        ),
        catalog: catalogAlias,
        engine: engine
      )
      return try JSONValue.from(result)
    }

    let recordValue: JSONValue
    if let explicit = arguments["value"] {
      recordValue = explicit
    } else if let rawPayload = stored.payload, !rawPayload.isEmpty {
      recordValue = try JSONValue.parse(data: Data(rawPayload.utf8))
    } else {
      throw ArisooError.invalidData("Stored proposal payload is missing; supply 'value' explicitly.")
    }
    let recordKey = arguments["key"]?.stringValue ?? stored.recordKey
    return try await IngestUpsert.run(
      phase: .verified,
      tenant: tenant.label,
      domain: storedDomain,
      key: recordKey,
      value: recordValue,
      proposal: proposalID,
      catalog: catalogAlias,
      engine: engine,
      proposer: stored.principal,
      approver: authenticatedApprover,
      approvalToken: callerToken,
      expectedApprovalTokenSHA256: expectedTokenSHA256,
      isOperatorApproved: false,
      expectedRevision: arguments["expected_revision"]?.intValue.map(Int64.init) ?? stored.baseRevision
    )
  }

  private static func constantTimeHexEqual(_ lhs: String, _ rhs: String) -> Bool {
    let a = Array(lhs.utf8)
    let b = Array(rhs.utf8)
    guard a.count == b.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<a.count { diff |= a[i] ^ b[i] }
    return diff == 0
  }

  func wikiSearch(query: String, limit: Int) async throws -> JSONValue {
    guard config.wiki.enabled else {
      throw ArisooError.executionFailed("Wiki is disabled in arisoo.toml.")
    }
    let vault = try WikiVault(
      rootURL: WikiCommand.vaultURL(for: config, tenant: tenant.label),
      includeNotes: tenant != .shared
    )
    return try JSONValue.from(vault.search(query: query, limit: limit))
  }

  func wikiRead(path: String) async throws -> JSONValue {
    guard config.wiki.enabled else {
      throw ArisooError.executionFailed("Wiki is disabled in arisoo.toml.")
    }
    if tenant == .shared {
      let normalized = path.trimmingCharacters(in: .whitespacesAndNewlines)
      let first = normalized.split(separator: "/").first.map(String.init)
      if first == "notes" || first == "tenants" {
        throw ArisooError.securityViolation("Shared MCP callers cannot read private notes or tenant vaults.")
      }
    }
    let vault = try WikiVault(
      rootURL: WikiCommand.vaultURL(for: config, tenant: tenant.label),
      includeNotes: tenant != .shared
    )
    let content = try vault.readPage(path: path)
    return .object(["path": .string(path), "markdown": .string(content)])
  }

  func wikiLint() async throws -> JSONValue {
    guard config.wiki.enabled else {
      throw ArisooError.executionFailed("Wiki is disabled in arisoo.toml.")
    }
    let vault = try WikiVault(
      rootURL: WikiCommand.vaultURL(for: config, tenant: tenant.label),
      includeNotes: tenant != .shared
    )
    return try JSONValue.from(vault.lint())
  }

  func graphifyContext(query: String?, nodeID: String?, limit: Int) async throws -> JSONValue {
    guard let bridge = try WikiCommand.makeGraphifyBridge(for: config) else {
      return .object(["available": .bool(false)])
    }
    if let nodeID, !nodeID.isEmpty {
      guard let neighbors = bridge.neighbors(of: nodeID, limit: limit) else {
        throw ArisooError.notFound("Graphify node '\(nodeID)' not found.")
      }
      return try JSONValue.from(neighbors)
    }
    if let query, !query.isEmpty {
      let hits = bridge.searchNodes(query: query, limit: limit)
      return .object([
        "available": .bool(true),
        "nodes": try JSONValue.from(hits),
      ])
    }
    return try JSONValue.from(bridge.summary(topLimit: limit))
  }
}

extension LiveWebBackend {
  func wikiTree(unlocked: Bool) async throws -> JSONValue {
    guard config.wiki.enabled else {
      return .object(["enabled": .bool(false), "pages": .array([]), "unlocked": .bool(unlocked)])
    }
    let url = try WikiCommand.vaultURL(for: config, tenant: "shared")
    let pages = unlocked ? WikiCommand.listRelativePages(in: url) : []
    return .object([
      "enabled": .bool(true),
      "unlocked": .bool(unlocked),
      "pages": .array(pages.map(JSONValue.string)),
    ])
  }

  func wikiPage(path: String, unlocked: Bool) async throws -> JSONValue {
    guard unlocked else {
      throw ArisooError.securityViolation("Private session is locked. Unlock to read wiki pages.")
    }
    guard config.wiki.enabled else {
      throw ArisooError.notFound("Wiki is disabled in arisoo.toml.")
    }
    let vault = try WikiVault(rootURL: WikiCommand.vaultURL(for: config, tenant: "shared"))
    let detail = try vault.readPageDetail(path: path)
    return .object([
      "path": .string(detail.path),
      "markdown": .string(detail.markdown),
      "title": .string(detail.title),
      "type": .string(detail.type),
      "wikilinks": .array(detail.wikilinks.map(JSONValue.string)),
      "backlinks": .array(detail.backlinks.map(JSONValue.string)),
      "relatedMemoryIDs": .array(detail.relatedMemoryIDs.map(JSONValue.string)),
      "unlocked": .bool(true),
    ])
  }

  func wikiGraph(unlocked: Bool) async throws -> JSONValue {
    guard unlocked else {
      return .object([
        "nodes": .array([]),
        "edges": .array([]),
        "communityCount": .integer(0),
        "insights": .object([
          "hubs": .array([]),
          "surprisingCrossClusterLinks": .array([]),
          "knowledgeGaps": .array([]),
          "unresolvedTargets": .array([]),
        ]),
        "unlocked": .bool(false),
      ])
    }
    guard config.wiki.enabled else {
      return .object(["nodes": .array([]), "edges": .array([]), "unlocked": .bool(true)])
    }
    let vault = try WikiVault(rootURL: WikiCommand.vaultURL(for: config, tenant: "shared"))
    let graph = try vault.buildGraph()
    var obj = try JSONValue.from(graph).objectValue ?? [:]
    obj["unlocked"] = .bool(true)
    return .object(obj)
  }

  func wikiLint(unlocked: Bool) async throws -> JSONValue {
    guard unlocked else {
      throw ArisooError.securityViolation("Private session is locked. Unlock to run wiki lint.")
    }
    guard config.wiki.enabled else {
      return .object(["enabled": .bool(false), "unlocked": .bool(true)])
    }
    let vault = try WikiVault(rootURL: WikiCommand.vaultURL(for: config, tenant: "shared"))
    let report = try vault.lint()
    var obj = try JSONValue.from(report).objectValue ?? [:]
    obj["unlocked"] = .bool(true)
    obj["isHealthy"] = .bool(report.isHealthy)
    return .object(obj)
  }

  func wikiRebuild() async throws -> JSONValue {
    guard config.wiki.enabled else {
      throw ArisooError.executionFailed("Wiki is disabled in arisoo.toml.")
    }
    let report = try WikiCommand.compileVault(config: config, tenant: "shared")
    return try JSONValue.from(report)
  }

  func graphifySummary() async throws -> JSONValue {
    guard let bridge = try WikiCommand.makeGraphifyBridge(for: config) else {
      return .object(["available": .bool(false), "nodeCount": .integer(0), "edgeCount": .integer(0)])
    }
    var obj = try JSONValue.from(bridge.summary()).objectValue ?? [:]
    obj["available"] = .bool(true)
    return .object(obj)
  }
}
