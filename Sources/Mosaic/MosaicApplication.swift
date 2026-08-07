import AppKit
import Dependencies
import MosaicPersistence

@main
@MainActor
enum MosaicApplication {
  static func main() {
    prepareDependencies {
      try! $0.bootstrapDatabase()
    }

    let application = NSApplication.shared
    let applicationDelegate = MosaicApplicationDelegate()
    application.delegate = applicationDelegate
    application.setActivationPolicy(.regular)
    application.run()
  }
}
