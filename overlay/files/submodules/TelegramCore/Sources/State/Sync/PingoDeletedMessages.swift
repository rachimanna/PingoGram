import Foundation
import Postbox

/// How PingoGram decides about a message somebody else deleted. The app fills this in at launch: this framework does not
/// link PingoGram itself, which would give it a second copy of the settings.
public struct PingoDeletedMessages {
    /// Whether to keep a message with these properties.
    public let shouldKeep: (_ isSecretChat: Bool, _ isDisappearing: Bool, _ isMine: Bool, _ isAutoDelete: Bool) -> Bool
    /// Writes down that it was deleted. Returns an older message that has to go to make room.
    public let mark: (_ peer: Int64, _ namespace: Int32, _ id: Int32, _ time: Int32) -> (peer: Int64, namespace: Int32, id: Int32)?

    /// Whether it was written down before.
    public let isMarked: (_ peer: Int64, _ namespace: Int32, _ id: Int32) -> Bool

    public init(
        shouldKeep: @escaping (Bool, Bool, Bool, Bool) -> Bool,
        mark: @escaping (Int64, Int32, Int32, Int32) -> (peer: Int64, namespace: Int32, id: Int32)?,
        isMarked: @escaping (Int64, Int32, Int32) -> Bool
    ) {
        self.shouldKeep = shouldKeep
        self.mark = mark
        self.isMarked = isMarked
    }

    public nonisolated(unsafe) static var current: PingoDeletedMessages?
}

/// A kept message is one the server no longer has. Telegram compares channels and groups with the server when they are
/// opened and would remove it then.
func pingoIsKept(_ id: MessageId) -> Bool {
    return PingoDeletedMessages.current?.isMarked(id.peerId.toInt64(), id.namespace, id.id) == true
}

/// The same for a message the server turns out not to have: a busy group reports only the latest changes after a while
/// offline, so this is where the rest shows up. It is marked with the time it was noticed.
func pingoKeepsMissing(_ id: MessageId, transaction: Transaction, mediaBox: MediaBox) -> Bool {
    return pingoIsKept(id) || pingoKeep([id], transaction: transaction, mediaBox: mediaBox).contains(id)
}

/// The messages out of `ids` that stay in the chat, now marked as deleted.
func pingoKeep(_ ids: [MessageId], transaction: Transaction, mediaBox: MediaBox) -> Set<MessageId> {
    guard let rules = PingoDeletedMessages.current else {
        return []
    }
    var kept = Set<MessageId>()
    for id in ids {
        guard id.namespace == Namespaces.Message.Cloud, let message = transaction.getMessage(id), !message.media.contains(where: { $0 is TelegramMediaAction }) else {
            continue
        }
        let isMine = !message.flags.contains(.Incoming)
        let isAutoDelete = message.attributes.contains(where: { $0 is AutoremoveTimeoutMessageAttribute })
        let isDisappearing = message.attributes.contains(where: { $0 is AutoclearTimeoutMessageAttribute })
        guard rules.shouldKeep(id.peerId.namespace == Namespaces.Peer.SecretChat, isDisappearing, isMine, isAutoDelete) else {
            continue
        }
        kept.insert(id)
        PingoKeptMedia.keep(message, mediaBox: mediaBox)
        if let old = rules.mark(id.peerId.toInt64(), id.namespace, id.id, Int32(Date().timeIntervalSince1970)) {
            _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: [MessageId(peerId: PeerId(old.peer), namespace: old.namespace, id: old.id)])
        }
        // Stored again unchanged: an open chat then redraws it with the mark.
        transaction.updateMessage(id, update: { currentMessage in
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init), authorId: currentMessage.author?.id, text: currentMessage.text, attributes: currentMessage.attributes, media: currentMessage.media))
        })
    }
    return kept
}
