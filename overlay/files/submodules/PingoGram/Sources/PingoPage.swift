import UIKit

/// A title that stays in place and cards under it, like Telegram's own settings, with small snow behind them. All
/// PingoGram pages stand on it.
public class PingoPage: UIView {
    public var onBack: (() -> Void)?

    let scroll = UIScrollView()
    private let snow = PingoSnowView()
    private let bar = UIView()
    private let backButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private var panels: [PingoPanelView] = []
    private(set) var style: PingoStyle
    private var size = CGSize.zero
    private var insets = UIEdgeInsets.zero

    public init(title: String, isDark: Bool) {
        self.style = PingoStyle(isDark: isDark)
        super.init(frame: .zero)
        self.scroll.contentInsetAdjustmentBehavior = .never
        self.scroll.showsVerticalScrollIndicator = false
        self.scroll.keyboardDismissMode = .interactive
        self.titleLabel.text = title
        self.titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        self.titleLabel.textAlignment = .center
        self.titleLabel.adjustsFontSizeToFitWidth = true
        self.titleLabel.accessibilityTraits = .header
        self.backButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)), for: .normal)
        self.backButton.accessibilityLabel = "Назад"
        self.backButton.addTarget(self, action: #selector(self.backPressed), for: .touchUpInside)
        self.bar.addSubview(self.backButton)
        self.bar.addSubview(self.titleLabel)
        self.addSubview(self.snow)
        self.addSubview(self.scroll)
        self.addSubview(self.bar)
        self.applyStyle()
    }

    required init?(coder: NSCoder) { return nil }

    func addPanel(_ panel: PingoPanelView) {
        self.panels.append(panel)
        self.scroll.addSubview(panel)
        panel.apply(style: self.style)
    }

    public func setDark(_ isDark: Bool) {
        if self.style.isDark != isDark {
            self.style = PingoStyle(isDark: isDark)
            self.applyStyle()
            self.reload(animated: false)
        }
    }

    private func applyStyle() {
        self.backgroundColor = self.style.backdrop
        self.bar.backgroundColor = self.style.backdrop
        self.titleLabel.textColor = self.style.text
        self.backButton.tintColor = self.style.text
        for panel in self.panels {
            panel.apply(style: self.style)
        }
        if self.size.width > 0 {
            self.snow.update(size: self.size, style: self.style)
        }
    }

    /// The page came on screen or left it. No snow falls while it is away.
    public func setVisible(_ visible: Bool) {
        self.snow.setFalling(visible)
    }

    public func update(size: CGSize, insets: UIEdgeInsets) {
        guard size.width > 0, size.height > 0, size != self.size || insets != self.insets else {
            return
        }
        self.size = size
        self.insets = insets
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
        let top = max(self.insets.top, 20)
        self.bar.frame = CGRect(x: 0, y: 0, width: self.size.width, height: top + 44)
        self.backButton.frame = CGRect(x: self.insets.left + 6, y: top, width: 44, height: 44)
        self.titleLabel.frame = CGRect(x: self.insets.left + 60, y: top, width: self.size.width - self.insets.left - self.insets.right - 120, height: 44)
        let bottom = self.layoutContent(x: left, y: top + 44, width: width)
        self.scroll.contentSize = CGSize(width: self.size.width, height: max(self.size.height, bottom + self.insets.bottom + 16))
    }

    /// Places the cards from `y` down and returns where they end.
    func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat { return y }
    func reload(animated: Bool) {}

    @objc private func backPressed() {
        self.onBack?()
    }
}

/// The PingoGram page in Settings, with a small Pingo skating on the first card.
public final class PingoSettingsPage: PingoPage {
    public enum Destination {
        case filterWords
        case replies
        case icon
        case sessions
        case deletedMedia
    }

    public var open: ((Destination) -> Void)?
    public var tabsChanged: (() -> Void)?

    private let core: PingoCore
    private let pet = PingoChatPet(isAlwaysThere: true)
    private let cards = [PingoCardView(), PingoCardView(), PingoCardView(), PingoCardView()]
    /// Above every card but the first, where Pingo is.
    private let headings = ["Приватность", "Оформление", "Сохранение"].map { UILabel.pingoHeading($0) }
    private var lockNote: String?
    /// The space photos and videos of deleted messages take, as text.
    public var deletedMedia: String? {
        didSet {
            if self.deletedMedia != oldValue {
                self.reload(animated: false)
            }
        }
    }

    public init(core: PingoCore, isDark: Bool) {
        self.core = core
        super.init(title: "PingoGram", isDark: isDark)
        for card in self.cards {
            self.addPanel(card)
        }
        for heading in self.headings {
            self.scroll.addSubview(heading)
        }
        self.scroll.addSubview(self.pet)
        self.reload(animated: false)
    }

    required init?(coder: NSCoder) { return nil }

    override public func setVisible(_ visible: Bool) {
        super.setVisible(visible)
        if visible {
            self.reload(animated: false)
        }
    }

    override func reload(animated: Bool) {
        let core = self.core, words = core.filterRules.count
        let tabsHidden = PingoCore.Tab.allCases.allSatisfy { core.isHidden($0) }
        let models: [[PingoRow]] = [
            [
                PingoRow(title: "Удалённые сообщения", subtitle: "Остаются в чате под снегом", trailing: .toggle(core.isOn(.keepDeleted))),
                PingoRow(title: "Фото и видео удалённых", subtitle: "Чистка кэша их не трогает", trailing: .link(self.deletedMedia ?? ""), opens: true),
                PingoRow(title: "Фильтр по словам", subtitle: words == 0 ? "Прячет сообщения с этими словами" : "Слов в списке: \(words)", trailing: .toggle(core.isOn(.wordFilter)), opens: true),
                PingoRow(title: "Быстрые ответы", trailing: .link("\(core.replies.count)"), opens: true),
            ],
            [
                PingoRow(title: "Чаты под Face ID", subtitle: self.lockNote ?? (core.isOn(.chatLock) ? "Чтобы закрыть чат, задержите на нём палец в списке чатов" : "Откроете только вы"), trailing: .toggle(core.isOn(.chatLock))),
                PingoRow(title: "Сессии", subtitle: "Копии, перенос и боты", trailing: .link(""), opens: true),
            ],
            [
                PingoRow(title: "Снег в чате", subtitle: "Падает позади сообщений", trailing: .toggle(core.isOn(.chatSnow))),
                PingoRow(title: "Пинго в чате", subtitle: "Катается по строке ввода", trailing: .toggle(core.isOn(.chatPet))),
                PingoRow(title: "Скрыть лишние вкладки", trailing: .toggle(tabsHidden)),
                PingoRow(title: "Иконка приложения", trailing: .link(PingoIcon.current.title), opens: true),
            ],
            [
                PingoRow(title: "Одноразовые медиа", subtitle: "Остаются у вас после просмотра", trailing: .toggle(core.isOn(.keepOneshot))),
                PingoRow(title: "Истории без ограничений", subtitle: "Можно сохранять и снимать экран. Кроме историй для близких друзей", trailing: .toggle(core.isOn(.keepStories))),
                PingoRow(title: "Защита контента", subtitle: "Копирование и скриншоты в закрытых чатах и каналах", trailing: .toggle(core.isOn(.ignoreProtected))),
            ],
        ]
        for heading in self.headings {
            heading.textColor = self.style.secondary
        }
        for (c, card) in self.cards.enumerated() {
            card.update(models[c], style: self.style, animated: animated) { r, row in
                row.onToggle = { [weak self] on in self?.toggled(c, r, on) }
                row.onOpen = { [weak self] in self?.opened(c, r) }
            }
        }
        self.relayout()
    }

    private func opened(_ card: Int, _ row: Int) {
        switch (card, row) {
        case (0, 1):
            self.open?(.deletedMedia)
        case (0, 2):
            self.open?(.filterWords)
        case (0, 3):
            self.open?(.replies)
        case (1, _):
            self.open?(.sessions)
        default:
            self.open?(.icon)
        }
    }

    private func toggled(_ card: Int, _ row: Int, _ on: Bool) {
        switch (card, row) {
        case (0, 0):
            self.core.set(.keepDeleted, on: on)
        case (0, 2):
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
        case (2, 0):
            self.core.set(.chatSnow, on: on)
        case (2, 1):
            self.core.set(.chatPet, on: on)
            NotificationCenter.default.post(name: PingoChatPet.changed, object: nil)
        case (3, 0):
            self.core.set(.keepOneshot, on: on)
        case (3, 1):
            self.core.set(.keepStories, on: on)
        case (3, 2):
            self.core.set(.ignoreProtected, on: on)
        default:
            for tab in PingoCore.Tab.allCases {
                self.core.setHidden(on, tab)
            }
            self.tabsChanged?()
        }
        self.reload(animated: true)
    }

    override func layoutContent(x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        var y = y + 10 + PingoChatPet.height
        // Between the card's round corners, with his skates on its edge.
        self.pet.frame = CGRect(x: x + 20, y: y - PingoChatPet.height, width: width - 40, height: PingoChatPet.height)
        self.pet.update(width: width - 40, isBusy: false)
        for (i, card) in self.cards.enumerated() {
            if i > 0 {
                self.headings[i - 1].frame = CGRect(x: x + 18, y: y + 24, width: width - 36, height: 20)
                y += 24 + 20 + 7
            }
            let height = card.layout(width: width)
            card.frame = CGRect(x: x, y: y, width: width, height: height)
            y += height
        }
        return y
    }
}
