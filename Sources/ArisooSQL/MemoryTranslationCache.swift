import ArisooCore
import CryptoKit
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
  public var detectedLang: String?

  public init(
    available: Bool,
    cached: Bool,
    nodeId: String,
    lang: String,
    title: String,
    content: String,
    provider: String? = nil,
    reason: String? = nil,
    detectedLang: String? = nil
  ) {
    self.available = available
    self.cached = cached
    self.nodeId = nodeId
    self.lang = lang
    self.title = title
    self.content = content
    self.provider = provider
    self.reason = reason
    self.detectedLang = detectedLang
  }
}

/// Zero-bloat SQLite-backed RU/EN translation cache storing UI-only translations in `state/runs.sqlite3`.
/// Never mutates Qdrant. Provider chain:
/// 1. Native Unicode Cyrillic/Latin check (`already_in_target_language`).
/// 2. Local OpenAI-compatible endpoints (`127.0.0.1:8080` arisoo-mlx first, then `127.0.0.1:1234`, `127.0.0.1:11434`).
/// 3. Optional Google AI Studio REST API (`gemini-3.5-flash-lite`) via key file only (never logged).
public actor MemoryTranslationCache {
  private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  public static let defaultGeminiModel = "gemini-3.5-flash-lite"
  public static let fallbackGeminiModels = ["gemini-3.5-flash-lite", "gemini-flash-lite-latest"]
  public static let defaultGeminiKeyFile = "~/.config/piaduct/secrets/google-openbot-home.key"
  /// 45s accommodates cold local `arisoo-mlx` Gemma 4 E4B load (~14s) so translation stays $0.
  public static let localRequestTimeoutSeconds: TimeInterval = 45

  public struct LocalEndpoint: Sendable {
    public let name: String
    public let baseURL: URL

    public init(name: String, baseURL: URL) {
      self.name = name
      self.baseURL = baseURL
    }
  }

  public static let defaultEndpoints: [LocalEndpoint] = [
    LocalEndpoint(name: "mlx", baseURL: URL(string: "http://127.0.0.1:8080")!),
    LocalEndpoint(name: "lmstudio", baseURL: URL(string: "http://127.0.0.1:1234")!),
    LocalEndpoint(name: "ollama", baseURL: URL(string: "http://127.0.0.1:11434")!),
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
  private let geminiAPIKeyFile: String?
  private let geminiModel: String
  private let geminiBaseURL: URL
  private let session: URLSession

  public init(
    sqlitePath: String,
    endpoints: [LocalEndpoint] = MemoryTranslationCache.defaultEndpoints,
    geminiAPIKeyFile: String? = nil,
    geminiModel: String = MemoryTranslationCache.defaultGeminiModel,
    geminiBaseURL: URL = URL(string: "https://generativelanguage.googleapis.com")!,
    session: URLSession? = nil
  ) throws {
    self.path = sqlitePath
    self.endpoints = endpoints
    self.geminiAPIKeyFile = geminiAPIKeyFile
    self.geminiModel = geminiModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? Self.defaultGeminiModel : geminiModel.trimmingCharacters(in: .whitespacesAndNewlines)
    self.geminiBaseURL = geminiBaseURL
    if let session {
      self.session = session
    } else {
      let cfg = URLSessionConfiguration.ephemeral
      cfg.timeoutIntervalForRequest = Self.localRequestTimeoutSeconds
      cfg.timeoutIntervalForResource = Self.localRequestTimeoutSeconds + 15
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
    try Self.migrateSchema(on: handle)
  }

  /// Safely adds `content_hash` and `provider` columns to legacy `memory_translations` tables.
  private static func migrateSchema(on db: OpaquePointer) throws {
    var existing = Set<String>()
    var stmt: OpaquePointer?
    if sqlite3_prepare_v2(db, "PRAGMA table_info(memory_translations)", -1, &stmt, nil) == SQLITE_OK,
      let stmt
    {
      defer { sqlite3_finalize(stmt) }
      while sqlite3_step(stmt) == SQLITE_ROW {
        if let namePtr = sqlite3_column_text(stmt, 1) {
          existing.insert(String(cString: namePtr).lowercased())
        }
      }
    }
    if !existing.contains("content_hash") {
      try exec("ALTER TABLE memory_translations ADD COLUMN content_hash TEXT", on: db)
    }
    if !existing.contains("provider") {
      try exec("ALTER TABLE memory_translations ADD COLUMN provider TEXT", on: db)
    }
  }

  /// Deterministic SHA-256 hash of source title and content for cache invalidation on edit.
  public static func contentHash(title: String, content: String) -> String {
    let payload = title + "\u{0000}" + content
    let digest = SHA256.hash(data: Data(payload.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
  }

  /// Computes Cyrillic and Latin letter ratios among alphabetic characters.
  public static func scriptRatios(title: String, content: String) -> (cyrillic: Double, latin: Double) {
    var cyrillic = 0
    var latin = 0
    let combined = title + " " + content
    for scalar in combined.unicodeScalars {
      let v = scalar.value
      if (0x0400...0x04FF).contains(v) || (0x0500...0x052F).contains(v) {
        cyrillic += 1
      } else if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v)
        || (0x00C0...0x024F).contains(v)
      {
        latin += 1
      }
    }
    let total = cyrillic + latin
    guard total > 0 else { return (0, 0) }
    return (Double(cyrillic) / Double(total), Double(latin) / Double(total))
  }

  /// Native Unicode Cyrillic vs Latin script detector returning `"ru"`, `"en"`, or `"mixed"`.
  public static func detectLanguage(title: String, content: String) -> String {
    let ratios = scriptRatios(title: title, content: content)
    if ratios.cyrillic == 0 && ratios.latin == 0 { return "en" }
    if ratios.cyrillic >= 0.55 { return "ru" }
    if ratios.latin >= 0.55 { return "en" }
    if ratios.cyrillic > 0 && ratios.latin > 0 { return "mixed" }
    return ratios.cyrillic > ratios.latin ? "ru" : "en"
  }

  public func lookup(
    nodeId: String,
    lang: String,
    expectedHash: String? = nil
  ) -> (title: String, content: String, provider: String?, contentHash: String?)? {
    guard let db else { return nil }
    let sql = """
      SELECT title, content, provider, content_hash
      FROM memory_translations
      WHERE node_id = ? AND lang = ?
      LIMIT 1
      """
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_text(stmt, 1, nodeId, -1, Self.sqliteTransient)
    sqlite3_bind_text(stmt, 2, lang, -1, Self.sqliteTransient)
    guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
    let title = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
    let content = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
    let provider = sqlite3_column_text(stmt, 2).map { String(cString: $0) }
    let storedHash = sqlite3_column_text(stmt, 3).map { String(cString: $0) }
    if let expectedHash {
      guard let storedHash, !storedHash.isEmpty, storedHash == expectedHash else {
        return nil
      }
    }
    return (title, content, provider, storedHash)
  }

  public func store(
    nodeId: String,
    lang: String,
    title: String,
    content: String,
    contentHash: String? = nil,
    provider: String? = nil
  ) throws {
    guard let db else { throw ArisooError.executionFailed("Translation cache database is closed.") }
    let sql = """
      INSERT INTO memory_translations (node_id, lang, title, content, updated_at, content_hash, provider)
      VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(node_id, lang) DO UPDATE SET
        title = excluded.title,
        content = excluded.content,
        updated_at = excluded.updated_at,
        content_hash = excluded.content_hash,
        provider = excluded.provider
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
    if let contentHash {
      sqlite3_bind_text(stmt, 6, contentHash, -1, Self.sqliteTransient)
    } else {
      sqlite3_bind_null(stmt, 6)
    }
    if let provider {
      sqlite3_bind_text(stmt, 7, provider, -1, Self.sqliteTransient)
    } else {
      sqlite3_bind_null(stmt, 7)
    }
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

    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
    let detected = Self.detectLanguage(title: title, content: content)
    guard !trimmedTitle.isEmpty || !trimmedContent.isEmpty else {
      return MemoryTranslationResponse(
        available: false,
        cached: false,
        nodeId: nodeId,
        lang: lang,
        title: title,
        content: content,
        reason: "empty_source",
        detectedLang: detected
      )
    }

    let ratios = Self.scriptRatios(title: title, content: content)
    let targetMatchesMixed = detected == "mixed" && (
      (lang == "ru" && ratios.cyrillic >= 0.35)
        || (lang == "en" && ratios.latin >= 0.35)
    )
    if detected == lang || targetMatchesMixed {
      return MemoryTranslationResponse(
        available: true,
        cached: true,
        nodeId: nodeId,
        lang: lang,
        title: title,
        content: content,
        provider: "native",
        reason: "already_in_target_language",
        detectedLang: detected
      )
    }

    let hash = Self.contentHash(title: title, content: content)
    if let hit = lookup(nodeId: nodeId, lang: lang, expectedHash: hash) {
      return MemoryTranslationResponse(
        available: true,
        cached: true,
        nodeId: nodeId,
        lang: lang,
        title: hit.title,
        content: hit.content,
        provider: hit.provider,
        detectedLang: detected
      )
    }

    for ep in endpoints {
      if let translated = await callLocalModel(endpoint: ep, lang: lang, title: title, content: content) {
        try? store(
          nodeId: nodeId,
          lang: lang,
          title: translated.title,
          content: translated.content,
          contentHash: hash,
          provider: ep.name
        )
        return MemoryTranslationResponse(
          available: true,
          cached: false,
          nodeId: nodeId,
          lang: lang,
          title: translated.title,
          content: translated.content,
          provider: ep.name,
          detectedLang: detected
        )
      }
    }

    if let geminiKey = resolveGeminiAPIKey(),
      let translated = await callGeminiAPI(apiKey: geminiKey, lang: lang, title: title, content: content)
    {
      let providerName = "gemini:\(translated.model)"
      try? store(
        nodeId: nodeId,
        lang: lang,
        title: translated.title,
        content: translated.content,
        contentHash: hash,
        provider: providerName
      )
      return MemoryTranslationResponse(
        available: true,
        cached: false,
        nodeId: nodeId,
        lang: lang,
        title: translated.title,
        content: translated.content,
        provider: providerName,
        detectedLang: detected
      )
    }

    return MemoryTranslationResponse(
      available: false,
      cached: false,
      nodeId: nodeId,
      lang: lang,
      title: title,
      content: content,
      reason: "translator_unavailable",
      detectedLang: detected
    )
  }

  private func resolveGeminiAPIKey() -> String? {
    let configured = geminiAPIKeyFile?.trimmingCharacters(in: .whitespacesAndNewlines)
    let envPath = ProcessInfo.processInfo.environment["ARISOO_GEMINI_API_KEY_FILE"]?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let candidates: [String]
    if let configured, !configured.isEmpty {
      candidates = [(configured as NSString).expandingTildeInPath]
    } else if let envPath, !envPath.isEmpty {
      candidates = [(envPath as NSString).expandingTildeInPath]
    } else {
      candidates = [(Self.defaultGeminiKeyFile as NSString).expandingTildeInPath]
    }
    let fm = FileManager.default
    for path in candidates {
      guard fm.isReadableFile(atPath: path),
        let raw = try? String(contentsOfFile: path, encoding: .utf8)
      else { continue }
      let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if !key.isEmpty, key.count >= 16 {
        return key
      }
    }
    return nil
  }

  private func callLocalModel(
    endpoint: LocalEndpoint,
    lang: String,
    title: String,
    content: String
  ) async -> (title: String, content: String)? {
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
    let systemPrompt = "You are a precise technical translator. Translate BOTH \"title\" and \"content\" to \(targetLanguage) (do not leave \"title\" untranslated). Preserve code, paths, identifiers, URLs, and Jira/task keys verbatim. Reply ONLY with compact JSON: {\"title\":\"...\",\"content\":\"...\"}."
    let userPayload = (try? JSONEncoder().encode(["title": title, "content": content]))
      .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"

    let chatURL = endpoint.baseURL.appendingPathComponent("v1/chat/completions")
    var req = URLRequest(url: chatURL)
    req.httpMethod = "POST"
    req.timeoutInterval = Self.localRequestTimeoutSeconds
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

  private func callGeminiAPI(
    apiKey: String,
    lang: String,
    title: String,
    content: String
  ) async -> (title: String, content: String, model: String)? {
    let targetLanguage = lang == "ru" ? "Russian" : "English"
    let prompt = """
      You are a precise technical translator. Translate both "title" and "content" to \(targetLanguage).
      Preserve code blocks, file paths, identifiers, URLs, and Jira/task keys verbatim.
      Reply ONLY with valid JSON: {"title":"...","content":"..."}.
      """
    let userPayload = (try? JSONEncoder().encode(["title": title, "content": content]))
      .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    let bodyObj: [String: Any] = [
      "systemInstruction": ["parts": [["text": prompt]]],
      "contents": [["parts": [["text": userPayload]]]],
      "generationConfig": [
        "temperature": 0.1,
        "responseMimeType": "application/json",
      ],
    ]
    guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyObj) else { return nil }

    var modelChain: [String] = [geminiModel]
    for fb in Self.fallbackGeminiModels where !modelChain.contains(fb) {
      modelChain.append(fb)
    }
    let baseString = geminiBaseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    for model in modelChain {
      // Construct via URL(string:) so the literal colon before `:generateContent` is never percent-encoded.
      guard let url = URL(string: "\(baseString)/v1beta/models/\(model):generateContent") else { continue }
      var req = URLRequest(url: url)
      req.httpMethod = "POST"
      req.timeoutInterval = 15
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
      req.httpBody = bodyData

      guard let (data, resp) = try? await session.data(for: req),
        let http = resp as? HTTPURLResponse
      else { continue }
      if http.statusCode == 200,
        let parsed = try? JSONValue.parse(data: data),
        let text = parsed.objectValue?["candidates"]?.arrayValue?.first?
          .objectValue?["content"]?.objectValue?["parts"]?.arrayValue?.first?
          .objectValue?["text"]?.stringValue,
        let result = Self.parseTranslationJSON(text, fallbackTitle: title)
      {
        return (result.title, result.content, model)
      }
      // Only fall through to alternate models on 404/400 (model retired/unsupported); stop on 401/403.
      if http.statusCode == 401 || http.statusCode == 403 {
        return nil
      }
    }
    return nil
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
