import CoreGraphics
import Dependencies
import IssueReporting
import Observation
import SQLiteData
import WriteFieldData

@MainActor
@Observable
final class WritingSceneModel {
  @ObservationIgnored @Dependency(\.defaultDatabase) private var database
  @ObservationIgnored @FetchAll(Topic.order(by: \.createdAt)) var topics
  @ObservationIgnored @FetchAll(Card.order(by: \.createdAt)) var cards
  @ObservationIgnored @FetchAll(Edge.order(by: \.createdAt)) var edges
  @ObservationIgnored private let usesDemoFixture: Bool

  var paperSession = PaperSession()
  var selectedCardID: Card.ID?
  var paperBounds: CGRect = .zero
  var editorFrame: CGRect = .zero
  var movingCardID: Card.ID?
  var movingTranslation: CGSize = .zero
  var pullSide: SurroundSide?
  var pullLocation: CGPoint = .zero
  var pullHoverCardID: Card.ID?
  var frozenPortY: CGFloat?
  var dragOrigin: CGPoint?

  init(usesDemoFixture: Bool = false) {
    self.usesDemoFixture = usesDemoFixture
  }

  var topic: Topic? { topics.first }

  var topicCards: [Card] {
    guard let topic else { return [] }
    return cards.filter { $0.topicID == topic.id }
  }

  var clipCard: Card? { topicCards.first { $0.kind == .clip } }
  var questionCard: Card? { topicCards.first { $0.kind == .question } }
  var restoreNeedle: String {
    #if DEBUG
      usesDemoFixture ? S1DemoFixture.currentParagraphNeedle : ""
    #else
      ""
    #endif
  }

  var canLinkSelectedCard: Bool {
    selectedCardID != nil && topic != nil && paperSession.caretParagraph.isValid
  }

  func task() async {
    #if DEBUG
      if usesDemoFixture {
        await S1DemoFixture.install()
      } else {
        await Topic.ensureOpen()
      }
    #else
      await Topic.ensureOpen()
    #endif
    topicChanged()
  }

  func topicChanged() {
    guard let topic else { return }
    paperSession.attach(topicID: topic.id, persistedBody: topic.body)
  }

  func scenePhaseChanged(isActive: Bool) {
    if !isActive { paperSession.flush() }
  }

  func paragraphFrame() -> CGRect? {
    paperSession.caretParagraph.frame(in: editorFrame)
  }

  func surroundDisappeared() {
    movingCardID = nil
    movingTranslation = .zero
    frozenPortY = nil
    dragOrigin = nil
    clearPull()
  }

  func placedFrame(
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

  func cardDragChanged(_ id: Card.ID, location: CGPoint, portY: CGFloat) {
    if dragOrigin == nil {
      dragOrigin = location
      frozenPortY = portY
    }
    let origin = dragOrigin ?? location
    movingCardID = id
    movingTranslation = CGSize(width: location.x - origin.x, height: location.y - origin.y)
  }

  func cardDragEnded(
    _ card: Card,
    side: SurroundSide,
    layout: WritingSceneLayout,
    paragraphMidY: CGFloat,
    location: CGPoint
  ) {
    let origin = dragOrigin ?? location
    let translation = CGSize(width: location.x - origin.x, height: location.y - origin.y)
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
    frozenPortY = nil
    dragOrigin = nil
  }

  func sidePullChanged(
    side: SurroundSide,
    location: CGPoint,
    leftFrame: CGRect,
    rightFrame: CGRect
  ) {
    pullSide = side
    pullLocation = location
    pullHoverCardID = card(at: location, leftFrame: leftFrame, rightFrame: rightFrame)?.id
  }

  func sidePullEnded(location: CGPoint, leftFrame: CGRect, rightFrame: CGRect) {
    if let card = card(at: location, leftFrame: leftFrame, rightFrame: rightFrame) {
      link(card: card)
    }
    clearPull()
  }

  func cardTapped(_ id: Card.ID) {
    selectedCardID = selectedCardID == id ? nil : id
  }

  func linkToolbarButtonTapped() {
    guard let selectedCardID, let card = topicCards.first(where: { $0.id == selectedCardID }) else {
      return
    }
    link(card: card)
  }

  func isLinked(_ cardID: Card.ID) -> Bool {
    guard let topic else { return false }
    let target = cardID.uuidString.lowercased()
    return edges.contains {
      $0.topicID == topic.id
        && $0.targetKind == EdgeEndpointKind.card.rawValue
        && $0.targetID == target
    }
  }

  private func card(at location: CGPoint, leftFrame: CGRect, rightFrame: CGRect) -> Card? {
    if let clipCard, leftFrame.insetBy(dx: -8, dy: -8).contains(location) { return clipCard }
    if let questionCard, rightFrame.insetBy(dx: -8, dy: -8).contains(location) {
      return questionCard
    }
    return nil
  }

  private func link(card: Card) {
    guard let topic, paperSession.caretParagraph.isValid else { return }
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

  private func clearPull() {
    pullSide = nil
    pullLocation = .zero
    pullHoverCardID = nil
  }
}
