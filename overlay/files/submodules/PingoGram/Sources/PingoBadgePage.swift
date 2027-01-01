import UIKit

/// Choosing the badge that screenshots show. Every choice is drawn on the top of a screenshot.
public final class PingoBadgePage: PingoPage {
    private let tiles = PingoBadge.allCases.map { PingoBadgeTile(badge: $0) }

    public init(isDark: Bool) {
        super.init(title: "Плашка", isDark: isDark)
        for tile in self.tiles {
            tile.addTarget(self, action: #selector(self.tilePressed(_:)), for: .touchUpInside)
            self.scroll.addSubview(tile)
        }
        self.reload(animated: false)
    }

    required init?(coder: NSCoder) { return nil }

    override func reload(animated: Bool) {
        let current = PingoBadge.current
        for tile in self.tiles {
            tile.update(isCurrent: tile.badge == current, style: self.style, animated: animated)
        }
        self.relayout()
    }

    override func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        var y = y + 18
        for tile in self.tiles {
            tile.frame = CGRect(x: x, y: y, width: width, height: PingoBadgeTile.height)
            y += PingoBadgeTile.height + 16
        }
        return y - 16
    }

    @objc private func tilePressed(_ tile: PingoBadgeTile) {
        UISelectionFeedbackGenerator().selectionChanged()
        PingoBadge.current = tile.badge
        self.reload(animated: true)
    }
}

final class PingoBadgeTile: UIControl {
    static let height: CGFloat = 107 + 7 + 34

    let badge: PingoBadge
    private let shot = PingoShotView()
    private let ring = UIView()
    private let title: PingoPlateLabel
    private let chosen = PingoChosenView()

    init(badge: PingoBadge) {
        self.badge = badge
        self.title = PingoPlateLabel(heading: true, badge.title)
        super.init(frame: .zero)
        self.ring.layer.cornerRadius = 29
        self.ring.layer.cornerCurve = .continuous
        self.ring.layer.borderWidth = 3
        for view in [self.ring, self.shot, self.title, self.chosen] {
            view.isUserInteractionEnabled = false
            self.addSubview(view)
        }
        self.isAccessibilityElement = true
        self.accessibilityLabel = badge.title
    }

    required init?(coder: NSCoder) { return nil }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
            })
        }
    }

    func update(isCurrent: Bool, style: PingoStyle, animated: Bool) {
        self.accessibilityTraits = isCurrent ? [.button, .selected] : .button
        self.ring.layer.borderColor = style.accent.cgColor
        self.title.apply(style: style)
        self.shot.update(self.badge, isDark: style.isDark)
        self.chosen.apply(style: style)
        let calm = UIAccessibility.isReduceMotionEnabled
        let change = {
            self.ring.alpha = isCurrent ? 1 : 0
            self.chosen.alpha = isCurrent ? 1 : 0
            self.chosen.transform = isCurrent || calm ? .identity : CGAffineTransform(scaleX: 0.8, y: 0.8)
        }
        if animated {
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: calm ? 1 : 0.7, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: change)
        } else {
            change()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = self.bounds.width
        self.shot.frame = CGRect(x: 0, y: 0, width: width, height: 107)
        self.ring.frame = self.shot.frame.insetBy(dx: -3, dy: -3)
        _ = self.title.place(x: 0, y: 107 + 7 + 3, width: width)
        let size = self.chosen.fitting
        self.chosen.bounds = CGRect(origin: .zero, size: size)
        self.chosen.center = CGPoint(x: width - 6 - size.width / 2, y: 107 + 7 + size.height / 2)
    }
}

/// "✓ Выбрано" on glass: the system's own where there is one, a blur on older phones.
private final class PingoChosenView: UIView {
    private let glass = UIVisualEffectView()
    private let check = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)))
    private let label = UILabel()
    private var isDark: Bool?

    init() {
        super.init(frame: .zero)
        self.label.text = "Выбрано"
        self.label.font = .systemFont(ofSize: 15, weight: .semibold)
        self.check.contentMode = .center
        self.addSubview(self.glass)
        self.glass.contentView.addSubview(self.check)
        self.glass.contentView.addSubview(self.label)
        if #available(iOS 26.0, *) {
            self.glass.cornerConfiguration = .capsule()
        } else {
            self.glass.layer.cornerRadius = 17
            self.glass.layer.cornerCurve = .continuous
            self.glass.layer.borderWidth = 1
            self.glass.clipsToBounds = true
        }
    }

    required init?(coder: NSCoder) { return nil }

    var fitting: CGSize {
        return CGSize(width: ceil(self.label.sizeThatFits(CGSize(width: 200, height: 34)).width) + 14 + 16 + 6 + 16, height: 34)
    }

    func apply(style: PingoStyle) {
        guard self.isDark != style.isDark else {
            return
        }
        self.isDark = style.isDark
        // The page follows Telegram's theme, which may differ from the phone's.
        self.overrideUserInterfaceStyle = style.isDark ? .dark : .light
        if #available(iOS 26.0, *) {
            self.glass.effect = UIGlassEffect(style: .regular)
        } else {
            self.glass.effect = UIBlurEffect(style: style.isDark ? .systemThinMaterialDark : .systemThinMaterialLight)
            self.glass.layer.borderColor = color(0xffffff, style.isDark ? 0.3 : 0.85).cgColor
        }
        self.check.tintColor = style.text
        self.label.textColor = style.text
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.glass.frame = self.bounds
        self.check.frame = CGRect(x: 14, y: 0, width: 16, height: self.bounds.height)
        self.label.frame = CGRect(x: 36, y: 0, width: self.bounds.width - 36 - 16, height: self.bounds.height)
    }
}

/// The top of a chat list, as on a screenshot from a phone with a notch.
private final class PingoShotView: UIView {
    private let capsule = PingoBadgeCapsule()
    private let time = UILabel(), title = UILabel(), edit = UILabel()
    private let bars = (0 ..< 4).map { _ in UIView() }
    private let wifi = UIImageView(image: UIImage(systemName: "wifi", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
    private let battery = UIImageView(image: UIImage(systemName: "battery.100", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)))
    private let buttons = ["plus", "square.and.pencil"].map { UIImageView(image: UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))) }

    private var plates: [UIView] {
        return [self.edit, self.buttons[0], self.buttons[1]]
    }

    init() {
        super.init(frame: .zero)
        self.layer.cornerRadius = 26
        self.layer.cornerCurve = .continuous
        self.clipsToBounds = true
        self.time.text = "18:19"
        self.time.font = .systemFont(ofSize: 16, weight: .semibold)
        self.title.text = "Чаты"
        self.title.font = .systemFont(ofSize: 17, weight: .semibold)
        self.edit.text = "Изм."
        self.edit.font = .systemFont(ofSize: 16, weight: .medium)
        for label in [self.time, self.title, self.edit] {
            label.textAlignment = .center
            self.addSubview(label)
        }
        for bar in self.bars {
            bar.layer.cornerRadius = 1
            self.addSubview(bar)
        }
        for view in [self.wifi, self.battery] + self.buttons {
            view.contentMode = .center
            self.addSubview(view)
        }
        for view in self.plates {
            view.layer.cornerRadius = 20
            view.layer.masksToBounds = true
        }
        self.addSubview(self.capsule)
    }

    required init?(coder: NSCoder) { return nil }

    func update(_ badge: PingoBadge, isDark: Bool) {
        let ink: UIColor = isDark ? .white : .black
        self.backgroundColor = isDark ? color(0x1c1c1e) : color(0xf2f2f7)
        for label in [self.time, self.title, self.edit] {
            label.textColor = ink
        }
        for bar in self.bars {
            bar.backgroundColor = ink
        }
        for view in [self.wifi, self.battery] + self.buttons {
            view.tintColor = ink
        }
        for view in self.plates {
            view.backgroundColor = isDark ? color(0x3a3a3c) : .white
        }
        self.capsule.update(badge, isDark: isDark)
        self.setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = self.bounds.width
        self.capsule.place(width: width, top: 0, isIsland: false)
        self.time.frame = CGRect(x: 20, y: 13, width: 56, height: 20)
        for (i, bar) in self.bars.enumerated() {
            let height = 4 + CGFloat(i) * 2.5
            bar.frame = CGRect(x: width - 82 + CGFloat(i) * 5, y: 29 - height, width: 3, height: height)
        }
        self.wifi.frame = CGRect(x: width - 62, y: 13, width: 20, height: 20)
        self.battery.frame = CGRect(x: width - 41, y: 13, width: 28, height: 20)
        self.edit.frame = CGRect(x: 15, y: 51, width: 60, height: 40)
        self.title.frame = CGRect(x: (width - 120) / 2, y: 59, width: 120, height: 24)
        for (i, button) in self.buttons.enumerated() {
            button.frame = CGRect(x: width - 15 - 40 - CGFloat(1 - i) * 48, y: 51, width: 40, height: 40)
        }
    }
}
