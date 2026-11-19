import Testing

@testable import MosaicCore

@Suite struct ReviewExitWatchTests {
  private func process(_ pid: Int32, _ args: [String]) -> AgentHostDiscovery.ProcessSnapshot {
    .init(pid: pid, executableName: "plannotator", arguments: args)
  }

  @Test func reportsAnnotateExitOnce() {
    var watch = ReviewExitWatch()
    let live = process(10, ["plannotator", "annotate", "/tmp/plan.md", "--gate", "--json"])
    #expect(watch.update(processes: [live]).isEmpty)
    #expect(watch.isWatching)
    #expect(watch.update(processes: []).map(\.pid) == [10])
    #expect(watch.update(processes: []).isEmpty)
  }

  @Test func ignoresOtherCommandsAndProcesses() {
    var watch = ReviewExitWatch()
    _ = watch.update(processes: [
      process(1, ["plannotator", "archive"]),
      .init(pid: 2, executableName: "zsh", arguments: ["zsh"]),
    ])
    #expect(!watch.isWatching)
  }

  @Test func matchesScriptLauncher() {
    let node = AgentHostDiscovery.ProcessSnapshot(
      pid: 3, executableName: "node", arguments: ["node", "/usr/local/bin/plannotator", "review"])
    #expect(ReviewExitWatch.review(in: node)?.command == "review")
  }

  /// The typed line never carries anything from the review's command line.
  @Test(arguments: [
    "/tmp/plan.md", "/tmp/a\nrm -rf ~\n.md", "/tmp/esc\u{1b}[2J.md", "/tmp/cr\r.md",
    "/tmp/" + String(repeating: "长", count: 300) + ".md",
  ])
  func wakeMessageIsFixedAndPrintable(target: String) {
    var watch = ReviewExitWatch()
    _ = watch.update(processes: [process(7, ["plannotator", "annotate", target, "--gate"])])
    #expect(watch.update(processes: []).count == 1)
    let message = ReviewExitWatch.wakeMessage
    #expect(!message.contains(target))
    #expect(!message.unicodeScalars.contains { $0.properties.generalCategory == .control })
    #expect(!message.contains("review you started"))
  }
}
