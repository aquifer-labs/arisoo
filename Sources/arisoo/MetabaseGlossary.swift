import ArisooCore
import ArisooSQL
import Foundation

enum MetabaseGlossary {
  struct Origin: Equatable, Sendable {
    let scheme: String
    let host: String
    let port: Int?
  }

  /// Validates and pins the Metabase origin (HTTPS or loopback HTTP; no userinfo/query/fragment).
  static func validatedEndpoint(baseURL: String, pathSuffix: String = "/api/glossary") throws -> (URL, Origin) {
    guard var url = URLComponents(string: baseURL),
      let scheme = url.scheme?.lowercased(),
      let host = url.host?.lowercased(),
      scheme == "https" || (scheme == "http" && ["127.0.0.1", "localhost", "::1"].contains(host)),
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil
    else {
      throw ArisooError.invalidConfig(
        "Metabase requires an HTTPS URL (or loopback HTTP) with no userinfo, query, or fragment."
      )
    }
    let origin = Origin(scheme: scheme, host: host, port: url.port)
    let cleanPrefix = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    let cleanSuffix = pathSuffix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    url.scheme = scheme
    url.host = host
    url.path = "/" + [cleanPrefix, cleanSuffix].filter { !$0.isEmpty }.joined(separator: "/")
    guard let endpoint = url.url else {
      throw ArisooError.invalidConfig("Invalid Metabase URL.")
    }
    return (endpoint, origin)
  }

  /// Verifies that a target request URL stays strictly pinned to the validated origin.
  static func verifyPinnedOrigin(_ url: URL, expected: Origin) throws {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      components.scheme?.lowercased() == expected.scheme,
      components.host?.lowercased() == expected.host,
      components.port == expected.port,
      components.user == nil,
      components.password == nil
    else {
      throw ArisooError.securityViolation("Refusing Metabase request outside pinned origin.")
    }
  }

  /// Computes a dry-run diff by default; only sends mutations when `apply == true` after
  /// verifying the pinned origin and filtering strictly to `tenant == "shared" && classification == .public`.
  static func sync(
    config: ArisooConfig,
    baseURL: String,
    apply: Bool = false
  ) async throws -> JSONValue {
    let (endpoint, origin) = try validatedEndpoint(baseURL: baseURL)
    guard let key = try config.makeSecretProvider().secret(named: "metabase.api_key"),
      !key.isEmpty
    else {
      throw ArisooError.invalidConfig("Metabase requires a configured metabase.api_key secret.")
    }

    let catalog = try SemanticCatalog(directory: URL(fileURLWithPath: config.resolvedPath("semantic")))
    // publicGlossary() strictly exports ONLY tenant == "shared" && classification == .public.
    let desired = try catalog.publicGlossary()

    try verifyPinnedOrigin(endpoint, expected: origin)
    var getRequest = URLRequest(url: endpoint, timeoutInterval: 15)
    getRequest.httpMethod = "GET"
    getRequest.setValue(key, forHTTPHeaderField: "x-api-key")

    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }

    let (data, response) = try await session.data(for: getRequest)
    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 4 * 1024 * 1024 else {
      throw ArisooError.executionFailed("Could not read the Metabase glossary.")
    }
    let json = try JSONValue.parse(data: data)
    guard let items = json.arrayValue ?? json.objectValue?["data"]?.arrayValue else {
      throw ArisooError.invalidData("Invalid Metabase glossary response.")
    }

    var current: [String: String] = [:]
    var currentIDs: [String: JSONValue] = [:]
    for item in items {
      if let term = item.objectValue?["term"]?.stringValue,
        let definition = item.objectValue?["definition"]?.stringValue
      {
        current[term] = definition
        if let id = item.objectValue?["id"] {
          currentIDs[term] = id
        }
      }
    }

    let plan = desired.keys.sorted().compactMap { term -> (term: String, definition: String, action: String)? in
      guard let definition = desired[term], current[term] != definition else { return nil }
      return (term, definition, current[term] == nil ? "create" : "update")
    }

    var results: [JSONValue] = []
    for item in plan {
      var entry: [String: JSONValue] = [
        "term": .string(item.term),
        "definition": .string(item.definition),
        "action": .string(item.action),
      ]
      if apply {
        let targetURL: URL
        let method: String
        if item.action == "update", let id = currentIDs[item.term] {
          let rawID: String
          switch id {
          case .integer(let n): rawID = String(n)
          case .string(let s): rawID = s
          default: throw ArisooError.invalidData("Invalid Metabase glossary item id for '\(item.term)'.")
          }
          guard !rawID.isEmpty, !rawID.contains("/"), !rawID.contains("..") else {
            throw ArisooError.invalidData("Invalid Metabase glossary item id for '\(item.term)'.")
          }
          let (u, _) = try validatedEndpoint(baseURL: baseURL, pathSuffix: "/api/glossary/\(rawID)")
          targetURL = u
          method = "PUT"
        } else {
          targetURL = endpoint
          method = "POST"
        }
        try verifyPinnedOrigin(targetURL, expected: origin)
        var req = URLRequest(url: targetURL, timeoutInterval: 15)
        req.httpMethod = method
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONValue.object([
          "term": .string(item.term),
          "definition": .string(item.definition),
        ]).encoded()
        let (_, applyResp) = try await session.data(for: req)
        let code = (applyResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else {
          throw ArisooError.executionFailed(
            "Metabase glossary \(item.action) failed for '\(item.term)' (HTTP \(code))."
          )
        }
        entry["applied"] = .bool(true)
        entry["http_status"] = .integer(Int64(code))
      }
      results.append(.object(entry))
    }

    return .object([
      "dry_run": .bool(!apply),
      "origin": .string("\(origin.scheme)://\(origin.host)\(origin.port.map { ":\($0)" } ?? "")"),
      "scope": .string("shared/public"),
      "changes": .array(results),
    ])
  }

  /// Convenience wrapper preserving dry-run diff behavior.
  static func diff(config: ArisooConfig, baseURL: String) async throws -> JSONValue {
    try await sync(config: config, baseURL: baseURL, apply: false)
  }

  private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
      completionHandler(nil)
    }
  }
}
