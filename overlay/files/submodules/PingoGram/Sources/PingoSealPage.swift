import UIKit

/// Choosing the verification mark of the user's own profile, with a look at how it will be.
public final class PingoSealPage: PingoPage {
    /// Called when the page goes away with another mark than it came with.
    public var changed: (() -> Void)?

    private let core: PingoCore
    private var shownLook = PingoSeal.profileLook
    private let switchCard = PingoCardView()
    private let heading = PingoPlateLabel(heading: true, "Кто верифицировал")
    private let choices = PingoPanelView()
    private let tiles = PingoSeal.allCases.map { PingoSealTile(seal: $0) }
    private let previewHeading = PingoPlateLabel(heading: true, "Как будет в профиле")
    private let preview = PingoPanelView()
    private let picture = UIImageView()
    private let name = UILabel()
    private let line = UILabel()
    private let note = PingoPlateLabel(heading: false, "Значок и подпись видите только вы.")

    public init(core: PingoCore, isDark: Bool) {
        self.core = core
        super.init(title: "Верификация", isDark: isDark)
        for panel in [self.switchCard, self.choices, self.preview] {
            self.addPanel(panel)
        }
        for tile in self.tiles {
            tile.addTarget(self, action: #selector(self.tilePressed(_:)), for: .touchUpInside)
            self.choices.addSubview(tile)
        }
        self.name.text = "Ваше имя"
        self.name.font = .systemFont(ofSize: 20, weight: .semibold)
        self.line.numberOfLines = 0
        for view in [self.picture, self.name, self.line] {
            self.preview.addSubview(view)
        }
        for label in [self.heading, self.previewHeading, self.note] {
            self.scroll.addSubview(label)
        }
        self.reload(animated: false)
    }

    required init?(coder: NSCoder) { return nil }

    private var chosen: PingoSeal {
        return PingoSeal(rawValue: self.core.seal) ?? .major
    }

    override public func setVisible(_ visible: Bool) {
        super.setVisible(visible)
        if !visible && self.shownLook != PingoSeal.profileLook {
            self.shownLook = PingoSeal.profileLook
            self.changed?()
        }
    }

    override func reload(animated: Bool) {
        let style = self.style, isOn = self.core.isOn(.verification), chosen = self.chosen
        self.switchCard.update([PingoRow(title: "Показывать в профиле", trailing: .toggle(isOn))], style: style, animated: animated) { _, row in
            row.onToggle = { [weak self] on in
                self?.core.set(.verification, on: on)
                self?.reload(animated: true)
            }
        }
        for tile in self.tiles {
            tile.update(isCurrent: isOn && tile.seal == chosen, style: style)
        }
        for label in [self.heading, self.previewHeading, self.note] {
            label.apply(style: style)
        }
        self.picture.image = isOn ? chosen.image(size: PingoSeal.nameSize) : nil
        self.picture.tintColor = style.accent
        self.name.textColor = style.text
        self.line.attributedText = isOn ? chosen.note.map { self.caption($0, seal: chosen) } : nil
        self.relayout()
    }

    private func caption(_ text: String, seal: PingoSeal) -> NSAttributedString {
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14), .foregroundColor: self.style.secondary]
        let result = NSMutableAttributedString()
        if let image = seal.image(size: 17) {
            let mark = NSTextAttachment()
            mark.image = image.withTintColor(self.style.secondary, renderingMode: .alwaysOriginal)
            mark.bounds = CGRect(x: 0, y: -4, width: 17, height: 17)
            result.append(NSAttributedString(attachment: mark))
            result.append(NSAttributedString(string: " ", attributes: attributes))
        }
        result.append(NSAttributedString(string: text, attributes: attributes))
        return result
    }

    override func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        var y = y + 24
        let height = self.switchCard.layout(width: width)
        self.switchCard.frame = CGRect(x: x, y: y, width: width, height: height)
        y = self.heading.place(x: x, y: y + height + 20, width: width) + 6
        self.choices.frame = CGRect(x: x, y: y, width: width, height: 120)
        let side = (width - 24 - 8 * CGFloat(self.tiles.count - 1)) / CGFloat(self.tiles.count)
        for (i, tile) in self.tiles.enumerated() {
            tile.frame = CGRect(x: 12 + (side + 8) * CGFloat(i), y: 12, width: side, height: 96)
        }
        y = self.previewHeading.place(x: x, y: y + 120 + 20, width: width) + 6
        let mark = self.picture.image == nil ? 0 : PingoSeal.nameSize
        self.picture.frame = CGRect(x: 18, y: 16 + (26 - mark) / 2, width: mark, height: mark)
        let nameX = 18 + (mark == 0 ? 0 : mark + 6)
        self.name.frame = CGRect(x: nameX, y: 16, width: width - nameX - 18, height: 26)
        let lineHeight = self.line.attributedText == nil ? 0 : ceil(self.line.sizeThatFits(CGSize(width: width - 36, height: .greatestFiniteMagnitude)).height)
        self.line.frame = CGRect(x: 18, y: 16 + 26 + 10, width: width - 36, height: lineHeight)
        let previewHeight = 16 + 26 + (lineHeight == 0 ? 0 : 10 + lineHeight) + 16
        self.preview.frame = CGRect(x: x, y: y, width: width, height: previewHeight)
        return self.note.place(x: x, y: y + previewHeight + 10, width: width)
    }

    @objc private func tilePressed(_ tile: PingoSealTile) {
        UISelectionFeedbackGenerator().selectionChanged()
        self.core.seal = tile.seal.rawValue
        // Choosing a mark is wanting it.
        self.core.set(.verification, on: true)
        self.reload(animated: true)
    }
}

private final class PingoSealTile: UIControl {
    let seal: PingoSeal
    private let picture = UIImageView()
    private let title = UILabel()

    init(seal: PingoSeal) {
        self.seal = seal
        super.init(frame: .zero)
        self.layer.cornerRadius = 18
        self.layer.cornerCurve = .continuous
        self.picture.image = seal.image(size: 40)
        self.title.text = seal.title
        self.title.font = .systemFont(ofSize: 14)
        self.title.textAlignment = .center
        self.title.adjustsFontSizeToFitWidth = true
        self.addSubview(self.picture)
        self.addSubview(self.title)
        self.isAccessibilityElement = true
        self.accessibilityLabel = seal.title
    }

    required init?(coder: NSCoder) { return nil }

    override var isHighlighted: Bool {
        didSet { self.alpha = self.isHighlighted ? 0.6 : 1 }
    }

    func update(isCurrent: Bool, style: PingoStyle) {
        self.layer.borderWidth = isCurrent ? 2 : 0
        self.layer.borderColor = style.accent.cgColor
        self.picture.tintColor = style.accent
        self.title.textColor = style.text
        self.accessibilityTraits = isCurrent ? [.button, .selected] : .button
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.picture.frame = CGRect(x: (self.bounds.width - 40) / 2, y: 15, width: 40, height: 40)
        self.title.frame = CGRect(x: 6, y: 62, width: self.bounds.width - 12, height: 20)
    }
}
