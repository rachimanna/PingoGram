import UIKit

/// Shows one screen of ours in the simulator, so a picture of the real thing can be taken.
@main
final class Look: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        var news = (try? Data(contentsOf: Bundle.main.url(forResource: "news", withExtension: "json")!)).flatMap { try? JSONDecoder().decode(PingoUpdate.News.self, from: $0) }
        let isShort = CommandLine.arguments.contains("short"), isDown = CommandLine.arguments.contains("down")
        if isShort {
            news = nil
        }
        let window = UIWindow(frame: UIScreen.main.bounds)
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
        }
        return true
    }

    private func scroll(in view: UIView) {
        if let scroll = view as? UIScrollView {
            scroll.contentOffset.y = scroll.contentSize.height - scroll.bounds.height
        }
        view.subviews.forEach(self.scroll)
    }
}
