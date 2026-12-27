// SPDX-License-Identifier: GPL-3.0-or-later

///|
// Two tracked points, eight samples. Both edits move the original right by
// 0.625 units. A also changes point 1 twice. Its world peak still looks like B.
fn main {
  let before = FixedArray::makei(8 * 2 * 3, fn(i) {
    match i % 3 {
      0 => (i / 6).to_double()
      1 => (i / 3 % 2).to_double()
      _ => 0.0
    }
  })
  let after = FixedArray::makei(before.length(), fn(i) {
    if i % 3 == 0 {
      before[i] + 0.625
    } else {
      before[i]
    }
  })
  let tolerance = 0.001
  for edit in ["A", "B"] {
    for frame in 0..<8 {
      let x = 3 * (frame * 2 + 1)
      let extra = match (edit, frame) {
        ("A", 2) => -0.125
        ("A", 5 | 6) => -0.0625
        _ => 0.0
      }
      after[x] = before[x] + 0.625 + extra
    }
    guard @motion_delta.profile(before, after, 2) is Ok(report) else {
      abort("invalid samples")
    }
    guard report.intervals(tolerance~) is Ok(runs) else {
      abort("invalid tolerance")
    }
    let peak = report.summary
    println(
      "\{edit}  world=\{peak.world.value}  adjusted=\{peak.adjusted.value}  runs=\{runs.length()}",
    )
    for run in runs {
      let p = run.peak
      println(
        "   frames \{run.first}..\{run.last}  peak=\{p.value} at frame \{p.frame}, point \{p.point}",
      )
    }
  }
}
