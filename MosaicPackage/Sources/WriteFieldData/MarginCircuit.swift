import Foundation

/// Pure geometry for paper→card joins. Kept in WriteFieldData so tests can lock
/// “last point sits on the card edge” without the app target.
public enum MarginCircuit {
  public static func sideJoin(
    portX: Double,
    portY: Double,
    cardMinX: Double,
    cardMaxX: Double,
    cardMinY: Double,
    cardMaxY: Double,
    inset: Double = 4
  ) -> (x: Double, y: Double) {
    let y = min(max(portY, cardMinY + inset), cardMaxY - inset)
    let midX = (cardMinX + cardMaxX) / 2
    let x = midX <= portX ? cardMaxX : cardMinX
    return (x, y)
  }

  /// Mosaic `solveLeft` avail/neck clamp: neck never overruns the card edge.
  public static func neckLength(
    portX: Double,
    joinX: Double,
    radius: Double = 8,
    preferredNeck: Double = 16
  ) -> Double {
    let avail = max(0, abs(portX - joinX) - radius)
    return min(preferredNeck, avail * 0.4)
  }
}
