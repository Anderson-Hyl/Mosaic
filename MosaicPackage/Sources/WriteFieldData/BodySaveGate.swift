import Foundation

public enum BodySaveGate {
  public static func decision(
    composing: Bool,
    proposed: String,
    lastPersisted: String
  ) -> String? {
    guard !composing else { return nil }
    guard proposed != lastPersisted else { return nil }
    return proposed
  }
}
