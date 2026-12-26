# Motion Delta for Blender

[中文说明](../docs/zh.md) · [Still image](../docs/peak-en.png) · [Example rig](../examples/Probe.blend) · [MoonBit API](../README.md)

**You edited the second half of a walk. Did the first half move too?** Record selected bones before the edit, compare a frame range afterwards and jump to the largest change at a bone head or tail.

![Motion Delta compares two edits of a two-bone rig. Both move right by 0.625 BU. After alignment the Amber tail in edit A peaks at frame 67.](../docs/replay-en.gif)

*15-second replay of measured Blender coordinates. The graph and magnification are explanatory graphics. The add-on displays values and frame buttons in the sidebar.*

## Install the preview

Tested on Windows with **Blender 5.2.3 LTS** and **Node.js 24**. The current sidebar is in Simplified Chinese. English button translations are below.

1. Check that `node --version` works. If you just installed [Node.js](https://nodejs.org/), restart Blender. No npm packages are required.
2. Use **`motion_delta-0.1.1.zip`** from the preview assets, or [build it locally](../docs/develop.md). Leave that ZIP compressed. GitHub’s Source code archive is the entire repository.
3. In Blender open **Edit → Preferences → Get Extensions → menu → Install from Disk**. Choose the extension ZIP and enable Motion Delta.
4. Save a copy of your scene. In **Pose Mode** select the bones you want to track. In the 3D Viewport press **N** and open **动作检查 → 改前改后 · 测量**.

## Try it without using a personal project

Open [Probe.blend](../examples/Probe.blend) with the file layout loaded. The rig has two selected bones, 96 frames and three NLA tracks. Both edits were meant to move the whole motion **+0.625 Blender units along X**. For this example, a remaining offset above 0.001 BU warrants a look.

| In the NLA Editor | In the sidebar |
| --- | --- |
| Keep Base on and A and B muted | Click **记下原动作** (Record) once |
| Unmute A only, leaving Base on | Click **对比当前动作** (Compare). Use the lower **回看第 … 帧** button to inspect the peak |
| Mute A, unmute B and keep Base on | Compare again against the same recording |

If you do not see the tracks, expand Probe in the NLA Editor. Use mute switches, leaving solo off. The file has no embedded scripts and does not need Auto Run. Close without saving.

| Reading | Edit A | Edit B |
| --- | --- | --- |
| Mean shift at frame 1 | +0.625 BU along X | +0.625 BU along X |
| Largest world change | ≈ 0.625 BU | ≈ 0.625 BU |
| Largest change after alignment | **0.113985 BU**, Amber tail at **67** | **< 0.000001 BU** |

Both world peaks look identical at the displayed precision. After subtracting the same first-frame shift throughout each clip, A still has a local change. B is within the example tolerance. The tolerance comes from this task. The add-on reports measurements and leaves the decision to you.

## Check your own edit

- **Protect part of a clip.** Record first. After editing, set a timeline preview range with P and choose **仅对比预览段** (Compare preview). The adjustment now uses the first frame of that range. The full recording remains available.
- **Check a deliberate move.** Verify the direction and size of the first-frame mean shift before reading the adjusted peak. A move in the wrong direction can also leave a zero residual.
- **Verify a constraint edit.** Select the affected hand, prop or other bone before editing. World positions include evaluated constraints. Compare again after each edit.

Only one recording is kept in memory. **清除临时记录** (Clear) discards it. Loading another file clears it too. Sampling evaluates frames and can trigger frame-change handlers. The extension cannot restore your animation.

### Scope and privacy

Use the same armature, view layer, bone names, frame rate and scene range. Select 1–32 bones, up to 3,001 frames and 50,000 bone-frames in total. Large scans can pause the UI. The tool checks integer-frame endpoint positions. Pure axial twist, subframe changes and deformed skin may go undetected. A changed first pose can bias the translation estimate. It does not infer planted feet or fix keys.

Blender passes numeric coordinates to a local Node process via standard input. The comparison runs in bundled JavaScript compiled from MoonBit. No telemetry or network calls are used. The sample is original and synthetic. Real-world adoption has not been measured.

[Build, test and independently check the example](../docs/develop.md) · [Report a problem](../docs/feedback.md) · [GPL-3.0-or-later](../LICENSE)

AI tools assisted with code, tests, graphics and documentation.
