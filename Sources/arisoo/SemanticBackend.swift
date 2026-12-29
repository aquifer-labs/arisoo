import ArisooCore
import ArisooEngine
import ArisooMCP
import ArisooSQL
import Foundation

extension LiveMCPBackend {
  func semantic(_ operation: SemanticOperation, arguments: [String: JSONValue]) async throws
    -> JSONValue
  {
    try await semantic(operation, arguments: arguments, proposer: nil)
  }

  func semantic(
    _ operation: SemanticOperation,
    arguments: [String: JSONValue],
    proposer: String?
  ) async throws -> JSONValue {
    guard let rawDomain = arguments["domain"]?.stringValue,
      TenantScope.isValidIdentifier(rawDomain.lowercased()),
      tenant != .tenantTemplate
    else { throw ArisooError.tenantViolation("An authorized domain is required.") }
    let domain = rawDomain.lowercased()
    if case .tenant(let id) = tenant {
      guard let scope = config.tenants[id],
        scope.domains.isEmpty || scope.domains.contains(where: { $0.lowercased() == domain })
      else { throw ArisooError.tenantViolation("Domain is outside the configured tenant scope.") }
    }
    guard let engine = executor as? ArisooEngine else {
      throw ArisooError.executionFailed("A DuckDB engine is required.")
    }
    func string(_ key: String) throws -> String {
      guard let value = arguments[key]?.stringValue, !value.isEmpty else {
        throw ArisooError.invalidData("Missing \(key).")
      }
      return value
    }
    switch operation {
    case .rag:
      var index: ArisooEngine?
      if let template = config.evidenceProjectionPath {
        let path = template.replacingOccurrences(of: "{tenant}", with: tenant.label)
          .replacingOccurrences(of: "{domain}", with: domain)
        let resolvedPath = config.resolvedPath(path)
        if FileManager.default.fileExists(atPath: resolvedPath) {
          let quoted = ArisooEngine.sqlSingleQuoted(resolvedPath)
          index = try? ArisooEngine(config: EngineConfig(attachStatements: [
            "LOAD fts", "ATTACH \(quoted) AS evidence_projection (READ_ONLY)",
            "USE evidence_projection",
          ], sandboxExternalAccess: true))
        }
      }
      let queryStr = arguments["query"]?.stringValue ?? ""
      let level = arguments["level"]?.intValue ?? 0
      let limit = arguments["limit"]?.intValue ?? 12
      let maxRounds = arguments["max_rounds"]?.intValue ?? 2
      let docID = arguments["document_id"]?.stringValue
      let pointerClient = index.map(DuckDBEvidenceIndex.init(engine:))

      do {
        var catalogsToSearch: [String] = []
        if catalogAlias != config.lake.alias {
          if await EvidenceSearch.hasEvidenceTable(engine: engine, catalog: catalogAlias) {
            catalogsToSearch.append(catalogAlias)
          }
          if await EvidenceSearch.hasEvidenceTable(engine: engine, catalog: config.lake.alias) {
            catalogsToSearch.append(config.lake.alias)
          }
        }
        if catalogsToSearch.isEmpty {
          catalogsToSearch = [catalogAlias]
        }

        let result: JSONValue
        if catalogsToSearch.count == 1 {
          let search = EvidenceSearch(
            engine: engine, catalog: catalogsToSearch[0], pointers: pointerClient)
          result = try await search.search(
            query: queryStr, tenant: tenant.label, domain: domain,
            level: level, limit: limit, maxRounds: maxRounds,
            documentID: docID)
        } else {
          var mergedHits: [JSONValue] = []
          var seenKeys = Set<String>()
          var maxRoundSeen: Int64 = 1
          var anyTruncated = false
          for cat in catalogsToSearch {
            let search = EvidenceSearch(engine: engine, catalog: cat, pointers: pointerClient)
            guard let partial = try? await search.search(
              query: queryStr, tenant: tenant.label, domain: domain,
              level: level, limit: limit, maxRounds: maxRounds,
              documentID: docID),
              let obj = partial.objectValue
            else { continue }
            if let r = obj["rounds"]?.intValue {
              maxRoundSeen = max(maxRoundSeen, Int64(r))
            }
            if obj["truncated"]?.boolValue == true {
              anyTruncated = true
            }
            for hit in obj["hits"]?.arrayValue ?? [] {
              guard let hObj = hit.objectValue else { continue }
              let key = "\(hObj["document_id"]?.stringValue ?? "")|\(hObj["digest"]?.stringValue ?? "")|\(hObj["ordinal"]?.intValue ?? -1)"
              if seenKeys.insert(key).inserted {
                mergedHits.append(hit)
              }
            }
          }
          let clampedLimit = min(50, max(1, limit))
          if mergedHits.count > clampedLimit {
            anyTruncated = true
            mergedHits = Array(mergedHits.prefix(clampedLimit))
          }
          result = .object([
            "level": .integer(Int64(level)),
            "rounds": .integer(maxRoundSeen),
            "truncated": .bool(anyTruncated),
            "hits": .array(mergedHits),
          ])
        }
        await index?.close()
        return result
      } catch {
        await index?.close()
        throw error
      }
    case .ingest:
      guard let phase = try IngestUpsert.Phase(rawValue: string("phase")),
        let value = arguments["value"]
      else { throw ArisooError.invalidData("Invalid ingest phase or payload.") }
      guard let effectiveProposer = proposer?.trimmingCharacters(in: .whitespacesAndNewlines),
        !effectiveProposer.isEmpty
      else {
        throw ArisooError.securityViolation(
          "An explicit non-empty authenticated proposer is required for ingest upsert."
        )
      }
      return try await IngestUpsert.run(
        phase: phase, tenant: tenant.label, domain: domain, key: string("key"), value: value,
        proposal: arguments["proposal"]?.stringValue, catalog: catalogAlias, engine: engine,
        proposer: effectiveProposer)
    case .search, .get, .metric:
      break
    }

    let catalog = try SemanticCatalog(directory: URL(fileURLWithPath: config.resolvedPath("semantic")))
    let entries = catalog.visible(tenant: tenant.label, domain: domain)
    if operation == .search {
      let query = arguments["query"]?.stringValue ?? ""
      return .array(entries.lazy.filter { entry in
        query.isEmpty || [entry.id, entry.title, entry.description].contains {
          $0.localizedCaseInsensitiveContains(query)
        }
      }.prefix(50).map {
        .object([
          "id": .string($0.id), "title": .string($0.title),
          "doc": .string(String($0.description.prefix(120))),
        ])
      })
    }

    let id = try string("id")
    guard let entry = entries.first(where: { $0.id == id }) else {
      throw ArisooError.notFound("Semantic entry.")
    }
    let level = arguments["level"]?.intValue ?? 1
    if operation == .get && level == 1 { return try JSONValue.from(entry) }
    guard operation == .metric || level == 2 else {
      throw ArisooError.invalidData("Expected semantic detail level 1 or 2.")
    }
    let sql = try catalog.verifiedSQL(for: entry)
    let compiled = try ArisooSQLCompiler.compile(sql, catalogPrefix: catalogAlias)
    let denied = config.tenants.values.filter { $0.catalogAlias != catalogAlias }.map(\.catalogAlias)
    let sharedSchemas = config.tenants[tenant.label]?.sharedAllowedSchemas ?? []
    try SQLReadOnlyGuard.validate(
      compiled.sql, deniedCatalogPrefixes: denied, tenant: tenant,
      tenantCatalogAlias: catalogAlias, sharedCatalogAlias: config.lake.alias, sharedAllowedSchemas: sharedSchemas)
    if operation == .get {
      return .object(["entry": try JSONValue.from(entry), "sql": .string(compiled.sql)])
    }
    let names = entry.parameters ?? []
    let supplied = arguments["parameters"]?.objectValue ?? [:]
    guard names.count == Set(names).count, Set(names) == Set(supplied.keys) else {
      throw ArisooError.invalidData("Metric parameter names do not match the definition.")
    }
    try ArisooSQLCompiler.validateDeterministicMetric(compiled.sql)
    let bindings: [CellValue] = try names.map { name in
      switch supplied[name] {
      case .null?: .null
      case .bool(let value)?: .bool(value)
      case .integer(let value)?: .int64(value)
      case .number(let value)?: .double(value)
      case .string(let value)? where value.utf8.count <= 4096: .string(value)
      default: throw ArisooError.invalidData("Metric parameters must be bounded scalar values.")
      }
    }
    let result = try await engine.query(compiled.sql, bindings: bindings, budget: .mcpDefault)
    return .object([
      "columns": .array(result.columns.map { .string($0.name) }),
      "rows": .array(result.rows.map { .array($0.map(\.jsonValue)) }),
      "receipt": .object([
        "metric": .string(id), "tenant": .string(tenant.label), "domain": .string(domain),
        "sql_sha256": .string(entry.sqlSHA256 ?? ""), "row_count": .integer(Int64(result.returnedRows)),
        "truncated": .bool(result.truncated),
        "attestation": .string("unattested_local_execution"),
        "attested": .bool(false),
      ]),
    ])
  }
}
