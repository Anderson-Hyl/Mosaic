import AppKit
import Testing
import WebKit

/// Checks the offline design artifact in an off-screen WebKit view. This is not
/// a test of a production Markdown renderer; Mosaic does not have one yet.
@MainActor
struct TaskLoopThemePreviewTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["MOSAIC_LOOP_THEME_PREVIEW"] != nil))
  func recordOfflineTheme() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["MOSAIC_LOOP_THEME_PREVIEW"])
    let root = URL(fileURLWithPath: path, isDirectory: true)
    let output = root.appendingPathComponent("ThemePreviews")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    _ = NSApplication.shared
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    let web = WKWebView(frame: .zero, configuration: configuration)
    let size = NSSize(width: 1400, height: 1200)
    let recorder = TaskLoopSnapshotTests.Recorder(output: output, appearance: "dark")
    _ = try await recorder.capture(web, "markdown-reading", "Markdown 阅读主题", "独立 HTML 提案，非当前产品。", size: size) {
      web.loadFileURL(root.appendingPathComponent("index.html"), allowingReadAccessTo: root)
      let deadline = Date().addingTimeInterval(10)
      while Date() < deadline {
        if (try? await web.evaluateJavaScript("window.designReady === true")) as? Bool == true { break }
        try await Task.sleep(for: .milliseconds(50))
      }
      let ready = try await web.evaluateJavaScript("window.designReady === true") as? Bool
      #expect(ready == true)
      let structure = try await web.evaluateJavaScript("document.querySelectorAll('#markdown h2, #markdown table, #markdown pre, #markdown blockquote').length") as? Int
      #expect(structure == 4)
      _ = try await web.evaluateJavaScript("document.documentElement.style.scrollBehavior='auto'; document.querySelector('#theme').scrollIntoView(); true")
    }
    let light = TaskLoopSnapshotTests.Recorder(output: output, appearance: "light")
    _ = try await light.capture(web, "markdown-compact", "Markdown 紧凑主题", "独立 HTML 提案，非当前产品。", size: size) {
      _ = try await web.evaluateJavaScript("document.querySelector('#appearance').click(); document.querySelector('[data-density=compact]').click(); true")
      let mode = try await web.evaluateJavaScript("document.documentElement.dataset.appearance + ':' + document.querySelector('#proposed-tile').className") as? String
      #expect(mode == "light:proposed-tile compact")
      // Verify the inventory controls work against the generated 42 captures.
      let count = try await web.evaluateJavaScript("const s=document.querySelector('#role-filter'); s.value='verification'; s.dispatchEvent(new Event('change')); document.querySelectorAll('.capture').length") as? Int
      #expect(count == 7)
    }
  }
}
