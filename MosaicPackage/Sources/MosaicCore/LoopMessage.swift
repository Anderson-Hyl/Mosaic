import CryptoKit
import Foundation

/// A stable message projection of a task. The task and its attempts remain the
/// source of truth; this type only gives every surface one message vocabulary.
public struct LoopMessage: Identifiable, Equatable, Sendable {
  public enum Kind: String, Equatable, Sendable {
    case plan, acceptance, step, user, agent, system
  }
  public enum Author: String, Equatable, Sendable {
    case user, agent, mosaic
  }
  public struct Step: Equatable, Sendable {
    public var id: UUID
    public var number: Int?
    public var name: String
    public var status: String
    public var isCurrent: Bool
    public var isKey: Bool
    public var keyReason: String?
    public var hasOutput: Bool
  }
  public var id: UUID
  public var kind: Kind
  public var author: Author
  public var text: String
  public var stepID: UUID?
  public var pinned: Bool
  public var timestamp: Date
  public var step: Step?

  public init(
    id: UUID, kind: Kind, author: Author, text: String, stepID: UUID? = nil,
    pinned: Bool = false, timestamp: Date = Date(timeIntervalSince1970: 0), step: Step? = nil
  ) {
    self.id = id; self.kind = kind; self.author = author; self.text = text
    self.stepID = stepID; self.pinned = pinned; self.timestamp = timestamp; self.step = step
  }
}

enum LoopMessageIdentity {
  static func id(taskID: UUID, key: String) -> UUID {
    let digest = Array(SHA256.hash(data: Data("\(taskID.uuidString.lowercased())#message#\(key)".utf8)))
    let bytes = (0..<16).map { offset -> UInt8 in
      var byte = digest[offset]
      if offset == 6 { byte = (byte & 0x0F) | 0x50 }
      if offset == 8 { byte = (byte & 0x3F) | 0x80 }
      return byte
    }
    return UUID(uuid: (
      bytes[0], bytes[1], bytes[2], bytes[3],
      bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11],
      bytes[12], bytes[13], bytes[14], bytes[15]
    ))
  }
}
