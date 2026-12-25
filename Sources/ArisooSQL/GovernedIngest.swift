import ArisooCore
import ArisooEngine
import CryptoKit
import Foundation

/// Shared sanitizer treating all ingested document/OCR/event text strictly as untrusted data.
public enum UntrustedTextSanitizer {
  /// Strips C0/C1 control characters (preserving `\n`, `\t`), DEL, and Unicode bidi overrides.
  public static func sanitize(_ input: String) -> String {
    var out = String.UnicodeScalarView()
    out.reserveCapacity(input.unicodeScalars.count)
    for scalar in input.unicodeScalars {
      let v = scalar.value
      if v == 0x09 || v == 0x0A {
        out.append(scalar)
      } else if v == 0x0D {
        continue
      } else if v < 0x20 || v == 0x7F || (v >= 0x80 && v <= 0x9F) {
        continue
      } else if (v >= 0x202A && v <= 0x202E) || (v >= 0x2066 && v <= 0x2069) || v == 0xFEFF {
        continue
      } else {
        out.append(scalar)
      }
    }
    return String(out)
  }
}

/// Hardened iCloud-safe document ingest service (`arisoo_ingest_document`).
///
/// Enforces canonical root allowlist (trailing `/` containment), optional subpath prefix
/// allowlist (NFC-normalized for Cyrillic paths), full symlink-component rejection,
/// `.icloud` placeholder & unresolved conflict rejection, zero-TOCTOU `NSFileCoordinator`
/// single-FD read with `(st_dev, st_ino)` identity verification, untrusted text sanitization,
/// explicit `dry_run`/`proposed`/`verified` approval separation, monotonic head promotion,
/// and atomic transactional outbox emission.
public struct DocumentIngestService: Sendable {
  public struct Config: Sendable, Equatable {
    public let allowedRoots: [URL]
    public let allowedSubpathPrefixes: [String]
    public let maxFileBytes: Int

    public static let defaultSubpathPrefixes: [String] = [
      "10. Medcard",
      "12. Ветеринарные документы",
      "05. Работа",
      "06. Дипломы",
    ]

    public init(
      allowedRoots: [URL],
      allowedSubpathPrefixes: [String] = Self.defaultSubpathPrefixes,
      maxFileBytes: Int = 64 * 1024 * 1024
    ) {
      self.allowedRoots = allowedRoots.map(Self.normalizedDirectoryURL)
      self.allowedSubpathPrefixes = allowedSubpathPrefixes.map(Self.normalizedSubpathPrefix)
      self.maxFileBytes = max(1, maxFileBytes)
    }

    static func normalizedSubpathPrefix(_ raw: String) -> String {
      var trimmed = raw.precomposedStringWithCanonicalMapping
      while trimmed.count > 1 && trimmed.hasSuffix("/") {
        trimmed.removeLast()
      }
      return trimmed
    }

    private static func normalizedDirectoryURL(_ url: URL) -> URL {
      let resolved = url.resolvingSymlinksInPath().standardizedFileURL
      let p = resolved.path
      if p.count > 1 && p.hasSuffix("/") {
        let trimmed = p.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(fileURLWithPath: "/" + trimmed, isDirectory: true)
      }
      return resolved
    }
  }

  public struct Request: Sendable, Equatable {
    public let path: String
    public let tenant: String
    public let domain: String
    public let phase: IngestUpsert.Phase
    public let documentID: String?
    public let revision: Int64?
    public let sourceModifiedAt: Date?
    public let writeOutbox: Bool
    public let proposal: String?
    public let proposer: String
    public let approver: String?
    public let approvalToken: String?
    public let expectedApprovalTokenSHA256: String?
    public let isOperatorApproved: Bool
    public let expiresInSeconds: TimeInterval
    public let now: Date

    public init(
      path: String,
      tenant: String,
      domain: String,
      phase: IngestUpsert.Phase = .proposed,
      documentID: String? = nil,
      revision: Int64? = nil,
      sourceModifiedAt: Date? = nil,
      writeOutbox: Bool = true,
      proposal: String? = nil,
      proposer: String = "anonymous",
      approver: String? = nil,
      approvalToken: String? = nil,
      expectedApprovalTokenSHA256: String? = nil,
      isOperatorApproved: Bool = false,
      expiresInSeconds: TimeInterval = 3600,
      now: Date = .now
    ) {
      self.path = path
      self.tenant = tenant
      self.domain = domain
      self.phase = phase
      self.documentID = documentID
      self.revision = revision
      self.sourceModifiedAt = sourceModifiedAt
      self.writeOutbox = writeOutbox
      self.proposal = proposal
      self.proposer = proposer
      self.approver = approver
      self.approvalToken = approvalToken
      self.expectedApprovalTokenSHA256 = expectedApprovalTokenSHA256
      self.isOperatorApproved = isOperatorApproved
      self.expiresInSeconds = expiresInSeconds
      self.now = now
    }
  }

  public struct ApprovalRequest: Sendable, Equatable {
    public let proposalID: String
    public let tenant: String
    public let domain: String
    public let approver: String
    public let expectedDigest: String?
    public let approvalToken: String?
    public let expectedApprovalTokenSHA256: String?
    public let isOperatorApproved: Bool
    public let now: Date

    public init(
      proposalID: String,
      tenant: String,
      domain: String,
      approver: String,
      expectedDigest: String? = nil,
      approvalToken: String? = nil,
      expectedApprovalTokenSHA256: String? = nil,
      isOperatorApproved: Bool = false,
      now: Date = .now
    ) {
      self.proposalID = proposalID
      self.tenant = tenant
      self.domain = domain
      self.approver = approver
      self.expectedDigest = expectedDigest
      self.approvalToken = approvalToken
      self.expectedApprovalTokenSHA256 = expectedApprovalTokenSHA256
      self.isOperatorApproved = isOperatorApproved
      self.now = now
    }
  }

  public struct Result: Codable, Sendable, Equatable {
    public let phase: IngestUpsert.Phase
    public let documentID: String
    public let digest: String
    public let proposalDigest: String?
    public let kind: String
    public let tenant: String
    public let domain: String
    public let relativePath: String
    public let chunkCount: Int
    public let deduplicated: Bool
    public let headStatus: DocumentEvidence.PromotionStatus?
    public let revision: Int64
    public let proposal: String?
    public let outboxWritten: Bool
    public let untrustedData: Bool

    public init(
      phase: IngestUpsert.Phase,
      documentID: String,
      digest: String,
      proposalDigest: String? = nil,
      kind: String,
      tenant: String,
      domain: String,
      relativePath: String,
      chunkCount: Int,
      deduplicated: Bool,
      headStatus: DocumentEvidence.PromotionStatus?,
      revision: Int64,
      proposal: String?,
      outboxWritten: Bool,
      untrustedData: Bool
    ) {
      self.phase = phase
      self.documentID = documentID
      self.digest = digest
      self.proposalDigest = proposalDigest
      self.kind = kind
      self.tenant = tenant
      self.domain = domain
      self.relativePath = relativePath
      self.chunkCount = chunkCount
      self.deduplicated = deduplicated
      self.headStatus = headStatus
      self.revision = revision
      self.proposal = proposal
      self.outboxWritten = outboxWritten
      self.untrustedData = untrustedData
    }
  }

  public let config: Config

  public init(config: Config) {
    self.config = config
  }

  public func ingest(
    _ request: Request, catalog: String, engine: ArisooEngine
  ) async throws -> Result {
    guard TenantScope.isValidIdentifier(request.tenant),
      TenantScope.isValidIdentifier(request.domain)
    else { throw ArisooError.tenantViolation("Invalid tenant or domain identifier.") }

    // Fail-closed authorization check BEFORE reading/writing for `.verified`.
    let cleanApprover: String?
    if request.phase == .verified {
      cleanApprover = try IngestUpsert.validateApprovalAuthorization(
        approver: request.approver,
        approvalToken: request.approvalToken,
        expectedApprovalTokenSHA256: request.expectedApprovalTokenSHA256,
        isOperatorApproved: request.isOperatorApproved
      )
      guard let proposal = request.proposal, UUID(uuidString: proposal) != nil else {
        throw ArisooError.invalidData("Verified document ingest requires a valid proposal UUID.")
      }
    } else {
      cleanApprover = nil
    }

    let (matchedRoot, relativePath, fileURL, preStat) = try validateAndResolvePathWithStat(request.path)
    let cleanDoc = try Self.readAndExtractDocument(
      root: matchedRoot, relativePath: relativePath, fileURL: fileURL,
      preStat: preStat, maxBytes: config.maxFileBytes
    )

    let docID: String
    if let explicit = request.documentID?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
      docID = explicit
    } else {
      docID = relativePath
    }
    guard docID.utf8.count <= 256, !docID.utf8.contains(0) else {
      throw ArisooError.invalidData("Document ID exceeds bounds.")
    }

    let metadataValue = Self.proposalMetadata(
      relativePath: relativePath,
      docID: docID,
      doc: cleanDoc,
      revision: request.revision,
      sourceModifiedAt: request.sourceModifiedAt,
      writeOutbox: request.writeOutbox
    )
    let recordKey = "doc:\(docID)"

    switch request.phase {
    case .dryRun:
      // ZERO DB DDL, ZERO writes, ZERO outbox.
      return Result(
        phase: .dryRun,
        documentID: docID,
        digest: cleanDoc.digest,
        proposalDigest: nil,
        kind: cleanDoc.kind,
        tenant: request.tenant,
        domain: request.domain,
        relativePath: relativePath,
        chunkCount: cleanDoc.chunks.count,
        deduplicated: false,
        headStatus: nil,
        revision: request.revision ?? 0,
        proposal: nil,
        outboxWritten: false,
        untrustedData: true
      )

    case .proposed:
      // Record proposal metadata ONLY in ops.ingest__audit — NEVER promote docs__heads or outbox.
      let upsertRes = try await IngestUpsert.run(
        phase: .proposed, tenant: request.tenant, domain: request.domain,
        key: recordKey, value: metadataValue,
        proposal: nil, catalog: catalog, engine: engine,
        proposer: request.proposer, expiresInSeconds: request.expiresInSeconds,
        now: request.now
      )
      return Result(
        phase: .proposed,
        documentID: docID,
        digest: cleanDoc.digest,
        proposalDigest: upsertRes.objectValue?["digest"]?.stringValue,
        kind: cleanDoc.kind,
        tenant: request.tenant,
        domain: request.domain,
        relativePath: relativePath,
        chunkCount: cleanDoc.chunks.count,
        deduplicated: false,
        headStatus: nil,
        revision: request.revision ?? 0,
        proposal: upsertRes.objectValue?["proposal"]?.stringValue,
        outboxWritten: false,
        untrustedData: true
      )

    case .verified:
      let proposalID = request.proposal!
      let approverPrincipal = cleanApprover!
      let metaBytes = try metadataValue.encoded()
      let proposalDigest = IngestUpsert.sha256Hex(metaBytes)
      return try await Self.commitVerifiedDocument(
        doc: cleanDoc,
        docID: docID,
        relativePath: relativePath,
        recordKey: recordKey,
        metadataJSON: String(decoding: metaBytes, as: UTF8.self),
        proposalID: proposalID,
        proposalDigest: proposalDigest,
        tenant: request.tenant,
        domain: request.domain,
        approver: approverPrincipal,
        revision: request.revision,
        sourceModifiedAt: request.sourceModifiedAt,
        writeOutbox: request.writeOutbox,
        now: request.now,
        catalog: catalog,
        engine: engine
      )
    }
  }

  /// Approves and atomically materializes a stored `.proposed` document ingest by `proposalID`.
  public func approve(
    _ request: ApprovalRequest, catalog: String, engine: ArisooEngine
  ) async throws -> Result {
    guard TenantScope.isValidIdentifier(request.tenant),
      TenantScope.isValidIdentifier(request.domain)
    else { throw ArisooError.tenantViolation("Invalid tenant or domain identifier.") }

    let approverPrincipal = try IngestUpsert.validateApprovalAuthorization(
      approver: request.approver,
      approvalToken: request.approvalToken,
      expectedApprovalTokenSHA256: request.expectedApprovalTokenSHA256,
      isOperatorApproved: request.isOperatorApproved
    )

    let stored = try await IngestUpsert.fetchProposal(
      proposalID: request.proposalID, tenant: request.tenant, domain: request.domain,
      keyPrefix: "doc:", catalog: catalog, engine: engine
    )
    guard let payloadString = stored.payload,
      let payloadData = payloadString.data(using: .utf8),
      let obj = (try? JSONValue.parse(data: payloadData))?.objectValue
    else {
      throw ArisooError.invalidData("Document proposal is missing stored metadata payload.")
    }
    guard IngestUpsert.sha256Hex(payloadData) == stored.digest else {
      throw ArisooError.securityViolation("Stored document proposal payload failed digest verification.")
    }
    guard let relativePath = obj["relative_path"]?.stringValue,
      let docID = obj["document_id"]?.stringValue,
      let expectedDocDigest = obj["document_digest"]?.stringValue
    else {
      throw ArisooError.invalidData("Document proposal metadata is incomplete.")
    }
    if let callerDigest = request.expectedDigest?.trimmingCharacters(in: .whitespacesAndNewlines),
      !callerDigest.isEmpty
    {
      guard callerDigest == stored.digest else {
        throw ArisooError.securityViolation("Document proposal digest mismatch.")
      }
    }

    let requestedRevision = obj["revision"]?.int64Value
    let sourceModifiedAt: Date? = obj["source_modified_at_ms"]?.int64Value.map {
      Date(timeIntervalSince1970: Double($0) / 1000.0)
    }
    let writeOutbox = obj["write_outbox"]?.boolValue ?? true

    // Re-validate and re-read from disk via single verified FD; ensure bytes match proposal digest.
    let (matchedRoot, resolvedRelative, fileURL, preStat) = try validateAndResolvePathWithStat(relativePath)
    let cleanDoc = try Self.readAndExtractDocument(
      root: matchedRoot, relativePath: resolvedRelative, fileURL: fileURL,
      preStat: preStat, maxBytes: config.maxFileBytes
    )
    guard cleanDoc.digest == expectedDocDigest else {
      throw ArisooError.securityViolation(
        "Document content changed since proposal was recorded; re-propose before approval."
      )
    }

    return try await Self.commitVerifiedDocument(
      doc: cleanDoc,
      docID: docID,
      relativePath: resolvedRelative,
      recordKey: stored.recordKey,
      metadataJSON: payloadString,
      proposalID: request.proposalID,
      proposalDigest: stored.digest,
      tenant: request.tenant,
      domain: request.domain,
      approver: approverPrincipal,
      revision: requestedRevision,
      sourceModifiedAt: sourceModifiedAt,
      writeOutbox: writeOutbox,
      now: request.now,
      catalog: catalog,
      engine: engine
    )
  }

  /// Validates containment (with trailing `/`), rejects traversal/`..`, `.icloud` placeholders,
  /// and symlink components.
  public func validateAndResolvePath(_ rawPath: String) throws -> (root: URL, relative: String, url: URL) {
    let (root, relative, url, _) = try validateAndResolvePathWithStat(rawPath)
    return (root, relative, url)
  }

  private func validateAndResolvePathWithStat(
    _ rawPath: String
  ) throws -> (root: URL, relative: String, url: URL, fileStat: stat) {
    let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.utf8.contains(0) else {
      throw ArisooError.securityViolation("Empty or invalid document path.")
    }
    guard !config.allowedRoots.isEmpty else {
      throw ArisooError.invalidConfig("No allowed iCloud Docs roots configured.")
    }

    let rawParts = trimmed.split(separator: "/").map(String.init)
    guard !rawParts.contains("..") else {
      throw ArisooError.securityViolation("Path traversal ('..') is forbidden in document ingest.")
    }
    if let last = rawParts.last, Self.isICloudPlaceholderName(last) {
      throw ArisooError.invalidData("Unresolved .icloud placeholder; download the file before ingest.")
    }

    var matched: (URL, String, URL, stat)?
    let nfcInput = trimmed.precomposedStringWithCanonicalMapping

    for root in config.allowedRoots {
      let rootPath = root.path.precomposedStringWithCanonicalMapping
      let rootPrefix = rootPath == "/" ? "/" : rootPath + "/"
      let candidateRelative: String
      if trimmed.hasPrefix("/") {
        let candidateURL = URL(fileURLWithPath: trimmed).standardizedFileURL
        let candidateNFC = candidateURL.path.precomposedStringWithCanonicalMapping
        guard candidateNFC.hasPrefix(rootPrefix) else { continue }
        candidateRelative = String(candidateNFC.dropFirst(rootPrefix.count))
      } else {
        candidateRelative = nfcInput
      }

      let components = candidateRelative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
      guard !components.isEmpty, !components.contains(""), !components.contains(".."), !components.contains(".") else {
        throw ArisooError.securityViolation("Invalid relative path component.")
      }
      if let last = components.last, Self.isICloudPlaceholderName(last) {
        throw ArisooError.invalidData("Unresolved .icloud placeholder; download the file before ingest.")
      }

      var cursor = root
      var exists = true
      var finalStat = stat()
      for (idx, comp) in components.enumerated() {
        cursor = cursor.appendingPathComponent(comp)
        var st = stat()
        guard lstat(cursor.path, &st) == 0 else {
          exists = false
          break
        }
        if (st.st_mode & S_IFMT) == S_IFLNK {
          throw ArisooError.securityViolation("Symlink component rejected in document ingest: \(comp)")
        }
        if idx == components.count - 1 {
          guard (st.st_mode & S_IFMT) == S_IFREG else {
            throw ArisooError.invalidData("Document ingest path must point to a regular file.")
          }
          finalStat = st
        }
      }
      guard exists else { continue }

      let canonical = cursor.resolvingSymlinksInPath().standardizedFileURL
      guard canonical.path.precomposedStringWithCanonicalMapping.hasPrefix(rootPrefix) else {
        throw ArisooError.securityViolation("Canonical document path escapes allowed root.")
      }
      matched = (root, candidateRelative, canonical, finalStat)
      break
    }

    guard let (root, relative, url, fileStat) = matched else {
      throw ArisooError.securityViolation("Document path is outside allowed iCloud Docs roots or does not exist.")
    }

    if !config.allowedSubpathPrefixes.isEmpty {
      let relNFC = relative.precomposedStringWithCanonicalMapping
      let allowed = config.allowedSubpathPrefixes.contains { prefix in
        let norm = Config.normalizedSubpathPrefix(prefix)
        guard !norm.isEmpty, norm != "/" else { return false }
        return relNFC == norm || relNFC.hasPrefix(norm + "/")
      }
      guard allowed else {
        throw ArisooError.securityViolation(
          "Document subpath '\(relative)' is outside the configured allowlist."
        )
      }
    }

    return (root, relative, url, fileStat)
  }

  private static func proposalMetadata(
    relativePath: String,
    docID: String,
    doc: DocumentExtractor.Document,
    revision: Int64?,
    sourceModifiedAt: Date?,
    writeOutbox: Bool
  ) -> JSONValue {
    var dict: [String: JSONValue] = [
      "relative_path": .string(relativePath),
      "document_id": .string(docID),
      "document_digest": .string(doc.digest),
      "kind": .string(doc.kind),
      "chunk_count": .integer(Int64(doc.chunks.count)),
      "write_outbox": .bool(writeOutbox),
    ]
    if let revision { dict["revision"] = .integer(revision) }
    if let sourceModifiedAt {
      dict["source_modified_at_ms"] = .integer(Int64((sourceModifiedAt.timeIntervalSince1970 * 1000.0).rounded()))
    }
    return .object(dict)
  }

  private static func commitVerifiedDocument(
    doc: DocumentExtractor.Document,
    docID: String,
    relativePath: String,
    recordKey: String,
    metadataJSON: String,
    proposalID: String,
    proposalDigest: String,
    tenant: String,
    domain: String,
    approver: String,
    revision: Int64?,
    sourceModifiedAt: Date?,
    writeOutbox: Bool,
    now: Date,
    catalog: String,
    engine: ArisooEngine
  ) async throws -> Result {
    if let revision, revision <= 0 {
      throw ArisooError.invalidData("Document revision must be a positive integer.")
    }
    let scope = "\(tenant):\(domain)"
    let nowMS = Int64((now.timeIntervalSince1970 * 1000.0).rounded())
    let lockKey = "\(catalog)|\(tenant)|\(domain)|\(recordKey)"

    return try await IngestUpsert.withKeyLock(key: lockKey) {
      let raw = ArisooEngine.sqlIdentifier(catalog) + ".raw"
      let ops = ArisooEngine.sqlIdentifier(catalog) + ".ops"
      let quote = ArisooEngine.sqlSingleQuoted

      try await IngestUpsert.ensureCoreTables(raw: raw, ops: ops, engine: engine)
      try await engine.execute("""
        CREATE TABLE IF NOT EXISTS \(raw).docs__evidence (
          tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR, kind VARCHAR,
          extracted_at TIMESTAMPTZ, revoked BOOLEAN NOT NULL DEFAULT false,
          revision BIGINT DEFAULT 0, source_modified_at TIMESTAMPTZ
        );
        CREATE TABLE IF NOT EXISTS \(raw).docs__chunks (
          tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR,
          ordinal BIGINT, text VARCHAR
        );
        CREATE TABLE IF NOT EXISTS \(raw).docs__heads (
          tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR,
          revoked BOOLEAN NOT NULL DEFAULT false,
          revision BIGINT DEFAULT 0, source_modified_at TIMESTAMPTZ, promoted_at TIMESTAMPTZ
        );
        ALTER TABLE \(raw).docs__evidence ADD COLUMN IF NOT EXISTS revision BIGINT DEFAULT 0;
        ALTER TABLE \(raw).docs__evidence ADD COLUMN IF NOT EXISTS source_modified_at TIMESTAMPTZ;
        ALTER TABLE \(raw).docs__heads ADD COLUMN IF NOT EXISTS revision BIGINT DEFAULT 0;
        ALTER TABLE \(raw).docs__heads ADD COLUMN IF NOT EXISTS source_modified_at TIMESTAMPTZ;
        ALTER TABLE \(raw).docs__heads ADD COLUMN IF NOT EXISTS promoted_at TIMESTAMPTZ;
        """)

      let propRows = try await engine.query("""
        SELECT digest, principal, scope, epoch_ms(expires_at)::BIGINT, COALESCE(base_revision, 0)::BIGINT
        FROM \(ops).ingest__audit
        WHERE tenant = ? AND domain = ? AND record_key = ? AND proposal = ? AND phase = 'proposed'
        LIMIT 1
        """, bindings: [.string(tenant), .string(domain), .string(recordKey), .string(proposalID)])
      guard let prop = propRows.rows.first else {
        throw ArisooError.invalidData("Document ingest proposal not found for this tenant, domain, and document.")
      }
      let propDigest = prop[0].textRepresentation
      let propPrincipal = prop[1].textRepresentation
      let propScope = prop[2].textRepresentation
      let propExpiresMS: Int64? = { if case .int64(let ms) = prop[3] { return ms }; return nil }()
      let propBaseRevision: Int64 = { if case .int64(let rev) = prop[4] { return rev }; return 0 }()

      let usedRows = try await engine.query("""
        SELECT 1 FROM \(ops).ingest__audit
        WHERE tenant = ? AND domain = ? AND record_key = ? AND proposal = ? AND phase = 'verified'
        LIMIT 1
        """, bindings: [.string(tenant), .string(domain), .string(recordKey), .string(proposalID)])
      guard usedRows.returnedRows == 0 else {
        throw ArisooError.invalidData("Document ingest proposal has already been verified.")
      }
      guard propDigest == proposalDigest else {
        throw ArisooError.securityViolation("Document proposal digest does not match.")
      }
      guard propScope == scope else {
        throw ArisooError.securityViolation("Document proposal scope does not match.")
      }
      guard !propPrincipal.isEmpty, propPrincipal.lowercased() != approver.lowercased() else {
        throw ArisooError.securityViolation("Proposer '\(propPrincipal)' cannot self-approve document ingest.")
      }
      guard let propExpiresMS, nowMS <= propExpiresMS else {
        throw ArisooError.invalidData("Document ingest proposal has expired.")
      }

      let curRevRows = try await engine.query("""
        SELECT COALESCE(MAX(revision), 0)::BIGINT FROM \(raw).ingest__records
        WHERE tenant = ? AND domain = ? AND record_key = ?
        """, bindings: [.string(tenant), .string(domain), .string(recordKey)])
      let currentRecordRevision: Int64 = {
        if let row = curRevRows.rows.first, case .int64(let r) = row[0] { return r }
        return 0
      }()
      guard propBaseRevision == currentRecordRevision else {
        throw ArisooError.invalidData(
          "Document proposal base revision (\(propBaseRevision)) is stale; current is \(currentRecordRevision)."
        )
      }

      let headRows = try await engine.query("""
        SELECT digest, revoked, COALESCE(revision, 0)::BIGINT,
          epoch_ms(source_modified_at)::BIGINT
        FROM \(raw).docs__heads
        WHERE tenant = ? AND domain = ? AND document_id = ?
        ORDER BY COALESCE(revision, 0) DESC, promoted_at DESC NULLS LAST
        LIMIT 1
        """, bindings: [.string(tenant), .string(domain), .string(docID)])

      var headDigest: String?
      var headRevoked = false
      var headRevision: Int64 = 0
      var headSourceModifiedMS: Int64?
      if let row = headRows.rows.first {
        if case .string(let d) = row[0] { headDigest = d }
        if case .bool(let r) = row[1] { headRevoked = r }
        if case .int64(let rev) = row[2] { headRevision = rev }
        if case .int64(let ms) = row[3] { headSourceModifiedMS = ms }
      }
      if headRevoked {
        throw ArisooError.invalidData("Rejected document promotion: active head is revoked.")
      }

      let isUnchanged = (headDigest != nil && headDigest == doc.digest)
      let incomingSourceMS = sourceModifiedAt.map { Int64(($0.timeIntervalSince1970 * 1000.0).rounded()) }

      if !isUnchanged && headDigest != nil {
        let existingEv = try await engine.query("""
          SELECT 1 FROM \(raw).docs__evidence
          WHERE tenant = ? AND domain = ? AND document_id = ? AND digest = ?
          LIMIT 1
          """, bindings: [.string(tenant), .string(domain), .string(docID), .string(doc.digest)])
        if existingEv.returnedRows > 0 {
          throw ArisooError.invalidData(
            "Rejected monotonic head regression: digest '\(doc.digest.prefix(12))' was previously superseded."
          )
        }
        if let revision, revision <= headRevision {
          throw ArisooError.invalidData(
            "Rejected monotonic head regression: incoming revision \(revision) <= active revision \(headRevision)."
          )
        }
        if revision == nil, let incomingSourceMS, let headSourceModifiedMS, incomingSourceMS < headSourceModifiedMS {
          throw ArisooError.invalidData(
            "Rejected monotonic head regression: source timestamp precedes active head."
          )
        }
      }

      guard currentRecordRevision < Int64.max else {
        throw ArisooError.invalidData("Revision overflow: maximum revision reached.")
      }
      let newRecordRevision = currentRecordRevision + 1
      let nextDocRevision: Int64
      if isUnchanged {
        nextDocRevision = headRevision
      } else {
        guard headRevision < Int64.max else {
          throw ArisooError.invalidData("Revision overflow: maximum revision reached.")
        }
        nextDocRevision = max(headRevision + 1, revision ?? 1)
      }
      let sourceTimestampSQL = incomingSourceMS.map { "to_timestamp(\($0)::DOUBLE / 1000.0)" } ?? "NULL::TIMESTAMPTZ"
      let identity = "tenant = \(quote(tenant)) AND domain = \(quote(domain)) AND document_id = \(quote(docID))"
      let header = [tenant, domain, docID, doc.digest].map(quote).joined(separator: ", ")

      let approvalGuard = """
        SELECT CASE WHEN EXISTS (
          SELECT 1 FROM \(ops).ingest__audit p
          WHERE p.tenant = \(quote(tenant)) AND p.domain = \(quote(domain))
            AND p.record_key = \(quote(recordKey)) AND p.proposal = \(quote(proposalID))
            AND p.digest = \(quote(proposalDigest)) AND p.phase = 'proposed'
            AND p.scope = \(quote(scope)) AND lower(p.principal) <> lower(\(quote(approver)))
            AND p.expires_at >= to_timestamp(\(nowMS)::DOUBLE / 1000.0)
            AND COALESCE(p.base_revision, 0) = COALESCE((
              SELECT MAX(COALESCE(r.revision, 0)) FROM \(raw).ingest__records r
              WHERE r.tenant = \(quote(tenant)) AND r.domain = \(quote(domain))
                AND r.record_key = \(quote(recordKey))
            ), 0)
        ) AND NOT EXISTS (
          SELECT 1 FROM \(ops).ingest__audit p
          WHERE p.tenant = \(quote(tenant)) AND p.domain = \(quote(domain))
            AND p.record_key = \(quote(recordKey)) AND p.proposal = \(quote(proposalID))
            AND p.phase = 'verified'
        ) THEN true ELSE error('Document proposal verification or revision conflict guard failed') END;
        """

      let recordUpdateSQL = """
        DELETE FROM \(raw).ingest__records
        WHERE tenant = \(quote(tenant)) AND domain = \(quote(domain))
          AND record_key = \(quote(recordKey));
        INSERT INTO \(raw).ingest__records VALUES (
          \(quote(tenant)), \(quote(domain)), \(quote(recordKey)),
          \(quote(metadataJSON)), \(quote(proposalDigest)),
          \(newRecordRevision)::BIGINT, \(quote(approver)), \(quote(proposalID)),
          to_timestamp(\(nowMS)::DOUBLE / 1000.0)
        );
        INSERT INTO \(ops).ingest__audit VALUES (
          \(quote(tenant)), \(quote(domain)), \(quote(recordKey)),
          \(quote(proposalDigest)), \(quote(proposalID)), 'verified',
          to_timestamp(\(nowMS)::DOUBLE / 1000.0), \(quote(approver)),
          \(quote(scope)), NULL::TIMESTAMPTZ, \(currentRecordRevision)::BIGINT, NULL::VARCHAR
        );
        """

      if isUnchanged {
        try await engine.stageAndExecute(
          rows: [],
          stage: "doc_noop_stage",
          prepare: "CREATE TEMP TABLE doc_noop_stage (ordinal BIGINT);",
          write: """
            \(approvalGuard)
            \(recordUpdateSQL)
            """
        )
        return Result(
          phase: .verified,
          documentID: docID,
          digest: doc.digest,
          proposalDigest: proposalDigest,
          kind: doc.kind,
          tenant: tenant,
          domain: domain,
          relativePath: relativePath,
          chunkCount: 0,
          deduplicated: true,
          headStatus: .unchanged,
          revision: nextDocRevision,
          proposal: proposalID,
          outboxWritten: false,
          untrustedData: true
        )
      }

      let outboxWrite: String
      if writeOutbox {
        let outboxID = UUID().uuidString
        let payloadJSON = try JSONValue.object([
          "document_id": .string(docID),
          "digest": .string(doc.digest),
          "revision": .integer(nextDocRevision),
          "kind": .string(doc.kind),
          "untrusted": .bool(true),
        ]).jsonString()
        outboxWrite = """
          INSERT INTO \(ops).ingest__outbox VALUES (
            \(quote(outboxID)), \(quote(tenant)), \(quote(domain)),
            'doc.refresh', \(quote(docID)), \(quote(doc.digest)),
            \(quote(payloadJSON)), 'pending', current_timestamp
          );
          """
      } else {
        outboxWrite = ""
      }

      let rows = doc.chunks.enumerated().map {
        [CellValue.int64(Int64($0.offset)), .string($0.element)]
      }
      let monotonicGuard = """
        SELECT CASE WHEN NOT EXISTS (
          SELECT 1 FROM \(raw).docs__heads WHERE \(identity) AND revoked
        ) AND (
          NOT EXISTS (SELECT 1 FROM \(raw).docs__heads WHERE \(identity))
          OR (
            COALESCE((SELECT MAX(COALESCE(revision, 0)) FROM \(raw).docs__heads WHERE \(identity)), 0) < \(nextDocRevision)
            AND NOT EXISTS (
              SELECT 1 FROM \(raw).docs__evidence
              WHERE \(identity) AND digest = \(quote(doc.digest))
            )
          )
        ) THEN true ELSE error('Monotonic document head guard rejected promotion') END;
        """

      try await engine.stageAndExecute(
        rows: rows,
        stage: "docs_stage",
        prepare: "CREATE TEMP TABLE docs_stage (ordinal BIGINT, text VARCHAR);",
        write: """
          \(approvalGuard)
          \(monotonicGuard)
          INSERT INTO \(raw).docs__chunks
          SELECT \(header), ordinal, text FROM docs_stage;
          INSERT INTO \(raw).docs__evidence
          SELECT \(header), \(quote(doc.kind)), current_timestamp, false,
            \(nextDocRevision)::BIGINT, \(sourceTimestampSQL);
          DELETE FROM \(raw).docs__heads WHERE \(identity) AND NOT revoked;
          INSERT INTO \(raw).docs__heads
          SELECT \(header), false, \(nextDocRevision)::BIGINT, \(sourceTimestampSQL), current_timestamp;
          \(recordUpdateSQL)
          \(outboxWrite)
          """
      )

      return Result(
        phase: .verified,
        documentID: docID,
        digest: doc.digest,
        proposalDigest: proposalDigest,
        kind: doc.kind,
        tenant: tenant,
        domain: domain,
        relativePath: relativePath,
        chunkCount: rows.count,
        deduplicated: false,
        headStatus: .promoted,
        revision: nextDocRevision,
        proposal: proposalID,
        outboxWritten: writeOutbox,
        untrustedData: true
      )
    }
  }

  private static func isICloudPlaceholderName(_ name: String) -> Bool {
    name.lowercased().hasSuffix(".icloud")
  }

  private static func rejectICloudState(_ url: URL) throws {
    if isICloudPlaceholderName(url.lastPathComponent) {
      throw ArisooError.invalidData("Unresolved .icloud placeholder; download the file before ingest.")
    }
    if let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
      let status = values.ubiquitousItemDownloadingStatus,
      status == .notDownloaded
    {
      throw ArisooError.invalidData("iCloud file is not downloaded locally yet.")
    }
    if let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty {
      throw ArisooError.invalidData("File has unresolved iCloud Drive conflicts; resolve before ingest.")
    }
  }

  /// Reads bytes from ONE verified `O_RDONLY | O_NOFOLLOW` descriptor inside `NSFileCoordinator`,
  /// verifying `(st_dev, st_ino)`, `S_ISREG`, and size cap, then writes those exact bytes to an
  /// owner-only staging copy for format-specific extraction (zero reopen TOCTOU on source!).
  private static func readAndExtractDocument(
    root: URL, relativePath: String, fileURL: URL, preStat: stat, maxBytes: Int
  ) throws -> DocumentExtractor.Document {
    try rejectICloudState(fileURL)
    let sourceBytes = try coordinatedReadBytes(
      root: root, relativePath: relativePath, preStat: preStat, maxBytes: maxBytes
    )

    let stageDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-ingest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(
      at: stageDir, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: stageDir) }

    let stagedURL = stageDir.appendingPathComponent(fileURL.lastPathComponent)
    try writePrivateFile(sourceBytes, to: stagedURL)

    let rawDoc = try extractDocument(from: stagedURL, rawBytes: sourceBytes)
    let sanitizedChunks = rawDoc.chunks.map(UntrustedTextSanitizer.sanitize).filter { !$0.isEmpty }
    guard !sanitizedChunks.isEmpty else {
      throw ArisooError.invalidData("Document yielded no usable text after sanitization.")
    }
    return DocumentExtractor.Document(
      digest: rawDoc.digest, kind: rawDoc.kind, chunks: sanitizedChunks
    )
  }

  private static func coordinatedReadBytes(
    root: URL, relativePath: String, preStat: stat, maxBytes: Int
  ) throws -> Data {
    let sourceURL = root.appendingPathComponent(relativePath)
    let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    guard !parts.isEmpty, !parts.contains(""), !parts.contains(".."), !parts.contains(".") else {
      throw ArisooError.securityViolation("Invalid document relative path.")
    }

    let coordinator = NSFileCoordinator(filePresenter: nil)
    var coordinationError: NSError?
    var readError: (any Error)?
    var readBytes = Data()

    coordinator.coordinate(
      readingItemAt: sourceURL, options: [.withoutChanges], error: &coordinationError
    ) { coordinatedURL in
      do {
        try rejectICloudState(coordinatedURL)
        let rootPath = root.path.precomposedStringWithCanonicalMapping
        let rootPrefix = rootPath == "/" ? "/" : rootPath + "/"
        let coordPath = coordinatedURL.resolvingSymlinksInPath().standardizedFileURL.path
          .precomposedStringWithCanonicalMapping
        guard coordPath.hasPrefix(rootPrefix) else {
          throw ArisooError.securityViolation("Coordinated document escapes allowed root.")
        }

        // Open root dir FD and walk components strictly with O_NOFOLLOW.
        let rootFD = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard rootFD >= 0 else {
          throw ArisooError.securityViolation("Failed to open allowed root directory (errno \(errno)).")
        }
        var dirFD = rootFD
        defer { close(dirFD) }

        for comp in parts.dropLast() {
          let nextFD = openat(dirFD, comp, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
          guard nextFD >= 0 else {
            throw ArisooError.securityViolation("Rejected directory component '\(comp)' (errno \(errno)).")
          }
          close(dirFD)
          dirFD = nextFD
        }

        let fileName = parts[parts.count - 1]
        let fileFD = openat(dirFD, fileName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fileFD >= 0 else {
          let err = errno
          if err == ELOOP {
            throw ArisooError.securityViolation("Symlink rejected during coordinated open: \(fileName)")
          }
          throw ArisooError.securityViolation("Failed to open document descriptor (errno \(err)).")
        }
        defer { close(fileFD) }

        var fdStat = stat()
        guard fstat(fileFD, &fdStat) == 0,
          (fdStat.st_mode & S_IFMT) == S_IFREG,
          fdStat.st_dev == preStat.st_dev,
          fdStat.st_ino == preStat.st_ino
        else {
          throw ArisooError.securityViolation("Document identity changed before coordinated read.")
        }
        guard fdStat.st_size >= 0 && Int64(fdStat.st_size) <= Int64(maxBytes) else {
          throw ArisooError.invalidData("Document exceeds maxFileBytes (\(maxBytes)).")
        }

        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
          let n = buffer.withUnsafeMutableBytes { ptr -> Int in
            read(fileFD, ptr.baseAddress, ptr.count)
          }
          if n > 0 {
            if result.count + n > maxBytes {
              throw ArisooError.invalidData("Document exceeds maxFileBytes (\(maxBytes)).")
            }
            result.append(contentsOf: buffer[0..<n])
          } else if n == 0 {
            break
          } else {
            if errno == EINTR { continue }
            throw ArisooError.executionFailed("Failed reading document descriptor (errno \(errno)).")
          }
        }
        readBytes = result
      } catch {
        readError = error
      }
    }

    if let coordinationError {
      throw ArisooError.executionFailed(
        "iCloud file coordination failed: \(coordinationError.localizedDescription)"
      )
    }
    if let readError { throw readError }
    return readBytes
  }

  private static func writePrivateFile(_ data: Data, to url: URL) throws {
    let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0 else {
      throw ArisooError.executionFailed("Failed to create private staging file (errno \(errno)).")
    }
    defer { close(fd) }
    try data.withUnsafeBytes { raw in
      guard let base = raw.baseAddress else { return }
      var written = 0
      while written < raw.count {
        let n = write(fd, base.advanced(by: written), raw.count - written)
        if n > 0 {
          written += n
        } else if n < 0 && errno == EINTR {
          continue
        } else {
          throw ArisooError.executionFailed("Failed writing private staging file (errno \(errno)).")
        }
      }
    }
  }

  private static func extractDocument(from url: URL, rawBytes: Data) throws -> DocumentExtractor.Document {
    let ext = url.pathExtension.lowercased()
    if ext == "md" || ext == "txt" {
      let digest = IngestUpsert.sha256Hex(rawBytes)
      guard rawBytes.count <= 16 * 1024 * 1024,
        let text = String(data: rawBytes, encoding: .utf8), !text.utf8.contains(0)
      else { throw ArisooError.invalidData("Text/Markdown file must be valid UTF-8 <= 16 MiB.") }
      var chunks: [String] = []
      var idx = text.startIndex
      while idx < text.endIndex {
        let end = text.index(idx, offsetBy: 1024, limitedBy: text.endIndex) ?? text.endIndex
        let slice = text[idx..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        if !slice.isEmpty { chunks.append(slice) }
        idx = end
      }
      guard !chunks.isEmpty else { throw ArisooError.invalidData("No text content in document.") }
      return DocumentExtractor.Document(digest: digest, kind: ext == "md" ? "markdown" : "text", chunks: chunks)
    }
    return try DocumentExtractor.extract(url)
  }
}

/// Hardened structured conversational domain event ingest service (`arisoo_ingest_event`).
///
/// Enforces deterministic schema & unit validation (never fabricating missing dose, date,
/// or subject), immutable `event_id` + `idempotency_key`, side-effect-free `dry_run` (zero DDL),
/// strictly tenant/domain-scoped duplicate checks with redacted summaries, separated proposal
/// vs approval via atomic `stageAndExecute`, and transactional outbox entries.
public struct DomainEventIngestService: Sendable {
  public enum EventType: String, Codable, Sendable, CaseIterable {
    case petMedicationAdministration = "pet.medication_administration"
    case medLabResult = "med.lab_result"
    case profileFact = "profile.fact"
  }

  public enum Status: String, Codable, Sendable, Equatable {
    case preview
    case proposed
    case verified
    case needsConfirmation = "needs_confirmation"
    case duplicateExact = "duplicate_exact"
  }

  public struct ProbableDuplicate: Codable, Sendable, Equatable {
    public let eventID: String
    /// Redacted non-sensitive identifier only (medication / biomarker code / category.fact_key).
    public let summary: String
    public let recordedDate: String
  }

  public struct Request: Sendable, Equatable {
    public let phase: IngestUpsert.Phase
    public let tenant: String
    public let domain: String
    public let eventType: EventType
    public let payload: [String: JSONValue]
    public let idempotencyKey: String?
    public let proposal: String?
    public let proposer: String
    public let approver: String?
    public let approvalToken: String?
    public let expectedApprovalTokenSHA256: String?
    public let isOperatorApproved: Bool
    public let expiresInSeconds: TimeInterval
    public let duplicateWindowHours: Double
    public let confirmDuplicate: Bool
    public let now: Date

    public init(
      phase: IngestUpsert.Phase,
      tenant: String,
      domain: String,
      eventType: EventType,
      payload: [String: JSONValue],
      idempotencyKey: String? = nil,
      proposal: String? = nil,
      proposer: String = "anonymous",
      approver: String? = nil,
      approvalToken: String? = nil,
      expectedApprovalTokenSHA256: String? = nil,
      isOperatorApproved: Bool = false,
      expiresInSeconds: TimeInterval = 3600,
      duplicateWindowHours: Double = 48,
      confirmDuplicate: Bool = false,
      now: Date = .now
    ) {
      self.phase = phase
      self.tenant = tenant
      self.domain = domain
      self.eventType = eventType
      self.payload = payload
      self.idempotencyKey = idempotencyKey
      self.proposal = proposal
      self.proposer = proposer
      self.approver = approver
      self.approvalToken = approvalToken
      self.expectedApprovalTokenSHA256 = expectedApprovalTokenSHA256
      self.isOperatorApproved = isOperatorApproved
      self.expiresInSeconds = expiresInSeconds
      self.duplicateWindowHours = DomainEventIngestService.clampWindowHours(duplicateWindowHours)
      self.confirmDuplicate = confirmDuplicate
      self.now = now
    }
  }

  public struct ApprovalRequest: Sendable, Equatable {
    public let proposalID: String
    public let tenant: String
    public let domain: String
    public let approver: String
    public let expectedDigest: String?
    public let approvalToken: String?
    public let expectedApprovalTokenSHA256: String?
    public let isOperatorApproved: Bool
    public let duplicateWindowHours: Double
    public let confirmDuplicate: Bool
    public let now: Date

    public init(
      proposalID: String,
      tenant: String,
      domain: String,
      approver: String,
      expectedDigest: String? = nil,
      approvalToken: String? = nil,
      expectedApprovalTokenSHA256: String? = nil,
      isOperatorApproved: Bool = false,
      duplicateWindowHours: Double = 48,
      confirmDuplicate: Bool = false,
      now: Date = .now
    ) {
      self.proposalID = proposalID
      self.tenant = tenant
      self.domain = domain
      self.approver = approver
      self.expectedDigest = expectedDigest
      self.approvalToken = approvalToken
      self.expectedApprovalTokenSHA256 = expectedApprovalTokenSHA256
      self.isOperatorApproved = isOperatorApproved
      self.duplicateWindowHours = DomainEventIngestService.clampWindowHours(duplicateWindowHours)
      self.confirmDuplicate = confirmDuplicate
      self.now = now
    }
  }

  public struct Result: Codable, Sendable, Equatable {
    public let status: Status
    public let eventType: EventType
    public let eventID: String?
    public let idempotencyKey: String?
    public let proposal: String?
    public let digest: String?
    public let missingFields: [String]
    public let validationIssues: [String]
    public let probableDuplicates: [ProbableDuplicate]
    public let targetTable: String?
    public let scheduleUpdated: Bool
    public let outboxWritten: Bool
  }

  private static let maxWindowHours: Double = 8760
  private static let allowedDoseUnits: Set<String> = [
    "mg", "g", "mcg", "ml", "l", "tablet", "tablets", "drop", "drops", "iu", "capsule", "capsules",
  ]

  public init() {}

  public func ingest(
    _ request: Request, catalog: String, engine: ArisooEngine
  ) async throws -> Result {
    guard TenantScope.isValidIdentifier(request.tenant),
      TenantScope.isValidIdentifier(request.domain)
    else { throw ArisooError.tenantViolation("Invalid tenant or domain identifier.") }

    // 1. Deterministic schema & unit validation (NEVER infer or fabricate missing values!).
    let validation = Self.validate(eventType: request.eventType, payload: request.payload)
    if !validation.missingFields.isEmpty || !validation.issues.isEmpty {
      return Result(
        status: .needsConfirmation,
        eventType: request.eventType,
        eventID: nil,
        idempotencyKey: nil,
        proposal: nil,
        digest: nil,
        missingFields: validation.missingFields,
        validationIssues: validation.issues,
        probableDuplicates: [],
        targetTable: nil,
        scheduleUpdated: false,
        outboxWritten: false
      )
    }

    let normalized = validation.normalized
    let eventDate = validation.eventDate!
    let idempotencyKey = try request.idempotencyKey.map { key -> String in
      guard !key.isEmpty, key.utf8.count <= 256 else {
        throw ArisooError.invalidData("Invalid idempotency_key.")
      }
      return key
    } ?? Self.computeIdempotencyKey(
      tenant: request.tenant, domain: request.domain, eventType: request.eventType,
      normalized: normalized)

    let proposalEnvelope = Self.buildProposalEnvelope(
      eventType: request.eventType,
      idempotencyKey: idempotencyKey,
      normalized: normalized
    )
    let digest = IngestUpsert.sha256Hex(try proposalEnvelope.encoded())
    let raw = ArisooEngine.sqlIdentifier(catalog) + ".raw"
    let ops = ArisooEngine.sqlIdentifier(catalog) + ".ops"
    let targetTable = Self.targetTableName(for: request.eventType)

    // For `.dryRun`, perform ZERO DDL (never call ensureTables!).
    if request.phase != .dryRun {
      if request.phase == .verified {
        _ = try IngestUpsert.validateApprovalAuthorization(
          approver: request.approver,
          approvalToken: request.approvalToken,
          expectedApprovalTokenSHA256: request.expectedApprovalTokenSHA256,
          isOperatorApproved: request.isOperatorApproved
        )
        guard let proposal = request.proposal, UUID(uuidString: proposal) != nil else {
          throw ArisooError.invalidData("Verified event ingest requires a valid proposal UUID.")
        }
      }
      try await Self.ensureTables(raw: raw, ops: ops, engine: engine)
    }

    // 2. Exact idempotency check (strictly tenant + domain scoped; handles missing tables on dry_run).
    if let existingID = try await Self.findExactDuplicate(
      eventType: request.eventType,
      tenant: request.tenant,
      domain: request.domain,
      idempotencyKey: idempotencyKey,
      catalog: catalog,
      raw: raw,
      engine: engine
    ) {
      return Result(
        status: .duplicateExact,
        eventType: request.eventType,
        eventID: existingID,
        idempotencyKey: idempotencyKey,
        proposal: nil,
        digest: digest,
        missingFields: [],
        validationIssues: [],
        probableDuplicates: [],
        targetTable: targetTable,
        scheduleUpdated: false,
        outboxWritten: false
      )
    }

    // 3. Probable-duplicate check (strictly tenant + domain scoped, redacted metadata only).
    let clampedWindow = Self.clampWindowHours(request.duplicateWindowHours)
    let probable = try await Self.findProbableDuplicates(
      eventType: request.eventType,
      tenant: request.tenant,
      domain: request.domain,
      normalized: normalized,
      eventDate: eventDate,
      idempotencyKey: idempotencyKey,
      windowHours: clampedWindow,
      catalog: catalog,
      raw: raw,
      engine: engine
    )
    if !probable.isEmpty && !request.confirmDuplicate {
      return Result(
        status: .needsConfirmation,
        eventType: request.eventType,
        eventID: nil,
        idempotencyKey: idempotencyKey,
        proposal: nil,
        digest: digest,
        missingFields: [],
        validationIssues: [
          "Probable duplicate event detected within \(Int(clampedWindow))h window; confirm explicitly to proceed."
        ],
        probableDuplicates: probable,
        targetTable: targetTable,
        scheduleUpdated: false,
        outboxWritten: false
      )
    }

    // 4. Phase dispatch.
    switch request.phase {
    case .dryRun:
      return Result(
        status: .preview,
        eventType: request.eventType,
        eventID: nil,
        idempotencyKey: idempotencyKey,
        proposal: nil,
        digest: digest,
        missingFields: [],
        validationIssues: [],
        probableDuplicates: probable,
        targetTable: targetTable,
        scheduleUpdated: false,
        outboxWritten: false
      )

    case .proposed:
      let upsertRes = try await IngestUpsert.run(
        phase: .proposed, tenant: request.tenant, domain: request.domain,
        key: "event:\(idempotencyKey)", value: proposalEnvelope,
        proposal: nil, catalog: catalog, engine: engine,
        proposer: request.proposer, expiresInSeconds: request.expiresInSeconds,
        now: request.now
      )
      return Result(
        status: .proposed,
        eventType: request.eventType,
        eventID: nil,
        idempotencyKey: idempotencyKey,
        proposal: upsertRes.objectValue?["proposal"]?.stringValue,
        digest: digest,
        missingFields: [],
        validationIssues: [],
        probableDuplicates: probable,
        targetTable: targetTable,
        scheduleUpdated: false,
        outboxWritten: false
      )

    case .verified:
      let approverPrincipal = try IngestUpsert.validateApprovalAuthorization(
        approver: request.approver,
        approvalToken: request.approvalToken,
        expectedApprovalTokenSHA256: request.expectedApprovalTokenSHA256,
        isOperatorApproved: request.isOperatorApproved
      )
      let envelopeBytes = try proposalEnvelope.encoded()
      return try await Self.commitVerifiedEvent(
        eventType: request.eventType,
        normalized: normalized,
        eventDate: eventDate,
        idempotencyKey: idempotencyKey,
        envelopeJSON: String(decoding: envelopeBytes, as: UTF8.self),
        proposalDigest: digest,
        proposalID: request.proposal!,
        tenant: request.tenant,
        domain: request.domain,
        approver: approverPrincipal,
        probable: probable,
        now: request.now,
        catalog: catalog,
        engine: engine
      )
    }
  }

  /// Approves and atomically materializes a stored `.proposed` domain event by `proposalID`.
  public func approve(
    _ request: ApprovalRequest, catalog: String, engine: ArisooEngine
  ) async throws -> Result {
    guard TenantScope.isValidIdentifier(request.tenant),
      TenantScope.isValidIdentifier(request.domain)
    else { throw ArisooError.tenantViolation("Invalid tenant or domain identifier.") }

    let approverPrincipal = try IngestUpsert.validateApprovalAuthorization(
      approver: request.approver,
      approvalToken: request.approvalToken,
      expectedApprovalTokenSHA256: request.expectedApprovalTokenSHA256,
      isOperatorApproved: request.isOperatorApproved
    )

    let stored = try await IngestUpsert.fetchProposal(
      proposalID: request.proposalID, tenant: request.tenant, domain: request.domain,
      keyPrefix: "event:", catalog: catalog, engine: engine
    )
    guard let payloadString = stored.payload,
      let payloadData = payloadString.data(using: .utf8),
      let obj = (try? JSONValue.parse(data: payloadData))?.objectValue
    else {
      throw ArisooError.invalidData("Event proposal is missing stored event payload.")
    }
    guard IngestUpsert.sha256Hex(payloadData) == stored.digest else {
      throw ArisooError.securityViolation("Stored event proposal payload failed digest verification.")
    }
    if let callerDigest = request.expectedDigest?.trimmingCharacters(in: .whitespacesAndNewlines),
      !callerDigest.isEmpty
    {
      guard callerDigest == stored.digest else {
        throw ArisooError.securityViolation("Event proposal digest mismatch.")
      }
    }

    guard let rawType = obj["event_type"]?.stringValue,
      let eventType = EventType(rawValue: rawType),
      let idempotencyKey = obj["idempotency_key"]?.stringValue,
      let rawFields = obj["fields"]?.objectValue
    else {
      throw ArisooError.invalidData("Event proposal envelope is incomplete.")
    }

    let validation = Self.validate(eventType: eventType, payload: rawFields)
    guard validation.missingFields.isEmpty, validation.issues.isEmpty, let eventDate = validation.eventDate else {
      throw ArisooError.invalidData("Stored event proposal failed validation.")
    }

    let raw = ArisooEngine.sqlIdentifier(catalog) + ".raw"
    let ops = ArisooEngine.sqlIdentifier(catalog) + ".ops"
    let targetTable = Self.targetTableName(for: eventType)
    try await Self.ensureTables(raw: raw, ops: ops, engine: engine)

    if let existingID = try await Self.findExactDuplicate(
      eventType: eventType, tenant: request.tenant, domain: request.domain,
      idempotencyKey: idempotencyKey, catalog: catalog, raw: raw, engine: engine
    ) {
      return Result(
        status: .duplicateExact,
        eventType: eventType,
        eventID: existingID,
        idempotencyKey: idempotencyKey,
        proposal: request.proposalID,
        digest: stored.digest,
        missingFields: [],
        validationIssues: [],
        probableDuplicates: [],
        targetTable: targetTable,
        scheduleUpdated: false,
        outboxWritten: false
      )
    }

    let clampedWindow = Self.clampWindowHours(request.duplicateWindowHours)
    let probable = try await Self.findProbableDuplicates(
      eventType: eventType, tenant: request.tenant, domain: request.domain,
      normalized: validation.normalized, eventDate: eventDate,
      idempotencyKey: idempotencyKey, windowHours: clampedWindow,
      catalog: catalog, raw: raw, engine: engine
    )
    if !probable.isEmpty && !request.confirmDuplicate {
      return Result(
        status: .needsConfirmation,
        eventType: eventType,
        eventID: nil,
        idempotencyKey: idempotencyKey,
        proposal: request.proposalID,
        digest: stored.digest,
        missingFields: [],
        validationIssues: [
          "Probable duplicate event detected within \(Int(clampedWindow))h window; confirm explicitly to proceed."
        ],
        probableDuplicates: probable,
        targetTable: targetTable,
        scheduleUpdated: false,
        outboxWritten: false
      )
    }

    return try await Self.commitVerifiedEvent(
      eventType: eventType,
      normalized: validation.normalized,
      eventDate: eventDate,
      idempotencyKey: idempotencyKey,
      envelopeJSON: payloadString,
      proposalDigest: stored.digest,
      proposalID: request.proposalID,
      tenant: request.tenant,
      domain: request.domain,
      approver: approverPrincipal,
      probable: probable,
      now: request.now,
      catalog: catalog,
      engine: engine
    )
  }

  private static func buildProposalEnvelope(
    eventType: EventType, idempotencyKey: String, normalized: [String: JSONValue]
  ) -> JSONValue {
    .object([
      "event_type": .string(eventType.rawValue),
      "idempotency_key": .string(idempotencyKey),
      "fields": .object(normalized),
    ])
  }

  /// Executes approval verification, revision check, duplicate check, domain row write,
  /// scoped schedule update, audit write, and outbox insert in ONE atomic transaction.
  private static func commitVerifiedEvent(
    eventType: EventType,
    normalized: [String: JSONValue],
    eventDate: Date,
    idempotencyKey: String,
    envelopeJSON: String,
    proposalDigest: String,
    proposalID: String,
    tenant: String,
    domain: String,
    approver: String,
    probable: [ProbableDuplicate],
    now: Date,
    catalog: String,
    engine: ArisooEngine
  ) async throws -> Result {
    let recordKey = "event:\(idempotencyKey)"
    let scope = "\(tenant):\(domain)"
    let nowMS = Int64((now.timeIntervalSince1970 * 1000.0).rounded())
    let lockKey = "\(catalog)|\(tenant)|\(domain)|\(recordKey)"
    var lockKeys = [lockKey]
    if eventType == .petMedicationAdministration {
      // Serialize all schedule updates in this (catalog, tenant, domain) so DuckDB
      // Unicode lower() rules (e.g. MİLO1 vs milo1) cannot diverge from Swift lowercased().
      lockKeys.append("\(catalog)|\(tenant)|\(domain)|pet__schedules")
    }

    return try await IngestUpsert.withKeyLocks(keys: lockKeys) {
      let raw = ArisooEngine.sqlIdentifier(catalog) + ".raw"
      let ops = ArisooEngine.sqlIdentifier(catalog) + ".ops"
      let quote = ArisooEngine.sqlSingleQuoted
      let targetTable = Self.targetTableName(for: eventType)

      try await Self.ensureTables(raw: raw, ops: ops, engine: engine)

      let propRows = try await engine.query("""
        SELECT digest, principal, scope, epoch_ms(expires_at)::BIGINT, COALESCE(base_revision, 0)::BIGINT
        FROM \(ops).ingest__audit
        WHERE tenant = ? AND domain = ? AND record_key = ? AND proposal = ? AND phase = 'proposed'
        LIMIT 1
        """, bindings: [.string(tenant), .string(domain), .string(recordKey), .string(proposalID)])
      guard let prop = propRows.rows.first else {
        throw ArisooError.invalidData("Event ingest proposal not found for this tenant, domain, and key.")
      }
      let propDigest = prop[0].textRepresentation
      let propPrincipal = prop[1].textRepresentation
      let propScope = prop[2].textRepresentation
      let propExpiresMS: Int64? = { if case .int64(let ms) = prop[3] { return ms }; return nil }()
      let propBaseRevision: Int64 = { if case .int64(let rev) = prop[4] { return rev }; return 0 }()

      let usedRows = try await engine.query("""
        SELECT 1 FROM \(ops).ingest__audit
        WHERE tenant = ? AND domain = ? AND record_key = ? AND proposal = ? AND phase = 'verified'
        LIMIT 1
        """, bindings: [.string(tenant), .string(domain), .string(recordKey), .string(proposalID)])
      guard usedRows.returnedRows == 0 else {
        throw ArisooError.invalidData("Event ingest proposal has already been verified.")
      }
      guard propDigest == proposalDigest else {
        throw ArisooError.securityViolation("Event proposal payload digest does not match.")
      }
      guard propScope == scope else {
        throw ArisooError.securityViolation("Event proposal scope does not match target scope.")
      }
      guard !propPrincipal.isEmpty, propPrincipal.lowercased() != approver.lowercased() else {
        throw ArisooError.securityViolation("Proposer '\(propPrincipal)' cannot self-approve domain event.")
      }
      guard let propExpiresMS, nowMS <= propExpiresMS else {
        throw ArisooError.invalidData("Event ingest proposal has expired.")
      }

      let curRevRows = try await engine.query("""
        SELECT COALESCE(MAX(revision), 0)::BIGINT FROM \(raw).ingest__records
        WHERE tenant = ? AND domain = ? AND record_key = ?
        """, bindings: [.string(tenant), .string(domain), .string(recordKey)])
      let currentRevision: Int64 = {
        if let row = curRevRows.rows.first, case .int64(let r) = row[0] { return r }
        return 0
      }()
      guard propBaseRevision == currentRevision else {
        throw ArisooError.invalidData(
          "Event proposal base revision (\(propBaseRevision)) is stale; current revision is \(currentRevision)."
        )
      }

      let eventID = UUID().uuidString
      let subject = normalized["subject"]!.stringValue!
      let dateStr = normalized["event_date"]!.stringValue!
      let eventMS = Int64((eventDate.timeIntervalSince1970 * 1000.0).rounded())
      var checkScheduleEventID: String?
      let domainTableSQL: String
      let domainWriteSQL: String

      switch eventType {
      case .petMedicationAdministration:
        domainTableSQL = "\(raw).pet__treatments"
        let medication = normalized["medication"]!.stringValue!
        let dose = normalized["dose"]!.doubleValue!
        let doseUnit = normalized["dose_unit"]!.stringValue!
        let route = normalized["route"]?.stringValue ?? ""
        let notes = normalized["notes"]?.stringValue ?? ""
        let sourceRef = normalized["source_ref"]?.stringValue ?? ""
        let intervalDays = normalized["interval_days"]?.intValue

        let incomingTSExpr = Self.sqlTimestamptzExpr(
          valueExpr: quote(dateStr),
          lengthExpr: "length(trim(\(quote(dateStr))))",
          fallbackMS: eventMS
        )
        let existingTSExpr = Self.sqlTimestamptzExpr(
          valueExpr: "last_administered_date",
          lengthExpr: "length(trim(last_administered_date))"
        )

        var sql = """
          INSERT INTO \(raw).pet__treatments (
            event_id, idempotency_key, tenant, domain, pet_id, medication,
            dose, dose_unit, route, administered_at, event_date, interval_days,
            notes, source_ref, approved_by, recorded_at
          ) VALUES (
            \(quote(eventID)), \(quote(idempotencyKey)), \(quote(tenant)),
            \(quote(domain)), \(quote(subject)), \(quote(medication)),
            \(dose), \(quote(doseUnit)), \(quote(route)),
            \(incomingTSExpr), \(quote(dateStr)),
            \(intervalDays.map(String.init) ?? "NULL"),
            \(quote(notes)), \(quote(sourceRef)),
            \(quote(approver)), current_timestamp
          );
          """
        if let intervalDays, intervalDays > 0 {
          let nextDue = eventDate.addingTimeInterval(Double(intervalDays) * 86_400.0)
          let nextDueStr = Self.isoDayString(nextDue)
          sql += """
            DELETE FROM \(raw).pet__schedules
            WHERE lower(pet_id) = lower(\(quote(subject)))
              AND lower(medication) = lower(\(quote(medication)))
              AND tenant = \(quote(tenant))
              AND domain = \(quote(domain))
              AND (\(existingTSExpr)) <= (\(incomingTSExpr));
            INSERT INTO \(raw).pet__schedules (
              tenant, domain, pet_id, medication, last_event_id,
              last_administered_date, interval_days, next_due_date, updated_at
            )
            SELECT
              \(quote(tenant)), \(quote(domain)),
              \(quote(subject)), \(quote(medication)), \(quote(eventID)),
              \(quote(dateStr)), \(intervalDays), \(quote(nextDueStr)), current_timestamp
            WHERE NOT EXISTS (
              SELECT 1 FROM \(raw).pet__schedules
              WHERE lower(pet_id) = lower(\(quote(subject)))
                AND lower(medication) = lower(\(quote(medication)))
                AND tenant = \(quote(tenant))
                AND domain = \(quote(domain))
            );
            """
          checkScheduleEventID = eventID
        }
        domainWriteSQL = sql

      case .medLabResult:
        domainTableSQL = "\(raw).med__lab_results"
        let biomarker = normalized["biomarker_code"]!.stringValue!
        let valueNum = normalized["value"]?.doubleValue
        let valueText = normalized["value"]?.stringValue ?? (valueNum.map { String($0) } ?? "")
        let unit = normalized["unit"]!.stringValue!
        let refLow = normalized["ref_low"]?.doubleValue
        let refHigh = normalized["ref_high"]?.doubleValue
        let labName = normalized["lab_name"]?.stringValue ?? ""
        let sourceRef = normalized["source_ref"]?.stringValue ?? ""
        let valueNumSQL = valueNum.map { String($0) } ?? "NULL"
        let refLowSQL = refLow.map { String($0) } ?? "NULL"
        let refHighSQL = refHigh.map { String($0) } ?? "NULL"
        domainWriteSQL = """
          INSERT INTO \(raw).med__lab_results (
            event_id, idempotency_key, tenant, domain, subject, biomarker_code,
            value_num, value_text, unit, ref_low, ref_high, lab_name,
            collected_at, event_date, source_ref, approved_by, recorded_at
          ) VALUES (
            \(quote(eventID)), \(quote(idempotencyKey)), \(quote(tenant)),
            \(quote(domain)), \(quote(subject)), \(quote(biomarker)),
            \(valueNumSQL), \(quote(valueText)), \(quote(unit)),
            \(refLowSQL), \(refHighSQL),
            \(quote(labName)), to_timestamp(\(eventMS)::DOUBLE / 1000.0), \(quote(dateStr)),
            \(quote(sourceRef)), \(quote(approver)), current_timestamp
          );
          """

      case .profileFact:
        domainTableSQL = "\(raw).profile__facts"
        let category = normalized["category"]!.stringValue!
        let factKey = normalized["fact_key"]!.stringValue!
        let factValue = normalized["fact_value"]!.stringValue!
        let issuer = normalized["issuer"]?.stringValue ?? ""
        let sourceRef = normalized["source_ref"]?.stringValue ?? ""
        domainWriteSQL = """
          INSERT INTO \(raw).profile__facts (
            event_id, idempotency_key, tenant, domain, subject, category,
            fact_key, fact_value, issuer, effective_date, source_ref,
            approved_by, recorded_at
          ) VALUES (
            \(quote(eventID)), \(quote(idempotencyKey)), \(quote(tenant)),
            \(quote(domain)), \(quote(subject)), \(quote(category)),
            \(quote(factKey)), \(quote(factValue)), \(quote(issuer)),
            \(quote(dateStr)), \(quote(sourceRef)),
            \(quote(approver)), current_timestamp
          );
          """
      }

      let outboxPayload = try JSONValue.object([
        "event_id": .string(eventID),
        "event_type": .string(eventType.rawValue),
        "subject": .string(subject),
        "digest": .string(proposalDigest),
        "mart": eventType == .petMedicationAdministration ? .string("marts.pet__care_due") : .null,
      ]).jsonString()

      guard currentRevision < Int64.max else {
        throw ArisooError.invalidData("Revision overflow: maximum revision reached.")
      }
      let newRevision = currentRevision + 1
      let match = "p.tenant = s.tenant AND p.domain = s.domain AND p.record_key = s.record_key"
      try await engine.stageAndExecute(
        rows: [[
          .string(tenant), .string(domain), .string(recordKey),
          .string(envelopeJSON), .string(proposalDigest), .string(proposalID),
          .string(approver), .string(scope),
          .int64(currentRevision), .int64(newRevision),
        ]],
        stage: "event_stage",
        prepare: """
          CREATE TEMP TABLE event_stage (
            tenant VARCHAR, domain VARCHAR, record_key VARCHAR, payload VARCHAR,
            digest VARCHAR, proposal VARCHAR, principal VARCHAR, scope VARCHAR,
            base_revision BIGINT, new_revision BIGINT
          );
          """,
        write: """
          SELECT CASE WHEN EXISTS (
            SELECT 1 FROM \(ops).ingest__audit p, event_stage s WHERE \(match)
              AND p.proposal = s.proposal AND p.digest = s.digest AND p.phase = 'proposed'
              AND p.scope = s.scope AND lower(p.principal) <> lower(s.principal)
              AND p.expires_at >= to_timestamp(\(nowMS)::DOUBLE / 1000.0)
              AND COALESCE(p.base_revision, 0) = COALESCE((
                SELECT MAX(COALESCE(r.revision, 0)) FROM \(raw).ingest__records r
                WHERE r.tenant = s.tenant AND r.domain = s.domain AND r.record_key = s.record_key
              ), 0)
          ) AND NOT EXISTS (
            SELECT 1 FROM \(ops).ingest__audit p, event_stage s WHERE \(match)
              AND p.proposal = s.proposal AND p.phase = 'verified'
          ) AND NOT EXISTS (
            SELECT 1 FROM \(domainTableSQL) d, event_stage s
            WHERE d.tenant = s.tenant AND d.domain = s.domain
              AND d.idempotency_key = \(quote(idempotencyKey))
          ) AND COALESCE((
            SELECT MAX(COALESCE(r.revision, 0)) FROM \(raw).ingest__records r, event_stage s
            WHERE r.tenant = s.tenant AND r.domain = s.domain AND r.record_key = s.record_key
          ), 0) = (SELECT base_revision FROM event_stage)
          THEN true ELSE error('Event proposal verification, revision conflict, or duplicate guard failed') END;
          DELETE FROM \(raw).ingest__records p USING event_stage s WHERE \(match);
          INSERT INTO \(raw).ingest__records
          SELECT tenant, domain, record_key, payload, digest, new_revision, principal, proposal,
            to_timestamp(\(nowMS)::DOUBLE / 1000.0)
          FROM event_stage;
          INSERT INTO \(ops).ingest__audit
          SELECT tenant, domain, record_key, digest, proposal, 'verified',
            to_timestamp(\(nowMS)::DOUBLE / 1000.0), principal, scope, NULL::TIMESTAMPTZ, base_revision, NULL::VARCHAR
          FROM event_stage;
          \(domainWriteSQL)
          INSERT INTO \(ops).ingest__outbox (
            outbox_id, tenant, domain, event_type, entity_id, digest, payload_json, status, created_at
          ) VALUES (
            \(quote(UUID().uuidString)), \(quote(tenant)), \(quote(domain)),
            'wiki.refresh', \(quote(subject)), \(quote(proposalDigest)),
            \(quote(outboxPayload)), 'pending', current_timestamp
          );
          """
      )

      let scheduleUpdated: Bool
      if let checkScheduleEventID {
        let schedCheck = try await engine.query("""
          SELECT 1 FROM \(raw).pet__schedules
          WHERE tenant = ? AND domain = ? AND last_event_id = ?
          LIMIT 1
          """, bindings: [.string(tenant), .string(domain), .string(checkScheduleEventID)])
        scheduleUpdated = schedCheck.returnedRows > 0
      } else {
        scheduleUpdated = false
      }

      return Result(
        status: .verified,
        eventType: eventType,
        eventID: eventID,
        idempotencyKey: idempotencyKey,
        proposal: proposalID,
        digest: proposalDigest,
        missingFields: [],
        validationIssues: [],
        probableDuplicates: probable,
        targetTable: targetTable,
        scheduleUpdated: scheduleUpdated,
        outboxWritten: true
      )
    }
  }

  private static func sqlTimestamptzExpr(
    valueExpr: String, lengthExpr: String, fallbackMS: Int64? = nil
  ) -> String {
    let fallback = fallbackMS.map { ", to_timestamp(\($0)::DOUBLE / 1000.0)" } ?? ""
    return """
      CASE
        WHEN \(lengthExpr) = 10 AND TRY_CAST(\(valueExpr) AS DATE) IS NOT NULL
          THEN CAST(TRY_CAST(\(valueExpr) AS DATE) AS TIMESTAMP) AT TIME ZONE 'UTC'
        ELSE COALESCE(
          TRY_CAST(\(valueExpr) AS TIMESTAMPTZ),
          CAST(TRY_CAST(\(valueExpr) AS DATE) AS TIMESTAMP) AT TIME ZONE 'UTC'\(fallback)
        )
      END
      """
  }

  private struct ValidationOutcome {
    var normalized: [String: JSONValue] = [:]
    var missingFields: [String] = []
    var issues: [String] = []
    var eventDate: Date?
  }

  private static func validate(
    eventType: EventType, payload: [String: JSONValue]
  ) -> ValidationOutcome {
    var out = ValidationOutcome()

    func requiredString(_ key: String, alt: String? = nil) -> String? {
      let raw = payload[key]?.stringValue ?? alt.flatMap { payload[$0]?.stringValue }
      guard let raw else {
        out.missingFields.append(key)
        return nil
      }
      let clean = UntrustedTextSanitizer.sanitize(raw).trimmingCharacters(in: .whitespacesAndNewlines)
      if clean.isEmpty {
        out.missingFields.append(key)
        return nil
      }
      return clean
    }

    func optionalString(_ key: String) -> String? {
      guard let raw = payload[key]?.stringValue else { return nil }
      let clean = UntrustedTextSanitizer.sanitize(raw).trimmingCharacters(in: .whitespacesAndNewlines)
      return clean.isEmpty ? nil : clean
    }

    if let subject = requiredString("subject", alt: "entity") {
      out.normalized["subject"] = .string(subject)
    }
    if let rawDate = requiredString("event_date", alt: "date") {
      if let parsed = parseStrictDate(rawDate) {
        out.eventDate = parsed
        out.normalized["event_date"] = .string(rawDate)
      } else {
        out.issues.append("Field 'event_date' must be ISO-8601 (YYYY-MM-DD or RFC3339).")
      }
    }

    switch eventType {
    case .petMedicationAdministration:
      if let med = requiredString("medication") {
        out.normalized["medication"] = .string(med)
      }
      if let doseVal = payload["dose"]?.doubleValue {
        if doseVal.isFinite && doseVal > 0 {
          out.normalized["dose"] = .number(doseVal)
        } else {
          out.issues.append("Field 'dose' must be a finite positive number.")
        }
      } else {
        out.missingFields.append("dose")
      }
      if let unit = requiredString("dose_unit", alt: "unit") {
        let lower = unit.lowercased()
        if allowedDoseUnits.contains(lower) {
          out.normalized["dose_unit"] = .string(lower)
        } else {
          out.issues.append(
            "Unsupported dose_unit '\(unit)'; allowed: \(allowedDoseUnits.sorted().joined(separator: ", "))."
          )
        }
      }
      if let rawInterval = payload["interval_days"] {
        if let iv = rawInterval.intValue, iv > 0, iv <= 3650 {
          out.normalized["interval_days"] = .integer(Int64(iv))
        } else {
          out.issues.append("Field 'interval_days' must be a positive integer (1..3650).")
        }
      }
      if let route = optionalString("route") { out.normalized["route"] = .string(route) }
      if let notes = optionalString("notes") { out.normalized["notes"] = .string(notes) }
      if let src = optionalString("source_ref") { out.normalized["source_ref"] = .string(src) }

    case .medLabResult:
      if let code = requiredString("biomarker_code", alt: "biomarker") {
        out.normalized["biomarker_code"] = .string(code)
      }
      if let rawVal = payload["value"] {
        if let d = rawVal.doubleValue, d.isFinite {
          out.normalized["value"] = .number(d)
        } else if let s = rawVal.stringValue {
          let clean = UntrustedTextSanitizer.sanitize(s).trimmingCharacters(in: .whitespacesAndNewlines)
          if clean.isEmpty {
            out.missingFields.append("value")
          } else {
            out.normalized["value"] = .string(clean)
          }
        } else {
          out.issues.append("Field 'value' must be a finite number or non-empty string.")
        }
      } else {
        out.missingFields.append("value")
      }
      if let unit = requiredString("unit") {
        out.normalized["unit"] = .string(unit)
      }
      if let rl = payload["ref_low"]?.doubleValue, rl.isFinite { out.normalized["ref_low"] = .number(rl) }
      if let rh = payload["ref_high"]?.doubleValue, rh.isFinite { out.normalized["ref_high"] = .number(rh) }
      if let lab = optionalString("lab_name") { out.normalized["lab_name"] = .string(lab) }
      if let src = optionalString("source_ref") { out.normalized["source_ref"] = .string(src) }

    case .profileFact:
      if let category = requiredString("category") { out.normalized["category"] = .string(category) }
      if let key = requiredString("fact_key") { out.normalized["fact_key"] = .string(key) }
      if let val = requiredString("fact_value") { out.normalized["fact_value"] = .string(val) }
      if let issuer = optionalString("issuer") { out.normalized["issuer"] = .string(issuer) }
      if let src = optionalString("source_ref") { out.normalized["source_ref"] = .string(src) }
    }

    return out
  }

  private static func clampWindowHours(_ raw: Double) -> Double {
    if raw.isNaN { return 0 }
    return min(maxWindowHours, max(0, raw))
  }

  private static func parseStrictDate(_ raw: String) -> Date? {
    if raw.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil {
      let f = DateFormatter()
      f.locale = Locale(identifier: "en_US_POSIX")
      f.timeZone = TimeZone(secondsFromGMT: 0)
      f.isLenient = false
      f.dateFormat = "yyyy-MM-dd"
      return f.date(from: raw)
    }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = iso.date(from: raw) { return d }
    iso.formatOptions = [.withInternetDateTime]
    return iso.date(from: raw)
  }

  private static func isoDayString(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: date)
  }

  private static func computeIdempotencyKey(
    tenant: String, domain: String, eventType: EventType, normalized: [String: JSONValue]
  ) throws -> String {
    let payload: JSONValue = .object([
      "tenant": .string(tenant),
      "domain": .string(domain),
      "event_type": .string(eventType.rawValue),
      "fields": .object(normalized),
    ])
    return IngestUpsert.sha256Hex(try payload.encoded())
  }

  private static func targetTableName(for eventType: EventType) -> String {
    switch eventType {
    case .petMedicationAdministration: "raw.pet__treatments"
    case .medLabResult: "raw.med__lab_results"
    case .profileFact: "raw.profile__facts"
    }
  }

  private static func rawTableName(for eventType: EventType) -> String {
    switch eventType {
    case .petMedicationAdministration: "pet__treatments"
    case .medLabResult: "med__lab_results"
    case .profileFact: "profile__facts"
    }
  }

  private static func ensureTables(raw: String, ops: String, engine: ArisooEngine) async throws {
    try await IngestUpsert.ensureCoreTables(raw: raw, ops: ops, engine: engine)
    try await engine.execute("""
      CREATE TABLE IF NOT EXISTS \(raw).pet__treatments (
        event_id VARCHAR, idempotency_key VARCHAR, tenant VARCHAR, domain VARCHAR,
        pet_id VARCHAR, medication VARCHAR, dose DOUBLE, dose_unit VARCHAR,
        route VARCHAR, administered_at TIMESTAMPTZ, event_date VARCHAR,
        interval_days INTEGER, notes VARCHAR, source_ref VARCHAR,
        approved_by VARCHAR, recorded_at TIMESTAMPTZ
      );
      CREATE TABLE IF NOT EXISTS \(raw).pet__schedules (
        tenant VARCHAR, domain VARCHAR, pet_id VARCHAR, medication VARCHAR,
        last_event_id VARCHAR, last_administered_date VARCHAR,
        interval_days INTEGER, next_due_date VARCHAR, updated_at TIMESTAMPTZ
      );
      CREATE TABLE IF NOT EXISTS \(raw).med__lab_results (
        event_id VARCHAR, idempotency_key VARCHAR, tenant VARCHAR, domain VARCHAR,
        subject VARCHAR, biomarker_code VARCHAR, value_num DOUBLE, value_text VARCHAR,
        unit VARCHAR, ref_low DOUBLE, ref_high DOUBLE, lab_name VARCHAR,
        collected_at TIMESTAMPTZ, event_date VARCHAR, source_ref VARCHAR,
        approved_by VARCHAR, recorded_at TIMESTAMPTZ
      );
      CREATE TABLE IF NOT EXISTS \(raw).profile__facts (
        event_id VARCHAR, idempotency_key VARCHAR, tenant VARCHAR, domain VARCHAR,
        subject VARCHAR, category VARCHAR, fact_key VARCHAR, fact_value VARCHAR,
        issuer VARCHAR, effective_date VARCHAR, source_ref VARCHAR,
        approved_by VARCHAR, recorded_at TIMESTAMPTZ
      );
      """)
  }

  private static func findExactDuplicate(
    eventType: EventType,
    tenant: String,
    domain: String,
    idempotencyKey: String,
    catalog: String,
    raw: String,
    engine: ArisooEngine
  ) async throws -> String? {
    let shortTable = rawTableName(for: eventType)
    guard try await IngestUpsert.tableExists(
      catalog: catalog, schema: "raw", table: shortTable, engine: engine)
    else { return nil }
    let res = try await engine.query("""
      SELECT event_id FROM \(raw).\(shortTable)
      WHERE tenant = ? AND domain = ? AND idempotency_key = ?
      LIMIT 1
      """, bindings: [.string(tenant), .string(domain), .string(idempotencyKey)])
    return res.rows.first?.first?.textRepresentation
  }

  private static func findProbableDuplicates(
    eventType: EventType,
    tenant: String,
    domain: String,
    normalized: [String: JSONValue],
    eventDate: Date,
    idempotencyKey: String,
    windowHours: Double,
    catalog: String,
    raw: String,
    engine: ArisooEngine
  ) async throws -> [ProbableDuplicate] {
    let clampedHours = clampWindowHours(windowHours)
    guard clampedHours > 0 else { return [] }
    let shortTable = rawTableName(for: eventType)
    guard try await IngestUpsert.tableExists(
      catalog: catalog, schema: "raw", table: shortTable, engine: engine)
    else { return [] }

    let subject = normalized["subject"]!.stringValue!
    let windowMS = Int64((clampedHours * 3600.0 * 1000.0).rounded())
    let rawEventMS = (eventDate.timeIntervalSince1970 * 1000.0).rounded()
    guard rawEventMS.isFinite,
      rawEventMS >= Double(Int64.min), rawEventMS <= Double(Int64.max)
    else { return [] }
    let eventMS = Int64(rawEventMS)
    let (loCandidate, loOverflow) = eventMS.subtractingReportingOverflow(windowMS)
    let (hiCandidate, hiOverflow) = eventMS.addingReportingOverflow(windowMS)
    let lowMS = loOverflow ? Int64.min : loCandidate
    let highMS = hiOverflow ? Int64.max : hiCandidate

    switch eventType {
    case .petMedicationAdministration:
      let med = normalized["medication"]!.stringValue!
      let res = try await engine.query("""
        SELECT event_id, medication, event_date
        FROM \(raw).pet__treatments
        WHERE tenant = ? AND domain = ?
          AND lower(pet_id) = lower(?) AND lower(medication) = lower(?)
          AND idempotency_key <> ?
          AND epoch_ms(administered_at) BETWEEN ? AND ?
        LIMIT 5
        """, bindings: [
          .string(tenant), .string(domain),
          .string(subject), .string(med), .string(idempotencyKey),
          .int64(lowMS), .int64(highMS),
        ])
      return res.rows.map {
        ProbableDuplicate(
          eventID: $0[0].textRepresentation,
          summary: $0[1].textRepresentation,
          recordedDate: $0[2].textRepresentation)
      }

    case .medLabResult:
      let code = normalized["biomarker_code"]!.stringValue!
      let res = try await engine.query("""
        SELECT event_id, biomarker_code, event_date
        FROM \(raw).med__lab_results
        WHERE tenant = ? AND domain = ?
          AND lower(subject) = lower(?) AND lower(biomarker_code) = lower(?)
          AND idempotency_key <> ?
          AND epoch_ms(collected_at) BETWEEN ? AND ?
        LIMIT 5
        """, bindings: [
          .string(tenant), .string(domain),
          .string(subject), .string(code), .string(idempotencyKey),
          .int64(lowMS), .int64(highMS),
        ])
      return res.rows.map {
        ProbableDuplicate(
          eventID: $0[0].textRepresentation,
          summary: $0[1].textRepresentation,
          recordedDate: $0[2].textRepresentation)
      }

    case .profileFact:
      let cat = normalized["category"]!.stringValue!
      let key = normalized["fact_key"]!.stringValue!
      let val = normalized["fact_value"]!.stringValue!
      let res = try await engine.query("""
        SELECT event_id, category || '.' || fact_key, effective_date
        FROM \(raw).profile__facts
        WHERE tenant = ? AND domain = ?
          AND lower(subject) = lower(?) AND lower(category) = lower(?)
          AND lower(fact_key) = lower(?) AND lower(fact_value) = lower(?)
          AND idempotency_key <> ?
        LIMIT 5
        """, bindings: [
          .string(tenant), .string(domain),
          .string(subject), .string(cat), .string(key), .string(val), .string(idempotencyKey),
        ])
      return res.rows.map {
        ProbableDuplicate(
          eventID: $0[0].textRepresentation,
          summary: $0[1].textRepresentation,
          recordedDate: $0[2].textRepresentation)
      }
    }
  }
}
