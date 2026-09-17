import Foundation

public enum S1Demo {
  public static let title = "Let us write something"

  public static let body = """
    写作的价值在过程，不在成品。

    AI 是你的读者，不是你的作者。

    上下文驻留在文章周围，而不是空间本身。

    因此判断成立，要看有没有少切一次。

    手写让我们重新审视自己写过的东西。

    任何替你写的功能都不做。

    资料、疑问、反驳先停在纸的旁边。

    进正文必须经作者的手搬运。

    空间布局本身不是产物。

    纵向是这篇稿，横向才是周围。

    滚出屏幕的卡收起，不是换房间。

    打开还是这张纸，不是一篇干净文稿。

    先让我怀疑，再让机器核对。

    隔夜回来，现场还在。
    """

  public static let currentParagraphNeedle = "上下文驻留在文章周围"

  public static let clipTitle = "一句依据"
  public static let clipBody = "还没进正文。"
  public static let questionTitle = "这段站得住吗？"
  public static let questionBody = "产物停在旁边。"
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
