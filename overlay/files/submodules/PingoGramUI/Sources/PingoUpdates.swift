import Display
import UIKit
import AccountContext
import PingoGram

/// Offers a newer PingoGram when the app comes on screen. The phone installs nothing by itself, so the user chooses
/// how they do it.
public final class PingoUpdateOffer: NSObject {
    private static var current: PingoUpdateOffer?
    private weak var navigation: NavigationController?
    private let context: AccountContext

    /// `navigation` is the main screen of the app. Another account's screen takes the place of the last one.
    public static func start(on navigation: NavigationController, context: AccountContext) {
        self.current = PingoUpdateOffer(navigation: navigation, context: context)
    }

    private init(navigation: NavigationController, context: AccountContext) {
        self.navigation = navigation
        self.context = context
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(self.appeared), name: UIApplication.didBecomeActiveNotification, object: nil)
        self.appeared()
    }

    @objc private func appeared() {
        // Not in the first seconds, when the chats are loading.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            guard self != nil, UIApplication.shared.applicationState == .active else {
                return
            }
            PingoUpdate.look { [weak self] version in
                self?.offer(version)
            }
        }
    }

    private func offer(_ version: PingoUpdate.Version) {
        guard let navigation = self.navigation, let window = self.context.sharedContext.mainWindow else {
            return
        }
        let alert = UIAlertController(title: "Вышло обновление PingoGram", message: "Сборка \(version.build). Чаты и настройки останутся, если поставить её поверх этой, тем же способом.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Позже", style: .cancel, handler: { _ in PingoUpdate.later(version) }))
        let update = UIAlertAction(title: "Обновить", style: .default, handler: { [weak navigation, context = self.context] _ in
            PingoUpdate.later(version)
            navigation?.pushViewController(pingoUpdateController(context: context))
        })
        alert.addAction(update)
        alert.preferredAction = update
        window.presentNative(alert)
    }
}

/// What the page of the update shows. A chosen installer that is not on the phone is said so on the page.
final class PingoUpdateSections {
    private weak var page: PingoSectionsPage?
    private var note = "Приложение попросит подтвердить установку. Ставьте поверх, не удаляя PingoGram: тогда чаты останутся."
    private var isCopied = false

    init(page: PingoSectionsPage) {
        self.page = page
        self.fill()
    }

    private func fill() {
        guard let page = self.page else {
            return
        }
        guard let version = PingoUpdate.found else {
            page.sections = [PingoSectionsPage.Section(items: [PingoSectionsPage.Item(PingoRow(title: "У вас последняя сборка", trailing: .none))])]
            return
        }
        let file = version.file
        page.sections = [
            PingoSectionsPage.Section(title: "Через что вы ставите", items: PingoUpdate.Installer.allCases.map { installer in
                PingoSectionsPage.Item(PingoRow(title: installer.title, trailing: .link(""), opens: true), onOpen: { [weak self] in
                    self?.open(installer.link(file), name: installer.title)
                })
            }, note: self.note),
            PingoSectionsPage.Section(title: "Другой способ", items: [
                PingoSectionsPage.Item(PingoRow(title: "Скачать файл", subtitle: "Откройте его в своём приложении для установки", trailing: .link(""), opens: true), onOpen: { [weak self] in
                    self?.open(file, name: "Safari")
                }),
                PingoSectionsPage.Item(PingoRow(title: self.isCopied ? "Ссылка скопирована" : "Скопировать ссылку", subtitle: "Для бота, который подписывает", trailing: .link(""), opens: true), onOpen: { [weak self] in
                    UIPasteboard.general.string = file.absoluteString
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self?.isCopied = true
                    self?.fill()
                }),
            ], note: "Сборка \(version.build)."),
        ]
    }

    private func open(_ link: URL?, name: String) {
        guard let link else {
            return
        }
        UIApplication.shared.open(link, options: [:]) { [weak self] isOpened in
            if !isOpened {
                self?.note = "\(name) на этом iPhone не найден. Выберите другой способ или скачайте файл."
                self?.fill()
            }
        }
    }
}
