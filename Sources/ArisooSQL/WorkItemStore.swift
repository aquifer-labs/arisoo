import ArisooCore
import Foundation
import SQLite3

/// Qualified unique identity for a work item across collections and scopes.
/// Two projects can independently mint `local:T-001` without colliding.
public struct WorkItemKey: Sendable, Codable, Hashable, Equatable {
  public var collection: String
  public var resolvedScope: String
  public var canonicalTaskRef: String

  public init(collection: String, resolvedScope: String, canonicalTaskRef: String) {
    self.collection = collection
    self.resolvedScope = resolvedScope
    self.canonicalTaskRef = canonicalTaskRef
  }

  public var nodeID: String {
    "work_item:\(canonicalTaskRef)"
  }

  public var compositeID: String {
    "\(collection)|\(resolvedScope)|\(canonicalTaskRef)"
  }

  enum CodingKeys: String, CodingKey {
    case collection
    case resolvedScope = "resolved_scope"
    case canonicalTaskRef = "canonical_task_ref"
  }
}

/// Thrown when `project`/`resolved_scope`/`collection` is omitted or collides across authorized scopes,
/// or when an incomplete scan prevents establishing uniqueness.
public struct WorkItemAmbiguityError: Error, Sendable {
  public let taskRef: String
  public let candidates: [WorkItemKey]
  public let incomplete: Bool
  public let nextCursor: String?

  public init(
    taskRef: String,
    candidates: [WorkItemKey],
    incomplete: Bool = false,
    nextCursor: String? = nil
  ) {
    self.taskRef = taskRef
    self.candidates = candidates
    self.incomplete = incomplete
    self.nextCursor = nextCursor
  }

  public var localizedDescription: String {
    if incomplete && candidates.count <= 1 {
      return "Cannot establish uniqueness for work item '\(taskRef)' because the scan was incomplete. Continue with cursor or specify collection and project."
    }
    return "Ambiguous work item '\(taskRef)' matches \(candidates.count) authorized scopes. Specify project and/or collection."
  }
}

/// Deterministic helpers for canonical `task_ref` parsing and classification.
public enum TaskRefHelper {
  public static let maxNodeIDChars = 128
  public static let maxTaskRefChars = 118
  public static let knownProviders: Set<String> = [
    "jira", "asana", "notion", "linear", "trello", "gh", "gh-pr", "obs", "local",
  ]
  public static let layer2Predicates: Set<String> = [
    "blocks", "parent_of", "relates_to", "duplicates", "implemented_by",
  ]
  public static let readTimeInverseMap: [String: String] = [
    "blocks": "blocked_by",
    "parent_of": "subtask_of",
    "implemented_by": "implements",
    "duplicates": "duplicated_by",
    "relates_to": "relates_to",
  ]

  /// Normalizes a canonical `<provider>:<key>` reference if valid; returns `nil` for legacy/unprefixed values.
  public static func parseCanonical(_ raw: String) -> (canonical: String, provider: String)? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.unicodeScalars.count <= maxTaskRefChars else { return nil }
    // Reject control chars, whitespace, quotes, query fragments inside task_ref
    for scalar in trimmed.unicodeScalars {
      if scalar.value < 0x21 || scalar.value == 0x7F || scalar == "?" || scalar == "&"
        || scalar == "\"" || scalar == "'"
      {
        return nil
      }
    }
    guard let colon = trimmed.firstIndex(of: ":") else { return nil }
    let rawProvider = String(trimmed[..<colon]).lowercased()
    let rawKey = String(trimmed[trimmed.index(after: colon)...])
    guard !rawProvider.isEmpty, !rawKey.isEmpty, isValidProvider(rawProvider) else { return nil }

    let normalizedKey: String
    switch rawProvider {
    case "local":
      let upper = rawKey.uppercased()
      let digits = upper.dropFirst(2)
      if upper.hasPrefix("T-"), !digits.isEmpty, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber),
         let num = UInt64(digits)
      {
        let s = String(num)
        let padded = s.count < 3 ? String(repeating: "0", count: 3 - s.count) + s : s
        normalizedKey = "T-\(padded)"
      } else {
        return nil
      }
    case "jira", "asana", "notion", "linear", "trello":
      normalizedKey = rawKey.uppercased()
    case "gh", "gh-pr":
      guard let hash = rawKey.firstIndex(of: "#") else { return nil }
      let repoPart = String(rawKey[..<hash]).lowercased()
      let numPart = String(rawKey[rawKey.index(after: hash)...])
      guard repoPart.contains("/"), !numPart.isEmpty, numPart.allSatisfy(\.isNumber) else { return nil }
      normalizedKey = "\(repoPart)#\(numPart)"
    case "obs":
      guard !rawKey.contains("\\"), !rawKey.contains(".."), !rawKey.hasPrefix("/") else { return nil }
      normalizedKey = rawKey
    default:
      normalizedKey = rawKey
    }

    let canonical = "\(rawProvider):\(normalizedKey)"
    guard canonical.unicodeScalars.count <= maxTaskRefChars,
      ("work_item:\(canonical)").unicodeScalars.count <= maxNodeIDChars
    else { return nil }
    return (canonical, rawProvider)
  }

  /// Strips an optional `work_item:` prefix and normalizes if canonical.
  public static func normalizeInputRef(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let stripped = trimmed.hasPrefix("work_item:") ? String(trimmed.dropFirst(10)) : trimmed
    return parseCanonical(stripped)?.canonical ?? stripped
  }

  private static func isValidProvider(_ provider: String) -> Bool {
    if knownProviders.contains(provider) { return true }
    guard let first = provider.first, first.isLowercase || first.isNumber else { return false }
    var prevDash = false
    for ch in provider {
      if ch.isLowercase || ch.isNumber {
        prevDash = false
      } else if ch == "-" && !prevDash {
        prevDash = true
      } else {
        return false
      }
    }
    return !prevDash
  }
}

/// Final-parsed-URL validator implementing `spec_task_spine.md` §5.1.1.
public enum WorkItemURLValidator {
  public struct Policy: Sendable, Equatable {
    public var allowedOrigins: [String]
    public var allowLoopbackHTTP: Bool

    public init(allowedOrigins: [String] = [], allowLoopbackHTTP: Bool = false) {
      self.allowedOrigins = allowedOrigins
      self.allowLoopbackHTTP = allowLoopbackHTTP
    }
  }

  public struct ValidationResult: Sendable, Equatable {
    public let url: String?
    public let isValid: Bool
    public let reason: String?

    public static func valid(_ url: String) -> ValidationResult {
      ValidationResult(url: url, isValid: true, reason: nil)
    }

    public static func invalid(_ reason: String) -> ValidationResult {
      ValidationResult(url: nil, isValid: false, reason: reason)
    }
  }

  private static let allowedObsidianQueryKeys: Set<String> = ["vault", "file", "heading"]
  private static let loopbackHosts: Set<String> = ["127.0.0.1", "localhost", "::1", "[::1]"]

  /// Strictly validates a candidate final URL after any template interpolation.
  /// Returns `ValidationResult.invalid(...)` on any policy violation so callers degrade to inert text.
  public static func validate(
    _ raw: String?,
    policy: Policy = Policy()
  ) -> ValidationResult {
    guard let raw else { return .invalid("empty") }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .invalid("empty") }

    // 1. Reject control characters (raw or encoded) and backslashes on raw input.
    if containsControlChar(raw) || containsControlChar(trimmed) {
      return .invalid("control character")
    }
    if containsEncodedControlChar(trimmed) {
      return .invalid("encoded control character")
    }
    if trimmed.contains("\\") {
      return .invalid("backslash")
    }
    if containsEncodedBackslash(trimmed) {
      return .invalid("encoded backslash")
    }
    if containsEncodedTraversal(trimmed) {
      return .invalid("encoded traversal")
    }

    guard let components = URLComponents(string: trimmed),
      let scheme = components.scheme?.lowercased(),
      !scheme.isEmpty
    else {
      return .invalid("malformed url")
    }

    // Reject raw or percent-decoded control characters in every URL component.
    let rawComponentFields: [String?] = [
      components.scheme,
      components.percentEncodedHost,
      components.percentEncodedPath,
      components.percentEncodedQuery,
      components.percentEncodedFragment,
    ]
    for field in rawComponentFields {
      guard let field else { continue }
      if containsControlChar(field) || containsEncodedControlChar(field) {
        return .invalid("control character in component")
      }
      if field.contains("\\") || containsEncodedBackslash(field) {
        return .invalid("backslash in component")
      }
      guard let decoded = fullyPercentDecode(field) else {
        return .invalid("invalid percent encoding")
      }
      if containsControlChar(decoded) || decoded.contains("\\") {
        return .invalid("decoded control character in component")
      }
    }

    // Reject userinfo (`user:pass@` or `user@`).
    if components.user != nil || components.password != nil
      || components.percentEncodedUser != nil || components.percentEncodedPassword != nil
    {
      return .invalid("userinfo forbidden")
    }

    // Check raw and decoded path traversal segments.
    let decodedPath = fullyPercentDecode(components.percentEncodedPath) ?? components.path
    if containsTraversalSegment(components.percentEncodedPath)
      || containsTraversalSegment(components.path)
      || containsTraversalSegment(decodedPath)
    {
      return .invalid("path traversal")
    }

    if scheme == "obsidian" {
      guard let host = components.host?.lowercased(), host == "open" else {
        return .invalid("obsidian action not allowed")
      }
      // Reject any port (including empty trailing colon like `obsidian://open:?...`).
      if components.port != nil || hasRawPortInAuthority(trimmed) {
        return .invalid("obsidian port forbidden")
      }
      // Strictly disallow extra path segments (allow only "" or "/").
      let rawPath = components.percentEncodedPath
      guard (components.path.isEmpty || components.path == "/")
        && (rawPath.isEmpty || rawPath == "/")
      else {
        return .invalid("obsidian extra path forbidden")
      }
      let rawItems = components.percentEncodedQueryItems ?? []
      let items = components.queryItems ?? []
      if rawItems.count != items.count {
        return .invalid("obsidian query malformed")
      }
      for (rawItem, item) in zip(rawItems, items) {
        guard let decodedKey = fullyPercentDecode(rawItem.name) else {
          return .invalid("obsidian query key invalid encoding")
        }
        let key = decodedKey.lowercased()
        guard allowedObsidianQueryKeys.contains(key),
          !containsControlChar(decodedKey),
          item.name.lowercased() == key
        else {
          return .invalid("obsidian query key not allowed")
        }
        let rawVal = rawItem.value ?? ""
        if containsControlChar(rawVal) || containsEncodedControlChar(rawVal)
          || rawVal.contains("\\") || containsEncodedBackslash(rawVal)
          || containsEncodedTraversal(rawVal)
        {
          return .invalid("obsidian query value invalid")
        }
        guard let val = fullyPercentDecode(rawVal) else {
          return .invalid("obsidian query value invalid encoding")
        }
        if containsControlChar(val) || val.contains("\\") {
          return .invalid("obsidian query value control character")
        }
        if key == "vault" {
          if val.contains("/") || rawVal.lowercased().contains("%2f")
            || val.contains("..") || containsTraversalSegment(val)
          {
            return .invalid("obsidian vault invalid")
          }
        } else if key == "file" {
          if val.hasPrefix("/") || rawVal.lowercased().hasPrefix("%2f")
            || containsTraversalSegment(val)
          {
            return .invalid("obsidian file path invalid")
          }
        }
      }
      guard let parsed = components.url else { return .invalid("obsidian url invalid") }
      return .valid(parsed.absoluteString)
    }

    guard scheme == "https" || scheme == "http" else {
      return .invalid("disallowed scheme")
    }
    guard let host = components.host?.lowercased(), !host.isEmpty else {
      return .invalid("missing host")
    }
    if let qItems = components.percentEncodedQueryItems {
      for qi in qItems {
        guard let dk = fullyPercentDecode(qi.name),
          let dv = qi.value.map({ fullyPercentDecode($0) }) ?? Optional("")
        else {
          return .invalid("invalid query encoding")
        }
        if containsControlChar(dk) || containsControlChar(dv) {
          return .invalid("control character in query item")
        }
      }
    }

    let isLoopback = loopbackHosts.contains(host)
    if scheme == "http" {
      guard policy.allowLoopbackHTTP && isLoopback else {
        return .invalid("plaintext http forbidden")
      }
    }

    let effectivePort = components.port ?? (scheme == "https" ? 443 : 80)
    let allowedSet = policy.allowedOrigins.compactMap { parseOrigin($0, allowLoopbackHTTP: policy.allowLoopbackHTTP) }
    guard !allowedSet.isEmpty else {
      return .invalid("no allowed origins configured")
    }
    guard allowedSet.contains(where: { $0.scheme == scheme && $0.host == host && $0.port == effectivePort }) else {
      return .invalid("origin not allowlisted")
    }
    guard let parsed = components.url else { return .invalid("invalid url") }
    return .valid(parsed.absoluteString)
  }

  /// Strict RFC 3986 path-segment percent encoding for template substitutions.
  public static func encodePathSegment(_ raw: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
  }

  private static func containsControlChar(_ s: String) -> Bool {
    s.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
  }

  private static func containsEncodedControlChar(_ s: String) -> Bool {
    let bytes = Array(s.utf8)
    var i = 0
    while i + 2 < bytes.count {
      if bytes[i] == 0x25 { // '%'
        if let hi = hexValue(bytes[i + 1]), let lo = hexValue(bytes[i + 2]) {
          let val = (hi << 4) | lo
          if val < 0x20 || val == 0x7F { return true }
          i += 3
          continue
        }
      }
      i += 1
    }
    return false
  }

  private static func containsEncodedBackslash(_ s: String) -> Bool {
    let lower = s.lowercased()
    return lower.contains("%5c") || lower.contains("%255c")
  }

  private static func containsEncodedTraversal(_ s: String) -> Bool {
    let lower = s.lowercased()
    return lower.contains("%2e%2e") || lower.contains(".%2e") || lower.contains("%2e.")
      || lower.contains("%252e%252e") || lower.contains("%2f..") || lower.contains("..%2f")
  }

  private static func fullyPercentDecode(_ s: String) -> String? {
    var current = s
    for _ in 0..<2 {
      guard current.contains("%") else { return current }
      guard let next = current.removingPercentEncoding else { return nil }
      if next == current { return current }
      current = next
    }
    return current
  }

  private static func hasRawPortInAuthority(_ raw: String) -> Bool {
    guard let schemeEnd = raw.range(of: "://") else { return false }
    let afterScheme = raw[schemeEnd.upperBound...]
    let authorityEnd = afterScheme.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? afterScheme.endIndex
    let authority = afterScheme[..<authorityEnd]
    return authority.contains(":")
  }

  private static func hexValue(_ byte: UInt8) -> UInt8? {
    switch byte {
    case 0x30...0x39: byte - 0x30
    case 0x41...0x46: byte - 0x41 + 10
    case 0x61...0x66: byte - 0x61 + 10
    default: nil
    }
  }

  private static func containsTraversalSegment(_ path: String) -> Bool {
    path.split(separator: "/").contains { seg in
      let s = seg.lowercased()
      return s == ".." || s == "%2e%2e" || s == ".%2e" || s == "%2e."
    }
  }

  private static func parseOrigin(
    _ raw: String,
    allowLoopbackHTTP: Bool
  ) -> (scheme: String, host: String, port: Int)? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let comps = URLComponents(string: trimmed),
      let scheme = comps.scheme?.lowercased(),
      let host = comps.host?.lowercased(),
      !host.isEmpty,
      comps.user == nil, comps.password == nil
    else { return nil }
    if scheme == "http" && !(allowLoopbackHTTP && loopbackHosts.contains(host)) {
      return nil
    }
    guard scheme == "https" || scheme == "http" else { return nil }
    let port = comps.port ?? (scheme == "https" ? 443 : 80)
    return (scheme, host, port)
  }
}

/// Per-project breakdown for unified cross-project work items.
public struct WorkItemProjectCount: Sendable, Codable, Equatable {
  public var project: String
  public var assocCount: Int
  public var partOfCount: Int

  public init(project: String, assocCount: Int = 0, partOfCount: Int = 0) {
    self.project = project
    self.assocCount = assocCount
    self.partOfCount = partOfCount
  }
}

/// Compact linked memory node reference returned with a work item summary.
public struct WorkItemMemoryNodeRef: Sendable, Codable, Equatable {
  public var id: String
  public var title: String
  public var namespace: String
  public var collection: String
  public var state: String

  public init(id: String, title: String, namespace: String, collection: String, state: String = "active") {
    self.id = id
    self.title = title
    self.namespace = namespace
    self.collection = collection
    self.state = state
  }
}

/// Durable SQLite store for drag-and-drop Kanban status overrides.
public actor WorkItemOverrideStore {
  private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
  public static let validStatuses: Set<String> = ["todo", "doing", "blocked", "done"]

  private final class DBHandle: @unchecked Sendable {
    let raw: OpaquePointer
    init(_ raw: OpaquePointer) { self.raw = raw }
    deinit { sqlite3_close(raw) }
  }

  private let dbHandle: DBHandle
  private var db: OpaquePointer? { dbHandle.raw }

  public init(sqlitePath: String) throws {
    let parent = URL(fileURLWithPath: sqlitePath).deletingLastPathComponent()
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    var handle: OpaquePointer?
    let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
    guard sqlite3_open_v2(sqlitePath, &handle, flags, nil) == SQLITE_OK, let handle else {
      let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
      if let handle { sqlite3_close(handle) }
      throw ArisooError.executionFailed("Failed to open work_item_overrides SQLite: \(msg)")
    }
    self.dbHandle = DBHandle(handle)
    sqlite3_busy_timeout(handle, 5000)
    let sql = """
      PRAGMA journal_mode = WAL;
      CREATE TABLE IF NOT EXISTS work_item_overrides (
        task_key TEXT PRIMARY KEY,
        status TEXT NOT NULL,
        updated_at TEXT NOT NULL
      );
      """
    var errPtr: UnsafeMutablePointer<CChar>?
    if sqlite3_exec(handle, sql, nil, nil, &errPtr) != SQLITE_OK {
      let msg = errPtr.map { String(cString: $0) } ?? "SQLite error"
      if let errPtr { sqlite3_free(errPtr) }
      throw ArisooError.executionFailed(msg)
    }
  }

  public func allOverrides() -> [String: String] {
    guard let db else { return [:] }
    var out: [String: String] = [:]
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, "SELECT task_key, status FROM work_item_overrides", -1, &stmt, nil) == SQLITE_OK,
      let stmt
    else { return [:] }
    defer { sqlite3_finalize(stmt) }
    while sqlite3_step(stmt) == SQLITE_ROW {
      if let k = sqlite3_column_text(stmt, 0).map({ String(cString: $0) }),
        let s = sqlite3_column_text(stmt, 1).map({ String(cString: $0) })
      {
        out[k] = s
      }
    }
    return out
  }

  public func status(for taskKey: String) -> String? {
    guard let db else { return nil }
    let normalized = Self.normalizeKey(taskKey)
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(
      db,
      "SELECT status FROM work_item_overrides WHERE task_key = ? LIMIT 1",
      -1,
      &stmt,
      nil
    ) == SQLITE_OK, let stmt else { return nil }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_text(stmt, 1, normalized, -1, Self.sqliteTransient)
    guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
    return sqlite3_column_text(stmt, 0).map { String(cString: $0) }
  }

  public func setStatus(_ rawStatus: String, for taskKey: String) throws -> (taskKey: String, status: String, updatedAt: String) {
    guard let db else { throw ArisooError.executionFailed("Work item override database is closed.") }
    let normalizedKey = Self.normalizeKey(taskKey)
    guard !normalizedKey.isEmpty, normalizedKey.count <= 256 else {
      throw ArisooError.invalidData("Invalid task key.")
    }
    let status = WorkItemStatusInferrer.normalizeStatus(rawStatus)
    guard Self.validStatuses.contains(status) else {
      throw ArisooError.invalidData("Invalid status '\(rawStatus)'. Use: todo, doing, blocked, done.")
    }
    let now = ISO8601DateFormatter().string(from: .now)
    let sql = """
      INSERT INTO work_item_overrides (task_key, status, updated_at)
      VALUES (?, ?, ?)
      ON CONFLICT(task_key) DO UPDATE SET
        status = excluded.status,
        updated_at = excluded.updated_at
      """
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
      throw ArisooError.executionFailed("Failed to prepare work item override upsert.")
    }
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_text(stmt, 1, normalizedKey, -1, Self.sqliteTransient)
    sqlite3_bind_text(stmt, 2, status, -1, Self.sqliteTransient)
    sqlite3_bind_text(stmt, 3, now, -1, Self.sqliteTransient)
    guard sqlite3_step(stmt) == SQLITE_DONE else {
      throw ArisooError.executionFailed("Failed to save work item override.")
    }
    return (normalizedKey, status, now)
  }

  public static func normalizeKey(_ raw: String) -> String {
    raw.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

/// Infers canonical Kanban status (`todo|doing|blocked|done`) from payload fields and content cues.
public enum WorkItemStatusInferrer {
  public static func normalizeStatus(_ raw: String) -> String {
    let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    switch lower {
    case "done", "closed", "resolved", "completed", "complete", "merged", "shipped", "archived":
      return "done"
    case "blocked", "waiting", "on_hold", "on-hold", "hold", "paused", "stalled":
      return "blocked"
    case "doing", "in_progress", "in-progress", "in progress", "active", "working", "review", "wip":
      return "doing"
    case "todo", "open", "backlog", "new", "planned", "pending":
      return "todo"
    default:
      return lower
    }
  }

  public static func infer(
    explicitStatus: String?,
    title: String,
    content: String,
    hasContradiction: Bool,
    state: String?
  ) -> String {
    if let explicit = explicitStatus?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
      let norm = normalizeStatus(explicit)
      if WorkItemOverrideStore.validStatuses.contains(norm) {
        return norm
      }
    }
    if state?.lowercased() == "archived" { return "done" }
    if hasContradiction { return "blocked" }
    let hay = (title + " " + content.prefix(600)).lowercased()
    if hay.contains("[x]") || hay.contains("completed") || hay.contains("resolved")
      || hay.contains("shipped") || hay.contains("merged") || hay.contains("выполнено")
      || hay.contains("закрыто") || hay.contains("готово")
    {
      return "done"
    }
    if hay.contains("blocked by") || hay.contains("blocker") || hay.contains("blocked:")
      || hay.contains("заблокир") || hay.contains("ожидает")
    {
      return "blocked"
    }
    if hay.contains("in progress") || hay.contains("in_progress") || hay.contains("wip")
      || hay.contains("working on") || hay.contains("implementing") || hay.contains("в работе")
    {
      return "doing"
    }
    return "todo"
  }
}

/// Generates Markdown/Obsidian/Bear-compatible Kanban boards and Notion-ready JSON.
public enum WorkItemMarkdownExporter {
  public static func export(items: [WorkItemSummary], title: String = "Arisoo Work Items") -> (markdown: String, notion: JSONValue) {
    let columns: [(key: String, label: String)] = [
      ("todo", "Todo"),
      ("doing", "Doing"),
      ("blocked", "Blocked"),
      ("done", "Done"),
    ]
    var grouped: [String: [WorkItemSummary]] = [:]
    for item in items {
      let col = WorkItemStatusInferrer.normalizeStatus(item.status)
      let key = columns.contains(where: { $0.key == col }) ? col : "todo"
      grouped[key, default: []].append(item)
    }

    var lines: [String] = [
      "---",
      "kanban-plugin: board",
      "source: arisoo",
      "exported_at: \(ISO8601DateFormatter().string(from: .now))",
      "---",
      "",
      "# \(title)",
      "",
    ]
    for col in columns {
      lines.append("## \(col.label)")
      lines.append("")
      let colItems = grouped[col.key] ?? []
      for item in colItems {
        let checkbox = col.key == "done" ? "[x]" : "[ ]"
        let scope = item.namespace ?? item.project ?? item.key.resolvedScope
        lines.append("- \(checkbox) **\(item.key.canonicalTaskRef)** \(item.title) `\(scope)` `\(item.provider)`")
      }
      lines.append("")
    }
    lines.append("%% kanban:settings")
    lines.append(#"```json"#)
    lines.append(#"{"kanban-plugin":"board"}"#)
    lines.append(#"```"#)
    lines.append("%%")

    let notionPages: [JSONValue] = items.map { item in
      let scope = item.namespace ?? item.project ?? item.key.resolvedScope
      return .object([
        "properties": .object([
          "Task": .object(["title": .array([.object(["text": .object(["content": .string(item.title)])])])]),
          "Key": .object(["rich_text": .array([.object(["text": .object(["content": .string(item.key.canonicalTaskRef)])])])]),
          "Status": .object(["select": .object(["name": .string(item.status)])]),
          "Provider": .object(["select": .object(["name": .string(item.provider)])]),
          "Namespace": .object(["rich_text": .array([.object(["text": .object(["content": .string(scope)])])])]),
          "Collection": .object(["select": .object(["name": .string(item.collection ?? item.key.collection)])]),
        ]),
      ])
    }
    let notion = JSONValue.object([
      "object": .string("list"),
      "title": .string(title),
      "count": .integer(Int64(items.count)),
      "results": .array(notionPages),
    ])
    return (lines.joined(separator: "\n"), notion)
  }
}

/// Summary row for `GET /api/memory/work-items`.
public struct WorkItemSummary: Sendable, Codable, Equatable {
  public var key: WorkItemKey
  public var provider: String
  public var status: String
  public var title: String
  public var namespace: String?
  public var project: String?
  public var owner: String?
  public var collection: String?
  public var state: String
  public var memoryNodes: [WorkItemMemoryNodeRef]
  public var externalURL: String?
  public var externalURLValid: Bool
  public var sourceLocator: String?
  public var secondaryRefs: [String]
  public var parentRef: String?
  public var partOfCount: Int
  public var associatedCount: Int
  public var edgeCount: Int
  public var hasContradictions: Bool
  public var lastActivityAt: String?
  public var isLegacy: Bool
  public var hasWorkItemRecord: Bool
  public var projects: [WorkItemProjectCount]

  public init(
    key: WorkItemKey,
    provider: String,
    status: String = "todo",
    title: String,
    namespace: String? = nil,
    project: String? = nil,
    owner: String? = nil,
    collection: String? = nil,
    state: String = "active",
    memoryNodes: [WorkItemMemoryNodeRef] = [],
    externalURL: String? = nil,
    externalURLValid: Bool = false,
    sourceLocator: String? = nil,
    secondaryRefs: [String] = [],
    parentRef: String? = nil,
    partOfCount: Int = 0,
    associatedCount: Int = 0,
    edgeCount: Int = 0,
    hasContradictions: Bool = false,
    lastActivityAt: String? = nil,
    isLegacy: Bool = false,
    hasWorkItemRecord: Bool = false,
    projects: [WorkItemProjectCount] = []
  ) {
    self.key = key
    self.provider = provider
    self.status = status
    self.title = title
    self.namespace = namespace ?? key.resolvedScope
    self.project = project ?? key.resolvedScope
    self.owner = owner
    self.collection = collection ?? key.collection
    self.state = state
    self.memoryNodes = memoryNodes
    self.externalURL = externalURL
    self.externalURLValid = externalURLValid
    self.sourceLocator = sourceLocator
    self.secondaryRefs = secondaryRefs
    self.parentRef = parentRef
    self.partOfCount = partOfCount
    self.associatedCount = associatedCount
    self.edgeCount = edgeCount
    self.hasContradictions = hasContradictions
    self.lastActivityAt = lastActivityAt
    self.isLegacy = isLegacy
    self.hasWorkItemRecord = hasWorkItemRecord
    self.projects = projects
  }

  enum CodingKeys: String, CodingKey {
    case key, provider, status, title, projects, namespace, project, owner, collection, state, memoryNodes
    case externalURL = "external_url"
    case externalURLValid = "external_url_valid"
    case sourceLocator = "source_locator"
    case secondaryRefs = "secondary_refs"
    case parentRef = "parent_ref"
    case partOfCount = "part_of_count"
    case associatedCount = "associated_count"
    case edgeCount = "edge_count"
    case hasContradictions = "has_contradictions"
    case lastActivityAt = "last_activity_at"
    case isLegacy = "is_legacy"
    case hasWorkItemRecord = "has_work_item_record"
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let key = try c.decode(WorkItemKey.self, forKey: .key)
    self.key = key
    self.provider = try c.decode(String.self, forKey: .provider)
    self.status = try c.decodeIfPresent(String.self, forKey: .status) ?? "todo"
    self.title = try c.decode(String.self, forKey: .title)
    self.namespace = try c.decodeIfPresent(String.self, forKey: .namespace) ?? key.resolvedScope
    self.project = try c.decodeIfPresent(String.self, forKey: .project) ?? key.resolvedScope
    self.owner = try c.decodeIfPresent(String.self, forKey: .owner)
    self.collection = try c.decodeIfPresent(String.self, forKey: .collection) ?? key.collection
    self.state = try c.decodeIfPresent(String.self, forKey: .state) ?? "active"
    self.memoryNodes = try c.decodeIfPresent([WorkItemMemoryNodeRef].self, forKey: .memoryNodes) ?? []
    self.externalURL = try c.decodeIfPresent(String.self, forKey: .externalURL)
    self.externalURLValid = try c.decodeIfPresent(Bool.self, forKey: .externalURLValid) ?? false
    self.sourceLocator = try c.decodeIfPresent(String.self, forKey: .sourceLocator)
    self.secondaryRefs = try c.decodeIfPresent([String].self, forKey: .secondaryRefs) ?? []
    self.parentRef = try c.decodeIfPresent(String.self, forKey: .parentRef)
    self.partOfCount = try c.decodeIfPresent(Int.self, forKey: .partOfCount) ?? 0
    self.associatedCount = try c.decodeIfPresent(Int.self, forKey: .associatedCount) ?? 0
    self.edgeCount = try c.decodeIfPresent(Int.self, forKey: .edgeCount) ?? 0
    self.hasContradictions = try c.decodeIfPresent(Bool.self, forKey: .hasContradictions) ?? false
    self.lastActivityAt = try c.decodeIfPresent(String.self, forKey: .lastActivityAt)
    self.isLegacy = try c.decodeIfPresent(Bool.self, forKey: .isLegacy) ?? false
    self.hasWorkItemRecord = try c.decodeIfPresent(Bool.self, forKey: .hasWorkItemRecord) ?? false
    self.projects = try c.decodeIfPresent([WorkItemProjectCount].self, forKey: .projects) ?? []
  }
}

/// Response envelope for `GET /api/memory/work-items`.
public struct WorkItemListResponse: Sendable, Codable, Equatable {
  public var items: [WorkItemSummary]
  public var legacyItems: [WorkItemSummary]
  public var legacyCount: Int
  public var collections: [String]
  public var nextCursor: String?
  public var incomplete: Bool
  public var totalScanned: Int

  public init(
    items: [WorkItemSummary],
    legacyItems: [WorkItemSummary] = [],
    legacyCount: Int = 0,
    collections: [String] = [],
    nextCursor: String? = nil,
    incomplete: Bool = false,
    totalScanned: Int = 0
  ) {
    self.items = items
    self.legacyItems = legacyItems
    self.legacyCount = legacyCount
    self.collections = collections
    self.nextCursor = nextCursor
    self.incomplete = incomplete
    self.totalScanned = totalScanned
  }

  enum CodingKeys: String, CodingKey {
    case items, collections, incomplete
    case legacyItems = "legacy_items"
    case legacyCount = "legacy_count"
    case nextCursor = "next_cursor"
    case totalScanned = "total_scanned"
  }
}

/// Layer 2 edge (forward stored or read-time computed inverse).
public struct WorkItemEdge: Sendable, Codable, Equatable {
  public var from: WorkItemKey
  public var to: WorkItemKey?
  public var toRef: String
  public var predicate: String
  public var direction: String
  public var isComputedInverse: Bool
  public var source: String

  public init(
    from: WorkItemKey,
    to: WorkItemKey? = nil,
    toRef: String,
    predicate: String,
    direction: String,
    isComputedInverse: Bool = false,
    source: String = "relation"
  ) {
    self.from = from
    self.to = to
    self.toRef = toRef
    self.predicate = predicate
    self.direction = direction
    self.isComputedInverse = isComputedInverse
    self.source = source
  }

  enum CodingKeys: String, CodingKey {
    case from, to, predicate, direction, source
    case toRef = "to_ref"
    case isComputedInverse = "is_computed_inverse"
  }
}

/// Chronological cross-session traceability row for a work item.
public struct WorkItemTimelineEvent: Sendable, Codable, Equatable {
  public var id: UUID
  public var nodeID: String?
  public var collection: String
  public var scope: String
  public var title: String
  public var content: String
  public var timestamp: String?
  public var eventStart: String?
  public var eventEnd: String?
  public var sessionID: String?
  public var agentID: String?
  public var recordKind: String?
  public var okfType: String?
  public var linkKind: String
  public var supersedesID: String?
  public var hasContradiction: Bool
  public var evidenceRef: String?
  public var sources: [String]
  public var verified: [String]

  public init(
    id: UUID,
    nodeID: String? = nil,
    collection: String,
    scope: String,
    title: String,
    content: String,
    timestamp: String? = nil,
    eventStart: String? = nil,
    eventEnd: String? = nil,
    sessionID: String? = nil,
    agentID: String? = nil,
    recordKind: String? = nil,
    okfType: String? = nil,
    linkKind: String,
    supersedesID: String? = nil,
    hasContradiction: Bool = false,
    evidenceRef: String? = nil,
    sources: [String] = [],
    verified: [String] = []
  ) {
    self.id = id
    self.nodeID = nodeID
    self.collection = collection
    self.scope = scope
    self.title = title
    self.content = content
    self.timestamp = timestamp
    self.eventStart = eventStart
    self.eventEnd = eventEnd
    self.sessionID = sessionID
    self.agentID = agentID
    self.recordKind = recordKind
    self.okfType = okfType
    self.linkKind = linkKind
    self.supersedesID = supersedesID
    self.hasContradiction = hasContradiction
    self.evidenceRef = evidenceRef
    self.sources = sources
    self.verified = verified
  }

  enum CodingKeys: String, CodingKey {
    case id, collection, scope, title, content, timestamp, sources, verified
    case nodeID = "node_id"
    case eventStart = "event_start"
    case eventEnd = "event_end"
    case sessionID = "session_id"
    case agentID = "agent_id"
    case recordKind = "record_kind"
    case okfType = "okf_type"
    case linkKind = "link_kind"
    case supersedesID = "supersedes_id"
    case hasContradiction = "has_contradiction"
    case evidenceRef = "evidence_ref"
  }
}

/// Response envelope for `GET /api/memory/work-items/detail`.
public struct WorkItemDetailResponse: Sendable, Codable, Equatable {
  public var key: WorkItemKey
  public var title: String?
  public var provider: String
  public var status: String?
  public var externalURL: String?
  public var externalURLValid: Bool
  public var sourceLocator: String?
  public var secondaryRefs: [String]
  public var parentRef: String?
  public var hasWorkItemRecord: Bool
  public var outgoingEdges: [WorkItemEdge]
  public var incomingEdges: [WorkItemEdge]
  public var timeline: [WorkItemTimelineEvent]
  public var nextCursor: String?
  public var incomplete: Bool

  public init(
    key: WorkItemKey,
    title: String? = nil,
    provider: String,
    status: String? = nil,
    externalURL: String? = nil,
    externalURLValid: Bool = false,
    sourceLocator: String? = nil,
    secondaryRefs: [String] = [],
    parentRef: String? = nil,
    hasWorkItemRecord: Bool = false,
    outgoingEdges: [WorkItemEdge] = [],
    incomingEdges: [WorkItemEdge] = [],
    timeline: [WorkItemTimelineEvent] = [],
    nextCursor: String? = nil,
    incomplete: Bool = false
  ) {
    self.key = key
    self.title = title
    self.provider = provider
    self.status = status
    self.externalURL = externalURL
    self.externalURLValid = externalURLValid
    self.sourceLocator = sourceLocator
    self.secondaryRefs = secondaryRefs
    self.parentRef = parentRef
    self.hasWorkItemRecord = hasWorkItemRecord
    self.outgoingEdges = outgoingEdges
    self.incomingEdges = incomingEdges
    self.timeline = timeline
    self.nextCursor = nextCursor
    self.incomplete = incomplete
  }

  enum CodingKeys: String, CodingKey {
    case key, title, provider, status, timeline, incomplete
    case externalURL = "external_url"
    case externalURLValid = "external_url_valid"
    case sourceLocator = "source_locator"
    case secondaryRefs = "secondary_refs"
    case parentRef = "parent_ref"
    case hasWorkItemRecord = "has_work_item_record"
    case outgoingEdges = "outgoing_edges"
    case incomingEdges = "incoming_edges"
    case nextCursor = "next_cursor"
  }
}

/// Node in `GET /api/memory/work-items/dag`.
public struct WorkItemDAGNode: Sendable, Codable, Equatable {
  public var id: String
  public var key: WorkItemKey
  public var kind: String
  public var label: String
  public var provider: String?
  public var status: String?
  public var externalURL: String?
  public var blockedByCount: Int
  public var blocksCount: Int
  public var inCycle: Bool
  public var isBlockerRoot: Bool
  public var isLegacy: Bool
  public var memoryID: String?
  public var satelliteTruncatedCount: Int

  public init(
    id: String,
    key: WorkItemKey,
    kind: String = "work_item",
    label: String,
    provider: String? = nil,
    status: String? = nil,
    externalURL: String? = nil,
    blockedByCount: Int = 0,
    blocksCount: Int = 0,
    inCycle: Bool = false,
    isBlockerRoot: Bool = false,
    isLegacy: Bool = false,
    memoryID: String? = nil,
    satelliteTruncatedCount: Int = 0
  ) {
    self.id = id
    self.key = key
    self.kind = kind
    self.label = label
    self.provider = provider
    self.status = status
    self.externalURL = externalURL
    self.blockedByCount = blockedByCount
    self.blocksCount = blocksCount
    self.inCycle = inCycle
    self.isBlockerRoot = isBlockerRoot
    self.isLegacy = isLegacy
    self.memoryID = memoryID
    self.satelliteTruncatedCount = satelliteTruncatedCount
  }

  enum CodingKeys: String, CodingKey {
    case id, key, kind, label, provider, status
    case externalURL = "external_url"
    case blockedByCount = "blocked_by_count"
    case blocksCount = "blocks_count"
    case inCycle = "in_cycle"
    case isBlockerRoot = "is_blocker_root"
    case isLegacy = "is_legacy"
    case memoryID = "memory_id"
    case satelliteTruncatedCount = "satellite_truncated_count"
  }
}

/// Directed edge in `GET /api/memory/work-items/dag`.
public struct WorkItemDAGEdge: Sendable, Codable, Equatable {
  public var from: String
  public var to: String
  public var predicate: String
  public var layer: Int
  public var fromParentRef: Bool

  public init(from: String, to: String, predicate: String, layer: Int = 2, fromParentRef: Bool = false) {
    self.from = from
    self.to = to
    self.predicate = predicate
    self.layer = layer
    self.fromParentRef = fromParentRef
  }

  enum CodingKeys: String, CodingKey {
    case from, to, predicate, layer
    case fromParentRef = "from_parent_ref"
  }
}

/// Response envelope for `GET /api/memory/work-items/dag`.
public struct WorkItemDAGResponse: Sendable, Codable, Equatable {
  public var nodes: [WorkItemDAGNode]
  public var edges: [WorkItemDAGEdge]
  public var cycles: [[String]]
  public var hasCycles: Bool
  public var focusKey: WorkItemKey?
  public var includeMemories: Bool
  public var nextCursor: String?
  public var incomplete: Bool

  public init(
    nodes: [WorkItemDAGNode],
    edges: [WorkItemDAGEdge],
    cycles: [[String]] = [],
    hasCycles: Bool = false,
    focusKey: WorkItemKey? = nil,
    includeMemories: Bool = false,
    nextCursor: String? = nil,
    incomplete: Bool = false
  ) {
    self.nodes = nodes
    self.edges = edges
    self.cycles = cycles
    self.hasCycles = hasCycles
    self.focusKey = focusKey
    self.includeMemories = includeMemories
    self.nextCursor = nextCursor
    self.incomplete = incomplete
  }

  enum CodingKeys: String, CodingKey {
    case nodes, edges, cycles
    case hasCycles = "has_cycles"
    case focusKey = "focus_key"
    case includeMemories = "include_memories"
    case nextCursor = "next_cursor"
    case incomplete
  }
}

/// Query parameters for `workItems(...)`.
public struct WorkItemQuery: Sendable {
  public var collections: [String]?
  public var project: String?
  public var namespace: String?
  public var owner: String?
  public var provider: String?
  public var state: String?
  public var status: String?
  public var includeSessions: Bool
  public var query: String
  public var limit: Int
  public var cursor: String?
  public var maxScanPages: Int

  public init(
    collections: [String]? = nil,
    project: String? = nil,
    namespace: String? = nil,
    owner: String? = nil,
    provider: String? = nil,
    state: String? = nil,
    status: String? = nil,
    includeSessions: Bool = false,
    query: String = "",
    limit: Int = 100,
    cursor: String? = nil,
    maxScanPages: Int = 40
  ) {
    self.collections = collections
    self.project = project
    self.namespace = namespace
    self.owner = owner
    self.provider = provider
    self.state = state
    self.status = status
    self.includeSessions = includeSessions
    self.query = query
    self.limit = max(1, min(limit, 500))
    self.cursor = cursor
    self.maxScanPages = max(1, min(maxScanPages, 200))
  }
}

/// Cycle detection helper for Layer 2 `blocks` and `parent_of` edges (checked independently so a child blocking its parent epic is not a false cycle).
public enum WorkItemGraphAnalyzer {
  public static func detectCycles(nodes: [String], edges: [WorkItemDAGEdge]) -> (cycles: [[String]], cycleNodes: Set<String>) {
    var cycles: [[String]] = []
    var cycleNodes = Set<String>()
    var seenCycleSigs = Set<String>()

    for targetPredicate in ["blocks", "parent_of"] {
      var adj: [String: [String]] = [:]
      for e in edges where e.layer == 2 && e.predicate == targetPredicate {
        adj[e.from, default: []].append(e.to)
      }
      var state: [String: Int] = [:] // 0 = unvisited, 1 = visiting, 2 = done
      var stack: [String] = []

      func dfs(_ u: String) {
        state[u] = 1
        stack.append(u)
        for v in adj[u, default: []] {
          let st = state[v, default: 0]
          if st == 1 {
            if let idx = stack.firstIndex(of: v) {
              let cyc = Array(stack[idx...])
              let sig = targetPredicate + ":" + cyc.sorted().joined(separator: "->")
              if seenCycleSigs.insert(sig).inserted {
                cycles.append(cyc)
              }
              for n in cyc { cycleNodes.insert(n) }
            }
          } else if st == 0 {
            dfs(v)
          }
        }
        stack.removeLast()
        state[u] = 2
      }

      for n in nodes.sorted() where state[n, default: 0] == 0 {
        dfs(n)
      }
    }
    return (cycles, cycleNodes)
  }
}

/// Unified scan + item-level pagination cursor for work-item queries.
struct WorkItemScanCursor: Codable, Sendable, Equatable {
  let colIndex: Int
  let offset: JSONValue?
  let afterActivity: String?
  let afterRef: String?
  let afterCompositeID: String?

  init(
    colIndex: Int,
    offset: JSONValue?,
    afterActivity: String? = nil,
    afterRef: String? = nil,
    afterCompositeID: String? = nil
  ) {
    self.colIndex = colIndex
    self.offset = offset
    self.afterActivity = afterActivity
    self.afterRef = afterRef
    self.afterCompositeID = afterCompositeID
  }
}

enum WorkItemCursorCodec {
  static func encode(_ c: WorkItemScanCursor) -> String? {
    guard let data = try? JSONEncoder().encode(c) else { return nil }
    return data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  static func decode(_ raw: String?) -> WorkItemScanCursor? {
    guard let raw, !raw.isEmpty else { return nil }
    var padded = raw
      .replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    while padded.count % 4 != 0 { padded.append("=") }
    guard let data = Data(base64Encoded: padded) else { return nil }
    return try? JSONDecoder().decode(WorkItemScanCursor.self, from: data)
  }
}

/// Internal parsed projection of a Qdrant point for work-item aggregation & traceability.
struct WorkItemRecordProjection: Sendable {
  let id: UUID
  let collection: String
  let resolvedScope: String
  let namespace: String
  let owner: String?
  let recordState: String
  let isSessionChunk: Bool
  let entityKind: String?
  let nodeID: String?
  let taskID: String?
  let primaryRef: String?
  let secondaryRefs: [String]
  let parentRef: String?
  let provider: String?
  let status: String?
  let title: String
  let content: String
  let externalURL: String?
  let sourceLocator: String?
  let sessionID: String?
  let agentID: String?
  let recordKind: String?
  let okfType: String?
  let createdAt: String?
  let eventStart: String?
  let eventEnd: String?
  let supersedesID: String?
  let evidenceRef: String?
  let sources: [String]
  let verified: [String]
  let hasContradiction: Bool
  let relations: [MemoryRelation]

  static func isExcludedKind(_ raw: String?) -> Bool {
    guard let k = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !k.isEmpty else {
      return false
    }
    if k.hasPrefix("artesian.control") || k.hasPrefix("artesian.compat") { return true }
    return ["control", "compat", "pending_op", "evidence_chunk"].contains(k)
  }

  static func isStagedOrRetracted(payload: [String: JSONValue], metadata: [String: JSONValue]?) -> Bool {
    if let state = payload["state"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
      state == "retracted" || state == "staged"
    {
      return true
    }
    let phaseKeys = ["artesian_revision_phase", "artesian.revision.phase", "phase"]
    for pk in phaseKeys {
      if let phase = payload[pk]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
        phase == "staged"
      {
        return true
      }
      if let phase = metadata?[pk]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
        phase == "staged"
      {
        return true
      }
    }
    return false
  }

  static func resolveOwnerQualifiedScope(
    payload: [String: JSONValue],
    metadata: [String: JSONValue]?,
    collection: String
  ) -> String {
    func nonEmpty(_ raw: String?) -> String? {
      guard let t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
      return t
    }
    func qualify(_ value: String, owner: String?) -> String {
      guard let owner, !value.contains("/") else { return value }
      return "\(owner)/\(value)"
    }

    let owner = nonEmpty(payload["owner"]?.stringValue)
      ?? nonEmpty(metadata?["owner"]?.stringValue)
      ?? nonEmpty(payload["user_id"]?.stringValue)
      ?? nonEmpty(metadata?["user_id"]?.stringValue)

    if let explicit = nonEmpty(payload["resolved_scope"]?.stringValue)
      ?? nonEmpty(metadata?["resolved_scope"]?.stringValue)
    {
      return qualify(explicit, owner: owner)
    }
    if let wik = nonEmpty(metadata?["work_item_key"]?.stringValue) {
      let parts = wik.components(separatedBy: "::")
      if parts.count >= 3, let wikScope = nonEmpty(parts[1]) {
        return qualify(wikScope, owner: owner)
      }
    }
    if let ns = nonEmpty(payload["namespace_path"]?.stringValue) {
      return qualify(ns, owner: owner)
    }
    if let proj = nonEmpty(payload["project"]?.stringValue) {
      return qualify(proj, owner: owner)
    }
    if let rawScope = nonEmpty(payload["scope"]?.stringValue) {
      return qualify(rawScope, owner: owner)
    }
    if let owner {
      return "\(owner)/\(collection)"
    }
    return collection
  }

  static func decode(from point: JSONValue, collection: String) -> WorkItemRecordProjection? {
    guard case .object(let obj) = point,
      let rawID = obj["id"],
      case .object(let payload) = obj["payload"]
    else { return nil }

    let metaObj = payload["metadata"]?.objectValue
    let rawIDStr = idString(rawID).trimmingCharacters(in: .whitespacesAndNewlines)
    if rawIDStr == "__artesian_compat" { return nil }
    if payload["node_id"]?.stringValue == "__artesian_compat" { return nil }
    if payload["id"]?.stringValue == "__artesian_compat" { return nil }
    if isExcludedKind(payload["kind"]?.stringValue) { return nil }
    if isExcludedKind(metaObj?["kind"]?.stringValue) { return nil }
    let entityKind = payload["entity_kind"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if isExcludedKind(entityKind) { return nil }
    if let entityKind, !entityKind.isEmpty,
      !["memory", "okf_concept", "work_item"].contains(entityKind)
    {
      return nil
    }
    if isStagedOrRetracted(payload: payload, metadata: metaObj) { return nil }

    let scope = resolveOwnerQualifiedScope(payload: payload, metadata: metaObj, collection: collection)
    let extDict = parseExtV2(metaObj?["artesian.v2.ext"])
    let wiObj = extDict?["work_item"]?.objectValue

    let content = payload["content"]?.stringValue ?? ""
    let title = wiObj?["title"]?.stringValue
      ?? payload["title"]?.stringValue
      ?? metaObj?["title"]?.stringValue
      ?? deriveTitle(from: content, fallback: collection)
    let taskID = payload["task_id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalizedTaskRefs: [String] = (
      payload["task_refs"]?.arrayValue ?? metaObj?["task_refs"]?.arrayValue ?? []
    )
      .compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    let canonicalFromTaskRefs = normalizedTaskRefs.first { TaskRefHelper.parseCanonical($0) != nil }
    let explicitPrimary = wiObj?["primary_ref"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    let primaryRef: String? = {
      if let explicitPrimary, !explicitPrimary.isEmpty { return explicitPrimary }
      if let canonicalFromTaskRefs { return canonicalFromTaskRefs }
      if let taskID, !taskID.isEmpty { return taskID }
      return normalizedTaskRefs.first
    }()
    var secondarySet = Set<String>()
    var secondaryRefs: [String] = []
    for raw in (wiObj?["secondary_refs"]?.arrayValue ?? []).compactMap({
      $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    }) + normalizedTaskRefs {
      guard !raw.isEmpty, raw != primaryRef, secondarySet.insert(raw).inserted else { continue }
      secondaryRefs.append(raw)
    }
    let parentRef = (wiObj?["parent_ref"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines))
      .flatMap { $0.isEmpty ? nil : $0 }
    let provider = (wiObj?["provider"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines))
      .flatMap { $0.isEmpty ? nil : $0.lowercased() }
    let status = (wiObj?["status"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines))
      .flatMap { $0.isEmpty ? nil : $0.lowercased() }
    let externalURL = wiObj?["external_url"]?.stringValue
      ?? payload["external_url"]?.stringValue
    let sourceLocator = wiObj?["source_locator"]?.stringValue

    let relations: [MemoryRelation] = (payload["relations"]?.arrayValue ?? []).compactMap { item in
      guard let ro = item.objectValue,
        let pred = ro["predicate"]?.stringValue,
        let objVal = ro["object"]?.stringValue
      else { return nil }
      return MemoryRelation(
        subject: ro["subject"]?.stringValue ?? "",
        predicate: pred,
        object: objVal,
        targetID: ro["target_id"]?.stringValue,
        sourceNodeID: ro["source_node_id"]?.stringValue
      )
    }

    let hasContradiction = relations.contains { $0.predicate.lowercased() == "contradicts" }
    let verified = (payload["verified"]?.arrayValue ?? extDict?["verified"]?.arrayValue ?? [])
      .compactMap { item -> String? in
        if let s = item.stringValue { return s }
        if let by = item.objectValue?["by"]?.stringValue { return by }
        return nil
      }
    let sources = (payload["sources"]?.arrayValue ?? extDict?["sources"]?.arrayValue ?? [])
      .compactMap { item -> String? in
        if let s = item.stringValue { return s }
        if let r = item.objectValue?["resource"]?.stringValue { return r }
        return nil
      }
    let evidenceRef = payload["evidence_ref"]?.stringValue
      ?? metaObj?["evidence_ref"]?.stringValue
      ?? payload["source"]?.stringValue

    let rawNamespace = payload["namespace_path"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? scope
    let rawOwner = payload["owner"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
      ?? metaObj?["owner"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
      ?? payload["user_id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
      ?? metaObj?["user_id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    let isArchived = payload["archived"]?.boolValue == true
      || payload["state"]?.stringValue?.lowercased() == "archived"
    let recState = isArchived ? "archived" : "active"
    let lowerNS = rawNamespace.lowercased()
    let lowerKind = (payload["record_kind"]?.stringValue ?? "").lowercased()
    let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
    let isSessionChunk = lowerNS.contains("_sessions")
      || lowerKind == "session"
      || lowerKind == "session_chunk"
      || (lowerNS.contains("session") && trimmedContent.hasPrefix("{"))

    return WorkItemRecordProjection(
      id: uuidFromID(rawIDStr),
      collection: collection,
      resolvedScope: scope,
      namespace: rawNamespace,
      owner: (rawOwner?.isEmpty == false) ? rawOwner : nil,
      recordState: recState,
      isSessionChunk: isSessionChunk,
      entityKind: entityKind,
      nodeID: payload["node_id"]?.stringValue,
      taskID: taskID?.isEmpty == true ? nil : taskID,
      primaryRef: primaryRef,
      secondaryRefs: secondaryRefs,
      parentRef: parentRef,
      provider: provider,
      status: status,
      title: title,
      content: content,
      externalURL: externalURL,
      sourceLocator: sourceLocator,
      sessionID: payload["session_id"]?.stringValue,
      agentID: payload["agent_id"]?.stringValue,
      recordKind: payload["record_kind"]?.stringValue,
      okfType: payload["okf_type"]?.stringValue ?? metaObj?["okf_type"]?.stringValue,
      createdAt: payload["created_at"]?.stringValue ?? payload["timestamp"]?.stringValue,
      eventStart: payload["event_start"]?.stringValue ?? extDict?["event_start"]?.stringValue,
      eventEnd: payload["event_end"]?.stringValue ?? extDict?["event_end"]?.stringValue,
      supersedesID: payload["supersedes_id"]?.stringValue,
      evidenceRef: evidenceRef,
      sources: sources,
      verified: verified,
      hasContradiction: hasContradiction,
      relations: relations
    )
  }

  private static func parseExtV2(_ value: JSONValue?) -> [String: JSONValue]? {
    QdrantHelpers.parseExtV2(value)
  }

  private static func idString(_ value: JSONValue) -> String {
    QdrantHelpers.idString(value)
  }

  private static func deriveTitle(from content: String, fallback: String) -> String {
    QdrantHelpers.deriveTitle(from: content, fallback: fallback)
  }

  private static func uuidFromID(_ raw: String) -> UUID {
    QdrantHelpers.deterministicUUID(for: raw)
  }
}

/// Aggregates parsed record projections into WorkItem summaries, details, and Layer 2 DAGs.
enum WorkItemAggregator {
  static func buildList(
    records: [WorkItemRecordProjection],
    query: WorkItemQuery,
    collections: [String],
    nextCursor: String?,
    incomplete: Bool,
    urlPolicy: WorkItemURLValidator.Policy,
    scanWindowStart: (colIndex: Int, offset: JSONValue?) = (0, nil)
  ) -> WorkItemListResponse {
    var canonicalBuckets: [WorkItemKey: MutableBucket] = [:]
    var legacyBuckets: [WorkItemKey: MutableBucket] = [:]

    func ensureBucket(key: WorkItemKey, isLegacy: Bool) -> MutableBucket {
      if isLegacy {
        if let existing = legacyBuckets[key] { return existing }
        let b = MutableBucket(key: key, provider: "legacy", isLegacy: true)
        legacyBuckets[key] = b
        return b
      } else {
        if let existing = canonicalBuckets[key] { return existing }
        let prov = TaskRefHelper.parseCanonical(key.canonicalTaskRef)?.provider ?? "unknown"
        let b = MutableBucket(key: key, provider: prov, isLegacy: false)
        canonicalBuckets[key] = b
        return b
      }
    }

    for rec in records {
      if !query.includeSessions && rec.isSessionChunk {
        continue
      }
      if let scopeFilter = query.project, !scopeFilter.isEmpty, rec.resolvedScope != scopeFilter {
        continue
      }
      if let nsPrefix = query.namespace?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
        !nsPrefix.isEmpty
      {
        let matchesNS = rec.namespace.lowercased().hasPrefix(nsPrefix)
          || rec.resolvedScope.lowercased().hasPrefix(nsPrefix)
        if !matchesNS { continue }
      }
      if let ownerFilter = query.owner?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
        !ownerFilter.isEmpty,
        (rec.owner ?? "").lowercased() != ownerFilter
      {
        continue
      }
      if rec.entityKind == "work_item" {
        let rawRef = rec.primaryRef ?? rec.nodeID.map { TaskRefHelper.normalizeInputRef($0) } ?? rec.taskID ?? ""
        guard !rawRef.isEmpty else { continue }
        let parsed = TaskRefHelper.parseCanonical(rawRef)
        let ref = parsed?.canonical ?? rawRef
        let key = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: ref)
        let b = ensureBucket(key: key, isLegacy: parsed == nil)
        b.absorbWorkItemRecord(rec, providerOverride: parsed?.provider ?? rec.provider, urlPolicy: urlPolicy)
        // Ensure referenced secondary refs also appear inside same scope
        for sec in rec.secondaryRefs {
          if let sp = TaskRefHelper.parseCanonical(sec) {
            let sk = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: sp.canonical)
            let sb = ensureBucket(key: sk, isLegacy: false)
            sb.noteActivity(rec.createdAt)
          }
        }
        continue
      }

      // Memory / OKF concept record
      var seenForRecord = Set<String>()
      if let pref = rec.primaryRef, !pref.isEmpty {
        let parsed = TaskRefHelper.parseCanonical(pref)
        let ref = parsed?.canonical ?? pref
        let key = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: ref)
        let b = ensureBucket(key: key, isLegacy: parsed == nil)
        b.associatedCount += 1
        b.absorbMemoryRecord(rec)
        if rec.hasContradiction { b.hasContradictions = true }
        seenForRecord.insert(ref)
      }
      for sec in rec.secondaryRefs {
        let parsed = TaskRefHelper.parseCanonical(sec)
        let ref = parsed?.canonical ?? sec
        guard seenForRecord.insert(ref).inserted else { continue }
        let key = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: ref)
        let b = ensureBucket(key: key, isLegacy: parsed == nil)
        b.associatedCount += 1
        b.absorbMemoryRecord(rec)
        if rec.hasContradiction { b.hasContradictions = true }
      }
      for rel in rec.relations where rel.predicate.lowercased() == "part_of" {
        let obj = rel.object.trimmingCharacters(in: .whitespacesAndNewlines)
        guard obj.hasPrefix("work_item:") || obj.hasPrefix("task:") else { continue }
        let stripped = obj.hasPrefix("work_item:") ? String(obj.dropFirst(10)) : String(obj.dropFirst(5))
        let parsed = TaskRefHelper.parseCanonical(stripped)
        let ref = parsed?.canonical ?? stripped
        let key = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: ref)
        let b = ensureBucket(key: key, isLegacy: parsed == nil)
        b.partOfCount += 1
        b.absorbMemoryRecord(rec)
        if rec.hasContradiction { b.hasContradictions = true }
      }
    }

    // Deduplicate globally unique cross-project work items (e.g. jira:OKDWH-17642, gh:org/repo#12)
    // within the SAME collection while keeping project-scoped `local:*` refs and distinct collections
    // strictly isolated.
    struct UnifiedGroupKey: Hashable {
      let collection: String
      let canonicalRef: String
      let scopeIsolation: String
    }
    var unifiedGroups: [UnifiedGroupKey: [WorkItemSummary]] = [:]
    for summary in canonicalBuckets.values.map({ $0.freeze() }) {
      let scopeIso = summary.provider.lowercased() == "local" ? summary.key.resolvedScope : ""
      let gk = UnifiedGroupKey(
        collection: summary.key.collection,
        canonicalRef: summary.key.canonicalTaskRef,
        scopeIsolation: scopeIso
      )
      unifiedGroups[gk, default: []].append(summary)
    }
    let mergedCanonical: [WorkItemSummary] = unifiedGroups.values.map { group in
      let sorted = group.sorted { a, b in
        let ta = a.associatedCount + a.partOfCount
        let tb = b.associatedCount + b.partOfCount
        if ta != tb { return ta > tb }
        if a.hasWorkItemRecord != b.hasWorkItemRecord { return a.hasWorkItemRecord }
        return (a.lastActivityAt ?? "") > (b.lastActivityAt ?? "")
      }
      var primary = sorted[0]
      let projectCounts = sorted.map {
        WorkItemProjectCount(
          project: $0.key.resolvedScope,
          assocCount: $0.associatedCount,
          partOfCount: $0.partOfCount
        )
      }
      if sorted.count == 1 {
        primary.projects = projectCounts
        return primary
      }
      var sec = Set(primary.secondaryRefs)
      var totalPartOf = 0
      var totalAssoc = 0
      var totalEdges = 0
      var anyContra = false
      var anyWI = false
      var latest = primary.lastActivityAt
      for item in sorted {
        totalPartOf += item.partOfCount
        totalAssoc += item.associatedCount
        totalEdges += item.edgeCount
        if item.hasContradictions { anyContra = true }
        if item.hasWorkItemRecord { anyWI = true }
        for s in item.secondaryRefs { sec.insert(s) }
        if primary.externalURL == nil, let url = item.externalURL, item.externalURLValid {
          primary.externalURL = url
          primary.externalURLValid = true
        }
        if primary.title == primary.key.canonicalTaskRef, item.title != item.key.canonicalTaskRef {
          primary.title = item.title
        }
        if let ts = item.lastActivityAt, !ts.isEmpty, (latest == nil || ts > latest!) {
          latest = ts
        }
      }
      primary.partOfCount = totalPartOf
      primary.associatedCount = totalAssoc
      primary.edgeCount = totalEdges
      primary.hasContradictions = anyContra
      primary.hasWorkItemRecord = anyWI
      primary.secondaryRefs = Array(sec).sorted()
      primary.lastActivityAt = latest
      primary.projects = projectCounts
      return primary
    }

    let needle = query.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let wantState = query.state?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    func matches(_ s: WorkItemSummary) -> Bool {
      if let p = query.provider?.lowercased(), !p.isEmpty, s.provider.lowercased() != p { return false }
      if let st = query.status?.lowercased(), !st.isEmpty, s.status.lowercased() != st { return false }
      if let wantState, !wantState.isEmpty, wantState != "all", s.state.lowercased() != wantState { return false }
      if !needle.isEmpty {
        let projectNames = s.projects.map(\.project)
        let hay = [s.key.canonicalTaskRef, s.title, s.key.resolvedScope, s.provider, s.namespace ?? "", s.owner ?? ""] + s.secondaryRefs + projectNames
        if !hay.contains(where: { $0.lowercased().contains(needle) }) { return false }
      }
      return true
    }

    func isOrderedBefore(_ a: WorkItemSummary, _ b: WorkItemSummary) -> Bool {
      let la = a.lastActivityAt ?? ""
      let lb = b.lastActivityAt ?? ""
      if la != lb { return la > lb }
      if a.key.canonicalTaskRef != b.key.canonicalTaskRef {
        return a.key.canonicalTaskRef > b.key.canonicalTaskRef
      }
      return a.key.compositeID < b.key.compositeID
    }

    let sortedCanonical = mergedCanonical
      .filter(matches)
      .sorted(by: isOrderedBefore)
    let legacy = legacyBuckets.values.map { $0.freeze() }
      .filter(matches)
      .sorted(by: isOrderedBefore)

    let parsedCursor = WorkItemCursorCodec.decode(query.cursor)
    let isItemSliceContinuation = parsedCursor?.afterCompositeID != nil
    let remainingCanonical: [WorkItemSummary]
    if let cur = parsedCursor,
      let afterID = cur.afterCompositeID,
      let afterRef = cur.afterRef
    {
      let afterAct = cur.afterActivity ?? ""
      remainingCanonical = sortedCanonical.filter { item in
        let la = item.lastActivityAt ?? ""
        if la != afterAct { return la < afterAct }
        if item.key.canonicalTaskRef != afterRef { return item.key.canonicalTaskRef < afterRef }
        return item.key.compositeID > afterID
      }
    } else {
      remainingCanonical = sortedCanonical
    }

    let capped = Array(remainingCanonical.prefix(query.limit))
    let truncatedByLimit = remainingCanonical.count > query.limit

    let finalNextCursor: String?
    let finalIncomplete: Bool
    if truncatedByLimit, let last = capped.last {
      // ALWAYS emit a valid continuation cursor advancing past the last returned item.
      // When the underlying Qdrant scan was also incomplete, stay on the current scan window
      // until all buffered items are drained, then advance to `nextCursor`.
      finalNextCursor = WorkItemCursorCodec.encode(WorkItemScanCursor(
        colIndex: scanWindowStart.colIndex,
        offset: scanWindowStart.offset,
        afterActivity: last.lastActivityAt ?? "",
        afterRef: last.key.canonicalTaskRef,
        afterCompositeID: last.key.compositeID
      ))
      finalIncomplete = true
    } else if incomplete {
      finalNextCursor = nextCursor
      finalIncomplete = nextCursor != nil
    } else {
      finalNextCursor = nil
      finalIncomplete = false
    }

    return WorkItemListResponse(
      items: capped,
      legacyItems: isItemSliceContinuation ? [] : legacy,
      legacyCount: legacy.count,
      collections: collections,
      nextCursor: finalNextCursor,
      incomplete: finalIncomplete,
      totalScanned: records.count
    )
  }

  static func buildDetail(
    records: [WorkItemRecordProjection],
    taskRef rawRef: String,
    collection: String?,
    project: String?,
    includeLegacy: Bool,
    nextCursor: String?,
    incomplete: Bool,
    urlPolicy: WorkItemURLValidator.Policy
  ) throws -> WorkItemDetailResponse {
    let targetRef = TaskRefHelper.normalizeInputRef(rawRef)
    let isCanonical = TaskRefHelper.parseCanonical(targetRef) != nil
    let targetNodeID = "work_item:\(targetRef)"

    // Discover all matching (collection, scope) candidates.
    var candidateKeys = Set<WorkItemKey>()
    for rec in records {
      if let col = collection, !col.isEmpty, rec.collection != col { continue }
      if let proj = project, !proj.isEmpty, rec.resolvedScope != proj { continue }
      if !includeLegacy && !isCanonical { continue }
      if recordMatchesRef(rec, targetRef: targetRef, targetNodeID: targetNodeID) {
        candidateKeys.insert(WorkItemKey(
          collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: targetRef
        ))
      }
    }

    let sortedCandidates = candidateKeys.sorted { $0.compositeID < $1.compositeID }
    if sortedCandidates.count > 1 {
      throw WorkItemAmbiguityError(
        taskRef: targetRef,
        candidates: sortedCandidates,
        incomplete: incomplete,
        nextCursor: nextCursor
      )
    }

    let hasExplicitCollection = collection.map { !$0.isEmpty } ?? false
    let hasExplicitProject = project.map { !$0.isEmpty } ?? false
    if incomplete && (sortedCandidates.isEmpty || !hasExplicitCollection || !hasExplicitProject) {
      throw WorkItemAmbiguityError(
        taskRef: targetRef,
        candidates: sortedCandidates,
        incomplete: true,
        nextCursor: nextCursor
      )
    }

    guard let key = sortedCandidates.first else {
      throw ArisooError.notFound("Work item '\(targetRef)' not found.")
    }

    // Strict partition isolation: only inspect records in the resolved (collection, resolvedScope).
    let scoped = records.filter { $0.collection == key.collection && $0.resolvedScope == key.resolvedScope }
    var wiRecord: WorkItemRecordProjection?
    var outgoing: [WorkItemEdge] = []
    var incoming: [WorkItemEdge] = []
    var seenEdge = Set<String>()
    var timeline: [WorkItemTimelineEvent] = []
    var seenTimeline = Set<UUID>()

    func appendEdge(_ edge: WorkItemEdge, to list: inout [WorkItemEdge]) {
      let sig = "\(edge.from.compositeID)|\(edge.toRef)|\(edge.predicate)|\(edge.direction)|\(edge.source)"
      if seenEdge.insert(sig).inserted { list.append(edge) }
    }

    for rec in scoped {
      if rec.entityKind == "work_item" {
        let recRef = TaskRefHelper.normalizeInputRef(rec.primaryRef ?? rec.nodeID ?? rec.taskID ?? "")
        if recRef == targetRef {
          wiRecord = rec
          // Convenience parent_ref (computed read-time subtask_of inverse)
          if let pref = rec.parentRef {
            let pNorm = TaskRefHelper.normalizeInputRef(pref)
            let pKey = WorkItemKey(collection: key.collection, resolvedScope: key.resolvedScope, canonicalTaskRef: pNorm)
            appendEdge(WorkItemEdge(
              from: key, to: pKey, toRef: pNorm, predicate: "subtask_of",
              direction: "in", isComputedInverse: true, source: "parent_ref"
            ), to: &incoming)
          }
        } else {
          // Overflow parent_ref fallback (>64 relations on epic!)
          if let pref = rec.parentRef, TaskRefHelper.normalizeInputRef(pref) == targetRef {
            let otherKey = WorkItemKey(collection: key.collection, resolvedScope: key.resolvedScope, canonicalTaskRef: recRef)
            appendEdge(WorkItemEdge(
              from: otherKey, to: key, toRef: recRef, predicate: "parent_of",
              direction: "out", isComputedInverse: true, source: "parent_ref"
            ), to: &outgoing)
          }
        }

        // Honor BOTH relation.subject and relation.object (Artesian stores blockers with
        // subject=blocker, predicate="blocks", object=blocked task on the blocked task record).
        for rel in rec.relations {
          let pred = rel.predicate.lowercased()
          guard TaskRefHelper.layer2Predicates.contains(pred) else { continue }
          let srcRef = resolveRelationSubjectRef(rel, fallbackRef: recRef)
          let dstRef = TaskRefHelper.normalizeInputRef(rel.object)
          guard !srcRef.isEmpty, !dstRef.isEmpty, srcRef != dstRef else { continue }
          if srcRef == targetRef {
            let dstKey = WorkItemKey(collection: key.collection, resolvedScope: key.resolvedScope, canonicalTaskRef: dstRef)
            appendEdge(WorkItemEdge(
              from: key, to: dstKey, toRef: dstRef, predicate: pred,
              direction: "out", isComputedInverse: false, source: "relation"
            ), to: &outgoing)
          } else if dstRef == targetRef {
            let srcKey = WorkItemKey(collection: key.collection, resolvedScope: key.resolvedScope, canonicalTaskRef: srcRef)
            let inversePred = TaskRefHelper.readTimeInverseMap[pred] ?? pred
            appendEdge(WorkItemEdge(
              from: srcKey, to: key, toRef: srcRef, predicate: inversePred,
              direction: "in", isComputedInverse: true, source: "relation"
            ), to: &incoming)
          }
        }
        continue
      }

      // Memory / OKF concept record -> traceability timeline
      var linkKind: String?
      if rec.relations.contains(where: {
        $0.predicate.lowercased() == "part_of"
          && TaskRefHelper.normalizeInputRef($0.object) == targetRef
      }) {
        linkKind = "part_of"
      } else if rec.primaryRef.map({ TaskRefHelper.normalizeInputRef($0) }) == targetRef {
        linkKind = isCanonical ? "primary_task_id" : "legacy_task_id"
      } else if rec.secondaryRefs.contains(where: { TaskRefHelper.normalizeInputRef($0) == targetRef }) {
        linkKind = "secondary_ref"
      }
      if let lk = linkKind, seenTimeline.insert(rec.id).inserted {
        timeline.append(WorkItemTimelineEvent(
          id: rec.id,
          nodeID: rec.nodeID,
          collection: rec.collection,
          scope: rec.resolvedScope,
          title: rec.title,
          content: rec.content,
          timestamp: rec.createdAt,
          eventStart: rec.eventStart,
          eventEnd: rec.eventEnd,
          sessionID: rec.sessionID,
          agentID: rec.agentID,
          recordKind: rec.recordKind,
          okfType: rec.okfType,
          linkKind: lk,
          supersedesID: rec.supersedesID,
          hasContradiction: rec.hasContradiction,
          evidenceRef: rec.evidenceRef,
          sources: rec.sources,
          verified: rec.verified
        ))
      }
    }

    timeline.sort { ($0.eventStart ?? $0.timestamp ?? "") > ($1.eventStart ?? $1.timestamp ?? "") }
    let prov = wiRecord?.provider ?? TaskRefHelper.parseCanonical(targetRef)?.provider ?? (isCanonical ? "unknown" : "legacy")
    let urlCheck = WorkItemURLValidator.validate(wiRecord?.externalURL, policy: urlPolicy)

    return WorkItemDetailResponse(
      key: key,
      title: wiRecord?.title,
      provider: prov,
      status: wiRecord?.status,
      externalURL: urlCheck.url,
      externalURLValid: urlCheck.isValid,
      sourceLocator: wiRecord?.sourceLocator,
      secondaryRefs: wiRecord?.secondaryRefs ?? [],
      parentRef: wiRecord?.parentRef,
      hasWorkItemRecord: wiRecord != nil,
      outgoingEdges: outgoing,
      incomingEdges: incoming,
      timeline: timeline,
      nextCursor: nextCursor,
      incomplete: incomplete
    )
  }

  static func buildDAG(
    records: [WorkItemRecordProjection],
    focusRef: String?,
    collection: String?,
    project: String?,
    maxDepth: Int,
    includeMemories: Bool,
    nextCursor: String?,
    incomplete: Bool,
    urlPolicy: WorkItemURLValidator.Policy
  ) throws -> WorkItemDAGResponse {
    var nodes: [String: WorkItemDAGNode] = [:]
    var edges: [WorkItemDAGEdge] = []
    var seenEdges = Set<String>()

    func ensureNode(key: WorkItemKey, label: String? = nil, status: String? = nil, externalURL: String? = nil) -> String {
      let id = key.compositeID
      let parsed = TaskRefHelper.parseCanonical(key.canonicalTaskRef)
      if nodes[id] == nil {
        nodes[id] = WorkItemDAGNode(
          id: id,
          key: key,
          kind: "work_item",
          label: label ?? key.canonicalTaskRef,
          provider: parsed?.provider ?? "legacy",
          status: status,
          externalURL: externalURL,
          isLegacy: parsed == nil
        )
      } else if let label, nodes[id]?.label == key.canonicalTaskRef {
        nodes[id]?.label = label
      }
      if let status { nodes[id]?.status = status }
      if let externalURL { nodes[id]?.externalURL = externalURL }
      return id
    }

    func addEdge(from: String, to: String, predicate: String, layer: Int, fromParentRef: Bool = false) {
      guard from != to else { return }
      let sig = "\(from)|\(to)|\(predicate)|\(layer)"
      if seenEdges.insert(sig).inserted {
        edges.append(WorkItemDAGEdge(from: from, to: to, predicate: predicate, layer: layer, fromParentRef: fromParentRef))
      }
    }

    let filtered = records.filter { rec in
      if let col = collection, !col.isEmpty, rec.collection != col { return false }
      if let proj = project, !proj.isEmpty, rec.resolvedScope != proj { return false }
      return true
    }

    for rec in filtered where rec.entityKind == "work_item" {
      let ref = TaskRefHelper.normalizeInputRef(rec.primaryRef ?? rec.nodeID ?? rec.taskID ?? "")
      guard !ref.isEmpty else { continue }
      let key = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: ref)
      let urlCheck = WorkItemURLValidator.validate(rec.externalURL, policy: urlPolicy)
      let fromID = ensureNode(key: key, label: rec.title, status: rec.status, externalURL: urlCheck.url)

      for rel in rec.relations {
        let pred = rel.predicate.lowercased()
        guard TaskRefHelper.layer2Predicates.contains(pred) else { continue }
        let srcRef = resolveRelationSubjectRef(rel, fallbackRef: ref)
        let dstRef = TaskRefHelper.normalizeInputRef(rel.object)
        guard !srcRef.isEmpty, !dstRef.isEmpty else { continue }
        let srcKey = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: srcRef)
        let dstKey = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: dstRef)
        let srcID = ensureNode(key: srcKey)
        let dstID = ensureNode(key: dstKey)
        addEdge(from: srcID, to: dstID, predicate: pred, layer: 2, fromParentRef: false)
      }
      // Fallback overflow parent_ref edge (parent --parent_of--> child)
      if let pref = rec.parentRef {
        let pNorm = TaskRefHelper.normalizeInputRef(pref)
        let pKey = WorkItemKey(collection: rec.collection, resolvedScope: rec.resolvedScope, canonicalTaskRef: pNorm)
        let pID = ensureNode(key: pKey)
        addEdge(from: pID, to: fromID, predicate: "parent_of", layer: 2, fromParentRef: true)
      }
    }

    // Focus BFS filtering (bounded by maxDepth = 1...16)
    var resolvedFocusKey: WorkItemKey?
    if let focusRef, !focusRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let norm = TaskRefHelper.normalizeInputRef(focusRef)
      let matching = nodes.values.filter { $0.key.canonicalTaskRef == norm }.sorted(by: { $0.id < $1.id })
      if matching.count > 1 {
        throw WorkItemAmbiguityError(
          taskRef: norm,
          candidates: matching.map(\.key),
          incomplete: incomplete,
          nextCursor: nextCursor
        )
      }
      let hasExplicitCollection = collection.map { !$0.isEmpty } ?? false
      let hasExplicitProject = project.map { !$0.isEmpty } ?? false
      if incomplete && (matching.isEmpty || !hasExplicitCollection || !hasExplicitProject) {
        throw WorkItemAmbiguityError(
          taskRef: norm,
          candidates: matching.map(\.key),
          incomplete: true,
          nextCursor: nextCursor
        )
      }
      if let first = matching.first {
        resolvedFocusKey = first.key
        let depthCap = max(1, min(maxDepth, 16))
        var adj: [String: Set<String>] = [:]
        for e in edges {
          adj[e.from, default: []].insert(e.to)
          adj[e.to, default: []].insert(e.from)
        }
        var keep = Set<String>([first.id])
        var frontier = Set<String>([first.id])
        for _ in 0..<depthCap {
          var next = Set<String>()
          for u in frontier {
            for v in adj[u, default: []] where keep.insert(v).inserted {
              next.insert(v)
            }
          }
          frontier = next
          if frontier.isEmpty { break }
        }
        nodes = nodes.filter { keep.contains($0.key) }
        edges = edges.filter { keep.contains($0.from) && keep.contains($0.to) }
      }
    }

    // Optional Layer 1 `part_of` satellite overlay ONLY around focused work item (cap 40)
    if includeMemories, let focus = resolvedFocusKey {
      let focusID = focus.compositeID
      let satellites = filtered.filter { rec in
        rec.entityKind != "work_item"
          && rec.collection == focus.collection
          && rec.resolvedScope == focus.resolvedScope
          && rec.relations.contains {
            $0.predicate.lowercased() == "part_of"
              && TaskRefHelper.normalizeInputRef($0.object) == focus.canonicalTaskRef
          }
      }
      let cap = 40
      let shown = Array(satellites.prefix(cap))
      if satellites.count > cap {
        nodes[focusID]?.satelliteTruncatedCount = satellites.count - cap
      }
      for mem in shown {
        let mid = "mem:\(mem.collection)|\(mem.id.uuidString)"
        nodes[mid] = WorkItemDAGNode(
          id: mid,
          key: focus,
          kind: "memory",
          label: mem.title,
          memoryID: mem.id.uuidString
        )
        addEdge(from: mid, to: focusID, predicate: "part_of", layer: 1)
      }
    }

    // Compute blocked_by / blocks counts & blocker-root flag
    var blockedByCounts: [String: Int] = [:]
    var blocksCounts: [String: Int] = [:]
    for e in edges where e.layer == 2 && e.predicate == "blocks" {
      blocksCounts[e.from, default: 0] += 1
      blockedByCounts[e.to, default: 0] += 1
    }

    let analysis = WorkItemGraphAnalyzer.detectCycles(nodes: Array(nodes.keys), edges: edges)
    let finalNodes = nodes.values.map { n -> WorkItemDAGNode in
      var copy = n
      let bb = blockedByCounts[n.id, default: 0]
      let bl = blocksCounts[n.id, default: 0]
      copy.blockedByCount = bb
      copy.blocksCount = bl
      copy.inCycle = analysis.cycleNodes.contains(n.id)
      copy.isBlockerRoot = n.kind == "work_item" && bb == 0 && bl > 0 && n.status != "done"
      return copy
    }.sorted { $0.id < $1.id }

    return WorkItemDAGResponse(
      nodes: finalNodes,
      edges: edges,
      cycles: analysis.cycles,
      hasCycles: !analysis.cycles.isEmpty,
      focusKey: resolvedFocusKey,
      includeMemories: includeMemories,
      nextCursor: nextCursor,
      incomplete: incomplete
    )
  }

  private static func resolveRelationSubjectRef(
    _ rel: MemoryRelation,
    fallbackRef: String
  ) -> String {
    let raw = rel.subject.trimmingCharacters(in: .whitespacesAndNewlines)
    if raw.isEmpty { return fallbackRef }
    return TaskRefHelper.normalizeInputRef(raw)
  }

  private static func recordMatchesRef(
    _ rec: WorkItemRecordProjection,
    targetRef: String,
    targetNodeID: String
  ) -> Bool {
    if let p = rec.primaryRef, TaskRefHelper.normalizeInputRef(p) == targetRef { return true }
    if let t = rec.taskID, TaskRefHelper.normalizeInputRef(t) == targetRef { return true }
    if rec.nodeID == targetNodeID { return true }
    if rec.secondaryRefs.contains(where: { TaskRefHelper.normalizeInputRef($0) == targetRef }) { return true }
    if let pref = rec.parentRef, TaskRefHelper.normalizeInputRef(pref) == targetRef { return true }
    if rec.relations.contains(where: {
      TaskRefHelper.normalizeInputRef($0.object) == targetRef
        || resolveRelationSubjectRef($0, fallbackRef: "") == targetRef
    }) { return true }
    return false
  }

  private final class MutableBucket {
    let key: WorkItemKey
    var provider: String
    var status: String?
    var title: String
    var namespace: String
    var owner: String?
    var state: String = "active"
    var seenNodeIDs: Set<String> = []
    var memoryNodes: [WorkItemMemoryNodeRef] = []
    var inferredContent: String = ""
    var externalURL: String?
    var externalURLValid: Bool = false
    var sourceLocator: String?
    var secondaryRefs: Set<String> = []
    var parentRef: String?
    var partOfCount: Int = 0
    var associatedCount: Int = 0
    var edgeCount: Int = 0
    var hasContradictions: Bool = false
    var lastActivityAt: String?
    var isLegacy: Bool
    var hasWorkItemRecord: Bool = false

    init(key: WorkItemKey, provider: String, isLegacy: Bool) {
      self.key = key
      self.provider = provider
      self.title = key.canonicalTaskRef
      self.namespace = key.resolvedScope
      self.isLegacy = isLegacy
    }

    func absorbMemoryRecord(_ rec: WorkItemRecordProjection) {
      noteActivity(rec.createdAt)
      if namespace == key.resolvedScope, !rec.namespace.isEmpty {
        namespace = rec.namespace
      }
      if owner == nil, let recOwner = rec.owner {
        owner = recOwner
      }
      if rec.recordState == "active" {
        state = "active"
      } else if memoryNodes.isEmpty && !hasWorkItemRecord {
        state = "archived"
      }
      if title == key.canonicalTaskRef, !rec.title.isEmpty {
        title = rec.title
      }
      if status == nil, let recStatus = rec.status, !recStatus.isEmpty {
        status = recStatus
      }
      if inferredContent.count < 400 {
        inferredContent += " " + String(rec.content.prefix(200))
      }
      let nodeID = rec.nodeID ?? rec.id.uuidString
      if seenNodeIDs.insert(nodeID).inserted, memoryNodes.count < 12 {
        memoryNodes.append(WorkItemMemoryNodeRef(
          id: rec.id.uuidString,
          title: rec.title,
          namespace: rec.namespace,
          collection: rec.collection,
          state: rec.recordState
        ))
      }
    }

    func absorbWorkItemRecord(
      _ rec: WorkItemRecordProjection,
      providerOverride: String?,
      urlPolicy: WorkItemURLValidator.Policy
    ) {
      hasWorkItemRecord = true
      if let p = providerOverride, !p.isEmpty { provider = p }
      if let st = rec.status, !st.isEmpty { status = st }
      if !rec.title.isEmpty { title = rec.title }
      if !rec.namespace.isEmpty { namespace = rec.namespace }
      if let o = rec.owner { owner = o }
      state = rec.recordState
      if inferredContent.count < 400 {
        inferredContent += " " + String(rec.content.prefix(300))
      }
      let nodeID = rec.nodeID ?? rec.id.uuidString
      if seenNodeIDs.insert(nodeID).inserted, memoryNodes.count < 12 {
        memoryNodes.append(WorkItemMemoryNodeRef(
          id: rec.id.uuidString,
          title: rec.title,
          namespace: rec.namespace,
          collection: rec.collection,
          state: rec.recordState
        ))
      }
      if let sl = rec.sourceLocator, !sl.isEmpty { sourceLocator = sl }
      if let pr = rec.parentRef, !pr.isEmpty { parentRef = pr }
      for sec in rec.secondaryRefs { secondaryRefs.insert(sec) }
      edgeCount += rec.relations.filter { TaskRefHelper.layer2Predicates.contains($0.predicate.lowercased()) }.count
      if rec.hasContradiction { hasContradictions = true }
      let check = WorkItemURLValidator.validate(rec.externalURL, policy: urlPolicy)
      externalURL = check.url
      externalURLValid = check.isValid
      noteActivity(rec.createdAt)
    }

    func noteActivity(_ ts: String?) {
      guard let ts, !ts.isEmpty else { return }
      if let existing = lastActivityAt {
        if ts > existing { lastActivityAt = ts }
      } else {
        lastActivityAt = ts
      }
    }

    func freeze() -> WorkItemSummary {
      let resolvedStatus = WorkItemStatusInferrer.infer(
        explicitStatus: status,
        title: title,
        content: inferredContent,
        hasContradiction: hasContradictions,
        state: state
      )
      return WorkItemSummary(
        key: key,
        provider: provider,
        status: resolvedStatus,
        title: title,
        namespace: namespace,
        project: key.resolvedScope,
        owner: owner,
        collection: key.collection,
        state: state,
        memoryNodes: memoryNodes,
        externalURL: externalURL,
        externalURLValid: externalURLValid,
        sourceLocator: sourceLocator,
        secondaryRefs: Array(secondaryRefs).sorted(),
        parentRef: parentRef,
        partOfCount: partOfCount,
        associatedCount: associatedCount,
        edgeCount: edgeCount,
        hasContradictions: hasContradictions,
        lastActivityAt: lastActivityAt,
        isLegacy: isLegacy,
        hasWorkItemRecord: hasWorkItemRecord,
        projects: [WorkItemProjectCount(project: key.resolvedScope, assocCount: associatedCount, partOfCount: partOfCount)]
      )
    }
  }
}
