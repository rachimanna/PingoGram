import UIKit

/// Shows one screen of ours in the simulator, so a picture of the real thing can be taken.
@main
final class Look: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        var news = (try? Data(contentsOf: Bundle.main.url(forResource: "news", withExtension: "json")!)).flatMap { try? JSONDecoder().decode(PingoUpdate.News.self, from: $0) }
        if let some = news, CommandLine.arguments.contains("long") {
            news = PingoUpdate.News(added: some.added + some.added, fixed: some.fixed + some.fixed + ["Очень длинная строка про то, что удалённые сообщения больше не путаются между аккаунтами"])
        }
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = PingoUpdateScreen(version: PingoUpdate.Version(build: 0, file: URL(string: "https://example.com")!, news: news))
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}
