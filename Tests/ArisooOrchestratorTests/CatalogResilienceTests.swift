import ArisooCore
@testable import ArisooEngine
@testable import ArisooOrchestrator
import ArisooPolyglot
import Foundation
import os
import Testing

private struct CountingSQLJob: ArisooJob {
  let id: String
  let counter: OSAllocatedUnfairLock<[String]>

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    counter.withLock { $0.append(id) }
    return JobExecutionResult(ok: true, exitCode: 0, summary: "ok")
  }
}

@Suite("Layer 2 Catalog Resilience Tests")
struct CatalogResilienceTests {
  @Test("Classifier detects transient Postgres startup errors and rejects SQL/auth errors")
  func transientErrorClassification() {
    #expect(CatalogErrorClassifier.isTransient("connection to server at \"127.0.0.1\", port 5433 failed: Connection refused"))
    #expect(CatalogErrorClassifier.isTransient("Consistent recovery state has not been yet reached"))
    #expect(CatalogErrorClassifier.isTransient("FATAL: the database system is starting up"))
    #expect(CatalogErrorClassifier.isTransient("could not connect to server"))

    #expect(CatalogErrorClassifier.isTransient("Parser Error: syntax error at or near \"SELEC\"") == false)
    #expect(CatalogErrorClassifier.isTransient("FATAL: password authentication failed for user \"homelab\"") == false)
    #expect(CatalogErrorClassifier.isTransient("permission denied for schema ops") == false)
  }

  @Test("ArisooEngine retries transient startup errors with bounded backoff and fails fast on SQL errors")
  func engineStartupRetryBehavior() {
    var sleeps: [TimeInterval] = []
    #expect(throws: ArisooError.self) {
      _ = try ArisooEngine(
        config: EngineConfig(
          poolSize: 1,
          attachStatements: ["SELECT * FROM nonexistent_table_for_failfast"]
        ),
        startupRetryDelays: [1, 2, 4],
        sleepHandler: { sleeps.append($0) }
      )
    }
    // Non-transient SQL error MUST fail fast with zero retries!
    #expect(sleeps.isEmpty)
  }

  @Test("Scheduler defers catalog jobs while degraded and dispatches single staggered catch-up wave on recovery")
  func schedulerCircuitBreakerDeferAndSingleWaveRecovery() async throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-cb-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: dir.path) }

    let executed = OSAllocatedUnfairLock<[String]>(initialState: [])
    let probeHealthy = OSAllocatedUnfairLock<Bool>(initialState: false)
    let jobA = JobSpec(
      id: "jobs/a",
      kind: .swift,
      schedule: "* * * * * *",
      timezone: "UTC",
      pool: .fast,
      command: "jobs/a"
    )
    let jobB = JobSpec(
      id: "jobs/b",
      kind: .swift,
      schedule: "* * * * * *",
      timezone: "UTC",
      pool: .fast,
      command: "jobs/b",
      dependsOn: ["jobs/a"]
    )
    let scheduler = try Scheduler(
      jobs: [jobA, jobB],
      configDir: dir.path,
      stateDir: dir.appendingPathComponent("state").path,
      swiftJobs: [
        CountingSQLJob(id: "jobs/a", counter: executed),
        CountingSQLJob(id: "jobs/b", counter: executed),
      ],
      catalogProbe: {
        probeHealthy.withLock { $0 ? nil : "Connection refused" }
      },
      catalogRecoveryIntervalSeconds: 60
    )

    // Enter degraded state before starting timer.
    await scheduler.markCatalogDegraded("Connection refused")
    let snapDegraded = await scheduler.catalogHealth()
    #expect(snapDegraded.state == "degraded")
    #expect(snapDegraded.degradedReason == "Connection refused")

    await scheduler.start()
    try await Task.sleep(for: .milliseconds(1_250))

    // While degraded, due jobs are deferred instead of failing/spamming retries.
    let midSnap = await scheduler.catalogHealth()
    #expect(midSnap.deferredCount == 2)
    #expect(executed.withLock { $0.isEmpty })

    // Flip catalog healthy and trigger recovery probe -> single catch-up wave respecting dependsOn.
    probeHealthy.withLock { $0 = true }
    let recovered = await scheduler.probeCatalogNow()
    #expect(recovered.state == "healthy")
    #expect(recovered.deferredCount == 0)

    try await Task.sleep(for: .milliseconds(250))
    let ran = executed.withLock { $0 }
    #expect(ran.contains("jobs/a"))
    #expect(ran.contains("jobs/b"))
    if let ia = ran.firstIndex(of: "jobs/a"), let ib = ran.firstIndex(of: "jobs/b") {
      #expect(ia < ib)
    }

    // Re-probing while already healthy does NOT dispatch a duplicate wave.
    await scheduler.stop()
    let beforeExtraProbe = executed.withLock { $0.count }
    _ = await scheduler.probeCatalogNow()
    #expect(executed.withLock { $0.count } == beforeExtraProbe)
  }
}
