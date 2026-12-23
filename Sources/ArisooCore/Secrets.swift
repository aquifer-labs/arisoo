import Foundation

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

  public static let defaultArisoo = SecretNamespaceSpec(
    id: "arisoo",
    account: "arisoo",
    servicePrefix: "arisoo/",
    decodeBase64: true
  )

  public init(
    id: String,
    account: String,
    servicePrefix: String,
    decodeBase64: Bool = true
  ) {
    self.id = id
    self.account = account
    self.servicePrefix = servicePrefix
    self.decodeBase64 = decodeBase64
  }

  public func normalizedServicePrefix() -> String {
    guard !servicePrefix.isEmpty else { return "" }
    return servicePrefix.hasSuffix("/") ? servicePrefix : servicePrefix + "/"
  }

  public func serviceName(for key: String) -> String {
    normalizedServicePrefix() + key
  }
}

/// Reads generic password items from macOS Keychain via `/usr/bin/security`.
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

  public func secret(named key: String) throws -> String? {
    #if os(macOS)
      if let keychainPath, let unlockItem = unlockPasswordSystemItem {
        unlockKeychainIfNeeded(path: keychainPath, systemItem: unlockItem)
      }
      var candidates: [(account: String, service: String, decodeBase64: Bool)] = namespaces.map {
        ($0.account, $0.serviceName(for: key), $0.decodeBase64)
      }
      candidates.append((account, key, false))
      for candidate in candidates {
        var args = ["find-generic-password", "-a", candidate.account, "-s", candidate.service, "-w"]
        if let keychainPath {
          args.append(keychainPath)
        }
        guard let raw = runSecurity(args: args) else { continue }
        let trimmed = raw.trimmingCharacters(in: .newlines)
        guard !trimmed.isEmpty else { continue }
        if trimmed.hasPrefix("b64:"),
          let decoded = Data(base64Encoded: String(trimmed.dropFirst(4))),
          let string = String(data: decoded, encoding: .utf8)
        {
          return string
        }
        if candidate.decodeBase64,
          let decoded = Data(base64Encoded: trimmed),
          let string = String(data: decoded, encoding: .utf8),
          !string.isEmpty
        {
          return string
        }
        return trimmed
      }
      return nil
    #else
      return nil
    #endif
  }

  /// Lists secret metadata descriptors stored in the configured macOS Keychain namespaces.
  /// Never returns secret values.
  public func listSecretDescriptors() -> [SecretDescriptor] {
    #if os(macOS)
      var args = ["dump-keychain"]
      if let keychainPath { args.append(keychainPath) }
      guard let dump = runSecurity(args: args) else { return [] }
      let priority = Dictionary(uniqueKeysWithValues: namespaces.enumerated().map { ($1.id, $0) })
      var seen: [String: (rank: Int, descriptor: SecretDescriptor)] = [:]
      for rawLine in dump.split(whereSeparator: \.isNewline) {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix("\"svce\"<blob>=\""), line.hasSuffix("\"") else { continue }
        let start = line.index(line.startIndex, offsetBy: "\"svce\"<blob>=\"".count)
        let end = line.index(before: line.endIndex)
        guard start < end else { continue }
        let service = String(line[start..<end])
        for spec in namespaces {
          let prefix = spec.normalizedServicePrefix()
          guard !prefix.isEmpty, service.hasPrefix(prefix) else { continue }
          let name = String(service.dropFirst(prefix.count))
          guard !name.isEmpty, !name.contains("/") else { continue }
          let rank = priority[spec.id] ?? Int.max
          if let existing = seen[name], existing.rank <= rank { continue }
          seen[name] = (
            rank,
            SecretDescriptor(
              name: name,
              namespace: spec.id,
              source: "keychain:\(spec.account)",
              present: true
            )
          )
        }
      }
      return seen.values.map(\.descriptor).sorted {
        if $0.namespace != $1.namespace { return $0.namespace < $1.namespace }
        return $0.name < $1.name
      }
    #else
      return []
    #endif
  }

  /// Stores or rotates a secret in macOS Keychain over stdin so values never appear in argv.
  public func setSecret(
    named key: String,
    value: String,
    namespace: String? = nil
  ) throws {
    try Self.validateKey(key)
    let spec = try resolveNamespace(namespace ?? defaultNamespace)
    #if os(macOS)
      if let keychainPath, let unlockItem = unlockPasswordSystemItem {
        unlockKeychainIfNeeded(path: keychainPath, systemItem: unlockItem)
      }
      let encoded = spec.decodeBase64 ? Data(value.utf8).base64EncodedString() : value
      let service = spec.serviceName(for: key)
      var cmd = "add-generic-password -U -a \"\(spec.account)\" -s \"\(service)\" -w \"\(encoded)\""
      if let keychainPath {
        let escapedPath = keychainPath.replacingOccurrences(of: "\"", with: "\\\"")
        cmd += " \"\(escapedPath)\""
      }
      cmd += "\n"
      guard runSecurityInteractive(command: cmd) else {
        throw ArisooError.executionFailed("Failed to store secret '\(key)' in macOS Keychain.")
      }
    #else
      throw ArisooError.executionFailed("macOS Keychain is unavailable on this platform.")
    #endif
  }

  /// Deletes a secret entry from macOS Keychain.
  public func deleteSecret(named key: String, namespace: String? = nil) throws {
    try Self.validateKey(key)
    let spec = try resolveNamespace(namespace ?? defaultNamespace)
    #if os(macOS)
      if let keychainPath, let unlockItem = unlockPasswordSystemItem {
        unlockKeychainIfNeeded(path: keychainPath, systemItem: unlockItem)
      }
      var args = ["delete-generic-password", "-a", spec.account, "-s", spec.serviceName(for: key)]
      if let keychainPath { args.append(keychainPath) }
      guard runSecurity(args: args) != nil else {
        throw ArisooError.notFound("Secret '\(key)' in '\(spec.id)'")
      }
    #else
      throw ArisooError.executionFailed("macOS Keychain is unavailable on this platform.")
    #endif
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

  #if os(macOS)
    private func unlockKeychainIfNeeded(path: String, systemItem: String) {
      let sysKeychain = "/Library/Keychains/System.keychain"
      guard let password = runSecurity(args: [
        "find-generic-password", "-s", systemItem, "-w", sysKeychain,
      ])?.trimmingCharacters(in: .newlines), !password.isEmpty else {
        return
      }
      // Pass unlock command over stdin so the password never appears in process argv.
      let escapedPath = path.replacingOccurrences(of: "\"", with: "\\\"")
      let escapedPass = password.replacingOccurrences(of: "\"", with: "\\\"")
      _ = runSecurityInteractive(command: "unlock-keychain -p \"\(escapedPass)\" \"\(escapedPath)\"\n")
    }

    @discardableResult
    private func runSecurityInteractive(command: String) -> Bool {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
      process.arguments = ["-i"]
      let inputPipe = Pipe()
      process.standardInput = inputPipe
      process.standardOutput = FileHandle.nullDevice
      process.standardError = FileHandle.nullDevice
      do {
        try process.run()
        if let data = command.data(using: .utf8) {
          inputPipe.fileHandleForWriting.write(data)
        }
        try? inputPipe.fileHandleForWriting.close()
        process.waitUntilExit()
        return process.terminationStatus == 0
      } catch {
        return false
      }
    }

    private func runSecurity(args: [String]) -> String? {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
      process.arguments = args
      let outPipe = Pipe()
      process.standardOutput = outPipe
      process.standardError = FileHandle.nullDevice
      do {
        try process.run()
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
      } catch {
        return nil
      }
    }
  #endif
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
