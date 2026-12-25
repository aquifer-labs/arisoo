import ArisooCore
import ArisooEngine
import CryptoKit
import Foundation

/// Confines the staged ingest lifecycle and payload writes to one tenant catalog,
/// strictly separating proposal from approval and binding verification to principal,
/// scope, digest, expiry, and expected revision.
public enum IngestUpsert {
  public enum Phase: String, Codable, Sendable {
    case dryRun = "dry_run"
    case proposed
    case verified
  }

  public struct StoredProposal: Sendable, Equatable {
    public let recordKey: String
    public let digest: String
    public let principal: String
    public let scope: String
    public let expiresMS: Int64?
    public let baseRevision: Int64
    public let payload: String?
  }

  public static let maxExpirySeconds: TimeInterval = 86_400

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

  /// Executes one ingest phase (`dry_run`, `proposed`, or `verified`).
  ///
  /// For `.verified`, the caller MUST supply an explicit `approver` distinct from the
  /// proposal's `proposer`, PLUS either `isOperatorApproved == true` or a valid
  /// `approvalToken` matching `expectedApprovalTokenSHA256`. Calling `.verified`
  /// without separated approval capability fails closed with `securityViolation`.
  public static func run(
    phase: Phase, tenant: String, domain: String, key: String, value: JSONValue,
    proposal: String?, catalog: String, engine: ArisooEngine,
    proposer: String = "anonymous",
    approver: String? = nil,
    approvalToken: String? = nil,
    expectedApprovalTokenSHA256: String? = nil,
    isOperatorApproved: Bool = false,
    expiresInSeconds: TimeInterval = 3600,
    expectedRevision: Int64? = nil,
    now: Date = .now
  ) async throws -> JSONValue {
    guard TenantScope.isValidIdentifier(tenant), TenantScope.isValidIdentifier(domain),
      !key.isEmpty, key.utf8.count <= 256, !key.utf8.contains(0), value.objectValue != nil
    else { throw ArisooError.invalidData("Invalid ingest record identity or payload.") }
    let payload = try value.encoded()
    guard payload.count <= 64 * 1024 else { throw ArisooError.invalidData("Ingest payload too large.") }
    let digest = sha256Hex(payload)
    let scope = "\(tenant):\(domain)"

    let cleanProposer = proposer.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanProposer.isEmpty, cleanProposer.utf8.count <= 128 else {
      throw ArisooError.invalidData("Invalid proposer principal identifier.")
    }

    if phase == .dryRun {
      return .object([
        "phase": .string(phase.rawValue),
        "digest": .string(digest),
        "scope": .string(scope),
      ])
    }

    // Fail-closed authorization checks BEFORE touching the database for `.verified`.
    let cleanApprover: String?
    if phase == .verified {
      guard let rawApprover = approver?.trimmingCharacters(in: .whitespacesAndNewlines),
        !rawApprover.isEmpty, rawApprover.utf8.count <= 128
      else {
        throw ArisooError.securityViolation(
          "Verified ingest requires an explicit approver distinct from the proposer."
        )
      }
      let tokenAuthorized: Bool
      if let token = approvalToken, !token.isEmpty,
        let expected = expectedApprovalTokenSHA256?.lowercased(),
        expected.wholeMatch(of: /[0-9a-f]{64}/) != nil
      {
        tokenAuthorized = constantTimeEqual(sha256Hex(Data(token.utf8)), expected)
      } else {
        tokenAuthorized = false
      }
      guard isOperatorApproved || tokenAuthorized else {
        throw ArisooError.securityViolation(
          "Verified ingest requires operator approval or a valid approval token."
        )
      }
      guard let proposal, UUID(uuidString: proposal) != nil else {
        throw ArisooError.invalidData("Verified ingest requires a valid proposal UUID.")
      }
      cleanApprover = rawApprover
    } else {
      cleanApprover = nil
    }

    let lockKey = "\(catalog)|\(tenant)|\(domain)|\(key)"
    return try await lock.withLock(key: lockKey) {
      let raw = ArisooEngine.sqlIdentifier(catalog) + ".raw"
      let ops = ArisooEngine.sqlIdentifier(catalog) + ".ops"
      let stage = "ingest_stage"
      let nowMS = Int64((now.timeIntervalSince1970 * 1000.0).rounded())

      try await engine.execute("""
        CREATE SCHEMA IF NOT EXISTS \(raw);
        CREATE SCHEMA IF NOT EXISTS \(ops);
        CREATE TABLE IF NOT EXISTS \(raw).ingest__records (
          tenant VARCHAR, domain VARCHAR, record_key VARCHAR, payload VARCHAR, digest VARCHAR,
          revision BIGINT DEFAULT 1, approved_by VARCHAR, proposal VARCHAR, updated_at TIMESTAMPTZ
        );
        CREATE TABLE IF NOT EXISTS \(ops).ingest__audit (
          tenant VARCHAR, domain VARCHAR, record_key VARCHAR, digest VARCHAR,
          proposal VARCHAR, phase VARCHAR, recorded_at TIMESTAMPTZ,
          principal VARCHAR, scope VARCHAR, expires_at TIMESTAMPTZ,
          base_revision BIGINT DEFAULT 0, payload VARCHAR
        );
        ALTER TABLE \(raw).ingest__records ADD COLUMN IF NOT EXISTS revision BIGINT DEFAULT 1;
        ALTER TABLE \(raw).ingest__records ADD COLUMN IF NOT EXISTS approved_by VARCHAR;
        ALTER TABLE \(raw).ingest__records ADD COLUMN IF NOT EXISTS proposal VARCHAR;
        ALTER TABLE \(raw).ingest__records ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ;
        ALTER TABLE \(ops).ingest__audit ADD COLUMN IF NOT EXISTS principal VARCHAR;
        ALTER TABLE \(ops).ingest__audit ADD COLUMN IF NOT EXISTS scope VARCHAR;
        ALTER TABLE \(ops).ingest__audit ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ;
        ALTER TABLE \(ops).ingest__audit ADD COLUMN IF NOT EXISTS base_revision BIGINT DEFAULT 0;
        ALTER TABLE \(ops).ingest__audit ADD COLUMN IF NOT EXISTS payload VARCHAR;
        """)

      let currentRevRows = try await engine.query("""
        SELECT COALESCE(MAX(revision), 0)::BIGINT FROM \(raw).ingest__records
        WHERE tenant = ? AND domain = ? AND record_key = ?
        """, bindings: [.string(tenant), .string(domain), .string(key)])
      let currentRevision: Int64
      if let row = currentRevRows.rows.first, case .int64(let r) = row[0] {
        currentRevision = r
      } else {
        currentRevision = 0
      }

      if let expectedRevision, expectedRevision != currentRevision {
        throw ArisooError.invalidData(
          "Ingest revision conflict: expected \(expectedRevision), current is \(currentRevision)."
        )
      }

      switch phase {
      case .dryRun:
        throw ArisooError.executionFailed("Unreachable dry_run branch.")
      case .proposed:
        let clampedExpiry = min(maxExpirySeconds, max(1, expiresInSeconds))
        let expiresAt = now.addingTimeInterval(clampedExpiry)
        let expiresMS = Int64((expiresAt.timeIntervalSince1970 * 1000.0).rounded())
        let receipt = UUID().uuidString

        try await engine.stageAndExecute(rows: [[
          .string(tenant), .string(domain), .string(key),
          .string(String(decoding: payload, as: UTF8.self)),
          .string(digest), .string(receipt), .string(cleanProposer), .string(scope),
          .int64(currentRevision),
        ]], stage: stage, prepare: """
          CREATE TEMP TABLE \(stage) (
            tenant VARCHAR, domain VARCHAR, record_key VARCHAR, payload VARCHAR,
            digest VARCHAR, proposal VARCHAR, principal VARCHAR, scope VARCHAR, base_revision BIGINT
          );
          """, write: """
          INSERT INTO \(ops).ingest__audit
          SELECT tenant, domain, record_key, digest, proposal, 'proposed',
            to_timestamp(\(nowMS)::DOUBLE / 1000.0), principal, scope,
            to_timestamp(\(expiresMS)::DOUBLE / 1000.0), base_revision, payload
          FROM \(stage);
          """)

        return .object([
          "phase": .string(Phase.proposed.rawValue),
          "digest": .string(digest),
          "proposal": .string(receipt),
          "proposer": .string(cleanProposer),
          "scope": .string(scope),
          "expires_at": .string(ISO8601DateFormatter().string(from: expiresAt)),
          "expected_revision": .integer(currentRevision),
        ])

      case .verified:
        guard let receipt = proposal, let approverPrincipal = cleanApprover else {
          throw ArisooError.securityViolation("Missing proposal or approver.")
        }

        // Load proposal record to verify proposer separation, scope, digest, expiry, and revision.
        let propRows = try await engine.query("""
          SELECT digest, principal, scope, epoch_ms(expires_at)::BIGINT, COALESCE(base_revision, 0)::BIGINT
          FROM \(ops).ingest__audit
          WHERE tenant = ? AND domain = ? AND record_key = ? AND proposal = ? AND phase = 'proposed'
          LIMIT 1
          """, bindings: [.string(tenant), .string(domain), .string(key), .string(receipt)])
        guard let prop = propRows.rows.first else {
          throw ArisooError.invalidData("Ingest proposal not found for this tenant, domain, and key.")
        }
        let propDigest = prop[0].textRepresentation
        let propPrincipal = prop[1].textRepresentation
        let propScope = prop[2].textRepresentation
        let propExpiresMS: Int64? = {
          if case .int64(let ms) = prop[3] { return ms }
          return nil
        }()
        let propBaseRevision: Int64 = {
          if case .int64(let rev) = prop[4] { return rev }
          return 0
        }()

        // Single-use check.
        let usedRows = try await engine.query("""
          SELECT 1 FROM \(ops).ingest__audit
          WHERE tenant = ? AND domain = ? AND record_key = ? AND proposal = ? AND phase = 'verified'
          LIMIT 1
          """, bindings: [.string(tenant), .string(domain), .string(key), .string(receipt)])
        guard usedRows.returnedRows == 0 else {
          throw ArisooError.invalidData("Ingest proposal has already been verified.")
        }

        guard propDigest == digest else {
          throw ArisooError.invalidData("Ingest payload digest does not match the proposal.")
        }
        guard propScope == scope else {
          throw ArisooError.securityViolation("Ingest proposal scope does not match target scope.")
        }
        guard !propPrincipal.isEmpty,
          propPrincipal.lowercased() != approverPrincipal.lowercased()
        else {
          throw ArisooError.securityViolation(
            "Proposer '\(propPrincipal)' cannot self-approve ingest record."
          )
        }
        guard let propExpiresMS, nowMS <= propExpiresMS else {
          throw ArisooError.invalidData("Ingest proposal has expired.")
        }
        guard propBaseRevision == currentRevision else {
          throw ArisooError.invalidData(
            "Ingest proposal base revision (\(propBaseRevision)) is stale; current revision is \(currentRevision)."
          )
        }

        guard currentRevision < Int64.max else {
          throw ArisooError.invalidData("Revision overflow: maximum revision reached.")
        }
        let newRevision = currentRevision + 1
        let expectedRevSQL = expectedRevision.map { "\($0)::BIGINT" } ?? "NULL::BIGINT"
        let match = "p.tenant = s.tenant AND p.domain = s.domain AND p.record_key = s.record_key"
        try await engine.stageAndExecute(rows: [[
          .string(tenant), .string(domain), .string(key),
          .string(String(decoding: payload, as: UTF8.self)),
          .string(digest), .string(receipt), .string(approverPrincipal), .string(scope),
          .int64(currentRevision), .int64(newRevision),
        ]], stage: stage, prepare: """
          CREATE TEMP TABLE \(stage) (
            tenant VARCHAR, domain VARCHAR, record_key VARCHAR, payload VARCHAR,
            digest VARCHAR, proposal VARCHAR, principal VARCHAR, scope VARCHAR,
            base_revision BIGINT, new_revision BIGINT
          );
          """, write: """
          SELECT CASE WHEN EXISTS (
            SELECT 1 FROM \(ops).ingest__audit p, \(stage) s WHERE \(match)
              AND p.proposal = s.proposal AND p.digest = s.digest AND p.phase = 'proposed'
              AND p.scope = s.scope AND lower(p.principal) <> lower(s.principal)
              AND p.expires_at >= to_timestamp(\(nowMS)::DOUBLE / 1000.0)
              AND COALESCE(p.base_revision, 0) = COALESCE((
                SELECT MAX(COALESCE(r.revision, 0)) FROM \(raw).ingest__records r
                WHERE r.tenant = s.tenant AND r.domain = s.domain AND r.record_key = s.record_key
              ), 0)
          ) AND NOT EXISTS (
            SELECT 1 FROM \(ops).ingest__audit p, \(stage) s WHERE \(match)
              AND p.proposal = s.proposal AND p.phase = 'verified'
          ) AND (
            \(expectedRevSQL) IS NULL OR COALESCE((
              SELECT MAX(COALESCE(r.revision, 0)) FROM \(raw).ingest__records r, \(stage) s
              WHERE r.tenant = s.tenant AND r.domain = s.domain AND r.record_key = s.record_key
            ), 0) = \(expectedRevSQL)
          ) AND COALESCE((
            SELECT MAX(COALESCE(r.revision, 0)) FROM \(raw).ingest__records r, \(stage) s
            WHERE r.tenant = s.tenant AND r.domain = s.domain AND r.record_key = s.record_key
          ), 0) = (SELECT base_revision FROM \(stage))
          THEN true ELSE error('Ingest proposal verification or revision conflict guard failed') END;
          DELETE FROM \(raw).ingest__records p USING \(stage) s WHERE \(match);
          INSERT INTO \(raw).ingest__records
          SELECT tenant, domain, record_key, payload, digest, new_revision, principal, proposal,
            to_timestamp(\(nowMS)::DOUBLE / 1000.0)
          FROM \(stage);
          INSERT INTO \(ops).ingest__audit
          SELECT tenant, domain, record_key, digest, proposal, 'verified',
            to_timestamp(\(nowMS)::DOUBLE / 1000.0), principal, scope, NULL::TIMESTAMPTZ, base_revision, NULL::VARCHAR
          FROM \(stage);
          """)

        return .object([
          "phase": .string(Phase.verified.rawValue),
          "digest": .string(digest),
          "proposal": .string(receipt),
          "proposer": .string(propPrincipal),
          "approver": .string(approverPrincipal),
          "scope": .string(scope),
          "revision": .integer(newRevision),
        ])
      }
    }
  }

  public static func fetchProposal(
    proposalID: String, tenant: String, domain: String, keyPrefix: String? = nil,
    catalog: String, engine: ArisooEngine
  ) async throws -> StoredProposal {
    guard UUID(uuidString: proposalID) != nil else {
      throw ArisooError.invalidData("Proposal ID must be a valid UUID.")
    }
    let ops = ArisooEngine.sqlIdentifier(catalog) + ".ops"
    guard try await tableExists(catalog: catalog, schema: "ops", table: "ingest__audit", engine: engine) else {
      throw ArisooError.notFound("Ingest proposal not found.")
    }
    let rows = try await engine.query("""
      SELECT record_key, digest, principal, scope, epoch_ms(expires_at)::BIGINT,
        COALESCE(base_revision, 0)::BIGINT, payload
      FROM \(ops).ingest__audit
      WHERE tenant = ? AND domain = ? AND proposal = ? AND phase = 'proposed'
      LIMIT 1
      """, bindings: [.string(tenant), .string(domain), .string(proposalID)])
    guard let row = rows.rows.first else {
      throw ArisooError.notFound("Ingest proposal not found for this tenant and domain.")
    }
    let recordKey = row[0].textRepresentation
    if let keyPrefix, !recordKey.hasPrefix(keyPrefix) {
      throw ArisooError.securityViolation("Proposal '\(proposalID)' does not belong to expected record kind.")
    }
    let expiresMS: Int64? = {
      if case .int64(let ms) = row[4] { return ms }
      return nil
    }()
    let baseRev: Int64 = {
      if case .int64(let rev) = row[5] { return rev }
      return 0
    }()
    let storedPayload: String? = {
      if case .string(let s) = row[6] { return s }
      return nil
    }()
    return StoredProposal(
      recordKey: recordKey,
      digest: row[1].textRepresentation,
      principal: row[2].textRepresentation,
      scope: row[3].textRepresentation,
      expiresMS: expiresMS,
      baseRevision: baseRev,
      payload: storedPayload
    )
  }

  static func tableExists(
    catalog: String, schema: String, table: String, engine: ArisooEngine
  ) async throws -> Bool {
    let rows = try await engine.query("""
      SELECT 1 FROM information_schema.tables
      WHERE table_catalog = ? AND table_schema = ? AND table_name = ?
      LIMIT 1
      """, bindings: [.string(catalog), .string(schema), .string(table)])
    return rows.returnedRows > 0
  }

  static func ensureCoreTables(raw: String, ops: String, engine: ArisooEngine) async throws {
    try await engine.execute("""
      CREATE SCHEMA IF NOT EXISTS \(raw);
      CREATE SCHEMA IF NOT EXISTS \(ops);
      CREATE TABLE IF NOT EXISTS \(raw).ingest__records (
        tenant VARCHAR, domain VARCHAR, record_key VARCHAR, payload VARCHAR, digest VARCHAR,
        revision BIGINT DEFAULT 1, approved_by VARCHAR, proposal VARCHAR, updated_at TIMESTAMPTZ
      );
      CREATE TABLE IF NOT EXISTS \(ops).ingest__audit (
        tenant VARCHAR, domain VARCHAR, record_key VARCHAR, digest VARCHAR,
        proposal VARCHAR, phase VARCHAR, recorded_at TIMESTAMPTZ,
        principal VARCHAR, scope VARCHAR, expires_at TIMESTAMPTZ,
        base_revision BIGINT DEFAULT 0, payload VARCHAR
      );
      ALTER TABLE \(raw).ingest__records ADD COLUMN IF NOT EXISTS revision BIGINT DEFAULT 1;
      ALTER TABLE \(raw).ingest__records ADD COLUMN IF NOT EXISTS approved_by VARCHAR;
      ALTER TABLE \(raw).ingest__records ADD COLUMN IF NOT EXISTS proposal VARCHAR;
      ALTER TABLE \(raw).ingest__records ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ;
      ALTER TABLE \(ops).ingest__audit ADD COLUMN IF NOT EXISTS principal VARCHAR;
      ALTER TABLE \(ops).ingest__audit ADD COLUMN IF NOT EXISTS scope VARCHAR;
      ALTER TABLE \(ops).ingest__audit ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ;
      ALTER TABLE \(ops).ingest__audit ADD COLUMN IF NOT EXISTS base_revision BIGINT DEFAULT 0;
      ALTER TABLE \(ops).ingest__audit ADD COLUMN IF NOT EXISTS payload VARCHAR;
      CREATE TABLE IF NOT EXISTS \(ops).ingest__outbox (
        outbox_id VARCHAR, tenant VARCHAR, domain VARCHAR, event_type VARCHAR,
        entity_id VARCHAR, digest VARCHAR, payload_json VARCHAR,
        status VARCHAR, created_at TIMESTAMPTZ
      );
      """)
  }

  static func validateApprovalAuthorization(
    approver: String?,
    approvalToken: String?,
    expectedApprovalTokenSHA256: String?,
    isOperatorApproved: Bool
  ) throws -> String {
    guard let rawApprover = approver?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawApprover.isEmpty, rawApprover.utf8.count <= 128
    else {
      throw ArisooError.securityViolation(
        "Verified ingest requires an explicit approver distinct from the proposer."
      )
    }
    let tokenAuthorized: Bool
    if let token = approvalToken, !token.isEmpty,
      let expected = expectedApprovalTokenSHA256?.lowercased(),
      expected.wholeMatch(of: /[0-9a-f]{64}/) != nil
    {
      tokenAuthorized = constantTimeEqual(sha256Hex(Data(token.utf8)), expected)
    } else {
      tokenAuthorized = false
    }
    guard isOperatorApproved || tokenAuthorized else {
      throw ArisooError.securityViolation(
        "Verified ingest requires operator approval or a valid approval token."
      )
    }
    return rawApprover
  }

  static func withKeyLock<T: Sendable>(
    key: String, _ body: @Sendable () async throws -> T
  ) async throws -> T {
    try await lock.withLock(key: key, body)
  }

  /// Acquires multiple admission locks in deterministic sorted, deduplicated order to avoid deadlock.
  static func withKeyLocks<T: Sendable>(
    keys: [String], _ body: @Sendable () async throws -> T
  ) async throws -> T {
    let ordered = Array(Set(keys)).sorted()
    guard let first = ordered.first else {
      return try await body()
    }
    if ordered.count == 1 {
      return try await withKeyLock(key: first, body)
    }
    return try await withKeyLock(key: first) {
      try await withKeyLocks(keys: Array(ordered.dropFirst()), body)
    }
  }

  public static func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  public static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
    let a = Array(lhs.utf8)
    let b = Array(rhs.utf8)
    guard a.count == b.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<a.count {
      diff |= a[i] ^ b[i]
    }
    return diff == 0
  }
}
