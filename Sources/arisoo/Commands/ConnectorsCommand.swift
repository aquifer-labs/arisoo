import ArisooConnectors
import ArisooCore
import Foundation

/// Implements `arisoo connectors` read and gated admin management subcommands.
enum ConnectorsCommand {
  static let supportedSubcommands: [String] = [
    "list", "status", "agents", "routines",
    "overview", "runs", "threads", "mcp", "usage", "pending", "catalog",
    "send", "answer-prompt", "answer-approval",
    "routine-create", "routine-update", "routine-delete",
    "agent-settings", "agent-profile", "agent-instructions",
    "mcp-acl-set", "mcp-test",
  ]

  static func run(args: [String]) async throws {
    guard let sub = args.first else {
      throw ArisooError.invalidConfig(
        "Usage: arisoo connectors <\(supportedSubcommands.joined(separator: "|"))> [--connector id] [--agent id] [--json] [--config path]"
      )
    }
    let rest = Array(args.dropFirst())
    let config = try ArisooCLI.loadConfig(from: rest)
    let asJSON = ArisooCLI.hasFlag("--json", in: rest)
    let registry = ConnectorRegistry.from(config: config)

    switch sub {
    case "list", "status":
      let statuses = await registry.statuses()
      if asJSON {
        try printJSON(statuses)
      } else if statuses.isEmpty {
        print("No connectors configured in arisoo.toml.")
      } else {
        for s in statuses {
          let state = s.available ? "AVAILABLE" : "UNAVAILABLE"
          let access = s.readOnly ? "ro" : "rw"
          print("\(s.id)\t\(s.kind.rawValue)\t\(state)\t\(s.mode.rawValue)\t\(access)\t\(s.detail)")
        }
      }

    case "overview":
      let connector = try resolveConnector(registry: registry, args: rest)
      let ov = try await connector.overview()
      if asJSON {
        try printJSON(ov)
      } else {
        print("connector=\(connector.id) mode=\(ov.status.mode.rawValue) control=\(ov.controlState)")
        print("agents=\(ov.counts.agents) routines=\(ov.counts.activeRoutines)/\(ov.counts.routines) runs=\(ov.counts.runs) failed=\(ov.counts.failedRuns) mcp=\(ov.counts.mcpServers) threads=\(ov.counts.threads)")
      }

    case "agents":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agents = try await connector.listAgents()
      if asJSON {
        try printJSON(agents)
      } else if agents.isEmpty {
        print("No agents reported by connector '\(connector.id)'.")
      } else {
        for a in agents {
          print("\(a.id)\t\(a.name)\t\(a.model ?? "-")\t\(a.source.rawValue)")
        }
      }

    case "routines":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = ArisooCLI.flag("--agent", in: rest)
      let routines = try await connector.listRoutines(agentID: agentID)
      if asJSON {
        try printJSON(routines)
      } else if routines.isEmpty {
        print("No routines reported by connector '\(connector.id)'.")
      } else {
        for r in routines {
          let state = r.active ? "active" : "paused"
          print("\(r.agentID)\t\(r.id)\t\(state)\t\(r.name)\t\(r.source.rawValue)")
        }
      }

    case "runs":
      let connector = try resolveConnector(registry: registry, args: rest)
      let routineID = ArisooCLI.flag("--routine", in: rest)
      let agentID = ArisooCLI.flag("--agent", in: rest)
      let limit = ArisooCLI.flag("--limit", in: rest).flatMap(Int.init) ?? 50
      let runs = try await connector.listRuns(routineID: routineID, agentID: agentID, limit: limit)
      if asJSON {
        try printJSON(runs)
      } else {
        for r in runs {
          print("\(r.id)\t\(r.agentID)\t\(r.routineName)\t\(r.status)\t\(r.createdAt ?? "-")")
        }
      }

    case "threads":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = ArisooCLI.flag("--agent", in: rest)
      let limit = ArisooCLI.flag("--limit", in: rest).flatMap(Int.init) ?? 30
      let threads = try await connector.listThreads(agentID: agentID, limit: limit)
      if asJSON {
        try printJSON(threads)
      } else {
        for t in threads {
          print("\(t.id)\t\(t.agentID)\t\(t.title)\t\(t.updatedAt ?? "-")")
        }
      }

    case "mcp":
      let connector = try resolveConnector(registry: registry, args: rest)
      let report = try await connector.listMCPServers()
      if asJSON {
        try printJSON(report)
      } else {
        for s in report.servers {
          print("\(s.id)\t\(s.transport)\t\(s.enabled ? "enabled" : "disabled")\t\(s.everyone ?? "-")\t\(s.name)")
        }
      }

    case "usage":
      let connector = try resolveConnector(registry: registry, args: rest)
      let days = ArisooCLI.flag("--days", in: rest).flatMap(Int.init) ?? 30
      let report = try await connector.usage(days: days)
      if asJSON {
        try printJSON(report)
      } else {
        let w = report.windows["\(days)d"] ?? report.windows["30d"] ?? ConnectorUsageTotals()
        print(String(format: "days=%d cost_usd=%.4f requests=%d in=%d out=%d", report.days, w.costUsd, w.requestCount, w.inputTokens, w.outputTokens))
      }

    case "pending":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = try requireFlag("--agent", in: rest)
      let pending = try await connector.listPending(agentID: agentID)
      print(try pending.jsonString(prettyPrinted: asJSON || true))

    case "catalog":
      let connector = try resolveConnector(registry: registry, args: rest)
      let catalog = try await connector.modelCatalog()
      if asJSON {
        try printJSON(catalog)
      } else {
        for p in catalog.providers {
          print("\(p.id)\t\(p.enabled ? "enabled" : "disabled")\t\(p.models.count) models")
        }
      }

    case "send":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = try requireFlag("--agent", in: rest)
      let text = try requireFlag("--text", in: rest)
      let clientID = ArisooCLI.flag("--client-message-id", in: rest)
      let res = try await connector.sendAgentMessage(
        agentID: agentID, text: text, clientMessageID: clientID, callerRole: .admin
      )
      print(try res.jsonString(prettyPrinted: true))

    case "answer-prompt":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = try requireFlag("--agent", in: rest)
      let requestID = try requireFlag("--request", in: rest)
      let rawAnswers = try requireFlag("--answers-json", in: rest)
      let parsed = try parseAnswersMap(rawAnswers)
      let res = try await connector.answerPrompt(
        agentID: agentID, requestID: requestID, answers: parsed, callerRole: .admin
      )
      print(try res.jsonString(prettyPrinted: true))

    case "answer-approval":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = try requireFlag("--agent", in: rest)
      let requestID = try requireFlag("--request", in: rest)
      let decision = try requireFlag("--decision", in: rest)
      let res = try await connector.answerApproval(
        agentID: agentID, requestID: requestID, decision: decision, callerRole: .admin
      )
      print(try res.jsonString(prettyPrinted: true))

    case "routine-create":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = try requireFlag("--agent", in: rest)
      let name = try requireFlag("--name", in: rest)
      let instruction = try requireFlag("--instruction", in: rest)
      let schedRaw = try requireFlag("--schedule-json", in: rest)
      let schedule = try JSONValue.parse(data: Data(schedRaw.utf8))
      let active = ArisooCLI.flag("--active", in: rest).map { $0.lowercased() != "false" && $0 != "0" } ?? true
      let timezone = ArisooCLI.flag("--timezone", in: rest)
      let created = try await connector.createRoutine(
        agentID: agentID,
        create: ConnectorRoutineCreate(
          name: name, instruction: instruction, schedule: schedule, active: active, timezone: timezone
        ),
        callerRole: .admin
      )
      try printJSON(created)

    case "routine-update":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = try requireFlag("--agent", in: rest)
      let routineID = try requireFlag("--routine", in: rest)
      let name = ArisooCLI.flag("--name", in: rest)
      let instruction = ArisooCLI.flag("--instruction", in: rest)
      let active = ArisooCLI.flag("--active", in: rest).map { $0.lowercased() != "false" && $0 != "0" }
      let timezone = ArisooCLI.flag("--timezone", in: rest)
      let schedule: JSONValue? = try ArisooCLI.flag("--schedule-json", in: rest).map {
        try JSONValue.parse(data: Data($0.utf8))
      }
      let updated = try await connector.updateRoutine(
        agentID: agentID,
        routineID: routineID,
        update: ConnectorRoutineUpdate(
          name: name, instruction: instruction, active: active, timezone: timezone, schedule: schedule
        ),
        callerRole: .admin
      )
      try printJSON(updated)

    case "routine-delete":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = try requireFlag("--agent", in: rest)
      let routineID = try requireFlag("--routine", in: rest)
      try await connector.deleteRoutine(agentID: agentID, routineID: routineID, callerRole: .admin)
      print(try JSONValue.object(["ok": .bool(true), "deleted": .string(routineID)]).jsonString(prettyPrinted: true))

    case "agent-settings":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = try requireFlag("--agent", in: rest)
      let model = ArisooCLI.flag("--model", in: rest)
      let provider = ArisooCLI.flag("--provider", in: rest)
      let effort = ArisooCLI.flag("--effort", in: rest)
      let res = try await connector.updateAgentSettings(
        agentID: agentID,
        update: ConnectorAgentSettingsUpdate(model: model, provider: provider, reasoningEffort: effort),
        callerRole: .admin
      )
      print(try res.jsonString(prettyPrinted: true))

    case "agent-profile":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = try requireFlag("--agent", in: rest)
      let name = ArisooCLI.flag("--name", in: rest)
      let title = ArisooCLI.flag("--title", in: rest)
      let desc = ArisooCLI.flag("--description", in: rest)
      let res = try await connector.updateAgentProfile(
        agentID: agentID,
        update: ConnectorAgentProfileUpdate(name: name, title: title, description: desc),
        callerRole: .admin
      )
      print(try res.jsonString(prettyPrinted: true))

    case "agent-instructions":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agentID = try requireFlag("--agent", in: rest)
      if let text = ArisooCLI.flag("--text", in: rest) {
        let updated = try await connector.setAgentInstructions(agentID: agentID, text: text, callerRole: .admin)
        try printJSON(updated)
      } else if let filePath = ArisooCLI.flag("--file", in: rest) {
        let content = try String(contentsOfFile: (filePath as NSString).expandingTildeInPath, encoding: .utf8)
        let updated = try await connector.setAgentInstructions(agentID: agentID, text: content, callerRole: .admin)
        try printJSON(updated)
      } else {
        let instr = try await connector.getAgentInstructions(agentID: agentID)
        if asJSON {
          try printJSON(instr)
        } else {
          print(instr.text)
        }
      }

    case "mcp-acl-set":
      let connector = try resolveConnector(registry: registry, args: rest)
      let serverID = try requireFlag("--server", in: rest)
      let everyone = try requireFlag("--everyone", in: rest)
      let agentsRaw = ArisooCLI.flag("--agents", in: rest) ?? ""
      let agents = agentsRaw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      let report = try await connector.updateMCPAccess(
        serverID: serverID, everyone: everyone, agents: agents, callerRole: .admin
      )
      try printJSON(report)

    case "mcp-test":
      let connector = try resolveConnector(registry: registry, args: rest)
      let serverID = try requireFlag("--server", in: rest)
      let result = try await connector.testMCPServer(serverID: serverID)
      try printJSON(result)

    default:
      throw ArisooError.invalidConfig(
        "Unknown connectors subcommand '\(sub)'. Use: \(supportedSubcommands.joined(separator: ", "))."
      )
    }
  }

  static func parseAnswersMap(_ raw: String) throws -> [String: [String]] {
    let json = try JSONValue.parse(data: Data(raw.utf8))
    guard let obj = json.objectValue else {
      throw ArisooError.invalidData("--answers-json must be a JSON object mapping questionId to string array.")
    }
    var out: [String: [String]] = [:]
    for (k, v) in obj {
      if let arr = v.arrayValue {
        out[k] = arr.compactMap(\.stringValue)
      } else if let s = v.stringValue {
        out[k] = [s]
      } else {
        throw ArisooError.invalidData("Answer for '\(k)' must be a string or array of strings.")
      }
    }
    return out
  }

  private static func requireFlag(_ name: String, in args: [String]) throws -> String {
    guard let val = ArisooCLI.flag(name, in: args), !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw ArisooError.invalidConfig("Missing required flag \(name) <value>.")
    }
    return val
  }

  private static func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    let data = try encoder.encode(value)
    print(String(decoding: data, as: UTF8.self))
  }

  private static func resolveConnector(
    registry: ConnectorRegistry,
    args: [String]
  ) throws -> any AgentRuntimeConnector {
    if let explicitID = ArisooCLI.flag("--connector", in: args) {
      guard let c = registry.connector(id: explicitID) else {
        throw ArisooError.notFound("Connector '\(explicitID)' is not configured or enabled.")
      }
      return c
    }
    let all = registry.all()
    guard let first = all.first else {
      throw ArisooError.notFound("No connectors configured in arisoo.toml.")
    }
    if all.count > 1 {
      throw ArisooError.invalidConfig(
        "Multiple connectors configured; specify --connector <id>."
      )
    }
    return first
  }
}
