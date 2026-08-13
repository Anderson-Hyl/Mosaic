import AppKit
import Metal

@MainActor
public final class WeatherRainView: NSView {
  public var isAnimating: Bool { displayLink != nil }

  private let metalLayer = CAMetalLayer()
  private var device: MTLDevice?
  private var queue: MTLCommandQueue?
  private var pipeline: MTLRenderPipelineState?
  private var displayLink: CADisplayLink?
  private var startTime: CFTimeInterval?
  private var wantsAnimation = true

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.backgroundColor = NSColor(srgbRed: 0.05, green: 0.07, blue: 0.10, alpha: 1).cgColor
    metalLayer.pixelFormat = .bgra8Unorm
    metalLayer.framebufferOnly = true
    layer?.addSublayer(metalLayer)
    prepareMetal()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func setAnimating(_ animating: Bool) {
    wantsAnimation = animating
    refresh()
  }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    metalLayer.contentsScale = window?.backingScaleFactor ?? 2
    refresh()
  }

  public override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    metalLayer.frame = bounds
    CATransaction.commit()
  }

  public override var isFlipped: Bool { true }
  public override var isOpaque: Bool { true }
  public override func hitTest(_ point: NSPoint) -> NSView? { nil }

  private func refresh() {
    let shouldRun = wantsAnimation && window != nil && !isHiddenOrHasHiddenAncestor
    if shouldRun {
      startDisplayLink()
    } else {
      stopDisplayLink()
    }
  }

  private func prepareMetal() {
    guard let device = MTLCreateSystemDefaultDevice() else { return }
    self.device = device
    metalLayer.device = device
    queue = device.makeCommandQueue()
    let options = MTLCompileOptions()
    guard
      let library = try? device.makeLibrary(source: Self.shaderSource, options: options),
      let vertex = library.makeFunction(name: "weatherRainVertex"),
      let fragment = library.makeFunction(name: "weatherRainFragment")
    else { return }
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = vertex
    descriptor.fragmentFunction = fragment
    descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
    pipeline = try? device.makeRenderPipelineState(descriptor: descriptor)
  }

  private func startDisplayLink() {
    guard displayLink == nil else { return }
    startTime = nil
    let link = displayLink(target: self, selector: #selector(step(_:)))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
    link.add(to: .main, forMode: .common)
    displayLink = link
  }

  private func stopDisplayLink() {
    displayLink?.invalidate()
    displayLink = nil
    startTime = nil
  }

  @objc private func step(_ link: CADisplayLink) {
    if startTime == nil { startTime = link.timestamp }
    draw(time: Float(link.timestamp - (startTime ?? link.timestamp)))
  }

  private func draw(time: Float) {
    guard
      let pipeline,
      let queue,
      bounds.width > 1,
      bounds.height > 1
    else { return }
    metalLayer.drawableSize = CGSize(
      width: bounds.width * metalLayer.contentsScale,
      height: bounds.height * metalLayer.contentsScale
    )
    guard let drawable = metalLayer.nextDrawable() else { return }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = drawable.texture
    pass.colorAttachments[0].loadAction = .dontCare
    pass.colorAttachments[0].storeAction = .store
    guard
      let command = queue.makeCommandBuffer(),
      let encoder = command.makeRenderCommandEncoder(descriptor: pass)
    else { return }
    var uniforms = Uniforms(
      time: time,
      width: Float(metalLayer.drawableSize.width),
      height: Float(metalLayer.drawableSize.height)
    )
    encoder.setRenderPipelineState(pipeline)
    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
    command.present(drawable)
    command.commit()
  }

  private struct Uniforms {
    var time: Float
    var width: Float
    var height: Float
    var _pad: Float = 0
  }

  private static let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
  float time;
  float width;
  float height;
  float pad;
};

struct VertexOut {
  float4 position [[position]];
  float2 uv;
};

vertex VertexOut weatherRainVertex(uint vid [[vertex_id]], constant Uniforms &u [[buffer(0)]]) {
  float2 positions[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
  float2 p = positions[vid];
  VertexOut out;
  out.position = float4(p, 0.0, 1.0);
  out.uv = float2((p.x + 1.0) * 0.5, 1.0 - (p.y + 1.0) * 0.5);
  return out;
}

float hash12(float2 p) {
  float3 p3 = fract(float3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

float rainLayer(float2 uv, float time, float cols, float speed, float thickness, float tilt) {
  uv.x += uv.y * tilt;
  float2 grid = float2(cols, cols * 0.35);
  float2 p = uv * grid;
  p.y += time * speed * grid.y;
  float2 id = floor(p);
  float2 f = fract(p);
  float n = hash12(id);
  if (n < 0.42) { return 0.0; }
  float x = 0.5 + (n - 0.71) * 0.42;
  float w = thickness * (0.45 + n * 0.7);
  float streak = exp(-pow((f.x - x) / max(w, 0.0008), 2.0));
  float head = smoothstep(0.0, 0.08, f.y) * smoothstep(1.0, 0.18, f.y);
  float tail = pow(saturate(1.0 - f.y), 1.6);
  return streak * (0.35 * tail + 0.9 * head) * (0.35 + n);
}

fragment half4 weatherRainFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
  float2 uv = in.uv;
  float aspect = u.width / max(u.height, 1.0);
  float2 p = float2(uv.x * aspect, uv.y);
  float t = u.time;
  float rain = 0.0;
  rain += rainLayer(p, t, 72.0, 0.55, 0.010, 0.10) * 0.22;
  rain += rainLayer(p + 7.3, t, 44.0, 0.95, 0.012, 0.12) * 0.40;
  rain += rainLayer(p + 19.1, t, 26.0, 1.55, 0.015, 0.14) * 0.70;
  rain += rainLayer(p + 3.7, t, 13.0, 2.35, 0.018, 0.16) * 1.15;
  float3 sky = mix(float3(0.035, 0.05, 0.075), float3(0.09, 0.12, 0.16), pow(uv.y, 1.35));
  float mist = rainLayer(p * 1.7, t * 0.35, 90.0, 0.28, 0.03, 0.08) * 0.12;
  float3 col = sky + (rain + mist) * float3(0.78, 0.86, 0.98);
  return half4(half3(col), 1.0);
}
"""
}
