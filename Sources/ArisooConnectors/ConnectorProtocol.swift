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
  public var httpAPIConnected: Bool
  public var mutationsEnabled: Bool
  public var controlState: String

  public static func isAgentAllowed(_ agentID: String, allowlist: [String]) -> Bool {
    allowlist.isEmpty || allowlist.contains("*") || allowlist.contains(agentID)
  }

  public static func computeControlState(
    mode: ConnectorTransportMode,
    allowMutations: Bool
  ) -> (httpAPIConnected: Bool, mutationsEnabled: Bool, controlState: String) {
    let connected = (mode == .httpAPI)
    let enabled = connected && allowMutations
    let state = !connected ? "local_scripts_off" : (enabled ? "live_control" : "mutations_disabled")
    return (connected, enabled, state)
  }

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
    checkedAt: Date = .now,
    httpAPIConnected: Bool? = nil,
    mutationsEnabled: Bool? = nil,
    controlState: String? = nil
  ) {
    let computed = Self.computeControlState(mode: mode, allowMutations: allowMutations)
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
    self.httpAPIConnected = httpAPIConnected ?? computed.httpAPIConnected
    self.mutationsEnabled = mutationsEnabled ?? computed.mutationsEnabled
    self.controlState = controlState ?? computed.controlState
  }

  enum CodingKeys: String, CodingKey {
    case id, kind, displayName, available, mode, readOnly, allowMutations
    case allowedAgentIDs, detail, checkedAt
    case httpAPIConnected, mutationsEnabled, controlState
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let mode = try c.decode(ConnectorTransportMode.self, forKey: .mode)
    let allowMutations = try c.decode(Bool.self, forKey: .allowMutations)
    let computed = Self.computeControlState(mode: mode, allowMutations: allowMutations)
    self.id = try c.decode(String.self, forKey: .id)
    self.kind = try c.decode(ConnectorKind.self, forKey: .kind)
    self.displayName = try c.decode(String.self, forKey: .displayName)
    self.available = try c.decode(Bool.self, forKey: .available)
    self.mode = mode
    self.readOnly = try c.decode(Bool.self, forKey: .readOnly)
    self.allowMutations = allowMutations
    self.allowedAgentIDs = try c.decode([String].self, forKey: .allowedAgentIDs)
    self.detail = try c.decode(String.self, forKey: .detail)
    self.checkedAt = try c.decode(Date.self, forKey: .checkedAt)
    self.httpAPIConnected = try c.decodeIfPresent(Bool.self, forKey: .httpAPIConnected) ?? computed.httpAPIConnected
    self.mutationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .mutationsEnabled) ?? computed.mutationsEnabled
    self.controlState = try c.decodeIfPresent(String.self, forKey: .controlState) ?? computed.controlState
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

public struct ConnectorContextUsage: Sendable, Codable, Equatable {
  public var usedTokens: Int
  public var windowTokens: Int
  public var autoCompactAt: Double?
  public var estimated: Bool?
  public var nativeManaged: Bool?

  public init(
    usedTokens: Int,
    windowTokens: Int,
    autoCompactAt: Double? = nil,
    estimated: Bool? = nil,
    nativeManaged: Bool? = nil
  ) {
    self.usedTokens = usedTokens
    self.windowTokens = windowTokens
    self.autoCompactAt = autoCompactAt
    self.estimated = estimated
    self.nativeManaged = nativeManaged
  }
}

public struct ConnectorThreadSummary: Sendable, Codable, Equatable {
  public var id: String
  public var agentID: String
  public var agentName: String?
  public var title: String
  public var activeTurnID: String?
  public var messageCount: Int?
  public var lastMessagePreview: String?
  public var origin: String?
  public var outcome: String?
  public var updatedAt: String?
  public var contextUsage: ConnectorContextUsage?

  public init(
    id: String,
    agentID: String,
    agentName: String? = nil,
    title: String,
    activeTurnID: String? = nil,
    messageCount: Int? = nil,
    lastMessagePreview: String? = nil,
    origin: String? = nil,
    outcome: String? = nil,
    updatedAt: String? = nil,
    contextUsage: ConnectorContextUsage? = nil
  ) {
    self.id = id
    self.agentID = agentID
    self.agentName = agentName
    self.title = title
    self.activeTurnID = activeTurnID
    self.messageCount = messageCount
    self.lastMessagePreview = lastMessagePreview
    self.origin = origin
    self.outcome = outcome
    self.updatedAt = updatedAt
    self.contextUsage = contextUsage
  }

  enum CodingKeys: String, CodingKey {
    case id, threadID, agentID, agentName, title, activeTurnID
    case messageCount, lastMessagePreview, origin, outcome, updatedAt, contextUsage
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.id = try c.decodeIfPresent(String.self, forKey: .id)
      ?? c.decode(String.self, forKey: .threadID)
    self.agentID = try c.decode(String.self, forKey: .agentID)
    self.agentName = try c.decodeIfPresent(String.self, forKey: .agentName)
    self.title = try c.decode(String.self, forKey: .title)
    self.activeTurnID = try c.decodeIfPresent(String.self, forKey: .activeTurnID)
    self.messageCount = try c.decodeIfPresent(Int.self, forKey: .messageCount)
    self.lastMessagePreview = try c.decodeIfPresent(String.self, forKey: .lastMessagePreview)
    self.origin = try c.decodeIfPresent(String.self, forKey: .origin)
    self.outcome = try c.decodeIfPresent(String.self, forKey: .outcome)
    self.updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
    self.contextUsage = try c.decodeIfPresent(ConnectorContextUsage.self, forKey: .contextUsage)
  }

  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(id, forKey: .id)
    try c.encode(id, forKey: .threadID)
    try c.encode(agentID, forKey: .agentID)
    try c.encodeIfPresent(agentName, forKey: .agentName)
    try c.encode(title, forKey: .title)
    try c.encodeIfPresent(activeTurnID, forKey: .activeTurnID)
    try c.encodeIfPresent(messageCount, forKey: .messageCount)
    try c.encodeIfPresent(lastMessagePreview, forKey: .lastMessagePreview)
    try c.encodeIfPresent(origin, forKey: .origin)
    try c.encodeIfPresent(outcome, forKey: .outcome)
    try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    try c.encodeIfPresent(contextUsage, forKey: .contextUsage)
  }
}

public struct ConnectorThreadMessage: Sendable, Codable, Equatable {
  public var id: String
  public var turnID: String?
  public var author: String
  public var status: String
  public var itemType: String?
  public var text: String
  public var createdAt: String
  public var ordinal: Int
  public var deliveryID: String?
  public var deliveryStatus: String?
  public var attachmentsCount: Int
  public var hasPlan: Bool

  public init(
    id: String,
    turnID: String? = nil,
    author: String,
    status: String,
    itemType: String? = nil,
    text: String,
    createdAt: String,
    ordinal: Int,
    deliveryID: String? = nil,
    deliveryStatus: String? = nil,
    attachmentsCount: Int = 0,
    hasPlan: Bool = false
  ) {
    self.id = id
    self.turnID = turnID
    self.author = author
    self.status = status
    self.itemType = itemType
    self.text = text
    self.createdAt = createdAt
    self.ordinal = ordinal
    self.deliveryID = deliveryID
    self.deliveryStatus = deliveryStatus
    self.attachmentsCount = attachmentsCount
    self.hasPlan = hasPlan
  }
}

public struct ConnectorThreadTurn: Sendable, Codable, Equatable {
  public var id: String
  public var status: String
  public var startedAt: String
  public var completedAt: String?

  public init(id: String, status: String, startedAt: String, completedAt: String? = nil) {
    self.id = id
    self.status = status
    self.startedAt = startedAt
    self.completedAt = completedAt
  }
}

public struct ConnectorThreadActivity: Sendable, Codable, Equatable {
  public var id: String
  public var turnID: String?
  public var activityType: String
  public var summary: String
  public var createdAt: String

  public init(
    id: String,
    turnID: String? = nil,
    activityType: String,
    summary: String,
    createdAt: String
  ) {
    self.id = id
    self.turnID = turnID
    self.activityType = activityType
    self.summary = summary
    self.createdAt = createdAt
  }
}

public struct ConnectorThreadFileHistory: Sendable, Codable, Equatable {
  public var paths: [String]
  public var folders: [String]
  public var updatedAt: String?

  public init(paths: [String] = [], folders: [String] = [], updatedAt: String? = nil) {
    self.paths = paths
    self.folders = folders
    self.updatedAt = updatedAt
  }
}

public struct ConnectorThreadTranscript: Sendable, Codable, Equatable {
  public var thread: ConnectorThreadSummary
  public var messages: [ConnectorThreadMessage]
  public var turns: [ConnectorThreadTurn]
  public var activities: [ConnectorThreadActivity]
  public var fileHistory: ConnectorThreadFileHistory?
  public var contextUsage: ConnectorContextUsage?

  public init(
    thread: ConnectorThreadSummary,
    messages: [ConnectorThreadMessage] = [],
    turns: [ConnectorThreadTurn] = [],
    activities: [ConnectorThreadActivity] = [],
    fileHistory: ConnectorThreadFileHistory? = nil,
    contextUsage: ConnectorContextUsage? = nil
  ) {
    self.thread = thread
    self.messages = messages
    self.turns = turns
    self.activities = activities
    self.fileHistory = fileHistory
    self.contextUsage = contextUsage
  }
}

public struct ConnectorFlowStep: Sendable, Codable, Equatable {
  public var stepID: String
  public var runID: String
  public var agentID: String
  public var agentName: String?
  public var deliveryID: String?
  public var input: String
  public var output: String?
  public var status: String
  public var error: String?
  public var createdAt: String
  public var updatedAt: String

  public init(
    stepID: String,
    runID: String,
    agentID: String,
    agentName: String? = nil,
    deliveryID: String? = nil,
    input: String,
    output: String? = nil,
    status: String,
    error: String? = nil,
    createdAt: String,
    updatedAt: String
  ) {
    self.stepID = stepID
    self.runID = runID
    self.agentID = agentID
    self.agentName = agentName
    self.deliveryID = deliveryID
    self.input = input
    self.output = output
    self.status = status
    self.error = error
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }
}

public struct ConnectorRunDetail: Sendable, Codable, Equatable {
  public var run: ConnectorRoutineRun
  public var threadID: String?
  public var flowSteps: [ConnectorFlowStep]

  public init(run: ConnectorRoutineRun, threadID: String? = nil, flowSteps: [ConnectorFlowStep] = []) {
    self.run = run
    self.threadID = threadID
    self.flowSteps = flowSteps
  }
}

/// Redacted webhook delivery receipt from `projection_webhook_receipts` (zero secrets).
public struct ConnectorWebhookReceipt: Sendable, Codable, Equatable {
  public var id: String
  public var ownerKind: String
  public var routineID: String
  public var deliveryID: String
  public var eventType: String
  public var status: String
  public var reason: String?
  public var runID: String?
  public var receivedAt: String

  public init(
    id: String,
    ownerKind: String,
    routineID: String,
    deliveryID: String,
    eventType: String,
    status: String,
    reason: String? = nil,
    runID: String? = nil,
    receivedAt: String
  ) {
    self.id = id
    self.ownerKind = ownerKind
    self.routineID = routineID
    self.deliveryID = deliveryID
    self.eventType = eventType
    self.status = status
    self.reason = reason
    self.runID = runID
    self.receivedAt = receivedAt
  }
}

/// Payload for creating a teammate agent via `POST /v1/agents/{parentAgentId}/agents`.
public struct ConnectorAgentCreate: Sendable, Codable, Equatable {
  public var name: String
  public var description: String
  public var initialMessage: String
  public var operationId: String?
  public var title: String?
  public var model: String?
  public var provider: String?
  public var reasoningEffort: String?

  public init(
    name: String,
    description: String,
    initialMessage: String,
    operationId: String? = nil,
    title: String? = nil,
    model: String? = nil,
    provider: String? = nil,
    reasoningEffort: String? = nil
  ) {
    self.name = name
    self.description = description
    self.initialMessage = initialMessage
    self.operationId = operationId
    self.title = title
    self.model = model
    self.provider = provider
    self.reasoningEffort = reasoningEffort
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
  public var webhookReceipts: Int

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
    followUps: Int = 0,
    webhookReceipts: Int = 0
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
    self.webhookReceipts = webhookReceipts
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
  public var webhookReceipts: [ConnectorWebhookReceipt]
  public var httpAPIConnected: Bool
  public var localScriptsReady: Bool
  public var mutationsEnabled: Bool
  public var controlState: String
  public var localScriptsHint: String

  public init(
    status: ConnectorStatus,
    counts: ConnectorOverviewCounts,
    messagingConnections: [ConnectorMessagingConnection] = [],
    workflows: [ConnectorWorkflowSummary] = [],
    followUpsCount: Int = 0,
    agentMemoriesCount: Int = 0,
    threads: [ConnectorThreadSummary] = [],
    webhookReceipts: [ConnectorWebhookReceipt] = [],
    httpAPIConnected: Bool? = nil,
    localScriptsReady: Bool,
    mutationsEnabled: Bool? = nil,
    controlState: String? = nil,
    localScriptsHint: String
  ) {
    let computed = ConnectorStatus.computeControlState(
      mode: status.mode,
      allowMutations: status.allowMutations
    )
    self.status = status
    self.counts = counts
    self.messagingConnections = messagingConnections
    self.workflows = workflows
    self.followUpsCount = followUpsCount
    self.agentMemoriesCount = agentMemoriesCount
    self.threads = threads
    self.webhookReceipts = webhookReceipts
    self.httpAPIConnected = httpAPIConnected ?? computed.httpAPIConnected
    self.localScriptsReady = localScriptsReady
    self.mutationsEnabled = mutationsEnabled ?? computed.mutationsEnabled
    self.controlState = controlState ?? computed.controlState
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

public struct ConnectorMCPCapabilities: Sendable, Codable, Equatable {
  public var canEditACL: Bool
  public var canTestServer: Bool
  public var canToggleServer: Bool
  public var note: String?

  public init(
    canEditACL: Bool = false,
    canTestServer: Bool = false,
    canToggleServer: Bool = false,
    note: String? = nil
  ) {
    self.canEditACL = canEditACL
    self.canTestServer = canTestServer
    self.canToggleServer = canToggleServer
    self.note = note
  }
}

public struct ConnectorMCPReport: Sendable, Codable, Equatable {
  public var revision: Int?
  public var servers: [ConnectorMCPServerSummary]
  public var capabilities: ConnectorMCPCapabilities

  public init(
    revision: Int? = nil,
    servers: [ConnectorMCPServerSummary] = [],
    capabilities: ConnectorMCPCapabilities = ConnectorMCPCapabilities()
  ) {
    self.revision = revision
    self.servers = servers
    self.capabilities = capabilities
  }

  enum CodingKeys: String, CodingKey {
    case revision, servers, capabilities
  }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    self.revision = try c.decodeIfPresent(Int.self, forKey: .revision)
    self.servers = try c.decodeIfPresent([ConnectorMCPServerSummary].self, forKey: .servers) ?? []
    self.capabilities = try c.decodeIfPresent(ConnectorMCPCapabilities.self, forKey: .capabilities)
      ?? ConnectorMCPCapabilities()
  }
}

/// Safe model catalog entry (never contains API keys, auth headers, or endpoint secrets).
public struct ConnectorCatalogModel: Sendable, Codable, Equatable {
  public var id: String
  public var label: String
  public var visible: Bool

  public init(id: String, label: String, visible: Bool = true) {
    self.id = id
    self.label = label
    self.visible = visible
  }
}

/// Grouped provider entry for cascading Agent Settings dropdowns.
public struct ConnectorCatalogProvider: Sendable, Codable, Equatable {
  public var id: String
  public var label: String
  public var enabled: Bool
  public var models: [ConnectorCatalogModel]

  public init(id: String, label: String, enabled: Bool = true, models: [ConnectorCatalogModel] = []) {
    self.id = id
    self.label = label
    self.enabled = enabled
    self.models = models
  }
}

/// Live provider/model/effort catalog assembled from OpenBot state and local model manifests.
public struct ConnectorModelCatalog: Sendable, Codable, Equatable {
  public var providers: [ConnectorCatalogProvider]
  public var efforts: [String]
  public var defaultProvider: String?
  public var defaultModel: String?
  public var sources: [String]

  public init(
    providers: [ConnectorCatalogProvider] = [],
    efforts: [String] = ["low", "medium", "high", "xhigh"],
    defaultProvider: String? = nil,
    defaultModel: String? = nil,
    sources: [String] = []
  ) {
    self.providers = providers
    self.efforts = efforts
    self.defaultProvider = defaultProvider
    self.defaultModel = defaultModel
    self.sources = sources
  }
}

/// Result of a safe MCP server JSON-RPC `initialize` probe (never contains env or header values).
public struct ConnectorMCPTestResult: Sendable, Codable, Equatable {
  public var ok: Bool
  public var serverID: String
  public var transport: String
  public var latencyMs: Int
  public var serverName: String?
  public var serverVersion: String?
  public var protocolVersion: String?
  public var toolCount: Int?
  public var error: String?

  public init(
    ok: Bool,
    serverID: String,
    transport: String,
    latencyMs: Int,
    serverName: String? = nil,
    serverVersion: String? = nil,
    protocolVersion: String? = nil,
    toolCount: Int? = nil,
    error: String? = nil
  ) {
    self.ok = ok
    self.serverID = serverID
    self.transport = transport
    self.latencyMs = latencyMs
    self.serverName = serverName
    self.serverVersion = serverVersion
    self.protocolVersion = protocolVersion
    self.toolCount = toolCount
    self.error = error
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
  func listPending(agentID: String) async throws -> JSONValue
  func answerPrompt(
    agentID: String,
    requestID: String,
    answers: [String: [String]],
    callerRole: MCPAccessMode
  ) async throws -> JSONValue
  func answerApproval(
    agentID: String,
    requestID: String,
    decision: String,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue
  func clearAgentContext(agentID: String, callerRole: MCPAccessMode) async throws

  // Deep v0.5.4 thread, run flow-step, webhook receipt, trigger, and teammate APIs
  func listThreads(agentID: String?, limit: Int) async throws -> [ConnectorThreadSummary]
  func threadTranscript(threadID: String, limit: Int) async throws -> ConnectorThreadTranscript
  func runDetail(runID: String) async throws -> ConnectorRunDetail
  func listWebhookReceipts(limit: Int) async throws -> [ConnectorWebhookReceipt]
  func triggerRoutine(
    routineID: String,
    agentID: String?,
    instruction: String?,
    clientMessageID: String?,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue
  func createAgent(
    parentAgentID: String,
    create: ConnectorAgentCreate,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue

  // v0.5.5 catalog, interactive ACL management, and safe MCP test probe
  func modelCatalog() async throws -> ConnectorModelCatalog
  func updateMCPAccess(
    serverID: String,
    everyone: String,
    agents: [String],
    callerRole: MCPAccessMode
  ) async throws -> ConnectorMCPAccessReport
  func testMCPServer(serverID: String) async throws -> ConnectorMCPTestResult
}

public extension AgentRuntimeConnector {
  func overview() async throws -> ConnectorOverview {
    let st = await status()
    return ConnectorOverview(
      status: st,
      counts: ConnectorOverviewCounts(),
      httpAPIConnected: st.httpAPIConnected,
      localScriptsReady: st.mode == .httpAPI,
      mutationsEnabled: st.mutationsEnabled,
      controlState: st.controlState,
      localScriptsHint: st.detail
    )
  }

  func listThreads(agentID: String?, limit: Int) async throws -> [ConnectorThreadSummary] { [] }

  func threadTranscript(threadID: String, limit: Int) async throws -> ConnectorThreadTranscript {
    throw ArisooError.notFound("Thread '\(threadID)' not found on connector '\(id)'.")
  }

  func runDetail(runID: String) async throws -> ConnectorRunDetail {
    throw ArisooError.notFound("Run '\(runID)' not found on connector '\(id)'.")
  }

  func listWebhookReceipts(limit: Int) async throws -> [ConnectorWebhookReceipt] { [] }

  func triggerRoutine(
    routineID: String,
    agentID: String?,
    instruction: String?,
    clientMessageID: String?,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support triggering routines."
    )
  }

  func createAgent(
    parentAgentID: String,
    create: ConnectorAgentCreate,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support creating teammate agents."
    )
  }

  func modelCatalog() async throws -> ConnectorModelCatalog {
    ConnectorModelCatalog()
  }

  func updateMCPAccess(
    serverID: String,
    everyone: String,
    agents: [String],
    callerRole: MCPAccessMode
  ) async throws -> ConnectorMCPAccessReport {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support updating MCP access rules."
    )
  }

  func testMCPServer(serverID: String) async throws -> ConnectorMCPTestResult {
    ConnectorMCPTestResult(
      ok: false,
      serverID: serverID,
      transport: "unknown",
      latencyMs: 0,
      error: "Connector '\(id)' does not support MCP server probes."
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
    try await listPending(agentID: agentID)
  }

  func listPending(agentID: String) async throws -> JSONValue {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support pending approval inspection."
    )
  }

  func answerPrompt(
    agentID: String,
    requestID: String,
    answers: [String: [String]],
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support answering prompts."
    )
  }

  func answerApproval(
    agentID: String,
    requestID: String,
    decision: String,
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    throw ConnectorConflictError(
      code: "unsupported",
      message: "Connector '\(id)' does not support answering approvals."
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
