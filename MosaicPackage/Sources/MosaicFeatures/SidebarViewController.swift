import AppKit
import ComposableArchitecture
import MosaicComponents
import MosaicCore
import MosaicPersistence

/// Room → Workspace tree.
///
/// Tiles are not listed; each workspace carries a count on the right instead.
@MainActor
public final class SidebarViewController: NSViewController {
  private let store: StoreOf<AppFeature>
  private var theme: MosaicTheme
  private let outlineView = MosaicOutlineView(frame: .zero)
  private let headerLabel = NSTextField(labelWithString: "Rooms")
  private let addRoomButton = MosaicButton(
    title: "",
    systemImage: "plus",
    style: .plain
  )

  public init(store: StoreOf<AppFeature>, theme: MosaicTheme = .standard) {
    self.store = store
    self.theme = theme
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func loadView() {
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 600))
    root.wantsLayer = true

    headerLabel.translatesAutoresizingMaskIntoConstraints = false
    addRoomButton.translatesAutoresizingMaskIntoConstraints = false
    outlineView.translatesAutoresizingMaskIntoConstraints = false

    addRoomButton.onActivate = { [weak self] in
      self?.store.send(.createRoomTapped)
    }
    addRoomButton.setAccessibilityLabel("Add room")

    outlineView.onSelect = { [weak self] id in
      guard let self, let selection = SidebarID.workspace(from: id) else { return }
      self.store.send(
        .workspaceSelected(roomID: selection.roomID, workspaceID: selection.workspaceID)
      )
    }
    outlineView.onContextMenu = { [weak self] id, event in
      self?.presentContextMenu(for: id, event: event)
    }

    root.addSubview(headerLabel)
    root.addSubview(addRoomButton)
    root.addSubview(outlineView)

    NSLayoutConstraint.activate([
      headerLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
      headerLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),

      addRoomButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
      addRoomButton.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),
      addRoomButton.widthAnchor.constraint(equalToConstant: 28),

      outlineView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      outlineView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      outlineView.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 8),
      outlineView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
    ])

    view = root
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    apply(theme: theme)

    observe { [weak self] in
      guard let self else { return }
      self.outlineView.items = Self.outlineItems(for: self.store.outlineWithLiveCounts)
      self.outlineView.selectedItemID = self.store.activeWorkspaceID.flatMap { workspaceID in
        self.store.roomID.map { SidebarID.workspace(roomID: $0, workspaceID: workspaceID) }
      }
    }
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    outlineView.theme = theme
    addRoomButton.theme = theme
    headerLabel.font = .systemFont(ofSize: 11, weight: .semibold)
    headerLabel.textColor = theme.colors.tertiaryText
    view.withEffectiveAppearance {
      view.layer?.backgroundColor = theme.colors.panelBackground.cgColor
    }
  }

  /// Maps the persistence outline onto generic tree rows.
  static func outlineItems(for outline: [RoomOutline]) -> [MosaicOutlineItem] {
    outline.map { room in
      MosaicOutlineItem(
        id: SidebarID.room(roomID: room.id),
        title: room.name.isEmpty ? "Untitled Room" : room.name,
        systemImage: "square.grid.2x2",
        kind: .group,
        children: room.workspaces.map { workspace in
          MosaicOutlineItem(
            id: SidebarID.workspace(roomID: room.id, workspaceID: workspace.id),
            title: workspace.name.isEmpty ? "Untitled Workspace" : workspace.name,
            systemImage: "folder",
            // The tree stops here: tiles are counted, not listed.
            badge: workspace.tileCount,
            kind: .leaf
          )
        }
      )
    }
  }

  private func presentContextMenu(for id: String?, event: NSEvent) {
    var entries: [MosaicContextMenuEntry] = [
      .item(MosaicContextMenuItem(id: "new-room", title: "New Room", systemImage: "plus.square"))
    ]
    let roomID = id.flatMap(SidebarID.roomID(from:))
    if roomID != nil {
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: "new-workspace",
            title: "New Workspace",
            systemImage: "folder.badge.plus"
          )
        )
      )
    }

    MosaicContextMenu.present(
      entries: entries,
      theme: theme,
      relativeTo: outlineView,
      event: event,
      onSelect: { [weak self] selected in
        guard let self else { return }
        switch selected {
        case "new-room":
          self.store.send(.createRoomTapped)
        case "new-workspace":
          if let roomID {
            self.store.send(.createWorkspaceTapped(roomID: roomID))
          }
        default:
          break
        }
      }
    )
  }
}

/// Encodes tree identity as a string, which is what `NSOutlineView` wants.
enum SidebarID {
  static func room(roomID: UUID) -> String { "room:\(roomID.uuidString)" }

  static func workspace(roomID: UUID, workspaceID: UUID) -> String {
    "workspace:\(roomID.uuidString):\(workspaceID.uuidString)"
  }

  /// The room a row belongs to, whether the row is the room or one of its
  /// workspaces.
  static func roomID(from id: String) -> UUID? {
    let parts = id.split(separator: ":")
    guard parts.count >= 2 else { return nil }
    return UUID(uuidString: String(parts[1]))
  }

  static func workspace(from id: String) -> (roomID: UUID, workspaceID: UUID)? {
    let parts = id.split(separator: ":")
    guard parts.count == 3, parts[0] == "workspace",
      let roomID = UUID(uuidString: String(parts[1])),
      let workspaceID = UUID(uuidString: String(parts[2]))
    else { return nil }
    return (roomID, workspaceID)
  }
}
