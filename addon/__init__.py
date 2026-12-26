# SPDX-License-Identifier: GPL-3.0-or-later
"""Session-only before/after checks for points on a single Blender armature."""

import json
import math
import os
import subprocess
from pathlib import Path

import bpy
from bpy.app.handlers import persistent
from bpy.props import BoolProperty, IntProperty

cache = {}
busy = False


@persistent
def reset(*args):
    cache.clear()


def engine():
    # Only use absolute PATH entries. The current project directory is untrusted.
    for entry in os.get_exec_path():
        if not Path(entry).is_absolute():
            continue
        exe = Path(entry) / ("node.exe" if os.name == "nt" else "node")
        if exe.is_file() and os.access(exe, os.X_OK):
            return str(exe)
    raise ValueError("需要本机 Node.js，请先让 Blender 能从 PATH 找到 node")


def measure(a, b, names, start):
    runner = Path(__file__).resolve().with_name("runner.mjs")
    env = {
        k: v
        for k, v in os.environ.items()
        if k.upper() not in ("NODE_PATH", "NODE_OPTIONS")
    }
    req = json.dumps({"a": a, "b": b, "points": len(names) * 2}, allow_nan=False)
    proc = subprocess.run(
        [engine(), str(runner)],
        check=False,
        cwd=runner.parent,
        env=env,
        encoding="utf-8",
        errors="replace",
        capture_output=True,
        input=req,
        timeout=30,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    if proc.returncode:
        raise RuntimeError("计算失败，请确认 Node.js 版本和输入。" + proc.stderr[:130])
    out = json.loads(proc.stdout)

    def peak(offset):
        f, ix = int(out[offset + 1]), int(out[offset + 2])
        return {
            "frame": f + start,
            "bone": names[ix // 2],
            "tip": bool(ix % 2),
            "value": out[offset],
        }

    return {"world": peak(0), "adjusted": peak(3), "shift": out[6:]}


def identity(context):
    scene, ob = context.scene, context.active_object
    if not ob or ob.type != "ARMATURE":
        raise ValueError("请先选中一个骨架")
    return (
        scene.session_uid,
        context.view_layer.name,
        ob.session_uid,
        ob.data.session_uid,
        scene.frame_start,
        scene.frame_end,
        scene.render.fps,
        scene.render.fps_base,
        scene.render.frame_map_old,
        scene.render.frame_map_new,
    )


def guard(context):
    if not cache:
        raise ValueError("尚未记录原动作")
    if identity(context) != cache["signature"]:
        raise ValueError("骨架、视图层、帧范围或帧率有变化，请恢复记录时的设置")
    if context.active_object.mode == "EDIT":
        raise ValueError("请先退出编辑模式")
    for name in cache["names"]:
        if name not in context.active_object.pose.bones:
            raise ValueError("测点骨骼已改名或移除，不能匹配 " + name)


def layer_state(context):
    ad = context.active_object.animation_data
    if not ad:
        return None
    return (
        ad.action.session_uid if ad.action else 0,
        ad.use_nla,
        tuple((tr.name, tr.mute, tr.is_solo) for tr in ad.nla_tracks),
    )


def sample(context, names, span=None):
    scene, ob = context.scene, context.active_object
    lo, hi = span or (scene.frame_start, scene.frame_end)
    saved = scene.frame_current, scene.frame_subframe
    points = []
    try:
        for f in range(lo, hi + 1):
            scene.frame_set(f)
            ev = ob.evaluated_get(context.evaluated_depsgraph_get())
            matrix = ev.matrix_world
            for name in names:
                bone = ev.pose.bones[name]
                points.extend(matrix @ bone.head)
                points.extend(matrix @ bone.tail)
    finally:
        scene.frame_set(saved[0], subframe=saved[1])
    return points


def validate_samples(values, names, start):
    for i, coordinate in enumerate(values):
        if not math.isfinite(coordinate):
            frame, bone = divmod(i // 6, len(names))
            raise ValueError(
                f"第 {start + frame} 帧骨骼 {names[bone]} 的坐标无效，请检查动作和约束后重试"
            )


def can_jump(result, peak):
    start, end = result["span"]
    return (
        math.isfinite(peak["value"])
        and peak["value"] > 0
        and start <= peak["frame"] <= end
    )


def read_selected(context):
    ob = context.active_object
    if not ob or ob.type != "ARMATURE" or ob.mode != "POSE":
        raise ValueError("进入姿态模式，选中想对照的骨骼")
    return sorted(
        b.name for b in (context.selected_pose_bones_from_active_object or [])
    )


class MD_OT_record(bpy.types.Operator):
    bl_idname = "motion_delta.record"
    bl_label = "记下原动作"
    bl_description = "记录选中骨骼头尾的世界轨迹，只在本次会话中保留一份"

    @classmethod
    def poll(cls, context):
        ob = context.active_object
        return bool(
            not busy
            and not cache
            and ob
            and ob.type == "ARMATURE"
            and ob.mode == "POSE"
            and context.selected_pose_bones_from_active_object
        )

    def execute(self, context):
        global busy
        if busy or cache:
            return {"CANCELLED"}
        busy = True
        try:
            names = read_selected(context)
            sc = context.scene
            count = sc.frame_end - sc.frame_start + 1
            if not 1 <= len(names) <= 32:
                raise ValueError("选择 1 到 32 根测点骨骼")
            if not 1 <= count <= 3001 or count * len(names) > 50000:
                raise ValueError(
                    "请选择较少骨骼或缩短场景范围，最多 3001 帧和 50000 个骨帧"
                )
            engine()
            sig = identity(context)
            values = sample(context, names)
            if sig != identity(context):
                raise ValueError("采样期间场景已改变")
            validate_samples(values, names, sc.frame_start)
            cache.update(
                signature=sig,
                names=names,
                rig=context.active_object.name,
                start=sc.frame_start,
                end=sc.frame_end,
                values=values,
            )
            return {"FINISHED"}
        except Exception as e:
            self.report({"ERROR"}, str(e)[:200])
            return {"CANCELLED"}
        finally:
            busy = False


class MD_OT_compare(bpy.types.Operator):
    bl_idname = "motion_delta.compare"
    bl_label = "对比当前动作"
    bl_description = "重新采样同一个骨架，保留原记录，无需再次选择骨骼"
    preview: BoolProperty(name="仅当前预览范围", default=False, options={"SKIP_SAVE"})

    def execute(self, context):
        global busy
        if busy:
            return {"CANCELLED"}
        busy = True
        cache.pop("result", None)
        try:
            guard(context)
            sc = context.scene
            lo, hi = cache["start"], cache["end"]
            if self.preview:
                if not sc.use_preview_range:
                    raise ValueError("先在时间线上设置预览范围")
                lo, hi = sc.frame_preview_start, sc.frame_preview_end
                if not cache["start"] <= lo <= hi <= cache["end"]:
                    raise ValueError("预览范围超出已记录的动作")
            data = sample(context, cache["names"], (lo, hi))
            guard(context)
            validate_samples(data, cache["names"], lo)
            width = 6 * len(cache["names"])
            start = (lo - cache["start"]) * width
            original = cache["values"][start : start + (hi - lo + 1) * width]
            validate_samples(original, cache["names"], lo)
            cache["result"] = measure(original, data, cache["names"], lo)
            cache["result"].update(span=(lo, hi), layers=layer_state(context))
            return {"FINISHED"}
        except Exception as e:
            self.report({"ERROR"}, str(e)[:200])
            return {"CANCELLED"}
        finally:
            busy = False


class MD_OT_clear(bpy.types.Operator):
    bl_idname = "motion_delta.clear"
    bl_label = "清除临时记录"
    bl_description = "只清除对照记录，不会还原动作"

    def invoke(self, context, event):
        return context.window_manager.invoke_confirm(self, event)

    def execute(self, context):
        if busy:
            return {"CANCELLED"}
        reset()
        return {"FINISHED"}


class MD_OT_frame(bpy.types.Operator):
    bl_idname = "motion_delta.frame"
    bl_label = "回看该帧"
    frame: IntProperty()

    def execute(self, context):
        if busy:
            return {"CANCELLED"}
        try:
            guard(context)
            result = cache.get("result")
            if result is None or result["layers"] != layer_state(context):
                raise ValueError("请先对比当前动作")
            if not any(
                peak["frame"] == self.frame and can_jump(result, peak)
                for peak in (result["world"], result["adjusted"])
            ):
                raise ValueError("只能回看本次对比中有变化的峰值帧")
            context.scene.frame_set(self.frame)
            return {"FINISHED"}
        except ValueError as e:
            self.report({"WARNING"}, str(e))
            return {"CANCELLED"}


class MD_PT_review(bpy.types.Panel):
    bl_label = "改前改后 · 测量"
    bl_category = "动作检查"
    bl_region_type = "UI"
    bl_space_type = "VIEW_3D"

    def draw(self, context):
        l = self.layout
        if not cache:
            l.label(text="在姿态模式选骨，记录后再编辑")
            sc = context.scene
            l.label(text=f"扫描场景 {sc.frame_start}–{sc.frame_end} 帧")
            try:
                engine()
            except ValueError:
                l.label(text="未找到 Node.js，请安装后重启 Blender", icon="ERROR")
                return
            l.operator("motion_delta.record", icon="PINNED")
            l.label(text="仅记录骨骼两端坐标，不能还原动作")
            return
        l.label(text=f"{cache['rig']}  ·  {cache['start']}–{cache['end']} 帧")
        l.label(text=f"已记录 {len(cache['names'])} 根骨骼，关闭文件即清除")
        for name in cache["names"][:4]:
            l.label(text=name, icon="BONE_DATA")
        if len(cache["names"]) > 4:
            l.label(text="其余骨骼一并对照")
        try:
            guard(context)
            l.operator("motion_delta.compare", icon="VIEWZOOM").preview = False
            sc = context.scene
            if sc.use_preview_range:
                label = f"仅对比预览段 {sc.frame_preview_start}–{sc.frame_preview_end}"
                l.operator("motion_delta.compare", text=label).preview = True
            if "result" in cache and cache["result"]["layers"] != layer_state(context):
                l.label(text="动作或轨道开关变了，请重新对比", icon="INFO")
            elif "result" in cache:
                start, end = cache["result"]["span"]
                l.label(text=f"上次对比 {start}–{end} · 编辑后请重测", icon="INFO")
                box = l.box()
                box.label(text=f"第 {start} 帧平均位移 · 世界坐标 BU")
                for axis, amount in zip("XYZ", cache["result"]["shift"]):
                    box.label(text=f"{axis}    {amount:+.7g}")
                for key, text in [
                    ("world", "世界坐标最大变化"),
                    ("adjusted", "扣除首帧共同平移后"),
                ]:
                    r = cache["result"][key]
                    box = l.box()
                    box.label(text=text)
                    box.label(text=f"{r['value']:.6g} BU")
                    if can_jump(cache["result"], r):
                        box.label(
                            text=r["bone"] + (" · 尾端" if r["tip"] else " · 头端")
                        )
                        box.operator(
                            "motion_delta.frame", text=f"回看第 {r['frame']} 帧"
                        ).frame = r["frame"]
                l.label(text="两端位移无法判断扭转或帧间变化")
        except ValueError as e:
            l.label(text=str(e), icon="INFO")
        l.operator("motion_delta.clear", icon="TRASH")


classes = (MD_OT_record, MD_OT_compare, MD_OT_frame, MD_OT_clear, MD_PT_review)


def register():
    reset()
    for c in classes:
        bpy.utils.register_class(c)
    bpy.app.handlers.load_pre.append(reset)


def unregister():
    if reset in bpy.app.handlers.load_pre:
        bpy.app.handlers.load_pre.remove(reset)
    reset()
    for c in reversed(classes):
        bpy.utils.unregister_class(c)
