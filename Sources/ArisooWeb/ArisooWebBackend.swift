import ArisooCore

/// Supplies project data and operations for the local web server.
public protocol ArisooWebBackend: Sendable {
  var projectName: String { get }
  var executor: any QueryExecutor { get }
  func health() async -> JSONValue
  func listJobs() async -> [JobSpec]
  func recentRuns(limit: Int) async throws -> [JobRunRecord]
  func triggerJob(id: String) async throws -> JobRunRecord
  func listModels() async -> [ModelSpec]

  /// Returns a graph with `nodes` (IDs and optional labels) and `edges` (`from` and `to` IDs).
  func lineageGraph() async -> JSONValue

  func freshness() async throws -> [FreshnessStatus]
  func listTenants() async -> [String]

  /// Enforces the project's read-only SQL policy and applies the requested row limit.
  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable
}
