import Dependencies
import MosaicPersistence

private enum CanvasSaveSequenceKey: DependencyKey {
  static var liveValue: CanvasSaveSequence { CanvasSaveSequence() }
  static var testValue: CanvasSaveSequence { CanvasSaveSequence() }
}

extension DependencyValues {
  var canvasSaveSequence: CanvasSaveSequence {
    get { self[CanvasSaveSequenceKey.self] }
    set { self[CanvasSaveSequenceKey.self] = newValue }
  }
}
