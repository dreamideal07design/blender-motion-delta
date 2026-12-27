// SPDX-License-Identifier: GPL-3.0-or-later

///|
test "flat exports stay compatible and JSON reports use the same peaks" {
  let a : FixedArray[Double] = [0, 0, 0, 0, 0, 0]
  let b : FixedArray[Double] = [2, 0, 0, 2, 3, 4]
  let legacy = @js.compare(a, b, 1)
  assert_true(legacy.length() == 9 && legacy[3] == 5 && legacy[4] == 1)
  let text = @js.review(a, b, 1, "{\"tolerance\":0.01}")
  let report = @json.parse(text)
  assert_true(
    report
    is {
      "summary": {
        "shift": [2, 0, 0],
        "adjusted": { "frame": 1, "point": 0, "value": 5, .. },
        ..
      },
      "intervals": [{ "first": 1, "last": 1, .. }],
      "frames": [_, { "adjusted_rms": 5, .. }],
      "points": [{ "world": { "frame": 1, .. }, .. }],
      ..
    },
  )
}

///|
test "explicit shifts, reference points and mean frames use one indexing scheme" {
  let a : FixedArray[Double] = [0, 0, 0, 0, 0, 0]
  let b : FixedArray[Double] = [5, 0, 0, 1, 0, 0]
  let opts = [
    "{\"tolerance\":0,\"frame\":1}", "{\"tolerance\":0,\"point\":0,\"frame\":1}",
    "{\"tolerance\":0,\"translation\":[1,0,0]}",
  ]
  for s in opts {
    assert_true(
      @json.parse(@js.review(a, b, 1, s))
      is {
        "summary": { "shift": [1, 0, 0], .. },
        "intervals": [{ "first": 0, "last": 0, .. }],
        ..
      },
    )
  }
  let world = @js.review(
    a, b, 1, "{\"tolerance\":0,\"space\":\"world\",\"min_frames\":2}",
  )
  assert_true(
    @json.parse(world) is { "intervals": [{ "first": 0, "last": 1, .. }], .. },
  )
}

///|
test "the report fails closed on malformed configuration" {
  let a : FixedArray[Double] = [1, 0, 0]
  for
    text in [
      "{", "[]", "{}", "{\"tolerance\":1,\"space\":\"position\"}", "{\"tolerance\":1,\"tolerance\":0}",
      "{\"tolerance\":1,\"space\":null}", "{\"tolerance\":true}", "{\"tolerance\":-1}",
      "{\"tolerance\":0,\"min_frames\":0}", "{\"tolerance\":1,\"point\":1}", "{\"tolerance\":1,\"frame\":-1}",
      "{\"tolerance\":0,\"min_frame\":1}", "{\"tolerance\":0,\"point\":0.5}", "{\"tolerance\":0,\"frame\":4294967296}",
      "{\"tolerance\":0,\"frame\":0,\"translation\":[0,0,0]}", "{\"tolerance\":0,\"translation\":[1,0]}",
      "{\"tolerance\":0,\"translation\":[1,0,0,0]}", "{\"tolerance\":0,\"group_size\":2}",
      "{\"tolerance\":-1,\"group_size\":1}", "{\"tolerance\":0,\"estimator\":\"other\"}",
      "{\"tolerance\":0,\"group_size\":1,\"min_frames\":0}", "{\"tolerance\":0,\"estimator\":\"mean\",\"point\":0}",
    ] {
    let r = @js.review(a, a, 1, text)
    assert_true(@json.parse(r) is { "error": _, .. }, msg=text)
  }
}

///|
test "the report describes data errors without returning partial values" {
  let a : FixedArray[Double] = [1, 0, 0]
  let conf = "{\"tolerance\":0}"
  for
    r in [
      @js.review(a, a, 0, conf),
      @js.review(a, [], 1, conf),
      @js.review([], [], 1, conf),
      @js.review(a, [1.0e300, 0, 0], 1, conf),
      @js.review([-1.0e308, 0, 0], [1.0e308, 0, 0], 1, conf),
      @js.review(a, a, 1, "{\"tolerance\":0,\"translation\":[1e309,0,0]}"),
      @js.review(a, a, 1, " ".repeat(4097)),
    ] {
    assert_true(@json.parse(r) is { "error": _, .. })
  }
}

///|
test "group results cross the bridge without shipping another copy of every frame" {
  let a = FixedArray::make(12, 0.0)
  let b : FixedArray[Double] = [0, 0, 0, 0, 0, 0, 2, 0, 0, 2, 3, 4]
  let r = @js.review(a, b, 4, "{\"group_size\":2,\"tolerance\":0,\"point\":0}")
  assert_true(
    @json.parse(r)
    is {
      "groups": [
        { "first_point": 0, "last_point": 1, "intervals": [], .. },
        {
          "first_point": 2,
          "last_point": 3,
          "stats": { "adjusted": { "point": 3, .. }, .. },
          "intervals": [
            { "first": 0, "last": 0, "peak": { "point": 3, .. }, .. },
          ],
          ..
        },
      ],
      ..
    },
  )
}

///|
test "the bridge reports reference agreement instead of fitting a silent fallback" {
  let a = FixedArray::make(9, 0.0)
  let b : FixedArray[Double] = [-2, 0, 0, 5, 0, 0, 5, 0, 0]
  let median = @js.review(a, b, 3, "{\"tolerance\":0,\"estimator\":\"median\"}")
  assert_true(
    @json.parse(median)
    is {
      "reference": { "frame": 0, "within": 2, "total": 3, .. },
      "summary": { "shift": [5, 0, 0], .. },
      ..
    },
  )
  let mean = @js.review(a, b, 3, "{\"tolerance\":0,\"estimator\":\"mean\"}")
  assert_true(@json.parse(mean) is { "reference": { "within": 0, .. }, .. })
  let fixed = @js.review(a, b, 3, "{\"tolerance\":0,\"translation\":[5,0,0]}")
  assert_true(@json.parse(fixed) is { "reference": Null, .. })
}

///|
test "optional replay reports both retained differences without replacing the first pass" {
  let a = FixedArray::make(9, 0.0)
  let b : FixedArray[Double] = [0, 0, 0, 0, 1, 0, 0, 0, 0]
  let c : FixedArray[Double] = [0, 0, 0, 0, 0, 0, 0, 2, 0]
  let opts = "{\"tolerance\":0}"
  assert_true(
    @json.parse(@js.review(a, b, 1, opts))
    is { "repeat": Null, "second_shift": Null, .. },
  )
  assert_true(
    @json.parse(@js.recheck(a, b, c, 1, opts))
    is {
      "repeat": {
        "first_only": 1,
        "second_only": 1,
        "first_mismatch": 1,
        "spread": { "frame": 2, "point": 0, "value": 2, .. },
        ..
      },
      "second_shift": [0, 0, 0],
      "intervals": [{ "first": 1, "last": 1, .. }],
      "groups": [],
      ..
    },
  )
  for
    r in [
      @js.recheck(a, b, [], 1, opts),
      @js.recheck(a, b, c, 1, "{\"tolerance\":-1}"),
      @js.recheck(a, b, c, 1, "{\"tolerance\":0,\"min_frames\":0}"),
    ] {
    assert_true(@json.parse(r) is { "error": _, .. })
  }
}
