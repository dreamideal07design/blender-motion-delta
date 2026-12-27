// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// Two observations of the current motion compared against one baseline.
/// Spread is their largest raw distance, independent of the filter. The
/// counts refer to frames retained on only one pass after duration filtering.
#derive(Eq, ToJson)
pub struct Repeatability {
  spread : Peak
  first_only : Int32
  second_only : Int32
  first_mismatch : Int32?
}

///|
/// The first pass stays available exactly as measured. Group indices and
/// reference settings are shared. Each pass estimates its own translation.
pub struct Recheck {
  primary : GroupedProfile
  second_shift : (Double, Double, Double)
  overall : Repeatability
  groups : ReadOnlyArray[Repeatability]
}

///|
#derive(Eq)
pub(all) enum RecheckError {
  BadSamples(MotionError)
  BadFilter(FilterError)
}

///|
// Compare membership, not the number of intervals or the two peak indices.
// One lost sample can invalidate a whole run when min_frames > 1.
fn compare_runs(
  first : ReadOnlyArray[Statistics],
  second : ReadOnlyArray[Statistics],
  spread : Peak,
  tolerance : Double,
  min_frames : Int32,
  space : Space,
) -> Repeatability {
  let a = filtered(first, tolerance, min_frames, space)
  let b = filtered(second, tolerance, min_frames, space)
  let mut i = 0
  let mut j = 0
  let mut first_only = 0
  let mut second_only = 0
  let mut first_mismatch = None
  for f in 0..<first.length() {
    if i < a.length() && f > a[i].last {
      i += 1
    }
    if j < b.length() && f > b[j].last {
      j += 1
    }
    let left = i < a.length() && f >= a[i].first
    let right = j < b.length() && f >= b[j].first
    if left != right {
      if first_mismatch is None {
        first_mismatch = Some(f)
      }
      if left {
        first_only += 1
      } else {
        second_only += 1
      }
    }
  }
  { spread, first_only, second_only, first_mismatch, }
}

///|
/// Compare two consecutive captures of the same edit with a common baseline.
/// Use group_size=points for one group, or 2 for paired endpoints. The
/// optional check reports disagreement without suppressing any original
/// intervals. Agreement does not guarantee that the baseline was stable.
pub fn recheck(
  before : FixedArray[Double],
  first : FixedArray[Double],
  second : FixedArray[Double],
  points : Int32,
  group_size~ : Int32,
  tolerance~ : Double,
  min_frames~ : Int32 = 1,
  space~ : Space = Adjusted,
  alignment~ : Alignment = Mean(frame=0),
) -> Result[Recheck, RecheckError] {
  if validate_filter(tolerance, min_frames) is Some(e) {
    return Err(BadFilter(e))
  }
  let primary = match
    grouped_profile(before, first, points, group_size~, alignment~) {
    Ok(g) => g
    Err(e) => return Err(BadSamples(e))
  }
  let other = match
    grouped_profile(before, second, points, group_size~, alignment~) {
    Ok(g) => g
    Err(e) => return Err(BadSamples(e))
  }
  let n = primary.groups.length()
  let peaks : FixedArray[Peak] = FixedArray::make(n, {
    value: -1.0,
    frame: 0,
    point: 0,
  })
  // Shapes were checked against the same baseline. Direct differences
  // between passes can still overflow even when both profiles were valid.
  let pair : Pair = {
    before: first,
    after: second,
    points,
    frames: primary.full.frames.length(),
    reference: None,
    shift: (0, 0, 0),
  }
  let drift = match
    pair.scan(fn(f, p, raw, _) {
      let which = p / group_size
      if raw > peaks[which].value {
        peaks[which] = { value: raw, frame: f, point: p, }
      }
    }) {
    Ok(summary) => summary.world
    Err(e) => return Err(BadSamples(e))
  }
  let overall = compare_runs(
    primary.full.frames,
    other.full.frames,
    drift,
    tolerance,
    min_frames,
    space,
  )
  let groups = ReadOnlyArray::makei(n, fn(i) {
    compare_runs(
      primary.groups[i].frames,
      other.groups[i].frames,
      peaks[i],
      tolerance,
      min_frames,
      space,
    )
  })
  Ok({ primary, second_shift: other.full.summary.shift, overall, groups, })
}
