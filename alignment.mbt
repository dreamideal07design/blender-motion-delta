// SPDX-License-Identifier: GPL-3.0-or-later

///|
/// One translation for the whole clip. Indices are relative to the supplied
/// buffers, including when the caller passes a slice of a longer animation.
#derive(Eq)
pub(all) enum Alignment {
  /// Average all point displacements on one reference frame.
  Mean(frame~ : Int32)
  /// Coordinate-wise median of displacements on a single frame.
  Median(frame~ : Int32)
  /// Trust the displacement of a single point on one reference frame.
  Anchor(frame~ : Int32, point~ : Int32)
  /// The intended translation is known. Use (0, 0, 0) for world-space checks.
  Translation(Double, Double, Double)
}

///|
/// Invalid data is never reported as zero motion. Frames and points are zero-based.
#derive(Eq)
pub(all) enum MotionError {
  InvalidPointCount(Int32)
  /// A group must contain a positive number of points and tile the frame.
  InvalidGroupSize(Int32)
  SizeMismatch(before~ : Int32, after~ : Int32)
  /// At least one frame is required, with three coordinates per point.
  IncompleteFrames
  InvalidReferenceFrame(Int32)
  InvalidReferencePoint(Int32)
  /// The supplied or estimated translation is non-finite.
  InvalidShift
  /// A displacement is non-finite or a squared distance overflowed.
  InvalidDistance(frame~ : Int32, point~ : Int32)
}

///|
priv struct Pair {
  before : FixedArray[Double]
  after : FixedArray[Double]
  points : Int32
  frames : Int32
  reference : Int32?
  shift : (Double, Double, Double)
}

///|
fn reference_mean(
  a : FixedArray[Double],
  b : FixedArray[Double],
  start : Int32,
  points : Int32,
) -> (Double, Double, Double) {
  // Dividing after each point can leave a nonzero reference when the
  // offsets cancel exactly. Accumulate with Neumaier compensation and
  // divide once. A uniform shift needs no arithmetic beyond subtraction.
  fn component(axis : Int32) -> Double {
    let first = b[start + axis] - a[start + axis]
    let mut uniform = true
    let mut sum = first
    let mut correction = 0.0
    for p in 1..<points {
      let j = start + 3 * p + axis
      let v = b[j] - a[j]
      if v != first {
        uniform = false
      }
      let next = sum + v
      let lost = if sum.abs() >= v.abs() {
        sum - next + v
      } else {
        v - next + sum
      }
      correction += lost
      sum = next
    }
    if uniform {
      first
    } else {
      (sum + correction) / points.to_double()
    }
  }
  (component(0), component(1), component(2))
}

///|
fn prepare(
  a : FixedArray[Double],
  b : FixedArray[Double],
  points : Int32,
  alignment : Alignment,
) -> Result[Pair, MotionError] {
  if points < 1 || points > 4096 {
    return Err(InvalidPointCount(points))
  }
  if a.length() != b.length() {
    return Err(SizeMismatch(before=a.length(), after=b.length()))
  }
  let stride = 3 * points
  if a.length() == 0 || a.length() % stride != 0 {
    return Err(IncompleteFrames)
  }
  let frames = a.length() / stride
  let reference = match alignment {
    Mean(frame~) | Median(frame~) | Anchor(frame~, ..) => {
      if frame < 0 || frame >= frames {
        return Err(InvalidReferenceFrame(frame))
      }
      Some(frame)
    }
    Translation(_, _, _) => None
  }
  let (dx, dy, dz) = match alignment {
    Mean(frame~) => reference_mean(a, b, frame * stride, points)
    Median(frame~) =>
      match reference_median(a, b, frame * stride, points) {
        Some(xyz) => xyz
        None => return Err(InvalidShift)
      }
    Anchor(frame~, point~) => {
      if point < 0 || point >= points {
        return Err(InvalidReferencePoint(point))
      }
      let j = frame * stride + point * 3
      (b[j] - a[j], b[j + 1] - a[j + 1], b[j + 2] - a[j + 2])
    }
    Translation(x, y, z) => (x, y, z)
  }
  if !dx.is_finite() || !dy.is_finite() || !dz.is_finite() {
    return Err(InvalidShift)
  }
  Ok({ before: a, after: b, points, frames, reference, shift: (dx, dy, dz), })
}
