import Foundation

/// Where this build keeps its data.
///
/// A debug build is not a newer copy of the installed app — it is a different
/// application that happens to share a name. It wipes its database whenever the
/// schema changes, it opens a socket that lets a script drive it, and takes are
/// recorded by deleting and recreating rooms in it. None of that may be able to
/// reach the copy in /Applications that is being used for real, so the two keep
/// separate folders and separate bundle identifiers, and the separation is a
/// property of the build rather than of anyone remembering to pass a flag.
public enum MosaicSupport {
  public static let releaseFolderName = "Mosaic"
  public static let debugFolderName = "Mosaic Debug"

  #if DEBUG
    public static let folderName = debugFolderName
  #else
    public static let folderName = releaseFolderName
  #endif

  /// This build's folder under Application Support, created if it is not there.
  public static func directory(named name: String = folderName) throws -> URL {
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    let directory = support.appendingPathComponent(name, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  /// The same path without creating anything, for a caller that only needs to
  /// name the location — a client looking for a socket it did not make.
  public static func path(of file: String, in name: String = folderName) -> String {
    NSHomeDirectory() + "/Library/Application Support/\(name)/\(file)"
  }
}
