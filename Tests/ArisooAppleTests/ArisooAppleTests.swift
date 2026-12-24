import ArisooCore
import Compression
import Darwin
import Foundation
import SQLite3
import Testing

@testable import ArisooApple

@Suite
struct ArisooAppleTests {
  @Test
  func bearSourceReadsNotesMetadataTagsAndSkipsEncryptedAndRemoved() throws {
    let tempDir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let dbURL = tempDir.appendingPathComponent("database.sqlite")

    let coreDataCreated = 700_000_000.0
    let coreDataModified = 700_003_600.0
    let expectedCreated = Date(timeIntervalSince1970: coreDataCreated + 978_307_200.0)
    let expectedModified = Date(timeIntervalSince1970: coreDataModified + 978_307_200.0)

    try buildSQLiteDB(at: dbURL, statements: [
      """
      CREATE TABLE ZSFNOTE (
        Z_PK INTEGER PRIMARY KEY,
        ZUNIQUEIDENTIFIER TEXT,
        ZTITLE TEXT,
        ZTEXT TEXT,
        ZSUBTITLE TEXT,
        ZCREATIONDATE REAL,
        ZMODIFICATIONDATE REAL,
        ZTRASHED INTEGER,
        ZARCHIVED INTEGER,
        ZPINNED INTEGER,
        ZENCRYPTED INTEGER,
        ZPERMANENTLYDELETED INTEGER,
        ZVERSION INTEGER
      )
      """,
      """
      CREATE TABLE ZSFNOTETAG (
        Z_PK INTEGER PRIMARY KEY,
        ZTITLE TEXT
      )
      """,
      "CREATE TABLE Z_5TAGS (Z_5NOTES INTEGER, Z_14TAGS INTEGER)",
      """
      CREATE TABLE ZSFNOTEFILE (
        Z_PK INTEGER PRIMARY KEY,
        ZNOTE INTEGER,
        ZUNIQUEIDENTIFIER TEXT,
        ZFILENAME TEXT,
        ZFILESIZE INTEGER
      )
      """,
      "INSERT INTO ZSFNOTETAG (Z_PK, ZTITLE) VALUES (1, 'work/spec'), (2, 'alpha')",
      """
      INSERT INTO ZSFNOTE VALUES
        (1, 'uuid-normal', 'Normal', 'Line 1\r\nLine 2', 'Sub', \(coreDataCreated), \(coreDataModified), 0, 0, 1, 0, 0, 3),
        (2, 'uuid-secret', 'Locked', 'TOP SECRET BODY', NULL, \(coreDataCreated), \(coreDataModified), 0, 0, 0, 1, 0, 2),
        (3, 'uuid-trashed', 'Old', 'Trash body', NULL, \(coreDataCreated), \(coreDataModified), 1, 0, 0, 0, 0, 1),
        (4, 'uuid-gone', 'Gone', 'Should skip', NULL, \(coreDataCreated), \(coreDataModified), 1, 0, 0, 0, 1, 1)
      """,
      "INSERT INTO Z_5TAGS VALUES (1, 1), (1, 2)",
      "INSERT INTO ZSFNOTEFILE VALUES (10, 1, 'file-1', 'diagram.pdf', 4096)",
    ])

    let source = BearSource(databaseURL: dbURL)
    let all = try source.readNotes(includeTrashed: true)
    #expect(all.count == 3)

    let normal = try #require(all.first { $0.sourceID == "uuid-normal" })
    #expect(normal.sourceSystem == "bear")
    #expect(normal.title == "Normal")
    #expect(normal.body == "Line 1\nLine 2")
    #expect(normal.uri == "bear://x-callback-url/open-note?id=uuid-normal")
    #expect(normal.createdAt == expectedCreated)
    #expect(normal.modifiedAt == expectedModified)
    #expect(normal.isDeleted == false)
    #expect(normal.contentHash == EvidenceRecord.sha256Hex("Line 1\nLine 2\nNormal\nalpha\nwork/spec"))
    #expect(normal.metadata["tags"] == .array([.string("alpha"), .string("work/spec")]))
    #expect(normal.metadata["pinned"] == .bool(true))
    #expect(normal.metadata["encrypted"] == .bool(false))
    #expect(normal.metadata["bear_version"] == .integer(3))
    let attachments = try #require(normal.metadata["attachments"]?.arrayValue)
    #expect(attachments.count == 1)
    #expect(attachments[0].objectValue?["filename"] == .string("diagram.pdf"))

    let secret = try #require(all.first { $0.sourceID == "uuid-secret" })
    #expect(secret.body.isEmpty)
    #expect(secret.metadata["encrypted"] == .bool(true))
    #expect(!secret.contentHash.isEmpty)

    let trashed = try #require(all.first { $0.sourceID == "uuid-trashed" })
    #expect(trashed.isDeleted == true)
    #expect(trashed.metadata["trashed"] == .bool(true))

    let activeOnly = try source.readNotes(includeTrashed: false)
    #expect(activeOnly.map(\.sourceID) == ["uuid-normal", "uuid-secret"])
  }

  @Test
  func bearSourceDiscoversDynamicJoinTableName() throws {
    let tempDir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let dbURL = tempDir.appendingPathComponent("database.sqlite")

    try buildSQLiteDB(at: dbURL, statements: [
      "CREATE TABLE ZSFNOTE (Z_PK INTEGER PRIMARY KEY, ZUNIQUEIDENTIFIER TEXT, ZTITLE TEXT, ZTEXT TEXT)",
      "CREATE TABLE ZSFNOTETAG (Z_PK INTEGER PRIMARY KEY, ZTITLE TEXT)",
      "CREATE TABLE Z_9TAGS (Z_9NOTES INTEGER, Z_21TAGS INTEGER)",
      "INSERT INTO ZSFNOTE VALUES (1, 'n1', 'Dynamic', 'Body')",
      "INSERT INTO ZSFNOTETAG VALUES (5, 'research')",
      "INSERT INTO Z_9TAGS VALUES (1, 5)",
    ])

    let notes = try BearSource(databaseURL: dbURL).readNotes()
    #expect(notes.count == 1)
    #expect(notes[0].metadata["tags"] == .array([.string("research")]))
  }

  @Test
  func notesSourceDecodesGzippedProtobufAndSkipsProtected() throws {
    let tempDir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let dbURL = tempDir.appendingPathComponent("NoteStore.sqlite")

    let protoPayload = makeNotesProto(
      text: "Hello Apple Notes\nSecond line",
      link: "https://example.org/spec",
      attachmentID: "att-123"
    )
    let gzipped = try gzipCompress(protoPayload)

    let secretProto = makeNotesProto(text: "PRIVATE PASSWORD NOTE")
    let secretGzipped = try gzipCompress(secretProto)

    try buildSQLiteDBWithBlobs(at: dbURL, schema: [
      """
      CREATE TABLE ZICCLOUDSYNCINGOBJECT (
        Z_PK INTEGER PRIMARY KEY,
        ZIDENTIFIER TEXT,
        ZTITLE1 TEXT,
        ZSNIPPET TEXT,
        ZCREATIONDATE3 REAL,
        ZMODIFICATIONDATE1 REAL,
        ZMARKEDFORDELETION INTEGER,
        ZISPASSWORDPROTECTED INTEGER,
        ZNOTEDATA INTEGER,
        ZFOLDER INTEGER
      )
      """,
      "CREATE TABLE ZICNOTEDATA (Z_PK INTEGER PRIMARY KEY, ZNOTE INTEGER, ZDATA BLOB)",
      """
      INSERT INTO ZICCLOUDSYNCINGOBJECT VALUES
        (1, 'note-uuid-1', 'Meeting Notes', 'Hello Apple Notes', 750000000.0, 750000100.0, 0, 0, 10, 2),
        (2, 'note-uuid-2', 'Locked Note', 'Hidden', 750000000.0, 750000100.0, 0, 1, 11, 2)
      """,
    ], blobs: [
      (pk: 10, notePK: 1, data: gzipped),
      (pk: 11, notePK: 2, data: secretGzipped),
    ])

    let records = try NotesSource(databaseURL: dbURL).readNotes()
    #expect(records.count == 2)

    let first = try #require(records.first { $0.sourceID == "note-uuid-1" })
    #expect(first.sourceSystem == "apple_notes")
    #expect(first.uri == "notes://showNote?identifier=note-uuid-1")
    #expect(first.body == "Hello Apple Notes\nSecond line")
    #expect(first.metadata["links"] == .array([.string("https://example.org/spec")]))
    #expect(first.metadata["attachments"] == .array([.string("att-123")]))
    #expect(first.metadata["password_protected"] == .bool(false))
    #expect(first.createdAt == Date(timeIntervalSince1970: 750_000_000.0 + 978_307_200.0))

    let locked = try #require(records.first { $0.sourceID == "note-uuid-2" })
    #expect(locked.body.isEmpty)
    #expect(locked.metadata["password_protected"] == .bool(true))
    #expect(locked.metadata["snippet"] == nil)
  }

  @Test
  func notesSourceRejectsZipBombOver16MiB() throws {
    // 17 MiB of zero bytes compresses down to a few kilobytes.
    let bomb = Data(count: 17 * 1024 * 1024)
    let compressed = try gzipCompress(bomb)
    #expect(compressed.count < 128 * 1024)

    #expect(throws: ArisooError.self) {
      _ = try NotesSource.decodeNoteData(compressed)
    }
  }

  @Test
  func notesSourceEnforcesProtoFieldAndLineLimits() throws {
    let payload = makeNotesProto(text: "line1\nline2\nline3")
    let compressed = try gzipCompress(payload)
    let tightLines = NotesDecoderLimits(maxDecodedBytes: 16 * 1024 * 1024, maxLines: 2)
    #expect(throws: ArisooError.self) {
      _ = try NotesSource.decodeNoteData(compressed, limits: tightLines)
    }

    let tightFields = NotesDecoderLimits(maxDecodedBytes: 16 * 1024 * 1024, maxProtoFields: 2)
    #expect(throws: ArisooError.self) {
      _ = try NotesSource.decodeNoteData(compressed, limits: tightFields)
    }
  }

  @Test
  func contactsSourceHandlesTCCDenialGracefully() {
    let denied = ContactsSource(provider: MockContactsProvider(state: .denied, records: []))
    let deniedResult = denied.lookup(query: "alice")
    #expect(deniedResult.state == .denied)
    #expect(deniedResult.records.isEmpty)
    #expect(deniedResult.message != nil)

    let authorized = ContactsSource(
      provider: MockContactsProvider(
        state: .authorized,
        records: [
          IdentityRecord(
            identifier: "c-1",
            displayName: "Ada Lovelace",
            emails: ["ada@example.org"],
            phones: ["+15550100"]
          ),
        ]
      )
    )
    let ok = authorized.lookup(query: "ada")
    #expect(ok.state == .authorized)
    #expect(ok.records.count == 1)
    #expect(ok.records[0].emails == ["ada@example.org"])
  }

  @Test
  func spotlightSourceEscapesPredicateAndValidatesScopes() throws {
    let source = SpotlightSource()
    let predicate = try source.buildPredicate(
      nameContains: "report \"2026\"\\final",
      contentTypeTree: "com.adobe.pdf"
    )
    #expect(predicate.contains(#"\"2026\"\\final"#))
    #expect(predicate.contains("kMDItemContentTypeTree == \"com.adobe.pdf\""))

    #expect(throws: ArisooError.self) {
      _ = try source.buildPredicate(nameContains: "bad\0name", contentTypeTree: nil)
    }
    #expect(throws: ArisooError.self) {
      _ = try source.search(scopes: [])
    }
  }

  @Test
  func hostIPCSocketPermissionsAuthAllowlistAndFrameCap() throws {
    // Keep Unix socket path short (<104 bytes sun_path limit on macOS).
    let baseDir = URL(fileURLWithPath: "/tmp")
      .appendingPathComponent("arisoo-ipc-\(UInt32.random(in: 100_000...999_999))")
    defer { try? FileManager.default.removeItem(at: baseDir) }
    let socketURL = baseDir.appendingPathComponent("host.sock")

    let server = try ArisooHostIPCServer(socketURL: socketURL)
    defer { server.close() }

    var dirStat = stat()
    #expect(lstat(baseDir.path, &dirStat) == 0)
    #expect((dirStat.st_mode & 0o777) == 0o700)

    var sockStat = stat()
    #expect(lstat(socketURL.path, &sockStat) == 0)
    #expect((sockStat.st_mode & 0o777) == 0o600)

    let errorBox = LockedErrors()
    let group = DispatchGroup()
    group.enter()
    let serverQueue = DispatchQueue(label: "arisoo.ipc.test")
    serverQueue.async {
      defer { group.leave() }
      do {
        for _ in 0..<2 {
          try server.acceptAndHandleOne { op, _ in
            switch op {
            case .ping:
              return .object(["pong": .bool(true)])
            default:
              return .object(["op": .string(op.rawValue)])
            }
          }
        }
      } catch {
        errorBox.append(error)
      }
    }

    let client = ArisooHostIPCClient(socketURL: socketURL)
    let pingReply = try client.send(HostIPCRequest(op: "ping"))
    #expect(pingReply.ok == true)
    #expect(pingReply.result == .object(["pong": .bool(true)]))

    let badOpReply = try client.send(HostIPCRequest(op: "exec.shell"))
    #expect(badOpReply.ok == false)
    #expect(badOpReply.error == "Unsupported operation.")

    group.wait()
    #expect(errorBox.isEmpty)

    // Frame cap > 1 MiB must be rejected.
    let oversized = Data(repeating: 0x41, count: ArisooHostIPC.maximumPayloadBytes + 1)
    #expect(throws: ArisooError.self) {
      _ = try ArisooHostIPC.encodeFrame(oversized)
    }

    var pair: [Int32] = [-1, -1]
    #expect(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
    defer {
      Darwin.close(pair[0])
      Darwin.close(pair[1])
    }
    var tooLargeHeader = UInt32(ArisooHostIPC.maximumPayloadBytes + 1).bigEndian
    let headerData = Data(bytes: &tooLargeHeader, count: 4)
    _ = headerData.withUnsafeBytes { Darwin.write(pair[1], $0.baseAddress, 4) }
    #expect(throws: ArisooError.self) {
      _ = try ArisooHostIPC.readFrame(from: pair[0])
    }
  }

  @Test
  func helperTetherAndCodeSignatureSelfCheck() async {
    let parsed = HelperTether.parseArguments(["--tether-helper", "100", "200", "/usr/bin/true"])
    #expect(parsed == HelperTether.Arguments(appPID: 100, helperPID: 200, helperPath: "/usr/bin/true"))
    #expect(HelperTether.parseArguments(["--tether-helper", "0", "200", "/x"]) == nil)
    #expect(HelperTether.shouldTerminateHelper(parentPID: 100, expectedParentPID: 100) == false)
    #expect(HelperTether.shouldTerminateHelper(parentPID: 1, expectedParentPID: 100) == true)

    let verifier = HostCodeSignature(maxCacheAge: 60)
    let status = await verifier.verify(executableURL: URL(fileURLWithPath: "/usr/bin/true"))
    #expect(status.isValid == true)
    #expect(status.identifier != nil)
  }

  @Test
  func staticGuardEnforcesReadOnlySQLiteAndZeroPrivateFrameworks() throws {
    let sourceDir = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .appendingPathComponent("Sources/ArisooApple")

    let files = try FileManager.default.contentsOfDirectory(
      at: sourceDir, includingPropertiesForKeys: nil
    ).filter { $0.pathExtension == "swift" }
    #expect(files.count >= 5)

    let writeKeywordPattern = try NSRegularExpression(
      pattern: #"\b(INSERT|UPDATE|DELETE|ALTER|DROP|VACUUM|REPLACE|TRUNCATE|ATTACH|DETACH)\b"#,
      options: [.caseInsensitive]
    )
    let forbiddenPrivateTokens = [
      "ReminderKit",
      "NotesShared",
      "PaperKit",
      "/System/Library/PrivateFrameworks/",
      "dlopen(",
    ]

    for file in files {
      let content = try String(contentsOf: file, encoding: .utf8)
      let name = file.lastPathComponent

      for token in forbiddenPrivateTokens {
        #expect(!content.contains(token), "Forbidden private API token '\(token)' in \(name)")
      }

      // Every sqlite3_open_v2 call must specify SQLITE_OPEN_READONLY in the same call or flags var.
      let lines = content.components(separatedBy: "\n")
      for (index, line) in lines.enumerated() where line.contains("sqlite3_open_v2(") {
        let contextStart = max(0, index - 2)
        let contextEnd = min(lines.count - 1, index + 2)
        let window = lines[contextStart...contextEnd].joined(separator: " ")
        #expect(
          window.contains("SQLITE_OPEN_READONLY"),
          "sqlite3_open_v2 without SQLITE_OPEN_READONLY in \(name):\(index + 1)"
        )
      }

      if name == "BearSource.swift" || name == "NotesSource.swift" {
        let stringLiterals = extractStringLiterals(from: content)
        for literal in stringLiterals {
          let range = NSRange(literal.startIndex..<literal.endIndex, in: literal)
          let matches = writeKeywordPattern.matches(in: literal, options: [], range: range)
          #expect(matches.isEmpty, "Unexpected SQL write keyword in \(name): \(literal)")
        }
      }
    }
  }
}

private final class LockedErrors: @unchecked Sendable {
  private let lock = NSLock()
  private var errors: [any Error] = []

  func append(_ error: any Error) {
    lock.lock()
    defer { lock.unlock() }
    errors.append(error)
  }

  var isEmpty: Bool {
    lock.lock()
    defer { lock.unlock() }
    return errors.isEmpty
  }
}

private func extractStringLiterals(from source: String) -> [String] {
  var literals: [String] = []
  var index = source.startIndex
  while index < source.endIndex {
    if source[index...].hasPrefix("\"\"\"") {
      let start = source.index(index, offsetBy: 3)
      if let end = source.range(of: "\"\"\"", range: start..<source.endIndex) {
        literals.append(String(source[start..<end.lowerBound]))
        index = end.upperBound
        continue
      }
      break
    }
    if source[index] == "\"" {
      let start = source.index(after: index)
      var cursor = start
      var escaped = false
      while cursor < source.endIndex {
        let char = source[cursor]
        if escaped {
          escaped = false
        } else if char == "\\" {
          escaped = true
        } else if char == "\"" {
          literals.append(String(source[start..<cursor]))
          index = source.index(after: cursor)
          break
        }
        cursor = source.index(after: cursor)
      }
      if cursor == source.endIndex { break }
      continue
    }
    index = source.index(after: index)
  }
  return literals
}

private struct MockContactsProvider: ContactsProviding {
  let state: ContactsAuthorizationState
  let records: [IdentityRecord]

  func authorizationState() -> ContactsAuthorizationState { state }
  func fetchContacts(matching query: String?, limit: Int) throws -> [IdentityRecord] { records }
}

private func makeTempDir() throws -> URL {
  let url = FileManager.default.temporaryDirectory
    .appendingPathComponent("arisoo-apple-test-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

private func buildSQLiteDB(at url: URL, statements: [String]) throws {
  var db: OpaquePointer?
  #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
  defer { sqlite3_close(db) }
  for sql in statements {
    var errorMessage: UnsafeMutablePointer<CChar>?
    let status = sqlite3_exec(db, sql, nil, nil, &errorMessage)
    if status != SQLITE_OK {
      let msg = errorMessage.map { String(cString: $0) } ?? "SQLite exec error"
      sqlite3_free(errorMessage)
      throw ArisooError.databaseError(msg)
    }
  }
}

private func buildSQLiteDBWithBlobs(
  at url: URL,
  schema: [String],
  blobs: [(pk: Int64, notePK: Int64, data: Data)]
) throws {
  try buildSQLiteDB(at: url, statements: schema)
  var db: OpaquePointer?
  #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
  defer { sqlite3_close(db) }
  for blob in blobs {
    var stmt: OpaquePointer?
    let sql = "INSERT INTO ZICNOTEDATA (Z_PK, ZNOTE, ZDATA) VALUES (?1, ?2, ?3)"
    #expect(sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK)
    defer { sqlite3_finalize(stmt) }
    sqlite3_bind_int64(stmt, 1, blob.pk)
    sqlite3_bind_int64(stmt, 2, blob.notePK)
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    _ = blob.data.withUnsafeBytes { raw in
      sqlite3_bind_blob(stmt, 3, raw.baseAddress, Int32(raw.count), transient)
    }
    #expect(sqlite3_step(stmt) == SQLITE_DONE)
  }
}

private func encodeVarint(_ value: UInt64) -> [UInt8] {
  var remaining = value
  var out: [UInt8] = []
  while true {
    var byte = UInt8(remaining & 0x7F)
    remaining >>= 7
    if remaining != 0 {
      byte |= 0x80
    }
    out.append(byte)
    if remaining == 0 {
      return out
    }
  }
}

private func protoField(_ fieldNumber: UInt64, bytes: [UInt8]) -> [UInt8] {
  encodeVarint((fieldNumber << 3) | 2) + encodeVarint(UInt64(bytes.count)) + bytes
}

private func makeNotesProto(
  text: String,
  link: String? = nil,
  attachmentID: String? = nil
) -> Data {
  var noteBytes = protoField(2, bytes: Array(text.utf8))
  if link != nil || attachmentID != nil {
    var runBytes: [UInt8] = []
    if let link {
      runBytes += protoField(9, bytes: Array(link.utf8))
    }
    if let attachmentID {
      let attachmentInfo = protoField(1, bytes: Array(attachmentID.utf8))
      runBytes += protoField(12, bytes: attachmentInfo)
    }
    noteBytes += protoField(5, bytes: runBytes)
  }
  let documentBytes = protoField(3, bytes: noteBytes)
  let rootBytes = protoField(2, bytes: documentBytes)
  return Data(rootBytes)
}

private func gzipCompress(_ input: Data) throws -> Data {
  let sentinel = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
  sentinel.initialize(to: 0)
  defer { sentinel.deallocate() }
  var stream = compression_stream(
    dst_ptr: sentinel, dst_size: 0, src_ptr: sentinel, src_size: 0, state: nil
  )
  #expect(compression_stream_init(&stream, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK)
  defer { compression_stream_destroy(&stream) }

  let chunkSize = 64 * 1024
  var scratch = [UInt8](repeating: 0, count: chunkSize)
  var deflated = Data()

  try input.withUnsafeBytes { rawSource in
    guard let srcBase = rawSource.bindMemory(to: UInt8.self).baseAddress else {
      throw ArisooError.executionFailed("Missing source bytes for test compression.")
    }
    stream.src_ptr = srcBase
    stream.src_size = rawSource.count
    while true {
      let status: compression_status = scratch.withUnsafeMutableBufferPointer { buffer in
        guard let dstBase = buffer.baseAddress else { return COMPRESSION_STATUS_ERROR }
        stream.dst_ptr = dstBase
        stream.dst_size = buffer.count
        return compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
      }
      let produced = chunkSize - stream.dst_size
      if produced > 0 {
        deflated.append(contentsOf: scratch[0..<produced])
      }
      if status == COMPRESSION_STATUS_END {
        break
      }
      guard status == COMPRESSION_STATUS_OK else {
        throw ArisooError.executionFailed("Test compression failed.")
      }
    }
  }

  // Wrap raw deflate in minimal RFC 1952 gzip header + placeholder 8-byte trailer.
  var gzip = Data([0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03])
  gzip.append(deflated)
  var isize = UInt32(truncatingIfNeeded: input.count).littleEndian
  gzip.append(Data([0, 0, 0, 0]))
  gzip.append(Data(bytes: &isize, count: 4))
  return gzip
}
