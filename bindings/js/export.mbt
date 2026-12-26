// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// Export the flat result protocol for the Blender add-on.
#export_name("compare")
pub fn compare(
  a : FixedArray[Double],
  b : FixedArray[Double],
  points : Int32,
) -> FixedArray[Double] {
  @motion_delta.compare(a, b, points)
}
