// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "Mosaic",
  platforms: [
    .macOS(.v15),
    .iOS(.v18),
  ],
  products: [
    .library(name: "MosaicGeometry", targets: ["MosaicGeometry"]),
    .library(name: "WriteFieldData", targets: ["WriteFieldData"]),
    .library(name: "MosaicCanvas", targets: ["MosaicCanvas"]),
    .library(name: "MosaicComponents", targets: ["MosaicComponents"]),
    .library(name: "MosaicControl", targets: ["MosaicControl"]),
    .library(name: "MosaicCore", targets: ["MosaicCore"]),
    .library(name: "MosaicFeatures", targets: ["MosaicFeatures"]),
    .library(name: "MosaicMCP", targets: ["MosaicMCP"]),
    .library(name: "MosaicPersistence", targets: ["MosaicPersistence"]),
    // Two surfaces, deliberately: `mosaic` drives the *UI* over the Debug
    // control socket — what a hand could have done — while `mosaic-mcp` is the
    // stdio shim onto the in-process semantic MCP server an agent talks to.
    .executable(name: "mosaic", targets: ["mosaic"]),
    .executable(name: "mosaic-mcp", targets: ["MosaicMCPShim"]),
  ],
  dependencies: [
    .package(
      url: "https://github.com/pointfreeco/sqlite-data",
      from: "1.9.0"
    ),
    .package(
      url: "https://github.com/pointfreeco/swift-composable-architecture",
      from: "1.26.1"
    ),
    .package(
      url: "https://github.com/pointfreeco/swift-dependencies",
      from: "1.14.1"
    ),
    .package(
      url: "https://github.com/pointfreeco/swift-snapshot-testing",
      from: "1.19.4"
    ),
    .package(
      url: "https://github.com/pointfreeco/swift-custom-dump",
      from: "1.7.0"
    ),
    .package(
      url: "https://github.com/pointfreeco/swift-structured-queries",
      from: "0.35.0"
    ),
    .package(
      url: "https://github.com/migueldeicaza/SwiftTerm",
      from: "1.16.0"
    ),
  ],
  targets: [
    .target(
      name: "MosaicCanvas",
      dependencies: [
        "MosaicComponents",
        "MosaicCore",
        .product(name: "SwiftTerm", package: "SwiftTerm"),
      ],
      resources: [
        .copy("Resources/WeatherRain.metal"),
        .process("Resources/WeatherRainScene.json"),
      ]
    ),
    .target(
      name: "MosaicComponents",
      dependencies: [
        "MosaicCore",
      ]
    ),
    .target(
      name: "MosaicControl",
      dependencies: [
        "MosaicCanvas",
        "MosaicComponents",
        "MosaicCore",
      ]
    ),
    .target(name: "MosaicControlClient", dependencies: ["MosaicCore"]),
    .target(name: "MosaicGeometry"),
    .target(
      name: "MosaicCore",
      dependencies: ["MosaicGeometry"]
    ),
    .target(
      name: "MosaicFeatures",
      dependencies: [
        "MosaicCanvas",
        "MosaicComponents",
        "MosaicCore",
        "MosaicMCP",
        "MosaicPersistence",
        .product(
          name: "ComposableArchitecture",
          package: "swift-composable-architecture"
        ),
      ],
      linkerSettings: [
        .linkedFramework("ApplicationServices"),
        .linkedFramework("MediaPlayer"),
        .linkedFramework("MusicKit"),
      ]
    ),
    .target(name: "MosaicMCP", dependencies: ["MosaicCore"]),
    .executableTarget(name: "mosaic", dependencies: ["MosaicControlClient"]),
    .executableTarget(
      name: "MosaicMCPShim",
      dependencies: ["MosaicMCP"]
    ),
    .target(
      name: "MosaicPersistence",
      dependencies: [
        "MosaicCore",
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "SQLiteData", package: "sqlite-data"),
        .product(
          name: "StructuredQueries",
          package: "swift-structured-queries"
        ),
      ]
    ),
    .target(
      name: "WriteFieldData",
      dependencies: [
        .product(name: "SQLiteData", package: "sqlite-data"),
      ]
    ),
    .testTarget(
      name: "MosaicCanvasTests",
      dependencies: [
        .product(name: "CustomDump", package: "swift-custom-dump"),
        "MosaicCanvas",
        "MosaicComponents",
        "MosaicCore",
        .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
      ],
      exclude: ["__Snapshots__"]
    ),
    .testTarget(
      name: "MosaicComponentsTests",
      dependencies: [
        "MosaicComponents",
        "MosaicCore",
      ]
    ),
    .testTarget(
      name: "MosaicControlTests",
      dependencies: [
        "MosaicControl",
        "MosaicCanvas",
        "MosaicComponents",
        "MosaicCore",
      ]
    ),
    .testTarget(
      name: "MosaicCoreTests",
      dependencies: [
        .product(name: "CustomDump", package: "swift-custom-dump"),
        "MosaicCore",
        "MosaicGeometry",
      ]
    ),
    .testTarget(
      name: "MosaicFeaturesTests",
      dependencies: [
        .product(name: "CustomDump", package: "swift-custom-dump"),
        "MosaicFeatures",
        "MosaicCanvas",
        "MosaicCore",
        "MosaicMCP",
        .product(
          name: "ComposableArchitecture",
          package: "swift-composable-architecture"
        ),
        .product(
          name: "DependenciesTestSupport",
          package: "swift-dependencies"
        ),
      ]
    ),
    .testTarget(
      name: "MosaicMCPTests",
      dependencies: ["MosaicMCP"]
    ),
    .testTarget(
      name: "MosaicPersistenceTests",
      dependencies: [
        .product(name: "CustomDump", package: "swift-custom-dump"),
        "MosaicPersistence",
        "MosaicCore",
        .product(
          name: "DependenciesTestSupport",
          package: "swift-dependencies"
        ),
      ]
    ),
    .testTarget(
      name: "WriteFieldDataTests",
      dependencies: [
        "WriteFieldData",
        .product(
          name: "DependenciesTestSupport",
          package: "swift-dependencies"
        ),
      ]
    ),
  ]
)
