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
  ],
  targets: [
    .target(
      name: "MosaicCanvas",
      dependencies: [
        "MosaicComponents",
        "MosaicCore",
      ]
    ),
    .target(
      name: "MosaicComponents",
      dependencies: [
        "MosaicCore",
      ]
    ),
    .target(name: "MosaicCore"),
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
    .testTarget(
      name: "MosaicCanvasTests",
      dependencies: [
        "MosaicCanvas",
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
      ]
    ),
  ]
)
