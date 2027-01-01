import Foundation

/// Tells when a newer PingoGram is out. Asks the site for the list of versions and sends nothing about the user.
public enum PingoUpdate {
    /// An app that can install files, and how it takes a link.
    public enum Installer: CaseIterable, Sendable {
        case eSign
        case scarlet
        case altStore
        case sideStore
        case trollStore

        public var title: String {
            switch self {
            case .eSign: return "ESign"
            case .scarlet: return "Scarlet"
            case .altStore: return "AltStore"
            case .sideStore: return "SideStore"
            case .trollStore: return "TrollStore"
            }
        }

        public func link(_ file: URL) -> URL? {
            let start: String
            switch self {
            case .eSign: start = "esign://install?url="
            case .scarlet: start = "scarlet://install="
            case .altStore: start = "altstore://install?url="
            case .sideStore: start = "sidestore://install?url="
            case .trollStore: start = "apple-magnifier://install?url="
            }
            return URL(string: start + file.absoluteString)
        }
    }

    public struct Version: Sendable {
        public let build: Int
        public let file: URL
        public let news: News?

        /// Where people get the file.
        public var page: URL {
            return URL(string: PingoUpdate.site + "#install")!
        }
    }

    /// What a build brings, from `news.json`.
    public struct News: Decodable, Sendable {
        /// `icon` is a name of Apple's, or "ghost".
        struct Added: Decodable, Sendable {
            let icon: String
            let title: String
            let text: String
        }

        /// What was fixed in one part of the app.
        struct Fixed: Decodable, Sendable {
            let about: String
            let what: [String]
        }

        let added: [Added]
        let fixed: [Fixed]
    }

    static let site = "https://pingogram.github.io/"
    private static let releases = "https://github.com/pingogram/pingogram.github.io/releases/"
    /// Every build comes with its list. The second one is for when GitHub is down.
    private static let lists = [releases + "latest/download/altstore.json", site + "altstore.json"].compactMap { URL(string: $0) }
    private static let lookedKey = "pingo.update.looked", laterKey = "pingo.update.later", laterBuildKey = "pingo.update.laterBuild"
    private static let knownKey = "pingo.update.known", remindedKey = "pingo.update.reminded"

    /// Newer than this app. Main thread only. It is remembered, so Pingo knows about it right after a launch too.
    public private(set) nonisolated(unsafe) static var found: Version? = {
        guard let data = UserDefaults.standard.data(forKey: knownKey) else {
            return nil
        }
        if let version = newest(data), version.build > ownBuild {
            return version
        }
        UserDefaults.standard.removeObject(forKey: knownKey)
        return nil
    }()

    /// Opens the window about the update. The app sets this. Main thread only.
    public nonisolated(unsafe) static var show: (() -> Void)?

    static var ownBuild: Int {
        return (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap { Int($0) } ?? Int.max
    }

    /// Whether this run of the app has looked already.
    private nonisolated(unsafe) static var hasLooked = false

    /// Looks at every launch, and then when the app comes back on screen, but not more than once in ten minutes: a
    /// build can come out an hour after the last one. Calls back on the main thread only when there is something to
    /// offer now.
    public static func look(_ offer: @escaping (Version) -> Void) {
        let defaults = UserDefaults.standard, now = Date().timeIntervalSince1970
        guard !self.hasLooked || abs(now - defaults.double(forKey: self.lookedKey)) > 600 else {
            return
        }
        self.hasLooked = true
        self.ask(self.lists[...]) { data, version in
            defaults.set(now, forKey: self.lookedKey)
            guard version.build > self.ownBuild else {
                self.found = nil
                defaults.removeObject(forKey: self.knownKey)
                return
            }
            self.found = version
            defaults.set(data, forKey: self.knownKey)
            // After "Later" Pingo in the chat reminds of it. Without him the window comes again the next day.
            let isPutOff = version.build == defaults.integer(forKey: self.laterBuildKey)
            if !isPutOff || (PingoCore.shared?.isOn(.chatPet) != true && abs(now - defaults.double(forKey: self.laterKey)) > 24 * 3600) {
                offer(version)
            }
        }
    }

    /// The next address is asked when one does not answer or knows of nothing newer. `done` comes on the main thread.
    private static func ask(_ lists: ArraySlice<URL>, _ done: @escaping (Data, Version) -> Void) {
        guard let list = lists.first else {
            return
        }
        let request = URLRequest(url: list, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200, let version = self.newest(data), version.build > self.ownBuild || lists.count == 1 else {
                self.ask(lists.dropFirst(), done)
                return
            }
            DispatchQueue.main.async {
                done(data, version)
            }
        }.resume()
    }

    /// Not now: Pingo reminds of it later.
    public static func later(_ version: Version) {
        let now = Date().timeIntervalSince1970
        UserDefaults.standard.set(version.build, forKey: self.laterBuildKey)
        UserDefaults.standard.set(now, forKey: self.laterKey)
        UserDefaults.standard.set(now, forKey: self.remindedKey)
    }

    /// Whether Pingo should speak of the update now: after "Later", and then not more than once in three hours.
    static func takeReminder() -> Bool {
        let defaults = UserDefaults.standard, now = Date().timeIntervalSince1970
        guard let version = self.found, version.build == defaults.integer(forKey: self.laterBuildKey), abs(now - defaults.double(forKey: self.remindedKey)) > 3 * 3600 else {
            return false
        }
        defaults.set(now, forKey: self.remindedKey)
        return true
    }

    static func newest(_ data: Data) -> Version? {
        struct List: Decodable {
            struct App: Decodable {
                struct Version: Decodable {
                    let buildVersion: String
                    let downloadURL: URL
                    let pingoNews: News?
                }
                let versions: [Version]
            }
            let apps: [App]
        }
        guard let version = (try? JSONDecoder().decode(List.self, from: data))?.apps.first?.versions.first, let build = Int(version.buildVersion),
              version.downloadURL.absoluteString.hasPrefix(self.releases + "download/") else {
            return nil
        }
        return Version(build: build, file: version.downloadURL, news: version.pingoNews)
    }
}
