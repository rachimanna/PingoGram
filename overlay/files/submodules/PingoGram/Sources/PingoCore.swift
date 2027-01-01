import Foundation
import PingoCoreC

/// The PingoGram features. The rules live in Rust (`core/`); this is a thin, thread-safe door to them.
public final class PingoCore: @unchecked Sendable {
    public enum Feature: UInt32, CaseIterable, Sendable {
        case keepDeleted = 0
        case wordFilter = 1
        case chatLock = 2
        case chatSnow = 3
        case sessionCopies = 4
        case keepOneshot = 5
        case keepStories = 6
        case ignoreProtected = 7
        case chatPet = 8
        case verification = 9
        case voice = 10
        case ghostOnline = 11
        case ghostRead = 12
        case ghostTyping = 13
        case ghostStories = 14
        case ghostScreenshots = 15
        case petSnow = 16

        /// What ghost mode hides from others.
        public static let ghost: [Feature] = [.ghostOnline, .ghostRead, .ghostTyping, .ghostStories, .ghostScreenshots]
    }

    public enum Tab: UInt32, CaseIterable, Sendable {
        case contacts = 0
        case calls = 1
    }

    /// Why a deleted message must disappear for real.
    public struct DeletionFacts: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let secretChat = DeletionFacts(rawValue: 1)
        public static let disappearing = DeletionFacts(rawValue: 2)
        public static let autoDelete = DeletionFacts(rawValue: 8)
    }

    /// What one piece of media is at the moment it opens.
    public struct OneshotFacts: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let secretChat = OneshotFacts(rawValue: 1)
        public static let oneTime = OneshotFacts(rawValue: 2)
        public static let selfDestructTimer = OneshotFacts(rawValue: 4)
        public static let sentByMe = OneshotFacts(rawValue: 8)
    }

    /// What the author set on one story.
    public struct StoryFacts: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let forbidsCopy = StoryFacts(rawValue: 1)
        public static let forbidsForward = StoryFacts(rawValue: 2)
        public static let closeFriends = StoryFacts(rawValue: 4)
    }

    /// Why a chat or channel asks to restrict saving content.
    public struct ProtectedFacts: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let noForwards = ProtectedFacts(rawValue: 1)
        public static let secretChat = ProtectedFacts(rawValue: 2)
    }

    /// Set once at launch, before anything reads it.
    public private(set) nonisolated(unsafe) static var shared: PingoCore?

    private let handle: OpaquePointer
    private let saveQueue = DispatchQueue(label: "app.pingogram.save", qos: .utility)
    private let saveLock = NSLock()
    private var isSaveDue = false
    /// What the Keychain has now; used on the save queue only.
    private var savedCopy: Data?
    /// Saves that went wrong one after another; used on the save queue only.
    private var failures = 0

    /// The previous settings file was damaged and set aside; the app started with defaults.
    public let recoveredFromDamage: Bool

    public init?(path: String) {
        var status: Int32 = 0
        guard let handle = pingo_open(path, &status) else {
            return nil
        }
        self.handle = handle
        self.recoveredFromDamage = status == 2
        // The app was removed and installed again, or its file broke: the last copy still knows the settings.
        if status != 0, let copy = PingoVault.settings() {
            _ = copy.withUnsafeBytes { pingo_settings_import(handle, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
            self.save()
        }
        // Nothing changed yet, so nothing is written, unless the Keychain has another copy or none.
        self.saveQueue.asyncAfter(deadline: .now() + 3) {
            self.savedCopy = self.savedCopy ?? PingoVault.settings()
            _ = self.saveCopy()
        }
    }

    deinit {
        pingo_close(self.handle)
    }

    @discardableResult
    public static func start(directory: String) -> PingoCore? {
        if let shared = self.shared {
            return shared
        }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        self.shared = PingoCore(path: directory + "/pingo.state")
        return self.shared
    }

    /// Many changes in a row, like a whole chat being deleted, become one write.
    private func save() {
        self.saveLock.lock()
        let isFirst = !self.isSaveDue
        self.isSaveDue = true
        self.saveLock.unlock()
        if isFirst {
            self.saveQueue.asyncAfter(deadline: .now() + 0.5) { self.saveIfDue() }
        }
    }

    private func saveIfDue() {
        self.saveLock.lock()
        let isDue = self.isSaveDue
        self.isSaveDue = false
        self.saveLock.unlock()
        guard isDue else {
            return
        }
        let isSaved = pingo_save(self.handle), isCopied = self.saveCopy()
        if isSaved && isCopied {
            self.failures = 0
            return
        }
        NSLog("PingoGram: could not save settings, file \(isSaved), copy \(isCopied)")
        // A full disk or a locked phone: again a little later, ten minutes in all. Then the next change tries.
        self.failures += 1
        guard self.failures <= 8 else {
            return
        }
        self.saveLock.lock()
        let isAlone = !self.isSaveDue
        self.isSaveDue = true
        self.saveLock.unlock()
        if isAlone {
            self.saveQueue.asyncAfter(deadline: .now() + pow(2, Double(self.failures))) { self.saveIfDue() }
        }
    }

    /// Marks of deleted messages are not in it, so most saves change nothing here.
    private func saveCopy() -> Bool {
        var copy = [UInt8](repeating: 0, count: pingo_settings_export(self.handle, nil, 0) + 256)
        let size = copy.withUnsafeMutableBufferPointer { pingo_settings_export(self.handle, $0.baseAddress, $0.count) }
        guard size > 0, size <= copy.count else {
            return false
        }
        let data = Data(copy[..<size])
        if data != self.savedCopy {
            guard PingoVault.save(settings: data) else {
                return false
            }
            self.savedCopy = data
        }
        return true
    }

    /// Writes what is not written yet, for the moment the app leaves the screen. The system waits for it, the screen does
    /// not.
    public func flush() {
        self.saveLock.lock()
        let isDue = self.isSaveDue
        self.saveLock.unlock()
        if isDue {
            #if os(iOS)
            ProcessInfo.processInfo.performExpiringActivity(withReason: "PingoGram settings") { isExpired in
                if !isExpired {
                    self.saveQueue.sync { self.saveIfDue() }
                }
            }
            #else
            self.saveQueue.sync { self.saveIfDue() }
            #endif
        }
    }

    // MARK: Switches

    public func isOn(_ feature: Feature) -> Bool {
        return pingo_switch_get(self.handle, feature.rawValue)
    }

    public func set(_ feature: Feature, on: Bool) {
        pingo_switch_set(self.handle, feature.rawValue, on)
        self.save()
    }

    /// The badge behind the camera cutout, a `PingoBadge`.
    public var badge: UInt32 {
        get { return pingo_badge_get(self.handle) }
        set {
            pingo_badge_set(self.handle, newValue)
            self.save()
        }
    }

    /// The level the user's own profile shows on this phone, up to four digits; 0 is the real one.
    public var level: Int {
        get { return Int(pingo_level_get(self.handle)) }
        set {
            pingo_level_set(self.handle, UInt32(clamping: newValue))
            self.save()
        }
    }

    /// Whose verification mark the user's own profile shows, a `PingoSeal`.
    var seal: UInt32 {
        get { return pingo_seal_get(self.handle) }
        set {
            pingo_seal_set(self.handle, newValue)
            self.save()
        }
    }

    /// The chosen `PingoVoice`, even while it is off.
    var voice: UInt32 {
        get { return pingo_voice_get(self.handle) }
        set {
            pingo_voice_set(self.handle, newValue)
            self.save()
        }
    }

    /// Half semitones the voice is moved by, -12 to 12.
    var voicePitch: Int {
        get { return Int(pingo_voice_pitch_get(self.handle)) }
        set {
            pingo_voice_pitch_set(self.handle, Int32(clamping: newValue))
            self.save()
        }
    }

    var voiceHigher: Float {
        return Float(self.voicePitch) / 2
    }

    // MARK: Word filter

    public var filterRules: [String] {
        return (0 ..< pingo_filter_count(self.handle)).compactMap { index in
            readText { pingo_filter_get(self.handle, index, $0, $1) }
        }
    }

    public func addFilterRule(_ rule: String) -> Bool {
        return self.changed(withBytes(rule) { pingo_filter_add(self.handle, $0, $1) })
    }

    public func removeFilterRule(at index: Int) -> Bool {
        return self.changed(index >= 0 && pingo_filter_remove(self.handle, index))
    }

    public func hidesMessage(_ text: String) -> Bool {
        return withBytes(text) { pingo_filter_hides(self.handle, $0, $1) }
    }

    // MARK: Quick replies

    public var replies: [String] {
        return (0 ..< pingo_reply_count(self.handle)).compactMap { index in
            readText { pingo_reply_get(self.handle, index, $0, $1) }
        }
    }

    public func addReply(_ text: String) -> Bool {
        return self.changed(withBytes(text) { pingo_reply_add(self.handle, $0, $1) })
    }

    public func editReply(at index: Int, _ text: String) -> Bool {
        return self.changed(index >= 0 && withBytes(text) { pingo_reply_edit(self.handle, index, $0, $1) })
    }

    public func removeReply(at index: Int) -> Bool {
        return self.changed(index >= 0 && pingo_reply_remove(self.handle, index))
    }

    public func moveReply(from: Int, to: Int) -> Bool {
        return self.changed(from >= 0 && to >= 0 && pingo_reply_move(self.handle, from, to))
    }

    // MARK: Accounts

    /// About when the account with this number was made.
    public static func accountMade(_ id: Int64) -> (year: Int, month: Int)? {
        let made = Int(pingo_account_made(id))
        return made > 0 ? (made / 100, made % 100) : nil
    }

    // MARK: Deleted messages

    public func shouldKeepDeleted(_ facts: DeletionFacts) -> Bool {
        return pingo_deleted_should_keep(self.handle, facts.rawValue)
    }

    /// `account` is the number Telegram keeps the account under on this phone.
    /// Returns an older message of the same account that no longer fits and has to be deleted for real.
    public func markDeleted(account: Int64, peer: Int64, space: Int32, id: Int32, at time: Int32) -> (peer: Int64, space: Int32, id: Int32)? {
        var old = PingoKey()
        let full = pingo_deleted_mark(self.handle, account, peer, space, id, time, &old)
        self.save()
        return full ? (old.peer, old.space, old.id) : nil
    }

    public func deletionTime(account: Int64, peer: Int64, space: Int32, id: Int32) -> Int32? {
        let time = pingo_deleted_time(self.handle, account, peer, space, id)
        return time == 0 ? nil : time
    }

    public func forgetDeleted(account: Int64, peer: Int64, space: Int32, id: Int32) {
        _ = self.changed(pingo_deleted_forget(self.handle, account, peer, space, id))
    }

    /// The deleted messages of one chat.
    public func deleted(account: Int64, peer: Int64) -> [(space: Int32, id: Int32)] {
        var keys = [PingoKey](repeating: PingoKey(), count: pingo_deleted_list(self.handle, account, peer, nil, 0))
        let count = min(keys.count, keys.withUnsafeMutableBufferPointer { pingo_deleted_list(self.handle, account, peer, $0.baseAddress, $0.count) })
        return keys[..<count].map { ($0.space, $0.id) }
    }

    // MARK: One-time media, stories, protected content

    public func shouldKeepOneshot(_ facts: OneshotFacts) -> Bool {
        return pingo_oneshot_should_keep(self.handle, facts.rawValue)
    }

    public func allowStoryCapture(_ facts: StoryFacts) -> Bool {
        return pingo_stories_allow_capture(self.handle, facts.rawValue)
    }

    public func allowProtected(_ facts: ProtectedFacts) -> Bool {
        return pingo_protected_allow(self.handle, facts.rawValue)
    }

    // MARK: Chats behind Face ID

    public func setLocked(_ locked: Bool, peer: Int64) {
        pingo_lock_set(self.handle, peer, locked)
        self.save()
    }

    public func isInLockList(peer: Int64) -> Bool {
        return pingo_lock_contains(self.handle, peer)
    }

    public func isLocked(peer: Int64) -> Bool {
        return pingo_lock_is_locked(self.handle, peer)
    }

    /// Only after Face ID agreed.
    public func unlockChats() {
        pingo_lock_unlock(self.handle)
    }

    public func relockChats() {
        pingo_lock_relock(self.handle)
    }

    // MARK: Tabs

    public func isHidden(_ tab: Tab) -> Bool {
        return pingo_tab_hidden(self.handle, tab.rawValue)
    }

    public func setHidden(_ hidden: Bool, _ tab: Tab) {
        pingo_tab_set_hidden(self.handle, tab.rawValue, hidden)
        self.save()
    }

    private func changed(_ result: Bool) -> Bool {
        if result {
            self.save()
        }
        return result
    }
}

/// The invisible mark in "О себе" by which PingoGram users see each other's badge.
public enum PingoMark {
    public static func isIn(_ about: String?) -> Bool {
        return about.map { withBytes($0) { pingo_mark_has($0, $1) } } ?? false
    }

    /// What the person wrote, for showing and editing.
    public static func visible(_ about: String?) -> String? {
        guard let about, self.isIn(about) else {
            return about
        }
        var text = about
        return text.withUTF8 { bytes in readText { pingo_mark_strip(bytes.baseAddress, bytes.count, $0, $1) } } ?? ""
    }

    /// The text to save; unchanged when it has the mark or no room for it.
    public static func adding(to about: String, limit: Int) -> String {
        // An empty Swift string has no address, and Rust takes that for a mistake.
        var text = about
        return text.withUTF8 { bytes in
            var none: UInt8 = 0
            return withUnsafePointer(to: &none) { empty in
                readText { pingo_mark_add(bytes.baseAddress ?? empty, bytes.count, max(0, limit), $0, $1) }
            }
        } ?? about
    }
}

private func withBytes(_ text: String, _ body: (UnsafePointer<UInt8>?, Int) -> Bool) -> Bool {
    var text = text
    return text.withUTF8 { body($0.baseAddress, $0.count) }
}

/// Reads a text whose size is only known after asking. Another thread may change it in between, hence the loop.
private func readText(_ body: (UnsafeMutablePointer<UInt8>?, Int) -> Int) -> String? {
    var size = 128
    for _ in 0 ..< 4 {
        var buffer = [UInt8](repeating: 0, count: size)
        let needed = buffer.withUnsafeMutableBufferPointer { body($0.baseAddress, $0.count) }
        if needed == 0 {
            return nil
        }
        if needed <= size {
            return String(decoding: buffer[..<needed], as: UTF8.self)
        }
        size = needed
    }
    return nil
}
