import ArisooCore
import ArisooEngine
import ArisooOrchestrator
import ArisooPolyglot
import ArisooSQL
import CryptoKit
import Darwin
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
    let eavMode =
      context.params["mode"] == "eav" || context.params["target_table"] == "ops.host__metrics"
    let ops = ArisooEngine.sqlIdentifier(config.lake.alias) + ".ops"
    let engine = try makeEngine(false)
    do {
      if eavMode {
        let host =
          context.params["host"] ?? Host.current().localizedName
          ?? ProcessInfo.processInfo.hostName
        let rows = try Self.sampleEAV(
          host: host, volumePath: config.resolvedPath(config.lake.dataPath))
        let procRows = Self.sampleTopProcesses(host: host, limit: 25)
        try await engine.stageAndExecute(rows: rows, stage: "host_metrics_eav_stage", prepare: """
          CREATE SCHEMA IF NOT EXISTS \(ops);
          CREATE TABLE IF NOT EXISTS \(ops).host__metrics (
            ts TIMESTAMPTZ NOT NULL, host VARCHAR NOT NULL, metric VARCHAR NOT NULL,
            dim VARCHAR, value DOUBLE NOT NULL
          );
          CREATE TEMP TABLE host_metrics_eav_stage (
            host VARCHAR, metric VARCHAR, dim VARCHAR, value DOUBLE
          );
          """, write: """
          INSERT INTO \(ops).host__metrics
          SELECT current_timestamp, host, metric, dim, value FROM host_metrics_eav_stage;
          """)
        if !procRows.isEmpty {
          try await engine.stageAndExecute(rows: procRows, stage: "host_proc_stage", prepare: """
            CREATE TABLE IF NOT EXISTS \(ops).host__processes (
              ts TIMESTAMPTZ NOT NULL, host VARCHAR NOT NULL, command VARCHAR NOT NULL,
              cpu_pct DOUBLE, rss_bytes BIGINT
            );
            CREATE TEMP TABLE host_proc_stage (
              host VARCHAR, command VARCHAR, cpu_pct DOUBLE, rss_bytes BIGINT
            );
            """, write: """
            INSERT INTO \(ops).host__processes
            SELECT current_timestamp, host, command, cpu_pct, rss_bytes FROM host_proc_stage;
            """)
        }
        await engine.close()
        return JobExecutionResult(
          ok: true, exitCode: 0,
          summary: "host_metrics eav ok metrics=\(rows.count) procs=\(procRows.count)",
          rowsProcessed: rows.count + procRows.count)
      }
      let metrics = try MemoryHeadroom.sample(volumePath: config.resolvedPath(config.lake.dataPath))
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

  static func sampleEAV(host: String, volumePath: String) throws -> [[CellValue]] {
    var rows: [[CellValue]] = []
    var loads = [Double](repeating: 0, count: 3)
    if getloadavg(&loads, 3) == 3 {
      rows.append([.string(host), .string("load1"), .null, .double(loads[0])])
      rows.append([.string(host), .string("load5"), .null, .double(loads[1])])
      rows.append([.string(host), .string("load15"), .null, .double(loads[2])])
    }
    let wide = try MemoryHeadroom.sample(volumePath: volumePath)
    rows.append([
      .string(host), .string("host.uptime_seconds"), .null, .double(wide.uptimeSeconds),
    ])
    var vmStats = vm_statistics64()
    var count = mach_msg_type_number_t(
      MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
    let pageSize = Double(getpagesize())
    let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
      }
    }
    if kr == KERN_SUCCESS {
      let freeB = Double(vmStats.free_count) * pageSize
      let activeB = Double(vmStats.active_count) * pageSize
      let inactiveB = Double(vmStats.inactive_count) * pageSize
      let specB = Double(vmStats.speculative_count) * pageSize
      let wiredB = Double(vmStats.wire_count) * pageSize
      let compB = Double(vmStats.compressor_page_count) * pageSize
      let totalB = freeB + activeB + inactiveB + specB + wiredB + compB
      rows.append([.string(host), .string("mem.free_bytes"), .null, .double(freeB)])
      rows.append([.string(host), .string("mem.active_bytes"), .null, .double(activeB)])
      rows.append([.string(host), .string("mem.inactive_bytes"), .null, .double(inactiveB)])
      rows.append([.string(host), .string("mem.speculative_bytes"), .null, .double(specB)])
      rows.append([.string(host), .string("mem.wired_bytes"), .null, .double(wiredB)])
      rows.append([.string(host), .string("mem.compressed_bytes"), .null, .double(compB)])
      rows.append([.string(host), .string("mem.total_bytes"), .null, .double(totalB)])
    }
    var mounts: [String] = ["/", "/System/Volumes/Data"]
    if let extras = try? FileManager.default.contentsOfDirectory(atPath: "/Volumes") {
      for name in extras.sorted() {
        mounts.append("/Volumes/\(name)")
      }
    }
    var seen = Set<String>()
    for mount in mounts where seen.insert(mount).inserted {
      var fs = statfs()
      guard statfs(mount, &fs) == 0 else { continue }
      let bsize = Double(fs.f_bsize)
      let total = Double(fs.f_blocks) * bsize
      if mount.hasPrefix("/Volumes/"), total < 100e9 { continue }
      let avail = Double(fs.f_bavail) * bsize
      let used = max(0, total - Double(fs.f_bfree) * bsize)
      rows.append([.string(host), .string("disk.total_bytes"), .string(mount), .double(total)])
      rows.append([.string(host), .string("disk.used_bytes"), .string(mount), .double(used)])
      rows.append([.string(host), .string("disk.free_bytes"), .string(mount), .double(avail)])
    }
    return rows
  }

  static func sampleTopProcesses(host: String, limit: Int) -> [[CellValue]] {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/bin/ps")
    proc.arguments = ["-axo", "pcpu,rss,comm", "-r"]
    let pipe = Pipe()
    proc.standardOutput = pipe
    proc.standardError = FileHandle.nullDevice
    guard (try? proc.run()) != nil else { return [] }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else { return [] }
    let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
    var out: [[CellValue]] = []
    for line in lines.dropFirst() {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      let parts = trimmed.split(maxSplits: 2, whereSeparator: \.isWhitespace)
      guard parts.count == 3, let cpu = Double(parts[0]), let rssKB = Int64(parts[1]) else {
        continue
      }
      let cmd = String(parts[2]).prefix(256)
      out.append([
        .string(host), .string(String(cmd)), .double(cpu), .int64(rssKB * 1024),
      ])
      if out.count >= limit { break }
    }
    return out
  }
}

/// Scheduled wrapper around `arisoo backup` (catalog dump + rsync + `.complete` + volume UUID).
struct LakeBackupJob: ArisooJob {
  let id = "arisoo:backup"
  let config: ArisooConfig
  let configPath: String

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    guard context.tenant == nil else {
      throw ArisooError.tenantViolation("Lake backup is a shared operational job.")
    }
    var args = ["--config", configPath]
    if let dest = context.params["dest"] ?? config.lake.backupDirectory {
      args += ["--dest", dest]
    }
    if let pg = context.params["pg_container"] {
      args += ["--pg-container", pg]
    }
    if let uuid = context.params["volume_uuid"] {
      args += ["--volume-uuid", uuid]
    }
    try await ArisooCLI.runBackup(args: args)
    return JobExecutionResult(ok: true, exitCode: 0, summary: "backup ok", rowsProcessed: 1)
  }
}

/// Imports cell-level values from a `.numbers` workbook using `NumbersReader` when modified.
struct BudgetImportJob: ArisooJob {
  let id = "arisoo:budget_import"
  let config: ArisooConfig
  let makeEngine: @Sendable (Bool) throws -> ArisooEngine

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    guard context.tenant == nil else {
      throw ArisooError.tenantViolation("Shared budget import requires shared scope.")
    }
    guard let rawPath = context.params["path"], !rawPath.isEmpty else {
      throw ArisooError.invalidConfig("arisoo:budget_import requires params.path")
    }
    let resolved = config.resolvedPath(rawPath)
    let watermarkKey = context.params["watermark_key"] ?? URL(fileURLWithPath: resolved).lastPathComponent
    let url = URL(fileURLWithPath: resolved)
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw ArisooError.notFound("Numbers workbook '\(url.lastPathComponent)'")
    }
    let attrs = try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
    let size = Int64(attrs.fileSize ?? 0)
    let mtime = attrs.contentModificationDate ?? .now
    let mtimeEpoch = mtime.timeIntervalSince1970
    let lake = ArisooEngine.sqlIdentifier(config.lake.alias)
    let quote = ArisooEngine.sqlSingleQuoted
    let engine = try makeEngine(false)
    do {
      try await engine.execute("""
        CREATE SCHEMA IF NOT EXISTS \(lake).ops;
        CREATE SCHEMA IF NOT EXISTS \(lake).raw;
        CREATE TABLE IF NOT EXISTS \(lake).ops.file__watermarks (
          key VARCHAR NOT NULL, size_bytes BIGINT, mtime TIMESTAMPTZ, seen_at TIMESTAMPTZ NOT NULL
        );
        CREATE TABLE IF NOT EXISTS \(lake).raw.budget__cells (
          snapshot_id VARCHAR NOT NULL, source_mtime TIMESTAMPTZ, sheet VARCHAR,
          table_name VARCHAR, row_idx INTEGER, col_idx INTEGER, col_header VARCHAR,
          value_kind VARCHAR, value_text VARCHAR, value_num DOUBLE, loaded_at TIMESTAMPTZ NOT NULL
        );
        """)
      let check = try await engine.query("""
        SELECT size_bytes, epoch(mtime) FROM \(lake).ops.file__watermarks
        WHERE key = \(quote(watermarkKey)) ORDER BY seen_at DESC LIMIT 1
        """, budget: QueryBudget(maxRows: 1, maxBytes: 256, timeoutSeconds: 15))
      if let prev = check.rows.first, prev.count == 2,
        case .int64(let prevSize) = prev[0], case .double(let prevMtime) = prev[1],
        prevSize == size, abs(prevMtime - mtimeEpoch) < 1.0
      {
        await engine.close()
        return JobExecutionResult(
          ok: true, exitCode: 0, summary: "budget_import unchanged", rowsProcessed: 0)
      }
      let tables = try NumbersReader.read(url)
      let snapshotID = UUID().uuidString.lowercased()
      let mtimeISO = mtime.ISO8601Format()
      var rows: [[CellValue]] = []
      for table in tables {
        let parts = table.name.split(separator: "/", maxSplits: 1).map {
          $0.trimmingCharacters(in: .whitespaces)
        }
        let sheet = parts.first ?? table.name
        let tableName = parts.count > 1 ? parts[1] : sheet
        let headers = table.rows.first ?? []
        for (rIdx, row) in table.rows.enumerated() {
          for (cIdx, raw) in row.enumerated() {
            guard let text = raw, !text.isEmpty else { continue }
            let header = cIdx < headers.count ? (headers[cIdx] ?? "") : ""
            let num = Double(text.replacingOccurrences(of: ",", with: ""))
            let kind = num == nil ? "text" : "num"
            rows.append([
              .string(snapshotID), .string(mtimeISO), .string(sheet), .string(tableName),
              .int64(Int64(rIdx)), .int64(Int64(cIdx)), .string(header), .string(kind),
              .string(text), num.map(CellValue.double) ?? .null,
            ])
          }
        }
      }
      try await engine.stageAndExecute(rows: rows, stage: "budget_cells_stage", prepare: """
        CREATE TEMP TABLE budget_cells_stage (
          snapshot_id VARCHAR, source_mtime VARCHAR, sheet VARCHAR, table_name VARCHAR,
          row_idx INTEGER, col_idx INTEGER, col_header VARCHAR, value_kind VARCHAR,
          value_text VARCHAR, value_num DOUBLE
        );
        """, write: """
        INSERT INTO \(lake).raw.budget__cells
        SELECT snapshot_id, source_mtime::TIMESTAMPTZ, sheet, table_name,
          row_idx, col_idx, col_header, value_kind, value_text, value_num, current_timestamp
        FROM budget_cells_stage;
        INSERT INTO \(lake).ops.file__watermarks VALUES (
          \(quote(watermarkKey)), \(size), \(quote(mtimeISO))::TIMESTAMPTZ, current_timestamp
        );
        """)
      await engine.close()
      return JobExecutionResult(
        ok: true, exitCode: 0,
        summary: "budget_import ok snapshot=\(snapshotID.prefix(8)) cells=\(rows.count)",
        rowsProcessed: rows.count)
    } catch {
      await engine.close()
      throw error
    }
  }
}

/// Deterministic zero-LLM cursor/change detector for read-only local state files or specs.
struct ChangeWatchJob: ArisooJob {
  let id = "arisoo:change_watch"
  let config: ArisooConfig

  struct CursorState: Codable {
    var fingerprints: [String: String]
    var updatedAt: String
  }

  static func evaluate(watchID: String, watchPaths: [String], cursorURL: URL) throws -> (
    changed: [String], total: Int
  ) {
    let fm = FileManager.default
    var previous = CursorState(fingerprints: [:], updatedAt: "")
    if let data = try? Data(contentsOf: cursorURL),
      let decoded = try? JSONDecoder().decode(CursorState.self, from: data)
    {
      previous = decoded
    }
    var current: [String: String] = [:]
    var changed: [String] = []
    for path in watchPaths {
      let url = URL(fileURLWithPath: path)
      let digest: String
      if let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
        digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
      } else {
        digest = "missing"
      }
      current[path] = digest
      if previous.fingerprints[path] != digest {
        changed.append(path)
      }
    }
    let next = CursorState(fingerprints: current, updatedAt: Date.now.ISO8601Format())
    let dir = cursorURL.deletingLastPathComponent()
    try fm.createDirectory(
      at: dir, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let encoded = try JSONEncoder().encode(next)
    let tmp = dir.appendingPathComponent(".\(cursorURL.lastPathComponent).\(UUID().uuidString).tmp")
    guard fm.createFile(
      atPath: tmp.path, contents: encoded, attributes: [.posixPermissions: 0o600])
    else { throw ArisooError.executionFailed("Failed to write change-watch cursor.") }
    if fm.fileExists(atPath: cursorURL.path) {
      _ = try fm.replaceItemAt(cursorURL, withItemAt: tmp)
    } else {
      try fm.moveItem(at: tmp, to: cursorURL)
    }
    return (changed, watchPaths.count)
  }

  func run(context: JobContext, secrets: any SecretProvider) async throws -> JobExecutionResult {
    let watchID = context.params["watch_id"] ?? "default"
    var paths: [String] = []
    if let raw = context.params["paths"], !raw.isEmpty {
      paths = raw.split(separator: ",").map { config.resolvedPath(String($0).trimmingCharacters(in: .whitespaces)) }
    } else if let specPath = context.params["spec_path"], !specPath.isEmpty {
      paths = [config.resolvedPath(specPath)]
    }
    let cursorPath = context.params["cursor_path"].map { config.resolvedPath($0) }
      ?? URL(fileURLWithPath: config.resolvedPath(config.lake.stateDirectory))
        .appendingPathComponent("change-watch/\(watchID).json").path
    let res = try Self.evaluate(
      watchID: watchID, watchPaths: paths, cursorURL: URL(fileURLWithPath: cursorPath))
    return JobExecutionResult(
      ok: true, exitCode: 0,
      summary: "change_watch id=\(watchID) changed=\(!res.changed.isEmpty) "
        + "delta=\(res.changed.count)/\(res.total)",
      rowsProcessed: res.changed.count)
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
