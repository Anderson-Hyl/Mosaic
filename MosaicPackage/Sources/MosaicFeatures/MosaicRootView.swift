import ComposableArchitecture
import SwiftUI

public struct MosaicRootView: View {
  private let store: StoreOf<AppFeature>

  public init(
    store: StoreOf<AppFeature> = Store(initialState: AppFeature.State()) {
      AppFeature()
    }
  ) {
    self.store = store
  }

  public var body: some View {
    ContentUnavailableView {
      Label("Mosaic", systemImage: "square.grid.3x3.square")
    } description: {
      Text(description)
    }
    .frame(minWidth: 900, minHeight: 600)
    .task {
      await store.send(.viewAppeared).finish()
    }
  }

  private var description: String {
    switch store.phase {
    case .launching:
      "正在初始化本地工作区…"
    case .ready:
      "项目基础已就绪，可以开始设计第一个工作区。"
    }
  }
}
