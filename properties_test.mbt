// SPDX-License-Identifier: GPL-3.0-or-later

///|
// Use integer multiples of 3-4-5 triangles. The oracle knows the residual
// lengths from the injected amplitudes and does not compute any XYZ distances.
test "seeded clips agree with an independent endpoint and interval oracle" {
  let rng = @random.Rand::pcg(17UL, 73UL)
  for trial in 0..<160 {
    let points = 1 + rng.int(limit=10)
    let frames = 1 + rng.int(limit=23)
    let amount = FixedArray::makei(points * frames, fn(_) { rng.int(limit=7) })
    let before = FixedArray::makei(3 * amount.length(), fn(_) {
      (rng.int(limit=8001) - 4000).to_double() / 8.0
    })
    let after = FixedArray::makei(before.length(), fn(i) {
      let k = amount[i / 3].to_double()
      let offset = match i % 3 {
        0 => 9.0
        1 => -4.0 + 3.0 * k
        _ => 1.0 - 4.0 * k
      }
      before[i] + offset
    })
    guard @motion_delta.profile(
        before,
        after,
        points,
        alignment=Translation(9, -4, 1),
      )
      is Ok(r) else {
      abort("valid clip")
    }
    let frame_max = FixedArray::make(frames, -1)
    for f in 0..<frames {
      let mut best = 0
      for p in 0..<points {
        if amount[f * points + p] > amount[f * points + best] {
          best = p
        }
      }
      frame_max[f] = amount[f * points + best]
      let row = r.frames[f].adjusted
      assert_true(row.value == (5 * frame_max[f]).to_double())
      assert_true(row.point == best && row.frame == f)
    }
    for p in 0..<points {
      let mut sum = 0
      let mut best = 0
      for f in 0..<frames {
        let k = amount[f * points + p]
        sum += k * k
        if k > amount[best * points + p] {
          best = f
        }
      }
      let col = r.points[p]
      assert_true(col.adjusted.frame == best && col.adjusted.point == p)
      let expected = 5.0 * (sum.to_double() / frames.to_double()).sqrt()
      assert_true((col.adjusted_rms - expected).abs() < 1.0e-12)
    }
    // Independent membership check. Expand from each eligible frame in both
    // directions rather than repeating the library's one-pass run collector.
    let cutoff = trial % 7
    let min_frames = 1 + rng.int(limit=5)
    guard r.intervals(tolerance=(5 * cutoff).to_double(), min_frames~)
      is Ok(spans) else {
      abort("valid filter")
    }
    for f in 0..<frames {
      let mut count = 0
      for run in spans {
        if run.first <= f && f <= run.last {
          count += 1
          assert_true(run.first == 0 || frame_max[run.first - 1] <= cutoff)
          assert_true(
            run.last == frames - 1 || frame_max[run.last + 1] <= cutoff,
          )
          assert_true(run.peak.frame >= run.first && run.peak.frame <= run.last)
          assert_true(r.frames[run.peak.frame].adjusted == run.peak)
          assert_true(run.peak.value >= r.frames[f].adjusted.value)
          if f < run.peak.frame {
            assert_true(run.peak.value > r.frames[f].adjusted.value)
          }
        }
      }
      if frame_max[f] <= cutoff {
        assert_true(count == 0)
      } else {
        let mut left = f
        let mut right = f
        while left > 0 && frame_max[left - 1] > cutoff {
          left -= 1
        }
        while right + 1 < frames && frame_max[right + 1] > cutoff {
          right += 1
        }
        assert_true(
          count == (if right - left + 1 >= min_frames { 1 } else { 0 }),
        )
      }
    }
  }
}

///|
test "swapping snapshots negates the shift without reordering any peaks" {
  let rng = @random.Rand::pcg(40UL, 123UL)
  for n in 1..<=64 {
    let xyz = fn(_) { (rng.int(limit=201) - 100).to_double() }
    let a = FixedArray::makei(n * 6, xyz)
    let b = FixedArray::makei(n * 6, xyz)
    guard @motion_delta.profile(a, b, 2) is Ok(fwd) else { abort("forward") }
    guard @motion_delta.profile(b, a, 2) is Ok(rev) else { abort("reverse") }
    assert_true(fwd.frames == rev.frames && fwd.points == rev.points)
    let (x, y, z) = fwd.summary.shift
    assert_true(rev.summary.shift == (-x, -y, -z))
    assert_true(fwd.summary.world == rev.summary.world)
    assert_true(fwd.summary.adjusted == rev.summary.adjusted)
  }
}
