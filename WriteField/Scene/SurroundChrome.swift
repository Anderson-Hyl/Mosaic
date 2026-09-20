import SwiftUI
import WriteFieldData

struct CircuitWireSpec: Equatable {
  var port: CGPoint
  var cardFrame: CGRect
  var color: Color
}

struct SurroundWires: View {
  var wires: [CircuitWireSpec]
  var preview: CircuitWireSpec?

  var body: some View {
    Canvas { context, _ in
      for wire in wires {
        CircuitWireDrawing.stroke(
          port: wire.port,
          card: wire.cardFrame,
          in: context,
          color: wire.color
        )
      }
      if let preview {
        CircuitWireDrawing.stroke(
          port: preview.port,
          card: preview.cardFrame,
          in: context,
          color: preview.color,
          lineWidth: 1.75
        )
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .allowsHitTesting(false)
  }
}

struct EdgePort: View {
  var palette: ScenePalette
  var linked: Bool = false

  var body: some View {
    Circle()
      .fill(linked ? palette.accent : palette.accent.opacity(0.85))
      .frame(width: linked ? 8 : 6, height: linked ? 8 : 6)
      .allowsHitTesting(false)
  }
}

/// Visible port + finger-sized hit target outside the manuscript gutter.
struct SidePullHandle: View {
  var side: SurroundSide
  var palette: ScenePalette
  var linked: Bool
  var onChanged: (CGPoint) -> Void
  var onEnded: (CGPoint) -> Void

  private let hitSize = WriteFieldControlTokens.hitArea

  var body: some View {
    ZStack {
      Color.clear
        .frame(width: hitSize, height: hitSize)
        .contentShape(Rectangle())
      EdgePort(palette: palette, linked: linked)
    }
    .gesture(
      DragGesture(minimumDistance: 4, coordinateSpace: .named("writingScene"))
        .onChanged { onChanged($0.location) }
        .onEnded { onEnded($0.location) }
    )
    .accessibilityLabel(side == .left ? "从左侧拉线" : "从右侧拉线")
    .accessibilityAddTraits(.isButton)
  }
}
