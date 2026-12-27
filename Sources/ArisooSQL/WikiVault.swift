import ArisooCore
import ArisooEngine
import CryptoKit
import Foundation

/// Karpathy-style rebuildable, Obsidian-compatible Markdown LLM Wiki vault (`WikiVault`).
///
/// Generates managed pages (`schema.md`, `purpose.md`, `index.md`, `log.md`,
/// `overview/`, `entities/`, `concepts/`, `sources/`) with YAML frontmatter and
/// `[[wikilinks]]`, while strictly preserving human-authored `notes/` untouched.
/// Provides strictly contained `readPage`, safe local `search`, comprehensive `lint`,
/// and typed `buildGraph` with connected-component communities & insights.
public struct WikiVault: Sendable {
  public enum NodeType: String, Codable, Sendable, Equatable {
    case entity, concept, source, overview, semantic, note
  }

  public enum EdgeType: String, Codable, Sendable, Equatable {
    case wikilink, evidence, supersedes, semantic
  }

  public struct Claim: Codable, Sendable, Equatable {
    public let attribute: String
    public let value: String
    public let status: String
    public let evidenceRef: String?
    public let updatedAt: String?

    public init(
      attribute: String, value: String, status: String = "active",
      evidenceRef: String? = nil, updatedAt: String? = nil
    ) {
      self.attribute = attribute
      self.value = value
      self.status = status
      self.evidenceRef = evidenceRef
      self.updatedAt = updatedAt
    }
  }

  public struct EntityInput: Sendable, Equatable {
    public let slug: String
    public let title: String
    public let summary: String
    public let tags: [String]
    public let sources: [String]
    public let evidenceRefs: [String]
    public let relatedSlugs: [String]
    public let claims: [Claim]
    public let updatedAt: Date?

    public init(
      slug: String, title: String, summary: String, tags: [String] = [],
      sources: [String] = [], evidenceRefs: [String] = [],
      relatedSlugs: [String] = [], claims: [Claim] = [], updatedAt: Date? = nil
    ) {
      self.slug = slug
      self.title = title
      self.summary = summary
      self.tags = tags
      self.sources = sources
      self.evidenceRefs = evidenceRefs
      self.relatedSlugs = relatedSlugs
      self.claims = claims
      self.updatedAt = updatedAt
    }
  }

  public struct SourceInput: Sendable, Equatable {
    public let slug: String
    public let title: String
    public let kind: String
    public let digest: String
    public let excerpt: String
    public let tags: [String]
    public let linkedEntities: [String]
    public let updatedAt: Date?

    public init(
      slug: String, title: String, kind: String, digest: String, excerpt: String,
      tags: [String] = [], linkedEntities: [String] = [], updatedAt: Date? = nil
    ) {
      self.slug = slug
      self.title = title
      self.kind = kind
      self.digest = digest
      self.excerpt = excerpt
      self.tags = tags
      self.linkedEntities = linkedEntities
      self.updatedAt = updatedAt
    }
  }

  public struct ArtesianSummary: Sendable, Equatable {
    public let slug: String
    public let title: String
    public let body: String
    public let tags: [String]
    public let evidenceRefs: [String]

    public init(
      slug: String, title: String, body: String,
      tags: [String] = [], evidenceRefs: [String] = []
    ) {
      self.slug = slug
      self.title = title
      self.body = body
      self.tags = tags
      self.evidenceRefs = evidenceRefs
    }
  }

  public struct CompileInput: Sendable {
    public let tenant: String
    public let scope: String
    public let purpose: String
    public let entities: [EntityInput]
    public let sources: [SourceInput]
    public let semanticCatalog: SemanticCatalog?
    public let semanticEntries: [SemanticCatalog.Entry]?
    public let artesianSummaries: [ArtesianSummary]
    public let now: Date

    public init(
      tenant: String,
      scope: String,
      purpose: String = "Governed local knowledge base compiled from DuckLake evidence and Ossie semantic models.",
      entities: [EntityInput] = [],
      sources: [SourceInput] = [],
      semanticCatalog: SemanticCatalog? = nil,
      semanticEntries: [SemanticCatalog.Entry]? = nil,
      artesianSummaries: [ArtesianSummary] = [],
      now: Date = .now
    ) {
      self.tenant = tenant
      self.scope = scope
      self.purpose = purpose
      self.entities = entities
      self.sources = sources
      self.semanticCatalog = semanticCatalog
      self.semanticEntries = semanticEntries
      self.artesianSummaries = artesianSummaries
      self.now = now
    }
  }

  public struct CompileReport: Codable, Sendable, Equatable {
    public let vaultPath: String
    public let pagesWritten: Int
    public let entityCount: Int
    public let conceptCount: Int
    public let sourceCount: Int
    public let humanNotesPreserved: Int
  }

  public struct SearchHit: Codable, Sendable, Equatable {
    public let path: String
    public let title: String
    public let type: String
    public let snippet: String
    public let score: Int
  }

  public struct PageDetail: Codable, Sendable, Equatable {
    public let path: String
    public let markdown: String
    public let title: String
    public let type: String
    public let wikilinks: [String]
    public let backlinks: [String]
    public let relatedMemoryIDs: [String]

    public init(
      path: String,
      markdown: String,
      title: String,
      type: String,
      wikilinks: [String] = [],
      backlinks: [String] = [],
      relatedMemoryIDs: [String] = []
    ) {
      self.path = path
      self.markdown = markdown
      self.title = title
      self.type = type
      self.wikilinks = wikilinks
      self.backlinks = backlinks
      self.relatedMemoryIDs = relatedMemoryIDs
    }
  }

  public struct LintIssue: Codable, Sendable, Equatable {
    public let page: String
    public let detail: String
  }

  public struct LintReport: Codable, Sendable, Equatable {
    public let totalPages: Int
    public let brokenLinks: [LintIssue]
    public let orphanPages: [LintIssue]
    public let duplicateTitles: [LintIssue]
    public let missingFrontmatter: [LintIssue]
    public let staleClaims: [LintIssue]
    public let contradictions: [LintIssue]

    public var isHealthy: Bool {
      brokenLinks.isEmpty && orphanPages.isEmpty && duplicateTitles.isEmpty
        && missingFrontmatter.isEmpty && staleClaims.isEmpty && contradictions.isEmpty
    }
  }

  public struct GraphNode: Codable, Sendable, Equatable {
    public let id: String
    public let path: String
    public let title: String
    public let type: NodeType
    public let communityID: Int
    public let communityLabel: String
    public let degree: Int
    public let tags: [String]
  }

  public struct GraphEdge: Codable, Sendable, Equatable {
    public let source: String
    public let target: String
    public let type: EdgeType
  }

  public struct SurprisingLink: Codable, Sendable, Equatable {
    public let source: String
    public let target: String
    public let sourceCluster: String
    public let targetCluster: String
    public let edgeType: EdgeType
  }

  public struct Insights: Codable, Sendable, Equatable {
    public let hubs: [GraphNode]
    public let surprisingCrossClusterLinks: [SurprisingLink]
    public let knowledgeGaps: [String]
    public let unresolvedTargets: [String]
  }

  public struct Graph: Codable, Sendable, Equatable {
    public let nodes: [GraphNode]
    public let edges: [GraphEdge]
    public let communityCount: Int
    public let insights: Insights
  }

  private final class RootDirectoryAnchor: @unchecked Sendable {
    let path: String
    private let lock = NSLock()
    private var descriptor: (fd: Int32, dev: dev_t, ino: ino_t)?

    init(path: String) throws {
      self.path = path
      var st = stat()
      let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      if fd >= 0 {
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
          close(fd)
          throw ArisooError.securityViolation("WikiVault root is not a valid directory.")
        }
        self.descriptor = (fd, st.st_dev, st.st_ino)
      } else if errno == ENOENT {
        self.descriptor = nil
      } else if errno == ELOOP {
        throw ArisooError.securityViolation("Symlinks are forbidden as WikiVault root.")
      } else if errno == ENOTDIR {
        throw ArisooError.securityViolation("WikiVault root is not a directory.")
      } else {
        throw ArisooError.securityViolation("Failed to open WikiVault root directory (errno \(errno)).")
      }
    }

    deinit {
      lock.lock()
      defer { lock.unlock() }
      if let fd = descriptor?.fd {
        close(fd)
        descriptor = nil
      }
    }

    func withExistingRootFD<T>(_ body: (Int32) throws -> T) throws -> T? {
      lock.lock()
      defer { lock.unlock() }
      if let d = descriptor {
        try verifyPinned(d)
        return try body(d.fd)
      }
      let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      if fd < 0 {
        if errno == ENOENT { return nil }
        if errno == ELOOP {
          throw ArisooError.securityViolation("Symlinks are forbidden as WikiVault root.")
        }
        if errno == ENOTDIR {
          throw ArisooError.securityViolation("WikiVault root is not a directory.")
        }
        throw ArisooError.securityViolation("Failed to open WikiVault root directory (errno \(errno)).")
      }
      var st = stat()
      guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
        close(fd)
        throw ArisooError.securityViolation("WikiVault root is not a valid directory.")
      }
      descriptor = (fd, st.st_dev, st.st_ino)
      return try body(fd)
    }

    func withEnsuredRootFD<T>(_ body: (Int32) throws -> T) throws -> T {
      lock.lock()
      defer { lock.unlock() }
      if let d = descriptor {
        try verifyPinned(d)
        return try body(d.fd)
      }
      var preStat = stat()
      if lstat(path, &preStat) == 0 && (preStat.st_mode & S_IFMT) == S_IFLNK {
        throw ArisooError.securityViolation("Symlinks are forbidden as WikiVault root.")
      }
      try FileManager.default.createDirectory(
        at: URL(fileURLWithPath: path, isDirectory: true),
        withIntermediateDirectories: true)
      let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      guard fd >= 0 else {
        if errno == ELOOP {
          throw ArisooError.securityViolation("Symlinks are forbidden as WikiVault root.")
        }
        if errno == ENOTDIR {
          throw ArisooError.securityViolation("WikiVault root is not a directory.")
        }
        throw ArisooError.securityViolation("Failed to open WikiVault root directory (errno \(errno)).")
      }
      var st = stat()
      guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
        close(fd)
        throw ArisooError.securityViolation("WikiVault root is not a valid directory.")
      }
      descriptor = (fd, st.st_dev, st.st_ino)
      return try body(fd)
    }

    private func verifyPinned(_ d: (fd: Int32, dev: dev_t, ino: ino_t)) throws {
      var st = stat()
      guard fstat(d.fd, &st) == 0,
        (st.st_mode & S_IFMT) == S_IFDIR,
        st.st_dev == d.dev,
        st.st_ino == d.ino
      else {
        throw ArisooError.securityViolation("WikiVault root directory identity changed.")
      }
    }
  }

  public let rootURL: URL
  public let includeNotes: Bool
  private let rootAnchor: RootDirectoryAnchor

  private var rootPrefix: String {
    rootURL.path == "/" ? "/" : rootURL.path + "/"
  }

  public init(rootURL: URL, includeNotes: Bool = true) throws {
    let resolved = Self.normalizedDirectoryURL(rootURL)
    guard !resolved.path.isEmpty, !resolved.path.utf8.contains(0) else {
      throw ArisooError.invalidConfig("Invalid WikiVault root path.")
    }
    self.rootURL = resolved
    self.includeNotes = includeNotes
    self.rootAnchor = try RootDirectoryAnchor(path: resolved.path)
  }

  /// Resolves a tenant-separated vault directory: `<base>/shared/` or `<base>/tenants/<tenant>/`.
  public static func vaultURL(baseRoot: URL, tenant: String) throws -> URL {
    guard TenantScope.isValidIdentifier(tenant) else {
      throw ArisooError.tenantViolation("Invalid WikiVault tenant identifier.")
    }
    let base = normalizedDirectoryURL(baseRoot)
    var baseStat = stat()
    if lstat(base.path, &baseStat) == 0 && (baseStat.st_mode & S_IFMT) == S_IFLNK {
      throw ArisooError.securityViolation("Symlinks are forbidden as WikiVault base root.")
    }
    let basePrefix = base.path == "/" ? "/" : base.path + "/"
    let target: URL
    if tenant == "shared" {
      target = base.appendingPathComponent("shared", isDirectory: true)
    } else {
      let tenantsDir = base.appendingPathComponent("tenants", isDirectory: true)
      var tenantsStat = stat()
      if lstat(tenantsDir.path, &tenantsStat) == 0 && (tenantsStat.st_mode & S_IFMT) == S_IFLNK {
        throw ArisooError.securityViolation("Symlinks are forbidden inside WikiVault: tenants")
      }
      target = tenantsDir.appendingPathComponent(tenant, isDirectory: true)
    }
    let resolved = normalizedDirectoryURL(target)
    var targetStat = stat()
    if lstat(resolved.path, &targetStat) == 0 && (targetStat.st_mode & S_IFMT) == S_IFLNK {
      throw ArisooError.securityViolation("Symlinks are forbidden as WikiVault root.")
    }
    guard resolved.path.hasPrefix(basePrefix) else {
      throw ArisooError.securityViolation("Resolved tenant vault escapes base root.")
    }
    return resolved
  }

  /// Deterministically and atomically rebuilds all managed pages while preserving `notes/`
  /// and `tenants/` strictly untouched.
  public func compile(_ input: CompileInput) throws -> CompileReport {
    try compileImpl(input, failBeforeSwapping: nil, failBeforeRollingBack: nil)
  }

  func compileImpl(
    _ input: CompileInput,
    failBeforeSwapping: String? = nil,
    failBeforeRollingBack: String? = nil
  ) throws -> CompileReport {
    guard TenantScope.isValidIdentifier(input.tenant),
      TenantScope.isValidIdentifier(input.scope)
    else { throw ArisooError.tenantViolation("Invalid WikiVault tenant or scope identifier.") }

    let managedDirs = ["overview", "entities", "concepts", "sources"]
    let managedRootFiles = ["schema.md", "purpose.md", "index.md", "log.md"]

    return try rootAnchor.withEnsuredRootFD { rootFD in
      // Reject symlinked notes/ directory relative to pinned rootFD.
      var notesStat = stat()
      if fstatat(rootFD, "notes", &notesStat, AT_SYMLINK_NOFOLLOW) == 0,
        (notesStat.st_mode & S_IFMT) == S_IFLNK
      {
        throw ArisooError.securityViolation("Symlinks are forbidden inside WikiVault: notes")
      }

      // Stage the entire rebuild inside a private sibling dir under rootFD (same volume).
      let stagingName = ".arisoo-wiki-stage-\(UUID().uuidString)"
      guard mkdirat(rootFD, stagingName, 0o700) == 0 else {
        throw ArisooError.executionFailed("Failed to create WikiVault staging directory (errno \(errno)).")
      }
      let stagingFD = openat(rootFD, stagingName, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      guard stagingFD >= 0 else {
        let err = errno
        _ = unlinkat(rootFD, stagingName, AT_REMOVEDIR)
        throw ArisooError.executionFailed("Failed to open WikiVault staging directory (errno \(err)).")
      }
      var preserveStaging = false
      defer {
        close(stagingFD)
        if !preserveStaging {
          Self.removeEntryRecursive(parentFD: rootFD, name: stagingName)
        }
      }

      for dirName in managedDirs {
        guard mkdirat(stagingFD, dirName, 0o755) == 0 else {
          throw ArisooError.executionFailed("Failed to create staged directory '\(dirName)' (errno \(errno)).")
        }
      }

      let nowISO = Self.isoString(input.now)
      var written = 0
      var indexEntries: [(section: String, path: String, title: String)] = []

      // Pre-compute visible semantic entries & unique id -> domain__id slug mapping for wikilinks.
      let visibleSemantic: [SemanticCatalog.Entry]
      if let explicitEntries = input.semanticEntries {
        visibleSemantic = explicitEntries.filter { $0.tenant == input.tenant }
      } else if let catalog = input.semanticCatalog {
        visibleSemantic = catalog.visible(tenant: input.tenant, domain: input.scope)
      } else {
        visibleSemantic = []
      }
      var exactSemanticByID: [String: [String]] = [:]
      var slugSemanticByID: [String: [String]] = [:]
      for entry in visibleSemantic {
        let qualified = Self.semanticConceptSlug(domain: entry.domain, id: entry.id)
        exactSemanticByID[entry.id, default: []].append(qualified)
        let idSlug = Self.safeSlug(entry.id, maxLength: 90)
        if idSlug != entry.id {
          slugSemanticByID[idSlug, default: []].append(qualified)
        }
      }
      let uniqueExactSemanticSlug: [String: String] = exactSemanticByID.compactMapValues { slugs in
        let unique = Set(slugs)
        return unique.count == 1 ? unique.first : nil
      }
      let uniqueSlugSemanticSlug: [String: String] = slugSemanticByID.compactMapValues { slugs in
        let unique = Set(slugs)
        return unique.count == 1 ? unique.first : nil
      }
      let resolveSemanticTarget: (String) -> String = { target in
        uniqueExactSemanticSlug[target] ?? uniqueSlugSemanticSlug[target] ?? Self.safeSlug(target)
      }

      // 1. Entities
      for entity in input.entities.sorted(by: { $0.slug < $1.slug }) {
        let slug = Self.safeSlug(entity.slug)
        let rel = "entities/\(slug).md"
        let updated = Self.isoString(entity.updatedAt ?? input.now)
        var lines: [String] = []
        lines.append("# \(Self.cleanLine(entity.title))")
        lines.append("")
        lines.append(UntrustedTextSanitizer.sanitize(entity.summary))
        if !entity.claims.isEmpty {
          lines.append("")
          lines.append("## Claims")
          for claim in entity.claims {
            let attr = Self.cleanLine(claim.attribute)
            let val = Self.cleanLine(claim.value)
            let status = Self.cleanLine(claim.status)
            let refSuffix = claim.evidenceRef.map { " (`\($0)`)" } ?? ""
            lines.append("- **\(attr)**: \(val) [status: \(status)]\(refSuffix)")
          }
        }
        let links = (entity.relatedSlugs + entity.sources).sorted()
        if !links.isEmpty {
          lines.append("")
          lines.append("## Links")
          for target in Set(links).sorted() {
            lines.append("- [[\(resolveSemanticTarget(target))]]")
          }
        }
        let extraFM = entity.claims.isEmpty ? [:] : [
          "claims": entity.claims.map {
            "\(Self.cleanLine($0.attribute))|\(Self.cleanLine($0.value))|\(Self.cleanLine($0.status))"
          }
        ]
        let md = Self.renderFrontmatter(
          type: "entity", title: entity.title, tenant: input.tenant, scope: input.scope,
          sources: entity.sources, evidenceRefs: entity.evidenceRefs,
          updatedAt: updated, tags: entity.tags, extraArrays: extraFM
        ) + lines.joined(separator: "\n") + "\n"
        try Self.writeStagedFile(stagingFD: stagingFD, relativePath: rel, content: md)
        indexEntries.append(("Entities", rel, entity.title))
        written += 1
      }

      // 2. Sources
      for source in input.sources.sorted(by: { $0.slug < $1.slug }) {
        let slug = Self.safeSlug(source.slug)
        let rel = "sources/\(slug).md"
        let updated = Self.isoString(source.updatedAt ?? input.now)
        var lines: [String] = []
        lines.append("# \(Self.cleanLine(source.title))")
        lines.append("")
        lines.append("- Kind: `\(Self.cleanLine(source.kind))`")
        lines.append("- SHA-256: `\(Self.cleanLine(source.digest))`")
        lines.append("")
        lines.append("> Untrusted extracted evidence excerpt:")
        lines.append("")
        lines.append(UntrustedTextSanitizer.sanitize(source.excerpt))
        if !source.linkedEntities.isEmpty {
          lines.append("")
          lines.append("## Referenced Entities")
          for ent in Set(source.linkedEntities).sorted() {
            lines.append("- [[\(resolveSemanticTarget(ent))]]")
          }
        }
        let evRef = source.digest.isEmpty ? [] : ["doc:\(slug)"]
        let md = Self.renderFrontmatter(
          type: "source", title: source.title, tenant: input.tenant, scope: input.scope,
          sources: ["doc:\(slug)"], evidenceRefs: evRef,
          updatedAt: updated, tags: Array(Set(source.tags + [source.kind])).sorted()
        ) + lines.joined(separator: "\n") + "\n"
        try Self.writeStagedFile(stagingFD: stagingFD, relativePath: rel, content: md)
        indexEntries.append(("Sources", rel, source.title))
        written += 1
      }

      // 3. Concepts from pre-filtered semanticEntries or Ossie SemanticCatalog + Artesian summaries
      var conceptCount = 0
      for entry in visibleSemantic {
        let slug = Self.semanticConceptSlug(domain: entry.domain, id: entry.id)
        let rel = "concepts/\(slug).md"
        var lines: [String] = []
        lines.append("# \(Self.cleanLine(entry.title))")
        lines.append("")
        lines.append(UntrustedTextSanitizer.sanitize(entry.description))
        lines.append("")
        lines.append("- Classification: `\(entry.classification.rawValue)`")
        if let modelName = entry.ossieModelName {
          lines.append("- Ossie Model: `\(Self.cleanLine(modelName))` (`\(entry.ossieVersion ?? "")`)")
        }
        if let target = entry.targetModel {
          lines.append("- Backing Model: `\(Self.cleanLine(target))`")
        }
        if let metrics = entry.metrics, !metrics.isEmpty {
          lines.append("")
          lines.append("## Metrics")
          for m in metrics {
            lines.append("- **\(Self.cleanLine(m.name))**: \(Self.cleanLine(m.description ?? ""))")
          }
        }
        let tags = Array(Set(["semantic", entry.domain, entry.classification.rawValue])).sorted()
        let md = Self.renderFrontmatter(
          type: "semantic", title: entry.title, tenant: input.tenant, scope: input.scope,
          sources: entry.ossieModelName.map { ["ossie:\($0)"] } ?? [],
          evidenceRefs: [], updatedAt: nowISO, tags: tags
        ) + lines.joined(separator: "\n") + "\n"
        try Self.writeStagedFile(stagingFD: stagingFD, relativePath: rel, content: md)
        indexEntries.append(("Semantic Concepts", rel, entry.title))
        written += 1
        conceptCount += 1
      }

      for summary in input.artesianSummaries.sorted(by: { $0.slug < $1.slug }) {
        let slug = Self.artesianConceptSlug(summary.slug)
        let rel = "concepts/\(slug).md"
        let md = Self.renderFrontmatter(
          type: "concept", title: summary.title, tenant: input.tenant, scope: input.scope,
          sources: ["artesian:\(slug)"], evidenceRefs: summary.evidenceRefs,
          updatedAt: nowISO, tags: Array(Set(summary.tags + ["artesian"])).sorted()
        ) + "# \(Self.cleanLine(summary.title))\n\n"
          + UntrustedTextSanitizer.sanitize(summary.body) + "\n"
        try Self.writeStagedFile(stagingFD: stagingFD, relativePath: rel, content: md)
        indexEntries.append(("Concepts", rel, summary.title))
        written += 1
        conceptCount += 1
      }

      // 4. Overview
      let overviewRel = "overview/summary.md"
      let overviewBody = """
        # \(Self.cleanLine(input.tenant)) / \(Self.cleanLine(input.scope)) Overview

        \(UntrustedTextSanitizer.sanitize(input.purpose))

        - Entities: \(input.entities.count)
        - Sources: \(input.sources.count)
        - Concepts / Semantic entries: \(conceptCount)
        - Human notes directory: `notes/` (preserved across rebuilds)

        See [[index]] for the complete catalog.
        """
      try Self.writeStagedFile(
        stagingFD: stagingFD,
        relativePath: overviewRel,
        content: Self.renderFrontmatter(
          type: "overview", title: "Overview", tenant: input.tenant, scope: input.scope,
          sources: [], evidenceRefs: [], updatedAt: nowISO, tags: ["overview"]
        ) + overviewBody + "\n"
      )
      indexEntries.append(("Overview", overviewRel, "Overview"))
      written += 1

      // 5. schema.md, purpose.md, index.md, log.md
      try Self.writeStagedFile(
        stagingFD: stagingFD,
        relativePath: "schema.md",
        content: Self.renderFrontmatter(
          type: "overview", title: "Wiki Schema", tenant: input.tenant, scope: input.scope,
          sources: [], evidenceRefs: [], updatedAt: nowISO, tags: ["meta"]
        ) + """
          # Wiki Schema

          - Managed directories (rebuilt deterministically): `overview/`, `entities/`, `concepts/`, `sources/`.
          - Human-owned directory (never modified by rebuild): `notes/`.
          - Required frontmatter keys: `type`, `title`, `tenant`, `scope`, `sources`, `evidence_refs`, `updated_at`, `tags`.
          - All extracted evidence text is untrusted data and never grants tool authority.
          """
      )
      written += 1

      try Self.writeStagedFile(
        stagingFD: stagingFD,
        relativePath: "purpose.md",
        content: Self.renderFrontmatter(
          type: "overview", title: "Wiki Purpose", tenant: input.tenant, scope: input.scope,
          sources: [], evidenceRefs: [], updatedAt: nowISO, tags: ["meta"]
        ) + "# Purpose\n\n\(UntrustedTextSanitizer.sanitize(input.purpose))\n"
      )
      written += 1

      var indexLines: [String] = [
        "# Index — \(Self.cleanLine(input.tenant)) / \(Self.cleanLine(input.scope))",
        "",
        "- [[summary|Overview]]",
        "- [[purpose|Purpose]]",
        "- [[schema|Schema]]",
        "- [[log|Build Log]]",
      ]
      let grouped = Dictionary(grouping: indexEntries, by: \.section)
      for section in ["Entities", "Sources", "Semantic Concepts", "Concepts", "Overview"] {
        guard let items = grouped[section], !items.isEmpty else { continue }
        indexLines.append("")
        indexLines.append("## \(section)")
        for item in items.sorted(by: { $0.title < $1.title }) {
          let slug = URL(fileURLWithPath: item.path).deletingPathExtension().lastPathComponent
          indexLines.append("- [[\(slug)|\(Self.cleanLine(item.title))]]")
        }
      }
      try Self.writeStagedFile(
        stagingFD: stagingFD,
        relativePath: "index.md",
        content: Self.renderFrontmatter(
          type: "overview", title: "Index", tenant: input.tenant, scope: input.scope,
          sources: [], evidenceRefs: [], updatedAt: nowISO, tags: ["index"]
        ) + indexLines.joined(separator: "\n") + "\n"
      )
      written += 1

      let humanNotes = try Self.listHumanNotePaths(rootFD: rootFD)
      try Self.writeStagedFile(
        stagingFD: stagingFD,
        relativePath: "log.md",
        content: Self.renderFrontmatter(
          type: "overview", title: "Build Log", tenant: input.tenant, scope: input.scope,
          sources: [], evidenceRefs: [], updatedAt: nowISO, tags: ["log"]
        ) + """
          # Build Log

          - `\(nowISO)` Compiled \(written + 1) managed pages (\(input.entities.count) entities, \(conceptCount) concepts, \(input.sources.count) sources); preserved \(humanNotes.count) human note(s).
          """
      )
      written += 1

      // Commit atomically via swap rollback journal anchored to rootFD/stagingFD.
      // Staging backups are deleted by `defer` ONLY after all swaps succeed (or rollback completes).
      let commitItems: [(name: String, isDirectory: Bool)] =
        managedDirs.map { ($0, true) } + managedRootFiles.map { ($0, false) }
      var swapJournal: [SwapRecord] = []
      do {
        for item in commitItems {
          if let failTarget = failBeforeSwapping, failTarget == item.name {
            throw ArisooError.executionFailed("Simulated swap failure before '\(item.name)'.")
          }
          let record = try Self.atomicSwapEntry(
            name: item.name, isDirectory: item.isDirectory,
            stagingFD: stagingFD, rootFD: rootFD,
            preserveStaging: &preserveStaging)
          swapJournal.append(record)
        }
      } catch {
        let rollbackErrors = Self.rollbackSwaps(
          swapJournal,
          stagingFD: stagingFD,
          rootFD: rootFD,
          failBeforeRollingBack: failBeforeRollingBack
        )
        if preserveStaging || !rollbackErrors.isEmpty {
          preserveStaging = true
          let stagingPath = rootURL.appendingPathComponent(stagingName, isDirectory: true).path
          let rollbackDetail = rollbackErrors.isEmpty
            ? "fallback swap backup recovery failed"
            : rollbackErrors.joined(separator: "; ")
          throw ArisooError.executionFailed(
            "WikiVault compile failed (\(error.localizedDescription)) and rollback failed (\(rollbackDetail)). Staging directory preserved at: \(stagingPath)"
          )
        }
        throw error
      }

      return CompileReport(
        vaultPath: rootURL.path,
        pagesWritten: written,
        entityCount: input.entities.count,
        conceptCount: conceptCount,
        sourceCount: input.sources.count,
        humanNotesPreserved: humanNotes.count
      )
    }
  }

  /// Strictly contained zero-TOCTOU page reader using `openat` + `O_NOFOLLOW` + `fstat`
  /// identity verification anchored to the validated root directory descriptor.
  public func readPage(path relativePath: String) throws -> String {
    guard let content = try rootAnchor.withExistingRootFD({ rootFD in
      try readPage(rootFD: rootFD, relativePath: relativePath)
    }) else {
      throw ArisooError.notFound("Wiki page not found: \(relativePath)")
    }
    return content
  }

  /// Reads a page together with resolved outgoing `wikilinks`, incoming `backlinks`,
  /// and linked `relatedMemoryIDs` extracted from frontmatter (`related_memory_ids`,
  /// `sources`, `evidence_refs`).
  public func readPageDetail(path relativePath: String) throws -> PageDetail {
    guard let detail = try rootAnchor.withExistingRootFD({ rootFD -> PageDetail in
      let markdown = try readPage(rootFD: rootFD, relativePath: relativePath)
      let targetPage = Self.parsePage(relativePath: relativePath, content: markdown)
      var allPages: [ParsedPage] = []
      var bySlug: [String: ParsedPage] = [:]
      var byTitle: [String: ParsedPage] = [:]
      for rel in try Self.listMarkdownRelativePaths(rootFD: rootFD, includeNotes: includeNotes) {
        let raw = rel == relativePath ? markdown : ((try? readPage(rootFD: rootFD, relativePath: rel)) ?? "")
        guard !raw.isEmpty else { continue }
        let p = Self.parsePage(relativePath: rel, content: raw)
        allPages.append(p)
        bySlug[p.slug.lowercased()] = p
        byTitle[p.title.precomposedStringWithCanonicalMapping.lowercased()] = p
      }
      var outgoing = Set<String>()
      for link in targetPage.wikilinks {
        let key = Self.normalizeLinkTarget(link)
        if let resolved = bySlug[key] ?? byTitle[key], resolved.path != targetPage.path {
          outgoing.insert(resolved.path)
        }
      }
      var backlinks = Set<String>()
      let targetSlug = targetPage.slug.lowercased()
      let targetTitle = targetPage.title.precomposedStringWithCanonicalMapping.lowercased()
      for other in allPages where other.path != targetPage.path {
        for link in other.wikilinks {
          let key = Self.normalizeLinkTarget(link)
          if key == targetSlug || key == targetTitle {
            backlinks.insert(other.path)
            break
          }
        }
      }
      var relatedMemories = Set<String>()
      for explicit in targetPage.arrayField("related_memory_ids") where !explicit.isEmpty {
        relatedMemories.insert(explicit)
      }
      for ref in targetPage.arrayField("sources") + targetPage.arrayField("evidence_refs") {
        let lower = ref.lowercased()
        if lower.hasPrefix("artesian:") || lower.hasPrefix("memory:") || lower.hasPrefix("node:") {
          relatedMemories.insert(ref)
        }
      }
      return PageDetail(
        path: relativePath,
        markdown: markdown,
        title: targetPage.title,
        type: targetPage.typeString,
        wikilinks: outgoing.sorted(),
        backlinks: backlinks.sorted(),
        relatedMemoryIDs: relatedMemories.sorted()
      )
    }) else {
      throw ArisooError.notFound("Wiki page not found: \(relativePath)")
    }
    return detail
  }

  private func readPage(rootFD: Int32, relativePath: String) throws -> String {
    let parts = try validateRelativeMarkdownParts(relativePath)

    var dirFD = dup(rootFD)
    guard dirFD >= 0 else {
      throw mapOpenError(errno, path: relativePath, isFinal: false)
    }
    defer { close(dirFD) }

    for comp in parts.dropLast() {
      let nextFD = openat(dirFD, comp, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      guard nextFD >= 0 else {
        throw mapOpenError(errno, path: comp, isFinal: false)
      }
      close(dirFD)
      dirFD = nextFD
    }

    let fileName = parts[parts.count - 1]
    var preStat = stat()
    guard fstatat(dirFD, fileName, &preStat, AT_SYMLINK_NOFOLLOW) == 0 else {
      throw mapOpenError(errno, path: relativePath, isFinal: true)
    }
    guard (preStat.st_mode & S_IFMT) != S_IFLNK else {
      throw ArisooError.securityViolation("Symlinks are forbidden inside WikiVault: \(fileName)")
    }
    guard (preStat.st_mode & S_IFMT) == S_IFREG else {
      throw ArisooError.securityViolation("Wiki page target is not a regular file.")
    }

    let fileFD = openat(dirFD, fileName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
    guard fileFD >= 0 else {
      throw mapOpenError(errno, path: relativePath, isFinal: true)
    }
    defer { close(fileFD) }

    var fdStat = stat()
    guard fstat(fileFD, &fdStat) == 0 else {
      throw ArisooError.securityViolation("Failed to stat opened Wiki page descriptor.")
    }
    guard (fdStat.st_mode & S_IFMT) == S_IFREG,
      fdStat.st_dev == preStat.st_dev,
      fdStat.st_ino == preStat.st_ino
    else {
      throw ArisooError.securityViolation("Wiki page file identity changed during open.")
    }

    let maxBytes = 4 * 1024 * 1024
    guard fdStat.st_size >= 0 && Int64(fdStat.st_size) <= Int64(maxBytes) else {
      throw ArisooError.invalidData("Wiki page exceeds size limit.")
    }

    let data = try Self.readAll(from: fileFD, maxBytes: maxBytes)
    guard let text = String(data: data, encoding: .utf8), !text.utf8.contains(0) else {
      throw ArisooError.invalidData("Wiki page is invalid UTF-8 or contains NUL bytes.")
    }
    return text
  }

  /// Safe local case-insensitive search across all contained Markdown pages (including `notes/`).
  public func search(query: String, limit: Int = 20) throws -> [SearchHit] {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
      .precomposedStringWithCanonicalMapping.lowercased()
    guard !needle.isEmpty else { return [] }
    let tokens = needle.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    let cap = max(1, min(100, limit))
    return try rootAnchor.withExistingRootFD { rootFD in
      var hits: [SearchHit] = []
      for rel in try Self.listMarkdownRelativePaths(rootFD: rootFD, includeNotes: includeNotes) {
        guard let content = try? readPage(rootFD: rootFD, relativePath: rel) else { continue }
        let parsed = Self.parsePage(relativePath: rel, content: content)
        let haystack = (parsed.title + "\n" + parsed.body).precomposedStringWithCanonicalMapping.lowercased()
        var score = 0
        for token in tokens {
          if parsed.title.lowercased().contains(token) { score += 5 }
          if haystack.contains(token) { score += 1 }
        }
        guard score > 0 else { continue }
        let snippet = Self.makeSnippet(body: parsed.body, token: tokens.first ?? needle)
        hits.append(SearchHit(
          path: rel, title: parsed.title, type: parsed.typeString, snippet: snippet, score: score))
      }
      return hits.sorted { ($0.score, $1.path) > ($1.score, $0.path) }.prefix(cap).map { $0 }
    } ?? []
  }

  /// Lints vault pages for broken wikilinks, orphans, duplicate titles, missing frontmatter,
  /// stale claims, and contradictions.
  public func lint(staleAfterDays: Int = 90, now: Date = .now) throws -> LintReport {
    var pages: [ParsedPage] = []
    var slugIndex: [String: [ParsedPage]] = [:]
    var titleIndex: [String: [ParsedPage]] = [:]

    try rootAnchor.withExistingRootFD { rootFD in
      for rel in try Self.listMarkdownRelativePaths(rootFD: rootFD, includeNotes: includeNotes) {
        let content = try readPage(rootFD: rootFD, relativePath: rel)
        let page = Self.parsePage(relativePath: rel, content: content)
        pages.append(page)
        slugIndex[page.slug.lowercased(), default: []].append(page)
        let normTitle = page.title.precomposedStringWithCanonicalMapping.lowercased()
        titleIndex[normTitle, default: []].append(page)
      }
    }

    var brokenLinks: [LintIssue] = []
    var incomingCount: [String: Int] = [:]
    var duplicateTitles: [LintIssue] = []
    var missingFrontmatter: [LintIssue] = []
    var staleClaims: [LintIssue] = []
    var contradictions: [LintIssue] = []

    let requiredFM = ["type", "title", "tenant", "scope"]
    let staleCutoff = now.addingTimeInterval(-Double(max(1, staleAfterDays)) * 86_400.0)
    let iso = ISO8601DateFormatter()

    for (_, group) in titleIndex.sorted(by: { $0.key < $1.key }) where group.count > 1 {
      duplicateTitles.append(LintIssue(
        page: group.map(\.path).joined(separator: ", "),
        detail: "Duplicate title '\(group[0].title)' across \(group.count) pages."))
    }

    for page in pages {
      let missing = requiredFM.filter { page.frontmatter[$0]?.isEmpty ?? true }
      if !missing.isEmpty {
        missingFrontmatter.append(LintIssue(
          page: page.path,
          detail: "Missing required frontmatter key(s): \(missing.joined(separator: ", "))."))
      }
      if let updatedRaw = page.frontmatter["updated_at"],
        let updatedDate = iso.date(from: updatedRaw),
        updatedDate < staleCutoff
      {
        staleClaims.append(LintIssue(
          page: page.path,
          detail: "Page updated_at '\(updatedRaw)' is older than \(staleAfterDays) days."))
      }

      for link in page.wikilinks {
        let key = Self.normalizeLinkTarget(link)
        if let targets = slugIndex[key], let target = targets.first {
          incomingCount[target.path, default: 0] += 1
        } else if let targets = titleIndex[key], let target = targets.first {
          incomingCount[target.path, default: 0] += 1
        } else {
          brokenLinks.append(LintIssue(page: page.path, detail: "Broken wikilink '[[\(link)]]'."))
        }
      }

      // Contradiction check 1: explicit `conflicts_with` frontmatter entries.
      for conflict in page.arrayField("conflicts_with") {
        contradictions.append(LintIssue(
          page: page.path, detail: "Declared conflict with '\(conflict)'."))
      }

      // Contradiction check 2: multiple active claims with same attribute and different values.
      var activeClaims: [String: Set<String>] = [:]
      for raw in page.arrayField("claims") {
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3 else { continue }
        let attr = parts[0].lowercased()
        let val = parts[1]
        let status = parts[2].lowercased()
        if status == "active" {
          activeClaims[attr, default: []].insert(val)
        }
      }
      for (attr, values) in activeClaims.sorted(by: { $0.key < $1.key }) where values.count > 1 {
        contradictions.append(LintIssue(
          page: page.path,
          detail: "Contradicting active values for '\(attr)': \(values.sorted().joined(separator: " vs "))."))
      }
    }

    let exemptOrphans: Set<String> = ["index.md", "log.md", "schema.md", "purpose.md"]
    var orphanPages: [LintIssue] = []
    for page in pages where !exemptOrphans.contains(page.path) {
      if (incomingCount[page.path] ?? 0) == 0 {
        orphanPages.append(LintIssue(page: page.path, detail: "No incoming wikilinks."))
      }
    }

    return LintReport(
      totalPages: pages.count,
      brokenLinks: brokenLinks,
      orphanPages: orphanPages,
      duplicateTitles: duplicateTitles,
      missingFrontmatter: missingFrontmatter,
      staleClaims: staleClaims,
      contradictions: contradictions
    )
  }

  /// Builds a typed knowledge graph with connected-component communities & structural insights.
  public func buildGraph() throws -> Graph {
    var pages: [ParsedPage] = []
    var bySlug: [String: ParsedPage] = [:]
    var byTitle: [String: ParsedPage] = [:]

    try rootAnchor.withExistingRootFD { rootFD in
      for rel in try Self.listMarkdownRelativePaths(rootFD: rootFD, includeNotes: includeNotes) {
        let content = try readPage(rootFD: rootFD, relativePath: rel)
        let page = Self.parsePage(relativePath: rel, content: content)
        pages.append(page)
        bySlug[page.slug.lowercased()] = page
        byTitle[page.title.precomposedStringWithCanonicalMapping.lowercased()] = page
      }
    }

    var edges: [GraphEdge] = []
    var edgeSeen = Set<String>()
    var unresolved: [String: Int] = [:]
    var adj: [String: Set<String>] = [:]

    func addEdge(source: String, target: String, type: EdgeType) {
      guard source != target else { return }
      let key = "\(source)->\(target):\(type.rawValue)"
      guard edgeSeen.insert(key).inserted else { return }
      edges.append(GraphEdge(source: source, target: target, type: type))
      adj[source, default: []].insert(target)
      adj[target, default: []].insert(source)
    }

    for page in pages {
      for link in page.wikilinks {
        let key = Self.normalizeLinkTarget(link)
        if let target = bySlug[key] ?? byTitle[key] {
          let edgeType: EdgeType
          if target.nodeType == .source {
            edgeType = .evidence
          } else if target.nodeType == .semantic {
            edgeType = .semantic
          } else {
            edgeType = .wikilink
          }
          addEdge(source: page.path, target: target.path, type: edgeType)
        } else {
          unresolved[link, default: 0] += 1
        }
      }
      for sup in page.arrayField("supersedes") {
        let key = Self.normalizeLinkTarget(sup)
        if let target = bySlug[key] ?? byTitle[key] {
          addEdge(source: page.path, target: target.path, type: .supersedes)
        }
      }
    }

    // Connected components community detection.
    var visited = Set<String>()
    var communityOf: [String: Int] = [:]
    var communityMembers: [Int: [ParsedPage]] = [:]
    var nextCommID = 0
    let pageMap = Dictionary(uniqueKeysWithValues: pages.map { ($0.path, $0) })

    for page in pages.sorted(by: { $0.path < $1.path }) where !visited.contains(page.path) {
      var queue = [page.path]
      visited.insert(page.path)
      let cid = nextCommID
      nextCommID += 1
      while !queue.isEmpty {
        let current = queue.removeFirst()
        communityOf[current] = cid
        if let p = pageMap[current] {
          communityMembers[cid, default: []].append(p)
        }
        for neighbor in (adj[current] ?? []).sorted() where !visited.contains(neighbor) {
          visited.insert(neighbor)
          queue.append(neighbor)
        }
      }
    }

    var communityLabels: [Int: String] = [:]
    for (cid, members) in communityMembers {
      var typeCounts: [String: Int] = [:]
      for m in members { typeCounts[m.nodeType.rawValue, default: 0] += 1 }
      let dominant = typeCounts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.first?.key ?? "general"
      communityLabels[cid] = "\(dominant)-\(cid)"
    }

    let nodes = pages.map { page -> GraphNode in
      let cid = communityOf[page.path] ?? 0
      return GraphNode(
        id: page.path,
        path: page.path,
        title: page.title,
        type: page.nodeType,
        communityID: cid,
        communityLabel: communityLabels[cid] ?? "general",
        degree: adj[page.path]?.count ?? 0,
        tags: page.arrayField("tags")
      )
    }.sorted { $0.id < $1.id }

    let nodeMap = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })

    let hubs = nodes.sorted { ($0.degree, $1.id) > ($1.degree, $0.id) }.prefix(10).map { $0 }

    // Surprising cross-cluster links: connect nodes from different folder/type clusters.
    let surprising = edges.compactMap { edge -> SurprisingLink? in
      guard let a = nodeMap[edge.source], let b = nodeMap[edge.target] else { return nil }
      let clusterA = a.path.contains("/") ? String(a.path.split(separator: "/")[0]) : a.type.rawValue
      let clusterB = b.path.contains("/") ? String(b.path.split(separator: "/")[0]) : b.type.rawValue
      guard clusterA != clusterB else { return nil }
      return SurprisingLink(
        source: edge.source, target: edge.target,
        sourceCluster: clusterA, targetCluster: clusterB, edgeType: edge.type)
    }

    let orphans = nodes.filter {
      $0.degree == 0 && !["index.md", "log.md", "schema.md", "purpose.md"].contains($0.path)
    }.map(\.path)
    let topUnresolved = unresolved.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(20).map(\.key)

    return Graph(
      nodes: nodes,
      edges: edges,
      communityCount: nextCommID,
      insights: Insights(
        hubs: hubs,
        surprisingCrossClusterLinks: Array(surprising.prefix(25)),
        knowledgeGaps: orphans,
        unresolvedTargets: topUnresolved
      )
    )
  }

  // MARK: - Helpers

  private func validateRelativeMarkdownParts(_ relativePath: String) throws -> [String] {
    let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.utf8.contains(0) else {
      throw ArisooError.securityViolation("Wiki page path must be a relative path inside the vault.")
    }
    let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard !parts.isEmpty,
      !parts.contains(""),
      !parts.contains(".."),
      !parts.contains(".")
    else {
      throw ArisooError.securityViolation("Path traversal is forbidden in WikiVault.")
    }
    if parts[0].lowercased() == "tenants" {
      throw ArisooError.securityViolation("Shared vault operations cannot access tenant vaults.")
    }
    if !includeNotes && parts[0].lowercased() == "notes" {
      throw ArisooError.securityViolation("Access to human notes is disabled for this vault view.")
    }
    guard trimmed.lowercased().hasSuffix(".md") else {
      throw ArisooError.securityViolation("WikiVault only reads .md pages.")
    }
    return parts
  }

  private func mapOpenError(_ err: Int32, path: String, isFinal: Bool) -> ArisooError {
    switch err {
    case ELOOP:
      return ArisooError.securityViolation("Symlinks are forbidden inside WikiVault: \(path)")
    case ENOENT:
      return ArisooError.notFound("Wiki page not found: \(path)")
    case ENOTDIR:
      return ArisooError.securityViolation(
        isFinal ? "Wiki page target is not a regular file." : "Wiki page parent is not a directory."
      )
    default:
      return ArisooError.securityViolation("Failed to open Wiki page '\(path)' (errno \(err)).")
    }
  }

  private static func readAll(from fd: Int32, maxBytes: Int) throws -> Data {
    var result = Data()
    var buffer = [UInt8](repeating: 0, count: 32 * 1024)
    while true {
      let n = buffer.withUnsafeMutableBytes { ptr -> Int in
        read(fd, ptr.baseAddress, ptr.count)
      }
      if n > 0 {
        if result.count + n > maxBytes {
          throw ArisooError.invalidData("Wiki page exceeds size limit.")
        }
        result.append(contentsOf: buffer[0..<n])
      } else if n == 0 {
        break
      } else {
        if errno == EINTR { continue }
        throw ArisooError.invalidData("Failed reading Wiki page (errno \(errno)).")
      }
    }
    return result
  }

  private static func normalizedDirectoryURL(_ url: URL) -> URL {
    let standardized = url.standardizedFileURL
    let p = standardized.path
    if p.count > 1 && p.hasSuffix("/") {
      let trimmed = p.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      return URL(fileURLWithPath: "/" + trimmed, isDirectory: true)
    }
    return standardized
  }

  private enum SwapMode {
    case renameSwap
    case movedBackup(String)
  }

  private enum SwapRecord {
    case swapped(name: String, mode: SwapMode)
    case installedNew(name: String)
  }

  private static func listDirectoryEntries(dirFD: Int32) throws -> [String] {
    let dupFD = dup(dirFD)
    guard dupFD >= 0 else {
      throw ArisooError.executionFailed("Failed to duplicate WikiVault directory descriptor (errno \(errno)).")
    }
    guard let dir = fdopendir(dupFD) else {
      let err = errno
      close(dupFD)
      throw ArisooError.executionFailed("Failed to open WikiVault directory stream (errno \(err)).")
    }
    defer { closedir(dir) }
    rewinddir(dir)
    var names: [String] = []
    while true {
      errno = 0
      guard let entry = readdir(dir) else {
        if errno != 0 {
          throw ArisooError.executionFailed("Failed to read WikiVault directory entry (errno \(errno)).")
        }
        break
      }
      let name = withUnsafePointer(to: entry.pointee.d_name) { ptr in
        ptr.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) {
          String(cString: $0)
        }
      }
      if name == "." || name == ".." { continue }
      names.append(name)
    }
    return names.sorted()
  }

  private static func removeEntryRecursive(parentFD: Int32, name: String) {
    var st = stat()
    guard fstatat(parentFD, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { return }
    if (st.st_mode & S_IFMT) == S_IFDIR {
      let childFD = openat(parentFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      if childFD >= 0 {
        let names = (try? listDirectoryEntries(dirFD: childFD)) ?? []
        for childName in names {
          removeEntryRecursive(parentFD: childFD, name: childName)
        }
        close(childFD)
      }
      _ = unlinkat(parentFD, name, AT_REMOVEDIR)
    } else {
      _ = unlinkat(parentFD, name, 0)
    }
  }

  private static func listHumanNotePaths(rootFD: Int32) throws -> [String] {
    let notesFD = openat(rootFD, "notes", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard notesFD >= 0 else {
      if errno == ELOOP {
        throw ArisooError.securityViolation("Symlinks are forbidden inside WikiVault: notes")
      }
      return []
    }
    defer { close(notesFD) }
    var results: [String] = []
    try walkMarkdownFD(dirFD: notesFD, prefix: "notes", depth: 1, includeNotes: true, results: &results)
    return results.sorted()
  }

  private static func listMarkdownRelativePaths(rootFD: Int32, includeNotes: Bool) throws -> [String] {
    var results: [String] = []
    try walkMarkdownFD(dirFD: rootFD, prefix: "", depth: 0, includeNotes: includeNotes, results: &results)
    return results.sorted()
  }

  private static func walkMarkdownFD(
    dirFD: Int32, prefix: String, depth: Int, includeNotes: Bool, results: inout [String]
  ) throws {
    let entries = try listDirectoryEntries(dirFD: dirFD)
    for name in entries {
      if name.hasPrefix(".") { continue }
      if depth == 0 {
        let lower = name.lowercased()
        if lower == "tenants" || (!includeNotes && lower == "notes") {
          continue
        }
      }
      var st = stat()
      guard fstatat(dirFD, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
      let mode = st.st_mode & S_IFMT
      if mode == S_IFLNK { continue }
      let rel = prefix.isEmpty ? name : "\(prefix)/\(name)"
      if mode == S_IFDIR {
        let childFD = openat(dirFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard childFD >= 0 else { continue }
        defer { close(childFD) }
        try walkMarkdownFD(dirFD: childFD, prefix: rel, depth: depth + 1, includeNotes: includeNotes, results: &results)
      } else if mode == S_IFREG, name.lowercased().hasSuffix(".md") {
        results.append(rel)
      }
    }
  }

  private static func writeStagedFile(stagingFD: Int32, relativePath: String, content: String) throws {
    let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard !parts.isEmpty, !parts.contains(""), !parts.contains(".."), !parts.contains(".") else {
      throw ArisooError.securityViolation("Invalid staged Wiki path: \(relativePath)")
    }
    var dirFD = dup(stagingFD)
    guard dirFD >= 0 else {
      throw ArisooError.executionFailed("Failed to duplicate staging directory descriptor (errno \(errno)).")
    }
    defer { close(dirFD) }

    for comp in parts.dropLast() {
      if mkdirat(dirFD, comp, 0o755) != 0 && errno != EEXIST {
        throw ArisooError.executionFailed("Failed to create staged directory '\(comp)' (errno \(errno)).")
      }
      let nextFD = openat(dirFD, comp, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
      guard nextFD >= 0 else {
        throw ArisooError.securityViolation("Failed to open staged directory '\(comp)' (errno \(errno)).")
      }
      close(dirFD)
      dirFD = nextFD
    }

    let fileName = parts[parts.count - 1]
    let fileFD = openat(dirFD, fileName, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, 0o644)
    guard fileFD >= 0 else {
      if errno == ELOOP {
        throw ArisooError.securityViolation("Symlinks are forbidden inside WikiVault: \(fileName)")
      }
      throw ArisooError.executionFailed("Failed to create staged Wiki page '\(relativePath)' (errno \(errno)).")
    }
    defer { close(fileFD) }

    let data = Data(content.utf8)
    try data.withUnsafeBytes { raw in
      guard let base = raw.baseAddress else { return }
      var written = 0
      while written < raw.count {
        let n = write(fileFD, base.advanced(by: written), raw.count - written)
        if n > 0 {
          written += n
        } else if n < 0 && errno == EINTR {
          continue
        } else {
          throw ArisooError.executionFailed("Failed writing staged Wiki page '\(relativePath)' (errno \(errno)).")
        }
      }
    }
  }

  private static func atomicSwapEntry(
    name: String, isDirectory: Bool, stagingFD: Int32, rootFD: Int32,
    preserveStaging: inout Bool
  ) throws -> SwapRecord {
    var st = stat()
    if fstatat(rootFD, name, &st, AT_SYMLINK_NOFOLLOW) == 0 {
      let mode = st.st_mode & S_IFMT
      if mode == S_IFLNK {
        throw ArisooError.securityViolation("Symlinks are forbidden inside WikiVault: \(name)")
      }
      let expectedMode = isDirectory ? S_IFDIR : S_IFREG
      guard mode == expectedMode else {
        throw ArisooError.securityViolation(
          "Unexpected file type for managed Wiki entry '\(name)'."
        )
      }
      if renameatx_np(stagingFD, name, rootFD, name, UInt32(RENAME_SWAP)) == 0 {
        return .swapped(name: name, mode: .renameSwap)
      }
      let err = errno
      if err == ENOTSUP || err == EINVAL {
        let backupName = "old-\(name)-\(UUID().uuidString)"
        guard renameat(rootFD, name, stagingFD, backupName) == 0 else {
          throw ArisooError.executionFailed("Failed to back up managed entry '\(name)' (errno \(errno)).")
        }
        if renameat(stagingFD, name, rootFD, name) != 0 {
          let moveErr = errno
          if renameat(stagingFD, backupName, rootFD, name) != 0 {
            let restoreErr = errno
            preserveStaging = true
            throw ArisooError.executionFailed(
              "Failed to swap managed entry '\(name)' (errno \(moveErr)); failed to restore backup '\(backupName)' (errno \(restoreErr))."
            )
          }
          throw ArisooError.executionFailed("Failed to swap managed entry '\(name)' (errno \(moveErr)).")
        }
        return .swapped(name: name, mode: .movedBackup(backupName))
      }
      throw ArisooError.executionFailed("Failed to atomically swap '\(name)' (errno \(err)).")
    } else if errno == ENOENT {
      guard renameat(stagingFD, name, rootFD, name) == 0 else {
        throw ArisooError.executionFailed("Failed to install managed entry '\(name)' (errno \(errno)).")
      }
      return .installedNew(name: name)
    } else {
      throw ArisooError.executionFailed("Failed to inspect managed entry '\(name)' (errno \(errno)).")
    }
  }

  private static func rollbackSwaps(
    _ journal: [SwapRecord],
    stagingFD: Int32,
    rootFD: Int32,
    failBeforeRollingBack: String? = nil
  ) -> [String] {
    var errors: [String] = []
    for record in journal.reversed() {
      switch record {
      case .swapped(let name, .renameSwap):
        if failBeforeRollingBack == name {
          errors.append("Simulated rollback failure for '\(name)'")
          continue
        }
        if renameatx_np(stagingFD, name, rootFD, name, UInt32(RENAME_SWAP)) != 0 {
          errors.append("Failed to roll back swapped entry '\(name)' (errno \(errno))")
        }
      case .swapped(let name, .movedBackup(let backupName)):
        if failBeforeRollingBack == name {
          errors.append("Simulated rollback failure for '\(name)'")
          continue
        }
        if renameat(rootFD, name, stagingFD, name) != 0 {
          errors.append("Failed to move new entry '\(name)' back to staging (errno \(errno))")
        }
        if renameat(stagingFD, backupName, rootFD, name) != 0 {
          errors.append("Failed to restore backup '\(backupName)' to '\(name)' (errno \(errno))")
        }
      case .installedNew(let name):
        if failBeforeRollingBack == name {
          errors.append("Simulated rollback failure for '\(name)'")
          continue
        }
        if renameat(rootFD, name, stagingFD, name) != 0 {
          errors.append("Failed to remove newly installed entry '\(name)' (errno \(errno))")
        }
      }
    }
    return errors
  }

  private static func renderFrontmatter(
    type: String, title: String, tenant: String, scope: String,
    sources: [String], evidenceRefs: [String], updatedAt: String, tags: [String],
    extraArrays: [String: [String]] = [:]
  ) -> String {
    var lines = [
      "---",
      "type: \(yamlQuote(type))",
      "title: \(yamlQuote(title))",
      "tenant: \(yamlQuote(tenant))",
      "scope: \(yamlQuote(scope))",
      "sources: \(yamlStringArray(sources))",
      "evidence_refs: \(yamlStringArray(evidenceRefs))",
      "updated_at: \(yamlQuote(updatedAt))",
      "tags: \(yamlStringArray(tags))",
    ]
    for (k, v) in extraArrays.sorted(by: { $0.key < $1.key }) {
      lines.append("\(k): \(yamlStringArray(v))")
    }
    lines.append("---")
    return lines.joined(separator: "\n") + "\n"
  }

  private static func yamlQuote(_ raw: String) -> String {
    let cleaned = UntrustedTextSanitizer.sanitize(raw)
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
      .replacingOccurrences(of: "\n", with: " ")
    return "\"\(cleaned)\""
  }

  private static func yamlStringArray(_ items: [String]) -> String {
    "[" + items.map(yamlQuote).joined(separator: ", ") + "]"
  }

  /// Deterministic collision-free slug for semantic concept pages.
  public static func semanticConceptSlug(domain: String, id: String) -> String {
    let domainSlug = safeSlug(domain, maxLength: 90)
    let idSlug = safeSlug(id, maxLength: 90)
    let hash = shortHash("\(domain)\u{0}\(id)")
    return "\(domainSlug)__\(idSlug)-\(hash)"
  }

  /// Deterministic collision-free slug for artesian concept summary pages.
  public static func artesianConceptSlug(_ slug: String) -> String {
    "\(safeSlug(slug, maxLength: 110))-\(shortHash("artesian\u{0}\(slug)"))"
  }

  private static func shortHash(_ raw: String) -> String {
    let digest = SHA256.hash(data: Data(raw.utf8))
    return digest.prefix(4).map { String(format: "%02x", $0) }.joined()
  }

  private static func safeSlug(_ raw: String, maxLength: Int = 120) -> String {
    let cleaned = raw.precomposedStringWithCanonicalMapping.lowercased()
    var out = ""
    for ch in cleaned {
      if ch.isLetter || ch.isNumber || ch == "-" || ch == "_" {
        out.append(ch)
      } else if ch == " " || ch == "/" || ch == "." || ch == ":" {
        if !out.hasSuffix("-") { out.append("-") }
      }
    }
    let trimmed = out.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return trimmed.isEmpty ? "page" : String(trimmed.prefix(maxLength))
  }

  private static func cleanLine(_ raw: String) -> String {
    UntrustedTextSanitizer.sanitize(raw).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
  }

  private static func isoString(_ date: Date) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f.string(from: date)
  }

  private struct ParsedPage {
    let path: String
    let slug: String
    let title: String
    let typeString: String
    let nodeType: NodeType
    let frontmatter: [String: String]
    let arrayValues: [String: [String]]
    let body: String
    let wikilinks: [String]

    func arrayField(_ key: String) -> [String] {
      arrayValues[key] ?? []
    }
  }

  private static func parsePage(relativePath: String, content: String) -> ParsedPage {
    let slug = URL(fileURLWithPath: relativePath).deletingPathExtension().lastPathComponent
    var frontmatter: [String: String] = [:]
    var arrays: [String: [String]] = [:]
    var body = content

    if content.hasPrefix("---\n"),
      let endRange = content.range(of: "\n---\n", range: content.index(content.startIndex, offsetBy: 4)..<content.endIndex)
    {
      let fmText = String(content[content.index(content.startIndex, offsetBy: 4)..<endRange.lowerBound])
      body = String(content[endRange.upperBound...])
      for line in fmText.split(separator: "\n") {
        let s = line.trimmingCharacters(in: .whitespaces)
        guard let colon = s.firstIndex(of: ":") else { continue }
        let key = s[..<colon].trimmingCharacters(in: .whitespaces)
        let val = s[s.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        if val.hasPrefix("[") && val.hasSuffix("]") {
          let inner = val.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
          let parsed: [String]
          if inner.isEmpty {
            parsed = []
          } else {
            parsed = splitQuotedArray(inner).map(unquote).filter { !$0.isEmpty }
          }
          arrays[key] = parsed
          frontmatter[key] = parsed.joined(separator: ",")
        } else {
          frontmatter[key] = unquote(val)
        }
      }
    }

    let typeStr = frontmatter["type"] ?? inferType(from: relativePath).rawValue
    let nodeType = NodeType(rawValue: typeStr) ?? inferType(from: relativePath)
    let title = frontmatter["title"].flatMap({ $0.isEmpty ? nil : $0 }) ?? slug
    let links = extractWikilinks(from: body)

    return ParsedPage(
      path: relativePath, slug: slug, title: title, typeString: typeStr,
      nodeType: nodeType, frontmatter: frontmatter, arrayValues: arrays,
      body: body, wikilinks: links)
  }

  private static func inferType(from path: String) -> NodeType {
    if path.hasPrefix("entities/") { return .entity }
    if path.hasPrefix("concepts/") { return .concept }
    if path.hasPrefix("sources/") { return .source }
    if path.hasPrefix("notes/") { return .note }
    return .overview
  }

  private static func splitQuotedArray(_ inner: String) -> [String] {
    var result: [String] = []
    var current = ""
    var inDouble = false
    var escaped = false
    for ch in inner {
      if escaped {
        current.append(ch)
        escaped = false
        continue
      }
      if inDouble {
        current.append(ch)
        if ch == "\\" { escaped = true } else if ch == "\"" { inDouble = false }
        continue
      }
      if ch == "\"" {
        inDouble = true
        current.append(ch)
      } else if ch == "," {
        result.append(current.trimmingCharacters(in: .whitespaces))
        current = ""
      } else {
        current.append(ch)
      }
    }
    if !current.trimmingCharacters(in: .whitespaces).isEmpty {
      result.append(current.trimmingCharacters(in: .whitespaces))
    }
    return result
  }

  private static func unquote(_ raw: String) -> String {
    if raw.count >= 2, raw.hasPrefix("\""), raw.hasSuffix("\"") {
      return String(raw.dropFirst().dropLast())
        .replacingOccurrences(of: "\\\"", with: "\"")
        .replacingOccurrences(of: "\\\\", with: "\\")
    }
    if raw.count >= 2, raw.hasPrefix("'"), raw.hasSuffix("'") {
      return String(raw.dropFirst().dropLast())
    }
    return raw
  }

  private static func extractWikilinks(from body: String) -> [String] {
    var result: [String] = []
    var inFence = false
    for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.hasPrefix("```") {
        inFence.toggle()
        continue
      }
      if inFence { continue }
      let s = String(line)
      var searchStart = s.startIndex
      while let open = s.range(of: "[[", range: searchStart..<s.endIndex),
        let close = s.range(of: "]]", range: open.upperBound..<s.endIndex)
      {
        let raw = String(s[open.upperBound..<close.lowerBound])
        let target = raw.split(separator: "|", maxSplits: 1).first.map(String.init) ?? raw
        let clean = target.trimmingCharacters(in: .whitespaces)
        if !clean.isEmpty { result.append(clean) }
        searchStart = close.upperBound
      }
    }
    return result
  }

  private static func normalizeLinkTarget(_ raw: String) -> String {
    let noAnchor = raw.split(separator: "#", maxSplits: 1).first.map(String.init) ?? raw
    let last = URL(fileURLWithPath: noAnchor).deletingPathExtension().lastPathComponent
    return last.precomposedStringWithCanonicalMapping.lowercased()
  }

  private static func makeSnippet(body: String, token: String) -> String {
    let flat = body.replacingOccurrences(of: "\n", with: " ")
    let lower = flat.lowercased()
    if let range = lower.range(of: token) {
      let startOffset = max(0, flat.distance(from: flat.startIndex, to: range.lowerBound) - 40)
      let start = flat.index(flat.startIndex, offsetBy: startOffset)
      let end = flat.index(start, offsetBy: min(160, flat.distance(from: start, to: flat.endIndex)))
      return String(flat[start..<end]).trimmingCharacters(in: .whitespaces)
    }
    return String(flat.prefix(160)).trimmingCharacters(in: .whitespaces)
  }
}
