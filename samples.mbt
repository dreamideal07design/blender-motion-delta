// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// One labeled 3D observation. The frame number may be negative.
/// Labels are exact strings. Match case, whitespace and Unicode spelling.
pub(all) struct Sample {
  frame : Int32
  name : String
  position : (Double, Double, Double)
}

///|
#derive(Eq)
pub(all) enum Side {
  Before
  After
}

///|
/// Missing observations are never filled with a zero or a neighboring frame.
#derive(Eq)
pub(all) enum PairingError {
  InvalidLabelCount(Int32)
  EmptyLabel(Int32)
  RepeatedLabel(String)
  InvalidRange
  TooManySamples
  WrongRowCount(Side, expected~ : Int32, actual~ : Int32)
  OutsideRange(Side, row~ : Int32, frame~ : Int32)
  UnknownLabel(Side, row~ : Int32, name~ : String)
  DuplicateSample(Side, frame~ : Int32, name~ : String)
  InvalidCoordinate(Side, row~ : Int32)
}

///|
/// Two dense snapshots in the caller's requested label order. Buffers
/// are newly allocated, so changing a source row cannot alter the pair.
pub struct Paired {
  first_frame : Int32
  last_frame : Int32
  labels : ReadOnlyArray[String]
  before : FixedArray[Double]
  after : FixedArray[Double]
}

///|
/// Map zero-based peak indices back to the original frame and label.
/// Bounds are checked. The caller supplies a peak for this pair.
pub fn Paired::locate(self : Paired, peak : Peak) -> (Int32, String)? {
  if peak.frame < 0 ||
    peak.frame > self.last_frame - self.first_frame ||
    peak.point < 0 ||
    peak.point >= self.labels.length() {
    return None
  }
  Some((self.first_frame + peak.frame, self.labels[peak.point]))
}

///|
/// Compare the pair. Alignment indices are relative to first_frame
/// and to the declared label order, just like the dense API.
pub fn Paired::profile(
  self : Paired,
  alignment~ : Alignment = Mean(frame=0),
) -> Result[Profile, MotionError] {
  profile(self.before, self.after, self.labels.length(), alignment~)
}

///|
/// Match two tables by (frame, label) in expected linear time. Declare the
/// inclusive bounds and label order to detect missing data in both tables,
/// including when both lost exactly the same rows. Input order is irrelevant.
/// The range cannot drive a large allocation without matching row counts.
pub fn pair_samples(
  before : ArrayView[Sample],
  after : ArrayView[Sample],
  labels~ : ArrayView[String],
  first_frame~ : Int32,
  last_frame~ : Int32,
) -> Result[Paired, PairingError] {
  let n = labels.length()
  if n < 1 || n > 4096 {
    return Err(InvalidLabelCount(n))
  }
  let index : Map[String, Int32] = Map([])
  for i, label in labels {
    if label.is_empty() {
      return Err(EmptyLabel(i))
    }
    if index.contains(label) {
      return Err(RepeatedLabel(label))
    }
    index[label] = i
  }
  if first_frame > last_frame {
    return Err(InvalidRange)
  }
  let samples = (last_frame.to_int64() - first_frame.to_int64() + 1L) *
    n.to_int64()
  if samples > 2147483647L / 3L {
    return Err(TooManySamples)
  }
  let expected = samples.to_int()
  if before.length() != expected {
    return Err(WrongRowCount(Before, expected~, actual=before.length()))
  }
  if after.length() != expected {
    return Err(WrongRowCount(After, expected~, actual=after.length()))
  }
  fn pack(
    rows : ArrayView[Sample],
    side : Side,
  ) -> Result[FixedArray[Double], PairingError] {
    let seen = FixedArray::make(expected, false)
    let buffer = FixedArray::make(3 * expected, 0.0)
    for row, sample in rows {
      let { frame, name, position: (x, y, z), } = sample
      if frame < first_frame || frame > last_frame {
        return Err(OutsideRange(side, row~, frame~))
      }
      guard index.get(name) is Some(point) else {
        return Err(UnknownLabel(side, row~, name~))
      }
      let key = (frame - first_frame) * n + point
      if seen[key] {
        return Err(DuplicateSample(side, frame~, name~))
      }
      if !x.is_finite() || !y.is_finite() || !z.is_finite() {
        return Err(InvalidCoordinate(side, row~))
      }
      seen[key] = true
      let j = 3 * key
      buffer[j] = x
      buffer[j + 1] = y
      buffer[j + 2] = z
    }
    // Exact length, in-range unique keys imply complete coverage.
    Ok(buffer)
  }
  let a = match pack(before, Before) {
    Ok(values) => values
    Err(e) => return Err(e)
  }
  let b = match pack(after, After) {
    Ok(values) => values
    Err(e) => return Err(e)
  }
  Ok({
    first_frame,
    last_frame,
    labels: ReadOnlyArray::from_array(labels),
    before: a,
    after: b,
  })
}
