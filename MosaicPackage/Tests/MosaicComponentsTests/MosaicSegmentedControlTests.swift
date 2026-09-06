import AppKit
import Testing

@testable import MosaicComponents

@MainActor
@Suite(.serialized)
struct MosaicSegmentedControlTests {
  @Test func segmentsStopStretchingAtTheCap() {
    let control = makeControl(items: ["Albums", "Songs", "Mix"])
    let host = NSView(frame: .zero)
    host.translatesAutoresizingMaskIntoConstraints = false
    control.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(control)
    NSLayoutConstraint.activate([
      host.widthAnchor.constraint(equalToConstant: 900),
      host.heightAnchor.constraint(equalToConstant: 40),
      control.leadingAnchor.constraint(equalTo: host.leadingAnchor),
      control.topAnchor.constraint(equalTo: host.topAnchor),
    ])
    layout(host, size: NSSize(width: 900, height: 40))

    #expect(abs(control.bounds.width - control.intrinsicContentSize.width) < 1)
    #expect(control.trackWidthForTesting <= control.bounds.width + 0.5)
    #expect(control.segmentWidthsForTesting.allSatisfy { $0 <= control.maxSegmentWidth + 0.5 })
    #expect(control.segmentWidthsForTesting.count == 3)
  }

  @Test func fillingTheHostStretchesEqualSegments() {
    let control = makeControl(items: ["For You", "Discover", "Radio", "Library"])
    control.maxSegmentWidth = 80
    control.fillsAvailableWidth = true
    let host = NSView(frame: .zero)
    control.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(control)
    NSLayoutConstraint.activate([
      host.widthAnchor.constraint(equalToConstant: 480),
      host.heightAnchor.constraint(equalToConstant: 40),
      control.leadingAnchor.constraint(equalTo: host.leadingAnchor),
      control.trailingAnchor.constraint(equalTo: host.trailingAnchor),
      control.topAnchor.constraint(equalTo: host.topAnchor),
    ])
    layout(host, size: NSSize(width: 480, height: 40))

    #expect(abs(control.bounds.width - 480) < 1)
    #expect(abs(control.trackWidthForTesting - 480) < 1)
    let widths = control.segmentWidthsForTesting
    #expect(widths.count == 4)
    if let first = widths.first {
      #expect(widths.allSatisfy { abs($0 - first) < 1 })
      #expect(first > control.maxSegmentWidth)
    }
  }

  @Test func aNarrowHostStillFillsTheTrack() {
    let control = makeControl(items: ["Dots", "Grid", "Empty"])
    let host = NSView(frame: .zero)
    control.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(control)
    NSLayoutConstraint.activate([
      host.widthAnchor.constraint(equalToConstant: 248),
      host.heightAnchor.constraint(equalToConstant: 40),
      control.leadingAnchor.constraint(equalTo: host.leadingAnchor),
      control.trailingAnchor.constraint(equalTo: host.trailingAnchor),
      control.topAnchor.constraint(equalTo: host.topAnchor),
    ])
    layout(host, size: NSSize(width: 248, height: 40))

    #expect(abs(control.bounds.width - 248) < 1)
    #expect(abs(control.trackWidthForTesting - 248) < 1)
    #expect(control.segmentWidthsForTesting.allSatisfy { $0 <= control.maxSegmentWidth + 0.5 })
  }

  private func makeControl(items: [String]) -> MosaicSegmentedControl {
    let control = MosaicSegmentedControl(frame: .zero)
    control.items = items.enumerated().map { index, title in
      MosaicSegmentItem(title: title, tag: index)
    }
    return control
  }

  private func layout(_ host: NSView, size: NSSize) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    host.translatesAutoresizingMaskIntoConstraints = false
    window.contentView?.addSubview(host)
    if let content = window.contentView {
      NSLayoutConstraint.activate([
        host.leadingAnchor.constraint(equalTo: content.leadingAnchor),
        host.topAnchor.constraint(equalTo: content.topAnchor),
      ])
    }
    window.layoutIfNeeded()
    host.layoutSubtreeIfNeeded()
  }
}
