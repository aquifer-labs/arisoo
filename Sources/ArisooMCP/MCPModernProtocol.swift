import ArisooCore
import Foundation

/// Read-only skill descriptor exposed via MCP `2026-07-28` `skills/*` and `skill://` resources.
public struct MCPSkill: Sendable, Codable, Equatable {
  public let name: String
  public let description: String
  public let content: String
  public let uri: String

  public init(name: String, description: String, content: String, uri: String? = nil) {
    self.name = name
    self.description = description
    self.content = content
    self.uri = uri ?? "skill://\(name)/SKILL.md"
  }

  public var summaryJSON: JSONValue {
    .object([
      "name": .string(name),
      "description": .string(description),
      "uri": .string(uri),
    ])
  }

  public var detailJSON: JSONValue {
    .object([
      "name": .string(name),
      "description": .string(description),
      "uri": .string(uri),
      "content": .string(content),
    ])
  }
}

/// Lifecycle state for an MCP `2026-07-28` background task (`io.modelcontextprotocol/tasks`).
public enum MCPTaskStatus: String, Sendable, Codable, CaseIterable {
  case pending
  case running
  case completed
  case failed
  case cancelled

  public var isTerminal: Bool {
    switch self {
    case .completed, .failed, .cancelled: true
    case .pending, .running: false
    }
  }
}

/// Snapshot of a tracked MCP task.
public struct MCPTaskRecord: Sendable, Codable, Equatable {
  public let id: String
  public let method: String
  public let status: MCPTaskStatus
  public let summary: String?
  public let error: String?
  public let updatedAt: Date

  public init(
    id: String,
    method: String,
    status: MCPTaskStatus,
    summary: String? = nil,
    error: String? = nil,
    updatedAt: Date = .now
  ) {
    self.id = id
    self.method = method
    self.status = status
    self.summary = summary
    self.error = error
    self.updatedAt = updatedAt
  }

  public var jsonValue: JSONValue {
    var dict: [String: JSONValue] = [
      "id": .string(id),
      "method": .string(method),
      "status": .string(status.rawValue),
      "updatedAt": .string(ISO8601DateFormatter().string(from: updatedAt)),
    ]
    if let summary { dict["summary"] = .string(summary) }
    if let error { dict["error"] = .string(error) }
    return .object(dict)
  }
}

/// Thread-safe in-memory task registry for MCP `2026-07-28` `tasks/*` endpoints.
public actor MCPTaskStore {
  private var tasks: [String: MCPTaskRecord] = [:]

  public init() {}

  @discardableResult
  public func create(
    id: String = UUID().uuidString,
    method: String,
    status: MCPTaskStatus = .pending,
    summary: String? = nil
  ) -> MCPTaskRecord {
    let record = MCPTaskRecord(id: id, method: method, status: status, summary: summary)
    tasks[id] = record
    return record
  }

  public func get(id: String) -> MCPTaskRecord? {
    tasks[id]
  }

  public func list() -> [MCPTaskRecord] {
    tasks.values.sorted { $0.id < $1.id }
  }

  public func update(
    id: String,
    status: MCPTaskStatus?,
    summary: String?,
    error: String? = nil
  ) throws -> MCPTaskRecord {
    guard let existing = tasks[id] else {
      throw ArisooError.notFound("Unknown task '\(id)'.")
    }
    if existing.status.isTerminal {
      throw ArisooError.invalidData("Task '\(id)' is already in terminal state '\(existing.status.rawValue)'.")
    }
    let updated = MCPTaskRecord(
      id: existing.id,
      method: existing.method,
      status: status ?? existing.status,
      summary: summary ?? existing.summary,
      error: error ?? existing.error,
      updatedAt: .now
    )
    tasks[id] = updated
    return updated
  }

  public func cancel(id: String) throws -> MCPTaskRecord {
    guard let existing = tasks[id] else {
      throw ArisooError.notFound("Unknown task '\(id)'.")
    }
    if existing.status.isTerminal {
      return existing
    }
    let cancelled = MCPTaskRecord(
      id: existing.id,
      method: existing.method,
      status: .cancelled,
      summary: existing.summary,
      error: existing.error,
      updatedAt: .now
    )
    tasks[id] = cancelled
    return cancelled
  }
}
