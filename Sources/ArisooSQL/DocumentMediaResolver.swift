import ArisooCore
import CryptoKit
import Darwin
import Foundation
#if canImport(ImageIO) && canImport(UniformTypeIdentifiers)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#endif
#if canImport(PDFKit)
import PDFKit
#endif

/// Result returned by `GET /api/docs/resolve?ref=<ref>`.
public struct DocResolveResult: Sendable, Codable, Equatable {
  public var found: Bool
  public var ref: String
  public var source: String?
  public var name: String?
  public var mime: String?
  public var sizeBytes: Int64?
  public var sha256: String?
  public var openUrl: String?
  public var thumbUrl: String?
  public var reason: String?

  public init(
    found: Bool,
    ref: String,
    source: String? = nil,
    name: String? = nil,
    mime: String? = nil,
    sizeBytes: Int64? = nil,
    sha256: String? = nil,
    openUrl: String? = nil,
    thumbUrl: String? = nil,
    reason: String? = nil
  ) {
    self.found = found
    self.ref = ref
    self.source = source
    self.name = name
    self.mime = mime
    self.sizeBytes = sizeBytes
    self.sha256 = sha256
    self.openUrl = openUrl
    self.thumbUrl = thumbUrl
    self.reason = reason
  }
}

/// Binary payload returned by `GET /api/docs/open?ref=<ref>&thumb=1`.
public struct DocOpenPayload: Sendable {
  public let data: Data
  public let contentType: String
  public let fileName: String

  public init(data: Data, contentType: String, fileName: String) {
    self.data = data
    self.contentType = contentType
    self.fileName = fileName
  }
}

/// Safe, read-only multimodal document/media resolver strictly contained to configured roots.
public struct DocumentMediaResolver: Sendable {
  public struct Root: Sendable, Equatable {
    public let label: String
    public let path: String

    public init(label: String, path: String) {
      self.label = label
      self.path = path
    }
  }

  public static let maxOpenBytes = 50 * 1024 * 1024
  public static let maxScanEntries = 25_000
  public static let maxScanDepth = 8
  public static let defaultThumbnailMaxPixel = 640

  public let roots: [Root]
  public let catalogAlias: String

  public init(roots: [Root], catalogAlias: String = "lake") {
    self.roots = roots
    self.catalogAlias = catalogAlias
  }

  public struct ParsedRef: Sendable, Equatable {
    public let prefix: String?
    public let body: String
    public let raw: String

    public init(prefix: String?, body: String, raw: String) {
      self.prefix = prefix
      self.body = body
      self.raw = raw
    }
  }

  /// Parses and validates a caller-supplied ref across all canonical prefixes
  /// (`cas:sha256:`, `cas:`, `icloud:`, `doc:`), rejecting traversal, backslashes,
  /// NUL/control characters, encoded traversal tokens, and absolute paths.
  public static func parseRef(_ rawRef: String) throws -> ParsedRef {
    let trimmed = rawRef.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.utf8.count <= 512 else {
      throw ArisooError.invalidData("Document ref is required and must be <= 512 bytes.")
    }
    if trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
      throw ArisooError.securityViolation("Invalid control character in document ref.")
    }
    if trimmed.contains("\\") {
      throw ArisooError.securityViolation("Backslashes are forbidden in document ref.")
    }
    let lowered = trimmed.lowercased()
    if lowered.contains("%2e%2e") || lowered.contains("%5c") || lowered.contains("%00") {
      throw ArisooError.securityViolation("Encoded traversal sequence forbidden in document ref.")
    }
    var decoded = trimmed
    for _ in 0..<3 {
      guard let next = decoded.removingPercentEncoding else {
        throw ArisooError.invalidData("Malformed percent encoding in document ref.")
      }
      if next == decoded { break }
      decoded = next
    }
    if decoded.contains("\\")
      || decoded.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F })
    {
      throw ArisooError.securityViolation("Forbidden character in document ref.")
    }

    func splitPrefix(_ value: String) -> (prefix: String?, body: String) {
      let lower = value.lowercased()
      if lower.hasPrefix("cas:sha256:") {
        return ("cas:sha256", String(value.dropFirst("cas:sha256:".count)))
      }
      if lower.hasPrefix("cas:") {
        return ("cas", String(value.dropFirst("cas:".count)))
      }
      if lower.hasPrefix("icloud:") {
        return ("icloud", String(value.dropFirst("icloud:".count)))
      }
      if lower.hasPrefix("doc:") {
        return ("doc", String(value.dropFirst("doc:".count)))
      }
      return (nil, value)
    }

    for candidate in [trimmed, decoded] {
      let parts = splitPrefix(candidate)
      let stripped = parts.body
      guard !stripped.isEmpty else {
        throw ArisooError.invalidData("Document ref body cannot be empty.")
      }
      if stripped == ".."
        || stripped.hasPrefix("../")
        || stripped.hasSuffix("/..")
        || stripped.contains("/../")
        || stripped.hasPrefix("/")
        || stripped.hasPrefix("~")
      {
        throw ArisooError.securityViolation("Path traversal or absolute path forbidden in document ref.")
      }
      if parts.prefix == "cas:sha256" && !stripped.allSatisfy({ $0.isHexDigit }) {
        throw ArisooError.invalidData("Invalid hex digest in cas:sha256 ref.")
      }
    }
    let decodedParts = splitPrefix(decoded)
    return ParsedRef(prefix: decodedParts.prefix, body: decodedParts.body, raw: decoded)
  }

  /// Validates a caller-supplied ref, rejecting path traversal, backslashes, NUL/control chars,
  /// and encoded traversal tokens before touching the filesystem.
  public static func validateRef(_ rawRef: String) throws -> String {
    try parseRef(rawRef).body
  }

  /// Resolves a ref to metadata across configured roots (`media-cas`, `documents`, `icloud_docs`)
  /// and optionally `raw.docs__evidence` / `raw.docs__documents`.
  public func resolve(
    ref rawRef: String,
    executor: (any QueryExecutor)? = nil
  ) async throws -> DocResolveResult {
    let parsed = try Self.parseRef(rawRef)
    if let match = findLocalFile(parsed: parsed) {
      return buildFoundResult(ref: rawRef, source: match.root.label, url: match.url)
    }
    if let executor, let indexed = await lookupInDocsTable(rawRef: parsed.raw, cleanRef: parsed.body, executor: executor) {
      if let localPath = indexed.path, let contained = containAbsolutePath(localPath) {
        return buildFoundResult(ref: rawRef, source: contained.root.label, url: contained.url)
      }
      if let sha = indexed.sha256, !sha.isEmpty,
        let match = findLocalFile(parsed: ParsedRef(prefix: "cas:sha256", body: sha, raw: "cas:sha256:\(sha)"))
      {
        return buildFoundResult(ref: rawRef, source: match.root.label, url: match.url)
      }
      if let name = indexed.name, !name.isEmpty,
        let match = findLocalFile(parsed: ParsedRef(prefix: nil, body: name, raw: name))
      {
        return buildFoundResult(ref: rawRef, source: match.root.label, url: match.url)
      }
      return DocResolveResult(
        found: true,
        ref: rawRef,
        source: "docs_index",
        name: indexed.name,
        mime: indexed.name.map(Self.mimeType(forPath:)),
        sizeBytes: nil,
        sha256: indexed.sha256,
        openUrl: nil,
        thumbUrl: nil,
        reason: "indexed_not_in_root"
      )
    }
    return DocResolveResult(
      found: false,
      ref: rawRef,
      source: nil,
      reason: "not_found"
    )
  }

  /// Opens a strictly contained file inside the configured roots, optionally generating a JPEG
  /// thumbnail (max 640px) via ImageIO (images) or PDFKit (PDF page 1) when `thumb` is true.
  public func open(
    ref rawRef: String,
    thumb: Bool,
    executor: (any QueryExecutor)? = nil
  ) async throws -> DocOpenPayload {
    let parsed = try Self.parseRef(rawRef)
    let matched: (root: Root, url: URL)
    if let local = findLocalFile(parsed: parsed) {
      matched = local
    } else if let executor,
      let indexed = await lookupInDocsTable(rawRef: parsed.raw, cleanRef: parsed.body, executor: executor)
    {
      if let p = indexed.path, let contained = containAbsolutePath(p) {
        matched = contained
      } else if let sha = indexed.sha256, !sha.isEmpty,
        let bySha = findLocalFile(parsed: ParsedRef(prefix: "cas:sha256", body: sha, raw: "cas:sha256:\(sha)"))
      {
        matched = bySha
      } else if let name = indexed.name, !name.isEmpty,
        let byName = findLocalFile(parsed: ParsedRef(prefix: nil, body: name, raw: name))
      {
        matched = byName
      } else {
        throw ArisooError.notFound("Document '\(parsed.raw)' is indexed but not available inside allowed roots.")
      }
    } else {
      throw ArisooError.notFound("Document '\(parsed.raw)' not found.")
    }

    guard let canonical = Self.canonicalPath(matched.url.path),
      let rootReal = Self.canonicalPath(matched.root.path),
      canonical == rootReal || canonical.hasPrefix(rootReal + "/")
    else {
      throw ArisooError.securityViolation("Resolved document escapes configured root.")
    }

    var st = stat()
    guard lstat(canonical, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
      throw ArisooError.securityViolation("Target path is not a regular file.")
    }
    guard st.st_size >= 0 && Int(st.st_size) <= Self.maxOpenBytes else {
      throw ArisooError.invalidData("Document exceeds maximum allowed size (\(Self.maxOpenBytes) bytes).")
    }

    let fileURL = URL(fileURLWithPath: canonical)
    let fileName = fileURL.lastPathComponent
    if thumb {
      let ext = fileURL.pathExtension.lowercased()
      if Self.isImageExtension(ext),
        let jpeg = Self.makeJPEGThumbnail(from: fileURL, maxPixel: Self.defaultThumbnailMaxPixel)
      {
        return DocOpenPayload(data: jpeg, contentType: "image/jpeg", fileName: fileName + ".jpg")
      }
      if ext == "pdf",
        let jpeg = Self.makePDFThumbnail(from: fileURL, maxPixel: Self.defaultThumbnailMaxPixel)
      {
        return DocOpenPayload(data: jpeg, contentType: "image/jpeg", fileName: fileName + ".jpg")
      }
    }
    let data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
    let mime = Self.mimeType(forPath: fileName)
    return DocOpenPayload(data: data, contentType: mime, fileName: fileName)
  }

  // MARK: - Containment & Search

  private func containAbsolutePath(_ rawPath: String) -> (root: Root, url: URL)? {
    let normalizedPath: String
    if rawPath.lowercased().hasPrefix("file://"), let url = URL(string: rawPath), url.isFileURL {
      normalizedPath = url.path
    } else if rawPath.lowercased().hasPrefix("file://") {
      normalizedPath = String(rawPath.dropFirst("file://".count))
    } else {
      normalizedPath = rawPath
    }
    guard let targetReal = Self.canonicalPath(normalizedPath) else { return nil }
    for root in roots {
      guard let rootReal = Self.canonicalPath(root.path) else { continue }
      if targetReal == rootReal || targetReal.hasPrefix(rootReal + "/") {
        return (root, URL(fileURLWithPath: targetReal))
      }
    }
    return nil
  }

  private func orderedRoots(for parsed: ParsedRef) -> [Root] {
    let preferredLabel: String?
    switch parsed.prefix {
    case "cas", "cas:sha256":
      preferredLabel = "media-cas"
    case "doc":
      preferredLabel = Self.extractDocSHAPrefix(from: parsed.body) != nil ? "media-cas" : nil
    case "icloud":
      preferredLabel = "icloud_docs"
    default:
      preferredLabel = nil
    }
    guard let preferredLabel else { return roots }
    let preferred = roots.filter { $0.label == preferredLabel }
    let others = roots.filter { $0.label != preferredLabel }
    return preferred + others
  }

  private static func extractDocSHAPrefix(from body: String) -> (domainHint: String?, shaPrefix: String)? {
    let parts = body.split(separator: ":", omittingEmptySubsequences: false)
    guard let last = parts.last, last.count >= 12, last.allSatisfy({ $0.isHexDigit }) else {
      return nil
    }
    guard parts.count >= 2 else { return nil }
    let domainHint = String(parts[parts.count - 2]).lowercased()
    return (domainHint.isEmpty ? nil : domainHint, String(last).lowercased())
  }

  private func findLocalFile(parsed: ParsedRef) -> (root: Root, url: URL)? {
    let cleanRef = parsed.body
    let normalizedLower = cleanRef.lowercased()
    let targetName = (cleanRef as NSString).lastPathComponent.lowercased()
    let targetStem = ((cleanRef as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
    let docSHA = parsed.prefix == "doc" ? Self.extractDocSHAPrefix(from: cleanRef) : nil
    let looksLikeSHA = parsed.prefix == "cas:sha256"
      || (cleanRef.count >= 12 && cleanRef.allSatisfy { $0.isHexDigit })
    let candidateRoots = orderedRoots(for: parsed)

    // 1. Direct relative subpath check (fast path, rejects symlink escape via realpath).
    for root in candidateRoots {
      guard let rootReal = Self.canonicalPath(root.path) else { continue }
      let directURL = URL(fileURLWithPath: rootReal).appendingPathComponent(cleanRef)
      if let targetReal = Self.canonicalPath(directURL.path) {
        guard targetReal == rootReal || targetReal.hasPrefix(rootReal + "/") else {
          continue
        }
        var st = stat()
        if lstat(targetReal, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG {
          return (root, URL(fileURLWithPath: targetReal))
        }
      }
      // Also strip leading Docs/ if root itself ends with Docs.
      if normalizedLower.hasPrefix("docs/") && (rootReal as NSString).lastPathComponent.lowercased() == "docs" {
        let rel = String(cleanRef.dropFirst(5))
        let altURL = URL(fileURLWithPath: rootReal).appendingPathComponent(rel)
        if let targetReal = Self.canonicalPath(altURL.path),
          targetReal.hasPrefix(rootReal + "/")
        {
          var st = stat()
          if lstat(targetReal, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG {
            return (root, URL(fileURLWithPath: targetReal))
          }
        }
      }
    }

    // 2. Bounded recursive scan by exact filename / stem / sha256 (matches <hex>.*, <tenant>/<domain>/<hex>.*).
    let fm = FileManager.default
    var scanned = 0
    var fallbackMatch: (root: Root, url: URL)?
    for root in candidateRoots {
      guard let rootReal = Self.canonicalPath(root.path) else { continue }
      let rootURL = URL(fileURLWithPath: rootReal, isDirectory: true)
      var queue: [(URL, Int)] = [(rootURL, 0)]
      while let (dirURL, depth) = queue.first, scanned < Self.maxScanEntries {
        queue.removeFirst()
        guard let children = try? fm.contentsOfDirectory(
          at: dirURL,
          includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey],
          options: [.skipsHiddenFiles]
        ) else { continue }
        for child in children {
          scanned += 1
          if scanned >= Self.maxScanEntries { break }
          let values = try? child.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
          if values?.isSymbolicLink == true { continue }
          if values?.isDirectory == true {
            if depth < Self.maxScanDepth {
              queue.append((child, depth + 1))
            }
            continue
          }
          guard values?.isRegularFile == true else { continue }
          let name = child.lastPathComponent
          let nameLower = name.lowercased()
          let stemLower = (name as NSString).deletingPathExtension.lowercased()
          let matchedByName = nameLower == targetName || (!targetStem.isEmpty && stemLower == targetStem)
          let matchedBySHA = looksLikeSHA && (stemLower == normalizedLower || stemLower.hasPrefix(normalizedLower))
          let matchedByDocSHA = docSHA.map { stemLower.hasPrefix($0.shaPrefix) } ?? false
          if matchedByName || matchedBySHA || matchedByDocSHA {
            if let targetReal = Self.canonicalPath(child.path),
              targetReal.hasPrefix(rootReal + "/")
            {
              let match = (root, URL(fileURLWithPath: targetReal))
              if let docSHA, matchedByDocSHA, !matchedByName && !matchedBySHA {
                let parentLower = child.deletingLastPathComponent().lastPathComponent.lowercased()
                if let domainHint = docSHA.domainHint {
                  if parentLower == domainHint {
                    return match
                  }
                  if fallbackMatch == nil {
                    fallbackMatch = match
                  }
                  continue
                }
              }
              return match
            }
          }
        }
      }
      if root.label == "media-cas", let fallbackMatch {
        return fallbackMatch
      }
    }
    return fallbackMatch
  }

  private struct IndexedDoc {
    let name: String?
    let path: String?
    let sha256: String?
  }

  private func lookupInDocsTable(
    rawRef: String,
    cleanRef: String,
    executor: any QueryExecutor
  ) async -> IndexedDoc? {
    // Prefer canonical `raw.docs__evidence`, falling back to legacy `raw.docs__documents`.
    if let hit = await lookupInTable(
      tableName: "docs__evidence",
      rawRef: rawRef,
      cleanRef: cleanRef,
      executor: executor
    ) {
      return hit
    }
    return await lookupInTable(
      tableName: "docs__documents",
      rawRef: rawRef,
      cleanRef: cleanRef,
      executor: executor
    )
  }

  private func lookupInTable(
    tableName: String,
    rawRef: String,
    cleanRef: String,
    executor: any QueryExecutor
  ) async -> IndexedDoc? {
    guard let aliasIdent = try? SQLSyntax.identifier(catalogAlias),
      let tableIdent = try? SQLSyntax.identifier(tableName)
    else { return nil }
    let colSQL = """
      SELECT column_name FROM information_schema.columns
      WHERE lower(table_catalog) = \(SQLSyntax.literal(catalogAlias.lowercased()))
        AND lower(table_schema) = 'raw'
        AND lower(table_name) = \(SQLSyntax.literal(tableName.lowercased()))
      """
    guard let colTable = try? await executor.query(
      colSQL, budget: QueryBudget(maxRows: 64, maxBytes: 8_192, timeoutSeconds: 4)
    ), !colTable.rows.isEmpty else {
      return nil
    }
    let cols = Set(colTable.rows.compactMap { $0.first?.textRepresentation.lowercased() })
    let idCol = ["doc_id", "document_id"].first { cols.contains($0) }
    let nameCol = ["filename", "file_name", "name", "doc_title", "title"].first { cols.contains($0) }
    let pathCol = ["source_uri", "source_path", "file_path", "path", "rel_path"].first { cols.contains($0) }
    let shaCol = ["sha256", "digest", "content_sha256", "hash"].first { cols.contains($0) }

    var needles: [String] = []
    for candidate in [rawRef.lowercased(), cleanRef.lowercased()] {
      if !candidate.isEmpty && !needles.contains(candidate) {
        needles.append(candidate)
      }
    }
    let lastComponent = (cleanRef as NSString).lastPathComponent.lowercased()
    let stem = ((cleanRef as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
    let looksLikeSHA = cleanRef.count >= 12 && cleanRef.allSatisfy { $0.isHexDigit }

    var preds: [String] = []
    if let idCol, let c = try? SQLSyntax.identifier(idCol) {
      for needle in needles {
        preds.append("lower(CAST(\(c) AS VARCHAR)) = \(SQLSyntax.literal(needle))")
      }
    }
    if let nameCol, let c = try? SQLSyntax.identifier(nameCol) {
      for needle in needles {
        preds.append("lower(CAST(\(c) AS VARCHAR)) = \(SQLSyntax.literal(needle))")
      }
      if !stem.isEmpty && !needles.contains(stem) {
        preds.append("lower(CAST(\(c) AS VARCHAR)) = \(SQLSyntax.literal(stem))")
      }
    }
    if let pathCol, let c = try? SQLSyntax.identifier(pathCol) {
      for needle in needles {
        preds.append("lower(CAST(\(c) AS VARCHAR)) = \(SQLSyntax.literal(needle))")
      }
      if !lastComponent.isEmpty {
        preds.append("ends_with(lower(CAST(\(c) AS VARCHAR)), \(SQLSyntax.literal("/" + lastComponent)))")
      }
    }
    if let shaCol, let c = try? SQLSyntax.identifier(shaCol) {
      for needle in needles {
        preds.append("lower(CAST(\(c) AS VARCHAR)) = \(SQLSyntax.literal(needle))")
      }
      if looksLikeSHA {
        preds.append("starts_with(lower(CAST(\(c) AS VARCHAR)), \(SQLSyntax.literal(cleanRef.lowercased())))")
      }
    }
    guard !preds.isEmpty else { return nil }
    func castExpr(_ col: String?) -> String {
      guard let col, let ident = try? SQLSyntax.identifier(col) else { return "NULL::VARCHAR" }
      return "CAST(\(ident) AS VARCHAR)"
    }
    let selectParts = [castExpr(nameCol), castExpr(pathCol), castExpr(shaCol)]
    let sql = """
      SELECT \(selectParts.joined(separator: ", "))
      FROM \(aliasIdent).raw.\(tableIdent)
      WHERE \(preds.joined(separator: " OR "))
      LIMIT 1
      """
    guard let res = try? await executor.query(
      sql, budget: QueryBudget(maxRows: 1, maxBytes: 4_096, timeoutSeconds: 5)
    ), let row = res.rows.first, row.count >= 3 else {
      return nil
    }
    return IndexedDoc(
      name: row[0] == .null ? nil : row[0].textRepresentation,
      path: row[1] == .null ? nil : row[1].textRepresentation,
      sha256: row[2] == .null ? nil : row[2].textRepresentation
    )
  }

  private func buildFoundResult(ref: String, source: String, url: URL) -> DocResolveResult {
    let name = url.lastPathComponent
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let sizeBytes = (attrs?[.size] as? NSNumber)?.int64Value
    let sha: String?
    if let sizeBytes, sizeBytes <= 10 * 1024 * 1024, let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) {
      sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    } else {
      sha = nil
    }
    let encodedRef = ref.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ref
    let ext = url.pathExtension.lowercased()
    let hasThumb = Self.isImageExtension(ext) || ext == "pdf"
    return DocResolveResult(
      found: true,
      ref: ref,
      source: source,
      name: name,
      mime: Self.mimeType(forPath: name),
      sizeBytes: sizeBytes,
      sha256: sha,
      openUrl: "/api/docs/open?ref=\(encodedRef)",
      thumbUrl: hasThumb ? "/api/docs/open?ref=\(encodedRef)&thumb=1" : nil
    )
  }

  public static func canonicalPath(_ path: String) -> String? {
    var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
    guard realpath(path, &buf) != nil else { return nil }
    let end = buf.firstIndex(of: 0) ?? buf.count
    return String(decoding: buf[..<end].map { UInt8(bitPattern: $0) }, as: UTF8.self)
  }

  public static func isImageExtension(_ ext: String) -> Bool {
    ["jpg", "jpeg", "png", "heic", "heif", "webp", "gif", "bmp", "tif", "tiff"].contains(ext.lowercased())
  }

  public static func mimeType(forPath path: String) -> String {
    switch (path as NSString).pathExtension.lowercased() {
    case "jpg", "jpeg": "image/jpeg"
    case "png": "image/png"
    case "heic": "image/heic"
    case "heif": "image/heif"
    case "webp": "image/webp"
    case "gif": "image/gif"
    case "svg": "image/svg+xml"
    case "pdf": "application/pdf"
    case "txt", "md", "log": "text/plain; charset=utf-8"
    case "json": "application/json; charset=utf-8"
    case "csv": "text/csv; charset=utf-8"
    default: "application/octet-stream"
    }
  }

  public static func makeJPEGThumbnail(from fileURL: URL, maxPixel: Int) -> Data? {
    #if canImport(ImageIO) && canImport(UniformTypeIdentifiers)
    guard let src = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else { return nil }
    let opts: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixel,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
      return nil
    }
    let out = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(
      out, UTType.jpeg.identifier as CFString, 1, nil
    ) else { return nil }
    CGImageDestinationAddImage(dest, cgImg, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return out as Data
    #else
    return nil
    #endif
  }

  public static func makePDFThumbnail(from fileURL: URL, maxPixel: Int) -> Data? {
    #if canImport(PDFKit) && canImport(ImageIO) && canImport(UniformTypeIdentifiers)
    guard let pdf = PDFDocument(url: fileURL),
      !pdf.isLocked,
      let page = pdf.page(at: 0),
      let pageRef = page.pageRef
    else { return nil }
    let bounds = page.bounds(for: .mediaBox)
    guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else {
      return nil
    }
    let maxSide = max(bounds.width, bounds.height)
    let scale = CGFloat(max(64, maxPixel)) / maxSide
    let width = max(1, Int((bounds.width * scale).rounded(.up)))
    let height = max(1, Int((bounds.height * scale).rounded(.up)))
    guard let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { return nil }
    let raster = CGRect(x: 0, y: 0, width: width, height: height)
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(raster)
    context.concatenate(pageRef.getDrawingTransform(.mediaBox, rect: raster, rotate: 0, preserveAspectRatio: true))
    context.drawPDFPage(pageRef)
    guard let cgImg = context.makeImage() else { return nil }
    let out = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(
      out, UTType.jpeg.identifier as CFString, 1, nil
    ) else { return nil }
    CGImageDestinationAddImage(dest, cgImg, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return out as Data
    #else
    return nil
    #endif
  }
}
