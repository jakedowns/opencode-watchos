#!/usr/bin/env python3
"""Triage an OpenCode Watch crash report.

    scripts/watch-crash.py                 # analyse the newest local .ips
    scripts/watch-crash.py --all           # one line per crash, newest first
    scripts/watch-crash.py --pull          # copy systemCrashLogs off the Watch first
    scripts/watch-crash.py --archive       # keep this build's binaries for future symbols
    scripts/watch-crash.py --file X.ips    # analyse a specific report

Device reports do not carry symbols. We symbolise app frames with `atos`
against the matching dylib, looked up by UUID in ref/symbols/<uuid>/ and then
the build directories. System frames are not symbolised offline; the stack
shape and the faulting queue are enough to classify the common traps.
"""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WATCH_UDID = "00008310-001A21510E43601E"
PULL_DIR = ROOT / "shots" / "watch-crashes-pull"
SYMBOLS = ROOT / "ref" / "symbols"

SEARCH_DIRS = [
    Path.home() / "Library" / "Logs" / "DiagnosticReports",
    PULL_DIR,
    ROOT / "shots" / "watch-crashes2",
    ROOT / "shots" / "watch-crashes",
    ROOT / "shots",
]

BUILD_GLOBS = [
    "build-device/Build/Products/Debug-iphoneos/OpenCode Watch.app/Watch/OCWatch.app",
    "build-device/Build/Products/Debug-watchos/OCWatch.app",
    "build-watchsim/Build/Products/Debug-watchsimulator/OCWatch.app",
    "build/Build/Products/Debug-watchsimulator/OCWatch.app",
]


def run(cmd: list[str]) -> str:
    try:
        return subprocess.run(cmd, capture_output=True, text=True).stdout
    except Exception:
        return ""


def newest_report() -> Path | None:
    files: list[Path] = []
    for d in SEARCH_DIRS:
        if d.is_dir():
            files += [p for p in d.glob("*.ips") if "OCWatch" in p.name or "OpenCode" in p.name]
    if not files:
        return None
    return max(files, key=lambda p: p.stat().st_mtime)


def load(path: Path) -> dict:
    raw = path.read_text(errors="replace")
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        head, _, body = raw.partition("\n")
        try:
            json.loads(head)  # the leading header line, ignored
        except json.JSONDecodeError:
            pass
        return json.loads(body)


def uuid_bytes(value: str) -> str:
    return value.replace("-", "").lower()


def find_binary(uuid: str, name: str) -> Path | None:
    """Locate a Mach-O with this UUID: archived first, then any build dir."""
    short = uuid_bytes(uuid)
    if SYMBOLS.is_dir():
        for candidate in SYMBOLS.rglob("*"):
            if candidate.is_file() and candidate.name in (name, name + ".debug.dylib"):
                out = run(["dwarfdump", "--uuid", str(candidate)])
                if short in uuid_bytes(out):
                    return candidate
    for base in BUILD_GLOBS:
        app = ROOT / base
        if not app.is_dir():
            continue
        for candidate in app.glob("**/*"):
            if not candidate.is_file() or candidate.suffix not in ("", ".dylib"):
                continue
            if name not in candidate.name:
                continue
            out = run(["dwarfdump", "--uuid", str(candidate)])
            if short in uuid_bytes(out):
                return candidate
    return None


def symbolise(binary: Path, arch: str, base: int, offsets: list[int]) -> dict[int, str]:
    if not offsets:
        return {}
    addrs = [hex(base + off) for off in offsets]
    out = run(["atos", "-o", str(binary), "-arch", arch, "-l", hex(base)] + addrs)
    lines = [line.strip() for line in out.splitlines()]
    return {off: (lines[i] if i < len(lines) else "?") for i, off in enumerate(offsets)}


def classify(frames: list[str], images: list[dict], exception: str) -> str:
    joined = " ".join(frames)
    if "dispatch_assert_queue_fail" in joined or "_swift_task_checkIsolatedSwift" in joined:
        if "PhoneRelay" in joined:
            return "KNOWN: WatchConnectivity reply handler ran as a @MainActor closure (pre-e8605c6 build)"
        return "KNOWN SHAPE: actor-isolation assert on a background queue (pre-e8605c6 build)"
    if "EXC_BREAKPOINT" in exception and any("WatchConnectivity" == i.get("name") for i in images):
        return "LIKELY: same WatchConnectivity/actor trap (app frames need symbols to confirm)"
    if "EXC_RESOURCE" in exception:
        return "Memory/resource limit, not a logic trap"
    return "UNCLASSIFIED: new signature, read the frames"


def analyse(path: Path, verbose: bool = True) -> None:
    report = load(path)
    print(f"file      {path}")
    print(f"captured  {report.get('captureTime') or report.get('timestamp')}")
    bundle = report.get("bundleInfo") or {}
    version = bundle.get("CFBundleShortVersionString", "?")
    build = bundle.get("CFBundleVersion", "?")
    print(f"build     {version} ({build})  {bundle.get('CFBundleIdentifier', '?')}")
    osv = report.get("osVersion") or {}
    print(f"os        {osv.get('train', '?')} {osv.get('build', '')}")
    exc = report.get("exception") or {}
    print(f"exception {exc.get('type')} {exc.get('signal') or ''} {exc.get('codes', '')}")

    images = report.get("usedImages") or []
    threads = report.get("threads") or []
    index = report.get("faultingThread")
    if not isinstance(index, int) or index >= len(threads):
        print("no faulting thread in report")
        return
    thread = threads[index]
    print(f"thread    {index} · {thread.get('queue') or thread.get('name') or 'unnamed'}")

    names: dict[int, str] = {}
    for i, image in enumerate(images):
        names[i] = image.get("name") or f"image{i}"

    frames: list[str] = []
    for frame in (thread.get("frames") or [])[:28]:
        image_index = frame.get("imageIndex")
        name = names.get(image_index, "?")
        offset = frame.get("imageOffset")
        text = frame.get("symbol") or f"{name}+{offset}"
        frames.append(text)
        if verbose:
            print(f"  {name:<24} {offset!s:>10}  {text}")

    # Symbolise the app's own frames with the matching binary.
    app_indices = [i for i, image in enumerate(images) if (image.get("name") or "").startswith(("OCWatch", "OpenCode"))]
    print("app images")
    for i in app_indices:
        image = images[i]
        print(f"  {image.get('name')}  uuid {image.get('uuid')}  arch {image.get('arch')}")
    if app_indices:
        image = images[app_indices[-1]]
        binary = find_binary(image.get("uuid", ""), Path(image.get("name", "")).stem)
        if not binary:
            print("  no local binary for this UUID — app frames cannot be symbolised")
            print("  (run --archive on every build you install, so future logs can be)")
        else:
            base = image.get("base", 0)
            if isinstance(base, str):
                base = int(base, 16)
            offsets = [f["imageOffset"] for f in (thread.get("frames") or []) if f.get("imageIndex") == app_indices[-1]]
            symbols = symbolise(binary, image.get("arch", "arm64_32"), base, offsets)
            print(f"  symbolised with {binary.relative_to(ROOT) if str(binary).startswith(str(ROOT)) else binary}")
            for offset, line in symbols.items():
                print(f"    {offset:>10}  {line}")

    print()
    print("verdict   " + classify(frames, images, str(exc.get("type"))))


def archive() -> None:
    """Keep the dylibs and dSYMs of the current build, keyed by UUID."""
    SYMBOLS.mkdir(parents=True, exist_ok=True)
    saved = 0
    for base in BUILD_GLOBS[:2]:
        app = ROOT / base
        if not app.is_dir():
            continue
        info = app / "Info.plist"
        build = "?"
        if info.is_file():
            with info.open("rb") as handle:
                try:
                    build = plistlib.load(handle).get("CFBundleVersion", "?")
                except Exception:
                    pass
        for name in ("OCWatch", "OCWatch.debug.dylib"):
            binary = app / name
            if not binary.is_file():
                continue
            out = run(["dwarfdump", "--uuid", str(binary)])
            for line in out.splitlines():
                parts = line.split()
                if len(parts) < 2:
                    continue
                uuid = parts[1]
                target = SYMBOLS / uuid / binary.name
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(binary, target)
                (SYMBOLS / uuid / "build.txt").write_text(f"{build}\n{base}\n{name}\n")
                saved += 1
    print(f"archived {saved} binaries under {SYMBOLS}")


def pull() -> None:
    PULL_DIR.mkdir(parents=True, exist_ok=True)
    out = run(["xcrun", "devicectl", "device", "copy", "from", "--device", WATCH_UDID,
               "--domain-type", "systemCrashLogs", "--source", ".", "--destination", str(PULL_DIR)])
    print(out.strip() or "copy finished")
    found = sorted(PULL_DIR.glob("*.ips"), key=lambda p: p.stat().st_mtime, reverse=True)
    print(f"{len(found)} reports in {PULL_DIR.relative_to(ROOT)}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--file", type=Path)
    parser.add_argument("--pull", action="store_true")
    parser.add_argument("--archive", action="store_true")
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args()

    if args.archive:
        archive()
    if args.pull:
        pull()
    if args.archive or args.pull:
        return 0

    if args.all:
        files = []
        for d in SEARCH_DIRS:
            if d.is_dir():
                files += [p for p in d.glob("*.ips") if "OCWatch" in p.name]
        for path in sorted(set(files), key=lambda p: p.stat().st_mtime, reverse=True):
            try:
                report = load(path)
            except Exception:
                continue
            bundle = report.get("bundleInfo") or {}
            exc = report.get("exception") or {}
            print(f"{report.get('captureTime', '?'):<34} {bundle.get('CFBundleShortVersionString', '?')} ({bundle.get('CFBundleVersion', '?')})  {exc.get('type')}  {path.name}")
        return 0

    path = args.file or newest_report()
    if not path:
        print("no crash report found — run --pull once the Watch is in range")
        return 1
    analyse(path, verbose=not args.quiet)
    return 0


if __name__ == "__main__":
    sys.exit(main())