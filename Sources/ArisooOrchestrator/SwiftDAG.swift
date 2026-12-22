import ArisooCore
import ArisooPolyglot
import Foundation

/// Collects `DAGTask` entries inside an `ArisooDAG` declaration.
@resultBuilder
public enum DAGBuilder {
  public static func buildBlock(_ components: [DAGTask]...) -> [DAGTask] {
    components.flatMap { $0 }
  }

  public static func buildExpression(_ expression: DAGTask) -> [DAGTask] {
    [expression]
  }

  public static func buildOptional(_ component: [DAGTask]?) -> [DAGTask] {
    component ?? []
  }

  public static func buildEither(first component: [DAGTask]) -> [DAGTask] {
    component
  }

  public static func buildEither(second component: [DAGTask]) -> [DAGTask] {
    component
  }

  public static func buildArray(_ components: [[DAGTask]]) -> [DAGTask] {
    components.flatMap { $0 }
  }
}

/// A single task node in a native Swift `ArisooDAG`.
public struct DAGTask: Sendable {
  fileprivate struct ClosureJob: ArisooJob {
    let id: String
    let body: @Sendable (JobContext, any SecretProvider) async throws -> JobExecutionResult

    func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
      try await body(context, secrets)
    }
  }

  public var id: String
  public var kind: JobKind
  public var pool: PoolName
  public var command: String
  public var args: [String]
  public var workingDirectory: String?
  public var timeoutSeconds: Double
  public var maxRetries: Int
  public var retryBackoffSeconds: Double
  public var jitterSeconds: Double
  public var secretEnvMap: [String: String]
  public var params: [String: String]
  public var dependsOn: [String]
  public var schedule: String?
  public var timezone: String?
  public var tenant: String?
  public var enabled: Bool
  public var minFreeMemoryMB: Int?
  let swiftJob: (any ArisooJob)?

  public init(
    id: String,
    kind: JobKind,
    pool: PoolName,
    command: String,
    args: [String] = [],
    workingDirectory: String? = nil,
    timeoutSeconds: Double = 300,
    maxRetries: Int = 1,
    retryBackoffSeconds: Double = 5,
    jitterSeconds: Double = 0,
    secretEnvMap: [String: String] = [:],
    params: [String: String] = [:],
    dependsOn: [String] = [],
    schedule: String? = nil,
    timezone: String? = nil,
    tenant: String? = nil,
    enabled: Bool = true,
    minFreeMemoryMB: Int? = nil,
    swiftJob: (any ArisooJob)? = nil
  ) {
    self.id = id
    self.kind = kind
    self.pool = pool
    self.command = command
    self.args = args
    self.workingDirectory = workingDirectory
    self.timeoutSeconds = timeoutSeconds
    self.maxRetries = maxRetries
    self.retryBackoffSeconds = retryBackoffSeconds
    self.jitterSeconds = jitterSeconds
    self.secretEnvMap = secretEnvMap
    self.params = params
    self.dependsOn = dependsOn
    self.schedule = schedule
    self.timezone = timezone
    self.tenant = tenant
    self.enabled = enabled
    self.minFreeMemoryMB = minFreeMemoryMB
    self.swiftJob = swiftJob
  }

  /// Defines an in-process Swift task.
  public static func swift(
    _ id: String,
    pool: PoolName = .fast,
    timeoutSeconds: Double = 300,
    handler: @escaping @Sendable (JobContext, any SecretProvider) async throws -> JobExecutionResult
  ) -> DAGTask {
    DAGTask(
      id: id,
      kind: .swift,
      pool: pool,
      command: id,
      timeoutSeconds: timeoutSeconds,
      swiftJob: ClosureJob(id: id, body: handler)
    )
  }

  /// Defines a SQL model materialization task targeting optional model names.
  public static func sql(
    _ id: String,
    models: [String] = [],
    pool: PoolName = .heavy,
    timeoutSeconds: Double = 900
  ) -> DAGTask {
    let params = models.isEmpty ? [:] : ["only_models": models.joined(separator: ",")]
    return DAGTask(
      id: id,
      kind: .sql,
      pool: pool,
      command: "sql_models",
      timeoutSeconds: timeoutSeconds,
      params: params
    )
  }

  /// Defines an inline DuckDB / ArisooSQL (YQL) transformation task inside a Swift DAG.
  public static func sqlQuery(
    _ id: String,
    sql: String,
    pool: PoolName = .io,
    timeoutSeconds: Double = 300
  ) -> DAGTask {
    DAGTask(
      id: id,
      kind: .sql,
      pool: pool,
      command: "sql_query",
      timeoutSeconds: timeoutSeconds,
      params: ["sql": sql]
    )
  }

  /// Defines a Python script task executed via `PolyglotRunner`.
  public static func python(
    _ id: String,
    script: String,
    args: [String] = [],
    pool: PoolName = .io,
    timeoutSeconds: Double = 300,
    secrets: [String: String] = [:],
    params: [String: String] = [:]
  ) -> DAGTask {
    DAGTask(
      id: id,
      kind: .python,
      pool: pool,
      command: script,
      args: args,
      timeoutSeconds: timeoutSeconds,
      secretEnvMap: secrets,
      params: params
    )
  }

  /// Defines a Rust binary task executed via `PolyglotRunner`.
  public static func rust(
    _ id: String,
    binary: String,
    args: [String] = [],
    pool: PoolName = .heavy,
    timeoutSeconds: Double = 600,
    secrets: [String: String] = [:],
    params: [String: String] = [:]
  ) -> DAGTask {
    DAGTask(
      id: id,
      kind: .rust,
      pool: pool,
      command: binary,
      args: args,
      timeoutSeconds: timeoutSeconds,
      secretEnvMap: secrets,
      params: params
    )
  }

  /// Defines a Java class or JAR task executed via `PolyglotRunner`.
  public static func java(
    _ id: String,
    jarOrClass: String,
    args: [String] = [],
    pool: PoolName = .io,
    timeoutSeconds: Double = 600,
    secrets: [String: String] = [:],
    params: [String: String] = [:]
  ) -> DAGTask {
    DAGTask(
      id: id,
      kind: .java,
      pool: pool,
      command: jarOrClass,
      args: args,
      timeoutSeconds: timeoutSeconds,
      secretEnvMap: secrets,
      params: params
    )
  }

  /// Defines a generic executable task executed via `PolyglotRunner`.
  public static func exec(
    _ id: String,
    command: String,
    args: [String] = [],
    pool: PoolName = .io,
    timeoutSeconds: Double = 300
  ) -> DAGTask {
    DAGTask(
      id: id,
      kind: .exec,
      pool: pool,
      command: command,
      args: args,
      timeoutSeconds: timeoutSeconds
    )
  }

  /// Declares upstream task dependencies within or across DAGs.
  public func after(_ dependencies: String...) -> DAGTask {
    var copy = self
    copy.dependsOn.append(contentsOf: dependencies)
    return copy
  }

  /// Assigns a cron schedule and timezone to this task.
  public func scheduled(_ cron: String, timezone: String = "UTC") -> DAGTask {
    var copy = self
    copy.schedule = cron
    copy.timezone = timezone
    return copy
  }

  /// Configures retry count and exponential backoff base seconds.
  public func retries(_ count: Int, backoffSeconds: Double = 5) -> DAGTask {
    var copy = self
    copy.maxRetries = max(0, count)
    copy.retryBackoffSeconds = max(0, backoffSeconds)
    return copy
  }

  /// Binds this task to a specific tenant scope.
  public func tenant(_ id: String) -> DAGTask {
    var copy = self
    copy.tenant = id
    return copy
  }

  /// Requires minimum free system memory before dispatching from the heavy pool.
  public func minFreeMemoryMB(_ megabytes: Int) -> DAGTask {
    var copy = self
    copy.minFreeMemoryMB = max(0, megabytes)
    return copy
  }

  /// Sets whether the task is initially enabled.
  public func enabled(_ value: Bool) -> DAGTask {
    var copy = self
    copy.enabled = value
    return copy
  }
}

/// Declarative Swift DAG composed of Swift, SQL, Python, Rust, Java, or exec tasks.
public struct ArisooDAG: Sendable {
  public let name: String
  public let domain: String
  public let description: String
  public let owner: String
  public let tags: [String]
  public let schedule: String?
  public let timezone: String
  public let assetsIn: [String]
  public let assetsOut: [String]
  public let defaultParams: [String: String]
  public let tasks: [DAGTask]

  public init(
    _ name: String,
    domain: String = "core",
    description: String = "",
    owner: String = "arisoo",
    tags: [String] = [],
    schedule: String? = nil,
    timezone: String = "UTC",
    assetsIn: [String] = [],
    assetsOut: [String] = [],
    defaultParams: [String: String] = [:],
    @DAGBuilder tasks: () -> [DAGTask]
  ) {
    self.name = name
    self.domain = domain
    self.description = description
    self.owner = owner
    self.tags = tags
    self.schedule = schedule
    self.timezone = timezone
    self.assetsIn = assetsIn
    self.assetsOut = assetsOut
    self.defaultParams = defaultParams
    self.tasks = tasks()
  }

  /// Exports structured Airflow/Dagster-style metadata for UI and MCP inspection.
  public func metadata() -> DAGMetadata {
    DAGMetadata(
      id: name,
      domain: domain,
      description: description,
      owner: owner,
      tags: tags,
      schedule: schedule,
      timezone: timezone,
      assetsIn: assetsIn,
      assetsOut: assetsOut,
      tasks: tasks.map {
        DAGTaskSummary(
          id: $0.id,
          kind: $0.kind,
          pool: $0.pool,
          dependsOn: $0.dependsOn,
          schedule: $0.schedule,
          enabled: $0.enabled
        )
      }
    )
  }

  /// Checks for duplicate IDs and dependency cycles.
  public func validateAcyclic() throws {
    var seen: Set<String> = []
    var adjacency: [String: [String]] = [:]
    var inDegree: [String: Int] = [:]
    for task in tasks {
      guard !task.id.isEmpty, seen.insert(task.id).inserted else {
        throw ArisooError.invalidConfig("Duplicate or empty task ID '\(task.id)' in DAG '\(name)'.")
      }
      inDegree[task.id] = 0
    }
    for task in tasks {
      for dependency in Set(task.dependsOn) where seen.contains(dependency) {
        adjacency[dependency, default: []].append(task.id)
        inDegree[task.id, default: 0] += 1
      }
    }
    var ready = inDegree.filter { $0.value == 0 }.map(\.key).sorted()
    var visited = 0
    while !ready.isEmpty {
      let current = ready.removeFirst()
      visited += 1
      for next in adjacency[current, default: []] {
        let updated = inDegree[next, default: 0] - 1
        inDegree[next] = updated
        if updated == 0 { ready.append(next) }
      }
    }
    guard visited == tasks.count else {
      let blocked = inDegree.filter { $0.value > 0 }.map(\.key).sorted()
      throw ArisooError.invalidConfig(
        "Cycle detected in DAG '\(name)' blocking: \(blocked.joined(separator: ", "))."
      )
    }
  }

  /// Converts tasks into scheduler `JobSpec` entries and in-process Swift handlers.
  public func buildSpecs() throws -> (specs: [JobSpec], swiftHandlers: [any ArisooJob]) {
    try validateAcyclic()
    var specs: [JobSpec] = []
    var handlers: [any ArisooJob] = []
    for task in tasks {
      let spec = JobSpec(
        id: task.id,
        kind: task.kind,
        schedule: task.schedule ?? (task.dependsOn.isEmpty ? schedule : nil),
        timezone: task.timezone ?? timezone,
        pool: task.pool,
        command: task.command,
        args: task.args,
        workingDirectory: task.workingDirectory,
        timeoutSeconds: task.timeoutSeconds,
        maxRetries: task.maxRetries,
        retryBackoffSeconds: task.retryBackoffSeconds,
        jitterSeconds: task.jitterSeconds,
        secretEnvMap: task.secretEnvMap,
        params: task.params,
        dependsOn: task.dependsOn,
        tenant: task.tenant,
        enabled: task.enabled,
        minFreeMemoryMB: task.minFreeMemoryMB
      )
      specs.append(spec)
      if let handler = task.swiftJob {
        handlers.append(handler)
      }
    }
    return (specs, handlers)
  }
}
