# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the installed extension on examples/Probe.blend without saving it."""

import csv
import math
import os
from pathlib import Path
import sys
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
prefs = bpy.context.window_manager.motion_delta
prefs.language = "ZH"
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

    def prop(self, prefs, attr, text="", **kwargs):
        getattr(prefs, attr)
        self.rows.append(text)

    def row(self, **kwargs):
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


def bounds(result):
    return [(r["first"], r["last"], r["peak"]["frame"]) for r in result["intervals"]]


def verify_paths(result, edit):
    """Compare every reduction to Blender's own independently baked paths."""
    filename, = sys.argv[sys.argv.index("--") + 1:]
    with open(filename, newline="", encoding="utf-8") as stream:
        rows = list(csv.reader(stream))[1:]
    paths = {(s, name, tip, int(f)): tuple(map(float, xyz))
             for s, name, tip, f, *xyz in rows}
    assert len(paths) == len(rows) == 3 * 96 * 4
    points = [(n, t) for n in ("Amber", "Cyan") for t in ("HEADS", "TAILS")]
    assert result["span"] == (1, 96)
    for space, x in [("world", 0), ("adjusted", 0.625)]:
        # Use the intended translation, independent of the fitted result.
        values = {}
        for f in range(1, 97):
            for i, (n, t) in enumerate(points):
                bx, by, bz = paths["Base", n, t, f]
                values[f, i] = math.dist((bx + x, by, bz), paths[edit, n, t, f])

        def check(stats, subset):
            peak = stats[space]
            i = points.index((peak["bone"], "TAILS" if peak["tip"] else "HEADS"))
            assert abs(peak["value"] - subset[peak["frame"], i]) < 1e-6
            assert abs(peak["value"] - max(subset.values())) < 1e-6
            if space + "_rms" in stats:
                rms = math.sqrt(math.fsum(v*v for v in subset.values()) / len(subset))
                assert abs(stats[space + "_rms"] - rms) < 1e-6

        check(result, values)
        for f, stats in enumerate(result["frames"], start=1):
            check(stats, {k:v for k,v in values.items() if k[0] == f})
        for i, stats in enumerate(result["points"]):
            check(stats, {k:v for k,v in values.items() if k[1] == i})
        for i, group in enumerate(result["groups"]):
            check(group["stats"], {k:v for k,v in values.items() if k[1] // 2 == i})
    print(edit, "motion paths agree on global, 96 frame, 4 point and 2 group summaries")


def reject_compare(message, preview=False):
    saved = scene.frame_current, scene.frame_subframe
    try:
        ops.compare(preview=preview)
    except RuntimeError as error:
        assert message in str(error), str(error)
    else:
        raise AssertionError("Expected rejection: " + message)
    assert saved == (scene.frame_current, scene.frame_subframe)
    assert not addon.busy and "result" not in addon.cache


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
assert addon.cache["names"] == ["Amber", "Cyan"]
assert prefs.focus == "ALL" and prefs.anchor == "0"
assert prefs.mode == "MEAN" and prefs.space == "adjusted" and prefs.duration == 1
assert (scene.frame_current, scene.frame_subframe) == (14, 0.375)
assert not prefs.double_scan
with patch.object(addon, "sample", wraps=addon.sample) as read_once:
    unchanged = compare("Unedited")
    assert read_once.call_count == 1
assert unchanged["world"]["value"] == 0 and unchanged["repeat"] is None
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
verify_paths(result, "A")
peak = result["adjusted"]
assert (peak["bone"], peak["tip"], peak["frame"]) == ("Amber", True, 67)
assert abs(peak["value"] - 0.113984556) < 1e-6
assert math.dist(result["shift"], [0.625, 0, 0]) < 1e-6
assert bounds(result) == [(62, 72, 67)]
assert bounds(result["groups"][0]) == bounds(result)
assert bounds(result["groups"][1]) == []
assert len(result["frames"]) == 96 and len(result["points"]) == 4
assert result["frames"][66]["adjusted"] == peak == result["points"][1]["adjusted"]
assert result["groups"][0]["stats"]["adjusted"] == peak
assert any("62–72" in row for row in labels())
prefs.expanded = True
prefs.language = "EN"
assert "Compare motion" in labels() and "Go to frame 67" in labels()
assert "Repeat current scan" in labels()
prefs.double_scan = True
reject_jump(67)
with patch.object(addon, "sample", wraps=addon.sample) as read_twice:
    confirmed = compare("Repeated A")
    assert read_twice.call_count == 2
assert confirmed["repeat"]["spread"]["value"] == 0
assert confirmed["repeat"]["first_mismatch"] is None
assert confirmed["second_shift"] == result["shift"]
assert confirmed["intervals"] == result["intervals"]
assert "Same filtered frames" in labels()


def replay_change(value):
    # Change only the second reading. The scene itself is left untouched.
    original_sample = addon.sample
    first = True

    def modified(*args):
        nonlocal first
        positions = original_sample(*args)
        if not first:
            positions[15*12 + 9] += value  # Cyan tail, F16
            positions[17*12 + 9] += 0.5  # peak at F18, distinct from first disagreement
        first = False
        return positions

    return patch.object(addon, "sample", modified)


prefs.language = "ZH"
with replay_change(math.nan):
    reject_compare("第 16 帧骨骼 Cyan 的坐标无效")
assert baseline == addon.cache["values"]
with replay_change(0.25):
    changed = compare("Replay differs")
assert changed["intervals"] == result["intervals"]
assert changed["repeat"]["first_mismatch"] == 16
assert changed["repeat"]["second_only"] == 2
assert changed["repeat"]["spread"]["frame"] == 18
assert changed["groups"][0]["repeat"]["first_mismatch"] is None
assert changed["groups"][1]["repeat"] == changed["repeat"]
assert not changed["groups"][1]["intervals"]
assert "首次判断不同 · 第 16 帧" in labels()
assert "请核对骨架求值和容差" in labels()
prefs.focus = "0"
reject_jump(16)
prefs.focus = "1"
assert ops.frame(frame=16) == {"FINISHED"} and scene.frame_current == 16
assert ops.frame(frame=18) == {"FINISHED"} and scene.frame_current == 18
prefs.double_scan = False
reject_jump(16)
prefs.language = "EN"
prefs.focus = "ALL"
assert compare("Back to one pass")["repeat"] is None
reject_jump(16)
prefs.focus = "1"
assert "No intervals match the filter" in labels()
assert "Endpoint peaks" in labels()
reject_jump(67)
prefs.focus = "0"
assert ops.frame(frame=67) == {"FINISHED"}
prefs.focus = "ALL"
assert any("Frame 67" in row for row in labels())
prefs.language = "ZH"
prefs.tolerance = 0.2
assert any("重新对比" in row for row in labels())
reject_jump(67)
large = compare("Loose tolerance")
assert not large["intervals"] and large["adjusted"] == peak
prefs.tolerance = 0.001
prefs.duration = 12
assert not compare("Too short")["intervals"]
prefs.duration = 11
assert bounds(compare("Exact duration")) == [(62, 72, 67)]
prefs.duration = 1
prefs.space = "world"
reject_jump(67)
world = compare("World intervals")
assert bounds(world) == [(1, 96, result["world"]["frame"])]
prefs.space = "adjusted"
prefs.custom = True
prefs.frame = 67
contaminated = compare("Edited reference")
assert abs(contaminated["shift"][0] - 0.625) > 0.01
assert contaminated["reference"] == dict(frame=67, within=0, total=4)
assert any("建议核对" in text for text in labels())
prefs.mode = "MEDIAN"
robust = compare("Median on edited frame")
assert bounds(robust) == [(62, 72, 67)]
assert robust["reference"] == dict(frame=67, within=3, total=4)
assert not any("建议核对" in text for text in labels())
prefs.mode = "TAIL"
prefs.anchor = "1"
assert "骨骼" in labels()
anchored = compare("Cyan tip")
assert anchored["options"]["point"] == 3
assert bounds(anchored) == [(62, 72, 67)]
prefs.mode = "HEAD"
prefs.anchor = "0"
assert bounds(compare("Amber head")) == [(62, 72, 67)]
prefs.mode = "FIXED"
prefs.shift = (0.625, 0, 0)
assert "BU" in labels()
fixed = compare("Known shift")
assert fixed["reference"] is None and "已扣除指定平移" in labels()
assert fixed["shift"] == [0.625, 0, 0] and bounds(fixed) == [(62, 72, 67)]
prefs.shift = (-0.625, 0, 0)
reject_jump(67)
assert compare("Wrong direction")["adjusted"]["value"] > 1.24
prefs.mode = "MEAN"
prefs.frame = 97
reject_compare("参考帧")
prefs.custom = False
assert compare("Back to defaults")["adjusted"] == peak
reject_jump(999)
reject_jump(next(f for f in range(1, 4) if f != result["world"]["frame"]))
assert ops.frame(frame=result["world"]["frame"]) == {"FINISHED"}
assert ops.frame(frame=67) == {"FINISHED"} and scene.frame_current == 67
a.mute = True
b.mute = False
assert any("重新对比" in text for text in labels())
reject_jump(67)  # A previous peak is invalid after changing NLA tracks.
result = compare("B")
verify_paths(result, "B")
assert not result["intervals"] and not any(g["intervals"] for g in result["groups"])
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
assert [r["peak"]["frame"] for r in whole["intervals"]] == [67, 88]
assert 67 not in (whole["world"]["frame"], whole["adjusted"]["frame"])
assert ops.frame(frame=67) == {"FINISHED"} and scene.frame_current == 67
scene.use_preview_range = True
scene.frame_preview_start = 1
scene.frame_preview_end = 74
segment = compare("Preview", True)
assert segment["adjusted"]["frame"] == 67
assert abs(segment["adjusted"]["value"] - 0.113984556) < 1e-6
reject_jump(88)  # The whole-clip peak is outside the current preview.
scene.frame_preview_start = 40
reject_jump(67)
assert compare("Offset preview", True)["adjusted"]["frame"] == 67
prefs.custom = True
prefs.frame = 39
reject_compare("参考帧", preview=True)
prefs.frame = 40
offset = compare("Offset and reference", True)
assert bounds(offset) == [(62, 72, 67)]
assert offset["reference"] == dict(frame=40, within=4, total=4)
prefs.custom = False
scene.use_preview_range = False
reject_jump(67)
scene.use_preview_range = True
assert compare("Whole clip again")["adjusted"]["frame"] == 88
scene.frame_preview_end = 125
reject_compare("预览范围超出", preview=True)
assert "result" not in addon.cache and addon.cache["values"]
scene.use_preview_range = False

# Many small, separate edits need more than one page, including a partial last one.
for f in range(1, 22):
    rig.delta_location.z = 0.125 if f % 2 == 0 else 0
    rig.keyframe_insert(data_path="delta_location", index=2, frame=f)
many = compare("Separate changes")
assert len(many["intervals"]) > 2 * addon.PAGE_SIZE
assert prefs.page == 0 and any("1 / " in row for row in labels())
assert ops.page(index=-1) == {"CANCELLED"} and ops.page(index=999) == {"CANCELLED"}
assert ops.page(index=1) == {"FINISHED"} and prefs.page == 1
assert any("2 / " in row for row in labels())
assert ops.frame(frame=10) == {"FINISHED"} and scene.frame_current == 10
prefs.focus = "1"
assert prefs.page == 0
prefs.focus = "ALL"
prefs.duration = 2
assert ops.page(index=1) == {"CANCELLED"}
assert not any("回看第" in row for row in labels())
assert addon.cache["values"] == baseline
assert ops.clear() == {"FINISHED"} and not addon.cache
assert ops.record() == {"FINISHED"}
addon.reset()
assert not addon.cache
addon.unregister()
assert not hasattr(bpy.types.WindowManager, "motion_delta")
assert addon.reset not in bpy.app.handlers.load_pre
addon.register()
assert bpy.app.handlers.load_pre.count(addon.reset) == 1
assert not addon.cache and ops.record.poll()
print("Blender extension checks passed.")
