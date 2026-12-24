import ArisooCore
import Darwin
import Foundation

/// Instantaneous macOS memory available for scheduled work.
public enum MemoryHeadroom {
  /// Returns free, inactive and purgeable memory in MiB, or zero if Mach cannot report it.
  public static func availableMemoryMB() -> Int {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }
    var statistics = vm_statistics64_data_t()
    let capacity = MemoryLayout.size(ofValue: statistics) / MemoryLayout<integer_t>.size
    var count = mach_msg_type_number_t(capacity)
    let result = withUnsafeMutablePointer(to: &statistics) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
        host_statistics64(host, HOST_VM_INFO64, $0, &count)
      }
    }
    var pageSize: vm_size_t = 0
    guard result == KERN_SUCCESS, host_page_size(host, &pageSize) == KERN_SUCCESS else { return 0 }
    let pages = UInt64(statistics.free_count) + UInt64(statistics.inactive_count)
      + UInt64(statistics.purgeable_count)
    let bytes = min(pages * UInt64(pageSize), ProcessInfo.processInfo.physicalMemory)
    return Int(bytes / (1024 * 1024))
  }

  public struct Metrics: Sendable {
    public let memoryAvailableMB: Int
    public let physicalMemoryBytes: UInt64
    public let logicalCPUCount: Int32
    public let uptimeSeconds: TimeInterval
    public let volumeAvailableBytes: UInt64
    public let volumeTotalBytes: UInt64
    public let loadAverage: Double
  }

  /// Samples native host and filesystem counters without launching child processes.
  public static func sample(volumePath: String) throws -> Metrics {
    var volume = statfs()
    guard statfs(volumePath, &volume) == 0 else {
      throw ArisooError.executionFailed("Cannot read host filesystem counters.")
    }
    var cpus: Int32 = 0
    var cpuSize = MemoryLayout.size(ofValue: cpus)
    var memory: UInt64 = 0
    var memorySize = MemoryLayout.size(ofValue: memory)
    var load: Double = 0
    guard sysctlbyname("hw.logicalcpu", &cpus, &cpuSize, nil, 0) == 0,
      sysctlbyname("hw.memsize", &memory, &memorySize, nil, 0) == 0,
      getloadavg(&load, 1) == 1
    else { throw ArisooError.executionFailed("Cannot read host machine counters.") }
    return Metrics(
      memoryAvailableMB: availableMemoryMB(), physicalMemoryBytes: memory, logicalCPUCount: cpus,
      uptimeSeconds: ProcessInfo.processInfo.systemUptime,
      volumeAvailableBytes: volume.f_bavail * UInt64(volume.f_bsize),
      volumeTotalBytes: volume.f_blocks * UInt64(volume.f_bsize), loadAverage: load)
  }

}
