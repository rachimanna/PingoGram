#!/usr/bin/env python3
"""Checks the built app and packs it for ESign, Scarlet, AltStore, SideStore, TrollStore and the like.

Usage: package.py <Telegram.ipa> <output-folder> <owner/repo> <release-tag>
"""
import datetime
import json
import pathlib
import plistlib
import shutil
import subprocess
import sys
import tempfile

from signing import BUNDLE_ID, TEAM_ID

NAME = "PingoGram"
VOICE = pathlib.Path(__file__).resolve().parent.parent / "voice"
# What the update screen in the app tells about. Rewrite it for every release.
NEWS = json.loads((pathlib.Path(__file__).resolve().parent.parent / "news.json").read_text())
NOTES = "\n".join(["Добавилось:"] + [f"- {item['title']}: {item['text'][0].lower() + item['text'][1:]}" for item in NEWS["added"]]
                  + ["", "Исправлено:"] + [line for part in NEWS["fixed"] for line in ["", part["about"], *(f"- {item}" for item in part["what"])]])
ABOUT = "PingoGram: неофициальный клиент Telegram."


def run(*command):
    return subprocess.run(command, check=True, capture_output=True).stdout


def sign(path, *extra):
    run("codesign", "--force", "--sign", "-", "--timestamp=none", *extra, str(path))


def main():
    ipa, output = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    repo, tag = sys.argv[3], sys.argv[4]
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temp:
        root = pathlib.Path(temp)
        run("ditto", "-x", "-k", str(ipa), str(root))
        (app,) = (root / "Payload").glob("*.app")
        info = plistlib.loads((app / "Info.plist").read_bytes())
        binary = app / info["CFBundleExecutable"]

        problems = []
        if info["CFBundleIdentifier"] != BUNDLE_ID:
            problems.append(f"bundle id is {info['CFBundleIdentifier']}")
        if info["CFBundleDisplayName"] != NAME:
            problems.append(f"app name is {info['CFBundleDisplayName']}")
        for folder in ("PlugIns", "Extensions", "Watch"):
            if (app / folder).exists():
                problems.append(f"{folder} is inside; free Apple IDs cannot sign that many app IDs")
        if b"arm64" not in run("lipo", "-archs", str(binary)):
            problems.append("not an iPhone build")
        if problems:
            sys.exit("Not releasing this build: " + "; ".join(problems))

        # The networks of the living voices. Built here because the app needs them as Apple's compiler makes them.
        for name in ("PingoVoice", "PingoVoiceId"):
            run("xcrun", "coremlcompiler", "compile", str(VOICE / f"{name}.mlpackage"), str(app))
            if not (app / f"{name}.mlmodelc" / "coremldata.bin").exists():
                sys.exit(f"Not releasing this build: {name} was not made")

        # The throwaway profile only confuses signing apps. The rights asked for are the bare minimum, so every
        # signature can grant them; TrollStore takes them from here as they are.
        (app / "embedded.mobileprovision").unlink(missing_ok=True)
        app_id = f"{TEAM_ID}.{BUNDLE_ID}"
        rights = root / "rights.plist"
        rights.write_bytes(plistlib.dumps({"application-identifier": app_id, "keychain-access-groups": [app_id]}))
        for item in sorted((app / "Frameworks").glob("*")):
            if item.suffix in (".framework", ".dylib"):
                sign(item)
        sign(app, "--entitlements", str(rights))
        run("codesign", "--verify", "--deep", "--strict", str(app))

        packed = output / f"{NAME}.ipa"
        packed.unlink(missing_ok=True)
        run("ditto", "-c", "-k", "--norsrc", "--keepParent", str(root / "Payload"), str(packed))
    shutil.copyfile(packed, output / f"{NAME}.tipa")

    version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    download = f"https://github.com/{repo}/releases/download/{tag}/{NAME}.ipa"
    icon = f"https://raw.githubusercontent.com/{repo}/main/icon.png"
    today = datetime.date.today().isoformat()
    privacy = {key: value for key, value in info.items() if key.startswith("NS") and key.endswith("UsageDescription")}
    (output / "altstore.json").write_text(json.dumps({
        "name": NAME, "identifier": "app.pingogram.source", "iconURL": icon, "website": f"https://github.com/{repo}",
        "apps": [{
            "name": NAME, "bundleIdentifier": BUNDLE_ID, "developerName": NAME, "subtitle": "Неофициальный клиент Telegram",
            "localizedDescription": ABOUT, "iconURL": icon, "tintColor": "#000000", "category": "social",
            "versions": [{
                "version": version, "buildVersion": build, "date": today, "downloadURL": download,
                "size": packed.stat().st_size, "minOSVersion": info["MinimumOSVersion"],
                "localizedDescription": NOTES + f"\n\nНа основе Telegram {version}.",
                "pingoNews": NEWS,
            }],
            "appPermissions": {"entitlements": [], "privacy": privacy},
        }],
        "news": [],
    }, ensure_ascii=False, indent=2))
    (output / "scarlet.json").write_text(json.dumps({
        "META": {"repoName": NAME, "repoIcon": icon},
        NAME: [{"name": NAME, "version": version, "down": download, "bundleID": BUNDLE_ID, "icon": icon,
                "dev": NAME, "category": "Social", "description": ABOUT}],
    }, ensure_ascii=False, indent=2))
    (output.parent / "notes.md").write_text(NOTES + f"\n\nНа основе Telegram {version}.\n")
    print(f"{NAME} {version} ({build}): {packed.stat().st_size / 1e6:.0f} MB")


if __name__ == "__main__":
    main()
