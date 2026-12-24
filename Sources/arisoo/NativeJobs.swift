import ArisooCore
import ArisooEngine
import ArisooOrchestrator
import ArisooPolyglot
import EventKit
import Foundation

struct HostMetricsJob: ArisooJob {
  let id = "arisoo:host_metrics"
  let config: ArisooConfig
  let makeEngine: @Sendable (Bool) throws -> ArisooEngine

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    guard context.tenant == nil else {
      throw ArisooError.tenantViolation("Host metrics are shared operational data.")
    }
    let metrics = try MemoryHeadroom.sample(volumePath: config.resolvedPath(config.lake.dataPath))
    let ops = ArisooEngine.sqlIdentifier(config.lake.alias) + ".ops"
    let engine = try makeEngine(false)
    do {
      try await engine.execute("""
        BEGIN TRANSACTION;
        CREATE SCHEMA IF NOT EXISTS \(ops);
        CREATE TABLE IF NOT EXISTS \(ops).host_metrics (
          ts TIMESTAMPTZ, memory_available_mb BIGINT, physical_memory_bytes UBIGINT,
          logical_cpu_count INTEGER, uptime_seconds DOUBLE, volume_available_bytes UBIGINT,
          volume_total_bytes UBIGINT, load_average DOUBLE
        );
        INSERT INTO \(ops).host_metrics VALUES (
          current_timestamp, \(metrics.memoryAvailableMB), \(metrics.physicalMemoryBytes),
          \(metrics.logicalCPUCount), \(metrics.uptimeSeconds), \(metrics.volumeAvailableBytes),
          \(metrics.volumeTotalBytes), \(metrics.loadAverage)
        );
        COMMIT;
        """)
    } catch {
      await engine.close()
      throw error
    }
    await engine.close()
    return JobExecutionResult(ok: true, exitCode: 0, summary: "host_metrics ok", rowsProcessed: 1)
  }
}

struct EventKitSyncJob: ArisooJob {
  let id = "arisoo:eventkit_sync"
  let config: ArisooConfig
  let makeEngineForScope: @Sendable (TenantScope, Bool) throws -> ArisooEngine

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    guard let tenant = context.tenant, let scope = config.tenants[tenant],
      scope.domains.isEmpty || scope.domains.contains(where: { $0.lowercased() == "calendar" })
    else { throw ArisooError.tenantViolation("Calendar scope must be a configured tenant.") }
    let days = min(90, max(1, context.params["days"].flatMap(Int.init) ?? 30))
    let calendars = Set((context.params["calendars"] ?? "").split(separator: ",").map(String.init))
    guard !calendars.isEmpty else {
      throw ArisooError.invalidConfig("EventKit requires an explicit calendar ID allowlist.")
    }
    let now = Date.now
    let end = Calendar.current.date(byAdding: .day, value: days, to: now)
      ?? now.addingTimeInterval(Double(days) * 86_400)
    let requestAccess = context.params["request_access"] == "true"
    guard let rows = await Self.read(
      start: now, end: end, allowed: calendars, requestAccess: requestAccess
    ) else {
      return JobExecutionResult(ok: true, exitCode: 0, summary: "eventkit_sync permission unavailable")
    }
    let raw = ArisooEngine.sqlIdentifier(scope.catalogAlias) + ".raw"
    let engine = try makeEngineForScope(.tenant(tenant), false)
    do {
      try await engine.stageAndExecute(rows: rows, stage: "eventkit_stage", prepare: """
        CREATE SCHEMA IF NOT EXISTS \(raw);
        CREATE TABLE IF NOT EXISTS \(raw).eventkit__events (
          calendar_id VARCHAR, event_id VARCHAR, start_at TIMESTAMPTZ, end_at TIMESTAMPTZ,
          title VARCHAR, all_day BOOLEAN
        );
        CREATE TEMP TABLE eventkit_stage (
          calendar_id VARCHAR, event_id VARCHAR, start_at VARCHAR, end_at VARCHAR,
          title VARCHAR, all_day BOOLEAN
        );
        """, write: """
        DELETE FROM \(raw).eventkit__events USING eventkit_stage s
        WHERE eventkit__events.calendar_id = s.calendar_id AND eventkit__events.event_id = s.event_id
          AND eventkit__events.start_at = s.start_at::TIMESTAMPTZ;
        INSERT INTO \(raw).eventkit__events
        SELECT calendar_id, event_id, start_at::TIMESTAMPTZ, end_at::TIMESTAMPTZ, title, all_day
        FROM eventkit_stage;
        """)
    } catch {
      await engine.close()
      throw error
    }
    await engine.close()
    return JobExecutionResult(ok: true, exitCode: 0, summary: "eventkit_sync ok", rowsProcessed: rows.count)
  }

  @MainActor
  private static func read(
    start: Date, end: Date, allowed: Set<String>, requestAccess: Bool
  ) async -> [[CellValue]]? {
    let store = EKEventStore()
    let status = EKEventStore.authorizationStatus(for: .event)
    if status != .fullAccess {
      guard status == .notDetermined, requestAccess,
        Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil,
        (try? await store.requestFullAccessToEvents()) == true
      else { return nil }
    }
    let selected = store.calendars(for: .event).filter { allowed.contains($0.calendarIdentifier) }
    guard !selected.isEmpty else { return [] }
    let predicate = store.predicateForEvents(withStart: start, end: end, calendars: selected)
    return store.events(matching: predicate).compactMap { event in
      guard let id = event.eventIdentifier, let start = event.startDate, let end = event.endDate else {
        return nil
      }
      return [
        .string(event.calendar.calendarIdentifier), .string(id), .string(start.ISO8601Format()),
        .string(end.ISO8601Format()), .string(event.title ?? ""), .bool(event.isAllDay),
      ]
    }
  }
}
