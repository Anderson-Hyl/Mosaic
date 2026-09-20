import SwiftUI
import WriteFieldData

struct SurroundCardView: View {
  var card: Card
  var palette: ScenePalette
  var isSelected: Bool
  var maxHeight: CGFloat
  var onTap: () -> Void
  var onMoveChanged: (CGPoint) -> Void
  var onMoveEnded: (CGPoint) -> Void

  var body: some View {
    ViewThatFits(in: .vertical) {
      compactCard
      overflowingCard
    }
    .frame(maxHeight: maxHeight, alignment: .top)
    .onTapGesture(perform: onTap)
    .accessibilityAddTraits(.isButton)
  }

  private var compactCard: some View {
    cardStack
      .modifier(cardSurface(sizesToContent: true))
      .contentShape(Rectangle())
      .gesture(moveGesture)
  }

  private var overflowingCard: some View {
    HStack(alignment: .top, spacing: WriteFieldControlTokens.Spacing.related) {
      kindBar
      VStack(alignment: .leading, spacing: WriteFieldControlTokens.Spacing.compact) {
        chrome
          .contentShape(Rectangle())
          .highPriorityGesture(moveGesture)
        ScrollView {
          bodyText
        }
        .scrollBounceBehavior(.basedOnSize)
      }
    }
    .modifier(cardSurface(sizesToContent: false))
    .frame(maxHeight: maxHeight, alignment: .top)
  }

  private func cardSurface(sizesToContent: Bool) -> SurroundCardSurface {
    SurroundCardSurface(
      palette: palette,
      isSelected: isSelected,
      sizesToContent: sizesToContent
    )
  }

  private var cardStack: some View {
    HStack(alignment: .top, spacing: WriteFieldControlTokens.Spacing.related) {
      kindBar
      VStack(alignment: .leading, spacing: WriteFieldControlTokens.Spacing.compact) {
        chrome
        bodyText
      }
    }
  }

  private var chrome: some View {
    VStack(alignment: .leading, spacing: WriteFieldControlTokens.Spacing.compact) {
      Text(kindLabel)
        .font(.caption2)
        .foregroundStyle(palette.kindMark(for: card.kind).opacity(0.9))
      Text(card.title)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(palette.ink)
    }
  }

  @ViewBuilder
  private var bodyText: some View {
    if !card.body.isEmpty {
      Text(card.body)
        .font(.caption)
        .foregroundStyle(palette.dim)
    }
  }

  private var kindBar: some View {
    RoundedRectangle(cornerRadius: 1)
      .fill(palette.kindMark(for: card.kind))
      .frame(width: 2)
      .padding(.vertical, 1)
  }

  /// Window-space pointer. Named scene space was not resolving from the card
  /// (logs showed origin ≈ (41, 6) — local to the 220×72 card).
  /// Mosaic: `delta = pointer − dragStart` in a space the moving tile does not own.
  private var moveGesture: some Gesture {
    DragGesture(minimumDistance: 8, coordinateSpace: .global)
      .onChanged { onMoveChanged($0.location) }
      .onEnded { onMoveEnded($0.location) }
  }

  private var kindLabel: String {
    switch card.kind {
    case .clip:
      "资料"
    case .question:
      "问题"
    default:
      "笔记"
    }
  }
}

private struct SurroundCardSurface: ViewModifier {
  var palette: ScenePalette
  var isSelected: Bool
  var sizesToContent: Bool

  func body(content: Content) -> some View {
    Group {
      if sizesToContent {
        padded(content).fixedSize(horizontal: false, vertical: true)
      } else {
        padded(content)
      }
    }
    .background(
      palette.cardFill,
      in: RoundedRectangle(cornerRadius: WriteFieldControlTokens.Radius.card, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: WriteFieldControlTokens.Radius.card, style: .continuous)
        .stroke(isSelected ? palette.accent.opacity(0.38) : palette.cardStroke, lineWidth: 1)
    }
    .shadow(
      color: palette.cardShadow,
      radius: 3,
      y: 1
    )
  }

  private func padded(_ content: Content) -> some View {
    content
      .padding(.leading, WriteFieldControlTokens.Spacing.related)
      .padding(.trailing, WriteFieldControlTokens.Spacing.group)
      .padding(.vertical, 10)
      .frame(minHeight: 72, alignment: .topLeading)
  }
}
