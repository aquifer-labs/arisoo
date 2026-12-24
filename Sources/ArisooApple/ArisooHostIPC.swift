import ArisooCore
import Darwin
import Foundation
import Security

/// Strict allowlist of operations accepted by the Capability Host Unix socket.
///
/// Arbitrary shell or argv execution is intentionally excluded.
public enum HostIPCOperation: String, Sendable, Codable, CaseIterable {
  case ping = "ping"
  case health = "health"
  case syncBear = "sync.bear"
  case syncNotes = "sync.notes"
  case syncEventKit = "sync.eventkit"
  case contactsLookup = "contacts.lookup"
  case spotlightQuery = "spotlight.query"
  case visionOCR = "vision.ocr"
}

/// Request envelope for the length-prefixed Capability Host IPC protocol v1.
public struct HostIPCRequest: Sendable, Codable, Equatable {
  public let `protocol`: Int
  public let op: String
  public let params: [String: JSONValue]?

  public init(protocol version: Int = 1, op: String, params: [String: JSONValue]? = nil) {
    self.protocol = version
    self.op = op
    self.params = params
  }
}

/// Response envelope for the length-prefixed Capability Host IPC protocol v1.
public struct HostIPCResponse: Sendable, Codable, Equatable {
  public let `protocol`: Int
  public let ok: Bool
  public let result: JSONValue?
  public let error: String?

  public init(
    protocol version: Int = 1,
    ok: Bool,
    result: JSONValue? = nil,
    error: String? = nil
  ) {
    self.protocol = version
    self.ok = ok
    self.result = result
    self.error = error
  }
}

/// Framing and path helpers for the owner-only Capability Host Unix domain socket.
public enum ArisooHostIPC {
  public static let protocolVersion = 1
  public static let maximumPayloadBytes = 1 * 1024 * 1024

  public static var defaultDirectoryURL: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support/Arisoo")
  }

  public static var defaultSocketURL: URL {
    defaultDirectoryURL.appendingPathComponent("host.sock")
  }

  /// Ensures `directory` exists with owner-only `0700` permissions.
  public static func ensurePrivateDirectory(_ directory: URL) throws {
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    guard Darwin.chmod(directory.path, 0o700) == 0 else {
      throw ArisooError.executionFailed("chmod(0700) failed for \(directory.path) (errno=\(errno)).")
    }
  }

  /// Validates that `peerUID` matches the current process effective/real owner UID.
  public static func verifyPeerUID(fd: Int32, expectedUID: uid_t = getuid()) throws {
    var peerUID: uid_t = 0
    var peerGID: gid_t = 0
    guard getpeereid(fd, &peerUID, &peerGID) == 0 else {
      throw ArisooError.securityViolation("Failed to verify Unix socket peer credentials.")
    }
    guard peerUID == expectedUID else {
      throw ArisooError.securityViolation(
        "Rejected Unix socket peer UID \(peerUID); expected \(expectedUID)."
      )
    }
  }

  /// Encodes a payload with a 4-byte big-endian length prefix enforcing the 1 MiB cap.
  public static func encodeFrame(_ payload: Data) throws -> Data {
    guard !payload.isEmpty, payload.count <= maximumPayloadBytes else {
      throw ArisooError.invalidData(
        "IPC payload size \(payload.count) is outside 1...\(maximumPayloadBytes) bytes."
      )
    }
    var length = UInt32(payload.count).bigEndian
    var frame = Data(bytes: &length, count: 4)
    frame.append(payload)
    return frame
  }

  /// Writes a complete length-prefixed JSON frame to `fd`.
  public static func writeFrame(_ payload: Data, to fd: Int32) throws {
    let frame = try encodeFrame(payload)
    try writeAll(frame, to: fd)
  }

  /// Reads a length-prefixed JSON frame from `fd`, enforcing the 1 MiB cap before allocation.
  public static func readFrame(from fd: Int32, maxBytes: Int = maximumPayloadBytes) throws -> Data {
    let header = try readExact(count: 4, from: fd)
    let length = Int(
      header.withUnsafeBytes { pointer -> UInt32 in
        guard let base = pointer.baseAddress else { return 0 }
        var value: UInt32 = 0
        memcpy(&value, base, 4)
        return UInt32(bigEndian: value)
      }
    )
    guard length > 0, length <= maxBytes else {
      throw ArisooError.invalidData(
        "IPC frame length \(length) exceeds allowed bounds (1...\(maxBytes))."
      )
    }
    return try readExact(count: length, from: fd)
  }

  /// Validates and dispatches a decoded request against the strict operation allowlist.
  public static func dispatch(
    _ request: HostIPCRequest,
    handler: (HostIPCOperation, [String: JSONValue]) throws -> JSONValue
  ) -> HostIPCResponse {
    guard request.protocol == protocolVersion else {
      return HostIPCResponse(ok: false, error: "Unsupported protocol version.")
    }
    guard let operation = HostIPCOperation(rawValue: request.op) else {
      return HostIPCResponse(ok: false, error: "Unsupported operation.")
    }
    do {
      let result = try handler(operation, request.params ?? [:])
      return HostIPCResponse(ok: true, result: result)
    } catch {
      return HostIPCResponse(ok: false, error: error.localizedDescription)
    }
  }

  static func makeUnixAddress(path: String) throws -> sockaddr_un {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let utf8 = Array(path.utf8CString)
    let capacity = MemoryLayout.size(ofValue: address.sun_path)
    guard utf8.count <= capacity else {
      throw ArisooError.invalidConfig("Unix socket path exceeds \(capacity - 1) bytes.")
    }
    withUnsafeMutableBytes(of: &address.sun_path) { buffer in
      utf8.withUnsafeBytes { source in
        buffer.copyMemory(from: source)
      }
    }
    return address
  }

  private static func readExact(count: Int, from fd: Int32) throws -> Data {
    var buffer = Data(count: count)
    var offset = 0
    while offset < count {
      let readCount = buffer.withUnsafeMutableBytes { raw -> Int in
        guard let base = raw.baseAddress else { return -1 }
        return Darwin.read(fd, base + offset, count - offset)
      }
      if readCount > 0 {
        offset += readCount
      } else if readCount == 0 {
        throw ArisooError.invalidData("Unexpected EOF on IPC socket.")
      } else if errno != EINTR {
        throw ArisooError.executionFailed("IPC socket read failed (errno=\(errno)).")
      }
    }
    return buffer
  }

  private static func writeAll(_ data: Data, to fd: Int32) throws {
    try data.withUnsafeBytes { raw in
      guard let base = raw.baseAddress else { return }
      var written = 0
      while written < raw.count {
        let count = Darwin.write(fd, base + written, raw.count - written)
        if count > 0 {
          written += count
        } else if count == 0 {
          throw ArisooError.executionFailed("IPC socket closed during write.")
        } else if errno != EINTR {
          throw ArisooError.executionFailed("IPC socket write failed (errno=\(errno)).")
        }
      }
    }
  }
}

/// Owner-only Unix domain stream socket server for `ArisooHost`.
public final class ArisooHostIPCServer: @unchecked Sendable {
  public let socketURL: URL
  private let listenFD: Int32

  public init(socketURL: URL = ArisooHostIPC.defaultSocketURL) throws {
    self.socketURL = socketURL
    try ArisooHostIPC.ensurePrivateDirectory(socketURL.deletingLastPathComponent())

    var st = stat()
    if lstat(socketURL.path, &st) == 0 {
      guard (st.st_mode & S_IFMT) == S_IFSOCK else {
        throw ArisooError.securityViolation("Refusing to remove non-socket file at \(socketURL.path).")
      }
      _ = Darwin.unlink(socketURL.path)
    }

    let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else {
      throw ArisooError.executionFailed("Failed to create AF_UNIX socket (errno=\(errno)).")
    }
    _ = Darwin.fcntl(fd, F_SETFD, FD_CLOEXEC)

    var address = try ArisooHostIPC.makeUnixAddress(path: socketURL.path)
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard bound == 0 else {
      let code = errno
      Darwin.close(fd)
      throw ArisooError.executionFailed("Failed to bind Unix socket (errno=\(code)).")
    }

    guard Darwin.chmod(socketURL.path, 0o600) == 0 else {
      let code = errno
      Darwin.close(fd)
      _ = Darwin.unlink(socketURL.path)
      throw ArisooError.executionFailed("Failed to chmod(0600) Unix socket (errno=\(code)).")
    }

    guard Darwin.listen(fd, 8) == 0 else {
      let code = errno
      Darwin.close(fd)
      _ = Darwin.unlink(socketURL.path)
      throw ArisooError.executionFailed("Failed to listen on Unix socket (errno=\(code)).")
    }

    self.listenFD = fd
  }

  deinit {
    close()
  }

  /// Accepts and handles a single client connection with UID check and frame caps.
  public func acceptAndHandleOne(
    expectedUID: uid_t = getuid(),
    handler: (HostIPCOperation, [String: JSONValue]) throws -> JSONValue
  ) throws {
    let clientFD = Darwin.accept(listenFD, nil, nil)
    guard clientFD >= 0 else {
      throw ArisooError.executionFailed("Unix socket accept failed (errno=\(errno)).")
    }
    defer { Darwin.close(clientFD) }
    _ = Darwin.fcntl(clientFD, F_SETFD, FD_CLOEXEC)
    _ = Darwin.fcntl(clientFD, F_SETNOSIGPIPE, 1)

    let response: HostIPCResponse
    do {
      try ArisooHostIPC.verifyPeerUID(fd: clientFD, expectedUID: expectedUID)
      let payload = try ArisooHostIPC.readFrame(from: clientFD)
      let request = try JSONDecoder().decode(HostIPCRequest.self, from: payload)
      response = ArisooHostIPC.dispatch(request, handler: handler)
    } catch {
      response = HostIPCResponse(ok: false, error: error.localizedDescription)
    }

    let encoded = try JSONEncoder().encode(response)
    try ArisooHostIPC.writeFrame(encoded, to: clientFD)
  }

  /// Closes the listening socket and removes the socket file.
  public func close() {
    Darwin.close(listenFD)
    _ = Darwin.unlink(socketURL.path)
  }
}

/// Client for sending allowlisted protocol v1 requests to `ArisooHostIPCServer`.
public struct ArisooHostIPCClient: Sendable {
  public let socketURL: URL

  public init(socketURL: URL = ArisooHostIPC.defaultSocketURL) {
    self.socketURL = socketURL
  }

  /// Sends a single request and returns the decoded response.
  public func send(_ request: HostIPCRequest) throws -> HostIPCResponse {
    let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else {
      throw ArisooError.executionFailed("Failed to create client socket (errno=\(errno)).")
    }
    defer { Darwin.close(fd) }
    _ = Darwin.fcntl(fd, F_SETFD, FD_CLOEXEC)
    _ = Darwin.fcntl(fd, F_SETNOSIGPIPE, 1)

    var address = try ArisooHostIPC.makeUnixAddress(path: socketURL.path)
    let connected = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard connected == 0 else {
      throw ArisooError.executionFailed("Failed to connect to Host IPC socket (errno=\(errno)).")
    }

    let payload = try JSONEncoder().encode(request)
    try ArisooHostIPC.writeFrame(payload, to: fd)
    let replyData = try ArisooHostIPC.readFrame(from: fd)
    return try JSONDecoder().decode(HostIPCResponse.self, from: replyData)
  }
}

/// Outcome of validating a macOS binary's code signature via `Security.framework`.
public struct CodeSignatureStatus: Sendable, Equatable {
  public let isValid: Bool
  public let identifier: String?
  public let teamID: String?
  public let osStatus: OSStatus

  public init(isValid: Bool, identifier: String?, teamID: String?, osStatus: OSStatus) {
    self.isValid = isValid
    self.identifier = identifier
    self.teamID = teamID
    self.osStatus = osStatus
  }
}

/// Performs cached `SecStaticCodeCheckValidity` checks without executing the target binary.
public actor HostCodeSignature {
  private struct FileFingerprint: Equatable {
    let inode: UInt64
    let size: Int64
    let mode: UInt16
    let mtimeSeconds: Int
    let ctimeSeconds: Int
  }

  private struct CachedEntry {
    let fingerprint: FileFingerprint
    let checkedAt: Date
    let status: CodeSignatureStatus
  }

  private var cache: [String: CachedEntry] = [:]
  private let maxCacheAge: TimeInterval

  public init(maxCacheAge: TimeInterval = 60) {
    self.maxCacheAge = max(0, maxCacheAge)
  }

  /// Verifies the on-disk code signature of `executableURL`, caching for up to `maxCacheAge`.
  public func verify(executableURL: URL) -> CodeSignatureStatus {
    let path = executableURL.standardizedFileURL.path
    let fingerprint = Self.readFingerprint(path: path)
    let now = Date()

    if let fingerprint, let entry = cache[path], entry.fingerprint == fingerprint,
      now.timeIntervalSince(entry.checkedAt) <= maxCacheAge
    {
      return entry.status
    }

    let status = Self.checkStaticCode(at: executableURL)
    if let fingerprint {
      cache[path] = CachedEntry(fingerprint: fingerprint, checkedAt: now, status: status)
    }
    return status
  }

  private static func checkStaticCode(at url: URL) -> CodeSignatureStatus {
    var staticCode: SecStaticCode?
    let createStatus = SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode)
    guard createStatus == errSecSuccess, let staticCode else {
      return CodeSignatureStatus(
        isValid: false, identifier: nil, teamID: nil, osStatus: createStatus
      )
    }

    let validityFlags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures)
    let validStatus = SecStaticCodeCheckValidity(staticCode, validityFlags, nil)

    var infoRef: CFDictionary?
    let infoStatus = SecCodeCopySigningInformation(
      staticCode,
      SecCSFlags(rawValue: kSecCSSigningInformation),
      &infoRef
    )
    let info = infoStatus == errSecSuccess ? (infoRef as? [String: Any]) : nil
    let identifier = info?[kSecCodeInfoIdentifier as String] as? String
    let teamID = info?[kSecCodeInfoTeamIdentifier as String] as? String

    return CodeSignatureStatus(
      isValid: validStatus == errSecSuccess,
      identifier: identifier,
      teamID: teamID,
      osStatus: validStatus
    )
  }

  private static func readFingerprint(path: String) -> FileFingerprint? {
    var st = stat()
    guard lstat(path, &st) == 0 else { return nil }
    return FileFingerprint(
      inode: st.st_ino,
      size: st.st_size,
      mode: st.st_mode,
      mtimeSeconds: st.st_mtimespec.tv_sec,
      ctimeSeconds: st.st_ctimespec.tv_sec
    )
  }
}

/// Clean-room `--tether-helper` argument parser and orphan reaper (`getppid()` watchdog).
public enum HelperTether {
  public struct Arguments: Sendable, Equatable {
    public let appPID: pid_t
    public let helperPID: pid_t
    public let helperPath: String

    public init(appPID: pid_t, helperPID: pid_t, helperPath: String) {
      self.appPID = appPID
      self.helperPID = helperPID
      self.helperPath = helperPath
    }
  }

  /// Parses `["--tether-helper", "<appPID>", "<helperPID>", "<helperPath>"]` if present.
  public static func parseArguments(_ args: [String]) -> Arguments? {
    guard args.count == 4, args[0] == "--tether-helper",
      let appPID = pid_t(args[1]), appPID > 0,
      let helperPID = pid_t(args[2]), helperPID > 0,
      !args[3].isEmpty
    else {
      return nil
    }
    return Arguments(appPID: appPID, helperPID: helperPID, helperPath: args[3])
  }

  /// Returns `true` when the parent host process has changed (orphan condition).
  public static func shouldTerminateHelper(parentPID: pid_t, expectedParentPID: pid_t) -> Bool {
    parentPID != expectedParentPID
  }

  /// Monitors `getppid()` until the parent exits, then signals `helperPID` to terminate.
  public static func runWatchdog(_ config: Arguments, pollIntervalSeconds: TimeInterval = 0.25) {
    signal(SIGTERM, SIG_IGN)
    signal(SIGINT, SIG_IGN)
    signal(SIGHUP, SIG_IGN)

    let sleepMicroseconds = useconds_t(max(50_000, pollIntervalSeconds * 1_000_000))
    while !shouldTerminateHelper(parentPID: getppid(), expectedParentPID: config.appPID) {
      usleep(sleepMicroseconds)
    }

    _ = kill(config.helperPID, SIGTERM)
    usleep(500_000)
    if kill(config.helperPID, 0) == 0 {
      _ = kill(config.helperPID, SIGKILL)
    }
  }
}
