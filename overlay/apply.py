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
PROFILE = "submodules/TelegramUI/Components/PeerInfo/"
ROOT_TABS = "submodules/TelegramUI/Sources/TelegramRootController.swift"
CHAT_MENU = "submodules/ChatListUI/Sources/ChatContextMenus.swift"
HISTORY = "submodules/TelegramUI/Sources/ChatHistoryEntriesForView.swift"
REPLAY = "submodules/TelegramCore/Sources/State/Sync/StateReplay+Messages.swift"
STATUS = "submodules/TelegramUI/Components/Chat/ChatMessageDateAndStatusNode/"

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
    ("submodules/TelegramUI/BUILD", "        \"//submodules/BuildConfig:BuildConfig\",\n", "        \"//submodules/BuildConfig:BuildConfig\",\n        \"//submodules/PingoGram:PingoGram\",\n        \"//submodules/PingoGramUI:PingoGramUI\",\n", 1),
    (APP, "import BuildConfig\n", "import BuildConfig\nimport PingoGram\n", 1),
    (APP, "        guard let appGroupUrl = maybeAppGroupUrl else {", "        PingoCore.start(directory: NSHomeDirectory() + \"/Library/Application Support/PingoGram-settings\")\n\n        guard let appGroupUrl = maybeAppGroupUrl else {", 1),

    # --- The PingoGram page in Settings, both the old and the new version of Settings
    (PROFILE + "PeerInfoScreen/BUILD", "        \"//submodules/SettingsUI\",\n", "        \"//submodules/SettingsUI\",\n        \"//submodules/PingoGramUI\",\n", 1),
    (PROFILE + "PeerInfoScreen/Sources/PeerInfoScreen.swift", "    case passwordSetup\n    case dataAndStorage\n", "    case passwordSetup\n    case pingo\n    case dataAndStorage\n", 1),
    (PROFILE + "PeerInfoScreen/Sources/PeerInfoScreenSettingsActions.swift", "import UndoUI\n", "import UndoUI\nimport PingoGramUI\n", 1),
    (PROFILE + "PeerInfoScreen/Sources/PeerInfoScreenSettingsActions.swift", "        case .dataAndStorage:\n", "        case .pingo:\n            push(pingoSettingsController(context: self.context))\n        case .dataAndStorage:\n", 1),
    (PROFILE + "PeerInfoScreen/Sources/PeerInfoSettingsItems.swift", "import PeerInfoData\n", "import PeerInfoData\nimport PingoGramUI\n", 1),
    (PROFILE + "PeerInfoScreen/Sources/PeerInfoSettingsItems.swift", "    items[.advanced]!.append(PeerInfoScreenDisclosureItem(id: 0, label: notificationsWarning",
     "    items[.advanced]!.append(PeerInfoScreenDisclosureItem(id: 1000, text: \"PingoGram\", icon: pingoSettingsIcon, action: {\n        interaction.openSettings(.pingo)\n    }))\n    items[.advanced]!.append(PeerInfoScreenDisclosureItem(id: 0, label: notificationsWarning", 1),
    (PROFILE + "ProfileScreen/BUILD", "        \"//submodules/SettingsUI\",\n", "        \"//submodules/SettingsUI\",\n        \"//submodules/PingoGramUI\",\n", 1),
    (PROFILE + "ProfileScreen/Sources/Settings/SettingsActions.swift", "import SettingsModel\n", "import SettingsModel\nimport PingoGramUI\n", 1),
    (PROFILE + "ProfileScreen/Sources/Settings/SettingsActions.swift", "    case passwordSetup\n    case dataAndStorage\n", "    case passwordSetup\n    case pingo\n    case dataAndStorage\n", 1),
    (PROFILE + "ProfileScreen/Sources/Settings/SettingsActions.swift", "        case .dataAndStorage:\n", "        case .pingo:\n            self.trimPush(pingoSettingsController(context: context))\n        case .dataAndStorage:\n", 1),
    (PROFILE + "ProfileScreen/Sources/Settings/SettingsRowViews.swift", "import DeviceAccess\n", "import DeviceAccess\nimport PingoGramUI\n", 1),
    (PROFILE + "ProfileScreen/Sources/Settings/SettingsRowViews.swift", "                case let .notifications(warning):\n",
     "                case let .notifications(warning):\n                    cardRows.append(disclosure(\"pingo\", icon: pingoSettingsIcon, title: \"PingoGram\", destination: .pingo))\n", 1),

    # --- Hidden tabs
    (ROOT_TABS, "import NewsScreen\n", "import NewsScreen\nimport PingoGram\nimport PingoGramUI\n", 1),
    (ROOT_TABS, "    private var permissionsDisposable: Disposable?\n", "    private var pingoTabs = (calls: false, news: false)\n    private var permissionsDisposable: Disposable?\n", 1),
    (ROOT_TABS, "        let tabBarController = TabBarControllerImpl(theme: self.presentationData.theme, strings: self.presentationData.strings)\n",
     "        self.pingoTabs = (showCallsTab, showNewsTab)\n        NotificationCenter.default.addObserver(self, selector: #selector(self.pingoUpdateTabs), name: pingoTabsChanged, object: nil)\n        NotificationCenter.default.addObserver(self, selector: #selector(self.pingoRelock), name: UIApplication.didEnterBackgroundNotification, object: nil)\n        let tabBarController = TabBarControllerImpl(theme: self.presentationData.theme, strings: self.presentationData.strings)\n", 1),
    (ROOT_TABS, "        if !showNewsTab {\n            controllers.append(contactsController)", "        if !showNewsTab && PingoCore.shared?.isHidden(.contacts) != true {\n            controllers.append(contactsController)", 1),
    (ROOT_TABS, "        if showCallsTab {\n            controllers.append(callListController)", "        if showCallsTab && PingoCore.shared?.isHidden(.calls) != true {\n            controllers.append(callListController)", 1),
    (ROOT_TABS, "        guard let rootTabController = self.rootTabController as? TabBarControllerImpl else {\n            return\n        }\n        var controllers: [ViewController] = []\n        if !showNewsTab {",
     "        self.pingoTabs = (showCallsTab, showNewsTab)\n        guard let rootTabController = self.rootTabController as? TabBarControllerImpl else {\n            return\n        }\n        var controllers: [ViewController] = []\n        if !showNewsTab && PingoCore.shared?.isHidden(.contacts) != true {", 1),
    (ROOT_TABS, "        if showCallsTab {\n            controllers.append(self.callListController!)", "        if showCallsTab && PingoCore.shared?.isHidden(.calls) != true {\n            controllers.append(self.callListController!)", 1),
    (ROOT_TABS, "    public func openChatsController(activateSearch: Bool,", """    @objc private func pingoUpdateTabs() {
        self.updateRootControllers(showCallsTab: self.pingoTabs.calls, showNewsTab: self.pingoTabs.news)
    }

    /// The app left the screen: chats behind Face ID close again, an open one included.
    @objc private func pingoRelock() {
        PingoCore.shared?.relockChats()
        PingoCore.shared?.flush()
        let showsLockedChat = self.viewControllers.contains(where: { controller in
            guard let peerId = (controller as? ChatController)?.chatLocation.peerId else {
                return false
            }
            return PingoCore.shared?.isLocked(peer: peerId.toInt64()) == true
        })
        if showsLockedChat {
            self.popToRoot(animated: false)
        }
    }

    public func openChatsController(activateSearch: Bool,""", 1),

    # --- Chats behind Face ID
    ("submodules/TelegramUI/Sources/NavigateToChatController.swift", "public func navigateToChatControllerImpl(_ params: NavigateToChatControllerParams) {\n",
     "public func navigateToChatControllerImpl(_ params: NavigateToChatControllerParams) {\n    if pingoHoldsChat(params) {\n        return\n    }\n", 1),
    ("submodules/ChatListUI/BUILD", "        \"//submodules/UndoUI:UndoUI\",\n", "        \"//submodules/UndoUI:UndoUI\",\n        \"//submodules/PingoGram:PingoGram\",\n", 1),
    (CHAT_MENU, "import NotificationPeerExceptionController\n", "import NotificationPeerExceptionController\nimport PingoGram\n", 1),
    (CHAT_MENU, "                            if !isSavedMessages {\n                                let isMuted = chatContextMenuPeerIsMuted(", """                            if let core = PingoCore.shared, core.isOn(.chatLock) {
                                let peer = peerId.toInt64(), isLocked = core.isInLockList(peer: peer)
                                items.append(.action(ContextMenuActionItem(text: isLocked ? "Убрать Face ID" : "Закрыть под Face ID", icon: { theme in UIImage(systemName: isLocked ? "lock.open" : "lock")?.withTintColor(theme.contextMenu.primaryColor, renderingMode: .alwaysOriginal) }, action: { _, f in
                                    f(.default)
                                    guard isLocked else {
                                        core.setLocked(true, peer: peer)
                                        return
                                    }
                                    PingoFaceID.ask("Убрать защиту с чата") { answer in
                                        if answer == .allowed {
                                            core.setLocked(false, peer: peer)
                                        }
                                    }
                                })))
                            }

                            if !isSavedMessages {
                                let isMuted = chatContextMenuPeerIsMuted(""", 1),

    # --- Word filter
    (HISTORY, "import TelegramStringFormatting\n", "import TelegramStringFormatting\nimport PingoGram\n", 1),
    (HISTORY, "        if pendingRemovedMessages.contains(message.id) {\n            continue\n        }\n",
     "        if pendingRemovedMessages.contains(message.id) {\n            continue\n        }\n\n        if message.flags.contains(.Incoming), !message.text.isEmpty, PingoCore.shared?.hidesMessage(message.text) == true {\n            continue loop\n        }\n", 1),

    # --- Deleted messages
    (APP, "        guard let appGroupUrl = maybeAppGroupUrl else {", "        pingoConnect()\n        guard let appGroupUrl = maybeAppGroupUrl else {", 1),
    (REPLAY, "    func applyDeleteMessagesWithGlobalIds(_ ids: [Int32]) {\n",
     "    func applyDeleteMessagesWithGlobalIds(_ requestedIds: [Int32]) {\n        let pingoKept = Set(self.pingoKeep(transaction.messageIdsForGlobalIds(requestedIds)).map { $0.id })\n        let ids = requestedIds.filter { !pingoKept.contains($0) }\n", 1),
    (REPLAY, "    func applyDeleteMessages(_ ids: [MessageId]) {\n",
     "    func applyDeleteMessages(_ requestedIds: [MessageId]) {\n        let pingoKept = self.pingoKeep(requestedIds)\n        let ids = requestedIds.filter { !pingoKept.contains($0) }\n", 1),
    (STATUS + "BUILD", "    deps = [\n        \"//submodules/AsyncDisplayKit\",\n        \"//submodules/TelegramCore\",\n", "    deps = [\n        \"//submodules/PingoGram\",\n        \"//submodules/AsyncDisplayKit\",\n        \"//submodules/TelegramCore\",\n", 1),
    (STATUS + "Sources/StringForMessageTimestampStatus.swift", "import AccountContext\n", "import AccountContext\nimport PingoGram\n", 1),
    (STATUS + "Sources/StringForMessageTimestampStatus.swift", "    if let repeatPeriod = message.scheduleRepeatPeriod {\n        let repeatString: String\n",
     "    if PingoCore.shared?.deletionTime(peer: message.id.peerId.toInt64(), space: message.id.namespace, id: message.id.id) != nil {\n        dateText = \"\\u{2744}\\u{FE0E} удалено \\(dateText)\"\n    }\n\n    if let repeatPeriod = message.scheduleRepeatPeriod {\n        let repeatString: String\n", 1),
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
