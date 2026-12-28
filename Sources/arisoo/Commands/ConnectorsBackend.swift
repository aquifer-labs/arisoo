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

  private func resolveConnector(_ id: String) throws -> any AgentRuntimeConnector {
    guard let connector = connectorRegistry.connector(id: id) else {
      throw ArisooError.notFound("Connector '\(id)' is not configured or enabled.")
    }
    return connector
  }

  private func requiredAgentID(from body: JSONValue) throws -> String {
    guard let agentID = body.objectValue?["agentID"]?.stringValue ?? body.objectValue?["agent_id"]?.stringValue,
      !agentID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      throw ArisooError.invalidData("Expected 'agentID' in request body.")
    }
    return agentID.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  func listConnectors() async -> JSONValue {
    let statuses = await connectorRegistry.statuses()
    let encoded = (try? encodeConnectorJSON(statuses)) ?? .array([])
    return .object(["connectors": encoded])
  }

  func connectorAgents(id: String) async throws -> JSONValue {
    let agents = try await resolveConnector(id).listAgents()
    return .object([
      "connector_id": .string(id),
      "agents": try encodeConnectorJSON(agents),
    ])
  }

  func connectorRoutines(id: String, agentID: String?) async throws -> JSONValue {
    let routines = try await resolveConnector(id).listRoutines(agentID: agentID)
    return .object([
      "connector_id": .string(id),
      "routines": try encodeConnectorJSON(routines),
    ])
  }

  func connectorOverview(id: String) async throws -> JSONValue {
    let ov = try await resolveConnector(id).overview()
    var obj = try encodeConnectorJSON(ov).objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }

  func connectorRuns(id: String, routineID: String?, agentID: String?, limit: Int) async throws -> JSONValue {
    let runs = try await resolveConnector(id).listRuns(routineID: routineID, agentID: agentID, limit: limit)
    return .object([
      "connector_id": .string(id),
      "runs": try encodeConnectorJSON(runs),
    ])
  }

  func connectorMCP(id: String) async throws -> JSONValue {
    let report = try await resolveConnector(id).listMCPServers()
    var obj = try encodeConnectorJSON(report).objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }

  func connectorUsage(id: String, days: Int) async throws -> JSONValue {
    let report = try await resolveConnector(id).usage(days: days)
    var obj = try encodeConnectorJSON(report).objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }

  func connectorCreateRoutine(id: String, body: JSONValue) async throws -> JSONValue {
    let agentID = try requiredAgentID(from: body)
    guard let o = body.objectValue,
      let name = o["name"]?.stringValue,
      let instruction = o["instruction"]?.stringValue,
      let schedule = o["schedule"]
    else {
      throw ArisooError.invalidData("Expected agentID, name, instruction, and schedule object.")
    }
    let created = try await resolveConnector(id).createRoutine(
      agentID: agentID,
      create: ConnectorRoutineCreate(
        name: name,
        instruction: instruction,
        schedule: schedule,
        active: o["active"]?.boolValue ?? true,
        timezone: o["timezone"]?.stringValue
      ),
      callerRole: .admin
    )
    return .object([
      "connector_id": .string(id),
      "routine": try encodeConnectorJSON(created),
    ])
  }

  func connectorUpdateRoutine(id: String, routineID: String, body: JSONValue) async throws -> JSONValue {
    let agentID = try requiredAgentID(from: body)
    let o = body.objectValue ?? [:]
    let updated = try await resolveConnector(id).updateRoutine(
      agentID: agentID,
      routineID: routineID,
      update: ConnectorRoutineUpdate(
        name: o["name"]?.stringValue,
        instruction: o["instruction"]?.stringValue,
        active: o["active"]?.boolValue,
        timezone: o["timezone"]?.stringValue,
        schedule: o["schedule"]
      ),
      callerRole: .admin
    )
    return .object([
      "connector_id": .string(id),
      "routine": try encodeConnectorJSON(updated),
    ])
  }

  func connectorDeleteRoutine(id: String, routineID: String, agentID: String) async throws -> JSONValue {
    try await resolveConnector(id).deleteRoutine(
      agentID: agentID,
      routineID: routineID,
      callerRole: .admin
    )
    return .object(["ok": .bool(true), "deleted": .string(routineID)])
  }

  func connectorUpdateAgentSettings(id: String, agentID: String, body: JSONValue) async throws -> JSONValue {
    let o = body.objectValue ?? [:]
    let agent = try await resolveConnector(id).updateAgentSettings(
      agentID: agentID,
      update: ConnectorAgentSettingsUpdate(
        model: o["model"]?.stringValue,
        provider: o["provider"]?.stringValue,
        reasoningEffort: o["reasoningEffort"]?.stringValue,
        providerAccountId: o["providerAccountId"]?.stringValue
      ),
      callerRole: .admin
    )
    return .object(["connector_id": .string(id), "agent": agent])
  }

  func connectorUpdateAgentProfile(id: String, agentID: String, body: JSONValue) async throws -> JSONValue {
    let o = body.objectValue ?? [:]
    let agent = try await resolveConnector(id).updateAgentProfile(
      agentID: agentID,
      update: ConnectorAgentProfileUpdate(
        name: o["name"]?.stringValue,
        title: o["title"]?.stringValue,
        description: o["description"]?.stringValue
      ),
      callerRole: .admin
    )
    return .object(["connector_id": .string(id), "agent": agent])
  }

  func connectorGetAgentInstructions(id: String, agentID: String) async throws -> JSONValue {
    let instr = try await resolveConnector(id).getAgentInstructions(agentID: agentID)
    var obj = try encodeConnectorJSON(instr).objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }

  func connectorSetAgentInstructions(id: String, agentID: String, text: String) async throws -> JSONValue {
    let instr = try await resolveConnector(id).setAgentInstructions(
      agentID: agentID,
      text: text,
      callerRole: .admin
    )
    var obj = try encodeConnectorJSON(instr).objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }

  func connectorSendAgentMessage(id: String, agentID: String, body: JSONValue) async throws -> JSONValue {
    guard let o = body.objectValue, let text = o["text"]?.stringValue else {
      throw ArisooError.invalidData("Expected 'text' in request body.")
    }
    let receipt = try await resolveConnector(id).sendAgentMessage(
      agentID: agentID,
      text: text,
      clientMessageID: o["clientMessageId"]?.stringValue,
      callerRole: .admin
    )
    var out = receipt.objectValue ?? [:]
    if let deliveries = out["deliveries"]?.arrayValue,
      let matched = deliveries.first(where: { $0.objectValue?["recipientAgentId"]?.stringValue == agentID })
        ?? deliveries.first
    {
      if let did = matched.objectValue?["id"]?.stringValue {
        out["deliveryId"] = .string(did)
      }
      if let st = matched.objectValue?["status"]?.stringValue {
        out["status"] = .string(st)
      }
      if out["threadId"] == nil, let tid = matched.objectValue?["threadId"]?.stringValue {
        out["threadId"] = .string(tid)
      }
    }
    return .object(out)
  }

  func connectorGetDelivery(id: String, agentID: String, deliveryID: String) async throws -> JSONValue {
    let raw = try await resolveConnector(id).getDelivery(agentID: agentID, deliveryID: deliveryID)
    var out = raw.objectValue ?? [:]
    if out["deliveryId"] == nil, let did = out["id"]?.stringValue {
      out["deliveryId"] = .string(did)
    }
    if out["replyText"] == nil, let answer = out["answer"] {
      out["replyText"] = answer
    }
    return .object(out)
  }

  func connectorGetPending(id: String, agentID: String) async throws -> JSONValue {
    try await resolveConnector(id).getPending(agentID: agentID)
  }

  func connectorClearAgentContext(id: String, agentID: String) async throws -> JSONValue {
    try await resolveConnector(id).clearAgentContext(agentID: agentID, callerRole: .admin)
    return .object(["ok": .bool(true), "cleared": .bool(true)])
  }

  func connectorThreads(id: String, agentID: String?, limit: Int) async throws -> JSONValue {
    let threads = try await resolveConnector(id).listThreads(agentID: agentID, limit: limit)
    return .object([
      "connector_id": .string(id),
      "threads": try encodeConnectorJSON(threads),
    ])
  }

  func connectorThreadTranscript(id: String, threadID: String, limit: Int) async throws -> JSONValue {
    let transcript = try await resolveConnector(id).threadTranscript(threadID: threadID, limit: limit)
    var obj = try encodeConnectorJSON(transcript).objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }

  func connectorRunDetail(id: String, runID: String) async throws -> JSONValue {
    let detail = try await resolveConnector(id).runDetail(runID: runID)
    var obj = try encodeConnectorJSON(detail).objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }

  func connectorWebhooks(id: String, limit: Int) async throws -> JSONValue {
    let receipts = try await resolveConnector(id).listWebhookReceipts(limit: limit)
    return .object([
      "connector_id": .string(id),
      "receipts": try encodeConnectorJSON(receipts),
    ])
  }

  func connectorTriggerRoutine(id: String, routineID: String, body: JSONValue) async throws -> JSONValue {
    let o = body.objectValue ?? [:]
    let result = try await resolveConnector(id).triggerRoutine(
      routineID: routineID,
      agentID: o["agentID"]?.stringValue ?? o["agent_id"]?.stringValue,
      instruction: o["instruction"]?.stringValue,
      clientMessageID: o["clientMessageId"]?.stringValue,
      callerRole: .admin
    )
    var obj = result.objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }

  func connectorCreateAgent(id: String, parentAgentID: String, body: JSONValue) async throws -> JSONValue {
    guard let o = body.objectValue,
      let name = o["name"]?.stringValue,
      let description = o["description"]?.stringValue,
      let initialMessage = o["initialMessage"]?.stringValue ?? o["task"]?.stringValue
    else {
      throw ArisooError.invalidData("Expected name, description, and initialMessage (or task).")
    }
    let created = try await resolveConnector(id).createAgent(
      parentAgentID: parentAgentID,
      create: ConnectorAgentCreate(
        name: name,
        description: description,
        initialMessage: initialMessage,
        operationId: o["operationId"]?.stringValue,
        title: o["title"]?.stringValue,
        model: o["model"]?.stringValue,
        provider: o["provider"]?.stringValue,
        reasoningEffort: o["reasoningEffort"]?.stringValue
      ),
      callerRole: .admin
    )
    return .object([
      "connector_id": .string(id),
      "agent": created,
    ])
  }

  func connectorCatalog(id: String) async throws -> JSONValue {
    let catalog = try await resolveConnector(id).modelCatalog()
    var obj = try encodeConnectorJSON(catalog).objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }

  func connectorUpdateMCPAccess(id: String, serverID: String, body: JSONValue) async throws -> JSONValue {
    guard let o = body.objectValue,
      let everyone = o["everyone"]?.stringValue
    else {
      throw ArisooError.invalidData("Expected 'everyone' ('none'|'use'|'manage') in request body.")
    }
    let agents = o["agents"]?.arrayValue?.compactMap(\.stringValue) ?? []
    let updated = try await resolveConnector(id).updateMCPAccess(
      serverID: serverID,
      everyone: everyone,
      agents: agents,
      callerRole: .admin
    )
    var obj = try encodeConnectorJSON(updated).objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }

  func connectorTestMCPServer(id: String, serverID: String, body _: JSONValue) async throws -> JSONValue {
    let result = try await resolveConnector(id).testMCPServer(serverID: serverID)
    var obj = try encodeConnectorJSON(result).objectValue ?? [:]
    obj["connector_id"] = .string(id)
    return .object(obj)
  }
}
