# Build and verify Motion Delta

[Blender walkthrough](../.github/README.md) · [中文](zh.md) · [MoonBit library](../README.md) · [Release history](../CHANGELOG.md)

## What runs where

| Component | Responsibility |
| --- | --- |
| [MoonBit](../pkg.generated.mbti) | Match labeled rows, choose one translation, measure 3D displacements, calculate peaks and RMS, and find intervals globally or by group |
| [MoonBit JS binding](../bindings/js/review.mbt) | Validate review settings and serialize the typed results |
| [Node runner](../addon/runner.mjs) | Carry one JSON request and response over local standard streams |
| [Blender adapter](../addon/__init__.py) | Sample evaluated endpoints, track session settings and display scene-frame jump targets |
| [Build and checks](../tools/check.py) | Compile, package, run an independent client and test installation in a disposable configuration |

The MoonBit library runs on its own. To build the Blender extension use a full source checkout, Python 3.11 or newer, and `moon` on PATH. Tests also need Node.js 24. CI uses Python 3.13 and `moonc v1.0.0-rc3+59b6157b9`. For a custom toolchain, set `MOON_TOOLCHAIN_ROOT` to the folder containing `bin` and `lib/core`. The [workflow](../.github/workflows/ci.yml) shows the exact version pin.

## Build and check

Run these commands from the repository root.

```sh
python tools/build.py
python tools/check.py
python tools/check.py --blender "/path/to/blender"
```

The build compiles the JS binding in release mode, copies the result to `addon/delta.mjs` and writes `dist/motion_delta-0.2.0.zip`. Leave the ZIP compressed for installation. No Python dependencies or npm packages are required.

The second command checks formatting, generated interfaces, compilation and tests for `wasm-gc`, `js` and `wasm`. It runs both examples from a newly packaged archive, compiles an independent consumer from the README and tests the public API from another package. It also checks the Node protocol, frame offsets, invalid responses and large inputs, then rebuilds the bundled JS from the source inside the extension ZIP.

The third command includes all of the above. It validates and installs the ZIP into temporary Blender directories. Background Blender runs offline with factory settings and automatic script execution disabled. One process independently bakes motion paths. Another tests the installed extension on the same scene, including NLA switches, a changed reference, preview offsets, stale buttons, multiple intervals, long lists and failed scans. Panel draw calls are checked with a recording layout. This covers the text and operator choices. A human should still check graphical layout and discoverability in the viewport.

For the MoonBit library alone, run `moon test --frozen` and `moon package --frozen`. The latter writes a local archive. Its allowlist excludes the Blender adapter, rig, media and build scripts. To inspect MoonBit line coverage use `moon coverage clean`, `moon test --enable-coverage --frozen` and `moon coverage report -f full_summary`. Executable examples are exercised separately by `tools/check.py`.

### Verify the release downloads

Use a checkout of the same tag. The commands below use the files inside the **trusted ZIPs**. The extension tests need Python and Node.js, without a MoonBit compiler or an existing build. The library test needs Python and MoonBit. Add `--blender "/path/to/blender"` to the extension command for an isolated install and motion path check.

```sh
python tools/check.py --extension-zip motion_delta-0.2.0.zip
python tools/check.py --library-zip motion_delta-moonbit-0.2.0.zip
```

On push and pull requests Linux and Windows compile the three targets. Linux also downloads Blender from a [listed mirror](https://projects.blender.org/infrastructure/mirror/wiki), verifies the pinned SHA-256 and tests the extension. A failed hash check stops installation. An Intel Mac job then runs the Node and Python transport tests on that same Linux-built ZIP. It checks the packaged runtime, without running Blender or compiling MoonBit on the Mac.

For an additional native Apple Silicon compiler check, select **Actions → Test and package → Run workflow**. This adds the macOS arm64 build to the matrix. The [macOS toolchain](https://www.moonbitlang.com/download) needs Apple Silicon. Hosted arm64 jobs can [expire while queued](https://github.com/actions/runner-images/issues/15291). A canceled run gives no test result.

## Local JSON protocol

After `python tools/build.py --core-only`, save this small example as `input.json`. Run `node addon/runner.mjs < input.json` from a POSIX shell or `Get-Content -Raw input.json | node addon/runner.mjs` in PowerShell.

```json
{
  "points": 2,
  "a": [0,0,0, 1,0,0, 0,0,0, 1,0,0],
  "b": [2,0,0, 3,0,0, 2,0,0, 3,3,4],
  "review": {"tolerance": 0.001, "group_size": 2, "point": 0}
}
```

The adjustment is (2, 0, 0). The adjusted peak is 5 at zero-based frame 1, point 1. There is one matching interval from 1 through 1.

- `a` and `b` are flattened frame-major XYZ arrays. `points` counts points per frame, not components or bones. See [input requirements](../README.md#choose-an-input).
- Omit `review` to receive the original nine-number array. Include it to receive `summary`, `reference`, `frames`, `points`, `groups` and `intervals`. Every interval includes `first`, `last` and `peak`. Each peak includes `value`, `frame` and `point`.
- `review.tolerance` is required and nonnegative. Optional `min_frames` defaults to 1, `space` to `"adjusted"`. Use `"world"` for raw motion.
- For a fitted shift the optional reference `frame` defaults to 0. Choose `estimator` (`"mean"` or `"median"`) or a zero-based `point`. For a known shift specify only `translation` as an XYZ array in place of the fitting options. `reference` is null for this mode.
- Optional `group_size` must be a positive divisor of `points`. Group reports include inclusive point bounds, statistics and intervals. The full group timelines remain available through the MoonBit API.
- Include `repeat` alongside `b` for a second capture of the edited motion, with the same layout. It requires `review`. The report adds `second_shift` and a `repeat` object. The latter contains the raw inter-pass `spread` peak, `first_only` and `second_only` frame counts after filtering, and a zero-based `first_mismatch` or null. Each requested group has its own `repeat` object. Without a second capture these diagnostics are null.
- Each invocation consumes one trusted local request. Invalid input returns a nonzero exit and a diagnostic on stderr. No network service is started.

To try a disagreement, keep the example above and add the top-level field `"repeat": [2,0,0, 3,0,0, 2,0,0, 3,0,0]`. The first result still includes frame 1. The replay reports `first_only = 1`, `second_only = 0`, `first_mismatch = 1` and a raw inter-pass peak of 5. Both passes fit the same shift here.

## Reproduce the independent measurement

Use a new CSV filename. The script refuses to overwrite an existing file. This command needs Blender 5.2 and the full checkout, with no extension or Node process required.

```sh
blender --background --factory-startup --disable-autoexec --offline-mode \
  examples/Probe.blend --python-exit-code 1 --python examples/probe_paths.py -- paths.csv
```

[The script](../examples/probe_paths.py) uses Blender's native head and tail motion paths for three states. It compares against the known +0.625 BU X shift independently of the add-on's estimate. The CSV contains 1,152 records plus a header. The [standalone paths example](../examples/paths/main.mbt) includes the planar Cyan head and Amber tail from frames 66–68 in Base and A.

| Edit | Independent reference | Extension with first-frame mean |
| --- | --- | --- |
| A | 0.11398456 BU at Amber tail, frame 67 | 0.11398462 BU at the same point and frame |
| B | Below 0.000001 BU | Below 0.000001 BU |

Small differences reflect floating-point precision. The automated check compares all 96 frame summaries, four endpoint summaries, two bone summaries and the global peaks on each edit, in both spaces, within 0.000001 BU. The explanatory GIFs show the XY projection of this planar sample with an 8× close-up at the peak.

## Sources and licenses

The adapter, runner, MoonBit library, synthetic rig, documentation and figures are distributed under [GPL-3.0-or-later](../LICENSE). No client files or third-party animation clips were used in the example. AI tools assisted in development.

The generated JS contains code from [MoonBit core](https://github.com/moonbitlang/core). The extension ZIP includes the core license and notice from the toolchain. Run `python sources/tools/build.py --core-only` inside an extracted extension to recreate `sources/addon/delta.mjs`. The checker compares it to the bundled module. [Blender](https://www.blender.org/) and [Node.js](https://nodejs.org/) are external dependencies. The [Blender 5.2.3 checksum list](https://download.blender.org/release/Blender5.2/blender-5.2.3.sha256) is the source of the Linux archive hash used in CI.
