import Foundation

public struct CanvasNodeID: Hashable, Sendable, Codable, RawRepresentable {
  public var rawValue: UUID

  public init(rawValue: UUID) {
    self.rawValue = rawValue
  }

  public init() {
    self.rawValue = UUID()
  }
}
