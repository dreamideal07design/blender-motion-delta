// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// Compare time-aligned xyz endpoints. Record the largest absolute displacement and
/// the largest remaining displacement after one constant translation for the entire clip.
/// Output [abs, frame, point, residual, frame, point, shiftX, shiftY, shiftZ].
/// Empty means unsupported input. First tie wins. No assumption about planted feet.
/// See `analyze` for named fields, input shape and failure conditions.
pub fn compare(
  a : FixedArray[Double],
  b : FixedArray[Double],
  points : Int32,
) -> FixedArray[Double] {
  if points < 1 ||
    points > 4096 ||
    a.length() != b.length() ||
    a.length() < points * 3 ||
    a.length() % (3 * points) != 0 {
    return []
  }
  let out : FixedArray[Double] = [-1.0, 0.0, 0.0, -1.0, 0.0, 0.0, 0.0, 0.0, 0.0]
  // Update each axis mean incrementally. Identical displacements then add
  // exactly zero, even when 1 / points cannot be represented exactly.
  for point in 0..<points {
    for axis in 0..<3 {
      let j = 3 * point + axis
      let value = b[j] - a[j]
      let mean = out[6 + axis]
      out[6 + axis] = mean + (value - mean) / (point + 1).to_double()
    }
  }
  for i in 0..<(a.length() / 3) {
    let mut absolute = 0.0
    let mut relative = 0.0
    for axis in 0..<3 {
      let j = i * 3 + axis
      let value = b[j] - a[j]
      let rest = value - out[6 + axis]
      absolute = absolute + value * value
      relative = relative + rest * rest
    }
    if !absolute.is_finite() || !relative.is_finite() {
      return []
    }
    if absolute > out[0] {
      out[0] = absolute
      out[1] = (i / points).to_double()
      out[2] = (i % points).to_double()
    }
    if relative > out[3] {
      out[3] = relative
      out[4] = (i / points).to_double()
      out[5] = (i % points).to_double()
    }
  }
  out[0] = out[0].sqrt()
  out[3] = out[3].sqrt()
  out
}
