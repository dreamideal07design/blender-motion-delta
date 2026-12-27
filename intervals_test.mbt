// SPDX-License-Identifier: GPL-3.0-or-later

///|
test "group changes at both ends, exclude equality and keep the earliest tied peak" {
  let a : FixedArray[Double] = FixedArray::make(24, 0.0)
  let b : FixedArray[Double] = [
    12, 0, 0, 13, 0, 0, 11, 0, 0, 14, 0, 0, 10, 0, 0, 8, 0, 0, 7, 0, 0, 7, 0, 0,
  ]
  guard @motion_delta.profile(a, b, 1, alignment=Translation(10, 0, 0)) is Ok(p) else {
    abort("profile")
  }
  guard p.intervals(tolerance=1) is Ok(s) else { abort("threshold") }
  assert_true(s.length() == 3)
  assert_true(s[0].first == 0 && s[0].last == 1 && s[0].peak.frame == 1)
  assert_true(s[1].first == 3 && s[1].length() == 1 && s[1].peak.value == 4)
  assert_true(s[2].first == 5 && s[2].last == 7 && s[2].peak.frame == 6)
  assert_true(p.intervals(tolerance=1, min_frames=2) == Ok([s[0], s[2]]))
  assert_true(p.intervals(tolerance=1, min_frames=4) == Ok([]))
  assert_true(p.intervals(tolerance=4) == Ok([]))
  guard p.intervals(tolerance=1, space=World) is Ok(world) else {
    abort("space")
  }
  assert_true(world.length() == 1 && world[0].length() == 8)
  assert_true(world[0].peak == p.summary.world)
}

///|
test "a different endpoint can dominate each frame of a single interval" {
  let a : FixedArray[Double] = FixedArray::make(18, 0.0)
  let b : FixedArray[Double] = [
    0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 3,
  ]
  guard @motion_delta.profile(a, b, 2) is Ok(p) else { abort("profile") }
  guard p.intervals(tolerance=0, min_frames=2) is Ok(s) else {
    abort("threshold")
  }
  assert_true(s.length() == 1 && s[0].first == 1 && s[0].last == 2)
  assert_true(s[0].peak.point == 1 && s[0].peak.frame == 2)
}

///|
test "a pure move is visible in world space even if no residual exceeds tolerance" {
  guard @motion_delta.profile([0, 0, 0], [3, 4, 0], 1) is Ok(p) else {
    abort("profile")
  }
  assert_true(p.intervals(tolerance=0) == Ok([]))
  assert_true(p.intervals(tolerance=5, space=World) == Ok([]))
  assert_true(p.intervals(tolerance=4, space=World, min_frames=2) == Ok([]))
  guard p.intervals(tolerance=4, space=World) is Ok(s) else {
    abort("threshold")
  }
  assert_true(s.length() == 1 && s[0].length() == 1 && s[0].peak.value == 5)
}

///|
test "invalid thresholds or durations cannot masquerade as a clean result" {
  guard @motion_delta.profile([0, 0, 0], [0, 0, 0], 1) is Ok(p) else {
    abort("profile")
  }
  for t in [-0.1, @double.not_a_number, @double.infinity, @double.neg_infinity] {
    assert_true(p.intervals(tolerance=t) == Err(InvalidTolerance))
  }
  for n in [-1, 0] {
    assert_true(
      p.intervals(tolerance=0, min_frames=n) == Err(InvalidMinimumFrames),
    )
  }
}
