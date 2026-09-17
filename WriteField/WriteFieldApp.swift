import SwiftUI
import WriteFieldData

@main
struct WriteFieldApp: App {
  init() {
    prepareDependencies {
      try! $0.bootstrapDatabase()
    }
  }

  var body: some Scene {
    WindowGroup {
      WritingSceneView()
        #if os(macOS)
          .background(Color(nsColor: .windowBackgroundColor))
        #endif
    }
    #if os(macOS)
      .defaultSize(width: 1194, height: 834)
    #endif
  }
}
