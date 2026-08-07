import ComposableArchitecture
import Testing
@testable import MosaicFeatures

@MainActor
@Test
func viewAppearanceMarksTheAppReady() async {
  let store = TestStore(initialState: AppFeature.State()) {
    AppFeature()
  }

  await store.send(.viewAppeared) {
    $0.phase = .ready
  }
}
