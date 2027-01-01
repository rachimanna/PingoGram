import PingoGram

/// The page of ghost mode: everything at once, or each trace by itself.
final class PingoGhostSections {
    private weak var page: PingoSectionsPage?
    private let core: PingoCore

    init(page: PingoSectionsPage, core: PingoCore) {
        self.page = page
        self.core = core
        self.fill()
    }

    private func fill() {
        let core = self.core
        func item(_ feature: PingoCore.Feature, _ title: String, _ subtitle: String) -> PingoSectionsPage.Item {
            return PingoSectionsPage.Item(PingoRow(title: title, subtitle: subtitle, trailing: .toggle(core.isOn(feature))), onToggle: { [weak self] on in
                core.set(feature, on: on)
                self?.fill()
            })
        }
        self.page?.sections = [
            PingoSectionsPage.Section(items: [
                PingoSectionsPage.Item(PingoRow(title: "Режим призрака", subtitle: "Включить всё сразу", trailing: .toggle(PingoCore.Feature.ghost.allSatisfy { core.isOn($0) })), onToggle: { [weak self] on in
                    for feature in PingoCore.Feature.ghost {
                        core.set(feature, on: on)
                    }
                    self?.fill()
                }),
            ]),
            PingoSectionsPage.Section(title: "Что не видят другие", items: [
                item(.ghostOnline, "Вы в сети", "Вместо этого видят, когда вы были недавно"),
                item(.ghostRead, "Вы прочитали", "Сообщения, голосовые и одноразовые"),
                item(.ghostTyping, "Вы печатаете", "И записываете голосовое или кружок"),
                item(.ghostStories, "Вы смотрели историю", "Вас нет в списке зрителей"),
                item(.ghostScreenshots, "Вы сделали снимок экрана", "В секретных чатах и на одноразовых фото и видео"),
            ], note: "Когда вы пишете сами, «в сети» может мелькнуть на несколько секунд. Если выключить призрака, прочитанное раньше может отметиться у собеседника."),
        ]
    }
}
