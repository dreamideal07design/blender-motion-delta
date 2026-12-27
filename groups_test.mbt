// SPDX-License-Identifier: GPL-3.0-or-later

///|
test "a moving carrier does not hide a smaller motion in another pair" {
  // A carrier moves at every sample. The second pair is only off at 1 and 3.
  let a = FixedArray::make(5 * 4 * 3, 0.0)
  let b = a.copy()
  for f in 0..<5 {
    b[f * 12] = 8
  }
  b[1 * 12 + 9] = 3
  b[3 * 12 + 6] = -4
  guard @motion_delta.grouped_profile(
      a,
      b,
      4,
      group_size=2,
      alignment=Translation(0, 0, 0),
    )
    is Ok(g) else {
    abort("profile")
  }
  guard g.full.intervals(tolerance=1) is Ok(all) else { abort("all") }
  assert_true(all.length() == 1 && all[0].length() == 5)
  assert_true(g.groups.length() == 2)
  let second = g.groups[1]
  assert_true(second.first_point == 2 && second.last_point == 3)
  assert_true(
    second.stats.adjusted.frame == 3 && second.stats.adjusted.point == 2,
  )
  assert_true((second.stats.adjusted_rms - (25.0 / 10).sqrt()).abs() < 1.0e-14)
  assert_true(
    second.frames[1].world.point == 3 && second.frames[1].world.value == 3,
  )
  assert_true((second.frames[1].world_rms - (9.0 / 2).sqrt()).abs() < 1.0e-14)
  guard second.intervals(tolerance=1) is Ok(runs) else { abort("local") }
  assert_true(runs.length() == 2 && runs[0].first == 1 && runs[1].last == 3)
  assert_true(runs[0].peak.point == 3 && runs[1].peak.point == 2)
  assert_true(second.intervals(tolerance=1, min_frames=2) == Ok([]))
  assert_true(
    second.intervals(tolerance=1, min_frames=0) == Err(InvalidMinimumFrames),
  )
}

///|
test "all groups share the anchor, even when it belongs to a different group" {
  let a = FixedArray::make(12, 0.0)
  let b : FixedArray[Double] = [4, 0, 0, 4, 0, 0, 6, 0, 0, 6, 0, 0]
  guard @motion_delta.grouped_profile(
      a,
      b,
      4,
      group_size=2,
      alignment=Anchor(frame=0, point=3),
    )
    is Ok(g) else {
    abort("group")
  }
  let first = g.groups[0]
  let second = g.groups[1]
  assert_true(g.full.summary.shift == (6.0, 0.0, 0.0))
  assert_true(
    first.stats.adjusted.value == 2 && first.stats.adjusted.point == 0,
  )
  assert_true(
    second.stats.adjusted.value == 0 && second.stats.adjusted.point == 2,
  )
  assert_true(second.intervals(tolerance=0) == Ok([]))
  guard second.intervals(tolerance=0, space=World) is Ok(world) else {
    abort("world")
  }
  assert_true(world.length() == 1 && world[0].peak.point == 2)
}

///|
test "individual points and the single group agree with existing reductions" {
  let a = FixedArray::make(72, 0.0)
  let b = FixedArray::makei(72, fn(i) { (i % 7 - 3).to_double() })
  guard @motion_delta.profile(a, b, 6) is Ok(p) else { abort("profile") }
  for width in [1, 2, 3, 6] {
    guard @motion_delta.grouped_profile(a, b, 6, group_size=width) is Ok(g) else {
      abort("groups")
    }
    assert_true(
      g.full.summary == p.summary &&
      g.full.frames == p.frames &&
      g.full.points == p.points,
    )
    for i, group in g.groups {
      assert_true(
        group.first_point == i * width &&
        group.last_point == i * width + width - 1,
      )
      if width == 1 {
        assert_true(group.stats == p.points[i])
      }
      if width == 6 {
        assert_true(group.frames == p.frames)
        assert_true(group.intervals(tolerance=3) == p.intervals(tolerance=3))
      }
    }
  }
}

///|
test "invalid sizes, incomplete inputs and overflow return no group data" {
  let a = FixedArray::make(12, 0.0)
  for n in [-2, 0, 3, 5, 2147483647] {
    guard @motion_delta.grouped_profile(a, a, 4, group_size=n)
      is Err(InvalidGroupSize(m)) else {
      abort("bad width accepted")
    }
    assert_true(n == m)
  }
  assert_true(
    @motion_delta.grouped_profile(a, [], 4, group_size=2)
    is Err(SizeMismatch(..)),
  )
  let b = a.copy()
  b[11] = 1.0e300
  assert_true(
    @motion_delta.grouped_profile(
      a,
      b,
      4,
      group_size=2,
      alignment=Translation(0, 0, 0),
    )
    is Err(InvalidDistance(frame=0, point=3)),
  )
}
