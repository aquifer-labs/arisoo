import ArisooCore
import Darwin
import Foundation

/// A revisable memory entry with an optional document evidence pointer.
public struct MemoryEntry: Sendable, Codable {
  public let id: UUID
  public let namespace: String
  public let title: String
  public var content: String
  public let evidenceRef: String?
  public var revision: UUID
  public var archived: Bool

  public init(
    id: UUID = UUID(), namespace: String, title: String, content: String,
    evidenceRef: String? = nil, revision: UUID = UUID(), archived: Bool = false
  ) {
    self.id = id
    self.namespace = namespace
    self.title = title
    self.content = content
    self.evidenceRef = evidenceRef
    self.revision = revision
    self.archived = archived
  }

  enum CodingKeys: String, CodingKey {
    case id, namespace, title, content, revision, archived
    case evidenceRef = "evidence_ref"
  }
}

/// Resolves memory for an already-authorized control-plane session.
public protocol MemoryStoreProvider: Sendable {
  func search(namespace: String?, query: String, archived: Bool) async throws -> [MemoryEntry]
  func revise(id: UUID, revision: UUID, content: String?, archive: Bool) async throws -> MemoryEntry
}

/// Uses a project-local JSON store with atomic revision and cross-process writer exclusion.
public actor FileMemoryStore: MemoryStoreProvider {
  private let file: URL

  public init(file: URL) { self.file = file }

  public func search(namespace: String?, query: String, archived: Bool) throws -> [MemoryEntry] {
    guard query.utf8.count <= 1024, namespace?.utf8.count ?? 0 <= 256 else {
      throw ArisooError.invalidData("Memory search limit exceeded.")
    }
    return Array(try entries().lazy.filter {
      $0.archived == archived
        && (namespace == nil || $0.namespace == namespace || $0.namespace.hasPrefix((namespace ?? "") + "/"))
        && (query.isEmpty || [$0.title, $0.content, $0.namespace].contains {
          $0.localizedCaseInsensitiveContains(query)
        })
    }.prefix(250))
  }

  public func revise(
    id: UUID, revision: UUID, content: String?, archive: Bool
  ) throws -> MemoryEntry {
    guard archive || content?.isEmpty == false, content?.utf8.count ?? 0 <= 16_384 else {
      throw ArisooError.invalidData("Memory revision is empty or too large.")
    }
    let lock = open(file.appendingPathExtension("lock").path,
      O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
    guard lock >= 0 else { throw ArisooError.executionFailed("Memory revision lock is unavailable.") }
    defer { close(lock) }
    guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
      throw ArisooError.executionFailed("Memory is being revised. Reload and retry.")
    }
    var entries = try entries()
    guard let index = entries.firstIndex(where: { $0.id == id && !$0.archived }),
      entries[index].revision == revision
    else { throw ArisooError.invalidData("Memory entry changed. Reload and retry.") }
    if let content { entries[index].content = content }
    entries[index].archived = archive
    entries[index].revision = UUID()
    let data = try JSONEncoder().encode(entries)
    guard data.count <= 8 * 1024 * 1024 else { throw ArisooError.invalidData("Memory store is full.") }
    try AtomicFile.write(data, to: file)
    return entries[index]
  }

  private func entries() throws -> [MemoryEntry] {
    do {
      let attributes = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
      guard attributes.isRegularFile == true, let size = attributes.fileSize, size <= 8 * 1024 * 1024
      else { throw ArisooError.invalidData("Memory store exceeds its size limit.") }
      return try JSONDecoder().decode([MemoryEntry].self, from: Data(contentsOf: file))
    } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
      return []
    }
  }
}
