#!/usr/bin/env python3
"""Compare the Android keyboard with same-state iOS screenshots, element by element.

    compare.py --ios DIR [--serial emulator-5554] [--out DIR] [--no-run]

DIR holds <state>.png, 1170x2532, from the iOS simulator. The device must be at
`wm size 1170x2532; wm density 480` with the debug APK and test APK built (they are
installed here). For every view and key the Android test reports, prints the shift
(dx, dy, pixels) that best aligns the iOS pixels with the Android ones and the mean
difference before it (0-255). Needs Pillow and numpy.
"""
import argparse, os, subprocess, sys
from pathlib import Path

import numpy as np
from PIL import Image

PACKAGE = "com.clothpath.typeball"
ROOT = Path(__file__).resolve().parent.parent
REACH = 8  # search radius, px


def capture(serial, out):
    adb = [os.path.expanduser(os.environ.get("ANDROID_HOME", "~/Library/Android/sdk")) + "/platform-tools/adb",
           "-s", serial]
    run = lambda *a: subprocess.run(adb + list(a), check=True, capture_output=True, timeout=240).stdout
    for apk in ("debug/app-debug.apk", "androidTest/debug/app-debug-androidTest.apk"):
        run("install", "--no-streaming", "-r", "-t", str(ROOT / "app/build/outputs/apk" / apk))
    # Otherwise the first full-screen window is shot under a dimming "viewing full screen" card.
    run("shell", "settings", "put", "secure", "immersive_mode_confirmations", "confirmed")
    run("shell", "run-as", PACKAGE, "rm", "-rf", "files/keyboard-shots")
    log = run("shell", "am", "instrument", "-w", "-e", "class",
              PACKAGE + ".keyboard.KeyboardScreenshotTest#everyState",
              PACKAGE + ".test/androidx.test.runner.AndroidJUnitRunner").decode()
    if "OK (" not in log:
        sys.exit(log)
    for name in run("shell", "run-as", PACKAGE, "ls", "files/keyboard-shots").decode().split():
        (out / name).write_bytes(run("exec-out", "run-as", PACKAGE, "cat", "files/keyboard-shots/" + name))


def load(path):
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.float32)


def align(ios, android, box):
    """(dx, dy, difference at rest): Android sits at iOS moved by (dx, dy)."""
    l, t, r, b = box
    h, w = android.shape[:2]
    l, t, r, b = max(l, REACH), max(t, REACH), min(r, w - REACH), min(b, h - REACH)
    if r - l < 4 or b - t < 4:
        return None
    a = android[t:b, l:r]
    rest = float(np.abs(a - ios[t:b, l:r]).mean())
    if a.std() < 4:  # featureless: a shift means nothing
        return None, None, rest
    # Gradients, so that a flat colour offset cannot steer the match.
    def edges(x):
        g = x.mean(axis=2)
        return np.stack([np.diff(g, axis=0)[:, :-1], np.diff(g, axis=1)[:-1, :]])
    e = edges(a)
    best = min((float(np.abs(e - edges(ios[t - dy:b - dy, l - dx:r - dx])).mean()), abs(dx) + abs(dy), dx, dy)
               for dy in range(-REACH, REACH + 1) for dx in range(-REACH, REACH + 1))
    return best[2], best[3], rest


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--ios", required=True, type=Path)
    parser.add_argument("--serial", default="emulator-5554")
    parser.add_argument("--out", type=Path, default=Path("/tmp/keyboard-compare"))
    parser.add_argument("--no-run", action="store_true", help="compare what is already in --out")
    parser.add_argument("-v", "--verbose", action="store_true", help="print every element, not only the shifted ones")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    if not args.no_run:
        capture(args.serial, args.out)

    shifted = 0
    for frames in sorted(args.out.glob("*.txt")):
        state = frames.stem
        reference = args.ios / f"{state}.png"
        if not reference.exists():
            print(f"{state}: no iOS shot")
            continue
        ios, android = load(reference), load(args.out / f"{state}.png")
        if ios.shape != android.shape:
            sys.exit(f"{state}: {ios.shape} != {android.shape}")
        rows = []
        for line in frames.read_text().splitlines():
            label, *box = line.split()
            found = align(ios, android, list(map(int, box)))
            if found:
                rows.append((label, *found))
        top = min((int(l.split()[2]) for l in frames.read_text().splitlines()), default=0)
        whole = np.abs(ios[top:] - android[top:]).mean()
        off = [r for r in rows if r[1] is not None and max(abs(r[1]), abs(r[2])) > 1]
        shifted += len(off)
        print(f"{state:13} mean {whole:5.2f}  elements {len(rows):2}  shifted>1px {len(off)}")
        for label, dx, dy, diff in (rows if args.verbose else off):
            where = "  flat  " if dx is None else f"{dx:+d},{dy:+d}"
            print(f"    {label:28} {where:8} diff {diff:5.2f}")
    print(f"total shifted elements: {shifted}")


if __name__ == "__main__":
    main()
