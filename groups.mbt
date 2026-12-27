// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// Consecutive points tracked as one object, e.g. the head and tail of a bone.
/// Both point bounds are inclusive. All peaks use the input's point indices.
pub struct Group {
  first_point : Int32
  last_point : Int32
  stats : Statistics
  frames : ReadOnlyArray[Statistics]
}

///|
/// A single reference is shared by the whole clip and every group.
pub struct GroupedProfile {
  full : Profile
  groups : ReadOnlyArray[Group]
}

///|
/// Filter this group on its own timeline. This reveals shorter changes
/// that another moving object can hide inside one long global interval.
pub fn Group::intervals(
  self : Group,
  tolerance~ : Double,
  min_frames~ : Int32 = 1,
  space~ : Space = Adjusted,
) -> Result[Array[Interval], FilterError] {
  find_intervals(self.frames, tolerance, min_frames, space)
}

///|
/// Keep both a global profile and one timeline per fixed-width group.
/// Use group_size=1 to track individual points or 2 for paired endpoints.
/// Time and memory include one entry per group per frame. Use profile()
/// instead if the global timeline and per-point summaries are sufficient.
pub fn grouped_profile(
  a : FixedArray[Double],
  b : FixedArray[Double],
  points : Int32,
  group_size~ : Int32,
  alignment~ : Alignment = Mean(frame=0),
) -> Result[GroupedProfile, MotionError] {
  let pair = match prepare(a, b, points, alignment) {
    Err(e) => return Err(e)
    Ok(pair) => pair
  }
  if group_size < 1 || points % group_size != 0 {
    return Err(InvalidGroupSize(group_size))
  }
  let count = points / group_size
  let totals = reductions(count)
  let timelines = FixedArray::makei(count, fn(_) { reductions(pair.frames) })
  let full = match
    pair.reduce(fn(f, p, w, r) {
      let group = p / group_size
      totals[group].add(f, p, w, r)
      timelines[group][f].add(f, p, w, r)
    }) {
    Err(e) => return Err(e)
    Ok(prof) => prof
  }
  let groups : ReadOnlyArray[Group] = ReadOnlyArray::makei(count, fn(i) {
    {
      first_point: i * group_size,
      last_point: (i + 1) * group_size - 1,
      stats: totals[i].finish(pair.frames * group_size),
      frames: finish(timelines[i], group_size),
    }
  })
  Ok({ full, groups, })
}
