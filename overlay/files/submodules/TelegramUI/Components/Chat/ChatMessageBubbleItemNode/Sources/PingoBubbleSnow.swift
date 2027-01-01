import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramCore
import ChatMessageBackground
import ChatMessageBubbleContentNode
import ChatMessageItem
import ChatMessageMediaBubbleContentNode
import ChatMessageMapBubbleContentNode
import PingoGram

/// Snow on a deleted message. It normally lies on the bubble, under the text. A photo covers the bubble's top or has no
/// bubble at all, so then the snow goes on `host`, above the content.
func pingoUpdateSnow(item: ChatMessageItem, contentNodes: [ChatMessageBubbleContentNode], background: ChatMessageBackground, backgroundFrame: CGRect, hasBubble: Bool, host: UIView) {
    let isDark = item.presentationData.theme.theme.overallDarkAppearance
    func snow(_ id: EngineMessage.Id, _ place: PingoSnow.Place, _ frame: CGRect) -> PingoSnow? {
        return PingoSnow(account: item.context.account.id.int64, peer: id.peerId.toInt64(), space: id.namespace, id: id.id, place: place, frame: frame, isDark: isDark)
    }
    let deleted = item.content.filter { snow($0.0.id, .circle, .zero) != nil }.map { $0.0.id }
    guard let first = deleted.first else {
        background.pingoCap = nil
        PingoSnowCapView.show([], on: host)
        return
    }

    var media: [(id: EngineMessage.Id, frame: CGRect)] = []
    for node in contentNodes {
        let picture: ASDisplayNode
        if let node = node as? ChatMessageMediaBubbleContentNode {
            picture = node.interactiveImageNode
        } else if node is ChatMessageMapBubbleContentNode {
            picture = node
        } else {
            continue
        }
        if let id = node.item?.message.id {
            media.append((id, host.convert(picture.view.bounds, from: picture.view)))
        }
    }

    var above: [PingoSnow] = []
    if media.contains(where: { !deleted.contains($0.id) }) {
        // Only some photos of an album: the snow shows which.
        above = media.compactMap { snow($0.id, .photo(tight: true), $0.frame) }
    } else if let top = media.map({ $0.frame.minY }).min() {
        if !hasBubble {
            let frame = media.dropFirst().reduce(media[0].frame) { $0.union($1.frame) }
            above = [snow(first, .photo(tight: false), frame)].compactMap { $0 }
        } else if top - backgroundFrame.minY < 8.0, let shape = background.pingoShape {
            above = [snow(first, .bubble(shape), backgroundFrame)].compactMap { $0 }
        }
    }
    PingoSnowCapView.show(above, on: host)
    background.pingoCap = above.isEmpty ? PingoCore.shared?.deletionTime(account: item.context.account.id.int64, peer: first.peerId.toInt64(), space: first.namespace, id: first.id).map { time in
        return PingoSnowCap(message: "\(first.peerId.toInt64()):\(first.namespace):\(first.id)", deletedAt: Int32(time), isDark: isDark)
    } : nil
}
