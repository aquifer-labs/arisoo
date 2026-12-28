import ArisooCore
import CryptoKit
import Darwin
import Foundation
#if canImport(ImageIO) && canImport(UniformTypeIdentifiers)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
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

  /// Validates a caller-supplied ref, rejecting path traversal, backslashes, NUL/control chars,
  /// and encoded traversal tokens before touching the filesystem.
  public static func validateRef(_ rawRef: String) throws -> String {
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
    for candidate in [trimmed, decoded] {
      let stripped = candidate.hasPrefix("doc:") ? String(candidate.dropFirst(4)) : candidate
      if stripped == ".."
        || stripped.hasPrefix("../")
        || stripped.hasSuffix("/..")
        || stripped.contains("/../")
        || stripped.hasPrefix("/")
        || stripped.hasPrefix("~")
      {
        throw ArisooError.securityViolation("Path traversal or absolute path forbidden in document ref.")
      }
    }
    return decoded.hasPrefix("doc:") ? String(decoded.dropFirst(4)) : decoded
  }

  /// Resolves a ref to metadata across configured roots (`media-cas`, `icloud_docs`) and optionally
  /// `lake.raw.docs__documents`.
  public func resolve(
    ref rawRef: String,
    executor: (any QueryExecutor)? = nil
  ) async throws -> DocResolveResult {
    let cleanRef = try Self.validateRef(rawRef)
    if let match = findLocalFile(ref: cleanRef) {
      return buildFoundResult(ref: rawRef, source: match.root.label, url: match.url)
    }
    if let executor, let indexed = await lookupInDocsTable(ref: cleanRef, executor: executor) {
      if let localPath = indexed.path, let contained = containAbsolutePath(localPath) {
        return buildFoundResult(ref: rawRef, source: contained.root.label, url: contained.url)
      }
      if let sha = indexed.sha256, !sha.isEmpty, let match = findLocalFile(ref: sha) {
        return buildFoundResult(ref: rawRef, source: match.root.label, url: match.url)
      }
      if let name = indexed.name, !name.isEmpty, let match = findLocalFile(ref: name) {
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
  /// thumbnail (max 640px) via ImageIO when `thumb` is true.
  public func open(
    ref rawRef: String,
    thumb: Bool,
    executor: (any QueryExecutor)? = nil
  ) async throws -> DocOpenPayload {
    let cleanRef = try Self.validateRef(rawRef)
    let matched: (root: Root, url: URL)
    if let local = findLocalFile(ref: cleanRef) {
      matched = local
    } else if let executor, let indexed = await lookupInDocsTable(ref: cleanRef, executor: executor) {
      if let p = indexed.path, let contained = containAbsolutePath(p) {
        matched = contained
      } else if let sha = indexed.sha256, !sha.isEmpty, let bySha = findLocalFile(ref: sha) {
        matched = bySha
      } else if let name = indexed.name, !name.isEmpty, let byName = findLocalFile(ref: name) {
        matched = byName
      } else {
        throw ArisooError.notFound("Document '\(cleanRef)' is indexed but not available inside allowed roots.")
      }
    } else {
      throw ArisooError.notFound("Document '\(cleanRef)' not found.")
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
    if thumb, Self.isImageExtension(fileURL.pathExtension) {
      if let jpeg = Self.makeJPEGThumbnail(from: fileURL, maxPixel: Self.defaultThumbnailMaxPixel) {
        return DocOpenPayload(data: jpeg, contentType: "image/jpeg", fileName: fileName + ".jpg")
      }
    }
    let data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
    let mime = Self.mimeType(forPath: fileName)
    return DocOpenPayload(data: data, contentType: mime, fileName: fileName)
  }

  // MARK: - Containment & Search

  private func containAbsolutePath(_ rawPath: String) -> (root: Root, url: URL)? {
    guard let targetReal = Self.canonicalPath(rawPath) else { return nil }
    for root in roots {
      guard let rootReal = Self.canonicalPath(root.path) else { continue }
      if targetReal == rootReal || targetReal.hasPrefix(rootReal + "/") {
        return (root, URL(fileURLWithPath: targetReal))
      }
    }
    return nil
  }

  private func findLocalFile(ref cleanRef: String) -> (root: Root, url: URL)? {
    let normalizedLower = cleanRef.lowercased()
    let targetName = (cleanRef as NSString).lastPathComponent.lowercased()
    let targetStem = ((cleanRef as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
    let looksLikeSHA = cleanRef.count >= 12
      && cleanRef.allSatisfy { $0.isHexDigit }

    // 1. Direct relative subpath check (fast path, rejects symlink escape via realpath).
    for root in roots {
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

    // 2. Bounded recursive scan by exact filename / stem / sha256.
    let fm = FileManager.default
    var scanned = 0
    for root in roots {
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
          let matchedBySHA = looksLikeSHA && stemLower.hasPrefix(normalizedLower)
          if matchedByName || matchedBySHA {
            if let targetReal = Self.canonicalPath(child.path),
              targetReal.hasPrefix(rootReal + "/")
            {
              return (root, URL(fileURLWithPath: targetReal))
            }
          }
        }
      }
    }
    return nil
  }

  private struct IndexedDoc {
    let name: String?
    let path: String?
    let sha256: String?
  }

  private func lookupInDocsTable(ref: String, executor: any QueryExecutor) async -> IndexedDoc? {
    guard let aliasIdent = try? SQLSyntax.identifier(catalogAlias) else { return nil }
    let colSQL = """
      SELECT column_name FROM information_schema.columns
      WHERE lower(table_catalog) = \(SQLSyntax.literal(catalogAlias.lowercased()))
        AND lower(table_schema) = 'raw'
        AND lower(table_name) = 'docs__documents'
      """
    guard let colTable = try? await executor.query(
      colSQL, budget: QueryBudget(maxRows: 64, maxBytes: 8_192, timeoutSeconds: 4)
    ), !colTable.rows.isEmpty else {
      return nil
    }
    let cols = Set(colTable.rows.compactMap { $0.first?.textRepresentation.lowercased() })
    let nameCol = ["file_name", "filename", "name", "title"].first { cols.contains($0) }
    let pathCol = ["source_path", "file_path", "path", "rel_path"].first { cols.contains($0) }
    let shaCol = ["sha256", "content_sha256", "hash"].first { cols.contains($0) }
    let needle = ref.lowercased()
    let lit = SQLSyntax.literal(needle)
    let stem = ((ref as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
    var preds: [String] = []
    if let nameCol {
      let c = try? SQLSyntax.identifier(nameCol)
      if let c {
        preds.append("lower(CAST(\(c) AS VARCHAR)) = \(lit)")
        if !stem.isEmpty && stem != needle {
          preds.append("lower(CAST(\(c) AS VARCHAR)) = \(SQLSyntax.literal(stem))")
        }
      }
    }
    if let pathCol {
      let c = try? SQLSyntax.identifier(pathCol)
      if let c {
        preds.append("lower(CAST(\(c) AS VARCHAR)) = \(lit)")
        preds.append("ends_with(lower(CAST(\(c) AS VARCHAR)), \(SQLSyntax.literal("/" + (ref as NSString).lastPathComponent.lowercased())))")
      }
    }
    if let shaCol {
      let c = try? SQLSyntax.identifier(shaCol)
      if let c {
        preds.append("lower(CAST(\(c) AS VARCHAR)) = \(lit)")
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
      FROM \(aliasIdent).raw.docs__documents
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
    let isImg = Self.isImageExtension(url.pathExtension)
    return DocResolveResult(
      found: true,
      ref: ref,
      source: source,
      name: name,
      mime: Self.mimeType(forPath: name),
      sizeBytes: sizeBytes,
      sha256: sha,
      openUrl: "/api/docs/open?ref=\(encodedRef)",
      thumbUrl: isImg ? "/api/docs/open?ref=\(encodedRef)&thumb=1" : nil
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
}
