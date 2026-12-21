import Foundation

/// Supported deployment runtimes for Arisoo.
public enum DeployRuntime: String, Sendable, Codable, CaseIterable {
  case native
  case appleContainer = "apple-container"
  case docker
  case orbstack

  public var isRecommendedPrimary: Bool {
    self == .native
  }

  public var summary: String {
    switch self {
    case .native:
      "Recommended bare-metal macOS launchd daemon (lowest RAM, direct disk & Keychain access)"
    case .appleContainer:
      "Apple Silicon lightweight VM containers (recommended for stateless/isolated OCI services)"
    case .docker:
      "Standard Docker Compose deployment (multi-container PGDATA, Linux, CI)"
    case .orbstack:
      "OrbStack-managed Docker Compose deployment (shared VM ballooning on macOS)"
    }
  }
}

/// Generated deployment manifest bundle.
public struct DeployArtifact: Sendable, Equatable {
  public let fileName: String
  public let content: String
  public let executable: Bool

  public init(fileName: String, content: String, executable: Bool = false) {
    self.fileName = fileName
    self.content = content
    self.executable = executable
  }
}

/// Detected local runtime availability and known caveats.
public struct RuntimeStatus: Sendable, Equatable {
  public let runtime: DeployRuntime
  public let available: Bool
  public let version: String?
  public let notes: [String]

  public init(runtime: DeployRuntime, available: Bool, version: String?, notes: [String]) {
    self.runtime = runtime
    self.available = available
    self.version = version
    self.notes = notes
  }
}

/// Generates ready-to-use deployment files for native macOS, Apple container, and Docker/OrbStack.
public enum DeployGenerator {
  public static func generate(
    runtime: DeployRuntime,
    config: ArisooConfig,
    configPath: String,
    binaryPath: String = "/usr/local/bin/arisoo",
    memoryLimit: String = "1g",
    cpus: Int = 2
  ) -> [DeployArtifact] {
    let safeName = sanitizeLabel(config.projectName)
    let dataDir = config.resolvedPath(config.lake.dataPath)
    let configDir = URL(fileURLWithPath: configPath).standardizedFileURL
      .deletingLastPathComponent().path
    switch runtime {
    case .native:
      let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>Label</key>
          <string>com.arisoo.\(safeName)</string>
          <key>ProgramArguments</key>
          <array>
            <string>\(binaryPath)</string>
            <string>daemon</string>
            <string>--config</string>
            <string>\(configPath)</string>
          </array>
          <key>WorkingDirectory</key>
          <string>\(configDir)</string>
          <key>RunAtLoad</key>
          <true/>
          <key>KeepAlive</key>
          <true/>
          <key>StandardOutPath</key>
          <string>/tmp/arisoo-\(safeName).out.log</string>
          <key>StandardErrorPath</key>
          <string>/tmp/arisoo-\(safeName).err.log</string>
        </dict>
        </plist>
        """
      return [DeployArtifact(fileName: "com.arisoo.\(safeName).plist", content: plist + "\n")]

    case .appleContainer:
      let containerfile = """
        FROM swift:6.2-slim AS builder
        WORKDIR /src
        COPY . .
        RUN apt-get update && apt-get install -y --no-install-recommends \
            curl unzip libsqlite3-dev ca-certificates && rm -rf /var/lib/apt/lists/*
        RUN swift build -c release --product arisoo

        FROM debian:bookworm-slim
        RUN apt-get update && apt-get install -y --no-install-recommends \
            libsqlite3-0 ca-certificates && rm -rf /var/lib/apt/lists/*
        COPY --from=builder /src/.build/release/arisoo /usr/local/bin/arisoo
        EXPOSE \(config.webPort) \(config.mcpPort)
        ENTRYPOINT ["/usr/local/bin/arisoo"]
        CMD ["daemon", "--config", "/config/arisoo.toml"]
        """
      let script = """
        #!/bin/sh
        set -eu
        IMAGE="arisoo-\(safeName):local"
        container build -t "$IMAGE" -f Containerfile .
        # Apple container 1.8.0 notes: no --restart policy or virtio-balloon yet;
        # keep stateful PostgreSQL PGDATA on Docker/OrbStack or native host mounts.
        container run -d \\
          --name "arisoo-\(safeName)" \\
          --cpus \(max(1, cpus)) \\
          --memory \(memoryLimit) \\
          --publish 127.0.0.1:\(config.webPort):\(config.webPort) \\
          --volume "\(configDir):/config:ro" \\
          --volume "\(dataDir):\(dataDir)" \\
          "$IMAGE"
        """
      return [
        DeployArtifact(fileName: "Containerfile", content: containerfile + "\n"),
        DeployArtifact(
          fileName: "deploy-apple-container.sh",
          content: script + "\n",
          executable: true
        ),
      ]

    case .docker, .orbstack:
      let dockerfile = """
        FROM swift:6.2-slim AS builder
        WORKDIR /src
        COPY . .
        RUN apt-get update && apt-get install -y --no-install-recommends \
            libsqlite3-dev ca-certificates && rm -rf /var/lib/apt/lists/*
        RUN swift build -c release --product arisoo

        FROM debian:bookworm-slim
        RUN apt-get update && apt-get install -y --no-install-recommends \
            libsqlite3-0 ca-certificates curl && rm -rf /var/lib/apt/lists/*
        COPY --from=builder /src/.build/release/arisoo /usr/local/bin/arisoo
        EXPOSE \(config.webPort) \(config.mcpPort)
        ENTRYPOINT ["/usr/local/bin/arisoo"]
        CMD ["daemon", "--config", "/config/arisoo.toml"]
        """
      let compose = """
        services:
          arisoo:
            build:
              context: .
              dockerfile: Dockerfile
            container_name: arisoo-\(safeName)
            restart: unless-stopped
            cpus: \(max(1, cpus))
            mem_limit: \(memoryLimit)
            ports:
              - "127.0.0.1:\(config.webPort):\(config.webPort)"
            volumes:
              - "\(configDir):/config:ro"
              - "\(dataDir):\(dataDir)"
            healthcheck:
              test: ["CMD", "curl", "-fsS", "http://127.0.0.1:\(config.webPort)/api/health"]
              interval: 30s
              timeout: 5s
              retries: 3
        """
      return [
        DeployArtifact(fileName: "Dockerfile", content: dockerfile + "\n"),
        DeployArtifact(fileName: "docker-compose.yml", content: compose + "\n"),
      ]
    }
  }

  /// Probes the local host for available deployment runtimes.
  public static func detectRuntimes() -> [RuntimeStatus] {
    var results: [RuntimeStatus] = []
    #if os(macOS)
      results.append(
        RuntimeStatus(
          runtime: .native,
          available: true,
          version: ProcessInfo.processInfo.operatingSystemVersionString,
          notes: ["Recommended on-premise macOS deployment (~15-30 MiB idle RAM, native Keychain)."]
        )
      )
    #else
      results.append(
        RuntimeStatus(
          runtime: .native,
          available: true,
          version: nil,
          notes: ["Native host execution available."]
        )
      )
    #endif

    let containerVer = probeCommand("/opt/homebrew/bin/container", args: ["--version"])
      ?? probeCommand("/usr/local/bin/container", args: ["--version"])
    results.append(
      RuntimeStatus(
        runtime: .appleContainer,
        available: containerVer != nil,
        version: containerVer,
        notes: [
          "Upstream 1.8.0 lacks virtio-balloon memory reclamation (apple/container#1698, #1867).",
          "No --restart/boot autostart yet (#286, #2142) and external APFS PGDATA chown caveats (#1830).",
          "Best suited for stateless/isolated OCI services until ballooning lands.",
        ]
      )
    )

    let dockerVer = probeCommand("/usr/local/bin/docker", args: ["--version"])
      ?? probeCommand("/opt/homebrew/bin/docker", args: ["--version"])
    results.append(
      RuntimeStatus(
        runtime: .docker,
        available: dockerVer != nil,
        version: dockerVer,
        notes: ["Supports restart: unless-stopped, PGDATA bind mounts, and Compose healthchecks."]
      )
    )

    let orbPath = (NSHomeDirectory() as NSString).appendingPathComponent(".orbstack/run/docker.sock")
    let hasOrbStack = FileManager.default.fileExists(atPath: orbPath)
    results.append(
      RuntimeStatus(
        runtime: .orbstack,
        available: hasOrbStack,
        version: hasOrbStack ? dockerVer : nil,
        notes: ["Shared Linux VM with automatic memory reclamation; good companion for Postgres/Metabase."]
      )
    )
    return results
  }

  private static func sanitizeLabel(_ raw: String) -> String {
    let lower = raw.lowercased()
    let allowed = lower.map { ch -> Character in
      ch.isLetter || ch.isNumber || ch == "-" ? ch : "-"
    }
    let collapsed = String(allowed).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return collapsed.isEmpty ? "default" : collapsed
  }

  private static func probeCommand(_ path: String, args: [String]) -> String? {
    guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = args
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do {
      try process.run()
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      guard process.terminationStatus == 0 else { return nil }
      return String(data: data, encoding: .utf8)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
    } catch {
      return nil
    }
  }
}
