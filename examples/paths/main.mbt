// SPDX-License-Identifier: GPL-3.0-or-later

///|
// Two planar paths from the project's Probe.blend. Bake them with
// examples/probe_paths.py and take frames 66–68, Base and A.
// Coordinates are Blender units. The rows are intentionally in different orders.
fn sample(
  frame : Int32,
  name : String,
  x : Double,
  y : Double,
) -> @motion_delta.Sample {
  { frame, name, position: (x, y, 0.0), }
}

///|
fn main {
  let before = [
    sample(66, "Cyan head", -1.2513545751571655, -1.3113629817962646),
    sample(67, "Cyan head", -1.2772085666656494, -1.3197085857391357),
    sample(68, "Cyan head", -1.3060815334320068, -1.3266562223434448),
    sample(66, "Amber tail", 1.4260376691818237, 0.7204786539077759),
    sample(67, "Amber tail", 1.443299651145935, 0.7368837594985962),
    sample(68, "Amber tail", 1.4607294797897339, 0.7531461715698242),
  ]
  let after = [
    sample(68, "Amber tail", 1.979459524154663, 0.7489975690841675),
    sample(67, "Amber tail", 1.9545719623565674, 0.7292357683181763),
    sample(66, "Amber tail", 1.945124626159668, 0.7108372449874878),
    sample(68, "Cyan head", -0.6810814738273621, -1.3266562223434448),
    sample(67, "Cyan head", -0.6522085666656494, -1.3197085857391357),
    sample(66, "Cyan head", -0.6263545751571655, -1.3113629817962646),
  ]
  guard @motion_delta.pair_samples(
      before,
      after,
      labels=["Cyan head", "Amber tail"],
      first_frame=66,
      last_frame=68,
    )
    is Ok(pair) else {
    abort("missing or invalid motion path")
  }

  // The entire three-frame excerpt contains the edit. Calibrate on the
  // stationary relative point (Cyan head) at the start of the excerpt.
  guard pair.profile(alignment=Anchor(frame=0, point=0)) is Ok(p) else {
    abort("invalid samples")
  }
  let peak = p.summary.adjusted
  guard pair.locate(peak) is Some((frame, label)) else {
    abort("unmatched peak")
  }
  let micro = (peak.value * 1000000 + 0.5).to_int()
  let rounded = micro.to_double() / 1000000.0
  println("\{label}  frame=\{frame}  offset=\{rounded} BU")
}
