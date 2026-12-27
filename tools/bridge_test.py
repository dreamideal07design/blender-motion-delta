# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the installed transport protocol without importing Blender."""

from importlib.util import module_from_spec, spec_from_file_location
import json
import os
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = spec_from_file_location("bridge", ROOT / "addon/bridge.py")
bridge = module_from_spec(spec)
spec.loader.exec_module(bridge)
OPTIONS = {"group_size": 2, "tolerance": 0.01}


class TransportTests(unittest.TestCase):
    def test_frame_numbers_and_privacy(self):
        before = [0] * 60
        after = before.copy()
        after[9] = after[4*12 + 9] = 3
        after[2*12] = 5
        names = ["Arm.001", "Bône / 手腕"]
        with patch.dict(os.environ, {"NODE_OPTIONS": "--not-a-node-option",
                                     "NODE_PATH": "unused"}), \
                patch.object(bridge.subprocess, "run", wraps=subprocess.run) as child:
            result = bridge.measure(before, after, names, -2, dict(OPTIONS, frame=1))
        call = child.call_args.kwargs
        self.assertNotIn("NODE_OPTIONS", call["env"])
        self.assertNotIn("NODE_PATH", call["env"])
        self.assertFalse(call.get("shell", False))
        self.assertEqual(set(json.loads(call["input"])), {"a", "b", "points", "review"})
        for name in names:
            self.assertNotIn(name, str(json.loads(call["input"])))
        self.assertEqual(result["adjusted"]["frame"], 0)
        self.assertEqual([r["first"] for r in result["intervals"]], [-2, 0, 2])
        self.assertEqual([r["peak"]["frame"] for r in result["groups"][1]["intervals"]],
                         [-2, 2])
        self.assertEqual(result["frames"][-1]["adjusted"],
                         dict(frame=2, bone=names[1], tip=True, value=3))
        self.assertEqual(result["points"][0]["world"]["frame"], 0)

    def test_two_captures_share_the_scene_frame_offset(self):
        before = [0] * 36
        edit, again = before.copy(), before.copy()
        edit[9] = 0.125
        again[12 + 3] = 0.25
        opts = dict(OPTIONS, translation=[0,0,0])
        result = bridge.measure(before, edit, ["A", "B"], -2, opts, repeat=again)
        a, b = result["groups"]
        self.assertEqual(result["second_shift"], [0,0,0])
        self.assertEqual(result["repeat"]["first_mismatch"], -2)
        self.assertEqual(result["repeat"]["spread"], dict(frame=-1, bone="A", tip=True, value=0.25))
        self.assertEqual(a["repeat"]["first_mismatch"], -1)
        self.assertEqual(a["repeat"]["second_only"], 1)
        self.assertEqual(a["intervals"], [])
        self.assertEqual(b["repeat"]["first_only"], 1)
        self.assertEqual(b["intervals"][0]["first"], -2)

    def test_bad_report_cannot_point_to_another_bone_or_frame(self):
        before = [0] * 12
        after = [1] + [0] * 11
        opts = dict(OPTIONS, translation=[0,0,0])
        request = dict(a=before, b=after, points=4, review=opts, repeat=before)
        raw = subprocess.check_output(
            [bridge.engine(), str(ROOT / "addon/runner.mjs")],
            input=json.dumps(request), text=True,
        )
        for path, value in [
            (("summary", "world", "point"), -1),
            (("summary", "adjusted", "frame"), 1),
            (("summary", "world", "value"), float("nan")),
            (("points", 3, "adjusted", "point"), 2),
            (("groups", 0, "stats", "world", "point"), 2),
            (("groups", 0, "intervals", 0, "last"), 1),
            (("frames", 0, "world_rms"), -1),
            (("frames",), []),
            (("second_shift",), None),
            (("second_shift", 1), True),
            (("groups", 1, "repeat"), None),
            (("groups", 0, "repeat", "spread", "point"), 2),
            (("repeat", "spread", "frame"), 1),
            (("repeat", "first_mismatch"), None),
            (("repeat", "second_only"), 1),
            (("repeat", "first_only"), True),
        ]:
            report = json.loads(raw)
            node = report
            for key in path[:-1]:
                node = node[key]
            node[path[-1]] = value
            with self.subTest(path=path), self.assertRaises(ValueError):
                bridge.unpack(report, ["A", "B"], -2, 1)

    def test_maximum_frame_span_and_fragmented_intervals(self):
        # 48,016 bone-frames, within the add-on budget. Exercise large pipes.
        n = 3001
        names = [f"bone{i}" for i in range(16)]
        stride = 6 * len(names)
        a = [0.0] * (n * stride)
        b = a.copy()
        for f in range(0, n, 2):
            b[f * stride + stride - 1] = 3.0
        result = bridge.measure(a, b, names, 145, dict(OPTIONS, point=0), repeat=b)
        self.assertIsNone(result["repeat"]["first_mismatch"])
        self.assertEqual(result["repeat"]["spread"]["value"], 0)
        self.assertEqual(len(result["frames"]), n)
        self.assertEqual(len(result["intervals"]), 1501)
        self.assertEqual(result["groups"][-1]["intervals"], result["intervals"])
        self.assertEqual(result["intervals"][-1]["peak"],
                         dict(frame=3145, bone="bone15", tip=True, value=3))

    def test_relative_executables_and_rejected_requests(self):
        with patch.dict(os.environ, {"PATH": os.pathsep.join(["", ".", "node"])}):
            with self.assertRaises(FileNotFoundError):
                bridge.engine()
        with self.assertRaisesRegex(RuntimeError, "reference|Reference"):
            bridge.measure([0]*6, [0]*6, ["A"], 1, dict(OPTIONS, point=2))


if __name__ == "__main__":
    unittest.main()
