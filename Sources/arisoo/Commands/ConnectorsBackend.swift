import ArisooConnectors
import ArisooCore
import ArisooMCP
import ArisooWeb
import Foundation

private func encodeConnectorJSON(_ value: some Encodable) throws -> JSONValue {
  let encoder = JSONEncoder()
  encoder.dateEncodingStrategy = .iso8601
  let data = try encoder.encode(value)
  return try JSONDecoder().decode(JSONValue.self, from: data)
}

extension LiveMCPBackend {
  private var connectorRegistry: ConnectorRegistry {
    ConnectorRegistry.from(config: config)
  }

  func connectorList() async throws -> JSONValue {
    let statuses = await connectorRegistry.statuses()
    return .object([
      "connectors": try encodeConnectorJSON(statuses),
    ])
  }

  func connectorInspect(
    id: String,
    includeAgents: Bool,
    includeRoutines: Bool,
    includeMCPAccess: Bool,
    agentID: String?
  ) async throws -> JSONValue {
    guard let connector = connectorRegistry.connector(id: id) else {
      throw ArisooError.notFound("Connector '\(id)' is not configured or enabled.")
    }
    var obj: [String: JSONValue] = [
      "status": try encodeConnectorJSON(await connector.status()),
    ]
    if includeAgents {
      let agents = try await connector.listAgents()
      obj["agents"] = try encodeConnectorJSON(agents)
    }
    if includeRoutines {
      let routines = try await connector.listRoutines(agentID: agentID)
      obj["routines"] = try encodeConnectorJSON(routines)
    }
    if includeMCPAccess {
      do {
        let access = try await connector.inspectMCPAccess()
        obj["mcp_access"] = try encodeConnectorJSON(access)
      } catch {
        obj["mcp_access_error"] = .string(error.localizedDescription)
      }
    }
    return .object(obj)
  }

  func connectorRoutineUpdate(
    id: String,
    agentID: String,
    routineID: String,
    update: [String: JSONValue],
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    guard let connector = connectorRegistry.connector(id: id) else {
      throw ArisooError.notFound("Connector '\(id)' is not configured or enabled.")
    }
    let parsed = ConnectorRoutineUpdate(
      name: update["name"]?.stringValue,
      instruction: update["instruction"]?.stringValue,
      active: update["active"]?.boolValue,
      timezone: update["timezone"]?.stringValue
    )
    let updated = try await connector.updateRoutine(
      agentID: agentID,
      routineID: routineID,
      update: parsed,
      callerRole: callerRole
    )
    return try encodeConnectorJSON(updated)
  }
}

extension LiveWebBackend {
  private var connectorRegistry: ConnectorRegistry {
    ConnectorRegistry.from(config: config)
  }

  func listConnectors() async -> JSONValue {
    let statuses = await connectorRegistry.statuses()
    let encoded = (try? encodeConnectorJSON(statuses)) ?? .array([])
    return .object(["connectors": encoded])
  }

  func connectorAgents(id: String) async throws -> JSONValue {
    guard let connector = connectorRegistry.connector(id: id) else {
      throw ArisooError.notFound("Connector '\(id)' is not configured or enabled.")
    }
    let agents = try await connector.listAgents()
    return .object([
      "connector_id": .string(id),
      "agents": try encodeConnectorJSON(agents),
    ])
  }

  func connectorRoutines(id: String, agentID: String?) async throws -> JSONValue {
    guard let connector = connectorRegistry.connector(id: id) else {
      throw ArisooError.notFound("Connector '\(id)' is not configured or enabled.")
    }
    let routines = try await connector.listRoutines(agentID: agentID)
    return .object([
      "connector_id": .string(id),
      "routines": try encodeConnectorJSON(routines),
    ])
  }
}
