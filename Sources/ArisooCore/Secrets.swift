import Darwin
import Foundation
import Security

/// Resolves runtime secrets without placing values in argv, logs, or source files.
public protocol SecretProvider: Sendable {
  func secret(named key: String) throws -> String?
}

/// Reads secrets from the current process environment.
public struct EnvSecretProvider: SecretProvider {
  public let prefix: String

  public init(prefix: String = "") {
    self.prefix = prefix
  }

  public func secret(named key: String) -> String? {
    let envKey = prefix + key
    if let direct = ProcessInfo.processInfo.environment[envKey], !direct.isEmpty {
      return direct
    }
    let upper =
      prefix
      + key.uppercased()
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "-", with: "_")
      .replacingOccurrences(of: ".", with: "_")
    if let normalized = ProcessInfo.processInfo.environment[upper], !normalized.isEmpty {
      return normalized
    }
    return nil
  }
}

/// Reads key/value secrets from a `0600` `.tfvars` or `.env`-style file.
public struct FileSecretProvider: SecretProvider {
  public let path: String

  public init(path: String) {
    self.path = path
  }

  public func secret(named key: String) throws -> String? {
    guard FileManager.default.fileExists(atPath: path) else { return nil }
    let contents = try String(contentsOfFile: path, encoding: .utf8)
    for rawLine in contents.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("//") { continue }
      guard let equalsIndex = line.firstIndex(of: "=") else { continue }
      let candidateKey = line[..<equalsIndex].trimmingCharacters(in: .whitespaces)
      guard candidateKey == key else { continue }
      var value = line[line.index(after: equalsIndex)...].trimmingCharacters(in: .whitespaces)
      if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
        value = String(value.dropFirst().dropLast())
      } else if value.hasPrefix("'"), value.hasSuffix("'"), value.count >= 2 {
        value = String(value.dropFirst().dropLast())
      }
      return value
    }
    return nil
  }
}

/// Describes one allowed macOS Keychain namespace for secret lookup, listing, and rotation.
public struct SecretNamespaceSpec: Sendable, Codable, Equatable {
  public let id: String
  public let account: String
  public let servicePrefix: String
  public let decodeBase64: Bool
  public let trustedApps: [String]

  public static let defaultArisoo = SecretNamespaceSpec(
    id: "arisoo",
    account: "arisoo",
    servicePrefix: "arisoo/",
    decodeBase64: true
  )

  private enum CodingKeys: String, CodingKey {
    case id, account, servicePrefix, decodeBase64, trustedApps
  }

  public init(
    id: String,
    account: String,
    servicePrefix: String,
    decodeBase64: Bool = true,
    trustedApps: [String] = []
  ) {
    self.id = id
    self.account = account
    self.servicePrefix = servicePrefix
    self.decodeBase64 = decodeBase64
    self.trustedApps = trustedApps
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    account = try container.decode(String.self, forKey: .account)
    servicePrefix = try container.decode(String.self, forKey: .servicePrefix)
    decodeBase64 = try container.decodeIfPresent(Bool.self, forKey: .decodeBase64) ?? true
    trustedApps = try container.decodeIfPresent([String].self, forKey: .trustedApps) ?? []
  }

  public func normalizedServicePrefix() -> String {
    guard !servicePrefix.isEmpty else { return "" }
    return servicePrefix.hasSuffix("/") ? servicePrefix : servicePrefix + "/"
  }

  public func serviceName(for key: String) -> String {
    normalizedServicePrefix() + key
  }
}

/// Reads and writes generic password items in the macOS file-based Keychain.
///
/// For headless daemon keychains, pass `keychainPath` and `unlockPasswordSystemItem`
/// so the keychain is unlocked before lookup without exposing credentials in argv.
public struct MacOSKeychainProvider: SecretProvider {
  public let account: String
  public let namespaces: [SecretNamespaceSpec]
  public let keychainPath: String?
  public let unlockPasswordSystemItem: String?

  public var defaultNamespace: String {
    namespaces.first?.id ?? SecretNamespaceSpec.defaultArisoo.id
  }

  public init(
    account: String = "arisoo",
    namespaces: [SecretNamespaceSpec] = [.defaultArisoo],
    keychainPath: String? = nil,
    unlockPasswordSystemItem: String? = nil
  ) {
    self.account = account
    self.namespaces = namespaces.isEmpty ? [.defaultArisoo] : namespaces
    self.keychainPath = keychainPath
    self.unlockPasswordSystemItem = unlockPasswordSystemItem
  }

  private static let interactionLock = NSLock()

  /// Runs a Keychain operation with macOS GUI authentication dialogs suppressed.
  private static func withoutUserInteraction<T>(_ body: () throws -> T) rethrows -> T {
    interactionLock.lock()
    defer { interactionLock.unlock() }
    var wasAllowed: DarwinBoolean = true
    let gotState = SecKeychainGetUserInteractionAllowed(&wasAllowed) == errSecSuccess
    _ = SecKeychainSetUserInteractionAllowed(false)
    defer {
      if gotState { _ = SecKeychainSetUserInteractionAllowed(wasAllowed.boolValue) }
    }
    return try body()
  }

  public func secret(named key: String) throws -> String? {
    try Self.withoutUserInteraction {
      let keychain = try openKeychain()
      for spec in namespaces {
        if let value = try readSecret(named: key, spec: spec, keychain: keychain) { return value }
      }
      let raw = try Self.read(Self.query(account: account, service: key, keychain: keychain))
      return try Self.decode(raw, base64: false)
    }
  }

  /// Reads only the exact account and service in the selected namespace.
  public func secret(named key: String, namespace: String) throws -> String? {
    try Self.validateKey(key)
    let spec = try resolveNamespace(namespace)
    return try Self.withoutUserInteraction {
      try readSecret(
        named: key, spec: spec, keychain: openKeychain() ?? Self.defaultKeychain())
    }
  }

  /// Reads both the trimmed raw UTF-8 Keychain value and its decoded form (when `decodeBase64`
  /// is enabled for the matching namespace).
  public func rawSecret(
    named key: String
  ) throws -> (raw: String, decoded: String, decodeBase64: Bool)? {
    try Self.withoutUserInteraction {
      let keychain = try openKeychain()
      for spec in namespaces {
        let match = Self.query(
          account: spec.account, service: spec.serviceName(for: key), keychain: keychain
        )
        guard let data = try Self.read(match) else { continue }
        guard let text = String(data: data, encoding: .utf8) else {
          throw ArisooError.invalidData("Keychain item is not UTF-8.")
        }
        let rawTrimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTrimmed.isEmpty else { continue }
        guard let decoded = try Self.decode(data, base64: spec.decodeBase64) else { continue }
        let decodedTrimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decodedTrimmed.isEmpty else { continue }
        return (raw: rawTrimmed, decoded: decodedTrimmed, decodeBase64: spec.decodeBase64)
      }
      if let data = try Self.read(Self.query(account: account, service: key, keychain: keychain)),
        let text = String(data: data, encoding: .utf8)
      {
        let rawTrimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawTrimmed.isEmpty {
          return (raw: rawTrimmed, decoded: rawTrimmed, decodeBase64: false)
        }
      }
      return nil
    }
  }

  /// Constant-time UTF-8 string comparison.
  public static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
    let a = Array(lhs.utf8)
    let b = Array(rhs.utf8)
    guard a.count == b.count else { return false }
    return a.withUnsafeBytes { left in
      b.withUnsafeBytes { right in
        timingsafe_bcmp(left.baseAddress, right.baseAddress, left.count) == 0
      }
    }
  }

  /// Verifies a user-provided unlock token in constant time against the trimmed decoded secret,
  /// and when `decodeBase64` is true also accepts the trimmed raw Keychain base64 string.
  public static func verifyUnlockToken(
    _ token: String,
    decoded: String,
    raw: String? = nil,
    decodeBase64: Bool = false
  ) -> Bool {
    let candidate = token.trimmingCharacters(in: .whitespacesAndNewlines)
    let expectedDecoded = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !candidate.isEmpty, !expectedDecoded.isEmpty else { return false }
    let matchesDecoded = constantTimeEquals(candidate, expectedDecoded)
    let matchesRaw: Bool
    if decodeBase64, let raw {
      let expectedRaw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      matchesRaw = !expectedRaw.isEmpty && constantTimeEquals(candidate, expectedRaw)
    } else {
      matchesRaw = false
    }
    return matchesDecoded || matchesRaw
  }

  /// Lists secret metadata from the configured namespaces without retrieving any values.
  public func listSecretDescriptors() -> [SecretDescriptor] {
    guard let descriptors = try? readDescriptors() else { return [] }
    return descriptors
  }

  /// Lists secret metadata, throwing when the Keychain cannot be accessed non-interactively.
  public func listSecretDescriptorsThrowing() throws -> [SecretDescriptor] {
    try readDescriptors()
  }

  private func readDescriptors() throws -> [SecretDescriptor] {
    try Self.withoutUserInteraction {
      let keychain = try openKeychain()
      var seen: [String: SecretDescriptor] = [:]
      for spec in namespaces {
        let prefix = spec.normalizedServicePrefix()
        guard !prefix.isEmpty else { continue }
        var query = Self.query(account: spec.account, keychain: keychain)
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { continue }
        try Self.check(status, operation: "list")
        guard let items = result as? [[String: Any]] else {
          throw ArisooError.invalidData("Invalid Keychain attributes.")
        }
        for item in items {
          guard let service = item[kSecAttrService as String] as? String,
            service.hasPrefix(prefix)
          else { continue }
          let name = String(service.dropFirst(prefix.count))
          let dedupeKey = "\(spec.id)::\(name)"
          guard !name.isEmpty, seen[dedupeKey] == nil else { continue }
          seen[dedupeKey] = SecretDescriptor(
            name: name, namespace: spec.id, source: "keychain:\(spec.account)", present: true
          )
        }
      }
      return seen.values.sorted { ($0.namespace, $0.name) < ($1.namespace, $1.name) }
    }
  }

  /// Builds a legacy Keychain `SecAccess` trusting the current binary and configured paths.
  public static func buildAccess(label: String, trustedApps: [String]) -> SecAccess? {
    guard !trustedApps.isEmpty else { return nil }
    var apps: [SecTrustedApplication] = []
    var selfApp: SecTrustedApplication?
    if SecTrustedApplicationCreateFromPath(nil, &selfApp) == errSecSuccess, let selfApp {
      apps.append(selfApp)
    }
    for path in trustedApps where !path.isEmpty && FileManager.default.fileExists(atPath: path) {
      var app: SecTrustedApplication?
      if SecTrustedApplicationCreateFromPath(path, &app) == errSecSuccess, let app {
        apps.append(app)
      }
    }
    guard !apps.isEmpty else { return nil }
    var access: SecAccess?
    guard SecAccessCreate(label as CFString, apps as CFArray, &access) == errSecSuccess else {
      return nil
    }
    return access
  }

  /// Stores a secret and checks that the exact bytes can be read back.
  public func putVerified(named key: String, value: String, namespace: String? = nil) throws {
    try Self.validateKey(key)
    let spec = try resolveNamespace(namespace ?? defaultNamespace)
    let keychain = try openKeychain() ?? Self.defaultKeychain()
    let service = spec.serviceName(for: key)
    let identity = Self.query(account: spec.account, service: service)
    let match = Self.query(account: spec.account, service: service, keychain: keychain)
    let plain = Data(value.utf8)
    let bytes = spec.decodeBase64 ? Data(plain.base64EncodedString().utf8) : plain
    let attributes = [kSecValueData as String: bytes] as CFDictionary
    var status = SecItemUpdate(match as CFDictionary, attributes)
    if status == errSecItemNotFound {
      var add = identity
      add[kSecUseKeychain as String] = keychain
      add[kSecValueData as String] = bytes
      if let access = Self.buildAccess(label: service, trustedApps: spec.trustedApps) {
        add[kSecAttrAccess as String] = access
      }
      status = SecItemAdd(add as CFDictionary, nil)
      if status == errSecDuplicateItem {
        status = SecItemUpdate(match as CFDictionary, attributes)
      }
    }
    try Self.check(status, operation: "write")
    guard try Self.read(match) == bytes else {
      throw ArisooError.executionFailed("Keychain write verification failed.")
    }
  }

  /// Checks write, read and delete permissions using a unique temporary item.
  public func storageAcceptsWrites(namespace: String? = nil) throws {
    let key = "write_probe_\(UUID().uuidString)"
    do {
      try putVerified(named: key, value: UUID().uuidString, namespace: namespace)
    } catch {
      try? deleteSecret(named: key, namespace: namespace)
      throw error
    }
    try deleteSecret(named: key, namespace: namespace)
  }

  /// Stores or rotates a secret in the configured Keychain.
  public func setSecret(named key: String, value: String, namespace: String? = nil) throws {
    try putVerified(named: key, value: value, namespace: namespace)
  }

  /// Deletes a secret from the configured write Keychain.
  public func deleteSecret(named key: String, namespace: String? = nil) throws {
    try Self.validateKey(key)
    let spec = try resolveNamespace(namespace ?? defaultNamespace)
    let keychain = try openKeychain() ?? Self.defaultKeychain()
    let match = Self.query(
      account: spec.account, service: spec.serviceName(for: key), keychain: keychain
    )
    let status = SecItemDelete(match as CFDictionary)
    if status == errSecItemNotFound { throw ArisooError.notFound("Secret '\(key)' in '\(spec.id)'") }
    try Self.check(status, operation: "delete")
  }

  public func resolveNamespace(_ namespace: String) throws -> SecretNamespaceSpec {
    guard let spec = namespaces.first(where: { $0.id == namespace }) else {
      throw ArisooError.securityViolation("Secret namespace '\(namespace)' is not permitted.")
    }
    return spec
  }

  private static func validateKey(_ key: String) throws {
    guard !key.isEmpty, key.count <= 128, !key.contains(".."),
      key.utf8.allSatisfy({
        (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
          || $0 == 95 || $0 == 45 || $0 == 46
      })
    else {
      throw ArisooError.invalidConfig("Invalid secret name '\(key)'. Use letters, digits, _, -, or .")
    }
  }

  private func readSecret(
    named key: String, spec: SecretNamespaceSpec, keychain: SecKeychain?
  ) throws -> String? {
    let match = Self.query(
      account: spec.account, service: spec.serviceName(for: key), keychain: keychain
    )
    return try Self.decode(Self.read(match), base64: spec.decodeBase64)
  }

  private static func decode(_ data: Data?, base64: Bool) throws -> String? {
    guard let data else { return nil }
    guard let value = String(data: data, encoding: .utf8) else {
      throw ArisooError.invalidData("Keychain item is not UTF-8.")
    }
    let trimmed = value.trimmingCharacters(in: .newlines)
    guard !trimmed.isEmpty else { return nil }
    let explicit = trimmed.hasPrefix("b64:")
    if explicit || base64,
      let decoded = Data(base64Encoded: explicit ? String(trimmed.dropFirst(4)) : trimmed),
      let text = String(data: decoded, encoding: .utf8), explicit || !text.isEmpty
    {
      return text
    }
    return trimmed
  }

  static func baseQuery(
    account: String? = nil, service: String? = nil, keychain: SecKeychain? = nil
  ) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail,
    ]
    if let account { query[kSecAttrAccount as String] = account }
    if let service { query[kSecAttrService as String] = service }
    if let keychain { query[kSecMatchSearchList as String] = [keychain] }
    return query
  }

  private static func query(
    account: String? = nil, service: String? = nil, keychain: SecKeychain? = nil
  ) -> [String: Any] {
    baseQuery(account: account, service: service, keychain: keychain)
  }

  private static let transientRetryDelaysMs: [UInt32] = [50, 150]

  static func isTransientInternalError(_ status: OSStatus) -> Bool {
    status == errSecInternalError || status == errSecInternalComponent
  }

  static func retryOnTransientError(
    delaysMs: [UInt32] = transientRetryDelaysMs,
    sleep: (UInt32) -> Void = { usleep($0 * 1000) },
    operation: () -> OSStatus
  ) -> OSStatus {
    var status = operation()
    for delay in delaysMs where isTransientInternalError(status) {
      sleep(delay)
      status = operation()
    }
    return status
  }

  private static func read(_ identity: [String: Any]) throws -> Data? {
    var query = identity
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    query[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = retryOnTransientError {
      result = nil
      return SecItemCopyMatching(query as CFDictionary, &result)
    }
    if status == errSecItemNotFound { return nil }
    try check(status, operation: "read")
    guard let data = result as? Data else {
      throw ArisooError.invalidData("Invalid Keychain item data.")
    }
    return data
  }

  private func openKeychain() throws -> SecKeychain? {
    guard let keychainPath else { return nil }
    let keychain = try Self.open(keychainPath)
    if let unlockPasswordSystemItem {
      var keychainStatus: SecKeychainStatus = 0
      let statusResult = Self.retryOnTransientError {
        keychainStatus = 0
        return SecKeychainGetStatus(keychain, &keychainStatus)
      }
      if statusResult == errSecSuccess,
        keychainStatus & SecKeychainStatus(kSecUnlockStateStatus) != 0
      {
        return keychain
      }
      if statusResult != errSecSuccess && !Self.isTransientInternalError(statusResult) {
        try Self.check(statusResult, operation: "status")
      }
      let system = try Self.open("/Library/Keychains/System.keychain")
      let query = Self.query(service: unlockPasswordSystemItem, keychain: system)
      guard let password = try Self.read(query), !password.isEmpty,
        let length = UInt32(exactly: password.count)
      else { throw ArisooError.executionFailed("Keychain unlock item is unavailable.") }
      let unlockStatus = Self.retryOnTransientError {
        password.withUnsafeBytes {
          SecKeychainUnlock(keychain, length, $0.baseAddress, true)
        }
      }
      try Self.check(unlockStatus, operation: "unlock")
    }
    return keychain
  }

  private static func open(_ path: String) throws -> SecKeychain {
    var keychain: SecKeychain?
    let status = path.withCString { SecKeychainOpen($0, &keychain) }
    try check(status, operation: "open")
    guard let keychain else { throw ArisooError.executionFailed("Keychain open returned no item.") }
    return keychain
  }

  private static func defaultKeychain() throws -> SecKeychain {
    var keychain: SecKeychain?
    try check(SecKeychainCopyDefault(&keychain), operation: "select default")
    guard let keychain else { throw ArisooError.executionFailed("No default Keychain.") }
    return keychain
  }

  static func statusError(_ status: OSStatus, operation: String) -> ArisooError {
    if status == errSecInteractionNotAllowed {
      return .executionFailed(
        "Keychain \(operation) failed (errSecInteractionNotAllowed / OSStatus -25308): "
          + "non-interactive ACL or locked keychain."
      )
    }
    return .executionFailed("Keychain \(operation) failed (OSStatus \(status)).")
  }

  private static func check(_ status: OSStatus, operation: String) throws {
    guard status == errSecSuccess else {
      throw statusError(status, operation: operation)
    }
  }
}

/// Checks multiple secret providers in order and returns the first non-empty hit.
public struct ChainedSecretProvider: SecretProvider {
  public let providers: [any SecretProvider]

  public init(_ providers: [any SecretProvider]) {
    self.providers = providers
  }

  public func secret(named key: String) throws -> String? {
    for provider in providers {
      if let value = try provider.secret(named: key), !value.isEmpty {
        return value
      }
    }
    return nil
  }

  public func requireSecret(named key: String) throws -> String {
    guard let value = try secret(named: key) else {
      throw ArisooError.secretNotFound(key)
    }
    return value
  }
}
