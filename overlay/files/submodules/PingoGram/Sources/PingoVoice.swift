import Foundation
import PingoCoreC
#if canImport(UIKit)
import UIKit
#endif

/// Whom the microphone can sound like. The numbers are kept in the settings file.
public enum PingoVoice: UInt32, CaseIterable, Sendable {
    case alina, vera, sonya, maxim, boris, timur, malysh, babushka, dedushka, geliy, monstr, demon, robot, prishelec, racia, anime

    /// As the list shows them.
    static let groups: [(title: String, voices: [PingoVoice])] = [
        ("Женские", [.alina, .vera, .sonya]),
        ("Мужские", [.maxim, .boris, .timur]),
        ("Дети и пожилые", [.malysh, .babushka, .dedushka]),
        ("Персонажи", [.anime, .geliy, .monstr, .demon, .robot, .prishelec, .racia]),
    ]

    public var title: String {
        switch self {
        case .alina: return "Алина"
        case .vera: return "Вера"
        case .sonya: return "Соня"
        case .maxim: return "Максим"
        case .boris: return "Борис"
        case .timur: return "Тимур"
        case .malysh: return "Малыш"
        case .babushka: return "Бабушка"
        case .dedushka: return "Дедушка"
        case .geliy: return "Гелий"
        case .monstr: return "Монстр"
        case .demon: return "Демон"
        case .robot: return "Робот"
        case .prishelec: return "Пришелец"
        case .racia: return "Рация"
        case .anime: return "Аниме"
        }
    }

    var hint: String {
        switch self {
        case .alina: return "мягкий"
        case .vera: return "низкий"
        case .sonya: return "звонкий"
        case .maxim: return "ровный"
        case .boris: return "бас"
        case .timur: return "молодой"
        case .malysh: return "тонкий"
        case .babushka: return "с дрожью"
        case .dedushka: return "неторопливый"
        case .geliy: return "как из шарика"
        case .monstr: return "рычит"
        case .demon: return "два голоса сразу"
        case .robot: return "на одной ноте"
        case .prishelec: return "плавает"
        case .racia: return "с помехами"
        case .anime: return "звонкая девочка"
        }
    }

    /// The short recording in the app.
    var sample: String {
        return "pingo-voice-\(self)"
    }

    /// The one in use, nil while the user speaks as themselves.
    public static var current: PingoVoice? {
        guard let core = PingoCore.shared, core.isOn(.voice) else {
            return nil
        }
        return PingoVoice(rawValue: core.voice) ?? .alina
    }

    /// Chooses a voice everywhere at once, also in a call that is going on; nil is the user's own.
    public static func choose(_ voice: PingoVoice?) {
        guard let core = PingoCore.shared else {
            return
        }
        if let voice {
            core.voice = voice.rawValue
        }
        core.set(.voice, on: voice != nil)
        PingoVoiceCall.refresh()
        if let voice, pingo_voice_needs_network(voice.rawValue) {
            PingoVoiceNet.shared.warm()
        }
    }
}

/// How the user themselves sounds, 256 numbers learned from two seconds of speech. They never leave the phone.
enum PingoVoiceMe {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var known: [Float]?
    private nonisolated(unsafe) static var isRead = false

    private static var file: URL {
        return URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/PingoGram-settings/voice.me")
    }

    static var numbers: [Float]? {
        self.lock.lock()
        defer { self.lock.unlock() }
        if !self.isRead {
            self.isRead = true
            if let data = try? Data(contentsOf: self.file), data.count == 1024 {
                self.known = data.withUnsafeBytes { bytes in (0 ..< 256).map { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) } }
            }
        }
        return self.known
    }

    static func keep(_ who: UnsafePointer<Float>) {
        let numbers = Array(UnsafeBufferPointer(start: who, count: 256))
        self.lock.lock()
        self.known = numbers
        self.isRead = true
        self.lock.unlock()
        let data = numbers.withUnsafeBytes { Data($0) }
        DispatchQueue.global(qos: .utility).async {
            do {
                try FileManager.default.createDirectory(at: self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: self.file, options: .atomic)
            } catch {
                NSLog("PingoGram: could not keep how the user sounds, \(error)")
            }
        }
    }
}

/// Changes the voice of one recording. What went in comes out just as long, a little later.
public final class PingoVoiceRecorder {
    private let voice: PingoVoice
    private let higher: Float
    private let rate: Double
    private var engine: OpaquePointer?
    private var usesNetwork = false
    /// What was said while the networks were loading. The engine is made after that.
    private var early: [Int16] = []

    /// Nobody waits longer than that for the networks once a recording is over.
    private static let patience: TimeInterval = 3

    /// Nil while the user speaks as themselves.
    public init?(rate: Double) {
        guard let voice = PingoVoice.current, let core = PingoCore.shared, (8000 ... 96000).contains(rate) else {
            return nil
        }
        self.voice = voice
        self.higher = core.voiceHigher
        self.rate = rate
        if pingo_voice_needs_network(voice.rawValue) && PingoVoiceNet.shared.state != .unfit {
            PingoVoiceNet.shared.warm()
        } else {
            self.open(network: false)
        }
    }

    deinit {
        pingo_voice_close(self.engine)
    }

    private func open(network: Bool) {
        self.usesNetwork = network
        if let me = PingoVoiceMe.numbers {
            self.engine = pingo_voice_open(self.voice.rawValue, self.higher, network, self.rate, me)
        } else {
            self.engine = pingo_voice_open(self.voice.rawValue, self.higher, network, self.rate, nil)
        }
        // Piece by piece, so a long wait does not take several times its size in memory.
        let early = self.early
        self.early = []
        early.withUnsafeBufferPointer { all in
            for start in stride(from: 0, to: all.count, by: 9600) {
                self.push(UnsafeBufferPointer(rebasing: all[start ..< min(start + 9600, all.count)]))
            }
        }
    }

    private func push(_ samples: UnsafeBufferPointer<Int16>) {
        pingo_voice_push(self.engine, samples.baseAddress, samples.count)
        if self.usesNetwork {
            PingoVoiceNet.shared.work(on: self.engine)
        }
    }

    public func feed(_ samples: UnsafeBufferPointer<Int16>) -> [Int16] {
        if self.engine == nil {
            let state = PingoVoiceNet.shared.state
            if state == .cold && Double(self.early.count) < self.rate * 20 {
                self.early.append(contentsOf: samples)
                return []
            }
            self.open(network: state == .ready)
        }
        self.push(samples)
        return self.pull()
    }

    /// The rest of the recording.
    public func finish() -> [Int16] {
        if self.engine == nil {
            self.open(network: PingoVoiceNet.shared.load(within: PingoVoiceRecorder.patience))
        }
        pingo_voice_finish(self.engine)
        if self.usesNetwork {
            PingoVoiceNet.shared.work(on: self.engine)
        }
        pingo_voice_flush(self.engine)
        return self.pull()
    }

    private func pull() -> [Int16] {
        var result: [Int16] = []
        while true {
            let piece = [Int16](unsafeUninitializedCapacity: 8192) { buffer, count in
                count = pingo_voice_pull(self.engine, buffer.baseAddress, buffer.count)
            }
            if piece.isEmpty {
                return result
            }
            result.append(contentsOf: piece)
        }
    }
}

/// Changes the voice in calls and voice chats. The sound is counted right where the microphone gives it.
public enum PingoVoiceCall {
    /// For the audio unit of the calls.
    public static let filter: @convention(c) (UnsafeMutablePointer<Int16>?, Int, Int32) -> Void = { pingo_voice_live_filter($0, $1, $2) }

    /// At launch.
    public static func start() {
        PingoVoiceNet.shared.start()
        self.refresh()
        if let voice = PingoVoice.current, pingo_voice_needs_network(voice.rawValue) {
            PingoVoiceNet.shared.prepare()
        }
    }

    /// Tells the engine what is chosen now.
    public static func refresh() {
        let voice = PingoVoice.current, higher = PingoCore.shared?.voiceHigher ?? 0
        if let voice, pingo_voice_needs_network(voice.rawValue) {
            _ = self.worker
        }
        let number = voice.map { Int32($0.rawValue) } ?? -1
        if voice != nil, let me = PingoVoiceMe.numbers {
            pingo_voice_live_set(number, higher, me)
        } else {
            pingo_voice_live_set(number, higher, nil)
        }
    }

    /// Sleeps without using the processor until someone speaks in a call.
    private static let worker: Thread = {
        let thread = Thread {
            let net = PingoVoiceNet.shared
            // Whether to look again in a minute: to let the networks go, or to try them once more.
            var looksAgain = false
            while true {
                switch pingo_voice_live_wait(looksAgain ? 60_000 : 0) {
                case 1:
                    let isFit = net.load() && net.isFastEnoughForCalls
                    pingo_voice_live_network(isFit ? 1 : 2)
                    looksAgain = true
                case 2:
                    if !net.work(on: nil) {
                        pingo_voice_live_network(2)
                    }
                default:
                    // The call is over, or a phone that was too slow has rested.
                    looksAgain = false
                    pingo_voice_live_network(0)
                }
            }
        }
        thread.name = "PingoGram voice"
        thread.qualityOfService = .userInteractive
        thread.stackSize = 1 << 20
        thread.start()
        return thread
    }()
}

#if canImport(UIKit)
extension PingoVoice {
    /// For the button on the screen of a call. It looks up what is chosen every time it opens.
    public static func menu() -> UIMenu {
        return UIMenu(title: "Голос", children: [UIDeferredMenuElement.uncached { done in
            func action(_ voice: PingoVoice?) -> UIAction {
                return UIAction(title: voice?.title ?? "Мой голос", state: voice == self.current ? .on : .off) { _ in
                    self.choose(voice)
                }
            }
            let groups = PingoVoice.groups.map { UIMenu(options: .displayInline, children: $0.voices.map(action)) }
            done([action(nil)] + groups)
        }])
    }
}
#endif
