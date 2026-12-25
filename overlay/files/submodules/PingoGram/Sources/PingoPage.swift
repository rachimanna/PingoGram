import UIKit

/// Winter background, falling snow, a title and frosted cards. Both PingoGram pages stand on it.
public class PingoPage: UIView, UIScrollViewDelegate {
    public var onBack: (() -> Void)?

    let scroll = UIScrollView()
    private let background = UIImageView()
    private let snow = PingoSnowView()
    private let back = PingoGlassView(radius: 22)
    private let backButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private var pictures: (sharp: UIImage?, blurred: UIImage?) = (nil, nil)
    private(set) var glass: [PingoGlassView] = []
    private(set) var style: PingoStyle
    private var size = CGSize.zero
    private var insets = UIEdgeInsets.zero

    init(title: String, isDark: Bool) {
        self.style = PingoStyle(isDark: isDark)
        super.init(frame: .zero)
        self.background.contentMode = .scaleAspectFill
        self.background.clipsToBounds = true
        self.scroll.contentInsetAdjustmentBehavior = .never
        self.scroll.showsVerticalScrollIndicator = false
        self.scroll.delegate = self
        self.scroll.keyboardDismissMode = .interactive
        self.titleLabel.text = title
        self.titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
        self.titleLabel.textAlignment = .center
        self.titleLabel.adjustsFontSizeToFitWidth = true
        self.titleLabel.accessibilityTraits = .header
        self.backButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)), for: .normal)
        self.backButton.accessibilityLabel = "Назад"
        self.backButton.addTarget(self, action: #selector(self.backPressed), for: .touchUpInside)
        self.back.content.addSubview(self.backButton)
        for view in [self.background, self.snow, self.scroll] {
            self.addSubview(view)
        }
        self.scroll.addSubview(self.titleLabel)
        self.addGlass(self.back)
        self.applyStyle()
    }

    required init?(coder: NSCoder) { return nil }

    func addGlass(_ view: PingoGlassView) {
        self.glass.append(view)
        self.scroll.addSubview(view)
        view.apply(style: self.style, blurred: self.pictures.blurred)
    }

    public func setDark(_ isDark: Bool) {
        if self.style.isDark != isDark {
            self.style = PingoStyle(isDark: isDark)
            self.applyStyle()
            self.reload(animated: false)
        }
    }

    private func applyStyle() {
        self.pictures = (PingoAssets.image("pingo-winter-\(self.style.suffix)", "jpg"), PingoAssets.image("pingo-winter-\(self.style.suffix)-blur", "jpg"))
        self.backgroundColor = self.style.backdrop
        self.background.image = self.pictures.sharp
        self.titleLabel.textColor = self.style.text
        self.backButton.tintColor = self.style.text
        for view in self.glass {
            view.apply(style: self.style, blurred: self.pictures.blurred)
        }
        if self.size.width > 0 {
            self.snow.update(size: self.size, style: self.style)
        }
    }

    /// The page came on screen or left it. Nothing moves while it is away.
    public func setVisible(_ visible: Bool) {
        self.snow.setFalling(visible)
    }

    public func update(size: CGSize, insets: UIEdgeInsets) {
        guard size.width > 0, size.height > 0, size != self.size || insets != self.insets else {
            return
        }
        self.size = size
        self.insets = insets
        self.background.frame = CGRect(origin: .zero, size: size)
        self.snow.frame = CGRect(origin: .zero, size: size)
        self.snow.update(size: size, style: self.style)
        self.scroll.frame = CGRect(origin: .zero, size: size)
        self.relayout()
    }

    func relayout() {
        guard self.size.width > 0 else {
            return
        }
        let width = min(self.size.width - self.insets.left - self.insets.right - 32, 560)
        let left = self.insets.left + floor((self.size.width - self.insets.left - self.insets.right - width) / 2)
        let top = max(self.insets.top, 20) + 6
        self.back.frame = CGRect(x: left, y: top, width: 44, height: 44)
        self.backButton.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        self.titleLabel.frame = CGRect(x: left + 52, y: top, width: width - 104, height: 44)
        let bottom = self.layoutContent(x: left, y: top + 44, width: width, screen: self.size)
        self.scroll.contentSize = CGSize(width: self.size.width, height: max(self.size.height, bottom + self.insets.bottom + 16))
        self.placeGlass()
    }

    /// Places the cards from `y` down and returns where they end.
    func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat, screen: CGSize) -> CGFloat { return y }
    func reload(animated: Bool) {}

    private func placeGlass() {
        let offset = self.scroll.contentOffset
        for view in self.glass {
            view.place(backdrop: CGRect(x: offset.x - view.frame.minX, y: offset.y - view.frame.minY, width: self.size.width, height: self.size.height))
        }
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        self.placeGlass()
    }

    @objc private func backPressed() {
        self.onBack?()
    }
}

/// The PingoGram page in Settings, with Pingo living on it.
public final class PingoSettingsPage: PingoPage {
    public enum Destination {
        case filterWords
        case replies
    }

    public var open: ((Destination) -> Void)?
    public var tabsChanged: (() -> Void)?
    public let pet = PingoPetView()

    private let core: PingoCore
    private let cards = [PingoCardView(), PingoCardView(), PingoCardView()]
    private var lockNote: String?
    private let credit = UILabel()

    public init(core: PingoCore, isDark: Bool) {
        self.core = core
        super.init(title: "PingoGram", isDark: isDark)
        for card in self.cards {
            self.addGlass(card)
        }
        // Asked for by the licence of the penguin model.
        self.credit.text = "3D-модель пингвина: Major, CC Attribution"
        self.credit.font = .systemFont(ofSize: 12)
        self.credit.textAlignment = .center
        self.scroll.addSubview(self.credit)
        self.scroll.addSubview(self.pet)
        self.scroll.panGestureRecognizer.require(toFail: self.pet.grabRecognizer)
        self.scroll.delaysContentTouches = false
        self.reload(animated: false)
    }

    required init?(coder: NSCoder) { return nil }

    override public func setVisible(_ visible: Bool) {
        super.setVisible(visible)
        self.pet.setActive(visible)
        if visible {
            self.reload(animated: false)
        }
    }

    override func reload(animated: Bool) {
        let core = self.core, words = core.filterRules.count
        let tabsHidden = PingoCore.Tab.allCases.allSatisfy { core.isHidden($0) }
        let models: [[PingoRow]] = [
            [
                PingoRow(title: "Удалённые сообщения", subtitle: "Остаются в чате подо льдом", trailing: .toggle(core.isOn(.keepDeleted))),
                PingoRow(title: "Фильтр по словам", subtitle: words == 0 ? "Прячет сообщения с этими словами" : "Слов в списке: \(words)", trailing: .toggle(core.isOn(.wordFilter)), opens: true),
                PingoRow(title: "Быстрые ответы", trailing: .link("\(core.replies.count)"), opens: true),
            ],
            [PingoRow(title: "Чаты под Face ID", subtitle: self.lockNote ?? (core.isOn(.chatLock) ? "Чтобы закрыть чат, задержите на нём палец в списке чатов" : "Выбранные чаты откроете только вы"), trailing: .toggle(core.isOn(.chatLock)))],
            [
                PingoRow(title: "Скрыть лишние вкладки", trailing: .toggle(tabsHidden)),
                PingoRow(title: "Иконка приложения", trailing: .link("Чёрная"), isEnabled: false),
            ],
        ]
        self.credit.textColor = self.style.secondary
        for (c, card) in self.cards.enumerated() {
            card.update(models[c], style: self.style, animated: animated) { r, row in
                row.onToggle = { [weak self] on in self?.toggled(c, r, on) }
                row.onOpen = { [weak self] in self?.open?(r == 1 ? .filterWords : .replies) }
            }
        }
        self.relayout()
    }

    private func toggled(_ card: Int, _ row: Int, _ on: Bool) {
        switch (card, row) {
        case (0, 0):
            self.core.set(.keepDeleted, on: on)
        case (0, 1):
            self.core.set(.wordFilter, on: on)
            if on && self.core.filterRules.isEmpty {
                self.open?(.filterWords)
            }
        case (1, 0):
            // Turning it off opens every chat, so that needs Face ID too. Turning it on needs a passcode to ask for.
            PingoFaceID.ask(on ? "Закрывать чаты" : "Открыть все чаты") { [weak self] answer in
                guard let self else {
                    return
                }
                self.lockNote = answer == .unavailable ? "Сначала включите на iPhone код-пароль или Face ID" : nil
                if answer == .allowed || (answer == .unavailable && !on) {
                    self.core.set(.chatLock, on: on)
                    self.lockNote = nil
                }
                self.reload(animated: true)
            }
            return
        default:
            for tab in PingoCore.Tab.allCases {
                self.core.setHidden(on, tab)
            }
            self.tabsChanged?()
        }
        self.reload(animated: true)
    }

    override func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat, screen: CGSize) -> CGFloat {
        // Room above the first card for Pingo to walk in.
        var y = y + 96
        var ledges: [CGFloat] = []
        for card in self.cards {
            let height = card.layout(width: width)
            card.frame = CGRect(x: x, y: y, width: width, height: height)
            ledges.append(y + 1)
            y += height + 36
        }
        self.credit.frame = CGRect(x: x, y: y - 24, width: width, height: 16)
        self.pet.update(size: CGSize(width: screen.width, height: max(screen.height, y)), ledges: ledges)
        self.scroll.bringSubviewToFront(self.pet)
        return y - 8
    }
}
