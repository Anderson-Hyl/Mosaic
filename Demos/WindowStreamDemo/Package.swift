// swift-tools-version: 6.2
import PackageDescription

/// Standalone spike: Campus-style window stream via ScreenCaptureKit.
/// Not linked into Mosaic — run with `./run`.
let package = Package(
  name: "WindowStreamDemo",
  platforms: [
    .macOS(.v15),
  ],
  targets: [
    .executableTarget(
      name: "WindowStreamDemo",
      path: "Sources",
      linkerSettings: [
        .linkedFramework("ScreenCaptureKit"),
        .linkedFramework("AppKit"),
        .linkedFramework("CoreGraphics"),
        .linkedFramework("CoreMedia"),
        .linkedFramework("CoreVideo"),
      ]
    ),
  ]
)
