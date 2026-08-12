import Foundation
import MosaicCore
import Testing

@testable import MosaicCanvas

/// The files tile's lazily listed tree: directories first, natural order,
/// capped so a giant folder cannot stall the canvas.
@MainActor
struct FilesTreeTests {
  private func makeFixture() throws -> URL {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("mosaic-files-tree-\(UUID().uuidString)", isDirectory: true)
    let files = FileManager.default
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    try files.createDirectory(
      at: root.appendingPathComponent("zeta", isDirectory: true),
      withIntermediateDirectories: true
    )
    try files.createDirectory(
      at: root.appendingPathComponent(".cache", isDirectory: true),
      withIntermediateDirectories: true
    )
    try Data("hello".utf8).write(to: root.appendingPathComponent("alpha.txt"))
    try Data("log".utf8).write(to: root.appendingPathComponent("zeta/build.log"))
    return root
  }

  @Test
  func directoriesListFirstAndHiddenEntriesShow() throws {
    let root = try makeFixture()
    defer { try? FileManager.default.removeItem(at: root) }

    let item = FileSystemItem(path: root.path)
    #expect(item.isDirectory)
    let names = item.children.map(\.name)
    #expect(
      names == [".cache", "zeta", "alpha.txt"],
      "directories first, natural order, dotfolders included — the Campus sample shows them"
    )
  }

  @Test
  func childrenAreCachedUntilRebuilt() throws {
    let root = try makeFixture()
    defer { try? FileManager.default.removeItem(at: root) }

    let item = FileSystemItem(path: root.path)
    _ = item.children
    try Data("new".utf8).write(to: root.appendingPathComponent("later.txt"))
    #expect(
      item.children.map(\.name).contains("later.txt") == false,
      "a listing is a snapshot; refresh rebuilds the tree"
    )
    let rebuilt = FileSystemItem(path: root.path)
    #expect(rebuilt.children.map(\.name).contains("later.txt"))
  }

  @Test
  func descendantWalksOnlyListedDirectories() throws {
    let root = try makeFixture()
    defer { try? FileManager.default.removeItem(at: root) }

    let item = FileSystemItem(path: root.path)
    let target = root.appendingPathComponent("zeta/build.log").path
    let found = item.descendant(at: target)
    #expect(found?.path == target)
    #expect(found?.isDirectory == false)
    #expect(item.descendant(at: "/somewhere/else") == nil)
    #expect(item.descendant(at: root.path) === item)
  }

  @Test
  func aFileHasNoChildren() throws {
    let root = try makeFixture()
    defer { try? FileManager.default.removeItem(at: root) }

    let file = FileSystemItem(path: root.appendingPathComponent("alpha.txt").path)
    #expect(file.isDirectory == false)
    #expect(file.children.isEmpty)
  }

  @Test
  func aDroppedFolderClassifiesAsAFilesTile() throws {
    let root = try makeFixture()
    defer { try? FileManager.default.removeItem(at: root) }

    #expect(CanvasFileDrop.kind(of: root) == .files)
    #expect(CanvasFileDrop.kind(of: root.appendingPathComponent("alpha.txt")) == .code)
  }
}
