// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// Reduction over the points at one frame, or the frames of one point.
/// RMS is the root mean square of the 3D lengths, in the original units.
/// Peak indices always address the original buffers.
#derive(Eq, ToJson)
pub struct Statistics {
  world : Peak
  adjusted : Peak
  world_rms : Double
  adjusted_rms : Double
}

///|
/// Read-only reductions of the same samples. Neither input array is retained.
pub struct Profile {
  summary : Comparison
  /// Residuals at the calibration frame, absent for a known translation.
  reference : Reference?
  frames : ReadOnlyArray[Statistics]
  points : ReadOnlyArray[Statistics]
}

///|
// Keep squared ratios relative to the largest value seen. Directly summing
// squares can overflow across many valid samples or lose very small motions.
priv struct Accumulator {
  mut peak : Peak
  mut scaled_sum : Double
}

///|
fn accumulator() -> Accumulator {
  { peak: { value: -1.0, frame: 0, point: 0, }, scaled_sum: 0.0, }
}

///|
fn Accumulator::add(
  self : Accumulator,
  value : Double,
  frame : Int32,
  point : Int32,
) -> Unit {
  let previous = self.peak.value
  if value > previous {
    if previous <= 0.0 {
      self.scaled_sum = if value == 0.0 { 0.0 } else { 1.0 }
    } else {
      let ratio = previous / value
      self.scaled_sum = 1.0 + self.scaled_sum * ratio * ratio
    }
    self.peak = { value, frame, point, }
  } else if value > 0.0 {
    let ratio = value / previous
    self.scaled_sum += ratio * ratio
  }
}

///|
fn Accumulator::rms(self : Accumulator, count : Int32) -> Double {
  self.peak.value * (self.scaled_sum / count.to_double()).sqrt()
}

///|
priv struct Reductions {
  world : Accumulator
  adjusted : Accumulator
}

///|
fn reductions(n : Int32) -> FixedArray[Reductions] {
  FixedArray::makei(n, fn(_) {
    { world: accumulator(), adjusted: accumulator(), }
  })
}

///|
fn Reductions::add(
  self : Reductions,
  frame : Int32,
  point : Int32,
  w : Double,
  r : Double,
) -> Unit {
  self.world.add(w, frame, point)
  self.adjusted.add(r, frame, point)
}

///|
fn Reductions::finish(self : Reductions, count : Int32) -> Statistics {
  {
    world: self.world.peak,
    adjusted: self.adjusted.peak,
    world_rms: self.world.rms(count),
    adjusted_rms: self.adjusted.rms(count),
  }
}

///|
fn finish(
  rows : FixedArray[Reductions],
  count : Int32,
) -> ReadOnlyArray[Statistics] {
  ReadOnlyArray::makei(rows.length(), fn(i) { rows[i].finish(count) })
}

///|
/// Compute both sets of statistics in one scan, taking O(frames + points)
/// extra space. Median alignment also sorts one frame. Use analyze_with
/// if you only need the two global peaks.
/// Alignment is a single constant for the entire scan, including the RMS.
pub fn profile(
  a : FixedArray[Double],
  b : FixedArray[Double],
  points : Int32,
  alignment~ : Alignment = Mean(frame=0),
) -> Result[Profile, MotionError] {
  let pair = match prepare(a, b, points, alignment) {
    Err(e) => return Err(e)
    Ok(pair) => pair
  }
  pair.reduce(fn(_, _, _, _) { () })
}

///|
fn Pair::reduce(
  pair : Pair,
  observe : (Int32, Int32, Double, Double) -> Unit,
) -> Result[Profile, MotionError] {
  let rows = reductions(pair.frames)
  let columns = reductions(pair.points)
  let samples : Array[Double] = []
  let reference_frame = pair.reference.unwrap_or(-1)
  let result = pair.scan(fn(f, p, w, r) {
    if f == reference_frame {
      samples.push(r)
    }
    rows[f].add(f, p, w, r)
    columns[p].add(f, p, w, r)
    observe(f, p, w, r)
  })
  match result {
    Err(e) => Err(e)
    Ok(summary) =>
      Ok({
        summary,
        reference: pair.reference.map(fn(frame) {
          { frame, residuals: ReadOnlyArray::from_array(samples), }
        }),
        frames: finish(rows, pair.points),
        points: finish(columns, pair.frames),
      })
  }
}
