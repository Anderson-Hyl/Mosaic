import Foundation
import MosaicCore
import Testing

struct ManagedAgentSessionTests {
  @Test @MainActor func streamedChunksStayInOneAgentMessage() {
    let store = ManagedAgentSessionStore()
    let id = UUID()
    store.appendUser("Explain this change", to: id)
    store.appendAgent("First ", to: id)
    store.appendAgent("second.", to: id)
    #expect(store.entries[id]?.messages.count == 2)
    #expect(store.entries[id]?.messages.first?.role == .user)
    #expect(store.entries[id]?.messages.last?.role == .agent)
    #expect(store.entries[id]?.messages.last?.text == "First second.")
    #expect(store.entries[id]?.messages.last?.isStreaming == true)
    store.finishAgentMessage(to: id)
    #expect(store.entries[id]?.messages.last?.isStreaming == false)
    #expect(store.entries[id]?.transcript.contains("You: Explain this change") == true)
    #expect(store.entries[id]?.transcript.contains("First second.") == true)
  }

  @Test @MainActor func aNewUserTurnEndsThePreviousAgentStream() {
    let store = ManagedAgentSessionStore()
    let id = UUID()
    store.appendUser("One", to: id)
    store.appendAgent("Answer one", to: id)
    store.appendUser("Two", to: id)
    #expect(store.entries[id]?.messages.count == 3)
    #expect(store.entries[id]?.messages[1].isStreaming == false)
    #expect(store.entries[id]?.messages[2].role == .user)
  }

  @Test @MainActor func legacyTranscriptStillHasAVisibleMessage() {
    var entry = ManagedAgentSessionStore.Entry()
    entry.transcript = "You: old request\n\nAgent: old reply"
    #expect(entry.displayMessages.count == 1)
    #expect(entry.displayMessages.first?.role == .agent)
    #expect(entry.displayMessages.first?.text.contains("old reply") == true)
  }
}
