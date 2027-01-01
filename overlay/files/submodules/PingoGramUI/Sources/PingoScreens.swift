import Foundation
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import AppBundle
import PingoGram

/// The icon of the PingoGram row in Settings.
public let pingoSettingsIcon: UIImage? = getAppBundle().path(forResource: "pingo-row@3x", ofType: "png").flatMap { UIImage(contentsOfFile: $0) }

/// Posted on the main thread when tabs were hidden or shown.
public let pingoTabsChanged = Notification.Name("PingoTabsChanged")

public func pingoSettingsController(context: AccountContext) -> ViewController {
    return PingoScreen(context: context, kind: .settings)
}

func pingoUpdateController(context: AccountContext) -> ViewController {
    return PingoScreen(context: context, kind: .update)
}

private final class PingoScreen: ViewController {
    enum Kind {
        case settings
        case list(PingoListPage.Kind)
        case icon
        case badge
        case level
        case seal
        case voice
        case update
        case ghost
        case skin
        case sessions(PingoSessions.Kind)
    }

    private let context: AccountContext
    private let kind: Kind
    private var page: PingoPage?
    private var sessions: PingoSessions?
    private var photoPicker: PingoPhotoPicker?
    private var updates: PingoUpdateSections?
    private var ghost: PingoGhostSections?
    private var isDark: Bool
    private var presentationDataDisposable: Disposable?

    init(context: AccountContext, kind: Kind) {
        self.context = context
        self.kind = kind
        self.isDark = context.sharedContext.currentPresentationData.with { $0 }.theme.overallDarkAppearance

        super.init(navigationBarPresentationData: nil)

        // The sky of the photo is dark enough for white by day too.
        self.statusBar.statusBarStyle = .White
        self.presentationDataDisposable = (context.sharedContext.presentationData
        |> deliverOnMainQueue).start(next: { [weak self] presentationData in
            guard let self, self.isDark != presentationData.theme.overallDarkAppearance else {
                return
            }
            self.isDark = presentationData.theme.overallDarkAppearance
            self.page?.setDark(self.isDark)
        })
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.presentationDataDisposable?.dispose()
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        if let core = PingoCore.shared {
            let page: PingoPage
            switch self.kind {
            case .settings:
                let settings = PingoSettingsPage(core: core, isDark: self.isDark)
                settings.open = { [weak self] destination in
                    guard let self, let navigationController = self.navigationController as? NavigationController else {
                        return
                    }
                    let kind: Kind
                    switch destination {
                    case .filterWords:
                        kind = .list(.filterWords)
                    case .replies:
                        kind = .list(.replies)
                    case .icon:
                        kind = .icon
                    case .badge:
                        kind = .badge
                    case .level:
                        kind = .level
                    case .seal:
                        kind = .seal
                    case .voice:
                        kind = .voice
                    case .update:
                        kind = .update
                    case .ghost:
                        kind = .ghost
                    case .skin:
                        kind = .skin
                    case .sessions:
                        kind = .sessions(.main)
                    case .deletedMedia:
                        if let page = self.page as? PingoSettingsPage {
                            PingoDeletedMedia.askToClear(from: page, context: self.context)
                        }
                        return
                    }
                    navigationController.pushViewController(PingoScreen(context: self.context, kind: kind))
                }
                settings.tabsChanged = {
                    NotificationCenter.default.post(name: pingoTabsChanged, object: nil)
                }
                page = settings
            case let .list(kind):
                page = PingoListPage(core: core, kind: kind, isDark: self.isDark)
            case .icon:
                page = PingoIconPage(isDark: self.isDark)
            case .badge:
                page = PingoBadgePage(isDark: self.isDark)
            case .update:
                let sections = PingoSectionsPage(title: "Обновление", isDark: self.isDark)
                self.updates = PingoUpdateSections(page: sections)
                page = sections
            case .ghost:
                let sections = PingoSectionsPage(title: "Режим призрака", isDark: self.isDark)
                self.ghost = PingoGhostSections(page: sections, core: core)
                page = sections
            case .voice:
                page = PingoVoicePage(core: core, isDark: self.isDark)
            case .skin:
                let skin = PingoSkinPage(isDark: self.isDark)
                skin.choose = { [weak self] done in
                    guard let self, let window = self.view.window, var top = window.rootViewController else {
                        return done(nil)
                    }
                    while let next = top.presentedViewController {
                        top = next
                    }
                    let picker = PingoPhotoPicker(done)
                    self.photoPicker = picker
                    picker.show(over: top, isDark: self.isDark)
                }
                page = skin
            case .level:
                let level = PingoLevelPage(core: core, isDark: self.isDark, shape: pingoLevelShape)
                level.changed = {
                    NotificationCenter.default.post(name: pingoOwnProfileChanged, object: nil)
                }
                page = level
            case .seal:
                let seal = PingoSealPage(core: core, isDark: self.isDark)
                seal.changed = {
                    NotificationCenter.default.post(name: pingoOwnProfileChanged, object: nil)
                }
                page = seal
            case let .sessions(kind):
                let sections = PingoSectionsPage(title: kind.title, isDark: self.isDark)
                self.sessions = PingoSessions(context: self.context, kind: kind, page: sections, push: { [weak self] kind in
                    guard let self, let navigationController = self.navigationController as? NavigationController else {
                        return
                    }
                    navigationController.pushViewController(PingoScreen(context: self.context, kind: .sessions(kind)))
                })
                page = sections
            }
            page.onBack = { [weak self] in
                self?.dismiss()
            }
            self.page = page
            self.displayNode.view.addSubview(page)
        }
        self.displayNodeDidLoad()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.page?.setVisible(true)
        self.sessions?.appeared()
        if let settings = self.page as? PingoSettingsPage {
            PingoDeletedMedia.show(on: settings, context: self.context)
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        self.page?.setVisible(false)
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        guard let page = self.page else {
            return
        }
        page.frame = CGRect(origin: .zero, size: layout.size)
        page.update(size: layout.size, insets: UIEdgeInsets(
            top: layout.statusBarHeight ?? layout.intrinsicInsets.top,
            left: layout.safeInsets.left,
            bottom: max(layout.intrinsicInsets.bottom, layout.inputHeight ?? 0.0),
            right: layout.safeInsets.right
        ))
    }
}

/// The system's own list of photos. It gives the app only the chosen one, so it needs no permission.
private final class PingoPhotoPicker: NSObject, PHPickerViewControllerDelegate {
    private let done: (Result<Data, Error>?) -> Void

    init(_ done: @escaping (Result<Data, Error>?) -> Void) {
        self.done = done
        super.init()
    }

    func show(over controller: UIViewController, isDark: Bool) {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        // Any kind the phone can show, as it is.
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        picker.overrideUserInterfaceStyle = isDark ? .dark : .light
        controller.present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let photo = results.first?.itemProvider else {
            return self.done(nil)
        }
        let done = self.done
        photo.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
            DispatchQueue.main.async {
                done(data.map { .success($0) } ?? .failure(error ?? CocoaError(.fileReadUnknown)))
            }
        }
    }
}
