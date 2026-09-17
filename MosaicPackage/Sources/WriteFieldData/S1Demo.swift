import Foundation

public enum S1Demo {
  public static let title = "减速带"

  public static let body = """
    写作的价值在过程里。成品只是过程留下的痕迹；真正发生判断的地方，是某一段写完之后，你还敢不敢再看它一眼。

    AI 是助手，不是主人。它可以读这段、提出疑问、画出一张图，但进不进正文，只能由写的人决定。

    上下文驻留在文章周围，而不是空间本身。资料和尚未回答的问题如果能停在这段旁边，隔夜打开就不需要再把思路从聊天记录里捞回来。

    因此判断成立，要看有没有少切一次。少切一次浏览器，少切一次对话窗口，比多一种卡片形状更接近这个产品要证明的事。
    """

  public static let currentParagraphNeedle = "上下文驻留在文章周围"

  public static let clipTitle = "Flowise 的教训"
  public static let clipBody = "输出不是终点，是待审阅的对象。"
  public static let questionTitle = "这段的判断站得住吗？"
  public static let questionBody = "先停在旁边，进正文由你决定。"
}

public enum Manuscript {
  public static func paragraphs(in body: String) -> [String] {
    body.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
  }
}

public enum SurroundPlacement {
  public static func paragraphIsOnPaper(
    paragraphMinY: Double,
    paragraphMaxY: Double,
    paperMinY: Double,
    paperMaxY: Double
  ) -> Bool {
    paragraphMinY < paperMaxY && paragraphMaxY > paperMinY
  }
}
