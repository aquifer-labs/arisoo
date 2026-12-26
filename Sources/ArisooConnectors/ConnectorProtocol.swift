import ArisooCore
import Foundation

/// Extensible runtime connector kinds supported by `ConnectorRegistry`.
public enum ConnectorKind: String, Sendable, Codable, CaseIterable {
  case openbot
  case orca
  case t3code
  case rakazo
  case antigravity
  case pogu

  public var defaultDisplayName: String {
    switch self {
    case .openbot: "OpenBot"
    case .orca: "Orca"
    case .t3code: "T3Code"
    case .rakazo: "Rakazo"
    case .antigravity: "Antigravity"
    case .pogu: "Pogu"
    }
  }

  public var isImplemented: Bool {
    switch self {
    case .openbot: true
    case .orca, .t3code, .rakazo, .antigravity, .pogu: false
    }
  }
}

/// Transport mode reported by a connector health/status probe.
public enum ConnectorTransportMode: String, Sendable, Codable {
  case httpAPI = "http_api"
  case mcpHTTP = "mcp_http"
  case sqliteReadOnly = "sqlite_readonly"
  case unavailable
  case stub
}

/// Summary status snapshot for an agent runtime connector.
public struct ConnectorStatus: Sendable, Codable, Equatable {
  public var id: String
  public var kind: ConnectorKind
  public var displayName: String
  public var available: Bool
  public var mode: ConnectorTransportMode
  public var readOnly: Bool
  public var allowMutations: Bool
  public var allowedAgentIDs: [String]
  public var detail: String
  public var checkedAt: Date

  public init(
    id: String,
    kind: ConnectorKind,
    displayName: String,
    available: Bool,
    mode: ConnectorTransportMode,
    readOnly: Bool,
    allowMutations: Bool,
    allowedAgentIDs: [String],
    detail: String,
    checkedAt: Date = .now
  ) {
    self.id = id
    self.kind = kind
    self.displayName = displayName
    self.available = available
    self.mode = mode
    self.readOnly = readOnly
    self.allowMutations = allowMutations
    self.allowedAgentIDs = allowedAgentIDs
    self.detail = detail
    self.checkedAt = checkedAt
  }
}

/// Error thrown when a connector mutation cannot proceed because the local HTTP
/// automation API is unavailable (`sqlite_readonly` fallback) or `allow_mutations = false`.
/// Mapped to HTTP 409 Conflict with an actionable setup hint.
public struct ConnectorConflictError: Error, LocalizedError, Sendable, Equatable {
  public let code: String
  public let message: String

  public init(code: String, message: String) {
    self.code = code
    self.message = message
  }

  public var errorDescription: String? { message }
}

/// Backup model configuration entry from `projection_agents.agent_json`.
public struct ConnectorBackupModel: Sendable, Codable, Equatable {
  public var provider: String?
  public var model: String
  public var reasoningEffort: String?

  public init(provider: String? = nil, model: String, reasoningEffort: String? = nil) {
    self.provider = provider
    self.model = model
    self.reasoningEffort = reasoningEffort
  }
}

/// Read-only projection of an agent managed by a connected runtime.
public struct ConnectorAgent: Sendable, Codable, Equatable {
  public var id: String
  public var name: String
  public var model: String?
  public var provider: String?
  public var title: String?
  public var description: String?
  public var workspace: String?
  public var mcpCount: Int?
  public var status: String?
  public var threadID: String?
  public var updatedAt: String?
  public var source: ConnectorTransportMode
  // Enriched v0.5.3 fields
  public var reasoningEffort: String?
  public var backupModels: [ConnectorBackupModel]?
  public var computerUse: Bool?
  public var memoryEnabled: Bool?
  public var notifications: Bool?
  public var accessMode: String?
  public var preview: String?
  public var activeRoutineCount: Int?
  public var totalRunCount: Int?
  public var lastActiveAt: String?

  public init(
    id: String,
    name: String,
    model: String? = nil,
    provider: String? = nil,
    title: String? = nil,
    description: String? = nil,
    workspace: String? = nil,
    mcpCount: Int? = nil,
    status: String? = nil,
    threadID: String? = nil,
    updatedAt: String? = nil,
    source: ConnectorTransportMode = .httpAPI,
    reasoningEffort: String? = nil,
    backupModels: [ConnectorBackupModel]? = nil,
    computerUse: Bool? = nil,
    memoryEnabled: Bool? = nil,
    notifications: Bool? = nil,
    accessMode: String? = nil,
    preview: String? = nil,
    activeRoutineCount: Int? = nil,
    totalRunCount: Int? = nil,
    lastActiveAt: String? = nil
  ) {
    self.id = id
    self.name = name
    self.model = model
    self.provider = provider
    self.title = title
    self.description = description
    self.workspace = workspace
    self.mcpCount = mcpCount
    self.status = status
    self.threadID = threadID
    self.updatedAt = updatedAt
    self.source = source
    self.reasoningEffort = reasoningEffort
    self.backupModels = backupModels
    self.computerUse = computerUse
    self.memoryEnabled = memoryEnabled
    self.notifications = notifications
    self.accessMode = accessMode
    self.preview = preview
    self.activeRoutineCount = activeRoutineCount
    self.totalRunCount = totalRunCount
    self.lastActiveAt = lastActiveAt
  }
}

/// Redacted summary of a routine webhook trigger. Never includes secrets or ciphertext.
public struct ConnectorWebhookSummary: Sendable, Codable, Equatable {
  public var routeID: String
  public var eventType: String?
  public var url: String?

  public init(routeID: String, eventType: String? = nil, url: String? = nil) {
    self.routeID = routeID
    self.eventType = eventType
    self.url = url
  }
}

/// Read-only projection of a routine schedule trigger.
public struct ConnectorTriggerSummary: Sendable, Codable, Equatable {
  public var triggerID: String
  public var scheduleJSON: String?
  public var nextRunAt: String?

  public init(triggerID: String, scheduleJSON: String? = nil, nextRunAt: String? = nil) {
    self.triggerID = triggerID
    self.scheduleJSON = scheduleJSON
    self.nextRunAt = nextRunAt
  }
}

/// Read-only projection of an agent routine managed by a connected runtime.
public struct ConnectorRoutine: Sendable, Codable, Equatable {
  public var id: String
  public var agentID: String
  public var name: String
  public var instruction: String
  public var active: Bool
  public var enabled: Bool?
  public var schedule: String?
  public var triggerCount: Int?
  public var lastRunAt: String?
  public var timezone: String?
  public var limitPolicy: String?
  public var missedPolicy: String?
  public var runIn: String?
  public var triggers: [ConnectorTriggerSummary]
  public var webhooks: [ConnectorWebhookSummary]
  public var updatedAt: String?
  public var source: ConnectorTransportMode
  // Enriched v0.5.3 run summaries (sparkline strip)
  public var lastRunStatus: String?
  public var lastRunError: String?
  public var recentStatuses: [String]

  public init(
    id: String,
    agentID: String,
    name: String,
    instruction: String,
    active: Bool,
    enabled: Bool? = nil,
    schedule: String? = nil,
    triggerCount: Int? = nil,
    lastRunAt: String? = nil,
    timezone: String? = nil,
    limitPolicy: String? = nil,
    missedPolicy: String? = nil,
    runIn: String? = nil,
    triggers: [ConnectorTriggerSummary] = [],
    webhooks: [ConnectorWebhookSummary] = [],
    updatedAt: String? = nil,
    source: ConnectorTransportMode = .httpAPI,
    lastRunStatus: String? = nil,
    lastRunError: String? = nil,
    recentStatuses: [String] = []
  ) {
    self.id = id
    self.agentID = agentID
    self.name = name
    self.instruction = instruction
    self.active = active
    self.enabled = enabled ?? active
    self.schedule = schedule ?? triggers.first?.scheduleJSON
    self.triggerCount = triggerCount ?? triggers.count
    self.lastRunAt = lastRunAt
    self.timezone = timezone
    self.limitPolicy = limitPolicy
    self.missedPolicy = missedPolicy
    self.runIn = runIn
    self.triggers = triggers
    self.webhooks = webhooks
    self.updatedAt = updatedAt
    self.source = source
    self.lastRunStatus = lastRunStatus
    self.lastRunError = lastRunError
    self.recentStatuses = recentStatuses
  }
}

/// Payload for creating a new routine via the official OpenBot HTTP automation API.
public struct ConnectorRoutineCreate: Sendable, Codable, Equatable {
  public var name: String
  public var instruction: String
  public var schedule: JSONValue
  public var active: Bool
  public var timezone: String?

  public init(
    name: String,
    instruction: String,
    schedule: JSONValue,
    active: Bool = true,
    timezone: String? = nil
  ) {
    self.name = name
    self.instruction = instruction
    self.schedule = schedule
    self.active = active
    self.timezone = timezone
  }
}

/// Allowed fields for a strictly gated routine update.
public struct ConnectorRoutineUpdate: Sendable, Codable, Equatable {
  public var name: String?
  public var instruction: String?
  public var active: Bool?
  public var timezone: String?
  public var schedule: JSONValue?

  public init(
    name: String? = nil,
    instruction: String? = nil,
    active: Bool? = nil,
    timezone: String? = nil,
    schedule: JSONValue? = nil
  ) {
    self.name = name
    self.instruction = instruction
    self.active = active
    self.timezone = timezone
    self.schedule = schedule
  }

  public var isEmpty: Bool {
    name == nil && instruction == nil && active == nil && timezone == nil && schedule == nil
  }
}

/// Historical routine execution entry from `projection_routine_runs`.
public struct ConnectorRoutineRun: Sendable, Codable, Equatable {
  public var id: String
  public var routineID: String
  public var routineName: String
  public var agentID: String
  public var agentName: String?
  public var status: String
  public var error: String?
  public var runKind: String?
  public var runSource: String?
  public var scheduledFor: String?
  public var createdAt: String?
  public var missedCount: Int?

  public init(
    id: String,
    routineID: String,
    routineName: String,
    agentID: String,
    agentName: String? = nil,
    status: String,
    error: String? = nil,
    runKind: String? = nil,
    runSource: String? = nil,
    scheduledFor: String? = nil,
    createdAt: String? = nil,
    missedCount: Int? = nil
  ) {
    self.id = id
    self.routineID = routineID
    self.routineName = routineName
    self.agentID = agentID
    self.agentName = agentName
    self.status = status
    self.error = error
    self.runKind = runKind
    self.runSource = runSource
    self.scheduledFor = scheduledFor
    self.createdAt = createdAt
    self.missedCount = missedCount
  }
}

/// Redacted messaging connection summary (never includes tokens or secrets).
public struct ConnectorMessagingConnection: Sendable, Codable, Equatable {
  public var id: String
  public var provider: String
  public var label: String
  public var status: String
  public var lastErrorCode: String?
  public var updatedAt: String?

  public init(
    id: String,
    provider: String,
    label: String,
    status: String,
    lastErrorCode: String? = nil,
    updatedAt: String? = nil
  ) {
    self.id = id
    self.provider = provider
    self.label = label
    self.status = status
    self.lastErrorCode = lastErrorCode
    self.updatedAt = updatedAt
  }
}

public struct ConnectorWorkflowSummary: Sendable, Codable, Equatable {
  public var id: String
  public var name: String
  public var enabled: Bool
  public var updatedAt: String?

  public init(id: String, name: String, enabled: Bool, updatedAt: String? = nil) {
    self.id = id
    self.name = name
    self.enabled = enabled
    self.updatedAt = updatedAt
  }
}

public struct ConnectorThreadSummary: Sendable, Codable, Equatable {
  public var id: String
  public var agentID: String
  public var agentName: String?
  public var title: String
  public var origin: String?
  public var outcome: String?
  public var updatedAt: String?

  public init(
    id: String,
    agentID: String,
    agentName: String? = nil,
    title: String,
    origin: String? = nil,
    outcome: String? = nil,
    updatedAt: String? = nil
  ) {
    self.id = id
    self.agentID = agentID
    self.agentName = agentName
    self.title = title
    self.origin = origin
    self.outcome = outcome
    self.updatedAt = updatedAt
  }
}

public struct ConnectorOverviewCounts: Sendable, Codable, Equatable {
  public var agents: Int
  public var routines: Int
  public var activeRoutines: Int
  public var runs: Int
  public var failedRuns: Int
  public var mcpServers: Int
  public var staleMcpWarnings: Int
  public var threads: Int
  public var workflows: Int
  public var agentMemories: Int
  public var followUps: Int

  public init(
    agents: Int = 0,
    routines: Int = 0,
    activeRoutines: Int = 0,
    runs: Int = 0,
    failedRuns: Int = 0,
    mcpServers: Int = 0,
    staleMcpWarnings: Int = 0,
    threads: Int = 0,
    workflows: Int = 0,
    agentMemories: Int = 0,
    followUps: Int = 0
  ) {
    self.agents = agents
    self.routines = routines
    self.activeRoutines = activeRoutines
    self.runs = runs
    self.failedRuns = failedRuns
    self.mcpServers = mcpServers
    self.staleMcpWarnings = staleMcpWarnings
    self.threads = threads
    self.workflows = workflows
    self.agentMemories = agentMemories
    self.followUps = followUps
  }
}

public struct ConnectorOverview: Sendable, Codable, Equatable {
  public var status: ConnectorStatus
  public var counts: ConnectorOverviewCounts
  public var messagingConnections: [ConnectorMessagingConnection]
  public var workflows: [ConnectorWorkflowSummary]
  public var followUpsCount: Int
  public var agentMemoriesCount: Int
  public var threads: [ConnectorThreadSummary]
  public var localScriptsReady: Bool
  public var localScriptsHint: String

  public init(
    status: ConnectorStatus,
    counts: ConnectorOverviewCounts,
    messagingConnections: [ConnectorMessagingConnection] = [],
    workflows: [ConnectorWorkflowSummary] = [],
    followUpsCount: Int = 0,
    agentMemoriesCount: Int = 0,
    threads: [ConnectorThreadSummary] = [],
    localScriptsReady: Bool,
    localScriptsHint: String
  ) {
    self.status = status
    self.counts = counts
    self.messagingConnections = messagingConnections
    self.workflows = workflows
    self.followUpsCount = followUpsCount
    self.agentMemoriesCount = agentMemoriesCount
    self.threads = threads
    self.localScriptsReady = localScriptsReady
    self.localScriptsHint = localScriptsHint
  }
}

/// Redacted MCP server entry joined with `openbot-mcp-access-v1.json` (KEYS ONLY, never values).
public struct ConnectorMCPServerSummary: Sendable, Codable, Equatable {
  public var id: String
  public var name: String
  public var transport: String
  public var enabled: Bool
  public var command: String
  public var args: [String]
  public var url: String
  public var envKeys: [String]
  public var headerKeys: [String]
  public var everyone: String?
  public var allowedAgentIDs: [String]
  public var staleBinaryWarning: String?

  public init(
    id: String,
    name: String,
    transport: String,
    enabled: Bool,
    command: String = "",
    args: [String] = [],
    url: String = "",
    envKeys: [String] = [],
    headerKeys: [String] = [],
    everyone: String? = nil,
    allowedAgentIDs: [String] = [],
    staleBinaryWarning: String? = nil
  ) {
    self.id = id
    self.name = name
    self.transport = transport
    self.enabled = enabled
    self.command = command
    self.args = args
    self.url = url
    self.envKeys = envKeys
    self.headerKeys = headerKeys
    self.everyone = everyone
    self.allowedAgentIDs = allowedAgentIDs
    self.staleBinaryWarning = staleBinaryWarning
  }
}

public struct ConnectorMCPReport: Sendable, Codable, Equatable {
  public var revision: Int?
  public var servers: [ConnectorMCPServerSummary]

  public init(revision: Int? = nil, servers: [ConnectorMCPServerSummary] = []) {
    self.revision = revision
    self.servers = servers
  }
}

public struct ConnectorUsageTotals: Sendable, Codable, Equatable {
  public var costUsd: Double
  public var inputTokens: Int
  public var outputTokens: Int
  public var cacheReadTokens: Int
  public var requestCount: Int

  public init(
    costUsd: Double = 0,
    inputTokens: Int = 0,
    outputTokens: Int = 0,
    cacheReadTokens: Int = 0,
    requestCount: Int = 0
  ) {
    self.costUsd = costUsd
    self.inputTokens = inputTokens
    self.outputTokens = outputTokens
    self.cacheReadTokens = cacheReadTokens
    self.requestCount = requestCount
  }
}

public struct ConnectorAgentUsage: Sendable, Codable, Equatable {
  public var agentID: String
  public var agentName: String?
  public var costUsd: Double
  public var inputTokens: Int
  public var outputTokens: Int
  public var cacheReadTokens: Int
  public var requestCount: Int

  public init(
    agentID: String,
    agentName: String? = nil,
    costUsd: Double = 0,
    inputTokens: Int = 0,
    outputTokens: Int = 0,
    cacheReadTokens: Int = 0,
    requestCount: Int = 0
  ) {
    self.agentID = agentID
    self.agentName = agentName
    self.costUsd = costUsd
    self.inputTokens = inputTokens
    self.outputTokens = outputTokens
    self.cacheReadTokens = cacheReadTokens
    self.requestCount = requestCount
  }
}

public struct ConnectorModelUsage: Sendable, Codable, Equatable {
  public var provider: String
  public var model: String
  public var costUsd: Double
  public var inputTokens: Int
  public var outputTokens: Int
  public var cacheReadTokens: Int
  public var requestCount: Int

  public init(
    provider: String,
    model: String,
    costUsd: Double = 0,
    inputTokens: Int = 0,
    outputTokens: Int = 0,
    cacheReadTokens: Int = 0,
    requestCount: Int = 0
  ) {
    self.provider = provider
    self.model = model
    self.costUsd = costUsd
    self.inputTokens = inputTokens
    self.outputTokens = outputTokens
    self.cacheReadTokens = cacheReadTokens
    self.requestCount = requestCount
  }
}

public struct ConnectorSkillUsage: Sendable, Codable, Equatable {
  public var skill: String
  public var loads: Int
  public var tokens: Int
  public var costUsd: Double

  public init(skill: String, loads: Int = 0, tokens: Int = 0, costUsd: Double = 0) {
    self.skill = skill
    self.loads = loads
    self.tokens = tokens
    self.costUsd = costUsd
  }
}

public struct ConnectorActivitySummary: Sendable, Codable, Equatable {
  public var turns: Int
  public var userMessages: Int
  public var assistantMessages: Int
  public var lastOccurredAt: String?

  public init(
    turns: Int = 0,
    userMessages: Int = 0,
    assistantMessages: Int = 0,
    lastOccurredAt: String? = nil
  ) {
    self.turns = turns
    self.userMessages = userMessages
    self.assistantMessages = assistantMessages
    self.lastOccurredAt = lastOccurredAt
  }
}

public struct ConnectorUsageReport: Sendable, Codable, Equatable {
  public var days: Int
  public var windows: [String: ConnectorUsageTotals]
  public var byAgent: [ConnectorAgentUsage]
  public var byModel: [ConnectorModelUsage]
  public var topSkills: [ConnectorSkillUsage]
  public var recentActivity: ConnectorActivitySummary

  public init(
    days: Int,
    windows: [String: ConnectorUsageTotals] = [:],
    byAgent: [ConnectorAgentUsage] = [],
    byModel: [ConnectorModelUsage] = [],
    topSkills: [ConnectorSkillUsage] = [],
    recentActivity: ConnectorActivitySummary = ConnectorActivitySummary()
  ) {
    self.days = days
    self.windows = windows
    self.byAgent = byAgent
    self.byModel = byModel
    self.topSkills = topSkills
    self.recentActivity = recentActivity
  }
}

public struct ConnectorAgentSettingsUpdate: Sendable, Codable, Equatable {
  public var model: String?
  public var provider: String?
  public var reasoningEffort: String?
  public var providerAccountId: String?

  public init(
    model: String? = nil,
    provider: String? = nil,
    reasoningEffort: String? = nil,
    providerAccountId: String? = nil
  ) {
    self.model = model
    self.provider = provider
    self.reasoningEffort = reasoningEffort
    self.providerAccountId = providerAccountId
  }

  public var isEmpty: Bool {
    model == nil && provider == nil && reasoningEffort == nil && providerAccountId == nil
  }
}

public struct ConnectorAgentProfileUpdate: Sendable, Codable, Equatable {
  public var name: String?
  public var title: String?
  public var description: String?

  public init(name: String? = nil, title: String? = nil, description: String? = nil) {
    self.name = name
    self.title = title
    self.description = description
  }

  public var isEmpty: Bool {
    name == nil && title == nil && description == nil
  }
}

public struct ConnectorInstructions: Sendable, Codable, Equatable {
  public var agentID: String
  public var fileName: String
  public var text: String

  public init(agentID: String, fileName: String, text: String) {
    self.agentID = agentID
    self.fileName = fileName
    self.text = text
  }
}

/// Read-only inspection entry for an MCP server access grant (no OAuth tokens or secrets).
public struct ConnectorMCPAccessEntry: Sendable, Codable, Equatable {
  public var serverID: String
  public var everyone: String?
  public var agents: [String]
  public var roles: [String: String]

  public init(
    serverID: String,
    everyone: String? = nil,
    agents: [String] = [],
    roles: [String: String] = [:]
  ) {
    self.serverID = serverID
    self.everyone = everyone
    self.agents = agents
    self.roles = roles
  }
}

/// Read-only report summarizing MCP access rules for a connected runtime.
public struct ConnectorMCPAccessReport: Sendable, Codable, Equatable {
  public var version: Int?
  public var revision: Int?
  public var memberServersLimited: Bool?
  public var servers: [ConnectorMCPAccessEntry]
  public var source: String

  public init(
    version: Int? = nil,
    revision: Int? = nil,
    memberServersLimited: Bool? = nil,
    servers: [ConnectorMCPAccessEntry] = [],
    source: String
  ) {
    self.version = version
    self.revision = revision
    self.memberServersLimited = memberServersLimited
    self.servers = servers
    self.source = source
  }
}

/// Pluggable contract for native agent runtime connectors.
/// Connectors are strictly read-only by default; mutations must enforce caller `.admin` role,
/// config `allow_mutations = true`, and an explicit non-empty `allowed_agent_ids` allowlist.
public protocol AgentRuntimeConnector: Sendable {
  var id: String { get }
  var kind: ConnectorKind { get }
  var displayName: String { get }

  func status() async -> ConnectorStatus
  func listAgents() async throws -> [ConnectorAgent]
  func listRoutines(agentID: String?) async throws -> [ConnectorRoutine]
  func inspectMCPAccess() async throws -> ConnectorMCPAccessReport
  func updateRoutine(
    agentID: String,
    routineID: String,
    update: ConnectorRoutineUpdate,
    callerRole: MCPAccessMode
  ) async throws -> ConnectorRoutine

  // Enriched v0.5.3 read & native control surface (defaulted for stubs/non-OpenBot runtimes)
  func overview() async throws -> ConnectorOverview
  func listRuns(routineID: String?, agentID: String?, limit: Int) async throws -> [ConnectorRoutineRun]
  func listMCPServers() async throws -> ConnectorMCPReport
  func usage(days: Int) async throws -> ConnectorUsageReport
  func createRoutine(
    agentID: String,
    create: ConnectorRoutineCreate,
    callerRole: MCPAccessMode
  ) async throws -> ConnectorRoutine
  func deleteRoutine(
    agentID: String,
    routineID: String,
    callerRole: MCPAccessMode
  ) async throws
  func updateAgentSettings(
    agentID: String,
    update: ConnectorAgentSettingsUpdate,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue
  func updateAgentProfile(
    agentID: String,
    update: ConnectorAgentProfileUpdate,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue
  func getAgentInstructions(agentID: String) async throws -> ConnectorInstructions
  func setAgentInstructions(
    agentID: String,
    text: String,
    callerRole: MCPAccessMode
  ) async throws -> ConnectorInstructions
  func sendAgentMessage(
    agentID: String,
    text: String,
    clientMessageID: String?,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue
  func getDelivery(agentID: String, deliveryID: String) async throws -> JSONValue
  func getPending(agentID: String) async throws -> JSONValue
  func clearAgentContext(agentID: String, callerRole: MCPAccessMode) async throws
}

public extension AgentRuntimeConnector {
  func overview() async throws -> ConnectorOverview {
    let st = await status()
    return ConnectorOverview(
      status: st,
      counts: ConnectorOverviewCounts(),
      localScriptsReady: st.mode == .httpAPI && st.allowMutations,
      localScriptsHint: st.detail
    )
  }

  func listRuns(routineID: String?, agentID: String?, limit: Int) async throws -> [ConnectorRoutineRun] {
    []
  }

  func listMCPServers() async throws -> ConnectorMCPReport {
    ConnectorMCPReport()
  }

  func usage(days: Int) async throws -> ConnectorUsageReport {
    ConnectorUsageReport(days: days)
  }

  func createRoutine(
    agentID: String,
    create: ConnectorRoutineCreate,
    callerRole: MCPAccessMode
  ) async throws -> ConnectorRoutine {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support creating routines."
    )
  }

  func deleteRoutine(
    agentID: String,
    routineID: String,
    callerRole: MCPAccessMode
  ) async throws {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support deleting routines."
    )
  }

  func updateAgentSettings(
    agentID: String,
    update: ConnectorAgentSettingsUpdate,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support updating agent settings."
    )
  }

  func updateAgentProfile(
    agentID: String,
    update: ConnectorAgentProfileUpdate,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support updating agent profile."
    )
  }

  func getAgentInstructions(agentID: String) async throws -> ConnectorInstructions {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support reading agent instructions."
    )
  }

  func setAgentInstructions(
    agentID: String,
    text: String,
    callerRole: MCPAccessMode
  ) async throws -> ConnectorInstructions {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support updating agent instructions."
    )
  }

  func sendAgentMessage(
    agentID: String,
    text: String,
    clientMessageID: String?,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support running agent messages."
    )
  }

  func getDelivery(agentID: String, deliveryID: String) async throws -> JSONValue {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support delivery polling."
    )
  }

  func getPending(agentID: String) async throws -> JSONValue {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support pending approval inspection."
    )
  }

  func clearAgentContext(agentID: String, callerRole: MCPAccessMode) async throws {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support clearing agent context."
    )
  }
}

/// Clean placeholder connector for runtime kinds whose implementation is scheduled in a later slice.
public struct StubConnector: AgentRuntimeConnector {
  public let id: String
  public let kind: ConnectorKind
  public let displayName: String

  public init(id: String, kind: ConnectorKind, displayName: String? = nil) {
    self.id = id
    self.kind = kind
    self.displayName = displayName ?? kind.defaultDisplayName
  }

  public func status() async -> ConnectorStatus {
    ConnectorStatus(
      id: id,
      kind: kind,
      displayName: displayName,
      available: false,
      mode: .stub,
      readOnly: true,
      allowMutations: false,
      allowedAgentIDs: [],
      detail: "Connector kind '\(kind.rawValue)' is registered but not yet implemented."
    )
  }

  public func listAgents() async throws -> [ConnectorAgent] {
    throw ArisooError.executionFailed(
      "Connector '\(id)' (\(kind.rawValue)) is not yet implemented."
    )
  }

  public func listRoutines(agentID: String?) async throws -> [ConnectorRoutine] {
    throw ArisooError.executionFailed(
      "Connector '\(id)' (\(kind.rawValue)) is not yet implemented."
    )
  }

  public func inspectMCPAccess() async throws -> ConnectorMCPAccessReport {
    throw ArisooError.executionFailed(
      "Connector '\(id)' (\(kind.rawValue)) is not yet implemented."
    )
  }

  public func updateRoutine(
    agentID: String,
    routineID: String,
    update: ConnectorRoutineUpdate,
    callerRole: MCPAccessMode
  ) async throws -> ConnectorRoutine {
    throw ArisooError.securityViolation(
      "Connector '\(id)' (\(kind.rawValue)) is read-only and not yet implemented."
    )
  }
}

/// Registry owning configured `AgentRuntimeConnector` instances.
public struct ConnectorRegistry: Sendable {
  private let connectors: [String: any AgentRuntimeConnector]

  public init(connectors: [any AgentRuntimeConnector] = []) {
    var map: [String: any AgentRuntimeConnector] = [:]
    for connector in connectors {
      map[connector.id] = connector
    }
    self.connectors = map
  }

  /// Constructs a registry from `ArisooConfig.connectors` and a secret provider.
  public static func from(
    config: ArisooConfig,
    secretProvider: (any SecretProvider)? = nil
  ) -> ConnectorRegistry {
    let secrets = secretProvider ?? config.makeSecretProvider()
    var list: [any AgentRuntimeConnector] = []
    for id in config.connectors.keys.sorted() {
      guard let cfg = config.connectors[id], cfg.enabled else { continue }
      let kind = ConnectorKind(rawValue: cfg.kind.lowercased())
      switch kind {
      case .openbot:
        list.append(OpenBotConnector(config: cfg, baseDirectory: config.baseDirectory, secretProvider: secrets))
      case .orca, .t3code, .rakazo, .antigravity, .pogu:
        if let kind {
          list.append(StubConnector(id: cfg.id, kind: kind, displayName: cfg.displayName))
        }
      case nil:
        continue
      }
    }
    return ConnectorRegistry(connectors: list)
  }

  public func all() -> [any AgentRuntimeConnector] {
    connectors.keys.sorted().compactMap { connectors[$0] }
  }

  public func connector(id: String) -> (any AgentRuntimeConnector)? {
    connectors[id]
  }

  public func statuses() async -> [ConnectorStatus] {
    var out: [ConnectorStatus] = []
    for connector in all() {
      out.append(await connector.status())
    }
    return out
  }
}
