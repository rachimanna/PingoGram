import Foundation
import Postbox

/// How PingoGram decides about one-time media, stories and protected chats. The app fills this in at launch, for the
/// same reason as `PingoDeletedMessages`.
public struct PingoRestrictions {
    public let keepsOneshot: (_ isSecretChat: Bool, _ isViewOnce: Bool, _ hasTimer: Bool, _ isMine: Bool) -> Bool
    public let allowsStory: (_ isForwardingDisabled: Bool, _ isCloseFriends: Bool) -> Bool
    public let allowsProtected: (_ isSecretChat: Bool) -> Bool

    public init(
        keepsOneshot: @escaping (Bool, Bool, Bool, Bool) -> Bool,
        allowsStory: @escaping (Bool, Bool) -> Bool,
        allowsProtected: @escaping (Bool) -> Bool
    ) {
        self.keepsOneshot = keepsOneshot
        self.allowsStory = allowsStory
        self.allowsProtected = allowsProtected
    }

    public private(set) nonisolated(unsafe) static var current: PingoRestrictions?

    public static func install(_ restrictions: PingoRestrictions) {
        self.current = restrictions
        PingoStoreHook.matters = { message in
            return message.media.contains(where: { $0 is TelegramMediaExpiredContent })
        }
        PingoStoreHook.merge = { stored, new, mediaBox in
            return pingoKeepOneshot(stored: stored, new: new, mediaBox: mediaBox)
        }
    }

    static func allowsProtected(_ peerId: PeerId) -> Bool {
        return self.current?.allowsProtected(peerId.namespace == Namespaces.Peer.SecretChat) == true
    }
}

/// `new` says that the media of `stored` has burned. Keeps the media and drops its timer: from then on it is an
/// ordinary photo, video or voice message. The sender still sees it as opened.
private func pingoKeepOneshot(stored: Message, new: StoreMessage, mediaBox: MediaBox) -> StoreMessage {
    guard stored.id.namespace == Namespaces.Message.Cloud, stored.flags.contains(.Incoming), stored.media.contains(where: { $0 is TelegramMediaImage || $0 is TelegramMediaFile }) else {
        return new
    }
    if let timer = stored.attributes.first(where: { $0 is AutoclearTimeoutMessageAttribute }) as? AutoclearTimeoutMessageAttribute {
        let isViewOnce = timer.timeout == viewOnceTimeout
        guard PingoRestrictions.current?.keepsOneshot(stored.id.peerId.namespace == Namespaces.Peer.SecretChat, isViewOnce, !isViewOnce, false) == true else {
            return new
        }
        // Opened on another device before it was downloaded here: the server will not give the file any more.
        let isOpenedHere = timer.countdownBeginTime != nil && timer.countdownBeginTime != 0
        guard isOpenedHere || pingoIsDownloaded(stored.media, mediaBox: mediaBox) else {
            return new
        }
    }
    // Without a timer it was kept before, and a history page or an edit brings the burned version again.
    PingoKeptMedia.keep(stored, mediaBox: mediaBox, waits: true)
    let attributes = new.attributes.filter { !($0 is AutoclearTimeoutMessageAttribute) }
    // One-time media is stored outside "photos and videos", and the viewer shows a black screen for what is not there.
    let entities = attributes.first(where: { $0 is TextEntitiesMessageAttribute }) as? TextEntitiesMessageAttribute
    let tags = tagsForStoreMessage(incoming: true, attributes: attributes, media: stored.media, textEntities: entities?.entities, isPinned: stored.tags.contains(.pinned)).0
    return StoreMessage(id: new.id, customStableId: new.customStableId, globallyUniqueId: new.globallyUniqueId, groupingKey: new.groupingKey, threadId: new.threadId, timestamp: new.timestamp, flags: new.flags, tags: stored.tags.union(tags), globalTags: stored.globalTags, localTags: new.localTags, forwardInfo: new.forwardInfo, authorId: new.authorId, text: new.text, attributes: attributes, media: stored.media)
}

private func pingoIsDownloaded(_ media: [Media], mediaBox: MediaBox) -> Bool {
    return media.contains(where: { media in
        if let image = media as? TelegramMediaImage, let largest = largestImageRepresentation(image.representations) {
            return mediaBox.completedResourcePath(id: largest.resource.id) != nil
        } else if let file = media as? TelegramMediaFile {
            return mediaBox.completedResourcePath(id: file.resource.id) != nil
        } else {
            return false
        }
    })
}

public extension EngineStoryItem {
    /// Whether screenshots and saving stay forbidden.
    var pingoIsCaptureProtected: Bool {
        return self.isForwardingDisabled && PingoRestrictions.current?.allowsStory(true, self.isCloseFriends) != true
    }
}

public extension CachedUserData {
    /// The same for a private chat in which one side forbade copying.
    var pingoIsCopyProtected: Bool {
        return (self.flags.contains(.copyProtectionEnabled) || self.flags.contains(.myCopyProtectionEnabled)) && PingoRestrictions.current?.allowsProtected(false) != true
    }
}
