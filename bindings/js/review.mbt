// SPDX-License-Identifier: GPL-3.0-or-later

///|
#derive(@json.FromJson)
priv struct Settings {
  tolerance : Double
  min_frames : Int32?
  space : String?
  frame : Int32?
  point : Int32?
  translation : (Double, Double, Double)?
}

///|
fn error_json(message : String) -> String {
  let error : Json = { "error": Json(message) }
  error.stringify()
}

///|
fn options(text : String) -> Settings? {
  if text.length() > 4096 {
    return None
  }
  let json = @json.parse(text, reject_duplicate_keys=true) catch {
    _ => return None
  }
  guard json is Object(fields) else { return None }
  for key, value in fields {
    if value is Null {
      return None
    }
    match key {
      "tolerance"
      | "min_frames"
      | "space"
      | "frame"
      | "point"
      | "translation" => ()
      _ => return None
    }
  }
  let opts : Settings = @json.from_json(json) catch { _ => return None }
  Some(opts)
}

///|
/// JS entry point. Supply two Float64Arrays, point count and a JSON string
/// describing the reference and filter. Returns a JSON report or an error object.
#export_name("review")
pub fn review(
  before : FixedArray[Double],
  after : FixedArray[Double],
  points : Int32,
  settings : String,
) -> String {
  guard options(settings) is Some(opts) else {
    return error_json("Invalid review settings")
  }
  let space : @motion_delta.Space = match opts.space {
    None | Some("adjusted") => Adjusted
    Some("world") => World
    _ => return error_json("Expected world or adjusted space")
  }
  let frame = opts.frame.unwrap_or(0)
  let alignment : @motion_delta.Alignment = match opts.translation {
    Some((x, y, z)) => {
      if opts.frame is Some(_) || opts.point is Some(_) {
        return error_json("Choose either a reference or a translation")
      }
      Translation(x, y, z)
    }
    None =>
      match opts.point {
        None => Mean(frame~)
        Some(point) => Anchor(frame~, point~)
      }
  }
  let p = match @motion_delta.profile(before, after, points, alignment~) {
    Ok(p) => p
    Err(e) =>
      return error_json(
        match e {
          InvalidPointCount(_) => "Invalid point count"
          SizeMismatch(..) | IncompleteFrames =>
            "Expected matching complete frames"
          InvalidReferenceFrame(_) => "Reference frame outside clip"
          InvalidReferencePoint(_) => "Reference point outside clip"
          InvalidShift => "Invalid translation"
          InvalidDistance(..) => "Non-finite coordinate or distance overflow"
        },
      )
  }
  let runs = match
    p.intervals(
      tolerance=opts.tolerance,
      min_frames=opts.min_frames.unwrap_or(1),
      space~,
    ) {
    Ok(runs) => runs
    Err(InvalidTolerance) =>
      return error_json("Expected a finite nonnegative tolerance")
    Err(InvalidMinimumFrames) =>
      return error_json("Minimum duration must be positive")
  }
  let result : Json = {
    "summary": Json(p.summary),
    "frames": Json(p.frames),
    "points": Json(p.points),
    "intervals": Json(runs),
  }
  result.stringify()
}
