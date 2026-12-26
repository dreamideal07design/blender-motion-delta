// SPDX-License-Identifier: GPL-3.0-or-later

///|
test "translation with a deliberate deviation only at the second endpoint" {
  let x = compare(
    [0, 0, 0, 0, 0, 1, 1, 0, 0, 1, 0, 1],
    [5, 0, 0, 5, 0, 1, 6, 0, 0, 6, 3, 5],
    2,
  )
  assert_true(x[3] == 5 && x[4] == 1 && x[5] == 1 && x[6] == 5)
  assert_true(x[1] == 1 && x[2] == 1)
}

///|
test "a constant offset is visible, motion fully preserved" {
  let x = compare([0, 0, 0, 5, 6, 7], [0, -3, 4, 5, 3, 11], 1)
  assert_true(x[0] == 5 && x[1] == 0 && x[3] == 0)
}

///|
test "two endpoints rotating around their center are not a translation" {
  let x = compare([1, 0, 0, -1, 0, 0], [-1, 0, 0, 1, 0, 0], 2)
  assert_true(x[0] == 2 && x[3] == 2 && x[5] == 0)
}

///|
test "a new global translation on a later frame must not be hidden" {
  let x = compare([0, 0, 0, 4, 5, 6], [0, 0, 0, 7, 5, 6], 1)
  assert_true(x[3] == 3 && x[4] == 1)
}

///|
test "invalid data are not zero error" {
  assert_true(compare([], [], 1).length() == 0)
  assert_true(compare([1, 2, 3], [1, 2, 3], 0).length() == 0)
  assert_true(compare([1, 2, 3], [1, 2, 3], 2).length() == 0)
  assert_true(compare([1, 2, 3, 4], [1, 2, 3], 1).length() == 0)
  assert_true(compare([1.0e300, 2, 3], [1, 2, 3], 1).length() == 0)
}
