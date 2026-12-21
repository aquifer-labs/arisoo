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

/// Reads generic password items from macOS Keychain via `/usr/bin/security`.
///
/// For headless daemon keychains, pass `keychainPath` and `unlockPasswordSystemItem`
/// so the keychain is unlocked before lookup without exposing credentials in argv.
public struct MacOSKeychainProvider: SecretProvider {
  public let account: String
  public let keychainPath: String?
  public let unlockPasswordSystemItem: String?

  public init(
    account: String = "homelab",
    keychainPath: String? = nil,
    unlockPasswordSystemItem: String? = nil
  ) {
    self.account = account
    self.keychainPath = keychainPath
    self.unlockPasswordSystemItem = unlockPasswordSystemItem
  }

  public func secret(named key: String) throws -> String? {
    #if os(macOS)
      if let keychainPath, let unlockItem = unlockPasswordSystemItem {
        unlockKeychainIfNeeded(path: keychainPath, systemItem: unlockItem)
      }
      var args = ["find-generic-password", "-a", account, "-s", key, "-w"]
      if let keychainPath {
        args.append(keychainPath)
      }
      guard let raw = runSecurity(args: args) else { return nil }
      let trimmed = raw.trimmingCharacters(in: .newlines)
      guard !trimmed.isEmpty else { return nil }
      // Keychain entries written by broker scripts may be base64-prefixed with "b64:".
      if trimmed.hasPrefix("b64:"),
        let decoded = Data(base64Encoded: String(trimmed.dropFirst(4))),
        let string = String(data: decoded, encoding: .utf8)
      {
        return string
      }
      return trimmed
    #else
      return nil
    #endif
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
      let command = "unlock-keychain -p \"\(escapedPass)\" \"\(escapedPath)\"\n"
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
      } catch {
        return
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
