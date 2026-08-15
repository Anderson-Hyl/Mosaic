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
    WeatherRainLog.line("init seed=\(seed)")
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

  func setWeather(_ weather: RainTileConfiguration) {
    renderer?.setWeather(weather)
    applyAtmosphere(
      WeatherAtmosphere.look(for: weather.intensity, thunderstorm: weather.thunderstorm)
    )
    if metalView?.isPaused == true {
      metalView?.draw()
    }
  }

  func setIntensity(_ intensity: RainIntensity) {
    setWeather(
      RainTileConfiguration(intensity: intensity, thunderstorm: renderer?.thunderstorm ?? false)
    )
  }

  func setReduceMotionForTesting(_ reduceMotion: Bool?) {
    reduceMotionOverride = reduceMotion
    refreshAnimation()
  }

  var renderedParticleCount: Int { renderer?.particleCount ?? 0 }
  var preferredRainFramesPerSecond: Int { metalView?.preferredFramesPerSecond ?? 0 }
  var simulationTime: Float { renderer?.simulationTime ?? 0 }
  var rainIntensity: RainIntensity { renderer?.intensity ?? .standard }
  var thunderstorm: Bool { renderer?.thunderstorm ?? false }
  var weather: RainTileConfiguration {
    RainTileConfiguration(intensity: rainIntensity, thunderstorm: thunderstorm)
  }
  var atmosphere: WeatherAtmosphere {
    WeatherAtmosphere.look(for: rainIntensity, thunderstorm: thunderstorm)
  }
  var isUsingFallback: Bool { renderer == nil }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    WeatherRainLog.line(
      "viewDidMoveToWindow window=\(window != nil) hidden=\(isHiddenOrHasHiddenAncestor) bounds=\(bounds.size)"
    )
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
    if let metalView {
      WeatherRainLog.layout(
        bounds: bounds.size,
        metalFrame: metalView.frame.size,
        drawable: metalView.drawableSize,
        particles: renderer?.particleCount ?? 0
      )
    } else {
      WeatherRainLog.layout(
        bounds: bounds.size,
        metalFrame: .zero,
        drawable: .zero,
        particles: 0
      )
    }
  }

  public override var isFlipped: Bool { true }
  public override var isOpaque: Bool { true }
  public override func hitTest(_ point: NSPoint) -> NSView? { nil }

  private func installFallback() {
    fallbackGradient.startPoint = CGPoint(x: 0.5, y: 0)
    fallbackGradient.endPoint = CGPoint(x: 0.5, y: 1)
    layer?.addSublayer(fallbackGradient)

    fallbackVignette.type = .radial
    fallbackVignette.startPoint = CGPoint(x: 0.5, y: 0.5)
    fallbackVignette.endPoint = CGPoint(x: 1, y: 1)
    layer?.addSublayer(fallbackVignette)
    applyAtmosphere(WeatherAtmosphere.look(for: .standard))
  }

  private func applyAtmosphere(_ look: WeatherAtmosphere) {
    fallbackGradient.colors = [
      look.zenith.nsColor.cgColor,
      look.horizon.nsColor.cgColor,
    ]
    fallbackVignette.colors = [
      NSColor.clear.cgColor,
      NSColor.black.withAlphaComponent(CGFloat(look.vignette)).cgColor,
    ]
    metalView?.clearColor = look.horizon.clearColor
    layer?.backgroundColor = look.horizon.nsColor.cgColor
  }

  private func prepareMetal(seed: UInt64) {
    guard let device = MTLCreateSystemDefaultDevice() else {
      WeatherRainLog.line("prepareMetal failed: no Metal device — fallback only")
      return
    }
    WeatherRainLog.line("prepareMetal device=\(device.name)")
    do {
      let scene = try WeatherSceneResources.loadBuiltIn()
      WeatherRainLog.line(
        "scene emitters=\(scene.emitters.count) names=\(scene.emitters.map(\.cell.name))"
      )
      let renderer = try WeatherRainRenderer(device: device, scene: scene, seed: seed)
      let metalView = MTKView(frame: bounds, device: device)
      metalView.autoresizingMask = [.width, .height]
      metalView.colorPixelFormat = .bgra8Unorm
      metalView.framebufferOnly = true
      metalView.clearColor = WeatherAtmosphere.look(for: .standard).horizon.clearColor
      metalView.isPaused = true
      metalView.enableSetNeedsDisplay = true
      metalView.delegate = renderer
      addSubview(metalView)
      self.renderer = renderer
      self.metalView = metalView
      renderer.quality = quality(for: renderTier)
      WeatherRainLog.line("prepareMetal ok fallback=\(isUsingFallback)")
    } catch {
      WeatherRainLog.line("prepareMetal failed: \(error) — fallback only")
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
    WeatherRainLog.line(
      "refresh animate=\(shouldAnimate) wants=\(wantsAnimation) tier=\(renderTier) attached=\(attachedAndVisible) reduceMotion=\(reduceMotionOverride ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) paused=\(metalView.isPaused) fps=\(metalView.preferredFramesPerSecond) particles=\(renderer.particleCount)"
    )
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
    var cloudColor: SIMD4<Float>
    var effects: SIMD4<Float>
    var extras: SIMD4<Float>
    var lightning: SIMD4<Float>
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
  private var layoutIntensity: RainIntensity?
  private var layoutThunderstorm: Bool?
  private var lastTimestamp: CFTimeInterval?

  var quality: WeatherRenderQuality = .live {
    didSet {
      guard quality != oldValue else { return }
      rebuildLayoutIfNeeded(force: true)
    }
  }
  private(set) var intensity: RainIntensity = .standard
  private(set) var thunderstorm = false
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

  func setWeather(_ weather: RainTileConfiguration) {
    let intensityChanged = weather.intensity != intensity
    let stormChanged = weather.thunderstorm != thunderstorm
    guard intensityChanged || stormChanged else { return }
    intensity = weather.intensity
    thunderstorm = weather.thunderstorm
    rebuildLayoutIfNeeded(force: true)
  }

  func setIntensity(_ intensity: RainIntensity) {
    setWeather(RainTileConfiguration(intensity: intensity, thunderstorm: thunderstorm))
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
    guard let drawable = view.currentDrawable else {
      WeatherRainLog.skip("draw skipped: no currentDrawable size=\(view.drawableSize)")
      return
    }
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
    guard pointSize.width > 1, pointSize.height > 1 else {
      WeatherRainLog.skip("encode skipped: pointSize=\(pointSize)")
      return nil
    }
    rebuildLayoutIfNeeded(force: false)
    guard instanceBuffers.count == 3, let command = queue.makeCommandBuffer() else {
      WeatherRainLog.skip(
        "encode skipped: buffers=\(instanceBuffers.count) particles=\(particleCount)"
      )
      return nil
    }

    let buffer = instanceBuffers[bufferIndex]
    bufferIndex = (bufferIndex + 1) % instanceBuffers.count
    let visibility = writeInstances(to: buffer, time: time)
    WeatherRainLog.frame(
      time: time,
      pointSize: pointSize,
      particleCount: particleCount,
      onScreen: visibility.onScreen,
      opaque: visibility.opaque,
      active: isActive
    )

    let backgroundPass = MTLRenderPassDescriptor()
    backgroundPass.colorAttachments[0].texture = texture
    backgroundPass.colorAttachments[0].loadAction = .dontCare
    backgroundPass.colorAttachments[0].storeAction = .store
    guard let backgroundEncoder = command.makeRenderCommandEncoder(descriptor: backgroundPass)
    else {
      return nil
    }
    let look = WeatherAtmosphere.look(for: intensity, thunderstorm: thunderstorm)
    let flash = WeatherLightning.flash(
      at: time,
      tileSeed: seed,
      active: WeatherLightning.isActive(intensity: intensity, thunderstorm: thunderstorm)
    )
    let aspect = Float(pointSize.width / max(pointSize.height, 1))
    let field = Float((seed >> 11) & 0xFFFF) / 65_535
    var background = BackgroundUniforms(
      topColor: look.zenith,
      bottomColor: look.horizon,
      cloudColor: look.cloud,
      effects: SIMD4(look.vignette, look.coverage, time, look.thickness),
      extras: SIMD4(aspect, field, look.cloudHeight, look.mist),
      lightning: SIMD4(flash.intensity, flash.originX, flash.boltSeed, flash.intensity > 0 ? 1 : 0)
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
      var drop = look.tintedDrop(base: scene.emitters[emitterIndex].cell.color.vector)
      let lift = 1 + flash.intensity * 0.55
      drop = SIMD4(min(1, drop.x * lift), min(1, drop.y * lift), min(1, drop.z * lift), drop.w)
      var layer = LayerUniforms(color: drop)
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
    guard force || layoutQuality != quality || layoutIntensity != intensity
      || layoutThunderstorm != thunderstorm
    else { return }
    let size = SIMD2(Float(pointSize.width), Float(pointSize.height))
    var nextOffset = 0
    for emitterIndex in scene.emitters.indices {
      offsets[emitterIndex] = nextOffset
      let count = WeatherRainSimulation.particleCount(
        for: scene.emitters[emitterIndex].cell,
        pointSize: size,
        quality: quality,
        intensity: intensity,
        thunderstorm: thunderstorm
      )
      counts[emitterIndex] = count
      nextOffset += count
    }
    particleCount = nextOffset
    layoutQuality = quality
    layoutIntensity = intensity
    layoutThunderstorm = thunderstorm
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

  @discardableResult
  private func writeInstances(to buffer: MTLBuffer, time: Float) -> (
    onScreen: Int,
    opaque: Int
  ) {
    let pointer = buffer.contents().assumingMemoryBound(to: WeatherDropInstance.self)
    let size = SIMD2(Float(pointSize.width), Float(pointSize.height))
    var onScreen = 0
    var opaque = 0
    for emitterIndex in scene.emitters.indices {
      WeatherRainSimulation.writeInstances(
        to: pointer.advanced(by: offsets[emitterIndex]),
        count: counts[emitterIndex],
        emitter: scene.emitters[emitterIndex],
        sceneSeed: scene.randomSeed,
        tileSeed: seed,
        time: time,
        pointSize: size,
        intensity: intensity,
        thunderstorm: thunderstorm
      )
      let start = pointer.advanced(by: offsets[emitterIndex])
      for index in 0..<counts[emitterIndex] {
        let instance = start[index]
        if instance.opacity > 0.05 { opaque += 1 }
        if instance.position.y + instance.size.y > 0, instance.position.y < size.y,
          instance.position.x + instance.size.x > 0, instance.position.x < size.x
        {
          onScreen += 1
        }
      }
    }
    return (onScreen, opaque)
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
    let library = try WeatherRainShaders.makeLibrary(device: device)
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

@MainActor
enum WeatherRainShaders {
  static func makeLibrary(device: MTLDevice) throws -> MTLLibrary {
    let bundle = Bundle.module
    let sourceURL = bundle.url(forResource: "WeatherRain", withExtension: "metal")
    let metallibURL = bundle.url(forResource: "default", withExtension: "metallib")
    WeatherRainLog.line("shader bundle=\(bundle.bundlePath)")
    WeatherRainLog.line("shader metalSource=\(sourceURL?.path ?? "nil")")
    WeatherRainLog.line("shader defaultMetallib=\(metallibURL?.path ?? "nil")")

    do {
      let library = try device.makeDefaultLibrary(bundle: bundle)
      let hasDrop = library.makeFunction(name: "weatherDropVertex") != nil
      WeatherRainLog.line("shader makeDefaultLibrary ok hasDropVertex=\(hasDrop)")
      if hasDrop { return library }
    } catch {
      WeatherRainLog.line("shader makeDefaultLibrary failed: \(error)")
    }

    guard let sourceURL else {
      WeatherRainLog.line("shader old source path missing — this is the Xcode-app failure")
      throw WeatherRainRendererError.shaderResourceMissing
    }
    let source: String
    do {
      source = try String(contentsOf: sourceURL, encoding: .utf8)
    } catch {
      WeatherRainLog.line("shader source unreadable: \(error)")
      throw WeatherRainRendererError.shaderResourceUnreadable
    }
    do {
      let library = try device.makeLibrary(source: source, options: nil)
      WeatherRainLog.line("shader compiled from copied .metal source")
      return library
    } catch {
      WeatherRainLog.line("shader compilation failed: \(error)")
      throw WeatherRainRendererError.shaderCompilationFailed
    }
  }
}

@MainActor
enum WeatherRainLog {
  static let url = URL(fileURLWithPath: "/tmp/mosaic-weather-rain.log")

  private static var lastLayoutSignature = ""
  private static var frameCount = 0
  private static var lastFrameLog: CFTimeInterval = 0

  static func line(_ message: String) {
    let stamped = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    NSLog("[WeatherRain] %@", message)
    guard let data = stamped.data(using: .utf8) else { return }
    if FileManager.default.fileExists(atPath: url.path) {
      guard let handle = try? FileHandle(forWritingTo: url) else { return }
      defer { try? handle.close() }
      _ = try? handle.seekToEnd()
      try? handle.write(contentsOf: data)
    } else {
      try? data.write(to: url)
    }
  }

  static func layout(bounds: CGSize, metalFrame: CGSize, drawable: CGSize, particles: Int) {
    let signature =
      "\(Int(bounds.width))x\(Int(bounds.height))/\(Int(metalFrame.width))x\(Int(metalFrame.height))/\(Int(drawable.width))x\(Int(drawable.height))/\(particles)"
    guard signature != lastLayoutSignature else { return }
    lastLayoutSignature = signature
    line(
      "layout bounds=\(bounds) metalFrame=\(metalFrame) drawable=\(drawable) particles=\(particles)"
    )
  }

  static func skip(_ message: String) {
    guard shouldLogFrame() else { return }
    line(message)
  }

  static func frame(
    time: Float,
    pointSize: CGSize,
    particleCount: Int,
    onScreen: Int,
    opaque: Int,
    active: Bool
  ) {
    guard shouldLogFrame() else { return }
    line(
      "frame #\(frameCount) time=\(String(format: "%.2f", time)) size=\(pointSize) particles=\(particleCount) onScreen=\(onScreen) opaque=\(opaque) active=\(active)"
    )
  }

  private static func shouldLogFrame() -> Bool {
    frameCount += 1
    let now = CACurrentMediaTime()
    guard frameCount <= 3 || now - lastFrameLog > 2 else { return false }
    lastFrameLog = now
    return true
  }
}

extension SIMD4 where Scalar == Float {
  var nsColor: NSColor {
    NSColor(srgbRed: CGFloat(x), green: CGFloat(y), blue: CGFloat(z), alpha: CGFloat(w))
  }

  var clearColor: MTLClearColor {
    MTLClearColorMake(Double(x), Double(y), Double(z), Double(w))
  }
}

enum WeatherRainRendererError: Error {
  case commandQueueUnavailable
  case shaderResourceMissing
  case shaderResourceUnreadable
  case shaderCompilationFailed
  case shaderFunctionMissing
  case pipelineCreationFailed
}
