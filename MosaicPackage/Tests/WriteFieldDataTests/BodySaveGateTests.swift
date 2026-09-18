import Testing
import WriteFieldData

struct BodySaveGateTests {
  @Test
  func composingTextIsNotPersisted() {
    #expect(
      BodySaveGate.decision(composing: true, proposed: "你", lastPersisted: "") == nil
    )
    #expect(
      BodySaveGate.decision(composing: true, proposed: "你好。", lastPersisted: "你好。") == nil
    )
  }

  @Test
  func committedTextPersistsOnce() {
    #expect(
      BodySaveGate.decision(composing: false, proposed: "你好。", lastPersisted: "")
        == "你好。"
    )
    #expect(
      BodySaveGate.decision(composing: false, proposed: "你好。", lastPersisted: "你好。")
        == nil
    )
  }
}
