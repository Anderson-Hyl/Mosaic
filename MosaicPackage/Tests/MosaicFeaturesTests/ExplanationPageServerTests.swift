import Foundation
import Testing

@testable import MosaicFeatures

struct ExplanationPageServerTests {
  private func directory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  @Test func getReturnsThePageAndUnknownPathsDoNot() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let server = ExplanationPageServer(directory: root)
    defer { server.stop() }
    let id = UUID()
    let url = try await server.publish(id: id, html: "<p>chart</p>")
    let (body, response) = try await URLSession.shared.data(from: url)
    let http = try #require(response as? HTTPURLResponse)
    #expect(http.statusCode == 200)
    #expect(http.value(forHTTPHeaderField: "Content-Type")?.contains("text/html") == true)
    #expect(http.value(forHTTPHeaderField: "Cache-Control") == "no-store")
    #expect(http.value(forHTTPHeaderField: "X-Content-Type-Options") == "nosniff")
    #expect(http.value(forHTTPHeaderField: "Content-Security-Policy")?.contains("default-src 'none'") == true)
    #expect(String(decoding: body, as: UTF8.self) == "<p>chart</p>")
    let dirMode = try FileManager.default.attributesOfItem(atPath: root.path)[.posixPermissions] as? NSNumber
    #expect((dirMode?.uint16Value ?? 0) & 0o777 == 0o700)
    let missing = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString.lowercased())
    let missingResponse = try await URLSession.shared.data(from: missing).1 as? HTTPURLResponse
    #expect(missingResponse?.statusCode == 404)
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    let posted = try await URLSession.shared.data(for: request).1 as? HTTPURLResponse
    #expect(posted?.statusCode == 405)
    let queried = URL(string: url.absoluteString + "?x=1")!
    let queryResponse = try await URLSession.shared.data(from: queried).1 as? HTTPURLResponse
    #expect(queryResponse?.statusCode == 404)
    let file = root.appendingPathComponent(id.uuidString.lowercased()).appendingPathExtension("html")
    let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
    #expect((mode?.uint16Value ?? 0) & 0o777 == 0o600)
  }

  @Test func concurrentPublishesShareOnePort() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let server = ExplanationPageServer(directory: root)
    defer { server.stop() }
    async let first = server.publish(id: UUID(), html: "<p>a</p>")
    async let second = server.publish(id: UUID(), html: "<p>b</p>")
    let (left, right) = try await (first, second)
    #expect(left.port == right.port)
    let body = try await URLSession.shared.data(from: right).0
    #expect(String(decoding: body, as: UTF8.self) == "<p>b</p>")
  }

  @Test func aNewServerRebindsTheSavedPort() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let id = UUID()
    let first = ExplanationPageServer(directory: root)
    let url = try await first.publish(id: id, html: "<p>kept</p>")
    first.stop()
    let second = ExplanationPageServer(directory: root)
    defer { second.stop() }
    try await second.restore()
    let (body, response) = try await URLSession.shared.data(from: url)
    #expect((response as? HTTPURLResponse)?.statusCode == 200)
    #expect(String(decoding: body, as: UTF8.self) == "<p>kept</p>")
  }

  @Test func removeDeletesThePageFromMemoryAndDisk() async throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let server = ExplanationPageServer(directory: root)
    defer { server.stop() }
    let id = UUID()
    let url = try await server.publish(id: id, html: "<p>temp</p>")
    let file = root.appendingPathComponent(id.uuidString.lowercased()).appendingPathExtension("html")
    #expect(FileManager.default.fileExists(atPath: file.path))
    server.remove(id: id)
    let (_, response) = try await URLSession.shared.data(from: url)
    #expect((response as? HTTPURLResponse)?.statusCode == 404)
    #expect(!FileManager.default.fileExists(atPath: file.path))
  }
}
