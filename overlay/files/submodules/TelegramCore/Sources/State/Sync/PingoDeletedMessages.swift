import Foundation
import Postbox

/// How PingoGram decides about a deleted message. The app fills this in at launch: this framework does not
/// link PingoGram itself, which would give it a second copy of the settings.
public struct PingoDeletedMessages {
    /// Whether to keep a message with these properties.
    public let shouldKeep: (_ isSecretChat: Bool, _ isDisappearing: Bool, _ isAutoDelete: Bool) -> Bool
    /// Writes down that it was deleted. Returns an older message that has to go to make room.
    public let mark: (_ account: Int64, _ peer: Int64, _ namespace: Int32, _ id: Int32, _ time: Int32) -> (peer: Int64, namespace: Int32, id: Int32)?

    /// Whether it was written down before.
    public let isMarked: (_ account: Int64, _ peer: Int64, _ namespace: Int32, _ id: Int32) -> Bool

    /// Every message written down for one chat, and how to cross one out.
    public let marked: (_ account: Int64, _ peer: Int64) -> [(namespace: Int32, id: Int32)]
    public let forget: (_ account: Int64, _ peer: Int64, _ namespace: Int32, _ id: Int32) -> Void

    public init(
        shouldKeep: @escaping (Bool, Bool, Bool) -> Bool,
        mark: @escaping (Int64, Int64, Int32, Int32, Int32) -> (peer: Int64, namespace: Int32, id: Int32)?,
        isMarked: @escaping (Int64, Int64, Int32, Int32) -> Bool,
        marked: @escaping (Int64, Int64) -> [(namespace: Int32, id: Int32)],
        forget: @escaping (Int64, Int64, Int32, Int32) -> Void
    ) {
        self.shouldKeep = shouldKeep
        self.mark = mark
        self.isMarked = isMarked
        self.marked = marked
        self.forget = forget
    }

    public nonisolated(unsafe) static var current: PingoDeletedMessages?
}

private extension MediaBox {
    /// The number of the account these files belong to: its folder is called after it, see `accountRecordIdPathName`.
    var pingoAccount: Int64 {
        for part in self.basePath.split(separator: "/").reversed() where part.hasPrefix("account-") {
            if let number = UInt64(part.dropFirst(8)) {
                return Int64(bitPattern: number)
            }
        }
        return 0
    }
}

/// A kept message is one the server no longer has. Telegram compares channels and groups with the server when they are
/// opened and would remove it then.
func pingoIsKept(_ id: MessageId, mediaBox: MediaBox) -> Bool {
    return PingoDeletedMessages.current?.isMarked(mediaBox.pingoAccount, id.peerId.toInt64(), id.namespace, id.id) == true
}

/// The same for a message the server turns out not to have: a busy group reports only the latest changes after a while
/// offline, so this is where the rest shows up. It is marked with the time it was noticed.
func pingoKeepsMissing(_ id: MessageId, transaction: Transaction, mediaBox: MediaBox) -> Bool {
    return pingoIsKept(id, mediaBox: mediaBox) || pingoKeep([id], transaction: transaction, mediaBox: mediaBox).contains(id)
}

/// The user's own messages out of the ones they are deleting: these stay too, marked. One that is marked already goes for
/// good this time.
func pingoKeepOwn(_ ids: [MessageId], transaction: Transaction, mediaBox: MediaBox) -> Set<MessageId> {
    let own = ids.filter { id in
        guard !pingoIsKept(id, mediaBox: mediaBox) else {
            return false
        }
        return transaction.getMessage(id).map { !$0.flags.contains(.Incoming) } == true
    }
    return own.isEmpty ? [] : pingoKeep(own, transaction: transaction, mediaBox: mediaBox)
}

/// These messages are gone: nothing about them is remembered.
func pingoForget(_ ids: [MessageId], mediaBox: MediaBox) {
    guard let rules = PingoDeletedMessages.current else {
        return
    }
    let account = mediaBox.pingoAccount
    for id in ids where rules.isMarked(account, id.peerId.toInt64(), id.namespace, id.id) {
        rules.forget(account, id.peerId.toInt64(), id.namespace, id.id)
    }
}

/// The same after a whole history or a part of it was cleared. `clear` does the clearing.
func pingoForgetCleared(peerId: PeerId, transaction: Transaction, mediaBox: MediaBox, clear: (_ forEachMedia: @escaping (Media) -> Void) -> Void) {
    let hasFiles = PingoKeptMedia.hasFiles(mediaBox)
    var media: [Media] = []
    clear { item in
        if hasFiles {
            media.append(item)
        }
    }
    PingoKeptMedia.release(media: media, mediaBox: mediaBox)
    guard let rules = PingoDeletedMessages.current else {
        return
    }
    let account = mediaBox.pingoAccount
    for (namespace, id) in rules.marked(account, peerId.toInt64()) where !transaction.messageExists(id: MessageId(peerId: peerId, namespace: namespace, id: id)) {
        rules.forget(account, peerId.toInt64(), namespace, id)
    }
}

/// The messages out of `ids` that stay in the chat, now marked as deleted.
func pingoKeep(_ ids: [MessageId], transaction: Transaction, mediaBox: MediaBox) -> Set<MessageId> {
    guard let rules = PingoDeletedMessages.current else {
        return []
    }
    let now = Int32(Date().timeIntervalSince1970)
    var kept = Set<MessageId>()
    var loadBudget = 20
    for id in ids {
        guard id.namespace == Namespaces.Message.Cloud, let message = transaction.getMessage(id), !message.media.contains(where: { $0 is TelegramMediaAction }) else {
            continue
        }
        // Saved Messages: the user is the only reader there, so what they delete is meant to go.
        if message.author?.id == id.peerId, !message.flags.contains(.Incoming), id.peerId.namespace == Namespaces.Peer.CloudUser {
            continue
        }
        let isAutoDelete = message.attributes.contains(where: { $0 is AutoremoveTimeoutMessageAttribute })
        let isDisappearing = message.attributes.contains(where: { $0 is AutoclearTimeoutMessageAttribute })
        guard rules.shouldKeep(id.peerId.namespace == Namespaces.Peer.SecretChat, isDisappearing, isAutoDelete) else {
            continue
        }
        kept.insert(id)
        PingoKeptMedia.keep(message, mediaBox: mediaBox)
        // Cap automatic work per batch, but do not drop the entire batch at 21 messages.
        if message.flags.contains(.Incoming), loadBudget > 0, Int64(now) - Int64(message.timestamp) < 24 * 60 * 60 {
            if PingoKeptMedia.load(message, mediaBox: mediaBox) { loadBudget -= 1 }
        }
        if let old = rules.mark(mediaBox.pingoAccount, id.peerId.toInt64(), id.namespace, id.id, now) {
            _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: [MessageId(peerId: PeerId(old.peer), namespace: old.namespace, id: old.id)])
        }
        // Stored again unchanged: an open chat then redraws it with the mark.
        transaction.updateMessage(id, update: { currentMessage in
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init), authorId: currentMessage.author?.id, text: currentMessage.text, attributes: currentMessage.attributes, media: currentMessage.media))
        })
    }
    return kept
}
