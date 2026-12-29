import ArisooCore
import ArisooEngine
import CryptoKit
import Darwin
import Foundation

/// Governed, tenant-isolated multimodal media ingestion service (`arisoo_ingest_media`).
///
/// Validates source containment (`lstat` + `realpath`, no symlinks, no traversal, no `.icloud`
/// placeholders, cross-tenant blocks, <= 50 MiB), extracts text via Apple Vision OCR (images),
/// `DocumentExtractor.extract` (PDF), or UTF-8 (`.txt`/`.md`), copies strictly additively into
/// `<mediaCasPath>/<tenant>/<domain>/<sha256>.<ext>` (`0750` dirs, `0640` file, atomic non-overwrite
/// hardlink), and performs an idempotent upsert into the target catalog's `wave2`
/// `raw.docs__evidence`, `raw.docs__chunks`, and `raw.docs__heads` tables.
public struct MediaIngestService: Sendable {
  public static let maxFileBytes = 50 * 1024 * 1024
  public static let maxTextFileBytes = 2 * 1024 * 1024
  public static let maxTitleChars = 160
  public static let maxDescriptionChars = 4000
  public static let maxTags = 20
  public static let maxTagChars = 64
  public static let maxChunkChars = 1024
  public static let parserVersion = "arisoo-media-v1"

  public static let allowedExtensions: Set<String> = [
    "jpg", "jpeg", "png", "heic", "heif", "webp", "pdf", "txt", "md",
  ]
  public static let imageExtensions: Set<String> = [
    "jpg", "jpeg", "png", "heic", "heif", "webp",
  ]

  public struct Request: Sendable {
    public let path: String
    public let tenant: String
    public let domain: String
    public let title: String
    public let description: String?
    public let tags: [String]
    public let docDate: String?
    public let language: String
    public let dryRun: Bool
    public let proposer: String?

    public init(
      path: String,
      tenant: String,
      domain: String,
      title: String,
      description: String? = nil,
      tags: [String] = [],
      docDate: String? = nil,
      language: String = "en",
      dryRun: Bool = false,
      proposer: String? = nil
    ) {
      self.path = path
      self.tenant = tenant
      self.domain = domain
      self.title = title
      self.description = description
      self.tags = tags
      self.docDate = docDate
      self.language = language
      self.dryRun = dryRun
      self.proposer = proposer
    }
  }

  public let allowedSourceRoots: [String]
  public let mediaCasPath: String

  public init(allowedSourceRoots: [String], mediaCasPath: String) {
    self.allowedSourceRoots = allowedSourceRoots
      .map { ($0 as NSString).expandingTildeInPath }
      .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    self.mediaCasPath = (mediaCasPath as NSString).expandingTildeInPath
  }

  private actor IngestLock {
    private var busy = Set<String>()
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    func withLock<T: Sendable>(key: String, _ body: @Sendable () async throws -> T) async throws -> T {
      while busy.contains(key) {
        await withCheckedContinuation { waiters[key, default: []].append($0) }
      }
      busy.insert(key)
      defer {
        busy.remove(key)
        if var q = waiters[key], !q.isEmpty {
          let next = q.removeFirst()
          if q.isEmpty { waiters.removeValue(forKey: key) } else { waiters[key] = q }
          next.resume()
        }
      }
      return try await body()
    }
  }

  private static let lock = IngestLock()

  public func ingest(
    _ request: Request,
    catalog: String,
    engine: ArisooEngine
  ) async throws -> JSONValue {
    let tenant = request.tenant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let domain = request.domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard TenantScope.isValidIdentifier(tenant), TenantScope.isValidIdentifier(domain) else {
      throw ArisooError.invalidData("Invalid tenant or domain identifier.")
    }
    guard TenantScope.isValidIdentifier(catalog) else {
      throw ArisooError.invalidData("Invalid target catalog identifier.")
    }

    let cleanTitle = Self.sanitizeLimited(request.title, maxChars: Self.maxTitleChars)
    guard !cleanTitle.isEmpty else {
      throw ArisooError.invalidData("Media title is required and cannot be empty after sanitization.")
    }
    let cleanDescription = request.description
      .map { Self.sanitizeLimited($0, maxChars: Self.maxDescriptionChars) }
      .flatMap { $0.isEmpty ? nil : $0 }
    guard request.tags.count <= Self.maxTags else {
      throw ArisooError.invalidData("Too many tags (max \(Self.maxTags)).")
    }
    let cleanTags = request.tags.compactMap { raw -> String? in
      let cleaned = Self.sanitizeLimited(raw, maxChars: Self.maxTagChars)
        .replacingOccurrences(of: "\n", with: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      return cleaned.isEmpty ? nil : cleaned
    }
    let cleanLanguage = Self.sanitizeLanguage(request.language)
    let cleanDocDate = try Self.validateDocDate(request.docDate)

    // Validate source path security, containment, cross-tenant isolation, symlinks, and size.
    let validated = try validateSourcePath(request.path, tenant: tenant)
    let sourceURL = URL(fileURLWithPath: validated.canonicalPath)
    let ext = sourceURL.pathExtension.lowercased()
    guard Self.allowedExtensions.contains(ext) else {
      throw ArisooError.invalidData(
        "Unsupported media extension '.\(ext)'. Allowed: \(Self.allowedExtensions.sorted().joined(separator: ", "))."
      )
    }

    // Extract text & digest.
    let sha256: String
    let mimeType: String
    let rawBodyText: String
    let width: Int?
    let height: Int?
    let pageCount: Int?

    if Self.imageExtensions.contains(ext) {
      let img = try DocumentExtractor.extractImage(sourceURL)
      sha256 = img.digest
      mimeType = img.mimeType
      rawBodyText = UntrustedTextSanitizer.sanitize(img.ocrText)
      width = img.width
      height = img.height
      pageCount = 1
    } else if ext == "pdf" {
      let doc = try DocumentExtractor.extract(sourceURL)
      sha256 = doc.digest
      mimeType = "application/pdf"
      rawBodyText = UntrustedTextSanitizer.sanitize(doc.chunks.joined(separator: "\n\n"))
      width = nil
      height = nil
      pageCount = nil
    } else {
      guard validated.byteSize <= Int64(Self.maxTextFileBytes) else {
        throw ArisooError.invalidData("Text/Markdown file exceeds \(Self.maxTextFileBytes) bytes limit.")
      }
      sha256 = try DocumentExtractor.digest(of: sourceURL)
      mimeType = ext == "md" ? "text/markdown; charset=utf-8" : "text/plain; charset=utf-8"
      let data = try Data(contentsOf: sourceURL, options: [.mappedIfSafe])
      guard let decoded = String(data: data, encoding: .utf8) else {
        throw ArisooError.invalidData("Text file must be valid UTF-8.")
      }
      rawBodyText = UntrustedTextSanitizer.sanitize(decoded)
      width = nil
      height = nil
      pageCount = 1
    }

    let sha16 = String(sha256.prefix(16))
    let docID = "doc:\(domain):\(sha16)"
    let casRef = "cas:sha256:\(sha256)"
    let evidenceRef = casRef

    // Build chunks: Chunk 0 = title + description + tags; Chunks 1..N = OCR/doc text.
    var chunk0Lines: [String] = [cleanTitle]
    if let cleanDescription {
      chunk0Lines.append("")
      chunk0Lines.append(cleanDescription)
    }
    if !cleanTags.isEmpty {
      chunk0Lines.append("Tags: \(cleanTags.joined(separator: ", "))")
    }
    var builtChunks: [String] = [chunk0Lines.joined(separator: "\n")]
    let trimmedBody = rawBodyText.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmedBody.isEmpty {
      builtChunks.append(contentsOf: Self.splitChunks(trimmedBody, maxChars: Self.maxChunkChars))
    }
    let chunks = builtChunks

    let ocrPreview = String(trimmedBody.prefix(240))
    let ocrChars = trimmedBody.count
    let casRootClean = Self.canonicalPath(mediaCasPath) ?? (mediaCasPath as NSString).standardizingPath
    let destDir = URL(fileURLWithPath: casRootClean, isDirectory: true)
      .appendingPathComponent(tenant, isDirectory: true)
      .appendingPathComponent(domain, isDirectory: true)
    let destFileName = "\(sha256).\(ext)"
    let destURL = destDir.appendingPathComponent(destFileName)
    let destPath = destURL.path

    let (deduplicated, ragIndexed): (Bool, Bool)
    if request.dryRun {
      let fileExists = FileManager.default.fileExists(atPath: destPath)
      (deduplicated, ragIndexed) = (fileExists, false)
    } else {
      // 1. Atomic additive copy into tenant-isolated CAS path (per-file lock).
      let fileDedup = try await Self.lock.withLock(key: "cas:\(tenant)|\(domain)|\(sha256)") {
        try Self.atomicCopyAdditive(
          from: sourceURL,
          expectedSHA256: sha256,
          expectedDev: validated.dev,
          expectedIno: validated.ino,
          toDirectory: destDir,
          destURL: destURL
        )
      }

      // 2. Idempotent upsert into target catalog's docs__* tables (per-catalog DB lock).
      var metaObj: [String: JSONValue] = [
        "source_filename": .string(sourceURL.lastPathComponent),
        "parser_version": .string(Self.parserVersion),
        "tags": .array(cleanTags.map(JSONValue.string)),
        "ocr_chars": .integer(Int64(ocrChars)),
      ]
      if let cleanDescription {
        metaObj["description"] = .string(cleanDescription)
      }
      if let width { metaObj["width"] = .integer(Int64(width)) }
      if let height { metaObj["height"] = .integer(Int64(height)) }
      if let proposer = request.proposer, !proposer.isEmpty {
        metaObj["proposer"] = .string(proposer)
      }
      let metadataJSON = (try? JSONValue.object(metaObj).jsonString()) ?? "{}"

      let dbDedup = try await Self.lock.withLock(key: "db:\(catalog)") {
        let schemaKind = try await Self.detectDocsSchema(catalog: catalog, engine: engine)
        switch schemaKind {
        case .wave2:
          return try await Self.upsertWave2(
            catalog: catalog,
            engine: engine,
            docID: docID,
            tenant: tenant,
            corpus: domain,
            sourceURI: destPath,
            filename: destFileName,
            mimeType: mimeType,
            sha256: sha256,
            byteSize: validated.byteSize,
            language: cleanLanguage,
            docTitle: cleanTitle,
            docDate: cleanDocDate,
            pageCount: pageCount,
            metadataJSON: metadataJSON,
            chunks: chunks
          )
        case .legacy:
          return try await Self.upsertLegacy(
            catalog: catalog,
            engine: engine,
            docID: docID,
            tenant: tenant,
            domain: domain,
            mimeType: mimeType,
            sha256: sha256,
            chunks: chunks
          )
        }
      }

      (deduplicated, ragIndexed) = (fileDedup && dbDedup, true)
    }

    let encodedRef = casRef.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? casRef
    let hasThumb = Self.imageExtensions.contains(ext) || ext == "pdf"
    let resolveURL = "/api/docs/resolve?ref=\(encodedRef)"
    let thumbURL: JSONValue = hasThumb
      ? .string("/api/docs/open?ref=\(encodedRef)&thumb=1")
      : .null

    let rawRecommendedContent = chunk0Lines.joined(separator: "\n")
      + (ocrPreview.isEmpty ? "" : "\n\nOCR preview: \(ocrPreview)")
    let recommendedContent: String
    if rawRecommendedContent.count > 1400 {
      recommendedContent = String(rawRecommendedContent.prefix(1399)) + "…"
    } else {
      recommendedContent = rawRecommendedContent
    }

    return .object([
      "dry_run": .bool(request.dryRun),
      "deduplicated": .bool(deduplicated),
      "tenant": .string(tenant),
      "domain": .string(domain),
      "doc_id": .string(docID),
      "cas_ref": .string(casRef),
      "evidence_ref": .string(evidenceRef),
      "media_path": .string(destPath),
      "sha256": .string(sha256),
      "byte_size": .integer(validated.byteSize),
      "mime_type": .string(mimeType),
      "chunk_count": .integer(Int64(chunks.count)),
      "ocr_chars": .integer(Int64(ocrChars)),
      "ocr_preview": .string(ocrPreview),
      "rag_indexed": .bool(ragIndexed),
      "rag_catalog": .string(catalog),
      "resolve_url": .string(resolveURL),
      "thumb_url": thumbURL,
      "recommended_artesian_record": .object([
        "scope": .string("shared"),
        "collection": .string("personal"),
        "project": .string("personal/\(tenant)/personal/\(domain)"),
        "record_kind": .string("record"),
        "concept_type": .string("Reference"),
        "title": .string(cleanTitle),
        "content": .string(recommendedContent),
        "evidence_ref": .string(evidenceRef),
        "entity_refs": .array([.string(docID)]),
        "tags": .array(cleanTags.map(JSONValue.string)),
      ]),
    ])
  }

  // MARK: - Path Security & Containment

  private struct ValidatedSource {
    let canonicalPath: String
    let byteSize: Int64
    let dev: dev_t
    let ino: ino_t
  }

  private func validateSourcePath(_ rawPath: String, tenant: String) throws -> ValidatedSource {
    let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.utf8.count <= 2048 else {
      throw ArisooError.invalidData("Media path is required and must be <= 2048 bytes.")
    }
    if trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
      throw ArisooError.securityViolation("Forbidden control character in media path.")
    }
    if trimmed.contains("\\") {
      throw ArisooError.securityViolation("Backslashes are forbidden in media path.")
    }
    let components = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    if components.contains("..") {
      throw ArisooError.securityViolation("Path traversal ('..') is forbidden in media path.")
    }

    let expanded = (trimmed as NSString).expandingTildeInPath
    let lastComp = (expanded as NSString).lastPathComponent.lowercased()
    if lastComp.hasSuffix(".icloud") {
      throw ArisooError.invalidData("iCloud placeholder (.icloud) files must be downloaded before ingest.")
    }

    try Self.enforceCrossTenantBlock(path: expanded, tenant: tenant)

    // Pre-check target via lstat to reject symlinks before realpath dereferences them.
    var preStat = stat()
    guard lstat(expanded, &preStat) == 0 else {
      throw ArisooError.notFound("Media source file not found.")
    }
    let fileType = preStat.st_mode & S_IFMT
    if fileType == S_IFLNK {
      throw ArisooError.securityViolation("Symlink media sources are forbidden.")
    }
    guard fileType == S_IFREG else {
      throw ArisooError.securityViolation("Media source must be a regular file.")
    }

    guard let canonical = Self.canonicalPath(expanded) else {
      throw ArisooError.notFound("Unable to resolve canonical path for media source.")
    }
    try Self.enforceCrossTenantBlock(path: canonical, tenant: tenant)

    // Verify strict containment inside one of the configured roots AND no intermediate symlinks.
    var containedRoot: String?
    for root in allowedSourceRoots {
      guard let rootReal = Self.canonicalPath(root) else { continue }
      if canonical == rootReal || canonical.hasPrefix(rootReal + "/") {
        containedRoot = rootReal
        break
      }
    }
    guard let rootReal = containedRoot else {
      throw ArisooError.securityViolation(
        "Media source path is outside allowed source roots."
      )
    }

    // Walk every component below the canonical root and reject any symlink component.
    if expanded.hasPrefix(rootReal + "/") {
      let rel = String(expanded.dropFirst(rootReal.count + 1))
      var cursor = rootReal
      for part in rel.split(separator: "/") {
        cursor += "/\(part)"
        var st = stat()
        guard lstat(cursor, &st) == 0 else {
          throw ArisooError.notFound("Path component disappeared during validation.")
        }
        if (st.st_mode & S_IFMT) == S_IFLNK {
          throw ArisooError.securityViolation("Symlink component forbidden in media source path.")
        }
      }
    } else if expanded != canonical {
      // Check trailing component chain on the raw path itself too (macOS /var -> /private/var aside,
      // reject if the direct parent of expanded is a symlink to somewhere else).
      var parentCheck = expanded
      while parentCheck != "/" && !parentCheck.isEmpty {
        var st = stat()
        if lstat(parentCheck, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK {
          // Allow only standard macOS system symlinks (/var, /tmp, /etc -> /private/*).
          let allowedSystemLinks: Set<String> = ["/var", "/tmp", "/etc"]
          if !allowedSystemLinks.contains(parentCheck) {
            throw ArisooError.securityViolation("Symlink component forbidden in media source path.")
          }
        }
        let next = (parentCheck as NSString).deletingLastPathComponent
        if next == parentCheck { break }
        parentCheck = next
      }
    }

    let size = Int64(preStat.st_size)
    guard size > 0 else {
      throw ArisooError.invalidData("Media source file is empty.")
    }
    guard size <= Int64(Self.maxFileBytes) else {
      throw ArisooError.invalidData("Media source exceeds maximum allowed size (\(Self.maxFileBytes) bytes).")
    }

    return ValidatedSource(
      canonicalPath: canonical,
      byteSize: size,
      dev: preStat.st_dev,
      ino: preStat.st_ino
    )
  }

  private static func enforceCrossTenantBlock(path: String, tenant: String) throws {
    let lower = path.lowercased()
    func isUnder(_ candidate: String, prefix: String) -> Bool {
      let p = prefix.lowercased().hasSuffix("/") ? String(prefix.lowercased().dropLast()) : prefix.lowercased()
      return candidate == p || candidate.hasPrefix(p + "/")
    }
    if tenant == "happyfox" {
      if isUnder(lower, prefix: "/Users/principalwater/OpenBot") {
        throw ArisooError.securityViolation(
          "Cross-tenant access denied: happyfox cannot read principalwater OpenBot files."
        )
      }
    } else if tenant == "principalwater" {
      if isUnder(lower, prefix: "/Users/alwayshappyfox")
        || isUnder(lower, prefix: "/Users/principalwater/OpenBot-alwayshappyfox")
      {
        throw ArisooError.securityViolation(
          "Cross-tenant access denied: principalwater cannot read happyfox files."
        )
      }
    }
  }

  // MARK: - Atomic Additive Copy

  private static func atomicCopyAdditive(
    from sourceURL: URL,
    expectedSHA256: String,
    expectedDev: dev_t,
    expectedIno: ino_t,
    toDirectory destDir: URL,
    destURL: URL
  ) throws -> Bool {
    let fm = FileManager.default
    try fm.createDirectory(
      at: destDir,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o750]
    )
    // Explicitly enforce 0750 on destination dir (createDirectory may be affected by umask).
    chmod(destDir.path, 0o750)

    if fm.fileExists(atPath: destURL.path) {
      try verifyExistingCASFile(at: destURL, expectedSHA256: expectedSHA256)
      return true
    }

    let tmpURL = destDir.appendingPathComponent(".tmp-\(UUID().uuidString)")
    defer {
      if fm.fileExists(atPath: tmpURL.path) {
        try? fm.removeItem(at: tmpURL)
      }
    }

    // Stream copy from sourceURL into temp file and verify source identity & hash.
    let srcFD = open(sourceURL.path, O_RDONLY | O_NOFOLLOW)
    guard srcFD >= 0 else {
      throw ArisooError.securityViolation("Cannot open source media file without following symlinks.")
    }
    defer { close(srcFD) }

    var openStat = stat()
    guard fstat(srcFD, &openStat) == 0,
      (openStat.st_mode & S_IFMT) == S_IFREG,
      openStat.st_dev == expectedDev,
      openStat.st_ino == expectedIno
    else {
      throw ArisooError.securityViolation("Media source changed during ingest validation.")
    }

    let tmpFD = open(tmpURL.path, O_WRONLY | O_CREAT | O_EXCL, 0o640)
    guard tmpFD >= 0 else {
      throw ArisooError.executionFailed("Cannot create temporary CAS file.")
    }
    var closedTmp = false
    defer { if !closedTmp { close(tmpFD) } }

    var hasher = SHA256()
    var buffer = [UInt8](repeating: 0, count: 256 * 1024)
    while true {
      let bytesRead = read(srcFD, &buffer, buffer.count)
      if bytesRead < 0 {
        if errno == EINTR { continue }
        throw ArisooError.executionFailed("Error reading source media file (errno \(errno)).")
      }
      if bytesRead == 0 { break }
      buffer.withUnsafeBufferPointer { ptr in
        hasher.update(bufferPointer: UnsafeRawBufferPointer(start: ptr.baseAddress, count: bytesRead))
      }
      var writtenTotal = 0
      while writtenTotal < bytesRead {
        let written = buffer.withUnsafeBytes { raw in
          write(tmpFD, raw.baseAddress!.advanced(by: writtenTotal), bytesRead - writtenTotal)
        }
        if written < 0 {
          if errno == EINTR { continue }
          throw ArisooError.executionFailed("Error writing CAS temp file (errno \(errno)).")
        }
        writtenTotal += written
      }
    }
    let copiedSHA = hasher.finalize().map { String(format: "%02x", $0) }.joined()
    guard copiedSHA == expectedSHA256 else {
      throw ArisooError.invalidData("Media file content changed during copy (SHA-256 mismatch).")
    }
    fchmod(tmpFD, 0o640)
    fsync(tmpFD)
    close(tmpFD)
    closedTmp = true

    // Atomic non-overwriting link into final CAS path.
    if link(tmpURL.path, destURL.path) == 0 {
      unlink(tmpURL.path)
      return false
    } else if errno == EEXIST {
      unlink(tmpURL.path)
      try verifyExistingCASFile(at: destURL, expectedSHA256: expectedSHA256)
      return true
    } else {
      let err = errno
      unlink(tmpURL.path)
      throw ArisooError.executionFailed("Atomic CAS commit failed (errno \(err)).")
    }
  }

  private static func verifyExistingCASFile(at url: URL, expectedSHA256: String) throws {
    var st = stat()
    guard lstat(url.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
      throw ArisooError.securityViolation("Existing CAS target is not a regular file.")
    }
    let actual = try DocumentExtractor.digest(of: url)
    guard actual == expectedSHA256 else {
      throw ArisooError.invalidData("Existing CAS file failed SHA-256 integrity verification.")
    }
  }

  // MARK: - Schema Detection & DuckDB/DuckLake Upsert

  private enum DocsSchemaKind: Sendable {
    case wave2
    case legacy
  }

  private static func detectDocsSchema(
    catalog: String,
    engine: ArisooEngine
  ) async throws -> DocsSchemaKind {
    let sql = """
      SELECT column_name FROM information_schema.columns
      WHERE lower(table_catalog) = ?
        AND lower(table_schema) = 'raw'
        AND lower(table_name) = 'docs__evidence'
      """
    let res = try await engine.query(
      sql,
      bindings: [.string(catalog.lowercased())],
      budget: QueryBudget(maxRows: 64, maxBytes: 8_192, timeoutSeconds: 4)
    )
    if res.rows.isEmpty {
      return .wave2
    }
    let cols = Set(res.rows.compactMap { $0.first?.textRepresentation.lowercased() })
    if cols.contains("doc_id") && cols.contains("tenant_id") && cols.contains("sha256") {
      return .wave2
    }
    if cols.contains("document_id") && cols.contains("digest") && cols.contains("revoked")
      && !cols.contains("doc_id")
    {
      return .legacy
    }
    throw ArisooError.invalidData(
      "Unsupported raw.docs__evidence schema in catalog '\(catalog)'."
    )
  }

  private static func upsertLegacy(
    catalog: String,
    engine: ArisooEngine,
    docID: String,
    tenant: String,
    domain: String,
    mimeType: String,
    sha256: String,
    chunks: [String]
  ) async throws -> Bool {
    let raw = ArisooEngine.sqlIdentifier(catalog) + ".raw"
    let q = ArisooEngine.sqlSingleQuoted

    // Check idempotency against legacy active head without modifying existing legacy tables.
    let existing = try await engine.query("""
      SELECT 1 FROM \(raw).docs__heads
      WHERE tenant = ? AND domain = ? AND document_id = ? AND digest = ? AND revoked IS FALSE
      LIMIT 1
      """, bindings: [.string(tenant), .string(domain), .string(docID), .string(sha256)])
    if existing.returnedRows > 0 {
      return true
    }

    let chunkRows: [[CellValue]] = chunks.enumerated().map { idx, text in
      [.int64(Int64(idx)), .string(text)]
    }
    let stageName = "media_legacy_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12))"

    try await engine.stageAndExecute(
      rows: chunkRows,
      stage: stageName,
      prepare: """
        CREATE TEMP TABLE \(stageName) (
          ordinal BIGINT,
          text VARCHAR
        );
        """,
      write: """
        INSERT INTO \(raw).docs__evidence (
          tenant, domain, document_id, digest, kind, extracted_at, revoked
        )
        SELECT
          \(q(tenant)), \(q(domain)), \(q(docID)), \(q(sha256)),
          \(q(mimeType)), current_timestamp, false
        WHERE NOT EXISTS (
          SELECT 1 FROM \(raw).docs__evidence
          WHERE tenant = \(q(tenant)) AND domain = \(q(domain))
            AND document_id = \(q(docID)) AND digest = \(q(sha256)) AND revoked IS FALSE
        );

        INSERT INTO \(raw).docs__chunks (
          tenant, domain, document_id, digest, ordinal, text
        )
        SELECT
          \(q(tenant)), \(q(domain)), \(q(docID)), \(q(sha256)),
          s.ordinal, s.text
        FROM \(stageName) s
        WHERE NOT EXISTS (
          SELECT 1 FROM \(raw).docs__chunks c
          WHERE c.tenant = \(q(tenant)) AND c.domain = \(q(domain))
            AND c.document_id = \(q(docID)) AND c.digest = \(q(sha256)) AND c.ordinal = s.ordinal
        );

        INSERT INTO \(raw).docs__heads (
          tenant, domain, document_id, digest, revoked
        )
        SELECT
          \(q(tenant)), \(q(domain)), \(q(docID)), \(q(sha256)), false
        WHERE NOT EXISTS (
          SELECT 1 FROM \(raw).docs__heads h
          WHERE h.tenant = \(q(tenant)) AND h.domain = \(q(domain))
            AND h.document_id = \(q(docID)) AND h.digest = \(q(sha256)) AND h.revoked IS FALSE
        );
        """
    )
    return false
  }

  private static func upsertWave2(
    catalog: String,
    engine: ArisooEngine,
    docID: String,
    tenant: String,
    corpus: String,
    sourceURI: String,
    filename: String,
    mimeType: String,
    sha256: String,
    byteSize: Int64,
    language: String,
    docTitle: String,
    docDate: String?,
    pageCount: Int?,
    metadataJSON: String,
    chunks: [String]
  ) async throws -> Bool {
    let raw = ArisooEngine.sqlIdentifier(catalog) + ".raw"
    let q = ArisooEngine.sqlSingleQuoted

    try await engine.execute("""
      CREATE SCHEMA IF NOT EXISTS \(raw);
      CREATE TABLE IF NOT EXISTS \(raw).docs__evidence (
        doc_id VARCHAR NOT NULL,
        tenant_id VARCHAR,
        corpus VARCHAR NOT NULL,
        source_uri VARCHAR NOT NULL,
        filename VARCHAR,
        mime_type VARCHAR,
        sha256 VARCHAR NOT NULL,
        byte_size BIGINT,
        language VARCHAR,
        doc_title VARCHAR,
        doc_date DATE,
        ingest_status VARCHAR NOT NULL,
        page_count INTEGER,
        metadata JSON,
        _loaded_at TIMESTAMPTZ NOT NULL
      );
      CREATE TABLE IF NOT EXISTS \(raw).docs__chunks (
        chunk_id VARCHAR NOT NULL,
        doc_id VARCHAR NOT NULL,
        tenant_id VARCHAR,
        corpus VARCHAR NOT NULL,
        parser_version VARCHAR NOT NULL,
        chunk_index INTEGER NOT NULL,
        page_start INTEGER,
        page_end INTEGER,
        section_path VARCHAR,
        content_text VARCHAR NOT NULL,
        content_sha256 VARCHAR NOT NULL,
        token_count INTEGER,
        char_count INTEGER,
        metadata JSON,
        _loaded_at TIMESTAMPTZ NOT NULL
      );
      CREATE TABLE IF NOT EXISTS \(raw).docs__heads (
        corpus VARCHAR NOT NULL,
        doc_id VARCHAR NOT NULL,
        head_parser_ver VARCHAR NOT NULL,
        head_sha256 VARCHAR NOT NULL,
        chunk_count INTEGER NOT NULL,
        is_deleted BOOLEAN NOT NULL,
        promoted_at TIMESTAMPTZ NOT NULL
      );
      """)

    // Check idempotency: if (doc_id, sha256) is already the active non-deleted head, skip writes.
    let existing = try await engine.query("""
      SELECT 1 FROM \(raw).docs__heads
      WHERE doc_id = ? AND corpus = ? AND head_sha256 = ? AND COALESCE(is_deleted, false) IS FALSE
      LIMIT 1
      """, bindings: [.string(docID), .string(corpus), .string(sha256)])
    if existing.returnedRows > 0 {
      return true
    }

    let chunkRows: [[CellValue]] = chunks.enumerated().map { idx, text in
      let chunkID = "\(docID):\(Self.parserVersion):\(idx)"
      let contentHash = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
      let charCount = Int64(text.count)
      let tokenEstimate = Int64(max(1, text.split(whereSeparator: \.isWhitespace).count))
      return [
        .string(chunkID),
        .int64(Int64(idx)),
        .string(text),
        .string(contentHash),
        .int64(tokenEstimate),
        .int64(charCount),
      ]
    }

    let docDateSQL = docDate.map { "CAST(\(q($0)) AS DATE)" } ?? "NULL::DATE"
    let pageCountSQL = pageCount.map { "\($0)::INTEGER" } ?? "NULL::INTEGER"
    let stageName = "media_stage_\(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12))"

    try await engine.stageAndExecute(
      rows: chunkRows,
      stage: stageName,
      prepare: """
        CREATE TEMP TABLE \(stageName) (
          chunk_id VARCHAR,
          chunk_index BIGINT,
          content_text VARCHAR,
          content_sha256 VARCHAR,
          token_count BIGINT,
          char_count BIGINT
        );
        """,
      write: """
        INSERT INTO \(raw).docs__evidence (
          doc_id, tenant_id, corpus, source_uri, filename, mime_type, sha256,
          byte_size, language, doc_title, doc_date, ingest_status, page_count, metadata, _loaded_at
        )
        SELECT
          \(q(docID)), \(q(tenant)), \(q(corpus)), \(q(sourceURI)), \(q(filename)),
          \(q(mimeType)), \(q(sha256)), \(byteSize)::BIGINT, \(q(language)), \(q(docTitle)),
          \(docDateSQL), 'parsed', \(pageCountSQL), CAST(\(q(metadataJSON)) AS JSON), current_timestamp
        WHERE NOT EXISTS (
          SELECT 1 FROM \(raw).docs__evidence WHERE doc_id = \(q(docID)) AND sha256 = \(q(sha256))
        );

        INSERT INTO \(raw).docs__chunks (
          chunk_id, doc_id, tenant_id, corpus, parser_version, chunk_index,
          page_start, page_end, section_path, content_text, content_sha256,
          token_count, char_count, metadata, _loaded_at
        )
        SELECT
          s.chunk_id, \(q(docID)), \(q(tenant)), \(q(corpus)), \(q(Self.parserVersion)),
          s.chunk_index::INTEGER, NULL::INTEGER, NULL::INTEGER, NULL::VARCHAR,
          s.content_text, s.content_sha256, s.token_count::INTEGER, s.char_count::INTEGER,
          CAST('{}' AS JSON), current_timestamp
        FROM \(stageName) s
        WHERE NOT EXISTS (
          SELECT 1 FROM \(raw).docs__chunks c WHERE c.chunk_id = s.chunk_id
        );

        INSERT INTO \(raw).docs__heads (
          corpus, doc_id, head_parser_ver, head_sha256, chunk_count, is_deleted, promoted_at
        )
        SELECT
          \(q(corpus)), \(q(docID)), \(q(Self.parserVersion)), \(q(sha256)),
          \(chunks.count)::INTEGER, false, current_timestamp
        WHERE NOT EXISTS (
          SELECT 1 FROM \(raw).docs__heads h
          WHERE h.corpus = \(q(corpus)) AND h.doc_id = \(q(docID))
            AND h.head_sha256 = \(q(sha256)) AND COALESCE(h.is_deleted, false) IS FALSE
        );
        """
    )
    return false
  }

  // MARK: - Helpers

  private static func sanitizeLimited(_ raw: String, maxChars: Int) -> String {
    let cleaned = UntrustedTextSanitizer.sanitize(raw).trimmingCharacters(in: .whitespacesAndNewlines)
    if cleaned.count <= maxChars { return cleaned }
    return String(cleaned.prefix(maxChars)).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func sanitizeLanguage(_ raw: String) -> String {
    let cleaned = UntrustedTextSanitizer.sanitize(raw)
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    if cleaned.isEmpty { return "en" }
    guard cleaned.count <= 16,
      cleaned.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
    else { return "en" }
    return cleaned
  }

  private static func validateDocDate(_ raw: String?) throws -> String? {
    guard let raw else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return nil }
    guard trimmed.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil else {
      throw ArisooError.invalidData("Invalid doc_date '\(trimmed)'. Expected YYYY-MM-DD.")
    }
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX")
    fmt.dateFormat = "yyyy-MM-dd"
    guard fmt.date(from: trimmed) != nil else {
      throw ArisooError.invalidData("Invalid calendar date '\(trimmed)'.")
    }
    return trimmed
  }

  public static func splitChunks(_ text: String, maxChars: Int) -> [String] {
    var result: [String] = []
    var index = text.startIndex
    while index < text.endIndex {
      let end = text.index(index, offsetBy: maxChars, limitedBy: text.endIndex) ?? text.endIndex
      let slice = text[index..<end].trimmingCharacters(in: .whitespacesAndNewlines)
      if !slice.isEmpty { result.append(slice) }
      index = end
    }
    return result
  }

  private static func canonicalPath(_ path: String) -> String? {
    var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
    guard realpath(path, &buf) != nil else { return nil }
    let end = buf.firstIndex(of: 0) ?? buf.count
    return String(decoding: buf[..<end].map { UInt8(bitPattern: $0) }, as: UTF8.self)
  }
}
