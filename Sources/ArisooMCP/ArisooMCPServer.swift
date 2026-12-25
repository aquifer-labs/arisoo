import ArisooCore
import ArisooSQL
import Foundation

/// Controls whether mutation tools are available.
public enum MCPMode: String, Sendable {
  case readOnly = "readonly"
  case author
}

/// Supplies tenant-scoped discovery, query, and author operations to the MCP server.
/// Operations backed by the local semantic catalog and scoped evidence store.
public enum SemanticOperation: String, Sendable {
  case search = "arisoo_semantic_search"
  case get = "arisoo_semantic_get"
  case metric = "arisoo_metric_query"
  case rag = "arisoo_rag_search"
  case ingest = "arisoo_ingest_upsert"
}

public protocol ArisooMCPBackend: Sendable {
  var tenant: TenantScope { get }
  var executor: any QueryExecutor { get }
  func semantic(_ operation: SemanticOperation, arguments: [String: JSONValue]) async throws
    -> JSONValue

  func catalog(
    schema: String?, search: String?, includeColumns: Bool, includeFreshness: Bool
  ) async throws -> String
  func catalog(
    schema: String?, table: String?, search: String?,
    includeColumns: Bool, includeFreshness: Bool
  ) async throws -> String
  func freshness(onlyStale: Bool, domain: String?) async throws -> [FreshnessStatus]
  func lineage(model: String, direction: String) async throws -> JSONValue
  func runs(job: String?, status: String?, limit: Int) async throws -> [JobRunRecord]
  func sources() async throws -> [FederationSource]
  func proposeModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue
  func applyModel(name: String, sql: String, kind: String, doc: String?) async throws -> JSONValue
  func executeWrite(sql: String, dryRun: Bool, reason: String) async throws -> JSONValue
  func triggerJob(jobID: String) async throws -> JobRunRecord
}

public extension ArisooMCPBackend {
  func semantic(_ operation: SemanticOperation, arguments: [String: JSONValue]) async throws
    -> JSONValue
  {
    throw ArisooError.executionFailed("Semantic operations are unavailable.")
  }

  func executeWrite(sql: String, dryRun: Bool, reason: String) async throws -> JSONValue {
    throw ArisooError.executionFailed("Write execution is unavailable.")
  }

  func catalog(
    schema: String?, table: String?, search: String?,
    includeColumns: Bool, includeFreshness: Bool
  ) async throws -> String {
    try await catalog(
      schema: schema, search: search ?? table,
      includeColumns: includeColumns, includeFreshness: includeFreshness)
  }
}

/// Stateless MCP request handling shared by stdio and loopback HTTP.
public struct ArisooMCPServer: Sendable {
  public static let modernProtocolVersion = "2026-07-28"
  public static let legacyProtocolVersions = [
    "2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05",
  ]
  public static let supportedProtocolVersions = legacyProtocolVersions
  public static let unsupportedProtocolVersionCode: Int64 = -32022
  public static let metaProtocolVersionKey = "io.modelcontextprotocol/protocolVersion"
  public static let metaClientCapabilitiesKey = "io.modelcontextprotocol/clientCapabilities"
  public static let cacheableModernMethods = [
    "server/discover", "tools/list", "prompts/list", "resources/list",
    "resources/read", "resources/templates/list", "skills/list", "skills/get",
  ]
  public static let defaultSkills: [MCPSkill] = [
    MCPSkill(
      name: "arisoo-query-safety",
      description: "Read-only DuckDB/DuckLake query guidelines and budget limits.",
      content: """
        # Arisoo Query Safety

        Use `arisoo_catalog` before `arisoo_query`, keep queries bounded (`max_rows <= 500`), \
        and prefer `tsv` or `compact_json` output formats.
        """
    ),
  ]
  public static let maximumMessageBytes = 4 * 1024 * 1024

  public let mode: MCPMode
  public let compatLegacyTools: Bool
  public let profile: MCPAccessProfile?
  private let backend: any ArisooMCPBackend
  private let deniedCatalogPrefixes: [String]
  private let tenantCatalogAlias: String?
  private let sharedCatalogAlias: String
  private let sharedAllowedSchemas: [String]
  private let allowSharedWrite: Bool
  private let skills: [MCPSkill]
  private let taskStore: MCPTaskStore

  public init(
    backend: any ArisooMCPBackend,
    mode: MCPMode = .readOnly,
    deniedCatalogPrefixes: [String] = [],
    tenantCatalogAlias: String? = nil,
    sharedCatalogAlias: String = "lake",
    sharedAllowedSchemas: [String] = [],
    compatLegacyTools: Bool = false,
    allowSharedWrite: Bool = false,
    profile: MCPAccessProfile? = nil,
    skills: [MCPSkill] = ArisooMCPServer.defaultSkills,
    taskStore: MCPTaskStore = MCPTaskStore()
  ) {
    self.backend = backend
    self.profile = profile
    if let profile {
      self.mode = profile.mode.allowsAuthorTools ? .author : .readOnly
      self.compatLegacyTools = compatLegacyTools || profile.compatDucklakeRO
      self.allowSharedWrite = allowSharedWrite || profile.allowSharedWrite
    } else {
      self.mode = mode
      self.compatLegacyTools = compatLegacyTools
      self.allowSharedWrite = allowSharedWrite
    }
    self.deniedCatalogPrefixes = deniedCatalogPrefixes
    self.tenantCatalogAlias = tenantCatalogAlias
    self.sharedCatalogAlias = sharedCatalogAlias
    self.sharedAllowedSchemas = sharedAllowedSchemas
    self.skills = skills
    self.taskStore = taskStore
  }

  private var effectiveDefaultCatalog: String {
    if case .tenant = backend.tenant, let tenantCatalogAlias {
      return tenantCatalogAlias
    }
    return sharedCatalogAlias
  }

  private func allowsTool(name: String, canonical: Tool) -> Bool {
    if let profile {
      return profile.allowsTool(name) && profile.allowsTool(canonical.rawValue)
    }
    return mode == .author || !canonical.requiresAuthor
  }

  /// Handles a UTF-8 JSON-RPC frame, returning nil for notifications and client responses.
  public func handle(_ data: Data) async -> Data? {
    await handle(data, protocolVersionHeader: nil)
  }

  /// Handles a UTF-8 JSON-RPC frame with an optional `MCP-Protocol-Version` header value.
  public func handle(_ data: Data, protocolVersionHeader: String?) async -> Data? {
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
        if let result = await handleRequest(item, protocolVersionHeader: protocolVersionHeader) {
          responses.append(result)
        }
      }
      reply = responses.isEmpty ? nil : .array(responses)
    } else {
      reply = await handleRequest(request, protocolVersionHeader: protocolVersionHeader)
    }
    guard let reply else { return nil }
    if let encoded = try? reply.encoded(), encoded.count <= Self.maximumMessageBytes {
      return encoded
    }
    return try? Self.rpcError(-32603, "Response could not be encoded within the limit.").encoded()
  }

  private func handleRequest(
    _ request: JSONValue,
    protocolVersionHeader: String?
  ) async -> JSONValue? {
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
    if fields["params"] != nil, fields["params"]?.objectValue == nil {
      return Self.rpcError(-32602, "Expected params object.", id: id)
    }
    let params = fields["params"]?.objectValue ?? [:]
    let meta = params["_meta"]?.objectValue
    let metaVersionValue = meta?[Self.metaProtocolVersionKey]
    let metaVersion = metaVersionValue?.stringValue
    let isModernClaim = protocolVersionHeader == Self.modernProtocolVersion
      || metaVersionValue != nil

    // Check protocol version before envelope or method validation, returning era-scoped -32022.
    if let header = protocolVersionHeader {
      let knownModern = header == Self.modernProtocolVersion
      let knownLegacy = Self.legacyProtocolVersions.contains(header)
      if !knownModern && !knownLegacy {
        let supported = isModernClaim ? [Self.modernProtocolVersion] : Self.legacyProtocolVersions
        return Self.unsupportedVersionError(supported: supported, id: id)
      }
    }
    if metaVersionValue != nil {
      guard metaVersion == Self.modernProtocolVersion,
        protocolVersionHeader == nil || protocolVersionHeader == metaVersion
      else {
        return Self.unsupportedVersionError(supported: [Self.modernProtocolVersion], id: id)
      }
    }
    if isModernClaim, let capabilities = meta?[Self.metaClientCapabilitiesKey],
      capabilities.objectValue == nil
    {
      return Self.rpcError(
        -32602,
        "Expected \(Self.metaClientCapabilitiesKey) object.",
        id: id
      )
    }

    let result: JSONValue
    switch method {
    case "initialize":
      let requested = params["protocolVersion"]?.stringValue ?? ""
      let versions = Self.legacyProtocolVersions
      let fallback = "2025-03-26"
      let version = versions.contains(requested) ? requested : fallback
      result = .object([
        "protocolVersion": .string(version),
        "capabilities": .object(["tools": .object([:])]),
        "serverInfo": .object(["name": .string("arisoo"), "version": .string(ArisooVersion.current)]),
      ])
    case "server/discover":
      guard isModernClaim else {
        return Self.rpcError(-32601, "Method not found.", id: id)
      }
      result = .object([
        "protocolVersion": .string(Self.modernProtocolVersion),
        "supportedVersions": .array([.string(Self.modernProtocolVersion)]),
        "capabilities": .object([
          "tools": .object([:]),
          "skills": .object([:]),
          "resources": .object([:]),
          "tasks": .object(["io.modelcontextprotocol/tasks": .object([:])]),
        ]),
        "cacheableMethods": .array(Self.cacheableModernMethods.map(JSONValue.string)),
        "serverInfo": .object(["name": .string("arisoo"), "version": .string(ArisooVersion.current)]),
      ])
    case "skills/list":
      guard isModernClaim else {
        return Self.rpcError(-32601, "Method not found.", id: id)
      }
      result = .object(["skills": .array(skills.map(\.summaryJSON))])
    case "skills/get":
      guard isModernClaim else {
        return Self.rpcError(-32601, "Method not found.", id: id)
      }
      guard let name = params["name"]?.stringValue,
        let skill = skills.first(where: { $0.name == name })
      else {
        return Self.rpcError(-32602, "Unknown skill.", id: id)
      }
      result = skill.detailJSON
    case "resources/list":
      guard isModernClaim else {
        return Self.rpcError(-32601, "Method not found.", id: id)
      }
      result = .object([
        "resources": .array(skills.map { skill in
          .object([
            "uri": .string(skill.uri),
            "name": .string(skill.name),
            "description": .string(skill.description),
            "mimeType": .string("text/markdown"),
          ])
        }),
      ])
    case "resources/read":
      guard isModernClaim else {
        return Self.rpcError(-32601, "Method not found.", id: id)
      }
      guard let uri = params["uri"]?.stringValue,
        let skill = skills.first(where: { $0.uri == uri })
      else {
        return Self.rpcError(-32602, "Unknown resource URI.", id: id)
      }
      result = .object([
        "contents": .array([
          .object([
            "uri": .string(skill.uri),
            "mimeType": .string("text/markdown"),
            "text": .string(skill.content),
          ]),
        ]),
      ])
    case "resources/templates/list":
      guard isModernClaim else {
        return Self.rpcError(-32601, "Method not found.", id: id)
      }
      result = .object(["resourceTemplates": .array([])])
    case "prompts/list":
      guard isModernClaim else {
        return Self.rpcError(-32601, "Method not found.", id: id)
      }
      result = .object(["prompts": .array([])])
    case "tasks/get":
      guard isModernClaim else {
        return Self.rpcError(-32601, "Method not found.", id: id)
      }
      guard let taskID = params["id"]?.stringValue,
        let record = await taskStore.get(id: taskID)
      else {
        return Self.rpcError(-32602, "Unknown task.", id: id)
      }
      result = record.jsonValue
    case "tasks/update":
      guard isModernClaim else {
        return Self.rpcError(-32601, "Method not found.", id: id)
      }
      guard let taskID = params["id"]?.stringValue else {
        return Self.rpcError(-32602, "Expected task id.", id: id)
      }
      let nextStatus: MCPTaskStatus?
      if let rawStatus = params["status"]?.stringValue {
        guard let parsed = MCPTaskStatus(rawValue: rawStatus) else {
          return Self.rpcError(-32602, "Invalid task status.", id: id)
        }
        nextStatus = parsed
      } else {
        nextStatus = nil
      }
      do {
        let updated = try await taskStore.update(
          id: taskID,
          status: nextStatus,
          summary: params["summary"]?.stringValue,
          error: params["error"]?.stringValue
        )
        result = updated.jsonValue
      } catch {
        return Self.rpcError(-32602, error.localizedDescription, id: id)
      }
    case "tasks/cancel":
      guard isModernClaim else {
        return Self.rpcError(-32601, "Method not found.", id: id)
      }
      guard let taskID = params["id"]?.stringValue else {
        return Self.rpcError(-32602, "Expected task id.", id: id)
      }
      do {
        let cancelled = try await taskStore.cancel(id: taskID)
        result = cancelled.jsonValue
      } catch {
        return Self.rpcError(-32602, error.localizedDescription, id: id)
      }
    case "ping":
      result = .object([:])
    case "tools/list":
      var defs = Tool.allCases.filter { allowsTool(name: $0.rawValue, canonical: $0) }.map(\.definition)
      if compatLegacyTools {
        for def in Self.legacyToolDefinitions {
          guard let aliasName = def.objectValue?["name"]?.stringValue,
            let canonicalName = MCPAccessProfile.legacyToolAliases[aliasName],
            let canonical = Tool(rawValue: canonicalName),
            allowsTool(name: aliasName, canonical: canonical)
          else { continue }
          defs.append(def)
        }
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
      if let profile, !allowsTool(name: name, canonical: tool) {
        return Self.rpcError(
          -32003,
          "Forbidden (403): Tool '\(name)' is denied by MCP profile '\(profile.name)' (securityViolation).",
          id: id
        )
      }
      if profile == nil, mode == .readOnly, tool.requiresAuthor {
        if tool == .executeWrite {
          return Self.rpcError(-32602, "Tool requires author mode.", id: id)
        }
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
      let table = try args.value("table", as: \.stringValue)
      let level = try args.value("level", as: \.intValue)
      guard level == nil || level == 0 || (level == 1 && table?.isEmpty == false) else {
        throw ArisooError.invalidData("Catalog level must be 0 or 1. Level 1 requires table.")
      }
      let rawCatalog = try await backend.catalog(
        schema: args.value("schema", as: \.stringValue),
        table: table,
        search: args.value("search", as: \.stringValue),
        includeColumns: level.map { $0 == 1 }
          ?? args.value("include_columns", as: \.boolValue) ?? (table != nil),
        includeFreshness: level.map { $0 == 1 }
          ?? args.value("include_freshness", as: \.boolValue) ?? (table != nil)
      )
      if let profile {
        return SQLScopeGuard.filterCatalogOutput(
          rawCatalog,
          profile: profile,
          defaultCatalog: effectiveDefaultCatalog
        )
      }
      return rawCatalog
    case .query:
      let rawSQL = try args.requiredString("sql")
      let compiled = try ArisooSQLCompiler.compile(rawSQL)
      try SQLReadOnlyGuard.validate(
        compiled.sql,
        deniedCatalogPrefixes: deniedCatalogPrefixes,
        tenant: tenant,
        tenantCatalogAlias: tenantCatalogAlias,
        sharedCatalogAlias: sharedCatalogAlias,
        sharedAllowedSchemas: sharedAllowedSchemas
      )
      if let profile {
        try SQLScopeGuard.validateReadSQL(
          compiled.sql,
          profile: profile,
          defaultCatalog: effectiveDefaultCatalog
        )
      }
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
    case .semanticSearch, .semanticGet, .metricQuery, .ragSearch, .ingestUpsert:
      guard let operation = SemanticOperation(rawValue: tool.rawValue) else {
        throw ArisooError.invalidData("Invalid semantic operation.")
      }
      if let profile {
        let domain = try args.requiredString("domain")
        try SQLScopeGuard.validateDomain(domain, profile: profile)
        if tool == .ingestUpsert, !profile.mode.allowsWrites {
          throw ArisooError.securityViolation(
            "Ingest upsert is forbidden under readonly profile '\(profile.name)'."
          )
        }
        if tool == .metricQuery, profile.hasScopeRestrictions {
          let metricID = try args.requiredString("id")
          let detail = try await backend.semantic(
            .get,
            arguments: ["domain": .string(domain), "id": .string(metricID), "level": .integer(2)]
          )
          guard let metricSQL = detail.objectValue?["sql"]?.stringValue else {
            throw ArisooError.securityViolation(
              "Could not verify metric SQL against MCP profile '\(profile.name)'."
            )
          }
          try SQLScopeGuard.validateReadSQL(
            metricSQL,
            profile: profile,
            defaultCatalog: effectiveDefaultCatalog
          )
        }
      }
      return try await backend.semantic(operation, arguments: args.values).jsonString()
    case .proposeModel, .applyModel:
      let name = try args.requiredString("name")
      let sql = try args.requiredString("sql")
      if let profile {
        guard profile.mode.allowsAuthorTools else {
          throw ArisooError.securityViolation(
            "Model authoring requires author or admin mode (profile '\(profile.name)' is \(profile.mode.rawValue))."
          )
        }
        if profile.hasScopeRestrictions {
          let parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
          if let ref = SQLRelationReference(parts: parts),
            !profile.allowsTable(
              catalog: ref.catalog ?? effectiveDefaultCatalog,
              schema: ref.schema,
              table: ref.table
            )
          {
            throw ArisooError.securityViolation(
              "Model '\(name)' is outside MCP profile '\(profile.name)' scope."
            )
          }
        }
        let compiled = try ArisooSQLCompiler.compile(sql)
        try SQLScopeGuard.validateReadSQL(
          compiled.sql,
          profile: profile,
          defaultCatalog: effectiveDefaultCatalog
        )
      }
      let kind = try args.value("kind", as: \.stringValue)
      guard kind == nil || kind.flatMap(ModelKind.init(rawValue:)) != nil else {
        throw ArisooError.invalidData("Unknown model kind.")
      }
      let doc = try args.value("doc", as: \.stringValue)
      let result: JSONValue
      if tool == .proposeModel {
        result = try await backend.proposeModel(name: name, sql: sql, kind: kind ?? "", doc: doc)
      } else {
        result = try await backend.applyModel(name: name, sql: sql, kind: kind ?? "", doc: doc)
      }
      return try result.jsonString()
    case .executeWrite:
      let sql = try args.requiredString("sql")
      let dryRun = try args.value("dry_run", as: \.boolValue) ?? false
      let reason = try args.requiredString("reason")
      let validated = try SQLWriteGuard.validate(
        sql,
        deniedCatalogPrefixes: deniedCatalogPrefixes,
        tenant: tenant,
        tenantCatalogAlias: tenantCatalogAlias,
        sharedCatalogAlias: sharedCatalogAlias,
        allowSharedWrite: allowSharedWrite
      )
      if let profile {
        try SQLScopeGuard.validateWriteSQL(
          sql,
          profile: profile,
          defaultCatalog: effectiveDefaultCatalog,
          validatedVerb: validated.verb
        )
      }
      return try await backend.executeWrite(sql: sql, dryRun: dryRun, reason: reason).jsonString()
    case .trigger:
      if let profile, !profile.mode.allowsAuthorTools {
        throw ArisooError.securityViolation(
          "Job triggering requires author or admin mode (profile '\(profile.name)' is \(profile.mode.rawValue))."
        )
      }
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
      if let table = args["table"] { mapped["table"] = table }
      return (.catalog, mapped)
    default:
      return nil
    }
  }

  private static func unsupportedVersionError(
    supported: [String],
    id: JSONValue
  ) -> JSONValue {
    .object([
      "jsonrpc": .string("2.0"),
      "id": id,
      "error": .object([
        "code": .integer(Self.unsupportedProtocolVersionCode),
        "message": .string("Unsupported protocol version."),
        "data": .object(["supported": .array(supported.map(JSONValue.string))]),
      ]),
    ])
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
  case semanticSearch = "arisoo_semantic_search"
  case semanticGet = "arisoo_semantic_get"
  case metricQuery = "arisoo_metric_query"
  case ragSearch = "arisoo_rag_search"
  case proposeModel = "arisoo_propose_model"
  case applyModel = "arisoo_apply_model"
  case executeWrite = "arisoo_execute_write"
  case trigger = "arisoo_trigger"
  case ingestUpsert = "arisoo_ingest_upsert"

  static let directions = ["upstream", "downstream", "both"]

  var requiresAuthor: Bool {
    switch self {
    case .proposeModel, .applyModel, .executeWrite, .trigger, .ingestUpsert: true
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
      description = "Discover tables and short docs (level 0), or inspect a table (level 1)."
      properties = [
        "schema": string, "table": string, "search": string, "include_columns": bool,
        "include_freshness": bool, "level": Self.property("integer", maximum: .integer(1)),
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
    case .semanticSearch:
      description = "Search scoped semantic terms (level 0)."
      properties = ["domain": string, "query": string]
      required = ["domain"]
    case .semanticGet:
      description = "Read a semantic definition or its verified SQL."
      properties = ["domain": string, "id": string, "level": Self.property("integer")]
      required = ["domain", "id"]
    case .metricQuery:
      description = "Execute a pinned metric query with bound parameters."
      properties = ["domain": string, "id": string, "parameters": Self.property("object")]
      required = ["domain", "id"]
    case .ragSearch:
      description = "Search or hydrate current evidence in an authorized domain."
      properties = [
        "domain": string, "query": string, "document_id": string,
        "level": Self.property("integer", maximum: .integer(2)),
        "limit": Self.property("integer", maximum: .integer(50)),
        "max_rounds": Self.property("integer", maximum: .integer(2)),
      ]
      required = ["domain"]
    case .ingestUpsert:
      description = "Preview, propose, or verify a scoped record upsert."
      properties = [
        "domain": string, "key": string, "value": Self.property("object"), "proposal": string,
        "phase": Self.property("string", choices: ["dry_run", "proposed", "verified"]),
      ]
      required = ["domain", "key", "value", "phase"]
    case .proposeModel, .applyModel:
      description = self == .proposeModel ? "Validate a model proposal." : "Apply a model change."
      properties = [
        "name": string, "sql": string, "doc": string,
        "kind": Self.property("string", choices: ModelKind.allCases.map(\.rawValue)),
      ]
      required = ["name", "sql"]
    case .executeWrite:
      description = "Execute a single governed SQL write statement within authorized scope."
      properties = [
        "sql": string,
        "dry_run": bool,
        "reason": string,
      ]
      required = ["sql", "reason"]
    case .trigger:
      description = "Trigger a job."
      properties = ["job_id": string]
      required = ["job_id"]
    }

    var schema: [String: JSONValue] = ["type": .string("object"), "properties": .object(properties)]
    if !required.isEmpty { schema["required"] = .array(required.sorted().map(JSONValue.string)) }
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
