import Foundation

public struct PiTaskSessionReference: Equatable, Sendable {
  public let sessionID: UUID
  public let sessionFile: String
  public let workingDirectory: String

  public init(
    sessionID: UUID,
    sessionFile file: String,
    workingDirectory: String
  ) throws {
    guard file.hasPrefix("/"), !file.contains("\0") else {
      throw PiTaskSessionError.invalidSessionFile
    }
    guard workingDirectory.hasPrefix("/"), !workingDirectory.contains("\0") else {
      throw PiTaskSessionError.invalidWorkingDirectory
    }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: workingDirectory, isDirectory: &isDirectory),
      isDirectory.boolValue
    else { throw PiTaskSessionError.missingWorkingDirectory }
    guard let attributes = try? FileManager.default.attributesOfItem(atPath: file),
      attributes[.type] as? FileAttributeType == .typeRegular
    else { throw PiTaskSessionError.sessionFileUnavailable }
    guard let handle = FileHandle(forReadingAtPath: file) else {
      throw PiTaskSessionError.sessionFileUnavailable
    }
    defer { try? handle.close() }
    // Native Pi headers are small. Never load a conversation to confirm its identity.
    guard let prefix = try? handle.read(upToCount: 64 * 1024),
      let newline = prefix.firstIndex(of: 0x0A),
      let header = try? JSONDecoder().decode(Header.self, from: prefix[..<newline]),
      header.type == "session"
    else { throw PiTaskSessionError.invalidHeader }
    guard header.id == sessionID else { throw PiTaskSessionError.sessionIDMismatch }
    guard header.cwd == workingDirectory else {
      throw PiTaskSessionError.workingDirectoryMismatch
    }
    self.sessionID = sessionID
    self.sessionFile = file
    self.workingDirectory = workingDirectory
  }

  private struct Header: Decodable {
    var type: String
    var id: UUID
    var cwd: String
  }
}

public enum PiTaskSessionError: Error, Equatable, LocalizedError, Sendable {
  case invalidSessionFile
  case invalidWorkingDirectory
  case missingWorkingDirectory
  case sessionFileUnavailable
  case invalidHeader
  case sessionIDMismatch
  case workingDirectoryMismatch

  public var errorDescription: String? {
    switch self {
    case .invalidSessionFile:
      "The Pi session file must be an absolute path."
    case .invalidWorkingDirectory:
      "The Pi working directory must be an absolute path."
    case .missingWorkingDirectory:
      "The Pi working directory is missing. The conversation has not been replaced."
    case .sessionFileUnavailable:
      "The exact Pi session file is missing or unreadable. The conversation has not been replaced."
    case .invalidHeader:
      "The Pi session file has no valid session header. The conversation has not been replaced."
    case .sessionIDMismatch:
      "The Pi session file belongs to a different conversation."
    case .workingDirectoryMismatch:
      "The Pi session file belongs to a different working directory."
    }
  }
}
