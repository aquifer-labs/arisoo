import ArisooCore
import Foundation
import SQLite3

/// Capabilities advertised by a pluggable `MemoryProvider` so UI & API adapt cleanly.
public struct MemoryProviderCapabilities: Sendable, Codable, Equatable {
  public var graph: Bool
  public var workItems: Bool
  public var dreams: Bool
  public var okfTiers: Bool
  public var timeline: Bool
  public var write: Bool

  public init(
    graph: Bool = false,
    workItems: Bool = false,
    dreams: Bool = false,
    okfTiers: Bool = false,
    timeline: Bool = false,
    write: Bool = false
  ) {
    self.graph = graph
    self.workItems = workItems
    self.dreams = dreams
    self.okfTiers = okfTiers
    self.timeline = timeline
    self.write = write
  }

  enum CodingKeys: String, CodingKey {
    case graph, dreams, timeline, write
    case workItems = "work_items"
    case okfTiers = "okf_tiers"
  }

  public static let full = MemoryProviderCapabilities(
    graph: true, workItems: true, dreams: true, okfTiers: true, timeline: true, write: true
  )
}

/// Public API descriptor returned by `GET /api/memory/providers`.
public struct MemoryProviderDescriptor: Sendable, Codable, Equatable {
  public var id: String
  public var kind: String
  public var displayName: String
  public var recommended: Bool
  public var isDefault: Bool
  public var available: Bool
  public var capabilities: MemoryProviderCapabilities
  public var collections: [String]
  public var detail: String?

  public init(
    id: String,
    kind: String,
    displayName: String,
    recommended: Bool = false,
    isDefault: Bool = false,
    available: Bool = true,
    capabilities: MemoryProviderCapabilities,
    collections: [String] = [],
    detail: String? = nil
  ) {
    self.id = id
    self.kind = kind
    self.displayName = displayName
    self.recommended = recommended
    self.isDefault = isDefault
    self.available = available
    self.capabilities = capabilities
    self.collections = collections
    self.detail = detail
  }

  enum CodingKeys: String, CodingKey {
    case id, kind, recommended, available, capabilities, collections, detail
    case displayName = "display_name"
    case isDefault = "is_default"
  }
}

/// Universal pluggable memory backend contract (open to any backend; Artesian recommended).
public protocol MemoryProvider: Sendable {
  var id: String { get }
  var kind: String { get }
  var displayName: String { get }
  var recommended: Bool { get }
  var capabilities: MemoryProviderCapabilities { get }
  var store: any MemoryStoreProvider { get }
  func statusDetail() async -> (available: Bool, detail: String?)
  func telemetryDirectory() -> URL?
  func schedulerStatus() async -> ArtesianSchedulerStatus?
}

public extension MemoryProvider {
  var recommended: Bool { false }
  func statusDetail() async -> (available: Bool, detail: String?) { (true, nil) }
  func telemetryDirectory() -> URL? { nil }
  func schedulerStatus() async -> ArtesianSchedulerStatus? { nil }
}

/// Lightweight wrapper adapting any `MemoryStoreProvider` (e.g. `FileMemoryStore` or test mocks).
public struct StoreMemoryProviderAdapter: MemoryProvider {
  public let id: String
  public let kind: String
  public let displayName: String
  public let recommended: Bool
  public let capabilities: MemoryProviderCapabilities
  public let store: any MemoryStoreProvider
  private let statsDir: URL?

  public init(
    id: String = "default",
    kind: String = "local-json",
    displayName: String = "Local Memory",
    recommended: Bool = false,
    capabilities: MemoryProviderCapabilities = MemoryProviderCapabilities(
      graph: true, workItems: false, dreams: false, okfTiers: true, timeline: true, write: true
    ),
    store: any MemoryStoreProvider,
    telemetryDirectory: URL? = nil
  ) {
    self.id = id
    self.kind = kind
    self.displayName = displayName
    self.recommended = recommended
    self.capabilities = capabilities
    self.store = store
    self.statsDir = telemetryDirectory
  }

  public func telemetryDirectory() -> URL? { statsDir }
}

/// Registry resolving configured pluggable memory providers by id.
public actor MemoryProviderRegistry: Sendable {
  private let ordered: [any MemoryProvider]
  private let byID: [String: any MemoryProvider]
  public nonisolated let defaultProviderID: String

  public init(providers: [any MemoryProvider], defaultProviderID: String? = nil) {
    self.ordered = providers
    var map: [String: any MemoryProvider] = [:]
    for p in providers { map[p.id] = p }
    self.byID = map
    if let def = defaultProviderID, map[def] != nil {
      self.defaultProviderID = def
    } else {
      self.defaultProviderID = providers.first?.id ?? "default"
    }
  }

  public nonisolated func resolve(id: String?) -> (any MemoryProvider)? {
    guard let raw = id?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
      return byID[defaultProviderID] ?? ordered.first
    }
    return byID[raw]
  }

  public nonisolated func defaultProvider() -> (any MemoryProvider)? {
    byID[defaultProviderID] ?? ordered.first
  }

  public nonisolated var allProviders: [any MemoryProvider] { ordered }

  public func listDescriptors() async -> [MemoryProviderDescriptor] {
    var out: [MemoryProviderDescriptor] = []
    for provider in ordered {
      let st = await provider.statusDetail()
      out.append(MemoryProviderDescriptor(
        id: provider.id,
        kind: provider.kind,
        displayName: provider.displayName,
        recommended: provider.recommended,
        isDefault: provider.id == defaultProviderID,
        available: st.available,
        capabilities: provider.capabilities,
        collections: provider.store.configuredCollections,
        detail: st.detail
      ))
    }
    return out
  }

  /// Builds a registry from `ArisooConfig`. When `[[memory.providers]]` is omitted, preserves
  /// 100% backward compatibility with legacy `[memory]` Qdrant or local `FileMemoryStore`.
  public static func fromConfig(
    _ config: ArisooConfig,
    fallbackStore: (any MemoryStoreProvider)? = nil,
    telemetryDir: URL = ArtesianTelemetryReader.defaultDirectory
  ) -> MemoryProviderRegistry {
    var providers: [any MemoryProvider] = []
    var explicitDefault: String? = config.memory?.defaultProviderID

    if let mem = config.memory, !mem.providers.isEmpty {
      for entry in mem.providers where entry.enabled {
        let built = buildProvider(entry, memoryConfig: mem, config: config, telemetryDir: telemetryDir)
        if let built {
          providers.append(built)
          if entry.isDefault && explicitDefault == nil {
            explicitDefault = entry.id
          }
        }
      }
    } else if let mem = config.memory, let url = URL(string: mem.qdrantURL), !mem.collections.isEmpty {
      let store = QdrantMemoryStore(
        baseURL: url,
        collections: mem.collections,
        apiKeyEnv: mem.apiKeyEnv,
        apiKeyFile: mem.apiKeyFile,
        cliCommand: mem.cliCommand,
        allowedOrigins: mem.allowedOrigins,
        allowLoopbackHTTP: mem.allowLoopbackHTTP
      )
      providers.append(ArtesianQdrantProvider(
        id: "artesian-qdrant",
        displayName: "Artesian + Qdrant",
        store: store,
        cliCommand: mem.cliCommand,
        telemetryDir: telemetryDir
      ))
    }

    if providers.isEmpty, let fallbackStore {
      providers.append(StoreMemoryProviderAdapter(store: fallbackStore, telemetryDirectory: telemetryDir))
    }
    return MemoryProviderRegistry(providers: providers, defaultProviderID: explicitDefault)
  }

  private static func buildProvider(
    _ entry: MemoryProviderConfig,
    memoryConfig: MemoryConfig,
    config: ArisooConfig,
    telemetryDir: URL
  ) -> (any MemoryProvider)? {
    switch entry.kind.lowercased() {
    case "artesian-qdrant", "qdrant":
      let rawURL = entry.baseURL ?? memoryConfig.qdrantURL
      guard let url = URL(string: rawURL), !rawURL.isEmpty else { return nil }
      let cols = entry.collections.isEmpty ? memoryConfig.collections : entry.collections
      let cli = entry.cliCommand ?? memoryConfig.cliCommand
      let store = QdrantMemoryStore(
        baseURL: url,
        collections: cols,
        apiKeyEnv: entry.apiKeyEnv ?? memoryConfig.apiKeyEnv,
        apiKeyFile: entry.apiKeyFile ?? memoryConfig.apiKeyFile,
        cliCommand: cli,
        allowedOrigins: memoryConfig.allowedOrigins,
        allowLoopbackHTTP: memoryConfig.allowLoopbackHTTP,
        timeoutSeconds: entry.timeoutSeconds
      )
      return ArtesianQdrantProvider(
        id: entry.id,
        displayName: entry.displayName ?? "Artesian + Qdrant",
        store: store,
        cliCommand: cli,
        telemetryDir: telemetryDir
      )
    case "artesian-cli", "artesian-edge", "artesian-sqlite", "artesian-files":
      let backendMode = entry.backend ?? {
        switch entry.kind.lowercased() {
        case "artesian-edge": "edge"
        case "artesian-sqlite": "sqlite"
        case "artesian-files": "files"
        default: "edge"
        }
      }()
      let sqlitePath = entry.sqlitePath.map { config.resolvedPath($0) }
      let store = ArtesianCLIMemoryStore(
        cliCommand: entry.cliCommand ?? memoryConfig.cliCommand,
        backend: backendMode,
        collections: entry.collections,
        sqlitePath: sqlitePath
      )
      return ArtesianCLIProvider(
        id: entry.id,
        displayName: entry.displayName ?? "Artesian (\(backendMode))",
        backend: backendMode,
        store: store,
        cliCommand: entry.cliCommand ?? memoryConfig.cliCommand,
        telemetryDir: telemetryDir
      )
    case "openclaw-markdown", "openclaw", "markdown":
      let root = entry.rootPath.map { config.resolvedPath($0) }
        ?? ("~/.openclaw/workspace" as NSString).expandingTildeInPath
      let sqlitePath = entry.sqlitePath.map { config.resolvedPath($0) }
      let store = OpenClawMarkdownStore(
        rootURL: URL(fileURLWithPath: root, isDirectory: true),
        sqliteURL: sqlitePath.map { URL(fileURLWithPath: $0) }
      )
      return OpenClawMarkdownProvider(
        id: entry.id,
        displayName: entry.displayName ?? "OpenClaw Markdown",
        store: store
      )
    case "mem0-rest", "mem0", "hermes-honcho", "honcho", "generic-mcp", "mcp":
      guard let rawURL = entry.baseURL, let url = URL(string: rawURL) else { return nil }
      let normalizedKind: ExternalMemoryStore.Kind
      switch entry.kind.lowercased() {
      case "mem0-rest", "mem0": normalizedKind = .mem0REST
      case "hermes-honcho", "honcho": normalizedKind = .hermesHoncho
      default: normalizedKind = .genericMCP
      }
      let store = ExternalMemoryStore(
        kind: normalizedKind,
        baseURL: url,
        apiKeyEnv: entry.apiKeyEnv,
        apiKeyFile: entry.apiKeyFile,
        collections: entry.collections,
        timeoutSeconds: entry.timeoutSeconds
      )
      return ExternalMemoryProvider(
        id: entry.id,
        kind: normalizedKind.rawValue,
        displayName: entry.displayName ?? normalizedKind.displayLabel,
        store: store
      )
    default:
      return nil
    }
  }
}

// MARK: - 1. Artesian + Qdrant (Recommended Default #1)

public struct ArtesianQdrantProvider: MemoryProvider {
  public let id: String
  public let kind = "artesian-qdrant"
  public let displayName: String
  public let recommended = true
  public let capabilities: MemoryProviderCapabilities
  public let store: any MemoryStoreProvider
  private let cliCommand: String?
  private let statsDir: URL

  public init(
    id: String = "artesian-qdrant",
    displayName: String = "Artesian + Qdrant",
    store: QdrantMemoryStore,
    cliCommand: String? = nil,
    telemetryDir: URL = ArtesianTelemetryReader.defaultDirectory
  ) {
    self.id = id
    self.displayName = displayName
    self.store = store
    self.cliCommand = cliCommand
    self.statsDir = telemetryDir
    self.capabilities = MemoryProviderCapabilities(
      graph: true,
      workItems: true,
      dreams: true,
      okfTiers: true,
      timeline: true,
      write: !(cliCommand?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    )
  }

  public func statusDetail() async -> (available: Bool, detail: String?) {
    (true, "Recommended #1 · Qdrant + unified Artesian receipts")
  }

  public func telemetryDirectory() -> URL? { statsDir }

  public func schedulerStatus() async -> ArtesianSchedulerStatus? {
    await Task.detached(priority: .utility) { [cliCommand] in
      ArtesianSchedulerReader.readStatus(cliCommand: cliCommand)
    }.value
  }
}

// MARK: - 2. Artesian CLI / Edge / SQLite / Files (Recommended Default #2, Zero-Docker)

public struct ArtesianCLIProvider: MemoryProvider {
  public let id: String
  public let kind = "artesian-cli"
  public let displayName: String
  public let recommended = true
  public let backend: String
  public let capabilities: MemoryProviderCapabilities
  public let store: any MemoryStoreProvider
  private let cliCommand: String?
  private let statsDir: URL

  public init(
    id: String = "artesian-cli",
    displayName: String = "Artesian CLI",
    backend: String = "edge",
    store: ArtesianCLIMemoryStore,
    cliCommand: String? = nil,
    telemetryDir: URL = ArtesianTelemetryReader.defaultDirectory
  ) {
    self.id = id
    self.displayName = displayName
    self.backend = backend
    self.store = store
    self.cliCommand = cliCommand
    self.statsDir = telemetryDir
    self.capabilities = MemoryProviderCapabilities(
      graph: false,
      workItems: false,
      dreams: true,
      okfTiers: true,
      timeline: true,
      write: backend != "files"
    )
  }

  public func statusDetail() async -> (available: Bool, detail: String?) {
    let available = ArtesianCLIMemoryStore.resolveBinary(cliCommand) != nil
      || (backend == "files" && (store as? ArtesianCLIMemoryStore)?.hasSQLiteIndex == true)
    return (available, "Recommended #2 · Zero-Docker (\(backend))")
  }

  public func telemetryDirectory() -> URL? { statsDir }

  public func schedulerStatus() async -> ArtesianSchedulerStatus? {
    await Task.detached(priority: .utility) { [cliCommand] in
      ArtesianSchedulerReader.readStatus(cliCommand: cliCommand)
    }.value
  }
}

/// Zero-Docker adapter backing `artesian-edge`, `artesian-sqlite`, and `artesian-files` (`files_index.sqlite3`).
public actor ArtesianCLIMemoryStore: MemoryStoreProvider {
  private let cliCommand: String?
  private let backend: String
  private let collections: [String]
  private let sqlitePath: String?

  public nonisolated var configuredCollections: [String] { collections }
  public nonisolated var supportsLinkAndRetract: Bool { false }
  public nonisolated var hasSQLiteIndex: Bool {
    guard let sqlitePath else { return false }
    return FileManager.default.isReadableFile(atPath: sqlitePath)
  }

  public init(
    cliCommand: String? = nil,
    backend: String = "edge",
    collections: [String] = [],
    sqlitePath: String? = nil
  ) {
    self.cliCommand = cliCommand
    self.backend = backend.lowercased()
    self.collections = collections
    self.sqlitePath = sqlitePath
  }

  public static func resolveBinary(_ configured: String?) -> String? {
    let candidates = [
      configured?.trimmingCharacters(in: .whitespacesAndNewlines),
      "/opt/homebrew/bin/artesian",
      "/usr/local/bin/artesian",
      FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/artesian").path,
    ].compactMap { $0 }.filter { !$0.isEmpty }
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
  }

  public func search(namespace: String?, query: String, archived: Bool) async throws -> [MemoryEntry] {
    try await self.query(MemoryQuery(
      namespace: namespace,
      state: archived ? "archived" : "active",
      query: query,
      limit: 100
    )).items
  }

  public func query(_ filter: MemoryQuery) async throws -> MemorySearchPage {
    let entries: [MemoryEntry]
    if backend == "files", let sqlitePath, FileManager.default.isReadableFile(atPath: sqlitePath) {
      entries = Self.readFilesIndexSQLite(path: sqlitePath, query: filter.query, limit: filter.limit)
    } else if let bin = Self.resolveBinary(cliCommand) {
      entries = try Self.runCLISearch(bin: bin, backend: backend, filter: filter)
    } else {
      throw ArisooError.notFound("artesian binary not found for backend '\(backend)'.")
    }
    let filtered = entries.filter { entry in
      FileMemoryStore.matchesTier(
        filter.tier, tier: entry.tier, trustTier: entry.trustTier,
        okfTier: entry.okfTier, isDream: entry.isDream
      )
    }
    let slice = Array(filtered.dropFirst(filter.offset).prefix(filter.limit))
    return MemorySearchPage(
      items: slice,
      total: filtered.count,
      hasMore: filter.offset + slice.count < filtered.count,
      collections: collections.isEmpty ? [backend] : collections
    )
  }

  public func create(_ req: MemoryCreateRequest) async throws -> MemoryEntry {
    guard backend != "files" else {
      throw ArisooError.securityViolation("artesian-files index is read-only.")
    }
    guard let bin = Self.resolveBinary(cliCommand) else {
      throw ArisooError.notFound("artesian binary not found.")
    }
    var args = ["memory", "store", "--project", req.namespace]
    if let col = req.collection, !col.isEmpty { args += ["--collection", col] }
    if let title = req.title, !title.isEmpty { args += ["--title", title] }
    for tag in req.tags where !tag.isEmpty { args += ["--tag", tag] }
    args += ["--", req.content]
    let out = try Self.exec(bin: bin, args: args)
    let receipt = QdrantMemoryStore.extractCLIStoreReceipt(from: out)
    let idSource = receipt.id ?? UUID().uuidString.lowercased()
    return MemoryEntry(
      id: QdrantHelpers.deterministicUUID(for: idSource),
      namespace: req.namespace,
      title: req.title ?? QdrantHelpers.deriveTitle(from: req.content, fallback: backend),
      content: req.content,
      evidenceRef: req.evidenceRef,
      collection: req.collection ?? backend,
      tags: req.tags,
      recordKind: req.recordKind ?? "record",
      tier: req.tier ?? "long_term",
      createdAt: Date.now.ISO8601Format(),
      nodeID: receipt.nodeID
    )
  }

  public func revise(id: UUID, revision: UUID, content: String?, archive: Bool) async throws -> MemoryEntry {
    throw ArisooError.securityViolation("Direct revise is not supported on artesian-cli provider yet.")
  }

  public static func parseCLIJSON(_ data: Data, fallbackCollection: String) -> [MemoryEntry] {
    guard let parsed = try? JSONValue.parse(data: data) else { return [] }
    let rows: [JSONValue]
    if let arr = parsed.arrayValue {
      rows = arr
    } else if let obj = parsed.objectValue {
      rows = obj["items"]?.arrayValue ?? obj["results"]?.arrayValue ?? obj["memories"]?.arrayValue ?? []
    } else {
      rows = []
    }
    return rows.compactMap { row in
      guard let obj = row.objectValue else { return nil }
      let content = obj["content"]?.stringValue ?? obj["text"]?.stringValue ?? obj["snippet"]?.stringValue ?? ""
      guard !content.isEmpty else { return nil }
      let rawID = obj["id"]?.stringValue ?? obj["node_id"]?.stringValue ?? content
      let title = obj["title"]?.stringValue ?? QdrantHelpers.deriveTitle(from: content, fallback: fallbackCollection)
      return MemoryEntry(
        id: QdrantHelpers.deterministicUUID(for: rawID),
        namespace: obj["namespace_path"]?.stringValue ?? obj["project"]?.stringValue ?? fallbackCollection,
        title: title,
        content: content,
        evidenceRef: obj["evidence_ref"]?.stringValue ?? obj["path"]?.stringValue,
        archived: (obj["state"]?.stringValue?.lowercased() == "archived"),
        collection: obj["collection"]?.stringValue ?? fallbackCollection,
        tags: obj["tags"]?.arrayValue?.compactMap(\.stringValue) ?? [],
        recordKind: obj["record_kind"]?.stringValue ?? "record",
        tier: obj["tier"]?.stringValue,
        state: obj["state"]?.stringValue ?? "active",
        createdAt: obj["created_at"]?.stringValue,
        updatedAt: obj["updated_at"]?.stringValue,
        nodeID: obj["node_id"]?.stringValue,
        okfTier: obj["okf_tier"]?.stringValue,
        trustTier: obj["trust_tier"]?.stringValue
      )
    }
  }

  private static func runCLISearch(bin: String, backend: String, filter: MemoryQuery) throws -> [MemoryEntry] {
    var args = ["memory", "search", "--json", "--limit", String(filter.limit)]
    if let ns = filter.namespace, !ns.isEmpty { args += ["--project", ns] }
    if let col = filter.collections?.first, !col.isEmpty { args += ["--collection", col] }
    let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
    args += ["--", q.isEmpty ? "*" : q]
    let out = try exec(bin: bin, args: args)
    return parseCLIJSON(out, fallbackCollection: "artesian-\(backend)")
  }

  private static func readFilesIndexSQLite(path: String, query: String, limit: Int) -> [MemoryEntry] {
    var db: OpaquePointer?
    guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
      if let db { sqlite3_close(db) }
      return []
    }
    defer { sqlite3_close(db) }

    // Inspect available columns defensively across files_index.sqlite3 schema versions.
    let tables = ["files", "documents", "entries", "chunks"]
    var targetTable: String?
    for candidate in tables {
      var chk: OpaquePointer?
      if sqlite3_prepare_v2(db, "SELECT 1 FROM \(candidate) LIMIT 1", -1, &chk, nil) == SQLITE_OK {
        targetTable = candidate
        sqlite3_finalize(chk)
        break
      }
      if let chk { sqlite3_finalize(chk) }
    }
    guard let table = targetTable else { return [] }
    var colNames: Set<String> = []
    var info: OpaquePointer?
    if sqlite3_prepare_v2(db, "PRAGMA table_info(\(table))", -1, &info, nil) == SQLITE_OK, let info {
      defer { sqlite3_finalize(info) }
      while sqlite3_step(info) == SQLITE_ROW {
        if let ptr = sqlite3_column_text(info, 1) {
          colNames.insert(String(cString: ptr).lowercased())
        }
      }
    }
    let pathCol = ["path", "file_path", "uri"].first { colNames.contains($0) }
    let titleCol = ["title", "name", "filename"].first { colNames.contains($0) }
    let contentCol = ["content", "text", "snippet", "summary", "body"].first { colNames.contains($0) }
    let selectCols = [pathCol ?? "''", titleCol ?? "''", contentCol ?? "''"].joined(separator: ", ")
    let sql = "SELECT \(selectCols) FROM \(table) LIMIT ?"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int(stmt, 1, Int32(max(1, min(limit * 2, 500))))
    var out: [MemoryEntry] = []
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    while sqlite3_step(stmt) == SQLITE_ROW {
      let p = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
      let t = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
      let c = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
      let body = c.isEmpty ? p : c
      let title = t.isEmpty ? URL(fileURLWithPath: p).lastPathComponent : t
      if !needle.isEmpty && !title.localizedCaseInsensitiveContains(needle)
        && !body.localizedCaseInsensitiveContains(needle)
        && !p.localizedCaseInsensitiveContains(needle)
      {
        continue
      }
      out.append(MemoryEntry(
        id: QdrantHelpers.deterministicUUID(for: "artesian-files:\(p):\(title)"),
        namespace: "files",
        title: title.isEmpty ? "File" : title,
        content: body,
        evidenceRef: p.isEmpty ? nil : p,
        collection: "artesian-files",
        recordKind: "file",
        state: "active"
      ))
    }
    return out
  }

  private static func exec(bin: String, args: [String]) throws -> Data {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: bin)
    proc.arguments = args
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardOutput = outPipe
    proc.standardError = errPipe
    try proc.run()
    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else {
      let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
      throw ArisooError.executionFailed(msg.isEmpty ? "artesian CLI exited \(proc.terminationStatus)." : msg)
    }
    return outData
  }
}

// MARK: - 3. OpenClaw Markdown Provider (`MEMORY.md`, `memory/YYYY-MM-DD.md`, `DREAMS.md`, optional SQLite)

public struct OpenClawMarkdownProvider: MemoryProvider {
  public let id: String
  public let kind = "openclaw-markdown"
  public let displayName: String
  public let capabilities = MemoryProviderCapabilities(
    graph: true, workItems: false, dreams: true, okfTiers: false, timeline: true, write: false
  )
  public let store: any MemoryStoreProvider
  private let rootURL: URL

  public init(
    id: String = "openclaw-markdown",
    displayName: String = "OpenClaw Markdown",
    store: OpenClawMarkdownStore
  ) {
    self.id = id
    self.displayName = displayName
    self.store = store
    self.rootURL = store.rootURL
  }

  public func statusDetail() async -> (available: Bool, detail: String?) {
    let exists = FileManager.default.fileExists(atPath: rootURL.path)
    return (exists, exists ? rootURL.lastPathComponent : "Directory not found")
  }
}

public actor OpenClawMarkdownStore: MemoryStoreProvider {
  public nonisolated let rootURL: URL
  public nonisolated let sqliteURL: URL?
  public nonisolated var configuredCollections: [String] { ["openclaw"] }
  public nonisolated var supportsLinkAndRetract: Bool { false }

  public init(rootURL: URL, sqliteURL: URL? = nil) {
    self.rootURL = rootURL
    self.sqliteURL = sqliteURL
  }

  public func search(namespace: String?, query: String, archived: Bool) async throws -> [MemoryEntry] {
    guard !archived else { return [] }
    return try await self.query(MemoryQuery(namespace: namespace, state: "active", query: query, limit: 250)).items
  }

  public func query(_ filter: MemoryQuery) async throws -> MemorySearchPage {
    let all = loadAllEntries()
    let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
    let matched = all.filter { entry in
      if filter.state.lowercased() == "archived" { return false }
      if let ns = filter.namespace, !ns.isEmpty, entry.namespace != ns { return false }
      if let tag = filter.tag, !tag.isEmpty, !entry.tags.contains(tag) { return false }
      if let rk = filter.recordKind, !rk.isEmpty, entry.recordKind != rk { return false }
      if !q.isEmpty {
        return ([entry.title, entry.content, entry.namespace] + entry.tags).contains {
          $0.localizedCaseInsensitiveContains(q)
        }
      }
      return true
    }.sorted { ($0.createdAt ?? "", $0.title) > ($1.createdAt ?? "", $1.title) }
    let slice = Array(matched.dropFirst(filter.offset).prefix(filter.limit))
    return MemorySearchPage(
      items: slice,
      total: matched.count,
      hasMore: filter.offset + slice.count < matched.count,
      collections: ["openclaw"]
    )
  }

  public func facets(collections: [String]?) async throws -> MemoryFacets {
    let all = loadAllEntries()
    var nsCounts: [String: Int] = [:]
    var tagCounts: [String: Int] = [:]
    var kindCounts: [String: Int] = [:]
    for e in all {
      nsCounts[e.namespace, default: 0] += 1
      for t in e.tags { tagCounts[t, default: 0] += 1 }
      kindCounts[e.recordKind ?? "note", default: 0] += 1
    }
    func buckets(_ m: [String: Int]) -> [MemoryFacetBucket] {
      m.map { MemoryFacetBucket(value: $0.key, count: $0.value) }.sorted { $0.count > $1.count }
    }
    return MemoryFacets(
      total: all.count,
      collections: [MemoryFacetBucket(value: "openclaw", count: all.count)],
      namespaces: buckets(nsCounts),
      tags: buckets(tagCounts),
      recordKinds: buckets(kindCounts),
      states: [MemoryFacetBucket(value: "active", count: all.count)]
    )
  }

  public func getItem(id: UUID, collection: String?, allowedCollections: [String]?) async throws -> MemoryDetail {
    let all = loadAllEntries()
    guard let match = all.first(where: { $0.id == id }) else {
      throw ArisooError.notFound("OpenClaw memory entry not found.")
    }
    return MemoryDetail(entry: match, neighbors: MemoryGraphBuilder.neighbors(for: match, among: all))
  }

  public func graph(_ req: MemoryGraphRequest) async throws -> MemoryGraph {
    let page = try await query(MemoryQuery(namespace: req.namespace, query: req.query, limit: req.limit))
    return MemoryGraphBuilder.build(
      entries: page.items,
      focusID: req.focusID,
      focusHops: req.focusHops,
      includeSharedTags: req.includeSharedTags,
      includeClusters: req.includeClusters,
      limit: req.limit
    )
  }

  public func create(_ req: MemoryCreateRequest) async throws -> MemoryEntry {
    throw ArisooError.securityViolation("OpenClaw Markdown provider is read-only.")
  }

  public func revise(id: UUID, revision: UUID, content: String?, archive: Bool) async throws -> MemoryEntry {
    throw ArisooError.securityViolation("OpenClaw Markdown provider is read-only.")
  }

  /// Parses markdown sections (`##` / `###`) into structured `MemoryEntry` values.
  public static func parseMarkdown(
    _ text: String,
    sourceName: String,
    namespace: String,
    defaultDate: String? = nil,
    isDream: Bool = false
  ) -> [MemoryEntry] {
    var sections: [(heading: String, body: [String])] = []
    var currentHeading: String?
    var currentBody: [String] = []
    for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let line = String(rawLine)
      if line.hasPrefix("## ") || line.hasPrefix("### ") {
        if let h = currentHeading {
          sections.append((heading: h, body: currentBody))
        }
        currentHeading = line.drop(while: { $0 == "#" || $0 == " " }).trimmingCharacters(in: .whitespaces)
        currentBody = []
      } else if line.hasPrefix("# ") && currentHeading == nil {
        continue
      } else {
        currentBody.append(line)
      }
    }
    if let h = currentHeading {
      sections.append((heading: h, body: currentBody))
    } else if !currentBody.joined(separator: "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      sections.append((heading: sourceName, body: currentBody))
    }
    return sections.enumerated().compactMap { idx, sec in
      let body = sec.body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
      guard !body.isEmpty || !sec.heading.isEmpty else { return nil }
      let tags = extractHashtags(from: body) + (isDream ? ["dream"] : [])
      let rawID = "openclaw:\(sourceName):\(idx):\(sec.heading)"
      return MemoryEntry(
        id: QdrantHelpers.deterministicUUID(for: rawID),
        namespace: namespace,
        title: sec.heading.isEmpty ? sourceName : sec.heading,
        content: body,
        evidenceRef: sourceName,
        collection: "openclaw",
        tags: Array(Set(tags)).sorted(),
        recordKind: isDream ? "dream" : (defaultDate != nil ? "daily" : "note"),
        state: "active",
        isDream: isDream,
        createdAt: defaultDate
      )
    }
  }

  private func loadAllEntries() -> [MemoryEntry] {
    let fm = FileManager.default
    var out: [MemoryEntry] = []

    let memoryMD = rootURL.appendingPathComponent("MEMORY.md")
    if let text = try? String(contentsOf: memoryMD, encoding: .utf8) {
      out += Self.parseMarkdown(text, sourceName: "MEMORY.md", namespace: "openclaw/memory")
    }
    let dreamsMD = rootURL.appendingPathComponent("DREAMS.md")
    if let text = try? String(contentsOf: dreamsMD, encoding: .utf8) {
      out += Self.parseMarkdown(text, sourceName: "DREAMS.md", namespace: "openclaw/dreams", isDream: true)
    }
    let dailyDir = rootURL.appendingPathComponent("memory", isDirectory: true)
    if let files = try? fm.contentsOfDirectory(
      at: dailyDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
    ) {
      let dailyFiles = files
        .filter { $0.pathExtension.lowercased() == "md" }
        .sorted { $0.lastPathComponent > $1.lastPathComponent }
        .prefix(90)
      for file in dailyFiles {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
        let stem = file.deletingPathExtension().lastPathComponent
        let dateStr = stem.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
          ? "\(stem)T00:00:00Z" : nil
        out += Self.parseMarkdown(
          text,
          sourceName: "memory/\(file.lastPathComponent)",
          namespace: "openclaw/daily",
          defaultDate: dateStr
        )
      }
    }
    if let sqliteURL, fm.isReadableFile(atPath: sqliteURL.path) {
      out += readOptionalSQLiteIndex(at: sqliteURL)
    }
    return out
  }

  private func readOptionalSQLiteIndex(at url: URL) -> [MemoryEntry] {
    var db: OpaquePointer?
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
      if let db { sqlite3_close(db) }
      return []
    }
    defer { sqlite3_close(db) }
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, "SELECT path, title, content FROM memories LIMIT 200", -1, &stmt, nil) == SQLITE_OK,
      let stmt
    else { return [] }
    defer { sqlite3_finalize(stmt) }
    var rows: [MemoryEntry] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      let path = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? "sqlite"
      let title = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? path
      let content = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
      guard !content.isEmpty else { continue }
      rows.append(MemoryEntry(
        id: QdrantHelpers.deterministicUUID(for: "openclaw-sqlite:\(path):\(title)"),
        namespace: "openclaw/index",
        title: title,
        content: content,
        evidenceRef: path,
        collection: "openclaw",
        recordKind: "index",
        state: "active"
      ))
    }
    return rows
  }

  private static func extractHashtags(from text: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: #"(?:^|\s)#([A-Za-z][A-Za-z0-9_\-]{1,31})"#) else {
      return []
    }
    let ns = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
      guard match.numberOfRanges > 1 else { return nil }
      return ns.substring(with: match.range(at: 1)).lowercased()
    }
  }
}

// MARK: - 4. External Memory Provider (`mem0-rest`, `hermes-honcho`, `generic-mcp`)

public struct ExternalMemoryProvider: MemoryProvider {
  public let id: String
  public let kind: String
  public let displayName: String
  public let capabilities: MemoryProviderCapabilities
  public let store: any MemoryStoreProvider

  public init(
    id: String,
    kind: String,
    displayName: String,
    store: ExternalMemoryStore
  ) {
    self.id = id
    self.kind = kind
    self.displayName = displayName
    self.store = store
    self.capabilities = MemoryProviderCapabilities(
      graph: false, workItems: false, dreams: false, okfTiers: false, timeline: false, write: true
    )
  }

  public func statusDetail() async -> (available: Bool, detail: String?) {
    (true, "External adapter (\(kind))")
  }
}

/// Open-ecosystem adapter for `mem0-rest`, `hermes-honcho`, and `generic-mcp` endpoints.
public actor ExternalMemoryStore: MemoryStoreProvider {
  public enum Kind: String, Sendable, Codable {
    case mem0REST = "mem0-rest"
    case hermesHoncho = "hermes-honcho"
    case genericMCP = "generic-mcp"

    var displayLabel: String {
      switch self {
      case .mem0REST: "Mem0 (REST)"
      case .hermesHoncho: "Hermes / Honcho"
      case .genericMCP: "Generic MCP Memory"
      }
    }
  }

  public let kind: Kind
  private let baseURL: URL
  private let apiKeyEnv: String?
  private let apiKeyFile: String?
  private let collections: [String]
  private let session: URLSession

  public nonisolated var configuredCollections: [String] { collections.isEmpty ? [kind.rawValue] : collections }
  public nonisolated var supportsLinkAndRetract: Bool { false }

  public init(
    kind: Kind,
    baseURL: URL,
    apiKeyEnv: String? = nil,
    apiKeyFile: String? = nil,
    collections: [String] = [],
    timeoutSeconds: TimeInterval = 15,
    session: URLSession? = nil
  ) {
    self.kind = kind
    self.baseURL = baseURL
    self.apiKeyEnv = apiKeyEnv
    self.apiKeyFile = apiKeyFile
    self.collections = collections
    if let session {
      self.session = session
    } else {
      let cfg = URLSessionConfiguration.ephemeral
      cfg.timeoutIntervalForRequest = timeoutSeconds
      self.session = URLSession(configuration: cfg)
    }
  }

  public func search(namespace: String?, query: String, archived: Bool) async throws -> [MemoryEntry] {
    guard !archived else { return [] }
    return try await self.query(MemoryQuery(namespace: namespace, query: query, limit: 100)).items
  }

  public func query(_ filter: MemoryQuery) async throws -> MemorySearchPage {
    let items: [MemoryEntry]
    switch kind {
    case .mem0REST:
      items = try await queryMem0(filter)
    case .hermesHoncho:
      items = try await queryHoncho(filter)
    case .genericMCP:
      items = try await queryMCP(filter)
    }
    let slice = Array(items.dropFirst(filter.offset).prefix(filter.limit))
    return MemorySearchPage(
      items: slice,
      total: items.count,
      hasMore: filter.offset + slice.count < items.count,
      collections: configuredCollections
    )
  }

  public func create(_ req: MemoryCreateRequest) async throws -> MemoryEntry {
    let body: JSONValue
    let path: String
    switch kind {
    case .mem0REST:
      path = "v1/memories/"
      body = .object([
        "messages": .array([.object(["role": .string("user"), "content": .string(req.content)])]),
        "user_id": .string(req.namespace),
      ])
    case .hermesHoncho:
      path = "v1/workspaces/default/memories"
      body = .object(["content": .string(req.content), "namespace": .string(req.namespace)])
    case .genericMCP:
      path = ""
      body = .object([
        "jsonrpc": .string("2.0"),
        "id": .integer(1),
        "method": .string("tools/call"),
        "params": .object([
          "name": .string("add_memory"),
          "arguments": .object(["content": .string(req.content), "namespace": .string(req.namespace)]),
        ]),
      ])
    }
    _ = try await send(method: "POST", path: path, body: body)
    return MemoryEntry(
      id: QdrantHelpers.deterministicUUID(for: "\(kind.rawValue):\(req.namespace):\(req.content)"),
      namespace: req.namespace,
      title: req.title ?? QdrantHelpers.deriveTitle(from: req.content, fallback: kind.displayLabel),
      content: req.content,
      collection: kind.rawValue,
      tags: req.tags,
      recordKind: "external",
      createdAt: Date.now.ISO8601Format()
    )
  }

  public func revise(id: UUID, revision: UUID, content: String?, archive: Bool) async throws -> MemoryEntry {
    throw ArisooError.securityViolation("Revise is not supported for \(kind.rawValue).")
  }

  private func queryMem0(_ filter: MemoryQuery) async throws -> [MemoryEntry] {
    let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
    let data: Data
    if q.isEmpty {
      data = try await send(method: "GET", path: "v1/memories/", body: nil)
    } else {
      data = try await send(
        method: "POST",
        path: "v1/memories/search/",
        body: .object(["query": .string(q), "limit": .integer(Int64(filter.limit))])
      )
    }
    return ArtesianCLIMemoryStore.parseCLIJSON(data, fallbackCollection: kind.rawValue)
  }

  private func queryHoncho(_ filter: MemoryQuery) async throws -> [MemoryEntry] {
    let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
    let data: Data
    if q.isEmpty {
      data = try await send(method: "GET", path: "v1/workspaces/default/memories", body: nil)
    } else {
      data = try await send(
        method: "POST",
        path: "v1/workspaces/default/memories/search",
        body: .object(["query": .string(q), "limit": .integer(Int64(filter.limit))])
      )
    }
    return ArtesianCLIMemoryStore.parseCLIJSON(data, fallbackCollection: kind.rawValue)
  }

  private func queryMCP(_ filter: MemoryQuery) async throws -> [MemoryEntry] {
    let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
    let body: JSONValue = .object([
      "jsonrpc": .string("2.0"),
      "id": .integer(1),
      "method": .string("tools/call"),
      "params": .object([
        "name": .string(q.isEmpty ? "list_memories" : "search_memory"),
        "arguments": .object(q.isEmpty
          ? ["limit": .integer(Int64(filter.limit))]
          : ["query": .string(q), "limit": .integer(Int64(filter.limit))]),
      ]),
    ])
    let data = try await send(method: "POST", path: "", body: body)
    let parsed = try JSONValue.parse(data: data).objectValue
    let textContent = parsed?["result"]?.objectValue?["content"]?.arrayValue?.first?
      .objectValue?["text"]?.stringValue
    if let textContent, let innerData = textContent.data(using: .utf8) {
      let decoded = ArtesianCLIMemoryStore.parseCLIJSON(innerData, fallbackCollection: kind.rawValue)
      if !decoded.isEmpty { return decoded }
      return [MemoryEntry(
        id: QdrantHelpers.deterministicUUID(for: "mcp:\(textContent)"),
        namespace: kind.rawValue,
        title: QdrantHelpers.deriveTitle(from: textContent, fallback: "MCP Memory"),
        content: textContent,
        collection: kind.rawValue,
        recordKind: "external",
        state: "active"
      )]
    }
    return ArtesianCLIMemoryStore.parseCLIJSON(data, fallbackCollection: kind.rawValue)
  }

  private func send(method: String, path: String, body: JSONValue?) async throws -> Data {
    let base = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    guard let url = URL(string: clean.isEmpty ? base : "\(base)/\(clean)") else {
      throw ArisooError.invalidConfig("Invalid external memory endpoint URL.")
    }
    var req = URLRequest(url: url)
    req.httpMethod = method
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    if let apiKey = QdrantHelpers.resolveAPIKey(env: apiKeyEnv, file: apiKeyFile) {
      req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    }
    if let body {
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.httpBody = try JSONEncoder().encode(body)
    }
    let (data, resp) = try await session.data(for: req)
    guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
      let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
      throw ArisooError.executionFailed("External memory provider '\(kind.rawValue)' failed (HTTP \(code)).")
    }
    return data
  }
}
