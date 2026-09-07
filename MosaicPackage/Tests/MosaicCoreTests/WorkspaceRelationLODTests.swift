import CustomDump
import Testing
@testable import MosaicCore

struct WorkspaceRelationLODTests {
  @Test func opacityIsContinuousAndMonotonicThroughTileThreshold() {
    func opacity(_ zoom: Double) -> Double {
      WorkspaceRelationLOD.opacity(tileHeight: 300, zoom: zoom, isImportant: false, isOverviewing: false)
    }
    expectNoDifference(opacity(1), 0.5)
    expectNoDifference(opacity(0.1), 0)
    #expect(opacity(0.35) > 0)
    #expect(abs(opacity(0.3499) - opacity(0.3501)) < 0.001)
    #expect(abs(opacity(0.4499) - opacity(0.4501)) < 0.001)
    var previous = 0.0
    for step in 1...1000 {
      let current = opacity(Double(step) / 1000)
      #expect(current >= previous)
      #expect(current >= 0 && current <= 0.5)
      previous = current
    }
  }

  @Test func shortTilesUseTheSameScreenHeightCriterion() {
    let short = WorkspaceRelationLOD.opacity(tileHeight: 48, zoom: 0.5, isImportant: false, isOverviewing: false)
    let tall = WorkspaceRelationLOD.opacity(tileHeight: 300, zoom: 0.5, isImportant: false, isOverviewing: false)
    expectNoDifference(short, 0)
    expectNoDifference(tall, 0.5)
  }

  @Test func importantRelationsSurviveButOverviewAndInvalidInputsDoNot() {
    expectNoDifference(WorkspaceRelationLOD.opacity(tileHeight: 300, zoom: 0.1,
      isImportant: true, isOverviewing: false), 0.65)
    expectNoDifference(WorkspaceRelationLOD.opacity(tileHeight: 300, zoom: 0.1,
      isImportant: true, isOverviewing: true), 0)
    for zoom in [0, -1, Double.nan, .infinity] {
      expectNoDifference(WorkspaceRelationLOD.opacity(tileHeight: 300, zoom: zoom,
        isImportant: true, isOverviewing: false), 0)
    }
  }
}
