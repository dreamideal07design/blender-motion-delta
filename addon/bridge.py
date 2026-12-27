# SPDX-License-Identifier: GPL-3.0-or-later
"""Transport numeric samples to the local MoonBit module. No bpy dependency."""

import json
import math
import os
from pathlib import Path
import subprocess


def engine():
    # Never search the current project directory or an empty/relative PATH entry.
    for entry in os.get_exec_path():
        if not Path(entry).is_absolute():
            continue
        exe = Path(entry) / ("node.exe" if os.name == "nt" else "node")
        if exe.is_file() and os.access(exe, os.X_OK):
            return str(exe)
    raise FileNotFoundError("Node.js is missing from PATH")


def measure(a, b, names, start, options):
    """Names stay in this process. The core gets two points per recorded bone."""
    runner = Path(__file__).resolve().with_name("runner.mjs")
    env = {
        k: v for k, v in os.environ.items()
        if k.upper() not in ("NODE_PATH", "NODE_OPTIONS")
    }
    req = json.dumps(
        {"a": a, "b": b, "points": len(names) * 2, "review": options},
        allow_nan=False, separators=(",", ":"),
    )
    proc = subprocess.run(
        [engine(), str(runner)], cwd=runner.parent, env=env, input=req,
        encoding="utf-8", errors="replace", capture_output=True, timeout=30,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )
    if proc.returncode:
        raise RuntimeError("Motion Delta / Node.js: " + proc.stderr[:130])
    try:
        return unpack(json.loads(proc.stdout), names, start, len(a) // (6 * len(names)))
    except (ValueError, TypeError, KeyError, IndexError, OverflowError) as error:
        raise RuntimeError("Invalid Motion Delta report") from error


def unpack(report, names, start, count):
    """Translate back to scene frames and local names only after checking indices."""
    size = 2 * len(names)

    def require(condition):
        if not condition:
            raise ValueError("Invalid Motion Delta report")

    def peak(value, lo=0, hi=count - 1, first=0, last=size - 1):
        frame, point, amount = value["frame"], value["point"], value["value"]
        require(type(frame) is int and lo <= frame <= hi)
        require(type(point) is int and first <= point <= last)
        require(math.isfinite(amount) and amount >= 0)
        return dict(frame=start + frame, bone=names[point // 2], tip=bool(point % 2),
                    value=amount)

    def stats(row, **limits):
        result = {}
        for space in ("world", "adjusted"):
            result[space] = peak(row[space], **limits)
            key = space + "_rms"
            require(math.isfinite(row[key]) and row[key] >= 0)
            result[key] = row[key]
        return result

    def runs(items, **limits):
        require(isinstance(items, list))
        result = []
        previous = -2
        for item in items:
            lo, hi = item["first"], item["last"]
            require(type(lo) is type(hi) is int and previous + 1 < lo <= hi < count)
            result.append(dict(first=lo + start, last=hi + start,
                               peak=peak(item["peak"], lo, hi, **limits)))
            previous = hi
        return result

    require(len(report["frames"]) == count and len(report["points"]) == size)
    require(len(report["groups"]) == len(names))
    summary = report["summary"]
    require(len(summary["shift"]) == 3 and all(map(math.isfinite, summary["shift"])))
    fit = report["reference"]
    if fit is not None:
        require(type(fit["frame"]) is int and 0 <= fit["frame"] < count)
        require(type(fit["within"]) is int and 0 <= fit["within"] <= size)
        require(fit["total"] == size)
        fit = dict(fit, frame=fit["frame"] + start)
    groups = []
    for i, group in enumerate(report["groups"]):
        limits = dict(first=2*i, last=2*i+1)
        require((group["first_point"], group["last_point"]) == (2*i, 2*i+1))
        groups.append({
            "bone": names[i],
            "stats": stats(group["stats"], **limits),
            "intervals": runs(group["intervals"], **limits),
        })
    return {
        "shift": summary["shift"],
        "reference": fit,
        "world": peak(summary["world"]),
        "adjusted": peak(summary["adjusted"]),
        "frames": [stats(r, lo=i, hi=i) for i, r in enumerate(report["frames"])],
        "points": [stats(r, first=i, last=i) for i, r in enumerate(report["points"])],
        "groups": groups,
        "intervals": runs(report["intervals"]),
    }
