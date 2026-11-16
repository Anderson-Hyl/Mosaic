import Darwin
import Foundation
import MosaicMCP

do {
  let client = try TaskReviewBrowserClient(
    arguments: Array(CommandLine.arguments.dropFirst()),
    environment: ProcessInfo.processInfo.environment
  )
  try client.openReview()
} catch {
  let message = (error as? TaskReviewBrowserClientError)?.errorDescription
    ?? "The task review could not be opened."
  FileHandle.standardError.write(Data(("mosaic-plannotator-browser: " + message + "\n").utf8))
  exit(1)
}
