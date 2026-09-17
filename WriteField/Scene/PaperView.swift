import SwiftUI

struct PaperView: View {
  var title: String
  var paragraphs: [PaperParagraph]
  var currentParagraphID: PaperParagraph.ID?
  var palette: ScenePalette
  var onParagraphTap: (PaperParagraph.ID) -> Void
  var onPaperBounds: (CGRect) -> Void
  var onParagraphFrame: (PaperParagraph.ID, CGRect) -> Void

  var body: some View {
    ScrollView(.vertical, showsIndicators: true) {
      VStack(alignment: .leading, spacing: 14) {
        if !title.isEmpty {
          Text(title)
            .font(.title.weight(.semibold))
            .foregroundStyle(palette.ink)
            .padding(.bottom, 4)
        }
        ForEach(paragraphs) { paragraph in
          let isCurrent = paragraph.id == currentParagraphID
          Text(paragraph.text)
            .font(.body)
            .foregroundStyle(isCurrent ? palette.ink : palette.dim)
            .lineSpacing(6)
            .padding(.horizontal, isCurrent ? 8 : 0)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
              if isCurrent {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                  .fill(palette.currentParagraph)
              }
            }
            .contentShape(Rectangle())
            .onTapGesture {
              onParagraphTap(paragraph.id)
            }
            .onGeometryChange(for: CGRect.self) { proxy in
              proxy.frame(in: .named("writingScene"))
            } action: { frame in
              onParagraphFrame(paragraph.id, frame)
            }
        }
      }
      .padding(28)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .scrollBounceBehavior(.basedOnSize)
    .background(palette.paper)
    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    .shadow(color: palette.ink.opacity(0.10), radius: 20, y: 10)
    .onGeometryChange(for: CGRect.self) { proxy in
      proxy.frame(in: .named("writingScene"))
    } action: { frame in
      onPaperBounds(frame)
    }
  }
}
