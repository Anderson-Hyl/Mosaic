import AppKit
import MosaicComponents
import MosaicCore
import SwiftUI

/// A task or step as one message stream. Pinned plan/acceptance stay in the
/// header; steps and the conversation share the scrolling list.
@MainActor
struct LoopMessageSurface: View {
  let task: LoopTask
  let tileID: UUID
  let theme: MosaicTheme
  let onFeedback: (LoopFeedbackContext, LoopFeedbackIntent, String) async throws -> Void
  let onSelectReading: (UUID, UUID) -> Void
  let onReportIssue: (UUID, UUID) -> Void
  let primaryTitle: String?
  let primaryEnabled: Bool
  let secondaryTitle: String?
  let onPrimaryAction: () -> Void
  let onSecondaryAction: () -> Void

  @State private var threadStepID: UUID?
  @State private var prompt = ""
  @State private var quote: LoopMessage?
  @State private var intent: LoopFeedbackIntent = .ask
  @State private var sending = false
  @State private var error: String?
  @State private var showsPlanDetails = false
  @State private var showsStepDetails = false

  private var plan: LoopRevision? { task.adoptedPlan }
  private var threadRow: LoopStepRow? {
    guard let threadStepID else { return nil }
    return LoopStepProjection.rows(task).first { $0.id == threadStepID }
  }
  private var visibleMessages: [LoopMessage] {
    task.messageThread(stepID: threadStepID).filter { !$0.pinned }
  }

  private var messageRows: [MessageRowModel] {
    var previous: LoopMessage.Kind?
    return visibleMessages.map { message in
      let showsHeader = message.kind == .agent && previous != .agent
      previous = message.kind
      return MessageRowModel(message: message, showsHeader: showsHeader)
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      pinnedHeader
      Divider().overlay(Color(nsColor: theme.colors.controlTrack))
      ZStack {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
              if !visibleMessages.isEmpty {
                Text("Today")
                  .font(.system(size: theme.fontSizeCaption, weight: .medium))
                  .foregroundStyle(Color(nsColor: theme.colors.grayText))
                  .frame(maxWidth: .infinity, alignment: .center)
                  .padding(.vertical, 2)
              }
              ForEach(messageRows) { row in
                messageRow(row.message, showsHeader: row.showsHeader)
              }
              Color.clear
                .frame(height: 1)
                .id("bottom")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
          }
          .defaultScrollAnchor(threadStepID == nil ? .top : .bottom)
          .onChange(of: visibleMessages.count) { _, _ in scrollToBottom(proxy) }
          .onChange(of: threadStepID) { _, newValue in
            if newValue == nil {
              if let first = visibleMessages.first { proxy.scrollTo(first.id, anchor: .top) }
            } else {
              scrollToBottom(proxy)
            }
          }
          .onAppear {
            if threadStepID != nil { scrollToBottom(proxy) }
          }
        }
        if visibleMessages.isEmpty {
          Text(threadStepID == nil
            ? "Ask about the goal, a step, or the current plan."
            : "Ask about this step. Questions do not move execution.")
            .font(.system(size: theme.fontSizeBody))
            .foregroundStyle(Color(nsColor: theme.colors.grayText))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      composer
    }
    .background(Color(nsColor: theme.colors.background))
  }

  private func scrollToBottom(_ proxy: ScrollViewProxy) {
    DispatchQueue.main.async {
      withAnimation(.easeOut(duration: 0.2)) {
        proxy.scrollTo("bottom", anchor: .bottom)
      }
    }
  }

  @ViewBuilder
  private func messageRow(_ message: LoopMessage, showsHeader: Bool) -> some View {
    switch message.kind {
    case .agent, .user:
      ConversationBubble(
        text: message.text,
        isUser: message.kind == .user,
        author: message.kind == .user ? "You" : "Agent",
        timestamp: message.timestamp,
        showsHeader: showsHeader,
        markdown: message.kind == .agent,
        theme: theme
      )
      .contextMenu {
        Button("Quote") { quote = message }
      }
    case .step:
      Button {
        threadStepID = message.id
      } label: {
        LoopStepCell(message: message, theme: theme)
      }
      .buttonStyle(.plain)
      .contentShape(Rectangle())
      .contextMenu {
        Button("Open thread") { threadStepID = message.id }
        Button("Quote") { quote = message }
      }
    case .system:
      Text(message.text)
        .font(.system(size: theme.fontSizeCaption))
        .foregroundStyle(Color(nsColor: theme.colors.grayText))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    case .plan, .acceptance:
      Text(message.text)
        .font(.system(size: theme.fontSizeBody))
        .foregroundStyle(Color(nsColor: theme.colors.text))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var pinnedHeader: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let row = threadRow {
        HStack(spacing: 8) {
          Button("Goal") { threadStepID = nil }
            .buttonStyle(.plain)
            .font(.system(size: theme.fontSizeCaption, weight: .semibold))
            .foregroundStyle(Color(nsColor: theme.colors.accent))
          Text("Step \(row.number ?? 0) · \(row.status)")
            .font(.system(size: theme.fontSizeCaption))
            .foregroundStyle(Color(nsColor: theme.colors.grayText))
          Spacer()
          if row.isKey {
            Text("Key").font(.system(size: theme.fontSizeCaption, weight: .semibold))
              .foregroundStyle(Color(nsColor: theme.colors.accent))
          }
          Button("Read step") { onSelectReading(task.id, row.id) }
            .buttonStyle(.plain)
            .font(.system(size: theme.fontSizeCaption, weight: .semibold))
            .foregroundStyle(Color(nsColor: theme.colors.accent))
        }
        pinnedBar(
          label: "Pinned step", preview: row.name, expanded: $showsStepDetails
        ) {
          if let acceptance = plan?.acceptance, !acceptance.isEmpty {
            detailLabel("Acceptance")
            Text(acceptance).font(.system(size: theme.fontSizeCaption))
              .foregroundStyle(Color(nsColor: theme.colors.text))
              .fixedSize(horizontal: false, vertical: true)
          }
          if let reason = row.keyReason, !reason.isEmpty {
            detailLabel("Key reason")
            Text(reason).font(.system(size: theme.fontSizeCaption))
              .foregroundStyle(Color(nsColor: theme.colors.text))
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      } else {
        HStack(spacing: 8) {
          Text(task.phase.title)
            .font(.system(size: theme.fontSizeCaption, weight: .medium))
            .foregroundStyle(Color(nsColor: theme.colors.grayText))
          Spacer()
          Text("Plan v\(task.activeRevision + 1)")
            .font(.system(size: theme.fontSizeCaption))
            .foregroundStyle(Color(nsColor: theme.colors.grayText))
        }
        pinnedBar(
          label: "Pinned plan",
          preview: plan?.goal ?? "No plan published yet.",
          expanded: $showsPlanDetails
        ) {
          if let plan {
            detailLabel("Goal")
            Text(plan.goal).font(.system(size: theme.fontSizeCaption))
              .foregroundStyle(Color(nsColor: theme.colors.text))
              .fixedSize(horizontal: false, vertical: true)
            detailLabel("Understanding")
            Text(plan.understanding).font(.system(size: theme.fontSizeCaption))
              .foregroundStyle(Color(nsColor: theme.colors.text))
              .fixedSize(horizontal: false, vertical: true)
            detailLabel("Acceptance")
            Text(plan.acceptance).font(.system(size: theme.fontSizeCaption))
              .foregroundStyle(Color(nsColor: theme.colors.text))
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        HStack(spacing: 8) {
          if let primaryTitle {
            Button(primaryTitle) { onPrimaryAction() }
              .buttonStyle(.borderedProminent)
              .disabled(!primaryEnabled)
          }
          if let secondaryTitle {
            Button(secondaryTitle) { onSecondaryAction() }
          }
          Spacer()
          Button("Report a problem") { onReportIssue(task.id, task.activeStepID) }
        }
        .font(.system(size: theme.fontSizeCaption))
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(Color(nsColor: theme.colors.panelBackground))
  }

  private func detailLabel(_ text: String) -> some View {
    Text(text)
      .font(.system(size: theme.fontSizeCaption, weight: .semibold))
      .foregroundStyle(Color(nsColor: theme.colors.grayText))
  }

  private func pinnedBar<Details: View>(
    label: String, preview: String, expanded: Binding<Bool>,
    @ViewBuilder details: () -> Details
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .top, spacing: 8) {
        Rectangle()
          .fill(Color(nsColor: theme.colors.accent))
          .frame(width: 2, height: 26)
        VStack(alignment: .leading, spacing: 2) {
          Text(label)
            .font(.system(size: theme.fontSizeCaption, weight: .semibold))
            .foregroundStyle(Color(nsColor: theme.colors.accent))
          Text(preview)
            .font(.system(size: theme.fontSizeCaption))
            .foregroundStyle(Color(nsColor: theme.colors.grayText))
            .lineLimit(expanded.wrappedValue ? nil : 1)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 4)
        Button(expanded.wrappedValue ? "Less" : "Details") {
          expanded.wrappedValue.toggle()
        }
        .buttonStyle(.plain)
        .font(.system(size: theme.fontSizeCaption, weight: .semibold))
        .foregroundStyle(Color(nsColor: theme.colors.accent))
      }
      if expanded.wrappedValue {
        VStack(alignment: .leading, spacing: 4) {
          details()
        }
        .padding(.leading, 10)
      }
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 6)
    .background(Color(nsColor: theme.colors.controlSurface),
      in: RoundedRectangle(cornerRadius: theme.cornerRadiusSmall))
    .fixedSize(horizontal: false, vertical: true)
  }

  private var composer: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let quote {
        HStack(alignment: .top, spacing: 8) {
          Rectangle()
            .fill(Color(nsColor: theme.colors.accent))
            .frame(width: 2)
          VStack(alignment: .leading, spacing: 2) {
            Text("Replying to \(quote.kind == .step ? "step" : quote.author == .agent ? "Agent" : "Mosaic")")
              .font(.system(size: theme.fontSizeCaption, weight: .semibold))
              .foregroundStyle(Color(nsColor: theme.colors.accent))
            Text(quote.text)
              .font(.system(size: theme.fontSizeCaption))
              .foregroundStyle(Color(nsColor: theme.colors.grayText))
              .lineLimit(2)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 4)
          Button {
            self.quote = nil
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
          .buttonStyle(.plain)
          .foregroundStyle(Color(nsColor: theme.colors.grayText))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(nsColor: theme.colors.controlSurface),
          in: RoundedRectangle(cornerRadius: theme.cornerRadiusSmall))
      }
      if let error {
        Text(error)
          .font(.system(size: theme.fontSizeCaption))
          .foregroundStyle(Color(nsColor: theme.colors.danger))
          .lineLimit(2)
      }
      ZStack(alignment: .topLeading) {
        TextEditor(text: $prompt)
          .font(.system(size: theme.fontSizeBody))
          .scrollContentBackground(.hidden)
          .padding(6)
          .frame(height: 56)
          .background(Color(nsColor: theme.colors.controlSurface))
          .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadiusSmall))
          .overlay {
            RoundedRectangle(cornerRadius: theme.cornerRadiusSmall)
              .strokeBorder(Color(nsColor: theme.colors.controlTrack))
          }
        if prompt.isEmpty {
          Text(threadStepID == nil ? "Write a message…" : "Write about this step…")
            .font(.system(size: theme.fontSizeBody))
            .foregroundStyle(Color(nsColor: theme.colors.grayText))
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .allowsHitTesting(false)
        }
      }
      HStack(spacing: 8) {
        Menu {
          ForEach(LoopFeedbackIntent.allCases, id: \.rawValue) { value in
            Button(value.title) { intent = value }
          }
        } label: {
          HStack(spacing: 4) {
            Text(intent.title)
            Image(systemName: "chevron.down")
              .font(.system(size: theme.fontSizeCaption, weight: .semibold))
          }
          .font(.system(size: theme.fontSizeCaption, weight: .medium))
          .foregroundStyle(Color(nsColor: theme.colors.grayText))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        Spacer()
        Button("Send") { send() }
          .buttonStyle(.borderedProminent)
          .disabled(sending || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          .keyboardShortcut(.return, modifiers: [.command])
      }
      .font(.system(size: theme.fontSizeCaption))
    }
    .padding(.horizontal, 12)
    .padding(.top, 6)
    .padding(.bottom, 10)
    .background(Color(nsColor: theme.colors.panelBackground))
    .fixedSize(horizontal: false, vertical: true)
  }

  private func send() {
    let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !sending else { return }
    var context = LoopFeedbackContext(task: task, tileID: tileID, role: .doc)
    if let threadStepID {
      context.stepID = threadStepID
      context.attemptID = nil
      context.codeFingerprint = nil
    }
    let quoted = quote.map { "> \($0.text.replacingOccurrences(of: "\n", with: "\n> "))\n\n\(text)" } ?? text
    sending = true
    error = nil
    Task { @MainActor in
      do {
        try await onFeedback(context, intent, quoted)
        prompt = ""
        quote = nil
      } catch {
        self.error = error.localizedDescription
      }
      sending = false
    }
  }

}

private struct MessageRowModel: Identifiable {
  let message: LoopMessage
  let showsHeader: Bool
  var id: UUID { message.id }
}

private struct LoopStepCell: View {
  let message: LoopMessage
  let theme: MosaicTheme

  var body: some View {
    if let step = message.step {
      HStack(alignment: .top, spacing: 8) {
        stepAvatar(step)
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 7) {
            Text(step.name)
              .font(.system(size: theme.fontSizeBody, weight: step.isCurrent ? .semibold : .regular))
              .foregroundStyle(Color(nsColor: theme.colors.text))
              .lineLimit(3)
              .truncationMode(.tail)
              .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if step.isKey {
              Text("Key")
                .font(.system(size: theme.fontSizeCaption, weight: .semibold))
                .foregroundStyle(Color(nsColor: theme.colors.accent))
            }
          }
          HStack(spacing: 8) {
            Text(step.status)
              .font(.system(size: theme.fontSizeCaption))
              .foregroundStyle(Color(nsColor: theme.colors.grayText))
            if step.hasOutput {
              Text("has output")
                .font(.system(size: theme.fontSizeCaption))
                .foregroundStyle(Color(nsColor: theme.colors.grayText))
            }
            Spacer()
            Text("Open thread")
              .font(.system(size: theme.fontSizeCaption, weight: .medium))
              .foregroundStyle(Color(nsColor: theme.colors.accent))
            Image(systemName: "chevron.right")
              .font(.system(size: theme.fontSizeCaption, weight: .semibold))
              .foregroundStyle(Color(nsColor: theme.colors.accent))
          }
        }
        .padding(10)
        .frame(maxWidth: 520, alignment: .leading)
        .background(Color(nsColor: theme.colors.controlSurface),
          in: RoundedRectangle(cornerRadius: theme.cornerRadiusMedium))
        .overlay {
          RoundedRectangle(cornerRadius: theme.cornerRadiusMedium)
            .strokeBorder(Color(nsColor: theme.colors.controlTrack))
        }
      }
    }
  }

  private func stepAvatar(_ step: LoopMessage.Step) -> some View {
    ZStack {
      Circle()
        .fill(step.isKey
          ? Color(nsColor: theme.colors.accent).opacity(0.16)
          : Color(nsColor: theme.colors.controlTrack))
      if let number = step.number {
        Text("\(number)")
          .font(.system(size: theme.fontSizeCaption, weight: .semibold))
          .foregroundStyle(step.isKey
            ? Color(nsColor: theme.colors.accent)
            : Color(nsColor: theme.colors.grayText))
      } else {
        Image(systemName: "checklist")
          .font(.system(size: theme.fontSizeCaption, weight: .semibold))
          .foregroundStyle(Color(nsColor: theme.colors.grayText))
      }
    }
    .frame(width: 30, height: 30)
  }
}
