# SPDX-License-Identifier: GPL-3.0-or-later
"""Independent reference for Probe.blend using Blender's own motion paths.

Run with --background --factory-startup --disable-autoexec --offline-mode
examples/Probe.blend --python-exit-code 1 --python examples/probe_paths.py
Optionally append -- path.csv to create a new CSV of measured coordinates.
The installed extension and Node.js are not needed. No .blend file is saved.
"""

import csv
from math import dist
import sys

import bpy


def sample(rig, state):
    tracks = rig.animation_data.nla_tracks
    for name in ("A", "B"):
        tracks[name].mute = name != state
    result = {}
    for end in ("HEADS", "TAILS"):
        status = bpy.ops.pose.paths_calculate(
            display_type="RANGE", range="SCENE", bake_location=end
        )
        assert status == {"FINISHED"}
        for name in ("Cyan", "Amber"):
            path = rig.pose.bones[name].motion_path
            assert (path.frame_start, path.frame_end, len(path.points)) == (1, 97, 96)
            assert path.use_bone_head == (end == "HEADS")
            for offset, point in enumerate(path.points):
                result[(offset + 1, name, end)] = tuple(point.co)
        cleared = bpy.ops.pose.paths_clear(only_selected=True)
        assert cleared == {"FINISHED"}
    return result


def main():
    if not __debug__:
        raise RuntimeError("This script requires assertions to be enabled")
    ctx = bpy.context
    assert bpy.app.background and ctx.mode == "POSE"
    rig = ctx.active_object
    assert rig.name == "Probe" and not bpy.data.texts and not bpy.data.libraries
    assert not rig.animation_data.drivers
    assert not rig.pose.animation_visualization.motion_path.use_camera_space_bake
    assert sorted(b.name for b in ctx.selected_pose_bones) == ["Amber", "Cyan"]
    assert not any(b.motion_path for b in rig.pose.bones)
    assert not any(t.is_solo for t in rig.animation_data.nla_tracks)
    frames = {state: sample(rig, state) for state in ("Base", "A", "B")}
    for state in ("A", "B"):
        # Use the known edit here, independently of the add-on's estimator.
        diffs = {}
        for key, (x, y, z) in frames["Base"].items():
            diffs[key] = dist(frames[state][key], (x + 0.625, y, z))
        peak = max(diffs, key=diffs.get)
        print(state, peak, diffs[peak], "BU")
        if state == "A":
            assert peak == (67, "Amber", "TAILS")
            assert abs(diffs[peak] - 0.113985) < 1e-6
        else:
            assert diffs[peak] < 1e-6
    if "--" in sys.argv:
        filename, = sys.argv[sys.argv.index("--") + 1:]
        with open(filename, "x", encoding="utf-8", newline="") as stream:
            writer = csv.writer(stream)
            writer.writerow(("state", "bone", "end", "frame", "world_x", "world_y", "world_z"))
            for state, samples in frames.items():
                for (frame, name, end), xyz in samples.items():
                    writer.writerow((state, name, end, frame, *xyz))


if __name__ == "__main__":
    main()
