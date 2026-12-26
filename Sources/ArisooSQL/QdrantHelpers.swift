import ArisooCore
import CryptoKit
import Foundation

/// Shared JSON, ID, title-cleaning, and HTTP helpers for Qdrant-backed stores.
public enum QdrantHelpers {
  public static func idString(_ value: JSONValue) -> String {
    switch value {
    case .string(let s): s
    case .integer(let i): String(i)
    case .number(let d): String(d)
    default: String(describing: value)
    }
  }

  public static func deterministicUUID(for raw: String) -> UUID {
    if let parsed = UUID(uuidString: raw) { return parsed }
    let bytes = Array(SHA256.hash(data: Data(raw.utf8)).prefix(16))
    return UUID(uuid: (
      bytes[0], bytes[1], bytes[2], bytes[3],
      bytes[4], bytes[5], (bytes[6] & 0x0F) | 0x50, bytes[7],
      (bytes[8] & 0x3F) | 0x80, bytes[9], bytes[10], bytes[11],
      bytes[12], bytes[13], bytes[14], bytes[15]
    ))
  }

  public static func parseExtV2(_ value: JSONValue?) -> [String: JSONValue]? {
    guard let value else { return nil }
    if let obj = value.objectValue { return obj }
    if let str = value.stringValue,
      let data = str.data(using: .utf8),
      let decoded = try? JSONDecoder().decode(JSONValue.self, from: data)
    {
      return decoded.objectValue
    }
    return nil
  }

  /// Strips noisy markdown headings, leading `[2026-...] Summary:` stamps,
  /// horizontal-rule wrappers (`---`), raw JSON-serialized objects (`{"key":{"user_id":...`),
  /// and raw `ps`/`kworker` dump prefixes without mutating stored payloads.
  public static func cleanDisplayTitle(_ raw: String, maxLength: Int = 88) -> String {
    var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    while line.hasPrefix("#") {
      line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
    }
    if line.hasPrefix("[") && line.contains("]") {
      let pattern = #"^\[\d{4}-\d{2}-\d{2}[^\]]*\]\s*(?:Summary:\s*)?"#
      if let range = line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
        line = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
      }
    }
    if line.hasPrefix("---") && line.hasSuffix("---") && line.count > 6 {
      line = String(line.dropFirst(3).dropLast(3)).trimmingCharacters(in: .whitespaces)
    }
    // Scrub raw JSON-serialized objects (e.g. `{"key":{"user_id":...` seen in tg_19).
    if line.hasPrefix("{") {
      if let data = line.data(using: .utf8),
        let obj = try? JSONDecoder().decode(JSONValue.self, from: data).objectValue
      {
        let candidate = ["title", "summary", "text", "name", "heading", "message"]
          .compactMap { obj[$0]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
          .first { !$0.isEmpty }
        guard let candidate else { return "" }
        line = candidate
      } else if line.range(of: #"^\{\s*"[^"]+"\s*:"#, options: .regularExpression) != nil {
        return ""
      }
    }
    // Scrub raw `ps` / `kworker` dump prefixes.
    let psPattern = #"^(?:USER\s+PID\s+%CPU\s+%MEM\b.*|\[kworker/[^\]]+\].*|\S+\s+\d+\s+\d+\.\d+\s+\d+\.\d+\s+\d+\s+\d+\s+\S+\s+[A-Z]\+?\s+.*)$"#
    if line.range(of: psPattern, options: .regularExpression) != nil {
      if let kworkerRange = line.range(of: #"^\[kworker/[^\]]+\]\s*[:\-]?\s*"#, options: .regularExpression) {
        line = String(line[kworkerRange.upperBound...]).trimmingCharacters(in: .whitespaces)
      } else {
        return ""
      }
    }
    let nonRule = line.filter { $0 != "-" && $0 != "—" && $0 != "=" && $0 != "*" && !$0.isWhitespace }
    if nonRule.isEmpty { return "" }
    return line.count > maxLength ? String(line.prefix(maxLength - 1)) + "…" : line
  }

  public static func deriveTitle(from content: String, fallback: String) -> String {
    for rawLine in content.split(whereSeparator: \.isNewline) {
      let cleaned = cleanDisplayTitle(String(rawLine))
      if !cleaned.isEmpty { return cleaned }
    }
    return fallback
  }

  public static func encodePath(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
  }

  public static func resolveAPIKey(env: String?, file: String?) -> String? {
    if let env, let value = ProcessInfo.processInfo.environment[env], !value.isEmpty {
      return value
    }
    guard let file else { return nil }
    let expanded = file.hasPrefix("~/") ? (file as NSString).expandingTildeInPath : file
    guard let text = try? String(contentsOfFile: expanded, encoding: .utf8) else { return nil }
    let keyName = env ?? "QDRANT__SERVICE__API_KEY"
    for rawLine in text.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.isEmpty || line.hasPrefix("#") { continue }
      let stripped = line.hasPrefix("export ") ? String(line.dropFirst(7)) : line
      guard let eq = stripped.firstIndex(of: "=") else { continue }
      guard stripped[..<eq].trimmingCharacters(in: .whitespaces) == keyName else { continue }
      var value = stripped[stripped.index(after: eq)...].trimmingCharacters(in: .whitespaces)
      if ((value.hasPrefix("\"") && value.hasSuffix("\""))
        || (value.hasPrefix("'") && value.hasSuffix("'"))),
        value.count >= 2
      {
        value = String(value.dropFirst().dropLast())
      }
      return value.isEmpty ? nil : value
    }
    return nil
  }

  public static func sendJSON(
    session: URLSession,
    baseURL: URL,
    method: String,
    path: String,
    body: JSONValue,
    apiKey: String?,
    errorPrefix: String
  ) async throws -> Data {
    guard let url = URL(string: path, relativeTo: baseURL.appending(path: "")) else {
      throw ArisooError.invalidConfig("Invalid Qdrant endpoint URL.")
    }
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let apiKey, !apiKey.isEmpty {
      request.setValue(apiKey, forHTTPHeaderField: "api-key")
    }
    request.httpBody = try JSONEncoder().encode(body)
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
      let code = (response as? HTTPURLResponse)?.statusCode ?? 0
      throw ArisooError.executionFailed("\(errorPrefix) (HTTP \(code)).")
    }
    return data
  }
}
