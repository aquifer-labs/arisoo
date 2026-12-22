import Foundation

/// Ownership scope for tables, SQL models, and MCP sessions.
public enum TenantScope: Sendable, Codable, Equatable, Hashable {
  case shared
  case tenantTemplate
  case tenant(String)

  public var label: String {
    switch self {
    case .shared: "shared"
    case .tenantTemplate: "tenant"
    case .tenant(let id): id
    }
  }

  public init(raw: String) throws {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty || trimmed == "shared" {
      self = .shared
      return
    }
    if trimmed == "tenant" || trimmed == "template" {
      self = .tenantTemplate
      return
    }
    guard Self.isValidIdentifier(trimmed) else {
      throw ArisooError.tenantViolation("Invalid tenant identifier '\(trimmed)'.")
    }
    self = .tenant(trimmed)
  }

  /// Validates that tenant identifiers are strictly lowercase ASCII alphanumerics or underscore.
  public static func isValidIdentifier(_ value: String) -> Bool {
    guard !value.isEmpty, value.count <= 48 else { return false }
    let pattern = /^[a-z][a-z0-9_]*$/
    return value.wholeMatch(of: pattern) != nil
  }
}

/// Configuration for a tenant-isolated DuckLake catalog and backing Parquet directory.
public struct TenantConfig: Sendable, Codable, Equatable {
  public let id: String
  public let catalogAlias: String
  public let catalogDSN: String
  public let dataPath: String
  public let expectedMode: UInt16
  public let pgUser: String?
  public let passwordSecret: String?
  public let ownerUID: UInt32?
  public let readOnlyForShared: Bool
  public let domains: [String]
  public let sharedAllowedSchemas: [String]

  public init(
    id: String,
    catalogAlias: String? = nil,
    catalogDSN: String,
    dataPath: String,
    expectedMode: UInt16 = 0o700,
    pgUser: String? = nil,
    passwordSecret: String? = nil,
    ownerUID: UInt32? = nil,
    readOnlyForShared: Bool = true,
    domains: [String] = [],
    sharedAllowedSchemas: [String] = []
  ) {
    self.id = id
    self.catalogAlias = catalogAlias ?? "lake_\(id)"
    self.catalogDSN = catalogDSN
    self.dataPath = dataPath
    self.expectedMode = expectedMode
    self.pgUser = pgUser
    self.passwordSecret = passwordSecret
    self.ownerUID = ownerUID
    self.readOnlyForShared = readOnlyForShared
    self.domains = domains
    self.sharedAllowedSchemas = sharedAllowedSchemas
  }

  /// Verifies that the tenant Parquet directory exists and satisfies expected POSIX permissions.
  public func verifyDirectoryPermissions() throws {
    var statBuf = stat()
    guard stat(dataPath, &statBuf) == 0 else {
      throw ArisooError.tenantViolation("Tenant data directory missing: \(dataPath)")
    }
    let isDirectory = (statBuf.st_mode & S_IFMT) == S_IFDIR
    guard isDirectory else {
      throw ArisooError.tenantViolation("Tenant data path is not a directory: \(dataPath)")
    }
    let mode = statBuf.st_mode & 0o777
    guard mode == expectedMode else {
      let actual = String(format: "%04o", mode)
      let expected = String(format: "%04o", expectedMode)
      throw ArisooError.tenantViolation(
        "Tenant '\(id)' directory \(dataPath) has mode \(actual), expected \(expected)."
      )
    }
    if let ownerUID, statBuf.st_uid != ownerUID {
      throw ArisooError.tenantViolation(
        "Tenant '\(id)' directory \(dataPath) owned by uid \(statBuf.st_uid), expected \(ownerUID)."
      )
    }
  }
}
