import AppKit
import Testing

@testable import MosaicCanvas

@Suite
struct TerminalKeyEncodingTests {
  @Test func shiftEnterIsKittyCsiU() {
    #expect(TerminalKeyEncoding.shiftEnter == "\u{1b}[13;2u")
  }

  @Test func returnWithShiftIsRewritten() {
    #expect(
      TerminalKeyEncoding.shouldRewriteAsShiftEnter(
        keyCode: TerminalKeyEncoding.returnKeyCode,
        modifierFlags: .shift
      )
    )
  }

  @Test func keypadEnterWithShiftIsRewritten() {
    #expect(
      TerminalKeyEncoding.shouldRewriteAsShiftEnter(
        keyCode: TerminalKeyEncoding.keypadEnterKeyCode,
        modifierFlags: .shift
      )
    )
  }

  @Test func plainReturnIsNotRewritten() {
    #expect(
      !TerminalKeyEncoding.shouldRewriteAsShiftEnter(
        keyCode: TerminalKeyEncoding.returnKeyCode,
        modifierFlags: []
      )
    )
  }

  @Test func commandShiftReturnIsNotRewritten() {
    #expect(
      !TerminalKeyEncoding.shouldRewriteAsShiftEnter(
        keyCode: TerminalKeyEncoding.returnKeyCode,
        modifierFlags: [.shift, .command]
      )
    )
  }

  @Test func controlShiftReturnIsNotRewritten() {
    #expect(
      !TerminalKeyEncoding.shouldRewriteAsShiftEnter(
        keyCode: TerminalKeyEncoding.returnKeyCode,
        modifierFlags: [.shift, .control]
      )
    )
  }

  @Test func otherKeysAreNotRewritten() {
    #expect(
      !TerminalKeyEncoding.shouldRewriteAsShiftEnter(
        keyCode: 49,  // space
        modifierFlags: .shift
      )
    )
  }
}
