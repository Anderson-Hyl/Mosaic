import SwiftUI

struct SurroundWires: View {
  var paper: CGRect
  var paragraph: CGRect
  var leftCard: CGRect
  var rightCard: CGRect
  var wire: Color

  var body: some View {
    Canvas { context, _ in
      stroke(
        context: context,
        from: CGPoint(x: paper.minX, y: paragraph.midY),
        to: CGPoint(x: leftCard.maxX, y: leftCard.midY)
      )
      stroke(
        context: context,
        from: CGPoint(x: paper.maxX, y: paragraph.midY),
        to: CGPoint(x: rightCard.minX, y: rightCard.midY)
      )
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .allowsHitTesting(false)
  }

  private func stroke(context: GraphicsContext, from: CGPoint, to: CGPoint) {
    var path = Path()
    path.move(to: from)
    let dx = to.x - from.x
    path.addCurve(
      to: to,
      control1: CGPoint(x: from.x + dx * 0.45, y: from.y),
      control2: CGPoint(x: to.x - dx * 0.18, y: to.y)
    )
    context.stroke(path, with: .color(wire), lineWidth: 1)
  }
}

struct EdgePort: View {
  var palette: ScenePalette

  var body: some View {
    Circle()
      .fill(palette.accent.opacity(0.85))
      .frame(width: 6, height: 6)
      .allowsHitTesting(false)
  }
}
