import ArisooCore
import ArisooEngine
import Foundation

/// Persists immutable evidence revisions and atomically advances their head.
public enum DocumentEvidence {
  public static func store(
    _ document: DocumentExtractor.Document, id: String, domain: String, tenant: String,
    catalog: String, engine: ArisooEngine
  ) async throws {
    guard !id.isEmpty, id.utf8.count <= 256, !id.utf8.contains(0),
      TenantScope.isValidIdentifier(domain), TenantScope.isValidIdentifier(tenant)
    else { throw ArisooError.invalidData("Invalid evidence identity.") }
    let raw = ArisooEngine.sqlIdentifier(catalog) + ".raw"
    let quote = ArisooEngine.sqlSingleQuoted
    let identity = "tenant = \(quote(tenant)) AND domain = \(quote(domain)) "
      + "AND document_id = \(quote(id))"
    let header = [tenant, domain, id, document.digest].map(quote).joined(separator: ", ")
    let rows = document.chunks.enumerated().map {
      [CellValue.int64(Int64($0.offset)), .string($0.element)]
    }
    try await engine.stageAndExecute(rows: rows, stage: "docs_stage", prepare: """
      CREATE SCHEMA IF NOT EXISTS \(raw);
      CREATE TABLE IF NOT EXISTS \(raw).docs__evidence (
        tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR, kind VARCHAR,
        extracted_at TIMESTAMPTZ, revoked BOOLEAN NOT NULL DEFAULT false
      );
      CREATE TABLE IF NOT EXISTS \(raw).docs__chunks (
        tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR,
        ordinal BIGINT, text VARCHAR
      );
      CREATE TABLE IF NOT EXISTS \(raw).docs__heads (
        tenant VARCHAR, domain VARCHAR, document_id VARCHAR, digest VARCHAR,
        revoked BOOLEAN NOT NULL DEFAULT false
      );
      CREATE TEMP TABLE docs_stage (ordinal BIGINT, text VARCHAR);
      """, write: """
      CREATE TEMP TABLE docs_stage_new AS
      SELECT NOT EXISTS (
        SELECT 1 FROM \(raw).docs__evidence
        WHERE \(identity) AND digest = \(quote(document.digest))
      ) AND NOT EXISTS (
        SELECT 1 FROM \(raw).docs__heads WHERE \(identity) AND revoked
      ) AS missing;
      INSERT INTO \(raw).docs__chunks
      SELECT \(header), ordinal, text FROM docs_stage, docs_stage_new WHERE missing;
      INSERT INTO \(raw).docs__evidence
      SELECT \(header), \(quote(document.kind)), current_timestamp, false
      FROM docs_stage_new WHERE missing;
      DELETE FROM \(raw).docs__heads WHERE \(identity) AND NOT revoked
      AND EXISTS (
        SELECT 1 FROM \(raw).docs__evidence
        WHERE \(identity) AND digest = \(quote(document.digest)) AND NOT revoked
      );
      INSERT INTO \(raw).docs__heads
      SELECT \(header), false WHERE EXISTS (
        SELECT 1 FROM \(raw).docs__evidence
        WHERE \(identity) AND digest = \(quote(document.digest)) AND NOT revoked
      ) AND NOT EXISTS (SELECT 1 FROM \(raw).docs__heads WHERE \(identity));
      DROP TABLE docs_stage_new;
      """)
  }
}
