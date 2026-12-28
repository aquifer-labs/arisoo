import ArisooCore
import Foundation

public enum HostServiceKind: String, Sendable, Codable, CaseIterable {
  case launchdUser = "launchd_user"
  case launchdSystem = "launchd_system"
  case cron
  case container
  case appOrVM = "app_or_vm"
}

public enum HostServiceControlMode: String, Sendable, Codable {
  case direct
  case readonly
  case protected
}

public enum HostServiceAction: String, Sendable, Codable, CaseIterable {
  case start
  case stop
  case restart
  case enable
  case disable
  case kickstart

  public var isDisruptive: Bool {
    switch self {
    case .stop, .disable: true
    case .start, .restart, .enable, .kickstart: false
    }
  }
}

/// Household-router safety policy, label validation, and secret redaction.
public enum HostServiceSafety {
  public static let protectedLabels: Set<String> = [
    "com.homelab.vlan",
    "com.homelab.ip-forwarding",
    "com.homelab.pf-rules",
    "com.homelab.dnsmasq",
    "com.homelab.macray",
    "com.homelab.xray",
    "com.homelab.tun2socks",
    "com.homelab.route-pin",
    "com.principalwater.macray.helper",
    "com.principalwater.macray.tailscaled",
    "com.homelab.agent-memory-guard",
  ]

  private static let secretEnvRegex = try? NSRegularExpression(
    pattern: "(?i)(KEY|TOKEN|SECRET|PASS|PWD|AUTH|COOKIE)"
  )

  public static func isValidLabel(_ label: String) -> Bool {
    guard !label.isEmpty, label.utf8.count <= 160 else { return false }
    return label.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil
      && !label.contains("..")
  }

  public static func isProtected(label: String, extraProtected: [String] = []) -> Bool {
    if protectedLabels.contains(label) { return true }
    return extraProtected.contains(label)
  }

  public static func isMutableUserLabel(
    _ label: String,
    allowedPrefixes: [String] = HostServicesConfig.defaultAllowedMutablePrefixes
  ) -> Bool {
    guard isValidLabel(label) else { return false }
    return allowedPrefixes.contains { label.hasPrefix($0) }
  }

  public static func redactEnvironment(_ env: [String: String]) -> [String: String] {
    var out: [String: String] = [:]
    for (k, v) in env {
      if let rx = secretEnvRegex,
        rx.firstMatch(in: k, range: NSRange(k.startIndex..., in: k)) != nil
      {
        out[k] = "[REDACTED]"
      } else {
        out[k] = v
      }
    }
    return out
  }

  public static func validateAction(
    record: HostServiceRecord,
    action: HostServiceAction,
    viaMCP: Bool,
    confirmProtected: Bool,
    extraProtected: [String] = []
  ) throws {
    if record.kind == .launchdSystem || record.controlMode == .readonly {
      throw ArisooError.securityViolation(
        "Service '\(record.label)' is a system LaunchDaemon (read-only in Phase 1)."
      )
    }
    if record.kind == .cron {
      throw ArisooError.securityViolation(
        "Cron entries do not support '\(action.rawValue)' control actions."
      )
    }
    let protected = record.controlMode == .protected
      || isProtected(label: record.label, extraProtected: extraProtected)
    if protected {
      if viaMCP {
        throw ArisooError.securityViolation(
          "Protected household-router service '\(record.label)' cannot be modified via MCP."
        )
      }
      if !confirmProtected {
        throw ArisooError.securityViolation(
          "Protected household-router service '\(record.label)' requires confirm_protected=true."
        )
      }
      if action == .stop || action == .disable {
        throw ArisooError.securityViolation(
          "Action '\(action.rawValue)' is hard-blocked for protected router service '\(record.label)'."
        )
      }
    }
  }
}

public struct HostServiceRecord: Sendable, Codable, Equatable {
  public var id: String
  public var label: String
  public var kind: HostServiceKind
  public var controlMode: HostServiceControlMode
  public var state: String
  public var enabled: Bool
  public var pid: Int?
  public var rssMB: Double?
  public var lastExitCode: Int?
  public var program: String?
  public var arguments: [String]
  public var workingDirectory: String?
  public var schedule: String?
  public var stdoutPath: String?
  public var stderrPath: String?
  public var plistPath: String?
  public var environment: [String: String]
  public var contour: String?
  public var inventoryID: String?
  public var dependsOn: [String]
  public var blastRadius: String?
  public var ports: [Int]
  public var isHomelab: Bool

  public init(
    id: String,
    label: String,
    kind: HostServiceKind,
    controlMode: HostServiceControlMode,
    state: String = "unknown",
    enabled: Bool = true,
    pid: Int? = nil,
    rssMB: Double? = nil,
    lastExitCode: Int? = nil,
    program: String? = nil,
    arguments: [String] = [],
    workingDirectory: String? = nil,
    schedule: String? = nil,
    stdoutPath: String? = nil,
    stderrPath: String? = nil,
    plistPath: String? = nil,
    environment: [String: String] = [:],
    contour: String? = nil,
    inventoryID: String? = nil,
    dependsOn: [String] = [],
    blastRadius: String? = nil,
    ports: [Int] = [],
    isHomelab: Bool = false
  ) {
    self.id = id
    self.label = label
    self.kind = kind
    self.controlMode = controlMode
    self.state = state
    self.enabled = enabled
    self.pid = pid
    self.rssMB = rssMB
    self.lastExitCode = lastExitCode
    self.program = program
    self.arguments = arguments
    self.workingDirectory = workingDirectory
    self.schedule = schedule
    self.stdoutPath = stdoutPath
    self.stderrPath = stderrPath
    self.plistPath = plistPath
    self.environment = HostServiceSafety.redactEnvironment(environment)
    self.contour = contour
    self.inventoryID = inventoryID
    self.dependsOn = dependsOn
    self.blastRadius = blastRadius
    self.ports = ports
    self.isHomelab = isHomelab
  }

  enum CodingKeys: String, CodingKey {
    case id, label, kind, state, enabled, pid, program, arguments, schedule, environment, contour, ports
    case controlMode = "control_mode"
    case rssMB = "rss_mb"
    case lastExitCode = "last_exit_code"
    case workingDirectory = "working_directory"
    case stdoutPath = "stdout_path"
    case stderrPath = "stderr_path"
    case plistPath = "plist_path"
    case inventoryID = "inventory_id"
    case dependsOn = "depends_on"
    case blastRadius = "blast_radius"
    case isHomelab = "is_homelab"
  }
}

public struct HostServiceDetail: Sendable, Codable, Equatable {
  public var service: HostServiceRecord
  public var ports: [HostPortBinding]
  public var maskedPlistXML: String?

  public init(service: HostServiceRecord, ports: [HostPortBinding] = [], maskedPlistXML: String? = nil) {
    self.service = service
    self.ports = ports
    self.maskedPlistXML = maskedPlistXML
  }

  enum CodingKeys: String, CodingKey {
    case service, ports
    case maskedPlistXML = "masked_plist_xml"
  }
}

public struct HostPortBinding: Sendable, Codable, Equatable {
  public var port: Int
  public var proto: String
  public var address: String
  public var processName: String?
  public var pid: Int?
  public var containerName: String?
  public var caddyDomain: String?
  public var serviceID: String?
  public var contour: String?
  public var inventoryID: String?
  public var state: String

  public init(
    port: Int,
    proto: String,
    address: String,
    processName: String? = nil,
    pid: Int? = nil,
    containerName: String? = nil,
    caddyDomain: String? = nil,
    serviceID: String? = nil,
    contour: String? = nil,
    inventoryID: String? = nil,
    state: String
  ) {
    self.port = port
    self.proto = proto
    self.address = address
    self.processName = processName
    self.pid = pid
    self.containerName = containerName
    self.caddyDomain = caddyDomain
    self.serviceID = serviceID
    self.contour = contour
    self.inventoryID = inventoryID
    self.state = state
  }

  enum CodingKeys: String, CodingKey {
    case port, proto, address, pid, contour, state
    case processName = "process_name"
    case containerName = "container_name"
    case caddyDomain = "caddy_domain"
    case serviceID = "service_id"
    case inventoryID = "inventory_id"
  }
}

public struct HostDriftReport: Sendable, Codable, Equatable {
  public var generatedAt: String
  public var unregisteredPorts: [HostPortBinding]
  public var declaredDownPorts: [HostPortBinding]
  public var conflicts: [HostPortBinding]
  public var deadUnits: [HostServiceRecord]

  public init(
    generatedAt: String = ISO8601DateFormatter().string(from: .now),
    unregisteredPorts: [HostPortBinding] = [],
    declaredDownPorts: [HostPortBinding] = [],
    conflicts: [HostPortBinding] = [],
    deadUnits: [HostServiceRecord] = []
  ) {
    self.generatedAt = generatedAt
    self.unregisteredPorts = unregisteredPorts
    self.declaredDownPorts = declaredDownPorts
    self.conflicts = conflicts
    self.deadUnits = deadUnits
  }

  enum CodingKeys: String, CodingKey {
    case conflicts
    case generatedAt = "generated_at"
    case unregisteredPorts = "unregistered_ports"
    case declaredDownPorts = "declared_down_ports"
    case deadUnits = "dead_units"
  }
}

public struct HostServiceLogResult: Sendable, Codable, Equatable {
  public var id: String
  public var stream: String
  public var stdout: String
  public var stderr: String
  public var stdoutPath: String?
  public var stderrPath: String?

  public init(
    id: String,
    stream: String,
    stdout: String = "",
    stderr: String = "",
    stdoutPath: String? = nil,
    stderrPath: String? = nil
  ) {
    self.id = id
    self.stream = stream
    self.stdout = stdout
    self.stderr = stderr
    self.stdoutPath = stdoutPath
    self.stderrPath = stderrPath
  }

  enum CodingKeys: String, CodingKey {
    case id, stream, stdout, stderr
    case stdoutPath = "stdout_path"
    case stderrPath = "stderr_path"
  }
}

public struct HostServiceFilter: Sendable {
  public var kind: String?
  public var contour: String?
  public var state: String?
  public var homelabOnly: Bool
  public var query: String

  public init(
    kind: String? = nil,
    contour: String? = nil,
    state: String? = nil,
    homelabOnly: Bool = false,
    query: String = ""
  ) {
    self.kind = kind
    self.contour = contour
    self.state = state
    self.homelabOnly = homelabOnly
    self.query = query
  }
}

public struct HostServiceAuditRecord: Sendable, Codable, Equatable {
  public var id: String
  public var timestamp: String
  public var serviceID: String
  public var action: String
  public var actor: String
  public var ok: Bool
  public var detail: String

  public init(
    id: String = UUID().uuidString,
    timestamp: String = ISO8601DateFormatter().string(from: .now),
    serviceID: String,
    action: String,
    actor: String,
    ok: Bool,
    detail: String
  ) {
    self.id = id
    self.timestamp = timestamp
    self.serviceID = serviceID
    self.action = action
    self.actor = actor
    self.ok = ok
    self.detail = detail
  }

  enum CodingKeys: String, CodingKey {
    case id, timestamp, action, actor, ok, detail
    case serviceID = "service_id"
  }
}
