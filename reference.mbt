// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// Distances remaining at the reference frame, in input point order.
/// A poor fit can indicate local motion on the chosen frame. A good fit
/// alone does not tell us whether the translation was intended.
pub struct Reference {
  frame : Int32
  residuals : ReadOnlyArray[Double]
}

///|
/// Count the points within the same tolerance used by intervals. Equality
/// is included. All points are counted, including a manually chosen anchor.
pub fn Reference::within(
  self : Reference,
  tolerance~ : Double,
) -> Result[Int32, FilterError] {
  if !tolerance.is_finite() || tolerance < 0.0 {
    return Err(InvalidTolerance)
  }
  let mut count = 0
  for residual in self.residuals {
    if residual <= tolerance {
      count += 1
    }
  }
  Ok(count)
}

///|
// A strict majority of identical translations recovers that move even if
// some other points moved locally. Coordinate medians need not describe
// any one point, so expose the fit instead of choosing a method silently.
fn reference_median(
  before : FixedArray[Double],
  after : FixedArray[Double],
  start : Int32,
  points : Int32,
) -> (Double, Double, Double)? {
  let axis = FixedArray::make(points, 0.0)
  let result = FixedArray::make(3, 0.0)
  let middle = points / 2
  for k in 0..<3 {
    for p in 0..<points {
      let j = start + 3 * p + k
      let d = after[j] - before[j]
      if !d.is_finite() {
        return None
      }
      axis[p] = d
    }
    axis.sort()
    result[k] = if points % 2 == 1 {
      axis[middle]
    } else {
      (axis[middle - 1] + axis[middle]) * 0.5
    }
  }
  Some((result[0], result[1], result[2]))
}
