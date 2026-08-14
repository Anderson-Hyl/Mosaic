import AppKit
import Metal
import MetalKit
import MosaicCore

@MainActor
public final class WeatherRainView: NSView {
  public var isAnimating: Bool { renderer?.isActive == true }

  private let fallbackGradient = CAGradientLayer()
  private let fallbackVignette = CAGradientLayer()
  private var metalView: MTKView?
  private var renderer: WeatherRainRenderer?
  private var wantsAnimation = true
  private var renderTier: NodeRenderTier = .live
  private var reduceMotionOverride: Bool?

  public init(seed: UInt64 = 0x4D6F_7361_6963_5261) {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.masksToBounds = true
    installFallback()
    prepareMetal(seed: seed)
    NSWorkspace.shared.notificationCenter.addObserver(
      self,
      selector: #selector(accessibilityDisplayOptionsDidChange(_:)),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
      object: nil
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    NSWorkspace.shared.notificationCenter.removeObserver(self)
  }

  public func setAnimating(_ animating: Bool) {
    wantsAnimation = animating
    refreshAnimation()
  }

  func setRenderTier(_ tier: NodeRenderTier) {
    renderTier = tier
    renderer?.quality = quality(for: tier)
    refreshAnimation()
  }

  func setSeed(_ seed: UInt64) {
    renderer?.setSeed(seed)
  }

  func setReduceMotionForTesting(_ reduceMotion: Bool?) {
    reduceMotionOverride = reduceMotion
    refreshAnimation()
  }

  var renderedParticleCount: Int { renderer?.particleCount ?? 0 }
  var preferredRainFramesPerSecond: Int { metalView?.preferredFramesPerSecond ?? 0 }
  var simulationTime: Float { renderer?.simulationTime ?? 0 }
  var isUsingFallback: Bool { renderer == nil }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    refreshAnimation()
  }

  public override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    fallbackGradient.frame = bounds
    fallbackVignette.frame = bounds
    CATransaction.commit()
    metalView?.frame = bounds
    renderer?.setPointSize(bounds.size)
  }

  public override var isFlipped: Bool { true }
  public override var isOpaque: Bool { true }
  public override func hitTest(_ point: NSPoint) -> NSView? { nil }

  private func installFallback() {
    fallbackGradient.colors = [
      NSColor(srgbRed: 0.025, green: 0.038, blue: 0.064, alpha: 1).cgColor,
      NSColor(srgbRed: 0.105, green: 0.135, blue: 0.175, alpha: 1).cgColor,
    ]
    fallbackGradient.startPoint = CGPoint(x: 0.5, y: 0)
    fallbackGradient.endPoint = CGPoint(x: 0.5, y: 1)
    layer?.addSublayer(fallbackGradient)

    fallbackVignette.type = .radial
    fallbackVignette.colors = [
      NSColor.clear.cgColor,
      NSColor.black.withAlphaComponent(0.56).cgColor,
    ]
    fallbackVignette.startPoint = CGPoint(x: 0.5, y: 0.5)
    fallbackVignette.endPoint = CGPoint(x: 1, y: 1)
    layer?.addSublayer(fallbackVignette)
  }

  private func prepareMetal(seed: UInt64) {
    guard let device = MTLCreateSystemDefaultDevice() else { return }
    do {
      let scene = try WeatherSceneResources.loadBuiltIn()
      let renderer = try WeatherRainRenderer(device: device, scene: scene, seed: seed)
      let metalView = MTKView(frame: bounds, device: device)
      metalView.autoresizingMask = [.width, .height]
      metalView.colorPixelFormat = .bgra8Unorm
      metalView.framebufferOnly = true
      metalView.clearColor = MTLClearColorMake(0.025, 0.038, 0.064, 1)
      metalView.isPaused = true
      metalView.enableSetNeedsDisplay = true
      metalView.delegate = renderer
      addSubview(metalView)
      self.renderer = renderer
      self.metalView = metalView
      renderer.quality = quality(for: renderTier)
    } catch {
      renderer = nil
      metalView = nil
    }
  }

  private func refreshAnimation() {
    guard let renderer, let metalView else { return }
    let attachedAndVisible = window != nil && !isHiddenOrHasHiddenAncestor
    let shouldAnimate = Self.shouldAnimate(
      wantsAnimation: wantsAnimation,
      tier: renderTier,
      isAttachedAndVisible: attachedAndVisible,
      reduceMotion: reduceMotionOverride
        ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    )
    let framesPerSecond = renderTier == .preview ? 30 : 60
    metalView.preferredFramesPerSecond = framesPerSecond
    renderer.quality = quality(for: renderTier)
    renderer.setActive(shouldAnimate)
    metalView.isPaused = !shouldAnimate
    metalView.enableSetNeedsDisplay = !shouldAnimate

    if !shouldAnimate, attachedAndVisible {
      metalView.draw()
    }
  }

  private func quality(for tier: NodeRenderTier) -> WeatherRenderQuality {
    tier == .live ? .live : .preview
  }

  static func shouldAnimate(
    wantsAnimation: Bool,
    tier: NodeRenderTier,
    isAttachedAndVisible: Bool,
    reduceMotion: Bool
  ) -> Bool {
    wantsAnimation
      && tier != .thumbnail
      && isAttachedAndVisible
      && !reduceMotion
  }

  @objc private func accessibilityDisplayOptionsDidChange(_ notification: Notification) {
    refreshAnimation()
  }
}

@MainActor
final class WeatherRainRenderer: NSObject, MTKViewDelegate {
  private struct BackgroundUniforms {
    var topColor: SIMD4<Float>
    var bottomColor: SIMD4<Float>
    var effects: SIMD4<Float>
  }

  private struct ViewportUniforms {
    var size: SIMD2<Float>
    var padding: SIMD2<Float> = .zero
  }

  private struct LayerUniforms {
    var color: SIMD4<Float>
  }

  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let pipelines: WeatherRainPipelines
  private let scene: WeatherScene
  private var seed: UInt64
  private var instanceBuffers: [MTLBuffer] = []
  private var instanceCapacity = 0
  private var bufferQuality: WeatherRenderQuality?
  private var bufferIndex = 0
  private var counts: [Int]
  private var offsets: [Int]
  private var pointSize = CGSize.zero
  private var layoutQuality: WeatherRenderQuality?
  private var lastTimestamp: CFTimeInterval?

  var quality: WeatherRenderQuality = .live {
    didSet {
      guard quality != oldValue else { return }
      rebuildLayoutIfNeeded(force: true)
    }
  }
  private(set) var isActive = false
  private(set) var simulationTime: Float = 0
  private(set) var particleCount = 0

  init(device: MTLDevice, scene: WeatherScene, seed: UInt64) throws {
    guard let queue = device.makeCommandQueue() else {
      throw WeatherRainRendererError.commandQueueUnavailable
    }
    self.device = device
    self.queue = queue
    self.pipelines = try WeatherRainPipelineCache.pipelines(for: device)
    self.scene = scene
    self.seed = seed
    self.counts = Array(repeating: 0, count: scene.emitters.count)
    self.offsets = Array(repeating: 0, count: scene.emitters.count)
    super.init()
  }

  func setSeed(_ seed: UInt64) {
    guard self.seed != seed else { return }
    self.seed = seed
    simulationTime = 0
    lastTimestamp = nil
  }

  func setPointSize(_ size: CGSize) {
    guard pointSize != size else { return }
    pointSize = size
    rebuildLayoutIfNeeded(force: true)
  }

  func setActive(_ active: Bool) {
    guard isActive != active else { return }
    isActive = active
    lastTimestamp = nil
  }

  func advanceClock(to timestamp: CFTimeInterval) {
    guard isActive else {
      lastTimestamp = nil
      return
    }
    if let lastTimestamp {
      let delta = max(0, min(1.0 / 15.0, timestamp - lastTimestamp))
      simulationTime += Float(delta)
    }
    lastTimestamp = timestamp
  }

  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    setPointSize(view.bounds.size)
  }

  func draw(in view: MTKView) {
    guard let drawable = view.currentDrawable else { return }
    setPointSize(view.bounds.size)
    advanceClock(to: CACurrentMediaTime())
    guard
      let command = encodeFrame(
        to: drawable.texture,
        pointSize: view.bounds.size,
        time: simulationTime
      )
    else { return }
    command.present(drawable)
    command.commit()
  }

  @discardableResult
  func renderOffscreen(
    to texture: MTLTexture,
    pointSize: CGSize,
    time: Float
  ) -> MTLCommandBuffer? {
    setPointSize(pointSize)
    guard let command = encodeFrame(to: texture, pointSize: pointSize, time: time) else {
      return nil
    }
    command.commit()
    return command
  }

  private func encodeFrame(
    to texture: MTLTexture,
    pointSize: CGSize,
    time: Float
  ) -> MTLCommandBuffer? {
    guard pointSize.width > 1, pointSize.height > 1 else { return nil }
    rebuildLayoutIfNeeded(force: false)
    guard instanceBuffers.count == 3, let command = queue.makeCommandBuffer() else {
      return nil
    }

    let buffer = instanceBuffers[bufferIndex]
    bufferIndex = (bufferIndex + 1) % instanceBuffers.count
    writeInstances(to: buffer, time: time)

    let backgroundPass = MTLRenderPassDescriptor()
    backgroundPass.colorAttachments[0].texture = texture
    backgroundPass.colorAttachments[0].loadAction = .dontCare
    backgroundPass.colorAttachments[0].storeAction = .store
    guard let backgroundEncoder = command.makeRenderCommandEncoder(descriptor: backgroundPass)
    else {
      return nil
    }
    var background = BackgroundUniforms(
      topColor: scene.background.top.vector,
      bottomColor: scene.background.bottom.vector,
      effects: SIMD4(scene.background.vignetteIntensity, 0, 0, 0)
    )
    backgroundEncoder.setRenderPipelineState(pipelines.background)
    backgroundEncoder.setFragmentBytes(
      &background,
      length: MemoryLayout<BackgroundUniforms>.stride,
      index: 0
    )
    backgroundEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    backgroundEncoder.endEncoding()

    let rainPass = MTLRenderPassDescriptor()
    rainPass.colorAttachments[0].texture = texture
    rainPass.colorAttachments[0].loadAction = .load
    rainPass.colorAttachments[0].storeAction = .store
    guard let rainEncoder = command.makeRenderCommandEncoder(descriptor: rainPass) else {
      return nil
    }
    var viewport = ViewportUniforms(
      size: SIMD2(Float(pointSize.width), Float(pointSize.height))
    )
    rainEncoder.setRenderPipelineState(pipelines.drops)
    rainEncoder.setVertexBytes(
      &viewport,
      length: MemoryLayout<ViewportUniforms>.stride,
      index: 0
    )
    for emitterIndex in scene.emitters.indices {
      let count = counts[emitterIndex]
      guard count > 0 else { continue }
      let offset = offsets[emitterIndex] * MemoryLayout<WeatherDropInstance>.stride
      var layer = LayerUniforms(color: scene.emitters[emitterIndex].cell.color.vector)
      rainEncoder.setVertexBuffer(buffer, offset: offset, index: 1)
      rainEncoder.setFragmentBytes(
        &layer,
        length: MemoryLayout<LayerUniforms>.stride,
        index: 0
      )
      rainEncoder.drawPrimitives(
        type: .triangle,
        vertexStart: 0,
        vertexCount: 6,
        instanceCount: count
      )
    }
    rainEncoder.endEncoding()
    return command
  }

  private func rebuildLayoutIfNeeded(force: Bool) {
    guard pointSize.width > 1, pointSize.height > 1 else { return }
    guard force || layoutQuality != quality else { return }
    let size = SIMD2(Float(pointSize.width), Float(pointSize.height))
    var nextOffset = 0
    for emitterIndex in scene.emitters.indices {
      offsets[emitterIndex] = nextOffset
      let count = WeatherRainSimulation.particleCount(
        for: scene.emitters[emitterIndex].cell,
        pointSize: size,
        quality: quality
      )
      counts[emitterIndex] = count
      nextOffset += count
    }
    particleCount = nextOffset
    layoutQuality = quality
    ensureInstanceBuffers(requiredCapacity: max(1, nextOffset))
  }

  private func ensureInstanceBuffers(requiredCapacity: Int) {
    let qualityChanged = bufferQuality != quality
    guard qualityChanged || instanceBuffers.count != 3 || requiredCapacity > instanceCapacity else {
      return
    }
    let capacity = Self.roundedCapacity(requiredCapacity)
    let byteCount = capacity * MemoryLayout<WeatherDropInstance>.stride
    var nextBuffers: [MTLBuffer] = []
    nextBuffers.reserveCapacity(3)
    for _ in 0..<3 {
      guard let buffer = device.makeBuffer(length: byteCount, options: .storageModeShared) else {
        instanceBuffers = []
        instanceCapacity = 0
        return
      }
      nextBuffers.append(buffer)
    }
    instanceBuffers = nextBuffers
    instanceCapacity = capacity
    bufferQuality = quality
    bufferIndex = 0
  }

  private func writeInstances(to buffer: MTLBuffer, time: Float) {
    let pointer = buffer.contents().assumingMemoryBound(to: WeatherDropInstance.self)
    let size = SIMD2(Float(pointSize.width), Float(pointSize.height))
    for emitterIndex in scene.emitters.indices {
      WeatherRainSimulation.writeInstances(
        to: pointer.advanced(by: offsets[emitterIndex]),
        count: counts[emitterIndex],
        emitter: scene.emitters[emitterIndex],
        sceneSeed: scene.randomSeed,
        tileSeed: seed,
        time: time,
        pointSize: size
      )
    }
  }

  private static func roundedCapacity(_ required: Int) -> Int {
    var capacity = 1
    while capacity < required {
      capacity <<= 1
    }
    return capacity
  }
}

private struct WeatherRainPipelines {
  var background: MTLRenderPipelineState
  var drops: MTLRenderPipelineState
}

@MainActor
private enum WeatherRainPipelineCache {
  private static var cache: [UInt64: WeatherRainPipelines] = [:]

  static func pipelines(for device: MTLDevice) throws -> WeatherRainPipelines {
    if let cached = cache[device.registryID] { return cached }
    guard let shaderURL = Bundle.module.url(forResource: "WeatherRain", withExtension: "metal")
    else {
      throw WeatherRainRendererError.shaderResourceMissing
    }
    let source: String
    do {
      source = try String(contentsOf: shaderURL, encoding: .utf8)
    } catch {
      throw WeatherRainRendererError.shaderResourceUnreadable
    }
    let library: MTLLibrary
    do {
      library = try device.makeLibrary(source: source, options: nil)
    } catch {
      throw WeatherRainRendererError.shaderCompilationFailed
    }
    guard
      let backgroundVertex = library.makeFunction(name: "weatherBackgroundVertex"),
      let backgroundFragment = library.makeFunction(name: "weatherBackgroundFragment"),
      let dropVertex = library.makeFunction(name: "weatherDropVertex"),
      let dropFragment = library.makeFunction(name: "weatherDropFragment")
    else {
      throw WeatherRainRendererError.shaderFunctionMissing
    }

    let backgroundDescriptor = MTLRenderPipelineDescriptor()
    backgroundDescriptor.vertexFunction = backgroundVertex
    backgroundDescriptor.fragmentFunction = backgroundFragment
    backgroundDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm

    let dropDescriptor = MTLRenderPipelineDescriptor()
    dropDescriptor.vertexFunction = dropVertex
    dropDescriptor.fragmentFunction = dropFragment
    dropDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
    dropDescriptor.colorAttachments[0].isBlendingEnabled = true
    dropDescriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
    dropDescriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
    dropDescriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
    dropDescriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

    do {
      let pipelines = WeatherRainPipelines(
        background: try device.makeRenderPipelineState(descriptor: backgroundDescriptor),
        drops: try device.makeRenderPipelineState(descriptor: dropDescriptor)
      )
      cache[device.registryID] = pipelines
      return pipelines
    } catch {
      throw WeatherRainRendererError.pipelineCreationFailed
    }
  }
}

private enum WeatherRainRendererError: Error {
  case commandQueueUnavailable
  case shaderResourceMissing
  case shaderResourceUnreadable
  case shaderCompilationFailed
  case shaderFunctionMissing
  case pipelineCreationFailed
}
