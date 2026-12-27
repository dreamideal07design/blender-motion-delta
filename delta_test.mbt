// SPDX-License-Identifier: GPL-3.0-or-later

///|
test "translation plus a later three-four-five displacement" {
  guard @motion_delta.analyze([0, 0, 0, 1, 0, 0], [5, 0, 0, 6, 3, 4], 1)
    is Some(result) else {
    abort("invalid input")
  }
  assert_true(result.shift == (5.0, 0.0, 0.0))
  assert_true(result.adjusted.value == 5.0)
  assert_true(result.adjusted.frame == 1 && result.adjusted.point == 0)
  assert_true(result.world.value == 50.0.sqrt())
}

///|
test "different points can own the two maxima" {
  let a : FixedArray[Double] = [0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0]
  let b : FixedArray[Double] = [3, 0, 0, 6, 0, 0, -2, 0, 0, 5, 0, 0]
  guard @motion_delta.analyze(a, b, 2) is Some(result) else {
    abort("invalid input")
  }
  assert_true(result.shift == (4.0, 0.0, 0.0))
  assert_true(result.world.frame == 0 && result.world.point == 1)
  assert_true(result.adjusted.frame == 1 && result.adjusted.point == 0)
  assert_true(result.world.value == 5 && result.adjusted.value == 6)
}

///|
test "the earliest frame and then first point break ties" {
  let a : FixedArray[Double] = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  let b : FixedArray[Double] = [1, 0, 0, -1, 0, 0, 0, 1, 0, 0, 0, -1]
  guard @motion_delta.analyze(a, b, 2) is Some(result) else {
    abort("invalid input")
  }
  assert_true(result.world == result.adjusted)
  assert_true(result.adjusted.frame == 0 && result.adjusted.point == 0)
}

///|
test "negative shift components and single-frame clips" {
  let a : FixedArray[Double] = [4, 4, 4, 1, 1, 1]
  let b : FixedArray[Double] = [1, 4, 0, -2, 1, -3]
  guard @motion_delta.analyze(a, b, 2) is Some(result) else {
    abort("invalid input")
  }
  assert_true(result.shift == (-3.0, 0.0, -4.0))
  assert_true(result.world.value == 5 && result.adjusted.value == 0)
  assert_true(a[0] == 4 && b[0] == 1)
}

///|
test "point limit is inclusive, malformed shapes are rejected" {
  let ok : FixedArray[Double] = FixedArray::make(4096 * 3, 0.0)
  let big : FixedArray[Double] = FixedArray::make(4097 * 3, 0.0)
  assert_true(@motion_delta.analyze(ok, ok, 4096) is Some(_))
  assert_true(@motion_delta.analyze(big, big, 4097) is None)
  assert_true(@motion_delta.analyze(ok, ok, -1) is None)
  assert_true(@motion_delta.analyze([0, 0, 0, 0], [1, 1, 1, 1], 1) is None)
  assert_true(@motion_delta.analyze([1, 1, 1], [], 1) is None)
}

///|
test "non-finite coordinates and squared-distance overflow return None" {
  for
    invalid in [
      @double.not_a_number, @double.infinity, @double.neg_infinity, 1.0e300,
    ] {
    assert_true(
      @motion_delta.analyze([0, 0, 0, 0, 0, 0], [0, 0, 0, invalid, 0, 0], 1)
      is None,
    )
  }
}

///|
test "six identical translations leave exactly zero residual" {
  let a : FixedArray[Double] = FixedArray::make(36, 0.0)
  let b : FixedArray[Double] = FixedArray::make(36, 0.0)
  for i in 0..<12 {
    b[3 * i] = 1.0
  }
  guard @motion_delta.analyze(a, b, 6) is Some(result) else {
    abort("invalid input")
  }
  assert_true(result.shift == (1.0, 0.0, 0.0))
  assert_true(result.adjusted.value == 0.0)
  // A one-ULP change on a later frame still counts.
  b[33] = 1.0000000000000002
  guard @motion_delta.analyze(a, b, 6) is Some(changed) else {
    abort("invalid input")
  }
  assert_true(changed.adjusted.value == b[33] - 1.0)
  assert_true(changed.adjusted.frame == 1 && changed.adjusted.point == 5)
}

///|
test "decimal translation is exact for identical stored displacements" {
  let a : FixedArray[Double] = FixedArray::make(18, 0.0)
  let b : FixedArray[Double] = FixedArray::make(18, 0.1)
  guard @motion_delta.analyze(a, b, 6) is Some(result) else {
    abort("invalid input")
  }
  assert_true(result.shift == (0.1, 0.1, 0.1))
  assert_true(result.adjusted.value == 0.0)
}

///|
test "first-frame overflow and non-finite means reject the whole comparison" {
  let a : FixedArray[Double] = [0, 0, 0, 0, 0, 0]
  for
    invalid in [
      @double.not_a_number, @double.infinity, @double.neg_infinity, 1.0e308,
    ] {
    assert_true(
      @motion_delta.analyze(a, [invalid, 0, 0, -invalid, 0, 0], 2) is None,
    )
  }
  assert_true(
    @motion_delta.analyze([-1.0e308, 0, 0], [1.0e308, 0, 0], 1) is None,
  )
}

///|
test "tiny nonzero motion does not disappear when components are squared" {
  let a : FixedArray[Double] = [0, 0, 0, 0, 0, 0, 0, 0, 0]
  let b : FixedArray[Double] = [0, 0, 0, 0, 3.0e-200, 4.0e-200, 1.0e-200, 0, 0]
  guard @motion_delta.analyze(a, b, 1) is Some(r) else { abort("finite input") }
  assert_true(r.world.frame == 1 && r.adjusted.frame == 1)
  assert_true((r.adjusted.value / 1.0e-200 - 5.0).abs() < 1.0e-13)
  assert_true(r.world == r.adjusted)
  for axis in 0..<3 {
    let bad : FixedArray[Double] = FixedArray::make(9, 0.0)
    bad[3 + axis] = @double.not_a_number
    assert_true(@motion_delta.analyze(a, bad, 1) is None)
  }
}
