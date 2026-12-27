# Motion Delta · 改前改后

[English walkthrough](https://github.com/dreamideal07design/blender-motion-delta) · [中文操作](https://github.com/dreamideal07design/blender-motion-delta/blob/main/docs/zh.md)

Use Blender 5.2 with Node.js 24 on PATH. The bundled MoonBit analysis runs locally. It needs no npm packages. Restart Blender after installing Node.

1. Save a copy. Select 1–32 bones in Pose Mode. Press N in the 3D Viewport, then choose **Motion Delta → Record baseline**.
2. Edit the motion on the same rig. Click **Compare motion**, or set a timeline preview range and click **Compare preview**.
3. Inspect the world and aligned peaks. Each interval button jumps to its largest displacement. **Inspect** switches between all bones and one bone without resampling.
4. In **Alignment & filters**, set a tolerance in Blender units, minimum duration, reference frame and shift method. Compare again after changing settings or editing the animation.
5. Verify the shift. The default is the mean displacement on the first scanned frame. If only a few endpoints changed there, try the median per axis. You can also use a trusted head or tail, or an explicitly intended XYZ translation.
6. Enable **Repeat current scan** to check unstable rigs. An extra pass reports raw differences and frames flagged by only one pass. Both passes share the baseline. The list keeps the first result.

One recording stays in memory until cleared or the file is reloaded. It cannot restore edits. Keep the scene, frame range, layer, FPS and bone names unchanged. Maximum 3,001 frames and 50,000 bone-frames. Only integer-frame endpoint displacement is measured. Axial twist, subframe changes and deformation can be missed. Sampling can run frame-change handlers.

## 中文速查

需要 Blender 5.2 和本机 PATH 可用的 Node.js 24。先另存副本。姿态模式选择骨骼，三维视口按 N，打开 **Motion Delta**，顶部可切换语言。

- 编辑前点 **记下原动作**，编辑后点 **对比当前动作**。可单独对比时间线预览段。
- “查看”可切换全部骨骼和单根骨骼。区间按钮会跳到该段偏移最大的一帧。
- 在“对齐和筛选”里选平移基准、容差和最少连续帧数。默认扣除扫描首帧的平均位移。若参考帧也有局部改动，可用各轴中位数、指定骨骼头尾或已知平移。修改动作或参数后请重测。
- 若没有改动却测到偏移，可勾选“复测当前动作”。多采一遍当前动作，查看两遍原始差值和只有一遍超差的帧。区间列表仍保留首遍结果。
- 插件只记录整数帧上的端点位置，无法恢复动画。清除记录或重新打开文件后需重新记录。只将数值和设置交给本机进程计算。

## License and sources

GPL-3.0-or-later. See `LICENSE.txt` in the ZIP. Corresponding MoonBit sources and upstream notices are in `sources/` and `licenses/`. From the extracted ZIP run `python sources/tools/build.py --core-only` with the pinned MoonBit toolchain to rebuild `sources/addon/delta.mjs`. Compare that file to the bundled `delta.mjs`.
