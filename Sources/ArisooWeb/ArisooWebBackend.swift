import ArisooCore
import ArisooSQL
import Foundation

/// Supplies project data and control-plane operations for the Arisoo web server.
public protocol ArisooWebBackend: Sendable {
  var projectName: String { get }
  var executor: any QueryExecutor { get }
  var memoryStore: (any MemoryStoreProvider)? { get }
  var privateMemoryCollections: [String] { get }
  func verifyMemoryUnlockToken(_ token: String) async -> Bool
  func memorySessionSigningKey() async -> Data?
  func health() async -> JSONValue
  func listJobs() async -> [JobSpec]
  func recentRuns(limit: Int) async throws -> [JobRunRecord]
  func triggerJob(id: String) async throws -> JobRunRecord
  func listModels() async -> [ModelSpec]

  /// Returns a graph with `nodes` (IDs or metadata objects) and `edges` (`from` and `to` IDs).
  func lineageGraph() async -> JSONValue

  func freshness() async throws -> [FreshnessStatus]
  func listTenants() async -> [String]

  /// Enforces the project's read-only SQL policy and applies the requested row limit.
  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable

  /// Returns a structured DuckDB JSON execution plan (`EXPLAIN [ANALYZE] (FORMAT JSON)`).
  func explainSQL(_ sql: String, analyze: Bool) async throws -> JSONValue

  // Extended Airflow/Dagster-grade control-plane methods with default implementations
  // so lightweight mocks and existing conformances remain source-compatible.
  func toggleJob(id: String, enabled: Bool) async throws -> JobSpec
  func triggerJob(id: String, params: [String: String]) async throws -> JobRunRecord
  func triggerAllJobs() async throws -> [JobRunRecord]
  func recentRuns(jobID: String?, status: String?, limit: Int) async throws -> [JobRunRecord]
  func listAudits() async -> [AuditSpec]
  func listSemanticEntries() async -> [JSONValue]
  func runAudits() async throws -> [AuditOutcome]
  func planModels() async throws -> [String]
  func applyModels(only: [String]?, startDS: String?, endDS: String?) async throws -> [ModelRunOutcome]
  func proposeModel(
    name: String, kind: String, sql: String, doc: String?
  ) async throws -> ModelProposalReport
  func catalogMetadata() async throws -> JSONValue
  func catalogMetadata(
    schema: String?, table: String?, search: String?, includeDetails: Bool?
  ) async throws -> JSONValue

  func listSources() async -> [FederationSource]
  func systemInfo() async throws -> JSONValue
  func compileSQL(_ sql: String, params: [String: String]) throws -> JSONValue
  func runMaintenance(deleteThreshold: Double, expireDays: Int) async throws -> JSONValue
  func runCatalogVacuum() async throws -> JSONValue
  func listDAGs() async -> [DAGMetadata]
  func listXCom(dagID: String?, runID: String?, limit: Int) async throws -> [XComEntry]
  func pushXCom(_ entry: XComEntry) async throws
  func deleteXCom(dagID: String, runID: String, taskID: String, key: String) async throws
  func listVariables() async throws -> [VariableRecord]
  func setVariable(key: String, value: String, description: String?) async throws
  func deleteVariable(key: String) async throws
  func secretNamespaces() async -> [String]
  func listSecrets() async -> [SecretDescriptor]
  func setSecret(name: String, value: String, namespace: String) async throws
  func deleteSecret(name: String, namespace: String) async throws
}

public extension ArisooWebBackend {
  var memoryStore: (any MemoryStoreProvider)? { nil }
  var privateMemoryCollections: [String] { [] }
  func verifyMemoryUnlockToken(_ token: String) async -> Bool { false }
  func memorySessionSigningKey() async -> Data? { nil }

  func toggleJob(id: String, enabled: Bool) async throws -> JobSpec {
    throw ArisooError.executionFailed("Job toggling is not supported by this backend.")
  }

  func triggerJob(id: String, params: [String: String]) async throws -> JobRunRecord {
    try await triggerJob(id: id)
  }

  func triggerAllJobs() async throws -> [JobRunRecord] {
    throw ArisooError.executionFailed("Bulk job triggering is not supported by this backend.")
  }

  func recentRuns(jobID: String?, status: String?, limit: Int) async throws -> [JobRunRecord] {
    let all = try await recentRuns(limit: limit)
    return all.filter { run in
      (jobID == nil || run.jobID == jobID)
        && (status == nil || run.status.rawValue == status)
    }
  }

  func listAudits() async -> [AuditSpec] { [] }

  func listSemanticEntries() async -> [JSONValue] { [] }

  func runAudits() async throws -> [AuditOutcome] { [] }

  func planModels() async throws -> [String] { [] }

  func applyModels(
    only: [String]?, startDS: String?, endDS: String?
  ) async throws -> [ModelRunOutcome] {
    throw ArisooError.executionFailed("Model apply is not supported by this backend.")
  }

  func proposeModel(
    name: String, kind: String, sql: String, doc: String?
  ) async throws -> ModelProposalReport {
    throw ArisooError.executionFailed("Model proposal is not supported by this backend.")
  }

  func catalogMetadata() async throws -> JSONValue {
    .object(["schemas": .array([])])
  }

  func catalogMetadata(
    schema: String?, table: String?, search: String?, includeDetails: Bool?
  ) async throws -> JSONValue {
    try await catalogMetadata()
  }

  func explainSQL(_ sql: String, analyze: Bool) async throws -> JSONValue {
    let prefix = analyze ? "EXPLAIN (ANALYZE, FORMAT JSON) " : "EXPLAIN (FORMAT JSON) "
    let table = try await runReadOnlySQL(prefix + sql, maxRows: 50)
    let raw = table.rows.compactMap { $0.last?.textRepresentation }.joined(separator: "\n")
    let parsed = (try? JSONDecoder().decode(JSONValue.self, from: Data(raw.utf8)))
    var obj: [String: JSONValue] = [
      "mode": .string(analyze ? "analyze" : "explain"),
      "elapsedMs": .number(table.elapsedMs),
    ]
    if let parsed { obj["plan"] = parsed } else { obj["rawText"] = .string(raw) }
    return .object(obj)
  }

  func listSources() async -> [FederationSource] { [] }

  func systemInfo() async throws -> JSONValue {
    .object(["project": .string(projectName), "version": .string(ArisooVersion.current)])
  }

  func compileSQL(_ sql: String, params: [String: String]) throws -> JSONValue {
    let compiled = try ArisooSQLCompiler.compile(sql, params: params)
    return .object([
      "sql": .string(compiled.sql),
      "usedFeatures": .array(compiled.usedFeatures.map(JSONValue.string)),
      "references": .array(compiled.references.map(JSONValue.string)),
    ])
  }

  func runMaintenance(deleteThreshold: Double, expireDays: Int) async throws -> JSONValue {
    throw ArisooError.executionFailed("Maintenance is not supported by this backend.")
  }

  func runCatalogVacuum() async throws -> JSONValue {
    throw ArisooError.executionFailed("Catalog vacuum is not supported by this backend.")
  }

  func listDAGs() async -> [DAGMetadata] { [] }

  func listXCom(dagID: String?, runID: String?, limit: Int) async throws -> [XComEntry] { [] }

  func pushXCom(_ entry: XComEntry) async throws {
    throw ArisooError.executionFailed("XCom storage is not supported by this backend.")
  }

  func deleteXCom(dagID: String, runID: String, taskID: String, key: String) async throws {
    throw ArisooError.executionFailed("XCom storage is not supported by this backend.")
  }

  func listVariables() async throws -> [VariableRecord] { [] }

  func setVariable(key: String, value: String, description: String?) async throws {
    throw ArisooError.executionFailed("Variables storage is not supported by this backend.")
  }

  func deleteVariable(key: String) async throws {
    throw ArisooError.executionFailed("Variables storage is not supported by this backend.")
  }

  func secretNamespaces() async -> [String] { [SecretNamespaceSpec.defaultArisoo.id] }

  func listSecrets() async -> [SecretDescriptor] { [] }

  func setSecret(name: String, value: String, namespace: String) async throws {
    throw ArisooError.executionFailed("Keychain secrets management is not supported by this backend.")
  }

  func deleteSecret(name: String, namespace: String) async throws {
    throw ArisooError.executionFailed("Keychain secrets management is not supported by this backend.")
  }
}
