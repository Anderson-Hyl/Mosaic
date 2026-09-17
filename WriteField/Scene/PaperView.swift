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
            .font(.system(.largeTitle, design: .serif).weight(.regular))
            .foregroundStyle(palette.ink)
            .padding(.bottom, 12)
        }
        ForEach(paragraphs) { paragraph in
          let isCurrent = paragraph.id == currentParagraphID
          Text(paragraph.text)
            .font(.system(.body, design: .serif))
            .foregroundStyle(palette.ink)
            .lineSpacing(8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .leading) {
              if isCurrent {
                RoundedRectangle(cornerRadius: 1)
                  .fill(palette.accent.opacity(0.85))
                  .frame(width: 2)
                  .offset(x: -14)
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
      .padding(.horizontal, 44)
      .padding(.vertical, 48)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .scrollBounceBehavior(.basedOnSize)
    .background(palette.paper)
    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
    .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
    .onGeometryChange(for: CGRect.self) { proxy in
      proxy.frame(in: .named("writingScene"))
    } action: { frame in
      onPaperBounds(frame)
    }
  }
}
