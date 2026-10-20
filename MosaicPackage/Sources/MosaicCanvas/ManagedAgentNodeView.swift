import AppKit
import MosaicComponents
import MosaicCore
import SwiftyChat
import SwiftUI

@MainActor
final class ManagedAgentNodeView: NSView {
  var onClose: (() -> Void)?
  var onMaximize: (() -> Void)?
  var onLoopChanged: ((Bool) -> Void)?
  private var host: FirstMouseHostingView<ManagedAgentBody>?

  init(node: CanvasNode, armed: Bool) {
    super.init(frame: .zero)
    apply(node: node, armed: armed)
  }
  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func apply(node: CanvasNode, armed: Bool) {
    guard let configuration = ManagedAgentConfiguration.parse(node.content) else { return }
    let body = ManagedAgentBody(id: node.id.rawValue, configuration: configuration, armed: armed,
      onClose: { [weak self] in self?.onClose?() }, onMaximize: { [weak self] in self?.onMaximize?() },
      onLoopChanged: { [weak self] value in self?.onLoopChanged?(value) })
    if let host { host.rootView = body }
    else {
      let view = FirstMouseHostingView(rootView: body)
      view.frame = bounds
      view.autoresizingMask = [.width, .height]
      addSubview(view)
      host = view
    }
  }
}

private struct ManagedAgentBody: View {
  let id: UUID
  let configuration: ManagedAgentConfiguration
  let armed: Bool
  let onClose: () -> Void
  let onMaximize: () -> Void
  let onLoopChanged: (Bool) -> Void
  @State private var prompt = ""
  @State private var scrollToBottom = false
  private var sessions: ManagedAgentSessionStore { .shared }
  private var entry: ManagedAgentSessionStore.Entry { sessions.entries[id] ?? .init() }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(configuration.adapterID.capitalized).font(.headline)
        Spacer()
        Toggle("Loop", isOn: Binding(get: { armed }, set: onLoopChanged))
          .toggleStyle(.switch).disabled(!entry.loopAvailable && !armed)
        Button(action: onMaximize) {
          Image(systemName: "arrow.up.left.and.arrow.down.right").padding(4).contentShape(Rectangle())
        }.help("Maximize")
        Button(action: onClose) {
          Image(systemName: "xmark").padding(4).contentShape(Rectangle())
        }.help("Close")
      }
      Text(entry.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
      if entry.phase == .idle || entry.phase == .failed {
        HStack {
          Button(entry.phase == .idle ? "Prepare session" : "Prepare again") {
            sessions.close?(id)
            sessions.prepare?(id, configuration)
          }.contentShape(Rectangle())
          ForEach(entry.authentication, id: \.id) { method in
            Button(method.name) { sessions.authenticate?(id, method.id) }.contentShape(Rectangle())
          }
        }
      }
      ZStack {
        ChatView(
          messages: Binding(get: { chatMessages }, set: { _ in }),
          scrollToBottom: $scrollToBottom,
          dateHeaderTimeInterval: .greatestFiniteMagnitude
        ) {
          composer
        }
        .registerCustomCell { data in
          if let payload = data as? ManagedBubblePayload {
            ConversationBubble(
              text: payload.text, isUser: payload.isUser, author: payload.author,
              timestamp: payload.timestamp, showsHeader: payload.showsHeader,
              markdown: payload.markdown, theme: .standard
            )
          } else {
            EmptyView()
          }
        }
        .environment(\.chatStyle, chatStyle)
        if entry.displayMessages.isEmpty {
          Text("No messages yet. Write a request below.")
            .font(.body)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        }
      }
      .onChange(of: entry.displayMessages.count) { _, _ in scrollToBottom = true }
      .onAppear { scrollToBottom = true }
    }.padding(12).background(Color(nsColor: .windowBackgroundColor))
  }

  private var composer: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let permission = entry.permission {
        permissionCard(permission)
      }
      ZStack(alignment: .topLeading) {
        TextEditor(text: $prompt)
          .font(.body)
          .scrollContentBackground(.hidden)
          .padding(6)
          .frame(height: 72)
          .background(Color(nsColor: .textBackgroundColor))
          .clipShape(RoundedRectangle(cornerRadius: 7))
          .overlay {
            RoundedRectangle(cornerRadius: 7)
              .strokeBorder(Color(nsColor: .separatorColor))
          }
          .disabled(entry.phase != .ready)
        if prompt.isEmpty {
          Text("Message \(configuration.adapterID.capitalized)…")
            .font(.body)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .allowsHitTesting(false)
        }
      }
      HStack {
        Text(configuration.directory).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        Spacer()
        if entry.phase == .running || entry.phase == .stopping || entry.phase == .preparing {
          Button(entry.phase == .stopping ? "Waiting to stop…" : "Stop") { sessions.stop?(id) }
            .disabled(entry.phase == .stopping).contentShape(Rectangle())
        } else {
          Button("Send") {
            let text = prompt
            prompt = ""
            sessions.submit?(id, text)
          }.disabled(entry.phase != .ready || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .contentShape(Rectangle())
        }
      }
    }
  }

  private func permissionCard(_ permission: ManagedAgentSessionStore.Permission) -> some View {
    let summary = ManagedAgentPermissionSummary.parse(permission.detail)
    return VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 7) {
        Image(systemName: "lock.shield")
          .foregroundStyle(.secondary)
        Text(permission.title)
          .font(.callout.weight(.semibold))
          .lineLimit(1)
          .textSelection(.enabled)
        Spacer()
        if let kind = summary?.kind {
          Text(kind).font(.caption).foregroundStyle(.secondary)
        }
      }
      if let summary, !summary.arguments.isEmpty {
        Text(summary.arguments.map { "\($0.name): \($0.value)" }.joined(separator: "  ·  "))
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(2)
          .textSelection(.enabled)
      }
      HStack {
        Button("Deny") { sessions.answerPermission?(id, permission.id, false) }
          .contentShape(Rectangle())
        Button("Allow once") { sessions.answerPermission?(id, permission.id, true) }
          .contentShape(Rectangle())
        Spacer()
      }
      if summary != nil {
        DisclosureGroup("Raw request") {
          ScrollView {
            Text(permission.detail)
              .font(.system(.caption, design: .monospaced))
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .frame(maxHeight: 100)
        }
        .font(.caption)
      }
    }
    .padding(10)
    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
  }

  private var chatMessages: [ManagedAgentChatMessage] {
    var previous: ManagedAgentMessage?
    return entry.displayMessages.map { message in
      let isAgent = message.role == .agent
      let showsHeader = isAgent && previous?.role != .agent
      previous = message
      return ManagedAgentChatMessage(
        id: message.id,
        user: ManagedAgentChatUser(id: message.role.rawValue,
          userName: isAgent ? "Agent" : message.role == .user ? "You" : "Mosaic"),
        messageKind: .custom(ManagedBubblePayload(
          text: message.text,
          isUser: message.role == .user,
          author: message.role == .user ? "You" : "Agent",
          timestamp: Date(),
          showsHeader: showsHeader,
          markdown: isAgent
        )),
        isSender: message.role == .user,
        date: Date()
      )
    }
  }

  private var chatStyle: ChatMessageCellStyle {
    ChatMessageCellStyle(
      incomingTextStyle: TextCellStyle(
        textStyle: CommonTextStyle(textColor: .primary, font: .body),
        textPadding: 9,
        cellBackgroundColor: Color(nsColor: .controlBackgroundColor),
        cellShadowRadius: 0
      ),
      outgoingTextStyle: TextCellStyle(
        textStyle: CommonTextStyle(textColor: .white, font: .body),
        textPadding: 9,
        cellBackgroundColor: .accentColor,
        cellShadowRadius: 0
      ),
      incomingAvatarStyle: AvatarStyle(imageStyle: CommonImageStyle(imageSize: .zero)),
      outgoingAvatarStyle: AvatarStyle(imageStyle: CommonImageStyle(imageSize: .zero))
    )
  }
}

private struct ManagedAgentPermissionSummary {
  struct Argument {
    let name: String
    let value: String
  }
  let server: String?
  let tool: String?
  let kind: String?
  let arguments: [Argument]

  static func parse(_ detail: String) -> Self? {
    guard let data = detail.data(using: .utf8),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    let raw = root["rawInput"] as? [String: Any]
    let arguments = (raw?["arguments"] as? [String: Any] ?? [:])
      .map { Argument(name: $0.key, value: display($0.value)) }
      .sorted { $0.name < $1.name }
    return Self(
      server: raw?["server"] as? String,
      tool: raw?["tool"] as? String,
      kind: root["kind"] as? String,
      arguments: arguments
    )
  }

  private static func display(_ value: Any) -> String {
    switch value {
    case let value as String: value.isEmpty ? "\"\"" : value
    case let value as Bool: value ? "true" : "false"
    case let value as NSNumber: value.stringValue
    case let value as [Any]: value.map { display($0) }.joined(separator: ", ")
    case let value as [String: Any]:
      value.map { "\($0.key): \(display($0.value))" }.sorted().joined(separator: ", ")
    default: String(describing: value)
    }
  }
}

private struct ManagedAgentChatUser: ChatUser {
  let id: String
  let userName: String
  var avatar: NSImage? { nil }
  var avatarURL: URL? { nil }
}

private struct ManagedAgentChatMessage: ChatMessage {
  typealias User = ManagedAgentChatUser
  let id: UUID
  let user: ManagedAgentChatUser
  let messageKind: ChatMessageKind
  let isSender: Bool
  let date: Date
}

private struct ManagedBubblePayload {
  let text: String
  let isUser: Bool
  let author: String
  let timestamp: Date?
  let showsHeader: Bool
  let markdown: Bool
}
