# Motion Delta release history

## 0.2.0 · Blender preview and MoonBit library

- Review every interval above a chosen tolerance, with a minimum consecutive duration. Both global peaks remain available.
- Inspect per-frame and per-point distances. Group consecutive points to review individual bones with the same alignment as the rest of the rig.
- Align using a mean, a coordinate median, one point on one frame or a known translation. Check how many reference points agree within tolerance.
- Pair observations by frame and label. Two runnable MoonBit examples cover a synthetic clip and measured Blender motion paths.
- Switch between English and Simplified Chinese, browse intervals and jump to a peak. Changing the scan settings or NLA switches invalidates old jump targets.
- Optionally repeat the current scan and see how two passes differ against the same recording. Jump to a raw difference or the first disagreement in filtered frames.
- Preserve tiny nonzero motion in peak selection. Sum reference displacements with compensation so opposing changes do not introduce spurious intervals in the balanced zero-tolerance example. Keep the original `analyze` and nine-value `compare` entry points.
- Test three MoonBit targets, exercise the packaged README example in a separate project, and compare the installed Blender extension with independently baked motion paths.

**Upgrading from 0.1.1.** Finish your current review first. The recording is session-only. Install `motion_delta-0.2.0.zip`, then look for the **Motion Delta** tab instead of **动作检查**. Record again before the next edit. The default filter is 0.001 BU for one frame, applied to the aligned distances. Use a tolerance suited to your scene.

## [0.1.1](https://github.com/dreamideal07design/blender-motion-delta/releases/tag/v0.1.1) · First public preview

Recorded evaluated bone endpoints, compared the whole clip or preview range against one in-memory baseline, and located the peak world and first-frame-adjusted differences. Included the Probe rig, explanation and a standalone MoonBit comparison API.
