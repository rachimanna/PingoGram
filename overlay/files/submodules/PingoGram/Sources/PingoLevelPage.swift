import UIKit

/// Choosing the level the user's own profile shows. The badge changes its shape with the number, as Telegram's does.
public final class PingoLevelPage: PingoPage {
    /// Called when the page goes away with another level than it came with.
    public var changed: (() -> Void)?

    private static let badgeSize: CGFloat = 112
    private let core: PingoCore
    private let shape: (Int) -> UIImage?
    private var shownLevel: Int
    private var drawnLevel: Int?
    private let card = PingoPanelView()
    private let badge = UIImageView()
    private let number = UILabel()
    private let line = UIView()
    private let name = UILabel()
    private let field = UITextField()
    private let note = PingoPlateLabel(heading: false, "Этот уровень видите только вы. Остальные видят настоящий.")
    private let reset = PingoPanelView()
    private let resetButton = UIButton(type: .system)

    /// `shape` draws the badge without its number, to be tinted.
    public init(core: PingoCore, isDark: Bool, shape: @escaping (Int) -> UIImage?) {
        self.core = core
        self.shape = shape
        self.shownLevel = core.level
        super.init(title: "Уровень профиля", isDark: isDark)
        self.addPanel(self.card)
        self.addPanel(self.reset)
        self.number.textAlignment = .center
        self.number.textColor = .white
        self.name.text = "Уровень"
        self.name.font = .systemFont(ofSize: 17)
        self.name.isAccessibilityElement = false
        self.field.font = .systemFont(ofSize: 17)
        self.field.textAlignment = .right
        self.field.keyboardType = .numberPad
        self.field.accessibilityLabel = "Уровень"
        self.field.text = core.level == 0 ? "" : "\(core.level)"
        self.field.addTarget(self, action: #selector(self.typed), for: .editingChanged)
        for view in [self.badge, self.number, self.line, self.name, self.field] {
            self.card.addSubview(view)
        }
        // Any place on the card starts typing.
        self.card.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.cardPressed)))
        self.resetButton.setTitle("Вернуть настоящий", for: .normal)
        self.resetButton.titleLabel?.font = .systemFont(ofSize: 17)
        self.resetButton.addTarget(self, action: #selector(self.resetPressed), for: .touchUpInside)
        self.reset.addSubview(self.resetButton)
        self.scroll.addSubview(self.note)
        self.reload(animated: false)
    }

    required init?(coder: NSCoder) { return nil }

    override public func setVisible(_ visible: Bool) {
        super.setVisible(visible)
        if !visible && self.shownLevel != self.core.level {
            self.shownLevel = self.core.level
            self.changed?()
        }
    }

    override func reload(animated: Bool) {
        let level = self.core.level
        if self.drawnLevel != level {
            self.drawnLevel = level
            self.badge.image = self.shape(level)
            self.number.text = level == 0 ? "" : "\(level)"
            self.number.font = .systemFont(ofSize: level < 10 ? 43 : level < 100 ? 34 : level < 1000 ? 26 : 19, weight: .semibold)
        }
        self.badge.tintColor = level == 0 ? self.style.switchOff : self.style.accent
        self.line.backgroundColor = self.style.line
        self.name.textColor = self.style.text
        self.field.textColor = self.style.text
        self.field.tintColor = self.style.accent
        self.field.keyboardAppearance = self.style.isDark ? .dark : .light
        self.field.attributedPlaceholder = NSAttributedString(string: "Настоящий", attributes: [.foregroundColor: self.style.secondary])
        self.note.apply(style: self.style)
        self.resetButton.setTitleColor(self.style.accent, for: .normal)
        self.reset.isHidden = level == 0
        self.relayout()
    }

    override func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        var y = y + 24
        let size = PingoLevelPage.badgeSize, top = size + 40
        self.card.frame = CGRect(x: x, y: y, width: width, height: top + 56)
        self.badge.frame = CGRect(x: floor((width - size) / 2), y: 20, width: size, height: size)
        self.number.frame = self.badge.frame
        self.line.frame = CGRect(x: 18, y: top, width: width - 36, height: 1 / UIScreen.main.scale)
        self.name.frame = CGRect(x: 18, y: top, width: 100, height: 56)
        self.field.frame = CGRect(x: 118, y: top, width: width - 118 - 18, height: 56)
        y = self.note.place(x: x, y: y + top + 56 + 10, width: width)
        if !self.reset.isHidden {
            self.reset.frame = CGRect(x: x, y: y + 24, width: width, height: 56)
            self.resetButton.frame = self.reset.bounds
            y += 24 + 56
        }
        return y
    }

    @objc private func typed() {
        // Digits of any language, and only as many as the badge has room for.
        let digits = (self.field.text ?? "").compactMap { $0.wholeNumberValue }.filter { $0 < 10 }.drop(while: { $0 == 0 }).prefix(4)
        let level = digits.reduce(0) { $0 * 10 + $1 }
        let text = level == 0 ? "" : "\(level)"
        if self.field.text != text {
            self.field.text = text
        }
        if self.core.level != level {
            self.core.level = level
            self.reload(animated: false)
        }
    }

    @objc private func cardPressed() {
        self.field.becomeFirstResponder()
    }

    @objc private func resetPressed() {
        UISelectionFeedbackGenerator().selectionChanged()
        self.field.text = ""
        self.field.resignFirstResponder()
        self.typed()
    }
}
