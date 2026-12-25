import ArisooCore
import Darwin
import Dispatch
import Foundation

extension ArisooMCPServer {
  /// Serves newline-delimited JSON-RPC on standard input and standard output until EOF.
  public func runStdio() async throws {
    try await runStdio(input: STDIN_FILENO, output: STDOUT_FILENO)
  }

  func runStdio(input: Int32, output: Int32) async throws {
    guard fcntl(output, F_SETNOSIGPIPE, 1) == 0 else { throw ioError() }
    var frame = Data()
    while !Task.isCancelled {
      let chunk = try await withBlockingIO { try readChunk(input) }
      if chunk.isEmpty { return }

      var start = chunk.startIndex
      while let newline = chunk[start...].firstIndex(of: 10) {
        try appendFrame(chunk[start..<newline], to: &frame)
        if let reply = await handle(frame) {
          var line = reply
          line.append(10)
          let response = line
          try await withBlockingIO { try writeAll(response, to: output) }
        }
        frame.removeAll(keepingCapacity: true)
        start = newline + 1
      }
      try appendFrame(chunk[start...], to: &frame)
    }
  }

  /// Serves stateless POST requests at /mcp on a numeric loopback address.
  /// Authentication is fail-closed by default (`requireAuth: true`): requests without a valid
  /// bearer token are rejected with `401 Unauthorized` (including when no token is configured).
  public func runHTTP(
    host: String = "127.0.0.1",
    port: Int = 8781,
    bearerToken: String? = nil,
    requireAuth: Bool = true
  ) async throws {
    try await runHTTP(
      host: host,
      port: port,
      bearerToken: bearerToken,
      requireAuth: requireAuth,
      onBound: { _ in }
    )
  }

  func runHTTP(
    host: String,
    port: Int,
    bearerToken: String?,
    requireAuth: Bool = true,
    onBound: @Sendable (Int) -> Void
  ) async throws {
    guard HTTPRequest.isLoopback(host), (0...65_535).contains(port) else {
      throw ArisooError.invalidConfig("MCP HTTP requires a loopback address and valid port.")
    }
    let authorization: String?
    if let bearerToken {
      guard !bearerToken.isEmpty, bearerToken.utf8.allSatisfy({ (33...126).contains($0) }) else {
        throw ArisooError.invalidConfig("Invalid MCP HTTP bearer token.")
      }
      authorization = bearerToken
    } else {
      authorization = nil
    }

    let listener = try Socket.listen(host: host, port: port)
    let boundPort = try listener.localPort()
    let (connections, continuation) = AsyncThrowingStream<Socket, any Error>.makeStream(
      bufferingPolicy: .bufferingOldest(8)
    )
    let source = DispatchSource.makeReadSource(fileDescriptor: listener.fd, queue: ioQueue)
    source.setEventHandler {
      let accepted = accept(listener.fd, nil, nil)
      if accepted >= 0 {
        let client = Socket(fd: accepted)
        if (try? client.configure()) != nil {
          continuation.yield(client)
        }
      } else if errno != EAGAIN, errno != EWOULDBLOCK, errno != EINTR, errno != ECONNABORTED {
        continuation.finish(throwing: ioError())
      }
    }
    source.setCancelHandler {
      // The source's registration must be gone before the descriptor can be closed.
      withExtendedLifetime(listener) {}
    }
    source.activate()
    defer {
      source.cancel()
      continuation.finish()
    }

    onBound(boundPort)
    for try await client in connections {
      try Task.checkCancellation()
      defer { withExtendedLifetime(client) {} }
      try await serveHTTP(client.fd, authorization: authorization, requireAuth: requireAuth)
    }
  }

  private func appendFrame(_ bytes: Data, to frame: inout Data) throws {
    guard bytes.count <= Self.maximumMessageBytes - frame.count else {
      throw ArisooError.invalidData("MCP message exceeds the byte limit.")
    }
    frame.append(bytes)
  }

  func serveHTTP(_ fd: Int32, authorization: String?, requireAuth: Bool = true) async throws {
    // A disconnected or slow client only ends its own request.
    let request = try? await withBlockingIO {
      try HTTPRequest.read(from: fd, authorization: authorization, requireAuth: requireAuth)
    }
    try Task.checkCancellation()
    let response: Data
    switch request {
    case .body(let body, let protocolVersion):
      if let reply = await handle(body, protocolVersionHeader: protocolVersion) {
        response = HTTPStatus.ok.response(body: reply)
      } else {
        response = HTTPStatus.accepted.response()
      }
    case .rejected(let status):
      response = status.response()
    case nil:
      return
    }
    try? await withBlockingIO {
      try writeAll(response, to: fd, deadline: ioDeadline())
    }
  }
}

private enum HTTPRequest {
  case body(Data, protocolVersion: String?)
  case rejected(HTTPStatus)

  static func isLoopback(_ host: String) -> Bool {
    ["127.0.0.1", "::1", "[::1]"].contains(host)
  }

  static func read(from fd: Int32, authorization: String?, requireAuth: Bool = true) throws -> Self {
    let deadline = ioDeadline()
    let maxHeaders = 16 * 1024
    let delimiter = Data([13, 10, 13, 10])
    var bytes = Data()
    var headerEnd: Range<Data.Index>?
    var searchFrom = 0
    while headerEnd == nil {
      let chunk = try readChunk(fd, deadline: deadline)
      guard !chunk.isEmpty else { return .rejected(.badRequest) }
      bytes.append(chunk)
      headerEnd = bytes.range(of: delimiter, in: searchFrom..<bytes.endIndex)
      let headerSize = headerEnd?.lowerBound ?? (bytes.count - (delimiter.count - 1))
      guard headerSize <= maxHeaders else {
        return .rejected(.headersTooLarge)
      }
      searchFrom = bytes.endIndex - min(bytes.count, delimiter.count - 1)
    }
    guard let headerEnd else { return .rejected(.badRequest) }
    let head = bytes[..<headerEnd.lowerBound]
    guard head.allSatisfy({ $0 == 9 || $0 == 10 || $0 == 13 || (32...126).contains($0) }) else {
      return .rejected(.badRequest)
    }
    let lines = String(decoding: head, as: UTF8.self).components(separatedBy: "\r\n")
    let request = lines[0].split(separator: " ", omittingEmptySubsequences: false)
    guard request.count == 3, request[2] == "HTTP/1.1",
      !request[0].isEmpty, request[0].utf8.allSatisfy(isTokenByte)
    else { return .rejected(.badRequest) }
    var headers: [String: [String]] = [:]
    for line in lines.dropFirst() {
      let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
      guard parts.count == 2, !parts[0].isEmpty, parts[0].utf8.allSatisfy(isTokenByte),
        parts[1].utf8.allSatisfy({ $0 == 9 || (32...126).contains($0) })
      else { return .rejected(.badRequest) }
      let value = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
      headers[parts[0].lowercased(), default: []].append(value)
    }

    guard validAuthority(headers) else { return .rejected(.forbidden) }
    guard request[1] == "/mcp" else { return .rejected(.notFound) }
    guard request[0] == "POST" else { return .rejected(.methodNotAllowed) }
    if let authorization {
      guard let values = headers["authorization"], values.count == 1,
        matchesBearer(values[0], expected: authorization)
      else { return .rejected(.unauthorized) }
    } else if requireAuth {
      return .rejected(.unauthorized)
    }
    guard let types = headers["content-type"], types.count == 1,
      types[0].split(separator: ";", omittingEmptySubsequences: false).first?
        .trimmingCharacters(in: .whitespaces).lowercased() == "application/json"
    else { return .rejected(.unsupportedMedia) }
    let protocolVersion: String?
    if let versions = headers["mcp-protocol-version"] {
      let supported = [ArisooMCPServer.modernProtocolVersion] + ArisooMCPServer.legacyProtocolVersions
      guard versions.count == 1, supported.contains(versions[0]) else {
        return .rejected(.badRequest)
      }
      protocolVersion = versions[0]
    } else {
      protocolVersion = nil
    }
    guard headers["transfer-encoding"] == nil,
      let lengths = headers["content-length"], lengths.count == 1, !lengths[0].isEmpty,
      lengths[0].utf8.allSatisfy({ (48...57).contains($0) })
    else { return .rejected(.badRequest) }
    guard let length = Int(lengths[0]), length <= ArisooMCPServer.maximumMessageBytes else {
      return .rejected(.tooLarge)
    }
    var body = Data(bytes[headerEnd.upperBound...].prefix(length))
    while body.count < length {
      let chunk = try readChunk(fd, limit: length - body.count, deadline: deadline)
      guard !chunk.isEmpty else { return .rejected(.badRequest) }
      body.append(chunk)
    }
    return .body(body, protocolVersion: protocolVersion)
  }

  private static func validAuthority(_ headers: [String: [String]]) -> Bool {
    guard let hosts = headers["host"], hosts.count == 1,
      let host = URLComponents(string: "http://" + hosts[0]),
      validLocation(host), let name = host.host, isLoopback(name)
    else { return false }
    guard let origins = headers["origin"] else { return true }
    guard origins.count == 1, let origin = URLComponents(string: origins[0]),
      origin.scheme == "http", origin.host == name, origin.port == host.port,
      validLocation(origin)
    else { return false }
    return true
  }

  private static func validLocation(_ location: URLComponents) -> Bool {
    location.user == nil && location.password == nil && location.path.isEmpty
      && location.query == nil && location.fragment == nil
  }

  private static func matchesBearer(_ header: String, expected: String) -> Bool {
    let parts = header.split(separator: " ", maxSplits: 1)
    guard parts.count == 2, parts[0].lowercased() == "bearer" else { return false }
    let actual = Array(parts[1].utf8)
    let expected = Array(expected.utf8)
    guard actual.count == expected.count else { return false }
    return actual.withUnsafeBytes { left in
      expected.withUnsafeBytes { right in
        timingsafe_bcmp(left.baseAddress, right.baseAddress, left.count) == 0
      }
    }
  }

  private static func isTokenByte(_ byte: UInt8) -> Bool {
    switch byte {
    case 48...57, 65...90, 97...122, 33, 35...39, 42, 43, 45, 46, 94...96, 124, 126: true
    default: false
    }
  }
}

private enum HTTPStatus: String {
  case ok = "200 OK"
  case accepted = "202 Accepted"
  case badRequest = "400 Bad Request"
  case unauthorized = "401 Unauthorized"
  case forbidden = "403 Forbidden"
  case notFound = "404 Not Found"
  case methodNotAllowed = "405 Method Not Allowed"
  case tooLarge = "413 Content Too Large"
  case unsupportedMedia = "415 Unsupported Media Type"
  case headersTooLarge = "431 Request Header Fields Too Large"

  func response(body: Data = Data()) -> Data {
    var head = "HTTP/1.1 \(rawValue)\r\nConnection: close\r\nContent-Length: \(body.count)\r\n"
    if self == .ok { head += "Content-Type: application/json\r\n" }
    if self == .methodNotAllowed { head += "Allow: POST\r\n" }
    if self == .unauthorized { head += "WWW-Authenticate: Bearer\r\n" }
    var response = Data((head + "\r\n").utf8)
    response.append(body)
    return response
  }
}

private final class Socket: Sendable {
  let fd: Int32

  init(fd: Int32) {
    self.fd = fd
  }

  deinit {
    close(fd)
  }

  static func listen(host: String, port: Int) throws -> Socket {
    var hints = addrinfo()
    hints.ai_flags = AI_NUMERICHOST | AI_NUMERICSERV
    hints.ai_socktype = SOCK_STREAM
    var addresses: UnsafeMutablePointer<addrinfo>?
    let address = host == "[::1]" ? "::1" : host
    guard getaddrinfo(address, String(port), &hints, &addresses) == 0, let addresses else {
      throw ArisooError.invalidConfig("Invalid MCP HTTP loopback address.")
    }
    defer { freeaddrinfo(addresses) }
    let info = addresses.pointee
    let fd = socket(info.ai_family, info.ai_socktype, info.ai_protocol)
    guard fd >= 0 else { throw ioError() }

    let listener = Socket(fd: fd)
    try listener.configure()
    var reuse: Int32 = 1
    let optionSize = socklen_t(MemoryLayout<Int32>.size)
    guard setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, optionSize) == 0,
      bind(fd, info.ai_addr, info.ai_addrlen) == 0, Darwin.listen(fd, 16) == 0
    else { throw ioError() }
    return listener
  }

  func configure() throws {
    guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0,
      fcntl(fd, F_SETFL, O_NONBLOCK) == 0,
      fcntl(fd, F_SETNOSIGPIPE, 1) == 0
    else { throw ioError() }
  }

  func localPort() throws -> Int {
    var address = sockaddr_storage()
    var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
    var service = [CChar](repeating: 0, count: Int(NI_MAXSERV))
    let result = withUnsafeMutablePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { pointer -> Int32 in
        guard getsockname(fd, pointer, &length) == 0 else { return -1 }
        return getnameinfo(pointer, length, nil, 0, &service, socklen_t(NI_MAXSERV), NI_NUMERICSERV)
      }
    }
    let port = service.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
    guard result == 0, let number = Int(String(decoding: port, as: UTF8.self)) else {
      throw ArisooError.executionFailed("Could not read the MCP HTTP port.")
    }
    return number
  }
}

private let ioQueue = DispatchQueue(
  label: "ArisooMCP.POSIX", qos: .utility, attributes: .concurrent
)

private func withBlockingIO<T: Sendable>(_ operation: @escaping @Sendable () throws -> T)
  async throws -> T
{
  try await withCheckedThrowingContinuation { continuation in
    ioQueue.async { continuation.resume(with: Result(catching: operation)) }
  }
}

private func ioError(_ code: Int32 = errno) -> POSIXError {
  POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
}

private func ioDeadline() -> UInt64 {
  DispatchTime.now().uptimeNanoseconds + 5_000_000_000
}

private func waitForIO(_ fd: Int32, events: Int32, deadline: UInt64) throws {
  var descriptor = pollfd(fd: fd, events: Int16(events), revents: 0)
  while true {
    let now = DispatchTime.now().uptimeNanoseconds
    guard now < deadline else { throw ioError(ETIMEDOUT) }
    let timeout = Int32((deadline - now + 999_999) / 1_000_000)
    let result = poll(&descriptor, 1, timeout)
    if result > 0 { return }
    if result == 0 { throw ioError(ETIMEDOUT) }
    if errno != EINTR { throw ioError() }
  }
}

private func readChunk(_ fd: Int32, limit: Int = 16_384, deadline: UInt64? = nil) throws -> Data {
  var chunk = Data(count: min(limit, 16_384))
  while true {
    if let deadline { try waitForIO(fd, events: POLLIN, deadline: deadline) }
    let (count, error) = chunk.withUnsafeMutableBytes { buffer in
      let count = read(fd, buffer.baseAddress, buffer.count)
      return (count, errno)
    }
    if count >= 0 {
      chunk.count = count
      return chunk
    }
    if error == EINTR { continue }
    guard deadline != nil, error == EAGAIN || error == EWOULDBLOCK else { throw ioError(error) }
  }
}

private func writeAll(_ data: Data, to fd: Int32, deadline: UInt64? = nil) throws {
  try data.withUnsafeBytes { buffer in
    guard let base = buffer.baseAddress else { return }
    var written = 0
    while written < buffer.count {
      if let deadline { try waitForIO(fd, events: POLLOUT, deadline: deadline) }
      let count = write(fd, base + written, buffer.count - written)
      if count > 0 {
        written += count
      } else if count == 0 {
        throw ioError(EIO)
      } else {
        let error = errno
        if error == EINTR { continue }
        guard deadline != nil, error == EAGAIN || error == EWOULDBLOCK else { throw ioError(error) }
      }
    }
  }
}
