import Foundation
import MosaicCore

/// Title-bar tag and pill copy. English to match the rest of chrome; 11pt
/// caption, never 10pt.
public enum TileAttentionCopy {
  public static func tag(for record: TileAttentionStore.Record, now: Date) -> String? {
    switch record.status {
    case .quiet, .running:
      return nil
    case .waiting:
      if let note = record.note { return note }
      return "waiting · \(age(since: record.updatedAt, now: now))"
    case .succeeded:
      if let note = record.note { return note }
      return "done · \(age(since: record.updatedAt, now: now)) ago"
    case .failed:
      let code = record.exitCode.map { "exit \($0)" } ?? "exit"
      if let note = record.note { return "\(code) · \(note)" }
      return code
    }
  }

  static func pillLabel(count: Int) -> String {
    "\(count) waiting"
  }

  static func tooltip(titles: [String]) -> String {
    titles.joined(separator: "\n")
  }

  static func showsAge(_ record: TileAttentionStore.Record) -> Bool {
    switch record.status {
    case .waiting, .succeeded:
      return record.note == nil
    default:
      return false
    }
  }

  static func age(since start: Date, now: Date) -> String {
    let seconds = max(0, Int(now.timeIntervalSince(start)))
    if seconds < 60 { return "\(max(seconds, 1))s" }
    let minutes = seconds / 60
    if minutes < 60 { return "\(minutes) min" }
    let hours = minutes / 60
    return "\(hours)h"
  }

  static func nextUpdateDelay(since start: Date, now: Date) -> TimeInterval {
    let elapsed = max(0, now.timeIntervalSince(start))
    let next: TimeInterval
    if elapsed < 60 {
      next = floor(elapsed) + 1
    } else if elapsed < 3_600 {
      next = (floor(elapsed / 60) + 1) * 60
    } else {
      next = (floor(elapsed / 3_600) + 1) * 3_600
    }
    return max(0.05, next - elapsed)
  }
}