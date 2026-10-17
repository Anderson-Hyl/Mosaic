import AppKit

/// The checkbox list and reason field inside the dependency sheet.
final class LoopDependencyAccessoryView: NSView {
  struct Step: Equatable {
    var id: UUID
    var name: String
    var number: Int
  }

  private final class FlippedDocument: NSView {
    override var isFlipped: Bool { true }
  }

  private let steps: [Step]
  private var checkboxes: [NSButton] = []
  private let rationaleField = NSTextField()
  private let list = NSScrollView()
  private let emptyLabel = NSTextField(labelWithString: "")

  init(steps: [Step], selected: Set<UUID>, rationale: String, width: CGFloat = 440) {
    self.steps = steps
    let rowHeight: CGFloat = 24
    let visibleRows = min(max(steps.count, 1), 8)
    let listHeight = CGFloat(visibleRows) * rowHeight
    super.init(frame: NSRect(x: 0, y: 0, width: width, height: listHeight + 72))
    translatesAutoresizingMaskIntoConstraints = true

    list.frame = NSRect(x: 0, y: 72, width: width, height: listHeight)
    list.drawsBackground = false
    list.hasVerticalScroller = steps.count > visibleRows
    list.autohidesScrollers = true
    list.borderType = .noBorder
    addSubview(list)

    if steps.isEmpty {
      list.isHidden = true
      emptyLabel.stringValue = "This is the first step; it has no upstream steps."
      emptyLabel.font = .systemFont(ofSize: 12)
      emptyLabel.textColor = .secondaryLabelColor
      emptyLabel.frame = NSRect(x: 0, y: 76, width: width, height: 20)
      addSubview(emptyLabel)
    } else {
      let document = FlippedDocument(
        frame: NSRect(x: 0, y: 0, width: width, height: CGFloat(steps.count) * rowHeight)
      )
      for (index, step) in steps.enumerated() {
        let button = NSButton(
          checkboxWithTitle: "\(step.number). \(step.name)", target: nil, action: nil
        )
        button.state = selected.contains(step.id) ? .on : .off
        button.font = .systemFont(ofSize: 12)
        button.frame = NSRect(x: 0, y: CGFloat(index) * rowHeight + 2, width: width, height: 20)
        document.addSubview(button)
        checkboxes.append(button)
      }
      list.documentView = document
    }

    let reasonLabel = NSTextField(labelWithString: "Why is this correction right?")
    reasonLabel.font = .systemFont(ofSize: 11)
    reasonLabel.textColor = .secondaryLabelColor
    reasonLabel.frame = NSRect(x: 0, y: 48, width: width, height: 16)
    addSubview(reasonLabel)

    rationaleField.stringValue = rationale
    rationaleField.placeholderString = "Corrected by user."
    rationaleField.font = .systemFont(ofSize: 12)
    rationaleField.frame = NSRect(x: 0, y: 16, width: width, height: 24)
    addSubview(rationaleField)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  var selectedStepIDs: [UUID] {
    zip(steps, checkboxes).compactMap { step, box in
      box.state == .on ? step.id : nil
    }
  }

  var rationaleText: String {
    rationaleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
