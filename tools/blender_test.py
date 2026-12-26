# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the installed extension on examples/Probe.blend without saving it."""

import math
import os
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import addon_utils
import bpy

if not __debug__:
    raise RuntimeError("These tests require Python assertions")

scene = bpy.context.scene
rig = bpy.context.active_object
assert bpy.app.background and not bpy.app.online_access
assert not bpy.context.preferences.filepaths.use_scripts_auto_execute
assert bpy.context.mode == "POSE" and not scene.use_preview_range
assert {bone.name for bone in bpy.context.selected_pose_bones_from_active_object} == {
    "Cyan",
    "Amber",
}
addon = addon_utils.enable(
    "bl_ext.user_default.motion_delta", default_set=False, persistent=False
)
assert addon is not None
assert (
    Path(os.environ["BLENDER_USER_EXTENSIONS"]).resolve()
    in Path(addon.__file__).resolve().parents
)
ops = bpy.ops.motion_delta
tracks = rig.animation_data.nla_tracks
a, b = tracks["A"], tracks["B"]
assert a.mute and b.mute and not tracks["Base"].mute


class Surface:
    """Record panel labels and buttons without a graphical display."""

    def __init__(self):
        self.rows = []

    def label(self, text="", **kwargs):
        self.rows.append(text)

    def box(self):
        return self

    def operator(self, name, text="", **kwargs):
        self.rows.append(text or getattr(ops, name.split(".")[1]).get_rna_type().name)
        return SimpleNamespace()


def labels():
    surface = Surface()
    addon.MD_PT_review.draw(SimpleNamespace(layout=surface), bpy.context)
    return surface.rows


def compare(label, preview=False):
    saved = scene.frame_current, scene.frame_subframe
    assert ops.compare(preview=preview) == {"FINISHED"}
    assert saved == (scene.frame_current, scene.frame_subframe)
    result = addon.cache["result"]
    print(label, result["span"], result["shift"], result["adjusted"])
    return result


def reject_nonfinite(operation, value):
    # Corrupt a sampled coordinate only. The scene and the fixture stay intact.
    original_sample = addon.sample

    def faulty_sample(*args):
        values = original_sample(*args)
        values[17] = value  # Amber tail, frame 2, Z axis
        return values

    with patch.object(addon, "sample", faulty_sample):
        try:
            operation()
        except RuntimeError as error:
            assert "第 2 帧骨骼 Amber 的坐标无效" in str(error)
        else:
            raise AssertionError("Non-finite coordinates should be rejected")
    assert not addon.busy
    assert (scene.frame_current, scene.frame_subframe) == (14, 0.375)


def reject_jump(frame):
    saved = scene.frame_current, scene.frame_subframe
    assert ops.frame(frame=frame) == {"CANCELLED"}
    assert saved == (scene.frame_current, scene.frame_subframe)


path = os.environ["PATH"]
try:
    os.environ["PATH"] = ""
    assert any("Node.js" in row for row in labels())
finally:
    os.environ["PATH"] = path
for bone in rig.pose.bones:
    bone.select = False
assert not ops.record.poll()
for bone in rig.pose.bones:
    bone.select = True
assert ops.record.poll()
scene.frame_set(14, subframe=0.375)
for invalid in (math.nan, math.inf, -math.inf):
    reject_nonfinite(ops.record, invalid)
    assert not addon.cache and ops.record.poll()
assert ops.record() == {"FINISHED"} and not ops.record.poll()
assert (scene.frame_current, scene.frame_subframe) == (14, 0.375)
assert compare("Unedited")["world"]["value"] == 0
assert not any("回看第" in text for text in labels())
reject_jump(1)  # Both peaks are zero.
baseline = addon.cache["values"].copy()
for invalid in (math.nan, math.inf, -math.inf):
    reject_nonfinite(ops.compare, invalid)
    assert addon.cache["values"] == baseline and "result" not in addon.cache
assert compare("Retry after invalid samples")["world"]["value"] == 0

a.mute = False
assert any("重新对比" in text for text in labels())
assert not any("回看第" in text for text in labels())
result = compare("A")
peak = result["adjusted"]
assert (peak["bone"], peak["tip"], peak["frame"]) == ("Amber", True, 67)
assert abs(peak["value"] - 0.113984556) < 1e-6
assert math.dist(result["shift"], [0.625, 0, 0]) < 1e-6
reject_jump(999)
reject_jump(next(f for f in range(1, 4) if f != result["world"]["frame"]))
assert ops.frame(frame=result["world"]["frame"]) == {"FINISHED"}
assert ops.frame(frame=67) == {"FINISHED"} and scene.frame_current == 67
a.mute = True
b.mute = False
assert any("重新对比" in text for text in labels())
reject_jump(67)  # A previous peak is invalid after changing NLA tracks.
result = compare("B")
assert math.dist(result["shift"], [0.625, 0, 0]) < 1e-6
assert result["adjusted"]["value"] < 1e-6
b.mute = True
rig.location.x = -0.625
assert compare("Negative shift")["adjusted"]["value"] < 1e-6
assert any("X    -0.625" in text for text in labels())
rig.location.x = 0
a.mute = False

# Add a larger deviation outside the preview interval, in memory only.
for frame, z in [(1, 0), (74, 0), (75, 0), (88, 1.5), (96, 0)]:
    rig.delta_location.z = z
    rig.keyframe_insert(data_path="delta_location", index=2, frame=frame)
whole = compare("Two changes")
assert whole["adjusted"]["frame"] == 88 and whole["adjusted"]["value"] > 1.4
scene.use_preview_range = True
scene.frame_preview_start = 1
scene.frame_preview_end = 74
segment = compare("Preview", True)
assert segment["adjusted"]["frame"] == 67
assert abs(segment["adjusted"]["value"] - 0.113984556) < 1e-6
reject_jump(88)  # The whole-clip peak is outside the current preview.
scene.frame_preview_start = 40
assert compare("Offset preview", True)["adjusted"]["frame"] == 67
assert compare("Whole clip again")["adjusted"]["frame"] == 88
scene.frame_preview_end = 125
try:
    ops.compare(preview=True)
except RuntimeError as error:
    assert "预览范围超出" in str(error)
else:
    raise AssertionError("Comparison outside the recorded range should fail")
assert "result" not in addon.cache and addon.cache["values"]
assert ops.clear() == {"FINISHED"} and not addon.cache
print("Blender extension checks passed.")
