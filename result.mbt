// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// Largest Euclidean displacement and its zero-based frame and point indices.
/// Exact ties keep the first occurrence in frame-major order.
#derive(Eq, ToJson)
pub struct Peak {
  value : Double
  frame : Int32
  point : Int32
}

///|
/// `world` uses the original coordinates. `adjusted` removes the same
/// `shift` on every frame. By default this is the XYZ mean at frame zero.
#derive(Eq, ToJson)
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
  match analyze_with(a, b, points, Mean(frame=0)) {
    Ok(r) => Some(r)
    Err(_) => None
  }
}
