import AppKit
import MosaicComponents
import Testing
@testable import MosaicCanvas

@MainActor
@Suite struct MarkdownReadingTests {
  private let theme = MosaicTheme.standard

  private func render(_ text: String) -> NSAttributedString {
    MarkdownReading.attributed(text, theme: theme)
  }

  private func attributes(_ rendered: NSAttributedString, at needle: String) -> [NSAttributedString.Key: Any]? {
    let range = (rendered.string as NSString).range(of: needle)
    guard range.location != NSNotFound else { return nil }
    return rendered.attributes(at: range.location, effectiveRange: nil)
  }

  private func font(_ rendered: NSAttributedString, at needle: String) -> NSFont? {
    attributes(rendered, at: needle)?[.font] as? NSFont
  }

  private func paragraph(_ rendered: NSAttributedString, at needle: String) -> NSParagraphStyle? {
    attributes(rendered, at: needle)?[.paragraphStyle] as? NSParagraphStyle
  }

  @Test func plainParagraphsKeepBothSentencesAndSpacing() {
    let rendered = render("A plain sentence.\n\nA second paragraph.")
    #expect(rendered.string.contains("A plain sentence."))
    #expect(rendered.string.contains("A second paragraph."))
    #expect(rendered.string.filter { $0 == "\n" }.count >= 2)
    #expect((paragraph(rendered, at: "A plain")?.paragraphSpacing ?? 0) > 0)
    #expect(font(rendered, at: "A plain")?.pointSize == 13)
  }

  @Test func headingsUseTheReadingScale() {
    let rendered = render("# Title\n\n## Section\n\nBody")
    let title = font(rendered, at: "Title")
    let section = font(rendered, at: "Section")
    let body = font(rendered, at: "Body")
    #expect(title?.pointSize == 16)
    #expect(title?.fontDescriptor.symbolicTraits.contains(.bold) == true)
    #expect(section?.pointSize == 13)
    #expect(section?.fontDescriptor.symbolicTraits.contains(.bold) == true)
    #expect(body?.pointSize == 13)
    #expect((paragraph(rendered, at: "Section")?.paragraphSpacingBefore ?? 0) > 0)
  }

  @Test func inlineMarksKeepTheTextAndItsMeaning() {
    let rendered = render("**bold** and `code` and *italic* and ~~gone~~")
    #expect(rendered.string.contains("bold"))
    #expect(font(rendered, at: "bold")?.fontDescriptor.symbolicTraits.contains(.bold) == true)
    #expect(font(rendered, at: "italic")?.fontDescriptor.symbolicTraits.contains(.italic) == true)
    let code = attributes(rendered, at: "code")
    #expect((code?[.font] as? NSFont)?.isFixedPitch == true)
    #expect(code?[.backgroundColor] != nil)
    #expect(attributes(rendered, at: "gone")?[.strikethroughStyle] as? Int == NSUnderlineStyle.single.rawValue)
  }

  @Test func listsUseMarkersAndHangingIndent() {
    let rendered = render("- one\n- two\n\n1. first\n2. second")
    #expect(rendered.string.contains("•\t"))
    #expect(rendered.string.contains("1.\t"))
    let bullet = paragraph(rendered, at: "•")
    #expect((bullet?.headIndent ?? 0) > (bullet?.firstLineHeadIndent ?? 0))
    #expect(rendered.string.contains("one"))
    #expect(rendered.string.contains("second"))
  }

  @Test func nestedListsIndentFurther() {
    let rendered = render("- parent\n  - child")
    let parent = paragraph(rendered, at: "•")
    let secondBullet = (rendered.string as NSString).range(of: "•", options: [], range: NSRange(location: 1, length: rendered.length - 1))
    let child = secondBullet.location == NSNotFound
      ? nil : rendered.attributes(at: secondBullet.location, effectiveRange: nil)[.paragraphStyle] as? NSParagraphStyle
    #expect((child?.headIndent ?? 0) > (parent?.headIndent ?? 0))
  }

  @Test func codeBlocksKeepIndentAndUseMonospace() {
    let rendered = render("```swift\nstruct A {\n    let x = 1\n}\n```")
    #expect(rendered.string.contains("    let x = 1"))
    let code = attributes(rendered, at: "struct A")
    #expect((code?[.font] as? NSFont)?.isFixedPitch == true)
    #expect((code?[.font] as? NSFont)?.pointSize == 12)
    #expect(code?[.backgroundColor] != nil)
  }

  @Test func linksAreReadableAndCarryTheirDestination() {
    let rendered = render("[Mosaic](https://example.com/docs) is here.")
    let link = attributes(rendered, at: "Mosaic")
    #expect(link?[.foregroundColor] as? NSColor != nil)
    #expect(link?[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue)
    #expect(link?[.toolTip] as? String == "https://example.com/docs")
    #expect(rendered.string.contains("is here."))
  }

  @Test func tablesRenderAsAnAlignedTextGrid() {
    let rendered = render("| Name | Count |\n| --- | --- |\n| One | 1 |\n| Two | 2 |")
    #expect(rendered.string.contains("Name"))
    #expect(rendered.string.contains("Count"))
    #expect(rendered.string.contains("│"))
    #expect(rendered.string.contains("─"))
    #expect(rendered.string.contains("One"))
    #expect(font(rendered, at: "Name")?.isFixedPitch == true)
  }

  @Test func anUnclosedFenceStillReadsAsCode() {
    let rendered = render("```\nlet x = 1")
    #expect(rendered.string.contains("let x = 1"))
    #expect(font(rendered, at: "let x")?.isFixedPitch == true)
  }

  @Test func emptyInputProducesNoText() {
    #expect(render("").length == 0)
    #expect(render("   \n\n").length == 0)
  }

  @Test func rawHTMLStaysText() {
    let rendered = render("<script>alert(1)</script>")
    #expect(rendered.string.contains("<script>alert(1)</script>"))
  }

  @Test func longChineseTextKeepsEveryCharacter() {
    let text = "这是一个很长的中文段落，用来检查渲染器不会按英文词长强行拆分，也不会丢掉标点。"
    let rendered = render(text)
    #expect(rendered.string.contains(text))
    #expect(font(rendered, at: "这是")?.pointSize == 13)
  }

  @Test func blockquotesAreIndentedAndReadable() {
    let rendered = render("> quoted words\n\noutside")
    #expect(rendered.string.contains("quoted words"))
    #expect(rendered.string.contains("▍"))
    #expect((paragraph(rendered, at: "quoted")?.headIndent ?? 0) > 0)
  }

  @Test func taskListMarkersRemainReadOnlyText() {
    let rendered = render("- [x] done\n- [ ] open")
    #expect(rendered.string.contains("done"))
    #expect(rendered.string.contains("open"))
    #expect(rendered.string.contains("☑") || rendered.string.contains("[x]"))
    #expect(rendered.string.contains("☐") || rendered.string.contains("[ ]"))
  }
}
