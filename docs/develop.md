# Build and verify Motion Delta

[Blender walkthrough](../.github/README.md) · [中文操作](zh.md) · [MoonBit API and standalone example](../README.md)

Use the full source tree for these commands. The library archive contains only the MoonBit component. Run from the repository root with Python 3.11 or newer. The tested build used Python 3.13, Node.js 24.19, Blender 5.2.3 LTS and `moonc v1.0.0-rc3+59b6157b9` on Windows. Put `moon` and `node` on PATH. For a custom MoonBit toolchain, point `MOON_TOOLCHAIN_ROOT` at the directory containing `bin` and `lib/core`.

## Build the extension

```sh
python tools/build.py
```

The build compiles [the JS binding](../bindings/js/export.mbt), copies its output to `addon/delta.mjs` and writes `dist/motion_delta-0.1.1.zip`. Install that ZIP from disk in Blender. The extension invokes a local Node process, even when installed from a prebuilt ZIP. It needs no Python packages or npm install. If the panel cannot find Node, check the environment inherited by Blender and restart it.

## Run the tests

```sh
python tools/check.py
python tools/check.py --blender "/path/to/blender"
```

The first command checks formatting, public interfaces, JS and Wasm GC tests, a separately packaged library consumer, runner input validation and extension contents. It rebuilds the JavaScript from the source inside the ZIP and compares it with the bundled runtime. This is the command configured in [CI](../.github/workflows/ci.yml).

The second command adds Blender tests in a temporary, offline configuration. Use the actual Blender executable path. It validates and installs the ZIP, opens [Probe.blend](../examples/Probe.blend), checks the operators, reads panel labels through a test layout, checks invalid inputs and exercises full and partial ranges. It does not save the scene or change the regular extension directory. It does not test mouse interactions.

The public JS bridge accepts a single JSON object on stdin containing `a`, `b` and `points`. Buffers have frame → point → XYZ order. It emits a nine-number JSON array. See [the library contract](../README.md). Blender uses two points per selected bone and converts zero-based frame indices to scene frames. The panel uses the first frame of the active comparison interval to estimate one constant displacement.

## Independently check the illustrated example

With Blender on PATH, this command needs neither the extension nor Node.

```sh
blender --background --factory-startup --disable-autoexec --offline-mode examples/Probe.blend --python-exit-code 1 --python examples/probe_paths.py
```

Append `-- paths.csv` to create a new CSV. The [reference script](../examples/probe_paths.py) reads Blender Motion Paths at both ends of two bones in three states over 96 frames. It uses the intended X shift of +0.625 directly. The add-on instead estimates that shift from the first frame. The answers should agree within 0.000001 Blender units.

| Edit | Reference path check | Add-on, adjusted |
| --- | --- | --- |
| A | 0.11398456 at the Amber tail on frame 67 | 0.11398462 at the same point and frame |
| B | below 0.000001 | below 0.000001 |

Exact floating-point values can vary. No contact labels are involved. The graphic plots the XY projection of this planar sample. The residual curve is the maximum distance across the four endpoints on each frame. The tip detail uses an 8× linear zoom at frame 67. The graph is explanatory artwork and is not in the sidebar.

## Package boundaries and sources

- `moon package --frozen` builds a local library archive. It does not publish anything. This source snapshot omits a public repository URL, so Moon may warn about the missing field.
- The Python adapter, JS runner, MoonBit core, synthetic rig, documentation and example figures are distributed under [GPL-3.0-or-later](../LICENSE). No third-party animation, client rig or external dataset was used.
- The generated JS includes code from the [MoonBit core library](https://github.com/moonbitlang/core). The extension ZIP preserves the core license and notice taken from the compiler installation. Its `sources/` directory contains the corresponding Motion Delta sources and build script. Use `python sources/tools/build.py --core-only` in the extracted ZIP to recreate `sources/addon/delta.mjs`.
- [Blender](https://www.blender.org/) and [Node.js](https://nodejs.org/) are external dependencies. Their executables are not bundled.
