#if DEBUG
  import Dependencies
  import Foundation
  import IssueReporting
  import SQLiteData
  import WriteFieldData

  @MainActor
  enum S1DemoFixture {
    static let currentParagraphNeedle = "上下文驻留在文章周围"

    static func install() async {
      @Dependency(\.defaultDatabase) var database
      @Dependency(\.uuid) var uuid
      @Dependency(\.date.now) var now
      let fixtureBody = body

      await withErrorReporting {
        try await database.write { db in
          guard try Topic.fetchCount(db) == 0 else { return }

          let topic = Topic(
            id: uuid(),
            title: "减速带",
            body: fixtureBody,
            createdAt: now,
            updatedAt: now
          )
          try Topic.insert { topic }.execute(db)
          try Card.insert {
            Card(
              id: uuid(),
              topicID: topic.id,
              kindRaw: CardKind.clip.rawValue,
              title: "Flowise 的教训",
              body: "输出不是终点，是待审阅的对象。",
              stateRaw: CardState.ready.rawValue,
              createdAt: now,
              updatedAt: now
            )
            Card(
              id: uuid(),
              topicID: topic.id,
              kindRaw: CardKind.question.rawValue,
              title: "这段的判断站得住吗？",
              body: "先停在旁边，进正文由你决定。",
              stateRaw: CardState.ready.rawValue,
              createdAt: now,
              updatedAt: now
            )
          }
          .execute(db)
        }
      }
    }

    private static let body = """
      写作的价值在过程里。成品只是过程留下的痕迹；真正发生判断的地方，是某一段写完之后，你还敢不敢再看它一眼。

      AI 是助手，不是主人。它可以读这段、提出疑问、画出一张图，但进不进正文，只能由写的人决定。

      上下文驻留在文章周围，而不是空间本身。资料和尚未回答的问题如果能停在这段旁边，隔夜打开就不需要再把思路从聊天记录里捞回来。

      因此判断成立，要看有没有少切一次。少切一次浏览器，少切一次对话窗口，比多一种卡片形状更接近这个产品要证明的事。
      """
  }
#endif
