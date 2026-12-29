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
  func semantic(
    _ operation: SemanticOperation,
    arguments: [String: JSONValue],
    proposer: String?
  ) async throws -> JSONValue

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

  // v0.4.4 Governed Ingest, Wiki, Graphify, and Admin-Only Connectors
  func ingestDocument(arguments: [String: JSONValue]) async throws -> JSONValue
  func ingestDocument(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue
  func ingestMedia(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue
  func ingestEvent(arguments: [String: JSONValue]) async throws -> JSONValue
  func ingestEvent(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue
  func ingestApprove(arguments: [String: JSONValue]) async throws -> JSONValue
  func ingestApprove(
    arguments: [String: JSONValue],
    authenticatedApprover: String,
    profile: MCPAccessProfile
  ) async throws -> JSONValue
  func wikiSearch(query: String, limit: Int) async throws -> JSONValue
  func wikiRead(path: String) async throws -> JSONValue
  func wikiLint() async throws -> JSONValue
  func graphifyContext(query: String?, nodeID: String?, limit: Int) async throws -> JSONValue
  func connectorList() async throws -> JSONValue
  func connectorInspect(
    id: String,
    includeAgents: Bool,
    includeRoutines: Bool,
    includeMCPAccess: Bool,
    agentID: String?
  ) async throws -> JSONValue
  func connectorRoutineUpdate(
    id: String,
    agentID: String,
    routineID: String,
    update: [String: JSONValue],
    callerRole: MCPAccessMode
  ) async throws -> JSONValue

  // v0.5.6 Plugins + OpenBot MCP tools
  func pluginsList() async throws -> JSONValue
  func pluginPin(id: String, pinned: Bool) async throws -> JSONValue
  func openbotRead(tool: String, arguments: [String: JSONValue]) async throws -> JSONValue
  func openbotWrite(
    tool: String,
    arguments: [String: JSONValue],
    callerRole: MCPAccessMode
  ) async throws -> JSONValue

  // v0.5.8 macOS Host Services, Daemons & Port Registry
  func hostRead(tool: String, arguments: [String: JSONValue]) async throws -> JSONValue
  func hostWrite(
    tool: String,
    arguments: [String: JSONValue],
    callerRole: MCPAccessMode
  ) async throws -> JSONValue
}

public extension ArisooMCPBackend {
  func semantic(_ operation: SemanticOperation, arguments: [String: JSONValue]) async throws
    -> JSONValue
  {
    throw ArisooError.executionFailed("Semantic operations are unavailable.")
  }

  func hostRead(tool: String, arguments: [String: JSONValue]) async throws -> JSONValue {
    throw ArisooError.executionFailed("Host services registry is unavailable.")
  }

  func hostWrite(
    tool: String,
    arguments: [String: JSONValue],
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    throw ArisooError.executionFailed("Host services registry control is unavailable.")
  }

  func semantic(
    _ operation: SemanticOperation,
    arguments: [String: JSONValue],
    proposer: String?
  ) async throws -> JSONValue {
    try await semantic(operation, arguments: arguments)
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

  func ingestDocument(arguments: [String: JSONValue]) async throws -> JSONValue {
    throw ArisooError.executionFailed("Document ingest is unavailable.")
  }

  func ingestDocument(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue {
    try await ingestDocument(arguments: arguments)
  }

  func ingestMedia(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue {
    throw ArisooError.executionFailed("Media ingest is unavailable.")
  }

  func ingestEvent(arguments: [String: JSONValue]) async throws -> JSONValue {
    throw ArisooError.executionFailed("Event ingest is unavailable.")
  }

  func ingestEvent(arguments: [String: JSONValue], proposer: String?) async throws -> JSONValue {
    try await ingestEvent(arguments: arguments)
  }

  func ingestApprove(arguments: [String: JSONValue]) async throws -> JSONValue {
    throw ArisooError.executionFailed("Ingest approval is unavailable.")
  }

  func ingestApprove(
    arguments: [String: JSONValue],
    authenticatedApprover: String,
    profile: MCPAccessProfile
  ) async throws -> JSONValue {
    try await ingestApprove(arguments: arguments)
  }

  func wikiSearch(query: String, limit: Int) async throws -> JSONValue {
    throw ArisooError.executionFailed("Wiki search is unavailable.")
  }

  func wikiRead(path: String) async throws -> JSONValue {
    throw ArisooError.executionFailed("Wiki read is unavailable.")
  }

  func wikiLint() async throws -> JSONValue {
    throw ArisooError.executionFailed("Wiki lint is unavailable.")
  }

  func graphifyContext(query: String?, nodeID: String?, limit: Int) async throws -> JSONValue {
    throw ArisooError.executionFailed("Graphify bridge is unavailable.")
  }

  func connectorList() async throws -> JSONValue {
    throw ArisooError.executionFailed("Connector registry is unavailable.")
  }

  func connectorInspect(
    id: String,
    includeAgents: Bool,
    includeRoutines: Bool,
    includeMCPAccess: Bool,
    agentID: String?
  ) async throws -> JSONValue {
    throw ArisooError.executionFailed("Connector registry is unavailable.")
  }

  func connectorRoutineUpdate(
    id: String,
    agentID: String,
    routineID: String,
    update: [String: JSONValue],
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    throw ArisooError.executionFailed("Connector registry is unavailable.")
  }

  func pluginsList() async throws -> JSONValue {
    throw ArisooError.executionFailed("Plugin registry is unavailable.")
  }

  func pluginPin(id: String, pinned: Bool) async throws -> JSONValue {
    throw ArisooError.executionFailed("Plugin registry is unavailable.")
  }

  func openbotRead(tool: String, arguments: [String: JSONValue]) async throws -> JSONValue {
    throw ArisooError.executionFailed("OpenBot connector is unavailable.")
  }

  func openbotWrite(
    tool: String,
    arguments: [String: JSONValue],
    callerRole: MCPAccessMode
  ) async throws -> JSONValue {
    throw ArisooError.executionFailed("OpenBot connector is unavailable.")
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
    allowSharedWrite: Bool? = nil,
    profile: MCPAccessProfile? = nil,
    skills: [MCPSkill] = ArisooMCPServer.defaultSkills,
    taskStore: MCPTaskStore = MCPTaskStore()
  ) {
    self.backend = backend
    self.profile = profile
    if let profile {
      self.mode = profile.mode.allowsAuthorTools ? .author : .readOnly
      self.compatLegacyTools = compatLegacyTools || profile.compatDucklakeRO
    } else {
      self.mode = mode
      self.compatLegacyTools = compatLegacyTools
    }
    if let explicit = allowSharedWrite {
      self.allowSharedWrite = explicit
    } else if let profile {
      self.allowSharedWrite = profile.allowSharedWrite
    } else {
      self.allowSharedWrite = false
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
    if canonical.requiresAdmin { return false }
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
      if profile == nil, canonicalRequiresAdmin(tool) {
        return Self.rpcError(
          -32003,
          "Forbidden (403): Tool '\(name)' requires an explicit admin MCP profile (securityViolation).",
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

  private func canonicalRequiresAdmin(_ tool: Tool) -> Bool {
    tool.requiresAdmin
  }

  private var effectiveCallerRole: MCPAccessMode {
    if let profile { return profile.mode }
    return mode == .author ? .author : .readonly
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
      if tool == .ingestUpsert,
        try args.value("phase", as: \.stringValue) == "verified",
        effectiveCallerRole != .admin
      {
        throw ArisooError.securityViolation(
          "Verified ingest upsert requires admin role; use 'dry_run' or 'proposed'."
        )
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
      if tool == .ingestUpsert {
        guard let profile else {
          throw ArisooError.securityViolation(
            "Ingest upsert requires an explicit authenticated MCP profile."
          )
        }
        var sanitizedArgs = args.values
        sanitizedArgs.removeValue(forKey: "proposer")
        let authenticatedProposer = "mcp:\(profile.name)"
        return try await backend.semantic(
          operation,
          arguments: sanitizedArgs,
          proposer: authenticatedProposer
        ).jsonString()
      }
      return try await backend.semantic(operation, arguments: args.values).jsonString()
    case .proposeModel, .applyModel:
      let name = try args.requiredString("name")
      let sql = try args.requiredString("sql")
      if tool == .applyModel, effectiveCallerRole != .admin {
        let nameParts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if let targetRef = SQLRelationReference(parts: nameParts),
          SQLScopeGuard.governedTables.contains(targetRef.table.lowercased())
        {
          throw ArisooError.securityViolation(
            "Model authoring cannot overwrite governed table '\(name)' for non-admin callers."
          )
        }
      }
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
      try SQLScopeGuard.validateGovernedTablesWrite(
        sql,
        callerMode: effectiveCallerRole,
        profileName: profile?.name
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
    case .ingestDocument:
      guard let profile else {
        throw ArisooError.securityViolation(
          "Document ingest requires an explicit authenticated MCP profile."
        )
      }
      if !profile.mode.allowsAuthorTools {
        throw ArisooError.securityViolation(
          "Document ingest requires author or admin mode (profile '\(profile.name)' is \(profile.mode.rawValue))."
        )
      }
      let docPhase = try args.value("phase", as: \.stringValue) ?? "dry_run"
      guard ["dry_run", "proposed", "verified"].contains(docPhase) else {
        throw ArisooError.invalidData(
          "Invalid document ingest phase '\(docPhase)'. Expected dry_run, proposed, or verified."
        )
      }
      if docPhase == "verified", effectiveCallerRole != .admin {
        throw ArisooError.securityViolation(
          "Document ingest phase 'verified' requires admin role; use 'dry_run' or 'proposed'."
        )
      }
      if let domain = try args.value("domain", as: \.stringValue) {
        try SQLScopeGuard.validateDomain(domain, profile: profile)
      }
      var sanitizedArgs = args.values
      sanitizedArgs.removeValue(forKey: "proposer")
      let authenticatedProposer = "mcp:\(profile.name)"
      return try await backend.ingestDocument(
        arguments: sanitizedArgs,
        proposer: authenticatedProposer
      ).jsonString()
    case .ingestMedia:
      guard let profile else {
        throw ArisooError.securityViolation(
          "Media ingest requires an explicit authenticated MCP profile."
        )
      }
      if !profile.mode.allowsAuthorTools {
        throw ArisooError.securityViolation(
          "Media ingest requires author or admin mode (profile '\(profile.name)' is \(profile.mode.rawValue))."
        )
      }
      if let domain = try args.value("domain", as: \.stringValue) {
        try SQLScopeGuard.validateDomain(domain, profile: profile)
      }
      var sanitizedArgs = args.values
      sanitizedArgs.removeValue(forKey: "proposer")
      let authenticatedProposer = "mcp:\(profile.name)"
      return try await backend.ingestMedia(
        arguments: sanitizedArgs,
        proposer: authenticatedProposer
      ).jsonString()
    case .ingestEvent:
      guard let profile else {
        throw ArisooError.securityViolation(
          "Event ingest requires an explicit authenticated MCP profile."
        )
      }
      if !profile.mode.allowsAuthorTools {
        throw ArisooError.securityViolation(
          "Event ingest requires author or admin mode (profile '\(profile.name)' is \(profile.mode.rawValue))."
        )
      }
      let eventPhase = try args.value("phase", as: \.stringValue) ?? "dry_run"
      guard ["dry_run", "proposed", "verified"].contains(eventPhase) else {
        throw ArisooError.invalidData(
          "Invalid event ingest phase '\(eventPhase)'. Expected dry_run, proposed, or verified."
        )
      }
      if eventPhase == "verified", effectiveCallerRole != .admin {
        throw ArisooError.securityViolation(
          "Event ingest phase 'verified' requires admin role; use 'dry_run' or 'proposed'."
        )
      }
      if let domain = try args.value("domain", as: \.stringValue) {
        try SQLScopeGuard.validateDomain(domain, profile: profile)
      }
      var sanitizedArgs = args.values
      sanitizedArgs.removeValue(forKey: "proposer")
      let authenticatedProposer = "mcp:\(profile.name)"
      return try await backend.ingestEvent(
        arguments: sanitizedArgs,
        proposer: authenticatedProposer
      ).jsonString()
    case .ingestApprove:
      guard let profile, profile.mode == .admin else {
        throw ArisooError.securityViolation("Ingest approval requires an explicit admin MCP profile.")
      }
      // Never trust caller-supplied approver, proposer, expected token hash, or operator bypass flags.
      var sanitizedArgs = args.values
      sanitizedArgs.removeValue(forKey: "approver")
      sanitizedArgs.removeValue(forKey: "proposer")
      sanitizedArgs.removeValue(forKey: "expected_token_sha256")
      sanitizedArgs.removeValue(forKey: "expected_approval_token_sha256")
      sanitizedArgs.removeValue(forKey: "is_operator_approved")
      let authenticatedApprover = "mcp:\(profile.name)"
      return try await backend.ingestApprove(
        arguments: sanitizedArgs,
        authenticatedApprover: authenticatedApprover,
        profile: profile
      ).jsonString()
    case .wikiSearch:
      let query = try args.requiredString("query")
      let limit = min(max(1, try args.value("limit", as: \.intValue) ?? 20), 100)
      return try await backend.wikiSearch(query: query, limit: limit).jsonString()
    case .wikiRead:
      let path = try args.requiredString("path")
      return try await backend.wikiRead(path: path).jsonString()
    case .wikiLint:
      return try await backend.wikiLint().jsonString()
    case .graphifyContext:
      let query = try args.value("query", as: \.stringValue)
      let nodeID = try args.value("node_id", as: \.stringValue)
      let limit = min(max(1, try args.value("limit", as: \.intValue) ?? 20), 100)
      return try await backend.graphifyContext(query: query, nodeID: nodeID, limit: limit).jsonString()
    case .connectorList:
      guard effectiveCallerRole == .admin else {
        throw ArisooError.securityViolation("Connector tools require admin role.")
      }
      return try await backend.connectorList().jsonString()
    case .connectorInspect:
      guard effectiveCallerRole == .admin else {
        throw ArisooError.securityViolation("Connector tools require admin role.")
      }
      let connectorID = try args.requiredString("connector_id")
      let includeAgents = try args.value("include_agents", as: \.boolValue) ?? true
      let includeRoutines = try args.value("include_routines", as: \.boolValue) ?? true
      let includeMCPAccess = try args.value("include_mcp_access", as: \.boolValue) ?? true
      let agentID = try args.value("agent_id", as: \.stringValue)
      return try await backend.connectorInspect(
        id: connectorID,
        includeAgents: includeAgents,
        includeRoutines: includeRoutines,
        includeMCPAccess: includeMCPAccess,
        agentID: agentID
      ).jsonString()
    case .connectorRoutineUpdate:
      guard effectiveCallerRole == .admin else {
        throw ArisooError.securityViolation("Connector routine updates require admin role.")
      }
      let connectorID = try args.requiredString("connector_id")
      let agentID = try args.requiredString("agent_id")
      let routineID = try args.requiredString("routine_id")
      guard let updateObj = try args.value("update", as: \.objectValue), !updateObj.isEmpty else {
        throw ArisooError.invalidData("Expected a non-empty update object.")
      }
      return try await backend.connectorRoutineUpdate(
        id: connectorID,
        agentID: agentID,
        routineID: routineID,
        update: updateObj,
        callerRole: effectiveCallerRole
      ).jsonString()
    case .pluginsList:
      if case .tenant = tenant {
        throw ArisooError.securityViolation("Plugin registry is restricted to shared/admin profiles.")
      }
      return try await backend.pluginsList().jsonString()
    case .pluginPin:
      guard effectiveCallerRole == .admin else {
        throw ArisooError.securityViolation("Pinning plugins requires admin role.")
      }
      let pluginID = try args.requiredString("id")
      let pinned = try args.value("pinned", as: \.boolValue) ?? true
      return try await backend.pluginPin(id: pluginID, pinned: pinned).jsonString()
    case .openbotOverview, .openbotAgents, .openbotRoutines, .openbotRuns,
      .openbotThreads, .openbotPending, .openbotMCPList, .openbotCatalog:
      if case .tenant = tenant {
        throw ArisooError.securityViolation("OpenBot tools are restricted to shared/admin profiles (tenant isolation).")
      }
      return try await backend.openbotRead(tool: tool.rawValue, arguments: args.values).jsonString()
    case .openbotSendMessage, .openbotAnswerPrompt, .openbotAnswerApproval,
      .openbotRoutineCreate, .openbotRoutineUpdate, .openbotRoutineDelete,
      .openbotAgentSettings, .openbotAgentInstructions, .openbotMCPACLSet, .openbotMCPTest:
      guard effectiveCallerRole == .admin else {
        throw ArisooError.securityViolation("OpenBot mutation tool '\(tool.rawValue)' requires admin role.")
      }
      if case .tenant = tenant {
        throw ArisooError.securityViolation("OpenBot mutation tools are restricted to shared/admin profiles (tenant isolation).")
      }
      return try await backend.openbotWrite(
        tool: tool.rawValue,
        arguments: args.values,
        callerRole: effectiveCallerRole
      ).jsonString()
    case .hostServices, .hostServiceInspect, .hostServiceLogs, .hostPorts:
      if case .tenant = tenant {
        throw ArisooError.securityViolation("Host service tools are restricted to shared/admin profiles.")
      }
      return try await backend.hostRead(tool: tool.rawValue, arguments: args.values).jsonString()
    case .hostServiceControl, .hostServiceUpsert:
      guard effectiveCallerRole == .admin else {
        throw ArisooError.securityViolation("Host service mutation tool '\(tool.rawValue)' requires admin role.")
      }
      if case .tenant = tenant {
        throw ArisooError.securityViolation("Host service mutation tools are restricted to shared/admin profiles.")
      }
      return try await backend.hostWrite(
        tool: tool.rawValue,
        arguments: args.values,
        callerRole: effectiveCallerRole
      ).jsonString()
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
  case ingestDocument = "arisoo_ingest_document"
  case ingestMedia = "arisoo_ingest_media"
  case ingestEvent = "arisoo_ingest_event"
  case ingestApprove = "arisoo_ingest_approve"
  case wikiSearch = "arisoo_wiki_search"
  case wikiRead = "arisoo_wiki_read"
  case wikiLint = "arisoo_wiki_lint"
  case graphifyContext = "arisoo_graphify_context"
  case connectorList = "arisoo_connector_list"
  case connectorInspect = "arisoo_connector_inspect"
  case connectorRoutineUpdate = "arisoo_connector_routine_update"
  case pluginsList = "arisoo_plugins_list"
  case pluginPin = "arisoo_plugin_pin"
  case openbotOverview = "arisoo_openbot_overview"
  case openbotAgents = "arisoo_openbot_agents"
  case openbotRoutines = "arisoo_openbot_routines"
  case openbotRuns = "arisoo_openbot_runs"
  case openbotThreads = "arisoo_openbot_threads"
  case openbotPending = "arisoo_openbot_pending"
  case openbotMCPList = "arisoo_openbot_mcp_list"
  case openbotCatalog = "arisoo_openbot_catalog"
  case openbotSendMessage = "arisoo_openbot_send_message"
  case openbotAnswerPrompt = "arisoo_openbot_answer_prompt"
  case openbotAnswerApproval = "arisoo_openbot_answer_approval"
  case openbotRoutineCreate = "arisoo_openbot_routine_create"
  case openbotRoutineUpdate = "arisoo_openbot_routine_update"
  case openbotRoutineDelete = "arisoo_openbot_routine_delete"
  case openbotAgentSettings = "arisoo_openbot_agent_settings"
  case openbotAgentInstructions = "arisoo_openbot_agent_instructions"
  case openbotMCPACLSet = "arisoo_openbot_mcp_acl_set"
  case openbotMCPTest = "arisoo_openbot_mcp_test"
  case hostServices = "arisoo_host_services"
  case hostServiceInspect = "arisoo_host_service_inspect"
  case hostServiceLogs = "arisoo_host_service_logs"
  case hostPorts = "arisoo_host_ports"
  case hostServiceControl = "arisoo_host_service_control"
  case hostServiceUpsert = "arisoo_host_service_upsert"

  static let directions = ["upstream", "downstream", "both"]

  var requiresAuthor: Bool {
    switch self {
    case .proposeModel, .applyModel, .executeWrite, .trigger, .ingestUpsert,
      .ingestDocument, .ingestMedia, .ingestEvent:
      true
    default:
      false
    }
  }

  var requiresAdmin: Bool {
    switch self {
    case .ingestApprove, .connectorList, .connectorInspect, .connectorRoutineUpdate,
      .pluginPin, .openbotSendMessage, .openbotAnswerPrompt, .openbotAnswerApproval,
      .openbotRoutineCreate, .openbotRoutineUpdate, .openbotRoutineDelete,
      .openbotAgentSettings, .openbotAgentInstructions, .openbotMCPACLSet, .openbotMCPTest,
      .hostServiceControl, .hostServiceUpsert:
      true
    default:
      false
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
    case .ingestDocument:
      description = "Propose or dry-run governed ingestion of a document from the configured iCloud Docs allowlist; returns proposal_digest (for arisoo_ingest_approve) and document_digest."
      properties = [
        "path": string, "domain": string, "document_id": string,
        "phase": Self.property("string", choices: ["dry_run", "proposed", "verified"]),
      ]
      required = ["path", "domain", "phase"]
    case .ingestMedia:
      description = "Governed multimodal ingestion of a photo, PDF, or text/Markdown note into tenant-isolated Media-CAS with Apple Vision OCR and idempotent RAG indexing."
      properties = [
        "path": string, "domain": string, "title": string, "description": string,
        "tags": Self.property("array"), "doc_date": string, "language": string,
        "dry_run": bool,
      ]
      required = ["path", "domain", "title"]
    case .ingestEvent:
      description = "Validate, dry-run, or propose a structured domain event (never fabricates missing fields)."
      properties = [
        "event_type": string, "domain": string, "subject": string,
        "occurred_at": string, "payload": Self.property("object"),
        "idempotency_key": string,
        "phase": Self.property("string", choices: ["dry_run", "proposed", "verified"]),
      ]
      required = ["event_type", "domain", "payload", "phase"]
    case .ingestApprove:
      description = "Admin-only approval of a proposed ingest item bound to proposal digest (proposal_digest for documents), scope, server approval token, and authenticated profile."
      properties = [
        "proposal_id": string, "digest": string,
        "domain": string, "key": string, "value": Self.property("object"),
        "kind": Self.property("string", choices: ["document", "event", "record"]),
        "approval_token": string,
        "expected_revision": Self.property("integer"),
      ]
      required = ["proposal_id", "digest", "approval_token"]
    case .wikiSearch:
      description = "Search the tenant-scoped local LLM Wiki vault."
      properties = [
        "query": string,
        "limit": Self.property("integer", defaultValue: .integer(20), maximum: .integer(100)),
      ]
      required = ["query"]
    case .wikiRead:
      description = "Read a single Markdown page inside the tenant-scoped Wiki vault."
      properties = ["path": string]
      required = ["path"]
    case .wikiLint:
      description = "Run integrity lint checks across the tenant-scoped Wiki vault."
      properties = [:]
      required = []
    case .graphifyContext:
      description = "Read-only query over the optional Graphify code/architecture graph."
      properties = [
        "query": string, "node_id": string,
        "limit": Self.property("integer", defaultValue: .integer(20), maximum: .integer(100)),
      ]
      required = []
    case .connectorList:
      description = "Admin-only listing of configured agent runtime connectors and their status."
      properties = [:]
      required = []
    case .connectorInspect:
      description = "Admin-only read-only inspection of a connector's agents, routines, and MCP access rules."
      properties = [
        "connector_id": string, "agent_id": string,
        "include_agents": bool, "include_routines": bool, "include_mcp_access": bool,
      ]
      required = ["connector_id"]
    case .connectorRoutineUpdate:
      description = "Admin-only allowlisted routine update via the connector's official HTTP API."
      properties = [
        "connector_id": string, "agent_id": string, "routine_id": string,
        "update": Self.property("object"),
      ]
      required = ["connector_id", "agent_id", "routine_id", "update"]
    case .pluginsList:
      description = "List Arisoo plugins and their pinned state."
      properties = [:]
      required = []
    case .pluginPin:
      description = "Admin-only pin or unpin of an Arisoo plugin."
      properties = ["id": string, "pinned": bool]
      required = ["id", "pinned"]
    case .openbotOverview:
      description = "Read-only OpenBot connector overview and health counts."
      properties = ["connector_id": string]
      required = []
    case .openbotAgents:
      description = "Read-only listing of OpenBot agents."
      properties = ["connector_id": string]
      required = []
    case .openbotRoutines:
      description = "Read-only listing of OpenBot routines."
      properties = ["connector_id": string, "agent_id": string]
      required = []
    case .openbotRuns:
      description = "Read-only listing of recent OpenBot routine runs."
      properties = ["connector_id": string, "routine_id": string, "agent_id": string, "limit": Self.property("integer")]
      required = []
    case .openbotThreads:
      description = "Read-only listing of OpenBot conversation threads."
      properties = ["connector_id": string, "agent_id": string, "limit": Self.property("integer")]
      required = []
    case .openbotPending:
      description = "Read-only inspection of pending prompts and approvals for an OpenBot agent."
      properties = ["connector_id": string, "agent_id": string]
      required = ["agent_id"]
    case .openbotMCPList:
      description = "Read-only listing of redacted OpenBot MCP servers and ACL rules."
      properties = ["connector_id": string]
      required = []
    case .openbotCatalog:
      description = "Read-only listing of available OpenBot provider/model catalog entries."
      properties = ["connector_id": string]
      required = []
    case .openbotSendMessage:
      description = "Admin-only message send to an allowlisted OpenBot agent via official HTTP API."
      properties = ["connector_id": string, "agent_id": string, "text": string, "client_message_id": string]
      required = ["agent_id", "text"]
    case .openbotAnswerPrompt:
      description = "Admin-only answer to a pending OpenBot interactive prompt."
      properties = ["connector_id": string, "agent_id": string, "request_id": string, "answers": Self.property("object")]
      required = ["agent_id", "request_id", "answers"]
    case .openbotAnswerApproval:
      description = "Admin-only decision on a pending OpenBot approval request."
      properties = ["connector_id": string, "agent_id": string, "request_id": string, "decision": string]
      required = ["agent_id", "request_id", "decision"]
    case .openbotRoutineCreate:
      description = "Admin-only creation of an OpenBot routine via official HTTP API."
      properties = [
        "connector_id": string, "agent_id": string, "name": string,
        "instruction": string, "schedule": Self.property("object"),
        "active": bool, "timezone": string,
      ]
      required = ["agent_id", "name", "instruction", "schedule"]
    case .openbotRoutineUpdate:
      description = "Admin-only update of an OpenBot routine via official HTTP API."
      properties = [
        "connector_id": string, "agent_id": string, "routine_id": string,
        "name": string, "instruction": string, "active": bool,
        "timezone": string, "schedule": Self.property("object"),
      ]
      required = ["agent_id", "routine_id"]
    case .openbotRoutineDelete:
      description = "Admin-only deletion of an OpenBot routine via official HTTP API."
      properties = ["connector_id": string, "agent_id": string, "routine_id": string]
      required = ["agent_id", "routine_id"]
    case .openbotAgentSettings:
      description = "Admin-only update of an OpenBot agent's model/provider/reasoning settings."
      properties = [
        "connector_id": string, "agent_id": string,
        "model": string, "provider": string, "reasoning_effort": string, "provider_account_id": string,
      ]
      required = ["agent_id"]
    case .openbotAgentInstructions:
      description = "Admin-only read or update of an OpenBot agent's AGENTS.md instructions."
      properties = ["connector_id": string, "agent_id": string, "text": string]
      required = ["agent_id"]
    case .openbotMCPACLSet:
      description = "Admin-only atomic update of OpenBot MCP server access rules."
      properties = [
        "connector_id": string, "server_id": string,
        "everyone": Self.property("string", choices: ["none", "use", "manage"]),
        "agents": Self.property("array"),
      ]
      required = ["server_id", "everyone"]
    case .openbotMCPTest:
      description = "Admin-only safe JSON-RPC initialize probe against a configured OpenBot MCP server."
      properties = ["connector_id": string, "server_id": string]
      required = ["server_id"]
    case .hostServices:
      description = "List macOS LaunchAgents, LaunchDaemons (read-only), cron entries, and Docker containers."
      properties = [
        "kind": string, "contour": string, "state": string,
        "homelab_only": bool, "q": string, "refresh": bool,
      ]
      required = []
    case .hostServiceInspect:
      description = "Inspect a host service including ports, dependencies, and redacted plist XML."
      properties = ["id": string]
      required = ["id"]
    case .hostServiceLogs:
      description = "Tail declared stdout/stderr log paths for a host service."
      properties = [
        "id": string,
        "stream": Self.property("string", choices: ["stdout", "stderr", "both"]),
        "lines": Self.property("integer", defaultValue: .integer(100), maximum: .integer(500)),
      ]
      required = ["id"]
    case .hostPorts:
      description = "Inspect live TCP/UDP port bindings (via netstat -anv) joined with Caddy, Docker, and inventory."
      properties = [
        "port": Self.property("integer"),
        "proto": Self.property("string", choices: ["tcp", "udp"]),
        "state": Self.property("string", choices: ["all", "listening", "conflict", "unregistered", "declared_down"]),
      ]
      required = []
    case .hostServiceControl:
      description = "Admin-only Tier 1 control (user LaunchAgents & Docker). Protected router services are hard-blocked via MCP."
      properties = [
        "id": string,
        "action": Self.property("string", choices: ["start", "stop", "restart", "enable", "disable", "kickstart"]),
      ]
      required = ["id", "action"]
    case .hostServiceUpsert:
      description = "Admin-only atomic user LaunchAgent plist create/update (plutil-linted, prefix-restricted)."
      properties = ["label": string, "plist_xml": string, "reload": bool]
      required = ["label", "plist_xml"]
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
