import UIKit

/// An icon of the app. `name` is nil for the one the app is built with.
struct PingoIcon {
    let name: String?
    let title: String
    let picture: String

    static let all = [
        PingoIcon(name: nil, title: "Чёрная", picture: "pingo-icon-black"),
        PingoIcon(name: "PingoWhite", title: "Белая", picture: "pingo-icon-white"),
        PingoIcon(name: "PingoAurora", title: "Сияние", picture: "pingo-icon-aurora"),
        PingoIcon(name: "PingoSunset", title: "Закат", picture: "pingo-icon-sunset"),
        PingoIcon(name: "PingoForest", title: "Лес", picture: "pingo-icon-forest"),
        PingoIcon(name: "PingoPenguin", title: "Пинго", picture: "pingo-icon-penguin"),
    ]

    static var current: PingoIcon {
        let name = UIApplication.shared.alternateIconName
        return self.all.first(where: { $0.name == name }) ?? self.all[0]
    }
}

/// Choosing the app's icon.
public final class PingoIconPage: PingoPage {
    private let card = PingoGlassView(radius: 26)
    private let tiles = PingoIcon.all.map { PingoIconTile(icon: $0) }
    private let note = UILabel()

    public init(isDark: Bool) {
        super.init(title: "Иконка", isDark: isDark)
        self.addGlass(self.card)
        for tile in self.tiles {
            tile.addTarget(self, action: #selector(self.tilePressed(_:)), for: .touchUpInside)
            self.card.content.addSubview(tile)
        }
        self.note.font = .systemFont(ofSize: 13)
        self.note.textAlignment = .center
        self.note.numberOfLines = 0
        self.scroll.addSubview(self.note)
        self.reload(animated: false)
    }

    required init?(coder: NSCoder) { return nil }

    override func reload(animated: Bool) {
        let current = PingoIcon.current.name
        for tile in self.tiles {
            tile.update(isCurrent: tile.icon.name == current, style: self.style)
        }
        self.note.textColor = self.style.secondary
        self.relayout()
    }

    override func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat, screen: CGSize) -> CGFloat {
        let side = min(floor((width - 4 * 18) / 3), 110), gap = floor((width - side * 3) / 4), rowHeight = side + 44
        for (i, tile) in self.tiles.enumerated() {
            tile.frame = CGRect(x: gap + CGFloat(i % 3) * (side + gap), y: 20 + CGFloat(i / 3) * rowHeight, width: side, height: side + 30)
        }
        let height = 20 + CGFloat((self.tiles.count + 2) / 3) * rowHeight
        self.card.frame = CGRect(x: x, y: y + 20, width: width, height: height)
        let noteHeight = ceil(self.note.sizeThatFits(CGSize(width: width - 36, height: .greatestFiniteMagnitude)).height)
        self.note.frame = CGRect(x: x + 18, y: y + 20 + height + 12, width: width - 36, height: noteHeight)
        return self.note.frame.maxY
    }

    @objc private func tilePressed(_ tile: PingoIconTile) {
        guard tile.icon.name != PingoIcon.current.name else {
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
        UIApplication.shared.setAlternateIconName(tile.icon.name) { [weak self] error in
            DispatchQueue.main.async {
                self?.note.text = error == nil ? nil : "Не получилось сменить иконку. Попробуйте ещё раз."
                self?.reload(animated: true)
            }
        }
    }
}

final class PingoIconTile: UIControl {
    let icon: PingoIcon
    private let picture = UIImageView()
    private let ring = UIView()
    private let title = UILabel()

    init(icon: PingoIcon) {
        self.icon = icon
        super.init(frame: .zero)
        self.picture.image = PingoAssets.image(icon.picture, "png")
        self.picture.clipsToBounds = true
        self.picture.layer.cornerCurve = .continuous
        self.ring.layer.cornerCurve = .continuous
        self.ring.layer.borderWidth = 3
        self.title.text = icon.title
        self.title.textAlignment = .center
        for view in [self.ring, self.picture, self.title] {
            view.isUserInteractionEnabled = false
            self.addSubview(view)
        }
        self.isAccessibilityElement = true
        self.accessibilityLabel = icon.title
    }

    required init?(coder: NSCoder) { return nil }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
            })
        }
    }

    func update(isCurrent: Bool, style: PingoStyle) {
        self.ring.isHidden = !isCurrent
        self.ring.layer.borderColor = style.switchOn.cgColor
        self.title.textColor = style.text
        self.title.font = .systemFont(ofSize: 14, weight: isCurrent ? .semibold : .regular)
        self.accessibilityTraits = isCurrent ? [.button, .selected] : .button
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = self.bounds.width
        self.picture.frame = CGRect(x: 0, y: 0, width: side, height: side)
        self.picture.layer.cornerRadius = side * 0.225
        self.ring.frame = self.picture.frame.insetBy(dx: -5, dy: -5)
        self.ring.layer.cornerRadius = side * 0.225 + 5
        self.title.frame = CGRect(x: -8, y: side + 8, width: side + 16, height: 20)
    }
}
