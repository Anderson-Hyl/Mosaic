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
}

@Suite(.serialized)
@MainActor
struct WeatherRainRendererTests {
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
}
