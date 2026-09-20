import SwiftUI
import WriteFieldData

struct WritingSceneView: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.scenePhase) private var scenePhase
  @State private var model: WritingSceneModel

  init(model: WritingSceneModel = WritingSceneModel()) {
    _model = State(initialValue: model)
  }

  var body: some View {
    let palette = ScenePalette(colorScheme)
    GeometryReader { geometry in
      let layout = WritingSceneLayout(sceneSize: geometry.size)
      let paragraphFrame = model.paragraphFrame()
      let surroundVisible =
        paragraphFrame.map { layout.cardsVisible(paragraph: $0, paper: model.paperBounds) } ?? false
      ZStack {
        palette.field.ignoresSafeArea()
        HStack(spacing: 0) {
          Spacer(minLength: 0)
          if let topic = model.topic {
            PaperView(
              topicID: topic.id,
              title: topic.title,
              initialBody: topic.body,
              restoreNeedle: model.restoreNeedle,
              session: model.paperSession,
              palette: palette,
              paperScrollEnabled: model.pullSide == nil,
              onPaperBounds: { model.paperBounds = $0 },
              onEditorFrame: { model.editorFrame = $0 }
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
          surroundOverlay(layout: layout, palette: palette, paragraphFrame: paragraphFrame)
            .onDisappear { model.surroundDisappeared() }
        }
      }
    }
    .background(palette.field)
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("链接到当前段落") { model.linkToolbarButtonTapped() }
          .keyboardShortcut("l", modifiers: .command)
          .disabled(!model.canLinkSelectedCard)
      }
    }
    .task { await model.task() }
    .onChange(of: model.topic?.id) { _, _ in model.topicChanged() }
    .onChange(of: scenePhase) { _, phase in
      model.scenePhaseChanged(isActive: phase == .active)
    }
  }

  @ViewBuilder
  private func surroundOverlay(
    layout: WritingSceneLayout,
    palette: ScenePalette,
    paragraphFrame: CGRect
  ) -> some View {
    let clip = model.clipCard
    let question = model.questionCard
    let portY = model.frozenPortY ?? paragraphFrame.midY
    let leftCard = model.placedFrame(
      card: clip,
      side: .left,
      layout: layout,
      paragraphMidY: portY
    )
    let rightCard = model.placedFrame(
      card: question,
      side: .right,
      layout: layout,
      paragraphMidY: portY
    )
    let leftPort = CGPoint(x: paragraphFrame.minX, y: portY)
    let rightPort = CGPoint(x: paragraphFrame.maxX, y: portY)
    ZStack(alignment: .topLeading) {
      RoundedRectangle(cornerRadius: 2, style: .continuous)
        .fill(palette.currentParagraph)
        .frame(width: paragraphFrame.width, height: max(paragraphFrame.height, 8))
        .position(x: paragraphFrame.midX, y: paragraphFrame.midY)
        .allowsHitTesting(false)
      SurroundWires(
        wires: circuitWires(
          clip: clip,
          question: question,
          leftCard: leftCard,
          rightCard: rightCard,
          leftPort: leftPort,
          rightPort: rightPort,
          palette: palette
        ),
        preview: pullPreviewWire(
          leftCard: leftCard,
          rightCard: rightCard,
          leftPort: leftPort,
          rightPort: rightPort,
          clip: clip,
          palette: palette
        )
      )
      SidePullHandle(
        side: .left,
        palette: palette,
        linked: clip.map { model.isLinked($0.id) } ?? false,
        onChanged: {
          model.sidePullChanged(
            side: .left,
            location: $0,
            leftFrame: leftCard,
            rightFrame: rightCard
          )
        },
        onEnded: {
          model.sidePullEnded(location: $0, leftFrame: leftCard, rightFrame: rightCard)
        }
      )
      .offset(x: leftPort.x - 22, y: leftPort.y - 22)
      SidePullHandle(
        side: .right,
        palette: palette,
        linked: question.map { model.isLinked($0.id) } ?? false,
        onChanged: {
          model.sidePullChanged(
            side: .right,
            location: $0,
            leftFrame: leftCard,
            rightFrame: rightCard
          )
        },
        onEnded: {
          model.sidePullEnded(location: $0, leftFrame: leftCard, rightFrame: rightCard)
        }
      )
      .offset(x: rightPort.x - 22, y: rightPort.y - 22)
      if let clip {
        surroundCard(
          clip,
          side: .left,
          frame: leftCard,
          layout: layout,
          palette: palette,
          paragraphMidY: portY
        )
      }
      if let question {
        surroundCard(
          question,
          side: .right,
          frame: rightCard,
          layout: layout,
          palette: palette,
          paragraphMidY: portY
        )
      }
    }
    .transaction { $0.animation = nil }
  }

  private func circuitWires(
    clip: Card?,
    question: Card?,
    leftCard: CGRect,
    rightCard: CGRect,
    leftPort: CGPoint,
    rightPort: CGPoint,
    palette: ScenePalette
  ) -> [CircuitWireSpec] {
    var specs: [CircuitWireSpec] = []
    if let clip {
      specs.append(
        CircuitWireSpec(
          port: leftPort,
          cardFrame: leftCard,
          color: model.isLinked(clip.id)
            ? palette.kindMark(for: clip.kind).opacity(0.6) : palette.wire
        )
      )
    }
    if let question {
      specs.append(
        CircuitWireSpec(
          port: rightPort,
          cardFrame: rightCard,
          color: model.isLinked(question.id)
            ? palette.kindMark(for: question.kind).opacity(0.6)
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
    palette: ScenePalette
  ) -> CircuitWireSpec? {
    guard let pullSide = model.pullSide else { return nil }
    let port = pullSide == .left ? leftPort : rightPort
    if let hoverID = model.pullHoverCardID {
      let frame = hoverID == clip?.id ? leftCard : rightCard
      return CircuitWireSpec(port: port, cardFrame: frame, color: palette.accent.opacity(0.9))
    }
    let ghost = CGRect(
      x: model.pullLocation.x - 20,
      y: model.pullLocation.y - 16,
      width: 40,
      height: 32
    )
    return CircuitWireSpec(port: port, cardFrame: ghost, color: palette.accent.opacity(0.7))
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
      isSelected: model.selectedCardID == card.id || model.pullHoverCardID == card.id,
      maxHeight: frame.height,
      onTap: { model.cardTapped(card.id) },
      onMoveChanged: {
        model.cardDragChanged(card.id, location: $0, portY: paragraphMidY)
      },
      onMoveEnded: {
        model.cardDragEnded(
          card,
          side: side,
          layout: layout,
          paragraphMidY: paragraphMidY,
          location: $0
        )
      }
    )
    .frame(width: frame.width, height: frame.height, alignment: .topLeading)
    .offset(x: frame.minX, y: frame.minY)
    .transaction { $0.animation = nil }
  }
}

#Preview("iPad landscape", traits: .fixedLayout(width: 1194, height: 834)) {
  let _ = prepareDependencies { try! $0.bootstrapDatabase() }
  WritingSceneView(model: WritingSceneModel(usesDemoFixture: true))
}
