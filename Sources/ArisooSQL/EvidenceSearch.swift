import ArisooCore
import ArisooEngine
import Foundation

/// A private search provider can return pointers. Text is hydrated from the authoritative catalog.
public protocol EvidencePointerClient: Sendable {
  func search(query: String, tenant: String, domain: String, limit: Int) async throws
    -> [EvidenceSearch.Pointer]
}

/// Explicit scope-to-catalog binding so evidence search never fabricates `lake_<tenant>`.
public struct EvidenceScopeBinding: Sendable, Codable, Equatable {
  public let scope: String
  public let tenant: String
  public let domain: String
  public let catalog: String

  public init(scope: String, tenant: String, domain: String, catalog: String) {
    self.scope = scope
    self.tenant = tenant
    self.domain = domain
    self.catalog = catalog
  }
}

public struct EvidenceSearch: Sendable {
  public struct Pointer: Sendable {
    public let documentID: String
    public let digest: String
    public let ordinal: Int64

    public init(documentID: String, digest: String, ordinal: Int64) {
      self.documentID = documentID
      self.digest = digest
      self.ordinal = ordinal
    }
  }

  public let engine: ArisooEngine
  public let catalog: String
  private let pointers: (any EvidencePointerClient)?

  public init(engine: ArisooEngine, catalog: String, pointers: (any EvidencePointerClient)? = nil) {
    self.engine = engine
    self.catalog = catalog
    self.pointers = pointers
  }

  /// Resolves an explicit `scope` string against configured bindings (fail-closed, no `lake_<tenant>` synthesis).
  public static func resolveScopeBinding(
    scope: String,
    bindings: [EvidenceScopeBinding]
  ) throws -> EvidenceScopeBinding {
    let trimmed = scope.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty,
      let match = bindings.first(where: { $0.scope == trimmed })
    else {
      throw ArisooError.tenantViolation("Unknown or unbound evidence scope '\(trimmed)'.")
    }
    guard TenantScope.isValidIdentifier(match.tenant),
      TenantScope.isValidIdentifier(match.domain),
      TenantScope.isValidIdentifier(match.catalog)
    else {
      throw ArisooError.invalidConfig("Invalid evidence scope binding for '\(trimmed)'.")
    }
    return match
  }

  /// Searches the scoped corpus using an explicit `EvidenceScopeBinding` map.
  public static func search(
    scope: String,
    bindings: [EvidenceScopeBinding],
    engine: ArisooEngine,
    pointers: (any EvidencePointerClient)? = nil,
    query: String,
    level: Int,
    limit: Int,
    maxRounds: Int = 2,
    documentID: String? = nil
  ) async throws -> JSONValue {
    let resolved = try resolveScopeBinding(scope: scope, bindings: bindings)
    let searcher = EvidenceSearch(engine: engine, catalog: resolved.catalog, pointers: pointers)
    return try await searcher.search(
      query: query,
      tenant: resolved.tenant,
      domain: resolved.domain,
      level: level,
      limit: limit,
      maxRounds: maxRounds,
      documentID: documentID
    )
  }

  /// Searches the scoped corpus and returns document pointers, matching snippets, or full chunks.
  public func search(
    query: String, tenant: String, domain: String, level: Int, limit: Int, maxRounds: Int = 2,
    documentID: String? = nil
  ) async throws -> JSONValue {
    guard TenantScope.isValidIdentifier(tenant), TenantScope.isValidIdentifier(domain),
      (0...2).contains(level), (1...2).contains(maxRounds), query.utf8.count <= 2048,
      documentID?.utf8.count ?? 0 <= 256
    else { throw ArisooError.invalidData("Invalid evidence search parameters.") }
    let limit = min(50, max(1, limit))
    let words = query.precomposedStringWithCanonicalMapping.lowercased().split {
      !$0.isLetter && !$0.isNumber
    }.prefix(8).map(String.init)
    guard !words.isEmpty || documentID != nil else {
      throw ArisooError.invalidData("Evidence search requires a query or a document ID.")
    }

    let tenantScope: [CellValue] = [.string(tenant), .string(domain)]
    let table = ArisooEngine.sqlIdentifier(catalog) + ".raw."
    let selection = """
      FROM \(table)docs__chunks c
      JOIN \(table)docs__evidence e USING (tenant, domain, document_id, digest)
      JOIN \(table)docs__heads h USING (tenant, domain, document_id, digest)
      WHERE c.tenant = ? AND c.domain = ?
        AND e.revoked IS FALSE AND h.revoked IS FALSE
        AND NOT EXISTS (
          SELECT 1 FROM \(table)docs__evidence withdrawn
          WHERE (withdrawn.tenant, withdrawn.domain, withdrawn.document_id, withdrawn.digest)
            = (c.tenant, c.domain, c.document_id, c.digest) AND withdrawn.revoked IS NOT FALSE
        )
        AND NOT EXISTS (
          SELECT 1 FROM \(table)docs__heads other
          WHERE other.tenant = c.tenant AND other.domain = c.domain
            AND other.document_id = c.document_id
            AND (other.revoked IS NOT FALSE OR other.digest IS DISTINCT FROM c.digest)
        )
      """
    let projection: String
    if level == 0 {
      projection = "SELECT DISTINCT c.document_id, c.digest, e.kind, 0::BIGINT, ''"
    } else {
      let text = level == 1 ? "left(c.text, 240)" : "c.text"
      projection = "SELECT c.document_id, c.digest, e.kind, c.ordinal, \(text)"
    }
    func run(_ filter: String, _ bindings: [CellValue]) async throws -> QueryTable {
      try await engine.query("""
        \(projection)
        \(selection) \(filter)
        ORDER BY 1, 2, 4 LIMIT \(limit)
        """, bindings: tenantScope + bindings,
        budget: QueryBudget(maxRows: limit, maxBytes: 64 * 1024, timeoutSeconds: 10))
    }
    let identity = documentID.map { _ in " AND c.document_id = ?" } ?? ""
    let idParameter = documentID.map { [CellValue.string($0)] } ?? []
    let predicates = words.map { _ in "contains(nfc_normalize(lower(c.text)), ?)" }
    let parameters = idParameter + words.map(CellValue.string)
    let conjunction = predicates.isEmpty ? "" : " AND " + predicates.joined(separator: " AND ")
    var result = try await run(identity + conjunction, parameters)
    var rounds = 1

    if result.rows.isEmpty, maxRounds == 2, !words.isEmpty {
      rounds = 2
      let suggestions = try await pointers?.search(
        query: query, tenant: tenant, domain: domain, limit: limit) ?? []
      let candidates = suggestions.prefix(limit).filter {
        !$0.documentID.isEmpty && $0.documentID.utf8.count <= 256 && $0.ordinal >= 0
          && $0.digest.wholeMatch(of: /[0-9a-f]{64}/) != nil
      }
      var alternatives = predicates
      var values = parameters
      if !candidates.isEmpty {
        alternatives += candidates.map { _ in "(c.document_id, c.digest, c.ordinal) = (?, ?, ?)" }
        values += candidates.flatMap { [.string($0.documentID), .string($0.digest), .int64($0.ordinal)] }
      }
      let disjunction = identity + " AND (" + alternatives.joined(separator: " OR ") + ")"
      result = try await run(disjunction, values)
    }

    return .object([
      "level": .integer(Int64(level)),
      "rounds": .integer(Int64(rounds)),
      "truncated": .bool(result.truncated),
      "hits": .array(result.rows.map { row in
        var item = [
          "document_id": row[0].jsonValue, "digest": row[1].jsonValue, "kind": row[2].jsonValue,
        ]
        let docID = row[0].textRepresentation
        item["evidence_ref"] = .string(docID.hasPrefix("doc:") ? docID : "doc:" + docID)
        if level > 0 {
          item["ordinal"] = row[3].jsonValue
          item["text"] = row[4].jsonValue
        }
        return .object(item)
      }),
    ])
  }
}

/// Reads pointers from a trusted DuckDB FTS projection scoped to the same tenant and domain.
public struct DuckDBEvidenceIndex: EvidencePointerClient {
  public let engine: ArisooEngine

  public init(engine: ArisooEngine) { self.engine = engine }

  public func search(
    query: String, tenant: String, domain: String, limit: Int
  ) async throws -> [EvidenceSearch.Pointer] {
    let otherScope = try await engine.query("""
      SELECT 1 FROM main.docs_fts_projection
      WHERE tenant IS DISTINCT FROM ? OR domain IS DISTINCT FROM ? LIMIT 1
      """, bindings: [.string(tenant), .string(domain)])
    guard otherScope.returnedRows == 0 else {
      throw ArisooError.tenantViolation("Evidence projection contains multiple scopes.")
    }
    let count = min(50, max(1, limit))
    let result = try await engine.query("""
      SELECT document_id, digest, ordinal
      FROM main.docs_fts_projection
      WHERE tenant = ? AND domain = ?
        AND fts_main_docs_fts_projection.match_bm25(id, nfc_normalize(lower(?))) IS NOT NULL
      ORDER BY fts_main_docs_fts_projection.match_bm25(id, nfc_normalize(lower(?))) DESC,
        document_id, ordinal
      LIMIT \(count)
      """, bindings: [.string(tenant), .string(domain), .string(query), .string(query)])
    return result.rows.compactMap { row in
      guard case .string(let documentID) = row[0], case .string(let digest) = row[1],
        case .int64(let ordinal) = row[2]
      else { return nil }
      return .init(documentID: documentID, digest: digest, ordinal: ordinal)
    }
  }

  /// Rebuilds the optional local projection. Extension loading is an administrator operation.
  public static func buildSQL() -> String {
    """
    PRAGMA create_fts_index('main.docs_fts_projection', 'id', 'text',
      stemmer = 'none', stopwords = 'none', ignore = '[^a-zа-яё]+', lower = 1,
      strip_accents = 0, overwrite = 1);
    """
  }
}
