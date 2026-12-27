// SPDX-License-Identifier: GPL-3.0-or-later

///|
test "local edits on the chosen frame can cause widespread false departures" {
  let a = FixedArray::make(36, 0.0)
  let b = FixedArray::makei(36, fn(i) { if i % 3 == 0 { 5.0 } else { 0.0 } })
  b[15] += 4
  guard @motion_delta.profile(a, b, 4, alignment=Mean(frame=1)) is Ok(mean) else {
    abort("mean")
  }
  guard mean.reference is Some(fit) else { abort("no frame") }
  assert_true(fit.frame == 1 && fit.within(tolerance=0.1) == Ok(0))
  assert_true(fit.within(tolerance=1) == Ok(3))
  guard mean.intervals(tolerance=0.1) is Ok(all) else { abort("filter") }
  assert_true(all.length() == 1 && all[0].length() == 3)
  guard @motion_delta.profile(a, b, 4, alignment=Median(frame=1)) is Ok(median) else {
    abort("median")
  }
  assert_true(median.summary.shift == (5.0, 0.0, 0.0))
  guard median.reference is Some(check) else { abort("reference") }
  assert_true(check.within(tolerance=0.1) == Ok(3))
  assert_true(check.residuals[1] == 4 && check.residuals[0] == 0)
  guard median.intervals(tolerance=0.1) is Ok(short_runs) else {
    abort("filter")
  }
  assert_true(
    short_runs.length() == 1 &&
    short_runs[0].first == 1 &&
    short_runs[0].last == 1,
  )
  assert_true(median.summary.world == mean.summary.world)
}

///|
test "a coordinate median can have no supporters" {
  let a = FixedArray::make(9, 0.0)
  let b : FixedArray[Double] = [0, 0, 5, 0, -4, 0, 3, 0, 0]
  guard @motion_delta.profile(a, b, 3, alignment=Median(frame=0)) is Ok(p) else {
    abort("median")
  }
  guard p.reference is Some(fit) else { abort("reference") }
  assert_true(p.summary.shift == (0.0, 0.0, 0.0))
  assert_true(fit.within(tolerance=0) == Ok(0))
  assert_true(fit.within(tolerance=3) == Ok(1))
  assert_true(fit.within(tolerance=5) == Ok(3))
  assert_true(fit.within(tolerance=-1) == Err(InvalidTolerance))
  assert_true(
    fit.within(tolerance=@double.not_a_number) == Err(InvalidTolerance),
  )
  b[2] = 0
  assert_true(fit.residuals[0] == 5)
}

///|
test "an even split is ambiguous, a fixed shift has no fitting frame" {
  let a = FixedArray::make(12, 0.0)
  let b : FixedArray[Double] = [2, 0, 1, 2, 0, 1, -4, 6, 1, -4, 6, 1]
  guard @motion_delta.profile(a, b, 4, alignment=Median(frame=0)) is Ok(p) else {
    abort("median")
  }
  assert_true(p.summary.shift == (-1.0, 3.0, 1.0))
  guard p.reference is Some(fit) else { abort("reference") }
  assert_true(fit.within(tolerance=1) == Ok(0))
  guard @motion_delta.profile(a, b, 4, alignment=Translation(2, 0, 1))
    is Ok(known) else {
    abort("fixed")
  }
  assert_true(known.reference is None)
  guard @motion_delta.profile(a, b, 4, alignment=Anchor(frame=0, point=0))
    is Ok(anchor) else {
    abort("anchor")
  }
  guard anchor.reference is Some(r) else { abort("no anchor") }
  assert_true(anchor.summary == known.summary && r.within(tolerance=0) == Ok(2))
}

///|
test "the translation is invariant under point permutations with a strict majority" {
  for count in [1, 2, 3, 4, 7, 16, 63, 4096] {
    let a = FixedArray::makei(3 * count, fn(i) { (i % 11).to_double() })
    let b = a.copy()
    let outliers = (count - 1) / 2
    for p in 0..<count {
      let j = p * 3
      b[j] += if p < outliers { 100.0 } else { -2.0 }
      b[j + 1] += if p < outliers { -60.0 } else { 3.0 }
      b[j + 2] += if p < outliers { 10.0 } else { 1.0 }
    }
    for order in [false, true] {
      let permute = fn(x : FixedArray[Double]) {
        FixedArray::makei(x.length(), fn(i) {
          if order {
            x[(count - 1 - i / 3) * 3 + i % 3]
          } else {
            x[i]
          }
        })
      }
      guard @motion_delta.profile(
          permute(a),
          permute(b),
          count,
          alignment=Median(frame=0),
        )
        is Ok(p) else {
        abort("profile")
      }
      assert_true(p.summary.shift == (-2.0, 3.0, 1.0))
      guard p.reference is Some(fit) else { abort("reference") }
      assert_true(fit.within(tolerance=0) == Ok(count - outliers))
    }
  }
}

///|
test "invalid reference frames and non-finite input are never sorted" {
  let a : FixedArray[Double] = [0, 0, 0]
  assert_true(
    @motion_delta.analyze_with(a, a, 1, Median(frame=1)) ==
    Err(InvalidReferenceFrame(1)),
  )
  for x in [@double.not_a_number, @double.infinity, @double.neg_infinity] {
    assert_true(
      @motion_delta.analyze_with(a, [0, 0, x], 1, Median(frame=0)) ==
      Err(InvalidShift),
    )
  }
}
