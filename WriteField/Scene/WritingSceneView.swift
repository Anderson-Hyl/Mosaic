import SwiftUI
import WriteFieldData

struct WritingSceneView: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.scenePhase) private var scenePhase
  @FetchAll(Topic.order(by: \.createdAt)) private var topics
  @FetchAll(Card.order(by: \.createdAt)) private var cards
  @State private var paperSession = PaperSession()
  @State private var selectedCardID: Card.ID?
  @State private var paperBounds: CGRect = .zero
  @State private var editorFrame: CGRect = .zero

  var body: some View {
    let palette = ScenePalette(colorScheme)
    GeometryReader { geometry in
      let layout = WritingSceneLayout(sceneSize: geometry.size)
      let paragraphFrame = paperSession.caretParagraph.frame(in: editorFrame)
      let surroundVisible =
        paragraphFrame.map { layout.cardsVisible(paragraph: $0, paper: paperBounds) } ?? false
      ZStack {
        palette.field
          .ignoresSafeArea()
        HStack(spacing: 0) {
          Spacer(minLength: 0)
          if let topic = topics.first {
            PaperView(
              topicID: topic.id,
              title: topic.title,
              initialBody: topic.body,
              session: paperSession,
              palette: palette,
              onPaperBounds: { paperBounds = $0 },
              onEditorFrame: { editorFrame = $0 }
            )
            .frame(width: layout.paperWidth)
            .padding(.vertical, layout.paperVerticalInset)
          }
          Spacer(minLength: 0)
        }
      }
      .coordinateSpace(.named("writingScene"))
      .overlay {
        if surroundVisible, let paragraphFrame {
          surroundOverlay(
            layout: layout,
            palette: palette,
            paragraphFrame: paragraphFrame
          )
        }
      }
    }
    #if os(macOS)
      .background(Color(nsColor: .windowBackgroundColor))
    #endif
    .task {
      await Topic.ensureS1Scene()
      attachSession()
    }
    .onChange(of: topics.first?.id) { _, _ in
      attachSession()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase != .active {
        paperSession.flush()
      }
    }
  }

  private func attachSession() {
    guard let topic = topics.first else { return }
    paperSession.attach(topicID: topic.id, persistedBody: topic.body)
  }

  @ViewBuilder
  private func surroundOverlay(
    layout: WritingSceneLayout,
    palette: ScenePalette,
    paragraphFrame: CGRect
  ) -> some View {
    let leftCard = leftCardFrame(layout: layout, paragraphMidY: paragraphFrame.midY)
    let rightCard = rightCardFrame(layout: layout, paragraphMidY: paragraphFrame.midY)
    ZStack(alignment: .topLeading) {
      SurroundWires(
        paper: paperBounds,
        paragraph: paragraphFrame,
        leftCard: leftCard,
        rightCard: rightCard,
        wire: palette.wire
      )
      EdgePort(palette: palette)
        .offset(x: paperBounds.minX - 3, y: paragraphFrame.midY - 3)
      EdgePort(palette: palette)
        .offset(x: paperBounds.maxX - 3, y: paragraphFrame.midY - 3)
      if let clip = cards.first(where: { $0.kind == .clip }) {
        SurroundCardView(
          card: clip,
          palette: palette,
          isSelected: selectedCardID == clip.id,
          onTap: { cardTapped(clip.id) }
        )
        .frame(width: layout.cardWidth, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .offset(x: leftCard.minX, y: leftCard.minY)
      }
      if let question = cards.first(where: { $0.kind == .question }) {
        SurroundCardView(
          card: question,
          palette: palette,
          isSelected: selectedCardID == question.id,
          onTap: { cardTapped(question.id) }
        )
        .frame(width: layout.cardWidth, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .offset(x: rightCard.minX, y: rightCard.minY)
      }
    }
  }

  private func leftCardFrame(layout: WritingSceneLayout, paragraphMidY: CGFloat) -> CGRect {
    CGRect(
      x: layout.leftCardX,
      y: layout.leftCardY(paragraphMidY: paragraphMidY),
      width: layout.cardWidth,
      height: layout.cardMinHeight
    )
  }

  private func rightCardFrame(layout: WritingSceneLayout, paragraphMidY: CGFloat) -> CGRect {
    CGRect(
      x: layout.rightCardX,
      y: layout.rightCardY(paragraphMidY: paragraphMidY),
      width: layout.cardWidth,
      height: layout.cardMinHeight
    )
  }

  private func cardTapped(_ id: Card.ID) {
    selectedCardID = selectedCardID == id ? nil : id
  }
}

#Preview("iPad landscape", traits: .fixedLayout(width: 1194, height: 834)) {
  let _ = prepareDependencies {
    try! $0.bootstrapDatabase()
    try! $0.defaultDatabase.write { db in
      _ = try Topic.ensureS1Scene(db: db)
    }
  }
  WritingSceneView()
}
