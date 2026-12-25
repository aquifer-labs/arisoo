import CryptoKit
import Foundation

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

/// Parsed snapshot of `~/.artesian/token_savings.json`.
public struct ArtesianTokenSavings: Sendable, Codable, Equatable {
  public var available: Bool
  public var calls: Int
  public var returnedTotal: Int
  public var baselineTotal: Int
  public var savedTotal: Int
  public var savingsRatio: Double
  public var byOp: [String: TokenSavingsOpStats]
  public var lastTs: String?

  public init(
    available: Bool = false,
    calls: Int = 0,
    returnedTotal: Int = 0,
    baselineTotal: Int = 0,
    savedTotal: Int = 0,
    savingsRatio: Double = 0,
    byOp: [String: TokenSavingsOpStats] = [:],
    lastTs: String? = nil
  ) {
    self.available = available
    self.calls = calls
    self.returnedTotal = returnedTotal
    self.baselineTotal = baselineTotal
    self.savedTotal = savedTotal
    self.savingsRatio = savingsRatio
    self.byOp = byOp
    self.lastTs = lastTs
  }

  enum CodingKeys: String, CodingKey {
    case available, calls
    case returnedTotal = "returned_total"
    case baselineTotal = "baseline_total"
    case savedTotal = "saved_total"
    case savingsRatio = "savings_ratio"
    case byOp = "by_op"
    case lastTs = "last_ts"
  }
}

/// Sanitized eviction/lifecycle event from `~/.artesian/eviction.jsonl`.
public struct ArtesianEvictionEvent: Sendable, Codable, Equatable {
  public var ts: String?
  public var action: String
  public var reason: String
  public var recordID: String?
  public var nodeID: String?
  public var retrievalStrength: Double?
  public var redacted: Bool

  public init(
    ts: String? = nil,
    action: String,
    reason: String,
    recordID: String? = nil,
    nodeID: String? = nil,
    retrievalStrength: Double? = nil,
    redacted: Bool = false
  ) {
    self.ts = ts
    self.action = action
    self.reason = reason
    self.recordID = recordID
    self.nodeID = nodeID
    self.retrievalStrength = retrievalStrength
    self.redacted = redacted
  }

  enum CodingKeys: String, CodingKey {
    case ts, action, reason, redacted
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
    self.generatedAt = generatedAt
  }

  enum CodingKeys: String, CodingKey {
    case available, unlocked, collections, facets, summary
    case lockedCollections = "lockedCollections"
    case collectionCounts = "collection_counts"
    case totalPoints = "total_points"
    case tokenSavings = "token_savings"
    case lifecycleEvents = "lifecycle_events"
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

/// Reads and sanitizes Artesian telemetry files under `~/.artesian/`.
public enum ArtesianTelemetryReader {
  public static var defaultDirectory: URL {
    URL(fileURLWithPath: ("~/.artesian" as NSString).expandingTildeInPath, isDirectory: true)
  }

  public struct FileMetadata: Sendable, Equatable {
    public let tokenSavingsMtime: Int?
    public let tokenSavingsSize: Int?
    public let evictionMtime: Int?
    public let evictionSize: Int?

    public var latestMtime: Int? {
      switch (tokenSavingsMtime, evictionMtime) {
      case let (a?, b?): max(a, b)
      case let (a?, nil): a
      case let (nil, b?): b
      case (nil, nil): nil
      }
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
    return FileMetadata(
      tokenSavingsMtime: ts.mtime,
      tokenSavingsSize: ts.size,
      evictionMtime: ev.mtime,
      evictionSize: ev.size
    )
  }

  public static func readTokenSavings(in directory: URL = defaultDirectory) -> ArtesianTokenSavings {
    let url = directory.appendingPathComponent("token_savings.json")
    guard let data = try? Data(contentsOf: url), data.count <= 4 * 1024 * 1024 else {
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
    var byOp: [String: TokenSavingsOpStats] = [:]
    if let rawOps = obj["by_op"] as? [String: Any] {
      for (opName, rawStats) in rawOps {
        guard let statDict = rawStats as? [String: Any] else { continue }
        byOp[opName] = TokenSavingsOpStats(
          calls: intValue(statDict["calls"]),
          returnedTotal: intValue(statDict["returned_total"]),
          baselineTotal: intValue(statDict["baseline_total"]),
          savedTotal: intValue(statDict["saved_total"])
        )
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
      lastTs: lastTs
    )
  }

  public static func readLifecycleEvents(
    in directory: URL = defaultDirectory,
    redactPrivateDetails: Bool = false,
    recentLimit: Int = 25
  ) -> ArtesianLifecycleEvents {
    let url = directory.appendingPathComponent("eviction.jsonl")
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
      let size = (attrs[.size] as? NSNumber)?.intValue,
      size <= 8 * 1024 * 1024,
      let data = try? Data(contentsOf: url)
    else {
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
      if redactPrivateDetails {
        recordID = nil
        nodeID = nil
      } else {
        recordID = sanitizeIdentifier(obj["record_id"] as? String, maxLength: 16)
        nodeID = sanitizeIdentifier(obj["node_id"] as? String, maxLength: 16)
      }
      parsed.append(ArtesianEvictionEvent(
        ts: ts,
        action: action,
        reason: reason,
        recordID: recordID,
        nodeID: nodeID,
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
