import Darwin
import Dispatch
import Foundation

/// Reasons the hardware guard refuses to load or run inference.
public enum HardwareGateError: Error, CustomStringConvertible, Sendable {
  case insufficientMemory(availableMB: Int, requiredMB: Int)
  case criticalThermalState(String)

  public var description: String {
    switch self {
    case .insufficientMemory(let availableMB, let requiredMB):
      return "Insufficient free RAM: \(availableMB) MB available, \(requiredMB) MB required"
    case .criticalThermalState(let state):
      return "Inference paused due to thermal state: \(state)"
    }
  }
}

/// Snapshot of system memory and thermal state for health reporting and gating.
public struct HardwareSnapshot: Sendable, Equatable {
  public let freeRAMMB: Int
  public let thermalState: String
  public let isThermallyCritical: Bool

  public init(freeRAMMB: Int, thermalState: String, isThermallyCritical: Bool) {
    self.freeRAMMB = freeRAMMB
    self.thermalState = thermalState
    self.isThermallyCritical = isThermallyCritical
  }
}

/// Native macOS RAM, memory-pressure, and thermal guard.
public final class HardwareGuard: @unchecked Sendable {
  public let minFreeRAMMB: Int
  private let queue = DispatchQueue(label: "arisoo-mlx.hardware-guard")
  private var pressureSource: DispatchSourceMemoryPressure?

  public init(minFreeRAMMB: Int) {
    self.minFreeRAMMB = minFreeRAMMB
  }

  deinit {
    pressureSource?.cancel()
  }

  /// Registers a callback invoked immediately on `.warning` or `.critical` memory pressure.
  public func startMemoryPressureMonitor(
    onPressure: @escaping @Sendable (DispatchSource.MemoryPressureEvent) -> Void
  ) {
    queue.sync {
      pressureSource?.cancel()
      let source = DispatchSource.makeMemoryPressureSource(
        eventMask: [.warning, .critical],
        queue: queue
      )
      source.setEventHandler { [weak source] in
        guard let source else { return }
        onPressure(source.data)
      }
      source.resume()
      pressureSource = source
    }
  }

  /// Returns current reclaimable + free RAM (MB) and thermal state.
  public func snapshot() -> HardwareSnapshot {
    let freeMB = Self.availableMemoryMB()
    let state = ProcessInfo.processInfo.thermalState
    return HardwareSnapshot(
      freeRAMMB: freeMB,
      thermalState: Self.label(for: state),
      isThermallyCritical: state == .critical
    )
  }

  /// Verifies thermal state and free RAM before loading the model.
  public func checkCanLoad() throws {
    let snap = snapshot()
    if snap.isThermallyCritical {
      throw HardwareGateError.criticalThermalState(snap.thermalState)
    }
    if minFreeRAMMB > 0 && snap.freeRAMMB < minFreeRAMMB {
      throw HardwareGateError.insufficientMemory(
        availableMB: snap.freeRAMMB,
        requiredMB: minFreeRAMMB
      )
    }
  }

  /// Verifies thermal state before running inference when weights are already loaded.
  public func checkCanInfer() throws {
    let snap = snapshot()
    if snap.isThermallyCritical {
      throw HardwareGateError.criticalThermalState(snap.thermalState)
    }
  }

  /// Reads macOS `host_statistics64` and returns free + inactive + speculative + purgeable MB.
  /// Matches the definition used by macOS `memory_pressure` and `heavy-run`.
  public static func availableMemoryMB() -> Int {
    var pageSize: vm_size_t = 0
    guard host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS else {
      return 0
    }

    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(
      MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size
    )
    let result = withUnsafeMutablePointer(to: &stats) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
        host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
      }
    }
    guard result == KERN_SUCCESS else {
      return 0
    }

    let availablePages =
      UInt64(stats.free_count)
      + UInt64(stats.inactive_count)
      + UInt64(stats.speculative_count)
      + UInt64(stats.purgeable_count)
    let availableBytes = availablePages &* UInt64(pageSize)
    return Int(availableBytes / (1024 * 1024))
  }

  /// Returns current resident set size (RSS) of this process in MB, or 0 on error.
  public static func residentMemoryMB() -> Int {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(
      MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size
    )
    let result = withUnsafeMutablePointer(to: &info) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
        task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), rebound, &count)
      }
    }
    guard result == KERN_SUCCESS else {
      return 0
    }
    return Int(info.resident_size / (1024 * 1024))
  }

  public static func label(for state: ProcessInfo.ThermalState) -> String {
    switch state {
    case .nominal: return "nominal"
    case .fair: return "fair"
    case .serious: return "serious"
    case .critical: return "critical"
    @unknown default: return "unknown"
    }
  }
}
