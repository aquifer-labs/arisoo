import ArisooCore
import ArisooOrchestrator
import ArisooPolyglot
import Darwin
import Foundation
import Testing

@Suite
struct ArisooOrchestratorTests {
  @Test func fiveFieldCronInMoscow() throws {
    let cron = try CronSchedule("*/5 7-12 * * *", timezone: "Europe/Moscow")
    let before = try date("2026-12-21T03:59:59Z")
    let fire = try date("2026-12-21T04:00:00Z")
    #expect(cron.nextFire(after: before) == fire)
    #expect(cron.matches(fire))
    #expect(!cron.matches(fire.addingTimeInterval(1)))
    #expect(cron.nextFire(after: fire) == fire.addingTimeInterval(300))
  }

  @Test func sixFieldCronWithListsStepsAndSunday() throws {
    let moscow = try CronSchedule("0 2,12,22,32,42,52 7-12 * * *", timezone: "Europe/Moscow")
    let start = try date("2026-12-21T04:02:00Z")
    #expect(moscow.nextFire(after: start) == start.addingTimeInterval(600))

    let seconds = try CronSchedule("*/30 * * * * *", timezone: "UTC")
    #expect(seconds.nextFire(after: start) == start.addingTimeInterval(30))
    let range = try CronSchedule("2-59/10 0/10 * * * *")
    #expect(range.nextFire(after: start) == (try date("2026-12-21T04:10:02Z")))
    let everyFive = try CronSchedule("0 */5 * * * *")
    #expect(everyFive.nextFire(after: start) == (try date("2026-12-21T04:05:00Z")))

    let sunday = try CronSchedule("0 30 4 * * 7", timezone: "UTC")
    let sundayFire = try date("2026-12-27T04:30:00Z")
    #expect(sunday.nextFire(after: start) == sundayFire)
    #expect(sunday.matches(sundayFire))
    #expect(try CronSchedule("0 30 4 * * 0").matches(sundayFire))
  }

  @Test func cronSkipsDSTGapAndFindsBothRepeatedHours() throws {
    let cron = try CronSchedule("30 2 * * *", timezone: "Europe/Berlin")
    let spring = try date("2026-03-29T00:00:00Z")
    #expect(cron.nextFire(after: spring) == (try date("2026-03-30T00:30:00Z")))
    let autumn = try date("2026-10-25T00:00:00Z")
    let first = try #require(cron.nextFire(after: autumn))
    #expect(first == (try date("2026-10-25T00:30:00Z")))
    #expect(cron.nextFire(after: first) == (try date("2026-10-25T01:30:00Z")))
  }

  @Test func cronValidatesFieldsAndStopsOnImpossibleDates() throws {
    for expression in ["* * *", "*/0 * * * *", "9-2 * * * *", "1,,2 * * * *", "60 * * * *"] {
      #expect(throws: ArisooError.self) { try CronSchedule(expression) }
    }
    #expect(throws: ArisooError.self) { try CronSchedule("* * * * *", timezone: "Unknown/Zone") }
    let impossible = try CronSchedule("0 0 31 2 *")
    #expect(impossible.nextFire(after: try date("2026-12-21T00:00:00Z")) == nil)
  }

  @Test func ledgerPersistsFiltersUpdatesAndPrunes() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let path = directory.appending(path: "ledger.sqlite3").path
    let old = try date("2020-01-01T00:00:00Z")
    let latest = Date(timeIntervalSince1970: floor(Date.now.timeIntervalSince1970))
    let completed = JobRunRecord(
      runID: "latest", jobID: "target", pool: .fast, trigger: "manual", status: .succeeded,
      startedAt: latest, finishedAt: latest, durationMs: 42, attempt: 2, exitCode: 0,
      summary: "loaded\0rows"
    )
    do {
      let ledger = try RunLedger(path: path)
      try await ledger.recordStart(JobRunRecord(
        runID: "latest", jobID: "target", pool: .fast, trigger: "manual",
        status: .running, startedAt: latest, attempt: 2
      ))
      #expect(try await ledger.lastRun(for: "target")?.status == .running)
      try await ledger.recordFinish(completed)
      try await ledger.recordFinish(JobRunRecord(
        runID: "old", jobID: "target", pool: .fast, trigger: "schedule", status: .failed,
        startedAt: old, finishedAt: old, errorDetail: "old failure"
      ))
      try await ledger.recordStart(JobRunRecord(
        runID: "running", jobID: "other", pool: .heavy, trigger: "manual",
        status: .running, startedAt: old
      ))
    }
    let ledger = try RunLedger(path: path)
    #expect(try await ledger.lastRun(for: "target") == completed)
    #expect(try await ledger.recentRuns(jobID: "target", status: .succeeded) == [completed])
    #expect(try await ledger.recentRuns(status: .failed).map(\.runID) == ["old"])
    #expect(try await ledger.recentRuns(jobID: "other", status: .failed).isEmpty)
    #expect(try await ledger.recentRuns(limit: 1) == [completed])
    #expect(try await ledger.pruneOlderThan(days: 1) == 1)
    #expect(try await ledger.recentRuns().map(\.runID) == ["latest", "running"])
  }

  @Test func machReportsSaneMemoryHeadroom() {
    let megabytes = MemoryHeadroom.availableMemoryMB()
    #expect(megabytes > 0)
    #expect(UInt64(megabytes) <= ProcessInfo.processInfo.physicalMemory / 1_048_576)
  }

  @Test func pythonReceivesEnvOnlySecretsAndReturnsBoundedOutput() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let script = directory.appending(path: "worker.py")
    try """
      import os
      from pathlib import Path
      import sys
      import wmill
      from arisoo_sdk import emit_result, get_context, get_secret

      context = get_context()
      secret = get_secret("U_ADMIN_TEST_TOKEN")
      assert secret and all(secret not in arg for arg in sys.argv)
      assert secret not in os.environ["ARISOO_CONTEXT_JSON"]
      assert wmill.get_variable("u/admin/test_token") == secret
      assert context["job_id"] == "python" and context["args"] == ["argument"]
      assert context["params"] == {"source": "test"}
      assert Path.cwd().name == "working"
      Path(context["output_path"]).write_bytes(b"rows")
      print("x" * 1000000)
      print("y" * 1000000, file=sys.stderr)
      print(secret, file=sys.stderr)
      emit_result(True, summary="loaded", rows_processed=2, error_detail=secret)
      print(" " * 20000)
      """.write(to: script, atomically: false, encoding: .utf8)
    try FileManager.default.createDirectory(
      at: directory.appending(path: "working"), withIntermediateDirectories: false
    )
    let secret = "sample-secret-\"with-escapes\""
    let context = JobContext(
      jobID: "python", runID: "python-test", configDir: directory.path,
      params: ["source": "test"], args: ["argument"],
      outputPath: directory.appending(path: "out").path
    )
    let sdkRoot = URL(filePath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appending(path: "sdks")
    let result = try await PolyglotRunner(sdkDirectory: sdkRoot.path).run(
      JobSpec(
        id: "python", kind: .python, command: script.path, args: context.args,
        workingDirectory: "working", timeoutSeconds: 10,
        secretEnvMap: ["U_ADMIN_TEST_TOKEN": "test/token"]
      ),
      context: context,
      secrets: TestSecrets(value: secret)
    )
    #expect(result.ok)
    #expect(result.exitCode == 0)
    #expect(result.summary == "loaded")
    #expect(result.rowsProcessed == 2)
    #expect(result.outputBytes == 4)
    #expect(result.errorDetail == "[REDACTED]")
    #expect(result.stdoutTail.utf8.count <= 16_384)
    #expect(result.stderrTail.utf8.count <= 16_384)
    #expect(result.stderrTail.contains("[REDACTED]"))
    #expect(!result.stderrTail.contains(secret))
  }

  @Test func timeoutKillsBackgroundChildThatIgnoresTERM() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let script = directory.appending(path: "timeout.py")
    let pidFile = directory.appending(path: "child.pid")
    try """
      import subprocess
      import sys
      import time

      child = '''
      import os, signal, sys, time
      signal.signal(signal.SIGTERM, signal.SIG_IGN)
      with open(sys.argv[1], 'w') as f:
          f.write(str(os.getpid()))
      time.sleep(60)
      '''
      subprocess.Popen([sys.executable, "-c", child, sys.argv[1]])
      time.sleep(60)
      """.write(to: script, atomically: false, encoding: .utf8)
    let clock = ContinuousClock()
    let started = clock.now
    let context = JobContext(
      jobID: "timeout", runID: "timeout-test", configDir: directory.path, outputPath: pidFile.path
    )
    await #expect(throws: ArisooError.timeout("External job exceeded its time limit")) {
      try await PolyglotRunner().run(
        JobSpec(
          id: "timeout", kind: .python, command: script.path, args: [pidFile.path],
          timeoutSeconds: 1
        ),
        context: context,
        secrets: ChainedSecretProvider([])
      )
    }
    let pid = try #require(Int32(String(contentsOf: pidFile, encoding: .utf8)))
    try await waitUntil { kill(pid, 0) == -1 && errno == ESRCH }
    #expect(started.duration(to: clock.now) < .seconds(10))
  }

  @Test func schedulerIsolatesPoolsAndJoinsConcurrentManualTriggers() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let probe = JobProbe()
    let specs = [nativeSpec("fast-1", pool: .fast), nativeSpec("fast-2", pool: .fast),
                 nativeSpec("io-1", pool: .io)]
    let scheduler = try Scheduler(
      jobs: specs, configDir: directory.path, stateDir: directory.path,
      secrets: TestSecrets(value: "native-secret"),
      swiftJobs: specs.map { NativeJob(id: $0.id, probe: probe) },
      poolConcurrency: [.fast: 1, .io: 1]
    )
    async let first = scheduler.trigger(jobID: "fast-1")
    try await waitUntil { await probe.count("fast-1") == 1 }
    async let joined = scheduler.trigger(jobID: "fast-1")
    async let second = scheduler.trigger(jobID: "fast-2")
    async let other = scheduler.trigger(jobID: "io-1")
    try await waitUntil {
      let queued = await scheduler.isRunning("fast-2")
      let ioCalls = await probe.count("io-1")
      return queued && ioCalls == 1
    }
    #expect(await probe.count("fast-2") == 0)
    await probe.releaseAll()
    let (a, duplicate, b, c) = try await (first, joined, second, other)
    #expect(a.runID == duplicate.runID)
    #expect([a, b, c].allSatisfy { $0.status == .succeeded && $0.summary == "native result" })
    #expect(await probe.count("fast-1") == 1)
    #expect(try await scheduler.recentRuns().count == 3)
    await scheduler.stop()
  }

  @Test func schedulerCoalescesScheduledTicksAndDrainsOnStop() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let probe = JobProbe()
    let spec = nativeSpec("scheduled", pool: .fast, schedule: "* * * * * *")
    let scheduler = try Scheduler(
      jobs: [spec], configDir: directory.path, stateDir: directory.path,
      secrets: TestSecrets(value: "native-secret"),
      swiftJobs: [NativeJob(id: spec.id, probe: probe)]
    )
    await scheduler.start()
    try await waitUntil { await probe.count(spec.id) == 1 }
    try await Task.sleep(for: .milliseconds(2_100))
    #expect(await probe.count(spec.id) == 1)
    await probe.releaseFirst()
    try await waitUntil { await probe.count(spec.id) == 2 }
    await scheduler.stop()
    #expect(await probe.count(spec.id) == 2)
    #expect(!(await scheduler.isRunning(spec.id)))
    let runs = try await scheduler.recentRuns(jobID: spec.id)
    #expect(runs.count == 2)
    #expect(runs.allSatisfy { $0.trigger == "schedule" && $0.status != .running })
  }

  @Test func schedulerSkipsLowMemoryAndHeldJobLock() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let probe = JobProbe()
    let locked = nativeSpec("folder/job", pool: .fast)
    let heavy = JobSpec(
      id: "heavy", kind: .swift, pool: .heavy, command: "heavy", minFreeMemoryMB: Int.max
    )
    let handler = NativeJob(id: locked.id, probe: probe)
    let first = try Scheduler(
      jobs: [locked], configDir: directory.path, stateDir: directory.path,
      secrets: TestSecrets(value: "native-secret"), swiftJobs: [handler]
    )
    let second = try Scheduler(
      jobs: [locked, heavy], configDir: directory.path, stateDir: directory.path,
      swiftJobs: [handler]
    )
    async let active = first.trigger(jobID: locked.id)
    try await waitUntil { await probe.count(locked.id) == 1 }
    #expect(try await second.trigger(jobID: locked.id).status == .skipped)
    #expect(try await second.trigger(jobID: heavy.id).status == .skipped)
    await probe.releaseAll()
    let completed = try await active
    #expect(completed.status == .succeeded)
  }

  @Test func schedulerRetriesSQLBeforeRunningItsDependentJob() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let probe = JobProbe()
    let base = JobSpec(
      id: "base", kind: .sql, command: "base", maxRetries: 1, retryBackoffSeconds: 0.02
    )
    let dependent = JobSpec(id: "dependent", kind: .sql, command: "model", dependsOn: [base.id])
    let scheduler = try Scheduler(
      jobs: [dependent, base], configDir: directory.path, stateDir: directory.path,
      sqlHandler: { spec, context, _ in
        let call = await probe.nextCall(context.jobID)
        let retries = await probe.count(base.id)
        let ok = spec.id == context.jobID && (spec.id == base.id ? call == 2 : retries == 2)
        return JobExecutionResult(ok: ok, exitCode: ok ? 0 : 1)
      }
    )
    let results = await scheduler.triggerAll()
    #expect(results.map(\.jobID) == [base.id, dependent.id])
    #expect(results.allSatisfy { $0.status == .succeeded })
    let attempts = try await scheduler.recentRuns(jobID: base.id)
    #expect(attempts.map(\.attempt) == [2, 1])
    #expect(attempts.map(\.status) == [.succeeded, .failed])
    #expect(Set(attempts.map(\.runID)).count == 2)
  }

  @Test func schedulerInvokesOnRunFinishedCallback() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let collector = FinishedCollector()
    let spec = nativeSpec("callback-job", pool: .fast)
    let probe = JobProbe()
    await probe.releaseAll()
    let scheduler = try Scheduler(
      jobs: [spec], configDir: directory.path, stateDir: directory.path,
      secrets: TestSecrets(value: "native-secret"),
      swiftJobs: [NativeJob(id: spec.id, probe: probe)],
      onRunFinished: { record, jobSpec in
        await collector.append((record.jobID, record.status, jobSpec.kind))
      }
    )
    let run = try await scheduler.trigger(jobID: spec.id)
    #expect(run.status == .succeeded)
    let events = await collector.items
    #expect(events.count == 1)
    #expect(events[0].0 == spec.id)
    #expect(events[0].1 == .succeeded)
    #expect(events[0].2 == .swift)
  }

  @Test func swiftDAGValidatesCyclesAndRunsPolyglotSpecs() async throws {
    let cyclic = ArisooDAG("cyclic") {
      DAGTask.swift("a") { _, _ in JobExecutionResult(ok: true, exitCode: 0) }.after("b")
      DAGTask.swift("b") { _, _ in JobExecutionResult(ok: true, exitCode: 0) }.after("a")
    }
    #expect(throws: ArisooError.self) { try cyclic.validateAcyclic() }

    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let dag = ArisooDAG("daily", schedule: "0 0 6 * * *", timezone: "UTC") {
      DAGTask.swift("extract") { context, _ in
        JobExecutionResult(
          ok: true,
          exitCode: 0,
          summary: context.params["mode"],
          stdoutTail: "extracted-ok",
          stderrTail: "note"
        )
      }
      DAGTask.sql("transform", models: ["mart.daily"]).after("extract")
      DAGTask.python("py_check", script: "check.py").after("transform")
      DAGTask.rust("rs_agg", binary: "agg").after("transform")
      DAGTask.java("jvm_export", jarOrClass: "Export.jar").after("transform")
    }
    let built = try dag.buildSpecs()
    #expect(built.specs.count == 5)
    #expect(built.specs.first?.schedule == "0 0 6 * * *")
    #expect(built.specs.last?.dependsOn == ["transform"])

    let scheduler = try Scheduler(configDir: directory.path, stateDir: directory.path)
    try await scheduler.register(dag: dag)
    let run = try await scheduler.trigger(
      jobID: "extract", trigger: "manual", paramOverrides: ["mode": "backfill"]
    )
    #expect(run.status == .succeeded)
    #expect(run.summary == "backfill")
    #expect(run.stdoutTail == "extracted-ok")
    #expect(run.stderrTail == "note")

    let paused = try await scheduler.setJobEnabled("extract", enabled: false)
    #expect(!paused.enabled)
    let skipped = try await scheduler.trigger(jobID: "extract")
    #expect(skipped.status == .skipped)
    let resumed = try await scheduler.setJobEnabled("extract", enabled: true)
    #expect(resumed.enabled)
  }

  @Test func xcomVariablesAndInlineSQLDAG() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let ledger = try RunLedger(path: directory.appending(path: "runs.sqlite3").path)
    try await ledger.setVariable(key: "tz", value: "Europe/Moscow", description: "Default TZ")
    let vars = try await ledger.listVariables()
    #expect(vars.count == 1)
    #expect(vars.first?.key == "tz")
    #expect(vars.first?.value == "Europe/Moscow")
    #expect(try await ledger.deleteVariable(key: "tz") == 1)
    #expect(try await ledger.listVariables().isEmpty)

    let entry = XComEntry(dagID: "ops", runID: "r1", taskID: "t1", key: "rows", value: .integer(99))
    try await ledger.pushXCom(entry)
    let pulled = try await ledger.pullXCom(dagID: "ops", taskID: "t1", key: "rows")
    #expect(pulled == .integer(99))
    #expect(try await ledger.listXCom(dagID: "ops").count == 1)
    #expect(try await ledger.deleteXCom(dagID: "ops", runID: "r1", taskID: "t1", key: "rows") == 1)

    let dag = ArisooDAG("inline_sql", domain: "mart", description: "Inline YQL test") {
      DAGTask.swift("produce") { ctx, _ in
        try await ctx.pushXCom(key: "batch", value: .string("b1"))
        let got = try await ctx.pullXCom(taskID: "produce", key: "batch")
        return JobExecutionResult(ok: got == .string("b1"), exitCode: 0, summary: "xcom-ok")
      }
      DAGTask.sqlQuery("query_step", sql: "SELECT 1 AS ok").after("produce")
    }
    let scheduler = try Scheduler(configDir: directory.path, stateDir: directory.path)
    try await scheduler.register(dag: dag)
    let run = try await scheduler.trigger(jobID: "produce")
    #expect(run.status == .succeeded)
    #expect(run.summary == "xcom-ok")
    let dags = await scheduler.listDAGs()
    #expect(dags.first?.id == "inline_sql")
    #expect(dags.first?.tasks.count == 2)
  }

  private func nativeSpec(_ id: String, pool: PoolName, schedule: String? = nil) -> JobSpec {
    JobSpec(
      id: id, kind: .swift, schedule: schedule, pool: pool, command: id, timeoutSeconds: 10,
      maxRetries: 0
    )
  }

  @Test func reconcileOrphanedRunsMarksStaleAndKeepsLockedCLI() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let ledger = try RunLedger(path: directory.appending(path: "runs.sqlite3").path)
    let scheduler = try Scheduler(
      configDir: directory.path,
      stateDir: directory.path,
      ledger: ledger
    )
    let locksDir = directory.appending(path: "locks", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: locksDir, withIntermediateDirectories: true)

    let now = Date.now
    // 1. Daemon-owned `schedule` run (unlocked -> must fail)
    try await ledger.recordStart(JobRunRecord(
      runID: "sched-orphan", jobID: "alpha", pool: .io, trigger: "schedule",
      status: .running, startedAt: now.addingTimeInterval(-3600)
    ))
    // 2. Daemon-owned `web` run (unlocked -> must fail)
    try await ledger.recordStart(JobRunRecord(
      runID: "web-orphan", jobID: "beta", pool: .io, trigger: "web",
      status: .running, startedAt: now.addingTimeInterval(-1800)
    ))
    // 3. Unlocked `cli` run (unlocked -> must fail)
    try await ledger.recordStart(JobRunRecord(
      runID: "cli-unlocked", jobID: "gamma", pool: .io, trigger: "cli",
      status: .running, startedAt: now.addingTimeInterval(-600)
    ))
    // 4. Superseded `cli` run (newer terminal run exists -> must fail even if locked)
    try await ledger.recordStart(JobRunRecord(
      runID: "cli-superseded", jobID: "delta", pool: .io, trigger: "cli",
      status: .running, startedAt: now.addingTimeInterval(-900)
    ))
    try await ledger.recordFinish(JobRunRecord(
      runID: "cli-newer", jobID: "delta", pool: .io, trigger: "cli",
      status: .succeeded, startedAt: now.addingTimeInterval(-300),
      finishedAt: now.addingTimeInterval(-290), durationMs: 10_000
    ))
    // 5. Actively flock-locked, non-superseded `cli` run (must stay running)
    try await ledger.recordStart(JobRunRecord(
      runID: "cli-active", jobID: "epsilon", pool: .io, trigger: "cli",
      status: .running, startedAt: now.addingTimeInterval(-60)
    ))
    let lockFile = locksDir.appending(path: "epsilon.lock")
    let fd = open(lockFile.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    #expect(fd >= 0)
    defer { if fd >= 0 { close(fd) } }
    #expect(flock(fd, LOCK_EX | LOCK_NB) == 0)

    let count = try await scheduler.reconcileOrphanedRuns()
    #expect(count == 4)

    let runsByID = Dictionary(
      uniqueKeysWithValues: (try await ledger.recentRuns(limit: 20)).map { ($0.runID, $0) }
    )
    for id in ["sched-orphan", "web-orphan", "cli-unlocked", "cli-superseded"] {
      let rec = try #require(runsByID[id])
      #expect(rec.status == .failed)
      #expect(rec.durationMs == nil)
      #expect(rec.finishedAt != nil)
      #expect((rec.errorDetail ?? "").isEmpty == false)
    }
    let active = try #require(runsByID["cli-active"])
    #expect(active.status == .running)
    #expect(active.finishedAt == nil)

    // `markInterrupted` must never overwrite already succeeded rows.
    let overwritten = try await ledger.markInterrupted(runIDs: ["cli-newer"])
    #expect(overwritten == 0)
    let newer = try #require(try await ledger.lastRun(for: "delta"))
    #expect(newer.runID == "cli-newer")
    #expect(newer.status == .succeeded)
  }

  private func date(_ string: String) throws -> Date {
    try Date(string, strategy: .iso8601)
  }

  private func temporaryDirectory() throws -> URL {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    return directory
  }

  private func waitUntil(_ condition: () async -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    while !(await condition()) {
      try #require(ContinuousClock.now < deadline, "Condition was never met")
      try await Task.sleep(for: .milliseconds(10))
    }
  }

  @Test func triggerAsyncInsertsRunningRowAndStreamsLiveLogs() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let spec = JobSpec(
      id: "stream-exec",
      kind: .exec,
      pool: .fast,
      command: "/bin/sh",
      args: ["-c", "echo first-line; sleep 0.25; echo err-line >&2; sleep 0.25; echo last-line"],
      timeoutSeconds: 10,
      maxRetries: 0
    )
    let scheduler = try Scheduler(
      jobs: [spec],
      configDir: directory.path,
      stateDir: directory.path
    )
    let initial = try await scheduler.triggerAsync(jobID: spec.id)
    #expect(initial.status == .running)
    #expect(initial.jobID == spec.id)

    let persistedRunning = try await scheduler.recentRuns(jobID: spec.id, status: .running, limit: 5)
    #expect(persistedRunning.contains { $0.runID == initial.runID })

    try await waitUntil {
      guard let snap = try? await scheduler.runLogs(runID: initial.runID) else { return false }
      return snap.live && snap.stdout.contains("first-line")
    }
    let liveSnap = try #require(await scheduler.runLogs(runID: initial.runID))
    #expect(liveSnap.live == true)
    #expect(liveSnap.status == .running)
    #expect(liveSnap.stdout.contains("first-line"))

    try await waitUntil {
      guard let snap = try? await scheduler.runLogs(runID: initial.runID) else { return false }
      return !snap.live && snap.status == .succeeded
    }
    let finalSnap = try #require(await scheduler.runLogs(runID: initial.runID))
    #expect(finalSnap.live == false)
    #expect(finalSnap.exitCode == 0)
    #expect(finalSnap.stdout.contains("last-line"))
    #expect(finalSnap.stderr.contains("err-line"))
    await scheduler.stop()
  }

  @Test func swiftJobStreamsLogsViaJobContext() async throws {
    struct StreamingSwiftJob: ArisooJob {
      let id = "stream-swift"
      func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
        context.logStdout("swift-chunk-1\n")
        try await Task.sleep(for: .milliseconds(150))
        context.logStderr("swift-warn\n")
        return JobExecutionResult(ok: true, exitCode: 0, summary: "streamed")
      }
    }

    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let spec = JobSpec(id: "stream-swift", kind: .swift, pool: .fast, command: "stream-swift", maxRetries: 0)
    let scheduler = try Scheduler(
      jobs: [spec],
      configDir: directory.path,
      stateDir: directory.path,
      swiftJobs: [StreamingSwiftJob()]
    )
    let initial = try await scheduler.triggerAsync(jobID: spec.id)
    #expect(initial.status == .running)
    try await waitUntil {
      guard let snap = try? await scheduler.runLogs(runID: initial.runID) else { return false }
      return snap.live && snap.stdout.contains("swift-chunk-1")
    }
    try await waitUntil {
      guard let snap = try? await scheduler.runLogs(runID: initial.runID) else { return false }
      return !snap.live && snap.status == .succeeded
    }
    let done = try #require(await scheduler.runLogs(runID: initial.runID))
    #expect(done.stdout.contains("swift-chunk-1"))
    #expect(done.stderr.contains("swift-warn"))
    await scheduler.stop()
  }

  @Test func runLedgerPersistsFreshnessSLAOverrides() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let ledger = try RunLedger(path: directory.appending(path: "runs.sqlite3").path)
    try await ledger.upsertFreshnessSLA(FreshnessSLARecord(
      source: "raw.budget__cells", job: "budget/sync", maxAgeMinutes: 0, slaDisabled: true, note: "manual"
    ))
    try await ledger.upsertFreshnessSLA(FreshnessSLARecord(
      source: "ops.host__metrics", job: "ops/host", maxAgeMinutes: 15, slaDisabled: false, note: "tight"
    ))
    let all = try await ledger.listFreshnessSLAs()
    #expect(all.count == 2)
    let disabled = try #require(all.first { $0.source == "raw.budget__cells" })
    #expect(disabled.slaDisabled == true)
    #expect(disabled.maxAgeMinutes == 0)
    let live = try #require(all.first { $0.source == "ops.host__metrics" })
    #expect(live.slaDisabled == false)
    #expect(live.maxAgeMinutes == 15)
  }
}

private struct TestSecrets: SecretProvider {
  let value: String
  func secret(named key: String) -> String? { value }
}

private struct NativeJob: ArisooJob {
  let id: String
  let probe: JobProbe

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    let secret = try secrets.secret(named: "native")
    let valid = context.jobID == id && secret == "native-secret"
    try await probe.enter(id)
    return JobExecutionResult(ok: valid, exitCode: valid ? 0 : 1, summary: "native result")
  }
}

private actor FinishedCollector {
  var items: [(String, JobRunStatus, JobKind)] = []
  func append(_ item: (String, JobRunStatus, JobKind)) { items.append(item) }
}

private actor JobProbe {
  private var counts: [String: Int] = [:]
  private var releaseThrough = 0

  func count(_ id: String) -> Int { counts[id, default: 0] }
  func releaseAll() { releaseThrough = Int.max }
  func releaseFirst() { releaseThrough = 1 }

  func nextCall(_ id: String) -> Int {
    counts[id, default: 0] += 1
    return counts[id, default: 0]
  }

  func enter(_ id: String) async throws {
    let call = nextCall(id)
    while call > releaseThrough {
      try await Task.sleep(for: .milliseconds(10))
    }
  }
}
