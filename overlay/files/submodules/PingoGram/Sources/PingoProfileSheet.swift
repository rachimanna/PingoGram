import UIKit

/// "Аня пользуется PingoGram": opens from the bottom when the penguin in a profile is pressed.
public final class PingoProfileSheet: UIView {
    /// The sheet has left the screen.
    public var closed: (() -> Void)?

    private static let glyph = PingoGlyph.image(width: 112, line: 40, eye: 27)
    private let dim = UIControl()
    private let card = UIView()
    private let picture = UIImageView(image: PingoProfileSheet.glyph)
    private let title = UILabel(), text = UILabel()
    private let button = UIButton(type: .custom)
    private var insets = UIEdgeInsets.zero
    private var isOpen = false, isClosing = false

    /// `name` is nil in the user's own profile.
    public init(name: String?, isDark: Bool) {
        super.init(frame: .zero)
        let ink: UIColor = isDark ? .white : color(0x0b0b0c)
        self.dim.backgroundColor = UIColor(white: 0, alpha: 0.4)
        self.dim.alpha = 0
        self.dim.isAccessibilityElement = false
        self.dim.addTarget(self, action: #selector(self.close), for: .touchUpInside)
        self.addSubview(self.dim)
        self.card.backgroundColor = isDark ? color(0x1c1c1e) : .white
        self.card.layer.cornerRadius = 30
        self.card.layer.cornerCurve = .continuous
        self.card.isHidden = true
        self.addSubview(self.card)
        self.picture.tintColor = isDark ? .white : .black
        self.card.addSubview(self.picture)
        self.title.text = name.map { "\($0) пользуется PingoGram" } ?? "Вы пользуетесь PingoGram"
        self.title.font = .systemFont(ofSize: 22, weight: .bold)
        self.title.textColor = ink
        self.title.accessibilityTraits = .header
        self.title.numberOfLines = 0
        self.text.text = name == nil ? "Этот значок в вашем профиле видят только те, у кого тоже стоит PingoGram." : "Как и вы. Этот значок видят только те, у кого тоже стоит PingoGram."
        self.text.font = .systemFont(ofSize: 16)
        self.text.textColor = isDark ? color(0x9a9aa0) : color(0x6e6e74)
        self.text.numberOfLines = 0
        for label in [self.title, self.text] {
            label.textAlignment = .center
            self.card.addSubview(label)
        }
        self.button.setTitle("Понятно", for: .normal)
        self.button.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        self.button.setTitleColor(isDark ? .black : .white, for: .normal)
        self.button.backgroundColor = isDark ? .white : .black
        self.button.layer.cornerRadius = 25
        self.button.addTarget(self, action: #selector(self.close), for: .touchUpInside)
        self.card.addSubview(self.button)
        self.card.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(self.dragged(_:))))
        self.accessibilityViewIsModal = true
    }

    required init?(coder: NSCoder) { return nil }

    public func update(size: CGSize, insets: UIEdgeInsets) {
        self.frame = CGRect(origin: .zero, size: size)
        self.insets = insets
        self.dim.frame = self.bounds
        let width = min(size.width - insets.left - insets.right - 16, 440)
        let picture = PingoProfileSheet.glyph.size
        var y: CGFloat = 30
        self.picture.frame = CGRect(x: floor((width - picture.width) / 2), y: y, width: picture.width, height: picture.height)
        y += picture.height + 20
        for (label, side, after) in [(self.title, CGFloat(22), CGFloat(8)), (self.text, 26, 20)] {
            let height = ceil(label.sizeThatFits(CGSize(width: width - side * 2, height: .greatestFiniteMagnitude)).height)
            label.frame = CGRect(x: side, y: y, width: width - side * 2, height: height)
            y += height + after
        }
        self.button.frame = CGRect(x: 16, y: y, width: width - 32, height: 50)
        y += 50 + max(16, insets.bottom - 8)
        self.card.bounds = CGRect(x: 0, y: 0, width: width, height: y)
        self.card.center = CGPoint(x: insets.left + (size.width - insets.left - insets.right) / 2, y: size.height - 8 - y / 2)
    }

    /// How far down the card stands when it is out of sight.
    private var hiddenShift: CGFloat {
        return self.card.bounds.height + 16
    }

    public func open() {
        guard !self.isOpen else {
            return
        }
        self.isOpen = true
        self.card.isHidden = false
        let isStill = UIAccessibility.isReduceMotionEnabled
        self.card.transform = isStill ? .identity : CGAffineTransform(translationX: 0, y: self.hiddenShift)
        self.card.alpha = isStill ? 0 : 1
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: [.allowUserInteraction], animations: {
            self.dim.alpha = 1
            self.card.alpha = 1
            self.card.transform = .identity
        }, completion: { _ in
            UIAccessibility.post(notification: .screenChanged, argument: self.title)
        })
    }

    @objc public func close() {
        guard self.isOpen, !self.isClosing else {
            return
        }
        self.isClosing = true
        let isStill = UIAccessibility.isReduceMotionEnabled
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseIn, .beginFromCurrentState], animations: {
            self.dim.alpha = 0
            if isStill {
                self.card.alpha = 0
            } else {
                self.card.transform = CGAffineTransform(translationX: 0, y: self.hiddenShift)
            }
        }, completion: { _ in
            self.closed?()
        })
    }

    override public func accessibilityPerformEscape() -> Bool {
        self.close()
        return true
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        guard !self.isClosing else {
            return
        }
        let shift = pan.translation(in: self).y
        switch pan.state {
        case .changed:
            // Up it only gives a little.
            self.card.transform = CGAffineTransform(translationX: 0, y: shift > 0 ? shift : shift / 12)
            self.dim.alpha = 1 - max(0, shift) / self.hiddenShift * 0.8
        case .ended, .cancelled, .failed:
            if pan.state == .ended, shift > 90 || pan.velocity(in: self).y > 700 {
                self.close()
            } else {
                UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0, options: [.allowUserInteraction], animations: {
                    self.card.transform = .identity
                    self.dim.alpha = 1
                })
            }
        default:
            break
        }
    }
}
