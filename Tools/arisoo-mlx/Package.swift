// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "arisoo-mlx",
  platforms: [
    .macOS(.v15)
  ],
  products: [
    .executable(name: "arisoo-mlx", targets: ["arisoo-mlx"]),
    .library(name: "ArisooMLXCore", targets: ["ArisooMLXCore"]),
  ],
  dependencies: [
    .package(
      url: "https://github.com/ml-explore/mlx-swift-lm",
      exact: "3.33.0",
      traits: []
    ),
    .package(url: "https://github.com/huggingface/swift-huggingface", from: "1.0.2"),
    .package(url: "https://github.com/huggingface/swift-transformers", from: "1.4.0"),
  ],
  targets: [
    .target(
      name: "ArisooMLXCore",
      dependencies: [
        .product(name: "MLXLLM", package: "mlx-swift-lm"),
        .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
        .product(name: "HuggingFace", package: "swift-huggingface"),
        .product(name: "Tokenizers", package: "swift-transformers"),
      ]
    ),
    .executableTarget(
      name: "arisoo-mlx",
      dependencies: ["ArisooMLXCore"]
    ),
    .testTarget(
      name: "ArisooMLXCoreTests",
      dependencies: ["ArisooMLXCore"]
    ),
  ]
)
