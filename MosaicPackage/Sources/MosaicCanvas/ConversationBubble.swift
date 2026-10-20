import AppKit
import MosaicComponents
import MosaicCore
import SwiftUI

/// A compact chat bubble shared by the Goal thread and managed-agent tile.
/// It follows the Telegram pattern: sender/avatar only on the first message in
/// a run, a bounded bubble width, and the time inside the bubble.
@MainActor
struct ConversationBubble: View {
  let text: String
  let isUser: Bool
  let author: String
  let timestamp: Date?
  let showsHeader: Bool
  let markdown: Bool
  let theme: MosaicTheme

  private var accent: Color { Color(nsColor: theme.colors.accent) }
  private var bodyColor: Color { Color(nsColor: theme.colors.text) }
  private var secondaryColor: Color { Color(nsColor: theme.colors.grayText) }
  private var bubbleColor: Color {
    isUser ? accent : Color(nsColor: theme.colors.controlSurface)
  }

  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      if isUser {
        Spacer(minLength: 0)
      } else {
        avatar
      }

      HStack(alignment: .top, spacing: 0) {
        if isUser { Spacer(minLength: 0) }
        VStack(alignment: isUser ? .trailing : .leading, spacing: 3) {
          if !isUser, showsHeader {
            Text(author)
              .font(.system(size: theme.fontSizeCaption, weight: .semibold))
              .foregroundStyle(accent)
              .lineLimit(1)
          }
          bubble
        }
        if !isUser { Spacer(minLength: 0) }
      }
      .frame(maxWidth: 520, alignment: isUser ? .trailing : .leading)
    }
    .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
  }

  private var avatar: some View {
    Group {
      if showsHeader {
        ZStack {
          Circle().fill(Color(nsColor: theme.colors.controlTrack))
          Text(String(author.prefix(1)).uppercased())
            .font(.system(size: theme.fontSizeCaption, weight: .semibold))
            .foregroundStyle(secondaryColor)
        }
      } else {
        Color.clear
      }
    }
    .frame(width: 30, height: 30)
  }

  private var bubble: some View {
    HStack(alignment: .bottom, spacing: 6) {
      content
      if let timestamp {
        Text(timestamp, format: .dateTime.hour().minute())
          .font(.system(size: theme.fontSizeCaption))
          .foregroundStyle(isUser ? Color.white.opacity(0.72) : secondaryColor)
          .fixedSize()
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .background(bubbleColor,
      in: RoundedRectangle(cornerRadius: theme.cornerRadiusMedium))
  }


  @ViewBuilder
  private var content: some View {
    if markdown {
      Text(AttributedString(MarkdownReading.attributed(
        text, theme: MosaicTheme(tint: MosaicBrand.tint)
      )))
      .foregroundStyle(bodyColor)
      .textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
    } else {
      Text(text)
        .font(.system(size: theme.fontSizeBody))
        .foregroundStyle(isUser ? .white : bodyColor)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
