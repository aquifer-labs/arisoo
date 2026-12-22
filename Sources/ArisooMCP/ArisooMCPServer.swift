import ArisooCore
import ArisooSQL
import Foundation

/// Controls whether mutation tools are available.
public enum MCPMode: String, Sendable {
  case readOnly = "readonly"
  case author
}

/// Supplies tenant-scoped discovery, query, and author operations to the MCP server.
public protocol ArisooMCPBackend: Sendable {
  var tenant: TenantScope { get }
  var executor: any QueryExecutor { get }

  func catalog(
    schema: String?, search: String?, includeColumns: Bool, includeFreshness: Bool
  ) async throws -> String
  func freshness(onlyStale: Bool, domain: String?) async throws -> [FreshnessStatus]
  func lineage(model: String, direction: String) async throws -> JSONValue
  func runs(job: String?, status: String?, limit: Int) async throws -> [JobRunRecord]
  func sources() async throws -> [FederationSource]
  func proposeModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue
  func applyModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue
  func triggerJob(jobID: String) async throws -> JobRunRecord
}

/// Stateless MCP request handling shared by stdio and loopback HTTP.
public struct ArisooMCPServer: Sendable {
  public static let supportedProtocolVersions = ["2025-03-26", "2024-11-05"]
  public static let maximumMessageBytes = 4 * 1024 * 1024

  public let mode: MCPMode
  public let compatLegacyTools: Bool
  private let backend: any ArisooMCPBackend
  private let deniedCatalogPrefixes: [String]
  private let sharedCatalogAlias: String
  private let sharedAllowedSchemas: [String]

  public init(
    backend: any ArisooMCPBackend,
    mode: MCPMode = .readOnly,
    deniedCatalogPrefixes: [String] = [],
    sharedCatalogAlias: String = "lake",
    sharedAllowedSchemas: [String] = [],
    compatLegacyTools: Bool = false
  ) {
    self.backend = backend
    self.mode = mode
    self.deniedCatalogPrefixes = deniedCatalogPrefixes
    self.sharedCatalogAlias = sharedCatalogAlias
    self.sharedAllowedSchemas = sharedAllowedSchemas
    self.compatLegacyTools = compatLegacyTools
  }

  /// Handles a UTF-8 JSON-RPC frame, returning nil for notifications and client responses.
  public func handle(_ data: Data) async -> Data? {
    guard data.count <= Self.maximumMessageBytes else {
      return try? Self.rpcError(-32600, "Message too large.").encoded()
    }
    guard let request = try? JSONValue.parse(data: data) else {
      return try? Self.rpcError(-32700, "Parse error.").encoded()
    }

    let reply: JSONValue?
    if case .array(let batch) = request, !batch.isEmpty {
      var responses: [JSONValue] = []
      for item in batch {
        if let result = await handleRequest(item) { responses.append(result) }
      }
      reply = responses.isEmpty ? nil : .array(responses)
    } else {
      reply = await handleRequest(request)
    }
    guard let reply else { return nil }
    if let encoded = try? reply.encoded(), encoded.count <= Self.maximumMessageBytes {
      return encoded
    }
    return try? Self.rpcError(-32603, "Response could not be encoded within the limit.").encoded()
  }

  private func handleRequest(_ request: JSONValue) async -> JSONValue? {
    guard let fields = request.objectValue else {
      return Self.rpcError(-32600, "Invalid request.")
    }
    guard let id = fields["id"] else { return nil }
    if fields["method"] == nil, fields["jsonrpc"] == .string("2.0"),
      fields["result"] != nil || fields["error"] != nil
    {
      return nil
    }
    guard id.isValidRequestID, fields["jsonrpc"] == .string("2.0"),
      let method = fields["method"]?.stringValue
    else {
      return Self.rpcError(-32600, "Invalid request.")
    }
    let params = fields["params"]?.objectValue ?? [:]
    if fields["params"] != nil, fields["params"]?.objectValue == nil {
      return Self.rpcError(-32602, "Expected params object.", id: id)
    }

    let result: JSONValue
    switch method {
    case "initialize":
      let requested = params["protocolVersion"]?.stringValue ?? ""
      let versions = Self.supportedProtocolVersions
      let version = versions.contains(requested) ? requested : versions[0]
      result = .object([
        "protocolVersion": .string(version),
        "capabilities": .object(["tools": .object([:])]),
        "serverInfo": .object(["name": .string("arisoo"), "version": .string(ArisooVersion.current)]),
      ])
    case "ping":
      result = .object([:])
    case "tools/list":
      var defs = Tool.allCases.filter { mode == .author || !$0.requiresAuthor }.map(\.definition)
      if compatLegacyTools {
        defs.append(contentsOf: Self.legacyToolDefinitions)
      }
      result = .object(["tools": .array(defs)])
    case "tools/call":
      guard let name = params["name"]?.stringValue else {
        return Self.rpcError(-32602, "Unknown tool.", id: id)
      }
      let resolved: (Tool, [String: JSONValue])?
      if let tool = Tool(rawValue: name) {
        resolved = (tool, params["arguments"]?.objectValue ?? [:])
      } else if compatLegacyTools, let mapped = Self.mapLegacyCall(name, params["arguments"]?.objectValue ?? [:]) {
        resolved = mapped
      } else {
        resolved = nil
      }
      guard let (tool, rawArgs) = resolved else {
        return Self.rpcError(-32602, "Unknown tool.", id: id)
      }
      if mode == .readOnly, tool.requiresAuthor {
        result = Self.content("Tool requires author mode.", isError: true)
      } else {
        do {
          if let value = params["arguments"], value.objectValue == nil {
            throw ArisooError.invalidData("Expected tool arguments object.")
          }
          let arguments = Arguments(values: rawArgs)
          result = Self.content(try await call(tool, arguments))
        } catch {
          result = Self.content(error.localizedDescription, isError: true)
        }
      }
    default:
      return Self.rpcError(-32601, "Method not found.", id: id)
    }
    return .object(["jsonrpc": .string("2.0"), "id": id, "result": result])
  }

  private func call(_ tool: Tool, _ args: Arguments) async throws -> String {
    let tenant = backend.tenant
    if case .tenant(let identifier) = tenant {
      try SQLReadOnlyGuard.validateTenantIdentifier(identifier)
    }
    switch tool {
    case .catalog:
      return try await backend.catalog(
        schema: args.value("schema", as: \.stringValue),
        search: args.value("search", as: \.stringValue),
        includeColumns: args.value("include_columns", as: \.boolValue) ?? true,
        includeFreshness: args.value("include_freshness", as: \.boolValue) ?? true
      )
    case .query:
      let rawSQL = try args.requiredString("sql")
      let compiled = try ArisooSQLCompiler.compile(rawSQL)
      try SQLReadOnlyGuard.validate(
        compiled.sql,
        deniedCatalogPrefixes: deniedCatalogPrefixes,
        tenant: tenant,
        sharedCatalogAlias: sharedCatalogAlias,
        sharedAllowedSchemas: sharedAllowedSchemas
      )
      let formatName = try args.value("format", as: \.stringValue) ?? OutputFormat.tsv.rawValue
      guard let format = OutputFormat(rawValue: formatName) else {
        throw ArisooError.invalidData("Unknown query format.")
      }
      let budget = try QueryBudget.clampedMCP(
        maxRows: args.value("max_rows", as: \.intValue),
        timeoutSeconds: args.value("timeout_sec", as: \.doubleValue)
      )
      let table = try await backend.executor.query(compiled.sql, budget: budget)
      return try CompactFormatter.format(table, as: format, maxBytes: budget.maxBytes)
    case .freshness:
      let records = try await backend.freshness(
        onlyStale: args.value("only_stale", as: \.boolValue) ?? false,
        domain: args.value("domain", as: \.stringValue)
      )
      return try JSONValue.from(records).jsonString()
    case .lineage:
      let direction = try args.value("direction", as: \.stringValue) ?? "both"
      guard Tool.directions.contains(direction) else {
        throw ArisooError.invalidData("Direction must be upstream, downstream, or both.")
      }
      return try await backend.lineage(
        model: args.requiredString("model"), direction: direction
      ).jsonString()
    case .runs:
      let limit = try args.value("limit", as: \.intValue) ?? 50
      let records = try await backend.runs(
        job: args.value("job", as: \.stringValue),
        status: args.value("status", as: \.stringValue),
        limit: min(max(1, limit), QueryBudget.mcpMaxRows)
      )
      return try JSONValue.from(records).jsonString()
    case .sources:
      let sources = try await backend.sources()
      // Source connection strings and secret references can carry credentials.
      return try JSONValue.array(sources.map {
        .object([
          "name": .string($0.name), "kind": .string($0.kind.rawValue),
          "readonly": .bool($0.readOnly),
        ])
      }).jsonString()
    case .proposeModel, .applyModel:
      let name = try args.requiredString("name")
      let sql = try args.requiredString("sql")
      let kind = try args.value("kind", as: \.stringValue) ?? ModelKind.view.rawValue
      guard ModelKind(rawValue: kind) != nil else {
        throw ArisooError.invalidData("Unknown model kind.")
      }
      let doc = try args.value("doc", as: \.stringValue)
      let result: JSONValue
      if tool == .proposeModel {
        result = try await backend.proposeModel(name: name, sql: sql, kind: kind, doc: doc)
      } else {
        result = try await backend.applyModel(name: name, sql: sql, kind: kind, doc: doc)
      }
      return try result.jsonString()
    case .trigger:
      let record = try await backend.triggerJob(jobID: args.requiredString("job_id"))
      return try JSONValue.from(record).jsonString()
    }
  }

  private static func content(_ text: String, isError: Bool = false) -> JSONValue {
    var result: [String: JSONValue] = [
      "content": .array([.object(["type": .string("text"), "text": .string(text)])]),
    ]
    if isError { result["isError"] = .bool(true) }
    return .object(result)
  }

  private static let legacyToolDefinitions: [JSONValue] = [
    .object([
      "name": .string("execute_query"),
      "description": .string("Legacy read-only alias for arisoo_query."),
      "inputSchema": .object([
        "type": .string("object"),
        "properties": .object([
          "sql": .object(["type": .string("string")]),
          "max_rows": .object(["type": .string("integer")]),
        ]),
        "required": .array([.string("sql")]),
      ]),
    ]),
    .object([
      "name": .string("list_tables"),
      "description": .string("Legacy alias for arisoo_catalog (tables only)."),
      "inputSchema": .object([
        "type": .string("object"),
        "properties": .object(["schema": .object(["type": .string("string")])]),
      ]),
    ]),
    .object([
      "name": .string("list_columns"),
      "description": .string("Legacy alias for arisoo_catalog (with columns)."),
      "inputSchema": .object([
        "type": .string("object"),
        "properties": .object([
          "schema": .object(["type": .string("string")]),
          "table": .object(["type": .string("string")]),
        ]),
        "required": .array([.string("schema"), .string("table")]),
      ]),
    ]),
  ]

  private static func mapLegacyCall(
    _ name: String,
    _ args: [String: JSONValue]
  ) -> (Tool, [String: JSONValue])? {
    switch name {
    case "execute_query":
      var mapped: [String: JSONValue] = [:]
      if let sql = args["sql"] { mapped["sql"] = sql }
      if let maxRows = args["max_rows"] { mapped["max_rows"] = maxRows }
      return (.query, mapped)
    case "list_tables":
      var mapped: [String: JSONValue] = [
        "include_columns": .bool(false),
        "include_freshness": .bool(false),
      ]
      if let schema = args["schema"] { mapped["schema"] = schema }
      return (.catalog, mapped)
    case "list_columns":
      var mapped: [String: JSONValue] = [
        "include_columns": .bool(true),
        "include_freshness": .bool(false),
      ]
      if let schema = args["schema"] { mapped["schema"] = schema }
      if let table = args["table"] { mapped["search"] = table }
      return (.catalog, mapped)
    default:
      return nil
    }
  }

  private static func rpcError(
    _ code: Int64, _ message: String, id: JSONValue = .null
  ) -> JSONValue {
    .object([
      "jsonrpc": .string("2.0"),
      "id": id,
      "error": .object(["code": .integer(code), "message": .string(message)]),
    ])
  }
}

private struct Arguments {
  let values: [String: JSONValue]

  func value<T>(_ name: String, as projection: KeyPath<JSONValue, T?>) throws -> T? {
    guard let value = values[name] else { return nil }
    guard let typed = value[keyPath: projection] else {
      throw ArisooError.invalidData("Invalid \(name) argument.")
    }
    return typed
  }

  func requiredString(_ name: String) throws -> String {
    guard let value = try value(name, as: \.stringValue),
      !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      throw ArisooError.invalidData("Expected a non-empty \(name) argument.")
    }
    return value
  }
}

private enum Tool: String, CaseIterable {
  case catalog = "arisoo_catalog"
  case query = "arisoo_query"
  case freshness = "arisoo_freshness"
  case lineage = "arisoo_lineage"
  case runs = "arisoo_runs"
  case sources = "arisoo_sources"
  case proposeModel = "arisoo_propose_model"
  case applyModel = "arisoo_apply_model"
  case trigger = "arisoo_trigger"

  static let directions = ["upstream", "downstream", "both"]

  var requiresAuthor: Bool {
    switch self {
    case .proposeModel, .applyModel, .trigger: true
    default: false
    }
  }

  var definition: JSONValue {
    let string = Self.property("string")
    let bool = Self.property("boolean")
    let description: String
    let properties: [String: JSONValue]
    let required: [String]
    switch self {
    case .catalog:
      description = "Discover schemas, tables, columns, docs and freshness."
      properties = [
        "schema": string, "search": string, "include_columns": bool, "include_freshness": bool,
      ]
      required = []
    case .query:
      description = "Run a bounded read-only SQL query."
      properties = [
        "sql": string,
        "format": Self.property("string", choices: OutputFormat.allCases.map(\.rawValue)),
        "max_rows": Self.property("integer", defaultValue: .integer(50), maximum: .integer(500)),
        "timeout_sec": Self.property("number", defaultValue: .integer(15), maximum: .integer(60)),
      ]
      required = ["sql"]
    case .freshness:
      description = "Check model freshness."
      properties = ["only_stale": bool, "domain": string]
      required = []
    case .lineage:
      description = "Trace model dependencies."
      properties = ["model": string, "direction": Self.property("string", choices: Self.directions)]
      required = ["model"]
    case .runs:
      description = "List recent job runs."
      properties = ["job": string, "status": string, "limit": Self.property("integer")]
      required = []
    case .sources:
      description = "List federated sources."
      properties = [:]
      required = []
    case .proposeModel, .applyModel:
      description = self == .proposeModel ? "Validate a model proposal." : "Apply a model change."
      properties = [
        "name": string, "sql": string, "doc": string,
        "kind": Self.property("string", choices: ModelKind.allCases.map(\.rawValue)),
      ]
      required = ["name", "sql"]
    case .trigger:
      description = "Trigger a job."
      properties = ["job_id": string]
      required = ["job_id"]
    }

    var schema: [String: JSONValue] = ["type": .string("object"), "properties": .object(properties)]
    if !required.isEmpty { schema["required"] = .array(required.map(JSONValue.string)) }
    return .object([
      "name": .string(rawValue), "description": .string(description),
      "inputSchema": .object(schema),
    ])
  }

  private static func property(
    _ type: String,
    choices: [String] = [],
    defaultValue: JSONValue? = nil,
    maximum: JSONValue? = nil
  ) -> JSONValue {
    var schema: [String: JSONValue] = ["type": .string(type)]
    if !choices.isEmpty { schema["enum"] = .array(choices.map(JSONValue.string)) }
    schema["default"] = defaultValue
    schema["maximum"] = maximum
    return .object(schema)
  }
}
