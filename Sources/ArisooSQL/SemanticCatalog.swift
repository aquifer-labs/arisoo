import ArisooCore
import CryptoKit
import Foundation

/// Project-owned semantic terms and pinned metric queries.
public struct SemanticCatalog: Sendable {
  public struct Entry: Codable, Sendable {
    public enum Classification: String, Codable, Sendable {
      case `public`, internalUse = "internal", nda, restricted
    }

    public let id: String
    public let title: String
    public let description: String
    public let tenant: String
    public let domain: String
    public let classification: Classification
    public let sqlFile: String?
    public let sqlSHA256: String?
    public let parameters: [String]?
    public let model: String?

    enum CodingKeys: String, CodingKey {
      case id, title, description, tenant, domain, classification, parameters, model
      case sqlFile = "sql_file"
      case sqlSHA256 = "sql_sha256"
    }

    /// Backing `schema.table` (or `catalog.schema.table`) from explicit `model` or `Model: ...` doc note.
    public var targetModel: String? {
      if let explicit = model?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
        return explicit
      }
      let pattern = #/\bModel:\s*([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*){1,2})/#
      return description.firstMatch(of: pattern).map { String($0.output.1) }
    }

    /// Emits a valid catalog-qualified preview query for Workbench.
    public func previewSQL(catalogAlias: String, limit: Int = 100) -> String? {
      guard let target = targetModel else { return nil }
      let parts = target.split(separator: ".").map(String.init)
      let qualifiedParts: [String]
      if parts.count == 3 {
        qualifiedParts = parts
      } else if parts.count == 2 {
        qualifiedParts = [catalogAlias] + parts
      } else {
        return nil
      }
      let rendered = qualifiedParts.map(Self.formatIdentifier).joined(separator: ".")
      return "SELECT * FROM \(rendered) LIMIT \(max(1, limit));"
    }

    private static func formatIdentifier(_ name: String) -> String {
      if name.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) != nil {
        return name
      }
      return "\"\(name.replacing("\"", with: "\"\""))\""
    }
  }

  private let directory: URL
  public let entries: [Entry]

  public init(directory: URL) throws {
    self.directory = directory.resolvingSymlinksInPath()
    guard FileManager.default.fileExists(atPath: directory.path) else {
      entries = []
      return
    }
    let urls = try FileManager.default.contentsOfDirectory(
      at: self.directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
      options: [.skipsHiddenFiles])
    var terms: [Entry] = []
    var identities = Set<[String]>()
    for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
    where ["json", "yaml", "yml"].contains(url.pathExtension.lowercased()) {
      let attributes = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
      let resolved = url.resolvingSymlinksInPath()
      guard attributes.isSymbolicLink != true,
        resolved.path.hasPrefix(self.directory.path + "/"),
        attributes.isRegularFile == true,
        let size = attributes.fileSize, size <= 1024 * 1024
      else { throw ArisooError.invalidConfig("Invalid semantic manifest file.") }
      let data = try Data(contentsOf: url)
      let manifest: [Entry]
      if data.first(where: { ![9, 10, 13, 32].contains($0) }) == 91 {
        manifest = try JSONDecoder().decode([Entry].self, from: data)
      } else {
        manifest = [try JSONDecoder().decode(Entry.self, from: data)]
      }
      for term in manifest {
        guard TenantScope.isValidIdentifier(term.tenant), TenantScope.isValidIdentifier(term.domain),
          term.id.wholeMatch(of: /[a-z][a-z0-9_.-]{0,127}/) != nil,
          !term.title.isEmpty, term.title.utf8.count <= 256, term.description.utf8.count <= 4096,
          identities.insert([term.tenant, term.domain, term.id]).inserted
        else { throw ArisooError.invalidConfig("Invalid or duplicate semantic entry.") }
        terms.append(term)
      }
    }
    entries = terms.sorted { ($0.id, $0.tenant, $0.domain) < ($1.id, $1.tenant, $1.domain) }
  }

  public func visible(tenant: String, domain: String) -> [Entry] {
    var byID: [String: Entry] = [:]
    for entry in entries where entry.domain == domain {
      if entry.tenant == tenant {
        byID[entry.id] = entry
      } else if tenant != "shared", entry.tenant == "shared",
        entry.classification == .public || entry.classification == .internalUse
      {
        if byID[entry.id] == nil {
          byID[entry.id] = entry
        }
      }
    }
    return byID.values.sorted { ($0.id, $0.tenant, $0.domain) < ($1.id, $1.tenant, $1.domain) }
  }

  /// Loads a regular SQL file limited to the semantic directory and verifies its SHA-256 pin.
  public func verifiedSQL(for entry: Entry) throws -> String {
    guard let file = entry.sqlFile, let digest = entry.sqlSHA256,
      !file.hasPrefix("/"), !file.split(separator: "/").contains(".."), file.hasSuffix(".sql"),
      digest.wholeMatch(of: /[0-9a-f]{64}/) != nil
    else { throw ArisooError.invalidConfig("Metric SQL requires a relative file and SHA-256 pin.") }
    let url = directory.appending(path: file).resolvingSymlinksInPath()
    let attributes = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
    guard url.path.hasPrefix(directory.path + "/"), attributes.isRegularFile == true,
      let size = attributes.fileSize, size <= 256 * 1024,
      try DocumentExtractor.digest(of: url) == digest
    else { throw ArisooError.invalidData("Metric SQL did not match its verified definition.") }
    let bytes = try Data(contentsOf: url)
    guard SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == digest,
      let sql = String(data: bytes, encoding: .utf8), !sql.utf8.contains(0)
    else { throw ArisooError.invalidData("Metric SQL did not match its verified definition.") }
    return sql
  }

  /// Instance-wide glossary export requires explicit public classification and shared ownership.
  public func publicGlossary() throws -> [String: String] {
    let restricted = entries.filter { $0.classification == .nda || $0.classification == .restricted }
    let restrictedIDs = Set(restricted.map(\.id))
    let restrictedTitles = Set(restricted.map { $0.title.precomposedStringWithCanonicalMapping.lowercased() })
    var glossary: [String: String] = [:]
    for entry in entries where entry.tenant == "shared" && entry.classification == .public {
      guard !restrictedIDs.contains(entry.id),
        !restrictedTitles.contains(entry.title.precomposedStringWithCanonicalMapping.lowercased())
      else { throw ArisooError.invalidConfig("A glossary entry conflicts with a restricted term.") }
      guard glossary.updateValue(entry.description, forKey: entry.title) == nil else {
        throw ArisooError.invalidConfig("Duplicate public glossary term.")
      }
    }
    return glossary
  }
}
