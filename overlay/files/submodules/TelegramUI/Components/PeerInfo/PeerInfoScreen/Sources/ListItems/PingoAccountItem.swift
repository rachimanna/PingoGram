import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramPresentationData
import AccountContext

/// A card of two halves in a person's profile: about when the account was made, and its number, which a tap copies.
final class PingoAccountItem: PeerInfoScreenItem {
    let id: AnyHashable
    let made: (label: String, text: String)?
    let number: String
    let copy: () -> Void

    init(id: AnyHashable, made: (label: String, text: String)?, number: String, copy: @escaping () -> Void) {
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
    private let madeLabel = ImmediateTextNode()
    private let madeText = ImmediateTextNode()
    private let numberLabel = ImmediateTextNode()
    private let numberText = ImmediateTextNode()
    private let line = ASDisplayNode()
    private let button = HighlightTrackingButtonNode()
    private let madeArea = AccessibilityAreaNode()
    private var item: PingoAccountItem?

    override init() {
        super.init()

        self.line.isLayerBacked = true
        for node in [self.madeLabel, self.madeText, self.numberLabel, self.numberText] {
            node.displaysAsynchronously = false
            node.isUserInteractionEnabled = false
            node.maximumNumberOfLines = 1
            self.addSubnode(node)
        }
        self.addSubnode(self.line)
        self.addSubnode(self.madeArea)
        self.addSubnode(self.button)
        self.madeArea.accessibilityTraits = .staticText
        self.button.accessibilityTraits = .button
        self.button.addTarget(self, action: #selector(self.pressed), forControlEvents: .touchUpInside)
        self.button.highligthedChanged = { [weak self] highlighted in
            guard let self else {
                return
            }
            for node in [self.numberLabel, self.numberText] {
                node.layer.removeAnimation(forKey: "opacity")
                node.alpha = highlighted ? 0.4 : 1.0
                if !highlighted {
                    node.layer.animateAlpha(from: 0.4, to: 1.0, duration: 0.2)
                }
            }
        }
    }

    @objc private func pressed() {
        self.item?.copy()
    }

    override func update(context: AccountContext, width: CGFloat, safeInsets: UIEdgeInsets, presentationData: PresentationData, item: PeerInfoScreenItem, topItem: PeerInfoScreenItem?, bottomItem: PeerInfoScreenItem?, hasCorners: Bool, transition: ContainedViewLayoutTransition) -> CGFloat {
        guard let item = item as? PingoAccountItem else {
            return 10.0
        }
        self.item = item

        let theme = presentationData.theme.list
        let left = 16.0 + safeInsets.left
        let full = max(1.0, width - left - 16.0 - safeInsets.right)

        self.numberLabel.attributedText = NSAttributedString(string: "ID", font: Font.regular(14.0), textColor: theme.itemPrimaryTextColor)
        self.numberText.attributedText = NSAttributedString(string: item.number, font: Font.regular(17.0), textColor: theme.itemAccentColor)
        self.madeLabel.attributedText = NSAttributedString(string: item.made?.label ?? "", font: Font.regular(14.0), textColor: theme.itemPrimaryTextColor)
        self.madeText.attributedText = NSAttributedString(string: item.made?.text ?? "", font: Font.regular(17.0), textColor: theme.itemPrimaryTextColor)

        // The number is never cut: it is there to be read off. The halves are equal while it fits its own.
        let numberSize = self.numberText.updateLayout(CGSize(width: full, height: 100.0))
        let half = floor(full / 2.0)
        let numberX = item.made == nil ? left : left + min(half + 16.0, full - numberSize.width)
        let madeWidth = max(1.0, numberX - 32.0 - left)
        let labelSize = self.numberLabel.updateLayout(CGSize(width: full, height: 100.0))
        let madeLabelSize = self.madeLabel.updateLayout(CGSize(width: madeWidth, height: 100.0))
        let madeSize = self.madeText.updateLayout(CGSize(width: madeWidth, height: 100.0))

        let top = 15.0, textTop = top + labelSize.height + 3.0
        let height = textTop + numberSize.height + top

        self.madeLabel.frame = CGRect(origin: CGPoint(x: left, y: top), size: madeLabelSize)
        self.madeText.frame = CGRect(origin: CGPoint(x: left, y: textTop), size: madeSize)
        self.numberLabel.frame = CGRect(origin: CGPoint(x: numberX, y: top), size: labelSize)
        self.numberText.frame = CGRect(origin: CGPoint(x: numberX, y: textTop), size: numberSize)
        self.line.isHidden = item.made == nil
        self.line.backgroundColor = theme.itemBlocksSeparatorColor
        self.line.frame = CGRect(x: numberX - 16.0, y: top, width: UIScreenPixel, height: height - top * 2.0)

        let edge = item.made == nil ? 0.0 : numberX - 16.0
        self.button.frame = CGRect(x: edge, y: 0.0, width: width - edge, height: height)
        self.button.accessibilityLabel = "ID"
        self.button.accessibilityValue = item.number
        self.button.accessibilityHint = "Скопировать"
        self.madeArea.isHidden = item.made == nil
        self.madeArea.frame = CGRect(x: 0.0, y: 0.0, width: edge, height: height)
        self.madeArea.accessibilityLabel = item.made?.label
        self.madeArea.accessibilityValue = item.made?.text
        return height
    }
}
