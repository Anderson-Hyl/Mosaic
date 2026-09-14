/// Stable, independent choices for the layered robot recipe. These salts and
/// ranges are part of version 2: changing them requires a new recipe version.
public struct RobotAvatarTraits: Equatable, Hashable, Sendable {
  public let shell: Int
  public let eyes: Int
  public let mouth: Int
  public let antenna: Int
  public let ears: Int
  public let panel: Int

  public init(seed: UInt64) {
    func choice(_ salt: UInt64, _ count: UInt64) -> Int {
      // SplitMix64 finalizer diffuses adjacent seed hashes, including short names.
      var value = seed &+ salt
      value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
      value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
      return Int((value ^ (value >> 31)) % count)
    }
    shell = choice(0x9e3779b97f4a7c15, 3)
    eyes = choice(0x243f6a8885a308d3, 8)
    mouth = choice(0x13198a2e03707344, 6)
    antenna = choice(0xa4093822299f31d0, 5)
    ears = choice(0x082efa98ec4e6c89, 4)
    panel = choice(0x452821e638d01377, 4)
  }
}
