import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramPresentationData
import AccountContext
import PingoGram

/// The first card in a person's profile: how long they have been in Telegram, and their ID, which a tap copies.
final class PingoAccountItem: PeerInfoScreenItem {
    let id: AnyHashable
    let made: PingoAccountView.Made?
    let number: String
    let copy: () -> Void

    init(id: AnyHashable, made: PingoAccountView.Made?, number: String, copy: @escaping () -> Void) {
        self.id = id
        self.made = made
        self.number = number
        self.copy = copy
    }

    func node() -> PeerInfoScreenItemNode {
        return PingoAccountItemNode()
    }
}

private final class PingoAccountItemNode: PeerInfoScreenItemNode {
    private let corners = UIImageView()
    private let card = PingoAccountView()
    private var item: PingoAccountItem?

    override func didLoad() {
        super.didLoad()

        self.view.addSubview(self.corners)
        self.view.addSubview(self.card)
        self.card.copy = { [weak self] in
            self?.item?.copy()
        }
    }

    override func update(context: AccountContext, width: CGFloat, safeInsets: UIEdgeInsets, presentationData: PresentationData, item: PeerInfoScreenItem, topItem: PeerInfoScreenItem?, bottomItem: PeerInfoScreenItem?, hasCorners: Bool, transition: ContainedViewLayoutTransition) -> CGFloat {
        guard let item = item as? PingoAccountItem else {
            return 10.0
        }
        self.item = item

        let theme = presentationData.theme.list
        self.card.update(made: item.made, id: item.number, look: PingoAccountView.Look(
            text: theme.itemPrimaryTextColor, secondary: theme.itemSecondaryTextColor, accent: theme.itemAccentColor,
            pressed: theme.itemHighlightedBackgroundColor
        ))
        let height = self.card.layout(left: 16.0 + safeInsets.left, right: width - 16.0 - safeInsets.right)
        self.card.frame = CGRect(x: 0.0, y: 0.0, width: width, height: height)
        self.corners.image = hasCorners ? PresentationResourcesItemList.cornersImage(presentationData.theme, top: topItem == nil, bottom: bottomItem == nil, glass: true) : nil
        self.corners.frame = CGRect(x: safeInsets.left, y: 0.0, width: width - safeInsets.left - safeInsets.right, height: height)
        return height
    }
}
