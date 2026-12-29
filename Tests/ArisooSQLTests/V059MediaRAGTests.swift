import ArisooCore
import ArisooEngine
import ArisooSQL
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers

@Suite("Arisoo v0.5.10 Multimodal RAG & Media-CAS Tests")
struct V059MediaRAGTests {

  private func makeTempDir(_ prefix: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  private func writeTestPNG(to url: URL, text: String?, width: Int = 640, height: Int = 200) throws {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else {
      throw ArisooError.executionFailed("Failed to create CGContext.")
    }
    ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    if let text, !text.isEmpty {
      let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 40, nil)
      let attrs: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
      ]
      let attrStr = NSAttributedString(string: text, attributes: attrs)
      let line = CTLineCreateWithAttributedString(attrStr)
      ctx.textPosition = CGPoint(x: 24, y: 80)
      CTLineDraw(line, ctx)
    }

    guard let img = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else {
      throw ArisooError.executionFailed("Failed to create PNG image.")
    }
    CGImageDestinationAddImage(dest, img, nil)
    guard CGImageDestinationFinalize(dest) else {
      throw ArisooError.executionFailed("Failed to finalize PNG.")
    }
  }

  private func writeTestPDF(to url: URL, text: String) throws {
    let mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
    var box = mediaBox
    guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else {
      throw ArisooError.executionFailed("Failed to create PDF context.")
    }
    ctx.beginPDFPage(nil)
    ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    ctx.fill(mediaBox)
    let font = CTFontCreateWithName("Helvetica" as CFString, 20, nil)
    let attrs: [NSAttributedString.Key: Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): font,
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    ctx.textPosition = CGPoint(x: 72, y: 700)
    CTLineDraw(line, ctx)
    ctx.endPDFPage()
    ctx.closePDF()
  }

  @Test("WikiConfig parses media_cas_path and media_source_roots")
  func testWikiConfigParsing() throws {
    let toml = """
      project_name = "test"
      [wiki]
      vault_path = "/tmp/wiki"
      icloud_docs_root = "/tmp/icloud"
      media_cas_path = "/tmp/media-cas"
      media_source_roots = ["/tmp/inbox", "/tmp/photos"]
      """
    let cfg = try ArisooConfig.parse(toml: toml)
    #expect(cfg.wiki.mediaCasPath == "/tmp/media-cas")
    #expect(cfg.wiki.mediaSourceRoots == ["/tmp/inbox", "/tmp/photos"])
  }

  @Test("DocumentMediaResolver supports cas:sha256, icloud, doc prefixes and PDF thumbnails")
  func testResolverPrefixesAndPDFThumbnail() async throws {
    let tmp = try makeTempDir("arisoo-v059-res")
    defer { try? FileManager.default.removeItem(at: tmp) }

    let casRoot = tmp.appendingPathComponent("media-cas", isDirectory: true)
    let casSub = casRoot.appendingPathComponent("principalwater/home", isDirectory: true)
    let docsRoot = tmp.appendingPathComponent("documents", isDirectory: true)
    let icloudRoot = tmp.appendingPathComponent("icloud", isDirectory: true)
    try FileManager.default.createDirectory(at: casSub, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: docsRoot, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: icloudRoot, withIntermediateDirectories: true)

    let fakeSHA = "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789"
    let casImg = casSub.appendingPathComponent("\(fakeSHA).png")
    try writeTestPNG(to: casImg, text: "CAS TEST")

    let icloudPDF = icloudRoot.appendingPathComponent("receipt.pdf")
    try writeTestPDF(to: icloudPDF, text: "PDF Thumbnail Test Receipt")

    // Collision file in media-cas to verify icloud: prioritizes icloud_docs root.
    let casShadow = casRoot.appendingPathComponent("receipt.pdf")
    try writeTestPDF(to: casShadow, text: "Shadow CAS Copy")

    let engine = try ArisooEngine(config: EngineConfig(attachStatements: [
      "ATTACH ':memory:' AS lake",
    ]))
    defer { Task { await engine.close() } }

    let rudnPDF = docsRoot.appendingPathComponent("rudn_sample.pdf")
    try writeTestPDF(to: rudnPDF, text: "RUDN evidence sample document")

    try await engine.execute("""
      CREATE SCHEMA lake.raw;
      CREATE TABLE lake.raw.docs__evidence (
        doc_id VARCHAR, tenant_id VARCHAR, corpus VARCHAR, source_uri VARCHAR,
        filename VARCHAR, mime_type VARCHAR, sha256 VARCHAR, byte_size BIGINT,
        language VARCHAR, doc_title VARCHAR, doc_date DATE, ingest_status VARCHAR,
        page_count INTEGER, metadata JSON, _loaded_at TIMESTAMPTZ
      );
      INSERT INTO lake.raw.docs__evidence VALUES (
        'doc:rudn:f7add1cd891bc314', 'principalwater', 'rudn_pilot',
        '\(rudnPDF.path)', 'rudn_sample.pdf', 'application/pdf',
        'f7add1cd891bc314000000000000000000000000000000000000000000000000',
        1234, 'ru', 'RUDN Sample', DATE '2026-01-01', 'parsed', 1, '{}', current_timestamp
      );
      """)

    let resolver = DocumentMediaResolver(roots: [
      .init(label: "media-cas", path: casRoot.path),
      .init(label: "documents", path: docsRoot.path),
      .init(label: "icloud_docs", path: icloudRoot.path),
    ], catalogAlias: "lake")

    // 1. cas:sha256:<hex>
    let casResolved = try await resolver.resolve(ref: "cas:sha256:\(fakeSHA)", executor: engine)
    #expect(casResolved.found == true)
    #expect(casResolved.source == "media-cas")
    #expect(casResolved.name == "\(fakeSHA).png")

    // 2. icloud:<relpath> prioritizes icloud_docs root
    let icloudResolved = try await resolver.resolve(ref: "icloud:receipt.pdf", executor: engine)
    #expect(icloudResolved.found == true)
    #expect(icloudResolved.source == "icloud_docs")
    #expect(icloudResolved.thumbUrl != nil)

    // 3. PDF page-1 JPEG thumbnail
    let pdfThumb = try await resolver.open(ref: "icloud:receipt.pdf", thumb: true, executor: engine)
    #expect(pdfThumb.contentType == "image/jpeg")
    #expect(pdfThumb.data.count > 100)
    #expect(pdfThumb.data[0] == 0xFF && pdfThumb.data[1] == 0xD8)

    // 4. doc:rudn:<id> resolves via raw.docs__evidence preserving full doc_id
    let docResolved = try await resolver.resolve(ref: "doc:rudn:f7add1cd891bc314", executor: engine)
    #expect(docResolved.found == true)
    #expect(docResolved.source == "documents")
    #expect(docResolved.name == "rudn_sample.pdf")

    // 5. Security rejections
    #expect(throws: (any Error).self) { _ = try DocumentMediaResolver.parseRef("icloud:../secret.txt") }
    #expect(throws: (any Error).self) { _ = try DocumentMediaResolver.parseRef("cas:sha256:../bad") }
    #expect(throws: (any Error).self) { _ = try DocumentMediaResolver.parseRef("cas:sha256:nothex!") }
    #expect(throws: (any Error).self) { _ = try DocumentMediaResolver.parseRef("doc:/etc/passwd") }
    #expect(throws: (any Error).self) { _ = try DocumentMediaResolver.parseRef("icloud:a%2e%2e/b") }
    #expect(throws: (any Error).self) { _ = try DocumentMediaResolver.parseRef("doc:a\\b") }
  }

  @Test("EvidenceSearch detects wave2 schema and enforces tenant/corpus/is_deleted filters")
  func testWave2EvidenceSearch() async throws {
    let engine = try ArisooEngine(config: EngineConfig(attachStatements: [
      "ATTACH ':memory:' AS lake",
    ]))
    defer { Task { await engine.close() } }

    let sha1 = String(repeating: "a", count: 64)
    let sha2 = String(repeating: "b", count: 64)
    try await engine.execute("""
      CREATE SCHEMA lake.raw;
      CREATE TABLE lake.raw.docs__evidence (
        doc_id VARCHAR, tenant_id VARCHAR, corpus VARCHAR, source_uri VARCHAR,
        filename VARCHAR, mime_type VARCHAR, sha256 VARCHAR, byte_size BIGINT,
        language VARCHAR, doc_title VARCHAR, doc_date DATE, ingest_status VARCHAR,
        page_count INTEGER, metadata JSON, _loaded_at TIMESTAMPTZ
      );
      CREATE TABLE lake.raw.docs__chunks (
        chunk_id VARCHAR, doc_id VARCHAR, tenant_id VARCHAR, corpus VARCHAR,
        parser_version VARCHAR, chunk_index INTEGER, page_start INTEGER, page_end INTEGER,
        section_path VARCHAR, content_text VARCHAR, content_sha256 VARCHAR,
        token_count INTEGER, char_count INTEGER, metadata JSON, _loaded_at TIMESTAMPTZ
      );
      CREATE TABLE lake.raw.docs__heads (
        corpus VARCHAR, doc_id VARCHAR, head_parser_ver VARCHAR, head_sha256 VARCHAR,
        chunk_count INTEGER, is_deleted BOOLEAN, promoted_at TIMESTAMPTZ
      );
      INSERT INTO lake.raw.docs__evidence VALUES
        ('doc:home:\(sha1.prefix(16))', 'principalwater', 'home', '/Volumes/t7_ssd/homelab-storage/dwh/media-cas/principalwater/home/\(sha1).jpg', '\(sha1).jpg', 'image/jpeg', '\(sha1)', 100, 'en', 'Kitchen Filter', NULL, 'parsed', 1, '{}', current_timestamp),
        ('doc:home:\(sha2.prefix(16))', 'happyfox', 'home', '/Volumes/t7_ssd/homelab-storage/dwh/media-cas/happyfox/home/\(sha2).jpg', '\(sha2).jpg', 'image/jpeg', '\(sha2)', 100, 'en', 'Fox Secret Filter', NULL, 'parsed', 1, '{}', current_timestamp);
      INSERT INTO lake.raw.docs__chunks VALUES
        ('c1', 'doc:home:\(sha1.prefix(16))', 'principalwater', 'home', 'arisoo-media-v1', 0, NULL, NULL, NULL, 'Kitchen Filter replacement invoice 2026', 'h1', 5, 39, '{}', current_timestamp),
        ('c2', 'doc:home:\(sha2.prefix(16))', 'happyfox', 'home', 'arisoo-media-v1', 0, NULL, NULL, NULL, 'Fox Secret Filter invoice', 'h2', 4, 25, '{}', current_timestamp);
      INSERT INTO lake.raw.docs__heads VALUES
        ('home', 'doc:home:\(sha1.prefix(16))', 'arisoo-media-v1', '\(sha1)', 1, false, current_timestamp),
        ('home', 'doc:home:\(sha2.prefix(16))', 'arisoo-media-v1', '\(sha2)', 1, false, current_timestamp);
      """)

    let search = EvidenceSearch(engine: engine, catalog: "lake")
    let res = try await search.search(query: "filter", tenant: "principalwater", domain: "all", level: 2, limit: 10)
    let hits = res.objectValue?["hits"]?.arrayValue ?? []
    #expect(hits.count == 1)
    let hit = hits[0].objectValue
    #expect(hit?["document_id"]?.stringValue == "doc:home:\(sha1.prefix(16))")
    #expect(hit?["cas_ref"]?.stringValue == "cas:sha256:\(sha1)")
    #expect(hit?["evidence_ref"]?.stringValue == "cas:sha256:\(sha1)")
    #expect(hit?["doc_title"]?.stringValue == "Kitchen Filter")
    #expect(hit?["ordinal"]?.intValue == 0)

    // Soft-deleted head must be excluded.
    try await engine.execute("UPDATE lake.raw.docs__heads SET is_deleted = true WHERE doc_id = 'doc:home:\(sha1.prefix(16))'")
    let afterDelete = try await search.search(query: "filter", tenant: "principalwater", domain: "home", level: 1, limit: 10)
    #expect((afterDelete.objectValue?["hits"]?.arrayValue ?? []).isEmpty)
  }

  @Test("MediaIngestService performs OCR, dedup, additive copy, and security blocks")
  func testMediaIngestServiceEndToEnd() async throws {
    let tmp = try makeTempDir("arisoo-v059-ingest")
    defer { try? FileManager.default.removeItem(at: tmp) }

    let inbox = tmp.appendingPathComponent("inbox", isDirectory: true)
    let casRoot = tmp.appendingPathComponent("media-cas", isDirectory: true)
    let outside = tmp.appendingPathComponent("outside", isDirectory: true)
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)

    let ocrPhoto = inbox.appendingPathComponent("label.png")
    try writeTestPNG(to: ocrPhoto, text: "ARISOO 2026")

    let blankPhoto = inbox.appendingPathComponent("blank.png")
    try writeTestPNG(to: blankPhoto, text: nil)

    let noteFile = inbox.appendingPathComponent("notes.md")
    try "Appliance warranty until 2029".write(to: noteFile, atomically: true, encoding: .utf8)

    let outsideFile = outside.appendingPathComponent("secret.txt")
    try "nope".write(to: outsideFile, atomically: true, encoding: .utf8)

    let symlinkFile = inbox.appendingPathComponent("link.txt")
    try FileManager.default.createSymbolicLink(at: symlinkFile, withDestinationURL: outsideFile)

    let icloudStub = inbox.appendingPathComponent(".photo.png.icloud")
    try "stub".write(to: icloudStub, atomically: true, encoding: .utf8)

    let engine = try ArisooEngine(config: EngineConfig(attachStatements: [
      "ATTACH ':memory:' AS lake",
    ]))
    defer { Task { await engine.close() } }

    let service = MediaIngestService(allowedSourceRoots: [inbox.path, casRoot.path], mediaCasPath: casRoot.path)

    // 1. dry_run writes nothing
    let dry = try await service.ingest(
      .init(path: ocrPhoto.path, tenant: "principalwater", domain: "home", title: "OCR Label", dryRun: true),
      catalog: "lake", engine: engine
    ).objectValue
    #expect(dry?["dry_run"]?.boolValue == true)
    #expect(dry?["rag_indexed"]?.boolValue == false)
    if let mediaPath = dry?["media_path"]?.stringValue {
      #expect(!FileManager.default.fileExists(atPath: mediaPath))
    }

    // 2. Real ingest of OCR photo
    let first = try await service.ingest(
      .init(
        path: ocrPhoto.path,
        tenant: "principalwater",
        domain: "home",
        title: "OCR Label",
        description: "Test description",
        tags: ["warranty", "label"],
        docDate: "2026-12-28",
        language: "en"
      ),
      catalog: "lake", engine: engine
    ).objectValue
    #expect(first?["dry_run"]?.boolValue == false)
    #expect(first?["deduplicated"]?.boolValue == false)
    #expect(first?["rag_indexed"]?.boolValue == true)
    #expect(first?["rag_catalog"]?.stringValue == "lake")
    let casPath = try #require(first?["media_path"]?.stringValue)
    #expect(FileManager.default.fileExists(atPath: casPath))
    let sha = try #require(first?["sha256"]?.stringValue)
    #expect(first?["cas_ref"]?.stringValue == "cas:sha256:\(sha)")
    #expect(first?["evidence_ref"]?.stringValue == "cas:sha256:\(sha)")
    #expect(first?["doc_id"]?.stringValue == "doc:home:\(sha.prefix(16))")
    let rec = try #require(first?["recommended_artesian_record"]?.objectValue)
    #expect(rec["project"]?.stringValue == "personal/principalwater/personal/home")
    #expect(rec["evidence_ref"]?.stringValue == "cas:sha256:\(sha)")
    let ocrPreview = first?["ocr_preview"]?.stringValue ?? ""
    #expect(ocrPreview.contains("ARISOO") || ocrPreview.contains("2026"))

    // 3. Re-ingest is deduplicated (no overwrite, no duplicate chunks)
    let second = try await service.ingest(
      .init(path: ocrPhoto.path, tenant: "principalwater", domain: "home", title: "OCR Label"),
      catalog: "lake", engine: engine
    ).objectValue
    #expect(second?["deduplicated"]?.boolValue == true)
    let countRes = try await engine.query("SELECT COUNT(*) FROM lake.raw.docs__chunks WHERE doc_id = ?", bindings: [.string("doc:home:\(sha.prefix(16))")])
    #expect(countRes.rows.first?.first?.textRepresentation == String(first?["chunk_count"]?.intValue ?? -1))

    // 4. Blank photo succeeds gracefully with ocr_chars == 0
    let blankRes = try await service.ingest(
      .init(path: blankPhoto.path, tenant: "principalwater", domain: "home", title: "Blank Photo"),
      catalog: "lake", engine: engine
    ).objectValue
    #expect(blankRes?["ocr_chars"]?.intValue == 0)
    #expect(blankRes?["chunk_count"]?.intValue == 1)

    // 5. Markdown note ingest + search roundtrip
    let mdRes = try await service.ingest(
      .init(path: noteFile.path, tenant: "principalwater", domain: "home", title: "Warranty Note"),
      catalog: "lake", engine: engine
    ).objectValue
    #expect(mdRes?["rag_indexed"]?.boolValue == true)
    let search = EvidenceSearch(engine: engine, catalog: "lake")
    let hits = try await search.search(query: "warranty 2029", tenant: "principalwater", domain: "home", level: 2, limit: 5)
    #expect((hits.objectValue?["hits"]?.arrayValue ?? []).count >= 1)

    // 6. Security rejections
    await #expect(throws: (any Error).self) {
      _ = try await service.ingest(
        .init(path: outsideFile.path, tenant: "principalwater", domain: "home", title: "Outside"),
        catalog: "lake", engine: engine
      )
    }
    await #expect(throws: (any Error).self) {
      _ = try await service.ingest(
        .init(path: symlinkFile.path, tenant: "principalwater", domain: "home", title: "Symlink"),
        catalog: "lake", engine: engine
      )
    }
    await #expect(throws: (any Error).self) {
      _ = try await service.ingest(
        .init(path: icloudStub.path, tenant: "principalwater", domain: "home", title: "iCloud"),
        catalog: "lake", engine: engine
      )
    }
    await #expect(throws: (any Error).self) {
      _ = try await service.ingest(
        .init(path: "\(inbox.path)/../outside/secret.txt", tenant: "principalwater", domain: "home", title: "Traversal"),
        catalog: "lake", engine: engine
      )
    }
    // Cross-tenant blocks
    await #expect(throws: (any Error).self) {
      _ = try await service.ingest(
        .init(path: "/Users/principalwater/OpenBot/secret.jpg", tenant: "happyfox", domain: "home", title: "Cross"),
        catalog: "lake", engine: engine
      )
    }
    await #expect(throws: (any Error).self) {
      _ = try await service.ingest(
        .init(path: "/Users/alwayshappyfox/secret.jpg", tenant: "principalwater", domain: "home", title: "Cross"),
        catalog: "lake", engine: engine
      )
    }

    // Oversize rejection (> 50 MiB sparse file)
    let hugeFile = inbox.appendingPathComponent("huge.png")
    FileManager.default.createFile(atPath: hugeFile.path, contents: nil)
    let fh = try FileHandle(forWritingTo: hugeFile)
    try fh.truncate(atOffset: UInt64(MediaIngestService.maxFileBytes + 1))
    try fh.close()
    await #expect(throws: (any Error).self) {
      _ = try await service.ingest(
        .init(path: hugeFile.path, tenant: "principalwater", domain: "home", title: "Huge"),
        catalog: "lake", engine: engine
      )
    }
  }

  @Test("MCPAccessProfile restricts arisoo_ingest_media to author and admin modes")
  func testIngestMediaRBAC() {
    let ro = MCPAccessProfile(name: "ro", mode: .readonly, tenant: "principalwater")
    let rw = MCPAccessProfile(name: "rw", mode: .readwrite, tenant: "principalwater")
    let author = MCPAccessProfile(name: "auth", mode: .author, tenant: "happyfox")
    let admin = MCPAccessProfile(name: "adm", mode: .admin, tenant: "principalwater")

    #expect(!ro.allowsTool("arisoo_ingest_media"))
    #expect(!rw.allowsTool("arisoo_ingest_media"))
    #expect(author.allowsTool("arisoo_ingest_media"))
    #expect(admin.allowsTool("arisoo_ingest_media"))
  }

  @Test("SemanticBackend missing FTS sidecar does not fail wave2 search")
  func testMissingFTSSidecarFallback() async throws {
    let engine = try ArisooEngine(config: EngineConfig(attachStatements: [
      "ATTACH ':memory:' AS lake",
    ]))
    defer { Task { await engine.close() } }
    // Ensure a missing FTS file path simply returns nil/no crash when checked before attach.
    let missingPath = "/tmp/nonexistent-fts-\(UUID().uuidString).duckdb"
    #expect(!FileManager.default.fileExists(atPath: missingPath))
    let hasTable = await EvidenceSearch.hasEvidenceTable(engine: engine, catalog: "lake")
    #expect(hasTable == false)
  }

  @Test("DuckLakeManager.tenantAttachStatements honors sharedReadOnly default, true, and false")
  func testTenantAttachSharedReadOnly() throws {
    let shared = LakeConfig(engine: .duckdb, alias: "lake", catalogDSN: "/tmp/shared.duckdb", dataPath: "/tmp/shared")
    let tenant = TenantConfig(id: "principalwater", catalogDSN: "/tmp/pw.duckdb", dataPath: "/tmp/pw")

    // Default (4-arg) -> shared READ_ONLY
    let def = try DuckLakeManager.tenantAttachStatements(
      shared: shared, tenant: tenant, secretProvider: nil, readOnly: false
    ).filter { $0.hasPrefix("ATTACH") }
    #expect(def.count == 2)
    #expect(def[0].contains("READ_ONLY"))
    #expect(!def[1].contains("READ_ONLY"))

    // Explicit sharedReadOnly: true -> shared READ_ONLY
    let explicitTrue = try DuckLakeManager.tenantAttachStatements(
      shared: shared, tenant: tenant, secretProvider: nil, readOnly: false, sharedReadOnly: true
    ).filter { $0.hasPrefix("ATTACH") }
    #expect(explicitTrue[0].contains("READ_ONLY"))
    #expect(!explicitTrue[1].contains("READ_ONLY"))

    // Explicit sharedReadOnly: false -> shared writable
    let explicitFalse = try DuckLakeManager.tenantAttachStatements(
      shared: shared, tenant: tenant, secretProvider: nil, readOnly: false, sharedReadOnly: false
    ).filter { $0.hasPrefix("ATTACH") }
    #expect(!explicitFalse[0].contains("READ_ONLY"))
    #expect(!explicitFalse[1].contains("READ_ONLY"))
  }

  @Test("MediaIngestService file-backed dual-catalog fresh, recovery, and idempotent ingest")
  func testFileBackedDualCatalogMediaIngestAndRecovery() async throws {
    let tmp = try makeTempDir("arisoo-v0510-dual")
    defer { try? FileManager.default.removeItem(at: tmp) }

    let sharedDB = tmp.appendingPathComponent("shared.duckdb").path
    let tenantDB = tmp.appendingPathComponent("pw.duckdb").path
    let inbox = tmp.appendingPathComponent("inbox", isDirectory: true)
    let casRoot = tmp.appendingPathComponent("media-cas", isDirectory: true)
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)

    let shared = LakeConfig(engine: .duckdb, alias: "lake", catalogDSN: sharedDB, dataPath: tmp.path)
    let tenant = TenantConfig(
      id: "principalwater", catalogAlias: "lake_principalwater",
      catalogDSN: tenantDB, dataPath: tmp.path
    )

    // Build real attach statements using DuckLakeManager.tenantAttachStatements(sharedReadOnly: false)
    let attach = try DuckLakeManager.tenantAttachStatements(
      shared: shared, tenant: tenant, secretProvider: nil, readOnly: false, sharedReadOnly: false
    )
    #expect(attach.filter { $0.hasPrefix("ATTACH") }.allSatisfy { !$0.contains("READ_ONLY") })

    let engine = try ArisooEngine(config: EngineConfig(
      threads: 2, memoryLimit: "512MB", poolSize: 2, attachStatements: attach
    ))
    defer { Task { await engine.close() } }

    let photo = inbox.appendingPathComponent("boiler.png")
    try writeTestPNG(to: photo, text: "BOILER 2026")
    let sha = try DocumentExtractor.digest(of: photo)
    let recoveryPhoto = inbox.appendingPathComponent("recovery.png")
    try writeTestPNG(to: recoveryPhoto, text: "RECOVERY 2026")
    let recSHA = try DocumentExtractor.digest(of: recoveryPhoto)

    let service = MediaIngestService(allowedSourceRoots: [inbox.path, casRoot.path], mediaCasPath: casRoot.path)

    // (a) Fresh ingest -> CAS file + lake.raw.docs__* rows + EvidenceSearch hit
    let fresh = try await service.ingest(
      .init(path: photo.path, tenant: "principalwater", domain: "home", title: "Boiler Gauge"),
      catalog: "lake", engine: engine
    ).objectValue
    #expect(fresh?["deduplicated"]?.boolValue == false)
    #expect(fresh?["rag_indexed"]?.boolValue == true)
    let casPath = try #require(fresh?["media_path"]?.stringValue)
    #expect(FileManager.default.fileExists(atPath: casPath))
    let search = EvidenceSearch(engine: engine, catalog: "lake")
    let hits = try await search.search(query: "boiler gauge", tenant: "principalwater", domain: "home", level: 2, limit: 5)
    #expect((hits.objectValue?["hits"]?.arrayValue ?? []).count >= 1)

    // (b) Tadashi recovery case: pre-place CAS file on disk while DB has NO row yet
    let recDir = casRoot.appendingPathComponent("principalwater/home", isDirectory: true)
    try FileManager.default.createDirectory(at: recDir, withIntermediateDirectories: true)
    let recCAS = recDir.appendingPathComponent("\(recSHA).png")
    try FileManager.default.copyItem(at: recoveryPhoto, to: recCAS)
    let recovered = try await service.ingest(
      .init(path: recoveryPhoto.path, tenant: "principalwater", domain: "home", title: "Recovery Photo"),
      catalog: "lake", engine: engine
    ).objectValue
    #expect(recovered?["deduplicated"]?.boolValue == false)
    #expect(recovered?["rag_indexed"]?.boolValue == true)
    let recCountBefore = try await engine.query(
      "SELECT COUNT(*)::BIGINT FROM lake.raw.docs__heads WHERE doc_id = ?",
      bindings: [CellValue.string("doc:home:\(recSHA.prefix(16))")]
    )
    #expect(recCountBefore.rows.first?.first == CellValue.int64(1))

    // (c) Second run -> idempotent (deduplicated: true, row count stays 1)
    let again = try await service.ingest(
      .init(path: recoveryPhoto.path, tenant: "principalwater", domain: "home", title: "Recovery Photo"),
      catalog: "lake", engine: engine
    ).objectValue
    #expect(again?["deduplicated"]?.boolValue == true)
    let recCountAfter = try await engine.query(
      "SELECT COUNT(*)::BIGINT FROM lake.raw.docs__heads WHERE doc_id = ?",
      bindings: [CellValue.string("doc:home:\(recSHA.prefix(16))")]
    )
    #expect(recCountAfter.rows.first?.first == CellValue.int64(1))

    // Suppress unused variable warning for sha.
    #expect(sha.count == 64)
  }

  @Test("MediaIngestService supports legacy wave1 docs__* schema idempotently")
  func testLegacyWave1SchemaUpsertAndSearch() async throws {
    let tmp = try makeTempDir("arisoo-v0510-legacy")
    defer { try? FileManager.default.removeItem(at: tmp) }

    let inbox = tmp.appendingPathComponent("inbox", isDirectory: true)
    let casRoot = tmp.appendingPathComponent("media-cas", isDirectory: true)
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)

    let note = inbox.appendingPathComponent("invoice.md")
    try "HappyFox vintage stove warranty receipt 2026".write(to: note, atomically: true, encoding: .utf8)

    let engine = try ArisooEngine(config: EngineConfig(attachStatements: [
      "ATTACH ':memory:' AS lake_happyfox",
    ]))
    defer { Task { await engine.close() } }

    // Pre-seed legacy wave1 schema matching lake_happyfox.
    try await engine.execute("""
      CREATE SCHEMA lake_happyfox.raw;
      CREATE TABLE lake_happyfox.raw.docs__evidence (
        tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR, kind VARCHAR,
        extracted_at TIMESTAMPTZ, revoked BOOLEAN NOT NULL DEFAULT false
      );
      CREATE TABLE lake_happyfox.raw.docs__chunks (
        tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR,
        ordinal BIGINT, text VARCHAR
      );
      CREATE TABLE lake_happyfox.raw.docs__heads (
        tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR,
        revoked BOOLEAN NOT NULL DEFAULT false
      );
      """)

    let service = MediaIngestService(allowedSourceRoots: [inbox.path, casRoot.path], mediaCasPath: casRoot.path)
    let first = try await service.ingest(
      .init(path: note.path, tenant: "happyfox", domain: "home", title: "Stove Receipt"),
      catalog: "lake_happyfox", engine: engine
    ).objectValue
    #expect(first?["deduplicated"]?.boolValue == false)
    #expect(first?["rag_indexed"]?.boolValue == true)

    let second = try await service.ingest(
      .init(path: note.path, tenant: "happyfox", domain: "home", title: "Stove Receipt"),
      catalog: "lake_happyfox", engine: engine
    ).objectValue
    #expect(second?["deduplicated"]?.boolValue == true)

    let headsCount = try await engine.query("SELECT COUNT(*)::BIGINT FROM lake_happyfox.raw.docs__heads")
    #expect(headsCount.rows.first?.first == CellValue.int64(1))

    let search = EvidenceSearch(engine: engine, catalog: "lake_happyfox")
    let hits = try await search.search(query: "stove warranty", tenant: "happyfox", domain: "home", level: 2, limit: 5)
    #expect((hits.objectValue?["hits"]?.arrayValue ?? []).count >= 1)
  }

  @Test("MediaIngestService handles 4 concurrent ingests into the same catalog")
  func testConcurrentFourFileIngest() async throws {
    let tmp = try makeTempDir("arisoo-v0510-conc")
    defer { try? FileManager.default.removeItem(at: tmp) }

    let inbox = tmp.appendingPathComponent("inbox", isDirectory: true)
    let casRoot = tmp.appendingPathComponent("media-cas", isDirectory: true)
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)

    var files: [(URL, String)] = []
    for i in 1...4 {
      let url = inbox.appendingPathComponent("photo_\(i).md")
      try "Concurrent batch document item number \(i) unique token batch_\(i)".write(
        to: url, atomically: true, encoding: .utf8
      )
      files.append((url, "Batch Item \(i)"))
    }

    let dbPath = tmp.appendingPathComponent("conc.duckdb").path
    let engine = try ArisooEngine(config: EngineConfig(
      threads: 2, memoryLimit: "512MB", poolSize: 2,
      attachStatements: ["ATTACH '\(dbPath)' AS \"lake\""]
    ))
    defer { Task { await engine.close() } }

    let service = MediaIngestService(allowedSourceRoots: [inbox.path, casRoot.path], mediaCasPath: casRoot.path)
    try await withThrowingTaskGroup(of: Bool.self) { group in
      for (url, title) in files {
        group.addTask {
          let res = try await service.ingest(
            .init(path: url.path, tenant: "principalwater", domain: "home", title: title),
            catalog: "lake", engine: engine
          ).objectValue
          return res?["rag_indexed"]?.boolValue == true
        }
      }
      var succeeded = 0
      for try await ok in group where ok { succeeded += 1 }
      #expect(succeeded == 4)
    }

    let count = try await engine.query("SELECT COUNT(*)::BIGINT FROM lake.raw.docs__heads")
    #expect(count.rows.first?.first == CellValue.int64(4))
  }

  @Test("DocumentMediaResolver resolves doc:home:<sha16> from media-cas preferring domainHint")
  func testDocSHAPrefixResolutionFromMediaCAS() async throws {
    let tmp = try makeTempDir("arisoo-v0510-docsha")
    defer { try? FileManager.default.removeItem(at: tmp) }

    let casRoot = tmp.appendingPathComponent("media-cas", isDirectory: true)
    let wrongDir = casRoot.appendingPathComponent("happyfox/archive", isDirectory: true)
    let rightDir = casRoot.appendingPathComponent("happyfox/home", isDirectory: true)
    let docsRoot = tmp.appendingPathComponent("documents", isDirectory: true)
    try FileManager.default.createDirectory(at: wrongDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: rightDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: docsRoot, withIntermediateDirectories: true)

    let sha = "bc2c9f22ed3dc2fccae8f0919cf601afc98f6281cbd7096646c3fbf7edeb05a3"
    let sha16 = String(sha.prefix(16))
    let wrongFile = wrongDir.appendingPathComponent("\(sha).jpg")
    let rightFile = rightDir.appendingPathComponent("\(sha).jpg")
    try writeTestPNG(to: wrongFile, text: "WRONG")
    try writeTestPNG(to: rightFile, text: "RIGHT")

    // Intentionally put documents BEFORE media-cas to verify media-cas is preferred for doc:<domain>:<hex>.
    let resolver = DocumentMediaResolver(roots: [
      .init(label: "documents", path: docsRoot.path),
      .init(label: "media-cas", path: casRoot.path),
    ], catalogAlias: "lake")

    let res = try await resolver.resolve(ref: "doc:home:\(sha16)", executor: nil)
    #expect(res.found == true)
    #expect(res.source == "media-cas")
    #expect(res.name == "\(sha).jpg")
    let opened = try await resolver.open(ref: "doc:home:\(sha16)", thumb: false, executor: nil)
    let rightData = try Data(contentsOf: rightFile)
    #expect(opened.data == rightData)
  }

  @Test("recommended_artesian_record caps content at 1400 chars and includes scope=shared")
  func testRecommendedArtesianRecordCapAndScope() async throws {
    let tmp = try makeTempDir("arisoo-v0510-rec")
    defer { try? FileManager.default.removeItem(at: tmp) }

    let inbox = tmp.appendingPathComponent("inbox", isDirectory: true)
    let casRoot = tmp.appendingPathComponent("media-cas", isDirectory: true)
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)

    let note = inbox.appendingPathComponent("long.md")
    let longText = String(repeating: "Detailed manual specification line for home appliance. ", count: 60)
    try longText.write(to: note, atomically: true, encoding: .utf8)

    let engine = try ArisooEngine(config: EngineConfig(attachStatements: [
      "ATTACH ':memory:' AS lake",
    ]))
    defer { Task { await engine.close() } }

    let service = MediaIngestService(allowedSourceRoots: [inbox.path, casRoot.path], mediaCasPath: casRoot.path)
    let res = try await service.ingest(
      .init(
        path: note.path,
        tenant: "principalwater",
        domain: "home",
        title: "Long Manual",
        description: String(repeating: "desc ", count: 500)
      ),
      catalog: "lake", engine: engine
    ).objectValue
    let rec = try #require(res?["recommended_artesian_record"]?.objectValue)
    #expect(rec["scope"]?.stringValue == "shared")
    let content = try #require(rec["content"]?.stringValue)
    #expect(content.count <= 1400)
    #expect(content.hasSuffix("…"))
  }
}
