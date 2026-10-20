import AppKit
import MosaicComponents
import MosaicCore

/// A projection of a unified patch. `source` never includes the patch marker;
/// tabs, spaces and empty source lines remain unchanged.
struct LoopPatchLine: Equatable {
  enum Kind: Equatable { case context, addition, deletion, hunk, metadata }
  var kind: Kind
  var source: String
  var oldNumber: Int? = nil
  var newNumber: Int? = nil

  var marker: String {
    switch kind {
    case .addition: "+"
    case .deletion: "−"
    case .context: " "
    case .hunk, .metadata: ""
    }
  }
}

struct LoopPatch: Equatable {
  var raw: String
  var lines: [LoopPatchLine]
  var additions: Int { lines.filter { $0.kind == .addition }.count }
  var deletions: Int { lines.filter { $0.kind == .deletion }.count }
  var isBinary: Bool {
    lines.contains { $0.source.hasPrefix("Binary files ") || $0.source == "GIT binary patch" }
  }

  init(_ raw: String) {
    self.raw = raw
    var oldNumber: Int? = nil
    var newNumber: Int? = nil
    var inHunk = false
    // A trailing newline terminates the preceding line; it is not another
    // context line. Interior empty lines are preserved, including malformed
    // or plain-text patch payloads.
    var input = raw.components(separatedBy: "\n")
    if input.last == "" { input.removeLast() }
    if raw.isEmpty { input = [] }
    lines = input.map { text in
      if text.hasPrefix("@@"), let start = Self.hunkStart(text) {
        oldNumber = start.old
        newNumber = start.new
        inHunk = true
        return LoopPatchLine(kind: .hunk, source: text)
      }
      if text.hasPrefix("diff --git ") || text.hasPrefix("GIT binary patch")
        || text.hasPrefix("Binary files ") {
        inHunk = false
      }
      if inHunk, let prefix = text.first {
        switch prefix {
        case "+":
          let result = LoopPatchLine(kind: .addition, source: String(text.dropFirst()), newNumber: newNumber)
          if let number = newNumber { newNumber = number < Int.max ? number + 1 : nil }
          return result
        case "-":
          let result = LoopPatchLine(kind: .deletion, source: String(text.dropFirst()), oldNumber: oldNumber)
          if let number = oldNumber { oldNumber = number < Int.max ? number + 1 : nil }
          return result
        case " ":
          let result = LoopPatchLine(
            kind: .context, source: String(text.dropFirst()), oldNumber: oldNumber, newNumber: newNumber)
          if let number = oldNumber { oldNumber = number < Int.max ? number + 1 : nil }
          if let number = newNumber { newNumber = number < Int.max ? number + 1 : nil }
          return result
        default: break
        }
      }
      return LoopPatchLine(kind: .metadata, source: text)
    }
  }

  private static func hunkStart(_ text: String) -> (old: Int, new: Int)? {
    let parts = text.split(separator: " ")
    guard parts.count >= 4, parts[0] == "@@", parts[3] == "@@",
      parts[1].hasPrefix("-"), parts[2].hasPrefix("+"),
      let oldStart = parts[1].dropFirst().split(separator: ",").first,
      let newStart = parts[2].dropFirst().split(separator: ",").first,
      let old = Int(oldStart), let new = Int(newStart), old >= 0, new >= 0
    else { return nil }
    return (old, new)
  }
}

/// A native source reader, kept separate from Markdown and the canvas scroll.
/// File choice, selection and scroll survive unchanged task rerenders.
@MainActor
final class LoopDiffReadingView: NSView {
  /// Explicitly quotes source into the tile's conversation; selecting text
  /// alone has no effect on the task or execution permission.
  var onQuoteSelection: ((String, String) -> Void)? {
    didSet { discussButton.isEnabled = onQuoteSelection != nil && !files.isEmpty }
  }

  private struct File {
    var group: String
    var intent: String
    var file: LoopDiffFile
    var key: String { group + "\n" + file.path }
  }

  private let filesButton = NSPopUpButton(frame: .zero, pullsDown: false)
  private let stats = NSTextField(labelWithString: "")
  private let intent = NSTextField(wrappingLabelWithString: "")
  private let copyButton = NSButton(title: "Copy patch", target: nil, action: nil)
  private let discussButton = NSButton(title: "Discuss selection", target: nil, action: nil)
  private let scroll = NSScrollView()
  private let source = NSTextView()
  private var groups: [LoopDiffGroup] = []
  private var files: [File] = []
  private var theme = MosaicTheme.standard
  private var appearanceName: NSAppearance.Name?
  private var selectedKey: String?
  private var positions: [String: NSPoint] = [:]

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    filesButton.target = self
    filesButton.action = #selector(selectFile)
    filesButton.setAccessibilityLabel("Changed file")
    filesButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    filesButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
    copyButton.target = self
    copyButton.action = #selector(copyPatch)
    copyButton.bezelStyle = .rounded
    copyButton.setContentHuggingPriority(.required, for: .horizontal)
    discussButton.target = self
    discussButton.action = #selector(quoteSelection)
    discussButton.bezelStyle = .rounded
    discussButton.isEnabled = false
    discussButton.toolTip = "Quote selected diff text in the conversation below."
    discussButton.setContentHuggingPriority(.required, for: .horizontal)
    let header = NSStackView(views: [filesButton, discussButton, copyButton])
    header.orientation = .horizontal
    header.spacing = 8
    intent.maximumNumberOfLines = 2
    intent.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    for view in [header, stats, intent, scroll] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }
    source.isEditable = false
    source.isSelectable = true
    source.isRichText = true
    source.importsGraphics = false
    source.isAutomaticLinkDetectionEnabled = false
    source.isVerticallyResizable = true
    source.isHorizontallyResizable = true
    source.minSize = .zero
    source.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    source.textContainerInset = NSSize(width: 10, height: 10)
    source.textContainer?.widthTracksTextView = false
    source.textContainer?.containerSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    source.setAccessibilityLabel("Unified diff, old line, new line, change, source")
    scroll.documentView = source
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = true
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = .overlay
    scroll.borderType = .noBorder
    NSLayoutConstraint.activate([
      header.leadingAnchor.constraint(equalTo: leadingAnchor),
      header.trailingAnchor.constraint(equalTo: trailingAnchor),
      header.topAnchor.constraint(equalTo: topAnchor),
      stats.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
      stats.trailingAnchor.constraint(equalTo: trailingAnchor),
      stats.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
      intent.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
      intent.trailingAnchor.constraint(equalTo: trailingAnchor),
      intent.topAnchor.constraint(equalTo: stats.bottomAnchor, constant: 4),
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
      scroll.topAnchor.constraint(equalTo: intent.bottomAnchor, constant: 8),
      scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layout() {
    super.layout()
    sizeSourceToContent()
  }

  func configure(groups: [LoopDiffGroup], theme: MosaicTheme) {
    let appearance = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
    guard groups != self.groups || theme != self.theme || appearance != appearanceName || files.isEmpty else { return }
    savePosition()
    self.groups = groups
    self.theme = theme
    appearanceName = appearance
    files = groups.flatMap { group in
      group.files.map { File(group: group.title, intent: group.intent, file: $0) }
    }
    filesButton.removeAllItems()
    for file in files { filesButton.addItem(withTitle: file.file.path) }
    let index = files.firstIndex { $0.key == selectedKey } ?? 0
    filesButton.selectItem(at: index)
    filesButton.isEnabled = files.count > 1
    copyButton.isEnabled = !files.isEmpty
    discussButton.isEnabled = onQuoteSelection != nil && !files.isEmpty
    showFile(at: index)
  }

  private func savePosition() {
    if let selectedKey { positions[selectedKey] = scroll.contentView.bounds.origin }
  }

  @objc private func selectFile() {
    savePosition()
    showFile(at: filesButton.indexOfSelectedItem)
  }

  private func showFile(at index: Int) {
    let colors = theme.colors
    stats.font = theme.fontCaption
    stats.textColor = colors.grayText
    intent.font = theme.fontRegular
    intent.textColor = colors.grayText
    filesButton.font = theme.fontMedium
    copyButton.font = theme.fontCaption
    discussButton.font = theme.fontCaption
    scroll.backgroundColor = colors.controlTrack
    source.backgroundColor = colors.controlTrack
    source.insertionPointColor = colors.text
    guard files.indices.contains(index) else {
      selectedKey = nil
      stats.stringValue = "No changed files"
      intent.stringValue = ""
      source.string = "This attempt has no diff to show."
      source.font = theme.fontRegular
      source.textColor = colors.grayText
      return
    }
    let file = files[index]
    selectedKey = file.key
    let patch = LoopPatch(file.file.patch)
    stats.stringValue = "\(index + 1) / \(files.count) files · +\(patch.additions) −\(patch.deletions)"
      + (patch.isBinary ? " · Binary file" : "")
      + (file.file.noise ? " · Generated or formatting change" : "")
    intent.stringValue = [file.group, file.intent].filter { !$0.isEmpty }.joined(separator: " · ")
    source.textStorage?.setAttributedString(Self.attributed(patch, theme: theme))
    sizeSourceToContent()
    let position = positions[file.key] ?? .zero
    scroll.contentView.scroll(to: position)
    scroll.reflectScrolledClipView(scroll.contentView)
  }

  private func sizeSourceToContent() {
    guard let container = source.textContainer, let manager = source.layoutManager else { return }
    manager.ensureLayout(for: container)
    let used = manager.usedRect(for: container)
    let size = NSSize(
      width: max(ceil(used.maxX + source.textContainerInset.width * 2), scroll.contentSize.width),
      height: max(ceil(used.maxY + source.textContainerInset.height * 2), scroll.contentSize.height))
    if source.frame.size != size { source.setFrameSize(size) }
  }

  static func attributed(_ patch: LoopPatch, theme: MosaicTheme) -> NSAttributedString {
    let font = NSFont.monospacedSystemFont(ofSize: theme.fontSizeBody, weight: .regular)
    let colors = theme.colors
    let output = NSMutableAttributedString(string: "")
    let largest = patch.lines.flatMap { [$0.oldNumber, $0.newNumber].compactMap { $0 } }.max() ?? 1
    let digits = max(3, String(largest).count)
    let paragraph = NSMutableParagraphStyle()
    paragraph.minimumLineHeight = 20
    paragraph.maximumLineHeight = 20
    paragraph.lineBreakMode = .byClipping
    let charWidth = (" " as NSString).size(withAttributes: [.font: font]).width
    paragraph.defaultTabInterval = charWidth * 4
    // Explicit stops begin at the source column so its leading tab is four
    // source cells, independent of the width of the line-number gutter.
    let sourceOffset = CGFloat(digits * 2 + 5) * charWidth
    paragraph.tabStops = (1...128).map {
      NSTextTab(textAlignment: .left, location: sourceOffset + CGFloat($0 * 4) * charWidth)
    }
    let base: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: paragraph, .foregroundColor: colors.text]
    for line in patch.lines {
      var attributes = base
      switch line.kind {
      case .addition: attributes[.backgroundColor] = colors.success.withAlphaComponent(theme.alphaHover)
      case .deletion: attributes[.backgroundColor] = colors.danger.withAlphaComponent(theme.alphaHover)
      case .hunk:
        attributes[.foregroundColor] = colors.accent
        attributes[.backgroundColor] = colors.accent.withAlphaComponent(theme.alphaSubtle)
      case .metadata: attributes[.foregroundColor] = colors.grayText
      case .context: break
      }
      func number(_ value: Int?) -> String {
        let text = value.map(String.init) ?? ""
        return String(repeating: " ", count: max(0, digits - text.count)) + text
      }
      let gutter = "\(number(line.oldNumber)) \(number(line.newNumber)) \(line.marker.padding(toLength: 1, withPad: " ", startingAt: 0))  "
      let rendered = NSMutableAttributedString(string: gutter + line.source + "\n", attributes: attributes)
      rendered.addAttribute(.foregroundColor, value: colors.tertiaryText, range: NSRange(location: 0, length: gutter.utf16.count))
      if line.kind == .addition || line.kind == .deletion {
        rendered.addAttribute(.foregroundColor, value: line.kind == .addition ? colors.success : colors.danger,
          range: NSRange(location: digits * 2 + 2, length: 1))
      }
      output.append(rendered)
    }
    if output.length == 0 { output.append(NSAttributedString(string: "Empty patch", attributes: base)) }
    return output
  }

  @objc private func copyPatch() {
    guard files.indices.contains(filesButton.indexOfSelectedItem) else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(files[filesButton.indexOfSelectedItem].file.patch, forType: .string)
  }

  @objc private func quoteSelection() {
    guard let onQuoteSelection, files.indices.contains(filesButton.indexOfSelectedItem) else { return }
    let range = source.selectedRange()
    let text = source.string as NSString
    guard range.location != NSNotFound, range.length > 0,
      range.location <= text.length, range.length <= text.length - range.location
    else {
      stats.stringValue = "Select code in the diff, then click Discuss selection."
      return
    }
    let selected = text.substring(with: range)
    let quote = Self.boundedQuote(selected)
    if quote != selected { stats.stringValue = "Selection quoted · truncated to 8 KB" }
    onQuoteSelection(files[filesButton.indexOfSelectedItem].file.path, quote)
  }

  /// Includes the notice in the byte budget and never cuts a Unicode scalar.
  static func boundedQuote(_ text: String) -> String {
    let limit = 8 * 1024
    guard text.utf8.count > limit else { return text }
    let notice = "\n[Selection truncated to 8 KB.]"
    let budget = limit - notice.utf8.count
    var count = 0
    var end = text.unicodeScalars.startIndex
    while end < text.unicodeScalars.endIndex {
      let bytes = text.unicodeScalars[end].utf8.count
      guard count + bytes <= budget else { break }
      count += bytes
      end = text.unicodeScalars.index(after: end)
    }
    return String(text.unicodeScalars[..<end]) + notice
  }
}
