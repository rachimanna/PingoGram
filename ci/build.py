#!/usr/bin/env python3
"""Builds the patched Telegram source, and stops cleanly before GitHub's 6 hour limit.

What was built so far stays in the cache, so the next run continues from there.
Usage: build.py <source> <cache-folder> <output-folder> <build-number> <minutes>
"""
import json
import os
import pathlib
import re
import signal
import subprocess
import sys
import threading

from signing import BUNDLE_ID, TEAM_ID


def report(state):
    print(f"Build state: {state}")
    if "GITHUB_OUTPUT" in os.environ:
        with open(os.environ["GITHUB_OUTPUT"], "a") as file:
            file.write(f"state={state}\n")


ERROR = re.compile(r"(^|[\s:])(fatal )?error: |^ERROR: |^Undefined symbols|^ld: |^duplicate symbol|No space left", re.IGNORECASE)


class Log(threading.Thread):
    """Passes the build's output on and remembers what went wrong."""

    def __init__(self, stream):
        super().__init__(daemon=True)
        self.stream, self.errors, self.last, self.more = stream, {}, [], 0

    def run(self):
        for raw in self.stream:
            line = raw.decode("utf-8", "replace").rstrip()
            print(line, flush=True)
            self.last = (self.last + [line])[-40:]
            found = ERROR.search(line)
            if found:
                self.more = 8 if line.startswith(("Undefined", "duplicate")) else 2
            if (found or self.more > 0) and line.strip():
                self.errors.setdefault(line[:600])
            if not found:
                self.more -= 1

    def show(self, secrets):
        """As annotations: unlike the log, they can be read without signing in to GitHub."""
        pages = [""]
        for line in self.errors or dict.fromkeys(self.last):
            for secret in secrets:
                line = line.replace(secret, "***")
            if len(pages[-1]) + len(line) > 3500:
                pages.append("")
            pages[-1] += line + "\n"
        for page in pages[:9]:
            print("::error::" + page.replace("%", "%25").replace("\r", "").replace("\n", "%0A"), flush=True)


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
        # One run shows every broken file, not only the first.
        "--continueOnError",
    ], cwd=source, start_new_session=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    log = Log(process.stdout)
    log.start()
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
    log.join(timeout=30)
    if code != 0:
        log.show([api_hash, api_id])
    report("done" if code == 0 else "failed")
    sys.exit(code)


if __name__ == "__main__":
    main()
