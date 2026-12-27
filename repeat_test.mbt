// SPDX-License-Identifier: GPL-3.0-or-later

///|
test "identical replays preserve the same edit, including a changed reference" {
  let a = FixedArray::make(6 * 4 * 3, 0.0)
  let b = a.copy()
  b[2] = 3
  b[40] = 2
  guard @motion_delta.recheck(a, b, b, 4, group_size=2, tolerance=0.1)
    is Ok(check) else {
    abort("repeat")
  }
  assert_true(check.overall.first_mismatch is None)
  assert_true(check.overall.spread.value == 0)
  assert_true(check.primary.full.summary.adjusted.value > 2)
  assert_true(check.second_shift == check.primary.full.summary.shift)
  for group in check.groups {
    assert_true(group.first_only == 0 && group.second_only == 0)
    assert_true(group.spread.value == 0 && group.first_mismatch is None)
  }
}

///|
test "count frame membership after filtering, even if the number of runs agrees" {
  let a = FixedArray::make(21, 0.0)
  let b = a.copy()
  let c = a.copy()
  // First pass [1,2] plus an isolated sample. Second pass [2,3].
  for f in [1, 2, 6] {
    b[f * 3] = 2
  }
  for f in [2, 3] {
    c[f * 3] = 2
  }
  guard @motion_delta.recheck(
      a,
      b,
      c,
      1,
      group_size=1,
      tolerance=1,
      min_frames=2,
    )
    is Ok(check) else {
    abort("repeat")
  }
  assert_true(check.overall.first_only == 1 && check.overall.second_only == 1)
  assert_true(check.overall.first_mismatch == Some(1))
  assert_true(
    check.overall.spread.frame == 1 && check.overall.spread.value == 2,
  )
  assert_true(check.groups[0] == check.overall)
  // A one-frame measurement difference can change two decisions.
  let d = b.copy()
  d[3] = 1
  guard @motion_delta.recheck(
      a,
      b,
      d,
      1,
      group_size=1,
      tolerance=1,
      min_frames=2,
    )
    is Ok(reduced) else {
    abort("dropout")
  }
  assert_true(
    reduced.overall.first_only == 2 && reduced.overall.second_only == 0,
  )
  assert_true(reduced.overall.spread.value == 1)
}

///|
test "global agreement can hide a less repeatable group" {
  let a = FixedArray::make(24, 0.0)
  let b = a.copy()
  let c = a.copy()
  b[1] = 4
  c[1] = 4
  b[13] = 4
  c[13] = 4
  c[23] = 1
  guard @motion_delta.recheck(
      a,
      b,
      c,
      4,
      group_size=2,
      tolerance=0,
      space=World,
    )
    is Ok(check) else {
    abort("group")
  }
  assert_true(check.overall.first_mismatch is None)
  assert_true(check.groups[0].spread.value == 0)
  let other = check.groups[1]
  assert_true(other.spread.value == 1 && other.spread.point == 3)
  assert_true(other.first_mismatch == Some(1) && other.second_only == 1)
}

///|
test "a fitted translation can hide a baseline-independent repeat difference" {
  let a = FixedArray::make(6, 0.0)
  let c : FixedArray[Double] = [2, 0, 0, 2, 0, 0]
  guard @motion_delta.recheck(a, a, c, 1, group_size=1, tolerance=0)
    is Ok(adjusted) else {
    abort("aligned")
  }
  assert_true(adjusted.overall.first_mismatch is None)
  assert_true(adjusted.second_shift == (2.0, 0.0, 0.0))
  assert_true(adjusted.overall.spread.value == 2)
  guard @motion_delta.recheck(
      a,
      a,
      c,
      1,
      group_size=1,
      tolerance=0,
      space=World,
    )
    is Ok(world) else {
    abort("world")
  }
  assert_true(
    world.overall.second_only == 2 && world.overall.first_mismatch == Some(0),
  )
}

///|
test "recheck rejects a bad pass, filter or inter-pass overflow" {
  let a : FixedArray[Double] = [0, 0, 0]
  assert_true(
    @motion_delta.recheck(a, a, a, 1, group_size=1, tolerance=-1)
    is Err(BadFilter(InvalidTolerance)),
  )
  assert_true(
    @motion_delta.recheck(a, a, a, 1, group_size=0, tolerance=0)
    is Err(BadSamples(InvalidGroupSize(0))),
  )
  assert_true(
    @motion_delta.recheck(a, a, [], 1, group_size=1, tolerance=0)
    is Err(BadSamples(SizeMismatch(..))),
  )
  let p : FixedArray[Double] = [1.0e154, 0, 0]
  let q : FixedArray[Double] = [-1.0e154, 0, 0]
  assert_true(
    @motion_delta.recheck(a, p, q, 1, group_size=1, tolerance=0)
    is Err(BadSamples(InvalidDistance(frame=0, point=0))),
  )
}

///|
test "every pair of four-frame decisions matches a direct bit mask oracle" {
  let zero = FixedArray::make(12, 0.0)
  fn positions(mask : Int32) -> FixedArray[Double] {
    FixedArray::makei(12, fn(i) {
      if i % 3 == 0 && (mask >> (i / 3)) % 2 == 1 {
        1.0
      } else {
        0.0
      }
    })
  }
  for a in 0..<16 {
    for b in 0..<16 {
      guard @motion_delta.recheck(
          zero,
          positions(a),
          positions(b),
          1,
          group_size=1,
          tolerance=0.5,
          space=World,
        )
        is Ok(check) else {
        abort("mask")
      }
      let mut first = 0
      let mut second = 0
      let mut earliest = None
      for i in 0..<4 {
        let x = (a >> i) % 2
        let y = (b >> i) % 2
        if x > y {
          first += 1
        }
        if x < y {
          second += 1
        }
        if x != y && earliest is None {
          earliest = Some(i)
        }
      }
      let observed = check.overall
      assert_true(
        observed.first_only == first && observed.second_only == second,
      )
      assert_true(observed.first_mismatch == earliest)
    }
  }
}
