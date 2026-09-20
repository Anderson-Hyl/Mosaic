import SwiftUI

struct PaperView: View {
  var topicID: UUID
  var title: String
  var initialBody: String
  var restoreNeedle: String
  var session: PaperSession
  var palette: ScenePalette
  var paperScrollEnabled: Bool
  var onPaperBounds: (CGRect) -> Void
  var onEditorFrame: (CGRect) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if !title.isEmpty {
        Text(title)
          .font(.system(.largeTitle, design: .serif).weight(.regular))
          .foregroundStyle(palette.ink)
          .padding(.horizontal, 44)
          .padding(.top, 48)
          .padding(.bottom, 8)
      }
      PaperEditorView(
        topicID: topicID,
        initialBody: initialBody,
        restoreNeedle: restoreNeedle,
        session: session,
        paperScrollEnabled: paperScrollEnabled,
        theme: palette.theme
      )
      .padding(.top, title.isEmpty ? 48 : 0)
      .onGeometryChange(for: CGRect.self) { proxy in
        proxy.frame(in: .named("writingScene"))
      } action: { frame in
        onEditorFrame(frame)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(palette.paper)
    .clipShape(
      RoundedRectangle(cornerRadius: WriteFieldControlTokens.Radius.nested, style: .continuous)
    )
    .shadow(color: palette.paperShadow, radius: 8, y: 2)
    .onGeometryChange(for: CGRect.self) { proxy in
      proxy.frame(in: .named("writingScene"))
    } action: { frame in
      onPaperBounds(frame)
    }
  }
}
