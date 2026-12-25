import ArisooCore
import Foundation

/// Aggregated execution statistics for a single job's recent runs.
public struct JobRunStats: Sendable, Codable, Equatable {
  public let total: Int
  public let succeeded: Int
  public let failed: Int
  public let timedOut: Int
  public let running: Int
  public let skipped: Int
  public let successRate: Double?
  public let avgDurationMs: Double?
  public let p50DurationMs: Double?
  public let p95DurationMs: Double?
  public let lastError: String?

  public init(
    total: Int,
    succeeded: Int,
    failed: Int,
    timedOut: Int,
    running: Int,
    skipped: Int,
    successRate: Double?,
    avgDurationMs: Double?,
    p50DurationMs: Double?,
    p95DurationMs: Double?,
    lastError: String?
  ) {
    self.total = total
    self.succeeded = succeeded
    self.failed = failed
    self.timedOut = timedOut
    self.running = running
    self.skipped = skipped
    self.successRate = successRate
    self.avgDurationMs = avgDurationMs
    self.p50DurationMs = p50DurationMs
    self.p95DurationMs = p95DurationMs
    self.lastError = lastError
  }

  enum CodingKeys: String, CodingKey {
    case total, succeeded, failed, running, skipped
    case timedOut = "timed_out"
    case successRate = "success_rate"
    case avgDurationMs = "avg_duration_ms"
    case p50DurationMs = "p50_duration_ms"
    case p95DurationMs = "p95_duration_ms"
    case lastError = "last_error"
  }
}

/// Related asset/table status linked to a job.
public struct JobRelatedAsset: Sendable, Codable, Equatable {
  public let name: String
  public let source: String
  public let maxAgeMinutes: Int?
  public let isStale: Bool?
  public let ageMinutes: Double?
  public let slaDisabled: Bool

  public init(
    name: String,
    source: String,
    maxAgeMinutes: Int? = nil,
    isStale: Bool? = nil,
    ageMinutes: Double? = nil,
    slaDisabled: Bool = false
  ) {
    self.name = name
    self.source = source
    self.maxAgeMinutes = maxAgeMinutes
    self.isStale = isStale
    self.ageMinutes = ageMinutes
    self.slaDisabled = slaDisabled
  }

  enum CodingKeys: String, CodingKey {
    case name, source
    case maxAgeMinutes = "max_age_minutes"
    case isStale = "is_stale"
    case ageMinutes = "age_minutes"
    case slaDisabled = "sla_disabled"
  }
}

/// Builds structured `GET /api/jobs/:id` payloads and run statistics.
public enum JobDetailBuilder {
  public static func computeStats(from runs: [JobRunRecord]) -> JobRunStats {
    var succeeded = 0
    var failed = 0
    var timedOut = 0
    var running = 0
    var skipped = 0
    var durations: [Double] = []
    var lastError: String?

    let ordered = runs.sorted { $0.startedAt > $1.startedAt }
    for run in ordered {
      switch run.status {
      case .succeeded: succeeded += 1
      case .failed:
        failed += 1
        if lastError == nil { lastError = extractError(from: run) }
      case .timedOut:
        timedOut += 1
        if lastError == nil { lastError = extractError(from: run) }
      case .running: running += 1
      case .skipped: skipped += 1
      }
      if let d = run.durationMs, d >= 0, d.isFinite {
        durations.append(d)
      }
    }

    let completed = succeeded + failed + timedOut
    let successRate = completed > 0
      ? ((Double(succeeded) / Double(completed)) * 10_000).rounded() / 10_000
      : nil

    durations.sort()
    let avgMs = durations.isEmpty
      ? nil
      : ((durations.reduce(0, +) / Double(durations.count)) * 100).rounded() / 100
    let p50Ms = percentile(durations, p: 0.50)
    let p95Ms = percentile(durations, p: 0.95)

    return JobRunStats(
      total: ordered.count,
      succeeded: succeeded,
      failed: failed,
      timedOut: timedOut,
      running: running,
      skipped: skipped,
      successRate: successRate,
      avgDurationMs: avgMs,
      p50DurationMs: p50Ms,
      p95DurationMs: p95Ms,
      lastError: lastError
    )
  }

  public static func buildJSON(
    job: JobSpec,
    allJobs: [JobSpec],
    runs: [JobRunRecord],
    slas: [FreshnessSLARecord],
    freshnessStatuses: [FreshnessStatus],
    configuredSources: [FreshnessSourceSpec] = []
  ) -> JSONValue {
    let orderedRuns = Array(runs.sorted { $0.startedAt > $1.startedAt }.prefix(50))
    let stats = computeStats(from: orderedRuns)
    let downstream = allJobs
      .filter { $0.dependsOn.contains(job.id) }
      .map(\.id)
      .sorted()

    let matchingSLAs = slas.filter { $0.job?.lowercased() == job.id.lowercased() }
      .sorted { $0.source < $1.source }
    let freshnessMap = Dictionary(
      freshnessStatuses.map { ($0.model.lowercased(), $0) },
      uniquingKeysWith: { first, _ in first }
    )

    var relatedMap: [String: JobRelatedAsset] = [:]
    for sla in matchingSLAs {
      let f = freshnessMap[sla.source.lowercased()]
      relatedMap[sla.source.lowercased()] = JobRelatedAsset(
        name: sla.source,
        source: sla.source,
        maxAgeMinutes: sla.slaDisabled ? 0 : sla.maxAgeMinutes,
        isStale: f?.isStale,
        ageMinutes: f?.ageMinutes,
        slaDisabled: sla.slaDisabled
      )
    }
    for spec in configuredSources where spec.job?.lowercased() == job.id.lowercased() {
      let key = spec.source.lowercased()
      if relatedMap[key] == nil {
        let f = freshnessMap[key]
        let disabled = f?.slaDisabled ?? (spec.maxAgeMinutes.map { $0 <= 0 } ?? false)
        relatedMap[key] = JobRelatedAsset(
          name: spec.source,
          source: spec.source,
          maxAgeMinutes: disabled ? 0 : (f?.maxAgeMinutes ?? spec.maxAgeMinutes),
          isStale: f?.isStale,
          ageMinutes: f?.ageMinutes,
          slaDisabled: disabled
        )
      }
    }
    let relatedAssets = relatedMap.values.sorted { $0.source < $1.source }

    let summary = ([job.command] + job.args).joined(separator: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let description: String
    if let schedule = job.schedule, !schedule.isEmpty {
      description = "Scheduled \(job.kind.rawValue) job on \(job.pool.rawValue) pool (\(schedule))"
    } else {
      description = "Manual \(job.kind.rawValue) job on \(job.pool.rawValue) pool"
    }

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    func encodeValue(_ value: some Encodable) -> JSONValue {
      guard let data = try? encoder.encode(value),
        let decoded = try? JSONDecoder().decode(JSONValue.self, from: data)
      else { return .null }
      return decoded
    }

    let slaJSONs = matchingSLAs.map { sla -> JSONValue in
      var obj: [String: JSONValue] = [
        "source": .string(sla.source),
        "max_age_minutes": .integer(Int64(sla.slaDisabled ? 0 : sla.maxAgeMinutes)),
        "sla_disabled": .bool(sla.slaDisabled),
      ]
      if let j = sla.job { obj["job"] = .string(j) }
      if let n = sla.note { obj["note"] = .string(n) }
      return .object(obj)
    }

    return .object([
      "id": .string(job.id),
      "pool": .string(job.pool.rawValue),
      "schedule": job.schedule.map(JSONValue.string) ?? .null,
      "timezone": .string(job.timezone),
      "enabled": .bool(job.enabled),
      "kind": .string(job.kind.rawValue),
      "command": .string(job.command),
      "args": .array(job.args.map(JSONValue.string)),
      "summary": .string(summary),
      "timeout_seconds": .number(job.timeoutSeconds),
      "max_retries": .integer(Int64(job.maxRetries)),
      "retry_backoff_seconds": .number(job.retryBackoffSeconds),
      "tenant": job.tenant.map(JSONValue.string) ?? .null,
      "description": .string(description),
      "sla": slaJSONs.first ?? .null,
      "slas": .array(slaJSONs),
      "runs": .array(orderedRuns.map(encodeValue)),
      "stats": encodeValue(stats),
      "upstream": .array(job.dependsOn.map(JSONValue.string)),
      "downstream": .array(downstream.map(JSONValue.string)),
      "related_assets": .array(relatedAssets.map(encodeValue)),
    ])
  }

  private static func extractError(from run: JobRunRecord) -> String? {
    let candidate = [run.errorDetail, run.stderrTail, run.summary]
      .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .first { !$0.isEmpty }
    guard let candidate else { return nil }
    return candidate.count > 500 ? String(candidate.prefix(499)) + "…" : candidate
  }

  private static func percentile(_ sorted: [Double], p: Double) -> Double? {
    guard !sorted.isEmpty else { return nil }
    if sorted.count == 1 { return (sorted[0] * 100).rounded() / 100 }
    let idx = max(0, min(1, p)) * Double(sorted.count - 1)
    let lo = Int(floor(idx))
    let hi = Int(ceil(idx))
    let raw: Double
    if lo == hi {
      raw = sorted[lo]
    } else {
      raw = sorted[lo] + (sorted[hi] - sorted[lo]) * (idx - Double(lo))
    }
    return (raw * 100).rounded() / 100
  }
}
