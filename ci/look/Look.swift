import UIKit

/// Shows one screen of ours in the simulator, so a picture of the real thing can be taken.
@main
final class Look: UIResponder, UIApplicationDelegate {}

@objc(LookScene)
final class LookScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else {
            return
        }
        var news = (try? Data(contentsOf: Bundle.main.url(forResource: "news", withExtension: "json")!)).flatMap { try? JSONDecoder().decode(PingoUpdate.News.self, from: $0) }
        let isShort = CommandLine.arguments.contains("short"), isDown = CommandLine.arguments.contains("down")
        if isShort {
            news = nil
        }
        if let kind = ["skin", "home", "more", "voice", "seal", "icon"].first(where: CommandLine.arguments.contains) {
            self.showPage(kind, in: scene)
            return
        }
        if CommandLine.arguments.contains("pet") {
            self.showPet(in: scene)
            return
        }
        let window = UIWindow(windowScene: scene)
        let screen = PingoUpdateScreen(version: PingoUpdate.Version(build: 0, file: URL(string: "https://example.com")!, news: news))
        let below = UIViewController()
        below.view.backgroundColor = .systemBackground
        window.rootViewController = below
        window.makeKeyAndVisible()
        self.window = window
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            below.present(screen, animated: true)
        }
        if isDown {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                self.scroll(in: screen.view)
            }
        }    }

    /// Our settings, or the page of skins with a figure on.
    private func showPage(_ kind: String, in scene: UIWindowScene) {
        guard let core = PingoCore.start(directory: NSTemporaryDirectory()) else {
            return
        }
        let window = UIWindow(windowScene: scene), screen = UIViewController()
        window.rootViewController = screen
        window.makeKeyAndVisible()
        self.window = window
        let show = {
            let isDark = screen.traitCollection.userInterfaceStyle == .dark
            for feature in [PingoCore.Feature.keepDeleted, .chatSnow, .petSnow, .voice, .keepOneshot, .keepStories, .ignoreProtected, .chatLock, .verification] {
                core.set(feature, on: true)
            }
            let page: PingoPage
            switch kind {
            case "skin":
                page = PingoSkinPage(isDark: isDark)
            case "voice":
                page = PingoVoicePage(core: core, isDark: isDark)
            case "seal":
                page = PingoSealPage(core: core, isDark: isDark)
            case "icon":
                page = PingoIconPage(isDark: isDark)
            default:
                page = PingoSettingsPage(core: core, isDark: isDark)
            }
            page.frame = window.bounds
            screen.view.addSubview(page)
            page.update(size: window.bounds.size, insets: window.safeAreaInsets)
            page.setVisible(true)
            if kind == "more" {
                self.scroll(in: page)
            }
        }
        guard kind == "skin", let figure = Bundle.main.url(forResource: "figure", withExtension: "png").flatMap({ try? Data(contentsOf: $0) }) else {
            PingoSkin.takeOff()
            return show()
        }
        PingoSkin.put(on: figure) { failure in
            print("skin", failure.map { "\($0)" } ?? "on")
            MainActor.assumeIsolated(show)
        }
    }

    /// Pingo over a message field, asking for the update that was put off.
    private func showPet(in scene: UIWindowScene) {
        let version = #"{"apps":[{"versions":[{"buildVersion":"99","downloadURL":"https://github.com/pingogram/pingogram.github.io/releases/download/build-99/PingoGram.ipa"}]}]}"#
        UserDefaults.standard.set(Data(version.utf8), forKey: "pingo.update.known")
        UserDefaults.standard.set(99, forKey: "pingo.update.laterBuild")
        UserDefaults.standard.set(0, forKey: "pingo.update.reminded")
        _ = PingoCore.start(directory: NSTemporaryDirectory())
        let window = UIWindow(windowScene: scene), screen = UIViewController()
        screen.view.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.07, alpha: 1) : UIColor(red: 0.8, green: 0.87, blue: 0.79, alpha: 1) }
        window.rootViewController = screen
        window.makeKeyAndVisible()
        self.window = window
        let bounds = window.bounds
        let field = UIView(frame: CGRect(x: 56, y: bounds.height - 90, width: bounds.width - 112, height: 40))
        field.backgroundColor = .secondarySystemBackground
        field.layer.cornerRadius = 20
        let pet = PingoChatPet()
        pet.frame = CGRect(x: field.frame.minX + 8, y: field.frame.minY - PingoChatPet.height, width: field.frame.width - 16, height: PingoChatPet.height)
        screen.view.addSubview(pet)
        screen.view.addSubview(field)
        pet.update(width: pet.frame.width, isBusy: false)
        let isFound = pet.hitTest(CGPoint(x: pet.bounds.width - 35, y: 30), with: nil) === pet, isFree = pet.hitTest(CGPoint(x: 5, y: 30), with: nil) == nil
        let words = UILabel(frame: CGRect(x: 20, y: 120, width: bounds.width - 40, height: 60))
        words.numberOfLines = 0
        words.text = "Нажатие на Пинго ловится: \(isFound). Рядом с ним свободно: \(isFree)"
        screen.view.addSubview(words)
    }

    private func scroll(in view: UIView) {
        if let scroll = view as? UIScrollView {
            scroll.contentOffset.y = scroll.contentSize.height - scroll.bounds.height
        }
        view.subviews.forEach(self.scroll)
    }
}
