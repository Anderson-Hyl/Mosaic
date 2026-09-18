import IssueReporting
import SwiftUI
import WriteFieldData

struct WritingSceneView: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.scenePhase) private var scenePhase
  @Dependency(\.defaultDatabase) private var database
  @FetchAll(Topic.order(by: \.createdAt)) private var topics
  @FetchAll(Card.order(by: \.createdAt)) private var cards
  @State private var paperSession = PaperSession()
  @State private var selectedCardID: Card.ID?
  @State private var paperBounds: CGRect = .zero
  @State private var editorFrame: CGRect = .zero
  @State private var movingCardID: Card.ID?
  @State private var movingTranslation: CGSize = .zero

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
              paperScrollEnabled: movingCardID == nil,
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
          .onDisappear {
            movingCardID = nil
            movingTranslation = .zero
          }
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
    let leftCard = placedFrame(
      card: cards.first(where: { $0.kind == .clip }),
      side: .left,
      layout: layout,
      paragraphMidY: paragraphFrame.midY
    )
    let rightCard = placedFrame(
      card: cards.first(where: { $0.kind == .question }),
      side: .right,
      layout: layout,
      paragraphMidY: paragraphFrame.midY
    )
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
        surroundCard(
          clip,
          side: .left,
          frame: leftCard,
          layout: layout,
          palette: palette,
          paragraphMidY: paragraphFrame.midY
        )
      }
      if let question = cards.first(where: { $0.kind == .question }) {
        surroundCard(
          question,
          side: .right,
          frame: rightCard,
          layout: layout,
          palette: palette,
          paragraphMidY: paragraphFrame.midY
        )
      }
    }
  }

  private func surroundCard(
    _ card: Card,
    side: SurroundSide,
    frame: CGRect,
    layout: WritingSceneLayout,
    palette: ScenePalette,
    paragraphMidY: CGFloat
  ) -> some View {
    SurroundCardView(
      card: card,
      palette: palette,
      isSelected: selectedCardID == card.id,
      maxHeight: layout.maxCardHeight,
      onTap: { cardTapped(card.id) },
      onMoveChanged: { translation in
        moveChanged(card.id, translation: translation)
      },
      onMoveEnded: { translation in
        moveEnded(
          card,
          side: side,
          layout: layout,
          paragraphMidY: paragraphMidY,
          translation: translation
        )
      }
    )
    .frame(width: layout.cardWidth, alignment: .topLeading)
    .offset(x: frame.minX, y: frame.minY)
  }

  private func placedFrame(
    card: Card?,
    side: SurroundSide,
    layout: WritingSceneLayout,
    paragraphMidY: CGFloat
  ) -> CGRect {
    let translation = card.flatMap { $0.id == movingCardID ? movingTranslation : nil } ?? .zero
    return layout.cardFrame(
      side: side,
      paragraphMidY: paragraphMidY,
      storedX: card?.x,
      storedY: card?.y,
      translation: translation,
      paper: paperBounds,
      clampVertically: card?.id == movingCardID
    )
  }

  private func moveChanged(_ id: Card.ID, translation: CGSize) {
    movingCardID = id
    movingTranslation = translation
  }

  private func moveEnded(
    _ card: Card,
    side: SurroundSide,
    layout: WritingSceneLayout,
    paragraphMidY: CGFloat,
    translation: CGSize
  ) {
    let stored = layout.storedOffset(
      side: side,
      paragraphMidY: paragraphMidY,
      storedX: card.x,
      storedY: card.y,
      translation: translation,
      paper: paperBounds
    )
    withErrorReporting {
      try database.write { db in
        try Card.updatePlacement(id: card.id, x: stored.x, y: stored.y, db: db)
      }
    }
    movingCardID = nil
    movingTranslation = .zero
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
