// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// Largest Euclidean displacement and its zero-based frame and point indices.
/// Exact ties keep the first occurrence in frame-major order.
#derive(Eq)
pub struct Peak {
  value : Double
  frame : Int32
  point : Int32
}

///|
/// `world` uses the original coordinates. `adjusted` removes the same
/// `shift` (mean displacement at frame zero, in x/y/z order) on every frame.
#derive(Eq)
pub struct Comparison {
  world : Peak
  adjusted : Peak
  shift : (Double, Double, Double)
}

///|
/// Compare aligned snapshots in frame, point, x/y/z order. Each snapshot
/// must hold the same positive number of whole frames of 1–4096 points.
/// Values use the input coordinate units. Returns None for invalid shapes,
/// non-finite values or overflow in the squared distances.
pub fn analyze(
  a : FixedArray[Double],
  b : FixedArray[Double],
  points : Int32,
) -> Comparison? {
  let result = compare(a, b, points)
  if result.is_empty() {
    return None
  }
  fn peak(i : Int32) -> Peak {
    {
      value: result[i],
      frame: result[i + 1].to_int(),
      point: result[i + 2].to_int(),
    }
  }
  Some({
    world: peak(0),
    adjusted: peak(3),
    shift: (result[6], result[7], result[8]),
  })
}
