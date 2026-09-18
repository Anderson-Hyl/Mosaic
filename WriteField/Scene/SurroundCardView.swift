import SwiftUI
import WriteFieldData

struct SurroundCardView: View {
  var card: Card
  var palette: ScenePalette
  var isSelected: Bool
  var onTap: () -> Void

  var body: some View {
    Button(action: onTap) {
      HStack(alignment: .top, spacing: 8) {
        RoundedRectangle(cornerRadius: 1)
          .fill(palette.kindMark(for: card.kind))
          .frame(width: 2)
          .padding(.vertical, 1)
        VStack(alignment: .leading, spacing: 4) {
          Text(kindLabel)
            .font(.caption2)
            .foregroundStyle(palette.kindMark(for: card.kind).opacity(0.9))
          Text(card.title)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(palette.ink)
          if !card.body.isEmpty {
            Text(card.body)
              .font(.caption)
              .foregroundStyle(palette.dim)
          }
        }
      }
      .padding(.leading, 8)
      .padding(.trailing, 12)
      .padding(.vertical, 10)
      .frame(minHeight: 72, alignment: .topLeading)
      .fixedSize(horizontal: false, vertical: true)
      .background(palette.cardFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .stroke(isSelected ? palette.accent.opacity(0.7) : palette.cardStroke, lineWidth: 1)
      }
      .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(.isButton)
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
