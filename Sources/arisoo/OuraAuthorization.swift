import ArisooCore
import Darwin
import Dispatch
import Foundation

struct OuraAuthorization {
  let host: String
  let port: UInt16
  let path: String

  init(host: String = "127.0.0.1", port: UInt16, path: String) {
    self.host = host
    self.port = port
    self.path = path
  }

  func authorize(config: ArisooConfig, tenant: String) async throws {
    guard config.tenants[tenant] != nil, port > 0,
      host == "127.0.0.1" || host == "localhost",
      path.wholeMatch(of: /\/[A-Za-z0-9_\/-]+/) != nil
    else {
      throw ArisooError.invalidConfig(
        "A configured tenant, loopback host (127.0.0.1 or localhost), and valid callback are required."
      )
    }
    let secrets = config.makeSecretProvider()
    let client = OuraClient()
    let manager = try makeOuraManager(config: config, tenant: tenant, client: client, secrets: secrets)
    guard let clientID = try resolveOuraSecret(
      secrets: secrets, primary: "oura.\(tenant).client_id", fallback: "oura_client_id")
    else {
      throw OuraError.authenticationRequired
    }
    try config.makeKeychainProvider().storageAcceptsWrites()

    let nonce = UUID().uuidString
    let redirect = "http://\(host):\(port)\(path)"
    var authorization = URLComponents()
    authorization.scheme = "https"
    authorization.host = "cloud.ouraring.com"
    authorization.path = "/oauth/authorize"
    authorization.queryItems = [
      URLQueryItem(name: "client_id", value: clientID),
      URLQueryItem(name: "response_type", value: "code"),
      URLQueryItem(name: "redirect_uri", value: redirect),
      URLQueryItem(name: "state", value: nonce),
      URLQueryItem(name: "scope", value: "email personal daily heartrate workout session tag spo2 stress heart_health ring_configuration"),
    ]
    guard let url = authorization.url else { throw OuraError.invalidResponse }
    let listener = try listenOnLoopback()
    let callback: Callback = try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        defer { close(listener) }
        print("Open this URL in your browser:\n\(url.absoluteString)")
        continuation.resume(with: Result { try receive(from: listener, nonce: nonce) })
      }
    }
    try await manager.authorize(
      code: callback.code, issuer: callback.issuer, redirectURI: redirect,
      configuredTenants: config.tenants.keys.sorted())
    print("Oura authorization verified and stored.")
  }

  private struct Callback: Sendable {
    let code: String
    let issuer: OuraIssuer
  }

  private func listenOnLoopback() throws -> Int32 {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { throw OuraError.requestFailed }
    let result = fcntl(fd, F_SETFD, FD_CLOEXEC)
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = port.bigEndian
    address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard result != -1, bound == 0, listen(fd, 8) == 0 else {
      close(fd)
      throw ArisooError.executionFailed("Could not bind Oura callback listener.")
    }
    return fd
  }

  private func receive(from listener: Int32, nonce: String) throws -> Callback {
    let deadline = ContinuousClock.now.advanced(by: .seconds(300))
    while ContinuousClock.now < deadline {
      var pending = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
      let ready = poll(&pending, 1, 200)
      if ready < 0 && errno != EINTR { throw OuraError.requestFailed }
      guard ready > 0 else { continue }
      let peer = accept(listener, nil, nil)
      guard peer >= 0 else { continue }
      defer { close(peer) }
      if let callback = try readCallback(peer: peer, nonce: nonce) { return callback }
    }
    throw ArisooError.timeout("Oura authorization callback expired.")
  }

  private func readCallback(peer: Int32, nonce: String) throws -> Callback? {
    guard fcntl(peer, F_SETFD, FD_CLOEXEC) != -1 else { return nil }
    var noSignal: Int32 = 1
    guard setsockopt(
      peer, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)
    ) == 0 else { return nil }
    var bytes = [UInt8](repeating: 0, count: 8192)
    var used = 0
    let deadline = ContinuousClock.now.advanced(by: .milliseconds(150))
    while used < bytes.count, ContinuousClock.now < deadline {
      var pending = pollfd(fd: peer, events: Int16(POLLIN), revents: 0)
      guard poll(&pending, 1, 25) > 0 else { continue }
      let count = bytes.withUnsafeMutableBytes {
        recv(peer, $0.baseAddress?.advanced(by: used), $0.count - used, MSG_DONTWAIT)
      }
      guard count > 0 else { return nil }
      used += count
      guard let line = String(bytes: bytes.prefix(used), encoding: .utf8)?
        .components(separatedBy: "\r\n").dropLast().first
      else { continue }
      let request = line.split(separator: " ")
      guard request.count == 3, request[0] == "GET",
        let url = URLComponents(string: String(request[1])), url.host == nil,
        url.path == path, let fields = url.queryItems,
        fields.filter({ $0.name == "state" }).map(\.value) == [nonce]
      else {
        respond("400 Bad Request", message: "Invalid callback.", peer: peer)
        return nil
      }
      let codes = fields.filter { $0.name == "code" }
      let issuers = fields.filter { $0.name == "iss" }
      guard codes.count == 1, let code = codes.first?.value, !code.isEmpty, issuers.count <= 1,
        issuers.isEmpty || issuers.first?.value?.isEmpty == false,
        let issuer = try? OuraIssuer(callbackIssuer: issuers.first?.value)
      else {
        respond("400 Bad Request", message: "Authorization was not accepted.", peer: peer)
        throw OuraError.authenticationRequired
      }
      respond("200 OK", message: "Callback received. Check the command for the result.", peer: peer)
      return Callback(code: code, issuer: issuer)
    }
    return nil
  }

  private func respond(_ status: String, message: String, peer: Int32) {
    let response = "HTTP/1.1 \(status)\r\nConnection: close\r\nCache-Control: no-store\r\n"
      + "Content-Type: text/plain; charset=utf-8\r\nContent-Length: \(message.utf8.count)"
      + "\r\n\r\n" + message
    _ = response.withCString { send(peer, $0, response.utf8.count, MSG_DONTWAIT) }
  }
}
