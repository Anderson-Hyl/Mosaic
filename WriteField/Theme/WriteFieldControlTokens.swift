import CoreGraphics

enum WriteFieldControlTokens {
  enum Radius {
    static let nested: CGFloat = 4
    static let field: CGFloat = 6
    static let card: CGFloat = 10
    static let sheet: CGFloat = 14
  }

  enum Spacing {
    static let compact: CGFloat = 4
    static let related: CGFloat = 8
    static let group: CGFloat = 12
    static let section: CGFloat = 16
  }

  enum TypeSize {
    static let caption: CGFloat = 11
    static let control: CGFloat = 12
    static let body: CGFloat = 13
    static let title: CGFloat = 16
    static let display: CGFloat = 28
  }

  static let controlHeight: CGFloat = 28
  static let hitArea: CGFloat = 44
}
