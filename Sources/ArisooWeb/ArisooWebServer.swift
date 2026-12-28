import ArisooConnectors
import ArisooCore
import ArisooSQL
import CryptoKit
import Darwin
import Dispatch
import Foundation
import os

/// Timing configuration for SSE `/api/memory/stream` connections.
public struct MemoryStreamConfig: Sendable {
  public let pollInterval: Duration
  public let keepaliveInterval: Duration
  public let maxEvents: Int?

  public init(
    pollInterval: Duration = .seconds(4),
    keepaliveInterval: Duration = .seconds(15),
    maxEvents: Int? = nil
  ) {
    self.pollInterval = pollInterval
    self.keepaliveInterval = keepaliveInterval
    self.maxEvents = maxEvents
  }

  public static let `default` = MemoryStreamConfig()
}

/// Serves the Arisoo Lavender Liquid Glass control plane and REST API over HTTP/1.1.
public final class ArisooWebServer: Sendable {
  private struct Listener: Sendable {
    let descriptor: Int32
    let port: UInt16
    let source: any DispatchSourceRead
  }

  private struct State: Sendable {
    var listener: Listener?
    var clients: Set<Int32> = []
  }

  private let backend: any ArisooWebBackend
  private let bindAddress: String
  private let requestedPort: UInt16
  private let allowedHosts: [String]
  private let allowNonLoopback: Bool
  private let acceptQueue = DispatchQueue(label: "arisoo.web.accept", qos: .utility)
  private let state = OSAllocatedUnfairLock(initialState: State())

  /// Configures a server. Pass port zero to let the system choose an available port.
  public init(
    backend: any ArisooWebBackend,
    bindAddress: String = "127.0.0.1",
    port: UInt16 = 8780,
    allowedHosts: [String] = [],
    allowNonLoopback: Bool = false
  ) {
    self.backend = backend
    self.bindAddress = bindAddress
    self.requestedPort = port
    self.allowedHosts = allowedHosts.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
      .filter { !$0.isEmpty }
    self.allowNonLoopback = allowNonLoopback
  }

  deinit {
    stop()
  }

  /// The actual listening port, or nil when the server is stopped.
  public var boundPort: UInt16? {
    state.withLock { $0.listener?.port }
  }

  /// Starts listening and calls `onBound` with the actual port. Throws if binding fails.
  @discardableResult
  public func start(onBound: ((UInt16) -> Void)? = nil) throws -> UInt16 {
    let port = try state.withLock { state in
      if let listener = state.listener { return listener.port }
      let (descriptor, port) = try makeListener()
      let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: acceptQueue)
      source.setEventHandler { [weak self] in self?.acceptClient(on: descriptor) }
      source.setCancelHandler { _ = Darwin.close(descriptor) }
      state.listener = Listener(descriptor: descriptor, port: port, source: source)
      source.activate()
      return port
    }
    onBound?(port)
    return port
  }

  /// Stops accepting requests and disconnects clients. Backend calls already in flight may finish.
  public func stop() {
    state.withLock { state in
      guard let listener = state.listener else { return }
      state.listener = nil
      _ = Darwin.shutdown(listener.descriptor, SHUT_RDWR)
      listener.source.cancel()
      for client in state.clients { _ = Darwin.shutdown(client, SHUT_RDWR) }
    }
  }

  private func makeListener() throws -> (Int32, UInt16) {
    let isLoopback = bindAddress == "127.0.0.1" || bindAddress == "::1"
    guard isLoopback || allowNonLoopback else {
      throw ArisooError.securityViolation("Web UI must bind to 127.0.0.1 or ::1.")
    }

    let family = bindAddress.contains(":") ? AF_INET6 : AF_INET
    let descriptor = Darwin.socket(family, SOCK_STREAM, 0)
    guard descriptor >= 0 else { throw Self.socketError("socket") }
    do {
      guard fcntl(descriptor, F_SETFD, FD_CLOEXEC) == 0,
        fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0
      else { throw Self.socketError("fcntl") }

      var reuse: Int32 = 1
      guard setsockopt(
        descriptor, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size)
      ) == 0 else { throw Self.socketError("setsockopt") }

      let port: UInt16
      if family == AF_INET {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(family)
        address.sin_port = requestedPort.bigEndian
        var addr = in_addr()
        guard bindAddress.withCString({ inet_pton(AF_INET, $0, &addr) }) == 1 else {
          throw ArisooError.invalidConfig("Invalid IPv4 bind address '\(bindAddress)'.")
        }
        address.sin_addr = addr
        try Self.bindSocket(descriptor, address: &address)
        port = UInt16(bigEndian: address.sin_port)
      } else {
        var address = sockaddr_in6()
        address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        address.sin6_family = sa_family_t(family)
        address.sin6_port = requestedPort.bigEndian
        var addr6 = in6_addr()
        guard bindAddress.withCString({ inet_pton(AF_INET6, $0, &addr6) }) == 1 else {
          throw ArisooError.invalidConfig("Invalid IPv6 bind address '\(bindAddress)'.")
        }
        address.sin6_addr = addr6
        try Self.bindSocket(descriptor, address: &address)
        port = UInt16(bigEndian: address.sin6_port)
      }
      guard Darwin.listen(descriptor, 64) == 0 else { throw Self.socketError("listen") }
      return (descriptor, port)
    } catch {
      _ = Darwin.close(descriptor)
      throw error
    }
  }

  private static func bindSocket<Address>(_ descriptor: Int32, address: inout Address) throws {
    var size = socklen_t(MemoryLayout<Address>.size)
    try withUnsafeMutablePointer(to: &address) { pointer in
      try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
        guard Darwin.bind(descriptor, socketAddress, size) == 0 else { throw socketError("bind") }
        guard getsockname(descriptor, socketAddress, &size) == 0 else {
          throw socketError("getsockname")
        }
      }
    }
  }

  private static func socketError(_ operation: String) -> ArisooError {
    let code = errno
    return .executionFailed("\(operation): \(String(cString: strerror(code))) (errno \(code))")
  }

  private func acceptClient(on descriptor: Int32) {
    let client: Int32? = state.withLock { state in
      guard state.listener?.descriptor == descriptor else { return nil }
      let client = Darwin.accept(descriptor, nil, nil)
      guard client >= 0 else { return nil }
      guard state.clients.count < 64 else {
        _ = Darwin.close(client)
        return nil
      }
      state.clients.insert(client)
      return client
    }
    guard let client else { return }
    let allowedHosts = self.allowedHosts
    Self.serveClient(
      client,
      using: backend,
      allowedHosts: allowedHosts,
      isStopping: { [state] in state.withLock { $0.listener == nil } }
    ) { [state] in
      state.withLock { state in
        state.clients.remove(client)
        _ = Darwin.close(client)
      }
    }
  }

  // The caller owns the descriptor until the handler invokes close.
  static func serveClient(
    _ client: Int32,
    using backend: any ArisooWebBackend,
    allowedHosts: [String] = [],
    streamConfig: MemoryStreamConfig = .default,
    isStopping: @escaping @Sendable () -> Bool = { false },
    close: @escaping @Sendable () -> Void
  ) {
    guard configureClient(client) else {
      close()
      return
    }
    let clientQueue = DispatchQueue.global(qos: .utility)
    clientQueue.async {
      do {
        let isLoopbackPeer = HTTPRequest.isLoopbackPeer(client)
        let request = try HTTPRequest.read(
          from: client,
          allowedHosts: allowedHosts,
          isLoopbackPeer: isLoopbackPeer
        )
        let path = String(request.target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0])
        if path == "/api/memory/stream" {
          Task {
            defer { close() }
            await request.serveMemoryStream(
              to: client, using: backend, config: streamConfig, isStopping: isStopping
            )
          }
          return
        }
        Task {
          let response = await request.response(using: backend)
          clientQueue.async {
            defer { close() }
            response.write(to: client, headOnly: request.method == "HEAD")
          }
        }
      } catch {
        defer { close() }
        (error as? HTTPFailure ?? .badRequest("Invalid HTTP request.")).response.write(to: client)
      }
    }
  }

  private static func configureClient(_ client: Int32) -> Bool {
    var noSignal: Int32 = 1
    var recvTimeout = timeval(tv_sec: 10, tv_usec: 0)
    var sendTimeout = timeval(tv_sec: 60, tv_usec: 0)
    let timeoutLength = socklen_t(MemoryLayout<timeval>.size)
    return fcntl(client, F_SETFD, FD_CLOEXEC) == 0
      && fcntl(client, F_SETFL, 0) == 0
      && setsockopt(
        client, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)
      ) == 0
      && setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &recvTimeout, timeoutLength) == 0
      && setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &sendTimeout, timeoutLength) == 0
  }
}

private struct HTTPRequest {
  let method: String
  let target: String
  let headers: [String: String]
  let body: Data
  let isLoopbackPeer: Bool
  let allowedHosts: [String]

  static func isLoopbackPeer(_ descriptor: Int32) -> Bool {
    var storage = sockaddr_storage()
    var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
    let rc = withUnsafeMutablePointer(to: &storage) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        getpeername(descriptor, $0, &length)
      }
    }
    guard rc == 0 else { return false }
    switch Int32(storage.ss_family) {
    case AF_INET:
      let addr = withUnsafePointer(to: &storage) {
        $0.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
      }
      let hostOrder = UInt32(bigEndian: addr.s_addr)
      return (hostOrder & 0xFF00_0000) == 0x7F00_0000
    case AF_INET6:
      var addr = withUnsafePointer(to: &storage) {
        $0.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
      }
      let bytes = withUnsafeBytes(of: &addr) { Array($0) }
      guard bytes.count == 16 else { return false }
      let isV6Loopback = bytes[0..<15].allSatisfy { $0 == 0 } && bytes[15] == 1
      let isMappedV4Loopback = bytes[0..<10].allSatisfy { $0 == 0 }
        && bytes[10] == 0xFF && bytes[11] == 0xFF && bytes[12] == 127
      return isV6Loopback || isMappedV4Loopback
    case AF_UNIX:
      // Used by in-process socketpair unit tests; caller still enforces strict loopback Host +
      // absence of proxy headers + valid Origin/Sec-Fetch-Site.
      return true
    default:
      return false
    }
  }

  static func read(
    from descriptor: Int32,
    allowedHosts: [String],
    isLoopbackPeer: Bool = false
  ) throws -> HTTPRequest {
    let maxHeaderBytes = 16 * 1024
    let maxBodyBytes = 1024 * 1024
    let delimiter = Data([13, 10, 13, 10])
    let deadline = ContinuousClock.now + .seconds(10)
    var buffer = [UInt8](repeating: 0, count: 8192)
    var bytes = Data()

    func receive(upTo limit: Int) throws {
      while ContinuousClock.now < deadline {
        let count = Darwin.recv(descriptor, &buffer, min(limit, buffer.count), 0)
        if count > 0 {
          bytes.append(contentsOf: buffer.prefix(count))
          return
        }
        if count == 0 || errno != EINTR { break }
      }
      throw HTTPFailure.badRequest("Incomplete HTTP request.")
    }

    var headerEnd: Range<Int>?
    while headerEnd == nil {
      let searchStart = max(0, bytes.count - delimiter.count + 1)
      guard bytes.count < maxHeaderBytes else {
        throw HTTPFailure.badRequest("HTTP headers are too large.")
      }
      try receive(upTo: maxHeaderBytes - bytes.count)
      headerEnd = bytes.range(of: delimiter, in: searchStart..<bytes.count)
    }
    guard let headerEnd,
      let head = String(data: bytes[..<headerEnd.lowerBound], encoding: .utf8)
    else { throw HTTPFailure.badRequest("Invalid HTTP headers.") }

    let lines = head.components(separatedBy: "\r\n")
    let requestLine = lines[0].split(separator: " ", omittingEmptySubsequences: false)
    guard requestLine.count == 3, isToken(requestLine[0]),
      requestLine[1].hasPrefix("/"), !requestLine[1].contains("#"),
      requestLine[1].utf8.allSatisfy({ (33...126).contains($0) }),
      requestLine[2] == "HTTP/1.1" || requestLine[2] == "HTTP/1.0"
    else { throw HTTPFailure.badRequest("Invalid HTTP request line.") }

    var headers: [String: String] = [:]
    for line in lines.dropFirst() {
      let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
      guard parts.count == 2, isToken(parts[0]),
        parts[1].utf8.allSatisfy({ $0 == 9 || ($0 >= 32 && $0 != 127) })
      else { throw HTTPFailure.badRequest("Invalid HTTP header.") }
      let name = parts[0].lowercased()
      let value = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
      if let previous = headers[name] {
        guard !["host", "content-length", "origin", "sec-fetch-site"].contains(name) else {
          throw HTTPFailure.badRequest("Duplicate HTTP header.")
        }
        headers[name] = previous + "," + value
      } else {
        headers[name] = value
      }
    }

    guard let host = headers["host"], !host.isEmpty else {
      throw HTTPFailure.badRequest("A Host header is required.")
    }
    guard isAllowedHost(host, allowedHosts: allowedHosts) else {
      throw HTTPFailure(403, "Host must be loopback or explicitly allowed.")
    }

    let method = String(requestLine[0])
    if method == "POST" {
      let origin = headers["origin"]?.lowercased()
      let hostLower = host.lowercased()
      let originOK = origin == nil
        || origin == "http://\(hostLower)"
        || origin == "https://\(hostLower)"
      guard originOK, headers["sec-fetch-site"] != "cross-site" else {
        throw HTTPFailure(403, "Cross-origin POST requests are forbidden.")
      }
    }

    let length = headers["content-length"] ?? "0"
    guard headers["transfer-encoding"] == nil, headers["expect"] == nil,
      let length = decimal(length), length <= maxBodyBytes
    else { throw HTTPFailure.badRequest("Invalid or unsupported HTTP body framing.") }

    let bodyEnd = headerEnd.upperBound + length
    while bytes.count < bodyEnd { try receive(upTo: bodyEnd - bytes.count) }
    return HTTPRequest(
      method: method, target: String(requestLine[1]), headers: headers,
      body: bytes[headerEnd.upperBound..<bodyEnd],
      isLoopbackPeer: isLoopbackPeer,
      allowedHosts: allowedHosts
    )
  }

  private static func isToken(_ text: Substring) -> Bool {
    !text.isEmpty && text.utf8.allSatisfy {
      (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)
        || "!#$%&'*+-.^`_|~".utf8.contains($0)
    }
  }

  private static func decimal(_ text: String) -> Int? {
    guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
    return Int(text)
  }

  private static func isAllowedHost(_ host: String, allowedHosts: [String]) -> Bool {
    let lower = host.lowercased()
    let portStart = lower.first == "["
      ? lower.firstIndex(of: "]").map { lower.index(after: $0) }
      : lower.firstIndex(of: ":")
    let end = portStart ?? lower.endIndex
    let hostname = String(lower[..<end])
    let loopback = ["localhost", "127.0.0.1", "[::1]"].contains(hostname)
    guard loopback || allowedHosts.contains(hostname) else { return false }
    if end == lower.endIndex { return true }
    guard lower[end] == ":", let port = decimal(String(lower[lower.index(after: end)...])) else {
      return false
    }
    return (1...65535).contains(port)
  }

  func response(using backend: any ArisooWebBackend) async -> HTTPResponse {
    do {
      let parts = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
      let path = String(parts[0])
      let queryItems = URLComponents(string: target)?.queryItems ?? []

      switch path {
      case "/":
        try require("GET", "HEAD")
        return .html(EmbeddedUI.page(projectName: backend.projectName))
      case "/favicon.ico":
        try require("GET", "HEAD")
        return .ico(PWAAssets.faviconICO)
      case "/favicon-32.png":
        try require("GET", "HEAD")
        return .png(PWAAssets.favicon32PNG)
      case "/manifest.webmanifest":
        try require("GET", "HEAD")
        return .manifest(PWAAssets.manifestJSON(projectName: backend.projectName))
      case "/sw.js":
        try require("GET", "HEAD")
        return .javascript(PWAAssets.serviceWorkerJS)
      case "/apple-touch-icon.png":
        try require("GET", "HEAD")
        return .png(PWAAssets.appleTouchIconPNG)
      case "/icon-192.png":
        try require("GET", "HEAD")
        return .png(PWAAssets.icon192PNG)
      case "/icon-512.png":
        try require("GET", "HEAD")
        return .png(PWAAssets.icon512PNG)
      case "/api/health":
        try require("GET", "HEAD")
        return try await .json(backend.health())
      case "/api/semantic":
        try require("GET")
        let unlocked = await hasPrivateAccess(using: backend)
        let entries = await backend.listSemanticEntries(unlocked: unlocked)
        // Defense-in-depth: even if a custom backend ignores `unlocked`, NEVER leak non-public
        // or tenant-scoped semantic metadata to locked/unauthenticated callers or PWA cache.
        let safeEntries = unlocked ? entries : entries.filter { item in
          guard let obj = item.objectValue else { return false }
          return obj["tenant"]?.stringValue == "shared"
            && obj["classification"]?.stringValue == "public"
        }
        var resp = try HTTPResponse.json(safeEntries)
        resp.cacheControl = "no-store"
        return resp
      case "/api/wiki/tree":
        try require("GET")
        let unlocked = await hasPrivateAccess(using: backend)
        return try await .json(backend.wikiTree(unlocked: unlocked))
      case "/api/wiki/page":
        try require("GET")
        guard let pagePath = queryItems.first(where: { $0.name == "path" })?.value,
          !pagePath.isEmpty
        else { throw HTTPFailure.badRequest("Expected path query parameter.") }
        let unlocked = await hasPrivateAccess(using: backend)
        return try await .json(backend.wikiPage(path: pagePath, unlocked: unlocked))
      case "/api/wiki/graph":
        try require("GET")
        let unlocked = await hasPrivateAccess(using: backend)
        return try await .json(backend.wikiGraph(unlocked: unlocked))
      case "/api/wiki/lint":
        try require("GET")
        let unlocked = await hasPrivateAccess(using: backend)
        return try await .json(backend.wikiLint(unlocked: unlocked))
      case "/api/wiki/rebuild":
        try require("POST")
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to rebuild wiki.")
        }
        return try await .json(backend.wikiRebuild())
      case "/api/connectors":
        try require("GET")
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to inspect connectors.")
        }
        return try await .json(backend.listConnectors())
      case "/api/plugins":
        try require("GET")
        let unlocked = await hasPrivateAccess(using: backend)
        var resp = try await HTTPResponse.json(backend.listPlugins(unlocked: unlocked))
        resp.cacheControl = "no-store"
        return resp
      case "/api/plugins/pin":
        try require("POST")
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to pin or unpin plugins.")
        }
        guard let req = try? JSONDecoder().decode(PluginPinRequest.self, from: body),
          !req.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw HTTPFailure.badRequest("Expected plugin id and pinned boolean.") }
        return try await .json(backend.setPluginPinned(id: req.id, pinned: req.pinned))
      case "/api/graphify/summary":
        try require("GET")
        return try await .json(backend.graphifySummary())
      case "/api/system":
        try require("GET")
        return try await .json(backend.systemInfo())
      case "/api/catalog", "/api/schemas":
        try require("GET")
        let unlocked = await hasPrivateAccess(using: backend)
        let catalog = queryItems.first { $0.name == "catalog" }?.value
        if !unlocked, !Self.isAllowedLockedCatalog(catalog, sharedAlias: backend.sharedCatalogAlias) {
          throw HTTPFailure(403, "Private session is locked. Unlock to inspect tenant catalogs.")
        }
        let schema = queryItems.first { $0.name == "schema" }?.value
        let table = queryItems.first { $0.name == "table" }?.value
        let search = queryItems.first { $0.name == "search" }?.value
        let level = queryItems.first { $0.name == "level" }?.value
        guard level == nil || level == "0" || (level == "1" && table?.isEmpty == false) else {
          throw HTTPFailure.badRequest("Catalog level must be 0 or 1. Level 1 requires table.")
        }
        var payload = try await backend.catalogMetadata(
          catalog: catalog, schema: schema, table: table, search: search,
          includeDetails: level.map { $0 == "1" },
          allowTenantCatalogs: unlocked
        )
        if case .object(var dict) = payload, dict["catalogs"] == nil {
          dict["catalogs"] = .array(await backend.listCatalogs(allowTenantCatalogs: unlocked))
          payload = .object(dict)
        }
        var resp = try HTTPResponse.json(payload)
        resp.cacheControl = "no-store"
        return resp
      case "/api/mcp/profiles":
        try require("GET")
        return try await .json(backend.listMCPProfiles())
      case WebRoute.memoryProviders:
        try require("GET")
        if let registry = backend.memoryProviderRegistry {
          let descriptors = await registry.listDescriptors()
          return try .json(JSONValue.object([
            "active": .string(registry.defaultProviderID),
            "providers": try JSONValue.from(descriptors),
          ]))
        }
        guard let memory = backend.memoryStore else {
          return try .json(JSONValue.object([
            "active": .null,
            "providers": .array([]),
          ]))
        }
        let fallbackCaps = MemoryProviderCapabilities(
          graph: true, workItems: true, dreams: true, okfTiers: true, timeline: true, write: true
        )
        let fallbackDesc = MemoryProviderDescriptor(
          id: "default",
          kind: "default",
          displayName: "Default Memory",
          recommended: true,
          isDefault: true,
          available: true,
          capabilities: fallbackCaps,
          collections: memory.configuredCollections
        )
        return try .json(JSONValue.object([
          "active": .string(fallbackDesc.id),
          "providers": try JSONValue.from([fallbackDesc]),
        ]))
      case "/api/memory/status":
        try require("GET")
        let selectedProvider = resolveMemoryProvider(queryItems: queryItems, using: backend)
        let memory = selectedProvider?.store ?? backend.memoryStore
        let priv = backend.privateMemoryCollections
        let hasFull = await hasPrivateAccess(using: backend)
        let settings = await backend.privateSessionSettings()
        let kept = settings.keepOpenEnabled
          ? Set(settings.keptOpenCollections).intersection(priv)
          : Set<String>()
        let effectiveLocked = (priv.isEmpty || hasFull) ? [] : priv.filter { !kept.contains($0) }
        let configured = memory?.configuredCollections ?? []
        let hint = await backend.memoryUnlockHint()
        var obj: [String: JSONValue] = [
          "available": .bool(memory != nil),
          "provider": selectedProvider.map { .string($0.id) } ?? .null,
          "unlocked": .bool(priv.isEmpty || effectiveLocked.isEmpty),
          "defaultOpen": .bool(backend.privateSessionDefaultOpen),
          "manuallyLocked": .bool(cookieValue(named: ArisooConstants.memoryLockedCookieName) == "1"),
          "collections": .array(configured.map(JSONValue.string)),
          "privateCollections": .array(priv.map(JSONValue.string)),
          "lockedCollections": .array(effectiveLocked.map(JSONValue.string)),
          "keptOpenCollections": .array(Array(kept).sorted().map(JSONValue.string)),
          "keepOpenEnabled": .bool(settings.keepOpenEnabled),
          "supportsLinkAndRetract": .bool(memory?.supportsLinkAndRetract ?? false),
        ]
        if let caps = selectedProvider?.capabilities {
          obj["capabilities"] = try JSONValue.from(caps)
        }
        if let hint { obj["unlock_hint"] = hint }
        return try .json(JSONValue.object(obj))
      case "/api/memory":
        try require("GET")
        let (provider, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        let access = await memoryAccess(using: backend, store: memory)
        let namespace = queryItems.first { $0.name == "namespace" }?.value
        let tag = queryItems.first { $0.name == "tag" }?.value
        let recordKind = queryItems.first { $0.name == "record_kind" }?.value
        let tier = queryItems.first { $0.name == "tier" || $0.name == "okf_tier" }?.value
        if let tier, !tier.isEmpty, let caps = provider?.capabilities, !caps.okfTiers {
          return try .json(MemoryPageEnvelope(
            items: [], total: 0, hasMore: false,
            collections: access.allowed ?? memory.configuredCollections,
            unlocked: access.unlocked, lockedCollections: access.locked
          ))
        }
        let query = queryItems.first { $0.name == "q" }?.value ?? ""
        let archivedFlag = queryItems.first { $0.name == "archived" }?.value
        let state = queryItems.first { $0.name == "state" }?.value
          ?? (archivedFlag == "true" ? "archived" : "active")
        let sort = queryItems.first { $0.name == "sort" }?.value ?? "recent"
        let limit = queryItems.first { $0.name == "limit" }?.value.flatMap(Self.decimal) ?? 50
        let offset = queryItems.first { $0.name == "offset" }?.value.flatMap(Self.decimal) ?? 0
        let requestedCols = queryItems.first { $0.name == "collection" }?.value
          .flatMap { $0.isEmpty ? nil : [$0] }
        if let requestedCols, requestedCols.contains(where: access.locked.contains) {
          throw HTTPFailure(403, "Private memory collection is locked. Unlock to view.")
        }
        let scopedCols = access.intersect(requestedCols)
        if let legacy = queryItems.first(where: { $0.name == "legacy" })?.value, legacy == "1" {
          let page = try await memory.query(MemoryQuery(
            collections: scopedCols, namespace: namespace, tag: tag, recordKind: recordKind,
            tier: tier, state: state, query: query, sort: sort, limit: max(1, min(limit, 250)), offset: offset
          ))
          return try .json(page.items)
        }
        if let requestedCols, !requestedCols.isEmpty, scopedCols?.isEmpty == true {
          throw HTTPFailure(403, "Private memory collection is locked. Unlock to view.")
        }
        let page = try await memory.query(MemoryQuery(
          collections: scopedCols, namespace: namespace, tag: tag, recordKind: recordKind,
          tier: tier, state: state, query: query, sort: sort, limit: max(1, min(limit, 250)), offset: offset
        ))
        return try .json(MemoryPageEnvelope(
          items: page.items,
          total: page.total,
          hasMore: page.hasMore,
          collections: access.allowed ?? page.collections,
          unlocked: access.unlocked,
          lockedCollections: access.locked
        ))
      case "/api/memory/nodes":
        try require("GET")
        let (provider, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        let access = await memoryAccess(using: backend, store: memory)
        let requestedCols = queryItems.first { $0.name == "collection" }?.value
          .flatMap { $0.isEmpty ? nil : [$0] }
        if let requestedCols, requestedCols.contains(where: access.locked.contains) {
          throw HTTPFailure(403, "Private memory collection is locked. Unlock to view.")
        }
        let scopedCols = access.intersect(requestedCols)
        let namespace = queryItems.first { $0.name == "namespace" }?.value
        let tier = queryItems.first { $0.name == "tier" || $0.name == "okf_tier" }?.value
        if let tier, !tier.isEmpty, let caps = provider?.capabilities, !caps.okfTiers {
          return try .json(MemoryPageEnvelope(
            items: [], total: 0, hasMore: false,
            collections: access.allowed ?? memory.configuredCollections,
            unlocked: access.unlocked, lockedCollections: access.locked
          ))
        }
        let q = queryItems.first { $0.name == "q" }?.value ?? ""
        let state = queryItems.first { $0.name == "state" }?.value ?? "all"
        let limit = max(1, min(queryItems.first { $0.name == "limit" }?.value.flatMap(Self.decimal) ?? 50, 250))
        let page = try await memory.query(MemoryQuery(
          collections: scopedCols, namespace: namespace, tier: tier, state: state,
          query: q, sort: "recent", limit: limit, offset: 0
        ))
        return try .json(MemoryPageEnvelope(
          items: page.items,
          total: page.total,
          hasMore: page.hasMore,
          collections: access.allowed ?? page.collections,
          unlocked: access.unlocked,
          lockedCollections: access.locked
        ))
      case "/api/memory/timeline", "/api/memory/lifecycle":
        try require("GET")
        let (provider, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        let access = await memoryAccess(using: backend, store: memory)
        if let caps = provider?.capabilities, !caps.timeline {
          return try .json(JSONValue.object([
            "available": .bool(false),
            "total": .integer(0),
            "redacted": .bool(!access.unlocked),
            "by_action": .object([:]),
            "by_reason": .object([:]),
            "events": .array([]),
            "recent": .array([]),
          ]))
        }
        let limit = max(1, min(queryItems.first { $0.name == "limit" }?.value.flatMap(Self.decimal) ?? 50, 100))
        let telemetryDir = provider?.telemetryDirectory() ?? backend.artesianTelemetryDirectory
        let lifecycle = ArtesianTelemetryReader.readLifecycleEvents(
          in: telemetryDir,
          redactPrivateDetails: !access.unlocked,
          recentLimit: limit
        )
        let events: [JSONValue] = lifecycle.recent.map { ev in
          let ts = ev.timestamp ?? ev.ts ?? ""
          return .object([
            "node_id": ev.nodeID.map(JSONValue.string) ?? .null,
            "record_id": ev.recordID.map(JSONValue.string) ?? .null,
            "collection": ev.collection.map(JSONValue.string) ?? .null,
            "project": ev.project.map(JSONValue.string) ?? .null,
            "title": ev.title.map(JSONValue.string) ?? .string(ev.reason),
            "reason": .string(ev.reason),
            "timestamp": .string(ts),
            "ts": .string(ts),
            "action": .string(ev.action),
            "redacted": .bool(ev.redacted),
          ])
        }
        return try .json(JSONValue.object([
          "available": .bool(lifecycle.available),
          "total": .integer(Int64(lifecycle.total)),
          "redacted": .bool(lifecycle.redacted),
          "by_action": try JSONValue.from(lifecycle.byAction),
          "by_reason": try JSONValue.from(lifecycle.byReason),
          "events": .array(events),
          "recent": .array(events),
        ]))
      case "/api/memory/upkeep":
        try require("POST")
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to run upkeep.")
        }
        let req = body.isEmpty ? nil : try? JSONDecoder().decode(DryRunRequest.self, from: body)
        let dryRun = req?.dryRun ?? true
        let res = try await backend.runMemoryUpkeep(dryRun: dryRun)
        await backend.memoryStore?.invalidateCaches()
        return try .json(res)
      case "/api/memory/dream":
        try require("POST")
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to run dream consolidation.")
        }
        let req = body.isEmpty ? nil : try? JSONDecoder().decode(DryRunRequest.self, from: body)
        let dryRun = req?.dryRun ?? true
        let res = try await backend.runMemoryDream(dryRun: dryRun)
        await backend.memoryStore?.invalidateCaches()
        return try .json(res)
      case "/api/memory/facets":
        try require("GET")
        let (_, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        let access = await memoryAccess(using: backend, store: memory)
        let requestedCols = queryItems.first { $0.name == "collection" }?.value
          .flatMap { $0.isEmpty ? nil : [$0] }
        let scopedCols = access.intersect(requestedCols)
        let facets = try await memory.facets(collections: scopedCols)
        return try .json(MemoryFacetsEnvelope(
          facets: facets,
          unlocked: access.unlocked,
          lockedCollections: access.locked
        ))
      case "/api/memory/telemetry":
        try require("GET")
        let (provider, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        let access = await memoryAccess(using: backend, store: memory)
        let requestedCols = queryItems.first { $0.name == "collection" }?.value
          .flatMap { $0.isEmpty ? nil : [$0] }
        if let requestedCols, requestedCols.contains(where: access.locked.contains) {
          throw HTTPFailure(403, "Private memory collection is locked. Unlock to view telemetry.")
        }
        let scopedCols = access.intersect(requestedCols)
        if let requestedCols, !requestedCols.isEmpty, scopedCols?.isEmpty == true {
          throw HTTPFailure(403, "Private memory collection is locked. Unlock to view telemetry.")
        }
        var storeTelemetry = try await memory.telemetry(collections: scopedCols)
        if !access.locked.isEmpty {
          let lockedSet = Set(access.locked)
          storeTelemetry.collections.removeAll { lockedSet.contains($0) }
          for locked in access.locked {
            storeTelemetry.collectionCounts.removeValue(forKey: locked)
          }
          storeTelemetry.totalPoints = storeTelemetry.collectionCounts.values.reduce(0, +)
        }
        let dreamsAllowed = provider?.capabilities.dreams ?? true
        let telemetryDir = provider?.telemetryDirectory() ?? backend.artesianTelemetryDirectory
        let tokenSavings = dreamsAllowed ? ArtesianTelemetryReader.readTokenSavings(in: telemetryDir) : ArtesianTokenSavings(available: false)
        let redact = !access.unlocked
        let lifecycle = (provider?.capabilities.timeline ?? true)
          ? ArtesianTelemetryReader.readLifecycleEvents(
            in: telemetryDir,
            redactPrivateDetails: redact,
            recentLimit: 25
          )
          : ArtesianLifecycleEvents(available: false, redacted: redact)
        let upkeepStates = dreamsAllowed ? ArtesianTelemetryReader.readUpkeepStates(in: telemetryDir) : []
        let qualify = dreamsAllowed
          ? ArtesianTelemetryReader.readQualifySummary(
            in: telemetryDir,
            redactPrivateDetails: redact,
            recentLimit: 30
          )
          : ArtesianQualifySummary(available: false, redacted: redact)
        let dreams = dreamsAllowed
          ? ArtesianTelemetryReader.readDreamsSummary(
            in: telemetryDir,
            redactPrivateDetails: redact,
            limit: 20
          )
          : ArtesianDreamsSummary(available: false, redacted: redact)
        let telemetryV2 = dreamsAllowed ? ArtesianTelemetryReader.readTelemetryV2(in: telemetryDir) : ArtesianTelemetryV2(available: false)
        let scheduler: ArtesianSchedulerStatus?
        if dreamsAllowed {
          if let provider {
            scheduler = await provider.schedulerStatus()
          } else {
            scheduler = await backend.artesianSchedulerStatus()
          }
        } else {
          scheduler = nil
        }
        let resp = MemoryTelemetryResponse(
          available: true,
          unlocked: access.unlocked,
          collections: storeTelemetry.collections,
          lockedCollections: access.locked,
          collectionCounts: storeTelemetry.collectionCounts,
          totalPoints: storeTelemetry.totalPoints,
          facets: storeTelemetry.facets,
          summary: storeTelemetry.summary,
          tokenSavings: tokenSavings,
          lifecycleEvents: lifecycle,
          upkeepStates: upkeepStates,
          qualify: qualify,
          dreams: dreams,
          telemetryV2: telemetryV2,
          scheduler: scheduler,
          statsDir: telemetryDir.path,
          generatedAt: ISO8601DateFormatter().string(from: .now)
        )
        return try .json(resp)
      case "/api/memory/work-items":
        try require("GET")
        // Allow `?memory_provider=` or `?provider=` for backend selection without breaking
        // legacy `?provider=jira|linear|github` work-item source filtering.
        let memProvParam = queryItems.first { $0.name == "memory_provider" }?.value
          ?? queryItems.first { $0.name == "provider" }?.value
        let memProvider: (any MemoryProvider)?
        let memory: any MemoryStoreProvider
        if let registry = backend.memoryProviderRegistry, let matched = registry.resolve(id: memProvParam) {
          memProvider = matched
          memory = matched.store
        } else if backend.memoryProviderRegistry != nil,
          queryItems.contains(where: { $0.name == "memory_provider" }),
          let explicit = memProvParam, !explicit.isEmpty
        {
          throw HTTPFailure(404, "Memory provider '\(explicit)' not found.")
        } else if let def = backend.memoryProviderRegistry?.defaultProvider() {
          memProvider = def
          memory = def.store
        } else if let fallback = backend.memoryStore {
          memProvider = nil
          memory = fallback
        } else {
          throw HTTPFailure.badRequest("Memory is unavailable for this control plane.")
        }
        let access = await memoryAccess(using: backend, store: memory)
        if let caps = memProvider?.capabilities, !caps.workItems {
          return try .json(WorkItemListResponse(items: [], collections: []))
        }
        let requestedCols = queryItems.first { $0.name == "collection" }?.value
          .flatMap { $0.isEmpty ? nil : [$0] }
        if let requestedCols, requestedCols.contains(where: access.locked.contains) {
          throw HTTPFailure(403, "Private memory collection is locked.")
        }
        let scopedCols = access.intersect(requestedCols)
        if let requestedCols, !requestedCols.isEmpty, scopedCols?.isEmpty == true {
          throw HTTPFailure(403, "Private memory collection is locked.")
        }
        let project = queryItems.first { $0.name == "project" }?.value.flatMap { $0.isEmpty ? nil : $0 }
        let namespace = queryItems.first { $0.name == "namespace" }?.value.flatMap { $0.isEmpty ? nil : $0 }
        let owner = queryItems.first { $0.name == "owner" }?.value.flatMap { $0.isEmpty ? nil : $0 }
        let workItemSourceProvider = queryItems.first { $0.name == "provider" }?.value.flatMap { raw in
          (raw.isEmpty || (backend.memoryProviderRegistry?.resolve(id: raw) != nil)) ? nil : raw
        }
        let stateParam = queryItems.first { $0.name == "state" }?.value.flatMap { $0.isEmpty ? nil : $0 }
        let statusParam = queryItems.first { $0.name == "status" }?.value.flatMap { $0.isEmpty ? nil : $0 }
        let includeSessionsRaw = queryItems.first { $0.name == "include_sessions" }?.value?.lowercased()
        let includeSessions = includeSessionsRaw == "1" || includeSessionsRaw == "true"
        let q = queryItems.first { $0.name == "q" }?.value ?? ""
        let limit = queryItems.first { $0.name == "limit" }?.value.flatMap(Self.decimal) ?? 100
        let cursor = queryItems.first { $0.name == "cursor" }?.value
        var resp = try await memory.workItems(WorkItemQuery(
          collections: scopedCols,
          project: project,
          namespace: namespace,
          owner: owner,
          provider: workItemSourceProvider,
          state: stateParam,
          status: nil,
          includeSessions: includeSessions,
          query: q,
          limit: max(1, min(limit, 500)),
          cursor: cursor
        ))
        let overrides = await backend.workItemOverrides()
        if !overrides.isEmpty {
          resp.items = resp.items.map { item in
            var copy = item
            if let ov = overrides[item.key.canonicalTaskRef] ?? overrides[item.key.compositeID] {
              copy.status = ov
            }
            return copy
          }
          resp.legacyItems = resp.legacyItems.map { item in
            var copy = item
            if let ov = overrides[item.key.canonicalTaskRef] ?? overrides[item.key.compositeID] {
              copy.status = ov
            }
            return copy
          }
        }
        if let wantStatus = statusParam?.lowercased(), !wantStatus.isEmpty, wantStatus != "all" {
          resp.items = resp.items.filter { $0.status.lowercased() == wantStatus }
          resp.legacyItems = resp.legacyItems.filter { $0.status.lowercased() == wantStatus }
        }
        return try .json(resp)
      case "/api/memory/work-items/export":
        try require("POST")
        guard let memory = backend.memoryStore else {
          throw HTTPFailure.badRequest("Memory is unavailable for this control plane.")
        }
        let access = await memoryAccess(using: backend, store: memory)
        let req = body.isEmpty ? nil : try? JSONDecoder().decode(WorkItemExportRequest.self, from: body)
        let requestedCols = req?.collection.flatMap { $0.isEmpty ? nil : [$0] }
        let scopedCols = access.intersect(requestedCols)
        var resp = try await memory.workItems(WorkItemQuery(
          collections: scopedCols,
          project: req?.project,
          namespace: req?.namespace,
          provider: req?.provider,
          state: req?.state ?? "active",
          includeSessions: req?.includeSessions ?? false,
          limit: 500
        ))
        let overrides = await backend.workItemOverrides()
        if !overrides.isEmpty {
          resp.items = resp.items.map { item in
            var copy = item
            if let ov = overrides[item.key.canonicalTaskRef] ?? overrides[item.key.compositeID] {
              copy.status = ov
            }
            return copy
          }
        }
        let exported = try await backend.exportWorkItems(
          items: resp.items,
          title: req?.title ?? "Arisoo Work Items",
          writeToDisk: req?.writeToDisk ?? false
        )
        return try .json(exported)
      case "/api/memory/work-items/detail":
        try require("GET")
        let (_, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        guard let taskRef = queryItems.first(where: { $0.name == "task_ref" })?.value?
          .trimmingCharacters(in: .whitespacesAndNewlines),
          !taskRef.isEmpty
        else { throw HTTPFailure.badRequest("Expected task_ref query parameter.") }
        let access = await memoryAccess(using: backend, store: memory)
        let col = queryItems.first { $0.name == "collection" }?.value.flatMap { $0.isEmpty ? nil : $0 }
        if let col, access.locked.contains(col) {
          throw HTTPFailure(403, "Private memory collection is locked.")
        }
        let project = queryItems.first { $0.name == "project" }?.value.flatMap { $0.isEmpty ? nil : $0 }
        let includeLegacy = queryItems.first { $0.name == "include_legacy" }?.value != "0"
        let cursor = queryItems.first { $0.name == "cursor" }?.value
        do {
          return try await .json(memory.workItemDetail(
            taskRef: taskRef,
            collection: col,
            project: project,
            allowedCollections: access.allowed,
            includeLegacy: includeLegacy,
            cursor: cursor
          ))
        } catch let ambiguity as WorkItemAmbiguityError {
          var obj: [String: JSONValue] = [
            "error": .string(ambiguity.localizedDescription),
            "task_ref": .string(ambiguity.taskRef),
            "incomplete": .bool(ambiguity.incomplete),
            "candidates": .array(ambiguity.candidates.map { key in
              .object([
                "collection": .string(key.collection),
                "resolved_scope": .string(key.resolvedScope),
                "canonical_task_ref": .string(key.canonicalTaskRef),
              ])
            }),
          ]
          if let nextCursor = ambiguity.nextCursor {
            obj["next_cursor"] = .string(nextCursor)
          }
          return HTTPResponse(status: 409, body: try JSONEncoder().encode(JSONValue.object(obj)))
        }
      case "/api/memory/work-items/dag":
        try require("GET")
        let (_, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        let access = await memoryAccess(using: backend, store: memory)
        let col = queryItems.first { $0.name == "collection" }?.value.flatMap { $0.isEmpty ? nil : $0 }
        if let col, access.locked.contains(col) {
          throw HTTPFailure(403, "Private memory collection is locked.")
        }
        let project = queryItems.first { $0.name == "project" }?.value.flatMap { $0.isEmpty ? nil : $0 }
        let focusRef = queryItems.first { $0.name == "focus_ref" }?.value.flatMap { $0.isEmpty ? nil : $0 }
        let maxDepth = queryItems.first { $0.name == "max_depth" }?.value.flatMap(Self.decimal) ?? 4
        let includeMemories = queryItems.first { $0.name == "include_memories" }?.value == "1"
        let cursor = queryItems.first { $0.name == "cursor" }?.value
        do {
          return try await .json(memory.workItemDAG(
            focusRef: focusRef,
            collection: col,
            project: project,
            allowedCollections: access.allowed,
            maxDepth: max(1, min(maxDepth, 16)),
            includeMemories: includeMemories,
            cursor: cursor
          ))
        } catch let ambiguity as WorkItemAmbiguityError {
          var obj: [String: JSONValue] = [
            "error": .string(ambiguity.localizedDescription),
            "task_ref": .string(ambiguity.taskRef),
            "incomplete": .bool(ambiguity.incomplete),
            "candidates": .array(ambiguity.candidates.map { key in
              .object([
                "collection": .string(key.collection),
                "resolved_scope": .string(key.resolvedScope),
                "canonical_task_ref": .string(key.canonicalTaskRef),
              ])
            }),
          ]
          if let nextCursor = ambiguity.nextCursor {
            obj["next_cursor"] = .string(nextCursor)
          }
          return HTTPResponse(status: 409, body: try JSONEncoder().encode(JSONValue.object(obj)))
        }
      case "/api/memory/item":
        try require("GET")
        let (_, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        guard let idStr = queryItems.first(where: { $0.name == "id" })?.value,
          let id = UUID(uuidString: idStr)
        else { throw HTTPFailure.badRequest("Expected valid memory id UUID.") }
        let access = await memoryAccess(using: backend, store: memory)
        let col = queryItems.first { $0.name == "collection" }?.value
        if let col, access.locked.contains(col) {
          throw HTTPFailure(403, "Private memory collection is locked.")
        }
        return try await .json(memory.getItem(id: id, collection: col, allowedCollections: access.allowed))
      case WebRoute.memoryCommunities:
        try require("GET")
        let (_, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        let access = await memoryAccess(using: backend, store: memory)
        let requestedCols = queryItems.first { $0.name == "collection" }?.value
          .flatMap { $0.isEmpty ? nil : [$0] }
        if let requestedCols, requestedCols.contains(where: access.locked.contains) {
          throw HTTPFailure(403, "Private memory collection is locked.")
        }
        let scopedCols = access.intersect(requestedCols)
        if let requestedCols, !requestedCols.isEmpty, scopedCols?.isEmpty == true {
          throw HTTPFailure(403, "Private memory collection is locked.")
        }
        let reports = (try? await memory.communities(collections: scopedCols)) ?? []
        return try .json(JSONValue.object([
          "communities": try JSONValue.from(reports),
          "total": .integer(Int64(reports.count)),
          "unlocked": .bool(access.unlocked),
        ]))
      case "/api/memory/graph":
        try require("GET")
        let (provider, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        let access = await memoryAccess(using: backend, store: memory)
        if let caps = provider?.capabilities, !caps.graph {
          return try .json(MemoryGraph(nodes: [], edges: [], totalMemories: 0))
        }
        let requestedCols = queryItems.first { $0.name == "collection" }?.value
          .flatMap { $0.isEmpty ? nil : [$0] }
        if let requestedCols, requestedCols.contains(where: access.locked.contains) {
          throw HTTPFailure(403, "Private memory collection is locked.")
        }
        let scopedCols = access.intersect(requestedCols)
        if let requestedCols, !requestedCols.isEmpty, scopedCols?.isEmpty == true {
          throw HTTPFailure(403, "Private memory collection is locked.")
        }
        let ns = queryItems.first { $0.name == "namespace" }?.value
        let q = queryItems.first { $0.name == "q" }?.value ?? ""
        let focus = queryItems.first { $0.name == "focus" }?.value.flatMap(UUID.init(uuidString:))
        let hops = queryItems.first { $0.name == "ego_hops" || $0.name == "hops" }?.value.flatMap(Self.decimal) ?? 1
        let sharedTags = queryItems.first { $0.name == "shared_tags" }?.value == "1"
        let clustersParam = queryItems.first { $0.name == "clusters" }?.value
        let includeClusters: Bool? = clustersParam.flatMap {
          $0 == "1" ? true : ($0 == "0" ? false : nil)
        }
        let limit = max(1, min(queryItems.first { $0.name == "limit" }?.value.flatMap(Self.decimal) ?? 80, 220))
        return try await .json(memory.graph(MemoryGraphRequest(
          collections: scopedCols, namespace: ns, query: q, focusID: focus,
          focusHops: hops, includeSharedTags: sharedTags, includeClusters: includeClusters,
          limit: limit
        )))
      case "/api/memory/store":
        try require("POST")
        let (provider, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        if let caps = provider?.capabilities, !caps.write {
          throw HTTPFailure(403, "Memory provider '\(provider?.id ?? "")' is read-only.")
        }
        guard let req = try? JSONDecoder().decode(MemoryCreateRequest.self, from: body)
        else { throw HTTPFailure.badRequest("Invalid memory store payload.") }
        let access = await memoryAccess(using: backend, store: memory)
        // PRE-02: require explicit, permitted collection (never default to allowed.first).
        guard let col = req.collection?.trimmingCharacters(in: .whitespacesAndNewlines),
          !col.isEmpty
        else {
          throw HTTPFailure.badRequest("An explicit memory collection is required.")
        }
        guard !access.locked.contains(col),
          access.allowed == nil || access.allowed!.contains(col),
          memory.configuredCollections.isEmpty || memory.configuredCollections.contains(col)
        else {
          throw HTTPFailure(403, "Memory collection '\(col)' is locked or not permitted.")
        }
        var adjusted = req
        adjusted.collection = col
        let created = try await memory.create(adjusted)
        await memory.invalidateCaches()
        return try .json(created)
      case "/api/docs/resolve":
        try require("GET")
        guard let ref = queryItems.first(where: { $0.name == "ref" })?.value,
          !ref.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw HTTPFailure.badRequest("Expected ref query parameter.") }
        _ = try DocumentMediaResolver.validateRef(ref)
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to resolve documents.")
        }
        return try await .json(backend.resolveDoc(ref: ref))
      case "/api/docs/open":
        try require("GET", "HEAD")
        guard let ref = queryItems.first(where: { $0.name == "ref" })?.value,
          !ref.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw HTTPFailure.badRequest("Expected ref query parameter.") }
        _ = try DocumentMediaResolver.validateRef(ref)
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to open documents.")
        }
        let thumb = queryItems.first(where: { $0.name == "thumb" })?.value == "1"
        let payload = try await backend.openDoc(ref: ref, thumb: thumb)
        return HTTPResponse(
          contentType: payload.contentType,
          body: payload.data,
          cacheControl: "private, max-age=300"
        )
      case "/api/memory/translate":
        try require("POST")
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to translate memory.")
        }
        guard let req = try? JSONDecoder().decode(MemoryTranslateRequest.self, from: body),
          !req.nodeId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw HTTPFailure.badRequest("Expected nodeId and lang ('ru' or 'en').") }
        let res = try await backend.translateMemory(
          nodeId: req.nodeId,
          lang: req.lang ?? "ru",
          title: req.title ?? "",
          content: req.content ?? ""
        )
        return try .json(res)
      case "/api/memory/revise":
        try require("POST")
        let (provider, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        if let caps = provider?.capabilities, !caps.write {
          throw HTTPFailure(403, "Memory provider '\(provider?.id ?? "")' is read-only.")
        }
        guard let update = try? JSONDecoder().decode(MemoryReviseRequest.self, from: body)
        else { throw HTTPFailure.badRequest("Invalid memory revision.") }
        let access = await memoryAccess(using: backend, store: memory)
        if let col = update.collection?.trimmingCharacters(in: .whitespacesAndNewlines), !col.isEmpty {
          guard !access.locked.contains(col),
            access.allowed == nil || access.allowed!.contains(col),
            memory.configuredCollections.isEmpty || memory.configuredCollections.contains(col)
          else {
            throw HTTPFailure(403, "Memory collection '\(col)' is locked or not permitted.")
          }
        }
        let revised = try await memory.reviseExtended(update, allowedCollections: access.allowed)
        await memory.invalidateCaches()
        return try .json(revised)
      case "/api/memory/link":
        try require("POST")
        let (provider, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        if let caps = provider?.capabilities, !caps.write {
          throw HTTPFailure(403, "Memory provider '\(provider?.id ?? "")' is read-only.")
        }
        guard let req = try? JSONDecoder().decode(MemoryLinkRequest.self, from: body)
        else { throw HTTPFailure.badRequest("Invalid memory link payload.") }
        let access = await memoryAccess(using: backend, store: memory)
        if let col = req.collection?.trimmingCharacters(in: .whitespacesAndNewlines), !col.isEmpty {
          guard !access.locked.contains(col),
            access.allowed == nil || access.allowed!.contains(col),
            memory.configuredCollections.isEmpty || memory.configuredCollections.contains(col)
          else {
            throw HTTPFailure(403, "Memory collection '\(col)' is locked or not permitted.")
          }
        }
        guard memory.supportsLinkAndRetract else {
          throw HTTPFailure(
            501,
            "Memory link mutations are disabled on read-only Qdrant until Artesian journal-backed CAS ships."
          )
        }
        let linked = try await memory.link(req, allowedCollections: access.allowed)
        await memory.invalidateCaches()
        return try .json(linked)
      case "/api/memory/retract":
        try require("POST")
        let (provider, memory) = try requireMemoryProvider(queryItems: queryItems, using: backend)
        if let caps = provider?.capabilities, !caps.write {
          throw HTTPFailure(403, "Memory provider '\(provider?.id ?? "")' is read-only.")
        }
        guard let req = try? JSONDecoder().decode(MemoryRetractRequest.self, from: body)
        else { throw HTTPFailure.badRequest("Invalid memory retract payload.") }
        let access = await memoryAccess(using: backend, store: memory)
        if let col = req.collection?.trimmingCharacters(in: .whitespacesAndNewlines), !col.isEmpty {
          guard !access.locked.contains(col),
            access.allowed == nil || access.allowed!.contains(col),
            memory.configuredCollections.isEmpty || memory.configuredCollections.contains(col)
          else {
            throw HTTPFailure(403, "Memory collection '\(col)' is locked or not permitted.")
          }
        }
        guard memory.supportsLinkAndRetract else {
          throw HTTPFailure(
            501,
            "Memory retract mutations are disabled on read-only Qdrant until Artesian journal-backed CAS ships."
          )
        }
        let retracted = try await memory.retract(
          id: req.id, collection: req.collection, allowedCollections: access.allowed
        )
        await memory.invalidateCaches()
        return try .json(retracted)
      case "/api/memory/unlock":
        try require("POST")
        guard let req = try? JSONDecoder().decode(MemoryUnlockRequest.self, from: body),
          !req.token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw HTTPFailure.badRequest("Unlock token is required.") }
        guard await backend.verifyMemoryUnlockToken(req.token),
          let key = await backend.memorySessionSigningKey()
        else { throw HTTPFailure(403, "Invalid unlock token.") }
        await backend.memoryStore?.invalidateCaches()
        let remember = req.remember ?? true
        let ttl = remember ? 31_536_000 : 86_400
        let exp = Int(Date().timeIntervalSince1970) + ttl
        let cookieVal = Self.signSessionCookie(exp: exp, key: key)
        let secureFlag = headers["x-forwarded-proto"]?.lowercased() == "https" ? "; Secure" : ""
        let maxAgePart = remember ? "; Max-Age=\(ttl)" : ""
        let setCookie = "\(ArisooConstants.memorySessionCookieName)=\(cookieVal); HttpOnly; SameSite=Strict; Path=/api\(maxAgePart)\(secureFlag)"
        var resp = try HTTPResponse.json(JSONValue.object([
          "unlocked": .bool(true),
          "remember": .bool(remember),
        ]))
        var cookies = [setCookie]
        if cookieValue(named: ArisooConstants.memoryLockedCookieName) != nil {
          cookies.append("\(ArisooConstants.memoryLockedCookieName)=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0")
        }
        resp.setCookies = cookies
        return resp
      case "/api/memory/lock":
        try require("POST")
        _ = try? await backend.updatePrivateSessionSettings(
          PrivateSessionSettings(keptOpenCollections: [], keepOpenEnabled: false)
        )
        await backend.memoryStore?.invalidateCaches()
        var resp = try HTTPResponse.json(JSONValue.object(["unlocked": .bool(false)]))
        resp.setCookies = [
          "\(ArisooConstants.memorySessionCookieName)=; HttpOnly; SameSite=Strict; Path=/api; Max-Age=0",
          "\(ArisooConstants.memorySessionCookieName)=; HttpOnly; SameSite=Strict; Path=/api/memory; Max-Age=0",
          "\(ArisooConstants.memoryLockedCookieName)=1; Path=/; HttpOnly; SameSite=Lax",
        ]
        return resp
      case WebRoute.hostServices:
        try require("GET")
        let kind = queryItems.first { $0.name == "kind" }?.value
        let contour = queryItems.first { $0.name == "contour" }?.value
        let st = queryItems.first { $0.name == "state" }?.value
        let homelabOnly = queryItems.first { $0.name == "homelab_only" }?.value == "1"
          || queryItems.first { $0.name == "homelab_only" }?.value == "true"
        let q = queryItems.first { $0.name == "q" }?.value ?? ""
        let refresh = queryItems.first { $0.name == "refresh" }?.value == "1"
        return try await .json(backend.hostServices(
          kind: kind, contour: contour, state: st, homelabOnly: homelabOnly, query: q, refresh: refresh
        ))
      case "/api/host/services/plist":
        try require("POST")
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to edit LaunchAgent plists.")
        }
        guard let req = try? JSONDecoder().decode(HostPlistUpsertRequest.self, from: body),
          !req.label.isEmpty, !req.plistXML.isEmpty
        else {
          throw HTTPFailure.badRequest("Expected {\"label\", \"plist_xml\", \"reload?\"}.")
        }
        return try await .json(backend.hostServiceUpsertPlist(
          label: req.label, plistXML: req.plistXML, reload: req.reload ?? true
        ))
      case WebRoute.hostPorts:
        try require("GET")
        let port = queryItems.first { $0.name == "port" }?.value.flatMap(Self.decimal)
        let proto = queryItems.first { $0.name == "proto" }?.value
        let st = queryItems.first { $0.name == "state" }?.value
        return try await .json(backend.hostPorts(port: port, proto: proto, state: st))
      case WebRoute.hostDrift:
        try require("GET")
        return try await .json(backend.hostDrift())
      case "/api/settings/private-session":
        if method == "GET" {
          guard await hasPrivateAccess(using: backend) else {
            throw HTTPFailure(403, "Private session is locked. Unlock to inspect private session settings.")
          }
          let priv = backend.privateMemoryCollections
          let settings = await backend.privateSessionSettings()
          let methodLabel: String
          if await hasValidUnlockCookie(using: backend) {
            methodLabel = "cookie"
          } else if isTrustedLocalLoopbackRequest {
            methodLabel = "loopback"
          } else {
            methodLabel = "default_open"
          }
          let kept = settings.keepOpenEnabled
            ? Set(settings.keptOpenCollections).intersection(priv)
            : Set<String>()
          let hint = await backend.memoryUnlockHint()
          var obj: [String: JSONValue] = [
            "unlocked": .bool(true),
            "unlock_method": .string(methodLabel),
            "private_collections": .array(priv.map(JSONValue.string)),
            "locked_collections": .array([]),
            "kept_open_collections": .array(Array(kept).sorted().map(JSONValue.string)),
            "keep_open_enabled": .bool(settings.keepOpenEnabled),
          ]
          if let hint { obj["unlock_hint"] = hint }
          var resp = try HTTPResponse.json(JSONValue.object(obj))
          resp.cacheControl = "no-store"
          return resp
        }
        try require("POST")
        guard let req = try? JSONDecoder().decode(PrivateSessionUpdateRequest.self, from: body) else {
          throw HTTPFailure.badRequest("Invalid private session payload.")
        }
        let hasExistingAuth = await hasPrivateAccess(using: backend)
        var tokenVerified = false
        if !hasExistingAuth {
          guard let token = req.token,
            !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            await backend.verifyMemoryUnlockToken(token)
          else {
            throw HTTPFailure(403, "Private session is locked. Provide a valid unlock token to update settings.")
          }
          tokenVerified = true
        }
        let desiredCols = req.keptOpenCollections ?? []
        let desiredEnabled = req.keepOpenEnabled ?? !desiredCols.isEmpty
        let updated = try await backend.updatePrivateSessionSettings(
          PrivateSessionSettings(
            keptOpenCollections: desiredCols,
            keepOpenEnabled: desiredEnabled
          )
        )
        let priv = backend.privateMemoryCollections
        let effectiveLocked = priv.filter { !updated.keepOpenEnabled || !updated.keptOpenCollections.contains($0) }
        let obj: [String: JSONValue] = [
          "ok": .bool(true),
          "unlocked": .bool(true),
          "private_collections": .array(priv.map(JSONValue.string)),
          "locked_collections": .array(effectiveLocked.map(JSONValue.string)),
          "kept_open_collections": .array(updated.keptOpenCollections.map(JSONValue.string)),
          "keep_open_enabled": .bool(updated.keepOpenEnabled),
        ]
        var resp = try HTTPResponse.json(JSONValue.object(obj))
        resp.cacheControl = "no-store"
        if tokenVerified, let key = await backend.memorySessionSigningKey() {
          let remember = req.remember ?? true
          let ttl = remember ? 31_536_000 : 86_400
          let exp = Int(Date().timeIntervalSince1970) + ttl
          let cookieVal = Self.signSessionCookie(exp: exp, key: key)
          let secureFlag = headers["x-forwarded-proto"]?.lowercased() == "https" ? "; Secure" : ""
          let maxAgePart = remember ? "; Max-Age=\(ttl)" : ""
          var cookies = [
            "\(ArisooConstants.memorySessionCookieName)=\(cookieVal); HttpOnly; SameSite=Strict; Path=/api\(maxAgePart)\(secureFlag)"
          ]
          if cookieValue(named: ArisooConstants.memoryLockedCookieName) != nil {
            cookies.append("\(ArisooConstants.memoryLockedCookieName)=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0")
          }
          resp.setCookies = cookies
        }
        return resp
      case "/api/sources":
        try require("GET")
        return try await .json(backend.listSources().map { source in
          JSONValue.object([
            "name": .string(source.name),
            "kind": .string(source.kind.rawValue),
            "readOnly": .bool(source.readOnly),
          ])
        })
      case "/api/jobs":
        try require("GET")
        if let jobID = queryItems.first(where: { $0.name == "id" })?.value,
          !jobID.isEmpty,
          !jobID.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        {
          return try await .json(backend.jobDetail(id: jobID))
        }
        return try await .json(backend.listJobs())
      case "/api/jobs/detail":
        try require("GET")
        guard let jobID = queryItems.first(where: { $0.name == "id" })?.value,
          !jobID.isEmpty,
          !jobID.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { throw HTTPFailure.badRequest("Expected job id query parameter.") }
        return try await .json(backend.jobDetail(id: jobID))
      case "/api/jobs/run-all":
        try require("POST")
        return try await .json(backend.triggerAllJobs())
      case "/api/runs":
        try require("GET")
        let limits = queryItems.filter { $0.name == "limit" }
        let limit: Int
        if let item = limits.first {
          guard limits.count == 1, let value = item.value, let number = Self.decimal(value),
            number > 0
          else { throw HTTPFailure.badRequest("limit must be a positive integer.") }
          limit = number
        } else {
          limit = 50
        }
        let jobID = queryItems.first { $0.name == "job" }?.value
        let status = queryItems.first { $0.name == "status" }?.value
        if jobID == nil && status == nil {
          return try await .json(backend.recentRuns(limit: limit))
        }
        return try await .json(backend.recentRuns(jobID: jobID, status: status, limit: limit))
      case "/api/models":
        try require("GET")
        let unlocked = await hasPrivateAccess(using: backend)
        return try await .json(backend.listModelsWithCatalog(allowTenantCatalogs: unlocked))
      case "/api/models/plan":
        try require("POST")
        let lines = try await backend.planModels()
        return try .json(JSONValue.object(["plan": .array(lines.map(JSONValue.string))]))
      case "/api/models/apply":
        try require("POST")
        let req = body.isEmpty ? ApplyModelsRequest()
          : (try? JSONDecoder().decode(ApplyModelsRequest.self, from: body)) ?? ApplyModelsRequest()
        return try await .json(
          backend.applyModels(only: req.only, startDS: req.startDS, endDS: req.endDS)
        )
      case "/api/models/propose":
        try require("POST")
        guard let req = try? JSONDecoder().decode(ProposeModelRequest.self, from: body),
          !req.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          !req.sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw HTTPFailure.badRequest("Expected model name, kind, and sql.") }
        return try await .json(
          backend.proposeModel(name: req.name, kind: req.kind ?? "view", sql: req.sql, doc: req.doc)
        )
      case "/api/audits":
        try require("GET")
        return try await .json(backend.listAudits())
      case "/api/audits/run":
        try require("POST")
        let unlocked = await hasPrivateAccess(using: backend)
        return try await .json(backend.runAudits(allowTenantCatalogs: unlocked))
      case "/api/lineage":
        try require("GET")
        return try await .json(backend.lineageGraph())
      case "/api/freshness":
        try require("GET")
        return try await .json(backend.freshness())
      case "/api/freshness/slas":
        if method == "GET" {
          return try await .json(backend.listFreshnessSLAs())
        }
        try require("POST")
        guard let req = try? JSONDecoder().decode(FreshnessSLAUpdateRequest.self, from: body)
        else { throw HTTPFailure.badRequest("Invalid freshness SLA payload.") }
        let source = req.source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
          throw HTTPFailure.badRequest("Freshness SLA source is required.")
        }
        let disabled = (req.disabled ?? false) || req.maxAgeMinutes == nil || (req.maxAgeMinutes ?? 0) <= 0
        let trimmedJob = req.job?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = req.note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = FreshnessSLARecord(
          source: source,
          job: trimmedJob.flatMap { $0.isEmpty ? nil : $0 },
          maxAgeMinutes: disabled ? 0 : (req.maxAgeMinutes ?? 0),
          slaDisabled: disabled,
          note: trimmedNote.flatMap { $0.isEmpty ? nil : $0 }
        )
        return try await .json(backend.upsertFreshnessSLA(record))
      case "/api/tenants":
        try require("GET")
        return try await .json(backend.listTenants())
      case "/api/sql/compile":
        try require("POST")
        let unlocked = await hasPrivateAccess(using: backend)
        guard let query = try? JSONDecoder().decode(SQLRequest.self, from: body),
          !query.sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw HTTPFailure.badRequest("Expected SQL string.") }
        if !unlocked, !Self.isAllowedLockedCatalog(query.catalog, sharedAlias: backend.sharedCatalogAlias) {
          throw HTTPFailure(403, "Private session is locked. Unlock to compile against tenant catalogs.")
        }
        return try .json(backend.compileSQL(query.sql, params: query.params ?? [:]))
      case "/api/sql/explain":
        try require("POST")
        let unlocked = await hasPrivateAccess(using: backend)
        guard let req = try? JSONDecoder().decode(ExplainRequest.self, from: body),
          !req.sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw HTTPFailure.badRequest("Expected SQL string.") }
        if !unlocked, !Self.isAllowedLockedCatalog(req.catalog, sharedAlias: backend.sharedCatalogAlias) {
          throw HTTPFailure(403, "Private session is locked. Unlock to explain against tenant catalogs.")
        }
        let compiled = try ArisooSQLCompiler.compile(req.sql, params: req.params ?? [:])
        var result = try await backend.explainSQL(
          compiled.sql, analyze: req.analyze ?? false, catalog: req.catalog,
          allowTenantCatalogs: unlocked
        )
        if case .object(var dict) = result, !compiled.usedFeatures.isEmpty {
          dict["compiledSql"] = .string(compiled.sql)
          result = .object(dict)
        }
        return try .json(result)
      case "/api/sql", "/api/sql/query":
        try require("POST")
        let unlocked = await hasPrivateAccess(using: backend)
        guard let query = try? JSONDecoder().decode(SQLRequest.self, from: body),
          !query.sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          (query.maxRows ?? 100) > 0
        else { throw HTTPFailure.badRequest("Expected SQL and a positive max_rows.") }
        if !unlocked, !Self.isAllowedLockedCatalog(query.catalog, sharedAlias: backend.sharedCatalogAlias) {
          throw HTTPFailure(403, "Private session is locked. Unlock to query tenant catalogs.")
        }
        let compiled = try ArisooSQLCompiler.compile(query.sql, params: query.params ?? [:])
        let table = try await backend.runReadOnlySQL(
          compiled.sql, maxRows: query.maxRows ?? 100, catalog: query.catalog,
          allowTenantCatalogs: unlocked
        )
        return try .json(SQLResult(
          table: table,
          compiledSql: compiled.usedFeatures.isEmpty ? nil : compiled.sql,
          catalog: query.catalog
        ))
      case "/api/ops/maintenance":
        try require("POST")
        let req = body.isEmpty ? MaintenanceRequest()
          : (try? JSONDecoder().decode(MaintenanceRequest.self, from: body)) ?? MaintenanceRequest()
        return try await .json(
          backend.runMaintenance(
            deleteThreshold: req.deleteThreshold ?? 0.25,
            expireDays: req.expireDays ?? 2
          )
        )
      case "/api/ops/vacuum":
        try require("POST")
        return try await .json(backend.runCatalogVacuum())
      case "/api/dags":
        try require("GET")
        return try await .json(backend.listDAGs())
      case "/api/xcom":
        if method == "GET" {
          let dagID = queryItems.first { $0.name == "dag" }?.value
          let runID = queryItems.first { $0.name == "run" }?.value
          let limit = queryItems.first { $0.name == "limit" }?.value.flatMap(Self.decimal) ?? 100
          return try await .json(backend.listXCom(dagID: dagID, runID: runID, limit: max(1, min(limit, 500))))
        }
        try require("POST")
        guard let req = try? JSONDecoder().decode(XComPushRequest.self, from: body),
          !req.dagID.isEmpty, !req.taskID.isEmpty, !req.key.isEmpty
        else { throw HTTPFailure.badRequest("Expected dagID, taskID, key, and value.") }
        let entry = XComEntry(
          dagID: req.dagID,
          runID: req.runID ?? "manual",
          taskID: req.taskID,
          key: req.key,
          value: req.value
        )
        try await backend.pushXCom(entry)
        return try .json(entry)
      case "/api/xcom/delete":
        try require("POST")
        guard let req = try? JSONDecoder().decode(XComDeleteRequest.self, from: body) else {
          throw HTTPFailure.badRequest("Expected dagID, runID, taskID, and key.")
        }
        try await backend.deleteXCom(dagID: req.dagID, runID: req.runID, taskID: req.taskID, key: req.key)
        return try .json(JSONValue.object(["ok": .bool(true)]))
      case "/api/variables":
        if method == "GET" {
          return try await .json(backend.listVariables())
        }
        try require("POST")
        guard let req = try? JSONDecoder().decode(VariableSetRequest.self, from: body),
          !req.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw HTTPFailure.badRequest("Expected variable key and value.") }
        try await backend.setVariable(key: req.key, value: req.value, description: req.description)
        return try .json(JSONValue.object(["ok": .bool(true), "key": .string(req.key)]))
      case "/api/variables/delete":
        try require("POST")
        guard let req = try? JSONDecoder().decode(KeyRequest.self, from: body), !req.key.isEmpty else {
          throw HTTPFailure.badRequest("Expected key.")
        }
        try await backend.deleteVariable(key: req.key)
        return try .json(JSONValue.object(["ok": .bool(true)]))
      case "/api/secrets/namespaces":
        try require("GET")
        let namespaces = await backend.secretNamespaces()
        let hint = await backend.memoryUnlockHint()
        var obj: [String: JSONValue] = [
          "namespaces": .array(namespaces.map(JSONValue.string)),
        ]
        if let hint { obj["unlock_hint"] = hint }
        return try .json(JSONValue.object(obj))
      case "/api/secrets/reveal":
        try require("POST")
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to reveal secrets.")
        }
        guard let req = try? JSONDecoder().decode(SecretRevealRequest.self, from: body),
          !req.name.isEmpty
        else { throw HTTPFailure.badRequest("Expected secret name.") }
        let defaultNS = await backend.secretNamespaces().first ?? SecretNamespaceSpec.defaultArisoo.id
        let ns = req.namespace ?? defaultNS
        let value = try await backend.revealSecret(name: req.name, namespace: ns)
        var resp = try HTTPResponse.json(JSONValue.object([
          "name": .string(req.name),
          "namespace": .string(ns),
          "value": .string(value),
        ]))
        resp.cacheControl = "no-store"
        return resp
      case "/api/secrets":
        if method == "GET" {
          guard await hasPrivateAccess(using: backend) else {
            throw HTTPFailure(403, "Private session is locked. Unlock to list secrets.")
          }
          return try await .json(backend.listSecrets())
        }
        try require("POST")
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to modify secrets.")
        }
        guard let req = try? JSONDecoder().decode(SecretSetRequest.self, from: body),
          !req.name.isEmpty, !req.value.isEmpty
        else { throw HTTPFailure.badRequest("Expected secret name and value.") }
        let defaultNS = await backend.secretNamespaces().first ?? SecretNamespaceSpec.defaultArisoo.id
        let ns = req.namespace ?? defaultNS
        try await backend.setSecret(name: req.name, value: req.value, namespace: ns)
        return try .json(JSONValue.object(["ok": .bool(true), "name": .string(req.name), "namespace": .string(ns)]))
      case "/api/secrets/delete":
        try require("POST")
        guard await hasPrivateAccess(using: backend) else {
          throw HTTPFailure(403, "Private session is locked. Unlock to delete secrets.")
        }
        guard let req = try? JSONDecoder().decode(SecretDeleteRequest.self, from: body), !req.name.isEmpty else {
          throw HTTPFailure.badRequest("Expected secret name.")
        }
        let defaultNS = await backend.secretNamespaces().first ?? SecretNamespaceSpec.defaultArisoo.id
        try await backend.deleteSecret(name: req.name, namespace: req.namespace ?? defaultNS)
        return try .json(JSONValue.object(["ok": .bool(true)]))
      default:
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        if segments.count == 5, segments[1] == "api", segments[2] == "memory", segments[3] == "work-items" {
          let rawKey = String(segments[4])
          guard let decodedKey = rawKey.removingPercentEncoding, !decodedKey.isEmpty,
            !decodedKey.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
          else {
            throw HTTPFailure.badRequest("Invalid work item key.")
          }
          if method == "PATCH" {
            guard await hasPrivateAccess(using: backend) else {
              throw HTTPFailure(403, "Private session is locked. Unlock to update work item status.")
            }
            guard let req = try? JSONDecoder().decode(WorkItemStatusPatchRequest.self, from: body),
              !req.status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
              throw HTTPFailure.badRequest("Expected {\"status\": \"todo|doing|blocked|done\"}.")
            }
            return try await .json(backend.setWorkItemStatus(taskKey: decodedKey, status: req.status))
          }
          try require("GET")
          guard let memory = backend.memoryStore else {
            throw HTTPFailure.badRequest("Memory is unavailable for this control plane.")
          }
          let access = await memoryAccess(using: backend, store: memory)
          let col = queryItems.first { $0.name == "collection" }?.value.flatMap { $0.isEmpty ? nil : $0 }
          if let col, access.locked.contains(col) {
            throw HTTPFailure(403, "Private memory collection is locked.")
          }
          let project = queryItems.first { $0.name == "project" }?.value.flatMap { $0.isEmpty ? nil : $0 }
          var detail = try await memory.workItemDetail(
            taskRef: decodedKey,
            collection: col,
            project: project,
            allowedCollections: access.allowed,
            includeLegacy: true,
            cursor: nil
          )
          let overrides = await backend.workItemOverrides()
          if let ov = overrides[detail.key.canonicalTaskRef] ?? overrides[detail.key.compositeID] {
            detail.status = ov
          }
          return try .json(detail)
        }
        if segments.count >= 4, segments[1] == "api", segments[2] == "host", segments[3] == "services" {
          if segments.count == 5, let rawID = segments[4].removingPercentEncoding, !rawID.isEmpty, rawID != "plist" {
            try require("GET")
            return try await .json(backend.hostServiceDetail(id: rawID))
          }
          if segments.count == 6, let rawID = segments[4].removingPercentEncoding, !rawID.isEmpty {
            let sub = String(segments[5])
            if sub == "logs" {
              try require("GET")
              let stream = queryItems.first { $0.name == "stream" }?.value ?? "both"
              let lines = max(1, min(queryItems.first { $0.name == "lines" }?.value.flatMap(Self.decimal) ?? 200, 1_000))
              return try await .json(backend.hostServiceLogs(id: rawID, stream: stream, lines: lines))
            }
            if sub == "action" {
              try require("POST")
              guard await hasPrivateAccess(using: backend) else {
                throw HTTPFailure(403, "Private session is locked. Unlock to control host services.")
              }
              guard let req = try? JSONDecoder().decode(HostServiceActionRequest.self, from: body),
                !req.action.isEmpty
              else {
                throw HTTPFailure.badRequest("Expected {\"action\": \"start|stop|restart|enable|disable|kickstart\"}.")
              }
              return try await .json(backend.hostServiceAction(
                id: rawID, action: req.action, confirmProtected: req.confirmProtected ?? false
              ))
            }
          }
        }
        if segments.count >= 5, segments[1] == "api", segments[2] == "connectors" {
          return try await handleConnectorRoute(segments: segments, queryItems: queryItems, using: backend)
        }
        if segments.count == 5, segments[1] == "api", segments[2] == "runs", segments[4] == "logs",
          let runID = segments[3].removingPercentEncoding, !runID.isEmpty,
          !runID.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        {
          try require("GET")
          guard let logs = try await backend.runLogs(runID: runID) else {
            throw HTTPFailure(404, "Run not found.")
          }
          return try .json(logs)
        }
        if method == "GET", segments.count >= 4, segments[1] == "api", segments[2] == "jobs" {
          var decodedParts = segments[3...].compactMap { $0.removingPercentEncoding }
          guard decodedParts.count == segments.count - 3 else {
            throw HTTPFailure.badRequest("Invalid job identifier.")
          }
          if decodedParts.count >= 2, decodedParts.last == "detail" {
            decodedParts.removeLast()
          }
          // Handle percent-encoded slash inside the ID segment (`riot%2Fsync/detail` -> `riot/sync`).
          let joined = decodedParts.joined(separator: "/")
          guard !joined.isEmpty,
            !joined.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
          else { throw HTTPFailure.badRequest("Invalid job identifier.") }
          return try await .json(backend.jobDetail(id: joined))
        }
        guard segments.count >= 5, segments[1] == "api", segments[2] == "jobs",
          let action = segments.last
        else { throw HTTPFailure(404, "Route not found.") }
        let idParts = segments[3..<(segments.count - 1)].compactMap { $0.removingPercentEncoding }
        let id = idParts.joined(separator: "/")
        guard idParts.count == segments.count - 4, !id.isEmpty,
          !id.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { throw HTTPFailure(400, "Invalid job identifier.") }
        try require("POST")
        switch action {
        case "trigger":
          let req = body.isEmpty ? TriggerRequest()
            : (try? JSONDecoder().decode(TriggerRequest.self, from: body)) ?? TriggerRequest()
          let run = try await backend.triggerJobAsync(id: id, params: req.params ?? [:])
          return try .json(TriggerJobResponse(run: run))
        case "toggle":
          guard let req = try? JSONDecoder().decode(ToggleRequest.self, from: body) else {
            throw HTTPFailure.badRequest("Expected {\"enabled\": true|false}.")
          }
          return try await .json(backend.toggleJob(id: id, enabled: req.enabled))
        default:
          throw HTTPFailure(404, "Route not found.")
        }
      }
    } catch let failure as HTTPFailure {
      return failure.response
    } catch let conflict as ConnectorConflictError {
      if var resp = try? HTTPResponse.json(
        JSONValue.object(["error": .string(conflict.message), "code": .string(conflict.code)])
      ) {
        resp.status = 409
        return resp
      }
      return HTTPFailure(409, conflict.message).response
    } catch let error as ArisooError {
      switch error {
      case .invalidData, .invalidSQL, .invalidConfig:
        return HTTPFailure.badRequest(error.localizedDescription).response
      case .securityViolation, .tenantViolation:
        return HTTPFailure(403, error.localizedDescription).response
      case .notFound:
        return HTTPFailure(404, error.localizedDescription).response
      default:
        return HTTPFailure(500, error.localizedDescription).response
      }
    } catch {
      return HTTPFailure(500, error.localizedDescription).response
    }
  }

  private static func safeConnectorSegment(_ raw: Substring) throws -> String {
    guard let decoded = raw.removingPercentEncoding,
      !decoded.isEmpty,
      decoded.count <= 128,
      !decoded.contains("/"),
      !decoded.contains("\\"),
      !decoded.contains(".."),
      !decoded.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    else {
      throw HTTPFailure.badRequest("Invalid connector path identifier.")
    }
    return decoded
  }

  private func parseJSONBody() throws -> JSONValue {
    guard !body.isEmpty, let parsed = try? JSONValue.parse(data: body) else {
      throw HTTPFailure.badRequest("Expected valid JSON request body.")
    }
    return parsed
  }

  private func handleConnectorRoute(
    segments: [Substring],
    queryItems: [URLQueryItem],
    using backend: any ArisooWebBackend
  ) async throws -> HTTPResponse {
    guard await hasPrivateAccess(using: backend) else {
      throw HTTPFailure(403, "Private session is locked. Unlock to access connectors.")
    }
    let connectorID = try Self.safeConnectorSegment(segments[3])
    let resource = segments[4]

    if segments.count == 5 {
      switch resource {
      case "overview":
        try require("GET")
        return try await .json(backend.connectorOverview(id: connectorID))
      case "agents":
        try require("GET")
        return try await .json(backend.connectorAgents(id: connectorID))
      case "routines":
        if method == "GET" {
          let agentID = queryItems.first { $0.name == "agent_id" }?.value
          return try await .json(backend.connectorRoutines(id: connectorID, agentID: agentID))
        }
        try require("POST")
        return try await .json(backend.connectorCreateRoutine(id: connectorID, body: parseJSONBody()))
      case "runs":
        try require("GET")
        let routineID = queryItems.first { $0.name == "routine_id" }?.value
        let agentID = queryItems.first { $0.name == "agent_id" }?.value
        let limit = max(1, min(queryItems.first { $0.name == "limit" }?.value.flatMap(Self.decimal) ?? 100, 500))
        return try await .json(backend.connectorRuns(id: connectorID, routineID: routineID, agentID: agentID, limit: limit))
      case "mcp":
        try require("GET")
        return try await .json(backend.connectorMCP(id: connectorID))
      case "catalog":
        try require("GET")
        return try await .json(backend.connectorCatalog(id: connectorID))
      case "usage":
        try require("GET")
        let days = max(1, min(queryItems.first { $0.name == "days" }?.value.flatMap(Self.decimal) ?? 30, 365))
        return try await .json(backend.connectorUsage(id: connectorID, days: days))
      case "threads":
        try require("GET")
        let agentID = queryItems.first { $0.name == "agent_id" }?.value
        let limit = max(1, min(queryItems.first { $0.name == "limit" }?.value.flatMap(Self.decimal) ?? 50, 200))
        return try await .json(backend.connectorThreads(id: connectorID, agentID: agentID, limit: limit))
      case "webhooks":
        try require("GET")
        let limit = max(1, min(queryItems.first { $0.name == "limit" }?.value.flatMap(Self.decimal) ?? 50, 200))
        return try await .json(backend.connectorWebhooks(id: connectorID, limit: limit))
      default:
        throw HTTPFailure(404, "Route not found.")
      }
    }

    if segments.count == 6, resource == "threads" {
      try require("GET")
      let tid = try Self.safeConnectorSegment(segments[5])
      let limit = max(1, min(queryItems.first { $0.name == "limit" }?.value.flatMap(Self.decimal) ?? 80, 200))
      return try await .json(backend.connectorThreadTranscript(id: connectorID, threadID: tid, limit: limit))
    }

    if segments.count == 6, resource == "runs" {
      try require("GET")
      let runID = try Self.safeConnectorSegment(segments[5])
      return try await .json(backend.connectorRunDetail(id: connectorID, runID: runID))
    }

    if segments.count == 6, resource == "routines" {
      try require("POST")
      let rid = try Self.safeConnectorSegment(segments[5])
      return try await .json(backend.connectorUpdateRoutine(id: connectorID, routineID: rid, body: parseJSONBody()))
    }

    if segments.count == 7, resource == "mcp-servers" {
      try require("POST")
      let sid = try Self.safeConnectorSegment(segments[5])
      switch segments[6] {
      case "access":
        return try await .json(backend.connectorUpdateMCPAccess(id: connectorID, serverID: sid, body: parseJSONBody()))
      case "test":
        let payload = body.isEmpty ? JSONValue.object([:]) : try parseJSONBody()
        return try await .json(backend.connectorTestMCPServer(id: connectorID, serverID: sid, body: payload))
      default:
        throw HTTPFailure(404, "Route not found.")
      }
    }

    if segments.count == 7, resource == "routines", segments[6] == "trigger" {
      try require("POST")
      let rid = try Self.safeConnectorSegment(segments[5])
      let payload = body.isEmpty ? JSONValue.object([:]) : try parseJSONBody()
      return try await .json(backend.connectorTriggerRoutine(id: connectorID, routineID: rid, body: payload))
    }

    if segments.count == 7, resource == "routines", segments[6] == "delete" {
      try require("POST")
      let rid = try Self.safeConnectorSegment(segments[5])
      let json = try parseJSONBody()
      guard let aid = json.objectValue?["agentID"]?.stringValue ?? json.objectValue?["agent_id"]?.stringValue,
        !aid.isEmpty
      else {
        throw HTTPFailure.badRequest("Expected 'agentID' in request body.")
      }
      return try await .json(backend.connectorDeleteRoutine(id: connectorID, routineID: rid, agentID: aid))
    }

    if segments.count >= 7, resource == "agents" {
      let aid = try Self.safeConnectorSegment(segments[5])
      let action = segments[6]
      if segments.count == 7 {
        switch action {
        case "settings":
          try require("POST")
          return try await .json(backend.connectorUpdateAgentSettings(id: connectorID, agentID: aid, body: parseJSONBody()))
        case "profile":
          try require("POST")
          return try await .json(backend.connectorUpdateAgentProfile(id: connectorID, agentID: aid, body: parseJSONBody()))
        case "instructions":
          if method == "GET" {
            return try await .json(backend.connectorGetAgentInstructions(id: connectorID, agentID: aid))
          }
          try require("POST")
          let json = try parseJSONBody()
          guard let text = json.objectValue?["text"]?.stringValue else {
            throw HTTPFailure.badRequest("Expected 'text' in request body.")
          }
          return try await .json(backend.connectorSetAgentInstructions(id: connectorID, agentID: aid, text: text))
        case "messages":
          try require("POST")
          return try await .json(backend.connectorSendAgentMessage(id: connectorID, agentID: aid, body: parseJSONBody()))
        case "pending":
          try require("GET")
          return try await .json(backend.connectorGetPending(id: connectorID, agentID: aid))
        case "agents":
          try require("POST")
          return try await .json(backend.connectorCreateAgent(id: connectorID, parentAgentID: aid, body: parseJSONBody()))
        default:
          throw HTTPFailure(404, "Route not found.")
        }
      }
      if segments.count == 8 {
        if action == "deliveries" {
          try require("GET")
          let did = try Self.safeConnectorSegment(segments[7])
          return try await .json(backend.connectorGetDelivery(id: connectorID, agentID: aid, deliveryID: did))
        }
        if action == "prompts" {
          try require("POST")
          let rid = try Self.safeConnectorSegment(segments[7])
          let json = try parseJSONBody()
          var answers: [String: [String]] = [:]
          if let rawAnswers = json.objectValue?["answers"]?.objectValue {
            for (k, v) in rawAnswers {
              if let arr = v.arrayValue {
                answers[k] = arr.compactMap(\.stringValue)
              } else if let s = v.stringValue {
                answers[k] = [s]
              }
            }
          }
          return try await .json(backend.connectorAnswerPrompt(
            id: connectorID, agentID: aid, requestID: rid, answers: answers
          ))
        }
        if action == "approvals" {
          try require("POST")
          let rid = try Self.safeConnectorSegment(segments[7])
          let json = try parseJSONBody()
          guard let decision = json.objectValue?["decision"]?.stringValue,
            !decision.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          else {
            throw HTTPFailure.badRequest("Expected 'decision' in request body.")
          }
          return try await .json(backend.connectorAnswerApproval(
            id: connectorID, agentID: aid, requestID: rid, decision: decision
          ))
        }
        if action == "context", segments[7] == "clear" {
          try require("POST")
          return try await .json(backend.connectorClearAgentContext(id: connectorID, agentID: aid))
        }
      }
    }

    throw HTTPFailure(404, "Route not found.")
  }

  private func resolveMemoryProvider(
    queryItems: [URLQueryItem],
    using backend: any ArisooWebBackend
  ) -> (any MemoryProvider)? {
    let rawID = queryItems.first { $0.name == "provider" }?.value?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if let registry = backend.memoryProviderRegistry {
      return registry.resolve(id: rawID)
    }
    return nil
  }

  private func requireMemoryProvider(
    queryItems: [URLQueryItem],
    using backend: any ArisooWebBackend
  ) throws -> (provider: (any MemoryProvider)?, store: any MemoryStoreProvider) {
    let rawID = queryItems.first { $0.name == "provider" }?.value?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if let registry = backend.memoryProviderRegistry {
      if let provider = registry.resolve(id: rawID) {
        return (provider, provider.store)
      }
      if let rawID, !rawID.isEmpty {
        throw HTTPFailure(404, "Memory provider '\(rawID)' not found.")
      }
    }
    guard let memory = backend.memoryStore else {
      throw HTTPFailure.badRequest("Memory is unavailable for this control plane.")
    }
    return (nil, memory)
  }

  func serveMemoryStream(
    to descriptor: Int32,
    using backend: any ArisooWebBackend,
    config: MemoryStreamConfig,
    isStopping: @escaping @Sendable () -> Bool
  ) async {
    let queryItems = URLComponents(string: target)?.queryItems ?? []
    guard method == "GET" else {
      HTTPFailure(405, "Method not allowed.", allow: "GET").response.write(to: descriptor)
      return
    }
    let resolvedProvider = resolveMemoryProvider(queryItems: queryItems, using: backend)
    guard let memory = resolvedProvider?.store ?? backend.memoryStore else {
      HTTPFailure.badRequest("Memory is unavailable for this control plane.").response.write(to: descriptor)
      return
    }
    let access = await memoryAccess(using: backend, store: memory)
    let requestedCols = queryItems.first { $0.name == "collection" }?.value
      .flatMap { $0.isEmpty ? nil : [$0] }
    if let requestedCols, requestedCols.contains(where: access.locked.contains) {
      HTTPFailure(403, "Private memory collection is locked.").response.write(to: descriptor)
      return
    }
    let scopedCols = access.intersect(requestedCols)
    if let requestedCols, !requestedCols.isEmpty, scopedCols?.isEmpty == true {
      HTTPFailure(403, "Private memory collection is locked.").response.write(to: descriptor)
      return
    }

    var sendTimeout = timeval(tv_sec: 10, tv_usec: 0)
    _ = setsockopt(
      descriptor, SOL_SOCKET, SO_SNDTIMEO, &sendTimeout, socklen_t(MemoryLayout<timeval>.size)
    )

    let headers = "HTTP/1.1 200 OK\r\n"
      + "Content-Type: text/event-stream; charset=utf-8\r\n"
      + "Cache-Control: no-cache\r\n"
      + "Connection: keep-alive\r\n"
      + "X-Accel-Buffering: no\r\n"
      + "X-Content-Type-Options: nosniff\r\n\r\n"
      + "retry: 4000\n: connected\n\n"
    // Flush headers + retry + comment in a single send BEFORE awaiting Qdrant snapshot so
    // WebKit/Safari and Caddy HTTP/2 transition EventSource to OPEN ("• Live") in <50ms.
    guard Self.sendAll(Data(headers.utf8), to: descriptor) else { return }

    let telemetryDir = backend.artesianTelemetryDirectory
    let encoder = JSONEncoder()
    let iso = ISO8601DateFormatter()
    var lastFingerprint: String?
    var lastSent = ContinuousClock.now
    var emitted = 0

    func sendSnapshot() async -> Bool {
      let counts = (try? await memory.streamCollectionCounts(collections: scopedCols)) ?? [:]
      let meta = ArtesianTelemetryReader.fileMetadata(in: telemetryDir)
      let fp = MemoryStreamFingerprint.compute(
        collections: counts,
        tokenSavingsMtime: meta.tokenSavingsMtime,
        tokenSavingsSize: meta.tokenSavingsSize,
        evictionMtime: meta.evictionMtime,
        evictionSize: meta.evictionSize
      )
      guard MemoryStreamFingerprint.hasChanged(previous: lastFingerprint, current: fp) else {
        return true
      }
      lastFingerprint = fp
      let payload = MemoryStreamEvent(
        fingerprint: fp,
        collections: counts,
        telemetryMtime: meta.latestMtime,
        ts: iso.string(from: .now)
      )
      guard let jsonData = try? encoder.encode(payload) else { return true }
      var frame = Data("event: memory_update\ndata: ".utf8)
      frame.append(jsonData)
      frame.append(Data("\n\n".utf8))
      guard Self.sendAll(frame, to: descriptor) else { return false }
      lastSent = .now
      emitted += 1
      return true
    }

    guard await sendSnapshot() else { return }
    if let maxEvents = config.maxEvents, emitted >= maxEvents { return }

    while !Task.isCancelled && !isStopping() {
      let pollDeadline = ContinuousClock.now + config.pollInterval
      while ContinuousClock.now < pollDeadline {
        if Task.isCancelled || isStopping() || Self.isSocketClosed(descriptor) { return }
        let remaining = pollDeadline - ContinuousClock.now
        let step = min(remaining, .milliseconds(250))
        if step > .zero {
          do { try await Task.sleep(for: step) } catch { return }
        }
      }
      if Task.isCancelled || isStopping() || Self.isSocketClosed(descriptor) { return }
      guard await sendSnapshot() else { return }
      if let maxEvents = config.maxEvents, emitted >= maxEvents { return }

      if ContinuousClock.now - lastSent >= config.keepaliveInterval {
        guard Self.sendAll(Data(": keepalive\n\n".utf8), to: descriptor) else { return }
        lastSent = .now
      }
    }
  }

  private static func sendAll(_ bytes: Data, to descriptor: Int32) -> Bool {
    bytes.withUnsafeBytes { buffer in
      guard let base = buffer.baseAddress else { return true }
      var sent = 0
      while sent < buffer.count {
        let count = Darwin.send(descriptor, base + sent, buffer.count - sent, 0)
        if count > 0 {
          sent += count
        } else if count < 0 && errno == EINTR {
          continue
        } else {
          return false
        }
      }
      return true
    }
  }

  private static func isSocketClosed(_ descriptor: Int32) -> Bool {
    var pfd = pollfd(fd: descriptor, events: Int16(POLLIN | POLLERR | POLLHUP | POLLNVAL), revents: 0)
    let ready = Darwin.poll(&pfd, 1, 0)
    if ready < 0 { return errno != EINTR }
    if ready == 0 { return false }
    if (pfd.revents & Int16(POLLERR | POLLHUP | POLLNVAL)) != 0 { return true }
    if (pfd.revents & Int16(POLLIN)) != 0 {
      var byte: UInt8 = 0
      let peeked = Darwin.recv(descriptor, &byte, 1, MSG_PEEK | MSG_DONTWAIT)
      if peeked == 0 { return true }
      if peeked < 0 && errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR { return true }
    }
    return false
  }

  private struct MemoryAccess {
    let unlocked: Bool
    let allowed: [String]?
    let locked: [String]

    func intersect(_ requested: [String]?) -> [String]? {
      let req = requested?.filter { !locked.contains($0) }
      guard let allowed else { return req }
      guard let req, !req.isEmpty else { return allowed }
      return req.filter { allowed.contains($0) }
    }
  }

  private var isTrustedLocalLoopbackRequest: Bool {
    guard isLoopbackPeer else { return false }
    // Any reverse-proxy header disqualifies implicit local loopback trust.
    let proxyHeaders = [
      "x-forwarded-for", "forwarded", "x-real-ip", "x-forwarded-host", "x-forwarded-proto",
    ]
    if proxyHeaders.contains(where: { headers[$0] != nil }) { return false }
    guard let host = headers["host"]?.lowercased(), !host.isEmpty else { return false }
    let portStart = host.first == "["
      ? host.firstIndex(of: "]").map { host.index(after: $0) }
      : host.firstIndex(of: ":")
    let hostname = String(host[..<(portStart ?? host.endIndex)])
    guard ["localhost", "127.0.0.1", "[::1]"].contains(hostname) else { return false }
    if let origin = headers["origin"]?.lowercased(),
      origin != "http://\(host)" && origin != "https://\(host)"
    {
      return false
    }
    if let fetchSite = headers["sec-fetch-site"]?.lowercased(),
      !["same-origin", "same-site", "none"].contains(fetchSite)
    {
      return false
    }
    return true
  }

  private static func isAllowedLockedCatalog(_ requested: String?, sharedAlias: String) -> Bool {
    guard let trimmed = requested?.trimmingCharacters(in: .whitespacesAndNewlines),
      !trimmed.isEmpty
    else { return true }
    let lower = trimmed.lowercased()
    return lower == "shared" || lower == sharedAlias.lowercased()
  }

  private var isLoopbackOrAllowedHostRequest: Bool {
    guard let host = headers["host"], !host.isEmpty else { return false }
    guard Self.isAllowedHost(host, allowedHosts: allowedHosts) else { return false }
    if let fetchSite = headers["sec-fetch-site"]?.lowercased(),
      !["same-origin", "same-site", "none"].contains(fetchSite)
    {
      return false
    }
    return true
  }

  private func hasValidUnlockCookie(using backend: any ArisooWebBackend) async -> Bool {
    guard let cookie = cookieValue(named: ArisooConstants.memorySessionCookieName),
      let key = await backend.memorySessionSigningKey(),
      Self.verifySessionCookie(cookie, key: key)
    else { return false }
    return true
  }

  private func hasPrivateAccess(using backend: any ArisooWebBackend) async -> Bool {
    if cookieValue(named: ArisooConstants.memoryLockedCookieName) == "1" {
      return false
    }
    if await hasValidUnlockCookie(using: backend) {
      return true
    }
    if isTrustedLocalLoopbackRequest {
      return true
    }
    if backend.privateSessionDefaultOpen, isLoopbackOrAllowedHostRequest {
      return true
    }
    return false
  }

  private func memoryAccess(
    using backend: any ArisooWebBackend, store: any MemoryStoreProvider
  ) async -> MemoryAccess {
    let priv = backend.privateMemoryCollections
    guard !priv.isEmpty else {
      return MemoryAccess(unlocked: true, allowed: nil, locked: [])
    }
    if await hasPrivateAccess(using: backend) {
      return MemoryAccess(unlocked: true, allowed: nil, locked: [])
    }
    let settings = await backend.privateSessionSettings()
    let keptOpen: Set<String> = settings.keepOpenEnabled
      ? Set(settings.keptOpenCollections).intersection(priv)
      : []
    let effectiveLocked = priv.filter { !keptOpen.contains($0) }
    let all = store.configuredCollections
    // PRE-02: fail closed (empty allowlist) if no collections are configured.
    if effectiveLocked.isEmpty {
      return MemoryAccess(unlocked: true, allowed: all.isEmpty ? nil : all, locked: [])
    }
    let allowed = all.isEmpty ? [] : all.filter { !effectiveLocked.contains($0) }
    return MemoryAccess(unlocked: false, allowed: allowed, locked: effectiveLocked)
  }

  private func cookieValue(named name: String) -> String? {
    guard let raw = headers["cookie"] else { return nil }
    for part in raw.split(separator: ";") {
      let kv = part.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1)
      if kv.count == 2, kv[0] == name { return String(kv[1]) }
    }
    return nil
  }

  private static func signSessionCookie(exp: Int, key: Data) -> String {
    let payload = String(exp)
    let mac = HMAC<SHA256>.authenticationCode(
      for: Data(payload.utf8), using: SymmetricKey(data: key)
    )
    let sig = Data(mac).map { String(format: "%02x", $0) }.joined()
    return "\(payload).\(sig)"
  }

  private static func verifySessionCookie(_ cookie: String, key: Data) -> Bool {
    let parts = cookie.split(separator: ".", maxSplits: 1)
    guard parts.count == 2, let exp = Int(parts[0]),
      exp > Int(Date().timeIntervalSince1970)
    else { return false }
    let expected = signSessionCookie(exp: exp, key: key)
    let a = Array(cookie.utf8)
    let b = Array(expected.utf8)
    guard a.count == b.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<a.count { diff |= a[i] ^ b[i] }
    return diff == 0
  }

  private func require(_ allowed: String...) throws {
    guard allowed.contains(method) else {
      throw HTTPFailure(405, "Method not allowed.", allow: allowed.joined(separator: ", "))
    }
  }
}

private struct MemoryTranslateRequest: Decodable {
  let nodeId: String
  let lang: String?
  let title: String?
  let content: String?
}

private struct DryRunRequest: Decodable {
  let dryRun: Bool?
}

private struct WorkItemStatusPatchRequest: Decodable {
  let status: String
}

private struct WorkItemExportRequest: Decodable {
  let collection: String?
  let project: String?
  let namespace: String?
  let provider: String?
  let state: String?
  let title: String?
  let writeToDisk: Bool?
  let includeSessions: Bool?
}

private struct MemoryUnlockRequest: Decodable {
  let token: String
  let remember: Bool?
}

private struct PluginPinRequest: Decodable {
  let id: String
  let pinned: Bool
}

private struct MemoryRetractRequest: Decodable {
  let id: UUID
  let collection: String?
}

private struct PrivateSessionUpdateRequest: Decodable {
  let keptOpenCollections: [String]?
  let keepOpenEnabled: Bool?
  let token: String?
  let remember: Bool?

  enum CodingKeys: String, CodingKey {
    case keptOpenCollections = "kept_open_collections"
    case keepOpenEnabled = "keep_open_enabled"
    case token
    case remember
  }
}

private struct MemoryPageEnvelope: Encodable {
  let items: [MemoryEntry]
  let total: Int
  let hasMore: Bool
  let collections: [String]
  let unlocked: Bool
  let lockedCollections: [String]
}

private struct MemoryFacetsEnvelope: Encodable {
  let total: Int
  let collections: [MemoryFacetBucket]
  let namespaces: [MemoryFacetBucket]
  let tags: [MemoryFacetBucket]
  let record_kinds: [MemoryFacetBucket]
  let states: [MemoryFacetBucket]
  let unlocked: Bool
  let lockedCollections: [String]

  init(facets: MemoryFacets, unlocked: Bool, lockedCollections: [String]) {
    self.total = facets.total
    self.collections = facets.collections
    self.namespaces = facets.namespaces
    self.tags = facets.tags
    self.record_kinds = facets.recordKinds
    self.states = facets.states
    self.unlocked = unlocked
    self.lockedCollections = lockedCollections
  }
}

private struct SQLRequest: Decodable {
  let sql: String
  let maxRows: Int?
  let params: [String: String]?
  let catalog: String?

  enum CodingKeys: String, CodingKey {
    case sql
    case maxRows = "max_rows"
    case params
    case catalog
  }
}

private struct ExplainRequest: Decodable {
  let sql: String
  let analyze: Bool?
  let params: [String: String]?
  let catalog: String?
}

private struct FreshnessSLAUpdateRequest: Decodable {
  let source: String
  let job: String?
  let maxAgeMinutes: Int?
  let disabled: Bool?
  let note: String?

  enum CodingKeys: String, CodingKey {
    case source, job, disabled, note
    case maxAgeMinutes = "max_age_minutes"
    case maxAgeMinutesCamel = "maxAgeMinutes"
  }

  init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    source = try c.decode(String.self, forKey: .source)
    job = try c.decodeIfPresent(String.self, forKey: .job)
    disabled = try c.decodeIfPresent(Bool.self, forKey: .disabled)
    note = try c.decodeIfPresent(String.self, forKey: .note)
    maxAgeMinutes = try c.decodeIfPresent(Int.self, forKey: .maxAgeMinutes)
      ?? c.decodeIfPresent(Int.self, forKey: .maxAgeMinutesCamel)
  }
}

private struct TriggerJobResponse: Encodable {
  let run: JobRunRecord

  enum CodingKeys: String, CodingKey {
    case runID = "run_id"
    case jobID = "job_id"
    case status
    case startedAt = "started_at"
    case runIDCamel = "runID"
    case jobIDCamel = "jobID"
    case startedAtCamel = "startedAt"
    case pool, trigger, attempt, run
  }

  func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(run.runID, forKey: .runID)
    try c.encode(run.jobID, forKey: .jobID)
    try c.encode(run.status.rawValue, forKey: .status)
    try c.encode(run.startedAt, forKey: .startedAt)
    try c.encode(run.runID, forKey: .runIDCamel)
    try c.encode(run.jobID, forKey: .jobIDCamel)
    try c.encode(run.startedAt, forKey: .startedAtCamel)
    try c.encode(run.pool.rawValue, forKey: .pool)
    try c.encode(run.trigger, forKey: .trigger)
    try c.encode(run.attempt, forKey: .attempt)
    try c.encode(run, forKey: .run)
  }
}

private struct TriggerRequest: Decodable {
  var params: [String: String]? = nil
}

private struct ToggleRequest: Decodable {
  let enabled: Bool
}

private struct ApplyModelsRequest: Decodable {
  var only: [String]? = nil
  var startDS: String? = nil
  var endDS: String? = nil
}

private struct ProposeModelRequest: Decodable {
  let name: String
  let kind: String?
  let sql: String
  let doc: String?
}

private struct MaintenanceRequest: Decodable {
  var deleteThreshold: Double? = nil
  var expireDays: Int? = nil
}

private struct XComPushRequest: Decodable {
  let dagID: String
  var runID: String? = nil
  let taskID: String
  let key: String
  let value: JSONValue
}

private struct XComDeleteRequest: Decodable {
  let dagID: String
  let runID: String
  let taskID: String
  let key: String
}

private struct VariableSetRequest: Decodable {
  let key: String
  let value: String
  var description: String? = nil
}

private struct KeyRequest: Decodable {
  let key: String
}

private struct SecretRevealRequest: Decodable {
  let name: String
  var namespace: String? = nil
}

private struct SecretSetRequest: Decodable {
  let name: String
  let value: String
  var namespace: String? = nil
}

private struct SecretDeleteRequest: Decodable {
  let name: String
  var namespace: String? = nil
}

private struct SQLResult: Encodable {
  let table: QueryTable
  let compiledSql: String?
  let catalog: String?

  enum CodingKeys: String, CodingKey {
    case columns, rows, truncated, returnedRows, elapsedMs, estimatedBytes, compiledSql, catalog
  }

  func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(table.columns, forKey: .columns)
    try values.encode(table.rows.map { $0.map(\.jsonValue) }, forKey: .rows)
    try values.encode(table.truncated, forKey: .truncated)
    try values.encode(table.returnedRows, forKey: .returnedRows)
    try values.encode(table.elapsedMs, forKey: .elapsedMs)
    try values.encode(table.estimatedBytes, forKey: .estimatedBytes)
    try values.encodeIfPresent(compiledSql, forKey: .compiledSql)
    try values.encodeIfPresent(catalog, forKey: .catalog)
  }
}

private struct HTTPFailure: Error {
  let status: Int
  let message: String
  let allow: String?

  init(_ status: Int, _ message: String, allow: String? = nil) {
    self.status = status
    self.message = message
    self.allow = allow
  }

  static func badRequest(_ message: String) -> HTTPFailure {
    HTTPFailure(400, message)
  }

  var response: HTTPResponse {
    let body = (try? JSONEncoder().encode(["error": message])) ?? Data(#"{"error":"Error"}"#.utf8)
    return HTTPResponse(status: status, body: body, allow: allow)
  }
}

private struct HTTPResponse {
  var status = 200
  var contentType = "application/json; charset=utf-8"
  let body: Data
  var allow: String?
  var setCookies: [String] = []
  var cacheControl = "no-store"
  var serviceWorkerAllowed: String?

  static func json(_ value: some Encodable) throws -> HTTPResponse {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return HTTPResponse(body: try encoder.encode(value))
  }

  static func html(_ value: String) -> HTTPResponse {
    HTTPResponse(contentType: "text/html; charset=utf-8", body: Data(value.utf8))
  }

  static func svg(_ value: String) -> HTTPResponse {
    HTTPResponse(contentType: "image/svg+xml", body: Data(value.utf8))
  }

  static func manifest(_ data: Data) -> HTTPResponse {
    HTTPResponse(
      contentType: "application/manifest+json; charset=utf-8",
      body: data,
      cacheControl: "no-cache"
    )
  }

  static func javascript(_ value: String) -> HTTPResponse {
    HTTPResponse(
      contentType: "application/javascript; charset=utf-8",
      body: Data(value.utf8),
      cacheControl: "no-cache",
      serviceWorkerAllowed: "/"
    )
  }

  static func png(_ data: Data) -> HTTPResponse {
    HTTPResponse(
      contentType: "image/png",
      body: data,
      cacheControl: "public, max-age=86400"
    )
  }

  static func ico(_ data: Data) -> HTTPResponse {
    HTTPResponse(
      contentType: "image/x-icon",
      body: data,
      cacheControl: "public, max-age=86400"
    )
  }

  func write(to descriptor: Int32, headOnly: Bool = false) {
    let reason = switch status {
    case 200: "OK"
    case 202: "Accepted"
    case 400: "Bad Request"
    case 403: "Forbidden"
    case 404: "Not Found"
    case 405: "Method Not Allowed"
    case 409: "Conflict"
    case 501: "Not Implemented"
    default: "Internal Server Error"
    }
    var head = "HTTP/1.1 \(status) \(reason)\r\n"
    head += "Content-Type: \(contentType)\r\nContent-Length: \(body.count)\r\n"
    head += "Connection: close\r\nCache-Control: \(cacheControl)\r\nX-Content-Type-Options: nosniff\r\n"
    if let serviceWorkerAllowed { head += "Service-Worker-Allowed: \(serviceWorkerAllowed)\r\n" }
    if let allow { head += "Allow: \(allow)\r\n" }
    for cookie in setCookies { head += "Set-Cookie: \(cookie)\r\n" }
    if contentType.hasPrefix("text/html") {
      head += "Content-Security-Policy: default-src 'none'; script-src 'self' 'unsafe-inline'; "
      head += "style-src 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; "
      head += "manifest-src 'self'; worker-src 'self'; "
      head += "base-uri 'none'; frame-ancestors 'none'; form-action 'none'\r\n"
    }
    head += "\r\n"
    let deadline = ContinuousClock.now + .seconds(60)

    func send(_ bytes: Data) -> Bool {
      bytes.withUnsafeBytes { buffer in
        guard let base = buffer.baseAddress else { return true }
        var sent = 0
        while sent < buffer.count, ContinuousClock.now < deadline {
          let count = Darwin.send(descriptor, base + sent, buffer.count - sent, 0)
          if count > 0 { sent += count }
          else if count == 0 || errno != EINTR { return false }
        }
        return sent == buffer.count
      }
    }

    if send(Data(head.utf8)), !headOnly { _ = send(body) }
  }
}

private struct HostServiceActionRequest: Decodable {
  let action: String
  let confirmProtected: Bool?

  enum CodingKeys: String, CodingKey {
    case action
    case confirmProtected = "confirm_protected"
  }
}

private struct HostPlistUpsertRequest: Decodable {
  let label: String
  let plistXML: String
  let reload: Bool?

  enum CodingKeys: String, CodingKey {
    case label, reload
    case plistXML = "plist_xml"
  }
}
