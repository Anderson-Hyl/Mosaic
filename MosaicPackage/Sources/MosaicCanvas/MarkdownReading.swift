import AppKit
import Markdown
import MosaicComponents

/// A bounded native reading layer for the explanations inside Task loop
/// tiles. Structured status, diffs and check rows stay outside this renderer;
/// only the prose body is parsed as Markdown.
///
/// This is intentionally not a general Markdown editor or a web view. It
/// supports CommonMark blocks plus the GFM extensions the reading design
/// calls for: tables, strikethrough and read-only task list markers.
@MainActor
enum MarkdownReading {
  static let bodySize: CGFloat = 13
  static let sectionSize: CGFloat = 13
  static let titleSize: CGFloat = 16
  static let codeSize: CGFloat = 12

  private struct CacheEntry {
    var text: String
    var theme: MosaicTheme
    var value: NSAttributedString
  }

  /// Parsing happens on the main actor and is reused until the prose or the
  /// theme changes. Heartbeat-driven repaints must not re-parse a long plan.
  private static var cache: [CacheEntry] = []

  static func attributed(_ text: String, theme: MosaicTheme) -> NSAttributedString {
    if let hit = cache.first(where: { $0.text == text && $0.theme == theme }) {
      return hit.value
    }
    let value = render(text, theme: theme)
    cache.insert(CacheEntry(text: text, theme: theme, value: value), at: 0)
    if cache.count > 64 { cache.removeLast() }
    return value
  }

  private static func render(_ text: String, theme: MosaicTheme) -> NSAttributedString {
    let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !source.isEmpty else { return NSAttributedString() }
    let document = Document(parsing: source)
    let result = NSMutableAttributedString()
    appendBlocks(Array(document.children), depth: 0, quote: 0, theme: theme, into: result)
    if result.length == 0 {
      return fallback(source, theme: theme)
    }
    return result
  }

  // MARK: - Blocks

  private static func appendBlocks(
    _ blocks: [Markup], depth: Int, quote: Int, theme: MosaicTheme,
    into result: NSMutableAttributedString
  ) {
    for block in blocks {
      switch block {
      case let heading as Heading:
        appendHeading(heading, quote: quote, theme: theme, into: result)
      case let paragraph as Paragraph:
        appendParagraph(paragraph, quote: quote, theme: theme, into: result)
      case let list as UnorderedList:
        appendList(
          Array(list.children), ordered: false, start: 1, depth: depth, quote: quote,
          theme: theme, into: result
        )
      case let list as OrderedList:
        appendList(
          Array(list.children), ordered: true, start: Int(list.startIndex), depth: depth,
          quote: quote, theme: theme, into: result
        )
      case let code as CodeBlock:
        appendCode(code.code, quote: quote, theme: theme, into: result)
      case let quoteBlock as BlockQuote:
        appendBlocks(
          Array(quoteBlock.children), depth: depth, quote: quote + 1, theme: theme,
          into: result
        )
      case is ThematicBreak:
        appendParagraphText(
          "────────", style: Style(color: theme.colors.tertiaryText),
          paragraph: bodyParagraph(theme: theme), theme: theme, into: result
        )
      case let table as Table:
        appendTable(table, theme: theme, into: result)
      case let html as HTMLBlock:
        appendRaw(html.rawHTML, theme: theme, into: result)
      case let item as ListItem:
        appendBlocks(Array(item.children), depth: depth, quote: quote, theme: theme, into: result)
      default:
        appendRaw(block.format(), theme: theme, into: result)
      }
    }
  }

  private static func appendHeading(
    _ heading: Heading, quote: Int, theme: MosaicTheme, into result: NSMutableAttributedString
  ) {
    let size = heading.level == 1 ? titleSize : sectionSize
    let style = Style(bold: true, color: theme.colors.text, size: size)
    let paragraph = headingParagraph(level: heading.level, quote: quote)
    if quote > 0 {
      appendParagraphText(
        "▍ ", style: Style(bold: true, color: theme.colors.tertiaryText, size: size),
        paragraph: paragraph, theme: theme, into: result
      )
    }
    appendInlines(Array(heading.children), style: style, paragraph: paragraph, theme: theme, into: result)
    appendParagraphText("\n", style: style, paragraph: paragraph, theme: theme, into: result)
  }

  private static func appendParagraph(
    _ paragraph: Paragraph, quote: Int, theme: MosaicTheme, into result: NSMutableAttributedString
  ) {
    let color = quote > 0 ? theme.colors.grayText : theme.colors.text
    let style = Style(color: color)
    let paragraphStyle = bodyParagraph(theme: theme, quote: quote)
    if quote > 0 {
      appendParagraphText(
        "▍ ", style: Style(color: theme.colors.tertiaryText), paragraph: paragraphStyle,
        theme: theme, into: result
      )
    }
    appendInlines(
      Array(paragraph.children), style: style, paragraph: paragraphStyle, theme: theme, into: result
    )
    appendParagraphText("\n", style: style, paragraph: paragraphStyle, theme: theme, into: result)
  }

  private static func appendList(
    _ items: [Markup], ordered: Bool, start: Int, depth: Int, quote: Int,
    theme: MosaicTheme, into result: NSMutableAttributedString
  ) {
    for (offset, item) in items.enumerated() {
      guard let listItem = item as? ListItem else { continue }
      let marker: String
      if let checkbox = listItem.checkbox {
        marker = checkbox == .checked ? "☑\t" : "☐\t"
      } else {
        marker = ordered ? "\(start + offset).\t" : "•\t"
      }
      let paragraph = listParagraph(depth: depth, quote: quote)
      let style = Style(color: quote > 0 ? theme.colors.grayText : theme.colors.text)
      var wroteFirst = false
      for child in Array(listItem.children) {
        if let text = child as? Paragraph {
          if !wroteFirst {
            appendParagraphText(
              marker, style: Style(color: theme.colors.tertiaryText), paragraph: paragraph,
              theme: theme, into: result
            )
            wroteFirst = true
          }
          if quote > 0 {
            appendParagraphText(
              "▍ ", style: Style(color: theme.colors.tertiaryText), paragraph: paragraph,
              theme: theme, into: result
            )
          }
          appendInlines(
            Array(text.children), style: style, paragraph: paragraph, theme: theme, into: result
          )
          appendParagraphText("\n", style: style, paragraph: paragraph, theme: theme, into: result)
        } else if child is UnorderedList || child is OrderedList {
          appendBlocks([child], depth: depth + 1, quote: quote, theme: theme, into: result)
        } else if let code = child as? CodeBlock {
          appendCode(code.code, quote: quote, theme: theme, into: result)
        } else {
          appendBlocks([child], depth: depth, quote: quote, theme: theme, into: result)
        }
      }
      if !wroteFirst {
        appendParagraphText(
          marker, style: Style(color: theme.colors.tertiaryText), paragraph: paragraph,
          theme: theme, into: result
        )
      }
    }
  }

  private static func appendCode(
    _ code: String, quote: Int, theme: MosaicTheme, into result: NSMutableAttributedString
  ) {
    let text = code.hasSuffix("\n") ? code : code + "\n"
    let paragraph = codeParagraph(quote: quote)
    let style = Style(
      mono: true, color: theme.colors.text, background: theme.colors.subtleBorder.withAlphaComponent(0.22)
    )
    appendParagraphText(text, style: style, paragraph: paragraph, theme: theme, into: result)
  }

  private static func appendTable(
    _ table: Table, theme: MosaicTheme, into result: NSMutableAttributedString
  ) {
    let header = Array(table.head.cells.map { plainText($0) })
    let rows = Array(table.body.rows.map { Array($0.cells.map { plainText($0) }) })
    let columns = max(header.count, rows.map(\.count).max() ?? 0)
    guard columns > 0 else { return }
    let widths = (0..<columns).map { column -> Int in
      let values = [header[safe: column] ?? ""] + rows.map { $0[safe: column] ?? "" }
      let longest = values.map { displayWidth($0) }.max() ?? 1
      return min(max(longest, 1), 32)
    }
    func line(_ cells: [String]) -> String {
      (0..<columns).map { column in
        let value = cells[safe: column] ?? ""
        let width = widths[column]
        let clipped = clip(value, width: width)
        return clipped + String(repeating: " ", count: max(0, width - displayWidth(clipped)))
      }.joined(separator: " │ ")
    }
    let separator = widths.map { String(repeating: "─", count: $0) }.joined(separator: "─┼─")
    var lines: [String] = []
    if !header.isEmpty { lines.append(line(header)) }
    lines.append(separator)
    for row in rows { lines.append(line(row)) }
    let style = Style(mono: true, color: theme.colors.text)
    let paragraph = codeParagraph(quote: 0)
    appendParagraphText(
      lines.joined(separator: "\n") + "\n", style: style, paragraph: paragraph,
      theme: theme, into: result
    )
  }

  private static func appendRaw(
    _ text: String, theme: MosaicTheme, into result: NSMutableAttributedString
  ) {
    guard !text.isEmpty else { return }
    let value = text.hasSuffix("\n") ? text : text + "\n"
    appendParagraphText(
      value, style: Style(mono: true, color: theme.colors.tertiaryText),
      paragraph: codeParagraph(quote: 0), theme: theme, into: result
    )
  }

  private static func fallback(_ text: String, theme: MosaicTheme) -> NSAttributedString {
    let result = NSMutableAttributedString()
    appendParagraphText(
      text + (text.hasSuffix("\n") ? "" : "\n"), style: Style(color: theme.colors.text),
      paragraph: bodyParagraph(theme: theme), theme: theme, into: result
    )
    return result
  }

  // MARK: - Inline content

  private struct Style {
    var bold = false
    var italic = false
    var mono = false
    var strike = false
    var underline = false
    var color: NSColor
    var background: NSColor?
    var tooltip: String?
    var size: CGFloat?

    func bolded() -> Style {
      var copy = self
      copy.bold = true
      return copy
    }

    func italicized() -> Style {
      var copy = self
      copy.italic = true
      return copy
    }
  }

  private static func appendInlines(
    _ nodes: [Markup], style: Style, paragraph: NSParagraphStyle, theme: MosaicTheme,
    into result: NSMutableAttributedString
  ) {
    for node in nodes {
      switch node {
      case let text as Text:
        appendParagraphText(text.string, style: style, paragraph: paragraph, theme: theme, into: result)
      case let code as InlineCode:
        appendParagraphText(
          code.code,
          style: Style(
            mono: true, color: theme.colors.text,
            background: theme.colors.subtleBorder.withAlphaComponent(0.22)
          ),
          paragraph: paragraph, theme: theme, into: result
        )
      case let strong as Strong:
        appendInlines(
          Array(strong.children), style: style.bolded(), paragraph: paragraph, theme: theme,
          into: result
        )
      case let emphasis as Emphasis:
        appendInlines(
          Array(emphasis.children), style: style.italicized(), paragraph: paragraph, theme: theme,
          into: result
        )
      case let strike as Strikethrough:
        var struck = style
        struck.strike = true
        appendInlines(
          Array(strike.children), style: struck, paragraph: paragraph, theme: theme, into: result
        )
      case let link as Link:
        var linked = style
        linked.color = theme.colors.accent
        linked.underline = true
        linked.tooltip = link.destination
        appendInlines(
          Array(link.children), style: linked, paragraph: paragraph, theme: theme, into: result
        )
      case let image as Image:
        let alt = plainText(image)
        appendParagraphText(
          alt.isEmpty ? "[Image]" : "[\(alt)]", style: style, paragraph: paragraph,
          theme: theme, into: result
        )
      case is SoftBreak:
        appendParagraphText(" ", style: style, paragraph: paragraph, theme: theme, into: result)
      case is LineBreak:
        appendParagraphText("\n", style: style, paragraph: paragraph, theme: theme, into: result)
      case let html as InlineHTML:
        appendParagraphText(
          html.rawHTML, style: Style(mono: true, color: theme.colors.tertiaryText),
          paragraph: paragraph, theme: theme, into: result
        )
      default:
        appendParagraphText(
          node.format(), style: style, paragraph: paragraph, theme: theme, into: result
        )
      }
    }
  }

  private static func appendParagraphText(
    _ text: String, style: Style, paragraph: NSParagraphStyle, theme: MosaicTheme,
    into result: NSMutableAttributedString
  ) {
    guard !text.isEmpty else { return }
    var attributes: [NSAttributedString.Key: Any] = [
      .font: font(style, theme: theme),
      .foregroundColor: style.color,
      .paragraphStyle: paragraph,
    ]
    if style.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
    if style.strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
    if let background = style.background { attributes[.backgroundColor] = background }
    if let tooltip = style.tooltip { attributes[.toolTip] = tooltip }
    result.append(NSAttributedString(string: text, attributes: attributes))
  }

  private static func font(_ style: Style, theme: MosaicTheme) -> NSFont {
    if style.mono {
      return .monospacedSystemFont(ofSize: codeSize, weight: style.bold ? .medium : .regular)
    }
    let size = style.size ?? bodySize
    var font = NSFont.systemFont(ofSize: size, weight: style.bold ? .semibold : .regular)
    if style.italic {
      font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
    }
    return font
  }

  // MARK: - Paragraph styles

  private static func bodyParagraph(theme: MosaicTheme, quote: Int = 0) -> NSParagraphStyle {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineSpacing = 4
    paragraph.paragraphSpacing = 12
    paragraph.firstLineHeadIndent = CGFloat(quote) * 14
    paragraph.headIndent = CGFloat(quote) * 14
    return paragraph
  }

  private static func headingParagraph(level: Int, quote: Int = 0) -> NSParagraphStyle {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineSpacing = 3
    paragraph.paragraphSpacingBefore = level == 1 ? 8 : 14
    paragraph.paragraphSpacing = 8
    paragraph.firstLineHeadIndent = CGFloat(quote) * 14
    paragraph.headIndent = CGFloat(quote) * 14
    return paragraph
  }

  private static func listParagraph(depth: Int, quote: Int) -> NSParagraphStyle {
    let paragraph = NSMutableParagraphStyle()
    let base = CGFloat(depth) * 22 + CGFloat(quote) * 14
    paragraph.firstLineHeadIndent = base
    paragraph.headIndent = base + 22
    paragraph.tabStops = [NSTextTab(textAlignment: .left, location: base + 22)]
    paragraph.lineSpacing = 3
    paragraph.paragraphSpacing = 4
    return paragraph
  }

  private static func codeParagraph(quote: Int) -> NSParagraphStyle {
    let paragraph = NSMutableParagraphStyle()
    let base = CGFloat(quote) * 14
    paragraph.firstLineHeadIndent = base + 10
    paragraph.headIndent = base + 10
    paragraph.lineSpacing = 2
    paragraph.paragraphSpacing = 10
    return paragraph
  }

  // MARK: - Plain text

  private static func plainText(_ markup: Markup) -> String {
    switch markup {
    case let text as Text: return text.string
    case let code as InlineCode: return code.code
    case let link as Link: return Array(link.children).map(plainText).joined()
    case let strong as Strong: return Array(strong.children).map(plainText).joined()
    case let emphasis as Emphasis: return Array(emphasis.children).map(plainText).joined()
    case let strike as Strikethrough: return Array(strike.children).map(plainText).joined()
    case let image as Image: return Array(image.children).map(plainText).joined()
    case let cell as Table.Cell: return Array(cell.children).map(plainText).joined()
    case is SoftBreak, is LineBreak: return " "
    case let html as InlineHTML: return html.rawHTML
    default: return markup.format()
    }
  }

  private static func displayWidth(_ text: String) -> Int {
    text.reduce(0) { width, character in
      let scalar = character.unicodeScalars.first?.value ?? 0
      return width + (scalar >= 0x2E80 ? 2 : 1)
    }
  }

  private static func clip(_ text: String, width: Int) -> String {
    guard displayWidth(text) > width else { return text }
    var result = ""
    var used = 0
    for character in text {
      let scalar = character.unicodeScalars.first?.value ?? 0
      let next = used + (scalar >= 0x2E80 ? 2 : 1)
      if next > max(0, width - 1) { break }
      result.append(character)
      used = next
    }
    return result + "…"
  }
}

private extension Array {
  subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
