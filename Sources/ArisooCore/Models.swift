import Foundation

/// Scheduling pool separating lightweight collectors from memory-heavy workloads.
public enum PoolName: String, Sendable, Codable, CaseIterable {
  case fast
  case io
  case heavy
  case backup

  public var defaultConcurrency: Int {
    switch self {
    case .fast: 4
    case .io: 3
    case .heavy: 1
    case .backup: 1
    }
  }

  public var qosClass: QualityOfService {
    switch self {
    case .fast, .io: .utility
    case .heavy, .backup: .background
    }
  }
}

/// Supported SQL model materialization strategies.
public enum ModelKind: String, Sendable, Codable, CaseIterable {
  case view
  case table
  case incremental
  case seed
}

/// Parsed SQL model definition.
public struct ModelSpec: Sendable, Codable, Equatable {
  public let name: String
  public let kind: ModelKind
  public let scope: TenantScope
  public let sourcePath: String
  public let sqlBody: String
  public let doc: String?
  public let cron: String?
  public let timeColumn: String?
  public let lookbackDays: Int?
  public let seedPath: String?
  public let seedColumns: [ColumnMeta]
  public let grain: [String]
  public let audits: [String]
  public let freshnessMaxAgeMinutes: Int?
  public let dependencies: [String]
  public let domain: String?

  public init(
    name: String,
    kind: ModelKind,
    scope: TenantScope = .shared,
    sourcePath: String = "",
    sqlBody: String = "",
    doc: String? = nil,
    cron: String? = nil,
    timeColumn: String? = nil,
    lookbackDays: Int? = nil,
    seedPath: String? = nil,
    seedColumns: [ColumnMeta] = [],
    grain: [String] = [],
    audits: [String] = [],
    freshnessMaxAgeMinutes: Int? = nil,
    dependencies: [String] = [],
    domain: String? = nil
  ) {
    self.name = name
    self.kind = kind
    self.scope = scope
    self.sourcePath = sourcePath
    self.sqlBody = sqlBody
    self.doc = doc
    self.cron = cron
    self.timeColumn = timeColumn
    self.lookbackDays = lookbackDays
    self.seedPath = seedPath
    self.seedColumns = seedColumns
    self.grain = grain
    self.audits = audits
    self.freshnessMaxAgeMinutes = freshnessMaxAgeMinutes
    self.dependencies = dependencies
    self.domain = domain
  }

  public var schemaName: String {
    let parts = name.split(separator: ".")
    return parts.count >= 2 ? String(parts[parts.count - 2]) : "main"
  }

  public var tableName: String {
    let parts = name.split(separator: ".")
    return parts.last.map(String.init) ?? name
  }
}

/// Semantic data quality dimension aligned with standard DQ frameworks.
public enum AuditDimension: String, Sendable, Codable, CaseIterable {
  case completeness
  case uniqueness
  case validity
  case accuracy
  case consistency
  case timeliness
}

/// Severity for a SQL data quality audit (`warn` surfaces findings without failing the run).
public enum AuditSeverity: String, Sendable, Codable, CaseIterable {
  case error
  case warn
}

/// Parsed SQL data-quality audit. A passing audit returns zero rows.
public struct AuditSpec: Sendable, Codable, Equatable {
  public let name: String
  public let modelName: String?
  public let sourcePath: String
  public let sqlBody: String
  public let doc: String?
  public let dimension: AuditDimension?
  public let severity: AuditSeverity

  public init(
    name: String,
    modelName: String? = nil,
    sourcePath: String = "",
    sqlBody: String,
    doc: String? = nil,
    dimension: AuditDimension? = nil,
    severity: AuditSeverity = .error
  ) {
    self.name = name
    self.modelName = modelName
    self.sourcePath = sourcePath
    self.sqlBody = sqlBody
    self.doc = doc
    self.dimension = dimension
    self.severity = severity
  }
}

/// Freshness SLA evaluation outcome for a table or model.
public struct FreshnessStatus: Sendable, Codable, Equatable {
  public let model: String
  public let latestTimestamp: String?
  public let ageMinutes: Double?
  public let maxAgeMinutes: Int?
  public let isStale: Bool
  public let detail: String?
  public let slaDisabled: Bool

  public init(
    model: String,
    latestTimestamp: String?,
    ageMinutes: Double?,
    maxAgeMinutes: Int?,
    isStale: Bool,
    detail: String? = nil,
    slaDisabled: Bool = false
  ) {
    self.model = model
    self.latestTimestamp = latestTimestamp
    self.ageMinutes = ageMinutes
    self.maxAgeMinutes = maxAgeMinutes
    self.isStale = isStale
    self.detail = detail
    self.slaDisabled = slaDisabled
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    model = try container.decode(String.self, forKey: .model)
    latestTimestamp = try container.decodeIfPresent(String.self, forKey: .latestTimestamp)
    ageMinutes = try container.decodeIfPresent(Double.self, forKey: .ageMinutes)
    maxAgeMinutes = try container.decodeIfPresent(Int.self, forKey: .maxAgeMinutes)
    isStale = try container.decode(Bool.self, forKey: .isStale)
    detail = try container.decodeIfPresent(String.self, forKey: .detail)
    slaDisabled = try container.decodeIfPresent(Bool.self, forKey: .slaDisabled) ?? false
  }
}

/// Configurable freshness SLA expectation persisted in DuckLake or SQLite fallback.
public struct FreshnessSLARecord: Sendable, Codable, Equatable {
  public let source: String
  public let job: String?
  public let maxAgeMinutes: Int
  public let slaDisabled: Bool
  public let note: String?

  public init(
    source: String,
    job: String? = nil,
    maxAgeMinutes: Int,
    slaDisabled: Bool = false,
    note: String? = nil
  ) {
    self.source = source
    self.job = job
    self.maxAgeMinutes = maxAgeMinutes
    self.slaDisabled = slaDisabled
    self.note = note
  }
}

/// Runtime flavor for a scheduled job.
public enum JobKind: String, Sendable, Codable {
  case swift
  case sql
  case python
  case rust
  case java
  case exec
}

/// Declarative job entry loaded from `arisoo.toml`.
public struct JobSpec: Sendable, Codable, Equatable {
  public let id: String
  public let kind: JobKind
  public let schedule: String?
  public let timezone: String
  public let pool: PoolName
  public let command: String
  public let args: [String]
  public let workingDirectory: String?
  public let timeoutSeconds: Double
  public let maxRetries: Int
  public let retryBackoffSeconds: Double
  public let jitterSeconds: Double
  public let secretEnvMap: [String: String]
  public let params: [String: String]
  public let dependsOn: [String]
  public let tenant: String?
  public let enabled: Bool
  public let minFreeMemoryMB: Int?

  public init(
    id: String,
    kind: JobKind,
    schedule: String? = nil,
    timezone: String = "UTC",
    pool: PoolName = .io,
    command: String,
    args: [String] = [],
    workingDirectory: String? = nil,
    timeoutSeconds: Double = 300,
    maxRetries: Int = 1,
    retryBackoffSeconds: Double = 5,
    jitterSeconds: Double = 0,
    secretEnvMap: [String: String] = [:],
    params: [String: String] = [:],
    dependsOn: [String] = [],
    tenant: String? = nil,
    enabled: Bool = true,
    minFreeMemoryMB: Int? = nil
  ) {
    self.id = id
    self.kind = kind
    self.schedule = schedule
    self.timezone = timezone
    self.pool = pool
    self.command = command
    self.args = args
    self.workingDirectory = workingDirectory
    self.timeoutSeconds = timeoutSeconds
    self.maxRetries = maxRetries
    self.retryBackoffSeconds = retryBackoffSeconds
    self.jitterSeconds = jitterSeconds
    self.secretEnvMap = secretEnvMap
    self.params = params
    self.dependsOn = dependsOn
    self.tenant = tenant
    self.enabled = enabled
    self.minFreeMemoryMB = minFreeMemoryMB
  }
}

/// Terminal or in-flight status for a job run.
public enum JobRunStatus: String, Sendable, Codable {
  case running
  case succeeded
  case failed
  case timedOut = "timed_out"
  case skipped
}

/// Persistent ledger record for a single job execution.
public struct JobRunRecord: Sendable, Codable, Equatable {
  public let runID: String
  public let jobID: String
  public let pool: PoolName
  public let trigger: String
  public let status: JobRunStatus
  public let startedAt: Date
  public let finishedAt: Date?
  public let durationMs: Double?
  public let attempt: Int
  public let exitCode: Int32?
  public let summary: String?
  public let errorDetail: String?
  public let stdoutTail: String?
  public let stderrTail: String?
  public let tenant: String?

  public init(
    runID: String,
    jobID: String,
    pool: PoolName,
    trigger: String,
    status: JobRunStatus,
    startedAt: Date,
    finishedAt: Date? = nil,
    durationMs: Double? = nil,
    attempt: Int = 1,
    exitCode: Int32? = nil,
    summary: String? = nil,
    errorDetail: String? = nil,
    stdoutTail: String? = nil,
    stderrTail: String? = nil,
    tenant: String? = nil
  ) {
    self.runID = runID
    self.jobID = jobID
    self.pool = pool
    self.trigger = trigger
    self.status = status
    self.startedAt = startedAt
    self.finishedAt = finishedAt
    self.durationMs = durationMs
    self.attempt = attempt
    self.exitCode = exitCode
    self.summary = summary
    self.errorDetail = errorDetail
    self.stdoutTail = stdoutTail
    self.stderrTail = stderrTail
    self.tenant = tenant
  }
}

/// Supported federated source backends (`dux`-inspired unified SQL).
public enum FederationSourceKind: String, Sendable, Codable {
  case postgres
  case sqlite
  case clickhouse
  case ducklake
  case iceberg
  case parquet
}

/// External source attached read-only for cross-database DuckDB SQL federation.
public struct FederationSource: Sendable, Codable, Equatable {
  public let name: String
  public let kind: FederationSourceKind
  public let uri: String
  public let readOnly: Bool
  public let passwordSecret: String?
  public let dataPath: String?

  public init(
    name: String,
    kind: FederationSourceKind,
    uri: String,
    readOnly: Bool = true,
    passwordSecret: String? = nil,
    dataPath: String? = nil
  ) {
    self.name = name
    self.kind = kind
    self.uri = uri
    self.readOnly = readOnly
    self.passwordSecret = passwordSecret
    self.dataPath = dataPath
  }
}

/// Small structured value passed between tasks inside a DAG run (Airflow XCom equivalent).
public struct XComEntry: Sendable, Codable, Equatable {
  public let dagID: String
  public let runID: String
  public let taskID: String
  public let key: String
  public let value: JSONValue
  public let createdAt: Date

  public init(
    dagID: String,
    runID: String,
    taskID: String,
    key: String,
    value: JSONValue,
    createdAt: Date = .now
  ) {
    self.dagID = dagID
    self.runID = runID
    self.taskID = taskID
    self.key = key
    self.value = value
    self.createdAt = createdAt
  }
}

/// Non-secret runtime configuration variable stored in the Arisoo ledger.
public struct VariableRecord: Sendable, Codable, Equatable {
  public let key: String
  public let value: String
  public let description: String?
  public let updatedAt: Date

  public init(
    key: String,
    value: String,
    description: String? = nil,
    updatedAt: Date = .now
  ) {
    self.key = key
    self.value = value
    self.description = description
    self.updatedAt = updatedAt
  }
}

/// Metadata descriptor for a secret stored in macOS Keychain. Never contains raw values.
public struct SecretDescriptor: Sendable, Codable, Equatable {
  public let name: String
  public let namespace: String
  public let source: String
  public let present: Bool

  public init(name: String, namespace: String, source: String, present: Bool = true) {
    self.name = name
    self.namespace = namespace
    self.source = source
    self.present = present
  }
}

/// Lightweight task descriptor exported inside `DAGMetadata`.
public struct DAGTaskSummary: Sendable, Codable, Equatable {
  public let id: String
  public let kind: JobKind
  public let pool: PoolName
  public let dependsOn: [String]
  public let schedule: String?
  public let enabled: Bool

  public init(
    id: String,
    kind: JobKind,
    pool: PoolName,
    dependsOn: [String] = [],
    schedule: String? = nil,
    enabled: Bool = true
  ) {
    self.id = id
    self.kind = kind
    self.pool = pool
    self.dependsOn = dependsOn
    self.schedule = schedule
    self.enabled = enabled
  }
}

/// Airflow/Dagster-style declarative DAG metadata exposed to UI and MCP clients.
public struct DAGMetadata: Sendable, Codable, Equatable {
  public let id: String
  public let domain: String
  public let description: String
  public let owner: String
  public let tags: [String]
  public let schedule: String?
  public let timezone: String
  public let assetsIn: [String]
  public let assetsOut: [String]
  public let tasks: [DAGTaskSummary]

  public init(
    id: String,
    domain: String = "core",
    description: String = "",
    owner: String = "arisoo",
    tags: [String] = [],
    schedule: String? = nil,
    timezone: String = "UTC",
    assetsIn: [String] = [],
    assetsOut: [String] = [],
    tasks: [DAGTaskSummary] = []
  ) {
    self.id = id
    self.domain = domain
    self.description = description
    self.owner = owner
    self.tags = tags
    self.schedule = schedule
    self.timezone = timezone
    self.assetsIn = assetsIn
    self.assetsOut = assetsOut
    self.tasks = tasks
  }
}
