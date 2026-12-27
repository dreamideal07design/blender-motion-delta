// SPDX-License-Identifier: GPL-3.0-or-later

///|
fn row(frame : Int32, name : String, x : Double) -> @motion_delta.Sample {
  { frame, name, position: (x, 0.0, 0.0), }
}

///|
test "a frame-major export and a reverse point-major export describe the same animation" {
  let a = [
    row(-1, "Left", 0),
    row(-1, "右", 1),
    row(0, "Left", 2),
    row(0, "右", 3),
  ]
  let b = [
    row(0, "右", 7),
    row(-1, "右", 5),
    row(0, "Left", 9),
    row(-1, "Left", 4),
  ]
  let labels = ["右", "Left"]
  guard @motion_delta.pair_samples(a, b, labels~, first_frame=-1, last_frame=0)
    is Ok(pair) else {
    abort("pair")
  }
  labels[0] = "Changed"
  b[2] = row(0, "Left", 33)
  assert_true(
    pair.labels[0] == "右" && pair.before[0] == 1 && pair.after[9] == 9,
  )
  guard pair.profile() is Ok(p) else { abort("profile") }
  assert_true(p.summary.shift == (4.0, 0.0, 0.0))
  assert_true(p.summary.adjusted.value == 3.0)
  assert_true(pair.locate(p.summary.adjusted) == Some((0, "Left")))
  guard pair.profile(alignment=Translation(0, 0, 0)) is Ok(raw) else {
    abort("raw")
  }
  assert_true(raw.summary.adjusted.value == 7)
}

///|
test "the declared grid catches missing, duplicate, unknown and extra observations" {
  let a = [row(0, "P", 0), row(1, "P", 1)]
  let short = [row(0, "P", 0)]
  let labels = ["P"]
  assert_true(
    @motion_delta.pair_samples(
      short,
      short,
      labels~,
      first_frame=0,
      last_frame=1,
    )
    is Err(WrongRowCount(Before, expected=2, actual=1)),
  )
  assert_true(
    @motion_delta.pair_samples(a, short, labels~, first_frame=0, last_frame=1)
    is Err(WrongRowCount(After, expected=2, actual=1)),
  )
  let duplicate = [a[0], a[0]]
  assert_true(
    @motion_delta.pair_samples(
      a,
      duplicate,
      labels~,
      first_frame=0,
      last_frame=1,
    )
    is Err(DuplicateSample(After, frame=0, name="P")),
  )
  let unknown = [a[0], row(1, "p", 1)]
  assert_true(
    @motion_delta.pair_samples(unknown, a, labels~, first_frame=0, last_frame=1)
    is Err(UnknownLabel(Before, row=1, name="p")),
  )
  let outside = [row(2, "P", 0), a[1]]
  assert_true(
    @motion_delta.pair_samples(a, outside, labels~, first_frame=0, last_frame=1)
    is Err(OutsideRange(After, row=0, frame=2)),
  )
  for bad in [@double.not_a_number, @double.infinity, @double.neg_infinity] {
    let invalid = [a[0], row(1, "P", bad)]
    assert_true(
      @motion_delta.pair_samples(
        invalid,
        a,
        labels~,
        first_frame=0,
        last_frame=1,
      )
      is Err(InvalidCoordinate(Before, row=1)),
    )
  }
}

///|
test "reject ambiguous labels and oversized or reversed spans before allocating a grid" {
  assert_true(
    @motion_delta.pair_samples([], [], labels=[], first_frame=0, last_frame=0)
    is Err(InvalidLabelCount(0)),
  )
  assert_true(
    @motion_delta.pair_samples(
      [],
      [],
      labels=["x", ""],
      first_frame=0,
      last_frame=0,
    )
    is Err(EmptyLabel(1)),
  )
  assert_true(
    @motion_delta.pair_samples(
      [],
      [],
      labels=["x", "x"],
      first_frame=0,
      last_frame=0,
    )
    is Err(RepeatedLabel("x")),
  )
  assert_true(
    @motion_delta.pair_samples(
      [],
      [],
      labels=["x"],
      first_frame=1,
      last_frame=0,
    )
    is Err(InvalidRange),
  )
  assert_true(
    @motion_delta.pair_samples(
      [],
      [],
      labels=["x"],
      first_frame=-2147483648,
      last_frame=2147483647,
    )
    is Err(TooManySamples),
  )
  let a = [row(2147483647, "P", 1)]
  guard @motion_delta.pair_samples(
      a,
      a,
      labels=["P"],
      first_frame=2147483647,
      last_frame=2147483647,
    )
    is Ok(pair) else {
    abort("single frame")
  }
  guard pair.profile() is Ok(p) else { abort("profile") }
  assert_true(pair.locate(p.summary.world) == Some((2147483647, "P")))
  guard @motion_delta.analyze([0, 0, 0, 0, 0, 0], [0, 0, 0, 1, 0, 0], 1)
    is Some(other) else {
    abort("other")
  }
  assert_true(pair.locate(other.world) is None)
  guard @motion_delta.analyze([0, 0, 0, 0, 0, 0], [0, 0, 0, 1, 0, 0], 2)
    is Some(more) else {
    abort("more")
  }
  assert_true(pair.locate(more.world) is None)
}
