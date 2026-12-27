# SPDX-License-Identifier: GPL-3.0-or-later
"""Session-only before/after checks on a single Blender armature."""

import math

import bpy
from bpy.app.handlers import persistent
from bpy.props import (
    BoolProperty, EnumProperty, FloatProperty, FloatVectorProperty,
    IntProperty, PointerProperty,
)

from .bridge import engine, measure

cache = {}
busy = False
PAGE_SIZE = 4
TEMP = {"SKIP_SAVE"}


@persistent
def reset(*args):
    cache.clear()


def ui(en, zh):
    """Use Blender's interface language unless a session override is selected."""
    wm = bpy.context.window_manager
    settings = getattr(wm, "motion_delta", None)
    lang = settings.language if settings else "AUTO"
    if lang == "AUTO":
        return zh if bpy.app.translations.locale.lower().startswith("zh") else en
    return zh if lang == "ZH" else en


# Blender holds references to strings returned by dynamic enum callbacks.
# Keep them alive in these tuples and in the recording cache.
SPACES = (
    (("adjusted", "After alignment", "", 0), ("world", "World", "", 1)),
    (("adjusted", "对齐后", "", 0), ("world", "世界坐标", "", 1)),
)
MODES = (
    (("MEAN", "Average all points", "", 0), ("MEDIAN", "Median per axis", "", 4),
     ("HEAD", "Bone head", "", 1),
     ("TAIL", "Bone tail", "", 2), ("FIXED", "Known translation", "", 3)),
    (("MEAN", "全部测点均值", "", 0), ("MEDIAN", "各轴中位数", "", 4),
     ("HEAD", "指定骨骼头端", "", 1),
     ("TAIL", "指定骨骼尾端", "", 2), ("FIXED", "已知平移", "", 3)),
)
ALL = (("ALL", "All bones", "", 0), ("ALL", "全部骨骼", "", 0))


def focus_items(self, context):
    return [ui(*ALL), *cache.get("items", ())]


def reset_page(self, context):
    self.page = 0


class MD_Settings(bpy.types.PropertyGroup):
    language: EnumProperty(
        items=[("AUTO", "Auto / 自动", ""), ("EN", "English", ""), ("ZH", "中文", "")],
        default="AUTO", options=TEMP,
    )
    expanded: BoolProperty(options=TEMP)
    mode: EnumProperty(items=lambda self, ctx: ui(*MODES), default=0, options=TEMP)
    anchor: EnumProperty(items=lambda self, ctx: cache.get("items", ()), options=TEMP)
    custom: BoolProperty(options=TEMP)
    frame: IntProperty(options=TEMP)
    shift: FloatVectorProperty(size=3, precision=6, options=TEMP)
    space: EnumProperty(items=lambda self, ctx: ui(*SPACES), default=0, options=TEMP)
    tolerance: FloatProperty(min=0, default=0.001, precision=6, step=0.1, options=TEMP)
    duration: IntProperty(min=1, max=3001, default=1, options=TEMP)
    double_scan: BoolProperty(default=False, options=TEMP)
    focus: EnumProperty(items=focus_items, default=0, options=TEMP, update=reset_page)
    page: IntProperty(min=0, options=TEMP)


def require_node():
    try:
        engine()
    except FileNotFoundError:
        raise ValueError(ui("Install Node.js on PATH and restart Blender",
                            "未找到 Node.js，请安装后重启 Blender")) from None


def span(context, preview):
    sc = context.scene
    if not preview:
        return cache["start"], cache["end"]
    if not sc.use_preview_range:
        raise ValueError(ui("Set a timeline preview range first", "先在时间线上设置预览范围"))
    lo, hi = sc.frame_preview_start, sc.frame_preview_end
    if not cache["start"] <= lo <= hi <= cache["end"]:
        raise ValueError(ui("Preview is outside the recording", "预览范围超出已记录的动作"))
    return lo, hi


def options(context, bounds):
    prefs = context.window_manager.motion_delta
    config = dict(tolerance=prefs.tolerance, min_frames=prefs.duration,
                  space=prefs.space, group_size=2)
    if prefs.mode == "FIXED":
        config["translation"] = list(prefs.shift)
    else:
        lo, hi = bounds
        frame = prefs.frame if prefs.custom else lo
        if not lo <= frame <= hi:
            raise ValueError(ui(f"Reference must be in {lo}–{hi}", f"参考帧必须在 {lo}–{hi} 内"))
        config["frame"] = frame - lo
        if prefs.mode == "MEDIAN":
            config["estimator"] = "median"
        elif prefs.mode in ("HEAD", "TAIL"):
            if not prefs.anchor:
                raise ValueError(ui("Choose a recorded bone", "请选择已记录的骨骼"))
            config["point"] = int(prefs.anchor) * 2 + int(prefs.mode == "TAIL")
    return config


def identity(context):
    scene, ob = context.scene, context.active_object
    if not ob or ob.type != "ARMATURE":
        raise ValueError(ui("Select an armature", "请先选中一个骨架"))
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
        raise ValueError(ui("Record the baseline first", "尚未记录原动作"))
    if identity(context) != cache["signature"]:
        raise ValueError(ui("Restore the rig, layer, range and FPS", "骨架、视图层、帧范围或帧率有变化，请恢复记录时的设置"))
    if context.active_object.mode == "EDIT":
        raise ValueError(ui("Leave Edit Mode first", "请先退出编辑模式"))
    for name in cache["names"]:
        if name not in context.active_object.pose.bones:
            raise ValueError(ui("Missing recorded bone: ", "测点骨骼已改名或移除，不能匹配 ") + name)


def layer_state(context):
    ad = context.active_object.animation_data
    if not ad:
        return None
    return (
        ad.action.session_uid if ad.action else 0,
        ad.action_slot_handle, ad.use_nla,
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
                ui(f"Invalid coordinate at frame {start + frame} on {names[bone]}",
                   f"第 {start + frame} 帧骨骼 {names[bone]} 的坐标无效")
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
        raise ValueError(ui("Select bones in Pose Mode", "进入姿态模式，选中想对照的骨骼"))
    return sorted(
        b.name for b in (context.selected_pose_bones_from_active_object or [])
    )


class MD_OT_record(bpy.types.Operator):
    bl_idname = "motion_delta.record"
    bl_label = "Record Baseline"
    bl_description = "Keep one recording of selected endpoints in memory"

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
                raise ValueError(ui("Select 1–32 bones", "选择 1 到 32 根测点骨骼"))
            if not 1 <= count <= 3001 or count * len(names) > 50000:
                raise ValueError(
                    ui("Limit: 3,001 frames and 50,000 bone-frames", "请选择较少骨骼或缩短场景范围，最多 3001 帧和 50000 个骨帧")
                )
            require_node()
            sig = identity(context)
            values = sample(context, names)
            if sig != identity(context):
                raise ValueError(ui("Scene changed during sampling", "采样期间场景已改变"))
            validate_samples(values, names, sc.frame_start)
            cache.update(
                signature=sig,
                names=names,
                items=[(str(i), name, "", i + 1) for i, name in enumerate(names)],
                rig=context.active_object.name,
                start=sc.frame_start,
                end=sc.frame_end,
                values=values,
            )
            prefs = context.window_manager.motion_delta
            prefs.focus = "ALL"
            prefs.anchor = "0"
            prefs.custom = False
            prefs.frame = sc.frame_start
            return {"FINISHED"}
        except Exception as e:
            reset()
            self.report({"ERROR"}, str(e)[:200])
            return {"CANCELLED"}
        finally:
            busy = False


def same_scan(context, result):
    return (
        result["layers"] == layer_state(context)
        and result["double_scan"] == context.window_manager.motion_delta.double_scan
        and result["span"] == span(context, result["preview"])
        and result["options"] == options(context, result["span"])
    )


def selected(context):
    """Validate the last scan again when acting on a button or shortcut."""
    guard(context)
    result = cache.get("result")
    if not result or not same_scan(context, result):
        raise ValueError(ui("Compare again after changes", "动作或设置已更改，请重新对比"))
    focus = context.window_manager.motion_delta.focus
    return result if focus == "ALL" else result["groups"][int(focus)]


class MD_OT_compare(bpy.types.Operator):
    bl_idname = "motion_delta.compare"
    bl_label = "Compare Motion"
    bl_description = "Resample the same rig and compare against the recording"
    preview: BoolProperty(name="Preview range only", default=False, options=TEMP)

    def execute(self, context):
        global busy
        if busy:
            return {"CANCELLED"}
        busy = True
        cache.pop("result", None)
        try:
            guard(context)
            require_node()
            lo, hi = span(context, self.preview)
            scan = dict(span=(lo, hi), preview=self.preview,
                        double_scan=context.window_manager.motion_delta.double_scan,
                        options=options(context, (lo, hi)), layers=layer_state(context))
            names = cache["names"]

            def capture():
                data = sample(context, names, (lo, hi))
                guard(context)
                if not same_scan(context, scan):
                    raise ValueError(ui("Settings changed during sampling", "采样期间设置有变化"))
                validate_samples(data, names, lo)
                return data

            data = capture()
            again = capture() if scan["double_scan"] else None
            width = 6 * len(names)
            start = (lo - cache["start"]) * width
            original = cache["values"][start : start + (hi - lo + 1) * width]
            validate_samples(original, names, lo)
            scan.update(measure(original, data, names, lo, scan["options"], repeat=again))
            context.window_manager.motion_delta.page = 0
            cache["result"] = scan
            return {"FINISHED"}
        except Exception as e:
            self.report({"ERROR"}, str(e)[:200])
            return {"CANCELLED"}
        finally:
            busy = False


class MD_OT_clear(bpy.types.Operator):
    bl_idname = "motion_delta.clear"
    bl_label = "Clear Recording"
    bl_description = "Forget the recording without undoing edits"

    def invoke(self, context, event):
        return context.window_manager.invoke_confirm(
            self, event, title=ui("Forget the recording?", "清除临时记录？"),
            confirm_text=ui("Clear", "清除"),
        )

    def execute(self, context):
        if busy:
            return {"CANCELLED"}
        reset()
        return {"FINISHED"}


class MD_OT_page(bpy.types.Operator):
    bl_idname = "motion_delta.page"
    bl_label = "Review More Intervals"
    index: IntProperty(options=TEMP)

    def execute(self, context):
        if busy:
            return {"CANCELLED"}
        try:
            runs = selected(context)["intervals"]
        except ValueError:
            return {"CANCELLED"}
        if not 0 <= self.index * PAGE_SIZE < len(runs):
            return {"CANCELLED"}
        context.window_manager.motion_delta.page = self.index
        return {"FINISHED"}


class MD_OT_frame(bpy.types.Operator):
    bl_idname = "motion_delta.frame"
    bl_label = "Jump to Review Frame"
    frame: IntProperty(options=TEMP)

    def execute(self, context):
        global busy
        if busy:
            return {"CANCELLED"}
        try:
            scope = selected(context)
            result = cache["result"]
            stats = scope.get("stats", scope)
            peaks = [stats["world"], stats["adjusted"]]
            peaks.extend(run["peak"] for run in scope["intervals"])
            check = scope["repeat"]
            if check:
                peaks.append(check["spread"])
            valid = any(p["frame"] == self.frame and can_jump(result, p) for p in peaks)
            if not valid and not (check and self.frame == check["first_mismatch"]):
                raise ValueError(ui("Choose a frame from this review", "请选择当前结果中的回看帧"))
            busy = True
            context.scene.frame_set(self.frame)
            return {"FINISHED"}
        except ValueError as e:
            self.report({"WARNING"}, str(e))
            return {"CANCELLED"}
        finally:
            busy = False


def endpoint(p):
    return p["bone"] + (ui(" · tail", " · 尾端") if p["tip"] else ui(" · head", " · 头端"))


def draw_setup(layout, prefs):
    layout.prop(prefs, "expanded", text=ui("Alignment & filters", "对齐和筛选"),
                icon="TRIA_DOWN" if prefs.expanded else "TRIA_RIGHT", emboss=False)
    if not prefs.expanded:
        return
    box = layout.box()
    box.prop(prefs, "mode", text=ui("Shift", "平移基准"))
    if prefs.mode == "FIXED":
        box.prop(prefs, "shift", text="BU")
    else:
        if prefs.mode in ("HEAD", "TAIL"):
            box.prop(prefs, "anchor", text=ui("Bone", "骨骼"))
        box.prop(prefs, "custom", text=ui("Set reference frame", "指定参考帧"))
        if prefs.custom:
            box.prop(prefs, "frame", text=ui("Frame", "帧"))
        else:
            box.label(text=ui("Uses first frame of scan", "默认用对比范围的首帧"))
    box.prop(prefs, "space", text=ui("Filter", "筛选依据"))
    box.prop(prefs, "tolerance", text=ui("Tolerance (BU)", "容差 (BU)"))
    box.prop(prefs, "duration", text=ui("Min frames", "最少连续帧数"))
    box.prop(prefs, "double_scan", text=ui("Repeat current scan", "复测当前动作"))
    if prefs.double_scan:
        box.label(text=ui("Two passes · one baseline", "当前动作采两遍 · 共用原记录"))


def draw_replay(layout, prefs, check):
    """Show raw variation separately from the filtered decision."""
    box = layout.box()
    peak = check["spread"]
    first, second = check["first_only"], check["second_only"]
    frame = check["first_mismatch"]
    box.label(text=ui("Repeat · raw difference", "两遍复测 · 原始差值"))
    if peak["value"] > 0:
        box.label(text=endpoint(peak))
        box.operator("motion_delta.frame", icon="PLAY",
                     text=f"{peak['value']:.6g} BU  →  {peak['frame']}").frame = peak["frame"]
    else:
        box.label(text=ui("Identical samples", "两遍采样一致"))
    if frame is not None:
        box.label(text=ui(f"Only 1st: {first} · only 2nd: {second}",
                          f"仅首遍 {first} 帧 · 仅复测 {second} 帧"))
        box.operator("motion_delta.frame", icon="PLAY",
                     text=ui(f"First disagreement: {frame}",
                             f"首次判断不同 · 第 {frame} 帧")).frame = frame
    else:
        box.label(text=ui("Same filtered frames", "筛选出的帧一致"))
    if frame is not None or peak["value"] > prefs.tolerance:
        box.label(text=ui("Check rig and tolerance", "请核对骨架求值和容差"), icon="INFO")
    box.label(text=ui("Results below use pass 1", "下方保留首遍结果"))


def draw_runs(layout, prefs, scope):
    runs = scope["intervals"]
    box = layout.box()
    space = ui("World", "世界坐标") if prefs.space == "world" else ui("Aligned", "对齐后")
    n = len(runs)
    box.label(text=ui(f"{space} · {n} intervals", f"{space} · 超差 {n} 段"))
    tol = f"{prefs.tolerance:.6g}"
    box.label(text=ui(f"> {tol} BU for ≥ {prefs.duration} frames",
                      f"> {tol} BU，连续 ≥ {prefs.duration} 帧"))
    if not n:
        box.label(text=ui("No intervals match the filter", "没有符合筛选条件的区间"))
        return
    i = prefs.page * PAGE_SIZE
    for run in runs[i : i + PAGE_SIZE]:
        a, b, p = run["first"], run["last"], run["peak"]
        label = f"{a}–{b}" if a != b else str(a)
        box.label(text=f"{label}  ·  {endpoint(p)}")
        box.operator("motion_delta.frame", icon="PLAY",
                     text=f"{p['value']:.6g} BU  →  {p['frame']}").frame = p["frame"]
    if n > PAGE_SIZE:
        row = box.row(align=True)
        if i:
            row.operator("motion_delta.page", text="", icon="TRIA_LEFT").index = prefs.page - 1
        row.label(text=f"{prefs.page + 1} / {(n + PAGE_SIZE - 1) // PAGE_SIZE}")
        if i + PAGE_SIZE < n:
            row.operator("motion_delta.page", text="", icon="TRIA_RIGHT").index = prefs.page + 1


def draw_result(layout, context, prefs):
    scope = selected(context)
    result = cache["result"]
    start, end = result["span"]
    layout.label(text=ui(f"Last scan {start}–{end} · rescan edits",
                         f"上次对比 {start}–{end} · 编辑后请重测"), icon="INFO")
    fit = result["reference"]
    if fit is not None:
        f, n, total = fit["frame"], fit["within"], fit["total"]
        layout.label(text=ui(f"Frame {f} · {n}/{total} fit shift",
                             f"参考帧 {f} · {n}/{total} 端点符合平移"))
        if 2 * n <= total:
            layout.label(text=ui("Check the reference or shift", "建议核对参考帧或平移量"),
                         icon="INFO")
    else:
        layout.label(text=ui("Known shift applied", "已扣除指定平移"))
    layout.prop(prefs, "focus", text=ui("Inspect", "查看"))
    if scope["repeat"]:
        draw_replay(layout, prefs, scope["repeat"])
    draw_runs(layout, prefs, scope)
    stats = scope.get("stats", scope)
    box = layout.box()
    box.label(text=ui("Peaks before filtering", "未经筛选的峰值"))
    for key, title in (("world", ui("World", "世界坐标")), ("adjusted", ui("Aligned", "对齐后"))):
        p = stats[key]
        box.label(text=f"{title}  ·  {p['value']:.6g} BU")
        if can_jump(result, p):
            f = p["frame"]
            box.label(text=endpoint(p))
            box.operator("motion_delta.frame", text=ui(f"Go to frame {f}", f"回看第 {f} 帧")).frame = f
    key = prefs.space
    box = layout.box()
    if prefs.focus == "ALL":
        f = context.scene.frame_current
        if start <= f <= end:
            row = result["frames"][f - start]
            box.label(text=ui(f"Frame {f} · all bones", f"第 {f} 帧 · 全部骨骼"))
            box.label(text=f"{row[key]['value']:.6g} BU  ·  {endpoint(row[key])}")
            box.label(text=f"RMS  {row[key + '_rms']:.6g} BU")
        else:
            box.label(text=ui("Frame outside last scan", "当前帧不在上次扫描范围内"))
    else:
        first = 2 * int(prefs.focus)
        box.label(text=ui("Endpoint peaks", "骨骼端点峰值"))
        for p in result["points"][first:first+2]:
            tip = p[key]
            box.label(text=f"{endpoint(tip)}  ·  {tip['value']:.6g} BU")
        box.label(text=f"RMS  {stats[key + '_rms']:.6g} BU")
    box = layout.box()
    box.label(text=ui("Subtracted shift · world BU", "扣除的平移 · 世界坐标 BU"))
    for axis, amount in zip("XYZ", result["shift"]):
        box.label(text=f"{axis}    {amount:+.7g}")


class MD_PT_review(bpy.types.Panel):
    bl_label = "Motion Delta"
    bl_category = "Motion Delta"
    bl_region_type = "UI"
    bl_space_type = "VIEW_3D"

    def draw(self, context):
        layout = self.layout
        prefs = context.window_manager.motion_delta
        layout.prop(prefs, "language", text=ui("Language", "语言"))
        sc = context.scene
        if not cache:
            layout.label(text=ui("Select bones in Pose Mode", "在姿态模式选骨，记录后再编辑"))
            layout.label(text=ui(f"Scene frames {sc.frame_start}–{sc.frame_end}",
                                 f"扫描场景 {sc.frame_start}–{sc.frame_end} 帧"))
            try:
                require_node()
            except ValueError as e:
                layout.label(text=str(e), icon="ERROR")
                return
            layout.operator("motion_delta.record", text=ui("Record baseline", "记下原动作"),
                            icon="PINNED")
            layout.label(text=ui("Positions only · no restore", "仅记录端点，不能还原动作"))
            return
        layout.label(text=f"{cache['rig']}  ·  {cache['start']}–{cache['end']}")
        n = len(cache["names"])
        layout.label(text=ui(f"{n} bones · in memory", f"已记录 {n} 根骨骼 · 临时保存"))
        try:
            guard(context)
            draw_setup(layout, prefs)
            layout.operator("motion_delta.compare", icon="VIEWZOOM",
                            text=ui("Compare motion", "对比当前动作")).preview = False
            if sc.use_preview_range:
                bounds = f"{sc.frame_preview_start}–{sc.frame_preview_end}"
                layout.operator("motion_delta.compare",
                                text=ui("Compare preview ", "仅对比预览段 ") + bounds).preview = True
            if "result" in cache:
                draw_result(layout, context, prefs)
        except ValueError as e:
            layout.label(text=str(e), icon="INFO")
        layout.operator("motion_delta.clear", text=ui("Clear recording", "清除临时记录"),
                        icon="TRASH")


classes = (MD_Settings, MD_OT_record, MD_OT_compare, MD_OT_frame, MD_OT_page,
           MD_OT_clear, MD_PT_review)


def register():
    reset()
    for c in classes:
        bpy.utils.register_class(c)
    bpy.types.WindowManager.motion_delta = PointerProperty(type=MD_Settings, options=TEMP)
    bpy.app.handlers.load_pre.append(reset)


def unregister():
    if reset in bpy.app.handlers.load_pre:
        bpy.app.handlers.load_pre.remove(reset)
    reset()
    del bpy.types.WindowManager.motion_delta
    for c in reversed(classes):
        bpy.utils.unregister_class(c)
