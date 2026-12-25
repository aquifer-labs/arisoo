import ArisooCore
import ArisooEngine
import Foundation

/// Persists immutable evidence revisions and monotonically advances their active head.
public enum DocumentEvidence {
  public enum PromotionStatus: String, Codable, Sendable, Equatable {
    case promoted
    case unchanged
  }

  public struct PromotionResult: Codable, Sendable, Equatable {
    public let status: PromotionStatus
    public let documentID: String
    public let activeDigest: String
    public let activeRevision: Int64
    public let chunksWritten: Int
    public let deduplicated: Bool
  }

  private actor AdmissionLock {
    private var busy = Set<String>()
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    func withLock<T: Sendable>(key: String, _ body: @Sendable () async throws -> T) async throws -> T {
      while busy.contains(key) {
        await withCheckedContinuation { waiters[key, default: []].append($0) }
      }
      busy.insert(key)
      defer {
        busy.remove(key)
        if var queue = waiters[key], !queue.isEmpty {
          let next = queue.removeFirst()
          if queue.isEmpty {
            waiters.removeValue(forKey: key)
          } else {
            waiters[key] = queue
          }
          next.resume()
        }
      }
      return try await body()
    }
  }

  private static let lock = AdmissionLock()

  /// Legacy void wrapper preserving CLI compatibility; enforces monotonic head promotion.
  public static func store(
    _ document: DocumentExtractor.Document, id: String, domain: String, tenant: String,
    catalog: String, engine: ArisooEngine
  ) async throws {
    _ = try await storeWithResult(
      document, id: id, domain: domain, tenant: tenant, catalog: catalog, engine: engine)
  }

  /// Stores immutable document evidence and monotonically promotes the active head.
  /// Rejects revoked heads, previously superseded digests, non-increasing revisions,
  /// and older `sourceModifiedAt` timestamps.
  public static func storeWithResult(
    _ document: DocumentExtractor.Document, id: String, domain: String, tenant: String,
    catalog: String, engine: ArisooEngine,
    revision: Int64? = nil,
    sourceModifiedAt: Date? = nil,
    writeOutbox: Bool = false,
    outboxEventType: String = "doc.refresh"
  ) async throws -> PromotionResult {
    guard !id.isEmpty, id.utf8.count <= 256, !id.utf8.contains(0),
      TenantScope.isValidIdentifier(domain), TenantScope.isValidIdentifier(tenant)
    else { throw ArisooError.invalidData("Invalid evidence identity.") }
    if let revision, revision <= 0 {
      throw ArisooError.invalidData("Document revision must be a positive integer.")
    }

    let lockKey = "\(catalog)|\(tenant)|\(domain)|\(id)"
    return try await lock.withLock(key: lockKey) {
      let raw = ArisooEngine.sqlIdentifier(catalog) + ".raw"
      let ops = ArisooEngine.sqlIdentifier(catalog) + ".ops"
      let quote = ArisooEngine.sqlSingleQuoted
      let identity = "tenant = \(quote(tenant)) AND domain = \(quote(domain)) "
        + "AND document_id = \(quote(id))"

      // Ensure schemas, tables, and backward-compatible monotonic columns exist.
      try await engine.execute("""
        CREATE SCHEMA IF NOT EXISTS \(raw);
        CREATE SCHEMA IF NOT EXISTS \(ops);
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

      let headRows = try await engine.query("""
        SELECT digest, revoked, COALESCE(revision, 0)::BIGINT,
          epoch_ms(source_modified_at)::BIGINT
        FROM \(raw).docs__heads
        WHERE tenant = ? AND domain = ? AND document_id = ?
        ORDER BY COALESCE(revision, 0) DESC, promoted_at DESC NULLS LAST
        LIMIT 1
        """, bindings: [.string(tenant), .string(domain), .string(id)])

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

      if let headDigest, headDigest == document.digest {
        return PromotionResult(
          status: .unchanged, documentID: id, activeDigest: headDigest,
          activeRevision: headRevision, chunksWritten: 0, deduplicated: true)
      }

      let existingEvidence = try await engine.query("""
        SELECT 1 FROM \(raw).docs__evidence
        WHERE tenant = ? AND domain = ? AND document_id = ? AND digest = ?
        LIMIT 1
        """, bindings: [.string(tenant), .string(domain), .string(id), .string(document.digest)])
      let digestAlreadyRecorded = existingEvidence.returnedRows > 0

      let incomingSourceMS = sourceModifiedAt.map { Int64(($0.timeIntervalSince1970 * 1000.0).rounded()) }

      if headDigest != nil {
        if digestAlreadyRecorded {
          throw ArisooError.invalidData(
            "Rejected monotonic head regression: digest '\(document.digest.prefix(12))' was previously superseded."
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

      guard headRevision < Int64.max else {
        throw ArisooError.invalidData("Revision overflow: maximum revision reached.")
      }
      let nextRevision = max(headRevision + 1, revision ?? 1)
      let sourceTimestampSQL: String
      if let incomingSourceMS {
        sourceTimestampSQL = "to_timestamp(\(incomingSourceMS)::DOUBLE / 1000.0)"
      } else {
        sourceTimestampSQL = "NULL::TIMESTAMPTZ"
      }

      let header = [tenant, domain, id, document.digest].map(quote).joined(separator: ", ")
      let rows = document.chunks.enumerated().map {
        [CellValue.int64(Int64($0.offset)), .string($0.element)]
      }

      let outboxPrepare: String
      let outboxWrite: String
      if writeOutbox {
        let outboxID = UUID().uuidString
        let payloadJSON = try JSONValue.object([
          "document_id": .string(id),
          "digest": .string(document.digest),
          "revision": .integer(nextRevision),
          "kind": .string(document.kind),
          "untrusted": .bool(true),
        ]).jsonString()
        outboxPrepare = """
          CREATE TABLE IF NOT EXISTS \(ops).ingest__outbox (
            outbox_id VARCHAR, tenant VARCHAR, domain VARCHAR, event_type VARCHAR,
            entity_id VARCHAR, digest VARCHAR, payload_json VARCHAR,
            status VARCHAR, created_at TIMESTAMPTZ
          );
          """
        outboxWrite = """
          INSERT INTO \(ops).ingest__outbox
          VALUES (
            \(quote(outboxID)), \(quote(tenant)), \(quote(domain)),
            \(quote(outboxEventType)), \(quote(id)), \(quote(document.digest)),
            \(quote(payloadJSON)), 'pending', current_timestamp
          );
          """
      } else {
        outboxPrepare = ""
        outboxWrite = ""
      }

      // Defense-in-depth SQL monotonic guard executed inside the same connection lease.
      let monotonicGuard = """
        SELECT CASE WHEN NOT EXISTS (
          SELECT 1 FROM \(raw).docs__heads WHERE \(identity) AND revoked
        ) AND (
          NOT EXISTS (SELECT 1 FROM \(raw).docs__heads WHERE \(identity))
          OR (
            COALESCE((SELECT MAX(COALESCE(revision, 0)) FROM \(raw).docs__heads WHERE \(identity)), 0) < \(nextRevision)
            AND NOT EXISTS (
              SELECT 1 FROM \(raw).docs__evidence
              WHERE \(identity) AND digest = \(quote(document.digest))
            )
          )
        ) THEN true ELSE error('Monotonic document head guard rejected promotion') END;
        """

      try await engine.stageAndExecute(rows: rows, stage: "docs_stage", prepare: """
        \(outboxPrepare)
        CREATE TEMP TABLE docs_stage (ordinal BIGINT, text VARCHAR);
        """, write: """
        \(monotonicGuard)
        INSERT INTO \(raw).docs__chunks
        SELECT \(header), ordinal, text FROM docs_stage;
        INSERT INTO \(raw).docs__evidence
        SELECT \(header), \(quote(document.kind)), current_timestamp, false,
          \(nextRevision)::BIGINT, \(sourceTimestampSQL);
        DELETE FROM \(raw).docs__heads WHERE \(identity) AND NOT revoked;
        INSERT INTO \(raw).docs__heads
        SELECT \(header), false, \(nextRevision)::BIGINT, \(sourceTimestampSQL), current_timestamp;
        \(outboxWrite)
        """)

      return PromotionResult(
        status: .promoted, documentID: id, activeDigest: document.digest,
        activeRevision: nextRevision, chunksWritten: rows.count, deduplicated: false)
    }
  }
}
