// swift-tools-version: 6.2
import Foundation
import PackageDescription

let duckdbPrefix =
  ProcessInfo.processInfo.environment["ARISOO_DUCKDB_PREFIX"] ?? "/opt/homebrew/opt/duckdb"

let duckdbCSettings: [CSetting] = [
  .unsafeFlags(["-I\(duckdbPrefix)/include"])
]

let duckdbLinkerSettings: [LinkerSetting] = [
  .linkedLibrary("duckdb"),
  .unsafeFlags([
    "-L\(duckdbPrefix)/lib",
    "-Xlinker", "-rpath",
    "-Xlinker", "\(duckdbPrefix)/lib",
  ]),
]

let package = Package(
  name: "arisoo",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "ArisooCore", targets: ["ArisooCore"]),
    .library(name: "ArisooEngine", targets: ["ArisooEngine"]),
    .library(name: "ArisooSQL", targets: ["ArisooSQL"]),
    .library(name: "ArisooOrchestrator", targets: ["ArisooOrchestrator"]),
    .library(name: "ArisooPolyglot", targets: ["ArisooPolyglot"]),
    .library(name: "ArisooMCP", targets: ["ArisooMCP"]),
    .library(name: "ArisooWeb", targets: ["ArisooWeb"]),
    .executable(name: "arisoo", targets: ["arisoo"]),
  ],
  targets: [
    .systemLibrary(name: "CDuckDB", path: "Sources/CDuckDB"),
    .target(name: "ArisooCore"),
    .target(
      name: "ArisooEngine",
      dependencies: ["CDuckDB", "ArisooCore"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .target(
      name: "ArisooSQL",
      dependencies: ["ArisooCore", "ArisooEngine"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .target(
      name: "ArisooPolyglot",
      dependencies: ["ArisooCore", "ArisooEngine"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .target(
      name: "ArisooOrchestrator",
      dependencies: ["ArisooCore", "ArisooEngine", "ArisooSQL", "ArisooPolyglot"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings + [.linkedLibrary("sqlite3")]
    ),
    .target(
      name: "ArisooMCP",
      dependencies: ["ArisooCore", "ArisooEngine", "ArisooSQL", "ArisooOrchestrator"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .target(
      name: "ArisooWeb",
      dependencies: ["ArisooCore", "ArisooEngine", "ArisooSQL", "ArisooOrchestrator"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .executableTarget(
      name: "arisoo",
      dependencies: [
        "ArisooCore",
        "ArisooEngine",
        "ArisooSQL",
        "ArisooOrchestrator",
        "ArisooPolyglot",
        "ArisooMCP",
        "ArisooWeb",
      ],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .testTarget(
      name: "ArisooCoreTests",
      dependencies: ["ArisooCore"]
    ),
    .testTarget(
      name: "ArisooEngineTests",
      dependencies: ["ArisooEngine", "ArisooCore"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .testTarget(
      name: "ArisooSQLTests",
      dependencies: ["ArisooSQL", "ArisooEngine", "ArisooCore"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .testTarget(
      name: "ArisooOrchestratorTests",
      dependencies: ["ArisooOrchestrator", "ArisooPolyglot", "ArisooCore", "ArisooEngine"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .testTarget(
      name: "ArisooMCPTests",
      dependencies: ["ArisooMCP", "ArisooSQL", "ArisooOrchestrator", "ArisooEngine", "ArisooCore"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .testTarget(
      name: "ArisooCLITests",
      dependencies: ["ArisooCore", "ArisooEngine", "ArisooSQL", "ArisooMCP", "ArisooWeb"],
      cSettings: duckdbCSettings,
      linkerSettings: duckdbLinkerSettings
    ),
  ],
  swiftLanguageModes: [.v6]
)
