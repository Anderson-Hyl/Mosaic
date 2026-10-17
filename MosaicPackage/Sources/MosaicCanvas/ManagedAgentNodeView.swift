import AppKit
import SwiftUI
import MosaicCore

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
      ScrollView {
        Text(entry.transcript.isEmpty ? "Send a development request here. With Loop on, Mosaic first settles the goal and plan, then waits for you to start implementation." : entry.transcript)
          .font(.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      if let permission = entry.permission {
        VStack(alignment: .leading, spacing: 8) {
          Text(permission.title).font(.callout).textSelection(.enabled)
          ScrollView { Text(permission.detail).font(.system(.callout, design: .monospaced)).textSelection(.enabled) }
            .frame(maxHeight: 140)
          HStack {
            Button("Deny") { sessions.answerPermission?(id, permission.id, false) }.contentShape(Rectangle())
            Button("Allow once") { sessions.answerPermission?(id, permission.id, true) }.contentShape(Rectangle())
          }
        }.padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
      }
      TextEditor(text: $prompt).font(.body).frame(height: 64)
        .disabled(entry.phase != .ready)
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
    }.padding(12).background(Color(nsColor: .windowBackgroundColor))
  }
}
