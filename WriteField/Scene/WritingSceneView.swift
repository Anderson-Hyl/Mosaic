import IssueReporting
import SwiftUI
import WriteFieldData

struct WritingSceneView: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.scenePhase) private var scenePhase
  @Dependency(\.defaultDatabase) private var database
  @FetchAll(Topic.order(by: \.createdAt)) private var topics
  @FetchAll(Card.order(by: \.createdAt)) private var cards
  @FetchAll(Edge.order(by: \.createdAt)) private var edges
  @State private var paperSession = PaperSession()
  @State private var selectedCardID: Card.ID?
  @State private var paperBounds: CGRect = .zero
  @State private var editorFrame: CGRect = .zero
  @State private var movingCardID: Card.ID?
  @State private var movingTranslation: CGSize = .zero
  @State private var pullSide: SurroundSide?
  @State private var pullLocation: CGPoint = .zero
  @State private var pullHoverCardID: Card.ID?
  /// Freeze the side-port Y while a card moves so WebKit layout churn cannot
  /// jitter the wire origin (Mosaic keeps hub anchors stable during tile drag).
  @State private var frozenPortY: CGFloat?
  /// Window-space pointer at drag start (Mosaic `dragStartWorldPoint`).
  @State private var dragOrigin: CGPoint?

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
              // Only gate paper scroll during side-pull — not card drag.
              // Disabling WK scroll on card move reflows caret Y and jitters wires.
              paperScrollEnabled: pullSide == nil,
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
            frozenPortY = nil
            dragOrigin = nil
            clearPull()
          }
        }
      }
    }
    .background(palette.field)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("链接到当前段落") {
          linkSelectedCardFromKeyboard()
        }
        .keyboardShortcut("l", modifiers: .command)
        .disabled(!canLinkSelectedCard)
      }
    }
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

  private var canLinkSelectedCard: Bool {
    selectedCardID != nil
      && topics.first != nil
      && paperSession.caretParagraph.isValid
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
    let topicID = topics.first?.id
    let clip = cards.first(where: { $0.kind == .clip })
    let question = cards.first(where: { $0.kind == .question })
    // Attach to the caret paragraph block, not the paper sheet chrome.
    let portY = frozenPortY ?? paragraphFrame.midY
    let leftCard = placedFrame(
      card: clip,
      side: .left,
      layout: layout,
      paragraphMidY: portY
    )
    let rightCard = placedFrame(
      card: question,
      side: .right,
      layout: layout,
      paragraphMidY: portY
    )
    let leftPort = CGPoint(x: paragraphFrame.minX, y: portY)
    let rightPort = CGPoint(x: paragraphFrame.maxX, y: portY)
    let wireSpecs = circuitWires(
      topicID: topicID,
      clip: clip,
      question: question,
      leftCard: leftCard,
      rightCard: rightCard,
      leftPort: leftPort,
      rightPort: rightPort,
      palette: palette
    )
    let preview = pullPreviewWire(
      leftCard: leftCard,
      rightCard: rightCard,
      leftPort: leftPort,
      rightPort: rightPort,
      clip: clip,
      question: question,
      palette: palette
    )
    ZStack(alignment: .topLeading) {
      // Marks which block the wires belong to (runtime only).
      RoundedRectangle(cornerRadius: 2, style: .continuous)
        .fill(palette.currentParagraph)
        .frame(width: paragraphFrame.width, height: max(paragraphFrame.height, 8))
        .position(x: paragraphFrame.midX, y: paragraphFrame.midY)
        .allowsHitTesting(false)
      SurroundWires(wires: wireSpecs, preview: preview)
      if let topicID {
        SidePullHandle(
          side: .left,
          palette: palette,
          linked: clip.map { isLinked($0.id, topicID: topicID) } ?? false,
          onChanged: { pullChanged(side: .left, location: $0, left: leftCard, right: rightCard, clip: clip, question: question) },
          onEnded: { pullEnded(side: .left, location: $0, left: leftCard, right: rightCard, clip: clip, question: question) }
        )
        .offset(x: leftPort.x - 22, y: leftPort.y - 22)
        SidePullHandle(
          side: .right,
          palette: palette,
          linked: question.map { isLinked($0.id, topicID: topicID) } ?? false,
          onChanged: { pullChanged(side: .right, location: $0, left: leftCard, right: rightCard, clip: clip, question: question) },
          onEnded: { pullEnded(side: .right, location: $0, left: leftCard, right: rightCard, clip: clip, question: question) }
        )
        .offset(x: rightPort.x - 22, y: rightPort.y - 22)
      }
      if let clip {
        surroundCard(
          clip,
          side: .left,
          frame: leftCard,
          layout: layout,
          palette: palette,
          paragraphMidY: portY,
          highlighted: pullHoverCardID == clip.id
        )
      }
      if let question {
        surroundCard(
          question,
          side: .right,
          frame: rightCard,
          layout: layout,
          palette: palette,
          paragraphMidY: portY,
          highlighted: pullHoverCardID == question.id
        )
      }
    }
    .transaction { $0.animation = nil }
  }

  private func circuitWires(
    topicID: UUID?,
    clip: Card?,
    question: Card?,
    leftCard: CGRect,
    rightCard: CGRect,
    leftPort: CGPoint,
    rightPort: CGPoint,
    palette: ScenePalette
  ) -> [CircuitWireSpec] {
    guard let topicID else { return [] }
    var specs: [CircuitWireSpec] = []
    if let clip {
      specs.append(
        CircuitWireSpec(
          port: leftPort,
          cardFrame: leftCard,
          color: isLinked(clip.id, topicID: topicID)
            ? palette.kindMark(for: clip.kind).opacity(0.85)
            : palette.wire
        )
      )
    }
    if let question {
      specs.append(
        CircuitWireSpec(
          port: rightPort,
          cardFrame: rightCard,
          color: isLinked(question.id, topicID: topicID)
            ? palette.kindMark(for: question.kind).opacity(0.85)
            : palette.wire
        )
      )
    }
    return specs
  }

  private func pullPreviewWire(
    leftCard: CGRect,
    rightCard: CGRect,
    leftPort: CGPoint,
    rightPort: CGPoint,
    clip: Card?,
    question: Card?,
    palette: ScenePalette
  ) -> CircuitWireSpec? {
    guard let pullSide else { return nil }
    let port = pullSide == .left ? leftPort : rightPort
    if let hoverID = pullHoverCardID,
      let card = cards.first(where: { $0.id == hoverID })
    {
      let frame = card.id == clip?.id ? leftCard : rightCard
      return CircuitWireSpec(
        port: port,
        cardFrame: frame,
        color: palette.accent.opacity(0.9)
      )
    }
    let ghost = CGRect(x: pullLocation.x - 20, y: pullLocation.y - 16, width: 40, height: 32)
    return CircuitWireSpec(
      port: port,
      cardFrame: ghost,
      color: palette.accent.opacity(0.7)
    )
  }

  private func surroundCard(
    _ card: Card,
    side: SurroundSide,
    frame: CGRect,
    layout: WritingSceneLayout,
    palette: ScenePalette,
    paragraphMidY: CGFloat,
    highlighted: Bool
  ) -> some View {
    // Frame must match the wire's card rect exactly so the stroke ends on the
    // visible edge (Mosaic: segments.last.end == tilePoint on node.frame).
    SurroundCardView(
      card: card,
      palette: palette,
      isSelected: selectedCardID == card.id || highlighted,
      maxHeight: frame.height,
      onTap: { cardTapped(card.id) },
      onMoveChanged: { location in
        moveChanged(card.id, location: location, portY: paragraphMidY)
      },
      onMoveEnded: { location in
        moveEnded(
          card,
          side: side,
          layout: layout,
          paragraphMidY: paragraphMidY,
          location: location
        )
      }
    )
    .frame(width: frame.width, height: frame.height, alignment: .topLeading)
    .offset(x: frame.minX, y: frame.minY)
    .transaction { $0.animation = nil }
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

  private func moveChanged(_ id: Card.ID, location: CGPoint, portY: CGFloat) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) {
      if dragOrigin == nil {
        dragOrigin = location
        frozenPortY = portY
      }
      let origin = dragOrigin ?? location
      movingCardID = id
      movingTranslation = CGSize(
        width: location.x - origin.x,
        height: location.y - origin.y
      )
    }
  }

  private func moveEnded(
    _ card: Card,
    side: SurroundSide,
    layout: WritingSceneLayout,
    paragraphMidY: CGFloat,
    location: CGPoint
  ) {
    let origin = dragOrigin ?? location
    let translation = CGSize(
      width: location.x - origin.x,
      height: location.y - origin.y
    )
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
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) {
      movingCardID = nil
      movingTranslation = .zero
      frozenPortY = nil
      dragOrigin = nil
    }
  }

  private func pullChanged(
    side: SurroundSide,
    location: CGPoint,
    left: CGRect,
    right: CGRect,
    clip: Card?,
    question: Card?
  ) {
    pullSide = side
    pullLocation = location
    pullHoverCardID = card(at: location, left: left, right: right, clip: clip, question: question)?.id
  }

  private func pullEnded(
    side: SurroundSide,
    location: CGPoint,
    left: CGRect,
    right: CGRect,
    clip: Card?,
    question: Card?
  ) {
    if let card = card(at: location, left: left, right: right, clip: clip, question: question) {
      link(card: card)
    }
    clearPull()
  }

  private func card(
    at location: CGPoint,
    left: CGRect,
    right: CGRect,
    clip: Card?,
    question: Card?
  ) -> Card? {
    if let clip, left.insetBy(dx: -8, dy: -8).contains(location) { return clip }
    if let question, right.insetBy(dx: -8, dy: -8).contains(location) { return question }
    return nil
  }

  private func link(card: Card) {
    guard let topic = topics.first else { return }
    guard paperSession.caretParagraph.isValid else { return }
    let index = paperSession.caretParagraph.index
    withErrorReporting {
      try database.write { db in
        _ = try Edge.linkParagraph(
          topicID: topic.id,
          paragraphIndex: index,
          toCard: card,
          db: db
        )
      }
    }
    selectedCardID = card.id
  }

  private func linkSelectedCardFromKeyboard() {
    guard let id = selectedCardID, let card = cards.first(where: { $0.id == id }) else { return }
    link(card: card)
  }

  private func isLinked(_ cardID: Card.ID, topicID: UUID) -> Bool {
    let target = cardID.uuidString.lowercased()
    return edges.contains {
      $0.topicID == topicID
        && $0.targetKind == EdgeEndpointKind.card.rawValue
        && $0.targetID == target
    }
  }

  private func clearPull() {
    pullSide = nil
    pullLocation = .zero
    pullHoverCardID = nil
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
