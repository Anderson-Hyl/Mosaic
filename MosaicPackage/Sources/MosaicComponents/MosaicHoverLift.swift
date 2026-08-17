import AppKit
import QuartzCore

@MainActor
public enum MosaicHoverLift {
  public static let distance: CGFloat = 1
  public static let duration: TimeInterval = 0.12

  public static func apply(to view: NSView, lifted: Bool) {
    view.wantsLayer = true
    let transform = lifted
      ? CATransform3DMakeTranslation(0, -distance, 0)
      : CATransform3DIdentity
    if let current = view.layer?.transform,
      CATransform3DEqualToTransform(current, transform)
    {
      return
    }
    CATransaction.begin()
    CATransaction.setAnimationDuration(duration)
    CATransaction.setAnimationTimingFunction(.init(name: .easeOut))
    view.layer?.transform = transform
    CATransaction.commit()
  }
}
