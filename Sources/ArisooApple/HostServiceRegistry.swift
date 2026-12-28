import ArisooCore
import Darwin
import Foundation
import os

/// Parsed runtime snapshot from `launchctl print <domain>/<label>`.
public struct LaunchctlStatus: Sendable, Equatable {
  public var state: String
  public var pid: Int?
  public var lastExitCode: Int?
  public var stdoutPath: String?
  public var stderrPath: String?
  public var program: String?
}

/// Read/write Phase 1 macOS Host Services & Daemons Registry.
/// Zero root escalation: system LaunchDaemons are visible read-only; user LaunchAgents & Docker
/// support direct Tier 1 control subject to household-router Tier 3 protection.
public final class HostServiceRegistry: Sendable {
  private struct CacheState: Sendable {
    var fetchedAt: Date
    var services: [HostServiceRecord]
    var ports: [HostPortBinding]
    var drift: HostDriftReport
  }

  private let config: HostServicesConfig
  private let cache = OSAllocatedUnfairLock<CacheState?>(initialState: nil)
  private let cacheTTL: TimeInterval = 5

  public init(config: HostServicesConfig = HostServicesConfig()) {
    self.config = config
  }

  public static func parseLaunchctlPrint(_ output: String) -> LaunchctlStatus {
    var state = "unknown"
    var pid: Int?
    var lastExitCode: Int?
    var stdoutPath: String?
    var stderrPath: String?
    var program: String?

    for rawLine in output.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if state == "unknown", line.hasPrefix("state = ") {
        state = String(line.dropFirst(8)).trimmingCharacters(in: .whitespaces)
      } else if pid == nil, line.hasPrefix("pid = ") {
        pid = Int(line.dropFirst(6).trimmingCharacters(in: .whitespaces))
      } else if lastExitCode == nil, line.hasPrefix("last exit code = ") {
        let raw = String(line.dropFirst(17)).trimmingCharacters(in: .whitespaces)
        lastExitCode = Int(raw)
      } else if stdoutPath == nil, line.hasPrefix("stdout path = ") {
        stdoutPath = String(line.dropFirst(14)).trimmingCharacters(in: .whitespaces)
      } else if stderrPath == nil, line.hasPrefix("stderr path = ") {
        stderrPath = String(line.dropFirst(14)).trimmingCharacters(in: .whitespaces)
      } else if program == nil, line.hasPrefix("program = ") {
        program = String(line.dropFirst(10)).trimmingCharacters(in: .whitespaces)
      }
    }
    return LaunchctlStatus(
      state: state,
      pid: pid,
      lastExitCode: lastExitCode,
      stdoutPath: stdoutPath,
      stderrPath: stderrPath,
      program: program
    )
  }

  public static func parseCrontab(_ output: String) -> [HostServiceRecord] {
    var out: [HostServiceRecord] = []
    for (idx, rawLine) in output.split(whereSeparator: \.isNewline).enumerated() {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.isEmpty || line.hasPrefix("#") { continue }
      if line.contains("="), !line.hasPrefix("@") {
        let firstToken = line.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        if firstToken.contains("=") { continue }
      }
      let schedule: String
      let command: String
      if line.hasPrefix("@") {
        let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count == 2 else { continue }
        schedule = parts[0]
        command = parts[1]
      } else {
        let parts = line.split(maxSplits: 5, whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count == 6 else { continue }
        schedule = parts[0...4].joined(separator: " ")
        command = parts[5]
      }
      let label = "cron-\(idx + 1)"
      out.append(HostServiceRecord(
        id: "cron:\(label)",
        label: label,
        kind: .cron,
        controlMode: .readonly,
        state: "scheduled",
        enabled: true,
        program: command,
        schedule: schedule,
        isHomelab: true
      ))
    }
    return out
  }

  public func snapshot(refresh: Bool = false) -> (services: [HostServiceRecord], ports: [HostPortBinding], drift: HostDriftReport) {
    if !refresh, let cached = cache.withLock({ $0 }), Date().timeIntervalSince(cached.fetchedAt) < cacheTTL {
      return (cached.services, cached.ports, cached.drift)
    }
    let portSnap = HostPortScanner.scanLive(config: config)
    let invText = (try? String(contentsOfFile: HostPortScanner.expandPath(config.inventoryPath), encoding: .utf8)) ?? ""
    let inventory = HostPortScanner.parseInventoryYAML(invText)
    var invByManaged: [String: InventoryComponent] = [:]
    for comp in inventory {
      if let mb = comp.managedBy { invByManaged[mb] = comp }
    }

    let uid = getuid()
    var services: [HostServiceRecord] = []
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser.path
    let userAgentsDir = "\(home)/Library/LaunchAgents"
    let userDisabledDir = "\(userAgentsDir)/disabled"

    services += scanPlistDirectory(
      userAgentsDir, kind: .launchdUser, enabled: true, domain: "gui/\(uid)", invByManaged: invByManaged
    )
    services += scanPlistDirectory(
      userDisabledDir, kind: .launchdUser, enabled: false, domain: "gui/\(uid)", invByManaged: invByManaged
    )
    services += scanPlistDirectory(
      "/Library/LaunchDaemons", kind: .launchdSystem, enabled: true, domain: "system", invByManaged: invByManaged
    )
    services += scanPlistDirectory(
      "/Library/LaunchAgents", kind: .launchdSystem, enabled: true, domain: "gui/\(uid)", invByManaged: invByManaged
    )

    let cronOut = HostShell.run("/usr/bin/crontab", ["-l"], timeout: 3)
    services += Self.parseCrontab(cronOut)

    let dockerOut = HostShell.runOptional(
      candidates: HostPortScanner.dockerBinaryCandidates,
      args: ["ps", "-a", "--format", "{{json .}}"],
      timeout: 5
    ) ?? ""
    for c in HostPortScanner.parseDockerContainers(dockerOut) {
      let inv = invByManaged["container:\(c.name)"] ?? invByManaged["compose:\(c.name)"]
      services.append(HostServiceRecord(
        id: "container:\(c.name)",
        label: c.name,
        kind: .container,
        controlMode: .direct,
        state: c.state,
        enabled: c.state == "running",
        program: c.image,
        contour: inv?.contour,
        inventoryID: inv?.id,
        dependsOn: inv?.dependsOn ?? [],
        blastRadius: inv?.blastRadius,
        ports: c.hostPorts,
        isHomelab: true
      ))
    }

    let deadUnits = services.filter { $0.state == "exited" || $0.state == "dead" || ($0.lastExitCode ?? 0) != 0 }
    var drift = portSnap.drift
    drift.deadUnits = deadUnits

    services.sort { ($0.isHomelab ? 0 : 1, $0.kind.rawValue, $0.label) < ($1.isHomelab ? 0 : 1, $1.kind.rawValue, $1.label) }
    let nextState = CacheState(fetchedAt: .now, services: services, ports: portSnap.ports, drift: drift)
    cache.withLock { $0 = nextState }
    return (nextState.services, nextState.ports, nextState.drift)
  }

  public func listServices(filter: HostServiceFilter = HostServiceFilter(), refresh: Bool = false) -> [HostServiceRecord] {
    let all = snapshot(refresh: refresh).services
    let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
    return all.filter { s in
      if let k = filter.kind, !k.isEmpty, k != "all", s.kind.rawValue != k { return false }
      if let c = filter.contour, !c.isEmpty, c != "all", s.contour != c { return false }
      if let st = filter.state, !st.isEmpty, st != "all", s.state.lowercased() != st.lowercased() { return false }
      if filter.homelabOnly && !s.isHomelab { return false }
      if !q.isEmpty {
        return ([s.label, s.id, s.program ?? "", s.contour ?? "", s.inventoryID ?? ""]).contains {
          $0.localizedCaseInsensitiveContains(q)
        }
      }
      return true
    }
  }

  public func detail(id: String) -> HostServiceDetail? {
    let snap = snapshot()
    guard let svc = snap.services.first(where: { $0.id == id || $0.label == id }) else { return nil }
    let svcPorts = snap.ports.filter { p in
      p.serviceID == svc.id
        || (svc.pid != nil && p.pid == svc.pid)
        || (svc.kind == .container && p.containerName == svc.label)
    }
    var maskedXML: String?
    if let path = svc.plistPath, let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
      var plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    {
      if let env = plist["EnvironmentVariables"] as? [String: String] {
        plist["EnvironmentVariables"] = HostServiceSafety.redactEnvironment(env)
      }
      if let outData = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
        maskedXML = String(decoding: outData, as: UTF8.self)
      }
    }
    return HostServiceDetail(service: svc, ports: svcPorts, maskedPlistXML: maskedXML)
  }

  /// Reads ONLY the service's declared `StandardOutPath` / `StandardErrorPath` (never arbitrary paths).
  public func readLogs(id: String, stream: String = "both", lines: Int = 200) throws -> HostServiceLogResult {
    guard let svc = snapshot().services.first(where: { $0.id == id || $0.label == id }) else {
      throw ArisooError.notFound("Host service '\(id)' not found.")
    }
    let maxLines = max(1, min(lines, 1_000))
    let wantOut = stream == "stdout" || stream == "both"
    let wantErr = stream == "stderr" || stream == "both"
    let stdoutText = (wantOut && svc.stdoutPath != nil) ? tailFile(path: svc.stdoutPath!, lines: maxLines) : ""
    let stderrText = (wantErr && svc.stderrPath != nil) ? tailFile(path: svc.stderrPath!, lines: maxLines) : ""
    return HostServiceLogResult(
      id: svc.id,
      stream: stream,
      stdout: stdoutText,
      stderr: stderrText,
      stdoutPath: svc.stdoutPath,
      stderrPath: svc.stderrPath
    )
  }

  public func performAction(
    id: String,
    action: HostServiceAction,
    viaMCP: Bool,
    confirmProtected: Bool
  ) throws -> String {
    guard let svc = snapshot(refresh: true).services.first(where: { $0.id == id || $0.label == id }) else {
      throw ArisooError.notFound("Host service '\(id)' not found.")
    }
    try HostServiceSafety.validateAction(
      record: svc,
      action: action,
      viaMCP: viaMCP,
      confirmProtected: confirmProtected,
      extraProtected: config.extraProtectedLabels
    )
    let result: String
    switch svc.kind {
    case .launchdUser:
      guard HostServiceSafety.isValidLabel(svc.label) else {
        throw ArisooError.invalidData("Invalid launchd label '\(svc.label)'.")
      }
      let uid = getuid()
      let target = "gui/\(uid)/\(svc.label)"
      if svc.label == "com.homelab.arisoo" && (action == .restart || action == .kickstart) {
        // Detached delayed self-restart so HTTP response returns cleanly before SIGTERM.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        p.arguments = ["/bin/sleep", "1"]
        let restartTask = DispatchQueue.global(qos: .userInitiated)
        restartTask.asyncAfter(deadline: .now() + 0.8) {
          _ = HostShell.run("/bin/launchctl", ["kickstart", "-k", target], timeout: 5)
        }
        result = "Scheduled delayed restart for \(target)."
      } else {
        switch action {
        case .start, .restart, .kickstart:
          _ = try HostShell.runChecked("/bin/launchctl", ["kickstart", "-k", target])
          result = "Kickstarted \(target)."
        case .stop:
          _ = try HostShell.runChecked("/bin/launchctl", ["kill", "SIGTERM", target])
          result = "Sent SIGTERM to \(target)."
        case .enable:
          _ = try HostShell.runChecked("/bin/launchctl", ["enable", target])
          if let path = svc.plistPath, FileManager.default.fileExists(atPath: path) {
            _ = HostShell.run("/bin/launchctl", ["bootstrap", "gui/\(uid)", path], timeout: 8)
          }
          result = "Enabled \(target)."
        case .disable:
          _ = try HostShell.runChecked("/bin/launchctl", ["disable", target])
          _ = HostShell.run("/bin/launchctl", ["bootout", target], timeout: 8)
          result = "Disabled \(target)."
        }
      }
    case .container:
      guard let docker = HostPortScanner.dockerBinaryCandidates.first(where: {
        FileManager.default.isExecutableFile(atPath: $0)
      }) else {
        throw ArisooError.notFound("docker binary not found.")
      }
      let verb: String
      switch action {
      case .start, .enable: verb = "start"
      case .stop, .disable: verb = "stop"
      case .restart, .kickstart: verb = "restart"
      }
      _ = try HostShell.runChecked(docker, [verb, svc.label], timeout: 20)
      result = "Docker \(verb) completed for \(svc.label)."
    case .launchdSystem, .cron, .appOrVM:
      throw ArisooError.securityViolation("Unsupported control target '\(svc.kind.rawValue)'.")
    }
    cache.withLock { $0 = nil }
    return result
  }

  public func upsertUserPlist(label: String, plistXML: String, reload: Bool) throws -> String {
    guard HostServiceSafety.isMutableUserLabel(label, allowedPrefixes: config.allowedMutablePrefixes) else {
      throw ArisooError.securityViolation(
        "Label '\(label)' must match ^[A-Za-z0-9._-]+$ and start with an allowed prefix."
      )
    }
    guard !HostServiceSafety.isProtected(label: label, extraProtected: config.extraProtectedLabels) else {
      throw ArisooError.securityViolation("Cannot overwrite protected router label '\(label)'.")
    }
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(label)-\(UUID().uuidString).plist")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try Data(plistXML.utf8).write(to: tmp)
    _ = try HostShell.runChecked("/usr/bin/plutil", ["-lint", tmp.path])
    let userAgentsDir = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    try FileManager.default.createDirectory(at: userAgentsDir, withIntermediateDirectories: true)
    let dest = userAgentsDir.appendingPathComponent("\(label).plist")
    try AtomicFile.write(Data(plistXML.utf8), to: dest)
    if reload {
      let uid = getuid()
      _ = HostShell.run("/bin/launchctl", ["bootout", "gui/\(uid)/\(label)"], timeout: 8)
      _ = try HostShell.runChecked("/bin/launchctl", ["bootstrap", "gui/\(uid)", dest.path])
    }
    cache.withLock { $0 = nil }
    return dest.path
  }

  private func scanPlistDirectory(
    _ dir: String,
    kind: HostServiceKind,
    enabled: Bool,
    domain: String,
    invByManaged: [String: InventoryComponent]
  ) -> [HostServiceRecord] {
    let fm = FileManager.default
    guard let items = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
    var out: [HostServiceRecord] = []
    for name in items.sorted() where name.hasSuffix(".plist") {
      let path = "\(dir)/\(name)"
      guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
        let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
      else { continue }
      let label = (plist["Label"] as? String) ?? String(name.dropLast(6))
      let progArgs = (plist["ProgramArguments"] as? [String]) ?? []
      let program = (plist["Program"] as? String) ?? progArgs.first
      let env = (plist["EnvironmentVariables"] as? [String: String]) ?? [:]
      let wd = plist["WorkingDirectory"] as? String
      var stdoutPath = plist["StandardOutPath"] as? String
      var stderrPath = plist["StandardErrorPath"] as? String
      let schedule: String? = {
        if let interval = plist["StartInterval"] as? Int { return "every \(interval)s" }
        if plist["StartCalendarInterval"] != nil { return "calendar" }
        return nil
      }()
      let domainKey = kind == .launchdSystem ? "launchd:system/\(label)" : "launchd:user/\(label)"
      let inv = invByManaged[domainKey]
      let isHomelab = inv != nil
        || label.hasPrefix("com.homelab.")
        || label.hasPrefix("io.aquiferlabs.")
        || label.hasPrefix("com.principalwater.")
      let isProtected = HostServiceSafety.isProtected(label: label, extraProtected: config.extraProtectedLabels)
      let controlMode: HostServiceControlMode
      if isProtected {
        controlMode = .protected
      } else if kind == .launchdSystem {
        controlMode = .readonly
      } else {
        controlMode = .direct
      }
      var state = enabled ? "loaded" : "disabled"
      var pid: Int?
      var exitCode: Int?
      var rssMB: Double?
      if enabled && isHomelab {
        let lctl = Self.parseLaunchctlPrint(
          HostShell.run("/bin/launchctl", ["print", "\(domain)/\(label)"], timeout: 2)
        )
        if lctl.state != "unknown" { state = lctl.state }
        pid = lctl.pid
        exitCode = lctl.lastExitCode
        if stdoutPath == nil { stdoutPath = lctl.stdoutPath }
        if stderrPath == nil { stderrPath = lctl.stderrPath }
        if let pid, let bytes = Self.processRSSBytes(pid: Int32(pid)) {
          rssMB = ((Double(bytes) / (1024 * 1024)) * 10).rounded() / 10
        }
      }
      out.append(HostServiceRecord(
        id: "\(kind.rawValue):\(label)",
        label: label,
        kind: kind,
        controlMode: controlMode,
        state: state,
        enabled: enabled,
        pid: pid,
        rssMB: rssMB,
        lastExitCode: exitCode,
        program: program,
        arguments: progArgs,
        workingDirectory: wd,
        schedule: schedule,
        stdoutPath: stdoutPath,
        stderrPath: stderrPath,
        plistPath: path,
        environment: env,
        contour: inv?.contour,
        inventoryID: inv?.id,
        dependsOn: inv?.dependsOn ?? [],
        blastRadius: inv?.blastRadius,
        ports: inv?.ports ?? [],
        isHomelab: isHomelab
      ))
    }
    return out
  }

  private static func processRSSBytes(pid: Int32) -> UInt64? {
    var info = proc_taskinfo()
    let expected = Int32(MemoryLayout<proc_taskinfo>.size)
    let got = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, expected)
    guard got == expected else { return nil }
    return info.pti_resident_size
  }

  private func tailFile(path: String, lines: Int) -> String {
    let expanded = HostPortScanner.expandPath(path)
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: expanded)) else { return "" }
    let slice = data.count > 256_000 ? data.suffix(256_000) : data[...]
    let text = String(decoding: slice, as: UTF8.self)
    return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
      .suffix(lines)
      .joined(separator: "\n")
  }
}
