import Foundation

/// Oura OAuth endpoints selected from the authorization callback issuer.
public enum OuraIssuer: String, Sendable, Codable {
  case cloud
  case moi

  public init(callbackIssuer: String?) throws {
    guard let callbackIssuer else {
      self = .cloud
      return
    }
    guard let url = URLComponents(string: callbackIssuer), url.scheme == "https",
      url.port == nil, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil
    else { throw OuraError.invalidIssuer }
    switch url.host {
    case "moi.ouraring.com": self = .moi
    case "cloud.ouraring.com", "api.ouraring.com": self = .cloud
    default: throw OuraError.invalidIssuer
    }
  }

  public var tokenURL: URL {
    switch self {
    case .cloud: URL(string: "https://api.ouraring.com/oauth/token")!
    case .moi: URL(string: "https://moi.ouraring.com/oauth/v2/ext/oauth-token")!
    }
  }
}

/// Public error messages deliberately omit OAuth payloads and health data.
public enum OuraError: String, Error, Sendable, LocalizedError {
  case invalidIssuer
  case invalidResponse
  case authenticationRequired
  case requestFailed
  case unauthorized
  case refreshIndeterminate
  case subjectMismatch
  case duplicateSubject
  case paginationLimit
  case storageUnavailable

  public var errorDescription: String? { "Oura operation failed (\(rawValue))." }
}

/// Tenant grant stored exclusively in Keychain.
public struct OuraGrant: Codable, Sendable, Equatable {
  public let accessToken: String
  public let refreshToken: String
  public let subject: String
  public let tokenURL: URL
  public let expiresAt: Date
  public let generation: UUID

  enum CodingKeys: String, CodingKey {
    case accessToken = "access_token"
    case refreshToken = "refresh_token"
    case subject = "subject_id"
    case tokenURL = "token_url"
    case expiresAt = "expires_at"
    case generation
  }

  public init(accessToken: String, refreshToken: String, subject: String, tokenURL: URL,
    expiresAt: Date, generation: UUID = UUID()
  ) {
    self.accessToken = accessToken
    self.refreshToken = refreshToken
    self.subject = subject
    self.tokenURL = tokenURL
    self.expiresAt = expiresAt
    self.generation = generation
  }
}

/// Bounded reads of the Oura V2 API.
public struct OuraClient: Sendable {
  public typealias SendRequest = @Sendable (URLRequest) async throws -> (Data, Int)
  private let send: SendRequest

  public init(send: @escaping SendRequest) {
    self.send = send
  }

  public init() {
    self.init { request in
      let (data, response) = try await Self.session.data(for: request)
      guard let response = response as? HTTPURLResponse else { throw OuraError.invalidResponse }
      return (data, response.statusCode)
    }
  }

  public func pages(
    endpoint: String, parameters: [String: String], tokenManager: OuraTokenManager,
    consume: @Sendable ([JSONValue]) async throws -> Void
  ) async throws {
    var grant = try await tokenManager.accessGrant()
    var refreshed = false
    var next: String?
    var seen = Set<String>()
    for _ in 0..<250 {
      try Task.checkCancellation()
      var query = parameters
      query["next_token"] = next
      let page: JSONValue
      do {
        page = try await read(endpoint, parameters: query, token: grant.accessToken)
      } catch OuraError.unauthorized where !refreshed {
        refreshed = true
        grant = try await tokenManager.accessGrant(replacing: grant.generation)
        page = try await read(endpoint, parameters: query, token: grant.accessToken)
      }
      guard let values = page.objectValue?["data"]?.arrayValue else {
        throw OuraError.invalidResponse
      }
      try await consume(values)
      next = page.objectValue?["next_token"]?.stringValue
      guard let next, !next.isEmpty else { return }
      guard seen.insert(next).inserted else { throw OuraError.paginationLimit }
    }
    throw OuraError.paginationLimit
  }

  public func subject(accessToken: String) async throws -> String {
    let result = try await read("personal_info", parameters: [:], token: accessToken)
    guard let id = result.objectValue?["id"]?.stringValue, !id.isEmpty, id.utf8.count <= 256 else {
      throw OuraError.invalidResponse
    }
    return id
  }

  public func exchange(
    tokenURL: URL, clientID: String, clientSecret: String, fields: [String: String]
  ) async throws -> OuraGrant {
    guard [OuraIssuer.cloud.tokenURL, OuraIssuer.moi.tokenURL].contains(tokenURL) else {
      throw OuraError.invalidIssuer
    }
    var request = Self.request(tokenURL)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    var form = fields
    form["client_id"] = clientID
    form["client_secret"] = clientSecret
    request.httpBody = Data(Self.formEncode(form).utf8)
    // The provider may have consumed the single-use token even when no response reaches us.
    let (data, status) = try await send(request)
    guard status == 200 else { throw OuraError.authenticationRequired }
    let payload = try JSONValue.parse(data: data)
    guard let value = payload.objectValue,
      let access = value["access_token"]?.stringValue, !access.isEmpty,
      let refresh = value["refresh_token"]?.stringValue, !refresh.isEmpty,
      let expiration = value["expires_in"]?.intValue, (1...31_536_000).contains(expiration)
    else { throw OuraError.invalidResponse }
    let subject = try await subject(accessToken: access)
    return OuraGrant(
      accessToken: access, refreshToken: refresh, subject: subject, tokenURL: tokenURL,
      expiresAt: .now.addingTimeInterval(Double(expiration)))
  }

  private func read(
    _ endpoint: String, parameters: [String: String], token: String
  ) async throws -> JSONValue {
    guard endpoint.wholeMatch(of: /[a-z][a-z0-9_]*/) != nil else {
      throw OuraError.invalidResponse
    }
    var url = URLComponents()
    url.scheme = "https"
    url.host = "api.ouraring.com"
    url.path = "/v2/usercollection/" + endpoint
    if !parameters.isEmpty {
      url.percentEncodedQuery = Self.formEncode(parameters)
    }
    guard let endpointURL = url.url else { throw OuraError.invalidResponse }
    var request = Self.request(endpointURL)
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    for attempt in 0..<3 {
      try Task.checkCancellation()
      do {
        let (data, status) = try await send(request)
        switch status {
        case 200: return try JSONValue.parse(data: data)
        case 401: throw OuraError.unauthorized
        case 429, 500...599: break
        default: throw OuraError.requestFailed
        }
      } catch let error as URLError where [
        .timedOut, .networkConnectionLost, .notConnectedToInternet,
      ].contains(error.code) {
        try Task.checkCancellation()
      }
      if attempt < 2 { try await Task.sleep(for: .milliseconds(500 << attempt)) }
    }
    throw OuraError.requestFailed
  }

  private static func formEncode(_ values: [String: String]) -> String {
    let allowed = CharacterSet(
      charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    return values.sorted { $0.key < $1.key }.map { pair in
      (pair.key.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") + "="
        + (pair.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
    }.joined(separator: "&")
  }

  private static func request(_ url: URL) -> URLRequest {
    var request = URLRequest(url: url, timeoutInterval: 25)
    request.setValue("arisoo/" + ArisooVersion.current, forHTTPHeaderField: "User-Agent")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  private static let session = URLSession(
    configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)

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
