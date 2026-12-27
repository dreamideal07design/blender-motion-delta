// SPDX-License-Identifier: GPL-3.0-or-later

///|
test "profile separates a one-frame spike from a smaller persistent change" {
  // After taking out +10 X, endpoint 0 moves by 6 once. Endpoint 1 moves
  // by 4 on all three frames. Its peak is lower but its RMS is greater.
  let a : FixedArray[Double] = FixedArray::make(18, 0.0)
  let b : FixedArray[Double] = [
    10, 0, 0, 10, 0, 4, 10, 6, 0, 10, 0, 4, 10, 0, 0, 10, 0, 4,
  ]
  let alignment : @motion_delta.Alignment = Translation(10, 0, 0)
  guard @motion_delta.profile(a, b, 2, alignment~) is Ok(r) else {
    abort("profile")
  }
  assert_true(Ok(r.summary) == @motion_delta.analyze_with(a, b, 2, alignment))
  assert_true(r.frames.length() == 3 && r.points.length() == 2)
  assert_true(
    r.frames[0].adjusted.point == 1 && r.frames[2].adjusted.point == 1,
  )
  assert_true(r.frames[1].adjusted == r.summary.adjusted)
  assert_true(r.points[0].adjusted == r.summary.adjusted)
  assert_true(
    r.points[0].adjusted.frame == 1 && r.points[0].adjusted.value == 6.0,
  )
  assert_true(
    r.points[1].adjusted.frame == 0 && r.points[1].adjusted.value == 4.0,
  )
  assert_true((r.points[0].adjusted_rms - 12.0.sqrt()).abs() < 1.0e-12)
  assert_true(r.points[1].adjusted_rms == 4.0)
  assert_true((r.frames[1].world_rms - 126.0.sqrt()).abs() < 1.0e-12)
  assert_true((r.frames[1].adjusted_rms - 26.0.sqrt()).abs() < 1.0e-12)
  b[10] = -42
  assert_true(r.frames[1].adjusted_rms < 6.0)
}

///|
test "profile default removes an exact translation and keeps the right tie indices" {
  let a : FixedArray[Double] = FixedArray::make(36, 0.0)
  let b : FixedArray[Double] = FixedArray::make(36, 0.25)
  guard @motion_delta.profile(a, b, 3) is Ok(r) else { abort("profile") }
  assert_true(@motion_delta.analyze(a, b, 3) == Some(r.summary))
  for i, row in r.frames {
    assert_true(row.adjusted_rms == 0 && row.world_rms == 0.1875.sqrt())
    assert_true(row.adjusted.point == 0 && row.adjusted.frame == i)
  }
  for p, point in r.points {
    assert_true(point.world.frame == 0 && point.world.point == p)
    assert_true(point.adjusted.frame == 0 && point.adjusted.point == p)
  }
}

///|
test "RMS stays finite and nonzero without summing unscaled squares" {
  for peak in [1.0e154, 1.0e-200] {
    let a : FixedArray[Double] = FixedArray::make(9, 0.0)
    let b : FixedArray[Double] = [peak / 2, 0, 0, peak, 0, 0, peak, 0, 0]
    guard @motion_delta.profile(a, b, 1, alignment=Translation(0, 0, 0))
      is Ok(r) else {
      abort("valid distances")
    }
    let rms = r.points[0].world_rms
    assert_true((rms / peak - 0.75.sqrt()).abs() < 1.0e-13)
    assert_true(r.points[0].adjusted_rms == rms)
  }
}

///|
test "a bad last frame returns an error instead of a partial profile" {
  let a : FixedArray[Double] = [0, 0, 0, 0, 0, 0]
  assert_true(@motion_delta.profile(a, a, 0) is Err(InvalidPointCount(0)))
  assert_true(
    @motion_delta.profile(a, [0, 0, 0, 1.0e300, 0, 0], 1)
    is Err(InvalidDistance(frame=1, point=0)),
  )
}
