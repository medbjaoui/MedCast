import Foundation

struct Quality {
  var bits: Int
  var height = 720
  var bad = 0
  let fps: Int
  init(_ preset: Int) {
    bits = [2_000_000, 4_000_000, 6_000_000][preset]
    fps = preset == 2 ? 60 : 30
  }
  mutating func update(_ rtt: Int, _ drops: Int, _ late: Int) -> Bool {
    bad = (rtt > 120 || drops > 1 || late > 45) ? bad + 1 : 0
    guard bad >= 2 else { return false }
    bad = 0
    if bits > 1_500_000 {
      bits = max(1_500_000, bits * 2 / 3)
      return true
    }
    if height > 540 {
      height = 540
      bits = 1_200_000
      return true
    }
    return false
  }
}
