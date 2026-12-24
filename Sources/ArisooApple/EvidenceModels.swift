import ArisooCore
import CryptoKit
import Foundation

/// Normalized document record emitted into `raw.docs__evidence`.
public struct EvidenceRecord: Sendable, Codable, Equatable {
  public let sourceSystem: String
  public let sourceID: String
  public let title: String
  public let body: String
  public let contentHash: String
  public let uri: String
  public let createdAt: Date?
  public let modifiedAt: Date?
  public let isDeleted: Bool
  public let metadata: [String: JSONValue]

  public init(
    sourceSystem: String,
    sourceID: String,
    title: String,
    body: String,
    contentHash: String,
    uri: String,
    createdAt: Date? = nil,
    modifiedAt: Date? = nil,
    isDeleted: Bool = false,
    metadata: [String: JSONValue] = [:]
  ) {
    self.sourceSystem = sourceSystem
    self.sourceID = sourceID
    self.title = title
    self.body = body
    self.contentHash = contentHash
    self.uri = uri
    self.createdAt = createdAt
    self.modifiedAt = modifiedAt
    self.isDeleted = isDeleted
    self.metadata = metadata
  }

  /// Seconds between Unix epoch (1970-01-01) and CoreData epoch (2001-01-01).
  public static let coreDataEpochOffset: TimeInterval = 978_307_200.0

  /// Converts a CoreData reference timestamp to a UTC `Date`.
  public static func dateFromCoreDataEpoch(_ value: Double?) -> Date? {
    guard let value, value.isFinite else { return nil }
    return Date(timeIntervalSince1970: value + coreDataEpochOffset)
  }

  /// Computes a lowercase hexadecimal SHA-256 digest of a UTF-8 string.
  public static func sha256Hex(_ text: String) -> String {
    let digest = SHA256.hash(data: Data(text.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
  }
}

/// Canonical identity record returned by read-only Contacts lookups for `dim.identities`.
public struct IdentityRecord: Sendable, Codable, Equatable {
  public let identifier: String
  public let displayName: String
  public let emails: [String]
  public let phones: [String]
  public let organization: String?

  public init(
    identifier: String,
    displayName: String,
    emails: [String] = [],
    phones: [String] = [],
    organization: String? = nil
  ) {
    self.identifier = identifier
    self.displayName = displayName
    self.emails = emails
    self.phones = phones
    self.organization = organization
  }
}
