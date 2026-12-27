# SPDX-License-Identifier: GPL-3.0-or-later
"""Run local checks. Pass --blender PATH for an isolated, offline Blender test."""

import os
import shutil
import subprocess
import sys
import tempfile
import tomllib
import zipfile
from argparse import ArgumentParser
from pathlib import Path

import build


def run(*args, **kwargs):
    print("+", *args, flush=True)
    return subprocess.run(args, cwd=build.ROOT, check=True, **kwargs)


def check_api():
    paths = [
        build.ROOT / name
        for name in ("pkg.generated.mbti", "bindings/js/pkg.generated.mbti",
                     "examples/review/pkg.generated.mbti", "examples/paths/pkg.generated.mbti")
    ]
    saved = [path.read_bytes() for path in paths]
    run("moon", "info", "--frozen")
    if saved != [path.read_bytes() for path in paths]:
        raise RuntimeError(
            "Public interfaces changed. Review and commit the updated .mbti files."
        )


def check_example(library):
    expected = [
        "A  world=0.625  adjusted=0.125  runs=2",
        "   frames 2..2  peak=0.125 at frame 2, point 1",
        "   frames 5..6  peak=0.0625 at frame 5, point 1",
        "B  world=0.625  adjusted=0  runs=0",
    ]
    result = run(
        "moon", "-C", library, "run", "examples/review", "--frozen", "--deny-warn",
        stdout=subprocess.PIPE, encoding="utf-8",
    )
    if result.stdout.splitlines() != expected:
        raise RuntimeError("Unexpected quickstart output: " + result.stdout)
    paths = run(
        "moon", "-C", library, "run", "examples/paths", "--frozen", "--deny-warn",
        stdout=subprocess.PIPE, encoding="utf-8",
    )
    if paths.stdout.splitlines() != ["Amber tail  frame=67  offset=0.113985 BU"]:
        raise RuntimeError("Unexpected motion path result: " + paths.stdout)


def check_consumer(archive=None):
    """Use the packaged library in a second module, without contacting Mooncakes."""
    manifest = tomllib.loads((build.ROOT / "moon.mod").read_text("utf-8"))
    name, version = manifest["name"], manifest["version"]
    with tempfile.TemporaryDirectory() as td:
        root = Path(td)
        if archive is None:
            run("moon", "package", "--frozen", "--target-dir", root / "output")
            (archive,) = (root / "output/publish").glob("*.zip")
        expected = {item for item in build.SOURCES if not item.startswith("tools/")}
        expected.update(
            {
                "LICENSE",
                "README.md",
                "pkg.generated.mbti",
                "bindings/js/pkg.generated.mbti",
                "examples/review/moon.pkg",
                "examples/review/main.mbt",
                "examples/review/pkg.generated.mbti",
                "examples/paths/moon.pkg",
                "examples/paths/main.mbt",
                "examples/paths/pkg.generated.mbti",
            }
        )
        with zipfile.ZipFile(archive) as package:
            actual = package.namelist()
            if sorted(actual) != sorted(expected):
                raise RuntimeError(
                    f"Library archive mismatch. Missing {sorted(expected - set(actual))}, "
                    f"unexpected {sorted(set(actual) - expected)}, "
                    f"duplicate entries {len(actual) - len(set(actual))}."
                )
            package.extractall(root / "library")

        published = tomllib.loads((root / "library/moon.mod").read_text("utf-8"))
        if published["name"] != name or published["version"] != version:
            raise RuntimeError("Library does not match the checked-out version")
        check_example(root / "library")
        client = root / "client"
        client.mkdir()
        # Run the actual README instructions. Write only the three known files.
        readme = (root / "library/README.md").read_text("utf-8")
        for file in ("moon.mod", "moon.pkg", "main.mbt"):
            marker = f"**`client/{file}`**"
            if readme.count(marker) != 1:
                raise RuntimeError(f"Missing or repeated README example {file}")
            fence = readme.split(marker)[1].split("```", 2)
            source = fence[1].split("\n", 1)[1]
            (client / file).write_text(source, encoding="utf-8")
        dependency = f'"{name}@{version}"'
        if dependency not in (client / "moon.mod").read_text("utf-8"):
            raise RuntimeError("README dependency does not match the package")
        run("moon", "-C", root, "work", "init", "library", "client")
        for target in ("wasm-gc", "js", "wasm"):
            result = run(
                "moon", "-C", root, "run", "client", "--frozen", "--deny-warn",
                "--target", target, stdout=subprocess.PIPE, encoding="utf-8",
            )
            if result.stdout.splitlines() != ["frame=1 point=0 offset=5"]:
                raise RuntimeError(f"README client failed on {target}: " + result.stdout)
        checks = client / "checks"
        checks.mkdir()
        (checks / "moon.pkg").write_text(
            f'import {{ "{name}", }} for "test"\n', encoding="utf-8",
        )
        (checks / "client_test.mbt").write_text(
            """test "consume the packaged library" {
  guard @motion_delta.analyze([0,0,0],[1,2,3],1) is Some(result) else {
    abort("invalid input")
  }
  assert_true(result.shift == (1.0,2.0,3.0) && result.adjusted.value == 0)
}

test "use grouped summaries from a separate module" {
  let a = FixedArray::make(12, 0.0)
  let b = a.copy()
  b[4] = 3
  guard @motion_delta.grouped_profile(a, b, 4, group_size=2,
      alignment=Median(frame=0)) is Ok(report) else { abort("groups") }
  guard report.full.reference is Some(fit) else { abort("reference") }
  assert_true(fit.within(tolerance=0) == Ok(3))
  assert_true(report.groups[1].intervals(tolerance=0) == Ok([]))
  assert_true(report.groups[0].stats.adjusted.value == 3)
}
""",
            encoding="utf-8",
        )
        run("moon", "-C", root, "test", "client/checks", "--frozen", "--deny-warn")


def check_zip(archive, *, rebuild=True):
    """Run both transport suites against files taken only from this bundle."""
    expected = set(build.RUNTIME) | {
        "LICENSE.txt",
        "licenses/moonbit-core-LICENSE.txt",
        "licenses/moonbit-core-NOTICE.txt",
    }
    expected.update(f"sources/{name}" for name in build.SOURCES)
    with tempfile.TemporaryDirectory() as td:
        with zipfile.ZipFile(archive) as bundle:
            if (
                sorted(bundle.namelist()) != sorted(expected)
                or bundle.testzip() is not None
            ):
                raise RuntimeError("Unexpected extension archive contents")
            bundle.extractall(Path(td) / "addon")
        root = Path(td) / "addon"
        for script in root.glob("*.py"):
            compile(script.read_bytes(), script.name, "exec")
        bundled = tomllib.loads((root / "blender_manifest.toml").read_text("utf-8"))
        local = tomllib.loads((build.ADDON / "blender_manifest.toml").read_text("utf-8"))
        if (bundled["id"], bundled["version"]) != (local["id"], local["version"]):
            raise RuntimeError("Extension does not match the checked-out version")
        # Keep the test suite's relative imports. Never fall back to a local build.
        for file in ("tools/runner.test.mjs", "tools/bridge_test.py", "docs/develop.md"):
            destination = Path(td) / file
            destination.parent.mkdir(exist_ok=True)
            shutil.copyfile(build.ROOT / file, destination)
        run("node", "--test", Path(td) / "tools/runner.test.mjs")
        run(sys.executable, Path(td) / "tools/bridge_test.py")
        if not rebuild:
            return
        run(sys.executable, root / "sources/tools/build.py", "--core-only")
        if (root / "sources/addon/delta.mjs").read_bytes().replace(b"\r\n", b"\n") != (
            root / "delta.mjs"
        ).read_bytes():
            raise RuntimeError("Rebuilt JS differs from the packaged JS")


def check_blender(exe, archive):
    with tempfile.TemporaryDirectory() as td:
        tmp = Path(td).resolve()
        env = os.environ.copy()
        for key in ("RESOURCES", "CONFIG", "SCRIPTS", "EXTENSIONS", "DATAFILES"):
            env[f"BLENDER_USER_{key}"] = str(tmp / key.lower())
        env.update(TEMP=td, TMP=td, TMPDIR=td, PYTHONUTF8="1")
        base = [
            exe,
            "--background",
            "--factory-startup",
            "--disable-autoexec",
            "--offline-mode",
            "-t",
            "3",
        ]
        extension = [*base, "--command", "extension"]
        run(*extension, "validate", archive, env=env)
        repos = run(
            *extension, "repo-list", env=env, capture_output=True, encoding="utf-8"
        )
        if str(tmp / "extensions/user_default") not in repos.stdout:
            raise RuntimeError(
                "No temporary extension repository. Stopping before installation."
            )
        run(
            *extension,
            "install-file",
            "--no-prefs",
            "-r",
            "user_default",
            archive,
            env=env,
        )
        # Bake independent motion paths in a separate process without loading
        # the extension. Never write the source .blend or the user's preferences.
        reference = tmp / "motion-paths.csv"
        run(
            *base, "examples/Probe.blend", "--python-exit-code", "1",
            "--python", "examples/probe_paths.py", "--", reference, env=env,
        )
        run(
            *base,
            "examples/Probe.blend",
            "--python-exit-code",
            "1",
            "--python",
            "tools/blender_test.py",
            "--",
            reference,
            env=env,
        )


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--blender", help="Path to the Blender 5.2 executable")
    archive = parser.add_mutually_exclusive_group()
    archive.add_argument(
        "--extension-zip", type=Path, help="Test this trusted extension ZIP without recompiling it"
    )
    archive.add_argument(
        "--library-zip", type=Path, help="Run the examples and consumer against a trusted library ZIP"
    )
    args = parser.parse_args()
    if args.library_zip:
        if args.blender:
            parser.error("--library-zip cannot be combined with --blender")
        check_consumer(args.library_zip.resolve(strict=True))
        print("Packaged library checks passed.")
        sys.exit(0)
    if args.extension_zip:
        artifact = args.extension_zip.resolve(strict=True)
        check_zip(artifact, rebuild=False)
        if args.blender:
            check_blender(args.blender, artifact)
        print("Packaged extension checks passed.")
        sys.exit(0)
    run("moon", "version", "--all")
    run("node", "--version")
    run("moon", "fmt", "--check")
    check_api()
    for target in ("wasm-gc", "js", "wasm"):
        run("moon", "check", "--target", target, "--frozen", "--deny-warn")
        run("moon", "build", "--target", target, "--frozen", "--deny-warn")
        run("moon", "test", "--target", target, "--frozen", "--deny-warn")
    check_consumer()
    build.build_js()
    artifact = build.package()
    check_zip(artifact)
    if args.blender:
        check_blender(args.blender, artifact)
    print("All requested checks passed.")
