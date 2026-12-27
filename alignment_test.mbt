// SPDX-License-Identifier: GPL-3.0-or-later

///|
test "a changed first pose biases the mean, a trusted point isolates it" {
  let a : FixedArray[Double] = FixedArray::make(12, 0.0)
  let b : FixedArray[Double] = [8, 3, 0, 5, 0, 0, 5, 0, 0, 5, 0, 0]
  guard @motion_delta.analyze(a, b, 2) is Some(original) else {
    abort("default")
  }
  assert_true(original.shift == (6.5, 1.5, 0.0))
  assert_true(
    @motion_delta.analyze_with(a, b, 2, Mean(frame=0)) == Ok(original),
  )
  let known = @motion_delta.analyze_with(a, b, 2, Translation(5, 0, 0))
  assert_true(@motion_delta.analyze_with(a, b, 2, Mean(frame=1)) == known)
  assert_true(
    @motion_delta.analyze_with(a, b, 2, Anchor(frame=0, point=1)) == known,
  )
  guard known is Ok(r) else { abort("known shift") }
  assert_true(r.world == original.world)
  assert_true(r.adjusted.frame == 0 && r.adjusted.point == 0)
  assert_true(r.adjusted.value == 18.0.sqrt())
}

///|
test "an anchor estimates a constant, never a per-frame correction" {
  let a : FixedArray[Double] = [7, 0, 0, 8, 1, 2, 12, 2, 1]
  let b : FixedArray[Double] = [2, 0, 0, 3, 1, 2, 7, 5, 5]
  guard @motion_delta.analyze_with(a, b, 1, Anchor(frame=1, point=0)) is Ok(r) else {
    abort("anchor")
  }
  assert_true(r.shift == (-5.0, 0.0, 0.0))
  assert_true(r.adjusted.value == 5.0 && r.adjusted.frame == 2)
  guard @motion_delta.analyze_with(a, b, 1, Translation(0, 0, 0)) is Ok(raw) else {
    abort("identity")
  }
  assert_true(raw.world == raw.adjusted && raw.world == r.world)
}

///|
test "reject out of range references before multiplying indices" {
  let a : FixedArray[Double] = [0, 0, 0, 1, 1, 1]
  for frame in [-1, 1, 2147483647] {
    assert_true(
      @motion_delta.analyze_with(a, a, 2, Mean(frame~)) ==
      Err(InvalidReferenceFrame(frame)),
    )
    assert_true(
      @motion_delta.analyze_with(a, a, 2, Anchor(frame~, point=0)) ==
      Err(InvalidReferenceFrame(frame)),
    )
  }
  for point in [-1, 2, 2147483647] {
    assert_true(
      @motion_delta.analyze_with(a, a, 2, Anchor(frame=0, point~)) ==
      Err(InvalidReferencePoint(point)),
    )
  }
}

///|
test "preserve failure categories and the offending frame and point" {
  let a : FixedArray[Double] = FixedArray::make(12, 0.0)
  let align : @motion_delta.Alignment = Mean(frame=0)
  assert_true(
    @motion_delta.analyze_with(a, a, 0, align) == Err(InvalidPointCount(0)),
  )
  assert_true(
    @motion_delta.analyze_with(a, [], 2, align) ==
    Err(SizeMismatch(before=12, after=0)),
  )
  assert_true(
    @motion_delta.analyze_with(a, a, 3, align) == Err(IncompleteFrames),
  )
  assert_true(
    @motion_delta.analyze_with([], [], 1, align) == Err(IncompleteFrames),
  )
  assert_true(
    @motion_delta.analyze_with(a, a, 2, Translation(1, @double.infinity, 0)) ==
    Err(InvalidShift),
  )
  let b : FixedArray[Double] = FixedArray::make(12, 0.0)
  b[11] = @double.not_a_number
  assert_true(
    @motion_delta.analyze_with(a, b, 2, align) ==
    Err(InvalidDistance(frame=1, point=1)),
  )
  assert_true(
    @motion_delta.analyze_with(a, b, 2, Anchor(frame=1, point=1)) ==
    Err(InvalidShift),
  )
  assert_true(
    @motion_delta.analyze_with(a, a, 2, Translation(1.0e300, 0, 0)) ==
    Err(InvalidDistance(frame=0, point=0)),
  )
}

///|
test "a balanced reference must not create intervals on untouched points at zero tolerance" {
  let a = FixedArray::make(8 * 3 * 3, 0.0)
  let b = a.copy()
  // Exactly representable shifts. The three nonzero offsets sum to zero.
  b[5] = -0.1875
  b[17] = 0.25
  b[20] = -0.0625
  guard @motion_delta.recheck(
      a,
      b,
      b,
      8,
      group_size=1,
      tolerance=0,
      min_frames=3,
    )
    is Ok(check) else {
    abort("balanced reference")
  }
  assert_true(check.primary.full.summary.shift == (0.0, 0.0, 0.0))
  assert_true(check.second_shift == check.primary.full.summary.shift)
  assert_true(check.primary.full.intervals(tolerance=0, min_frames=3) == Ok([]))
  for i in [0, 2, 3, 4, 7] {
    assert_true(check.primary.groups[i].stats.adjusted.value == 0)
    assert_true(check.primary.groups[i].intervals(tolerance=0) == Ok([]))
  }
}

///|
test "opposing large displacements retain a small contribution in the mean" {
  let a = FixedArray::make(9, 0.0)
  for
    ds in [
      [1.0e80, 3.0, -1.0e80],
      [-1.0e80, 3.0, 1.0e80],
      [3.0, -1.0e80, 1.0e80],
    ] {
    let b = a.copy()
    for i, d in ds {
      b[i * 3] = d
    }
    guard @motion_delta.analyze(a, b, 3) is Some(summary) else {
      abort("finite")
    }
    assert_true(summary.shift == (1.0, 0.0, 0.0))
  }
}
