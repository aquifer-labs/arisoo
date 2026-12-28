import ArisooCore
import Darwin
import Foundation
import os

/// Parsed entry from `~/Documents/homelab/core/inventory.yaml`.
public struct InventoryComponent: Sendable, Equatable {
  public var id: String
  public var contour: String?
  public var managedBy: String?
  public var status: String?
  public var dependsOn: [String]
  public var blastRadius: String?
  public var ports: [Int]

  public init(
    id: String,
    contour: String? = nil,
    managedBy: String? = nil,
    status: String? = nil,
    dependsOn: [String] = [],
    blastRadius: String? = nil,
    ports: [Int] = []
  ) {
    self.id = id
    self.contour = contour
    self.managedBy = managedBy
    self.status = status
    self.dependsOn = dependsOn
    self.blastRadius = blastRadius
    self.ports = ports
  }
}

/// Parsed container summary from `docker ps -a --format json`.
public struct DockerContainerInfo: Sendable, Equatable {
  public var id: String
  public var name: String
  public var image: String
  public var state: String
  public var status: String
  public var hostPorts: [Int]

  public init(
    id: String,
    name: String,
    image: String,
    state: String,
    status: String,
    hostPorts: [Int] = []
  ) {
    self.id = id
    self.name = name
    self.image = image
    self.state = state
    self.status = status
    self.hostPorts = hostPorts
  }
}

/// Raw listener parsed from `netstat -anv` (sees root listeners without sudo).
public struct RawNetstatListener: Sendable, Equatable {
  public var proto: String
  public var address: String
  public var port: Int
  public var processName: String?
  public var pid: Int?
}

/// Scans macOS TCP/UDP listeners via `netstat -anv` and joins Caddy, Docker, and Inventory.
public enum HostPortScanner {
  public static func parseNetstatTCP(_ output: String) -> [RawNetstatListener] {
    parseNetstat(output, udp: false)
  }

  public static func parseNetstatUDP(_ output: String) -> [RawNetstatListener] {
    parseNetstat(output, udp: true)
  }

  private static func parseNetstat(_ output: String, udp: Bool) -> [RawNetstatListener] {
    var out: [RawNetstatListener] = []
    for rawLine in output.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      guard line.hasPrefix(udp ? "udp" : "tcp") else { continue }
      let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
      guard parts.count >= 10 else { continue }
      let proto = parts[0]
      let local = parts[3]
      let foreign = parts[4]
      if udp {
        guard foreign == "*.*" else { continue }
      } else {
        guard parts[5] == "LISTEN" else { continue }
      }
      guard let (addr, port) = splitHostPort(local) else { continue }
      let procIdx = parts.firstIndex { $0.contains(":") && !$0.hasPrefix("0x") && !$0.hasPrefix("fe80:") && $0 != "::1" && Int($0.split(separator: ":").last ?? "") != nil }
      let rawProcToken: String? = {
        guard let idx = procIdx else {
          return udp ? (parts.count > 9 ? parts[9] : nil) : (parts.count > 10 ? parts[10] : nil)
        }
        let tok = parts[idx]
        if idx > 0 && parts[idx - 1] == "OrbStack" && tok.hasPrefix("Helper:") {
          return "OrbStack \(tok)"
        }
        return tok
      }()
      let (procName, pid) = parseProcessPID(rawProcToken)
      out.append(RawNetstatListener(
        proto: proto,
        address: addr,
        port: port,
        processName: procName,
        pid: pid
      ))
    }
    return out
  }

  /// Splits `127.0.0.1.8080`, `*.6333`, or `::1.53` into `(address, port)`.
  static func splitHostPort(_ token: String) -> (String, Int)? {
    guard let dot = token.lastIndex(of: ".") else { return nil }
    let portStr = String(token[token.index(after: dot)...])
    guard let port = Int(portStr), (1...65_535).contains(port) else { return nil }
    let addr = String(token[..<dot])
    return (addr, port)
  }

  static func parseProcessPID(_ token: String?) -> (String?, Int?) {
    guard let token, let colon = token.lastIndex(of: ":") else { return (token, nil) }
    let pidStr = String(token[token.index(after: colon)...])
    guard let pid = Int(pidStr) else { return (token, nil) }
    let name = String(token[..<colon])
    return (name.isEmpty ? nil : name, pid)
  }

  /// Parses Caddyfile domain blocks mapping upstream port -> primary domain name.
  public static func parseCaddyfile(_ text: String) -> [Int: String] {
    var map: [Int: String] = [:]
    var currentDomains: [String] = []
    var braceDepth = 0
    for rawLine in text.split(whereSeparator: \.isNewline) {
      let stripped = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
        .trimmingCharacters(in: .whitespaces)
      guard !stripped.isEmpty else { continue }
      if braceDepth == 0 && stripped.hasSuffix("{") {
        let header = String(stripped.dropLast()).trimmingCharacters(in: .whitespaces)
        if !header.isEmpty && !header.hasPrefix("(") {
          currentDomains = header
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        }
        braceDepth += 1
        continue
      }
      braceDepth += stripped.filter { $0 == "{" }.count
      braceDepth = max(0, braceDepth - stripped.filter { $0 == "}" }.count)
      if stripped.hasPrefix("reverse_proxy"), let domain = currentDomains.first {
        if let port = extractPortFromReverseProxy(stripped) {
          map[port] = map[port] ?? domain
        }
      }
      if braceDepth == 0 {
        currentDomains = []
      }
    }
    return map
  }

  private static func extractPortFromReverseProxy(_ line: String) -> Int? {
    let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
    for token in tokens.dropFirst() {
      if token.hasPrefix("{") || token.hasPrefix("-") { continue }
      let cleaned = token.replacingOccurrences(of: "http://", with: "")
        .replacingOccurrences(of: "https://", with: "")
      guard let colon = cleaned.lastIndex(of: ":") else { continue }
      let portStr = cleaned[cleaned.index(after: colon)...]
        .prefix { $0.isNumber }
      if let port = Int(portStr), (1...65_535).contains(port) {
        return port
      }
    }
    return nil
  }

  /// Minimal zero-dependency parser for `core/inventory.yaml` `components:` entries.
  public static func parseInventoryYAML(_ text: String) -> [InventoryComponent] {
    var components: [InventoryComponent] = []
    var inComponents = false
    var current: InventoryComponent?
    var inDependsList = false
    var inPortsList = false

    func flush() {
      if let c = current { components.append(c) }
      current = nil
      inDependsList = false
      inPortsList = false
    }

    for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let line = String(rawLine)
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
      let indent = line.prefix { $0 == " " }.count

      if indent == 0 {
        if trimmed == "components:" {
          inComponents = true
        } else if inComponents {
          flush()
          inComponents = false
        }
        continue
      }
      guard inComponents else { continue }

      if indent == 2, trimmed.hasPrefix("- id:") {
        flush()
        let val = stripYAMLValue(String(trimmed.dropFirst(5)))
        current = InventoryComponent(id: val)
        continue
      }
      if indent == 2, trimmed.hasPrefix("- ") {
        continue
      }
      guard var comp = current else { continue }

      if indent >= 6, trimmed.hasPrefix("- ") {
        let item = stripYAMLValue(String(trimmed.dropFirst(2)))
        if inDependsList, !item.isEmpty { comp.dependsOn.append(item) }
        if inPortsList, let p = parseInventoryPort(item) { comp.ports.append(p) }
        current = comp
        continue
      }

      inDependsList = false
      inPortsList = false
      guard let colon = trimmed.firstIndex(of: ":") else { continue }
      let key = trimmed[..<colon].trimmingCharacters(in: .whitespaces)
      let rawVal = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)

      switch key {
      case "contour": comp.contour = stripYAMLValue(rawVal)
      case "managed_by": comp.managedBy = stripYAMLValue(rawVal)
      case "status": comp.status = stripYAMLValue(rawVal)
      case "blast_radius": comp.blastRadius = stripYAMLValue(rawVal)
      case "depends_on":
        if rawVal.isEmpty {
          inDependsList = true
        } else {
          comp.dependsOn = parseInlineYAMLList(rawVal)
        }
      case "ports":
        if rawVal.isEmpty {
          inPortsList = true
        } else {
          comp.ports = parseInlineYAMLList(rawVal).compactMap(parseInventoryPort)
        }
      default:
        break
      }
      current = comp
    }
    flush()
    return components
  }

  static func parseInventoryPort(_ raw: String) -> Int? {
    var token = stripYAMLValue(raw)
    if let paren = token.firstIndex(of: "(") {
      token = String(token[..<paren]).trimmingCharacters(in: .whitespaces)
    }
    if let slash = token.firstIndex(of: "/") {
      token = String(token[..<slash]).trimmingCharacters(in: .whitespaces)
    }
    if let colon = token.lastIndex(of: ":") {
      token = String(token[token.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
    }
    let digits = token.prefix { $0.isNumber }
    guard let port = Int(digits), (1...65_535).contains(port) else { return nil }
    return port
  }

  /// Parses `lsof -nP -iTCP -sTCP:LISTEN` output into listeners (works inside launchd on macOS 27.2).
  public static func parseLsofTCP(_ output: String) -> [RawNetstatListener] {
    parseLsof(output, udp: false)
  }

  /// Parses `lsof -nP -iUDP` output, keeping only unbound/listening sockets (`->` excluded).
  public static func parseLsofUDP(_ output: String) -> [RawNetstatListener] {
    parseLsof(output, udp: true)
  }

  private static func parseLsof(_ output: String, udp: Bool) -> [RawNetstatListener] {
    var out: [RawNetstatListener] = []
    var seen = Set<String>()
    for rawLine in output.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      guard !line.isEmpty, !line.hasPrefix("COMMAND") else { continue }
      let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
      guard parts.count >= 9, let pid = Int(parts[1]) else { continue }
      let protoNode = parts[7].uppercased()
      if udp {
        guard protoNode == "UDP" else { continue }
      } else {
        guard protoNode == "TCP" else { continue }
      }
      let nameIdx = 8
      let endpoint = parts[nameIdx]
      if udp {
        if endpoint.contains("->") || endpoint == "*:*" { continue }
      } else {
        guard parts.count > nameIdx + 1 && parts[nameIdx + 1] == "(LISTEN)" else { continue }
      }
      guard let (addr, port) = splitLsofHostPort(endpoint) else { continue }
      let isV6 = addr.contains(":")
      let proto = udp ? (isV6 ? "udp6" : "udp4") : (isV6 ? "tcp6" : "tcp4")
      let dedupeKey = "\(proto)|\(addr)|\(port)|\(pid)"
      guard seen.insert(dedupeKey).inserted else { continue }
      let rawCmd = parts[0].replacingOccurrences(of: "\\x20", with: " ")
      out.append(RawNetstatListener(
        proto: proto,
        address: addr,
        port: port,
        processName: rawCmd.isEmpty ? nil : rawCmd,
        pid: pid
      ))
    }
    return out
  }

  /// Splits `127.0.0.1:8080`, `[::1]:5433`, or `*:6333` into `(address, port)`.
  static func splitLsofHostPort(_ token: String) -> (String, Int)? {
    guard let colon = token.lastIndex(of: ":") else { return nil }
    let portStr = String(token[token.index(after: colon)...])
    guard let port = Int(portStr), (1...65_535).contains(port) else { return nil }
    var addr = String(token[..<colon])
    if addr.hasPrefix("[") && addr.hasSuffix("]"), addr.count >= 2 {
      addr = String(addr.dropFirst().dropLast())
    }
    return (addr.isEmpty ? "*" : addr, port)
  }

  private static func stripYAMLValue(_ raw: String) -> String {
    var v = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
      .trimmingCharacters(in: .whitespaces)
    if (v.hasPrefix("\"") && v.hasSuffix("\"")) || (v.hasPrefix("'") && v.hasSuffix("'")), v.count >= 2 {
      v = String(v.dropFirst().dropLast())
    }
    return v
  }

  private static func parseInlineYAMLList(_ raw: String) -> [String] {
    var s = raw.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("[") && s.hasSuffix("]") {
      s = String(s.dropFirst().dropLast())
    }
    var parts: [String] = []
    var current = ""
    var parenDepth = 0
    var inQuote: Character?
    for ch in s {
      if let q = inQuote {
        current.append(ch)
        if ch == q { inQuote = nil }
      } else if ch == "\"" || ch == "'" {
        inQuote = ch
        current.append(ch)
      } else if ch == "(" {
        parenDepth += 1
        current.append(ch)
      } else if ch == ")" {
        parenDepth = max(0, parenDepth - 1)
        current.append(ch)
      } else if ch == "," && parenDepth == 0 {
        let item = stripYAMLValue(current)
        if !item.isEmpty { parts.append(item) }
        current = ""
      } else {
        current.append(ch)
      }
    }
    let tail = stripYAMLValue(current)
    if !tail.isEmpty { parts.append(tail) }
    return parts
  }

  public static func parseDockerContainers(_ output: String) -> [DockerContainerInfo] {
    var out: [DockerContainerInfo] = []
    for rawLine in output.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      guard line.hasPrefix("{"), let data = line.data(using: .utf8),
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
      else { continue }
      let id = (obj["ID"] as? String) ?? ""
      let name = ((obj["Names"] as? String) ?? id).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      let image = (obj["Image"] as? String) ?? ""
      let state = (obj["State"] as? String) ?? "unknown"
      let status = (obj["Status"] as? String) ?? state
      let portsStr = (obj["Ports"] as? String) ?? ""
      out.append(DockerContainerInfo(
        id: id,
        name: name,
        image: image,
        state: state,
        status: status,
        hostPorts: parseDockerHostPorts(portsStr)
      ))
    }
    return out
  }

  static func parseDockerHostPorts(_ portsStr: String) -> [Int] {
    var ports = Set<Int>()
    for segment in portsStr.split(separator: ",") {
      guard let arrow = segment.range(of: "->") else { continue }
      let left = segment[..<arrow.lowerBound]
      guard let colon = left.lastIndex(of: ":") else { continue }
      let hostPart = left[left.index(after: colon)...].trimmingCharacters(in: .whitespaces)
      if let rangeDash = hostPart.firstIndex(of: "-") {
        if let start = Int(hostPart[..<rangeDash]),
          let end = Int(hostPart[hostPart.index(after: rangeDash)...]),
          start <= end, end - start < 64
        {
          for p in start...end { ports.insert(p) }
        }
      } else if let p = Int(hostPart) {
        ports.insert(p)
      }
    }
    return ports.sorted()
  }

  /// Joins raw TCP/UDP listeners with Docker containers, Caddyfile, and Inventory YAML.
  public static func buildRegistry(
    tcpListeners: [RawNetstatListener],
    udpListeners: [RawNetstatListener],
    containers: [DockerContainerInfo],
    caddyMap: [Int: String],
    inventory: [InventoryComponent]
  ) -> (ports: [HostPortBinding], drift: HostDriftReport) {
    var containerByPort: [Int: DockerContainerInfo] = [:]
    for c in containers where c.state.lowercased() == "running" {
      for p in c.hostPorts { containerByPort[p] = c }
    }
    var invByPort: [Int: InventoryComponent] = [:]
    for comp in inventory {
      for p in comp.ports where invByPort[p] == nil { invByPort[p] = comp }
    }

    var seenByProtoPort: [String: Int] = [:]
    let allRaw = tcpListeners + udpListeners
    for l in allRaw {
      let key = "\(l.proto.prefix(3)):\(l.port)"
      seenByProtoPort[key, default: 0] += 1
    }

    var bindings: [HostPortBinding] = []
    var activePorts = Set<Int>()
    for l in allRaw {
      activePorts.insert(l.port)
      let isOrbStack = (l.processName ?? "").localizedCaseInsensitiveContains("OrbStack")
      let container = isOrbStack ? containerByPort[l.port] : nil
      let domain = caddyMap[l.port]
      let inv = invByPort[l.port]
      let protoKey = "\(l.proto.prefix(3)):\(l.port)"
      let isTCP = l.proto.hasPrefix("tcp")
      let hasDistinctConflict = isTCP
        && (seenByProtoPort[protoKey] ?? 0) > 1
        && Set(allRaw.filter { $0.port == l.port && $0.proto.prefix(3) == "tcp" }.compactMap(\.pid)).count > 1
      let state: String
      if hasDistinctConflict {
        state = "conflict"
      } else if inv != nil || container != nil || domain != nil {
        state = "listening"
      } else {
        state = "unregistered"
      }
      bindings.append(HostPortBinding(
        port: l.port,
        proto: String(l.proto.prefix(3)),
        address: l.address,
        processName: container?.name ?? l.processName,
        pid: l.pid,
        containerName: container?.name,
        caddyDomain: domain,
        serviceID: container.map { "container:\($0.name)" } ?? inv?.managedBy,
        contour: inv?.contour,
        inventoryID: inv?.id,
        state: state
      ))
    }

    var declaredDown: [HostPortBinding] = []
    var seenDown = Set<String>()
    for comp in inventory {
      for p in comp.ports where !activePorts.contains(p) {
        let downKey = "\(comp.id):\(p)"
        guard seenDown.insert(downKey).inserted else { continue }
        let down = HostPortBinding(
          port: p,
          proto: "tcp",
          address: "-",
          caddyDomain: caddyMap[p],
          serviceID: comp.managedBy,
          contour: comp.contour,
          inventoryID: comp.id,
          state: "declared_down"
        )
        declaredDown.append(down)
        bindings.append(down)
      }
    }

    bindings.sort { ($0.port, $0.proto, $0.address) < ($1.port, $1.proto, $1.address) }
    let unregistered = bindings.filter { $0.state == "unregistered" }
    let conflicts = bindings.filter { $0.state == "conflict" }
    let drift = HostDriftReport(
      unregisteredPorts: unregistered,
      declaredDownPorts: declaredDown,
      conflicts: conflicts
    )
    return (bindings, drift)
  }

  public static let dockerBinaryCandidates: [String] = [
    "/Applications/OrbStack.app/Contents/MacOS/xbin/docker",
    "/Applications/Docker.app/Contents/Resources/bin/docker",
    "/usr/local/bin/docker",
    "/opt/homebrew/bin/docker",
  ]

  private static func procName(pid: Int) -> String? {
    var buf = [CChar](repeating: 0, count: 256)
    let n = proc_name(Int32(pid), &buf, UInt32(buf.count))
    guard n > 0 else { return nil }
    let s = String(decoding: buf.prefix(while: { $0 != 0 }).map(UInt8.init(bitPattern:)), as: UTF8.self)
    return s.isEmpty ? nil : s
  }

  /// Fast non-blocking localhost TCP connect probe for root-owned inventory ports invisible to unprivileged `lsof`.
  static func isLocalTCPReachable(port: Int, timeoutMs: Int32 = 120) -> Bool {
    guard (1...65_535).contains(port) else { return false }
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return false }
    defer { close(fd) }
    let flags = fcntl(fd, F_GETFL, 0)
    _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = UInt16(port).bigEndian
    addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
    let rc = withUnsafePointer(to: &addr) { ptr in
      ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    if rc == 0 { return true }
    guard errno == EINPROGRESS else { return false }
    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
    guard poll(&pfd, 1, timeoutMs) > 0, (pfd.revents & Int16(POLLOUT)) != 0 else { return false }
    var soErr: Int32 = 0
    var soLen = socklen_t(MemoryLayout<Int32>.size)
    guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &soLen) == 0 else { return false }
    return soErr == 0
  }

  public static func scanLive(config: HostServicesConfig) -> (ports: [HostPortBinding], drift: HostDriftReport) {
    let lsofTCPOut = HostShell.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN"], timeout: 5)
    let lsofUDPOut = HostShell.run("/usr/sbin/lsof", ["-nP", "-iUDP"], timeout: 5)
    var tcpListeners = parseLsofTCP(lsofTCPOut)
    var udpListeners = parseLsofUDP(lsofUDPOut)

    // Enrich truncated lsof COMMAND names (9-char cap) with full proc_name for user-owned PIDs.
    for i in tcpListeners.indices {
      if let pid = tcpListeners[i].pid, let full = procName(pid: pid) {
        tcpListeners[i].processName = full
      }
    }
    for i in udpListeners.indices {
      if let pid = udpListeners[i].pid, let full = procName(pid: pid) {
        udpListeners[i].processName = full
      }
    }

    // If invoked in an environment where macOS permits netstat inet PCBs (e.g., native terminal),
    // merge root listeners not visible to unprivileged lsof.
    let netstatOut = HostShell.run("/usr/sbin/netstat", ["-anv"], timeout: 5)
    let nsTCP = parseNetstatTCP(netstatOut)
    let nsUDP = parseNetstatUDP(netstatOut)
    if !nsTCP.isEmpty {
      let seenTCP = Set(tcpListeners.map { "\($0.port)|\($0.address)" })
      for item in nsTCP where !seenTCP.contains("\(item.port)|\(item.address)") {
        tcpListeners.append(item)
      }
    }
    if !nsUDP.isEmpty {
      let seenUDP = Set(udpListeners.map { "\($0.port)|\($0.address)" })
      for item in nsUDP where !seenUDP.contains("\(item.port)|\(item.address)") {
        udpListeners.append(item)
      }
    }

    let dockerOut = HostShell.runOptional(
      candidates: dockerBinaryCandidates,
      args: ["ps", "-a", "--format", "{{json .}}"],
      timeout: 5
    ) ?? ""
    let caddyText = (try? String(contentsOfFile: expandPath(config.caddyfilePath), encoding: .utf8)) ?? ""
    let invText = (try? String(contentsOfFile: expandPath(config.inventoryPath), encoding: .utf8)) ?? ""
    let inventory = parseInventoryYAML(invText)

    // Probe declared inventory TCP ports absent from unprivileged lsof (e.g., root Caddy :80/:443, dnsmasq :53).
    var seenPorts = Set(tcpListeners.map(\.port))
    seenPorts.formUnion(udpListeners.map(\.port))
    var probedPorts = Set<Int>()
    for comp in inventory {
      for p in comp.ports where !seenPorts.contains(p) && !probedPorts.contains(p) {
        probedPorts.insert(p)
        if isLocalTCPReachable(port: p) {
          tcpListeners.append(RawNetstatListener(
            proto: "tcp4",
            address: "127.0.0.1",
            port: p,
            processName: "\(comp.id) (root)",
            pid: nil
          ))
          seenPorts.insert(p)
        }
      }
    }

    return buildRegistry(
      tcpListeners: tcpListeners,
      udpListeners: udpListeners,
      containers: parseDockerContainers(dockerOut),
      caddyMap: parseCaddyfile(caddyText),
      inventory: inventory
    )
  }

  static func expandPath(_ path: String) -> String {
    path.hasPrefix("~/") ? (path as NSString).expandingTildeInPath : path
  }
}

/// Safe array-arg process runner (never invokes `sh -c`; drains pipes concurrently to prevent 64KB deadlock).
enum HostShell {
  static func run(_ executable: String, _ args: [String], timeout: TimeInterval = 8) -> String {
    guard FileManager.default.isExecutableFile(atPath: executable) else { return "" }
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: executable)
    proc.arguments = args
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardOutput = outPipe
    proc.standardError = errPipe
    do {
      try proc.run()
    } catch {
      return ""
    }
    let outBox = OSAllocatedUnfairLock<Data>(initialState: Data())
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global(qos: .utility).async {
      let data = outPipe.fileHandleForReading.readDataToEndOfFile()
      outBox.withLock { $0 = data }
      group.leave()
    }
    group.enter()
    DispatchQueue.global(qos: .utility).async {
      _ = errPipe.fileHandleForReading.readDataToEndOfFile()
      group.leave()
    }
    let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
    timer.schedule(deadline: .now() + timeout)
    timer.setEventHandler {
      if proc.isRunning { proc.terminate() }
    }
    timer.resume()
    proc.waitUntilExit()
    timer.cancel()
    _ = group.wait(timeout: .now() + 2)
    return outBox.withLock { String(decoding: $0, as: UTF8.self) }
  }

  static func runChecked(_ executable: String, _ args: [String], timeout: TimeInterval = 15) throws -> String {
    guard FileManager.default.isExecutableFile(atPath: executable) else {
      throw ArisooError.notFound("Executable not found: \(executable)")
    }
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: executable)
    proc.arguments = args
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardOutput = outPipe
    proc.standardError = errPipe
    try proc.run()
    let outBox = OSAllocatedUnfairLock<Data>(initialState: Data())
    let errBox = OSAllocatedUnfairLock<Data>(initialState: Data())
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global(qos: .utility).async {
      let data = outPipe.fileHandleForReading.readDataToEndOfFile()
      outBox.withLock { $0 = data }
      group.leave()
    }
    group.enter()
    DispatchQueue.global(qos: .utility).async {
      let data = errPipe.fileHandleForReading.readDataToEndOfFile()
      errBox.withLock { $0 = data }
      group.leave()
    }
    let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
    timer.schedule(deadline: .now() + timeout)
    timer.setEventHandler {
      if proc.isRunning { proc.terminate() }
    }
    timer.resume()
    proc.waitUntilExit()
    timer.cancel()
    _ = group.wait(timeout: .now() + 2)
    let out = outBox.withLock { String(decoding: $0, as: UTF8.self) }
    let err = errBox.withLock { String(decoding: $0, as: UTF8.self) }
    guard proc.terminationStatus == 0 else {
      let msg = err.trimmingCharacters(in: .whitespacesAndNewlines)
      throw ArisooError.executionFailed(msg.isEmpty ? "Exited with status \(proc.terminationStatus)" : msg)
    }
    return out
  }

  static func runOptional(candidates: [String], args: [String], timeout: TimeInterval = 5) -> String? {
    guard let exe = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
      return nil
    }
    return run(exe, args, timeout: timeout)
  }
}
