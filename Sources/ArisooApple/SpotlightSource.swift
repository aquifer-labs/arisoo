import ArisooCore
import CoreServices
import Foundation

/// Single document discovered via scoped macOS Spotlight (`MDQuery`).
public struct SpotlightMatch: Sendable, Codable, Equatable {
  public let path: String
  public let displayName: String?
  public let contentType: String?
  public let fileSize: Int64?
  public let modifiedAt: Date?

  public init(
    path: String,
    displayName: String? = nil,
    contentType: String? = nil,
    fileSize: Int64? = nil,
    modifiedAt: Date? = nil
  ) {
    self.path = path
    self.displayName = displayName
    self.contentType = contentType
    self.fileSize = fileSize
    self.modifiedAt = modifiedAt
  }
}

/// Safe scoped Spotlight wrapper using `CoreServices` `MDQuery` without recursive `find`.
public struct SpotlightSource: Sendable {
  public static let hardMaxResults = 2_000

  public init() {}

  /// Searches explicit directory scopes for matching indexed documents.
  public func search(
    scopes: [URL],
    nameContains: String? = nil,
    contentTypeTree: String? = nil,
    maxResults: Int = 200
  ) throws -> [SpotlightMatch] {
    guard !scopes.isEmpty else {
      throw ArisooError.invalidConfig("Spotlight search requires at least one explicit scope.")
    }
    let validatedScopes = try scopes.map(validateScope)
    let predicate = try buildPredicate(nameContains: nameContains, contentTypeTree: contentTypeTree)
    let limit = max(1, min(maxResults, Self.hardMaxResults))

    guard let query = MDQueryCreate(kCFAllocatorDefault, predicate as CFString, nil, nil) else {
      throw ArisooError.executionFailed("Failed to create Spotlight MDQuery.")
    }
    let scopePaths = validatedScopes.map(\.path) as CFArray
    MDQuerySetSearchScope(query, scopePaths, 0)

    let executed = MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
    guard executed else {
      throw ArisooError.executionFailed("Spotlight MDQuery execution failed.")
    }

    let count = min(MDQueryGetResultCount(query), limit)
    var results: [SpotlightMatch] = []
    results.reserveCapacity(count)

    for index in 0..<count {
      guard let rawPointer = MDQueryGetResultAtIndex(query, index) else { continue }
      let item = Unmanaged<MDItem>.fromOpaque(rawPointer).takeUnretainedValue()
      guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String else { continue }
      let displayName = MDItemCopyAttribute(item, kMDItemDisplayName) as? String
      let contentType = MDItemCopyAttribute(item, kMDItemContentType) as? String
      let fileSize = (MDItemCopyAttribute(item, kMDItemFSSize) as? NSNumber)?.int64Value
      let modifiedAt = MDItemCopyAttribute(item, kMDItemContentModificationDate) as? Date
      results.append(
        SpotlightMatch(
          path: path,
          displayName: displayName,
          contentType: contentType,
          fileSize: fileSize,
          modifiedAt: modifiedAt
        )
      )
    }

    return results
  }

  /// Builds a safely escaped `MDQuery` predicate string.
  public func buildPredicate(
    nameContains: String?,
    contentTypeTree: String?
  ) throws -> String {
    var clauses: [String] = []
    if let nameContains, !nameContains.isEmpty {
      let escaped = try escapePredicateValue(nameContains)
      clauses.append("kMDItemFSName == \"*\(escaped)*\"cd")
    }
    if let contentTypeTree, !contentTypeTree.isEmpty {
      let escaped = try escapePredicateValue(contentTypeTree)
      clauses.append("kMDItemContentTypeTree == \"\(escaped)\"")
    }
    if clauses.isEmpty {
      clauses.append("kMDItemFSName == \"*\"")
    }
    return clauses.joined(separator: " && ")
  }

  private func validateScope(_ url: URL) throws -> URL {
    let standardized = url.standardizedFileURL
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDirectory),
      isDirectory.boolValue
    else {
      throw ArisooError.invalidConfig("Spotlight scope is not an existing directory: \(url.path)")
    }
    return standardized
  }

  private func escapePredicateValue(_ raw: String) throws -> String {
    for scalar in raw.unicodeScalars where scalar.value < 0x20 || scalar.value == 0x7F {
      throw ArisooError.invalidData("Spotlight query value contains control characters.")
    }
    return raw
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
  }
}
