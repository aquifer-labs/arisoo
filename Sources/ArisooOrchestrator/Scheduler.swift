import ArisooCore
import ArisooEngine
import ArisooPolyglot
import Darwin
import Foundation

/// Live catalog circuit-breaker state exposed on `/api/health`.
public struct CatalogHealthSnapshot: Sendable, Codable, Equatable {
  public var state: String
  public var degradedReason: String?
  public var degradedSince: String?
  public var deferredCount: Int
  public var deferredJobIDs: [String]

  public init(
    state: String,
    degradedReason: String? = nil,
    degradedSince: String? = nil,
    deferredCount: Int = 0,
    deferredJobIDs: [String] = []
  ) {
    self.state = state
    self.degradedReason = degradedReason
    self.degradedSince = degradedSince
    self.deferredCount = deferredCount
    self.deferredJobIDs = deferredJobIDs
  }

  enum CodingKeys: String, CodingKey {
    case state
    case degradedReason = "degraded_reason"
    case degradedSince = "degraded_since"
    case deferredCount = "deferred_count"
    case deferredJobIDs = "deferred_job_ids"
  }
}

/// Runs registered jobs with a separate concurrency budget for each pool.
public actor Scheduler {
  public typealias SQLHandler =
    @Sendable (JobSpec, JobContext, any SecretProvider) async throws -> JobExecutionResult

  private struct Job {
    let spec: JobSpec
    let schedule: CronSchedule?
    let handler: (any ArisooJob)?

    init(_ spec: JobSpec, handler: (any ArisooJob)?) throws {
      guard !spec.id.isEmpty, spec.timeoutSeconds.isFinite, spec.timeoutSeconds > 0,
        spec.maxRetries >= 0, spec.retryBackoffSeconds.isFinite, spec.retryBackoffSeconds >= 0,
        spec.jitterSeconds.isFinite, spec.jitterSeconds >= 0,
        (spec.minFreeMemoryMB ?? 0) >= 0
      else { throw ArisooError.invalidConfig("Invalid job limits or ID") }
      self.spec = spec
      schedule = try spec.schedule.map { try CronSchedule($0, timezone: spec.timezone) }
      self.handler = handler
    }
  }

  private let configDir: String
  private let locksDir: URL
  private let outputsDir: URL
  private let ledger: RunLedger
  public nonisolated let liveLogs: LiveRunLogBuffer
  private let secrets: any SecretProvider
  private let sqlHandler: SQLHandler?
  private let runner: PolyglotRunner
  private let caps: [PoolName: Int]
  private let onRunFinished: (@Sendable (JobRunRecord, JobSpec) async -> Void)?
  private let catalogProbe: (@Sendable () async -> String?)?
  private let catalogRecoveryIntervalSeconds: TimeInterval
  private var jobs: [String: Job] = [:]
  private var dagMetadata: [String: DAGMetadata] = [:]
  private var taskToDAG: [String: String] = [:]
  private var runs: [String: Task<JobRunRecord, any Error>] = [:]
  private var activeRecords: [String: JobRunRecord] = [:]
  private var slots: [PoolName: Int] = [:]
  private var waiting: [PoolName: [CheckedContinuation<Void, any Error>]] = [:]
  private var nextTicks: [String: Date] = [:]
  private var catchUp: Set<String> = []
  private var catalogDegradedReason: String?
  private var catalogDegradedSince: Date?
  private var deferredDuringOutage: Set<String> = []
  private var recoveryProbeTask: Task<Void, Never>?
  private var timer: Task<Void, Never>?
  private var started = false
  private var stopping = false
  private var stopGeneration = 0
  private var stopWaiters: [CheckedContinuation<Void, Never>] = []

  public init(
    jobs: [JobSpec] = [],
    configDir: String,
    stateDir: String,
    ledger: RunLedger? = nil,
    secrets: any SecretProvider = ChainedSecretProvider([]),
    swiftJobs: [any ArisooJob] = [],
    sqlHandler: SQLHandler? = nil,
    poolConcurrency: [PoolName: Int] = [:],
    runner: PolyglotRunner = PolyglotRunner(),
    liveLogs: LiveRunLogBuffer = LiveRunLogBuffer(),
    onRunFinished: (@Sendable (JobRunRecord, JobSpec) async -> Void)? = nil,
    catalogProbe: (@Sendable () async -> String?)? = nil,
    catalogRecoveryIntervalSeconds: TimeInterval = 20
  ) throws {
    guard poolConcurrency.values.allSatisfy({ $0 > 0 }) else {
      throw ArisooError.invalidConfig("Pool concurrency must be positive")
    }
    var handlers: [String: any ArisooJob] = [:]
    for handler in swiftJobs {
      guard handlers.updateValue(handler, forKey: handler.id) == nil else {
        throw ArisooError.invalidConfig("Duplicate Swift handler: \(handler.id)")
      }
    }
    for spec in jobs {
      guard self.jobs[spec.id] == nil else {
        throw ArisooError.invalidConfig("Duplicate job: \(spec.id)")
      }
      self.jobs[spec.id] = try Job(spec, handler: handlers[spec.command] ?? handlers[spec.id])
    }
    let config = URL(filePath: configDir, directoryHint: .isDirectory).standardizedFileURL
    let state = URL(filePath: stateDir, directoryHint: .isDirectory, relativeTo: config)
      .standardizedFileURL
    self.configDir = config.path
    locksDir = state.appending(path: "locks", directoryHint: .isDirectory)
    outputsDir = state.appending(path: "outputs", directoryHint: .isDirectory)
    for directory in [locksDir, outputsDir] {
      try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
      )
    }
    self.ledger = try ledger ?? RunLedger(path: state.appending(path: "runs.sqlite3").path)
    self.liveLogs = liveLogs
    self.secrets = secrets
    self.sqlHandler = sqlHandler
    self.runner = runner
    caps = poolConcurrency
    self.onRunFinished = onRunFinished
    self.catalogProbe = catalogProbe
    self.catalogRecoveryIntervalSeconds = max(0.05, catalogRecoveryIntervalSeconds)
  }

  /// Registers a new job and optionally associates an in-process handler with it.
  public func register(_ spec: JobSpec, handler: (any ArisooJob)? = nil) throws {
    guard jobs[spec.id] == nil else { throw ArisooError.invalidConfig("Duplicate job: \(spec.id)") }
    let job = try Job(spec, handler: handler)
    jobs[spec.id] = job
    if started, spec.enabled, let next = job.schedule?.nextFire(after: .now) {
      nextTicks[spec.id] = next
      restartTimer()
    }
  }

  /// Starts evaluating enabled schedules.
  public func start() {
    guard !started, !stopping else { return }
    started = true
    let now = Date.now
    for (id, job) in jobs where job.spec.enabled {
      nextTicks[id] = job.schedule?.nextFire(after: now)
    }
    restartTimer()
  }

  /// Stops scheduling, cancels queued and running work, and waits for cleanup.
  public func stop() async {
    if stopping {
      await withCheckedContinuation { stopWaiters.append($0) }
      return
    }
    stopping = true
    stopGeneration &+= 1
    started = false
    let oldTimer = timer
    timer = nil
    oldTimer?.cancel()
    recoveryProbeTask?.cancel()
    recoveryProbeTask = nil
    nextTicks.removeAll()
    catchUp.removeAll()
    deferredDuringOutage.removeAll()
    let active = Array(runs.values)
    for run in active { run.cancel() }
    let queued = waiting.values.flatMap { $0 }
    waiting.removeAll()
    for continuation in queued { continuation.resume(throwing: CancellationError()) }
    await oldTimer?.value
    for run in active { _ = await run.result }
    stopping = false
    let waiters = stopWaiters
    stopWaiters.removeAll()
    for waiter in waiters { waiter.resume() }
  }

  /// Validates and registers all tasks from a native Swift `ArisooDAG`.
  public func register(dag: ArisooDAG) throws {
    let built = try dag.buildSpecs()
    var handlerMap: [String: any ArisooJob] = [:]
    for handler in built.swiftHandlers {
      handlerMap[handler.id] = handler
    }
    for spec in built.specs {
      guard jobs[spec.id] == nil else {
        throw ArisooError.invalidConfig("Duplicate job: \(spec.id)")
      }
    }
    for spec in built.specs {
      try register(spec, handler: handlerMap[spec.command] ?? handlerMap[spec.id])
      taskToDAG[spec.id] = dag.name
    }
    dagMetadata[dag.name] = dag.metadata()
  }

  /// Returns registered Swift DAGs plus namespace-grouped metadata for declarative TOML jobs.
  public func listDAGs() -> [DAGMetadata] {
    var result = dagMetadata
    var ungrouped: [String: [JobSpec]] = [:]
    for spec in jobs.values.map(\.spec) where taskToDAG[spec.id] == nil {
      let domain = spec.id.split(separator: "/").first.map(String.init) ?? "core"
      ungrouped[domain, default: []].append(spec)
    }
    for (domain, specs) in ungrouped where result[domain] == nil {
      let sorted = specs.sorted { $0.id < $1.id }
      result[domain] = DAGMetadata(
        id: domain,
        domain: domain,
        description: "Grouped jobs under \(domain)/",
        owner: "arisoo",
        tags: [domain],
        schedule: sorted.first?.schedule,
        timezone: sorted.first?.timezone ?? "UTC",
        tasks: sorted.map {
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
    return result.values.sorted { $0.id < $1.id }
  }

  public func listXCom(dagID: String? = nil, runID: String? = nil, limit: Int = 100) async throws -> [XComEntry] {
    try await ledger.listXCom(dagID: dagID, runID: runID, limit: limit)
  }

  public func pushXCom(_ entry: XComEntry) async throws {
    try await ledger.pushXCom(entry)
  }

  @discardableResult
  public func deleteXCom(dagID: String, runID: String, taskID: String, key: String) async throws -> Int {
    try await ledger.deleteXCom(dagID: dagID, runID: runID, taskID: taskID, key: key)
  }

  public func listVariables() async throws -> [VariableRecord] {
    try await ledger.listVariables()
  }

  public func setVariable(key: String, value: String, description: String? = nil) async throws {
    try await ledger.setVariable(key: key, value: value, description: description)
  }

  @discardableResult
  public func deleteVariable(key: String) async throws -> Int {
    try await ledger.deleteVariable(key: key)
  }

  /// Enables or pauses a registered job at runtime and refreshes the schedule timer.
  @discardableResult
  public func setJobEnabled(_ jobID: String, enabled: Bool) throws -> JobSpec {
    guard let existing = jobs[jobID] else { throw ArisooError.notFound("Job \(jobID)") }
    let old = existing.spec
    let updated = JobSpec(
      id: old.id,
      kind: old.kind,
      schedule: old.schedule,
      timezone: old.timezone,
      pool: old.pool,
      command: old.command,
      args: old.args,
      workingDirectory: old.workingDirectory,
      timeoutSeconds: old.timeoutSeconds,
      maxRetries: old.maxRetries,
      retryBackoffSeconds: old.retryBackoffSeconds,
      jitterSeconds: old.jitterSeconds,
      secretEnvMap: old.secretEnvMap,
      params: old.params,
      dependsOn: old.dependsOn,
      tenant: old.tenant,
      enabled: enabled,
      minFreeMemoryMB: old.minFreeMemoryMB
    )
    jobs[jobID] = try Job(updated, handler: existing.handler)
    if started {
      if enabled {
        nextTicks[jobID] = jobs[jobID]?.schedule?.nextFire(after: .now)
      } else {
        nextTicks.removeValue(forKey: jobID)
        catchUp.remove(jobID)
      }
      restartTimer()
    }
    return updated
  }

  /// Starts a job immediately, or joins an already queued or running attempt.
  public func trigger(
    jobID: String,
    trigger: String = "manual",
    paramOverrides: [String: String] = [:],
    tenant: String? = nil
  ) async throws -> JobRunRecord {
    guard let job = jobs[jobID], tenant == nil || job.spec.tenant == tenant else {
      throw ArisooError.notFound("Job \(jobID)")
    }
    guard !stopping else { throw CancellationError() }
    return try await enqueue(job, trigger: trigger, paramOverrides: paramOverrides).value
  }

  /// Inserts a `running` row immediately and dispatches execution asynchronously.
  public func triggerAsync(
    jobID: String,
    trigger: String = "web",
    paramOverrides: [String: String] = [:],
    tenant: String? = nil
  ) async throws -> JobRunRecord {
    guard let job = jobs[jobID], tenant == nil || job.spec.tenant == tenant else {
      throw ArisooError.notFound("Job \(jobID)")
    }
    guard !stopping else { throw CancellationError() }
    if runs[jobID] != nil, let existing = activeRecords[jobID] {
      return existing
    }
    let startedAt = Date.now
    let runID = UUID().uuidString
    let initial = JobRunRecord(
      runID: runID,
      jobID: job.spec.id,
      pool: job.spec.pool,
      trigger: trigger,
      status: .running,
      startedAt: startedAt,
      attempt: 1,
      tenant: job.spec.tenant
    )
    try await ledger.recordStart(initial)
    liveLogs.register(runID: runID, jobID: job.spec.id, startedAt: startedAt)
    activeRecords[job.spec.id] = initial
    _ = enqueue(
      job,
      trigger: trigger,
      paramOverrides: paramOverrides,
      preallocatedRunID: runID,
      preallocatedStartedAt: startedAt
    )
    return initial
  }

  /// Reads live streaming logs if active, or persisted tail logs from SQLite.
  public func runLogs(runID: String) async throws -> RunLogSnapshot? {
    if let live = liveLogs.snapshot(runID: runID), live.live {
      return live
    }
    let persisted = try await ledger.getRun(runID: runID)
    if let cached = liveLogs.snapshot(runID: runID) {
      guard let persisted else { return cached }
      return RunLogSnapshot(
        runID: persisted.runID,
        jobID: persisted.jobID,
        status: persisted.status,
        startedAt: persisted.startedAt,
        elapsedMs: persisted.durationMs ?? cached.elapsedMs,
        exitCode: persisted.exitCode ?? cached.exitCode,
        stdout: cached.stdout.isEmpty ? (persisted.stdoutTail ?? "") : cached.stdout,
        stderr: cached.stderr.isEmpty ? (persisted.stderrTail ?? "") : cached.stderr,
        live: persisted.status == .running,
        summary: persisted.summary ?? cached.summary,
        errorDetail: persisted.errorDetail ?? cached.errorDetail
      )
    }
    guard let persisted else { return nil }
    let elapsedMs = persisted.durationMs
      ?? max(0, Date.now.timeIntervalSince(persisted.startedAt) * 1000.0)
    return RunLogSnapshot(
      runID: persisted.runID,
      jobID: persisted.jobID,
      status: persisted.status,
      startedAt: persisted.startedAt,
      elapsedMs: elapsedMs,
      exitCode: persisted.exitCode,
      stdout: persisted.stdoutTail ?? "",
      stderr: persisted.stderrTail ?? "",
      live: persisted.status == .running,
      summary: persisted.summary,
      errorDetail: persisted.errorDetail
    )
  }

  /// Triggers enabled jobs in dependency order and skips jobs whose prerequisites fail.
  public func triggerAll() async -> [JobRunRecord] {
    let generation = stopGeneration
    var remaining = jobs.filter { $0.value.spec.enabled }
    var results: [String: JobRunRecord] = [:]
    while !remaining.isEmpty && generation == stopGeneration && !stopping && !Task.isCancelled {
      let ready = remaining.values.filter { job in
        job.spec.dependsOn.allSatisfy { remaining[$0] == nil }
      }
      let batch = ready.isEmpty ? Array(remaining.values) : ready
      let tasks = batch.map { job -> Task<JobRunRecord, any Error> in
        let satisfied = !ready.isEmpty
          && job.spec.dependsOn.allSatisfy { results[$0]?.status == .succeeded }
        return enqueue(
          job,
          trigger: "manual",
          skipReason: satisfied ? nil : "Job prerequisites did not succeed"
        )
      }
      for (job, task) in zip(batch, tasks) {
        results[job.spec.id] = try? await task.value
        remaining.removeValue(forKey: job.spec.id)
      }
    }
    return results.values.sorted { $0.jobID < $1.jobID }
  }

  /// Lists registered jobs in job ID order.
  public func listJobs() -> [JobSpec] {
    jobs.values.map(\.spec).sorted { $0.id < $1.id }
  }

  /// Reads the newest attempts matching the optional filters.
  public func recentRuns(
    jobID: String? = nil,
    status: JobRunStatus? = nil,
    limit: Int = 100,
    tenant: String? = nil
  ) async throws -> [JobRunRecord] {
    try await ledger.recentRuns(jobID: jobID, status: status, limit: limit, tenant: tenant)
  }

  /// Returns the current catalog circuit-breaker state and deferred job count.
  public func catalogHealth() -> CatalogHealthSnapshot {
    guard let reason = catalogDegradedReason else {
      return CatalogHealthSnapshot(
        state: "healthy",
        deferredCount: deferredDuringOutage.count,
        deferredJobIDs: deferredDuringOutage.sorted()
      )
    }
    return CatalogHealthSnapshot(
      state: "degraded",
      degradedReason: reason,
      degradedSince: catalogDegradedSince?.ISO8601Format(),
      deferredCount: deferredDuringOutage.count,
      deferredJobIDs: deferredDuringOutage.sorted()
    )
  }

  /// Opens the catalog circuit breaker and begins bounded recovery probing.
  public func markCatalogDegraded(_ reason: String) {
    if catalogDegradedReason == nil {
      catalogDegradedSince = .now
    }
    catalogDegradedReason = reason
    ensureRecoveryProbeLoop()
  }

  /// Runs a single catalog health probe and dispatches a catch-up wave on `degraded -> healthy`.
  @discardableResult
  public func probeCatalogNow() async -> CatalogHealthSnapshot {
    guard let catalogProbe else { return catalogHealth() }
    if let errReason = await catalogProbe() {
      markCatalogDegraded(errReason)
      return catalogHealth()
    }
    if catalogDegradedReason != nil {
      catalogDegradedReason = nil
      catalogDegradedSince = nil
      recoveryProbeTask?.cancel()
      recoveryProbeTask = nil
      dispatchDeferredCatchUpWave()
    }
    return catalogHealth()
  }

  private func ensureRecoveryProbeLoop() {
    guard catalogProbe != nil, recoveryProbeTask == nil, !stopping else { return }
    let interval = catalogRecoveryIntervalSeconds
    recoveryProbeTask = Task(priority: .utility) { [weak self] in
      while !Task.isCancelled {
        do {
          try await Task.sleep(for: .seconds(interval))
        } catch {
          return
        }
        guard let self else { return }
        let snap = await self.probeCatalogNow()
        if snap.state == "healthy" { return }
      }
    }
  }

  private func dispatchDeferredCatchUpWave() {
    guard !stopping, !deferredDuringOutage.isEmpty else { return }
    let deferredIDs = deferredDuringOutage
    deferredDuringOutage.removeAll()
    // Order deferred jobs so prerequisites run before dependents; deduplicate by job ID.
    var remaining = deferredIDs.compactMap { jobs[$0] }
    var ordered: [Job] = []
    var seen = Set<String>()
    while !remaining.isEmpty {
      let remainingIDs = Set(remaining.map(\.spec.id))
      let ready = remaining
        .filter { job in job.spec.dependsOn.allSatisfy { !remainingIDs.contains($0) } }
        .sorted { $0.spec.id < $1.spec.id }
      let batch = ready.isEmpty ? remaining.sorted { $0.spec.id < $1.spec.id } : ready
      for job in batch where seen.insert(job.spec.id).inserted {
        ordered.append(job)
      }
      let batchIDs = Set(batch.map(\.spec.id))
      remaining.removeAll { batchIDs.contains($0.spec.id) }
    }
    for (idx, job) in ordered.enumerated() where job.spec.enabled && runs[job.spec.id] == nil {
      if idx == 0 {
        _ = enqueue(job, trigger: "schedule")
      } else {
        let staggerMs = min(idx * 50, 2_000)
        Task(priority: .utility) { [weak self] in
          try? await Task.sleep(for: .milliseconds(staggerMs))
          await self?.enqueueDeferredIfHealthy(jobID: job.spec.id)
        }
      }
    }
  }

  private func enqueueDeferredIfHealthy(jobID: String) {
    guard !stopping, catalogDegradedReason == nil, let job = jobs[jobID],
      job.spec.enabled, runs[jobID] == nil
    else { return }
    _ = enqueue(job, trigger: "schedule")
  }

  private func isCatalogBacked(_ job: Job) -> Bool {
    job.spec.kind == .sql || job.spec.kind == .swift
  }

  /// Reports whether a run is queued, executing, or waiting to retry.
  public func isRunning(_ jobID: String) -> Bool { runs[jobID] != nil }

  /// Marks orphaned `running` ledger rows from prior daemon processes as failed.
  @discardableResult
  public func reconcileOrphanedRuns() async throws -> Int {
    let runningRows = try await ledger.recentRuns(status: .running, limit: 10_000)
    guard !runningRows.isEmpty else { return 0 }

    var latestCache: [String: JobRunRecord?] = [:]
    var lockCache: [String: Bool] = [:]
    var staleIDs: [String] = []

    for row in runningRows {
      if runs[row.jobID] != nil { continue }
      let daemonOwned = row.trigger == "schedule" || row.trigger == "web"
      let latest: JobRunRecord?
      if let cached = latestCache[row.jobID] {
        latest = cached
      } else {
        let fetched = try await ledger.lastRun(for: row.jobID)
        latestCache[row.jobID] = fetched
        latest = fetched
      }
      let superseded = latest.map { $0.runID != row.runID && $0.startedAt >= row.startedAt } ?? false
      if !daemonOwned && !superseded {
        let locked: Bool
        if let cached = lockCache[row.jobID] {
          locked = cached
        } else {
          let probed = isJobLockedExternally(row.jobID)
          lockCache[row.jobID] = probed
          locked = probed
        }
        if locked { continue }
      }
      staleIDs.append(row.runID)
    }

    return try await ledger.markInterrupted(runIDs: staleIDs)
  }

  private func isJobLockedExternally(_ id: String) -> Bool {
    do {
      guard let fd = try lockJob(id) else { return true }
      close(fd)
      return false
    } catch {
      return true
    }
  }

  private func restartTimer() {
    timer?.cancel()
    guard !nextTicks.isEmpty else {
      timer = nil
      return
    }
    timer = Task(priority: .background) { [weak self] in
      while !Task.isCancelled, let delay = await self?.tick() {
        do {
          try await Task.sleep(for: .seconds(delay))
        } catch {
          return
        }
      }
    }
  }

  private func tick() -> Double? {
    guard started, !Task.isCancelled else { return nil }
    let now = Date.now
    let due = nextTicks.filter { $0.value <= now }
    for (id, _) in due {
      guard let job = jobs[id] else { continue }
      nextTicks[id] = job.schedule?.nextFire(after: now)
      if catalogDegradedReason != nil, isCatalogBacked(job) {
        deferredDuringOutage.insert(id)
        continue
      }
      if runs[id] != nil {
        catchUp.insert(id)
      } else {
        _ = enqueue(job, trigger: "schedule")
      }
    }
    return nextTicks.values.min().map { min(60, max(0, $0.timeIntervalSinceNow)) }
  }

  private func enqueue(
    _ job: Job,
    trigger: String,
    skipReason: String? = nil,
    paramOverrides: [String: String] = [:],
    preallocatedRunID: String? = nil,
    preallocatedStartedAt: Date? = nil
  ) -> Task<JobRunRecord, any Error> {
    let id = job.spec.id
    if let run = runs[id] { return run }
    let priority: TaskPriority = job.spec.pool.qosClass == .background ? .background : .utility
    let run = Task(priority: priority) {
      defer { complete(job) }
      if let skipReason {
        return try await skipped(
          job.spec, trigger: trigger, reason: skipReason,
          runID: preallocatedRunID, startedAt: preallocatedStartedAt
        )
      }
      return try await execute(
        job, trigger: trigger, paramOverrides: paramOverrides,
        preallocatedRunID: preallocatedRunID, preallocatedStartedAt: preallocatedStartedAt
      )
    }
    runs[id] = run
    return run
  }

  private func complete(_ job: Job) {
    runs.removeValue(forKey: job.spec.id)
    activeRecords.removeValue(forKey: job.spec.id)
    if catchUp.remove(job.spec.id) != nil && started && !stopping {
      _ = enqueue(job, trigger: "schedule")
    }
  }

  private func acquire(_ pool: PoolName) async throws {
    try Task.checkCancellation()
    let count = slots[pool, default: 0]
    if count < caps[pool, default: pool.defaultConcurrency] {
      slots[pool] = count + 1
    } else {
      try await withCheckedThrowingContinuation { waiting[pool, default: []].append($0) }
    }
  }

  private func release(_ pool: PoolName) {
    if var queue = waiting[pool], !queue.isEmpty {
      let waiter = queue.removeFirst()
      waiting[pool] = queue.isEmpty ? nil : queue
      waiter.resume()
    } else {
      slots[pool, default: 0] -= 1
    }
  }

  private func execute(
    _ job: Job,
    trigger: String,
    paramOverrides: [String: String] = [:],
    preallocatedRunID: String? = nil,
    preallocatedStartedAt: Date? = nil
  ) async throws -> JobRunRecord {
    let spec = job.spec
    guard spec.enabled else {
      return try await skipped(
        spec, trigger: trigger, reason: "Disabled",
        runID: preallocatedRunID, startedAt: preallocatedStartedAt
      )
    }
    try await acquire(spec.pool)
    defer { release(spec.pool) }
    try Task.checkCancellation()
    guard let lock = try lockJob(spec.id) else {
      return try await skipped(
        spec, trigger: trigger, reason: "Job lock is held",
        runID: preallocatedRunID, startedAt: preallocatedStartedAt
      )
    }
    defer { close(lock) }
    if spec.pool == .heavy, let minimum = spec.minFreeMemoryMB,
      MemoryHeadroom.availableMemoryMB() < minimum
    {
      return try await skipped(
        spec, trigger: trigger, reason: "Insufficient free memory",
        runID: preallocatedRunID, startedAt: preallocatedStartedAt
      )
    }

    var attempt = 1
    let mergedParams = paramOverrides.isEmpty
      ? spec.params
      : spec.params.merging(paramOverrides) { _, override in override }
    while true {
      try Task.checkCancellation()
      let usePreallocated = (attempt == 1 && preallocatedRunID != nil)
      let startedAt = usePreallocated ? (preallocatedStartedAt ?? Date.now) : Date.now
      let started = ContinuousClock.now
      let runID = usePreallocated ? (preallocatedRunID ?? UUID().uuidString) : UUID().uuidString
      let dagID = taskToDAG[spec.id] ?? (spec.id.split(separator: "/").first.map(String.init) ?? spec.id)
      let ledgerRef = ledger
      let logsRef = liveLogs
      if !usePreallocated {
        logsRef.register(runID: runID, jobID: spec.id, startedAt: startedAt)
      }
      let startRecord = JobRunRecord(
        runID: runID, jobID: spec.id, pool: spec.pool, trigger: trigger,
        status: .running, startedAt: startedAt, attempt: attempt, tenant: spec.tenant
      )
      activeRecords[spec.id] = startRecord
      if !usePreallocated {
        try await ledger.recordStart(startRecord)
      }
      let context = JobContext(
        jobID: spec.id,
        runID: runID,
        tenant: spec.tenant,
        configDir: configDir,
        params: mergedParams,
        args: spec.args,
        timestampUTC: startedAt.ISO8601Format(),
        outputPath: outputsDir.appending(path: runID).path,
        xcomPush: { key, value in
          try await ledgerRef.pushXCom(
            XComEntry(dagID: dagID, runID: runID, taskID: spec.id, key: key, value: value)
          )
        },
        xcomPull: { taskID, key in
          try await ledgerRef.pullXCom(dagID: dagID, runID: nil, taskID: taskID, key: key)
        },
        onStdout: { text in logsRef.appendStdout(runID: runID, text: text) },
        onStderr: { text in logsRef.appendStderr(runID: runID, text: text) }
      )
      var status: JobRunStatus
      var result: JobExecutionResult?
      var detail: String?
      do {
        try Task.checkCancellation()
        result = try await Self.run(
          job, context: context, secrets: secrets, sqlHandler: sqlHandler,
          runner: runner, liveLogs: logsRef
        )
        status = result?.ok == true ? .succeeded : .failed
        detail = result?.errorDetail
        if status == .failed && detail == nil {
          detail = "Job reported failure"
        }
      } catch is CancellationError {
        status = .failed
        detail = "Job cancelled"
      } catch ArisooError.timeout {
        status = .timedOut
        detail = "Job exceeded its time limit"
      } catch {
        status = .failed
        detail = error.localizedDescription
      }

      let elapsed = started.duration(to: .now).components
      let finishedAt = Date.now
      let finalStdoutTail = result.flatMap { $0.stdoutTail.isEmpty ? nil : $0.stdoutTail }
      let finalStderrTail = result.flatMap { $0.stderrTail.isEmpty ? nil : $0.stderrTail }
      let record = JobRunRecord(
        runID: runID, jobID: spec.id, pool: spec.pool, trigger: trigger,
        status: status, startedAt: startedAt, finishedAt: finishedAt,
        durationMs: Double(elapsed.seconds) * 1_000 + Double(elapsed.attoseconds) / 1e15,
        attempt: attempt, exitCode: result?.exitCode, summary: result?.summary, errorDetail: detail,
        stdoutTail: finalStdoutTail ?? {
          let s = logsRef.snapshot(runID: runID)?.stdout ?? ""
          return s.isEmpty ? nil : s
        }(),
        stderrTail: finalStderrTail ?? {
          let s = logsRef.snapshot(runID: runID)?.stderr ?? ""
          return s.isEmpty ? nil : s
        }(),
        tenant: spec.tenant
      )
      logsRef.finish(
        runID: runID,
        status: status,
        finishedAt: finishedAt,
        exitCode: result?.exitCode,
        stdoutTail: finalStdoutTail,
        stderrTail: finalStderrTail,
        summary: result?.summary,
        errorDetail: detail
      )
      try await ledger.recordFinish(record)
      if let onRunFinished {
        await onRunFinished(record, spec)
      }
      if trigger == "schedule", status == .failed, isCatalogBacked(job),
        let detail, CatalogErrorClassifier.isTransient(detail)
      {
        markCatalogDegraded(detail)
        deferredDuringOutage.insert(spec.id)
        return record
      }
      if status == .succeeded || attempt > spec.maxRetries || attempt == Int.max
        || Task.isCancelled
      {
        return record
      }
      let backoff = spec.retryBackoffSeconds == 0
        ? 0 : spec.retryBackoffSeconds * pow(2, Double(attempt - 1))
      let jitter = spec.jitterSeconds > 0 ? Double.random(in: 0...spec.jitterSeconds) : 0
      try await Task.sleep(for: .seconds(min(backoff + jitter, Double(Int32.max))))
      attempt += 1
    }
  }

  private static func run(
    _ job: Job,
    context: JobContext,
    secrets: any SecretProvider,
    sqlHandler: SQLHandler?,
    runner: PolyglotRunner,
    liveLogs: LiveRunLogBuffer
  ) async throws -> JobExecutionResult {
    let spec = job.spec
    guard spec.kind == .swift || spec.kind == .sql else {
      let runID = context.runID
      return try await runner.run(
        spec,
        context: context,
        secrets: secrets,
        onStdout: { text in liveLogs.appendStdout(runID: runID, text: text) },
        onStderr: { text in liveLogs.appendStderr(runID: runID, text: text) }
      )
    }
    // In-process handlers must cooperate with cancellation before their pool slot can be reused.
    return try await withThrowingTaskGroup(of: JobExecutionResult.self) { group in
      group.addTask {
        if spec.kind == .swift {
          guard let handler = job.handler else {
            throw ArisooError.notFound("Swift handler for \(spec.id)")
          }
          return try await handler.run(context: context, secrets: secrets)
        }
        guard let sqlHandler else { throw ArisooError.notFound("SQL handler for \(spec.id)") }
        return try await sqlHandler(spec, context, secrets)
      }
      group.addTask {
        try await Task.sleep(for: .seconds(min(spec.timeoutSeconds, Double(Int32.max))))
        throw ArisooError.timeout("In-process job exceeded its time limit")
      }
      defer { group.cancelAll() }
      guard let result = try await group.next() else { throw CancellationError() }
      return result
    }
  }

  private func skipped(
    _ spec: JobSpec, trigger: String, reason: String,
    runID: String? = nil, startedAt: Date? = nil
  ) async throws -> JobRunRecord {
    let now = Date.now
    let id = runID ?? UUID().uuidString
    let record = JobRunRecord(
      runID: id, jobID: spec.id, pool: spec.pool, trigger: trigger,
      status: .skipped, startedAt: startedAt ?? now, finishedAt: now, durationMs: 0, summary: reason,
      tenant: spec.tenant
    )
    if runID != nil {
      liveLogs.finish(runID: id, status: .skipped, finishedAt: now, summary: reason)
    }
    try await ledger.recordFinish(record)
    return record
  }

  private func lockJob(_ id: String) throws -> Int32? {
    let name = id.utf8.map { byte in
      switch byte {
      case 45, 46, 48...57, 95, 97...122: String(UnicodeScalar(byte))
      default: String(format: "~%02X", byte)
      }
    }.joined()
    let file = locksDir.appending(path: name + ".lock")
    let fd = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
    guard fd >= 0 else { throw ArisooError.executionFailed("Could not open job lock") }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
      close(fd)
      throw ArisooError.executionFailed("Invalid job lock file")
    }
    if flock(fd, LOCK_EX | LOCK_NB) == 0 { return fd }
    let code = errno
    close(fd)
    if code == EWOULDBLOCK { return nil }
    throw ArisooError.executionFailed("Could not acquire job lock (errno \(code))")
  }
}
