import Foundation
import Postbox

/// Answering a deleted message. The server cannot attach a reply to a message it no longer has, so the answer goes out as
/// an ordinary message that begins with a quote of the deleted one.

/// `messages` with every reply to a deleted message turned into a quote. The number and order of messages stay the same.
func pingoQuoteDeleted(_ messages: [(Bool, EnqueueMessage)], peerId: PeerId, account: Account, transaction: Transaction) -> [(Bool, EnqueueMessage)] {
    guard peerId.namespace != Namespaces.Peer.SecretChat else {
        return messages
    }
    func deleted(_ message: EnqueueMessage) -> EngineMessageReplySubject? {
        guard case let .message(_, _, _, _, _, subject, _, _, _, _) = message, let subject, pingoIsKept(subject.messageId, mediaBox: account.postbox.mediaBox) else {
            return nil
        }
        return subject
    }
    var result = messages
    var quoted = Set<MessageId>()
    for index in messages.indices {
        guard let subject = deleted(messages[index].1), !quoted.contains(subject.messageId), let source = transaction.getMessage(subject.messageId) else {
            continue
        }
        quoted.insert(subject.messageId)
        let answers = messages.indices.filter { deleted(messages[$0].1)?.messageId == subject.messageId }
        // Even without a quote the reply goes: the server may refuse one to a message it no longer has, and a sticker or a
        // round video has no text to quote in. The place stays, or it would leave the topic or the comments.
        let place = pingoReplyPlace(source, peerId: peerId, account: account, transaction: transaction)
        for answer in answers {
            result[answer].1 = messages[answer].1.pingoWithoutReply(place: place)
        }
        // An album shows its caption only when a single picture has one.
        let able = answers.filter { messages[$0].1.pingoCanCarryQuote }
        guard let first = able.first else {
            continue
        }
        let isPremium = transaction.getPeer(account.peerId)?.isPremium == true
        let captionLimit = UserLimitsConfiguration(appConfiguration: currentAppConfiguration(transaction: transaction), isPremium: isPremium).maxCaptionLength
        let showsAuthor = peerId.namespace != Namespaces.Peer.CloudUser || source.id.peerId != peerId
        let candidates: [Int]
        if let album = messages[first].1.groupingKey {
            let group = able.filter { messages[$0].1.groupingKey == album }
            candidates = [group.first(where: { messages[$0].1.pingoHasText }) ?? first]
        } else {
            // A long reply can be split into several messages. Try the next
            // part if the first is full, without shortening the user's text.
            candidates = able.filter { messages[$0].1.groupingKey == nil }
        }
        for carrier in candidates {
            guard let replacement = result[carrier].1.pingoWithQuote(of: source, chosen: subject.quote, showsAuthor: showsAuthor, captionLimit: Int(captionLimit)) else {
                continue
            }
            result[carrier].1 = replacement
            break
        }
    }
    return result
}

/// Where a message goes that is no longer a reply: a topic and the comments under a post are both told apart by what a
/// message replies to.
private struct PingoReplyPlace {
    var threadId: Int64?
    var root: MessageId?
}

private func pingoReplyPlace(_ source: Message, peerId: PeerId, account: Account, transaction: Transaction) -> PingoReplyPlace {
    guard source.id.peerId == peerId, let threadId = source.threadId, let peer = transaction.getPeer(peerId) else {
        return PingoReplyPlace()
    }
    if peer.isMonoForum {
        return PingoReplyPlace(threadId: threadId)
    }
    let root = MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: Int32(clamping: threadId))
    let canReply = threadId > 1 && root != source.id && !pingoIsKept(root, mediaBox: account.postbox.mediaBox)
    if peer.isForum {
        return PingoReplyPlace(threadId: threadId, root: canReply ? root : nil)
    }
    // The copy of a channel's post that its comments hang on. Any other chain of replies in a group is not a place.
    if canReply, let post = transaction.getMessage(root), post.attributes.contains(where: { $0 is SourceReferenceMessageAttribute }), let channel = post.author as? TelegramChannel, case .broadcast = channel.info {
        return PingoReplyPlace(root: root)
    }
    return PingoReplyPlace()
}

private extension EnqueueMessage {
    var pingoHasText: Bool {
        if case let .message(text, _, _, _, _, _, _, _, _, _) = self {
            return !text.isEmpty
        }
        return false
    }

    /// Stickers, round videos, places and the like have no text of their own.
    var pingoCanCarryQuote: Bool {
        guard case let .message(text, attributes, _, media, _, _, _, _, _, _) = self, !attributes.contains(where: { $0 is OutgoingChatContextResultMessageAttribute }) else {
            return false
        }
        switch media?.media {
        case nil, is TelegramMediaWebpage:
            return !text.isEmpty || attributes.contains(where: { $0 is RichTextMessageAttribute })
        case is TelegramMediaImage:
            return true
        case let file as TelegramMediaFile:
            return !file.isSticker && !file.isAnimatedSticker && !file.isVideoSticker && !file.isInstantVideo
        default:
            return false
        }
    }

    func pingoWithoutReply(place: PingoReplyPlace) -> EnqueueMessage {
        guard case let .message(text, attributes, inlineStickers, media, threadId, _, storyId, groupingKey, correlationId, bubbleUp) = self else {
            return self
        }
        let root = place.root.map { EngineMessageReplySubject(messageId: $0, quote: nil, innerSubject: nil) }
        return .message(text: text, attributes: attributes, inlineStickers: inlineStickers, mediaReference: media, threadId: threadId ?? place.threadId, replyToMessageId: root, replyToStoryId: storyId, localGroupingKey: groupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUp)
    }

    func pingoWithQuote(of source: Message, chosen: EngineMessageReplyQuote?, showsAuthor: Bool, captionLimit: Int) -> EnqueueMessage? {
        guard case let .message(text, attributes, inlineStickers, media, threadId, replyTo, storyId, groupingKey, correlationId, bubbleUp) = self else {
            return nil
        }
        let hasCaption = media != nil && !(media?.media is TelegramMediaWebpage)
        let length = (text as NSString).length
        let room = (hasCaption ? captionLimit : 4096) - length - (length == 0 ? 0 : 1)
        guard let quote = PingoQuote(of: source, chosen: chosen, showsAuthor: showsAuthor, room: room) else {
            return nil
        }
        func message(_ text: String, _ attributes: [MessageAttribute]) -> EnqueueMessage {
            return .message(text: text, attributes: attributes, inlineStickers: inlineStickers, mediaReference: media, threadId: threadId, replyToMessageId: replyTo, replyToStoryId: storyId, localGroupingKey: groupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUp)
        }
        if let index = attributes.firstIndex(where: { $0 is RichTextMessageAttribute }), let rich = attributes[index] as? RichTextMessageAttribute {
            let page = rich.instantPage
            var changed = attributes
            changed[index] = RichTextMessageAttribute(instantPage: InstantPage(blocks: [quote.block] + page.blocks, rawMedia: page.rawMedia, isComplete: page.isComplete, rtl: page.rtl, url: page.url, views: page.views), fullInstantPage: rich.fullInstantPage)
            return message(text, changed)
        }
        let start = quote.length + (length == 0 ? 0 : 1)
        let own = attributes.compactMap { $0 as? TextEntitiesMessageAttribute }.flatMap { $0.entities }
        let entities = quote.entities + own.map { MessageTextEntity(range: ($0.range.lowerBound + start) ..< ($0.range.upperBound + start), type: $0.type) }
        return message(length == 0 ? quote.text : quote.text + "\n" + text, attributes.filter { !($0 is TextEntitiesMessageAttribute) } + [TextEntitiesMessageAttribute(entities: entities)])
    }
}

/// What the deleted message said, with its author on the first line where more than two people talk.
private struct PingoQuote {
    let text: String
    let entities: [MessageTextEntity]
    let block: InstantPageBlock

    var length: Int {
        return (self.text as NSString).length
    }

    init?(of source: Message, chosen: EngineMessageReplyQuote?, showsAuthor: Bool, room: Int) {
        var said = chosen?.text ?? source.text
        var style = chosen?.entities ?? source.textEntitiesAttribute?.entities ?? []
        if said.isEmpty, let whole = source.richText?.instantPage.wholeRichReplyQuote(maxLength: 1024, media: nil) {
            said = whole.text
            style = whole.entities
        }
        if said.isEmpty {
            said = pingoMediaName(source)
            style = []
        }
        let author = showsAuthor ? source.author?.debugDisplayTitle ?? "" : ""
        let prefix = author.isEmpty ? "" : author + "\n"
        let head = (prefix as NSString).length + min(8, (said as NSString).length) <= min(1024, room) ? prefix : ""
        let start = (head as NSString).length
        let most = min(1024, room) - start
        guard most > 0 else {
            return nil
        }
        let whole = said as NSString
        if whole.length > most {
            // Never through the middle of an emoji.
            let boundary = whole.rangeOfComposedCharacterSequence(at: most - 1).location
            guard boundary > 0 else { return nil }
            said = whole.substring(to: boundary) + "…"
        }
        let length = (said as NSString).length
        // The emoji itself stays in the text: its picture is only for those who pay for Premium.
        var entities = messageTextEntitiesInRange(entities: style, range: NSRange(location: 0, length: min(length, whole.length)), onlyQuoteable: true).compactMap { entity -> MessageTextEntity? in
            if case .CustomEmoji = entity.type {
                return nil
            }
            return MessageTextEntity(range: (entity.range.lowerBound + start) ..< (entity.range.upperBound + start), type: entity.type)
        }
        if start > 0 {
            entities.insert(MessageTextEntity(range: 0 ..< start - 1, type: .Bold), at: 0)
        }
        entities.insert(MessageTextEntity(range: 0 ..< start + length, type: .BlockQuote(isCollapsed: length > 400)), at: 0)
        self.text = head + said
        self.entities = entities
        self.block = .blockQuote(blocks: (head.isEmpty ? [] : [.paragraph(.bold(.plain(author)))]) + [.paragraph(.plain(said))], caption: .empty, collapsed: nil)
    }
}

private func pingoMediaName(_ message: Message) -> String {
    for media in message.media {
        switch media {
        case is TelegramMediaImage:
            return "Фото"
        case let file as TelegramMediaFile:
            if file.isInstantVideo {
                return "Видеосообщение"
            } else if file.isVoice {
                return "Голосовое сообщение"
            } else if file.isSticker || file.isAnimatedSticker || file.isVideoSticker {
                return "Стикер"
            } else if file.isAnimated {
                return "GIF"
            } else if file.isVideo {
                return "Видео"
            } else if file.isMusic {
                return "Музыка"
            }
            return file.fileName.map { "Файл \($0)" } ?? "Файл"
        case is TelegramMediaMap:
            return "Геопозиция"
        case is TelegramMediaContact:
            return "Контакт"
        case let poll as TelegramMediaPoll:
            return poll.text.isEmpty ? "Опрос" : "Опрос: \(poll.text)"
        default:
            continue
        }
    }
    return "Удалённое сообщение"
}
