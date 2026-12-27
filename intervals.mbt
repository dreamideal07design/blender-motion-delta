// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// Pick the distances to threshold. Both are always present in the profile.
#derive(Eq)
pub(all) enum Space {
  World
  Adjusted
}

///|
/// A maximal consecutive run in which at least one point exceeds the tolerance
/// on every frame. The leading point can change within a run. Inclusive indices.
#derive(Eq, ToJson)
pub struct Interval {
  first : Int32
  last : Int32
  peak : Peak
}

///|
/// Number of samples in this interval, including both boundary frames.
pub fn Interval::length(self : Interval) -> Int32 {
  self.last - self.first + 1
}

///|
#derive(Eq)
pub(all) enum FilterError {
  InvalidTolerance
  InvalidMinimumFrames
}

///|
/// Return chronological runs whose maximum point distance is strictly above
/// the tolerance for at least min_frames consecutive samples. A value exactly
/// at tolerance breaks a run. The earliest peak wins ties. No resampling.
pub fn Profile::intervals(
  self : Profile,
  tolerance~ : Double,
  min_frames~ : Int32 = 1,
  space~ : Space = Adjusted,
) -> Result[Array[Interval], FilterError] {
  find_intervals(self.frames, tolerance, min_frames, space)
}

///|
fn find_intervals(
  frames : ReadOnlyArray[Statistics],
  tolerance : Double,
  min_frames : Int32,
  space : Space,
) -> Result[Array[Interval], FilterError] {
  match validate_filter(tolerance, min_frames) {
    Some(e) => Err(e)
    None => Ok(filtered(frames, tolerance, min_frames, space))
  }
}

///|
fn validate_filter(tolerance : Double, min_frames : Int32) -> FilterError? {
  if !tolerance.is_finite() || tolerance < 0.0 {
    return Some(InvalidTolerance)
  }
  if min_frames < 1 {
    return Some(InvalidMinimumFrames)
  }
  None
}

///|
fn filtered(
  frames : ReadOnlyArray[Statistics],
  tolerance : Double,
  min_frames : Int32,
  space : Space,
) -> Array[Interval] {
  let spans : Array[Interval] = []
  let mut first = 0
  let mut peak = frames[0].world
  // first == i means there is no pending run before frame i.
  fn close(next : Int32) -> Unit {
    if next - first >= min_frames {
      spans.push({ first, last: next - 1, peak, })
    }
  }
  for i, frame in frames {
    let current = match space {
      World => frame.world
      Adjusted => frame.adjusted
    }
    if current.value <= tolerance {
      close(i)
      first = i + 1
    } else if first == i || current.value > peak.value {
      peak = current
    }
  }
  close(frames.length())
  spans
}
