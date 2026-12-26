import Foundation

/// Tells when a newer PingoGram is out. Asks GitHub for the list of versions and sends nothing about the user.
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

    private static let list = URL(string: "https://github.com/rachimanna/PingoGram/releases/latest/download/altstore.json")!
    private static let lookedKey = "pingo.update.looked", laterKey = "pingo.update.later", laterBuildKey = "pingo.update.laterBuild"

    /// Newer than this app. Main thread only.
    public private(set) nonisolated(unsafe) static var found: Version?

    static var ownBuild: Int {
        return (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap { Int($0) } ?? Int.max
    }

    /// Looks at most twice a day, and calls back on the main thread only when there is something to offer now.
    public static func look(_ offer: @escaping (Version) -> Void) {
        let defaults = UserDefaults.standard, now = Date().timeIntervalSince1970
        guard abs(now - defaults.double(forKey: self.lookedKey)) > 12 * 3600 else {
            return
        }
        let request = URLRequest(url: self.list, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200, let version = self.newest(data) else {
                return
            }
            DispatchQueue.main.async {
                defaults.set(now, forKey: self.lookedKey)
                guard version.build > self.ownBuild else {
                    return
                }
                self.found = version
                if version.build != defaults.integer(forKey: self.laterBuildKey) || abs(now - defaults.double(forKey: self.laterKey)) > 3 * 24 * 3600 {
                    offer(version)
                }
            }
        }.resume()
    }

    /// Not now: the same build is offered again in three days.
    public static func later(_ version: Version) {
        UserDefaults.standard.set(version.build, forKey: self.laterBuildKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: self.laterKey)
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
              version.downloadURL.absoluteString.hasPrefix("https://github.com/rachimanna/PingoGram/releases/download/") else {
            return nil
        }
        return Version(build: build, file: version.downloadURL, news: version.pingoNews)
    }
}
