import ArisooCore
import ArisooEngine
import ArisooPolyglot
import CryptoKit
import Foundation

struct OuraSyncJob: ArisooJob {
  let id = "arisoo:oura_sync"
  let config: ArisooConfig
  let makeEngineForScope: @Sendable (TenantScope, Bool) throws -> ArisooEngine

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    guard let id = context.tenant, let tenant = config.tenants[id] else {
      return result(documents: false, heartrate: false)
    }
    let tableFormat = context.params["table_format"]?.lowercased() ?? "versioned"
    let client = OuraClient()
    let tokens: OuraTokenManager
    let engine: ArisooEngine
    do {
      tokens = try makeOuraManager(config: config, tenant: id, client: client, secrets: secrets)
      engine = try makeEngineForScope(.tenant(id), false)
    } catch let error as OuraError where error == .authenticationRequired {
      return awaitingConsentResult(tenant: id)
    } catch {
      return result(
        documents: false,
        heartrate: false,
        errorDetail: error.localizedDescription
      )
    }

    let alias = ArisooEngine.sqlIdentifier(tenant.catalogAlias)
    let endpoints = [
      "daily_activity", "daily_readiness", "daily_sleep", "sleep", "workout",
      "daily_stress", "daily_spo2", "daily_resilience", "daily_cardiovascular_age",
      "vo2_max", "session", "enhanced_tag",
    ]
    let formatter = ISO8601DateFormatter()
    let end = Date.now
    let days = min(90, max(1, context.params["days"].flatMap(Int.init) ?? 7))
    let start = end.addingTimeInterval(-Double(days) * 86_400)
    let startDate = context.params["start_date"] ?? String(formatter.string(from: start).prefix(10))
    let endDate = context.params["end_date"] ?? String(formatter.string(from: end).prefix(10))
    var documents = true
    var heartrate = true
    var awaitingConsent = false
    var failureDetail: String?

    do {
      let batch = OuraBatch(fallbackDay: startDate)
      for endpoint in endpoints {
        try await client.pages(
          endpoint: endpoint, parameters: ["start_date": startDate, "end_date": endDate],
          tokenManager: tokens
        ) { values in
          try await batch.collect(values, endpoint: endpoint)
        }
      }
      try await tokens.withSyncLease {
        if tableFormat == "legacy_day" {
          try await Self.writeLegacyDay(
            await batch.legacyRows, alias: alias, engine: engine, heartrate: false
          )
        } else {
          try await Self.write(await batch.rows, alias: alias, engine: engine, heartrate: false)
        }
      }
    } catch let error as OuraError where error == .authenticationRequired {
      documents = false
      awaitingConsent = true
    } catch {
      documents = false
      failureDetail = error.localizedDescription
    }
    do {
      try Task.checkCancellation()
      let batch = OuraBatch(fallbackDay: startDate)
      try await client.pages(
        endpoint: "heartrate",
        parameters: [
          "start_datetime": startDate + "T00:00:00+00:00",
          "end_datetime": context.params["end_date"].map { $0 + "T23:59:59+00:00" }
            ?? formatter.string(from: end),
        ], tokenManager: tokens
      ) { values in
        try await batch.collect(values, endpoint: "heartrate")
      }
      try await tokens.withSyncLease {
        if tableFormat == "legacy_day" {
          try await Self.writeLegacyDay(
            await batch.legacyRows, alias: alias, engine: engine, heartrate: true
          )
        } else {
          try await Self.write(await batch.rows, alias: alias, engine: engine, heartrate: true)
        }
      }
    } catch let error as OuraError where error == .authenticationRequired {
      heartrate = false
      awaitingConsent = true
    } catch {
      heartrate = false
      failureDetail = failureDetail ?? error.localizedDescription
    }
    await engine.close()
    if awaitingConsent {
      return awaitingConsentResult(tenant: id)
    }
    return result(
      documents: documents,
      heartrate: heartrate,
      errorDetail: failureDetail
    )
  }

  private func awaitingConsentResult(tenant: String) -> JobExecutionResult {
    JobExecutionResult(
      ok: false,
      exitCode: 1,
      summary: "oura_sync awaiting_oauth_consent",
      errorDetail: "awaiting_oauth_consent: run 'arisoo oura auth --tenant \(tenant)' to connect Oura.",
      outputBytes: 0,
      rowsProcessed: 0,
      durationMs: 0
    )
  }

  private func result(
    documents: Bool,
    heartrate: Bool,
    errorDetail: String? = nil
  ) -> JobExecutionResult {
    JobExecutionResult(
      ok: documents && heartrate, exitCode: documents && heartrate ? 0 : 1,
      summary: "oura_sync documents=\(documents ? "ok" : "failed") "
        + "heartrate=\(heartrate ? "ok" : "failed")",
      errorDetail: documents && heartrate ? nil : (errorDetail ?? "Oura sync did not finish."),
      outputBytes: 0, rowsProcessed: 0, durationMs: 0)
  }

  static func write(
    _ rows: [[CellValue]], alias: String, engine: ArisooEngine, heartrate: Bool
  ) async throws {
    let table = alias + ".raw.oura__" + (heartrate ? "heartrate" : "documents")
    let stage = "oura_stage"
    try await engine.stageAndExecute(rows: rows, stage: stage, prepare: """
      CREATE SCHEMA IF NOT EXISTS \(alias).raw;
      CREATE TABLE IF NOT EXISTS \(table) (
        version_order BIGINT NOT NULL, endpoint VARCHAR NOT NULL, natural_id VARCHAR,
        payload VARCHAR NOT NULL, digest VARCHAR NOT NULL, ingested_at TIMESTAMPTZ NOT NULL
      );
      CREATE TEMP TABLE \(stage) (
        position BIGINT, endpoint VARCHAR, natural_id VARCHAR, payload VARCHAR, digest VARCHAR
      );
      """, write: """
      INSERT INTO \(table) (version_order, endpoint, natural_id, payload, digest, ingested_at)
      WITH latest AS (
        SELECT p.endpoint, p.natural_id, arg_max(p.digest, p.version_order) AS digest
        FROM \(table) p
        SEMI JOIN \(stage) s ON (p.endpoint, p.natural_id) = (s.endpoint, s.natural_id)
        GROUP BY p.endpoint, p.natural_id
      ), incoming AS (
        SELECT *, lag(digest) OVER (
          PARTITION BY endpoint, natural_id ORDER BY position
        ) AS previous FROM \(stage)
      ), batch_base AS (
        SELECT coalesce(max(version_order), 0) AS last_version FROM \(table)
      )
      SELECT o.last_version + i.position, i.endpoint, i.natural_id,
        i.payload, i.digest, current_timestamp
      FROM incoming i LEFT JOIN latest p USING (endpoint, natural_id) CROSS JOIN batch_base o
      WHERE i.natural_id IS NULL OR i.digest IS DISTINCT FROM coalesce(i.previous, p.digest)
      ORDER BY i.position;
      """)
  }

  static func writeLegacyDay(
    _ rows: [[CellValue]], alias: String, engine: ArisooEngine, heartrate: Bool
  ) async throws {
    let table = alias + ".raw.oura__" + (heartrate ? "heartrate" : "documents")
    let stage = "oura_legacy_stage"
    try await engine.stageAndExecute(rows: rows, stage: stage, prepare: """
      CREATE SCHEMA IF NOT EXISTS \(alias).raw;
      CREATE TABLE IF NOT EXISTS \(table) (
        endpoint VARCHAR NOT NULL, id VARCHAR, day VARCHAR,
        payload VARCHAR NOT NULL, _loaded_at TIMESTAMPTZ NOT NULL
      );
      CREATE TEMP TABLE \(stage) (
        endpoint VARCHAR, id VARCHAR, day VARCHAR, payload VARCHAR
      );
      """, write: """
      INSERT INTO \(table) (endpoint, id, day, payload, _loaded_at)
      SELECT s.endpoint, s.id, s.day, s.payload, current_timestamp
      FROM \(stage) s
      WHERE NOT EXISTS (
        SELECT 1 FROM \(table) p
        WHERE p.endpoint = s.endpoint
          AND p.id IS NOT DISTINCT FROM s.id
          AND p.day IS NOT DISTINCT FROM s.day
          AND p.payload = s.payload
      );
      """)
  }
}

private actor OuraBatch {
  let fallbackDay: String
  private(set) var rows: [[CellValue]] = []
  private(set) var legacyRows: [[CellValue]] = []
  private var size = 0

  init(fallbackDay: String) {
    self.fallbackDay = fallbackDay
  }

  func collect(_ values: [JSONValue], endpoint: String) throws {
    for value in values {
      guard let object = value.objectValue else { throw OuraError.invalidResponse }
      let payload = try value.encoded()
      size += payload.count
      guard size <= 64 * 1024 * 1024, rows.count < 250_000 else { throw OuraError.paginationLimit }
      let id = object["id"]?.stringValue ?? (endpoint == "heartrate"
        ? object["timestamp"]?.stringValue.map { $0 + "|" + (object["source"]?.stringValue ?? "") }
        : nil)
      let day = object["day"]?.stringValue
        ?? object["timestamp"]?.stringValue.map { String($0.prefix(10)) }
        ?? fallbackDay
      let payloadString = String(decoding: payload, as: UTF8.self)
      let digest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
      let idCell: CellValue = id.flatMap { $0.isEmpty ? nil : .string($0) } ?? .null
      rows.append([
        .int64(Int64(rows.count + 1)), .string(endpoint), idCell,
        .string(payloadString), .string(digest),
      ])
      legacyRows.append([
        .string(endpoint), idCell, .string(day), .string(payloadString),
      ])
    }
  }
}

func resolveOuraSecret(
  secrets: any SecretProvider, primary: String, fallback: String
) throws -> String? {
  if let value = try secrets.secret(named: primary), !value.isEmpty {
    return value
  }
  if let value = try secrets.secret(named: fallback), !value.isEmpty {
    return value
  }
  return nil
}

func makeOuraManager(
  config: ArisooConfig, tenant: String, client: OuraClient, secrets: any SecretProvider
) throws -> OuraTokenManager {
  guard let id = try resolveOuraSecret(
    secrets: secrets, primary: "oura.\(tenant).client_id", fallback: "oura_client_id"),
    let secret = try resolveOuraSecret(
      secrets: secrets, primary: "oura.\(tenant).client_secret", fallback: "oura_client_secret")
  else { throw OuraError.authenticationRequired }
  return try OuraTokenManager(
    tenant: tenant,
    stateDirectory: URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory)),
    storage: config.makeKeychainProvider(), client: client, clientID: id, clientSecret: secret)
}
