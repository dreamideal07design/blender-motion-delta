# Motion Delta

[中文指南](../docs/zh.md) · [Mooncakes 0.2.0](https://mooncakes.io/docs/dreamideal07design/motion_delta@0.2.0) · [Install the Blender extension](https://github.com/dreamideal07design/blender-motion-delta/releases/download/v0.2.0/motion_delta-0.2.0.zip) · [Try the example rig](https://github.com/dreamideal07design/blender-motion-delta/releases/download/v0.2.0/Probe.blend)

**You moved an entire animation to the right. Did the hand also slip?** Motion Delta compares matching 3D samples before and after an edit. It reports both the full movement and what remains after one shared translation. You can inspect every interval over your tolerance, down to a single bone.

![Two Blender edits move by 0.625 BU. After alignment only edit A shows a local departure, with the Amber tail peaking at frame 67.](../docs/replay-en.gif)

*15-second replay of measured coordinates. The chart and magnification explain this example. The Blender sidebar shows values and jump buttons.* [Still image](../docs/peak-en.png)

## Two ways to try it

| If you use | Start here |
| --- | --- |
| MoonBit | From the repository root, run `moon run examples/review --frozen` (A has two intervals, B has none), then `moon run examples/paths --frozen` (Amber tail, frame 67, 0.113985 BU). Both run with MoonBit alone. |
| Blender | Download the [installable ZIP](https://github.com/dreamideal07design/blender-motion-delta/releases/download/v0.2.0/motion_delta-0.2.0.zip) and [Probe.blend](https://github.com/dreamideal07design/blender-motion-delta/releases/download/v0.2.0/Probe.blend). Use Blender 5.2 and Node.js 24. [Release files and checksums](https://github.com/dreamideal07design/blender-motion-delta/releases/tag/v0.2.0) |

To use the library in your own MoonBit project, run `moon add dreamideal07design/motion_delta@0.2.0` in that project. The [library tutorial](../README.md#use-the-library-in-a-separate-project) shows the package import and a minimal caller.

The [MoonBit core](../profile.mbt) handles alignment, distances, RMS, reference agreement and intervals. The [Blender extension](../addon/__init__.py) records evaluated positions, runs the compiled core locally and maps the results back to the scene.

## Try the Blender example

1. Confirm `node --version` works. If you just installed [Node.js](https://nodejs.org/), restart Blender. There is no npm setup.
2. Open **Edit → Preferences → Get Extensions → menu → Install from Disk**. Pick **`motion_delta-0.2.0.zip`** without extracting it. Enable Motion Delta. The MoonBit library and GitHub source archives serve different purposes.
3. Open **Probe.blend** with its layout loaded. The two bones are selected in Pose Mode. Press **N** in the 3D Viewport and open **Motion Delta**. Choose English or 中文 at the top if needed.
4. In the NLA Editor, expand **Probe** if the tracks are hidden. Keep **Base** on, solo off, **A** and **B** muted. Click **Record baseline** once. Unmute **A** only, then click **Compare motion**. Click the arrow for frames **62–72** to visit frame **67**.
5. Keep A active. Set **Inspect** to **Cyan**. The interval disappears. Choose **Amber** to see it again, then return to **All bones**.
6. Mute A, unmute B and compare again against the same recording. There should be no matching intervals. Close without saving.

Both edits were intended to move the rig **+0.625 Blender units (BU) along X**. At the sample settings, the tool averages endpoint displacements at frame 1, then subtracts that one vector throughout frames 1–96.

| Default check | Edit A | Edit B |
| --- | --- | --- |
| Largest world displacement | ≈ 0.625 BU | ≈ 0.625 BU |
| Largest residual | **0.113985 BU**, Amber tail at **67** | Below 0.000001 BU |
| Residual above 0.001 BU | **62–72**, 11 consecutive frames | No matching intervals |

Each bone has its own timeline and uses the same reference. Checking one bone at a time can reveal a short change hidden by a longer one in the combined view.

## Check an edit of your own

- **Protect an earlier section.** Save a copy first. In Pose Mode select 1–32 bones and record before editing. After editing, set a timeline preview range with **P** and choose **Compare preview**. The start of that range becomes the default reference. The full recording remains available.
- **Verify an intended shift.** In **Alignment & filters**, choose **Known translation** and enter the expected world XYZ in BU. A wrong move can look perfect if you subtract its own measured shift. Check the reported vector too.
- **Handle a changed first pose.** Choose a different frame, a trusted bone head or tail, or the median per axis. Compare again. The reference readout counts endpoints fitting the shift within tolerance. A poor fit is a cue to check the reference.
- **Review sustained changes.** Choose world or aligned distances, a tolerance and a minimum duration. Compare again. Peak values remain unfiltered. Intervals require a distance strictly above the threshold, for at least that many consecutive frames. Inspect each match to decide whether it was intentional.
- **Investigate inconsistent results.** Turn on **Repeat current scan** under **Alignment & filters**. The extension samples the current motion twice against the same baseline. Check the largest raw difference between passes and jump to the first frame whose filtered result changes. The original intervals remain visible.

## Limits and privacy

Use the same armature, layer, bone names, scene range, timing and units. One session recording is held in memory. **Clear recording** and loading a file discard it. It cannot restore the animation. Results are snapshots. Compare again after editing keys, strips, constraints or drivers. Sampling evaluates scene frames and may trigger frame-change handlers.

The extension checks integer-frame bone heads and tails, up to 3,001 frames and 50,000 bone-frames. Large scans can pause the UI. Pure axial twist, subframe motion and mesh deformation can escape this measurement. The tool does not detect contacts, infer intent or alter keyframes.

The add-on sends numeric samples and comparison settings to a local Node process via standard input. No scene file, bone names or network service are needed by the computation. The reference rig is an original synthetic example.

[Build and test](../docs/develop.md) · [Send a field note](../docs/feedback.md) · [Release history](../CHANGELOG.md) · [GPL-3.0-or-later](../LICENSE)

AI tools assisted with code, testing, graphics and documentation.
