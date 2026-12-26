import Foundation
import UIKit
import UniformTypeIdentifiers
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import PingoGram

private extension PingoSession {
    init(_ data: AccountBackupData, peer: EnginePeer?) {
        var keys = data.additionalDatacenterKeys.mapValues { $0.key }
        keys[data.masterDatacenterId] = data.masterDatacenterKey
        self.init(datacenter: data.masterDatacenterId, user: EnginePeer.Id(data.peerId).id._internalGetInt64Value(), keys: keys)
        self.isBot = data.isBot == true
        if case let .user(user) = peer {
            self.name = [user.firstName, user.lastName].compactMap { $0 }.joined(separator: " ")
            self.username = user.addressName
            self.phone = user.phone
            self.isBot = self.isBot || user.botInfo != nil
        }
    }

    var peerId: EnginePeer.Id {
        return EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(self.user))
    }

    var backup: AccountBackupData? {
        guard let key = self.keys[self.datacenter] else {
            return nil
        }
        var others: [Int32: AccountBackupData.DatacenterKey] = [:]
        for (id, key) in self.keys where id != self.datacenter {
            others[id] = AccountBackupData.DatacenterKey(id: id, keyId: PingoSession.keyId(key), key: key)
        }
        return AccountBackupData(masterDatacenterId: self.datacenter, peerId: self.peerId.toInt64(), masterDatacenterKey: key, masterDatacenterKeyId: PingoSession.keyId(key), notificationEncryptionKeyId: nil, notificationEncryptionKey: nil, additionalDatacenterKeys: others, isBot: self.isBot ? true : nil)
    }

    var title: String {
        return self.name.isEmpty ? self.username.map { "@" + $0 } ?? "Аккаунт \(self.user)" : self.name
    }
}

/// The logins of all open accounts.
private func openSessions(_ sharedContext: SharedAccountContext) -> Signal<[PingoSession], NoError> {
    return sharedContext.activeAccountsWithInfo
    |> mapToSignal { _, accounts -> Signal<[PingoSession], NoError> in
        return combineLatest(accounts.filter { !$0.account.testingEnvironment }.map { info -> Signal<PingoSession?, NoError> in
            return pingoAccountKeys(account: info.account)
            |> map { data -> PingoSession? in
                return data.map { PingoSession($0, peer: info.peer) }
            }
        })
        |> map { $0.compactMap { $0 } }
    }
    |> distinctUntilChanged
}

/// After the app was removed and installed again there are no accounts, but the Keychain still has their copies.
public func pingoRestoreAccounts(accountManager: AccountManager<TelegramAccountManagerTypes>) {
    guard accountManager._internalAccountRecordsSync().records.isEmpty else {
        return
    }
    let copies = PingoVault.all()
    guard !copies.isEmpty else {
        return
    }
    let _ = pingoAddAccounts(accountManager: accountManager, sessions: copies.compactMap { $0.backup }, onlyWhenEmpty: true).startStandalone(next: { id in
        if id != nil {
            PingoCore.shared?.set(.sessionCopies, on: true)
        }
    })
}

/// Keeps the copies equal to what is open and helps accounts that were opened by their keys. Runs as long as the app.
public func pingoWatchAccounts(sharedContext: SharedAccountContext) {
    let _ = openSessions(sharedContext).startStandalone(next: { sessions in
        if PingoCore.shared?.isOn(.sessionCopies) == true {
            sessions.forEach { PingoVault.save($0) }
        }
    })
    // An account that was logged out has a dead login: its copy goes too.
    let known = Atomic<Set<Int64>>(value: [])
    let _ = sharedContext.accountManager.accountRecords().startStandalone(next: { view in
        var open = Set<Int64>()
        for record in view.records {
            var user: Int64?
            var isLoggedOut = false
            for attribute in record.attributes {
                if case let .backupData(backup) = attribute {
                    user = backup.data?.peerId
                } else if case .loggedOut = attribute {
                    isLoggedOut = true
                }
            }
            if let user, !isLoggedOut {
                open.insert(user)
            }
        }
        for user in known.swap(open).subtracting(open) {
            PingoVault.remove(EnginePeer.Id(user).id._internalGetInt64Value())
        }
    })
    let seen = Atomic<Set<AccountRecordId>>(value: [])
    let _ = sharedContext.activeAccountContexts.startStandalone(next: { _, accounts, _ in
        for (id, context, _) in accounts {
            let isNew = !seen.with { $0.contains(id) }
            if isNew {
                let _ = seen.modify { $0.union([id]) }
                let _ = pingoLoadOwnPeer(account: context.account).startStandalone()
                PingoKeptMedia.restore(context.account)
            }
        }
    })
}

/// Everything behind the row "Сессии": fills the pages and does what their rows say.
final class PingoSessions: NSObject, UIDocumentPickerDelegate {
    enum Kind {
        case main
        case copies
        case bots
        case export

        var title: String {
            switch self {
            case .main: return "Сессии"
            case .copies: return "Копии аккаунтов"
            case .bots: return "Войти как бот"
            case .export: return "Сохранить в файл"
            }
        }
    }

    private let context: AccountContext
    private let kind: Kind
    private weak var page: PingoSectionsPage?
    private let push: (Kind) -> Void
    private let sessionsDisposable = MetaDisposable()
    private let workDisposable = MetaDisposable()

    /// Open now. The keys in here never leave this object except into a file the user asked for.
    private var open: [PingoSession] = []
    private var bots: [EnginePeer]?
    private var left = Set<Int64>()
    /// What is going on, shown instead of the usual note.
    private var status: String?
    private var isBusy = false

    init(context: AccountContext, kind: Kind, page: PingoSectionsPage, push: @escaping (Kind) -> Void) {
        self.context = context
        self.kind = kind
        self.page = page
        self.push = push
        super.init()
        self.sessionsDisposable.set((openSessions(context.sharedContext)
        |> deliverOnMainQueue).start(next: { [weak self] sessions in
            self?.open = sessions
            self?.update()
        }))
        if kind == .bots {
            self.workDisposable.set((pingoOwnBots(account: context.account)
            |> deliverOnMainQueue).start(next: { [weak self] bots in
                self?.bots = bots
                self?.update()
            }))
        }
        self.update()
    }

    deinit {
        self.sessionsDisposable.dispose()
        self.workDisposable.dispose()
    }

    /// The page is on screen again: another one could have changed the copies.
    func appeared() {
        self.update()
    }

    private func say(_ status: String?, isBusy: Bool = false) {
        self.status = status
        self.isBusy = isBusy
        self.update()
    }

    // MARK: Pages

    private func update() {
        guard let page = self.page else {
            return
        }
        switch self.kind {
        case .main: page.sections = self.main()
        case .copies: page.sections = self.copies()
        case .bots: page.sections = self.botList()
        case .export: page.sections = self.export()
        }
    }

    private func main() -> [PingoSectionsPage.Section] {
        let isOn = PingoCore.shared?.isOn(.sessionCopies) == true
        return [
            PingoSectionsPage.Section(title: "Копия в телефоне", items: [
                PingoSectionsPage.Item(PingoRow(title: "Сохранять аккаунты", subtitle: "Если переустановите приложение, код вводить не придётся", trailing: .toggle(isOn)), onToggle: { [weak self] on in
                    self?.setCopies(on)
                }),
                PingoSectionsPage.Item(PingoRow(title: "Сохранённые аккаунты", trailing: .link("\(PingoVault.all().count)"), opens: true), onOpen: { [weak self] in
                    self?.push(.copies)
                }),
            ], note: "Работает, если подписать приложение тем же сертификатом."),
            PingoSectionsPage.Section(title: "Перенос", items: [
                PingoSectionsPage.Item(PingoRow(title: "Войти по файлу", subtitle: "session, tdata или архив", trailing: .link(""), opens: true, isEnabled: !self.isBusy), onOpen: { [weak self] in
                    self?.pickFiles()
                }),
                PingoSectionsPage.Item(PingoRow(title: "Сохранить в файл", subtitle: "Архив с .session и .json", trailing: .link(""), opens: true), onOpen: { [weak self] in
                    self?.push(.export)
                }),
            ], note: self.status ?? "С таким файлом в аккаунт войдёт любой. Никому его не отправляйте."),
            PingoSectionsPage.Section(title: "Боты", items: [
                PingoSectionsPage.Item(PingoRow(title: "Войти как бот", subtitle: "Читать его чаты и отвечать", trailing: .link(""), opens: true), onOpen: { [weak self] in
                    self?.push(.bots)
                }),
            ]),
        ]
    }

    private func copies() -> [PingoSectionsPage.Section] {
        let copies = PingoVault.all(), open = Set(self.open.map { $0.user })
        guard !copies.isEmpty else {
            return [PingoSectionsPage.Section(note: self.status ?? "Копий пока нет. Включите «Сохранять аккаунты» на прошлой странице.")]
        }
        return [PingoSectionsPage.Section(title: "Сохранены в телефоне", items: copies.map { copy in
            let isOpen = open.contains(copy.user)
            return PingoSectionsPage.Item(PingoRow(title: copy.title, subtitle: isOpen ? "Открыт сейчас" : "Нажмите, чтобы войти", trailing: isOpen ? .none : .delete, opens: !isOpen), onOpen: { [weak self] in
                self?.add([copy])
            }, onDelete: { [weak self] in
                PingoVault.remove(copy.user)
                self?.update()
            })
        }, note: self.status ?? "Удаление убирает только копию. Сам аккаунт останется.")]
    }

    private func export() -> [PingoSectionsPage.Section] {
        return [
            PingoSectionsPage.Section(title: "Какие аккаунты", items: self.open.map { session in
                PingoSectionsPage.Item(PingoRow(title: session.title, subtitle: session.isBot ? "Бот" : nil, trailing: .toggle(!self.left.contains(session.user))), onToggle: { [weak self] on in
                    if on {
                        self?.left.remove(session.user)
                    } else {
                        self?.left.insert(session.user)
                    }
                    self?.update()
                })
            }, note: "С таким файлом в аккаунт войдёт любой. Никому его не отправляйте."),
            PingoSectionsPage.Section(items: [
                PingoSectionsPage.Item(PingoRow(title: "Сохранить архив", trailing: .link(""), opens: true, isEnabled: self.open.contains { !self.left.contains($0.user) }), onOpen: { [weak self] in
                    self?.saveFile()
                }),
            ], note: self.status ?? "Не открывайте один аккаунт из файла на двух устройствах сразу: Telegram может закрыть этот вход."),
        ]
    }

    private func botList() -> [PingoSectionsPage.Section] {
        let open = Set(self.open.map { $0.peerId })
        let items = (self.bots ?? []).compactMap { bot -> PingoSectionsPage.Item? in
            guard case let .user(user) = bot, let username = user.addressName else {
                return nil
            }
            let isOpen = open.contains(user.id)
            return PingoSectionsPage.Item(PingoRow(title: user.firstName ?? username, subtitle: "@" + username, trailing: .link(isOpen ? "Открыт" : "Войти"), opens: !isOpen, isEnabled: !isOpen && !self.isBusy), onOpen: { [weak self] in
                self?.enter(bot: user.id, username: username)
            })
        }
        let hint = self.bots == nil ? "Загружаю список ботов…" : items.isEmpty ? "У этого аккаунта нет своих ботов. Токен другого бота можно ввести ниже." : "Токен подставится сам: PingoGram спросит его у BotFather."
        return [
            PingoSectionsPage.Section(title: "Ваши боты", items: items, note: self.status ?? hint),
            PingoSectionsPage.Section(items: [
                PingoSectionsPage.Item(PingoRow(title: "Ввести токен вручную", trailing: .link(""), opens: true, isEnabled: !self.isBusy), onOpen: { [weak self] in
                    self?.askToken()
                }),
            ], note: "Старые чаты бота могут не появиться: Telegram не отдаёт их список ботам. Новые сообщения будут приходить."),
        ]
    }

    // MARK: Copies

    private func setCopies(_ on: Bool) {
        if on {
            let isSaved = !self.open.isEmpty && self.open.allSatisfy { PingoVault.save($0) }
            PingoCore.shared?.set(.sessionCopies, on: isSaved)
            if !isSaved {
                self.alert("Не получилось", "Телефон не дал сохранить копию. Так бывает с некоторыми способами подписи.")
            }
        } else {
            PingoCore.shared?.set(.sessionCopies, on: false)
            PingoVault.removeAll()
        }
        self.update()
    }

    /// Opens accounts; Telegram then switches to the first of them by itself.
    private func add(_ sessions: [PingoSession]) {
        self.workDisposable.set((pingoAddAccounts(accountManager: self.context.sharedContext.accountManager, sessions: sessions.compactMap { $0.backup }, onlyWhenEmpty: false)
        |> deliverOnMainQueue).start(next: { [weak self] id in
            self?.say(id == nil ? "Этот аккаунт уже открыт." : nil)
        }))
    }

    // MARK: Files

    private func pickFiles() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item, .folder], asCopy: false)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        self.present(picker)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        self.read(urls, passcode: "")
    }

    private func read(_ urls: [URL], passcode: String) {
        self.say("Читаю файл…", isBusy: true)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try PingoSessionFiles.read(urls, passcode: passcode) }
            DispatchQueue.main.async {
                guard let self else {
                    return
                }
                self.say(nil)
                switch result {
                case let .success(sessions):
                    self.add(sessions)
                case let .failure(error):
                    switch error as? PingoSessionFiles.Failure {
                    case .locked:
                        self.ask("Папка под паролем", passcode.isEmpty ? "Введите код-пароль Telegram на компьютере." : "Пароль не подошёл. Попробуйте ещё раз.", isSecret: true) { [weak self] in
                            self?.read(urls, passcode: $0)
                        }
                    case .needsDetails:
                        self.alert("Нужен ещё файл", "Рядом с .session должен быть файл .json. Выберите оба сразу.")
                    case .notFound, nil:
                        self.alert("Аккаунтов не нашлось", "Подойдут файл .session, папка tdata или ZIP-архив с ними.")
                    }
                }
            }
        }
    }

    private func saveFile() {
        PingoFaceID.ask("Сохранить вход в аккаунты в файл") { [weak self] answer in
            guard let self, answer != .refused else {
                return
            }
            guard answer == .allowed else {
                self.alert("Не получилось", "Сначала включите на iPhone код-пароль или Face ID.")
                return
            }
            let folder = NSTemporaryDirectory() + "pingo-export-\(UUID().uuidString)"
            let url = URL(fileURLWithPath: folder + "/PingoGram.zip")
            guard let archive = PingoSessionFiles.archive(self.open.filter { !self.left.contains($0.user) }),
                  (try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)) != nil,
                  (try? archive.write(to: url, options: .completeFileProtection)) != nil else {
                try? FileManager.default.removeItem(atPath: folder)
                self.alert("Не получилось", "Архив не записался. Проверьте, есть ли место в телефоне.")
                return
            }
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.completionWithItemsHandler = { _, _, _, _ in
                try? FileManager.default.removeItem(atPath: folder)
            }
            self.present(sheet)
        }
    }

    // MARK: Bots

    private func askToken() {
        self.ask("Токен бота", "Его выдаёт BotFather.", isSecret: false) { [weak self] token in
            self?.enter(token: .single(token))
        }
    }

    private func enter(bot: EnginePeer.Id, username: String) {
        self.enter(token: pingoBotToken(account: self.context.account, botId: bot, username: username))
    }

    private func enter(token: Signal<String, PingoBotError>) {
        self.say("Вхожу. Это займёт до минуты…", isBusy: true)
        let accountManager = self.context.sharedContext.accountManager, arguments = self.context.sharedContext.networkArguments
        self.workDisposable.set((token
        |> mapToSignal { token -> Signal<AccountBackupData, PingoBotError> in
            return pingoBotSession(accountManager: accountManager, networkArguments: arguments, token: token)
        }
        |> deliverOnMainQueue).start(next: { [weak self] data in
            // Later: this very signal must not be stopped from inside itself.
            DispatchQueue.main.async {
                self?.add([PingoSession(data, peer: nil)])
            }
        }, error: { [weak self] error in
            guard let self else {
                return
            }
            switch error {
            case .invalidToken:
                self.say("Токен не подошёл. Проверьте, что он скопирован целиком.")
            case .limitExceeded:
                self.say("Слишком много попыток. Telegram просит подождать.")
            case .noToken:
                self.say("BotFather не прислал токен. Введите его вручную.")
            case .generic:
                self.say("Не получилось войти. Проверьте интернет и попробуйте ещё раз.")
            }
        }))
    }

    // MARK: Windows

    private func present(_ controller: UIViewController) {
        if let sheet = controller.popoverPresentationController, let view = self.page {
            sheet.sourceView = view
            sheet.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            sheet.permittedArrowDirections = []
        }
        self.context.sharedContext.mainWindow?.presentNative(controller)
    }

    private func alert(_ title: String, _ text: String) {
        let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Понятно", style: .default))
        self.present(alert)
    }

    private func ask(_ title: String, _ text: String, isSecret: Bool, _ done: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
        alert.addTextField { field in
            field.isSecureTextEntry = isSecret
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Готово", style: .default) { [weak alert] _ in
            let answer = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !answer.isEmpty {
                done(answer)
            }
        })
        self.present(alert)
    }
}

/// The space photos and videos of deleted messages take in this account, and the button that frees it.
enum PingoDeletedMedia {
    private static func others(_ context: AccountContext) -> Signal<[Account], NoError> {
        return context.sharedContext.activeAccountContexts
        |> take(1)
        |> map { _, accounts, _ in
            return accounts.map { $0.1.account }.filter { $0.id != context.account.id }
        }
        |> deliverOnMainQueue
    }

    static func show(on page: PingoSettingsPage, context: AccountContext) {
        let account = context.account
        DispatchQueue.global(qos: .userInitiated).async { [weak page] in
            let size = PingoKeptMedia.size(account)
            DispatchQueue.main.async {
                page?.deletedMedia = size == 0 ? "Пусто" : ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            }
        }
    }

    static func askToClear(from page: PingoSettingsPage, context: AccountContext) {
        let _ = self.others(context).startStandalone(next: { [weak page] others in
            guard let page, page.deletedMedia != "Пусто" || !others.isEmpty else {
                return
            }
            let alert = UIAlertController(title: "Удалить фото и видео удалённых сообщений?", message: "Одноразовые фото, видео и голосовые, которые вы сохранили, удалятся тоже. Вернуть их будет нельзя. Сами сообщения и их текст останутся.", preferredStyle: .alert)
            let clear = { [weak page] (accounts: [Account]) in
                DispatchQueue.global(qos: .userInitiated).async { [weak page] in
                    // Every account gets its turn, even after one that did not work out.
                    let isCleared = accounts.map { PingoKeptMedia.clear($0) }.allSatisfy { $0 }
                    DispatchQueue.main.async {
                        if let page {
                            self.show(on: page, context: context)
                        }
                        if !isCleared {
                            let alert = UIAlertController(title: "Удалилось не всё", message: "iPhone не дал удалить часть файлов. Откройте PingoGram заново и попробуйте ещё раз.", preferredStyle: .alert)
                            alert.addAction(UIAlertAction(title: "Понятно", style: .cancel))
                            context.sharedContext.mainWindow?.presentNative(alert)
                        }
                    }
                }
            }
            alert.addAction(UIAlertAction(title: others.isEmpty ? "Удалить" : "Удалить в этом аккаунте", style: .destructive) { _ in clear([context.account]) })
            if !others.isEmpty {
                alert.addAction(UIAlertAction(title: "Удалить во всех аккаунтах", style: .destructive) { _ in clear([context.account] + others) })
            }
            alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
            context.sharedContext.mainWindow?.presentNative(alert)
        })
    }
}
