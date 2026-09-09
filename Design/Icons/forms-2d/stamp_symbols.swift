import AppKit
import Foundation

struct Job {
  var file: String
  var symbol: String
  var hex: String
}

let jobs = [
  Job(file: "agent-claude.png", symbol: "sparkle", hex: "D97757"),
  Job(file: "agent-codex.png", symbol: "chevron.left.forwardslash.chevron.right", hex: "10A37F"),
  Job(file: "agent-grok.png", symbol: "bolt", hex: "F2F5FA"),
]

func color(_ hex: String) -> NSColor {
  let n = UInt32(hex, radix: 16) ?? 0
  let r = CGFloat((n >> 16) & 0xFF) / 255
  let g = CGFloat((n >> 8) & 0xFF) / 255
  let b = CGFloat(n & 0xFF) / 255
  return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

func stamp(symbol: String, hex: String, canvas: CGFloat = 256, scale: CGFloat = 4) -> Data {
  guard let base = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) else {
    fputs("missing symbol \(symbol)\n", stderr)
    exit(1)
  }
  let config = NSImage.SymbolConfiguration(pointSize: canvas * 0.62, weight: .medium)
  guard let img = base.withSymbolConfiguration(config) else {
    fputs("config failed \(symbol)\n", stderr)
    exit(1)
  }
  let px = Int(canvas * scale)
  guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: px,
    pixelsHigh: px,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
  ) else {
    exit(1)
  }
  rep.size = NSSize(width: canvas, height: canvas)
  NSGraphicsContext.saveGraphicsState()
  guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { exit(1) }
  NSGraphicsContext.current = ctx
  ctx.imageInterpolation = .high
  let cg = ctx.cgContext
  cg.setFillColor(NSColor.clear.cgColor)
  cg.fill(CGRect(x: 0, y: 0, width: canvas, height: canvas))
  let size = img.size
  var draw = NSRect(
    x: (canvas - size.width) / 2,
    y: (canvas - size.height) / 2,
    width: size.width,
    height: size.height
  )
  guard let mask = img.cgImage(forProposedRect: &draw, context: ctx, hints: nil) else {
    fputs("cgImage failed \(symbol)\n", stderr)
    exit(1)
  }
  cg.saveGState()
  cg.translateBy(x: 0, y: canvas)
  cg.scaleBy(x: 1, y: -1)
  let flipped = CGRect(x: draw.origin.x, y: canvas - draw.origin.y - draw.height, width: draw.width, height: draw.height)
  cg.clip(to: flipped, mask: mask)
  cg.setFillColor(color(hex).cgColor)
  cg.fill(flipped)
  cg.restoreGState()
  NSGraphicsContext.restoreGraphicsState()
  guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
  return png
}

let dest = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
for job in jobs {
  let data = stamp(symbol: job.symbol, hex: job.hex)
  try data.write(to: dest.appendingPathComponent(job.file))
}
