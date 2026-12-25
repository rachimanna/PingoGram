#!/usr/bin/env python3
"""Turns a clean Telegram-iOS checkout into PingoGram.

Every edit names the exact text it replaces. If Telegram changed that text, this stops with an
error instead of producing a half-patched app. Usage: apply.py <telegram-source>
"""
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent
APP = "submodules/TelegramUI/Sources/AppDelegate.swift"
BUILD = "Telegram/BUILD"
AUTH = "submodules/LocalAuth/Sources/LocalAuth.swift"

# (file, old text, new text, how many times the old text occurs)
EDITS = [
    # --- Name and icon
    (BUILD, "    <key>CFBundleDisplayName</key>\n    <string>Telegram</string>\n    <key>CFBundleIdentifier</key>\n    <string>{telegram_bundle_id}</string>\n    <key>CFBundleName</key>\n    <string>Telegram</string>",
            "    <key>CFBundleDisplayName</key>\n    <string>PingoGram</string>\n    <key>CFBundleIdentifier</key>\n    <string>{telegram_bundle_id}</string>\n    <key>CFBundleName</key>\n    <string>PingoGram</string>", 1),
    # Telegram's alternate icons carry its logo, so none of them ship.
    (BUILD, "    alternate_icons = [\n        \":{}\".format(name) for name in alternate_icon_folders\n    ],\n", "", 1),
    (APP, "                return icons\n            } else {", "                return icons.filter { _ in false }\n            } else {", 1),

    # --- Works with any signature
    # No extensions: each one needs its own app ID, and a free Apple ID has only a few.
    (BUILD, "    extensions = select({\n        \":disableExtensionsSetting\": [],", "    extensions = [] and select({\n        \":disableExtensionsSetting\": [],", 1),
    # App groups are lost when an app is signed again, so data lives in the app's own folder. Always there, never
    # "group if available": otherwise signing the app another way would look like a logout.
    (APP, "        let maybeAppGroupUrl = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupName)",
          "        let maybeAppGroupUrl: URL? = pingoContainerUrl()", 1),
    (APP, "        configuration.sharedContainerIdentifier = appGroupName\n", "", 1),
    (APP, "        let baseAppBundleId = Bundle.main.bundleIdentifier!\n        let appGroupName = \"group.\\(baseAppBundleId)\"\n\n        let configuration = URLSessionConfiguration",
          "        let configuration = URLSessionConfiguration", 1),
    ("submodules/DebugSettingsUI/Sources/DebugController.swift",
     "    let maybeAppGroupUrl = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupName)",
     "    let _ = appGroupName\n    let maybeAppGroupUrl: URL? = URL(fileURLWithPath: NSHomeDirectory() + \"/Library/Application Support/PingoGram\")", 1),
    # Keychain: use the group the signature really gives, instead of a guessed name.
    ("submodules/PasscodeCore/Sources/Passcode.swift",
     "        query[kSecAttrAccessGroup as String] = try account.hasPrefix(\"biometric.\") ? self.environment.privateAccessGroup() : self.environment.sharedAccessGroup()\n",
     "        let _ = try self.environment.sharedAccessGroup()\n", 1),
    ("submodules/WalletContext/Sources/WalletSecurity.swift",
     "        return try PasscodeEnvironment.shared.privateAccessGroup()", "        return nil", 1),
    (AUTH, "            kSecAttrAccessGroup as String: accessGroup,\n            kSecReturnRef", "            kSecReturnRef", 1),
    (AUTH, "            kSecAttrIsPermanent as String: true,\n            kSecAttrAccessGroup as String: accessGroup\n", "            kSecAttrIsPermanent as String: true\n", 1),
    (AUTH, "                kSecAttrAccessGroup as String: accessGroup,\n", "", 1),
    (AUTH, "        let accessGroup = \"\\(bundleSeedId).\\(baseAppBundleId)\"\n", "        let _ = bundleSeedId\n", 3),
    # Asking for Siri without the right to use it is an error.
    (APP, "        }, requestSiriAuthorization: { completion in\n            if #available(iOS 10, *) {", "        }, requestSiriAuthorization: { completion in\n            if buildConfig.isSiriEnabled {", 1),

    # --- Rust core
    ("submodules/TelegramUI/BUILD", "        \"//submodules/BuildConfig:BuildConfig\",\n", "        \"//submodules/BuildConfig:BuildConfig\",\n        \"//submodules/PingoGram:PingoGram\",\n", 1),
    (APP, "import BuildConfig\n", "import BuildConfig\nimport PingoGram\n", 1),
    (APP, "        guard let appGroupUrl = maybeAppGroupUrl else {", "        PingoCore.start(directory: NSHomeDirectory() + \"/Library/Application Support/PingoGram-settings\")\n\n        guard let appGroupUrl = maybeAppGroupUrl else {", 1),
]

APPEND = {
    APP: """
/// Where PingoGram keeps chats and accounts. See overlay/apply.py for why this is not an app group.
private func pingoContainerUrl() -> URL? {
    let url = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/PingoGram", isDirectory: true)
    do {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    } catch {
        NSLog("PingoGram: no data folder: \\(error)")
        return nil
    }
}
""",
}


def main():
    source = pathlib.Path(sys.argv[1]).resolve()
    texts, problems = {}, []
    for path, old, new, count in EDITS:
        text = texts.get(path) or (source / path).read_text()
        if text.count(old) != count:
            problems.append(f"{path}: expected {count}, found {text.count(old)}: {old.strip().splitlines()[0]}")
        texts[path] = text.replace(old, new)
    if problems:
        sys.exit("Telegram changed, the overlay needs an update:\n  " + "\n  ".join(problems))
    for path, extra in APPEND.items():
        texts[path] += extra
    for path, text in texts.items():
        (source / path).write_text(text)

    shutil.rmtree(source / "Telegram/Telegram-iOS/Telegram.icon")
    shutil.copytree(ROOT / "files", source, dirs_exist_ok=True)
    core = source / "submodules/PingoGram/core"
    shutil.rmtree(core, ignore_errors=True)
    shutil.copytree(ROOT.parent / "core", core, ignore=shutil.ignore_patterns("target", "tests", ".gitignore"))
    print(f"PingoGram applied: {len(EDITS)} edits in {len(texts)} files")


main()
