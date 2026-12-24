import ArisooCore
import ArisooEngine
import CryptoKit
import Foundation

/// Confines the staged ingest lifecycle and payload writes to one tenant catalog.
public enum IngestUpsert {
  public enum Phase: String, Sendable {
    case dryRun = "dry_run"
    case proposed
    case verified
  }

  public static func run(
    phase: Phase, tenant: String, domain: String, key: String, value: JSONValue,
    proposal: String?, catalog: String, engine: ArisooEngine
  ) async throws -> JSONValue {
    guard TenantScope.isValidIdentifier(tenant), TenantScope.isValidIdentifier(domain),
      !key.isEmpty, key.utf8.count <= 256, !key.utf8.contains(0), value.objectValue != nil
    else { throw ArisooError.invalidData("Invalid ingest record identity or payload.") }
    let payload = try value.encoded()
    guard payload.count <= 64 * 1024 else { throw ArisooError.invalidData("Ingest payload too large.") }
    let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    let receipt: String
    switch phase {
    case .dryRun: receipt = ""
    case .proposed: receipt = UUID().uuidString
    case .verified:
      guard let proposal, UUID(uuidString: proposal) != nil else {
        throw ArisooError.invalidData("Verified ingest requires a proposal ID.")
      }
      receipt = proposal
    }

    if phase != .dryRun {
      let raw = ArisooEngine.sqlIdentifier(catalog) + ".raw"
      let ops = ArisooEngine.sqlIdentifier(catalog) + ".ops"
      let stage = "ingest_stage"
      let match = "p.tenant = s.tenant AND p.domain = s.domain AND p.record_key = s.record_key"
      let verify = phase == .verified ? """
        SELECT CASE WHEN EXISTS (
          SELECT 1 FROM \(ops).ingest__audit p, \(stage) s WHERE \(match)
            AND p.proposal = s.proposal AND p.digest = s.digest AND p.phase = 'proposed'
        ) AND NOT EXISTS (
          SELECT 1 FROM \(ops).ingest__audit p, \(stage) s WHERE \(match)
            AND p.proposal = s.proposal AND p.phase = 'verified'
        ) THEN true ELSE error('Ingest proposal is invalid or already used') END;
        DELETE FROM \(raw).ingest__records p USING \(stage) s WHERE \(match);
        INSERT INTO \(raw).ingest__records SELECT tenant, domain, record_key, payload, digest
        FROM \(stage);
        """ : ""
      try await engine.stageAndExecute(rows: [[
        .string(tenant), .string(domain), .string(key), .string(String(decoding: payload, as: UTF8.self)),
        .string(digest), .string(receipt),
      ]], stage: stage, prepare: """
        CREATE SCHEMA IF NOT EXISTS \(raw);
        CREATE SCHEMA IF NOT EXISTS \(ops);
        CREATE TABLE IF NOT EXISTS \(raw).ingest__records (
          tenant VARCHAR, domain VARCHAR, record_key VARCHAR, payload VARCHAR, digest VARCHAR
        );
        CREATE TABLE IF NOT EXISTS \(ops).ingest__audit (
          tenant VARCHAR, domain VARCHAR, record_key VARCHAR, digest VARCHAR,
          proposal VARCHAR, phase VARCHAR, recorded_at TIMESTAMPTZ
        );
        CREATE TEMP TABLE \(stage) (
          tenant VARCHAR, domain VARCHAR, record_key VARCHAR, payload VARCHAR, digest VARCHAR, proposal VARCHAR
        );
        """, write: """
        \(verify)
        INSERT INTO \(ops).ingest__audit
        SELECT tenant, domain, record_key, digest, proposal, '\(phase.rawValue)', current_timestamp
        FROM \(stage);
        """)
    }

    var report: [String: JSONValue] = ["phase": .string(phase.rawValue), "digest": .string(digest)]
    if !receipt.isEmpty { report["proposal"] = .string(receipt) }
    return .object(report)
  }
}
