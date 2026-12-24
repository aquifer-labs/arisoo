import ArisooCore
import ArisooSQL
import Foundation

enum MetabaseGlossary {
  static func diff(config: ArisooConfig, baseURL: String) async throws -> JSONValue {
    guard var url = URLComponents(string: baseURL), let host = url.host,
      url.scheme == "https" || (url.scheme == "http" && ["127.0.0.1", "localhost"].contains(host)),
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
      let key = try config.makeSecretProvider().secret(named: "metabase.api_key")
    else { throw ArisooError.invalidConfig("Metabase requires a URL and an API key.") }

    let catalog = try SemanticCatalog(directory: URL(fileURLWithPath: config.resolvedPath("semantic")))
    let desired = try catalog.publicGlossary()
    url.path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    url.path = (url.path.isEmpty ? "" : "/" + url.path) + "/api/glossary"
    guard let endpoint = url.url else { throw ArisooError.invalidConfig("Invalid Metabase URL.") }
    var request = URLRequest(url: endpoint, timeoutInterval: 15)
    request.setValue(key, forHTTPHeaderField: "x-api-key")
    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 4 * 1024 * 1024 else {
      throw ArisooError.executionFailed("Could not read the Metabase glossary.")
    }
    let json = try JSONValue.parse(data: data)
    guard let items = json.arrayValue ?? json.objectValue?["data"]?.arrayValue else {
      throw ArisooError.invalidData("Invalid Metabase glossary response.")
    }
    var current: [String: String] = [:]
    for item in items {
      if let term = item.objectValue?["term"]?.stringValue,
        let definition = item.objectValue?["definition"]?.stringValue
      {
        current[term] = definition
      }
    }
    let changes = desired.keys.sorted().compactMap { term -> JSONValue? in
      guard let definition = desired[term], current[term] != definition else { return nil }
      return .object([
        "term": .string(term), "definition": .string(definition),
        "action": .string(current[term] == nil ? "create" : "update"),
      ])
    }
    return .object(["dry_run": .bool(true), "changes": .array(changes)])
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
