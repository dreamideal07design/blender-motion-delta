# Motion Delta

**Which point moved, when, and by how much?** This MoonBit library compares two 3D trajectories in the same coordinate system. It reports the original movement and the residual after subtracting one constant translation. You can keep a world-space check, look at individual points or group them into objects such as a bone with two endpoints.

[Blender extension and demonstration](https://github.com/dreamideal07design/blender-motion-delta) · [中文使用说明](https://github.com/dreamideal07design/blender-motion-delta/blob/main/docs/zh.md) · [Public API](pkg.generated.mbti)

## Run the examples with MoonBit alone

From the root of the source checkout or the extracted MoonBit library archive, run these commands with the MoonBit toolchain on PATH. The examples have no external package dependencies.

```sh
moon run examples/review --frozen
moon run examples/paths --frozen
```

[The first example](examples/review/main.mbt) compares two edits of the same eight-frame clip. Both have a world peak of 0.625 units. Edit A also changes one point twice. Frame and point indices start at zero.

```console
A  world=0.625  adjusted=0.125  runs=2
   frames 2..2  peak=0.125 at frame 2, point 1
   frames 5..6  peak=0.0625 at frame 5, point 1
B  world=0.625  adjusted=0  runs=0
```

[The second example](examples/paths/main.mbt) uses measured positions from frames 66–68 of the bundled Blender scene. Its two tables arrive in different orders. Pairing by frame and label and aligning on the Cyan head identifies the displaced Amber tail. The printed frame is the original scene frame.

```console
Amber tail  frame=67  offset=0.113985 BU
```

## Use the library in a separate project

For an offline installation, put the module directory containing this README in a fresh folder as `library/`. Create a sibling `client/` with the three files below. The [GitHub release](https://github.com/dreamideal07design/blender-motion-delta/releases/tag/v0.2.0) has a library-only archive named `motion_delta-moonbit-0.2.0.zip`. The local workspace resolves the dependency without contacting a registry.

**`client/moon.mod`**

```text
name = "local/client"
version = "0.1.0"

import {
  "dreamideal07design/motion_delta@0.2.0",
}
```

**`client/moon.pkg`**

```moonbit
import {
  "dreamideal07design/motion_delta",
}

pkgtype(kind: "executable")
```

**`client/main.mbt`**

```moonbit
fn main {
  let before : FixedArray[Double] = [0, 0, 0, 1, 0, 0]
  let after : FixedArray[Double] = [5, 0, 0, 6, 3, 4]
  guard @motion_delta.profile(before, after, 1) is Ok(p) else {
    abort("invalid samples")
  }
  guard p.intervals(tolerance=0.1) is Ok(runs) else {
    abort("invalid filter")
  }
  for run in runs {
    let peak = run.peak
    println("frame=\{peak.frame} point=\{peak.point} offset=\{peak.value}")
  }
}
```

Run these commands once from the folder containing `library/` and `client/`.

```sh
moon work init library client
moon run client --frozen
```

The output is `frame=1 point=0 offset=5`. The first displacement is (5, 0, 0). Subtracting it from the second leaves (0, 3, 4), a distance of 5. CI runs the files above against the unpacked library.

## Choose an input

- **Dense arrays.** Two `FixedArray[Double]` buffers contain XYZ for each point, then the next frame. Supply 1–4,096 points per frame, the same positive number of complete frames, the same point order, units and sampling times. Frame 0 means the first supplied sample, even for a slice.
- **Labeled rows.** `pair_samples` takes two tables of `Sample` records plus `labels`, `first_frame` and `last_frame`. Every (frame, label) must occur exactly once on both sides. Names are case-sensitive. Negative frame numbers are allowed. Typed errors identify invalid bounds, counts, labels, duplicates and nonfinite coordinates. `pair.locate(peak)` resolves a result to its original frame and name.

## Choose an analysis

| Entry point | What it returns |
| --- | --- |
| `analyze(a, b, points)` | Optional world and adjusted peaks and shift, with the original first-frame mean |
| `analyze_with(a, b, points, alignment)` | The same summary with a choice of reference and typed errors |
| `profile(a, b, points, alignment=...)` | Summary, per-frame and per-point peaks, RMS distances and reference residuals |
| `grouped_profile(a, b, points, group_size=2, alignment=...)` | A full profile and a timeline for each consecutive pair of points. Other exact divisors work too |
| `p.intervals(tolerance=0.001, min_frames=2, space=Adjusted)` | Inclusive intervals in a profile or an individual group, in time order |
| `recheck(a, b, again, points, group_size=2, tolerance=0.001)` | Compare two readings of the edit with one baseline. Get the first profile plus global and per-group repeatability diagnostics |

An interval continues while **at least one** point exceeds the threshold on every frame. Equality breaks the interval. The leading point may change. A minimum duration removes shorter runs without moving their boundaries or altering global peaks. `World` selects raw displacement and `Adjusted` selects the residual. A continuous change in one group may mask shorter changes in another. Use `groups[i].intervals(...)` for that group's own timeline.

Distances are Euclidean, in input units. RMS is the square root of the mean of squared 3D lengths across the selected samples. Exact ties keep the earliest frame, then the lowest point index. Invalid buffers, nonfinite inputs and squared-distance overflow produce errors. Zero is a valid measurement.

## Check repeatability

If a simulation or constrained rig gives slightly different samples on each pass, measure that variation before interpreting a small edit. Pass `a` as the baseline, `b` as the first capture of the edited motion and `again` as the second. Use identical frame and point ordering throughout.

- `primary` contains the first grouped profile. The second pass uses the same alignment rule and estimates its own `second_shift`.
- `overall.spread` measures the peak **raw** distance between the two current captures. It is independent of the baseline and the threshold.
- `overall.first_only` and `overall.second_only` count frames passing the interval filter on just one capture, after the duration rule. `first_mismatch` gives the first such index, or `None`. `groups[i]` reports the same measures for one group.
- Agreement on a set of frames can coexist with different distances. A repeated capture cannot establish the stability of the original baseline or diagnose the cause of a difference.

## Choose the translation carefully

All methods apply **one vector to the entire clip**. Rotation, scale, a varying translation and changes in timing remain visible if they move a sampled point.

| Alignment | When to use it |
| --- | --- |
| `Mean(frame=0)` | Default. Average the displacements on a frame where the points were expected to move together |
| `Median(frame=0)` | Take the median on each coordinate axis. This can resist a minority of changed points. An even split averages the middle two displacements per axis |
| `Anchor(frame=0, point=1)` | Use one trusted point on one frame. A later change in the anchor remains measurable |
| `Translation(0.625, 0, 0)` | Verify a known intended move. Use zero on all axes to remove nothing |

For a fitted shift, `p.reference` provides each residual on the reference frame. `fit.within(tolerance=...)` counts points at or below that tolerance, including the anchor. A median can fit no point. Even perfect agreement cannot verify the direction you intended. Fixed translations have no fitted reference.

The basic scan is linear in frames × points. The median additionally sorts three lists of point displacements. Profiles require space proportional to frames plus points. Grouped profiles also store one statistic per group per frame. The low-level `compare` function still returns world value/frame/point, adjusted value/frame/point and shift X/Y/Z as nine doubles, or an empty array for invalid input.

## Verify

Run `moon test --target wasm-gc --frozen`, `moon test --target js --frozen` or `moon test --target wasm --frozen`. The [full repository](https://github.com/dreamideal07design/blender-motion-delta/blob/main/docs/develop.md) adds the Node bridge, independent motion path checks and Blender installation tests.

[GPL-3.0-or-later](LICENSE). AI tools assisted with development, tests and documentation.
