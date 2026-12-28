import CryptoKit
import Foundation
import os

/// Aggregated state/dream/tier summary for memory telemetry.
public struct MemoryTelemetrySummary: Sendable, Codable, Equatable {
  public var active: Int
  public var archived: Int
  public var retracted: Int
  public var dreamSampled: Int
  public var sampleSize: Int
  public var tiersSampled: [String: Int]

  public init(
    active: Int = 0,
    archived: Int = 0,
    retracted: Int = 0,
    dreamSampled: Int = 0,
    sampleSize: Int = 0,
    tiersSampled: [String: Int] = [:]
  ) {
    self.active = active
    self.archived = archived
    self.retracted = retracted
    self.dreamSampled = dreamSampled
    self.sampleSize = sampleSize
    self.tiersSampled = tiersSampled
  }

  enum CodingKeys: String, CodingKey {
    case active, archived, retracted
    case dreamSampled = "dream_sampled"
    case sampleSize = "sample_size"
    case tiersSampled = "tiers_sampled"
  }
}

/// Facets returned by `GET /api/memory/telemetry` using only indexed Qdrant fields.
public struct MemoryTelemetryFacets: Sendable, Codable, Equatable {
  public var state: [MemoryFacetBucket]
  public var recordKind: [MemoryFacetBucket]
  public var entityKind: [MemoryFacetBucket]
  public var scope: [MemoryFacetBucket]

  public init(
    state: [MemoryFacetBucket] = [],
    recordKind: [MemoryFacetBucket] = [],
    entityKind: [MemoryFacetBucket] = [],
    scope: [MemoryFacetBucket] = []
  ) {
    self.state = state
    self.recordKind = recordKind
    self.entityKind = entityKind
    self.scope = scope
  }

  enum CodingKeys: String, CodingKey {
    case state, scope
    case recordKind = "record_kind"
    case entityKind = "entity_kind"
  }
}

/// Provider-level Qdrant/store telemetry snapshot (before merging Artesian files & access flags).
public struct MemoryStoreTelemetry: Sendable, Codable, Equatable {
  public var collections: [String]
  public var collectionCounts: [String: Int]
  public var totalPoints: Int
  public var facets: MemoryTelemetryFacets
  public var summary: MemoryTelemetrySummary

  public init(
    collections: [String] = [],
    collectionCounts: [String: Int] = [:],
    totalPoints: Int = 0,
    facets: MemoryTelemetryFacets = MemoryTelemetryFacets(),
    summary: MemoryTelemetrySummary = MemoryTelemetrySummary()
  ) {
    self.collections = collections
    self.collectionCounts = collectionCounts
    self.totalPoints = totalPoints
    self.facets = facets
    self.summary = summary
  }

  enum CodingKeys: String, CodingKey {
    case collections, facets, summary
    case collectionCounts = "collection_counts"
    case totalPoints = "total_points"
  }
}

/// Per-operation Artesian token savings breakdown.
public struct TokenSavingsOpStats: Sendable, Codable, Equatable {
  public var calls: Int
  public var returnedTotal: Int
  public var baselineTotal: Int
  public var savedTotal: Int

  public init(calls: Int = 0, returnedTotal: Int = 0, baselineTotal: Int = 0, savedTotal: Int = 0) {
    self.calls = calls
    self.returnedTotal = returnedTotal
    self.baselineTotal = baselineTotal
    self.savedTotal = savedTotal
  }

  enum CodingKeys: String, CodingKey {
    case calls
    case returnedTotal = "returned_total"
    case baselineTotal = "baseline_total"
    case savedTotal = "saved_total"
  }
}

/// Per-judge Artesian judge-cost/call breakdown.
public struct TokenSavingsJudgeStats: Sendable, Codable, Equatable {
  public var calls: Int
  public var costTotal: Double
  public var savedTotal: Int
  public var tokensTotal: Int

  public init(calls: Int = 0, costTotal: Double = 0, savedTotal: Int = 0, tokensTotal: Int = 0) {
    self.calls = calls
    self.costTotal = costTotal
    self.savedTotal = savedTotal
    self.tokensTotal = tokensTotal
  }

  enum CodingKeys: String, CodingKey {
    case calls
    case costTotal = "cost_total"
    case savedTotal = "saved_total"
    case tokensTotal = "tokens_total"
  }
}

/// Parsed snapshot of `token_savings.json`.
public struct ArtesianTokenSavings: Sendable, Codable, Equatable {
  public var available: Bool
  public var calls: Int
  public var returnedTotal: Int
  public var baselineTotal: Int
  public var savedTotal: Int
  public var savingsRatio: Double
  public var byOp: [String: TokenSavingsOpStats]
  public var bySession: [String: TokenSavingsOpStats]
  public var judgeCostTotal: Double?
  public var byJudge: [String: TokenSavingsJudgeStats]
  public var lastTs: String?

  public init(
    available: Bool = false,
    calls: Int = 0,
    returnedTotal: Int = 0,
    baselineTotal: Int = 0,
    savedTotal: Int = 0,
    savingsRatio: Double = 0,
    byOp: [String: TokenSavingsOpStats] = [:],
    bySession: [String: TokenSavingsOpStats] = [:],
    judgeCostTotal: Double? = nil,
    byJudge: [String: TokenSavingsJudgeStats] = [:],
    lastTs: String? = nil
  ) {
    self.available = available
    self.calls = calls
    self.returnedTotal = returnedTotal
    self.baselineTotal = baselineTotal
    self.savedTotal = savedTotal
    self.savingsRatio = savingsRatio
    self.byOp = byOp
    self.bySession = bySession
    self.judgeCostTotal = judgeCostTotal
    self.byJudge = byJudge
    self.lastTs = lastTs
  }

  enum CodingKeys: String, CodingKey {
    case available, calls
    case returnedTotal = "returned_total"
    case baselineTotal = "baseline_total"
    case savedTotal = "saved_total"
    case savingsRatio = "savings_ratio"
    case byOp = "by_op"
    case bySession = "by_session"
    case judgeCostTotal = "judge_cost_total"
    case byJudge = "by_judge"
    case lastTs = "last_ts"
  }
}

/// Sanitized eviction/lifecycle event from `~/.artesian/eviction.jsonl`.
public struct ArtesianEvictionEvent: Sendable, Codable, Equatable {
  public var ts: String?
  public var timestamp: String?
  public var action: String
  public var reason: String
  public var recordID: String?
  public var nodeID: String?
  public var collection: String?
  public var project: String?
  public var title: String?
  public var retrievalStrength: Double?
  public var redacted: Bool

  public init(
    ts: String? = nil,
    timestamp: String? = nil,
    action: String,
    reason: String,
    recordID: String? = nil,
    nodeID: String? = nil,
    collection: String? = nil,
    project: String? = nil,
    title: String? = nil,
    retrievalStrength: Double? = nil,
    redacted: Bool = false
  ) {
    self.ts = ts
    self.timestamp = timestamp ?? ts
    self.action = action
    self.reason = reason
    self.recordID = recordID
    self.nodeID = nodeID
    self.collection = collection
    self.project = project
    self.title = title
    self.retrievalStrength = retrievalStrength
    self.redacted = redacted
  }

  enum CodingKeys: String, CodingKey {
    case ts, timestamp, action, reason, redacted, collection, project, title
    case recordID = "record_id"
    case nodeID = "node_id"
    case retrievalStrength = "retrieval_strength"
  }
}

/// Aggregated lifecycle events summary from `~/.artesian/eviction.jsonl`.
public struct ArtesianLifecycleEvents: Sendable, Codable, Equatable {
  public var available: Bool
  public var total: Int
  public var byAction: [String: Int]
  public var byReason: [String: Int]
  public var redacted: Bool
  public var recent: [ArtesianEvictionEvent]

  public init(
    available: Bool = false,
    total: Int = 0,
    byAction: [String: Int] = [:],
    byReason: [String: Int] = [:],
    redacted: Bool = false,
    recent: [ArtesianEvictionEvent] = []
  ) {
    self.available = available
    self.total = total
    self.byAction = byAction
    self.byReason = byReason
    self.redacted = redacted
    self.recent = recent
  }

  enum CodingKeys: String, CodingKey {
    case available, total, redacted, recent
    case byAction = "by_action"
    case byReason = "by_reason"
  }
}

/// Parsed summary of a single `upkeep-state*.json` file.
public struct ArtesianUpkeepState: Sendable, Codable, Equatable {
  public var file: String
  public var status: String
  public var lastRun: String?
  public var scanned: Int
  public var candidates: Int
  public var archived: Int
  public var expired: Int
  public var evicted: Int
  public var errors: Int
  public var scope: String?

  public init(
    file: String,
    status: String = "unknown",
    lastRun: String? = nil,
    scanned: Int = 0,
    candidates: Int = 0,
    archived: Int = 0,
    expired: Int = 0,
    evicted: Int = 0,
    errors: Int = 0,
    scope: String? = nil
  ) {
    self.file = file
    self.status = status
    self.lastRun = lastRun
    self.scanned = scanned
    self.candidates = candidates
    self.archived = archived
    self.expired = expired
    self.evicted = evicted
    self.errors = errors
    self.scope = scope
  }

  enum CodingKeys: String, CodingKey {
    case file, status, scanned, candidates, archived, expired, evicted, errors, scope
    case lastRun = "last_run"
  }
}

/// Sanitized candidate/decision entry from `qualify.jsonl`.
public struct ArtesianQualifyEntry: Sendable, Codable, Equatable {
  public var ts: String?
  public var decision: String
  public var reason: String
  public var score: Double?
  public var nodeID: String?
  public var candidateSnippet: String?
  public var baselineSnippet: String?
  public var redacted: Bool

  public init(
    ts: String? = nil,
    decision: String,
    reason: String,
    score: Double? = nil,
    nodeID: String? = nil,
    candidateSnippet: String? = nil,
    baselineSnippet: String? = nil,
    redacted: Bool = false
  ) {
    self.ts = ts
    self.decision = decision
    self.reason = reason
    self.score = score
    self.nodeID = nodeID
    self.candidateSnippet = candidateSnippet
    self.baselineSnippet = baselineSnippet
    self.redacted = redacted
  }

  enum CodingKeys: String, CodingKey {
    case ts, decision, reason, score, redacted
    case nodeID = "node_id"
    case candidateSnippet = "candidate_snippet"
    case baselineSnippet = "baseline_snippet"
  }
}

/// Aggregated summary of `qualify.jsonl`.
public struct ArtesianQualifySummary: Sendable, Codable, Equatable {
  public var available: Bool
  public var total: Int
  public var byDecision: [String: Int]
  public var redacted: Bool
  public var recent: [ArtesianQualifyEntry]

  public init(
    available: Bool = false,
    total: Int = 0,
    byDecision: [String: Int] = [:],
    redacted: Bool = false,
    recent: [ArtesianQualifyEntry] = []
  ) {
    self.available = available
    self.total = total
    self.byDecision = byDecision
    self.redacted = redacted
    self.recent = recent
  }

  enum CodingKeys: String, CodingKey {
    case available, total, redacted, recent
    case byDecision = "by_decision"
  }
}

/// Parsed consolidation/dream section from `DREAMS.md`.
public struct ArtesianDreamEntry: Sendable, Codable, Equatable {
  public var heading: String
  public var summary: String
  public var proposalKind: String?
  public var redacted: Bool

  public init(
    heading: String,
    summary: String,
    proposalKind: String? = nil,
    redacted: Bool = false
  ) {
    self.heading = heading
    self.summary = summary
    self.proposalKind = proposalKind
    self.redacted = redacted
  }

  enum CodingKeys: String, CodingKey {
    case heading, summary, redacted
    case proposalKind = "proposal_kind"
  }
}

/// Aggregated summary of `DREAMS.md`.
public struct ArtesianDreamsSummary: Sendable, Codable, Equatable {
  public var available: Bool
  public var entryCount: Int
  public var redacted: Bool
  public var entries: [ArtesianDreamEntry]

  public init(
    available: Bool = false,
    entryCount: Int = 0,
    redacted: Bool = false,
    entries: [ArtesianDreamEntry] = []
  ) {
    self.available = available
    self.entryCount = entryCount
    self.redacted = redacted
    self.entries = entries
  }

  enum CodingKeys: String, CodingKey {
    case available, redacted, entries
    case entryCount = "entry_count"
  }
}

/// Per-harness trigger telemetry inside `telemetry_v2.json`.
public struct ArtesianHarnessTelemetry: Sendable, Codable, Equatable {
  public var sessionsTotal: Int
  public var sessionsTriggered: Int
  public var triggerRate: Double?
  public var readCalls: Int
  public var readCallsWithHits: Int
  public var writeCalls: Int
  public var markUsedCalls: Int
  public var skipCalls: Int
  public var rejectCalls: Int
  public var capabilityStatus: String?
  public var diagnostic: Bool?

  /// True for synthetic probe/verification harnesses so UI can hide noise by default.
  public static func isDiagnosticHarness(_ name: String) -> Bool {
    let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let exact: Set<String> = [
      "check", "probe", "qa", "telemt-ops", "verifier-e2e", "fleet-auditor",
    ]
    if exact.contains(lower) { return true }
    let prefixes = ["verify-", "qa-", "probe-", "smoke-", "test-", "e2e-"]
    return prefixes.contains { lower.hasPrefix($0) }
  }

  public init(
    sessionsTotal: Int = 0,
    sessionsTriggered: Int = 0,
    triggerRate: Double? = nil,
    readCalls: Int = 0,
    readCallsWithHits: Int = 0,
    writeCalls: Int = 0,
    markUsedCalls: Int = 0,
    skipCalls: Int = 0,
    rejectCalls: Int = 0,
    capabilityStatus: String? = nil,
    diagnostic: Bool? = nil
  ) {
    self.sessionsTotal = sessionsTotal
    self.sessionsTriggered = sessionsTriggered
    self.triggerRate = triggerRate
    self.readCalls = readCalls
    self.readCallsWithHits = readCallsWithHits
    self.writeCalls = writeCalls
    self.markUsedCalls = markUsedCalls
    self.skipCalls = skipCalls
    self.rejectCalls = rejectCalls
    self.capabilityStatus = capabilityStatus
    self.diagnostic = diagnostic
  }

  enum CodingKeys: String, CodingKey {
    case sessionsTotal = "sessions_total"
    case sessionsTriggered = "sessions_triggered"
    case triggerRate = "trigger_rate"
    case readCalls = "read_calls"
    case readCallsWithHits = "read_calls_with_hits"
    case writeCalls = "write_calls"
    case markUsedCalls = "mark_used_calls"
    case skipCalls = "skip_calls"
    case rejectCalls = "reject_calls"
    case capabilityStatus = "capability_status"
    case diagnostic
  }
}

/// Hook latency percentile snapshot inside `telemetry_v2.json`.
public struct ArtesianHookLatency: Sendable, Codable, Equatable {
  public var p50Ms: Double?
  public var p95Ms: Double?
  public var count: Int

  public init(p50Ms: Double? = nil, p95Ms: Double? = nil, count: Int = 0) {
    self.p50Ms = p50Ms
    self.p95Ms = p95Ms
    self.count = count
  }

  enum CodingKeys: String, CodingKey {
    case p50Ms = "p50_ms"
    case p95Ms = "p95_ms"
    case count
  }
}

/// Parsed snapshot of `telemetry_v2.json` (ARI-05 / TRIG-07).
public struct ArtesianTelemetryV2: Sendable, Codable, Equatable {
  public var available: Bool
  public var byHarness: [String: ArtesianHarnessTelemetry]
  public var recallToUseRatio: Double?
  public var readCallsWithHits: Int
  public var markUsedCalls: Int
  public var writeCalls: Int
  public var skipCalls: Int
  public var rejectCalls: Int
  public var tokensCorpusBaseline: Int
  public var hookLatencies: [String: ArtesianHookLatency]
  public var candidateQueueBacklog: Int?
  public var generatedAt: String?

  /// Human-friendly display rendering `"N/A"` when `recallToUseRatio` is `nil`.
  public var recallToUseDisplay: String {
    guard let ratio = recallToUseRatio, ratio.isFinite else { return "N/A" }
    return String(format: "%.1f%%", ratio * 100.0)
  }

  public init(
    available: Bool = false,
    byHarness: [String: ArtesianHarnessTelemetry] = [:],
    recallToUseRatio: Double? = nil,
    readCallsWithHits: Int = 0,
    markUsedCalls: Int = 0,
    writeCalls: Int = 0,
    skipCalls: Int = 0,
    rejectCalls: Int = 0,
    tokensCorpusBaseline: Int = 0,
    hookLatencies: [String: ArtesianHookLatency] = [:],
    candidateQueueBacklog: Int? = nil,
    generatedAt: String? = nil
  ) {
    self.available = available
    self.byHarness = byHarness
    self.recallToUseRatio = recallToUseRatio
    self.readCallsWithHits = readCallsWithHits
    self.markUsedCalls = markUsedCalls
    self.writeCalls = writeCalls
    self.skipCalls = skipCalls
    self.rejectCalls = rejectCalls
    self.tokensCorpusBaseline = tokensCorpusBaseline
    self.hookLatencies = hookLatencies
    self.candidateQueueBacklog = candidateQueueBacklog
    self.generatedAt = generatedAt
  }

  enum CodingKeys: String, CodingKey {
    case available
    case byHarness = "by_harness"
    case recallToUseRatio = "recall_to_use_ratio"
    case recallToUseDisplay = "recall_to_use_display"
    case readCallsWithHits = "read_calls_with_hits"
    case markUsedCalls = "mark_used_calls"
    case writeCalls = "write_calls"
    case skipCalls = "skip_calls"
    case rejectCalls = "reject_calls"
    case tokensCorpusBaseline = "tokens_corpus_baseline"
    case hookLatencies = "hook_latencies"
    case candidateQueueBacklog = "candidate_queue_backlog"
    case generatedAt = "generated_at"
  }

  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(available, forKey: .available)
    try c.encode(byHarness, forKey: .byHarness)
    try c.encode(recallToUseRatio, forKey: .recallToUseRatio)
    try c.encode(recallToUseDisplay, forKey: .recallToUseDisplay)
    try c.encode(readCallsWithHits, forKey: .readCallsWithHits)
    try c.encode(markUsedCalls, forKey: .markUsedCalls)
    try c.encode(writeCalls, forKey: .writeCalls)
    try c.encode(skipCalls, forKey: .skipCalls)
    try c.encode(rejectCalls, forKey: .rejectCalls)
    try c.encode(tokensCorpusBaseline, forKey: .tokensCorpusBaseline)
    try c.encode(hookLatencies, forKey: .hookLatencies)
    try c.encodeIfPresent(candidateQueueBacklog, forKey: .candidateQueueBacklog)
    try c.encodeIfPresent(generatedAt, forKey: .generatedAt)
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    available = try c.decodeIfPresent(Bool.self, forKey: .available) ?? false
    byHarness = try c.decodeIfPresent([String: ArtesianHarnessTelemetry].self, forKey: .byHarness) ?? [:]
    recallToUseRatio = try c.decodeIfPresent(Double.self, forKey: .recallToUseRatio)
    readCallsWithHits = try c.decodeIfPresent(Int.self, forKey: .readCallsWithHits) ?? 0
    markUsedCalls = try c.decodeIfPresent(Int.self, forKey: .markUsedCalls) ?? 0
    writeCalls = try c.decodeIfPresent(Int.self, forKey: .writeCalls) ?? 0
    skipCalls = try c.decodeIfPresent(Int.self, forKey: .skipCalls) ?? 0
    rejectCalls = try c.decodeIfPresent(Int.self, forKey: .rejectCalls) ?? 0
    tokensCorpusBaseline = try c.decodeIfPresent(Int.self, forKey: .tokensCorpusBaseline) ?? 0
    hookLatencies = try c.decodeIfPresent([String: ArtesianHookLatency].self, forKey: .hookLatencies) ?? [:]
    candidateQueueBacklog = try c.decodeIfPresent(Int.self, forKey: .candidateQueueBacklog)
    generatedAt = try c.decodeIfPresent(String.self, forKey: .generatedAt)
  }
}

/// Parsed snapshot of `artesian upkeep schedule status --json`.
public struct ArtesianSchedulerStatus: Sendable, Codable, Equatable {
  public var available: Bool
  public var backend: String?
  public var active: Bool
  public var label: String?
  public var interval: String?
  public var nextRun: String?
  public var lastRun: String?
  public var lastStatus: String?
  public var error: String?

  public init(
    available: Bool = false,
    backend: String? = nil,
    active: Bool = false,
    label: String? = nil,
    interval: String? = nil,
    nextRun: String? = nil,
    lastRun: String? = nil,
    lastStatus: String? = nil,
    error: String? = nil
  ) {
    self.available = available
    self.backend = backend
    self.active = active
    self.label = label
    self.interval = interval
    self.nextRun = nextRun
    self.lastRun = lastRun
    self.lastStatus = lastStatus
    self.error = error
  }

  enum CodingKeys: String, CodingKey {
    case available, backend, active, label, interval, error
    case nextRun = "next_run"
    case lastRun = "last_run"
    case lastStatus = "last_status"
  }
}

/// Reads native OS scheduler status (`launchd`/`systemd`) from `artesian upkeep schedule status --json`.
public enum ArtesianSchedulerReader {
  public static func parseStatus(data: Data) -> ArtesianSchedulerStatus {
    guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      return ArtesianSchedulerStatus(available: false, error: "Invalid scheduler JSON.")
    }
    let backend = (obj["backend"] as? String)
      ?? (obj["scheduler"] as? String)
      ?? (obj["platform"] as? String)
    let active = (obj["active"] as? Bool)
      ?? (obj["enabled"] as? Bool)
      ?? (obj["installed"] as? Bool)
      ?? (obj["loaded"] as? Bool)
      ?? false
    let label = (obj["label"] as? String) ?? (obj["unit"] as? String) ?? (obj["name"] as? String)
    let interval: String? = {
      if let s = obj["interval"] as? String, !s.isEmpty { return s }
      if let s = obj["schedule"] as? String, !s.isEmpty { return s }
      if let secs = (obj["interval_seconds"] as? NSNumber)?.intValue { return "\(secs)s" }
      return nil
    }()
    let nextRun = (obj["next_run"] as? String) ?? (obj["nextRun"] as? String) ?? (obj["next_run_at"] as? String)
    let lastReceipt = obj["last_receipt"] as? [String: Any]
    let lastRun = (obj["last_run"] as? String)
      ?? (obj["lastRun"] as? String)
      ?? (obj["last_run_at"] as? String)
      ?? (lastReceipt?["ts"] as? String)
      ?? (lastReceipt?["last_run"] as? String)
    let lastStatus = (obj["last_status"] as? String)
      ?? (obj["lastStatus"] as? String)
      ?? (obj["status"] as? String)
      ?? (lastReceipt?["status"] as? String)
    return ArtesianSchedulerStatus(
      available: true,
      backend: backend,
      active: active,
      label: label,
      interval: interval,
      nextRun: nextRun,
      lastRun: lastRun,
      lastStatus: lastStatus,
      error: (obj["error"] as? String)
    )
  }

  public static func readStatus(cliCommand: String? = nil) -> ArtesianSchedulerStatus {
    let candidates = [
      cliCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
      "/opt/homebrew/bin/artesian",
      "/usr/local/bin/artesian",
      FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/artesian").path,
    ].compactMap { $0 }.filter { !$0.isEmpty }
    guard let bin = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
      return ArtesianSchedulerStatus(available: false, error: "artesian binary not found.")
    }
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: bin)
    proc.arguments = ["upkeep", "schedule", "status", "--json"]
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardOutput = outPipe
    proc.standardError = errPipe
    do {
      try proc.run()
    } catch {
      return ArtesianSchedulerStatus(available: false, error: error.localizedDescription)
    }
    let deadline = Date().addingTimeInterval(3)
    while proc.isRunning && Date() < deadline {
      Thread.sleep(forTimeInterval: 0.05)
    }
    if proc.isRunning {
      proc.terminate()
      proc.waitUntilExit()
      return ArtesianSchedulerStatus(available: false, error: "Scheduler status timed out.")
    }
    proc.waitUntilExit()
    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    guard proc.terminationStatus == 0, !outData.isEmpty else {
      let msg = String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
      return ArtesianSchedulerStatus(
        available: false,
        error: msg.isEmpty ? "Scheduler subcommand unavailable." : String(msg.prefix(160))
      )
    }
    return parseStatus(data: outData)
  }
}

/// Full response envelope for `GET /api/memory/telemetry`.
public struct MemoryTelemetryResponse: Sendable, Codable, Equatable {
  public var available: Bool
  public var unlocked: Bool
  public var collections: [String]
  public var lockedCollections: [String]
  public var collectionCounts: [String: Int]
  public var totalPoints: Int
  public var facets: MemoryTelemetryFacets
  public var summary: MemoryTelemetrySummary
  public var tokenSavings: ArtesianTokenSavings
  public var lifecycleEvents: ArtesianLifecycleEvents
  public var upkeepStates: [ArtesianUpkeepState]
  public var qualify: ArtesianQualifySummary
  public var dreams: ArtesianDreamsSummary
  public var telemetryV2: ArtesianTelemetryV2
  public var scheduler: ArtesianSchedulerStatus?
  public var statsDir: String?
  public var generatedAt: String

  public init(
    available: Bool,
    unlocked: Bool,
    collections: [String],
    lockedCollections: [String],
    collectionCounts: [String: Int],
    totalPoints: Int,
    facets: MemoryTelemetryFacets,
    summary: MemoryTelemetrySummary,
    tokenSavings: ArtesianTokenSavings,
    lifecycleEvents: ArtesianLifecycleEvents,
    upkeepStates: [ArtesianUpkeepState] = [],
    qualify: ArtesianQualifySummary = ArtesianQualifySummary(),
    dreams: ArtesianDreamsSummary = ArtesianDreamsSummary(),
    telemetryV2: ArtesianTelemetryV2 = ArtesianTelemetryV2(),
    scheduler: ArtesianSchedulerStatus? = nil,
    statsDir: String? = nil,
    generatedAt: String
  ) {
    self.available = available
    self.unlocked = unlocked
    self.collections = collections
    self.lockedCollections = lockedCollections
    self.collectionCounts = collectionCounts
    self.totalPoints = totalPoints
    self.facets = facets
    self.summary = summary
    self.tokenSavings = tokenSavings
    self.lifecycleEvents = lifecycleEvents
    self.upkeepStates = upkeepStates
    self.qualify = qualify
    self.dreams = dreams
    self.telemetryV2 = telemetryV2
    self.scheduler = scheduler
    self.statsDir = statsDir
    self.generatedAt = generatedAt
  }

  enum CodingKeys: String, CodingKey {
    case available, unlocked, collections, facets, summary, qualify, dreams, scheduler
    case lockedCollections = "lockedCollections"
    case collectionCounts = "collection_counts"
    case totalPoints = "total_points"
    case tokenSavings = "token_savings"
    case lifecycleEvents = "lifecycle_events"
    case upkeepStates = "upkeep_states"
    case telemetryV2 = "telemetry_v2"
    case statsDir = "stats_dir"
    case generatedAt = "generated_at"
  }
}

/// Compact SSE change fingerprint emitted on `event: memory_update`.
public struct MemoryStreamEvent: Sendable, Codable, Equatable {
  public var fingerprint: String
  public var collections: [String: Int]
  public var telemetryMtime: Int?
  public var ts: String

  public init(
    fingerprint: String,
    collections: [String: Int],
    telemetryMtime: Int?,
    ts: String
  ) {
    self.fingerprint = fingerprint
    self.collections = collections
    self.telemetryMtime = telemetryMtime
    self.ts = ts
  }

  enum CodingKeys: String, CodingKey {
    case fingerprint, collections, ts
    case telemetryMtime = "telemetry_mtime"
  }
}

/// Computes deterministic SSE fingerprints and detects state changes.
public enum MemoryStreamFingerprint {
  public static func compute(
    collections: [String: Int],
    tokenSavingsMtime: Int?,
    tokenSavingsSize: Int?,
    evictionMtime: Int?,
    evictionSize: Int?
  ) -> String {
    var parts: [String] = []
    for key in collections.keys.sorted() {
      parts.append("\(key)=\(collections[key] ?? 0)")
    }
    parts.append("ts_m=\(tokenSavingsMtime.map(String.init) ?? "-")")
    parts.append("ts_s=\(tokenSavingsSize.map(String.init) ?? "-")")
    parts.append("ev_m=\(evictionMtime.map(String.init) ?? "-")")
    parts.append("ev_s=\(evictionSize.map(String.init) ?? "-")")
    let raw = parts.joined(separator: "|")
    let digest = SHA256.hash(data: Data(raw.utf8))
    return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
  }

  public static func hasChanged(previous: String?, current: String) -> Bool {
    guard let previous else { return true }
    return previous != current
  }
}

/// Reads and sanitizes Artesian telemetry files under `$ARTESIAN_STATS_DIR`,
/// `$XDG_STATE_HOME/artesian`, or `~/.artesian/`.
public enum ArtesianTelemetryReader {
  public static func resolveDirectory(
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) -> URL {
    if let statsDir = environment["ARTESIAN_STATS_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
      !statsDir.isEmpty
    {
      return URL(fileURLWithPath: (statsDir as NSString).expandingTildeInPath, isDirectory: true)
    }
    if let xdg = environment["XDG_STATE_HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines),
      !xdg.isEmpty
    {
      let base = URL(fileURLWithPath: (xdg as NSString).expandingTildeInPath, isDirectory: true)
      return base.appendingPathComponent("artesian", isDirectory: true)
    }
    let home = FileManager.default.homeDirectoryForCurrentUser
    let xdgDefault = home.appendingPathComponent(".local/state/artesian", isDirectory: true)
    let legacy = home.appendingPathComponent(".artesian", isDirectory: true)
    let fm = FileManager.default
    if fm.fileExists(atPath: xdgDefault.appendingPathComponent("telemetry_v2.json").path)
      || fm.fileExists(atPath: xdgDefault.appendingPathComponent("token_savings.json").path)
    {
      return xdgDefault
    }
    if fm.fileExists(atPath: legacy.path) {
      return legacy
    }
    return xdgDefault
  }

  /// Unified receipt directories checked in priority order when using the default directory.
  public static func unifiedDirectories(
    primary: URL = defaultDirectory
  ) -> [URL] {
    var dirs = [primary]
    if primary.standardizedFileURL == defaultDirectory.standardizedFileURL {
      let home = FileManager.default.homeDirectoryForCurrentUser
      dirs.append(home.appendingPathComponent(".local/state/artesian", isDirectory: true))
      dirs.append(home.appendingPathComponent(".cache/artesian", isDirectory: true))
      dirs.append(home.appendingPathComponent(".artesian", isDirectory: true))
    }
    var seen = Set<String>()
    return dirs.filter { seen.insert($0.standardizedFileURL.path).inserted }
  }

  public static var defaultDirectory: URL {
    resolveDirectory()
  }

  public struct FileMetadata: Sendable, Equatable {
    public let tokenSavingsMtime: Int?
    public let tokenSavingsSize: Int?
    public let evictionMtime: Int?
    public let evictionSize: Int?
    public let telemetryV2Mtime: Int?
    public let telemetryV2Size: Int?
    public let qualifyMtime: Int?
    public let qualifySize: Int?

    public init(
      tokenSavingsMtime: Int?,
      tokenSavingsSize: Int?,
      evictionMtime: Int?,
      evictionSize: Int?,
      telemetryV2Mtime: Int? = nil,
      telemetryV2Size: Int? = nil,
      qualifyMtime: Int? = nil,
      qualifySize: Int? = nil
    ) {
      self.tokenSavingsMtime = tokenSavingsMtime
      self.tokenSavingsSize = tokenSavingsSize
      self.evictionMtime = evictionMtime
      self.evictionSize = evictionSize
      self.telemetryV2Mtime = telemetryV2Mtime
      self.telemetryV2Size = telemetryV2Size
      self.qualifyMtime = qualifyMtime
      self.qualifySize = qualifySize
    }

    public var latestMtime: Int? {
      [tokenSavingsMtime, evictionMtime, telemetryV2Mtime, qualifyMtime].compactMap { $0 }.max()
    }
  }

  public static func fileMetadata(in directory: URL = defaultDirectory) -> FileMetadata {
    func statFile(_ name: String) -> (mtime: Int?, size: Int?) {
      let url = directory.appendingPathComponent(name)
      guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else {
        return (nil, nil)
      }
      let mtime = (attrs[.modificationDate] as? Date).map { Int($0.timeIntervalSince1970) }
      let size = (attrs[.size] as? NSNumber)?.intValue
      return (mtime, size)
    }
    let ts = statFile("token_savings.json")
    let ev = statFile("eviction.jsonl")
    let tv2 = statFile("telemetry_v2.json")
    let qual = statFile("qualify.jsonl")
    return FileMetadata(
      tokenSavingsMtime: ts.mtime,
      tokenSavingsSize: ts.size,
      evictionMtime: ev.mtime,
      evictionSize: ev.size,
      telemetryV2Mtime: tv2.mtime,
      telemetryV2Size: tv2.size,
      qualifyMtime: qual.mtime,
      qualifySize: qual.size
    )
  }

  private static let fileCache = OSAllocatedUnfairLock<[String: CachedFileEntry]>(initialState: [:])

  private struct CachedFileEntry: Sendable {
    let mtime: Int
    let size: Int
    let data: Data
  }

  private static func readCachedData(at url: URL, maxBytes: Int) -> Data? {
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
      let size = (attrs[.size] as? NSNumber)?.intValue,
      size <= maxBytes
    else { return nil }
    let mtime = (attrs[.modificationDate] as? Date).map { Int($0.timeIntervalSince1970 * 1000) } ?? 0
    let key = url.path
    if let hit = fileCache.withLock({ $0[key] }), hit.mtime == mtime && hit.size == size {
      return hit.data
    }
    guard let data = try? Data(contentsOf: url) else { return nil }
    fileCache.withLock { dict in
      if dict.count > 32 { dict.removeAll() }
      dict[key] = CachedFileEntry(mtime: mtime, size: size, data: data)
    }
    return data
  }

  public static func readTokenSavings(in directory: URL = defaultDirectory) -> ArtesianTokenSavings {
    let url = directory.appendingPathComponent("token_savings.json")
    guard let data = readCachedData(at: url, maxBytes: 4 * 1024 * 1024) else {
      return ArtesianTokenSavings(available: false)
    }
    return parseTokenSavings(data: data)
  }

  public static func parseTokenSavings(data: Data) -> ArtesianTokenSavings {
    guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      return ArtesianTokenSavings(available: false)
    }
    let calls = intValue(obj["calls"])
    let returned = intValue(obj["returned_total"])
    let baseline = intValue(obj["baseline_total"])
    let saved = intValue(obj["saved_total"])
    let ratio = baseline > 0 ? ((Double(saved) / Double(baseline)) * 1_000_000).rounded() / 1_000_000 : 0
    func parseOpMap(_ raw: Any?) -> [String: TokenSavingsOpStats] {
      guard let dict = raw as? [String: Any] else { return [:] }
      var out: [String: TokenSavingsOpStats] = [:]
      for (k, rawStats) in dict {
        if let statDict = rawStats as? [String: Any] {
          out[k] = TokenSavingsOpStats(
            calls: intValue(statDict["calls"]),
            returnedTotal: intValue(statDict["returned_total"] ?? statDict["returned"]),
            baselineTotal: intValue(statDict["baseline_total"] ?? statDict["baseline"]),
            savedTotal: intValue(statDict["saved_total"] ?? statDict["saved"])
          )
        } else {
          out[k] = TokenSavingsOpStats(calls: intValue(rawStats))
        }
      }
      return out
    }
    let byOp = parseOpMap(obj["by_op"])
    let bySession = parseOpMap(obj["by_session"])
    let judgeCostTotal = obj["judge_cost_total"] != nil ? doubleValue(obj["judge_cost_total"]) : nil
    var byJudge: [String: TokenSavingsJudgeStats] = [:]
    if let rawJudges = obj["by_judge"] as? [String: Any] {
      for (judgeName, rawStats) in rawJudges {
        if let jd = rawStats as? [String: Any] {
          byJudge[judgeName] = TokenSavingsJudgeStats(
            calls: intValue(jd["calls"]),
            costTotal: doubleValue(jd["cost_total"] ?? jd["cost"]) ?? 0,
            savedTotal: intValue(jd["saved_total"] ?? jd["saved"]),
            tokensTotal: intValue(jd["tokens_total"] ?? jd["tokens"])
          )
        }
      }
    }
    let lastTs = (obj["last_ts"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    return ArtesianTokenSavings(
      available: true,
      calls: calls,
      returnedTotal: returned,
      baselineTotal: baseline,
      savedTotal: saved,
      savingsRatio: ratio,
      byOp: byOp,
      bySession: bySession,
      judgeCostTotal: judgeCostTotal,
      byJudge: byJudge,
      lastTs: lastTs
    )
  }

  public static func readUpkeepStates(in directory: URL = defaultDirectory) -> [ArtesianUpkeepState] {
    let directories = unifiedDirectories(primary: directory)
    var seen = Set<String>()
    var states: [ArtesianUpkeepState] = []
    for dir in directories {
      guard let entries = try? FileManager.default.contentsOfDirectory(
        at: dir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]
      ) else { continue }
      let matches = entries
        .filter { $0.lastPathComponent.hasPrefix("upkeep-state") && $0.pathExtension == "json" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
      for url in matches where seen.insert(url.lastPathComponent).inserted {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          size <= 1024 * 1024,
          let data = try? Data(contentsOf: url),
          let state = parseUpkeepState(data: data, file: url.lastPathComponent)
        else { continue }
        states.append(state)
      }
    }
    return states.sorted { $0.file < $1.file }
  }

  public static func parseUpkeepState(data: Data, file: String) -> ArtesianUpkeepState? {
    guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      return nil
    }
    let status = sanitizeLabel(
      (obj["status"] as? String) ?? (obj["state"] as? String),
      fallback: "ok",
      maxLength: 32
    )
    let lastRun = ((obj["last_run"] as? String) ?? (obj["last_run_at"] as? String) ?? (obj["ts"] as? String))
      .flatMap { $0.isEmpty ? nil : String($0.prefix(40)) }
    let scope = (obj["scope"] as? String ?? obj["collection"] as? String)
      .flatMap { $0.isEmpty ? nil : sanitizeTextField($0, fallback: "", maxLength: 64) }
    return ArtesianUpkeepState(
      file: file,
      status: status,
      lastRun: lastRun,
      scanned: intValue(obj["scanned"] ?? obj["scanned_count"]),
      candidates: intValue(obj["candidates"] ?? obj["candidate_count"]),
      archived: intValue(obj["archived"] ?? obj["archived_count"]),
      expired: intValue(obj["expired"] ?? obj["expired_count"]),
      evicted: intValue(obj["evicted"] ?? obj["evicted_count"]),
      errors: intValue(obj["errors"] ?? obj["error_count"]),
      scope: scope?.isEmpty == true ? nil : scope
    )
  }

  private static func telemetryFiles(
    named fileName: String,
    in directory: URL,
    includeDreamSubdirs: Bool
  ) -> [URL] {
    var candidates: [URL] = []
    var seenPaths = Set<String>()
    func add(_ url: URL) {
      let std = url.standardizedFileURL.path
      if FileManager.default.isReadableFile(atPath: std), seenPaths.insert(std).inserted {
        candidates.append(url)
      }
    }
    for dir in unifiedDirectories(primary: directory) {
      add(dir.appendingPathComponent(fileName))
      if includeDreamSubdirs {
        let dreamsRoot = dir.appendingPathComponent("dreams", isDirectory: true)
        if let subdirs = try? FileManager.default.contentsOfDirectory(
          at: dreamsRoot,
          includingPropertiesForKeys: [.isDirectoryKey],
          options: [.skipsHiddenFiles]
        ) {
          let sorted = subdirs.sorted { $0.lastPathComponent > $1.lastPathComponent }
          for sub in sorted {
            add(sub.appendingPathComponent(fileName))
          }
        }
      }
    }
    return candidates
  }

  public static func readQualifySummary(
    in directory: URL = defaultDirectory,
    redactPrivateDetails: Bool = false,
    recentLimit: Int = 30
  ) -> ArtesianQualifySummary {
    let urls = telemetryFiles(named: "qualify.jsonl", in: directory, includeDreamSubdirs: true)
    guard !urls.isEmpty else {
      return ArtesianQualifySummary(available: false, redacted: redactPrivateDetails)
    }
    var combinedLines = Data()
    var seenLines = Set<String>()
    for url in urls {
      guard let data = readCachedData(at: url, maxBytes: 8 * 1024 * 1024) else { continue }
      let text = String(decoding: data, as: UTF8.self)
      for rawLine in text.split(whereSeparator: \.isNewline) {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, seenLines.insert(line).inserted else { continue }
        combinedLines.append(contentsOf: line.utf8)
        combinedLines.append(0x0A)
      }
    }
    guard !combinedLines.isEmpty else {
      return ArtesianQualifySummary(available: false, redacted: redactPrivateDetails)
    }
    return parseQualifySummary(data: combinedLines, redactPrivateDetails: redactPrivateDetails, recentLimit: recentLimit)
  }

  public static func parseQualifySummary(
    data: Data,
    redactPrivateDetails: Bool = false,
    recentLimit: Int = 30
  ) -> ArtesianQualifySummary {
    let text = String(decoding: data, as: UTF8.self)
    var total = 0
    var byDecision: [String: Int] = [:]
    var parsed: [ArtesianQualifyEntry] = []

    for rawLine in text.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !line.isEmpty,
        let lineData = line.data(using: .utf8),
        let obj = (try? JSONSerialization.jsonObject(with: lineData)) as? [String: Any]
      else { continue }
      total += 1
      let decision = sanitizeLabel(
        (obj["decision"] as? String) ?? (obj["action"] as? String) ?? (obj["verdict"] as? String),
        fallback: "pending",
        maxLength: 32
      )
      byDecision[decision, default: 0] += 1
      let reason = redactPrivateDetails
        ? sanitizeLockedReason((obj["reason"] as? String) ?? "")
        : sanitizeTextField((obj["reason"] as? String) ?? "", fallback: "unspecified", maxLength: 140)
      let ts = ((obj["ts"] as? String) ?? (obj["timestamp"] as? String)).flatMap {
        $0.isEmpty ? nil : String($0.prefix(40))
      }
      let score = doubleValue(obj["score"] ?? obj["dream_score"])
      let nodeID = redactPrivateDetails ? nil : sanitizeIdentifier(obj["node_id"] as? String, maxLength: 24)
      let cand = redactPrivateDetails
        ? nil
        : ((obj["candidate"] as? String) ?? (obj["proposed"] as? String) ?? (obj["content"] as? String))
          .flatMap { cleanSnippet($0, maxLength: 220) }
      let base = redactPrivateDetails
        ? nil
        : ((obj["baseline"] as? String) ?? (obj["existing"] as? String))
          .flatMap { cleanSnippet($0, maxLength: 220) }
      parsed.append(ArtesianQualifyEntry(
        ts: ts,
        decision: decision,
        reason: reason,
        score: score,
        nodeID: nodeID,
        candidateSnippet: cand,
        baselineSnippet: base,
        redacted: redactPrivateDetails
      ))
    }
    let limit = max(1, min(recentLimit, 100))
    return ArtesianQualifySummary(
      available: true,
      total: total,
      byDecision: byDecision,
      redacted: redactPrivateDetails,
      recent: Array(parsed.suffix(limit).reversed())
    )
  }

  public static func readDreamsSummary(
    in directory: URL = defaultDirectory,
    redactPrivateDetails: Bool = false,
    limit: Int = 20
  ) -> ArtesianDreamsSummary {
    let urls = telemetryFiles(named: "DREAMS.md", in: directory, includeDreamSubdirs: true)
    guard !urls.isEmpty else {
      return ArtesianDreamsSummary(available: false, redacted: redactPrivateDetails)
    }
    var mergedEntries: [ArtesianDreamEntry] = []
    var seenHeadings = Set<String>()
    var totalCount = 0
    for url in urls {
      guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
        let size = (attrs[.size] as? NSNumber)?.intValue,
        size <= 512 * 1024,
        let data = try? Data(contentsOf: url)
      else { continue }
      let parsed = parseDreamsMarkdown(data: data, redactPrivateDetails: redactPrivateDetails, limit: limit)
      guard parsed.available else { continue }
      for entry in parsed.entries {
        let key = "\(entry.heading)|\(entry.summary.prefix(64))"
        if seenHeadings.insert(key).inserted {
          totalCount += 1
          if mergedEntries.count < max(1, min(limit, 50)) {
            mergedEntries.append(entry)
          }
        }
      }
    }
    return ArtesianDreamsSummary(
      available: !mergedEntries.isEmpty || totalCount > 0,
      entryCount: totalCount,
      redacted: redactPrivateDetails,
      entries: mergedEntries
    )
  }

  public static func parseDreamsMarkdown(
    data: Data,
    redactPrivateDetails: Bool = false,
    limit: Int = 20
  ) -> ArtesianDreamsSummary {
    let text = String(decoding: data, as: UTF8.self)
    var sections: [(heading: String, lines: [String])] = []
    var currentHeading: String?
    var currentLines: [String] = []
    for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let line = String(rawLine)
      if line.hasPrefix("## ") || line.hasPrefix("### ") {
        if let h = currentHeading {
          sections.append((heading: h, lines: currentLines))
        }
        currentHeading = line.drop(while: { $0 == "#" || $0 == " " }).trimmingCharacters(in: .whitespaces)
        currentLines = []
      } else if currentHeading != nil {
        currentLines.append(line)
      }
    }
    if let h = currentHeading {
      sections.append((heading: h, lines: currentLines))
    }
    let capped = sections.prefix(max(1, min(limit, 50)))
    let entries: [ArtesianDreamEntry] = capped.map { sec in
      let lowerH = sec.heading.lowercased()
      let kind: String?
      if lowerH.contains("merge") { kind = "merge" }
      else if lowerH.contains("supersed") { kind = "supersede" }
      else if lowerH.contains("synth") { kind = "synthesize" }
      else if lowerH.contains("promot") { kind = "promote" }
      else { kind = nil }
      if redactPrivateDetails {
        return ArtesianDreamEntry(
          heading: "Redacted dream entry",
          summary: "Unlock private session to view dream details.",
          proposalKind: kind,
          redacted: true
        )
      }
      let body = sec.lines.joined(separator: " ")
      return ArtesianDreamEntry(
        heading: cleanSnippet(sec.heading, maxLength: 100) ?? "Dream entry",
        summary: cleanSnippet(body, maxLength: 240) ?? "",
        proposalKind: kind,
        redacted: false
      )
    }
    return ArtesianDreamsSummary(
      available: true,
      entryCount: sections.count,
      redacted: redactPrivateDetails,
      entries: entries
    )
  }

  public static func readTelemetryV2(in directory: URL = defaultDirectory) -> ArtesianTelemetryV2 {
    let url = directory.appendingPathComponent("telemetry_v2.json")
    guard let data = readCachedData(at: url, maxBytes: 4 * 1024 * 1024) else {
      return ArtesianTelemetryV2(available: false)
    }
    return parseTelemetryV2(data: data)
  }

  public static func parseTelemetryV2(data: Data) -> ArtesianTelemetryV2 {
    guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      return ArtesianTelemetryV2(available: false)
    }
    var byHarness: [String: ArtesianHarnessTelemetry] = [:]
    if let rawH = obj["by_harness"] as? [String: Any] {
      for (name, val) in rawH {
        guard let hd = val as? [String: Any] else { continue }
        let total = intValue(hd["sessions_total"])
        let triggered = intValue(hd["sessions_triggered"])
        let explicitRate = (hd["trigger_rate"] is NSNull) ? nil : doubleValue(hd["trigger_rate"])
        let rate = explicitRate ?? (total > 0 ? Double(triggered) / Double(total) : nil)
        byHarness[name] = ArtesianHarnessTelemetry(
          sessionsTotal: total,
          sessionsTriggered: triggered,
          triggerRate: rate,
          readCalls: intValue(hd["read_calls"]),
          readCallsWithHits: intValue(hd["read_calls_with_hits"]),
          writeCalls: intValue(hd["write_calls"]),
          markUsedCalls: intValue(hd["mark_used_calls"]),
          skipCalls: intValue(hd["skip_calls"] ?? hd["hook_skipped"]),
          rejectCalls: intValue(hd["reject_calls"] ?? hd["write_rejected_qualify"]),
          capabilityStatus: (hd["capability_status"] as? String).flatMap { $0.isEmpty ? nil : $0 },
          diagnostic: ArtesianHarnessTelemetry.isDiagnosticHarness(name) ? true : nil
        )
      }
    }
    var hookLatencies: [String: ArtesianHookLatency] = [:]
    if let rawLat = obj["hook_latencies"] as? [String: Any] {
      for (hook, val) in rawLat {
        guard let ld = val as? [String: Any] else { continue }
        hookLatencies[hook] = ArtesianHookLatency(
          p50Ms: (ld["p50_ms"] is NSNull) ? nil : doubleValue(ld["p50_ms"]),
          p95Ms: (ld["p95_ms"] is NSNull) ? nil : doubleValue(ld["p95_ms"]),
          count: intValue(ld["count"])
        )
      }
    } else if obj["hook_latency_ms_p50"] != nil || obj["hook_latency_ms_p95"] != nil {
      let p50 = (obj["hook_latency_ms_p50"] is NSNull) ? nil : doubleValue(obj["hook_latency_ms_p50"])
      let p95 = (obj["hook_latency_ms_p95"] is NSNull) ? nil : doubleValue(obj["hook_latency_ms_p95"])
      if p50 != nil || p95 != nil {
        hookLatencies["all"] = ArtesianHookLatency(
          p50Ms: p50,
          p95Ms: p95,
          count: intValue(obj["hook_invocations"])
        )
      }
    }
    let ratio: Double?
    if obj["recall_to_use_ratio"] == nil || obj["recall_to_use_ratio"] is NSNull {
      ratio = nil
    } else {
      ratio = doubleValue(obj["recall_to_use_ratio"])
    }
    let backlog: Int? = (obj["candidate_queue_backlog"] == nil || obj["candidate_queue_backlog"] is NSNull)
      ? nil
      : intValue(obj["candidate_queue_backlog"])
    let genAt = ((obj["generated_at"] as? String) ?? (obj["last_ts"] as? String))
      .flatMap { $0.isEmpty ? nil : $0 }
    return ArtesianTelemetryV2(
      available: true,
      byHarness: byHarness,
      recallToUseRatio: ratio,
      readCallsWithHits: intValue(obj["read_calls_with_hits"]),
      markUsedCalls: intValue(obj["mark_used_calls"]),
      writeCalls: intValue(obj["write_calls"]),
      skipCalls: intValue(obj["skip_calls"] ?? obj["hook_skipped"]),
      rejectCalls: intValue(obj["reject_calls"] ?? obj["write_rejected_qualify"]),
      tokensCorpusBaseline: intValue(obj["tokens_corpus_baseline"]),
      hookLatencies: hookLatencies,
      candidateQueueBacklog: backlog,
      generatedAt: genAt
    )
  }

  public static func readLifecycleEvents(
    in directory: URL = defaultDirectory,
    redactPrivateDetails: Bool = false,
    recentLimit: Int = 25
  ) -> ArtesianLifecycleEvents {
    let url = directory.appendingPathComponent("eviction.jsonl")
    guard let data = readCachedData(at: url, maxBytes: 8 * 1024 * 1024) else {
      return ArtesianLifecycleEvents(available: false, redacted: redactPrivateDetails)
    }
    return parseLifecycleEvents(
      data: data,
      redactPrivateDetails: redactPrivateDetails,
      recentLimit: recentLimit
    )
  }

  public static func parseLifecycleEvents(
    data: Data,
    redactPrivateDetails: Bool = false,
    recentLimit: Int = 25
  ) -> ArtesianLifecycleEvents {
    let text = String(decoding: data, as: UTF8.self)
    var total = 0
    var byAction: [String: Int] = [:]
    var byReason: [String: Int] = [:]
    var parsed: [ArtesianEvictionEvent] = []

    for rawLine in text.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !line.isEmpty,
        let lineData = line.data(using: .utf8),
        let obj = (try? JSONSerialization.jsonObject(with: lineData)) as? [String: Any]
      else { continue }
      total += 1

      let action = sanitizeLabel(obj["action"] as? String, fallback: "unknown", maxLength: 32)
      let rawReason = (obj["reason"] as? String) ?? ""
      let reason: String
      if redactPrivateDetails {
        reason = sanitizeLockedReason(rawReason)
      } else {
        reason = sanitizeTextField(rawReason, fallback: "unspecified", maxLength: 96)
      }
      byAction[action, default: 0] += 1
      byReason[reason, default: 0] += 1

      let ts = (obj["ts"] as? String ?? obj["timestamp"] as? String).flatMap {
        $0.isEmpty ? nil : String($0.prefix(40))
      }
      let strength = doubleValue(obj["retrieval_strength"])
      let recordID: String?
      let nodeID: String?
      let collection: String?
      let project: String?
      let title: String?
      if redactPrivateDetails {
        recordID = nil
        nodeID = nil
        collection = nil
        project = nil
        title = nil
      } else {
        recordID = sanitizeIdentifier(obj["record_id"] as? String, maxLength: 64)
        nodeID = sanitizeIdentifier(obj["node_id"] as? String, maxLength: 64)
        let rawCol = sanitizeLabel(obj["collection"] as? String, fallback: "", maxLength: 64)
        collection = rawCol.isEmpty ? nil : rawCol
        let rawProj = sanitizeLabel(obj["project"] as? String ?? obj["namespace"] as? String, fallback: "", maxLength: 96)
        project = rawProj.isEmpty ? nil : rawProj
        title = (obj["title"] as? String).flatMap { Self.cleanSnippet($0, maxLength: 120) }
      }
      parsed.append(ArtesianEvictionEvent(
        ts: ts,
        timestamp: ts,
        action: action,
        reason: reason,
        recordID: recordID,
        nodeID: nodeID,
        collection: collection,
        project: project,
        title: title,
        retrievalStrength: strength,
        redacted: redactPrivateDetails
      ))
    }

    let limit = max(1, min(recentLimit, 100))
    let recent = Array(parsed.suffix(limit).reversed())
    return ArtesianLifecycleEvents(
      available: true,
      total: total,
      byAction: byAction,
      byReason: byReason,
      redacted: redactPrivateDetails,
      recent: recent
    )
  }

  /// Cleans arbitrary text into a compact single-line preview capped at `maxLength` characters.
  public static func cleanSnippet(_ raw: String, maxLength: Int = 180) -> String? {
    let collapsed = raw
      .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !collapsed.isEmpty else { return nil }
    let redacted = redactSecrets(collapsed)
    guard redacted.count > maxLength else { return redacted }
    return String(redacted.prefix(max(1, maxLength - 1))).trimmingCharacters(in: .whitespaces) + "…"
  }

  /// Redacts secret-like tokens and bearer credentials from log/reason strings.
  public static func redactSecrets(_ input: String) -> String {
    var out = input
    let patterns = [
      #"(?i)(bearer\s+)[A-Za-z0-9._\-+/=]{8,}"#,
      #"(?i)(api[_-]?key|token|secret|password)\s*[:=]\s*[^\s,;\"']+"#,
      #"\bsk-[A-Za-z0-9_\-]{16,}\b"#,
      #"\b[A-Fa-f0-9]{32,}\b"#,
      #"\b[A-Za-z0-9+/]{36,}={0,2}\b"#,
      #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#,
    ]
    for pattern in patterns {
      if let regex = try? NSRegularExpression(pattern: pattern) {
        let range = NSRange(out.startIndex..., in: out)
        if pattern.hasPrefix("(?i)(bearer") {
          out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "$1[redacted]")
        } else if pattern.contains("password") {
          out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "$1=[redacted]")
        } else {
          out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: "[redacted]")
        }
      }
    }
    return out
  }

  private static func sanitizeLabel(_ raw: String?, fallback: String, maxLength: Int) -> String {
    guard let raw else { return fallback }
    let cleaned = raw
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    guard !cleaned.isEmpty else { return fallback }
    return String(cleaned.prefix(maxLength))
  }

  private static func sanitizeTextField(_ raw: String, fallback: String, maxLength: Int) -> String {
    let collapsed = raw
      .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !collapsed.isEmpty else { return fallback }
    let redacted = redactSecrets(collapsed)
    return redacted.count > maxLength ? String(redacted.prefix(maxLength - 1)) + "…" : redacted
  }

  private static func sanitizeLockedReason(_ raw: String) -> String {
    let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !lower.isEmpty else { return "unspecified" }
    let safeCategories: [(match: String, label: String)] = [
      ("unit test", "unit test cleanup"),
      ("ttl", "ttl expired"),
      ("expir", "expired"),
      ("decay", "strength decay"),
      ("evict", "evicted"),
      ("supersede", "superseded"),
      ("retract", "retracted"),
      ("archive", "archived"),
      ("capacity", "capacity limit"),
      ("quota", "quota limit"),
      ("cleanup", "cleanup"),
    ]
    for cat in safeCategories where lower.contains(cat.match) {
      return cat.label
    }
    return "redacted"
  }

  private static func sanitizeIdentifier(_ raw: String?, maxLength: Int) -> String? {
    guard let raw else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if trimmed.count <= 12 { return trimmed }
    return String(trimmed.prefix(min(12, maxLength))) + "…"
  }

  private static func intValue(_ raw: Any?) -> Int {
    switch raw {
    case let i as Int: i
    case let n as NSNumber: n.intValue
    case let s as String: Int(s) ?? 0
    default: 0
    }
  }

  private static func doubleValue(_ raw: Any?) -> Double? {
    switch raw {
    case let d as Double: d
    case let n as NSNumber: n.doubleValue
    case let s as String: Double(s)
    default: nil
    }
  }
}
