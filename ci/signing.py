#!/usr/bin/env python3
"""Makes a throwaway certificate and profile so that Bazel can finish an iPhone build.

They are not from Apple and install nothing by themselves: the user's signing app replaces them.
Usage: signing.py <output-folder> [--keychain <path>]
--keychain changes the keychain search list: for build machines only.
"""
import argparse
import datetime
import pathlib
import plistlib
import subprocess
import uuid

BUNDLE_ID = "app.pingogram.client"
TEAM_ID = "PINGOGRAM1"
PASSWORD = "pingo"
# macOS cannot read .p12 files from newer OpenSSL versions, so the system one is used on purpose.
OPENSSL = "/usr/bin/openssl"


def run(*command, **kwargs):
    return subprocess.run(command, check=True, capture_output=True, **kwargs).stdout


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=pathlib.Path)
    parser.add_argument("--keychain")
    args = parser.parse_args()
    certs, profiles = args.output / "certs", args.output / "profiles"
    certs.mkdir(parents=True, exist_ok=True)
    profiles.mkdir(parents=True, exist_ok=True)

    config, key, pem, p12 = (certs / n for n in ("openssl.cnf", "key.pem", "cert.pem", "PingoGram.p12"))
    config.write_text(
        "[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n"
        f"[dn]\nCN=PingoGram Throwaway\nOU={TEAM_ID}\n"
        "[ext]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n")
    run(OPENSSL, "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256", "-days", "30",
        "-config", str(config), "-keyout", str(key), "-out", str(pem))
    run(OPENSSL, "pkcs12", "-export", "-inkey", str(key), "-in", str(pem), "-out", str(p12),
        "-passout", f"pass:{PASSWORD}", "-name", "PingoGram Throwaway")
    der = run(OPENSSL, "x509", "-in", str(pem), "-outform", "DER")

    now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None, microsecond=0)
    app_id = f"{TEAM_ID}.{BUNDLE_ID}"
    profile = plistlib.dumps({
        "AppIDName": "PingoGram", "Name": "PingoGram Throwaway", "UUID": str(uuid.uuid4()).upper(), "Version": 1,
        "TeamName": "PingoGram", "TeamIdentifier": [TEAM_ID], "ApplicationIdentifierPrefix": [TEAM_ID],
        "Platform": ["iOS"], "CreationDate": now, "ExpirationDate": now + datetime.timedelta(days=30), "TimeToLive": 30,
        "DeveloperCertificates": [der], "ProvisionsAllDevices": True,
        "Entitlements": {
            "application-identifier": app_id, "com.apple.developer.team-identifier": TEAM_ID, "get-task-allow": False,
            "aps-environment": "production", "keychain-access-groups": [f"{TEAM_ID}.*"],
            "com.apple.security.application-groups": [f"group.{BUNDLE_ID}"],
        },
    })
    run(OPENSSL, "smime", "-sign", "-binary", "-nodetach", "-outform", "der", "-signer", str(pem), "-inkey", str(key),
        "-out", str(profiles / "Telegram.mobileprovision"), input=profile)

    if args.keychain:
        chain = args.keychain
        run("security", "create-keychain", "-p", PASSWORD, chain)
        run("security", "set-keychain-settings", chain)
        run("security", "unlock-keychain", "-p", PASSWORD, chain)
        run("security", "import", str(p12), "-k", chain, "-P", PASSWORD, "-T", "/usr/bin/codesign", "-T", "/usr/bin/security")
        run("security", "set-key-partition-list", "-S", "apple-tool:,apple:", "-k", PASSWORD, chain)
        current = [line.strip().strip('"') for line in run("security", "list-keychains", "-d", "user", text=True).splitlines()]
        run("security", "list-keychains", "-d", "user", "-s", chain, *current)
        # Fail here in a second, not after hours of building.
        probe = args.output / "probe"
        probe.write_bytes(pathlib.Path("/bin/echo").read_bytes())
        run("codesign", "--force", "--sign", "PingoGram Throwaway", str(probe))
        probe.unlink()
    for secret in (key, config):
        secret.unlink()
    print(f"Throwaway signing for {app_id} is ready")


if __name__ == "__main__":
    main()
