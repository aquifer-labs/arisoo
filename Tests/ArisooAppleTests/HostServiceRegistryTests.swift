@testable import ArisooApple
import ArisooCore
import Foundation
import Testing

@Suite("Arisoo v0.5.8 Host Services & Port Registry Tests")
struct HostServiceRegistryTests {
  @Test("netstat -anv parser extracts TCP/UDP IPv4/IPv6/root listeners")
  func netstatParsing() {
    let tcpSample = """
      Active Internet connections (including servers)
      Proto Recv-Q Send-Q  Local Address          Foreign Address        (state)          rxbytes txbytes rhiwat shiwat process:pid state
      tcp4       0      0  127.0.0.1.8080         *.*                    LISTEN                 0       0 131072 131072 arisoo-mlx:30756 00100
      tcp4       0      0  *.6333                 *.*                    LISTEN                 0       0 131072 131072 OrbStack Helper:85802 00100
      tcp46      0      0  *.443                  *.*                    LISTEN                 0       0 131072 131072 caddy:421 00100
      tcp6       0      0  ::1.5433               *.*                    LISTEN                 0       0 131072 131072 postgres:9100 00100
      tcp4       0      0  127.0.0.1.8080         127.0.0.1.51234        ESTABLISHED            0       0 131072 131072 arisoo-mlx:30756 00100
      """
    let tcp = HostPortScanner.parseNetstatTCP(tcpSample)
    #expect(tcp.count == 4)
    #expect(tcp[0].port == 8080 && tcp[0].processName == "arisoo-mlx" && tcp[0].pid == 30756)
    #expect(tcp[1].port == 6333 && tcp[1].address == "*" && tcp[1].pid == 85802)
    #expect(tcp[2].port == 443 && tcp[2].processName == "caddy" && tcp[2].pid == 421)
    #expect(tcp[3].port == 5433 && tcp[3].address == "::1" && tcp[3].proto == "tcp6")

    let udpSample = """
      Proto Recv-Q Send-Q  Local Address          Foreign Address        (state) rxbytes txbytes rhiwat shiwat process:pid
      udp4       0      0  192.168.3.1.53         *.*                              0       0 131072 131072 dnsmasq:512
      udp4       0      0  198.18.128.1.59780     198.18.128.2.443                 0    2400 786896   9216 syspolicyd:97811
      """
    let udp = HostPortScanner.parseNetstatUDP(udpSample)
    #expect(udp.count == 1)
    #expect(udp[0].port == 53 && udp[0].processName == "dnsmasq" && udp[0].pid == 512)
  }

  @Test("launchctl print parser extracts state, pid, exit code, program, and log paths")
  func launchctlParsing() {
    let sample = """
      gui/501/com.homelab.arisoo = {
          state = running
          pid = 81484
          last exit code = 0
          program = /usr/local/bin/arisoo
          stdout path = /Users/principalwater/Library/Logs/arisoo.out.log
          stderr path = /Users/principalwater/Library/Logs/arisoo.err.log
      }
      """
    let parsed = HostServiceRegistry.parseLaunchctlPrint(sample)
    #expect(parsed.state == "running")
    #expect(parsed.pid == 81484)
    #expect(parsed.lastExitCode == 0)
    #expect(parsed.program == "/usr/local/bin/arisoo")
    #expect(parsed.stdoutPath?.hasSuffix("arisoo.out.log") == true)
    #expect(parsed.stderrPath?.hasSuffix("arisoo.err.log") == true)
  }

  @Test("Caddyfile + inventory.yaml + Docker join flags listening, declared_down, unregistered, and conflict")
  func caddyInventoryDockerJoinAndDrift() {
    let caddy = """
      arisoo.home.bifrost-fun.com {
        reverse_proxy 127.0.0.1:8780
      }
      qdrant.home.bifrost-fun.com {
        reverse_proxy http://127.0.0.1:6333
      }
      """
    let caddyMap = HostPortScanner.parseCaddyfile(caddy)
    #expect(caddyMap[8780] == "arisoo.home.bifrost-fun.com")
    #expect(caddyMap[6333] == "qdrant.home.bifrost-fun.com")

    let invYAML = """
      components:
        - id: arisoo
          contour: ai-data
          managed_by: launchd:user/com.homelab.arisoo
          status: ok
          ports: [8780]
        - id: down-svc
          contour: platform
          managed_by: launchd:user/com.homelab.down
          status: stopped
          ports: [9999]
      """
    let inv = HostPortScanner.parseInventoryYAML(invYAML)
    #expect(inv.count == 2)
    #expect(inv[0].id == "arisoo" && inv[0].ports == [8780])

    let containers = HostPortScanner.parseDockerContainers(
      #"{"ID":"abc","Names":"agent_memory_qdrant","Image":"qdrant","State":"running","Status":"Up","Ports":"0.0.0.0:6333-6334->6333-6334/tcp"}"#
    )
    #expect(containers.count == 1)
    #expect(containers[0].hostPorts == [6333, 6334])

    let (ports, drift) = HostPortScanner.buildRegistry(
      tcpListeners: [
        RawNetstatListener(proto: "tcp4", address: "127.0.0.1", port: 8780, processName: "arisoo", pid: 10),
        RawNetstatListener(proto: "tcp4", address: "*", port: 6333, processName: "OrbStack Helper", pid: 20),
        RawNetstatListener(proto: "tcp4", address: "127.0.0.1", port: 4999, processName: "rogue", pid: 30),
        RawNetstatListener(proto: "tcp4", address: "127.0.0.1", port: 7777, processName: "appA", pid: 40),
        RawNetstatListener(proto: "tcp4", address: "*", port: 7777, processName: "appB", pid: 41),
      ],
      udpListeners: [],
      containers: containers,
      caddyMap: caddyMap,
      inventory: inv
    )
    #expect(ports.first { $0.port == 6333 }?.containerName == "agent_memory_qdrant")
    #expect(ports.first { $0.port == 8780 }?.state == "listening")
    #expect(drift.unregisteredPorts.contains { $0.port == 4999 })
    #expect(drift.declaredDownPorts.contains { $0.port == 9999 })
    #expect(drift.conflicts.contains { $0.port == 7777 })
  }

  @Test("Secret env redaction, protected router hard-stop, and label prefix guards")
  func safetyGuardsAndRedaction() {
    let redacted = HostServiceSafety.redactEnvironment([
      "API_KEY": "secret-123",
      "AUTH_TOKEN": "tok",
      "DB_PASSWORD": "pw",
      "SESSION_COOKIE": "c",
      "PATH": "/usr/bin",
    ])
    #expect(redacted["API_KEY"] == "[REDACTED]")
    #expect(redacted["AUTH_TOKEN"] == "[REDACTED]")
    #expect(redacted["DB_PASSWORD"] == "[REDACTED]")
    #expect(redacted["SESSION_COOKIE"] == "[REDACTED]")
    #expect(redacted["PATH"] == "/usr/bin")

    let routerSvc = HostServiceRecord(
      id: "launchd_user:com.homelab.dnsmasq",
      label: "com.homelab.dnsmasq",
      kind: .launchdUser,
      controlMode: .protected
    )
    #expect(throws: ArisooError.self) {
      try HostServiceSafety.validateAction(record: routerSvc, action: .restart, viaMCP: true, confirmProtected: true)
    }
    #expect(throws: ArisooError.self) {
      try HostServiceSafety.validateAction(record: routerSvc, action: .restart, viaMCP: false, confirmProtected: false)
    }
    #expect(throws: ArisooError.self) {
      try HostServiceSafety.validateAction(record: routerSvc, action: .stop, viaMCP: false, confirmProtected: true)
    }
    #expect(throws: ArisooError.self) {
      try HostServiceSafety.validateAction(record: routerSvc, action: .disable, viaMCP: false, confirmProtected: true)
    }

    let sysDaemon = HostServiceRecord(
      id: "launchd_system:com.apple.test",
      label: "com.apple.test",
      kind: .launchdSystem,
      controlMode: .readonly
    )
    #expect(throws: ArisooError.self) {
      try HostServiceSafety.validateAction(record: sysDaemon, action: .restart, viaMCP: false, confirmProtected: true)
    }

    #expect(HostServiceSafety.isMutableUserLabel("com.homelab.custom"))
    #expect(HostServiceSafety.isMutableUserLabel("io.aquiferlabs.helper"))
    #expect(HostServiceSafety.isMutableUserLabel("com.apple.evil") == false)
    #expect(HostServiceSafety.isMutableUserLabel("com.homelab.bad;id") == false)
  }

  @Test("lsof TCP/UDP parser and inventory IP:port/proto extraction")
  func lsofAndInventoryPortParsing() {
    let lsofTCP = """
      COMMAND     PID           USER   FD   TYPE             DEVICE SIZE/OFF NODE NAME
      postgres   3315 principalwater    7u  IPv6 0xf6514989413c8a31      0t0  TCP *:5433 (LISTEN)
      arisoo    24065 principalwater   11u  IPv4 0x76cbb4da87b9859f      0t0  TCP 127.0.0.1:8780 (LISTEN)
      OrbStack  85802 principalwater   51u  IPv4 0xef8e5ce295ed72af      0t0  TCP *:6333 (LISTEN)
      OpenBot     764 principalwater   82u  IPv6 0xe74bf41b03a12cb0      0t0  TCP [::1]:28417 (LISTEN)
      """
    let tcp = HostPortScanner.parseLsofTCP(lsofTCP)
    #expect(tcp.count == 4)
    #expect(tcp[0].port == 5433 && tcp[0].address == "*" && tcp[0].pid == 3315)
    #expect(tcp[1].port == 8780 && tcp[1].address == "127.0.0.1" && tcp[1].processName == "arisoo")
    #expect(tcp[2].port == 6333 && tcp[2].processName == "OrbStack")
    #expect(tcp[3].port == 28417 && tcp[3].address == "::1" && tcp[3].proto == "tcp6")

    let lsofUDP = """
      COMMAND   PID           USER   FD   TYPE DEVICE SIZE/OFF NODE NAME
      adb       470 principalwater    9u  IPv4 0x1234      0t0  UDP *:5353
      mDNSResp  250 principalwater   10u  IPv4 0x5678      0t0  UDP 192.168.1.2:50000->192.168.1.1:53
      """
    let udp = HostPortScanner.parseLsofUDP(lsofUDP)
    #expect(udp.count == 1)
    #expect(udp[0].port == 5353 && udp[0].proto == "udp4")

    #expect(HostPortScanner.parseInventoryPort("53/tcp") == 53)
    #expect(HostPortScanner.parseInventoryPort("\"127.0.0.1:18092/tcp\"") == 18092)
    #expect(HostPortScanner.parseInventoryPort("\"arisoo.home.bifrost-fun.com:443\"") == 443)
    #expect(HostPortScanner.parseInventoryPort("\"*:5433 (pg_hba restricted)\"") == 5433)
    #expect(HostPortScanner.parseInventoryPort("\"0.0.0.0:3000\"") == 3000)

    let parenInv = HostPortScanner.parseInventoryYAML("""
      components:
        - id: ai-dwh-postgres
          contour: ai-data
          managed_by: launchd:user/com.homelab.dwh-postgres
          status: ok
          ports: ["*:5433 (pg_hba restricted to 127.0.0.1/32, ::1/128, 192.168.3.0/24, 100.64.0.0/10)"]
      """)
    #expect(parenInv.count == 1 && parenInv[0].ports == [5433])
  }

  @Test("MCP RBAC separates read-only host tools from admin mutation tools")
  func mcpRBACGating() {
    #expect(MCPAccessProfile.opsReadOnlyTools.contains("arisoo_host_services"))
    #expect(MCPAccessProfile.opsReadOnlyTools.contains("arisoo_host_service_inspect"))
    #expect(MCPAccessProfile.opsReadOnlyTools.contains("arisoo_host_service_logs"))
    #expect(MCPAccessProfile.opsReadOnlyTools.contains("arisoo_host_ports"))
    #expect(!MCPAccessProfile.opsReadOnlyTools.contains("arisoo_host_service_control"))
    #expect(!MCPAccessProfile.opsReadOnlyTools.contains("arisoo_host_service_upsert"))
    #expect(MCPAccessProfile.adminOnlyTools.contains("arisoo_host_service_control"))
    #expect(MCPAccessProfile.adminOnlyTools.contains("arisoo_host_service_upsert"))
  }
}
