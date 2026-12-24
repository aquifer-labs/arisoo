import ArisooCore
import Foundation
import SQLite3

/// Read-only Clean-Room Bear SQLite connector emitting `EvidenceRecord` items.
///
/// Uses only public `SQLite3` and `CryptoKit` APIs through `ReadOnlySQLiteSnapshot`.
/// Never modifies the source Bear database or copies attachment binaries.
public struct BearSource: Sendable {
  public static let defaultDatabaseURL: URL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(
      "Library/Group Containers/9K33E3U3T4.net.shinyfrog.bear/Application Data/database.sqlite"
    )

  public let databaseURL: URL

  public init(databaseURL: URL = BearSource.defaultDatabaseURL) {
    self.databaseURL = databaseURL
  }

  /// Reads all non-permanently-removed Bear notes as `EvidenceRecord` values.
  public func readNotes(includeTrashed: Bool = true) throws -> [EvidenceRecord] {
    let snapshot = try ReadOnlySQLiteSnapshot.open(sourceURL: databaseURL)
    defer { snapshot.close() }

    guard try snapshot.tableExists("ZSFNOTE") else {
      throw ArisooError.invalidData("Bear database is missing ZSFNOTE table.")
    }

    let noteColumns = Set(try snapshot.tableColumns("ZSFNOTE"))
    guard noteColumns.contains("Z_PK"), noteColumns.contains("ZUNIQUEIDENTIFIER") else {
      throw ArisooError.invalidData("Bear ZSFNOTE table is missing required key columns.")
    }

    let tagsByNote = try loadTagsByNote(snapshot: snapshot)
    let attachmentsByNote = try loadAttachmentsByNote(snapshot: snapshot)

    func col(_ name: String) -> String {
      noteColumns.contains(name) ? name : "NULL"
    }

    let sql = """
      SELECT
        Z_PK,
        ZUNIQUEIDENTIFIER,
        \(col("ZTITLE")),
        \(col("ZTEXT")),
        \(col("ZSUBTITLE")),
        \(col("ZCREATIONDATE")),
        \(col("ZMODIFICATIONDATE")),
        \(col("ZTRASHED")),
        \(col("ZARCHIVED")),
        \(col("ZPINNED")),
        \(col("ZENCRYPTED")),
        \(col("ZPERMANENTLYDELETED")),
        \(col("ZVERSION"))
      FROM ZSFNOTE
      ORDER BY Z_PK
      """

    var records: [EvidenceRecord] = []
    try snapshot.query(sql) { statement in
      let pk = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 0) ?? -1
      guard let uuid = ReadOnlySQLiteSnapshot.columnText(statement, index: 1), !uuid.isEmpty else {
        return
      }
      let permanentlyGone = (ReadOnlySQLiteSnapshot.columnInt64(statement, index: 11) ?? 0) != 0
      if permanentlyGone {
        return
      }

      let isTrashed = (ReadOnlySQLiteSnapshot.columnInt64(statement, index: 7) ?? 0) != 0
      if isTrashed && !includeTrashed {
        return
      }

      let title = ReadOnlySQLiteSnapshot.columnText(statement, index: 2) ?? ""
      let rawText = ReadOnlySQLiteSnapshot.columnText(statement, index: 3) ?? ""
      let subtitle = ReadOnlySQLiteSnapshot.columnText(statement, index: 4)
      let createdAt = EvidenceRecord.dateFromCoreDataEpoch(
        ReadOnlySQLiteSnapshot.columnDouble(statement, index: 5)
      )
      let modifiedAt = EvidenceRecord.dateFromCoreDataEpoch(
        ReadOnlySQLiteSnapshot.columnDouble(statement, index: 6)
      )
      let isArchived = (ReadOnlySQLiteSnapshot.columnInt64(statement, index: 8) ?? 0) != 0
      let isPinned = (ReadOnlySQLiteSnapshot.columnInt64(statement, index: 9) ?? 0) != 0
      let isEncrypted = (ReadOnlySQLiteSnapshot.columnInt64(statement, index: 10) ?? 0) != 0
      let bearVersion = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 12)

      // Never expose body text for encrypted notes; emit metadata only.
      let normalizedBody = isEncrypted ? "" : normalizeLineEndings(rawText)
      let tags = (tagsByNote[pk] ?? []).sorted()
      let hashInput = normalizedBody + "\n" + title + "\n" + tags.joined(separator: "\n")
      let contentHash = EvidenceRecord.sha256Hex(hashInput)

      let attachments = attachmentsByNote[pk] ?? []
      var metadata: [String: JSONValue] = [
        "tags": .array(tags.map(JSONValue.string)),
        "pinned": .bool(isPinned),
        "archived": .bool(isArchived),
        "trashed": .bool(isTrashed),
        "encrypted": .bool(isEncrypted),
        "attachments": .array(attachments.map(\.jsonValue)),
      ]
      if let subtitle, !subtitle.isEmpty, !isEncrypted {
        metadata["subtitle"] = .string(subtitle)
      }
      if let bearVersion {
        metadata["bear_version"] = .integer(bearVersion)
      }

      let encodedUUID = uuid.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? uuid
      records.append(
        EvidenceRecord(
          sourceSystem: "bear",
          sourceID: uuid,
          title: title,
          body: normalizedBody,
          contentHash: contentHash,
          uri: "bear://x-callback-url/open-note?id=\(encodedUUID)",
          createdAt: createdAt,
          modifiedAt: modifiedAt,
          isDeleted: isTrashed,
          metadata: metadata
        )
      )
    }

    return records
  }

  private func loadTagsByNote(snapshot: ReadOnlySQLiteSnapshot) throws -> [Int64: [String]] {
    guard try snapshot.tableExists("ZSFNOTETAG") else { return [:] }
    let tagColumns = Set(try snapshot.tableColumns("ZSFNOTETAG"))
    guard tagColumns.contains("Z_PK"), tagColumns.contains("ZTITLE") else { return [:] }

    let joinTable = try findTagJoinTable(snapshot: snapshot)
    guard let joinTable else { return [:] }

    let joinColumns = try snapshot.tableColumns(joinTable)
    guard
      let noteFK = joinColumns.first(where: { $0.uppercased().contains("NOTE") }),
      let tagFK = joinColumns.first(where: { $0.uppercased().contains("TAG") })
    else {
      return [:]
    }

    var tagTitles: [Int64: String] = [:]
    try snapshot.query("SELECT Z_PK, ZTITLE FROM ZSFNOTETAG") { statement in
      guard let pk = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 0),
        let title = ReadOnlySQLiteSnapshot.columnText(statement, index: 1),
        !title.isEmpty
      else {
        return
      }
      tagTitles[pk] = title
    }

    var mapping: [Int64: Set<String>] = [:]
    let sql = "SELECT \(noteFK), \(tagFK) FROM \(joinTable)"
    try snapshot.query(sql) { statement in
      guard let notePK = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 0),
        let tagPK = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 1),
        let title = tagTitles[tagPK]
      else {
        return
      }
      mapping[notePK, default: []].insert(title)
    }

    return mapping.mapValues { Array($0).sorted() }
  }

  private func findTagJoinTable(snapshot: ReadOnlySQLiteSnapshot) throws -> String? {
    if try snapshot.tableExists("Z_5TAGS") {
      return "Z_5TAGS"
    }
    let candidates = try snapshot.tableNames(like: "Z_%TAGS")
    return candidates.first
  }

  private func loadAttachmentsByNote(
    snapshot: ReadOnlySQLiteSnapshot
  ) throws -> [Int64: [BearAttachment]] {
    guard try snapshot.tableExists("ZSFNOTEFILE") else { return [:] }
    let columns = Set(try snapshot.tableColumns("ZSFNOTEFILE"))
    guard columns.contains("ZNOTE") else { return [:] }

    func col(_ name: String) -> String {
      columns.contains(name) ? name : "NULL"
    }

    let sql = """
      SELECT
        ZNOTE,
        \(col("ZUNIQUEIDENTIFIER")),
        \(col("ZFILENAME")),
        \(col("ZFILESIZE"))
      FROM ZSFNOTEFILE
      """

    var attachments: [Int64: [BearAttachment]] = [:]
    try snapshot.query(sql) { statement in
      guard let notePK = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 0) else { return }
      let uuid = ReadOnlySQLiteSnapshot.columnText(statement, index: 1) ?? ""
      let filename = ReadOnlySQLiteSnapshot.columnText(statement, index: 2) ?? ""
      let size = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 3)
      attachments[notePK, default: []].append(
        BearAttachment(uuid: uuid, filename: filename, size: size)
      )
    }
    return attachments
  }

  private func normalizeLineEndings(_ value: String) -> String {
    value.replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
  }
}

private struct BearAttachment {
  let uuid: String
  let filename: String
  let size: Int64?

  var jsonValue: JSONValue {
    var dict: [String: JSONValue] = [
      "uuid": .string(uuid),
      "filename": .string(filename),
    ]
    if let size {
      dict["size"] = .integer(size)
    }
    return .object(dict)
  }
}
