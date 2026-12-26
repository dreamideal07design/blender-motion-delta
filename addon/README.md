# Motion Delta · 改前改后

Compare the evaluated world positions of selected pose bone heads and tails on the same armature. The panel is in Simplified Chinese. Tested on Windows with Blender 5.2.3 and Node.js 24 on PATH. Quit and restart Blender if you have just installed Node.

1. Save a separate copy of the file. In Pose Mode select 1–32 bones. Press N in the 3D Viewport and choose 动作检查 → 改前改后 · 测量.
2. Choose 记下原动作 (Record) before editing. Keep the same scene, view layer, rig, bone names, frame rate and scene range.
3. Edit, then choose 对比当前动作 (Compare). Optionally set a timeline preview range and choose 仅对比预览段 to check only that part.
4. Read the first frame’s mean displacement and both peaks in Blender units (BU). 回看该帧 jumps to a reported peak. Compare again after edits. 清除临时记录 forgets the baseline.

The first peak includes world motion. The second subtracts one constant translation, estimated by averaging all endpoint displacements at the start of the comparison interval. Look at both if the first pose changed. A large value can be intentional.

Only integer frames are sampled. A maximum of 3,001 frames and 50,000 bone-frames applies to recording. Pure twist, interpolation between frames and skin deformation can be missed. Sampling steps the scene through frames and can run frame-change handlers. Test on a copy. Only one baseline is held in memory. Opening another file clears it. Clearing a record cannot undo edits.

A local Node process runs the bundled MoonBit build for comparison. It receives numeric samples via standard input. There is no upload or telemetry. No npm install is required.

## 中文速查

先另存副本，在姿态模式选中骨骼。3D 视图按 N 打开「动作检查」。修改前点「记下原动作」，修改后点「对比当前动作」。时间线上设置预览范围后可只对比那一段。每次编辑后请重新测量。

先看首帧平均位移的方向和大小，再看两项最大变化。第二项从每一帧扣去相同的位移量，取本次比较首帧各端点位移的平均值。若首帧姿态也变了，请同时看世界坐标读数。最大变化只提供复查位置，是否合理由你决定。

采样会切换帧，建议先用副本。只记录整数帧骨骼头尾，绕轴扭转、帧间变化和蒙皮变形可能看不到。仅存一份临时记录，打开其他文件后失效，不能用来恢复动画。需要本机 PATH 中可用的 Node.js。扩展不上传数据。

## License

GPL-3.0-or-later. See LICENSE.txt in the installation ZIP and LICENSE in the repository. The ZIP includes MoonBit source in sources/ and upstream notices in licenses/. From the extracted ZIP directory, run python sources/tools/build.py --core-only with the MoonBit toolchain on PATH. Compare sources/addon/delta.mjs to the bundled delta.mjs.
