# Motion Delta

Find the largest change between two sampled 3D motions, in world coordinates and after subtracting one constant translation. Both measurements include the frame and point to inspect. The library runs independently of Blender.

Looking for the Blender extension? In the full source tree, start with `.github/README.md` for the illustrated walkthrough or `docs/zh.md` for Chinese. The MoonBit package contains just the comparison library and JS binding.

## Run a comparison

From the repository root, run `moon run examples/review --frozen` with MoonBit.
No Blender or Node.js install is needed for this example. The two edits
have the same largest world displacement. Only A has extra motion after
removing the common translation.

```console
A  world=0.625  adjusted=0.125  runs=2
   frames 2..2  peak=0.125 at frame 2, point 1
   frames 5..6  peak=0.0625 at frame 5, point 1
B  world=0.625  adjusted=0  runs=0
```

These are zero-based indices into an eight-frame example. The longer
Blender walkthrough uses scene frame numbers and a different input.

## Try two frames

In a consumer module with `dreamideal07design/motion_delta` available as a dependency, import the package in `moon.pkg`.

```moonbit
import {
  "dreamideal07design/motion_delta",
}

pkgtype(kind: "executable")
```

Create `main.mbt`. The same point is sampled twice in each clip. The edit shifts the first sample five units to the right. On the second frame, it also moves three units up Y and four along Z.

```moonbit
fn main {
  guard @motion_delta.analyze([0, 0, 0, 1, 0, 0], [5, 0, 0, 6, 3, 4], 1)
    is Some(r) else {
    abort("invalid input")
  }
  println("frame=\{r.adjusted.frame} point=\{r.adjusted.point} offset=\{r.adjusted.value}")
}
```

`moon run .` prints `frame=1 point=0 offset=5`. Frame and point indices start at zero. The greatest world-space change is √50. Removing the first displacement of (5, 0, 0) leaves a maximum distance of 5.

To try this before registry publication, put the unzipped library and a sibling `app` directory in a clean folder. Add the two files above and the following `app/moon.mod`.

```text
name = "local/sample"
version = "0.1.0"

import {
  "dreamideal07design/motion_delta@0.1.1",
}
```

In the folder containing `app` and the library, run `moon work init library app` (substitute the actual library directory name) and then `moon run app --frozen`.

## Input and output

`analyze(a, b, points)` takes two `FixedArray[Double]` buffers with corresponding frames and identical point order. For each frame, append XYZ for each point before moving to the next frame. `points` is an `Int32` from 1 to 4,096. Each buffer needs the same nonzero number of complete frames.

| Field | Meaning |
| --- | --- |
| `world` | Largest Euclidean distance between corresponding points |
| `shift` | Mean XYZ displacement of the points on the first frame, in input units |
| `adjusted` | Largest distance after subtracting that one vector from every displacement |

Both peaks have `value`, `frame` and `point`. Equal maxima keep the earliest frame, then the first point. Invalid inputs, non-finite numbers and arithmetic overflow return `None`. Use a tolerance appropriate to the precision and scale of your samples.

A first-pose change can bias the estimated translation. Check its direction and size against the intended edit. Rotation, scale, changing translations and time offsets remain visible. Two endpoints alone cannot show a pure twist around their common axis.

The low-level `compare` binding returns nine doubles in order, world value/frame/point, adjusted value/frame/point, then shift X/Y/Z. Invalid input returns an empty array.

## Check the library

Run `moon test --target wasm-gc --frozen` and `moon test --target js --frozen` in the library directory. The complete repository also has `python tools/check.py` for packaging and a separate consumer test. The optional Blender test uses a temporary offline configuration.

## License

[GPL-3.0-or-later](LICENSE). AI tools were used in development, testing and documentation.
