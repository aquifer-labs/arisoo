import Darwin
import Foundation

/// Allows synthetic OAuth tests to supply a dedicated grant store.
public protocol OuraGrantStorage: Sendable {
  func load(_ key: String) throws -> String?
  func put(_ key: String, value: String) throws
  func preflight() throws
}

extension MacOSKeychainProvider: OuraGrantStorage {
  public func load(_ key: String) throws -> String? {
    try secret(named: key, namespace: defaultNamespace)
  }

  public func put(_ key: String, value: String) throws {
    try putVerified(named: key, value: value)
  }

  public func preflight() throws {
    try storageAcceptsWrites()
  }
}

/// Serializes single-use refresh token rotation in this process and across local processes.
public actor OuraTokenManager {
  private struct Journal: Codable {
    enum Status: String, Codable { case pending, indeterminate }
    let generation: UUID
    let status: Status
  }

  private let key: String
  private let tenant: String
  private let directory: URL
  private let storage: any OuraGrantStorage
  private let client: OuraClient
  private let clientID: String
  private let clientSecret: String
  private struct Flight {
    let id: UUID
    let task: Task<OuraGrant, any Error>
  }
  private var inFlight: Flight?

  public init(
    tenant: String, stateDirectory: URL, storage: any OuraGrantStorage, client: OuraClient,
    clientID: String, clientSecret: String
  ) throws {
    guard case .tenant = try TenantScope(raw: tenant), TenantScope.isValidIdentifier(tenant),
      !clientID.isEmpty, !clientSecret.isEmpty
    else { throw OuraError.authenticationRequired }
    self.tenant = tenant
    self.directory = stateDirectory.appending(path: "oura", directoryHint: .isDirectory)
    self.storage = storage
    self.client = client
    self.clientID = clientID
    self.clientSecret = clientSecret
    self.key = Self.key(tenant)
  }

  public func accessGrant(replacing generation: UUID? = nil) async throws -> OuraGrant {
    if let flight = inFlight {
      let grant = try await flight.task.value
      if generation != grant.generation { return grant }
      if inFlight?.id == flight.id { inFlight = nil }
      return try await accessGrant(replacing: generation)
    }
    let id = UUID()
    let task = Task { try await self.refreshIfNeeded(replacing: generation) }
    inFlight = Flight(id: id, task: task)
    defer { if inFlight?.id == id { inFlight = nil } }
    return try await task.value
  }

  /// Serializes catalog writes for this tenant across scheduled runs and processes.
  public func withSyncLease<T: Sendable>(
    _ body: @Sendable () async throws -> T
  ) async throws -> T {
    let lease = try await lock("sync-" + tenant)
    defer { close(lease) }
    return try await body()
  }

  /// Exchanges an authorization code and verifies both tenant and account uniqueness.
  public func authorize(
    code: String, issuer: OuraIssuer, redirectURI: String, configuredTenants: [String]
  ) async throws {
    let registry = try await lock("registry")
    defer { close(registry) }
    let lease = try await lock("tenant-" + tenant)
    defer { close(lease) }
    try storage.preflight()
    let previous = try grant(for: tenant)
    let fresh = try await client.exchange(
      tokenURL: issuer.tokenURL, clientID: clientID, clientSecret: clientSecret,
      fields: ["grant_type": "authorization_code", "code": code, "redirect_uri": redirectURI])
    if let previous, previous.subject != fresh.subject { throw OuraError.subjectMismatch }
    for other in configuredTenants where other != tenant {
      if try grant(for: other)?.subject == fresh.subject { throw OuraError.duplicateSubject }
    }
    try save(fresh)
    try removeJournal()
  }

  private func refreshIfNeeded(replacing requested: UUID?) async throws -> OuraGrant {
    let lease = try await lock("tenant-" + tenant)
    defer { close(lease) }
    guard let current = try grant(for: tenant) else { throw OuraError.authenticationRequired }
    if FileManager.default.fileExists(atPath: journalURL.path) {
      let journal = try JSONDecoder().decode(Journal.self, from: Data(contentsOf: journalURL))
      guard journal.generation != current.generation else { throw OuraError.refreshIndeterminate }
      try removeJournal()
    }
    if current.expiresAt.timeIntervalSinceNow > 60,
      requested == nil || requested != current.generation
    {
      return current
    }

    try storage.preflight()
    // Updating the existing item also exercises its own ACL before spending the refresh token.
    try save(current)
    try writeJournal(current.generation, status: .pending)
    do {
      let fresh = try await client.exchange(
        tokenURL: current.tokenURL, clientID: clientID, clientSecret: clientSecret,
        fields: ["grant_type": "refresh_token", "refresh_token": current.refreshToken])
      guard fresh.subject == current.subject else { throw OuraError.subjectMismatch }
      try save(fresh)
    } catch {
      try writeJournal(current.generation, status: .indeterminate)
      if let error = error as? OuraError, error == .subjectMismatch { throw error }
      throw OuraError.refreshIndeterminate
    }
    try removeJournal()
    guard let refreshed = try grant(for: tenant) else { throw OuraError.storageUnavailable }
    return refreshed
  }

  private static func key(_ tenant: String) -> String { "oura.\(tenant).oauth" }

  private func grant(for tenant: String) throws -> OuraGrant? {
    guard let raw = try storage.load(Self.key(tenant)) else { return nil }
    let grant = try JSONDecoder().decode(OuraGrant.self, from: Data(raw.utf8))
    guard !grant.subject.isEmpty, !grant.accessToken.isEmpty, !grant.refreshToken.isEmpty,
      [OuraIssuer.cloud.tokenURL, OuraIssuer.moi.tokenURL].contains(grant.tokenURL)
    else { throw OuraError.storageUnavailable }
    return grant
  }

  private func save(_ grant: OuraGrant) throws {
    let data = try JSONEncoder().encode(grant)
    try storage.put(key, value: String(decoding: data, as: UTF8.self))
    guard try self.grant(for: tenant) == grant else { throw OuraError.storageUnavailable }
  }

  private var journalURL: URL { directory.appending(path: "tenant-\(tenant).refresh.json") }

  private func writeJournal(_ generation: UUID, status: Journal.Status) throws {
    let journal = Journal(generation: generation, status: status)
    try AtomicFile.write(JSONEncoder().encode(journal), to: journalURL)
  }

  private func removeJournal() throws {
    do {
      try FileManager.default.removeItem(at: journalURL)
    } catch let error as CocoaError where error.code == .fileNoSuchFile {
      return
    }
  }

  private func lock(_ name: String) async throws -> Int32 {
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
    guard attributes[.type] as? FileAttributeType == .typeDirectory,
      attributes[.ownerAccountID] as? UInt32 == geteuid(),
      let mode = attributes[.posixPermissions] as? Int, mode & 0o077 == 0
    else { throw OuraError.storageUnavailable }
    let path = directory.appending(path: name + ".lock").path
    let fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
    guard fd >= 0 else { throw OuraError.storageUnavailable }
    do {
      var info = stat()
      guard fstat(fd, &info) == 0, info.st_uid == geteuid(),
        info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o077 == 0
      else { throw OuraError.storageUnavailable }
      let deadline = ContinuousClock.now.advanced(by: .seconds(90))
      while flock(fd, LOCK_EX | LOCK_NB) != 0 {
        guard errno == EWOULDBLOCK || errno == EINTR, ContinuousClock.now < deadline else {
          throw OuraError.storageUnavailable
        }
        try await Task.sleep(for: .milliseconds(50))
      }
      return fd
    } catch {
      close(fd)
      throw error
    }
  }
}
