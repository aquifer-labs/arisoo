import ArisooCore
import Foundation
import SQLite3

/// Response payload for `POST /api/memory/translate`.
public struct MemoryTranslationResponse: Sendable, Codable, Equatable {
  public var available: Bool
  public var cached: Bool
  public var nodeId: String
  public var lang: String
  public var title: String
  public var content: String
  public var provider: String?
  public var reason: String?

  public init(
    available: Bool,
    cached: Bool,
    nodeId: String,
    lang: String,
    title: String,
    content: String,
    provider: String? = nil,
    reason: String? = nil
  ) {
    self.available = available
    self.cached = cached
    self.nodeId = nodeId
    self.lang = lang
    self.title = title
    self.content = content
    self.provider = provider
    self.reason = reason
  }
}

/// Zero-bloat SQLite-backed RU/EN translation cache storing UI-only translations in `state/runs.sqlite3`.
/// Never mutates Qdrant and never calls paid cloud APIs.
public actor MemoryTranslationCache {
  private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  public struct LocalEndpoint: Sendable {
    public let name: String
    public let baseURL: URL

    public init(name: String, baseURL: URL) {
      self.name = name
      self.baseURL = baseURL
    }
  }

  public static let defaultEndpoints: [LocalEndpoint] = [
    LocalEndpoint(name: "lmstudio", baseURL: URL(string: "http://127.0.0.1:1234")!),
    LocalEndpoint(name: "mlx", baseURL: URL(string: "http://127.0.0.1:8080")!),
  ]

  private final class DBHandle: @unchecked Sendable {
    let raw: OpaquePointer
    init(_ raw: OpaquePointer) { self.raw = raw }
    deinit { sqlite3_close(raw) }
  }

  private let dbHandle: DBHandle
  private var db: OpaquePointer? { dbHandle.raw }
  private let path: String
  private let endpoints: [LocalEndpoint]
  private let session: URLSession

  public init(
    sqlitePath: String,
    endpoints: [LocalEndpoint] = MemoryTranslationCache.defaultEndpoints,
    session: URLSession? = nil
  ) throws {
    self.path = sqlitePath
    self.endpoints = endpoints
    if let session {
      self.session = session
    } else {
      let cfg = URLSessionConfiguration.ephemeral
      cfg.timeoutIntervalForRequest = 8
      cfg.timeoutIntervalForResource = 8
      self.session = URLSession(configuration: cfg)
    }

    let parent = URL(fileURLWithPath: sqlitePath).deletingLastPathComponent()
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

    var handle: OpaquePointer?
    let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
    guard sqlite3_open_v2(sqlitePath, &handle, flags, nil) == SQLITE_OK, let handle else {
      let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
      if let handle { sqlite3_close(handle) }
      throw ArisooError.executionFailed("Failed to open translation cache SQLite: \(msg)")
    }
    self.dbHandle = DBHandle(handle)
    sqlite3_busy_timeout(handle, 5000)
    try Self.exec("PRAGMA journal_mode = WAL", on: handle)
    try Self.exec("""
      CREATE TABLE IF NOT EXISTS memory_translations (
        node_id TEXT NOT NULL,
        lang TEXT NOT NULL,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (node_id, lang)
      );
      """, on: handle)
  }

  public func lookup(nodeId: String, lang: String) -> (title: String, content: String)? {
    guard let db else { return nil }
    let sql = "SELECT title, content FROM memory_translations WHERE node_id = ? AND lang = ? LIMIT 1"
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_text(stmt, 1, nodeId, -1, Self.sqliteTransient)
    sqlite3_bind_text(stmt, 2, lang, -1, Self.sqliteTransient)
    guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
    let title = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
    let content = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
    return (title, content)
  }

  public func store(nodeId: String, lang: String, title: String, content: String) throws {
    guard let db else { throw ArisooError.executionFailed("Translation cache database is closed.") }
    let sql = """
      INSERT INTO memory_translations (node_id, lang, title, content, updated_at)
      VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(node_id, lang) DO UPDATE SET
        title = excluded.title,
        content = excluded.content,
        updated_at = excluded.updated_at
      """
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
      throw ArisooError.executionFailed("Failed to prepare translation upsert.")
    }
    defer { sqlite3_finalize(stmt) }
    let now = ISO8601DateFormatter().string(from: .now)
    sqlite3_bind_text(stmt, 1, nodeId, -1, Self.sqliteTransient)
    sqlite3_bind_text(stmt, 2, lang, -1, Self.sqliteTransient)
    sqlite3_bind_text(stmt, 3, title, -1, Self.sqliteTransient)
    sqlite3_bind_text(stmt, 4, content, -1, Self.sqliteTransient)
    sqlite3_bind_text(stmt, 5, now, -1, Self.sqliteTransient)
    guard sqlite3_step(stmt) == SQLITE_DONE else {
      throw ArisooError.executionFailed("Failed to persist translation cache row.")
    }
  }

  public func translate(
    nodeId rawNodeId: String,
    lang rawLang: String,
    title: String,
    content: String
  ) async throws -> MemoryTranslationResponse {
    let nodeId = rawNodeId.trimmingCharacters(in: .whitespacesAndNewlines)
    let lang = rawLang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !nodeId.isEmpty, nodeId.utf8.count <= 256 else {
      throw ArisooError.invalidData("Expected non-empty nodeId (<= 256 bytes).")
    }
    guard ["ru", "en"].contains(lang) else {
      throw ArisooError.invalidData("Unsupported translation language '\(rawLang)'. Use 'ru' or 'en'.")
    }

    if let hit = lookup(nodeId: nodeId, lang: lang) {
      return MemoryTranslationResponse(
        available: true,
        cached: true,
        nodeId: nodeId,
        lang: lang,
        title: hit.title,
        content: hit.content
      )
    }

    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedTitle.isEmpty || !trimmedContent.isEmpty else {
      return MemoryTranslationResponse(
        available: false,
        cached: false,
        nodeId: nodeId,
        lang: lang,
        title: title,
        content: content,
        reason: "empty_source"
      )
    }

    for ep in endpoints {
      if let translated = await callLocalModel(endpoint: ep, lang: lang, title: title, content: content) {
        try? store(nodeId: nodeId, lang: lang, title: translated.title, content: translated.content)
        return MemoryTranslationResponse(
          available: true,
          cached: false,
          nodeId: nodeId,
          lang: lang,
          title: translated.title,
          content: translated.content,
          provider: ep.name
        )
      }
    }

    return MemoryTranslationResponse(
      available: false,
      cached: false,
      nodeId: nodeId,
      lang: lang,
      title: title,
      content: content,
      reason: "local_translator_offline"
    )
  }

  private func callLocalModel(
    endpoint: LocalEndpoint,
    lang: String,
    title: String,
    content: String
  ) async -> (title: String, content: String)? {
    // Probe /v1/models quickly first so we fail fast when offline and use the loaded model ID.
    let modelsURL = endpoint.baseURL.appendingPathComponent("v1/models")
    var modelsReq = URLRequest(url: modelsURL)
    modelsReq.timeoutInterval = 1.5
    guard let (modelsData, modelsResp) = try? await session.data(for: modelsReq),
      (modelsResp as? HTTPURLResponse)?.statusCode == 200,
      let modelsJSON = try? JSONValue.parse(data: modelsData),
      let modelID = modelsJSON.objectValue?["data"]?.arrayValue?.first?.objectValue?["id"]?.stringValue,
      !modelID.isEmpty
    else {
      return nil
    }

    let targetLanguage = lang == "ru" ? "Russian" : "English"
    let systemPrompt = "You are a precise technical translator. Translate title and content to \(targetLanguage). Preserve code, paths, identifiers, URLs, and Jira/task keys verbatim. Reply ONLY with compact JSON: {\"title\":\"...\",\"content\":\"...\"}."
    let userPayload = (try? JSONEncoder().encode(["title": title, "content": content]))
      .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"

    let chatURL = endpoint.baseURL.appendingPathComponent("v1/chat/completions")
    var req = URLRequest(url: chatURL)
    req.httpMethod = "POST"
    req.timeoutInterval = 8
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let bodyObj: [String: Any] = [
      "model": modelID,
      "temperature": 0.1,
      "max_tokens": 1024,
      "messages": [
        ["role": "system", "content": systemPrompt],
        ["role": "user", "content": userPayload],
      ],
    ]
    guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyObj) else { return nil }
    req.httpBody = bodyData

    guard let (data, resp) = try? await session.data(for: req),
      (resp as? HTTPURLResponse)?.statusCode == 200,
      let parsed = try? JSONValue.parse(data: data),
      let text = parsed.objectValue?["choices"]?.arrayValue?.first?.objectValue?["message"]?.objectValue?["content"]?.stringValue
    else {
      return nil
    }

    return Self.parseTranslationJSON(text, fallbackTitle: title)
  }

  private static func parseTranslationJSON(_ raw: String, fallbackTitle: String) -> (title: String, content: String)? {
    var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("```") {
      if let firstNL = trimmed.firstIndex(of: "\n") {
        trimmed = String(trimmed[trimmed.index(after: firstNL)...])
      }
      if trimmed.hasSuffix("```") {
        trimmed = String(trimmed.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
      }
    }
    if let data = trimmed.data(using: .utf8),
      let obj = (try? JSONValue.parse(data: data))?.objectValue,
      let c = obj["content"]?.stringValue
    {
      let t = obj["title"]?.stringValue ?? fallbackTitle
      return (t, c)
    }
    if let start = trimmed.firstIndex(of: "{"), let end = trimmed.lastIndex(of: "}"), start < end {
      let slice = String(trimmed[start...end])
      if let data = slice.data(using: .utf8),
        let obj = (try? JSONValue.parse(data: data))?.objectValue,
        let c = obj["content"]?.stringValue
      {
        return (obj["title"]?.stringValue ?? fallbackTitle, c)
      }
    }
    return nil
  }

  private static func exec(_ sql: String, on db: OpaquePointer) throws {
    var errPtr: UnsafeMutablePointer<CChar>?
    if sqlite3_exec(db, sql, nil, nil, &errPtr) != SQLITE_OK {
      let msg = errPtr.map { String(cString: $0) } ?? "SQLite error"
      if let errPtr { sqlite3_free(errPtr) }
      throw ArisooError.executionFailed(msg)
    }
  }
}
