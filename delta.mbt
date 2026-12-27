// SPDX-License-Identifier: GPL-3.0-or-later

///|
// Squaring tiny components can change the winning frame, even turning a real
// displacement into zero. Rescale only for subnormal sums of squares. Keep the
// published rejection of overflow for large distances.
fn distance(x : Double, y : Double, z : Double) -> Double {
  let sum = x * x + y * y + z * z
  if !sum.is_finite() || sum >= 2.2250738585072014e-308 {
    return sum.sqrt()
  }
  let scale = x.abs().max(y.abs()).max(z.abs())
  if scale == 0.0 {
    return 0.0
  }
  let a = x / scale
  let b = y / scale
  let c = z / scale
  scale * (a * a + b * b + c * c).sqrt()
}

///|
// Keep all coordinate arithmetic and tie-breaking in one path. The peak-only
// scan needs constant extra space even on a long clip.
fn Pair::scan(
  self : Pair,
  observe : (Int32, Int32, Double, Double) -> Unit,
) -> Result[Comparison, MotionError] {
  let (dx, dy, dz) = self.shift
  let mut world : Peak = { value: -1.0, frame: 0, point: 0, }
  let mut adjusted = world
  let a = self.before
  let b = self.after
  for frame in 0..<self.frames {
    for point in 0..<self.points {
      let j = 3 * (frame * self.points + point)
      let x = b[j] - a[j]
      let y = b[j + 1] - a[j + 1]
      let z = b[j + 2] - a[j + 2]
      let raw = distance(x, y, z)
      let residual = distance(x - dx, y - dy, z - dz)
      if !raw.is_finite() || !residual.is_finite() {
        return Err(InvalidDistance(frame~, point~))
      }
      if raw > world.value {
        world = { value: raw, frame, point, }
      }
      if residual > adjusted.value {
        adjusted = { value: residual, frame, point, }
      }
      observe(frame, point, raw, residual)
    }
  }
  Ok({ world, adjusted, shift: self.shift, })
}

///|
/// Compare two snapshots with an explicit reference. The reference supplies a
/// constant shift. A change in the reference point on a later frame remains visible.
pub fn analyze_with(
  a : FixedArray[Double],
  b : FixedArray[Double],
  points : Int32,
  alignment : Alignment,
) -> Result[Comparison, MotionError] {
  match prepare(a, b, points, alignment) {
    Err(e) => Err(e)
    Ok(pair) => pair.scan(fn(_, _, _, _) { () })
  }
}

///|
/// Legacy flat protocol. World and adjusted peaks each occupy value/frame/point,
/// followed by the first-frame mean displacement X/Y/Z. Empty on invalid input.
pub fn compare(
  a : FixedArray[Double],
  b : FixedArray[Double],
  points : Int32,
) -> FixedArray[Double] {
  guard analyze(a, b, points) is Some(r) else { return [] }
  let (x, y, z) = r.shift
  [
    r.world.value,
    r.world.frame.to_double(),
    r.world.point.to_double(),
    r.adjusted.value,
    r.adjusted.frame.to_double(),
    r.adjusted.point.to_double(),
    x,
    y,
    z,
  ]
}
