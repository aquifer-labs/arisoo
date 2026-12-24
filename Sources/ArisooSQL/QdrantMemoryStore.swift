import ArisooCore
import CryptoKit
import Foundation

/// Reads and updates memory entries directly in Qdrant over REST without third-party dependencies.
public actor QdrantMemoryStore: MemoryStoreProvider {
  private struct PointRef: Sendable {
    let collection: String
    let pointID: JSONValue
    let revision: UUID
    let namespace: String
    let title: String
    let evidenceRef: String?
  }

  private let baseURL: URL
  private let collections: [String]
  private let apiKeyEnv: String?
  private let apiKeyFile: String?
  private let session: URLSession
  private var cache: [UUID: PointRef] = [:]

  public init(
    baseURL: URL,
    collections: [String],
    apiKeyEnv: String? = nil,
    apiKeyFile: String? = nil,
    timeoutSeconds: TimeInterval = 5
  ) {
    self.baseURL = baseURL
    self.collections = collections
    self.apiKeyEnv = apiKeyEnv
    self.apiKeyFile = apiKeyFile
    let cfg = URLSessionConfiguration.ephemeral
    cfg.timeoutIntervalForRequest = timeoutSeconds
    cfg.timeoutIntervalForResource = timeoutSeconds * 2
    self.session = URLSession(configuration: cfg)
  }

  public func search(
    namespace: String?,
    query: String,
    archived: Bool
  ) async throws -> [MemoryEntry] {
    guard query.utf8.count <= 1024, namespace?.utf8.count ?? 0 <= 256 else {
      throw ArisooError.invalidData("Memory search limit exceeded.")
    }
    let apiKey = resolveAPIKey()
    var results: [MemoryEntry] = []
    for collection in collections {
      let points = try await scrollMemoryPoints(
        collection: collection, archived: archived, apiKey: apiKey
      )
      for point in points {
        guard case .object(let obj) = point,
          let rawID = obj["id"],
          case .object(let payload) = obj["payload"]
        else { continue }
        let content = payload["content"]?.stringValue ?? ""
        let ns = payload["namespace_path"]?.stringValue
          ?? payload["project"]?.stringValue
          ?? collection
        let isArchived = payload["state"]?.stringValue?.lowercased() == "archived"
          || payload["archived"]?.boolValue == true
        guard isArchived == archived else { continue }
        if let namespace, !namespace.isEmpty,
          ns != namespace, !ns.hasPrefix(namespace + "/")
        {
          continue
        }
        let metaObj = payload["metadata"]?.objectValue
        let title = payload["title"]?.stringValue
          ?? metaObj?["title"]?.stringValue
          ?? Self.deriveTitle(from: content, fallback: collection)
        if !query.isEmpty {
          let matched = [title, content, ns].contains {
            $0.localizedCaseInsensitiveContains(query)
          }
          if !matched { continue }
        }
        let id = Self.uuid(for: Self.idString(rawID))
        let digestSource = payload["point_digest"]?.stringValue ?? Self.idString(rawID) + ":" + content
        let revision = Self.uuid(for: "rev:" + digestSource)
        let evidence = payload["evidence_ref"]?.stringValue
          ?? metaObj?["evidence_ref"]?.stringValue
          ?? payload["source"]?.stringValue
        let entry = MemoryEntry(
          id: id,
          namespace: ns,
          title: title,
          content: content,
          evidenceRef: evidence,
          revision: revision,
          archived: isArchived
        )
        cache[id] = PointRef(
          collection: collection,
          pointID: rawID,
          revision: revision,
          namespace: ns,
          title: title,
          evidenceRef: evidence
        )
        results.append(entry)
        if results.count >= 250 { break }
      }
      if results.count >= 250 { break }
    }
    return results.sorted { ($0.namespace, $0.title) < ($1.namespace, $1.title) }
  }

  public func revise(
    id: UUID,
    revision: UUID,
    content: String?,
    archive: Bool
  ) async throws -> MemoryEntry {
    guard archive || content?.isEmpty == false, content?.utf8.count ?? 0 <= 16_384 else {
      throw ArisooError.invalidData("Memory revision is empty or too large.")
    }
    guard let ref = cache[id] else {
      throw ArisooError.notFound("Memory entry not found in cache. Reload and retry.")
    }
    guard ref.revision == revision else {
      throw ArisooError.invalidData("Memory entry changed. Reload and retry.")
    }
    guard let encoded = ref.collection.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
    else { throw ArisooError.invalidConfig("Invalid Qdrant collection name.") }
    let url = baseURL.appending(path: "collections/\(encoded)/points/payload")
    var payloadSet: [String: JSONValue] = [
      "state": .string(archive ? "archived" : "active"),
      "archived": .bool(archive),
    ]
    if let content { payloadSet["content"] = .string(content) }
    let body = JSONValue.object([
      "payload": .object(payloadSet),
      "points": .array([ref.pointID]),
    ])
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let apiKey = resolveAPIKey(), !apiKey.isEmpty {
      request.setValue(apiKey, forHTTPHeaderField: "api-key")
    }
    request.httpBody = try JSONEncoder().encode(body)
    let (_, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
      let code = (response as? HTTPURLResponse)?.statusCode ?? 0
      throw ArisooError.executionFailed("Qdrant payload update failed (HTTP \(code)).")
    }
    let nextRevision = UUID()
    cache[id] = PointRef(
      collection: ref.collection,
      pointID: ref.pointID,
      revision: nextRevision,
      namespace: ref.namespace,
      title: ref.title,
      evidenceRef: ref.evidenceRef
    )
    return MemoryEntry(
      id: id,
      namespace: ref.namespace,
      title: ref.title,
      content: content ?? "",
      evidenceRef: ref.evidenceRef,
      revision: nextRevision,
      archived: archive
    )
  }

  private func scrollMemoryPoints(
    collection: String,
    archived: Bool,
    apiKey: String?
  ) async throws -> [JSONValue] {
    guard let encoded = collection.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
    else { throw ArisooError.invalidConfig("Invalid Qdrant collection name.") }
    let url = baseURL.appending(path: "collections/\(encoded)/points/scroll")
    let filter: JSONValue = archived
      ? .object([
        "must": .array([
          .object(["key": .string("entity_kind"), "match": .object(["value": .string("memory")])]),
          .object(["key": .string("state"), "match": .object(["value": .string("archived")])]),
        ]),
      ])
      : .object([
        "must": .array([
          .object(["key": .string("entity_kind"), "match": .object(["value": .string("memory")])]),
        ]),
        "must_not": .array([
          .object(["key": .string("state"), "match": .object(["value": .string("archived")])]),
        ]),
      ])
    let body = JSONValue.object([
      "limit": .integer(100),
      "with_payload": .bool(true),
      "with_vector": .bool(false),
      "filter": filter,
    ])
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let apiKey, !apiKey.isEmpty {
      request.setValue(apiKey, forHTTPHeaderField: "api-key")
    }
    request.httpBody = try JSONEncoder().encode(body)
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
      let code = (response as? HTTPURLResponse)?.statusCode ?? 0
      throw ArisooError.executionFailed(
        "Qdrant scroll failed for '\(collection)' (HTTP \(code))."
      )
    }
    let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
    return decoded.objectValue?["result"]?.objectValue?["points"]?.arrayValue ?? []
  }

  private func resolveAPIKey() -> String? {
    if let env = apiKeyEnv, let value = ProcessInfo.processInfo.environment[env], !value.isEmpty {
      return value
    }
    guard let apiKeyFile else { return nil }
    let expanded = apiKeyFile.hasPrefix("~/")
      ? (apiKeyFile as NSString).expandingTildeInPath
      : apiKeyFile
    guard let text = try? String(contentsOfFile: expanded, encoding: .utf8) else { return nil }
    let keyName = apiKeyEnv ?? "QDRANT__SERVICE__API_KEY"
    for rawLine in text.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.isEmpty || line.hasPrefix("#") { continue }
      let stripped = line.hasPrefix("export ") ? String(line.dropFirst(7)) : line
      guard let eq = stripped.firstIndex(of: "=") else { continue }
      let name = stripped[..<eq].trimmingCharacters(in: .whitespaces)
      guard name == keyName else { continue }
      var value = stripped[stripped.index(after: eq)...].trimmingCharacters(in: .whitespaces)
      if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
        value = String(value.dropFirst().dropLast())
      } else if value.hasPrefix("'"), value.hasSuffix("'"), value.count >= 2 {
        value = String(value.dropFirst().dropLast())
      }
      return value.isEmpty ? nil : value
    }
    return nil
  }

  private static func deriveTitle(from content: String, fallback: String) -> String {
    let first = content
      .split(whereSeparator: \.isNewline)
      .first?
      .trimmingCharacters(in: .whitespaces) ?? ""
    guard !first.isEmpty else { return fallback }
    return first.count > 88 ? String(first.prefix(87)) + "..." : first
  }

  private static func idString(_ value: JSONValue) -> String {
    switch value {
    case .string(let s): s
    case .integer(let i): String(i)
    case .number(let d): String(d)
    default: String(describing: value)
    }
  }

  private static func uuid(for raw: String) -> UUID {
    if let parsed = UUID(uuidString: raw) { return parsed }
    let bytes = Array(SHA256.hash(data: Data(raw.utf8)).prefix(16))
    return UUID(uuid: (
      bytes[0], bytes[1], bytes[2], bytes[3],
      bytes[4], bytes[5], (bytes[6] & 0x0F) | 0x50, bytes[7],
      (bytes[8] & 0x3F) | 0x80, bytes[9], bytes[10], bytes[11],
      bytes[12], bytes[13], bytes[14], bytes[15]
    ))
  }
}
