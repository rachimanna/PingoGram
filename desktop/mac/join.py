#!/usr/bin/env python3
"""Makes one PingoGram.app of the two that were built for the two kinds of processors, and signs it without a certificate.

    join.py <arm64/PingoGram.app> <x86_64/PingoGram.app> <where to> <tdesktop>
"""
import filecmp
import plistlib
import shutil
import subprocess
import sys
from pathlib import Path

arm, intel, to, telegram = (Path(value).resolve() for value in sys.argv[1:])
sys.path.append(str(telegram / "Telegram/build"))
import sign_mac  # noqa: E402

ARCHS = {"arm64", "x86_64"}
PROGRAM = Path("Contents/MacOS/PingoGram")
HELPER = Path("Contents/Helpers/TelegramWidgetHelper")
NEEDED = [
    PROGRAM,
    HELPER,
    Path("Contents/Frameworks/libpingo_core.dylib"),
    Path("Contents/Resources/Icon.icns"),
    Path("Contents/Resources/Telegram.rcc"),
    Path("Contents/Resources/lib_ui.rcc"),
    Path("Contents/Resources/lib_spellcheck.rcc"),
    Path("Contents/Resources/external_tmath.rcc"),
]


def run(*command):
    subprocess.run([str(part) for part in command], check=True)


def archs(path):
    return set(subprocess.check_output(["lipo", "-archs", str(path)], text=True).split())


def files(app):
    return {path.relative_to(app) for path in app.rglob("*") if path.is_symlink() or not path.is_dir()}


def swift(name):
    # They are for systems that have no Swift of their own. Macs with Apple's processor never had such a system, so some
    # are for Intel alone, and which of them come along differs.
    return name.parent.name == "Frameworks" and name.name.startswith("libswift")


ours, theirs = files(arm), files(intel)
for name in sorted(ours ^ theirs):
    if not swift(name):
        sys.exit(f"Only one of the two has {name}")

if to.exists():
    shutil.rmtree(to)
shutil.copytree(arm, to, symlinks=True)
for name in sorted(ours | theirs):
    one, two, new = arm / name, intel / name, to / name
    if swift(name):
        shutil.copy2(one if name in ours else two, new)
        continue
    if not sign_mac.macho(one):
        # Files of resources have the time they were made in them, so those may differ.
        if one.suffix != ".rcc" and not one.is_symlink() and not filecmp.cmp(one, two, False):
            print(f"Differs, taken from arm64: {name}")
    elif archs(one) != ARCHS:
        parts = []
        for path, arch in ((one, "arm64"), (two, "x86_64")):
            if archs(path) != {arch}:
                sys.exit(f"{path} is for {archs(path)}")
            parts.append(path)
        run("lipo", "-create", *parts, "-output", new)
    if sign_mac.macho(new) and archs(new) != ARCHS:
        sys.exit(f"{name} is only for {archs(new)}")
for name in NEEDED:
    if not (to / name).is_file():
        sys.exit(f"There is no {name}")

about = to / "Contents/Info.plist"
info = plistlib.loads(about.read_bytes())
if info["CFBundleExecutable"] != "PingoGram" or info["CFBundleIdentifier"] != "io.github.pingogram.desktop":
    sys.exit(f"Wrong names: {info['CFBundleExecutable']}, {info['CFBundleIdentifier']}")
print(f"For macOS {info['LSMinimumSystemVersion']} and later")

# The names of our functions in the program are of no use to anyone and take a lot of place. Not in the helper: the
# program knows it by its signature.
run("size", "-m", "-arch", "arm64", to / PROGRAM)
run("strip", "-x", to / PROGRAM)
# Without "runtime": with it the system would not let in our library, for no one's certificate is on it.
sign_mac.sign(to, "-", telegram / "Telegram/Telegram/Telegram.entitlements")
run("du", "-sh", to)
