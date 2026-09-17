import SwiftUI
import WriteFieldData

struct SurroundCardView: View {
  var card: Card
  var palette: ScenePalette
  var isSelected: Bool
  var onTap: () -> Void

  var body: some View {
    Button(action: onTap) {
      VStack(alignment: .leading, spacing: 6) {
        Text(kindLabel)
          .font(.system(size: 10, weight: .semibold, design: .monospaced))
          .tracking(0.8)
          .textCase(.uppercase)
          .opacity(0.7)
        Text(card.title)
          .font(.body.weight(.semibold))
        if !card.body.isEmpty {
          Text(card.body)
            .font(.subheadline)
            .opacity(0.75)
        }
      }
      .foregroundStyle(palette.ink)
      .padding(14)
      .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
      .background(palette.cardFill(for: card.kind), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .stroke(palette.ink.opacity(isSelected ? 0.45 : 0), lineWidth: 2)
      }
      .shadow(color: palette.ink.opacity(0.12), radius: 12, y: 8)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(.isButton)
  }

  private var kindLabel: String {
    switch card.kind {
    case .clip:
      "周围 · 资料"
    case .question:
      "周围 · 问题"
    default:
      "周围"
    }
  }
}
