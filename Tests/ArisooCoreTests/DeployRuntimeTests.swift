import Foundation
import Testing

@testable import ArisooCore

@Suite("DeployRuntime Tests")
struct DeployRuntimeTests {
  @Test("Generates native launchd plist")
  func generateNative() {
    let config = ArisooConfig(projectName: "demo_lake", baseDirectory: "/tmp/demo")
    let artifacts = DeployGenerator.generate(
      runtime: .native,
      config: config,
      configPath: "/tmp/demo/arisoo.toml"
    )
    #expect(artifacts.count == 1)
    #expect(artifacts[0].fileName == "com.arisoo.demo-lake.plist")
    #expect(artifacts[0].content.contains("<string>daemon</string>"))
  }

  @Test("Generates Apple container Containerfile and run script")
  func generateAppleContainer() {
    let config = ArisooConfig(projectName: "demo", webPort: 8780, baseDirectory: "/tmp/demo")
    let artifacts = DeployGenerator.generate(
      runtime: .appleContainer,
      config: config,
      configPath: "/tmp/demo/arisoo.toml",
      memoryLimit: "2g",
      cpus: 2
    )
    #expect(artifacts.map(\.fileName) == ["Containerfile", "deploy-apple-container.sh"])
    #expect(artifacts[1].executable == true)
    #expect(artifacts[1].content.contains("container run -d"))
    #expect(artifacts[1].content.contains("--memory 2g"))
    #expect(artifacts[1].content.contains("127.0.0.1:8780:8780"))
  }

  @Test("Generates Docker/OrbStack Compose manifest")
  func generateDockerCompose() {
    let config = ArisooConfig(projectName: "demo", baseDirectory: "/tmp/demo")
    let artifacts = DeployGenerator.generate(
      runtime: .orbstack,
      config: config,
      configPath: "/tmp/demo/arisoo.toml"
    )
    #expect(artifacts.map(\.fileName) == ["Dockerfile", "docker-compose.yml"])
    #expect(artifacts[1].content.contains("restart: unless-stopped"))
    #expect(artifacts[1].content.contains("/api/health"))
  }
}
