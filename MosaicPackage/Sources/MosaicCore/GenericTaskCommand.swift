import Foundation

/// The command line a user names for a generic (any MCP-capable) CLI Task owner:
/// an executable and fixed arguments, with an optional `{prompt}` word where the
/// Task instructions go. Words are limited to shell-safe characters so the
/// launch script can emit them as they are; there is no quoting, no pipes and no
/// variables. Anything richer belongs in a wrapper script the user names.
public struct GenericTaskCommand: Equatable, Sendable {
  public static let promptWord = "{prompt}"
  static let maxWords = 24
  static let maxLength = 400

  /// A bare name found on PATH, or an absolute path.
  public let executable: String
  /// The words after the executable, in order.
  public let words: [String]

  /// Nil for an empty line, an unsafe or oversized word, a leading option or
  /// placeholder as the executable, or more than one `{prompt}`.
  public init?(_ text: String) {
    let parts = text.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
    guard let first = parts.first, parts.count <= Self.maxWords,
      text.count <= Self.maxLength, Self.isSafe(first), !first.hasPrefix("-"),
      first != Self.promptWord, parts.dropFirst().allSatisfy({ $0 == Self.promptWord || Self.isSafe($0) }),
      parts.filter({ $0 == Self.promptWord }).count <= 1
    else { return nil }
    executable = first
    words = Array(parts.dropFirst())
  }

  /// The normalized line (single spaces) that a tile stores.
  public var text: String { ([executable] + words).joined(separator: " ") }

  /// True when the Task instructions are passed on the command line. Without a
  /// `{prompt}` word the CLI is started bare and the user starts the discussion.
  public var passesPrompt: Bool { words.contains(Self.promptWord) }

  public var arguments: [TaskProviderDescriptor.Token] {
    words.map { $0 == Self.promptWord ? .prompt : .literal($0) }
  }

  private static func isSafe(_ word: String) -> Bool {
    !word.isEmpty && word.utf8.allSatisfy { byte in
      switch byte {
      case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
        UInt8(ascii: "0")...UInt8(ascii: "9"):
        true
      case UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "-"), UInt8(ascii: "+"), UInt8(ascii: "/"),
        UInt8(ascii: "="), UInt8(ascii: ":"), UInt8(ascii: ","), UInt8(ascii: "@"), UInt8(ascii: "%"):
        true
      default: false
      }
    }
  }
}
