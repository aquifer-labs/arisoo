import ArisooConnectors
import ArisooCore
import Foundation

/// Implements `arisoo connectors list|status|agents|routines`.
enum ConnectorsCommand {
  static func run(args: [String]) async throws {
    guard let sub = args.first else {
      throw ArisooError.invalidConfig(
        "Usage: arisoo connectors <list|status|agents|routines> [--connector id] [--agent id] [--json] [--config path]"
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
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(statuses)
        print(String(decoding: data, as: UTF8.self))
      } else if statuses.isEmpty {
        print("No connectors configured in arisoo.toml.")
      } else {
        for s in statuses {
          let state = s.available ? "AVAILABLE" : "UNAVAILABLE"
          let access = s.readOnly ? "ro" : "rw"
          print("\(s.id)\t\(s.kind.rawValue)\t\(state)\t\(s.mode.rawValue)\t\(access)\t\(s.detail)")
        }
      }

    case "agents":
      let connector = try resolveConnector(registry: registry, args: rest)
      let agents = try await connector.listAgents()
      if asJSON {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(agents), as: UTF8.self))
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
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(decoding: try encoder.encode(routines), as: UTF8.self))
      } else if routines.isEmpty {
        print("No routines reported by connector '\(connector.id)'.")
      } else {
        for r in routines {
          let state = r.active ? "active" : "paused"
          print("\(r.agentID)\t\(r.id)\t\(state)\t\(r.name)\t\(r.source.rawValue)")
        }
      }

    default:
      throw ArisooError.invalidConfig(
        "Unknown connectors subcommand '\(sub)'. Use: list, status, agents, routines."
      )
    }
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
