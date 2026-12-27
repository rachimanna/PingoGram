import UIKit

/// Winter nature, small snow, a title that stays in place and cards under it, like in Telegram's own settings. All
/// PingoGram pages stand on it.
public class PingoPage: UIView {
    public var onBack: (() -> Void)?

    let scroll = UIScrollView()
    private let background = UIImageView()
    private let snow = PingoSnowView(.page)
    private let backButton = UIButton(type: .system)
    private let titleLabel: PingoPlateLabel
    private var panels: [PingoPanelView] = []
    /// The photo is shared: a page opened from another one shows the same.
    private nonisolated(unsafe) static weak var lastPhoto: UIImage?
    private nonisolated(unsafe) static var lastPhotoName = ""
    private(set) var style: PingoStyle
    private var size = CGSize.zero
    private var insets = UIEdgeInsets.zero

    public init(title: String, isDark: Bool) {
        self.style = PingoStyle(isDark: isDark)
        self.titleLabel = PingoPlateLabel(title: title)
        super.init(frame: .zero)
        self.background.contentMode = .scaleAspectFill
        self.background.clipsToBounds = true
        self.scroll.contentInsetAdjustmentBehavior = .never
        self.scroll.showsVerticalScrollIndicator = false
        self.scroll.keyboardDismissMode = .interactive
        self.backButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)), for: .normal)
        self.backButton.layer.cornerRadius = 22
        self.backButton.accessibilityLabel = "Назад"
        self.backButton.addTarget(self, action: #selector(self.backPressed), for: .touchUpInside)
        for view in [self.background, self.snow, self.scroll, self.backButton, self.titleLabel] {
            self.addSubview(view)
        }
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
        let name = "pingo-winter-\(self.style.suffix)"
        if let photo = PingoPage.lastPhoto, PingoPage.lastPhotoName == name {
            self.background.image = photo
        } else {
            self.background.image = nil
            PingoAssets.photo(name) { [weak self] photo in
                guard let self, name == "pingo-winter-\(self.style.suffix)" else {
                    return
                }
                PingoPage.lastPhoto = photo
                PingoPage.lastPhotoName = name
                self.background.image = photo
            }
        }
        self.titleLabel.apply(style: self.style)
        self.backButton.backgroundColor = self.style.plate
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
        self.background.frame = CGRect(origin: .zero, size: size)
        self.snow.frame = CGRect(origin: .zero, size: size)
        self.snow.update(size: size, style: self.style)
        self.relayout()
    }

    func relayout() {
        guard self.size.width > 0 else {
            return
        }
        let width = min(self.size.width - self.insets.left - self.insets.right - 32, 560)
        let left = self.insets.left + floor((self.size.width - self.insets.left - self.insets.right - width) / 2)
        let top = max(self.insets.top, 20)
        // Cards go away under the title, and the photo behind it stays whole.
        self.scroll.frame = CGRect(x: 0, y: top + 44, width: self.size.width, height: max(0, self.size.height - top - 44))
        self.backButton.frame = CGRect(x: left, y: top, width: 44, height: 44)
        self.titleLabel.placeInMiddle(of: CGRect(x: left + 52, y: top, width: width - 104, height: 44))
        let bottom = self.layoutContent(x: left, y: 0, width: width)
        self.scroll.contentSize = CGSize(width: self.size.width, height: max(self.scroll.bounds.height, bottom + self.insets.bottom + 16))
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
        case badge
        case level
        case seal
        case voice
        case update
        case ghost
        case sessions
        case deletedMedia
        case skin
    }

    public var open: ((Destination) -> Void)?
    public var tabsChanged: (() -> Void)?

    private let core: PingoCore
    private let pet = PingoChatPet(isAlwaysThere: true, isInSnow: true)
    private let cards = [PingoCardView(), PingoCardView(), PingoCardView(), PingoCardView(), PingoCardView()]
    /// Above every card but the first, where Pingo is.
    private let headings = ["Приватность", "Оформление", "Голос", "Сохранение"].map { PingoPlateLabel(heading: true, $0) }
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
        NotificationCenter.default.addObserver(self, selector: #selector(self.motionChanged), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.motionChanged), name: PingoHeat.changed, object: nil)
        self.reload(animated: false)
    }

    @objc private func motionChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.reload(animated: false)
        }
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
        let ghosts = PingoCore.Feature.ghost.filter { core.isOn($0) }.count
        // Otherwise it looks as if they were broken.
        let isStill = UIAccessibility.isReduceMotionEnabled, isHot = PingoHeat.current == .hot
        let tabsHidden = PingoCore.Tab.allCases.allSatisfy { core.isHidden($0) }
        var models: [[PingoRow]] = [
            [
                PingoRow(title: "Удалённые сообщения", subtitle: "Остаются, даже если вы их не видели", trailing: .toggle(core.isOn(.keepDeleted))),
                PingoRow(title: "Фото и видео удалённых", subtitle: "Чистка кэша их не трогает", trailing: .link(self.deletedMedia ?? ""), opens: true),
                PingoRow(title: "Фильтр по словам", subtitle: words == 0 ? "Прячет сообщения с этими словами" : "Слов в списке: \(words)", trailing: .toggle(core.isOn(.wordFilter)), opens: true),
                PingoRow(title: "Быстрые ответы", trailing: .link("\(core.replies.count)"), opens: true),
            ],
            [
                PingoRow(title: "Чаты под Face ID", subtitle: self.lockNote ?? (core.isOn(.chatLock) ? "Чтобы закрыть чат, задержите на нём палец в списке чатов" : "Откроете только вы"), trailing: .toggle(core.isOn(.chatLock))),
                PingoRow(title: "Сессии", subtitle: "Копии, перенос и боты", trailing: .link(""), opens: true),
                PingoRow(title: "Режим призрака", subtitle: "Не в сети, не прочитано, не печатаете", trailing: .link(ghosts == 0 ? "Выключен" : ghosts == PingoCore.Feature.ghost.count ? "Включён" : "Частично"), opens: true),
            ],
            [
                PingoRow(title: "Снег в чате", subtitle: isStill ? "Не падает: на iPhone включено «Уменьшение движения»" : isHot ? "Не падает, пока iPhone не остынет" : "Падает позади сообщений", trailing: .toggle(core.isOn(.chatSnow))),
                PingoRow(title: "Пинго в чате", subtitle: isStill ? "Стоит на месте: включено «Уменьшение движения»" : isHot ? "Стоит на месте, пока iPhone не остынет" : "Ходит над строкой сообщения", trailing: .toggle(core.isOn(.chatPet))),
                PingoRow(title: "Снежки Пинго в чате", subtitle: "Собирает снег над строкой сообщения и кидает его", trailing: .toggle(core.isOn(.petSnow)), isEnabled: core.isOn(.chatPet)),
                PingoRow(title: "Скин Пинго", trailing: .link(PingoSkin.isOn ? "Ваше фото" : "Обычный"), opens: true),
                PingoRow(title: "Скрыть лишние вкладки", trailing: .toggle(tabsHidden)),
                PingoRow(title: "Иконка приложения", trailing: .link(PingoIcon.current.title), opens: true),
                PingoRow(title: "Уровень профиля", trailing: .link(core.level == 0 ? "Настоящий" : "\(core.level)"), opens: true),
                PingoRow(title: "Верификация", trailing: .link(PingoSeal.shown?.title ?? "Выключена"), opens: true),
            ],
            [
                PingoRow(title: "Смена голоса", subtitle: "В звонках, голосовых и кружках", trailing: .toggle(core.isOn(.voice))),
                PingoRow(title: "Голос", trailing: .link((PingoVoice(rawValue: core.voice) ?? .alina).title), opens: true, isEnabled: core.isOn(.voice)),
            ],
            [
                PingoRow(title: "Одноразовые медиа", subtitle: "Остаются у вас после просмотра", trailing: .toggle(core.isOn(.keepOneshot))),
                PingoRow(title: "Истории без ограничений", subtitle: "Можно сохранять и снимать экран. Кроме историй для близких друзей", trailing: .toggle(core.isOn(.keepStories))),
                PingoRow(title: "Без защиты контента", subtitle: "Скриншоты, копирование и пересылка копией там, где это запрещено. Кроме секретных чатов и платных постов", trailing: .toggle(core.isOn(.ignoreProtected))),
            ],
        ]
        if let version = PingoUpdate.found {
            models[0].append(PingoRow(title: "Вышло обновление", trailing: .link("Сборка \(version.build)"), opens: true))
        }
        if PingoBadgeView.hasPlace {
            models[2].append(PingoRow(title: "Плашка на скриншотах", trailing: .link(PingoBadge.current.title), opens: true))
        }
        for heading in self.headings {
            heading.apply(style: self.style)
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
        case (0, 4):
            self.open?(.update)
        case (2, 3):
            self.open?(.skin)
        case (2, 6):
            self.open?(.level)
        case (2, 7):
            self.open?(.seal)
        case (2, 8):
            self.open?(.badge)
        case (3, _):
            self.open?(.voice)
        case (1, 1):
            self.open?(.sessions)
        case (1, _):
            self.open?(.ghost)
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
            NotificationCenter.default.post(name: PingoChatSnow.changed, object: nil)
        case (2, 1):
            self.core.set(.chatPet, on: on)
            NotificationCenter.default.post(name: PingoChatPet.changed, object: nil)
        case (2, 2):
            self.core.set(.petSnow, on: on)
            NotificationCenter.default.post(name: PingoChatPet.changed, object: nil)
        case (3, _):
            PingoVoice.choose(on ? PingoVoice(rawValue: self.core.voice) ?? .alina : nil)
        case (4, 0):
            self.core.set(.keepOneshot, on: on)
        case (4, 1):
            self.core.set(.keepStories, on: on)
        case (4, 2):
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
                y = self.headings[i - 1].place(x: x, y: y + 20, width: width) + 6
            }
            let height = card.layout(width: width)
            card.frame = CGRect(x: x, y: y, width: width, height: height)
            y += height
        }
        return y
    }
}
