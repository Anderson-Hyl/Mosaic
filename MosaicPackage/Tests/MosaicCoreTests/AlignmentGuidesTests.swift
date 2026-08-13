import Foundation
import Testing

@testable import MosaicCore

@Suite
struct AlignmentGuidesTests {
  @Test
  func noNeighborsProducesNoGuides() {
    let moving = CanvasRect(x: 10, y: 10, width: 100, height: 80)
    let match = AlignmentGuides.match(moving: moving, against: [])
    #expect(match.origin == moving.origin)
    #expect(match.guides.isEmpty)
  }

  @Test
  func leftEdgesSnapWithinThreshold() {
    let moving = CanvasRect(x: 104, y: 40, width: 80, height: 60)
    let other = CanvasRect(x: 100, y: 200, width: 30, height: 60)
    let match = AlignmentGuides.match(moving: moving, against: [other])
    #expect(match.origin.x == 100)
    #expect(match.origin.y == 40)
    #expect(match.guides.count == 1)
    #expect(match.guides[0].axis == .vertical)
    #expect(match.guides[0].position == 100)
    #expect(match.guides[0].extentMin == 40)
    #expect(match.guides[0].extentMax == 260)
  }

  @Test
  func centersSnapOnBothAxes() {
    let moving = CanvasRect(x: 48, y: 18, width: 40, height: 40)
    let other = CanvasRect(x: 0, y: 0, width: 140, height: 80)
    let match = AlignmentGuides.match(moving: moving, against: [other])
    #expect(abs(match.origin.x - 50) < 0.001)
    #expect(abs(match.origin.y - 20) < 0.001)
    #expect(match.guides.contains { $0.axis == .vertical && abs($0.position - 70) < 0.001 })
    #expect(match.guides.contains { $0.axis == .horizontal && abs($0.position - 40) < 0.001 })
  }

  @Test
  func fartherThanThresholdDoesNotSnap() {
    let moving = CanvasRect(x: 40, y: 80, width: 30, height: 30)
    let other = CanvasRect(x: 0, y: 0, width: 30, height: 30)
    let match = AlignmentGuides.match(moving: moving, against: [other], threshold: 6)
    #expect(match.origin == moving.origin)
    #expect(match.guides.isEmpty)
  }

  @Test
  func strongestMatchWinsOverAWeakerOne() {
    let moving = CanvasRect(x: 102, y: 0, width: 40, height: 40)
    let near = CanvasRect(x: 100, y: 80, width: 20, height: 40)
    let far = CanvasRect(x: 107, y: 160, width: 20, height: 40)
    let match = AlignmentGuides.match(moving: moving, against: [near, far])
    #expect(match.origin.x == 100)
    #expect(match.guides.contains { $0.axis == .vertical })
  }
}
