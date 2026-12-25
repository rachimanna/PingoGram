#!/usr/bin/env python3
"""Builds the patched Telegram source, and stops cleanly before GitHub's 6 hour limit.

What was built so far stays in the cache, so the next run continues from there.
Usage: build.py <source> <cache-folder> <output-folder> <build-number> <minutes>
"""
import json
import os
import pathlib
import signal
import subprocess
import sys

from signing import BUNDLE_ID, TEAM_ID


def report(state):
    print(f"Build state: {state}")
    if "GITHUB_OUTPUT" in os.environ:
        with open(os.environ["GITHUB_OUTPUT"], "a") as file:
            file.write(f"state={state}\n")


def main():
    source, cache, output = (pathlib.Path(p).resolve() for p in sys.argv[1:4])
    number, minutes = sys.argv[4], float(sys.argv[5])
    api_id, api_hash = os.environ["TG_API_ID"].strip(), os.environ["TG_API_HASH"].strip()
    if not api_id.isdigit() or len(api_hash) != 32:
        sys.exit("Secrets TG_API_ID and TG_API_HASH are missing or mistyped")

    configuration = output / "configuration.json"
    output.mkdir(parents=True, exist_ok=True)
    configuration.write_text(json.dumps({
        "bundle_id": BUNDLE_ID, "team_id": TEAM_ID, "api_id": api_id, "api_hash": api_hash,
        "is_internal_build": "false", "is_appstore_build": "true", "appstore_id": "0",
        "app_specific_url_scheme": "tg", "premium_iap_product_id": "", "enable_siri": False, "enable_icloud": False,
    }))
    process = subprocess.Popen([
        sys.executable, "-u", "build-system/Make/Make.py",
        "--bazelUserRoot=/private/var/tmp/_bazel_pingogram", f"--cacheDir={cache}",
        "build", f"--configurationPath={configuration}", f"--codesigningInformationPath={output / 'signing'}",
        "--configuration=release_arm64", f"--buildNumber={number}", f"--outputBuildArtifactsPath={output / 'telegram'}",
    ], cwd=source, start_new_session=True)
    try:
        code = process.wait(timeout=minutes * 60)
    except subprocess.TimeoutExpired:
        # Ctrl-C is how Bazel is asked to stop; finished pieces are already in the cache.
        os.killpg(process.pid, signal.SIGINT)
        try:
            process.wait(timeout=120)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
        report("unfinished")
        return
    finally:
        configuration.unlink()
    report("done" if code == 0 else "failed")
    sys.exit(code)


if __name__ == "__main__":
    main()
