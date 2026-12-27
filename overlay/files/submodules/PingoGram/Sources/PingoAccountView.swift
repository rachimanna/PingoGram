import UIKit

/// How long somebody has been in Telegram and their ID, for the top of a profile. The years stand on a round badge with
/// snow on it. A tap on the ID copies it.
public final class PingoAccountView: UIView {
    public struct Look {
        let text, secondary, accent, badge, onBadge, pressed: UIColor

        public init(text: UIColor, secondary: UIColor, accent: UIColor, badge: UIColor, onBadge: UIColor, pressed: UIColor) {
            self.text = text
            self.secondary = secondary
            self.accent = accent
            self.badge = badge
            self.onBadge = onBadge
            self.pressed = pressed
        }
    }

    /// The month counts from 1. Only Telegram itself knows it exactly.
    public struct Made: Equatable {
        let year, month: Int
        let isExact: Bool

        public init(year: Int, month: Int, isExact: Bool) {
            self.year = year
            self.month = month
            self.isExact = isExact
        }
    }

    public var copy: (() -> Void)?

    private let badge = UIView(), cap = UIImageView(), age = UILabel()
    private let title = UILabel(), since = UILabel(), number = UILabel(), sign = UILabel(), glyph = UIImageView()
    private let button = UIButton(type: .custom)
    private static let side: CGFloat = 44, height: CGFloat = 72
    private var hasDate = false

    override public init(frame: CGRect) {
        super.init(frame: frame)
        self.badge.layer.cornerRadius = PingoAccountView.side / 2
        self.age.textAlignment = .center
        self.age.font = PingoAccountView.rounded(21)
        self.title.font = .systemFont(ofSize: 17, weight: .semibold)
        self.since.font = .systemFont(ofSize: 14)
        self.number.font = .monospacedDigitSystemFont(ofSize: 17, weight: .regular)
        self.sign.font = .systemFont(ofSize: 14)
        self.sign.text = "ID"
        for label in [self.title, self.since] {
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.75
        }
        self.glyph.image = UIImage(systemName: "doc.on.doc", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .regular))
        self.glyph.contentMode = .center
        self.button.layer.cornerRadius = 12
        self.button.layer.cornerCurve = .continuous
        self.button.addTarget(self, action: #selector(self.pressed), for: .touchUpInside)
        self.button.addTarget(self, action: #selector(self.down), for: [.touchDown, .touchDragEnter])
        self.button.addTarget(self, action: #selector(self.up), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        for view in [self.badge, self.age, self.cap, self.title, self.since, self.button, self.number, self.sign, self.glyph] {
            self.addSubview(view)
            view.isUserInteractionEnabled = view === self.button
            view.isAccessibilityElement = view === self.button || view === self.title
        }
        self.button.accessibilityLabel = "ID"
        self.button.accessibilityHint = "Скопировать"
        PingoAssets.load("pingo-cap-badge@3x", "png") { [weak self] picture in
            self?.cap.image = UIImage(cgImage: picture)
        }
    }

    required init?(coder: NSCoder) { return nil }

    private static func rounded(_ size: CGFloat) -> UIFont {
        let font = UIFont.systemFont(ofSize: size, weight: .bold)
        return font.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? font
    }

    /// The form of a word after a number.
    static func form(_ number: Int, _ one: String, _ few: String, _ many: String) -> String {
        let last = number % 10, two = number % 100
        return last == 1 && two != 11 ? one : (2 ... 4).contains(last) && !(12 ... 14).contains(two) ? few : many
    }

    public func update(made: Made?, id: String, look: Look, now: Date = Date()) {
        self.hasDate = made != nil
        for view in [self.badge, self.age, self.cap, self.title, self.since] {
            view.isHidden = made == nil
        }
        if let made {
            let today = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: now)
            let months = max(1, ((today.year ?? made.year) - made.year) * 12 + (today.month ?? made.month) - made.month), years = months / 12
            self.age.text = "\(years > 0 ? years : months)"
            self.title.text = (years > 0 ? PingoAccountView.form(years, "год", "года", "лет") : PingoAccountView.form(months, "месяц", "месяца", "месяцев")) + " в Telegram"
            let names = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"]
            self.since.text = "\(made.isExact ? "с" : "примерно с") \(names[min(max(made.month, 1), 12) - 1]) \(made.year)"
            self.title.accessibilityLabel = "\(self.age.text ?? "") \(self.title.text ?? ""), \(self.since.text ?? "")"
        }
        self.number.text = id
        self.button.accessibilityValue = id
        self.badge.backgroundColor = look.badge
        self.age.textColor = look.onBadge
        self.title.textColor = look.text
        self.since.textColor = look.secondary
        self.number.textColor = look.accent
        self.sign.textColor = look.secondary
        self.glyph.tintColor = look.secondary
        self.pressedColor = look.pressed
    }

    private var pressedColor = UIColor.clear

    /// Lays it out from `left` to `right` and tells how tall it is.
    public func layout(left: CGFloat, right: CGFloat) -> CGFloat {
        let side = PingoAccountView.side, height = PingoAccountView.height, top: CGFloat = 14, below = top + 23
        let number = self.number.sizeThatFits(CGSize(width: right - left, height: height)), sign = self.sign.sizeThatFits(CGSize(width: 40, height: 20))
        let numberWidth = ceil(number.width)
        let numberX = self.hasDate ? right - numberWidth : left
        self.number.frame = CGRect(x: numberX, y: top, width: numberWidth, height: 21)
        // "ID" and the copy sign end where the number ends, or begin where it begins if it is alone.
        let glyph: CGFloat = 16, signX = self.hasDate ? right - glyph - 4 - ceil(sign.width) : left
        self.sign.frame = CGRect(x: signX, y: below, width: ceil(sign.width), height: 18)
        self.glyph.frame = CGRect(x: signX + ceil(sign.width) + 4, y: below, width: glyph, height: 18)
        self.button.frame = CGRect(x: numberX - 10, y: 6, width: numberWidth + 20, height: height - 12)

        self.badge.frame = CGRect(x: left, y: (height - side) / 2 + 1, width: side, height: side)
        self.age.frame = self.badge.frame.offsetBy(dx: 0, dy: 4)
        self.cap.frame = CGRect(x: self.badge.frame.minX - 4, y: self.badge.frame.minY - 6, width: 52, height: 26)
        let textX = left + side + 12, textWidth = max(0, numberX - 12 - textX)
        self.title.frame = CGRect(x: textX, y: top, width: textWidth, height: 21)
        self.since.frame = CGRect(x: textX, y: below, width: textWidth, height: 18)
        return height
    }

    @objc private func pressed() {
        self.copy?()
    }

    @objc private func down() {
        self.button.backgroundColor = self.pressedColor
    }

    @objc private func up() {
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.button.backgroundColor = .clear
        }
    }
}
