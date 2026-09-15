import AppKit
import MosaicCore
import Testing
@testable import MosaicComponents

@MainActor @Suite(.serialized)
struct RobotAvatarTests {
  @Test(arguments: [1, 2])
  func savedArtworkVersionsRenderWithTheCurrentRecipe(version: Int) throws {
    let raw = """
      {"id":"00000000-0000-4000-8000-000000000101","name":"Builder","instructions":"Build","avatarSeed":"hello","avatarRecipe":\(version)}
      """
    let saved = try JSONDecoder().decode(AgentProfile.self, from: Data(raw.utf8))
    let current = AgentProfile(name: "Builder", instructions: "Build", avatarSeed: "hello")
    let oldImage = try render(saved, size: 48)
    let newImage = try render(current, size: 48)
    #expect(oldImage.representation(using: .png, properties: [:]) == newImage.representation(using: .png, properties: [:]))
    #expect(saved.avatarSeed == "hello")
  }

  @Test(arguments: RobotFaceStyle.allCases)
  func everyFamilyHasDistinctSeededFacesAtSmallSizes(style: RobotFaceStyle) throws {
    // 48 px is where the 24 unit recipe starts. Below it the art folds onto the
    // 12 unit tier so that a unit stays a whole device pixel — the same grid the
    // reference set uses at 32 px — which simply has fewer pixels to differ in.
    for (size, minimum) in [(16, 48), (32, 48), (48, 56)] {
      var images = Set<Data>()
      for index in 0..<64 {
        let profile = AgentProfile(name: "Worker", avatarSeed: "worker-\(index)",
          faceStyle: style, color: .teal)
        let rep = try render(profile, size: size)
        images.insert(try #require(rep.representation(using: .png, properties: [:])))
      }
      // Detect a return to the old two-eye-variants behavior, including at 16 pt.
      #expect(images.count >= minimum, "\(style) at \(size) pt had only \(images.count) distinct faces")
    }
  }

  @Test func savedSeedIsDeterministicAndShadingUsesSeveralTones() throws {
    let profile = AgentProfile(name: "Builder", avatarSeed: "mosaic-builder-v1", color: .blue)
    let first = try render(profile, size: 48)
    var restored = try JSONDecoder().decode(AgentProfile.self, from: JSONEncoder().encode(profile))
    restored.name = "Renamed"
    restored.instructions = "A different role"
    let second = try render(restored, size: 48)
    #expect(first.representation(using: .png, properties: [:]) == second.representation(using: .png, properties: [:]))
    var colors = Set<String>()
    for y in 0..<48 {
      for x in 0..<48 {
        if let color = first.colorAt(x: x, y: y), color.alphaComponent > 0 {
          colors.insert(color.description)
        }
      }
    }
    #expect(colors.count >= 5)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func renderContactSheet(appearance: NSAppearance.Name) throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 900, height: 900),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: appearance)
    defer { window.orderOut(nil) }
    let host = try #require(window.contentView)
    host.wantsLayer = true
    host.withEffectiveAppearance { host.layer?.backgroundColor = MosaicTheme.standard.colors.panelBackground.cgColor }
    for (row, style) in RobotFaceStyle.allCases.enumerated() {
      let title = NSTextField(labelWithString: style.title)
      title.frame = .init(x: 20, y: 680 - row * 120, width: 100, height: 20)
      title.font = MosaicTheme.standard.fontMedium
      title.textColor = MosaicTheme.standard.colors.text
      host.addSubview(title)
      for column in 0..<6 {
        let profile = AgentProfile(name: style.title, avatarSeed: "worker-\(column)",
          faceStyle: style, color: WorkspaceAccent.allCases[column])
        let avatar = AgentAvatarView(frame: .init(x: 140 + column * 120, y: 650 - row * 120, width: 72, height: 72))
        avatar.profile = profile
        host.addSubview(avatar)
        for (index, size) in [16, 20, 22, 32].enumerated() {
          let small = AgentAvatarView(frame: .init(x: 136 + column * 120 + index * 30,
            y: 612 - row * 120, width: size, height: size))
          small.profile = profile
          host.addSubview(small)
        }
      }
    }
    // The sizes the app actually draws: waiting pill 20, tile chrome 22, glance
    // and terminal 22, focus HUD 28, picker previews 48, picker portrait 96.
    var stripX: CGFloat = 20
    for size in [20, 22, 24, 28, 32, 44, 48, 96] {
      let sample = AgentAvatarView(frame: .init(x: stripX, y: 780, width: CGFloat(size), height: CGFloat(size)))
      sample.profile = AgentProfile(name: "Hosts", avatarSeed: "worker-0", faceStyle: .classic, color: .blue)
      host.addSubview(sample)
      stripX += CGFloat(size) + 12
    }
    window.layoutIfNeeded()
    host.layoutSubtreeIfNeeded()
    if let directory = ProcessInfo.processInfo.environment["MOSAIC_AVATAR_PREVIEW_DIR"] {
      try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
      let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: rep)
      try #require(rep.representation(using: .png, properties: [:])).write(to:
        URL(fileURLWithPath: directory).appendingPathComponent("robots-\(appearance.rawValue).png"))
    }
  }

  private func render(_ profile: AgentProfile, size: Int) throws -> NSBitmapImageRep {
    let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    context.cgContext.clear(.init(x: 0, y: 0, width: size, height: size))
    context.cgContext.translateBy(x: 0, y: CGFloat(size))
    context.cgContext.scaleBy(x: 1, y: -1)
    AgentAvatarView.draw(profile: profile, theme: .standard,
      in: .init(x: 0, y: 0, width: size, height: size))
    return rep
  }
}
