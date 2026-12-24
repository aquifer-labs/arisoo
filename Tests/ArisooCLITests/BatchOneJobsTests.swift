@testable import ArisooCore
import Foundation
import Security
import Testing
@testable import arisoo

@Suite("BatchOneJobs")
struct BatchOneJobsTests {
  @Test("HostMetricsJob EAV mode samples real POSIX/Mach metrics and processes")
  func hostMetricsEAVSamplesRealValues() throws {
    let rows = try HostMetricsJob.sampleEAV(host: "test-host", volumePath: "/")
    let metrics = Set(rows.compactMap { row -> String? in
      guard row.count >= 2, case .string(let name) = row[1] else { return nil }
      return name
    })
    #expect(metrics.contains("load1"))
    #expect(metrics.contains("mem.total_bytes"))
    #expect(metrics.contains("disk.free_bytes"))
    #expect(metrics.contains("host.uptime_seconds"))
    let procs = HostMetricsJob.sampleTopProcesses(host: "test-host", limit: 5)
    #expect(!procs.isEmpty)
  }

  @Test("ChangeWatchJob detects changes deterministically and writes 0600 cursor")
  func changeWatchCursorLifecycle() throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-change-watch-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let watched = dir.appendingPathComponent("input.json")
    let cursor = dir.appendingPathComponent("state/cursor.json")
    try Data("{\"v\":1}".utf8).write(to: watched)

    let first = try ChangeWatchJob.evaluate(
      watchID: "unit", watchPaths: [watched.path], cursorURL: cursor)
    #expect(first.changed == [watched.path])

    let second = try ChangeWatchJob.evaluate(
      watchID: "unit", watchPaths: [watched.path], cursorURL: cursor)
    #expect(second.changed.isEmpty)

    try Data("{\"v\":2}".utf8).write(to: watched)
    let third = try ChangeWatchJob.evaluate(
      watchID: "unit", watchPaths: [watched.path], cursorURL: cursor)
    #expect(third.changed == [watched.path])

    let attrs = try FileManager.default.attributesOfItem(atPath: cursor.path)
    let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
    #expect(perms == 0o600)
  }

  @Test("MacOSKeychainProvider surfaces errSecInteractionNotAllowed explicitly")
  func keychainInteractionErrorMessageIsExplicit() {
    let err = MacOSKeychainProvider.statusError(errSecInteractionNotAllowed, operation: "read")
    let desc = String(describing: err)
    #expect(desc.contains("errSecInteractionNotAllowed"))
    #expect(desc.contains("-25308"))
  }
}
