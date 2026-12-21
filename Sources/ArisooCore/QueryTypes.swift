import Foundation

/// Errors thrown across Arisoo modules.
public enum ArisooError: Error, Sendable, LocalizedError, Equatable {
  case invalidConfig(String)
  case invalidData(String)
  case invalidSQL(String)
  case securityViolation(String)
  case secretNotFound(String)
  case databaseError(String)
  case timeout(String)
  case notFound(String)
  case executionFailed(String)
  case tenantViolation(String)

  public var errorDescription: String? {
    switch self {
    case .invalidConfig(let message): "Invalid config: \(message)"
    case .invalidData(let message): "Invalid data: \(message)"
    case .invalidSQL(let message): "Invalid SQL: \(message)"
    case .securityViolation(let message): "Security violation: \(message)"
    case .secretNotFound(let name): "Secret not found: \(name)"
    case .databaseError(let message): "Database error: \(message)"
    case .timeout(let message): "Timeout: \(message)"
    case .notFound(let message): "Not found: \(message)"
    case .executionFailed(let message): "Execution failed: \(message)"
    case .tenantViolation(let message): "Tenant violation: \(message)"
    }
  }
}

/// Column metadata returned by `QueryExecutor`.
public struct ColumnMeta: Sendable, Codable, Equatable {
  public let name: String
  public let type: String

  public init(name: String, type: String) {
    self.name = name
    self.type = type
  }
}

/// Typed cell value decoded from DuckDB vectors.
public enum CellValue: Sendable, Equatable {
  case null
  case bool(Bool)
  case int64(Int64)
  case double(Double)
  case string(String)

  public var textRepresentation: String {
    switch self {
    case .null: ""
    case .bool(let value): value ? "true" : "false"
    case .int64(let value): String(value)
    case .double(let value):
      if value.isFinite, value.rounded() == value, abs(value) < 1e15 {
        String(format: "%.0f", value)
      } else {
        String(value)
      }
    case .string(let value): value
    }
  }

  public var jsonValue: JSONValue {
    switch self {
    case .null: .null
    case .bool(let value): .bool(value)
    case .int64(let value): .integer(value)
    case .double(let value):
      value.isFinite ? .number(value) : .string(String(value))
    case .string(let value): .string(value)
    }
  }
}

/// Query execution budget protecting agent context windows and host RAM.
public struct QueryBudget: Sendable, Equatable {
  public let maxRows: Int
  public let maxBytes: Int
  public let timeoutSeconds: Double

  public static let mcpDefault = QueryBudget(maxRows: 50, maxBytes: 16_384, timeoutSeconds: 15)
  public static let mcpMaxRows = 500
  public static let mcpMaxBytes = 65_536
  public static let internalDefault = QueryBudget(
    maxRows: 100_000,
    maxBytes: 64 * 1024 * 1024,
    timeoutSeconds: 300
  )

  public init(maxRows: Int, maxBytes: Int, timeoutSeconds: Double) {
    self.maxRows = max(1, maxRows)
    self.maxBytes = max(128, maxBytes)
    self.timeoutSeconds = max(0.05, timeoutSeconds)
  }

  /// Clamps user/agent-supplied values to hard MCP ceilings.
  public static func clampedMCP(
    maxRows: Int?,
    maxBytes: Int? = nil,
    timeoutSeconds: Double? = nil
  ) -> QueryBudget {
    QueryBudget(
      maxRows: min(max(1, maxRows ?? mcpDefault.maxRows), mcpMaxRows),
      maxBytes: min(max(128, maxBytes ?? mcpDefault.maxBytes), mcpMaxBytes),
      timeoutSeconds: min(max(0.1, timeoutSeconds ?? mcpDefault.timeoutSeconds), 60)
    )
  }
}

/// Tabular query output extracted from DuckDB with budget accounting.
public struct QueryTable: Sendable, Equatable {
  public let columns: [ColumnMeta]
  public let rows: [[CellValue]]
  public let truncated: Bool
  public let returnedRows: Int
  public let elapsedMs: Double
  public let estimatedBytes: Int

  public init(
    columns: [ColumnMeta],
    rows: [[CellValue]],
    truncated: Bool,
    elapsedMs: Double,
    estimatedBytes: Int = 0
  ) {
    self.columns = columns
    self.rows = rows
    self.truncated = truncated
    self.returnedRows = rows.count
    self.elapsedMs = elapsedMs
    self.estimatedBytes = estimatedBytes
  }
}

/// Shared execution abstraction so SQL, MCP, and Web modules can execute queries cleanly.
public protocol QueryExecutor: Sendable {
  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable
  func execute(_ sql: String, timeoutSeconds: Double) async throws
}
