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
    source: ConnectorTransportMode = .httpAPI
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
    source: ConnectorTransportMode = .httpAPI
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
  }
}

/// Allowed fields for a strictly gated routine update.
public struct ConnectorRoutineUpdate: Sendable, Codable, Equatable {
  public var name: String?
  public var instruction: String?
  public var active: Bool?
  public var timezone: String?

  public init(
    name: String? = nil,
    instruction: String? = nil,
    active: Bool? = nil,
    timezone: String? = nil
  ) {
    self.name = name
    self.instruction = instruction
    self.active = active
    self.timezone = timezone
  }

  public var isEmpty: Bool {
    name == nil && instruction == nil && active == nil && timezone == nil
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
