import Foundation

public struct DigitalRainGlyph: Equatable, Sendable {
  public var column: Int
  public var row: Int
  public var character: Character
  public var brightness: Double

  public init(column: Int, row: Int, character: Character, brightness: Double) {
    self.column = column
    self.row = row
    self.character = character
    self.brightness = brightness
  }
}

public struct DigitalRainSimulation: Equatable, Sendable {
  public private(set) var columns: Int
  public private(set) var rows: Int
  public private(set) var glyphs: [DigitalRainGlyph] = []

  public static let minDropLength = 8
  public static let maxDropLength = 26
  public static let columnOccupancy = 0.9
  public static let maxDropsMultiplier = 2.0
  public static let minBrightness = 0.05
  public static let minSpeed = 5.0
  public static let maxSpeed = 25.0

  private struct Drop: Equatable, Sendable {
    var column: Int
    var head: Double
    var speed: Double
    var length: Int
    var cells: [Character]
  }

  private var drops: [Drop] = []
  private var rng: UInt64

  public init(columns: Int, rows: Int, seed: UInt64 = 1) {
    self.columns = max(1, columns)
    self.rows = max(1, rows)
    self.rng = seed == 0 ? 1 : seed
    seedDrops()
  }

  public mutating func resize(columns: Int, rows: Int) {
    let nextColumns = max(1, columns)
    let nextRows = max(1, rows)
    guard nextColumns != self.columns || nextRows != self.rows else { return }
    self.columns = nextColumns
    self.rows = nextRows
    drops.removeAll { $0.column >= nextColumns }
    rebuildGlyphs()
    fillToOccupancy()
  }

  public mutating func tick(delta: Double) {
    let dt = max(0, delta)
    guard dt > 0 else { return }
    for index in drops.indices {
      drops[index].head += drops[index].speed * dt
    }
    drops.removeAll { $0.head - Double($0.length) > Double(rows) }
    fillToOccupancy()
    rebuildGlyphs()
  }

  public var dropCount: Int { drops.count }

  private mutating func seedDrops() {
    let target = max(1, Int((Double(columns) * Self.columnOccupancy).rounded()))
    var used: Set<Int> = []
    while drops.count < target {
      let column = nextInt(columns)
      guard used.insert(column).inserted else { continue }
      drops.append(makeDrop(column: column, head: Double(-nextInt(rows))))
    }
    rebuildGlyphs()
  }

  private mutating func fillToOccupancy() {
    let minCount = max(1, Int((Double(columns) * Self.columnOccupancy).rounded()))
    let maxCount = max(minCount, Int((Double(columns) * Self.maxDropsMultiplier).rounded()))
    while drops.count < minCount {
      guard let column = spawnColumn() else { break }
      drops.append(makeDrop(column: column, head: Double(-nextInt(8) - 4)))
    }
    if drops.count < maxCount, let column = spawnColumn() {
      drops.append(makeDrop(column: column, head: Double(-nextInt(8) - 4)))
    }
  }

  private mutating func spawnColumn() -> Int? {
    var available: [Int] = []
    for column in 0..<columns {
      let heads = drops.filter { $0.column == column }.map(\.head)
      if heads.isEmpty || heads.allSatisfy({ $0 > Double(rows) * 0.35 }) {
        available.append(column)
      }
    }
    guard !available.isEmpty else { return nil }
    return available[nextInt(available.count)]
  }

  private mutating func makeDrop(column: Int, head: Double) -> Drop {
    let length = Self.minDropLength + nextInt(Self.maxDropLength - Self.minDropLength + 1)
    var cells: [Character] = []
    cells.reserveCapacity(length)
    for _ in 0..<length {
      cells.append(Self.pool[nextInt(Self.pool.count)])
    }
    let speed = Self.minSpeed + nextUnit() * (Self.maxSpeed - Self.minSpeed)
    return Drop(column: column, head: head, speed: speed, length: length, cells: cells)
  }

  private mutating func rebuildGlyphs() {
    var next: [DigitalRainGlyph] = []
    for drop in drops {
      let headRow = Int(drop.head.rounded(.down))
      for offset in 0..<drop.length {
        let row = headRow - offset
        guard row >= 0, row < rows else { continue }
        let fade = 1 - Double(offset) / Double(max(drop.length - 1, 1))
        guard fade >= Self.minBrightness else { continue }
        let cell = drop.cells[offset % drop.cells.count]
        next.append(
          DigitalRainGlyph(
            column: drop.column,
            row: row,
            character: cell,
            brightness: offset == 0 ? 1 : fade
          )
        )
      }
    }
    glyphs = next
  }

  private mutating func nextUnit() -> Double {
    rng = rng &* 6_364_136_223_846_793_005 &+ 1
    return Double(rng % 10_000) / 10_000
  }

  private mutating func nextInt(_ upper: Int) -> Int {
    guard upper > 0 else { return 0 }
    rng = rng &* 6_364_136_223_846_793_005 &+ 1
    return Int(rng % UInt64(upper))
  }

  private static let pool: [Character] = {
    var characters: [Character] = []
    let greek: [UInt32] = [
      0x0391, 0x0392, 0x0393, 0x0394, 0x0395, 0x0396, 0x0397, 0x0398, 0x0399, 0x039A,
      0x039B, 0x039C, 0x039D, 0x039E, 0x039F, 0x03A0, 0x03A1, 0x03A3, 0x03A4, 0x03A5,
      0x03A6, 0x03A7, 0x03A8, 0x03A9, 0x03B1, 0x03B2, 0x03B3, 0x03B4, 0x03B5, 0x03B6,
      0x03B7, 0x03B8, 0x03B9, 0x03BA, 0x03BB, 0x03BC, 0x03BD, 0x03BE, 0x03BF, 0x03C0,
      0x03C1, 0x03C2, 0x03C3, 0x03C4, 0x03C5, 0x03C6, 0x03C7, 0x03C8, 0x03C9,
    ]
    characters.append(contentsOf: greek.compactMap { UnicodeScalar($0).map(Character.init) })
    characters.append(contentsOf: "∆−∙√∞∩≈≠≡≤≥")
    characters.append(contentsOf: "0123456789")
    characters.append(contentsOf: ".,;:!?@#$%^&*")
    characters.append(contentsOf: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
    return characters
  }()
}
