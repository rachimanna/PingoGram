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
WAKEUP = "submodules/TelegramUI/Sources/SharedWakeupManager.swift"
AUTH = "submodules/LocalAuth/Sources/LocalAuth.swift"
PROFILE = "submodules/TelegramUI/Components/PeerInfo/"
OLD = PROFILE + "PeerInfoScreen/Sources/"
NEW = PROFILE + "ProfileScreen/Sources/"
CONTEXT = "submodules/TelegramUI/Sources/ApplicationContext.swift"
ROOT_TABS = "submodules/TelegramUI/Sources/TelegramRootController.swift"
CHAT_MENU = "submodules/ChatListUI/Sources/ChatContextMenus.swift"
HISTORY = "submodules/TelegramUI/Sources/ChatHistoryEntriesForView.swift"
REPLAY = "submodules/TelegramCore/Sources/State/Sync/StateReplay+Messages.swift"
SPLASH = "submodules/AuthorizationUI/Sources/AuthorizationSequenceSplashController.swift"
BACKGROUND = "submodules/ChatMessageBackground/"
BUBBLE = "submodules/TelegramUI/Components/Chat/ChatMessageBubbleItemNode/"
CHAT = "submodules/TelegramUI/Sources/ChatControllerNode.swift"
CALL_AUDIO = "submodules/TgVoipWebrtc/tgcalls/tgcalls/platform/darwin/iOS/tgcalls_audio_device_ios.mm"
CALL_MENU = "submodules/TelegramCallsUI/Sources/VideoChatScreenMoreMenu.swift"
CALL_SCREEN = "submodules/TelegramUI/Components/Calls/CallScreen/"
RECORDING = "submodules/TelegramUI/Sources/Chat/ChatControllerMediaRecording.swift"
RECORDER = "submodules/TelegramUI/Sources/ManagedAudioRecorder.swift"
ROUND = "submodules/TelegramUI/Components/VideoMessageCameraScreen/"
INPUT = "submodules/TelegramUI/Components/Chat/ChatTextInputPanelNode/"
CORE = "submodules/TelegramCore/Sources/"
VALIDATION = CORE + "State/HistoryViewStateValidation.swift"
BACKUP = CORE + "SyncCore/SyncCore_AccountBackupDataAttribute.swift"
ACCOUNT = CORE + "Account/Account.swift"
MEDIA_BOX = "submodules/Postbox/Sources/MediaBox.swift"
CLEANUP = "submodules/Postbox/Sources/TimeBasedCleanup.swift"
STATUS = "submodules/TelegramUI/Components/Chat/ChatMessageDateAndStatusNode/"
POSTBOX = "submodules/Postbox/Sources/Postbox.swift"
ACTIONS = "submodules/TelegramUI/Sources/ChatInterfaceStateContextMenus.swift"
CONTENT = "submodules/TelegramUI/Sources/ChatControllerContentData.swift"
STORY = "submodules/TelegramUI/Components/Stories/StoryContainerScreen/Sources/"
ITEMS = "submodules/TelegramUI/Components/Chat/"
CHAT_SEARCH = "submodules/ChatListUI/Sources/ChatListSearchContainerNode.swift"
ICLOUD = "submodules/ICloudResources/Sources/ICloudResources.swift"

# (file, old text, new text, how many times the old text occurs)
EDITS = [
    # --- Name and icon
    (BUILD, "    <key>CFBundleDisplayName</key>\n    <string>Telegram</string>\n    <key>CFBundleIdentifier</key>\n    <string>{telegram_bundle_id}</string>\n    <key>CFBundleName</key>\n    <string>Telegram</string>",
            "    <key>CFBundleDisplayName</key>\n    <string>PingoGram</string>\n    <key>CFBundleIdentifier</key>\n    <string>{telegram_bundle_id}</string>\n    <key>CFBundleName</key>\n    <string>PingoGram</string>", 1),
    # Telegram's alternate icons carry its logo; Pingo's take their place.
    (BUILD, """alternate_icon_folders = [
    "BlackIcon",
    "BlackClassicIcon",
    "BlackFilledIcon",
    "BlueIcon",
    "BlueClassicIcon",
    "BlueFilledIcon",
    "WhiteFilledIcon",
    "New1",
    "New2",
    "Premium",
    "PremiumBlack",
    "PremiumTurbo",
]
""",
            """alternate_icon_folders = [
    "PingoBlack",
    "PingoWhite",
    "PingoAurora",
    "PingoSunset",
    "PingoForest",
    "PingoPenguin",
]
""", 1),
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
    ("submodules/PasscodeCore/Sources/Passcode.swift",
     "        var query: [String: Any] = [\n            kSecClass as String: kSecClassGenericPassword,\n            kSecAttrService as String: try self.service(account),",
     "        let query: [String: Any] = [\n            kSecClass as String: kSecClassGenericPassword,\n            kSecAttrService as String: try self.service(account),", 1),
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
    (APP, "import BuildConfig\n", "import BuildConfig\nimport PingoGram\nimport PingoGramUI\n", 1),
    (APP, "        guard let appGroupUrl = maybeAppGroupUrl else {", "        PingoCore.start(directory: NSHomeDirectory() + \"/Library/Application Support/PingoGram-settings\")\n\n        guard let appGroupUrl = maybeAppGroupUrl else {", 1),

    # --- The PingoGram page in Settings, both the old and the new version of Settings
    (PROFILE + "PeerInfoScreen/BUILD", "        \"//submodules/SettingsUI\",\n", "        \"//submodules/SettingsUI\",\n        \"//submodules/PingoGramUI\",\n        \"//submodules/PingoGram\",\n", 1),
    (PROFILE + "PeerInfoScreen/Sources/PeerInfoScreen.swift", "    case passwordSetup\n    case dataAndStorage\n", "    case passwordSetup\n    case pingo\n    case dataAndStorage\n", 1),
    (PROFILE + "PeerInfoScreen/Sources/PeerInfoScreenSettingsActions.swift", "import UndoUI\n", "import UndoUI\nimport PingoGramUI\n", 1),
    (PROFILE + "PeerInfoScreen/Sources/PeerInfoScreenSettingsActions.swift", "        case .dataAndStorage:\n", "        case .pingo:\n            push(pingoSettingsController(context: self.context))\n        case .dataAndStorage:\n", 1),
    (PROFILE + "PeerInfoScreen/Sources/PeerInfoSettingsItems.swift", "import PeerInfoData\n", "import PeerInfoData\nimport PingoGramUI\n", 1),
    (PROFILE + "PeerInfoScreen/Sources/PeerInfoSettingsItems.swift", "    items[.advanced]!.append(PeerInfoScreenDisclosureItem(id: 0, label: notificationsWarning",
     "    items[.advanced]!.append(PeerInfoScreenDisclosureItem(id: 1000, text: \"PingoGram\", icon: pingoSettingsIcon, action: {\n        interaction.openSettings(.pingo)\n    }))\n    items[.advanced]!.append(PeerInfoScreenDisclosureItem(id: 0, label: notificationsWarning", 1),
    (PROFILE + "ProfileScreen/BUILD", "        \"//submodules/SettingsUI\",\n", "        \"//submodules/SettingsUI\",\n        \"//submodules/PingoGramUI\",\n        \"//submodules/PingoGram\",\n", 1),
    (PROFILE + "ProfileScreen/Sources/Settings/SettingsActions.swift", "import SettingsModel\n", "import SettingsModel\nimport PingoGramUI\n", 1),
    (PROFILE + "ProfileScreen/Sources/Settings/SettingsActions.swift", "    case passwordSetup\n    case dataAndStorage\n", "    case passwordSetup\n    case pingo\n    case dataAndStorage\n", 1),
    (PROFILE + "ProfileScreen/Sources/Settings/SettingsActions.swift", "        case .dataAndStorage:\n", "        case .pingo:\n            self.trimPush(pingoSettingsController(context: context))\n        case .dataAndStorage:\n", 1),
    (PROFILE + "ProfileScreen/Sources/Settings/SettingsRowViews.swift", "import DeviceAccess\n", "import DeviceAccess\nimport PingoGramUI\n", 1),
    (PROFILE + "ProfileScreen/Sources/Settings/SettingsRowViews.swift", "                case let .notifications(warning):\n",
     "                case let .notifications(warning):\n                    cardRows.append(disclosure(\"pingo\", icon: pingoSettingsIcon, title: \"PingoGram\", destination: .pingo))\n", 1),

    # --- The badge in profiles: who else uses PingoGram
    (CONTEXT, "    private let loggedOutDisposable = MetaDisposable()\n", "    private let loggedOutDisposable = MetaDisposable()\n    private let pingoMarkDisposable = MetaDisposable()\n", 1),
    (CONTEXT, "        let accountId = context.account.id\n        self.loggedOutDisposable.set((", "        self.pingoMarkDisposable.set(pingoKeepMark(context: context))\n\n        let accountId = context.account.id\n        self.loggedOutDisposable.set((", 1),
    (CONTEXT, "        self.loggedOutDisposable.dispose()\n", "        self.loggedOutDisposable.dispose()\n        self.pingoMarkDisposable.dispose()\n", 1),
    # The old profile.
    (OLD + "PeerInfoHeaderNode.swift", "import PeerInfoData\n", "import PeerInfoData\nimport PingoGram\nimport PingoGramUI\n", 1),
    (OLD + "PeerInfoHeaderNode.swift", "    let titleStatusIconView: ComponentHostView<Empty>\n", "    private let pingoBadge: PingoProfileBadge\n    private let pingoExpandedBadge: PingoProfileBadge\n\n    let titleStatusIconView: ComponentHostView<Empty>\n", 1),
    (OLD + "PeerInfoHeaderNode.swift", "        self.titleStatusIconView = ComponentHostView<Empty>()\n", """        self.pingoBadge = PingoProfileBadge()
        self.titleNode.stateNode(forKey: TitleNodeStateRegular)?.view.addSubview(self.pingoBadge)

        self.pingoExpandedBadge = PingoProfileBadge()
        self.titleNode.stateNode(forKey: TitleNodeStateExpanded)?.view.addSubview(self.pingoExpandedBadge)

        self.titleStatusIconView = ComponentHostView<Empty>()
""", 1),
    (OLD + "PeerInfoHeaderNode.swift", """                nextExpandedIconX += 4.0 + titleExpandedVerifiedIconSize.width
            }
        }
""", """                nextExpandedIconX += 4.0 + titleExpandedVerifiedIconSize.width
            }
        }

        // Left of the name, before a verifier's icon. Saved Messages is the user's own peer too, but not a profile.
        let isPingoOwn = peer?.id == self.context.account.peerId
        let isPingoOwnProfile = isPingoOwn && (self.isSettings || self.isMyProfile)
        let pingoSeal = isPingoOwnProfile ? PingoSeal.shown : nil
        let showsPingo = pingoSeal != nil || (!isPingoOwn || isPingoOwnProfile) && pingoIsUsed(by: peer, about: (cachedData as? CachedUserData)?.about)
        self.pingoBadge.update(color: navigationContentsPrimaryColor, isShown: showsPingo, showsHint: !isPingoOwn && !self.isAvatarExpanded, seal: pingoSeal, sealColor: navigationContentsAccentColor)
        self.pingoExpandedBadge.update(color: navigationContentsPrimaryColor, isShown: showsPingo, showsHint: false, seal: pingoSeal, sealColor: navigationContentsAccentColor)
        if showsPingo, case let .user(user) = peer {
            let room = PingoProfileBadge.size.width + PingoProfileBadge.gap
            var pingoX = -room
            var pingoExpandedX = -room
            if let verifiedIconSize = self.verifiedIconSize, let titleExpandedVerifiedIconSize = self.titleExpandedVerifiedIconSize, verifiedIconSize.width > 0.0 {
                if case .verified = verifiedIcon {
                } else {
                    pingoX -= verifiedIconSize.width + 4.0
                    pingoExpandedX -= titleExpandedVerifiedIconSize.width + 4.0
                }
            }
            titleHorizontalOffset += room / 2.0
            // The expanded title is drawn at 0.8 of its size.
            titleExpandedHorizontalOffset += room * 0.8
            self.pingoBadge.frame = CGRect(origin: CGPoint(x: pingoX, y: floor((titleSize.height - PingoProfileBadge.size.height) / 2.0)), size: PingoProfileBadge.size)
            self.pingoExpandedBadge.frame = CGRect(origin: CGPoint(x: pingoExpandedX, y: floor((titleExpandedSize.height - PingoProfileBadge.size.height) / 2.0) + 1.0), size: PingoProfileBadge.size)
            let context = self.context
            let name: String? = isPingoOwn ? nil : (user.firstName.flatMap { $0.isEmpty ? nil : $0 } ?? titleStringText)
            let open = { pingoShowProfileSheet(context: context, name: name) }
            self.pingoBadge.open = open
            self.pingoExpandedBadge.open = open
        }
""", 1),
    (OLD + "PeerInfoHeaderNode.swift", "        if !(self.state?.isEditing ?? false) {\n            switch self.currentCredibilityIcon {\n", """        if !(self.state?.isEditing ?? false) {
            let pingoBadge = self.isAvatarExpanded ? self.pingoExpandedBadge : self.pingoBadge
            if let result = pingoBadge.hitTest(self.view.convert(point, to: pingoBadge), with: event) {
                return result
            }
            switch self.currentCredibilityIcon {
""", 1),
    (OLD + "PeerInfoProfileItems.swift", "import PeerInfoData\n", "import PeerInfoData\nimport PingoGram\n", 1),
    (OLD + "PeerInfoProfileItems.swift", "            var hasAbout = false\n            if let about = cachedData.about, !about.isEmpty {", "            var hasAbout = false\n            if let about = PingoMark.visible(cachedData.about), !about.isEmpty {", 1),
    (OLD + "PeerInfoProfileItems.swift", "                    var label: String = \"\"\n                    if let about = cachedData.about, !about.isEmpty {", "                    var label: String = \"\"\n                    if let about = PingoMark.visible(cachedData.about), !about.isEmpty {", 1),
    (OLD + "PeerInfoProfileItems.swift", "PeerInfoScreenLabeledValueItem(id: ItemAbout, label: label, text: cachedData.about ?? \"\",", "PeerInfoScreenLabeledValueItem(id: ItemAbout, label: label, text: PingoMark.visible(cachedData.about) ?? \"\",", 1),
    (OLD + "PeerInfoSettingsItems.swift", "import PeerInfoData\nimport PingoGramUI\n", "import PeerInfoData\nimport PingoGram\nimport PingoGramUI\n", 1),
    (OLD + "PeerInfoSettingsItems.swift", "state.updatingBio ?? (cachedData.about ?? \"\")", "state.updatingBio ?? (PingoMark.visible(cachedData.about) ?? \"\")", 1),
    (OLD + "PeerInfoScreen.swift", "import PeerInfoCommon\n", "import PeerInfoCommon\nimport PingoGram\n", 1),
    (OLD + "PeerInfoScreen.swift", "                            let peerBio = cachedData.about ?? \"\"\n", "                            let peerBio = PingoMark.visible(cachedData.about) ?? \"\"\n", 1),
    (OLD + "PeerInfoScreen.swift", "                                if let bio, bio != cachedData.about {\n                                    updateBioSignal = context.engine.accountData.updateAbout(about: bio)\n",
     "                                if let bio, bio != peerBio {\n                                    updateBioSignal = context.engine.accountData.updateAbout(about: PingoMark.adding(to: bio, limit: Int(context.userLimits.maxAboutLength)))\n", 1),
    (OLD + "PeerInfoScreenOpenBio.swift", "import UndoUI\n", "import UndoUI\nimport PingoGram\n", 1),
    (OLD + "PeerInfoScreenOpenBio.swift", "as? CachedUserData {\n                bioText = cachedData.about\n", "as? CachedUserData {\n                bioText = PingoMark.visible(cachedData.about)\n", 1),
    (OLD + "PeerInfoScreenOpenPeerInfoContextMenu.swift", "import TelegramUIPreferences\n", "import TelegramUIPreferences\nimport PingoGram\n", 1),
    (OLD + "PeerInfoScreenOpenPeerInfoContextMenu.swift", "as? CachedUserData {\n                text = cachedData.about\n", "as? CachedUserData {\n                text = PingoMark.visible(cachedData.about)\n", 1),
    # The new profile and the header of the new Settings.
    (PROFILE + "ProfileModel/Sources/ProfileContent.swift", "    /// A bot's facts (slice 4a); nil for a user.\n    public var bot:", "    /// The user has PingoGram too.\n    public var hasPingo: Bool = false\n    /// A bot's facts (slice 4a); nil for a user.\n    public var bot:", 1),
    (NEW + "ProfileSnapshotAdapter.swift", "import PeerInfoPaneNode\n", "import PeerInfoPaneNode\nimport PingoGram\nimport PingoGramUI\n", 1),
    (NEW + "ProfileSnapshotAdapter.swift", "            about: cachedUserData?.about,\n", "            about: PingoMark.visible(cachedUserData?.about),\n", 1),
    (NEW + "ProfileSnapshotAdapter.swift", "canTranslateBio: cachedUserData?.about.flatMap {", "canTranslateBio: PingoMark.visible(cachedUserData?.about).flatMap {", 1),
    (NEW + "ProfileSnapshotAdapter.swift", "        self.hasCommunity = data.linkedCommunityData != nil\n        self.firstName = user.firstName", "        self.hasPingo = pingoIsUsed(by: peer, about: cachedUserData?.about) || (isMyProfile && PingoSeal.shown != nil)\n        self.hasCommunity = data.linkedCommunityData != nil\n        self.firstName = user.firstName", 1),
    (NEW + "ProfileEditSession.swift", "import ProfileModel\n", "import ProfileModel\nimport PingoGram\n", 1),
    (NEW + "ProfileEditSession.swift", "        self.about = about ?? \"\"\n        self.group = nil\n        self.myProfile = MyProfileForm(originalAbout: about ?? \"\",", "        let about = PingoMark.visible(about) ?? \"\"\n        self.about = about\n        self.group = nil\n        self.myProfile = MyProfileForm(originalAbout: about,", 1),
    (NEW + "ProfileEditSession.swift", "accountData.updateAbout(about: self.about)", "accountData.updateAbout(about: PingoMark.adding(to: self.about, limit: Int(context.userLimits.maxAboutLength)))", 1),
    (NEW + "Actions/ProfileSharingHandler.swift", "import LocationUI\n", "import LocationUI\nimport PingoGram\n", 1),
    (NEW + "Actions/ProfileSharingHandler.swift", "as? CachedUserData {\n            return cachedData.about\n", "as? CachedUserData {\n            return PingoMark.visible(cachedData.about)\n", 1),
    (NEW + "ProfileHeaderView.swift", "import PeerInfoPaneNode\n", "import PeerInfoPaneNode\nimport PingoGram\nimport PingoGramUI\n", 1),
    (NEW + "ProfileHeaderView.swift", "    private let verificationMark = ComponentView<Empty>()\n", "    private let verificationMark = ComponentView<Empty>()\n    /// Left of the name, before the verifier's icon.\n    private let pingoBadge = PingoProfileBadge()\n", 1),
    (NEW + "ProfileHeaderView.swift", "        return [self.verificationMark.view, self.statusMark.view, self.badge.view].compactMap { view in", "        return [self.pingoBadge, self.verificationMark.view, self.statusMark.view, self.badge.view].compactMap { view in", 1),
    (NEW + "ProfileHeaderView.swift", "        let left: CGFloat = snapshot.verificationIconFileId != nil ? ProfileHeaderView.emojiStatusBadgeSize + 4.0 : 0.0\n",
     "        var left: CGFloat = snapshot.verificationIconFileId != nil ? ProfileHeaderView.emojiStatusBadgeSize + 4.0 : 0.0\n        if snapshot.hasPingo {\n            left += PingoProfileBadge.size.width + PingoProfileBadge.gap\n        }\n", 1),
    (NEW + "ProfileHeaderView.swift", "        // The credibility mark, after the emoji status (or 6 pt after the last line).\n", """        let pingoWasHidden = self.pingoBadge.isHidden
        self.pingoBadge.update(color: colors.name, isShown: snapshot.hasPingo, showsHint: !snapshot.isMyProfile, seal: snapshot.isMyProfile ? PingoSeal.shown : nil, sealColor: colors.premiumBadge)
        if snapshot.hasPingo {
            if self.pingoBadge.superview == nil {
                self.addSubview(self.pingoBadge)
            }
            let size = PingoProfileBadge.size
            let frame = CGRect(x: firstLineMinX - rooms.left, y: firstLineCenterY - size.height / 2.0, width: size.width, height: size.height)
            self.pingoBadge.transform = .identity
            self.pingoBadge.alpha = 1.0
            let pingoTransition: ComponentTransition = pingoWasHidden ? .immediate : transition
            pingoTransition.setFrame(view: self.pingoBadge, frame: frame)
            self.rest.markCenters[ObjectIdentifier(self.pingoBadge)] = CGPoint(x: frame.midX, y: frame.midY)
            let name: String? = snapshot.isMyProfile ? nil : (snapshot.firstName.isEmpty ? snapshot.title : snapshot.firstName)
            self.pingoBadge.open = { pingoShowProfileSheet(context: context, name: name) }
        }

        // The credibility mark, after the emoji status (or 6 pt after the last line).
""", 1),
    (NEW + "ProfileHeaderView.swift", "        for view in [self.verificationMark.view, self.statusMark.view, self.badge.view] {\n            guard let view, let markRest", "        for view in [self.pingoBadge, self.verificationMark.view, self.statusMark.view, self.badge.view] {\n            guard let view, let markRest", 1),

    # --- The level the user chose for their own profile
    (OLD + "PeerInfoHeaderNode.swift", "        #if DEBUG && false\n        if \"\".isEmpty {\n            let starRating: TelegramStarRating\n",
     """        if peer?.id == self.context.account.peerId, self.isSettings || self.isMyProfile, let chosen = pingoChosenRating() {
            self.currentStarRating = chosen
            self.currentPendingStarRating = nil
        }

        #if DEBUG && false
        if "".isEmpty {
            let starRating: TelegramStarRating
""", 1),
    (OLD + "PeerInfoScreen.swift", "    override public func viewDidAppear(_ animated: Bool) {\n        super.viewDidAppear(animated)\n",
     """    private var pingoShownLook = PingoSeal.profileLook

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if self.pingoShownLook != PingoSeal.profileLook {
            self.pingoShownLook = PingoSeal.profileLook
            if let (layout, navigationHeight) = self.validLayout {
                self.controllerNode.containerLayoutUpdated(layout: layout, navigationHeight: navigationHeight, transition: .immediate)
            }
        }
""", 1),
    (NEW + "ProfileSnapshotAdapter.swift", "            level = Int(starRating.level)\n        }\n", """            level = Int(starRating.level)
        }
        if isMyProfile, user.id == context.account.peerId, let chosen = pingoChosenRating() {
            level = Int(chosen.level)
        }
""", 1),
    (NEW + "Actions/ProfileHeaderTapHandler.swift", "import WalletSendScreen\n", "import WalletSendScreen\nimport PingoGramUI\n", 1),
    (NEW + "Actions/ProfileHeaderTapHandler.swift", "        guard let peer = environment.userPeer, let cachedUserData = environment.data?.cachedData as? CachedUserData, let starRating = cachedUserData.starRating else {\n",
     """        if let peer = environment.userPeer, peer.id == environment.context.account.peerId, let chosen = pingoChosenRating() {
            environment.push(ProfileLevelInfoScreen(context: environment.context, peer: peer, starRating: chosen, pendingStarRating: nil, customTheme: environment.presentationData.theme))
            return
        }
        guard let peer = environment.userPeer, let cachedUserData = environment.data?.cachedData as? CachedUserData, let starRating = cachedUserData.starRating else {
""", 1),
    (NEW + "Settings/SettingsScreenComponent.swift", "import EdgeEffect\n", "import EdgeEffect\nimport PingoGramUI\n", 1),
    (NEW + "Settings/SettingsScreenComponent.swift", "            self.core.host = self\n            self.core.install(in: self)\n", "            self.core.host = self\n            self.core.install(in: self)\n            NotificationCenter.default.addObserver(self, selector: #selector(self.pingoUpdateLevel), name: pingoOwnProfileChanged, object: nil)\n", 1),
    (NEW + "Settings/SettingsScreenComponent.swift", "        deinit {\n", """        @objc private func pingoUpdateLevel() {
            self.state?.updated(transition: .immediate)
        }

        deinit {
""", 1),
    # --- The verification mark the user chose for their own profile: the line under it
    (OLD + "ListItems/PeerInfoScreenCommentItem.swift", "import TelegramCore\n", "import TelegramCore\nimport PingoGram\n", 1),
    (OLD + "ListItems/PeerInfoScreenCommentItem.swift", "        case managedBot\n", "        case managedBot\n        case pingo(PingoSeal)\n", 1),
    (OLD + "ListItems/PeerInfoScreenCommentItem.swift", "ManagedBotInlineTextIcon\")?.withRenderingMode(.alwaysTemplate)\n", "ManagedBotInlineTextIcon\")?.withRenderingMode(.alwaysTemplate)\n                case let .pingo(seal):\n                    iconView.image = seal.image(size: 15.0)\n", 1),
    (OLD + "PeerInfoProfileItems.swift", "        if !isMyProfile {\n            if !data.isContact, user.botInfo == nil {\n",
     """        if isMyProfile, user.id == context.account.peerId, let seal = PingoSeal.shown, let note = seal.note {
            items[currentPeerInfoSection]!.append(PeerInfoScreenCommentItem(id: ItemVerification, icon: .pingo(seal), text: note))
        }
        
        // First in every person's profile: about when the account was made, and its number.
        let pingoNumber = "\\(user.id.id._internalGetInt64Value())"
        var pingoMade: PingoAccountView.Made?
        if let date = (data.cachedData as? CachedUserData)?.peerStatusSettings?.registrationDate?.split(separator: ".").compactMap({ Int32($0) }), date.count == 2, (1 ... 12).contains(date[0]) {
            // Telegram itself names the month for people who write first.
            pingoMade = PingoAccountView.Made(year: Int(date[1]), month: Int(date[0]), isExact: true)
        } else if let date = PingoCore.accountMade(user.id.id._internalGetInt64Value()) {
            pingoMade = PingoAccountView.Made(year: date.year, month: date.month, isExact: false)
        }
        items[.pingoAccount]!.append(PingoAccountItem(id: 0, made: pingoMade, number: pingoNumber, copy: {
            UIPasteboard.general.string = pingoNumber
            interaction.getController()?.present(UndoOverlayController(presentationData: presentationData, content: .copy(text: "ID скопирован"), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }), in: .current)
        }))
        
        if !isMyProfile {
            if !data.isContact, user.botInfo == nil {
""", 1),
    (OLD + "PeerInfoProfileItems.swift", "    case calls\n    case personalChannel\n", "    case calls\n    case pingoAccount\n    case personalChannel\n", 1),
    # The snow on this card sticks out of its upper edge.
    (OLD + "PeerInfoScreenItemSectionContainerNode.swift", "        for i in 0 ..< items.count {\n            let item = items[i]\n", "        self.itemContainerNode.clipsToBounds = !(items.first is PingoAccountItem)\n        for i in 0 ..< items.count {\n            let item = items[i]\n", 1),
    (OLD + "PeerInfoProfileItems.swift", "import WebUI\n", "import WebUI\nimport UndoUI\n", 1),
    (NEW + "ProfileSnapshotAdapter.swift", "        self.hasVerification = cachedUserData?.verification != nil\n", "        self.hasVerification = cachedUserData?.verification != nil || (isMyProfile && PingoSeal.shown?.note != nil)\n", 1),
    (NEW + "ProfileScreenComponent.swift", "import EdgeEffect\n", "import EdgeEffect\nimport PingoGramUI\n", 1),
    (NEW + "ProfileScreenComponent.swift", "                        footer = ProfileScreenComponent.peerVerification(component.data?.cachedData).flatMap { .verification($0) }\n",
     """                        let pingoVerification = self.snapshot?.isMyProfile == true ? pingoChosenVerification(peerId: component.peerId) : nil
                        footer = (pingoVerification ?? ProfileScreenComponent.peerVerification(component.data?.cachedData)).flatMap { .verification($0) }
""", 1),
    (NEW + "ProfileVerificationFooterView.swift", "import MultilineTextWithEntitiesComponent\n", "import MultilineTextWithEntitiesComponent\nimport PingoGram\nimport PingoGramUI\n", 1),
    (NEW + "ProfileVerificationFooterView.swift", "    private let text = ComponentView<Empty>()\n", "    private let text = ComponentView<Empty>()\n    private var pingoSealView: UIImageView?\n", 1),
    # The app's own picture stands over two wide spaces instead of an emoji from the server.
    (NEW + "ProfileVerificationFooterView.swift", "        let prefix = \"  \"\n", "        let pingoSeal = verification.iconFileId == pingoSealFileId ? PingoSeal.shown : nil\n        let prefix = pingoSeal == nil ? \"  \" : \"\\u{2003}\\u{2002}\"\n", 1),
    (NEW + "ProfileVerificationFooterView.swift", "        attributed.addAttribute(ChatTextInputAttributes.customEmoji,", "        if pingoSeal == nil {\n            attributed.addAttribute(ChatTextInputAttributes.customEmoji,", 1),
    (NEW + "ProfileVerificationFooterView.swift", "file: nil), range: NSRange(location: 0, length: 1))\n\n        let inset = ProfileInfoCardView.horizontalInset\n",
     """file: nil), range: NSRange(location: 0, length: 1))
        }

        let inset = ProfileInfoCardView.horizontalInset
        if let pingoSeal {
            let view = self.pingoSealView ?? UIImageView()
            if view.superview == nil {
                self.pingoSealView = view
                self.addSubview(view)
            }
            let side = floor(fontSize * 1.25)
            view.image = pingoSeal.image(size: side)
            view.tintColor = color
            view.frame = CGRect(x: inset, y: ProfileVerificationFooterView.verticalInset + floor((font.lineHeight - side) / 2.0), width: side, height: side)
        } else if let view = self.pingoSealView {
            self.pingoSealView = nil
            view.removeFromSuperview()
        }
""", 1),
    # Telegram draws up to three digits; a fourth has to be smaller.
    (PROFILE + "PeerInfoRatingComponent/Sources/PeerInfoRatingComponent.swift", "                titleScale = 0.8\n            } else {\n                titleScale = 0.6\n            }\n", "                titleScale = 0.8\n            } else {\n                titleScale = level < 1000 ? 0.6 : 0.45\n            }\n", 1),

    # --- Hidden tabs
    (ROOT_TABS, "import NewsScreen\n", "import NewsScreen\nimport PingoGram\nimport PingoGramUI\n", 1),
    (ROOT_TABS, "    private var permissionsDisposable: Disposable?\n", "    private var pingoTabs = (calls: false, news: false)\n    private var permissionsDisposable: Disposable?\n", 1),
    (ROOT_TABS, "        let tabBarController = TabBarControllerImpl(theme: self.presentationData.theme, strings: self.presentationData.strings)\n",
     "        self.pingoTabs = (showCallsTab, showNewsTab)\n        NotificationCenter.default.addObserver(self, selector: #selector(self.pingoUpdateTabs), name: pingoTabsChanged, object: nil)\n        NotificationCenter.default.addObserver(self, selector: #selector(self.pingoRelock), name: UIApplication.didEnterBackgroundNotification, object: nil)\n        PingoUpdateOffer.start(on: self, context: self.context)\n        let tabBarController = TabBarControllerImpl(theme: self.presentationData.theme, strings: self.presentationData.strings)\n", 1),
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
     "    func applyDeleteMessagesWithGlobalIds(_ requestedIds: [Int32]) {\n        let pingoKept = Set(pingoKeep(transaction.messageIdsForGlobalIds(requestedIds), transaction: transaction, mediaBox: mediaBox).map { $0.id })\n        let ids = requestedIds.filter { !pingoKept.contains($0) }\n", 1),
    (REPLAY, "    func applyDeleteMessages(_ ids: [MessageId]) {\n",
     "    func applyDeleteMessages(_ requestedIds: [MessageId]) {\n        let pingoKept = pingoKeep(requestedIds, transaction: transaction, mediaBox: mediaBox)\n        let ids = requestedIds.filter { !pingoKept.contains($0) }\n", 1),
    # Opening a channel or a group removes what the server no longer has. Kept messages stay, marked as up to date:
    # otherwise the same question would be asked again and again.
    (VALIDATION, """                                } else {
                                    _internal_deleteMessages(transaction: transaction, mediaBox: postbox.mediaBox, ids: [id])
""", """                                } else if pingoKeepsMissing(id, transaction: transaction, mediaBox: postbox.mediaBox) {
                                    if let channelPts {
                                        syncCoreHistoryValidationStamp(transaction: transaction, id: id, pts: channelPts, removingTag: nil)
                                    }
                                } else {
                                    _internal_deleteMessages(transaction: transaction, mediaBox: postbox.mediaBox, ids: [id])
""", 1),
    (VALIDATION, """                        if !validMessageIds.contains(id) {
                            _internal_deleteMessages(transaction: transaction, mediaBox: postbox.mediaBox, ids: [id])
""", """                        if !validMessageIds.contains(id) {
                            if pingoKeepsMissing(id, transaction: transaction, mediaBox: postbox.mediaBox) {
                                if let channelPts {
                                    syncCoreHistoryValidationStamp(transaction: transaction, id: id, pts: channelPts, removingTag: nil)
                                }
                                continue
                            }
                            _internal_deleteMessages(transaction: transaction, mediaBox: postbox.mediaBox, ids: [id])
""", 1),
    (VALIDATION, """                // The server no longer has it, whatever the view's tag (I-1: untagging it kept a ghost, stamped).
""", """                if pingoKeepsMissing(id, transaction: transaction, mediaBox: postbox.mediaBox) {
                    if let pts {
                        syncCoreHistoryValidationStamp(transaction: transaction, id: id, pts: pts, removingTag: nil)
                    }
                    continue
                }
                // The server no longer has it, whatever the view's tag (I-1: untagging it kept a ghost, stamped).
""", 1),
    # What was sent and deleted while the app is minimised: it stays connected and receives everything at once.
    (WAKEUP, "import TelegramPresentationData\n", "import TelegramPresentationData\nimport PingoGram\n", 1),
    (WAKEUP, "    private var accountsAndTasks: [(Account, Bool, AccountTasks)] = []\n",
     "    private var accountsAndTasks: [(Account, Bool, AccountTasks)] = []\n    private lazy var pingoStay = PingoStay(beginTask: self.beginBackgroundTask, endTask: self.endBackgroundTask, changed: { [weak self] in\n        self?.checkTasks()\n    })\n", 1),
    (WAKEUP, "        var endTaskAfterTransactionsComplete: UIBackgroundTaskIdentifier?\n        \n        if self.inForeground ||",
     "        self.pingoStay.update(isInBackground: !self.inForeground && !self.accountsAndTasks.isEmpty, othersPlay: self.hasActiveAudioSession || hasActiveCalls)\n        \n        var endTaskAfterTransactionsComplete: UIBackgroundTaskIdentifier?\n        \n        if self.inForeground ||", 1),
    (WAKEUP, "        if self.inForeground || self.hasActiveAudioSession || self.isInBackgroundExtension ||", "        if self.inForeground || self.pingoStay.isOn || self.hasActiveAudioSession || self.isInBackgroundExtension ||", 1),
    (WAKEUP, "                if (self.inForeground && primary) ||", "                if self.pingoStay.isOn || (self.inForeground && primary) ||", 1),
    # The same comparison after a long time offline.
    (CORE + "State/StoredMessageConfirmation.swift", """    var channelIds: [MessageId] = []
    for id in ids {
        if id.peerId.namespace == Namespaces.Peer.CloudChannel {
            channelIds.append(id)
""", """    var channelIds: [MessageId] = []
    for id in ids where !pingoKeepsMissing(id, transaction: transaction, mediaBox: mediaBox) {
        if id.peerId.namespace == Namespaces.Peer.CloudChannel {
            channelIds.append(id)
""", 1),
    (STATUS + "BUILD", "    deps = [\n        \"//submodules/AsyncDisplayKit\",\n        \"//submodules/TelegramCore\",\n", "    deps = [\n        \"//submodules/PingoGram\",\n        \"//submodules/AsyncDisplayKit\",\n        \"//submodules/TelegramCore\",\n", 1),
    (STATUS + "Sources/StringForMessageTimestampStatus.swift", "import AccountContext\n", "import AccountContext\nimport PingoGram\n", 1),
    (STATUS + "Sources/StringForMessageTimestampStatus.swift", "    if let repeatPeriod = message.scheduleRepeatPeriod {\n        let repeatString: String\n",
     "    if let pingoMelted = PingoCore.shared?.deletionTime(account: context.account.id.int64, peer: message.id.peerId.toInt64(), space: message.id.namespace, id: message.id.id) {\n        // The invisible first character tells the time label to put the penguin before it.\n        return \"\\u{2063}растаяло в \\(stringForMessageTimestamp(timestamp: Int32(pingoMelted), dateTimeFormat: dateTimeFormat))\"\n    }\n\n    if let repeatPeriod = message.scheduleRepeatPeriod {\n        let repeatString: String\n", 1),

    # --- The first screen: nature photos instead of Telegram's tour
    (SPLASH, "import RMIntro\n",
     "import PingoGram\n", 1),
    (SPLASH, "    private let controller: RMIntroViewController\n",
     "    private let welcomeView = PingoWelcomeView()\n", 1),
    (SPLASH, "    private let startButton: SolidRoundedButtonNode\n    \n",
     "", 1),
    (SPLASH, """        let suggestedLocalization = self.suggestedLocalization
        
        let localizationSignal = SSignal(generator: { subscriber in
            let disposable = suggestedLocalization.get().start(next: { localization in
                guard let localization = localization else {
                    return
                }
                
                var continueWithLanguageString: String = "Continue"
                for entry in localization.extractedEntries {
                    switch entry {
                        case let .string(key, value):
                            if key == "Login.ContinueWithLocalization" {
                                continueWithLanguageString = value
                            }
                        default:
                            break
                    }
                }
                
                if let available = localization.availableLocalizations.first, available.languageCode != "en" {
                    let value = TGSuggestedLocalization(info: TGAvailableLocalization(title: available.title, localizedTitle: available.localizedTitle, code: available.languageCode), continueWithLanguageString: continueWithLanguageString, chooseLanguageString: "Choose Language", chooseLanguageOtherString: "Choose Language", englishLanguageNameString: "English")
                    subscriber.putNext(value)
                }
            }, completed: {
                subscriber.putCompletion()
            })
            
            return SBlockDisposable(block: {
                disposable.dispose()
            })
        })
        
        self.controller = RMIntroViewController(backgroundColor: theme.list.plainBackgroundColor, primaryColor: theme.list.itemPrimaryTextColor, buttonColor: theme.intro.startButtonColor, accentColor: theme.list.itemAccentColor, regularDotColor: theme.intro.dotColor, highlightedDotColor: theme.list.itemAccentColor, suggestedLocalizationSignal: localizationSignal)
        
        // The tour is shown in English (it reads the en bundle); the page indicator's VoiceOver label follows it.
        self.controller.pageAccessibilityLabel = defaultPresentationStrings.VoiceOver_Common_Page
        self.controller.pageAccessibilityValue = { page, count in
            return defaultPresentationStrings.Items_NOfM("\\(page)", "\\(count)").string
        }

        self.startButton = SolidRoundedButtonNode(title: "Start Messaging", theme: SolidRoundedButtonTheme(theme: theme), glass: false, height: 50.0, cornerRadius: 50.0 * 0.5, isShimmering: true)
        self.startButton.accessibilityIdentifier = "Auth.Welcome.StartButton"

""",
     "", 1),
    (SPLASH, "        self.statusBar.statusBarStyle = theme.intro.statusBarStyle.style\n",
     "        self.statusBar.statusBarStyle = .White\n", 1),
    (SPLASH, """        self.controller.startMessaging = { [weak self] in
            self?.activateLocalization("en")
        }
        self.controller.startMessagingInAlternativeLanguage = { [weak self] code in
            if let code = code {
                self?.activateLocalization(code)
            }
        }
        
        self.startButton.pressed = { [weak self] in
            self?.activateLocalization("en")
        }
        
        self.controller.createStartButton = { [weak self] width in
            let _ = self?.startButton.updateLayout(width: width, transition: .immediate)
            return self?.startButton.view
        }
""",
     """        self.welcomeView.start = { [weak self] code in
            self?.activateLocalization(code)
        }
""", 1),
    (SPLASH, """        self.displayNodeDidLoad()
    }
    
    func animateIn() {
        self.controller.animateIn()
    }
    
    // The intro view may sit in a band (iPhone Duo's side strip, see introFrame(layout:)); these frames are
    // handed to the next screen's node, which fills the window, so they are offset out of the intro view.
    var buttonFrame: CGRect {
        return self.startButton.frame.offsetBy(dx: self.controller.defaultFrame.minX, dy: self.controller.defaultFrame.minY)
    }
    
    var buttonTitle: String {
        return self.startButton.title ?? ""
    }
    
    var animationSnapshot: UIView? {
        let snapshotView: UIView? = self.controller.createAnimationSnapshot()
        guard let snapshot = snapshotView else {
            return nil
        }
        snapshot.frame = snapshot.frame.offsetBy(dx: self.controller.defaultFrame.minX, dy: self.controller.defaultFrame.minY)
        return snapshot
    }
    
    var textSnaphot: UIView? {
        let snapshotView: UIView? = self.controller.createTextSnapshot()
        guard let snapshot = snapshotView else {
            return nil
        }
        snapshot.frame = snapshot.frame.offsetBy(dx: self.controller.defaultFrame.minX, dy: self.controller.defaultFrame.minY)
        return snapshot
    }
    
    // iPhone Duo: beside a side strip the intro (logo, pages, Start Messaging) keeps to the band between the
    // side insets, centered on the full width on the unfolded screen (authorizationContentBand). With equal insets
    // (every other phone) it fills the window as before.
    private func introFrame(layout: ContainerViewLayout) -> CGRect {
        let (bandMinX, bandWidth) = authorizationContentBand(layout: layout)
        return CGRect(origin: CGPoint(x: bandMinX, y: 0.0), size: CGSize(width: bandWidth, height: layout.size.height))
    }
    
    private func addControllerIfNeeded() {
        if !self.controller.isViewLoaded || self.controller.view.superview == nil {
            self.displayNode.view.addSubview(self.controller.view)
            if let layout = self.validLayout {
                controller.view.frame = self.introFrame(layout: layout)
            }
            self.controller.viewDidAppear(false)
        }
    }
    
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.addControllerIfNeeded()
        self.controller.viewWillAppear(false)
    }
    
    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        
        controller.viewDidAppear(animated)
    }
    
    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        
        controller.viewWillDisappear(animated)
    }
    
    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        
        controller.viewDidDisappear(animated)
    }
    
    public override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        
        self.validLayout = layout
        let controllerFrame = self.introFrame(layout: layout)
        self.controller.defaultFrame = controllerFrame
        
        self.controllerNode.containerLayoutUpdated(layout, navigationBarHeight: 0.0, transition: transition)
        
        self.addControllerIfNeeded()
        if case .immediate = transition {
            self.controller.view.frame = controllerFrame
        } else {
            UIView.animate(withDuration: 0.3, animations: {
                self.controller.view.frame = controllerFrame
            })
        }
    }
    
""",
     """        self.displayNode.view.addSubview(self.welcomeView)
        self.displayNodeDidLoad()
    }
    
    func animateIn() {
    }
    
    var buttonFrame: CGRect {
        return self.welcomeView.pressedButton.frame
    }
    
    var buttonTitle: String {
        return self.welcomeView.pressedButton.title
    }
    
    private lazy var leavingViews = self.welcomeView.leavingViews()
    
    var animationSnapshot: UIView? {
        self.leavingViews = self.welcomeView.leavingViews()
        return self.leavingViews.logo
    }
    
    var textSnaphot: UIView? {
        return self.leavingViews.rest
    }
    
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.welcomeView.setVisible(true)
    }
    
    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        self.welcomeView.setVisible(false)
    }
    
    public override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        
        self.validLayout = layout
        self.controllerNode.containerLayoutUpdated(layout, navigationBarHeight: 0.0, transition: transition)
        self.welcomeView.frame = CGRect(origin: CGPoint(), size: layout.size)
        self.welcomeView.update(size: layout.size, insets: UIEdgeInsets(top: layout.statusBarHeight ?? layout.intrinsicInsets.top, left: layout.safeInsets.left, bottom: layout.intrinsicInsets.bottom, right: layout.safeInsets.right))
    }
    
""", 1),
    (SPLASH, "            strongSelf.controller.isEnabled = false\n            strongSelf.startButton.alpha = 0.6\n",
     "            strongSelf.welcomeView.isBusy = true\n", 1),
    (SPLASH, "TelegramEngineUnauthorized(account: strongSelf.account).localization.downloadAndApplyLocalization(accountManager: accountManager, languageCode: code).start(completed: {",
     """(TelegramEngineUnauthorized(account: strongSelf.account).localization.downloadAndApplyLocalization(accountManager: accountManager, languageCode: code)
            |> `catch` { _ -> Signal<Void, NoError> in
                return .complete()
            }
            |> timeout(12.0, queue: Queue.mainQueue(), alternate: .complete())).start(completed: {""", 1),
    (SPLASH, "                    self?.controller.isEnabled = true\n                    self?.startButton.alpha = 1.0\n",
     "                    self?.welcomeView.isBusy = false\n", 1),
    ("submodules/AuthorizationUI/BUILD", "        \"//submodules/RMIntro:RMIntro\",\n",
     "        \"//submodules/PingoGram:PingoGram\",\n", 1),

    # --- Accounts by their keys, bots, and the media of deleted messages
    (BACKUP, "        case additionalDatacenterKeys\n    }\n", "        case additionalDatacenterKeys\n        case isBot\n    }\n", 1),
    (BACKUP, "    public var additionalDatacenterKeys: [Int32: DatacenterKey]\n", "    public var additionalDatacenterKeys: [Int32: DatacenterKey]\n    public var isBot: Bool?\n", 1),
    (BACKUP, "        additionalDatacenterKeys: [Int32: DatacenterKey]\n    ) {\n", "        additionalDatacenterKeys: [Int32: DatacenterKey],\n        isBot: Bool? = nil\n    ) {\n        self.isBot = isBot\n", 1),
    (BACKUP, "forKey: .additionalDatacenterKeys) ?? [:]\n", "forKey: .additionalDatacenterKeys) ?? [:]\n        self.isBot = try container.decodeIfPresent(Bool.self, forKey: .isBot)\n", 1),
    (BACKUP, "        try container.encode(self.additionalDatacenterKeys, forKey: .additionalDatacenterKeys)\n", "        try container.encode(self.additionalDatacenterKeys, forKey: .additionalDatacenterKeys)\n        try container.encodeIfPresent(self.isBot, forKey: .isBot)\n", 1),
    (ACCOUNT, "                            transaction.setState(backupState)\n", "                            transaction.setState(backupState)\n                            if backupData.isBot == true {\n                                transaction.setKeychainEntry(Data([1]), forKey: pingoBotKey)\n                            }\n", 1),
    # The new way of syncing asks for the chat list in one batch with everything else, which a bot cannot do.
    (ACCOUNT, "storedUseLeanSyncCore(transaction: transaction, inputs: leanSyncCoreInputs, accountId: id.int64)\n", "storedUseLeanSyncCore(transaction: transaction, inputs: leanSyncCoreInputs, accountId: id.int64) && transaction.keychainEntryForKey(pingoBotKey) == nil\n", 1),
    (ACCOUNT, "            additionalDatacenterKeys: additionalDatacenterKeys\n        )\n", "            additionalDatacenterKeys: additionalDatacenterKeys,\n            isBot: transaction.keychainEntryForKey(pingoBotKey) == nil ? nil : true\n        )\n", 1),
    (CORE + "Network/Network.swift", "public func retryRequest<T>(signal: Signal<T, MTRpcError>) -> Signal<T, NoError> {\n    return signal\n", "public func retryRequest<T>(signal: Signal<T, MTRpcError>) -> Signal<T, NoError> {\n    return pingoStopForBots(signal)\n", 1),
    (CORE + "Network/Network.swift", "        if error.errorDescription == \"FROZEN_METHOD_INVALID\" {\n            return false\n", "        if error.errorDescription == \"FROZEN_METHOD_INVALID\" || error.errorDescription == \"BOT_METHOD_INVALID\" {\n            return false\n", 1),
    (CORE + "State/FetchChatList.swift", "                        if error.errorDescription == \"FROZEN_METHOD_INVALID\" {\n", "                        if error.errorDescription == \"FROZEN_METHOD_INVALID\" || error.errorDescription == \"BOT_METHOD_INVALID\" {\n", 1),
    (CORE + "State/FetchChatList.swift", "offsetPeer: peer, limit: limit, hash: hash))\n", "offsetPeer: peer, limit: limit, hash: hash)) |> pingoForBots(Api.messages.Dialogs.dialogs(.init(flags: 0, topics: nil, dialogs: [], messages: [], chats: [], users: [])))\n", 1),
    (CORE + "State/Holes.swift", "    return HistoryFillRequestBuild(request: request, implicitelyFillHole: implicitelyFillHole, minMaxRange: minMaxRange)\n", "    return HistoryFillRequestBuild(request: request |> pingoForBots(Api.messages.Messages.messages(.init(messages: [], topics: [], chats: [], users: []))), implicitelyFillHole: implicitelyFillHole, minMaxRange: minMaxRange)\n", 1),
    # Files of deleted messages: no cleaning takes them, by hand, by age or by size, until their message goes for good.
    (MEDIA_BOX, """                    if !force {
                        if self.fileContexts[id] != nil {
                            count += 3
""", """                    if force {
                        unlink(self.pingoKeptPath(id))
                    } else {
                        if self.pingoIsKept(id) {
                            count += 3
                            reportProgress(count)
                            continue
                        }
                        if self.fileContexts[id] != nil {
                            count += 3
""", 1),
    (MEDIA_BOX, """                    if !force {
                        if self.fileContexts[id] != nil {
                            continue
""", """                    if force {
                        unlink(self.pingoKeptPath(id))
                    } else {
                        if self.pingoIsKept(id) {
                            continue
                        }
                        if self.fileContexts[id] != nil {
                            continue
""", 1),
    (CLEANUP, """                    tempDatabase.topByAccessTime { size, filePaths in
                        if isCancelled() {
                            return false
                        }
                        remainingSize -= size
""", """                    let pingoKept = Set((try? FileManager.default.contentsOfDirectory(atPath: MediaBox.pingoKeptFolder(basePath: totalSizeBasedPath))) ?? [])
                    tempDatabase.topByAccessTime { size, filePaths in
                        if isCancelled() {
                            return false
                        }
                        remainingSize -= size
                        if !pingoKept.isEmpty && filePaths.contains(where: { pingoKept.contains(($0 as NSString).lastPathComponent) }) {
                            return remainingSize > Int64(bytesLimit)
                        }
""", 1),
    (CORE + "TelegramEngine/Messages/DeleteMessages.swift", """    var resourceIds: [MediaResourceId] = []
    if deleteMedia {
        for id in ids {
""", """    PingoKeptMedia.release(ids, transaction: transaction, mediaBox: mediaBox)
    pingoForget(ids, mediaBox: mediaBox)
    var resourceIds: [MediaResourceId] = []
    if deleteMedia {
        for id in ids {
""", 1),
    (CORE + "TelegramEngine/Messages/DeleteMessages.swift", "    transaction.clearHistory(peerId, threadId: threadId, minTimestamp: nil, maxTimestamp: nil, namespaces: namespaces, forEachMedia: { _ in\n    })\n", "    pingoForgetCleared(peerId: peerId, transaction: transaction, mediaBox: mediaBox) { forEachMedia in\n        transaction.clearHistory(peerId, threadId: threadId, minTimestamp: nil, maxTimestamp: nil, namespaces: namespaces, forEachMedia: forEachMedia)\n    }\n", 1),
    (CORE + "TelegramEngine/Messages/DeleteMessages.swift", "    transaction.clearHistory(peerId, threadId: threadId, minTimestamp: minTimestamp, maxTimestamp: maxTimestamp, namespaces: namespaces, forEachMedia: { _ in\n    })\n", "    pingoForgetCleared(peerId: peerId, transaction: transaction, mediaBox: mediaBox) { forEachMedia in\n        transaction.clearHistory(peerId, threadId: threadId, minTimestamp: minTimestamp, maxTimestamp: maxTimestamp, namespaces: namespaces, forEachMedia: forEachMedia)\n    }\n", 1),
    (APP, "        self.accountManagerState = extractAccountManagerState(records: accountManager._internalAccountRecordsSync())\n", "        pingoRestoreAccounts(accountManager: accountManager)\n        self.accountManagerState = extractAccountManagerState(records: accountManager._internalAccountRecordsSync())\n", 1),

    # --- One-time media: see PingoStoreHook
    # Kept by an earlier build it is not among the photos and videos the viewer pages through, so it opens alone.
    ("submodules/GalleryData/Sources/GalleryData.swift", """    var stream = false
    var autoplayingVideo = false
    var landscape = false
    var timecode: Double? = nil
""", """    if message.id.namespace == Namespaces.Message.Cloud && !message.tags.contains(.photoOrVideo) && !message.containsSecretMedia && message.media.contains(where: { $0 is TelegramMediaImage || (($0 as? TelegramMediaFile).flatMap { $0.isVideo && !$0.isAnimated && !$0.isInstantVideo } ?? false) }) {
        standalone = true
    }

    var stream = false
    var autoplayingVideo = false
    var landscape = false
    var timecode: Double? = nil
""", 1),
    (POSTBOX, "    private let tempDir: TempBoxDirectory?\n    \n    private let ipc", "    private let tempDir: TempBoxDirectory?\n    fileprivate var pingoMediaBox: MediaBox?\n    \n    private let ipc", 1),
    (POSTBOX, "        let isInTransaction = self.isInTransaction\n        \n        self.impl = ", "        let isInTransaction = self.isInTransaction\n        let pingoMediaBox = self.mediaBox\n        \n        self.impl = ", 1),
    (POSTBOX, "                isInTransaction: isInTransaction\n            )\n            return impl\n", "                isInTransaction: isInTransaction\n            )\n            impl.pingoMediaBox = pingoMediaBox\n            return impl\n", 1),
    (POSTBOX, """            if case let .update(updatedMessage) = update(message) {
                self.messageHistoryTable.updateMessage(id, message: updatedMessage, """, """            if case let .update(requestedMessage) = update(message) {
                let updatedMessage = PingoStoreHook.merged(message, requestedMessage, mediaBox: self.pingoMediaBox)
                self.messageHistoryTable.updateMessage(id, message: updatedMessage, """, 1),
    (POSTBOX, """    fileprivate func addMessages(transaction: Transaction, messages: [StoreMessage], location: AddMessagesLocation) -> [Int64: MessageId] {
""", """    fileprivate func addMessages(transaction: Transaction, messages requestedMessages: [StoreMessage], location: AddMessagesLocation) -> [Int64: MessageId] {
        let messages = requestedMessages.map { message -> StoreMessage in
            guard PingoStoreHook.matters?(message) == true, case let .Id(id) = message.id, let index = self.messageHistoryIndexTable.getIndex(id), let stored = self.messageHistoryTable.getMessage(index) else {
                return message
            }
            return PingoStoreHook.merged(self.renderIntermediateMessage(stored), message, mediaBox: self.pingoMediaBox)
        }
""", 1),

    # --- Stories without the author's ban. Sharing stays as it was: the server refuses it.
    (STORY + "StoryItemContentComponent.swift", "aptureProtected: component.item.isForwardingDisabled,", "aptureProtected: component.item.pingoIsCaptureProtected,", 4),
    (STORY + "StoryItemSetContainerComponent.swift", "                    } else if !component.slice.item.storyItem.isForwardingDisabled {\n                        let saveText", "                    } else if !component.slice.item.storyItem.pingoIsCaptureProtected {\n                        let saveText", 1),
    (PROFILE + "PeerInfoVisualMediaPaneNode/Sources/PeerInfoStoryPaneNode.swift", "if let item = item as? VisualMediaItem, item.story.isForwardingDisabled {", "if let item = item as? VisualMediaItem, item.story.pingoIsCaptureProtected {", 1),

    # --- Ghost mode: what the server is not told. A request that leaves a trace is left out where it is made, and
    # what waits for its answer goes on as if it had come.
    (CORE + "SecretChats/SetSecretChatMessageAutoremoveTimeoutInteractively.swift", "func _internal_addSecretChatMessageScreenshot(account: Account, peerId: PeerId) -> Signal<Void, NoError> {\n", "func _internal_addSecretChatMessageScreenshot(account: Account, peerId: PeerId) -> Signal<Void, NoError> {\n    if PingoGhost.hides(.screenshots) {\n        return .complete()\n    }\n", 1),
    ("submodules/GalleryUI/Sources/SecretMediaPreviewController.swift", "                    if strongSelf.messageId.peerId.namespace == Namespaces.Peer.CloudUser {\n                        let _ = enqueueMessages(", "                    if PingoGhost.hides(.screenshots) {\n                        // Others are not told.\n                    } else if strongSelf.messageId.peerId.namespace == Namespaces.Peer.CloudUser {\n                        let _ = enqueueMessages(", 1),
    (CORE + "State/ManagedAccountPresence.swift", "            let timer = SignalKitTimer(timeout: 30.0,", "            let isGhost = PingoGhost.hides(.online)\n            let timer = SignalKitTimer(timeout: isGhost ? 10.0 : 30.0,", 1),
    (CORE + "State/ManagedAccountPresence.swift", "updateStatus(offline: .boolFalse)", "updateStatus(offline: isGhost ? .boolTrue : .boolFalse)", 1),
    (CORE + "State/ManagedLocalInputActivities.swift", "            if peerId == accountPeerId {\n                return .complete()\n", "            if peerId == accountPeerId || PingoGhost.hides(activity) {\n                return .complete()\n", 1),
    (CORE + "State/ManagedSynchronizeViewStoriesOperations.swift", "    guard let inputPeer = apiInputPeer(peer) else {\n", "    guard !PingoGhost.hides(.stories), let inputPeer = apiInputPeer(peer) else {\n", 1),
    (CORE + "TelegramEngine/Messages/Stories.swift", "            return account.network.request(Api.functions.stories.incrementStoryViews(", "            if PingoGhost.hides(.stories) {\n                return .complete()\n            }\n            return account.network.request(Api.functions.stories.incrementStoryViews(", 1),
    (CORE + "State/ManagedSynchronizeConsumeMessageContentsOperations.swift", "-> Signal<Void, NoError> {\n    if peerId.namespace == Namespaces.Peer.CloudUser", "-> Signal<Void, NoError> {\n    if PingoGhost.hides(.read) {\n        return .complete()\n    }\n    if peerId.namespace == Namespaces.Peer.CloudUser", 1),
    (CORE + "State/PendingThreadReads.swift", "            sent = .single(Void())\n        case let .discussion", "            sent = .single(Void())\n        case .some where PingoGhost.hides(.read):\n            sent = .single(Void())\n        case let .discussion", 1),
    (CORE + "State/SynchronizePeerReadState.swift", "        if maxIncomingReadIndex.timestamp <= 0 {\n            return .single(readState)", "        if maxIncomingReadIndex.timestamp <= 0 || PingoGhost.hides(.read) {\n            return .single(readState)", 1),
    (CORE + "State/SynchronizePeerReadState.swift", "                    if markedUnread {\n                        pushSignal = pushSignal\n", "                    if PingoGhost.hides(.read) {\n                        pushSignal = .complete()\n                    }\n                    if markedUnread {\n                        pushSignal = pushSignal\n", 2),
    (CORE + "State/Core/SyncCoreReadStateExecutors.swift", "= readState, maxIncomingReadIndex.timestamp > 0 else {", "= readState, maxIncomingReadIndex.timestamp > 0, !PingoGhost.hides(.read) else {", 1),
    (CORE + "State/Core/SyncCoreReadStateExecutors.swift", "            switch inputPeer {\n            case let .inputPeerChannel(inputPeerChannelData):\n                read =", "            switch inputPeer {\n            case _ where PingoGhost.hides(.read):\n                read = .single(Void())\n            case let .inputPeerChannel(inputPeerChannelData):\n                read =", 1),
    (CORE + "State/Core/SyncCoreReadStateExecutors.swift", "        case let .discussion(inputPeer)?:\n            sent =", "        case .some where PingoGhost.hides(.read):\n            sent = .single(Void())\n        case let .discussion(inputPeer)?:\n            sent =", 1),
    (CORE + "TelegramEngine/Messages/MarkAllChatsAsRead.swift", "        guard let result = result else {\n", "        guard !PingoGhost.hides(.read), let result = result else {\n", 1),

    # --- Protected chats: screenshots, copying and saving. The server refuses to forward from there, so such a forward
    # is sent as a new message with the same text and files, uploaded again; see PingoCopies.
    (CORE + "Utils/MessageUtils.swift", "    func isCopyProtected() -> Bool {\n", """    func isCopyProtected() -> Bool {
        return self.isForwardProtected() && !PingoRestrictions.allowsProtected(self.id.peerId)
    }

    func isForwardProtected() -> Bool {
""", 1),
    (CORE + "Utils/PeerUtils.swift", "    var isCopyProtectionEnabled: Bool {\n", """    var isCopyProtectionEnabled: Bool {
        return self.isForwardProtectionEnabled && !PingoRestrictions.allowsProtected(self.id)
    }

    var isForwardProtectionEnabled: Bool {
""", 1),
    (REPLAY, "let peer = transaction.getPeer(message.id.peerId), peer.isCopyProtectionEnabled {", "let peer = transaction.getPeer(message.id.peerId), peer.isForwardProtectionEnabled {", 1),
    (CONTENT, "copyProtectionEnabled = cachedUserData.flags.contains(.copyProtectionEnabled) || cachedUserData.flags.contains(.myCopyProtectionEnabled)\n", "copyProtectionEnabled = cachedUserData.pingoIsCopyProtected\n", 1),
    (CONTENT, "myCopyProtectionEnabled = cachedUserData.flags.contains(.myCopyProtectionEnabled)\n", "myCopyProtectionEnabled = cachedUserData.flags.contains(.myCopyProtectionEnabled) && cachedUserData.pingoIsCopyProtected\n", 1),
    ("submodules/TelegramUI/Sources/ChatHistoryListNode.swift", "isCopyProtectionEnabled = cachedUserData.flags.contains(.copyProtectionEnabled) || cachedUserData.flags.contains(.myCopyProtectionEnabled)\n", "isCopyProtectionEnabled = cachedUserData.pingoIsCopyProtected\n", 1),
    ("submodules/TelegramUI/Sources/StoreDownloadedMedia.swift", "cachedUserData.flags.contains(.copyProtectionEnabled) || cachedUserData.flags.contains(.myCopyProtectionEnabled) {", "cachedUserData.pingoIsCopyProtected {", 1),
    ("submodules/TelegramUI/Sources/StoreDownloadedMedia.swift", "if channel.flags.contains(.copyProtectionEnabled) {", "if channel.isCopyProtectionEnabled {", 1),
    ("submodules/GalleryUI/Sources/GalleryController.swift", "return (message, cachedUserData.flags.contains(.copyProtectionEnabled) || cachedUserData.flags.contains(.myCopyProtectionEnabled))", "return (message, cachedUserData.pingoIsCopyProtected)", 1),
    (ACTIONS, "if !isForwardingDisabled && !isCopyProtected && !replacementMessage.containsSecretMedia", "if !isForwardingDisabled && replacementMessage.pingoCanForward && !replacementMessage.containsSecretMedia", 1),
    (ACTIONS, "        if data.messageActions.options.contains(.forward) {\n            if !isCopyProtected {\n", "        if data.messageActions.options.contains(.forward) {\n            if !isCopyProtected && message.pingoCanForward {\n", 1),
    (ACTIONS, "if message.id.peerId.namespace != Namespaces.Peer.SecretChat && !message.isCopyProtected() {", "if message.id.peerId.namespace != Namespaces.Peer.SecretChat && message.pingoCanForward {", 1),
    (ACTIONS, "if !isAction && !message.isCopyProtected() && !isShareProtected {", "if !isAction && message.pingoCanForward && !isShareProtected {", 1),
    (ACTIONS, "!message.id.peerId.isReplies && !message.isCopyProtected() && !isShareProtected {", "!message.id.peerId.isReplies && message.pingoCanForward && !isShareProtected {", 1),
    ("submodules/TelegramUI/Sources/Chat/ChatMessageActionOptions.swift", "            if message.isCopyProtected() {\n                canReplyInAnotherChat = false\n", "            if message.isForwardProtected() {\n                canReplyInAnotherChat = false\n", 1),
    (PROFILE + "PeerInfoData/Sources/PeerInfoData.swift", "cachedUserData.flags.contains(.copyProtectionEnabled) || cachedUserData.flags.contains(.myCopyProtectionEnabled) {", "cachedUserData.pingoIsCopyProtected {", 1),
    ("submodules/TelegramUI/Components/ShareScreen/Sources/ShareScreenSendCoordinator.swift", "if message.isCopyProtected() { return true }", "if !message.pingoCanForward { return true }", 1),
    (CORE + "TelegramEngine/Data/PeersData.swift", "return cachedPeerData.flags.contains(.copyProtectionEnabled)", "return cachedPeerData.flags.contains(.copyProtectionEnabled) && cachedPeerData.pingoIsCopyProtected", 1),
    (CORE + "TelegramEngine/Data/PeersData.swift", "return group.flags.contains(.copyProtectionEnabled)", "return group.isCopyProtectionEnabled", 1),
    (CORE + "TelegramEngine/Data/PeersData.swift", "return channel.flags.contains(.copyProtectionEnabled)", "return channel.isCopyProtectionEnabled", 1),
    (CORE + "TelegramEngine/Data/PeersData.swift", "return cachedData.flags.contains(.myCopyProtectionEnabled)", "return cachedData.flags.contains(.myCopyProtectionEnabled) && cachedData.pingoIsCopyProtected", 1),
    (CORE + "PendingMessages/EnqueueMessage.swift", "                if let sourceMessage = forwardedMessageToBeReuploaded(transaction: transaction, id: sourceId) {\n", "                let pingoCopied = pingoMessageToCopy(transaction: transaction, id: sourceId)\n                if let sourceMessage = pingoCopied ?? forwardedMessageToBeReuploaded(transaction: transaction, id: sourceId) {\n", 1),
    (CORE + "PendingMessages/EnqueueMessage.swift", "                            mediaReference = .standalone(media: media)\n                        }\n                    }\n                    var text = sourceMessage.text\n", "                            mediaReference = .standalone(media: media)\n                        }\n                    } else if pingoCopied != nil {\n                        mediaReference = pingoCopy(of: sourceMessage)?.first\n                    }\n                    var text = sourceMessage.text\n", 1),
    (CORE + "PendingMessages/EnqueueMessage.swift", "                    updatedMessages.append((transformedMedia, .message(text: text, attributes: forwardCopyRequestedAttributes(sourceAttributes: sourceMessage.attributes, ", "                    updatedMessages.append((transformedMedia || pingoCopied != nil, .message(text: text, attributes: forwardCopyRequestedAttributes(sourceAttributes: pingoCopied == nil ? sourceMessage.attributes : pingoCopiedAttributes(sourceMessage), ", 1),
    (CORE + "PendingMessages/PendingMessageUploadedContent.swift", "        if let resource = file.resource as? CloudDocumentMediaResource {\n            if peerId.namespace == Namespaces.Peer.SecretChat {\n", "        if let resource = file.resource as? CloudDocumentMediaResource, !pingoIsCopy(file) || peerId.namespace == Namespaces.Peer.SecretChat {\n            if peerId.namespace == Namespaces.Peer.SecretChat {\n", 1),
    (CORE + "PendingMessages/PendingMessageUploadedContent.swift", "    if image.video != nil {\n        predownloadedResource = .single(.none)\n", "    if image.video != nil || largestRepresentation.resource is CloudPhotoSizeMediaResource {\n        predownloadedResource = .single(.none)\n", 1),
    (CORE + "State/ApplyUpdateMessage.swift", "    if fromResource is CloudFileMediaResource || ", "    if fromResource is CloudPhotoSizeMediaResource || fromResource is CloudDocumentSizeMediaResource || fromResource is CloudFileMediaResource || ", 1),

    # --- The badge behind the camera cutout
    (APP, "            presentationDataPromise.set(sharedContext.presentationData)\n",
     """            presentationDataPromise.set(sharedContext.presentationData)
            if let window = self.window {
                pingoShowBadge(window: window, presentationData: sharedContext.presentationData)
            }
            pingoWatchAccounts(sharedContext: sharedContext)
""", 1),

    # --- Snow on deleted messages
    (BACKGROUND + "BUILD", "    	\"//submodules/AppBundle:AppBundle\",\n",
     """    	"//submodules/AppBundle:AppBundle",
        "//submodules/PingoGram:PingoGram",
""", 1),
    (BACKGROUND + "Sources/ChatMessageBackground.swift", "public class ChatMessageBackground: ASDisplayNode {\n",
     """/// A deleted message, with snow on it.
public struct PingoSnowCap: Equatable {
    public let message: String
    public let deletedAt: Int32
    public let isDark: Bool

    public init(message: String, deletedAt: Int32, isDark: Bool) {
        self.message = message
        self.deletedAt = deletedAt
        self.isDark = isDark
    }
}

public class ChatMessageBackground: ASDisplayNode {
    private var pingoCapView: PingoSnowCapView?
    public var pingoCap: PingoSnowCap? {
        didSet {
            if self.pingoCap != nil || oldValue != nil {
                self.updatePingoCap()
            }
        }
    }

    /// The bubble's outline; nil without a bubble.
    public var pingoShape: UIImage? {
        guard let type = self.type, let graphics = self.graphics else {
            return nil
        }
        return bubbleMaskForType(type, graphics: graphics)
    }

    private func updatePingoCap() {
        guard let cap = self.pingoCap, let imageFrame = self.imageFrame, let type = self.type, let graphics = self.graphics, let shape = bubbleMaskForType(type, graphics: graphics) else {
            self.pingoCapView?.removeFromSuperview()
            self.pingoCapView = nil
            return
        }
        let view: PingoSnowCapView
        if let current = self.pingoCapView {
            view = current
        } else {
            view = PingoSnowCapView()
            self.pingoCapView = view
            // Reading `self.view` makes the bubble's own picture, which has to stay below.
            self.view.addSubview(view)
        }
        view.update(size: imageFrame.insetBy(dx: 1.0, dy: 1.0).size, shape: shape, isDark: cap.isDark, message: cap.message, deletedAt: cap.deletedAt)
    }

""", 1),
    (BACKGROUND + "Sources/ChatMessageBackground.swift", """        self.updateTearMask(size: size, animation: .None)
    }

    public func updateLayout""",
     """        self.updateTearMask(size: size, animation: .None)
        if self.pingoCap != nil {
            self.updatePingoCap()
        }
    }

    public func updateLayout""", 1),
    (BACKGROUND + "Sources/ChatMessageBackground.swift", """        self.updateTearMask(size: size, animation: transition)
    }

    public func setMaskMode""",
     """        self.updateTearMask(size: size, animation: transition)
        if self.pingoCap != nil {
            self.updatePingoCap()
        }
    }

    public func setMaskMode""", 1),
    (BACKGROUND + "Sources/ChatMessageBackground.swift", "import WallpaperBackgroundNode\n",
     "import WallpaperBackgroundNode\nimport PingoGram\n", 1),
    (BUBBLE + "BUILD", """    deps = [
        "//submodules/AsyncDisplayKit",
        "//submodules/Display",
""",
     """    deps = [
        "//submodules/PingoGram",
        "//submodules/AsyncDisplayKit",
        "//submodules/Display",
""", 1),
    (BUBBLE + "Sources/ChatMessageBubbleItemNode.swift", "        // Outside both branches on purpose: the animated one only touches the background when the\n",
     """        pingoUpdateSnow(item: item, contentNodes: strongSelf.contentNodes, background: strongSelf.backgroundNode, backgroundFrame: backgroundFrame, hasBubble: !hideBackground, host: strongSelf.mainContextSourceNode.contentNode.view)

        // Outside both branches on purpose: the animated one only touches the background when the
""", 1),
    # An album's time label speaks for the photos that are still there.
    (BUBBLE + "Sources/ChatMessageBubbleItemNode.swift", "                let dateText = stringForMessageTimestampStatus(context: item.context, message: EngineMessage(message), dateTimeFormat",
     "                let pingoDated = item.content.first(where: { PingoCore.shared?.deletionTime(account: item.context.account.id.int64, peer: $0.0.id.peerId.toInt64(), space: $0.0.id.namespace, id: $0.0.id.id) == nil })?.0 ?? message\n                let dateText = stringForMessageTimestampStatus(context: item.context, message: EngineMessage(pingoDated), dateTimeFormat", 1),
    (BUBBLE + "Sources/ChatMessageBubbleItemNode.swift", "import ChatMessageBackground\n",
     "import ChatMessageBackground\nimport PingoGram\n", 1),
    (ITEMS + "ChatMessageMediaBubbleContentNode/Sources/ChatMessageMediaBubbleContentNode.swift", "    private let interactiveImageNode: ChatMessageInteractiveMediaNode\n", "    public let interactiveImageNode: ChatMessageInteractiveMediaNode\n", 1),
    # Snow follows a sticker's outline; round videos have snow along the top.
    *[(ITEMS + name + "/BUILD", "    deps = [\n", "    deps = [\n        \"//submodules/PingoGram\",\n", 1)
      for name in ("ChatMessageStickerItemNode", "ChatMessageAnimatedStickerItemNode", "ChatMessageInteractiveInstantVideoNode")],
    *[(ITEMS + name + "/Sources/" + name + ".swift", "import StaticGlassBackground\n", "import StaticGlassBackground\nimport PingoGram\n", 1)
      for name in ("ChatMessageStickerItemNode", "ChatMessageAnimatedStickerItemNode", "ChatMessageInteractiveInstantVideoNode")],
    *[(ITEMS + name + "/Sources/" + name + ".swift", "                    dateAndStatusApply(animation)\n                    if case .customChatContents", """                    dateAndStatusApply(animation)
                    let pingoId = item.message.id
""" + ("                    let pingoFrame = animationNodeFrame\n" if frame == "pingoFrame" else "") + """                    PingoSnowCapView.show([PingoSnow(account: item.context.account.id.int64, peer: pingoId.peerId.toInt64(), space: pingoId.namespace, id: pingoId.id, place: .sticker(picture: { [weak strongSelf] in
                        guard let strongSelf else {
                            return nil
                        }
""" + picture + """
                    }), frame: """ + frame + """, isDark: item.presentationData.theme.theme.overallDarkAppearance)].compactMap { $0 }, on: strongSelf.contextSourceNode.contentNode.view, below: strongSelf.dateAndStatusNode.view)
                    if case .customChatContents""", 1)
      for name, frame, picture in (
          ("ChatMessageStickerItemNode", "updatedImageFrame", """                        return PingoSnowCapView.image(strongSelf.imageNode.contents).map { ($0, strongSelf.imageNode.frame, false) }"""),
          ("ChatMessageAnimatedStickerItemNode", "pingoFrame", """                        let isMirrored = incoming && strongSelf.telegramFile?.isPremiumSticker == true
                        if let image = (strongSelf.animationNode as? AnimatedStickerNode)?.currentFrameImage?.cgImage {
                            return (image, pingoFrame, isMirrored)
                        }
                        return PingoSnowCapView.image(strongSelf.imageNode.contents).map { ($0, strongSelf.imageNode.frame, isMirrored) }"""),
      )],
    (ITEMS + "ChatMessageInteractiveInstantVideoNode/Sources/ChatMessageInteractiveInstantVideoNode.swift", "                    dateAndStatusApply(animation)\n                    switch layoutData {\n", """                    dateAndStatusApply(animation)
                    let pingoId = item.message.id
                    let pingoIsBare = statusDisplayType == .free || item.bubbleStyle.isBubbleless
                    PingoSnowCapView.show(pingoIsBare ? [PingoSnow(account: item.context.account.id.int64, peer: pingoId.peerId.toInt64(), space: pingoId.namespace, id: pingoId.id, place: .circle, frame: displayVideoFrame, isDark: item.presentationData.theme.theme.overallDarkAppearance)].compactMap { $0 } : [], on: strongSelf.view)
                    switch layoutData {
""", 1),
    (STATUS + "Sources/ChatMessageDateAndStatusNode.swift", "import AccountContext\n",
     "import AccountContext\nimport PingoGram\n", 1),
    (STATUS + "Sources/ChatMessageDateAndStatusNode.swift", "            var updatedDateText = arguments.dateText\n",
     """            let pingoMelted = arguments.dateText.hasPrefix("\\u{2063}")
            if pingoMelted && arguments.replyCount == 0 {
                repliesImage = PingoSnowCapView.mark(dateColor)
            }
            var updatedDateText = arguments.dateText
""", 1),
    (STATUS + "Sources/ChatMessageDateAndStatusNode.swift", "            } else if arguments.isPinned {\n                reactionInset += 12.0\n",
     "            } else if arguments.isPinned || pingoMelted {\n                reactionInset += 12.0\n", 1),

    # --- Snow in chats, between the wallpaper and the messages
    (CHAT, "import TabBarLayout\n", "import TabBarLayout\nimport PingoGram\n", 1),
    (CHAT, "    private var isInFocus: Bool = false\n    func inFocusUpdated(isInFocus: Bool) {\n        self.isInFocus = isInFocus\n",
     """    private var pingoSnow: PingoChatSnow?
    private var pingoSnowArea: (area: CGRect, height: CGFloat)?
    private var pingoSnowWatch: PingoChatSnow.Watch?

    /// `area` is where the messages are; `height` is how tall it is without a keyboard.
    private func updatePingoSnow(area: CGRect, height: CGFloat, transition: ContainedViewLayoutTransition) {
        self.pingoSnowArea = (area, height)
        if self.pingoSnowWatch == nil {
            self.pingoSnowWatch = PingoChatSnow.Watch { [weak self] in
                if let self, let (area, height) = self.pingoSnowArea {
                    self.updatePingoSnow(area: area, height: height, transition: .immediate)
                }
            }
        }
        guard PingoChatSnow.isOn, self.ownsBackgroundNode, self.containerNode == nil, area.width > 0.0, area.height > 0.0, let parent = self.historyNodeContainer.view.superview else {
            self.pingoSnow?.removeFromSuperview()
            self.pingoSnow = nil
            return
        }
        let snow: PingoChatSnow
        if let current = self.pingoSnow {
            snow = current
            transition.updateFrame(view: snow, frame: area)
        } else {
            guard self.isInFocus else {
                return
            }
            snow = PingoChatSnow(frame: area)
            self.pingoSnow = snow
        }
        if snow.superview !== parent {
            parent.insertSubview(snow, belowSubview: self.historyNodeContainer.view)
        }
        snow.update(size: CGSize(width: area.width, height: height), isDark: self.chatPresentationInterfaceState.theme.overallDarkAppearance)
        snow.setRunning(self.isInFocus)
    }

    private var isInFocus: Bool = false
    func inFocusUpdated(isInFocus: Bool) {
        self.isInFocus = isInFocus
        if let (area, height) = self.pingoSnowArea {
            self.updatePingoSnow(area: area, height: height, transition: .immediate)
        }
""", 1),
    (CHAT, "        transition.updateFrame(node: self.contentDimNode, frame: CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: layout.size.width, height: apparentInputBackgroundFrame.origin.y)))\n",
     """        transition.updateFrame(node: self.contentDimNode, frame: CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: layout.size.width, height: apparentInputBackgroundFrame.origin.y)))
        self.updatePingoSnow(area: CGRect(x: 0.0, y: navigationBarHeight, width: layout.size.width, height: apparentInputBackgroundFrame.origin.y - navigationBarHeight), height: layout.size.height - navigationBarHeight, transition: transition)
""", 1),

    # --- Pingo on the message field. Only the chat's own field has him: stories and live comments use the same panel.
    (CHAT, "        self.textInputPanelNode?.mediaItemViewFactory = { items, existing in\n",
     "        self.textInputPanelNode?.pingoIsWelcome = true\n        self.textInputPanelNode?.mediaItemViewFactory = { items, existing in\n", 1),
    (INPUT + "BUILD", """    deps = [
        "//submodules/TelegramUI/Components/AgentConnectScreen",
""",
     """    deps = [
        "//submodules/PingoGram",
        "//submodules/TelegramUI/Components/AgentConnectScreen",
""", 1),
    (INPUT + "Sources/ChatTextInputPanelNode.swift", "import RichTextEditorCore\n", "import RichTextEditorCore\nimport PingoGram\n", 1),
    (INPUT + "Sources/ChatTextInputPanelNode.swift", "        self.dictationStorage?.userEditedText()\n", "        self.pingoPet?.inputChanged()\n        self.dictationStorage?.userEditedText()\n", 1),
    (INPUT + "Sources/ChatTextInputPanelNode.swift", "    private let accessoryPanelContainer: UIView\n",
     """    private let accessoryPanelContainer: UIView
    public var pingoIsWelcome = false
    private var pingoPet: PingoChatPet?

    private func updatePingo(field: CGRect, isBusy: Bool, transition: ContainedViewLayoutTransition) {
        guard self.pingoIsWelcome else {
            return
        }
        let frame = CGRect(x: field.minX + 8.0, y: field.minY - PingoChatPet.height, width: max(0.0, field.width - 16.0), height: PingoChatPet.height)
        let pet: PingoChatPet
        if let current = self.pingoPet {
            pet = current
            transition.updateFrame(view: pet, frame: frame)
        } else {
            pet = PingoChatPet()
            pet.frame = frame
            self.pingoPet = pet
            self.view.insertSubview(pet, belowSubview: self.glassBackgroundContainer)
        }
        pet.update(width: frame.width, isBusy: isBusy)
    }

    /// He stands outside of this panel, where touches belong to the chat.
    public func pingoHit(_ point: CGPoint) -> UIView? {
        return self.pingoPet.flatMap { $0.hitTest(self.view.convert(point, to: $0), with: nil) }
    }
""", 1),
    (CHAT, "        return nil\n    }\n    \n    @objc func topDimNodeTapGesture(", """        // While an update is out a tap on Pingo opens it. The buttons at the edge come first.
        if let textInputPanelNode = self.textInputPanelNode, self.inputPanelNode === textInputPanelNode, let pingo = textInputPanelNode.pingoHit(self.view.convert(point, to: textInputPanelNode.view)), self.navigateButtons.hitTest(self.view.convert(point, to: self.navigateButtons.view), with: event) == nil {
            return pingo
        }
        
        return nil
    }
    
    @objc func topDimNodeTapGesture(""", 1),
    (INPUT + "Sources/ChatTextInputPanelNode.swift", "        transition.updateFrame(view: self.textInputContainerBackgroundView, frame: textInputContainerBackgroundFrame)\n",
     """        transition.updateFrame(view: self.textInputContainerBackgroundView, frame: textInputContainerBackgroundFrame)
        self.updatePingo(field: textInputContainerBackgroundFrame, isBusy: isRecording || isAgentLayout || !interfaceState.inputQueryResults.isEmpty, transition: transition)
""", 1),

    # The last message ends above Pingo, so he never covers it.
    (CHAT, """        } else {
            contentBottomInset += 11.0
        }
""", """        } else {
            contentBottomInset += 11.0
            if PingoChatPet.isWanted, let textInputPanelNode = self.textInputPanelNode, self.inputPanelNode === textInputPanelNode {
                contentBottomInset += PingoChatPet.height
            }
        }
""", 1),

    # --- Another voice. Calls: the sound changes right after the microphone gave it, before anything is sent.
    (CALL_AUDIO, "#include <cmath>\n", "#include <atomic>\n#include <cmath>\n", 1),
    (CALL_AUDIO, "#define LOGI() RTC_LOG(LS_INFO) << \"AudioDeviceIOS::\"", """typedef void (*PingoVoiceFilter)(int16_t *, size_t, int32_t);
static std::atomic<PingoVoiceFilter> pingoVoiceFilter{nullptr};
extern "C" void pingoSetVoiceFilter(PingoVoiceFilter filter);
extern "C" void pingoSetVoiceFilter(PingoVoiceFilter filter) {
  pingoVoiceFilter.store(filter, std::memory_order_release);
}

#define LOGI() RTC_LOG(LS_INFO) << "AudioDeviceIOS::\"""", 1),
    (CALL_AUDIO, "    fine_audio_buffer_->DeliverRecordedData(record_audio_buffer_, kFixedRecordDelayEstimate);\n", """    if (PingoVoiceFilter filter = pingoVoiceFilter.load(std::memory_order_acquire)) {
      if (record_parameters_.channels() == 1) {
        filter(record_audio_buffer_.data(), record_audio_buffer_.size(), record_parameters_.sample_rate());
      }
    }
    fine_audio_buffer_->DeliverRecordedData(record_audio_buffer_, kFixedRecordDelayEstimate);
""", 1),
    ("submodules/TgVoipWebrtc/PublicHeaders/TgVoipWebrtc/OngoingCallThreadLocalContext.h", "@interface OngoingCallConnectionDescription : NSObject\n", """#ifdef __cplusplus
extern "C"
#endif
/// What changes the microphone's sound in calls, in place. It runs on the audio thread.
void pingoSetVoiceFilter(void (* _Nullable filter)(int16_t * _Nullable samples, size_t count, int32_t rate));

@interface OngoingCallConnectionDescription : NSObject
""", 1),
    ("submodules/TelegramUI/BUILD", "        \"//submodules/TelegramVoip:TelegramVoip\",\n", "        \"//submodules/TelegramVoip:TelegramVoip\",\n        \"//submodules/TgVoipWebrtc:TgVoipWebrtc\",\n", 1),
    (APP, "import TelegramVoip\n", "import TelegramVoip\nimport TgVoipWebrtc\n", 1),
    (APP, "Application Support/PingoGram-settings\")\n", "Application Support/PingoGram-settings\")\n        PingoHeat.start()\n        pingoSetVoiceFilter(PingoVoiceCall.filter)\n        PingoVoiceCall.start()\n", 1),

    # Voice messages. The timer and the level follow the microphone, as the changed voice comes a little later.
    (RECORDER, "import FFMpegBinding\n", "import FFMpegBinding\nimport PingoGram\n", 1),
    (RECORDER, "    private var audioBuffer = Data()\n", "    private var audioBuffer = Data()\n    private var pingoVoice: PingoVoiceRecorder?\n    private var pingoCount = 0\n    private var pingoBase: Double?\n    private var pingoIsOver = false\n", 1),
    (RECORDER, "        if self.audioSessionDisposable == nil {\n            let queue = self.queue\n", "        if self.audioSessionDisposable == nil {\n            self.pingoVoice = PingoVoiceRecorder(rate: 48000.0)\n            self.pingoIsOver = false\n            self.pingoCount = 0\n            self.pingoBase = nil\n            let queue = self.queue\n", 1),
    (RECORDER, "        let state = self.oggWriter.pause()\n", """        if let pingoVoice = self.pingoVoice {
            self.pingoVoice = nil
            // What the microphone still sends after this is not written: it would be the user's own voice.
            self.pingoIsOver = true
            if let audioUnit = self.audioUnit.with({ $0 }) {
                AudioOutputUnitStop(audioUnit)
            }
            if self.pingoCount != 0 {
                self.pingoWrite(pingoVoice.finish())
                // The last milliseconds do not fill a packet.
                if !self.audioBuffer.isEmpty {
                    var rest = self.audioBuffer
                    self.audioBuffer = Data()
                    rest.count = rest.count / 2 * 2
                    let count = rest.count
                    rest.withUnsafeMutableBytes { bytes in
                        let _ = self.oggWriter.writeFrame(bytes.baseAddress?.assumingMemoryBound(to: UInt8.self), frameByteCount: UInt(count))
                    }
                }
            }
        }
        let state = self.oggWriter.pause()
""", 1),
    (RECORDER, "        if !self.processSamples {\n            return\n        }\n", "        if !self.processSamples || self.pingoIsOver {\n            return\n        }\n", 1),
    # A recording that was thrown away needs no other voice.
    (RECORDER, "        removeAudioUnitHolder(self.id)\n        \n        self.stop()\n", "        removeAudioUnitHolder(self.id)\n        \n        if self.pingoVoice != nil {\n            self.pingoVoice = nil\n            self.pingoIsOver = true\n        }\n        self.stop()\n", 1),
    # Without data nothing happened at all: the recording stayed on the screen and its button did nothing.
    (RECORDING, "                        next: { [weak self] data in\n                            if let strongSelf = self, let data = data {\n                                if data.duration < 0.5 {\n", "                        next: { [weak self] data in\n                            if data == nil {\n                                self?.pingoRecordingFailed()\n                            }\n                            if let strongSelf = self, let data = data {\n                                if data.duration < 0.5 {\n", 1),
    (RECORDING, "startStrict(next: { [weak self] data in\n                    if let strongSelf = self, let data = data {\n                        if data.duration < 0.5 {\n", "startStrict(next: { [weak self] data in\n                    if data == nil {\n                        self?.pingoRecordingFailed()\n                    }\n                    if let strongSelf = self, let data = data {\n                        if data.duration < 0.5 {\n", 1),
    (RECORDING, "    func dismissMediaRecorder(_ action: ChatFinishMediaRecordingAction) {\n", """    private func pingoRecordingFailed() {
        self.recorderFeedback?.error()
        self.recorderFeedback = nil
        self.audioRecorder.set(.single(nil))
        self.recorderDataDisposable.set(nil)
        self.updateChatPresentationInterfaceState(animated: true, interactive: true, {
            $0.updatedInputTextPanelState { panelState in
                return panelState.withUpdatedMediaRecordingState(nil)
            }
        })
        self.present(textAlertController(context: self.context, updatedPresentationData: self.updatedPresentationData, title: "Голосовое не записалось", text: "Запишите его ещё раз. Если не поможет, закройте приложение и откройте снова.", actions: [TextAlertAction(type: .defaultAction, title: self.presentationData.strings.Common_OK, action: {})]), in: .window(.root))
    }
    
    func dismissMediaRecorder(_ action: ChatFinishMediaRecordingAction) {
""", 1),
    (RECORDER, "        let millisecondsPerPacket = 60\n", """        if let pingoVoice = self.pingoVoice, let data = buffer.mData {
            let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Int16.self), count: Int(buffer.mDataByteSize) / 2)
            self.pingoCount += samples.count
            let base = self.pingoBase ?? self.oggWriter.encodedDuration()
            self.pingoBase = base
            // As often as without a voice, once every 60 ms.
            if self.pingoCount / 2880 != (self.pingoCount - samples.count) / 2880 {
                self.micLevel.set(Float(samples.reduce(0) { max($0, abs(Int32($1))) }) / 4000.0)
                self.recordingState.set(.recording(duration: base + Double(self.pingoCount) / 48000.0, durationMediaTimestamp: CACurrentMediaTime()))
            }
            self.pingoWrite(pingoVoice.feed(samples))
            return
        }
        self.encode(buffer)
    }
    
    private func pingoWrite(_ samples: [Int16]) {
        var samples = samples
        samples.withUnsafeMutableBytes { bytes in
            self.encode(AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
        }
    }
    
    private func encode(_ buffer: AudioBuffer) {
        let millisecondsPerPacket = 60
""", 1),
    (RECORDER, "                if self.recordingStateUpdateTimestamp == nil || self.recordingStateUpdateTimestamp! < timestamp + 0.1 {\n", "                if self.pingoVoice == nil && (self.recordingStateUpdateTimestamp == nil || self.recordingStateUpdateTimestamp! < timestamp + 0.1) {\n", 1),
    (RECORDER, "                self.micLevel.set(level)\n", "                if self.pingoVoice == nil {\n                    self.micLevel.set(level)\n                }\n", 1),

    # Round videos: the voice changes when the recording is over, so the camera has the phone for itself.
    (ROUND + "BUILD", "        \"//submodules/AppBundle\",\n", "        \"//submodules/AppBundle\",\n        \"//submodules/PingoGram\",\n", 1),
    (ROUND + "Sources/VideoMessageCameraScreen.swift", "import Camera\n", "import Camera\nimport PingoGram\n", 1),
    (ROUND + "Sources/VideoMessageCameraScreen.swift", """                        self.completion.invoke(
                            .video(VideoMessageCameraScreen.CaptureResult.Video(
                                videoPath: mainResult.path,
                                dimensions: PixelDimensions(mainResult.dimensions),
                                duration: duration,
                                thumbnail: mainResult.thumbnail
                            ))
                        )
                        controller.updateCameraState({ $0.updatedRecording(.none) }, transition: .spring(duration: 0.4))
""", """                        PingoVoiceVideo.change(path: mainResult.path) { [weak self, weak controller] path in
                            guard let self, let controller else {
                                return
                            }
                            if let path {
                                self.completion.invoke(
                                    .video(VideoMessageCameraScreen.CaptureResult.Video(
                                        videoPath: path,
                                        dimensions: PixelDimensions(mainResult.dimensions),
                                        duration: duration,
                                        thumbnail: mainResult.thumbnail
                                    ))
                                )
                                controller.updateCameraState({ $0.updatedRecording(.none) }, transition: .spring(duration: 0.4))
                            } else {
                                controller.updateCameraState({ $0.updatedRecording(.none) }, transition: .spring(duration: 0.4))
                                controller.node.restoreRecordedSegments()
                            }
                        }
""", 1),

    # The voice button of an ordinary call, beside the one that adds people.
    (CALL_SCREEN + "BUILD", "        \"//submodules/AppBundle\",\n", "        \"//submodules/AppBundle\",\n        \"//submodules/PingoGram\",\n", 1),
    (CALL_SCREEN + "Sources/Components/ConferenceButtonView.swift", "    var pressAction: (() -> Void)?\n", "    var pressAction: (() -> Void)?\n    /// Instead of the picture for adding people.\n    var pingoIcon: UIImage?\n", 1),
    (CALL_SCREEN + "Sources/Components/ConferenceButtonView.swift", "            self.iconView.image = UIImage(bundleImageName: \"Call/CallNavigationAddPerson\")?", "            self.iconView.image = (self.pingoIcon ?? UIImage(bundleImageName: \"Call/CallNavigationAddPerson\"))?", 1),
    (CALL_SCREEN + "Sources/PrivateCallScreen.swift", "import SwiftSignalKit\n", "import SwiftSignalKit\nimport PingoGram\n", 1),
    (CALL_SCREEN + "Sources/PrivateCallScreen.swift", "    private var conferenceButtonView: ConferenceButtonView?\n", "    private var conferenceButtonView: ConferenceButtonView?\n    private var pingoVoiceButton: ConferenceButtonView?\n", 1),
    (CALL_SCREEN + "Sources/PrivateCallScreen.swift", "        if isConferencePossible {\n            let conferenceButtonView: ConferenceButtonView\n", """        if case .active = params.state.lifecycleState {
            let voiceButton: ConferenceButtonView
            var voiceButtonTransition = transition
            if let current = self.pingoVoiceButton {
                voiceButton = current
            } else {
                voiceButtonTransition = voiceButtonTransition.withAnimation(.none)
                voiceButton = ConferenceButtonView()
                voiceButton.pingoIcon = UIImage(systemName: "waveform", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.0, weight: .medium))
                voiceButton.alpha = 0.0
                voiceButton.menu = PingoVoice.menu()
                voiceButton.showsMenuAsPrimaryAction = true
                voiceButton.isAccessibilityElement = true
                voiceButton.accessibilityLabel = "Голос"
                self.pingoVoiceButton = voiceButton
                self.addSubview(voiceButton)
            }
            let voiceButtonSize = CGSize(width: conferenceButtonDiameter, height: conferenceButtonDiameter)
            voiceButton.update(size: voiceButtonSize, transition: voiceButtonTransition)
            // On a Mac the back button can be in this row too.
            let isRowTaken = windowControlsInset > 0.0
            var voiceButtonX = params.size.width - params.insets.right - 10.0 - voiceButtonSize.width
            if isConferencePossible && !isRowTaken {
                voiceButtonX -= conferenceButtonDiameter + 12.0
            }
            let voiceButtonY = currentAreControlsHidden ? -voiceButtonSize.height - 3.0 : params.insets.top + (isRowTaken ? 91.0 : 3.0)
            voiceButtonTransition.setFrame(view: voiceButton, frame: CGRect(origin: CGPoint(x: voiceButtonX, y: voiceButtonY), size: voiceButtonSize))
            genericAlphaTransition.setAlpha(view: voiceButton, alpha: (currentAreControlsHidden || self.isAnimatedOutToGroupCall) ? 0.0 : 1.0)
        } else if let voiceButton = self.pingoVoiceButton {
            self.pingoVoiceButton = nil
            voiceButton.removeFromSuperview()
        }
        
        if isConferencePossible {
            let conferenceButtonView: ConferenceButtonView
""", 1),

    # The three dots of a voice chat.
    ("submodules/TelegramCallsUI/BUILD", "        \"//submodules/AppBundle:AppBundle\",\n", "        \"//submodules/AppBundle:AppBundle\",\n        \"//submodules/PingoGram\",\n", 1),
    (CALL_MENU, "import AVFoundation\n", "import AVFoundation\nimport PingoGram\n", 1),
    (CALL_MENU, "        if !isScheduled && canSpeak {\n", """        if !isScheduled && canSpeak {
            items.append(.action(ContextMenuActionItem(text: "Голос", textLayout: .secondLineWithValue(PingoVoice.current?.title ?? "Мой голос"), icon: { theme in
                return generateTintedImage(image: UIImage(systemName: "waveform", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19.0)), color: theme.actionSheet.primaryTextColor)
            }, action: { [weak self] c, _ in
                guard let self else {
                    return
                }
                c?.pushItems(items: .single(ContextController.Items(content: .list(self.contextMenuVoiceItems()))))
            })))
""", 1),
    (CALL_MENU, "    private func contextMenuAudioItems() -> [ContextMenuItem] {\n", """    private func contextMenuVoiceItems() -> [ContextMenuItem] {
        guard let environment = self.environment else {
            return []
        }
        var items: [ContextMenuItem] = []
        items.append(.action(ContextMenuActionItem(text: environment.strings.Common_Back, icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Back"), color: theme.actionSheet.primaryTextColor)
        }, iconPosition: .left, action: { (c, _) in
            c?.popItems()
        })))
        items.append(.separator)
        let current = PingoVoice.current
        let voices: [PingoVoice?] = [nil] + PingoVoice.allCases
        for voice in voices {
            items.append(.action(ContextMenuActionItem(text: voice?.title ?? "Мой голос", icon: { theme in
                if voice == current {
                    return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Check"), color: theme.actionSheet.primaryTextColor)
                } else {
                    return UIImage()
                }
            }, action: { _, f in
                f(.default)
                PingoVoice.choose(voice)
            })))
        }
        return items
    }

    private func contextMenuAudioItems() -> [ContextMenuItem] {
""", 1),

    # --- The user's own deleted messages stay visible too
    (CORE + "TelegramEngine/Messages/DeleteMessagesInteractively.swift", "    _internal_deleteMessages(transaction: transaction, mediaBox: postbox.mediaBox, ids: messageIds.map(\\.messageId))\n    \n    stateManager?.notifyDeletedMessages(messageIds: messageIds.map(\\.messageId))\n",
     """    // Not when this removes a message whose sending was cancelled: nobody was meant to see it.
    let pingoKept = removeIfPossiblyDelivered ? pingoKeepOwn(messageIds.map(\\.messageId), transaction: transaction, mediaBox: postbox.mediaBox) : []
    let pingoGone = messageIds.map(\\.messageId).filter { !pingoKept.contains($0) }
    _internal_deleteMessages(transaction: transaction, mediaBox: postbox.mediaBox, ids: pingoGone)
    
    stateManager?.notifyDeletedMessages(messageIds: pingoGone)
""", 1),
    ("submodules/TelegramUI/Sources/ChatControllerAdminBanUsers.swift", "import AlertCheckComponent\n", "import AlertCheckComponent\nimport PingoGram\n", 1),
    ("submodules/TelegramUI/Sources/ChatControllerAdminBanUsers.swift", """            if value == .commit {
                let _ = self.context.engine.messages.deleteMessagesInteractively(messageIds: Array(messageIds), type: type).startStandalone()
""", """            if value == .commit {
                let _ = (self.context.engine.messages.deleteMessagesInteractively(messageIds: Array(messageIds), type: type)
                |> deliverOnMainQueue).startStandalone(completed: { [weak self] in
                    guard let self else {
                        return
                    }
                    // Hidden while the deletion could be undone. The ones that stay, marked as deleted, come back.
                    let account = self.context.account.id.int64
                    self.chatDisplayNode.historyNode.ignoreMessageIds = self.chatDisplayNode.historyNode.ignoreMessageIds.filter { id in
                        return PingoCore.shared?.deletionTime(account: account, peer: id.peerId.toInt64(), space: id.namespace, id: id.id) == nil
                    }
                })
""", 1),
    # --- An answer to a deleted message quotes it
    (CORE + "PendingMessages/EnqueueMessage.swift", "    outer: for (transformedMedia, message) in messages {\n", "    outer: for (transformedMedia, message) in pingoQuoteDeleted(messages, peerId: peerId, account: account, transaction: transaction) {\n", 1),
    # --- Videos and files that did not open or did not send
    # The data folder has a space in its path: as a web address that is not valid, and never was a file.
    ("submodules/TelegramUniversalVideoContent/Sources/PlatformVideoContent.swift", "AVPlayerItem(url: URL(string: postbox.mediaBox.completedResourcePath(file.media.resource, pathExtension: \"mov\") ?? \"\")!)", "AVPlayerItem(url: URL(fileURLWithPath: postbox.mediaBox.completedResourcePath(file.media.resource, pathExtension: \"mov\") ?? \"\"))", 1),
    # iOS answers false for a file that needs no permission, such as one it copied into the app. Whether the file can be
    # read shows when it is read.
    (ICLOUD, "        guard url.startAccessingSecurityScopedResource() else {\n            return nil\n        }\n        \n        guard let urlData",
     "        let pingoHasScope = url.startAccessingSecurityScopedResource()\n        defer {\n            if pingoHasScope {\n                url.stopAccessingSecurityScopedResource()\n            }\n        }\n        \n        guard let urlData", 1),
    # The observer listened to a wrapper instead of the query, so a file still in iCloud was waited for without end.
    (ICLOUD, "NSNotification.Name.NSMetadataQueryDidFinishGathering, object: query, queue", "NSNotification.Name.NSMetadataQueryDidFinishGathering, object: query.query, queue", 1),
    (ICLOUD, "                guard let metadataItem = query.query.results.first as? NSMetadataItem else {\n                    query.query.enableUpdates()\n                    return\n", "                guard let metadataItem = query.query.results.first as? NSMetadataItem else {\n                    query.query.stop()\n                    subscriber.putNext(descriptionWithUrl(url))\n                    subscriber.putCompletion()\n                    return\n", 1),
    (ICLOUD, "        )\n        \n        url.stopAccessingSecurityScopedResource()\n        \n        return result\n", "        )\n        \n        return result\n", 1),
    (ICLOUD, "        guard url.startAccessingSecurityScopedResource() else {\n            subscriber.putCompletion()\n            return EmptyDisposable\n        }\n", "        let pingoHasScope = url.startAccessingSecurityScopedResource()\n", 1),
    (ICLOUD, "ICloudFileResourceCopyItem(url: url)", "ICloudFileResourceCopyItem(url: url, pingoHasScope: pingoHasScope)", 1),
    (ICLOUD, "    private let url: URL\n    \n    init(url: URL) {\n        self.url = url\n", "    private let url: URL\n    private let pingoHasScope: Bool\n    \n    init(url: URL, pingoHasScope: Bool) {\n        self.url = url\n        self.pingoHasScope = pingoHasScope\n", 1),
    (ICLOUD, "    deinit {\n        self.url.stopAccessingSecurityScopedResource()\n", "    deinit {\n        if self.pingoHasScope {\n            self.url.stopAccessingSecurityScopedResource()\n        }\n", 1),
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
