import Foundation

/// Access capability tier for an MCP profile.
public enum MCPAccessMode: String, Sendable, Codable, CaseIterable {
  case readonly
  case readwrite
  case author
  case admin

  public var allowsWrites: Bool {
    switch self {
    case .readonly: false
    case .readwrite, .author, .admin: true
    }
  }

  public var allowsDDL: Bool {
    switch self {
    case .author, .admin: true
    case .readonly, .readwrite: false
    }
  }

  public var allowsAuthorTools: Bool {
    switch self {
    case .author, .admin: true
    case .readonly, .readwrite: false
    }
  }

  public var allowsAdminTools: Bool {
    switch self {
    case .admin: true
    case .readonly, .readwrite, .author: false
    }
  }
}

/// Declarative fine-grained RBAC profile loaded from `[mcp.profiles.<name>]` in `arisoo.toml`.
public struct MCPAccessProfile: Sendable, Codable, Equatable {
  public static let dataReadOnlyTools: [String] = [
    "arisoo_catalog",
    "arisoo_query",
    "arisoo_semantic_search",
    "arisoo_semantic_get",
    "arisoo_metric_query",
    "arisoo_rag_search",
  ]

  public static let dataReadWriteTools: [String] = dataReadOnlyTools + [
    "arisoo_execute_write",
    "arisoo_ingest_upsert",
  ]

  public static let openbotReadTools: [String] = [
    "arisoo_plugins_list",
    "arisoo_openbot_overview",
    "arisoo_openbot_agents",
    "arisoo_openbot_routines",
    "arisoo_openbot_runs",
    "arisoo_openbot_threads",
    "arisoo_openbot_pending",
    "arisoo_openbot_mcp_list",
    "arisoo_openbot_catalog",
  ]

  public static let opsReadOnlyTools: [String] = [
    "arisoo_catalog",
    "arisoo_freshness",
    "arisoo_lineage",
    "arisoo_runs",
    "arisoo_sources",
    "arisoo_host_services",
    "arisoo_host_service_inspect",
    "arisoo_host_service_logs",
    "arisoo_host_ports",
  ] + openbotReadTools

  public static let wikiReadTools: [String] = [
    "arisoo_wiki_search",
    "arisoo_wiki_read",
    "arisoo_wiki_lint",
    "arisoo_graphify_context",
  ]

  public static let ingestAuthorTools: [String] = [
    "arisoo_ingest_document",
    "arisoo_ingest_event",
    "arisoo_ingest_media",
  ]

  public static let adminOnlyTools: [String] = [
    "arisoo_connector_list",
    "arisoo_connector_inspect",
    "arisoo_connector_routine_update",
    "arisoo_ingest_approve",
    "arisoo_plugin_pin",
    "arisoo_openbot_send_message",
    "arisoo_openbot_answer_prompt",
    "arisoo_openbot_answer_approval",
    "arisoo_openbot_routine_create",
    "arisoo_openbot_routine_update",
    "arisoo_openbot_routine_delete",
    "arisoo_openbot_agent_settings",
    "arisoo_openbot_agent_instructions",
    "arisoo_openbot_mcp_acl_set",
    "arisoo_openbot_mcp_test",
    "arisoo_host_service_control",
    "arisoo_host_service_upsert",
  ]

  public static let authorTools: [String] = Array(
    Set(dataReadWriteTools + opsReadOnlyTools + wikiReadTools + ingestAuthorTools + [
      "arisoo_propose_model",
      "arisoo_apply_model",
      "arisoo_trigger",
    ])
  ).sorted()

  public static let allCanonicalTools: [String] = Array(
    Set(authorTools + adminOnlyTools)
  ).sorted()

  public static let readOnlyCanonicalTools: Set<String> = Set(
    dataReadOnlyTools + opsReadOnlyTools + wikiReadTools
  )

  public static let readWriteCanonicalTools: Set<String> = Set(
    dataReadWriteTools + opsReadOnlyTools + wikiReadTools
  )

  public static let legacyToolAliases: [String: String] = [
    "execute_query": "arisoo_query",
    "list_tables": "arisoo_catalog",
    "list_columns": "arisoo_catalog",
  ]

  public static let toolPresets: [String: [String]] = [
    "data_readonly": dataReadOnlyTools,
    "data_readwrite": dataReadWriteTools,
    "ops_readonly": opsReadOnlyTools,
    "openbot_readonly": openbotReadTools,
    "wiki_readonly": wikiReadTools,
    "author": authorTools,
    "admin": adminOnlyTools,
    "full": allCanonicalTools,
  ]

  public var name: String
  public var mode: MCPAccessMode
  public var tenant: String
  public var allowSharedWrite: Bool
  public var allowedCatalogs: [String]
  public var allowedSchemas: [String]
  public var deniedSchemas: [String]
  public var allowedTables: [String]
  public var deniedTables: [String]
  public var allowedTools: [String]
  public var compatDucklakeRO: Bool
  public var description: String?

  public init(
    name: String,
    mode: MCPAccessMode = .readonly,
    tenant: String = "shared",
    allowSharedWrite: Bool = false,
    allowedCatalogs: [String] = [],
    allowedSchemas: [String] = [],
    deniedSchemas: [String] = [],
    allowedTables: [String] = [],
    deniedTables: [String] = [],
    allowedTools: [String] = [],
    compatDucklakeRO: Bool = false,
    description: String? = nil
  ) {
    self.name = name
    self.mode = mode
    self.tenant = tenant
    self.allowSharedWrite = allowSharedWrite
    self.allowedCatalogs = Self.normalizeList(allowedCatalogs)
    self.allowedSchemas = Self.normalizeList(allowedSchemas)
    self.deniedSchemas = Self.normalizeList(deniedSchemas)
    self.allowedTables = Self.normalizeList(allowedTables)
    self.deniedTables = Self.normalizeList(deniedTables)
    self.allowedTools = Self.normalizeList(allowedTools)
    self.compatDucklakeRO = compatDucklakeRO
    self.description = description
  }

  /// Resolves the profile's `tenant` string into a validated `TenantScope`.
  public func resolvedTenantScope() throws -> TenantScope {
    try TenantScope(raw: tenant)
  }

  /// True when any catalog, schema, or table allowlist or denylist is configured.
  public var hasScopeRestrictions: Bool {
    !allowedCatalogs.isEmpty
      || !allowedSchemas.isEmpty
      || !deniedSchemas.isEmpty
      || !allowedTables.isEmpty
      || !deniedTables.isEmpty
  }

  /// True when an explicit positive allowlist restricts discoverable catalogs, schemas, or tables.
  public var hasPositiveAllowlist: Bool {
    !allowedCatalogs.isEmpty || !allowedSchemas.isEmpty || !allowedTables.isEmpty
  }

  /// Tools permitted by this profile's `mode` alone, before applying `allowedTools`.
  public func modeAllowedCanonicalTools() -> Set<String> {
    switch mode {
    case .readonly:
      Self.readOnlyCanonicalTools
    case .readwrite:
      Self.readWriteCanonicalTools
    case .author:
      Set(Self.authorTools)
    case .admin:
      Set(Self.allCanonicalTools)
    }
  }

  /// Expands `allowedTools` presets and explicit tool names, then intersects with `mode`.
  /// When `allowedTools` is empty, all tools permitted by `mode` are allowed.
  public func resolvedAllowedTools() -> Set<String> {
    let modeCap = modeAllowedCanonicalTools()
    guard !allowedTools.isEmpty else {
      return modeCap
    }
    var requested: Set<String> = []
    for rawEntry in allowedTools {
      let entry = rawEntry.lowercased()
      if let presetTools = Self.toolPresets[entry] {
        requested.formUnion(presetTools)
      } else if let canonical = Self.legacyToolAliases[entry] {
        requested.insert(canonical)
        requested.insert(entry)
      } else {
        requested.insert(entry)
      }
    }
    // Keep canonical tools permitted by mode; also keep legacy aliases whose canonical tool is allowed.
    var effective: Set<String> = []
    for tool in requested {
      if modeCap.contains(tool) {
        effective.insert(tool)
      } else if let canonical = Self.legacyToolAliases[tool], modeCap.contains(canonical) {
        effective.insert(tool)
      }
    }
    return effective
  }

  /// Returns whether a canonical or legacy MCP tool name is permitted under this profile.
  public func allowsTool(_ toolName: String) -> Bool {
    let lower = toolName.lowercased()
    let modeCap = modeAllowedCanonicalTools()
    let canonical = Self.legacyToolAliases[lower] ?? lower
    guard modeCap.contains(canonical) else { return false }
    guard !allowedTools.isEmpty else { return true }
    let resolved = resolvedAllowedTools()
    if resolved.contains(lower) { return true }
    if Self.legacyToolAliases[lower] != nil, resolved.contains(canonical) {
      return true
    }
    return false
  }

  /// Checks whether a catalog name is allowed by this profile (case-insensitive).
  public func allowsCatalog(_ catalog: String) -> Bool {
    guard !allowedCatalogs.isEmpty else { return true }
    let lower = catalog.lowercased()
    return allowedCatalogs.contains { Self.matchesPattern(lower, pattern: $0) }
  }

  /// Checks whether a schema name (optionally qualified with catalog) is permitted.
  public func allowsSchema(_ schema: String, catalog: String? = nil) -> Bool {
    let lowerSchema = schema.lowercased()
    if let catalog, !catalog.isEmpty, !allowsCatalog(catalog) {
      return false
    }
    let qualified = catalog.map { "\($0.lowercased()).\(lowerSchema)" }

    for denied in deniedSchemas {
      if Self.matchesPattern(lowerSchema, pattern: denied) { return false }
      if let qualified, Self.matchesPattern(qualified, pattern: denied) { return false }
    }

    if !allowedSchemas.isEmpty {
      let matchedSchema = allowedSchemas.contains { pattern in
        if Self.matchesPattern(lowerSchema, pattern: pattern) { return true }
        if let qualified, Self.matchesPattern(qualified, pattern: pattern) { return true }
        return false
      }
      if matchedSchema { return true }
      // Also allow discovering a schema if allowedTables explicitly references a table inside it.
      if !allowedTables.isEmpty {
        return allowedTables.contains { pattern in
          let parts = pattern.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
          if parts.count == 2 {
            return Self.matchesPattern(lowerSchema, pattern: parts[0])
          } else if parts.count >= 3 {
            if let catalog, !catalog.isEmpty {
              return Self.matchesPattern(catalog.lowercased(), pattern: parts[0])
                && Self.matchesPattern(lowerSchema, pattern: parts[1])
            }
            return Self.matchesPattern(lowerSchema, pattern: parts[1])
          }
          return false
        }
      }
      return false
    }

    if !allowedTables.isEmpty {
      return allowedTables.contains { pattern in
        let parts = pattern.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 1 { return true }
        if parts.count == 2 {
          return Self.matchesPattern(lowerSchema, pattern: parts[0])
        }
        if let catalog, !catalog.isEmpty {
          return Self.matchesPattern(catalog.lowercased(), pattern: parts[0])
            && Self.matchesPattern(lowerSchema, pattern: parts[1])
        }
        return Self.matchesPattern(lowerSchema, pattern: parts[1])
      }
    }

    return true
  }

  /// Checks whether a table reference (`catalog.schema.table`, `schema.table`, or `table`) is permitted.
  public func allowsTable(
    catalog: String? = nil,
    schema: String?,
    table: String
  ) -> Bool {
    let lowerTable = table.lowercased()
    let lowerSchema = schema?.lowercased()
    let lowerCatalog = catalog?.lowercased()

    if let lowerCatalog, !lowerCatalog.isEmpty, !allowsCatalog(lowerCatalog) {
      return false
    }

    if let lowerSchema, !lowerSchema.isEmpty {
      let qualifiedSchema = lowerCatalog.map { "\($0).\(lowerSchema)" }
      for denied in deniedSchemas {
        if Self.matchesPattern(lowerSchema, pattern: denied) { return false }
        if let qualifiedSchema, Self.matchesPattern(qualifiedSchema, pattern: denied) { return false }
      }
    }

    let candidates = Self.tableCandidates(catalog: lowerCatalog, schema: lowerSchema, table: lowerTable)
    for denied in deniedTables {
      if candidates.contains(where: { Self.matchesPattern($0, pattern: denied) }) {
        return false
      }
      if lowerSchema == nil,
        denied.split(separator: ".").count >= 2,
        Self.matchesTablePatternUnqualified(table: lowerTable, pattern: denied)
      {
        return false
      }
    }

    if !allowedTables.isEmpty {
      return allowedTables.contains { pattern in
        Self.matchesTableRule(
          catalog: lowerCatalog,
          schema: lowerSchema,
          table: lowerTable,
          pattern: pattern
        )
      }
    }

    if !allowedSchemas.isEmpty {
      guard let lowerSchema, !lowerSchema.isEmpty else { return false }
      let qualifiedSchema = lowerCatalog.map { "\($0).\(lowerSchema)" }
      return allowedSchemas.contains { pattern in
        if Self.matchesPattern(lowerSchema, pattern: pattern) { return true }
        if let qualifiedSchema, Self.matchesPattern(qualifiedSchema, pattern: pattern) { return true }
        return false
      }
    }

    return true
  }

  /// Checks whether a RAG domain matches the profile's tenant and schema/table restrictions.
  public func allowsDomain(_ domain: String) -> Bool {
    let lower = domain.lowercased()
    guard TenantScope.isValidIdentifier(lower) else { return false }
    // Deny if domain name itself is in deniedSchemas.
    if deniedSchemas.contains(where: { Self.matchesPattern(lower, pattern: $0) }) {
      return false
    }
    if !allowedSchemas.isEmpty || !allowedTables.isEmpty {
      let schemaMatch = allowedSchemas.contains { pattern in
        let parts = pattern.split(separator: ".").map(String.init)
        let target = parts.last ?? pattern
        return Self.matchesPattern(lower, pattern: target)
      }
      let tableMatch = allowedTables.contains { pattern in
        let parts = pattern.split(separator: ".").map(String.init)
        // Match domain against table prefix (e.g. "marts.health__*" -> "health") or exact table.
        if let tablePart = parts.last {
          if tablePart == "*", parts.count >= 2,
            Self.matchesPattern(lower, pattern: parts[parts.count - 2])
          {
            return true
          }
          if Self.matchesPattern(lower, pattern: tablePart) { return true }
          if let prefix = tablePart.split(separator: "_", maxSplits: 1).first,
            tablePart.contains("__"),
            Self.matchesPattern(lower, pattern: String(prefix))
          {
            return true
          }
          let bare = tablePart.replacingOccurrences(of: "*", with: "")
          if !bare.isEmpty, lower == bare || bare.hasPrefix("\(lower)__") {
            return true
          }
        }
        return false
      }
      return schemaMatch || tableMatch
    }
    return true
  }

  /// Compact JSON metadata representation suitable for Web UI and CLI status output.
  public var jsonValue: JSONValue {
    var obj: [String: JSONValue] = [
      "name": .string(name),
      "mode": .string(mode.rawValue),
      "tenant": .string(tenant),
      "allow_shared_write": .bool(allowSharedWrite),
      "allowed_catalogs": .array(allowedCatalogs.map(JSONValue.string)),
      "allowed_schemas": .array(allowedSchemas.map(JSONValue.string)),
      "denied_schemas": .array(deniedSchemas.map(JSONValue.string)),
      "allowed_tables": .array(allowedTables.map(JSONValue.string)),
      "denied_tables": .array(deniedTables.map(JSONValue.string)),
      "allowed_tools": .array(allowedTools.map(JSONValue.string)),
      "resolved_tools": .array(resolvedAllowedTools().sorted().map(JSONValue.string)),
      "compat_ducklake_ro": .bool(compatDucklakeRO),
    ]
    if let description {
      obj["description"] = .string(description)
    }
    return .object(obj)
  }

  /// Parses all `[mcp.profiles.<name>]` sections from a TOML table map.
  public static func parseProfiles(
    from tables: [String: [String: JSONValue]]
  ) throws -> [String: MCPAccessProfile] {
    var profiles: [String: MCPAccessProfile] = [:]
    let prefix = "mcp.profiles."
    for (section, values) in tables where section.hasPrefix(prefix) {
      let profileName = String(section.dropFirst(prefix.count))
      profiles[profileName] = try parse(name: profileName, table: values)
    }
    return profiles
  }

  /// Parses a single `[mcp.profiles.<name>]` TOML table.
  public static func parse(
    name: String,
    table values: [String: JSONValue]
  ) throws -> MCPAccessProfile {
    guard isValidProfileName(name) else {
      throw ArisooError.invalidConfig(
        "Invalid MCP profile name '\(name)'. Use letters, digits, '_', or '-'."
      )
    }
    let rawMode = values["mode"]?.stringValue ?? MCPAccessMode.readonly.rawValue
    guard let mode = MCPAccessMode(rawValue: rawMode.lowercased()) else {
      throw ArisooError.invalidConfig(
        "Invalid mode '\(rawMode)' in [mcp.profiles.\(name)]. Use: readonly, readwrite, author, admin."
      )
    }
    let tenant = values["tenant"]?.stringValue ?? "shared"
    _ = try TenantScope(raw: tenant)

    let allowedTools = values["allowed_tools"]?.arrayValue?.compactMap(\.stringValue) ?? []
    let validToolNames = Set(allCanonicalTools)
      .union(legacyToolAliases.keys)
      .union(toolPresets.keys)
    for rawTool in allowedTools {
      let lower = rawTool.lowercased()
      guard validToolNames.contains(lower) else {
        throw ArisooError.invalidConfig(
          "Unknown tool or preset '\(rawTool)' in [mcp.profiles.\(name)]."
        )
      }
    }

    return MCPAccessProfile(
      name: name,
      mode: mode,
      tenant: tenant,
      allowSharedWrite: values["allow_shared_write"]?.boolValue ?? false,
      allowedCatalogs: values["allowed_catalogs"]?.arrayValue?.compactMap(\.stringValue) ?? [],
      allowedSchemas: values["allowed_schemas"]?.arrayValue?.compactMap(\.stringValue) ?? [],
      deniedSchemas: values["denied_schemas"]?.arrayValue?.compactMap(\.stringValue) ?? [],
      allowedTables: values["allowed_tables"]?.arrayValue?.compactMap(\.stringValue) ?? [],
      deniedTables: values["denied_tables"]?.arrayValue?.compactMap(\.stringValue) ?? [],
      allowedTools: allowedTools,
      compatDucklakeRO: values["compat_ducklake_ro"]?.boolValue ?? false,
      description: values["description"]?.stringValue
    )
  }

  public static func isValidProfileName(_ name: String) -> Bool {
    guard !name.isEmpty, name.count <= 64 else { return false }
    return name.utf8.allSatisfy { byte in
      (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
        || byte == 95 || byte == 45
    }
  }

  /// Matches a lowercased string against a glob pattern supporting `*` and `?` wildcards.
  public static func matchesPattern(_ value: String, pattern: String) -> Bool {
    let v = Array(value.lowercased().utf8)
    let p = Array(pattern.lowercased().utf8)
    var vi = 0
    var pi = 0
    var starIndex = -1
    var matchIndex = 0
    while vi < v.count {
      if pi < p.count, p[pi] == 63 || p[pi] == v[vi] {
        vi += 1
        pi += 1
      } else if pi < p.count, p[pi] == 42 {
        starIndex = pi
        matchIndex = vi
        pi += 1
      } else if starIndex != -1 {
        pi = starIndex + 1
        matchIndex += 1
        vi = matchIndex
      } else {
        return false
      }
    }
    while pi < p.count, p[pi] == 42 { pi += 1 }
    return pi == p.count
  }

  private static func normalizeList(_ values: [String]) -> [String] {
    values
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
      .filter { !$0.isEmpty }
  }

  private static func tableCandidates(
    catalog: String?,
    schema: String?,
    table: String
  ) -> [String] {
    var result: [String] = [table]
    if let schema, !schema.isEmpty {
      result.append("\(schema).\(table)")
      if let catalog, !catalog.isEmpty {
        result.append("\(catalog).\(schema).\(table)")
      }
    }
    return result
  }

  private static func matchesTablePatternUnqualified(table: String, pattern: String) -> Bool {
    guard let lastPart = pattern.split(separator: ".").last else { return false }
    return matchesPattern(table, pattern: String(lastPart))
  }

  private static func matchesTableRule(
    catalog: String?,
    schema: String?,
    table: String,
    pattern: String
  ) -> Bool {
    let parts = pattern.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    switch parts.count {
    case 1:
      return matchesPattern(table, pattern: parts[0])
    case 2:
      guard let schema, !schema.isEmpty else { return false }
      return matchesPattern(schema, pattern: parts[0])
        && matchesPattern(table, pattern: parts[1])
    case 3:
      guard let schema, !schema.isEmpty else { return false }
      if let catalog, !catalog.isEmpty {
        return matchesPattern(catalog, pattern: parts[0])
          && matchesPattern(schema, pattern: parts[1])
          && matchesPattern(table, pattern: parts[2])
      }
      // When SQL omits catalog (e.g. `FROM marts.health__nights`), match schema + table against
      // the 2nd and 3rd segments of `catalog.schema.table` (caller validates active catalog separately).
      return matchesPattern(schema, pattern: parts[1])
        && matchesPattern(table, pattern: parts[2])
    default:
      return false
    }
  }
}
