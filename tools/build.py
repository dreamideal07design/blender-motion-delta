# SPDX-License-Identifier: GPL-3.0-or-later
"""Build the JS bridge and package a Blender extension using the standard library."""

import hashlib
import os
import shutil
import subprocess
import tomllib
import zipfile
from argparse import ArgumentParser
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ADDON = ROOT / "addon"
SOURCES = (
    "moon.mod",
    "moon.pkg",
    "repeat.mbt",
    "repeat_test.mbt",
    "samples.mbt",
    "samples_test.mbt",
    "reference.mbt",
    "reference_test.mbt",
    "groups.mbt",
    "groups_test.mbt",
    "properties_test.mbt",
    "intervals.mbt",
    "intervals_test.mbt",
    "profile.mbt",
    "profile_test.mbt",
    "alignment.mbt",
    "alignment_test.mbt",
    "delta.mbt",
    "result.mbt",
    "delta_test.mbt",
    "delta_wbtest.mbt",
    "bindings/js/moon.pkg",
    "bindings/js/export.mbt",
    "bindings/js/review.mbt",
    "bindings/js/review_test.mbt",
    "tools/build.py",
)
RUNTIME = (
    "__init__.py",
    "bridge.py",
    "runner.mjs",
    "delta.mjs",
    "blender_manifest.toml",
    "README.md",
)


def core_dir():
    """Find the license and notices from the installed MoonBit standard library."""
    moon_home = os.getenv("MOON_TOOLCHAIN_ROOT") or os.getenv("MOON_HOME")
    if moon_home:
        home = Path(moon_home)
    else:
        home = Path(shutil.which("moon")).resolve().parents[1]
    return home / "lib" / "core"


def build_js():
    subprocess.run(
        [
            "moon",
            "build",
            "bindings/js",
            "--target",
            "js",
            "--release",
            "--frozen",
            "--deny-warn",
        ],
        cwd=ROOT,
        check=True,
    )
    ADDON.mkdir(exist_ok=True)
    generated = ROOT / "_build/js/release/build/bindings/js/js.js"
    shutil.copyfile(generated, ADDON / "delta.mjs")


def package():
    manifest = tomllib.loads((ADDON / "blender_manifest.toml").read_text("utf-8"))
    version = manifest["version"]
    if (
        f'version = "{version}"'
        not in (ROOT / "moon.mod").read_text("utf-8").splitlines()
    ):
        raise ValueError("Please align moon.mod and blender_manifest.toml versions")
    archive = ROOT / "dist" / f"{manifest['id']}-{version}.zip"
    archive.parent.mkdir(exist_ok=True)
    files = {name: ADDON / name for name in RUNTIME}
    files.update({f"sources/{name}": ROOT / name for name in SOURCES})
    files["LICENSE.txt"] = ROOT / "LICENSE"
    for name in ("LICENSE", "NOTICE"):
        files[f"licenses/moonbit-core-{name}.txt"] = core_dir() / name

    # Explicit paths prevent accidental inclusion of user files and caches.
    # Fixed ZIP metadata and LF endings keep repeated builds comparable.
    data = {
        name: path.read_bytes().replace(b"\r\n", b"\n") for name, path in files.items()
    }
    with zipfile.ZipFile(archive, "w") as bundle:
        for name in sorted(data):
            entry = zipfile.ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            bundle.writestr(entry, data[name], compress_type=zipfile.ZIP_DEFLATED)
    print(archive.relative_to(ROOT), hashlib.sha256(archive.read_bytes()).hexdigest())
    return archive


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument(
        "--core-only", action="store_true", help="Only build addon/delta.mjs"
    )
    args = parser.parse_args()
    build_js()
    if not args.core_only:
        package()
