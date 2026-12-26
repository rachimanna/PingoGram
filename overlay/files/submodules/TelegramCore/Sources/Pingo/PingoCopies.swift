import Foundation
import Postbox

/// Forwarding from chats that forbid it. The server refuses a real forward, so a new message goes out instead: the same
/// text, and the same files uploaded again from this phone. It has no "forwarded from".

/// The media a copy of `message` carries, none for text. Nil when it cannot be copied: a poll, a gift, a paid post.
func pingoCopy(of message: Message) -> [AnyMediaReference]? {
    guard !message.containsSecretMedia else {
        return nil
    }
    let rich = message.attributes.first(where: { $0 is RichTextMessageAttribute }) as? RichTextMessageAttribute
    if let rich, !rich.instantPage.rawMedia.isEmpty {
        return nil
    }
    var copied: [AnyMediaReference] = []
    for media in message.media {
        let source = MessageReference(message)
        switch media {
        case let image as TelegramMediaImage:
            // Without `reference` it goes the way of a photo from this phone.
            copied = [.message(message: source, media: TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalImage, id: Int64.random(in: Int64.min ... Int64.max)), representations: image.representations, immediateThumbnailData: image.immediateThumbnailData, reference: nil, partialReference: nil, flags: []))]
        case let file as TelegramMediaFile:
            if file.isSticker || file.isAnimatedSticker || file.isVideoSticker || file.isCustomEmoji {
                copied = [.standalone(media: file)]
            } else {
                copied = [.message(message: source, media: TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: file.resource, previewRepresentations: file.previewRepresentations, videoThumbnails: file.videoThumbnails, videoCover: file.videoCover, immediateThumbnailData: file.immediateThumbnailData, mimeType: file.mimeType, size: file.size, attributes: file.attributes, alternativeRepresentations: []))]
            }
        case let page as TelegramMediaWebpage:
            if case .Loaded = page.content {
                copied = [.standalone(media: page)]
            }
        case is TelegramMediaContact:
            copied = [.standalone(media: media)]
        case let map as TelegramMediaMap where map.liveBroadcastingTimeout == nil:
            copied = [.standalone(media: map)]
        default:
            return nil
        }
    }
    return copied.isEmpty && message.text.isEmpty && rich == nil ? nil : copied
}

/// The message itself when a forward of it has to go as a copy.
func pingoMessageToCopy(transaction: Transaction, id: MessageId) -> Message? {
    guard id.namespace == Namespaces.Message.Cloud, PingoRestrictions.allowsProtected(id.peerId), let message = transaction.getMessage(id) else {
        return nil
    }
    var isProtected = message.isForwardProtected()
    if !isProtected, let user = transaction.getPeerCachedData(peerId: id.peerId) as? CachedUserData {
        isProtected = user.flags.contains(.copyProtectionEnabled) || user.flags.contains(.myCopyProtectionEnabled)
    }
    return isProtected && pingoCopy(of: message) != nil ? message : nil
}

/// A bot's buttons and results belong to the bot, not to the person who sends the copy.
func pingoCopiedAttributes(_ message: Message) -> [MessageAttribute] {
    return message.attributes.filter { !($0 is InlineBotMessageAttribute || $0 is ReplyMarkupMessageAttribute || $0 is OutgoingChatContextResultMessageAttribute || $0 is OutgoingContentInfoMessageAttribute) }
}

/// A file from the server under a number of ours: it is uploaded again instead of being named to the server.
func pingoIsCopy(_ file: TelegramMediaFile) -> Bool {
    guard file.fileId.namespace == Namespaces.Media.LocalFile, case .message = file.partialReference else {
        return false
    }
    return true
}

public extension Message {
    /// Whether a forward can go out at all, as itself or as a copy.
    var pingoCanForward: Bool {
        return !self.isForwardProtected() || (!self.isCopyProtected() && pingoCopy(of: self) != nil)
    }
}
