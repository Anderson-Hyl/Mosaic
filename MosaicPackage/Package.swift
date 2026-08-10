// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "Mosaic",
  platforms: [
    .macOS(.v15)
  ],
  products: [
    .library(name: "MosaicCanvas", targets: ["MosaicCanvas"]),
    .library(name: "MosaicComponents", targets: ["MosaicComponents"]),
    .library(name: "MosaicCore", targets: ["MosaicCore"]),
    .library(name: "MosaicFeatures", targets: ["MosaicFeatures"]),
    .library(name: "MosaicPersistence", targets: ["MosaicPersistence"]),
    .library(name: "MosaicControl", targets: ["MosaicControl"]),
    .executable(name: "mosaic", targets: ["mosaic"]),
    .executable(name: "mosaic-mcp", targets: ["mosaic-mcp"]),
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
    .target(name: "MosaicCore"),
    .target(name: "MosaicMCP"),
    .executableTarget(name: "mosaic", dependencies: ["MosaicControlClient"]),
    .executableTarget(
      name: "mosaic-mcp",
      dependencies: ["MosaicControlClient", "MosaicMCP"]
    ),
    .target(
      name: "MosaicFeatures",
      dependencies: [
        "MosaicCanvas",
        "MosaicComponents",
        "MosaicCore",
        "MosaicPersistence",
        .product(
          name: "ComposableArchitecture",
          package: "swift-composable-architecture"
        ),
      ]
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
    .testTarget(name: "MosaicMCPTests", dependencies: ["MosaicMCP"]),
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
      name: "MosaicCanvasTests",
      dependencies: [
        "MosaicCanvas",
        "MosaicComponents",
        "MosaicCore",
      ]
    ),
    .testTarget(
      name: "MosaicComponentsTests",
      dependencies: [
        "MosaicComponents",
        "MosaicCore",
      ]
    ),
    .testTarget(
      name: "MosaicFeaturesTests",
      dependencies: [
        "MosaicFeatures",
        "MosaicCanvas",
        "MosaicCore",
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
      name: "MosaicPersistenceTests",
      dependencies: [
        "MosaicPersistence",
        "MosaicCore",
        .product(
          name: "DependenciesTestSupport",
          package: "swift-dependencies"
        ),
      ]
    ),
  ]
)
