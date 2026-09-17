import SwiftUI
import WriteFieldData

struct WritingSceneView: View {
  @Environment(\.colorScheme) private var colorScheme
  @FetchAll(Topic.order(by: \.createdAt)) private var topics
  @FetchAll(Card.order(by: \.createdAt)) private var cards
  @State private var currentParagraphID: PaperParagraph.ID?
  @State private var selectedCardID: Card.ID?
  @State private var paragraphFrames: [Int: CGRect] = [:]
  @State private var paperBounds: CGRect = .zero

  var body: some View {
    let palette = ScenePalette(colorScheme)
    GeometryReader { geometry in
      let layout = WritingSceneLayout(sceneSize: geometry.size)
      let paragraphs = paperParagraphs
      let currentID = resolvedCurrentParagraphID(in: paragraphs)
      let paragraphFrame = currentID.flatMap { paragraphFrames[$0] }
      let surroundVisible =
        paragraphFrame.map { layout.cardsVisible(paragraph: $0, paper: paperBounds) } ?? false
      ZStack {
        palette.field
          .ignoresSafeArea()
        HStack(spacing: 0) {
          Spacer(minLength: 0)
          if let topic = topics.first {
            PaperView(
              title: topic.title,
              paragraphs: paragraphs,
              currentParagraphID: currentID,
              palette: palette,
              onParagraphTap: { paragraphTapped($0) },
              onPaperBounds: { paperBounds = $0 },
              onParagraphFrame: { id, frame in
                paragraphFrames[id] = frame
              }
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
      .onAppear {
        if currentParagraphID == nil {
          currentParagraphID = defaultParagraphID(in: paragraphs)
        }
      }
      .onChange(of: paragraphs) { _, newParagraphs in
        if currentParagraphID == nil || !newParagraphs.contains(where: { $0.id == currentParagraphID }) {
          currentParagraphID = defaultParagraphID(in: newParagraphs)
        }
      }
    }
    #if os(macOS)
      .background(Color(nsColor: .windowBackgroundColor))
    #endif
    .task {
      await Topic.ensureS1Scene()
    }
  }

  private var paperParagraphs: [PaperParagraph] {
    guard let body = topics.first?.body else { return [] }
    return Manuscript.paragraphs(in: body).enumerated().map { index, text in
      PaperParagraph(id: index, text: text)
    }
  }

  private func resolvedCurrentParagraphID(in paragraphs: [PaperParagraph]) -> PaperParagraph.ID? {
    if let currentParagraphID, paragraphs.contains(where: { $0.id == currentParagraphID }) {
      return currentParagraphID
    }
    return defaultParagraphID(in: paragraphs)
  }

  private func defaultParagraphID(in paragraphs: [PaperParagraph]) -> PaperParagraph.ID? {
    paragraphs.first { $0.text.contains(S1Demo.currentParagraphNeedle) }?.id
      ?? paragraphs.dropFirst(2).first?.id
      ?? paragraphs.first?.id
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

  private func paragraphTapped(_ id: PaperParagraph.ID) {
    currentParagraphID = id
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
