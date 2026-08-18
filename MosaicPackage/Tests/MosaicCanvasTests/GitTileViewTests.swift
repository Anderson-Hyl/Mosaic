import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct GitTileViewTests {
  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func attributedDiffUsesSuccessAndDangerTokens(appearanceName: NSAppearance.Name) {
    let theme = MosaicTheme.standard
    NSAppearance(named: appearanceName)!.performAsCurrentDrawingAppearance {
      let painted = GitDiffRenderer.attributedDiff("+first\n-gone\n", theme: theme)
      var additionInk: NSColor?
      var deletionInk: NSColor?
      var additionFill: NSColor?
      var deletionFill: NSColor?
      let full = NSRange(location: 0, length: painted.length)
      painted.enumerateAttributes(in: full) { attributes, range, _ in
        let text = (painted.string as NSString).substring(with: range)
        if text.contains("+first") {
          additionInk = attributes[.foregroundColor] as? NSColor
          additionFill = attributes[.backgroundColor] as? NSColor
        }
        if text.contains("-gone") {
          deletionInk = attributes[.foregroundColor] as? NSColor
          deletionFill = attributes[.backgroundColor] as? NSColor
        }
      }

      let well = theme.colors.controlTrack
      let expectedAdd = theme.selectionFill(
        plate: well,
        washAlpha: theme.alphaPressed,
        accent: theme.colors.success
      )
      let expectedDel = theme.selectionFill(
        plate: well,
        washAlpha: theme.alphaPressed,
        accent: theme.colors.danger
      )
      let text = MosaicPalette.resolved(theme.colors.text)
      #expect(additionInk?.usingColorSpace(.sRGB)?.redComponent == text.redComponent)
      #expect(deletionInk?.usingColorSpace(.sRGB)?.redComponent == text.redComponent)
      #expect(
        additionFill?.usingColorSpace(.sRGB)?.greenComponent
          == expectedAdd.usingColorSpace(.sRGB)?.greenComponent
      )
      #expect(
        deletionFill?.usingColorSpace(.sRGB)?.redComponent
          == expectedDel.usingColorSpace(.sRGB)?.redComponent
      )
      #expect(
        additionFill?.usingColorSpace(.sRGB)?.alphaComponent == 1,
        "fills bake onto the well so the live plate wash cannot mute them"
      )
      let inkLuma = MosaicPalette.relativeLuma(text)
      let fillLuma = MosaicPalette.relativeLuma(additionFill ?? .black)
      if MosaicPalette.isDark() {
        #expect(inkLuma > fillLuma + 0.25, "dark additions keep light ink on a dark well")
      } else {
        #expect(fillLuma > inkLuma + 0.25, "light additions stay a wash, not a dark slab")
      }
    }
  }

  @Test
  func gitOutlineDoesNotFloatGroupRows() {
    let factory = DefaultCanvasNodeContentFactory()
    let view = factory.makeContentView(
      for: CanvasNode(
        kind: .git,
        title: "Git",
        frame: CanvasRect(x: 0, y: 0, width: 480, height: 320)
      ),
      tier: .live
    )
    let outlines = descendants(of: view, as: NSOutlineView.self)
    #expect(!outlines.isEmpty)
    #expect(outlines.allSatisfy { !$0.floatsGroupRows })
    #expect(outlines.allSatisfy { $0.style == .plain })
  }

  @Test
  func filesOutlineDoesNotFloatGroupRows() {
    let factory = DefaultCanvasNodeContentFactory()
    let view = factory.makeContentView(
      for: CanvasNode(
        kind: .files,
        title: "Files",
        frame: CanvasRect(x: 0, y: 0, width: 480, height: 320)
      ),
      tier: .live
    )
    let outlines = descendants(of: view, as: NSOutlineView.self)
    #expect(!outlines.isEmpty)
    #expect(outlines.allSatisfy { !$0.floatsGroupRows })
    #expect(outlines.allSatisfy { $0.style == .plain })
  }

  @Test
  func closingAGitTileDoesNotLeaveAGhostHost() {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    canvas.sceneAnimationDuration = 0.22
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    defer { window.orderOut(nil) }

    let keep = CanvasNode(
      kind: .note,
      title: "Note",
      frame: CanvasRect(x: -80, y: 0, width: 160, height: 120)
    )
    let git = CanvasNode(
      kind: .git,
      title: "Git",
      frame: CanvasRect(x: 120, y: 0, width: 560, height: 380)
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [keep, git],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    #expect(canvas.attachedHostCount == 2)

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [keep],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    )
    #expect(canvas.attachedHostCount == 1)
    #expect(canvas.departingHostCount == 0)
  }

  private func descendants<T: NSView>(of root: NSView, as type: T.Type) -> [T] {
    var found: [T] = []
    var stack: [NSView] = [root]
    while let view = stack.popLast() {
      if let match = view as? T { found.append(match) }
      stack.append(contentsOf: view.subviews)
    }
    return found
  }
}
