import AppKit
import Metal
import MosaicCore
import Testing
import simd

@testable import MosaicCanvas

@Suite(.serialized)
struct WeatherRainSimulationTests {
  @Test
  func bundledSceneDecodesAndDefinesThreeDepthLayers() throws {
    let scene = try WeatherSceneResources.loadBuiltIn()
    #expect(scene.emitters.map(\.cell.name) == ["far", "middle", "near"])
    #expect(scene.emitters.map(\.cell.maximumCount).reduce(0, +) == 1_000)
    #expect(scene.background.vignetteIntensity > 0)
    #expect(scene.emitters[0].cell.opacity.maximum < scene.emitters[2].cell.opacity.maximum)
    #expect(scene.emitters[0].cell.speed.maximum < scene.emitters[2].cell.speed.minimum)
  }

  @Test
  func samplingIsDeterministicForSeedTimeAndSize() throws {
    let scene = try WeatherSceneResources.loadBuiltIn()
    let emitter = scene.emitters[1]
    let size = SIMD2<Float>(320, 240)
    let first = WeatherRainSimulation.sample(
      particleIndex: 17,
      emitter: emitter,
      sceneSeed: scene.randomSeed,
      tileSeed: 42,
      time: 1.25,
      pointSize: size
    )
    let second = WeatherRainSimulation.sample(
      particleIndex: 17,
      emitter: emitter,
      sceneSeed: scene.randomSeed,
      tileSeed: 42,
      time: 1.25,
      pointSize: size
    )
    #expect(first == second)

    let differentSeed = WeatherRainSimulation.sample(
      particleIndex: 17,
      emitter: emitter,
      sceneSeed: scene.randomSeed,
      tileSeed: 43,
      time: 1.25,
      pointSize: size
    )
    let differentTime = WeatherRainSimulation.sample(
      particleIndex: 17,
      emitter: emitter,
      sceneSeed: scene.randomSeed,
      tileSeed: 42,
      time: 1.5,
      pointSize: size
    )
    #expect(first != differentSeed)
    #expect(first != differentTime)
  }

  @Test
  func lifecycleLoopsAndOpacityFadesAtBothEnds() throws {
    let scene = try WeatherSceneResources.loadBuiltIn()
    let emitter = scene.emitters[2]
    let size = SIMD2<Float>(1_440, 900)
    let sample = WeatherRainSimulation.sample(
      particleIndex: 4,
      emitter: emitter,
      sceneSeed: scene.randomSeed,
      tileSeed: 99,
      time: 0.5,
      pointSize: size
    )
    let looped = WeatherRainSimulation.sample(
      particleIndex: 4,
      emitter: emitter,
      sceneSeed: scene.randomSeed,
      tileSeed: 99,
      time: 0.5 + sample.lifetime,
      pointSize: size
    )
    #expect(abs(sample.normalizedAge - looped.normalizedAge) < 0.000_01)
    #expect(simd_distance(sample.instance.position, looped.instance.position) < 0.001)
    #expect(WeatherRainSimulation.opacityEnvelope(normalizedAge: 0) == 0)
    #expect(WeatherRainSimulation.opacityEnvelope(normalizedAge: 0.5) == 1)
    #expect(WeatherRainSimulation.opacityEnvelope(normalizedAge: 1) == 0)
  }

  @Test
  func countsUsePointAreaQualityAndCellBounds() throws {
    let scene = try WeatherSceneResources.loadBuiltIn()
    let small = SIMD2<Float>(40, 40)
    let large = SIMD2<Float>(10_000, 10_000)
    for emitter in scene.emitters {
      let liveMinimum = WeatherRainSimulation.particleCount(
        for: emitter.cell,
        pointSize: small,
        quality: .live
      )
      let previewMinimum = WeatherRainSimulation.particleCount(
        for: emitter.cell,
        pointSize: small,
        quality: .preview
      )
      let liveMaximum = WeatherRainSimulation.particleCount(
        for: emitter.cell,
        pointSize: large,
        quality: .live
      )
      #expect(liveMinimum == emitter.cell.minimumCount)
      #expect(previewMinimum == Int((Float(emitter.cell.minimumCount) * 0.5).rounded()))
      #expect(liveMaximum == emitter.cell.maximumCount)
    }

    let fullScreenCount = scene.emitters.reduce(into: 0) { result, emitter in
      result += WeatherRainSimulation.particleCount(
        for: emitter.cell,
        pointSize: SIMD2<Float>(1_440, 900),
        quality: .live
      )
    }
    #expect((300...1_000).contains(fullScreenCount))
  }

  @Test
  func intensityScalesCountAndTravel() throws {
    let scene = try WeatherSceneResources.loadBuiltIn()
    let size = SIMD2<Float>(1_440, 900)
    let counts = RainIntensity.allCases.map { intensity in
      scene.emitters.reduce(into: 0) { result, emitter in
        result += WeatherRainSimulation.particleCount(
          for: emitter.cell,
          pointSize: size,
          quality: .live,
          intensity: intensity
        )
      }
    }
    #expect(counts[0] < counts[1])
    #expect(counts[1] < counts[2])

    let emitter = scene.emitters[2]
    let light = WeatherRainSimulation.sample(
      particleIndex: 4,
      emitter: emitter,
      sceneSeed: scene.randomSeed,
      tileSeed: 99,
      time: 0.5,
      pointSize: size,
      intensity: .light
    )
    let heavy = WeatherRainSimulation.sample(
      particleIndex: 4,
      emitter: emitter,
      sceneSeed: scene.randomSeed,
      tileSeed: 99,
      time: 0.5,
      pointSize: size,
      intensity: .heavy
    )
    #expect(light.instance.size.x < heavy.instance.size.x)
    #expect(light.instance.size.y < heavy.instance.size.y)
    #expect(light.instance.opacity < heavy.instance.opacity)
    #expect(simd_distance(light.instance.position, heavy.instance.position) > 0.1)
  }

  @Test
  func atmosphereDarkensAndFillsInAsRainGetsHeavier() {
    let light = WeatherAtmosphere.look(for: .light)
    let medium = WeatherAtmosphere.look(for: .medium)
    let heavy = WeatherAtmosphere.look(for: .heavy)
    #expect(Self.luminance(light.zenith) > Self.luminance(medium.zenith))
    #expect(Self.luminance(medium.zenith) > Self.luminance(heavy.zenith))
    #expect(Self.luminance(light.horizon) > Self.luminance(heavy.horizon))
    #expect(light.coverage < medium.coverage)
    #expect(medium.coverage < heavy.coverage)
    #expect(Self.luminance(light.cloud) > Self.luminance(heavy.cloud))

    let storm = WeatherAtmosphere.look(for: .heavy, thunderstorm: true)
    #expect(Self.luminance(storm.zenith) < Self.luminance(heavy.zenith))
    #expect(storm.coverage > heavy.coverage)
    #expect(WeatherLightning.isActive(intensity: .heavy, thunderstorm: true))
    #expect(WeatherLightning.isActive(intensity: .medium, thunderstorm: true) == false)
  }

  @Test
  func lightningFlashesInABurstThenGoesDark() {
    var burstTime: Float?
    var quietTime: Float?
    for step in 0..<800 {
      let time = Float(step) * 0.01
      let flash = WeatherLightning.flash(at: time, tileSeed: 7, active: true)
      if burstTime == nil, flash.intensity > 0.5 { burstTime = time }
      if let burstTime, time > burstTime + 1.2, flash.intensity == 0 {
        quietTime = time
        break
      }
    }
    #expect(burstTime != nil)
    #expect(quietTime != nil)
    #expect(WeatherLightning.flash(at: burstTime ?? 0, tileSeed: 7, active: false).intensity == 0)
    #expect(WeatherLightning.envelope(0.02) > 0.4)
    #expect(WeatherLightning.envelope(2) == 0)
  }

  @Test
  func uuidBytesProduceStableTileSeeds() {
    let first = CanvasNodeID(
      rawValue: UUID(uuidString: "00112233-4455-6677-8899-AABBCCDDEEFF")!
    )
    let second = CanvasNodeID(
      rawValue: UUID(uuidString: "00112233-4455-6677-8899-AABBCCDDEEFE")!
    )
    #expect(WeatherSeed.stable(for: first) == WeatherSeed.stable(for: first))
    #expect(WeatherSeed.stable(for: first) != WeatherSeed.stable(for: second))
  }

  fileprivate static func luminance(_ color: SIMD4<Float>) -> Float {
    0.2126 * color.x + 0.7152 * color.y + 0.0722 * color.z
  }
}

@Suite(.serialized)
@MainActor
struct WeatherRainRendererTests {
  @Test
  func shaderLibraryLoadsFromCompiledMetallibOrCopiedSource() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { return }
    let library = try WeatherRainShaders.makeLibrary(device: device)
    #expect(library.makeFunction(name: "weatherBackgroundVertex") != nil)
    #expect(library.makeFunction(name: "weatherBackgroundFragment") != nil)
    #expect(library.makeFunction(name: "weatherDropVertex") != nil)
    #expect(library.makeFunction(name: "weatherDropFragment") != nil)
  }

  @Test
  func pipelineSubmitsAFrameToAnOffscreenTexture() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { return }
    let scene = try WeatherSceneResources.loadBuiltIn()
    let renderer = try WeatherRainRenderer(device: device, scene: scene, seed: 7)
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm,
      width: 320,
      height: 240,
      mipmapped: false
    )
    descriptor.usage = [.renderTarget, .shaderRead]
    guard let texture = device.makeTexture(descriptor: descriptor) else {
      Issue.record("Metal device could not create the smoke-test texture")
      return
    }
    let command = try #require(
      renderer.renderOffscreen(
        to: texture,
        pointSize: CGSize(width: 320, height: 240),
        time: 0.75
      )
    )
    command.waitUntilCompleted()
    #expect(command.status == .completed)
    #expect(command.error == nil)
    #expect(renderer.particleCount > 0)
    #expect(MemoryLayout<WeatherDropInstance>.stride == 32)
  }

  @Test
  func heavierIntensityRendersADarkerSky() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { return }
    let renderer = try WeatherRainRenderer(
      device: device,
      scene: WeatherSceneResources.loadBuiltIn(),
      seed: 7
    )
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm,
      width: 320,
      height: 240,
      mipmapped: false
    )
    descriptor.usage = [.renderTarget, .shaderRead]
    descriptor.storageMode = .shared
    guard let texture = device.makeTexture(descriptor: descriptor) else {
      Issue.record("Metal device could not create the sky-sample texture")
      return
    }

    renderer.setIntensity(.light)
    let lightCommand = try #require(
      renderer.renderOffscreen(
        to: texture,
        pointSize: CGSize(width: 320, height: 240),
        time: 1.25
      )
    )
    lightCommand.waitUntilCompleted()
    let lightSky = Self.averageLuminance(of: texture, y: 28)

    renderer.setIntensity(.heavy)
    let heavyCommand = try #require(
      renderer.renderOffscreen(
        to: texture,
        pointSize: CGSize(width: 320, height: 240),
        time: 1.25
      )
    )
    heavyCommand.waitUntilCompleted()
    let heavySky = Self.averageLuminance(of: texture, y: 28)

    #expect(lightSky > heavySky + 40)
  }

  @Test
  func pausedClockDoesNotAccumulateAnOffscreenTimeJump() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { return }
    let renderer = try WeatherRainRenderer(
      device: device,
      scene: WeatherSceneResources.loadBuiltIn(),
      seed: 7
    )
    renderer.setActive(true)
    renderer.advanceClock(to: 10)
    renderer.advanceClock(to: 10.016)
    let beforePause = renderer.simulationTime
    renderer.setActive(false)
    renderer.advanceClock(to: 1_000)
    renderer.setActive(true)
    renderer.advanceClock(to: 1_000)
    #expect(renderer.simulationTime == beforePause)
    renderer.advanceClock(to: 1_000.016)
    #expect(renderer.simulationTime - beforePause < 0.02)
  }

  private static func averageLuminance(of texture: MTLTexture, y: Int) -> Float {
    var total: Float = 0
    let samples = 8
    var bytes = [UInt8](repeating: 0, count: 4)
    for index in 0..<samples {
      let x = texture.width * (index * 2 + 1) / (samples * 2)
      texture.getBytes(
        &bytes,
        bytesPerRow: 4,
        from: MTLRegionMake2D(x, y, 1, 1),
        mipmapLevel: 0
      )
      // bgra8Unorm
      total += 0.2126 * Float(bytes[2]) + 0.7152 * Float(bytes[1]) + 0.0722 * Float(bytes[0])
    }
    return total / Float(samples)
  }
}
