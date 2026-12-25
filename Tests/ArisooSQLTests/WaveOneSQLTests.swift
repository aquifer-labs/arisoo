import ArisooCore
import ArisooEngine
import Foundation
import Testing
import zlib

@testable import ArisooSQL

@Suite
struct WaveOneSQLTests {
  @Test
  func formatsKeywordsAndPreservesEscapesAndBoundaries() throws {
    let input = "select 'from raw.example', a, b from raw.example where a >= 2 -- ORDER\norder by b"
    let output = ArisooSQLCompiler.format(input, catalogPrefix: "lake")
    #expect(output == "SELECT 'from raw.example',\n  a,\n  b\nFROM \"lake\".raw.example\nWHERE a >= 2 -- ORDER\nORDER BY b")
    #expect(ArisooSQLCompiler.format(output, catalogPrefix: "lake") == output)
    #expect(throws: ArisooError.self) {
      try ArisooSQLCompiler.validateDeterministicMetric("SELECT random()")
    }
  }

  @Test
  func nativeBindingPreservesStringLiteralsAndNumbers() async throws {
    let engine = try ArisooEngine()
    let result = try await engine.query("SELECT ?::VARCHAR, ?::BIGINT", bindings: [
      .string("value'; SELECT 2; --"), .int64(10),
    ])
    #expect(result.rows == [[.string("value'; SELECT 2; --"), .int64(10)]])
    await engine.close()
  }

  @Test
  func xmlDisablesExternalEntitiesAndHashesOriginalBytes() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "wave1-doc-\(UUID()).xml")
    defer { try? FileManager.default.removeItem(at: file) }
    try Data("abc".utf8).write(to: file)
    #expect(try DocumentExtractor.digest(of: file) ==
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    let cda = "<ClinicalDocument xmlns=\"urn:hl7-org:v3\"><title>Sample clinical report</title></ClinicalDocument>"
    try Data(cda.utf8).write(to: file)
    let document = try DocumentExtractor.extract(file)
    #expect(document.kind == "hl7_cda_r2")
    #expect(document.chunks == ["Sample clinical report"])
    try Data("<employment-event><status>Active</status></employment-event>".utf8).write(to: file)
    #expect(try DocumentExtractor.extract(file).kind == "employment_event")
    let external = #"""
      <!DOCTYPE employment-event [<!ENTITY outside SYSTEM "file:///unavailable">]>
      <employment-event>&outside;</employment-event>
      """#
    try Data(external.utf8).write(to: file)
    #expect(throws: ArisooError.self) { try DocumentExtractor.extract(file) }
  }

  @Test
  func numbersPrimitivesValidateBackReferenceAndVarintBounds() throws {
    #expect(try NumbersReader.snappy([8, 12, 65, 66, 67, 68, 1, 4]) == Array("ABCDABCD".utf8))
    #expect(throws: ArisooError.self) { try NumbersReader.snappy([4, 1, 0]) }
    let packet: [UInt8] = [8, 150, 1, 18, 3, 97, 98, 99]
    let fields = try NumbersReader.fields(packet[...])
    #expect(fields.varint(1) == 150)
    #expect(fields.text(2) == "abc")
    #expect(throws: ArisooError.self) { try NumbersReader.read(Data([1, 2, 3])) }
  }

  @Test
  func numbersReadsANativeZIPWorkbookAndRejectsBadCRC() throws {
    func varint(_ input: Int) -> [UInt8] {
      var value = input
      var bytes: [UInt8] = []
      while value >= 128 {
        bytes.append(UInt8(value & 127) | 128)
        value >>= 7
      }
      bytes.append(UInt8(value))
      return bytes
    }
    func little(_ value: Int, _ count: Int) -> [UInt8] {
      (0..<count).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }
    func scalar(_ field: Int, _ value: Int) -> [UInt8] {
      varint(field << 3) + varint(value)
    }
    func message(_ field: Int, _ bytes: [UInt8]) -> [UInt8] {
      varint(field << 3 | 2) + varint(bytes.count) + bytes
    }
    func reference(_ field: Int, _ id: Int) -> [UInt8] {
      message(field, scalar(1, id))
    }
    func object(_ id: Int, _ type: Int, _ bytes: [UInt8]) -> [UInt8] {
      let header = scalar(1, id) + message(2, scalar(1, type) + scalar(3, bytes.count))
      return varint(header.count) + header + bytes
    }
    let record = [UInt8(5), 3, 0, 0, 0, 0, 0, 0, 8, 0, 0, 0, 1, 0, 0, 0]
    let row = scalar(1, 0) + scalar(2, 1) + message(6, record) + message(7, [0, 0])
    let tile = message(3, message(1, scalar(1, 0) + reference(2, 5)))
    let store = tile + reference(4, 6)
    var archive = object(1, 1, reference(1, 2))
    archive += object(2, 2, message(1, Array("Sheet".utf8)) + reference(2, 3))
    archive += object(3, 6000, reference(2, 4))
    archive += object(4, 6001, message(4, store) + scalar(6, 1) + scalar(7, 1))
    archive += object(5, 6002, message(5, row))
    archive += object(6, 6005, message(3, scalar(1, 1) + message(3, Array("Привет".utf8))))
    let compressed = varint(archive.count) + [240, UInt8(archive.count - 1)] + archive
    let data = [UInt8(0)] + little(compressed.count, 3) + compressed
    let crc = data.withUnsafeBufferPointer { Int(crc32(0, $0.baseAddress, UInt32($0.count))) }
    let name = Array("Index/Document.iwa".utf8)
    let localPrefix = little(0x04034b50, 4) + little(20, 2) + little(0, 8)
    let member = little(crc, 4) + little(data.count, 4) + little(data.count, 4)
      + little(name.count, 2) + little(0, 2)
    let local = localPrefix + member + name + data
    let table = little(0x02014b50, 4) + little(20, 2) + little(20, 2) + little(0, 8)
      + member + little(0, 14) + name
    let footer = little(0x06054b50, 4) + little(0, 4) + little(1, 2) + little(1, 2)
      + little(table.count, 4) + little(local.count, 4) + little(0, 2)
    let workbook = local + table + footer
    let result = try NumbersReader.read(Data(workbook))
    #expect(result.first?.rows == [["Привет"]])
    var broken = workbook
    broken[local.count - 1] ^= 1
    #expect(throws: ArisooError.self) { try NumbersReader.read(Data(broken)) }
  }

  @Test
  func ingestRequiresAPayloadMatchingProposalAndRecordsVerification() async throws {
    let engine = try ArisooEngine(config: .init(attachStatements: ["ATTACH ':memory:' AS lake"]))
    let value: JSONValue = .object(["count": .integer(7)])
    let preview = try await IngestUpsert.run(
      phase: .dryRun, tenant: "alpha", domain: "reports", key: "sample", value: value,
      proposal: nil, catalog: "lake", engine: engine)
    #expect(preview.objectValue?["phase"] == .string("dry_run"))
    let candidate = try await IngestUpsert.run(
      phase: .proposed, tenant: "alpha", domain: "reports", key: "sample", value: value,
      proposal: nil, catalog: "lake", engine: engine, proposer: "agent-alpha")
    let proposal = try #require(candidate.objectValue?["proposal"]?.stringValue)
    await #expect(throws: ArisooError.self) {
      try await IngestUpsert.run(
        phase: .verified, tenant: "alpha", domain: "reports", key: "sample",
        value: .object(["count": .integer(9)]), proposal: proposal, catalog: "lake", engine: engine,
        approver: "operator", isOperatorApproved: true)
    }
    let adopted = try await IngestUpsert.run(
      phase: .verified, tenant: "alpha", domain: "reports", key: "sample", value: value,
      proposal: proposal, catalog: "lake", engine: engine,
      approver: "operator", isOperatorApproved: true)
    #expect(adopted.objectValue?["phase"] == .string("verified"))
    let audit = try await engine.query("SELECT phase FROM lake.ops.ingest__audit ORDER BY recorded_at")
    #expect(audit.rows == [[.string("proposed")], [.string("verified")]])
    await #expect(throws: ArisooError.self) {
      try await IngestUpsert.run(
        phase: .verified, tenant: "alpha", domain: "reports", key: "sample", value: value,
        proposal: proposal, catalog: "lake", engine: engine,
        approver: "operator", isOperatorApproved: true)
    }
    await engine.close()
  }

  @Test
  func ragHydrationRejectsWrongScopeRevokedStaleAndDigestMismatch() async throws {
    let engine = try ArisooEngine(config: .init(attachStatements: ["ATTACH ':memory:' AS lake"]))
    try await engine.execute("""
      CREATE SCHEMA lake.raw;
      CREATE TABLE lake.raw.docs__evidence (
        tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR, kind VARCHAR, revoked BOOLEAN);
      CREATE TABLE lake.raw.docs__chunks (
        tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR, ordinal BIGINT, text VARCHAR);
      CREATE TABLE lake.raw.docs__heads (
        tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR, revoked BOOLEAN);
      INSERT INTO lake.raw.docs__evidence VALUES
        ('alpha', 'reports', 'ok', 'good', 'xml', false),
        ('alpha', 'reports', 'doc:already_prefixed', 'good', 'xml', false),
        ('beta', 'reports', 'owner', 'good', 'xml', false),
        ('alpha', 'private', 'domain', 'good', 'xml', false),
        ('alpha', 'reports', 'revoked', 'good', 'xml', true),
        ('alpha', 'reports', 'head_revoked', 'good', 'xml', false),
        ('alpha', 'reports', 'stale', 'old', 'xml', false),
        ('alpha', 'reports', 'mismatch', 'original', 'xml', false);
      INSERT INTO lake.raw.docs__heads
      SELECT tenant, domain, document_id, CASE WHEN document_id = 'stale' THEN 'new' ELSE digest END,
        document_id = 'head_revoked' FROM lake.raw.docs__evidence;
      INSERT INTO lake.raw.docs__chunks
      SELECT tenant, domain, document_id,
        CASE WHEN document_id = 'mismatch' THEN 'forged' ELSE digest END,
        0, 'ПРИВЕТ confidential payload' FROM lake.raw.docs__evidence;
      """)
    let search = EvidenceSearch(engine: engine, catalog: "lake")
    let ground = try await search.search(
      query: "привет", tenant: "alpha", domain: "reports", level: 2, limit: 25)
    let hits = try #require(ground.objectValue?["hits"]?.arrayValue)
    #expect(hits.compactMap { $0.objectValue?["document_id"]?.stringValue }.sorted() == ["doc:already_prefixed", "ok"])
    #expect(hits.compactMap { $0.objectValue?["evidence_ref"]?.stringValue }.sorted() == ["doc:already_prefixed", "doc:ok"])
    let discovery = try await search.search(
      query: "привет", tenant: "alpha", domain: "reports", level: 0, limit: 25)
    #expect(discovery.objectValue?["hits"]?.arrayValue?.first?.objectValue?["text"] == nil)
    await engine.close()
  }

  @Test
  func multiTenantModelsShareNameAcrossScopesButRejectSameScopeDuplicates() async throws {
    let alpha = ModelSpec(
      name: "marts.clue_cycles", kind: .view, scope: .tenant("alpha"),
      sqlBody: "SELECT 1 AS id", freshnessMaxAgeMinutes: 60)
    let beta = ModelSpec(
      name: "marts.clue_cycles", kind: .view, scope: .tenant("beta"),
      sqlBody: "SELECT 2 AS id", freshnessMaxAgeMinutes: 60)
    let graph = try LineageGraph(models: [alpha, beta])
    #expect(try graph.topologicalOrder().count == 2)

    #expect(throws: ArisooError.self) {
      _ = try LineageGraph(models: [alpha, alpha])
    }

    let engine = try ArisooEngine(config: .init(attachStatements: ["ATTACH ':memory:' AS lake"]))
    let statuses = try await FreshnessChecker.check(
      models: [alpha, beta], executor: engine, catalogPrefix: "lake")
    #expect(statuses.count == 1)
    await #expect(throws: ArisooError.self) {
      _ = try await FreshnessChecker.check(
        models: [alpha, alpha], executor: engine, catalogPrefix: "lake")
    }
    await engine.close()
  }
}
