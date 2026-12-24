import ArisooCore
import Compression
import Foundation
import SQLite3

/// Hard safety bounds enforced while decompressing and decoding Apple Notes payloads.
public struct NotesDecoderLimits: Sendable, Equatable {
  public let maxDecodedBytes: Int
  public let maxLines: Int
  public let maxProtoFields: Int
  public let maxNestingDepth: Int

  public static let `default` = NotesDecoderLimits(
    maxDecodedBytes: 16 * 1024 * 1024,
    maxLines: 100_000,
    maxProtoFields: 100_000,
    maxNestingDepth: 16
  )

  public init(
    maxDecodedBytes: Int = 16 * 1024 * 1024,
    maxLines: Int = 100_000,
    maxProtoFields: Int = 100_000,
    maxNestingDepth: Int = 16
  ) {
    self.maxDecodedBytes = max(1, maxDecodedBytes)
    self.maxLines = max(1, maxLines)
    self.maxProtoFields = max(1, maxProtoFields)
    self.maxNestingDepth = max(1, maxNestingDepth)
  }
}

/// Decoded Apple Notes body content and extracted structural references.
public struct DecodedNoteBody: Sendable, Equatable {
  public let text: String
  public let links: [String]
  public let attachmentIDs: [String]

  public init(text: String, links: [String] = [], attachmentIDs: [String] = []) {
    self.text = text
    self.links = links
    self.attachmentIDs = attachmentIDs
  }
}

/// Read-only clean-room Apple Notes SQLite + gzipped protobuf connector.
///
/// Uses only public `SQLite3`, `Compression`, and `CryptoKit` frameworks.
public struct NotesSource: Sendable {
  public static let defaultDatabaseURL: URL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Group Containers/group.com.apple.notes/NoteStore.sqlite")

  public let databaseURL: URL
  public let limits: NotesDecoderLimits

  public init(
    databaseURL: URL = NotesSource.defaultDatabaseURL,
    limits: NotesDecoderLimits = .default
  ) {
    self.databaseURL = databaseURL
    self.limits = limits
  }

  /// Reads Apple Notes records from `NoteStore.sqlite` via an ephemeral read-only snapshot.
  public func readNotes(includeMarkedRemoved: Bool = true) throws -> [EvidenceRecord] {
    let snapshot = try ReadOnlySQLiteSnapshot.open(sourceURL: databaseURL)
    defer { snapshot.close() }

    guard try snapshot.tableExists("ZICCLOUDSYNCINGOBJECT") else {
      throw ArisooError.invalidData("Notes database is missing ZICCLOUDSYNCINGOBJECT table.")
    }

    let objectColumns = Set(try snapshot.tableColumns("ZICCLOUDSYNCINGOBJECT"))
    guard objectColumns.contains("Z_PK") else {
      throw ArisooError.invalidData("ZICCLOUDSYNCINGOBJECT is missing Z_PK.")
    }

    let hasNoteDataTable = try snapshot.tableExists("ZICNOTEDATA")
    var noteDataByPK: [Int64: Data] = [:]
    var noteDataByNotePK: [Int64: Data] = [:]
    if hasNoteDataTable {
      let dataColumns = Set(try snapshot.tableColumns("ZICNOTEDATA"))
      if dataColumns.contains("ZDATA") {
        let pkCol = dataColumns.contains("Z_PK") ? "Z_PK" : "NULL"
        let noteFKCol = dataColumns.contains("ZNOTE") ? "ZNOTE" : "NULL"
        try snapshot.query("SELECT \(pkCol), \(noteFKCol), ZDATA FROM ZICNOTEDATA") { statement in
          guard let blob = ReadOnlySQLiteSnapshot.columnBlob(statement, index: 2) else { return }
          if let dataPK = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 0) {
            noteDataByPK[dataPK] = blob
          }
          if let notePK = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 1) {
            noteDataByNotePK[notePK] = blob
          }
        }
      }
    }

    func firstExisting(_ candidates: [String]) -> String {
      candidates.first(where: { objectColumns.contains($0) }) ?? "NULL"
    }

    let titleCol = firstExisting(["ZTITLE1", "ZTITLE2", "ZTITLE"])
    let snippetCol = firstExisting(["ZSNIPPET"])
    let idCol = firstExisting(["ZIDENTIFIER"])
    let createdCol = firstExisting(["ZCREATIONDATE3", "ZCREATIONDATE2", "ZCREATIONDATE1"])
    let modifiedCol = firstExisting(["ZMODIFICATIONDATE1", "ZMODIFICATIONDATE"])
    let removedCol = firstExisting(["ZMARKEDFORDELETION"])
    let protectedCol = firstExisting(["ZISPASSWORDPROTECTED"])
    let noteDataFKCol = firstExisting(["ZNOTEDATA"])
    let folderCol = firstExisting(["ZFOLDER"])

    let noteFilter: String
    if objectColumns.contains("ZNOTEDATA") {
      noteFilter = "WHERE ZNOTEDATA IS NOT NULL"
    } else if objectColumns.contains("ZTITLE1") {
      noteFilter = "WHERE ZTITLE1 IS NOT NULL"
    } else {
      noteFilter = ""
    }

    let sql = """
      SELECT
        Z_PK,
        \(idCol),
        \(titleCol),
        \(snippetCol),
        \(createdCol),
        \(modifiedCol),
        \(removedCol),
        \(protectedCol),
        \(noteDataFKCol),
        \(folderCol)
      FROM ZICCLOUDSYNCINGOBJECT
      \(noteFilter)
      ORDER BY Z_PK
      """

    var records: [EvidenceRecord] = []
    try snapshot.query(sql) { statement in
      let notePK = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 0) ?? -1
      let identifier = ReadOnlySQLiteSnapshot.columnText(statement, index: 1) ?? String(notePK)
      let title = ReadOnlySQLiteSnapshot.columnText(statement, index: 2) ?? ""
      let snippet = ReadOnlySQLiteSnapshot.columnText(statement, index: 3) ?? ""
      let createdAt = EvidenceRecord.dateFromCoreDataEpoch(
        ReadOnlySQLiteSnapshot.columnDouble(statement, index: 4)
      )
      let modifiedAt = EvidenceRecord.dateFromCoreDataEpoch(
        ReadOnlySQLiteSnapshot.columnDouble(statement, index: 5)
      )
      let isRemoved = (ReadOnlySQLiteSnapshot.columnInt64(statement, index: 6) ?? 0) != 0
      if isRemoved && !includeMarkedRemoved {
        return
      }
      let isProtected = (ReadOnlySQLiteSnapshot.columnInt64(statement, index: 7) ?? 0) != 0
      let noteDataFK = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 8)
      let folderPK = ReadOnlySQLiteSnapshot.columnInt64(statement, index: 9)

      var bodyText = ""
      var links: [String] = []
      var attachmentIDs: [String] = []
      var decodeError: String?

      if !isProtected {
        let compressed = noteDataFK.flatMap { noteDataByPK[$0] } ?? noteDataByNotePK[notePK]
        if let compressed, !compressed.isEmpty {
          do {
            let decoded = try Self.decodeNoteData(compressed, limits: limits)
            bodyText = decoded.text
            links = decoded.links
            attachmentIDs = decoded.attachmentIDs
          } catch {
            decodeError = error.localizedDescription
          }
        }
      }

      var metadata: [String: JSONValue] = [
        "password_protected": .bool(isProtected),
        "marked_removed": .bool(isRemoved),
        "links": .array(links.map(JSONValue.string)),
        "attachments": .array(attachmentIDs.map(JSONValue.string)),
      ]
      if !isProtected, !snippet.isEmpty {
        metadata["snippet"] = .string(snippet)
      }
      if let folderPK {
        metadata["folder_pk"] = .integer(folderPK)
      }
      if let decodeError {
        metadata["decode_error"] = .string(decodeError)
      }

      let hashSource = bodyText + "\n" + title
      let encodedID =
        identifier.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? identifier
      records.append(
        EvidenceRecord(
          sourceSystem: "apple_notes",
          sourceID: identifier,
          title: title,
          body: bodyText,
          contentHash: EvidenceRecord.sha256Hex(hashSource),
          uri: "notes://showNote?identifier=\(encodedID)",
          createdAt: createdAt,
          modifiedAt: modifiedAt,
          isDeleted: isRemoved,
          metadata: metadata
        )
      )
    }

    return records
  }

  /// Decompresses a gzip or zlib `ZDATA` blob and decodes the bounded protobuf note payload.
  public static func decodeNoteData(
    _ compressedData: Data,
    limits: NotesDecoderLimits = .default
  ) throws -> DecodedNoteBody {
    let decompressed = try decompressBounded(compressedData, maxBytes: limits.maxDecodedBytes)
    var decoder = NotesProtoDecoder(data: decompressed, limits: limits)
    return try decoder.decode()
  }

  /// Decompresses gzip (RFC 1952) or zlib (RFC 1950) data with a strict output byte ceiling.
  public static func decompressBounded(_ input: Data, maxBytes: Int) throws -> Data {
    guard !input.isEmpty else {
      throw ArisooError.invalidData("Empty compressed Notes payload.")
    }
    let deflateSlice = try stripContainerHeader(from: input)
    guard !deflateSlice.isEmpty else {
      throw ArisooError.invalidData("Truncated compressed Notes payload.")
    }

    let sentinel = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
    sentinel.initialize(to: 0)
    defer { sentinel.deallocate() }
    var stream = compression_stream(
      dst_ptr: sentinel,
      dst_size: 0,
      src_ptr: sentinel,
      src_size: 0,
      state: nil
    )
    let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
    guard initStatus == COMPRESSION_STATUS_OK else {
      throw ArisooError.executionFailed("Compression stream init failed.")
    }
    defer { compression_stream_destroy(&stream) }

    let chunkSize = 64 * 1024
    var scratch = [UInt8](repeating: 0, count: chunkSize)
    var output = Data()

    let finalStatus: compression_status = try deflateSlice.withUnsafeBytes { rawSource in
      guard let baseSource = rawSource.bindMemory(to: UInt8.self).baseAddress else {
        throw ArisooError.invalidData("Missing deflate payload bytes.")
      }
      stream.src_ptr = baseSource
      stream.src_size = rawSource.count

      while true {
        let stepStatus: compression_status = scratch.withUnsafeMutableBufferPointer { buffer in
          guard let dstBase = buffer.baseAddress else { return COMPRESSION_STATUS_ERROR }
          stream.dst_ptr = dstBase
          stream.dst_size = buffer.count
          return compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
        }

        let produced = chunkSize - stream.dst_size
        if produced > 0 {
          if output.count + produced > maxBytes {
            throw ArisooError.invalidData(
              "Notes payload exceeds maximum decompressed limit (\(maxBytes) bytes)."
            )
          }
          output.append(contentsOf: scratch[0..<produced])
        }

        switch stepStatus {
        case COMPRESSION_STATUS_END:
          return stepStatus
        case COMPRESSION_STATUS_OK:
          if produced == 0 && stream.src_size == 0 {
            throw ArisooError.invalidData("Unexpected end of compressed Notes stream.")
          }
          continue
        default:
          throw ArisooError.invalidData("Failed to decompress Notes payload.")
        }
      }
    }

    guard finalStatus == COMPRESSION_STATUS_END else {
      throw ArisooError.invalidData("Incomplete compressed Notes payload.")
    }
    return output
  }

  private static func stripContainerHeader(from data: Data) throws -> Data {
    let bytes = [UInt8](data)
    // RFC 1952 gzip header (1f 8b)
    if bytes.count >= 10, bytes[0] == 0x1F, bytes[1] == 0x8B {
      guard bytes[2] == 8 else {
        throw ArisooError.invalidData("Unsupported gzip compression method.")
      }
      let flags = bytes[3]
      var offset = 10
      if (flags & 0x04) != 0 {
        guard offset + 2 <= bytes.count else {
          throw ArisooError.invalidData("Truncated gzip extra field.")
        }
        let extraLen = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
        offset += 2 + extraLen
      }
      if (flags & 0x08) != 0 {
        while offset < bytes.count && bytes[offset] != 0 { offset += 1 }
        offset += 1
      }
      if (flags & 0x10) != 0 {
        while offset < bytes.count && bytes[offset] != 0 { offset += 1 }
        offset += 1
      }
      if (flags & 0x02) != 0 {
        offset += 2
      }
      guard offset < bytes.count - 8 else {
        throw ArisooError.invalidData("Truncated gzip payload body.")
      }
      return data.subdata(in: offset..<(bytes.count - 8))
    }

    // RFC 1950 zlib header (CMF/FLG where (CMF << 8 | FLG) % 31 == 0 and CM == 8)
    if bytes.count >= 6, (bytes[0] & 0x0F) == 8, ((Int(bytes[0]) << 8) | Int(bytes[1])) % 31 == 0 {
      var offset = 2
      if (bytes[1] & 0x20) != 0 {
        offset += 4
      }
      guard offset <= bytes.count - 4 else {
        throw ArisooError.invalidData("Truncated zlib payload body.")
      }
      return data.subdata(in: offset..<(bytes.count - 4))
    }

    throw ArisooError.invalidData("Unsupported Notes payload compression header.")
  }
}

private struct NotesProtoDecoder {
  private let bytes: [UInt8]
  private let limits: NotesDecoderLimits
  private var fieldCount = 0
  private var text = ""
  private var links: [String] = []
  private var attachmentIDs: [String] = []

  init(data: Data, limits: NotesDecoderLimits) {
    self.bytes = [UInt8](data)
    self.limits = limits
  }

  mutating func decode() throws -> DecodedNoteBody {
    try parseMessage(range: 0..<bytes.count, depth: 0) { decoder, fieldNumber, wireType, value in
      // Outer NoteStoreProto: field 2 = Document message.
      if fieldNumber == 2, wireType == 2, let range = value.range {
        try decoder.parseDocument(range: range, depth: 1)
      }
    }
    return DecodedNoteBody(text: text, links: links, attachmentIDs: attachmentIDs)
  }

  private mutating func parseDocument(range: Range<Int>, depth: Int) throws {
    try parseMessage(range: range, depth: depth) { decoder, fieldNumber, wireType, value in
      // Document: field 3 = Note message.
      if fieldNumber == 3, wireType == 2, let subrange = value.range {
        try decoder.parseNote(range: subrange, depth: depth + 1)
      }
    }
  }

  private mutating func parseNote(range: Range<Int>, depth: Int) throws {
    try parseMessage(range: range, depth: depth) { decoder, fieldNumber, wireType, value in
      guard wireType == 2, let subrange = value.range else { return }
      if fieldNumber == 2 {
        let decodedText = String(decoding: decoder.bytes[subrange], as: UTF8.self)
        let lineCount = decodedText.reduce(into: 1) { count, char in
          if char == "\n" { count += 1 }
        }
        guard lineCount <= decoder.limits.maxLines else {
          throw ArisooError.invalidData(
            "Notes text exceeds maximum line limit (\(decoder.limits.maxLines))."
          )
        }
        decoder.text = decodedText
      } else if fieldNumber == 5 {
        try decoder.parseAttributeRun(range: subrange, depth: depth + 1)
      }
    }
  }

  private mutating func parseAttributeRun(range: Range<Int>, depth: Int) throws {
    try parseMessage(range: range, depth: depth) { decoder, fieldNumber, wireType, value in
      guard wireType == 2, let subrange = value.range else { return }
      if fieldNumber == 9 {
        let link = String(decoding: decoder.bytes[subrange], as: UTF8.self)
        if !link.isEmpty {
          decoder.links.append(link)
        }
      } else if fieldNumber == 12 {
        try decoder.parseAttachmentInfo(range: subrange, depth: depth + 1)
      }
    }
  }

  private mutating func parseAttachmentInfo(range: Range<Int>, depth: Int) throws {
    try parseMessage(range: range, depth: depth) { decoder, fieldNumber, wireType, value in
      if fieldNumber == 1, wireType == 2, let subrange = value.range {
        let identifier = String(decoding: decoder.bytes[subrange], as: UTF8.self)
        if !identifier.isEmpty {
          decoder.attachmentIDs.append(identifier)
        }
      }
    }
  }

  private mutating func parseMessage(
    range: Range<Int>,
    depth: Int,
    onField: (inout NotesProtoDecoder, UInt64, UInt64, ProtoFieldValue) throws -> Void
  ) throws {
    guard depth <= limits.maxNestingDepth else {
      throw ArisooError.invalidData(
        "Notes protobuf exceeds maximum nesting depth (\(limits.maxNestingDepth))."
      )
    }
    var index = range.lowerBound
    while index < range.upperBound {
      fieldCount += 1
      guard fieldCount <= limits.maxProtoFields else {
        throw ArisooError.invalidData(
          "Notes protobuf exceeds maximum field limit (\(limits.maxProtoFields))."
        )
      }

      let tag = try readVarint(index: &index, end: range.upperBound)
      let fieldNumber = tag >> 3
      let wireType = tag & 0x07
      guard fieldNumber > 0 else {
        throw ArisooError.invalidData("Invalid protobuf field number 0.")
      }

      let value: ProtoFieldValue
      switch wireType {
      case 0:
        _ = try readVarint(index: &index, end: range.upperBound)
        value = .skip
      case 1:
        guard index + 8 <= range.upperBound else {
          throw ArisooError.invalidData("Truncated 64-bit protobuf field.")
        }
        index += 8
        value = .skip
      case 2:
        let length = try readVarint(index: &index, end: range.upperBound)
        guard let intLength = Int(exactly: length), index + intLength <= range.upperBound else {
          throw ArisooError.invalidData("Truncated length-delimited protobuf field.")
        }
        let subrange = index..<(index + intLength)
        index += intLength
        value = .lengthDelimited(subrange)
      case 5:
        guard index + 4 <= range.upperBound else {
          throw ArisooError.invalidData("Truncated 32-bit protobuf field.")
        }
        index += 4
        value = .skip
      default:
        throw ArisooError.invalidData("Unsupported protobuf wire type \(wireType).")
      }

      try onField(&self, fieldNumber, wireType, value)
    }
  }

  private func readVarint(index: inout Int, end: Int) throws -> UInt64 {
    var result: UInt64 = 0
    var shift: UInt64 = 0
    while true {
      guard index < end else {
        throw ArisooError.invalidData("Truncated protobuf varint.")
      }
      let byte = bytes[index]
      index += 1
      result |= UInt64(byte & 0x7F) << shift
      if (byte & 0x80) == 0 {
        return result
      }
      shift += 7
      guard shift < 64 else {
        throw ArisooError.invalidData("Protobuf varint overflow.")
      }
    }
  }
}

private enum ProtoFieldValue {
  case skip
  case lengthDelimited(Range<Int>)

  var range: Range<Int>? {
    guard case .lengthDelimited(let range) = self else { return nil }
    return range
  }
}
