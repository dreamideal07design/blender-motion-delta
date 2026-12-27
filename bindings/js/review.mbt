// SPDX-License-Identifier: GPL-3.0-or-later

///|
#derive(@json.FromJson)
priv struct Settings {
  tolerance : Double
  min_frames : Int32?
  group_size : Int32?
  space : String?
  frame : Int32?
  estimator : String?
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
      | "group_size"
      | "space"
      | "frame"
      | "estimator"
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
      if opts.frame is Some(_) ||
        opts.point is Some(_) ||
        opts.estimator is Some(_) {
        return error_json("Choose either a reference or a translation")
      }
      Translation(x, y, z)
    }
    None =>
      match (opts.point, opts.estimator) {
        (None, None) | (None, Some("mean")) => Mean(frame~)
        (None, Some("median")) => Median(frame~)
        (Some(point), None) => Anchor(frame~, point~)
        _ => return error_json("Choose a point or a mean/median estimator")
      }
  }
  let measured : Result[
    (@motion_delta.Profile, ReadOnlyArray[@motion_delta.Group]),
    @motion_delta.MotionError,
  ] = match opts.group_size {
    None =>
      @motion_delta.profile(before, after, points, alignment~).map(fn(p) {
        (p, [])
      })
    Some(group_size) =>
      @motion_delta.grouped_profile(
        before,
        after,
        points,
        group_size~,
        alignment~,
      ).map(fn(g) { (g.full, g.groups) })
  }
  let (p, groups) = match measured {
    Ok(pair) => pair
    Err(e) =>
      return error_json(
        match e {
          InvalidPointCount(_) => "Invalid point count"
          InvalidGroupSize(_) => "Group size must divide the point count"
          SizeMismatch(..) | IncompleteFrames =>
            "Expected matching complete frames"
          InvalidReferenceFrame(_) => "Reference frame outside clip"
          InvalidReferencePoint(_) => "Reference point outside clip"
          InvalidShift => "Invalid translation"
          InvalidDistance(..) => "Non-finite coordinate or distance overflow"
        },
      )
  }
  match encode(p, groups, opts.tolerance, opts.min_frames.unwrap_or(1), space) {
    Ok(json) => json.stringify()
    Err(InvalidTolerance) =>
      error_json("Expected a finite nonnegative tolerance")
    Err(InvalidMinimumFrames) => error_json("Minimum duration must be positive")
  }
}

///|
// Keep per-group frame arrays on the MoonBit side. The UI needs just the
// summary and jump targets for each group, plus one global frame timeline.
fn encode(
  p : @motion_delta.Profile,
  groups : ReadOnlyArray[@motion_delta.Group],
  tolerance : Double,
  min_frames : Int32,
  space : @motion_delta.Space,
) -> Result[Json, @motion_delta.FilterError] {
  let reference : Json = match p.reference {
    None => Json::null()
    Some(fit) => {
      let count = match fit.within(tolerance~) {
        Ok(n) => n
        Err(e) => return Err(e)
      }
      {
        "frame": Json(fit.frame),
        "within": Json(count),
        "total": Json(fit.residuals.length()),
      }
    }
  }
  let reports : Array[Json] = []
  for group in groups {
    let intervals = match group.intervals(tolerance~, min_frames~, space~) {
      Ok(runs) => runs
      Err(e) => return Err(e)
    }
    reports.push({
      "first_point": Json(group.first_point),
      "last_point": Json(group.last_point),
      "stats": Json(group.stats),
      "intervals": Json(intervals),
    })
  }
  let runs = match p.intervals(tolerance~, min_frames~, space~) {
    Ok(runs) => runs
    Err(e) => return Err(e)
  }
  let result : Json = {
    "summary": Json(p.summary),
    "reference": reference,
    "frames": Json(p.frames),
    "points": Json(p.points),
    "intervals": Json(runs),
    "groups": Json(reports),
  }
  Ok(result)
}
