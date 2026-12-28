// swift-tools-version: 6.4
import Foundation
import PackageDescription

let duckdbPrefix =
  ProcessInfo.processInfo.environment["ARISOO_DUCKDB_PREFIX"] ?? "/opt/homebrew/opt/duckdb"

let duckdbSwiftSettings: [SwiftSetting] = [
  .unsafeFlags(["-Xcc", "-I\(duckdbPrefix)/include"])
]

let duckdbLinkerSettings: [LinkerSetting] = [
  .linkedLibrary("duckdb"),
  .unsafeFlags([
    "-L\(duckdbPrefix)/lib",
    "-Xlinker", "-rpath",
    "-Xlinker", "\(duckdbPrefix)/lib",
  ]),
]

let cliInfoPlist = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .appendingPathComponent("Sources/arisoo/Info.plist").path

let package = Package(
  name: "arisoo",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "ArisooCore", targets: ["ArisooCore"]),
    .library(name: "ArisooEngine", targets: ["ArisooEngine"]),
    .library(name: "ArisooSQL", targets: ["ArisooSQL"]),
    .library(name: "ArisooOrchestrator", targets: ["ArisooOrchestrator"]),
    .library(name: "ArisooPolyglot", targets: ["ArisooPolyglot"]),
    .library(name: "ArisooConnectors", targets: ["ArisooConnectors"]),
    .library(name: "ArisooMCP", targets: ["ArisooMCP"]),
    .library(name: "ArisooWeb", targets: ["ArisooWeb"]),
    .library(name: "ArisooApple", targets: ["ArisooApple"]),
    .executable(name: "arisoo", targets: ["arisoo"]),
  ],
  targets: [
    .systemLibrary(name: "CDuckDB", path: "Sources/CDuckDB"),
    .target(name: "ArisooCore"),
    .target(
      name: "ArisooEngine",
      dependencies: ["CDuckDB", "ArisooCore"],
      swiftSettings: duckdbSwiftSettings,
      linkerSettings: duckdbLinkerSettings
    ),
    .target(
      name: "ArisooSQL",
      dependencies: ["ArisooCore", "ArisooEngine"],
      swiftSettings: duckdbSwiftSettings
    ),
    .target(
      name: "ArisooPolyglot",
      dependencies: ["ArisooCore", "ArisooEngine"],
      swiftSettings: duckdbSwiftSettings
    ),
    .target(
      name: "ArisooOrchestrator",
      dependencies: ["ArisooCore", "ArisooEngine", "ArisooSQL", "ArisooPolyglot"],
      swiftSettings: duckdbSwiftSettings,
      linkerSettings: [.linkedLibrary("sqlite3")]
    ),
    .target(
      name: "ArisooConnectors",
      dependencies: ["ArisooCore"],
      linkerSettings: [.linkedLibrary("sqlite3")]
    ),
    .target(
      name: "ArisooMCP",
      dependencies: ["ArisooCore", "ArisooEngine", "ArisooSQL", "ArisooOrchestrator", "ArisooConnectors", "ArisooApple"],
      swiftSettings: duckdbSwiftSettings
    ),
    .target(
      name: "ArisooWeb",
      dependencies: ["ArisooCore", "ArisooEngine", "ArisooSQL", "ArisooOrchestrator", "ArisooConnectors", "ArisooApple"],
      swiftSettings: duckdbSwiftSettings
    ),
    .target(
      name: "ArisooApple",
      dependencies: ["ArisooCore"],
      linkerSettings: [.linkedLibrary("sqlite3")]
    ),
    .executableTarget(
      name: "arisoo",
      dependencies: [
        "ArisooCore",
        "ArisooEngine",
        "ArisooSQL",
        "ArisooOrchestrator",
        "ArisooPolyglot",
        "ArisooConnectors",
        "ArisooMCP",
        "ArisooWeb",
        "ArisooApple",
      ],
      exclude: ["Info.plist"],
      swiftSettings: duckdbSwiftSettings,
      linkerSettings: [.unsafeFlags([
        "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
        "-Xlinker", cliInfoPlist,
      ])]
    ),
    .testTarget(
      name: "ArisooCoreTests",
      dependencies: ["ArisooCore"]
    ),
    .testTarget(
      name: "ArisooEngineTests",
      dependencies: ["ArisooEngine", "ArisooCore"],
      swiftSettings: duckdbSwiftSettings
    ),
    .testTarget(
      name: "ArisooSQLTests",
      dependencies: ["ArisooSQL", "ArisooEngine", "ArisooCore"],
      swiftSettings: duckdbSwiftSettings
    ),
    .testTarget(
      name: "ArisooOrchestratorTests",
      dependencies: ["ArisooOrchestrator", "ArisooPolyglot", "ArisooCore", "ArisooEngine"],
      swiftSettings: duckdbSwiftSettings
    ),
    .testTarget(
      name: "ArisooMCPTests",
      dependencies: ["ArisooMCP", "ArisooSQL", "ArisooOrchestrator", "ArisooEngine", "ArisooCore", "ArisooConnectors"],
      swiftSettings: duckdbSwiftSettings
    ),
    .testTarget(
      name: "ArisooAppleTests",
      dependencies: ["ArisooApple", "ArisooCore"],
      linkerSettings: [.linkedLibrary("sqlite3")]
    ),
    .testTarget(
      name: "ArisooCLITests",
      dependencies: [
        "arisoo", "ArisooCore", "ArisooEngine", "ArisooSQL", "ArisooMCP", "ArisooWeb",
        "ArisooOrchestrator", "ArisooConnectors", "ArisooApple",
      ],
      swiftSettings: duckdbSwiftSettings
    ),
  ],
  swiftLanguageModes: [.v6]
)
