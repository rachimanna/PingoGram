import Foundation
import PingoCoreC

/// Whom the microphone can sound like. The numbers are kept in the settings file.
public enum PingoVoice: UInt32, CaseIterable, Sendable {
    case alina, vera, sonya, maxim, boris, timur, malysh, babushka, dedushka, geliy, monstr, demon, robot, prishelec, racia

    /// As the list shows them.
    static let groups: [(title: String, voices: [PingoVoice])] = [
        ("Женские", [.alina, .vera, .sonya]),
        ("Мужские", [.maxim, .boris, .timur]),
        ("Дети и пожилые", [.malysh, .babushka, .dedushka]),
        ("Персонажи", [.geliy, .monstr, .demon, .robot, .prishelec, .racia]),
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
            try? data.write(to: self.file, options: .atomic)
        }
    }
}

/// Changes the voice of one recording. What went in comes out just as long, a little later.
public final class PingoVoiceRecorder {
    private let voice: PingoVoice
    private let higher: Float
    private let rate: Double
    private var engine: OpaquePointer?
    private var usesNetwork: Bool
    /// What was said while the networks were loading.
    private var early: [Int16] = []
    private var isWaiting: Bool

    /// Nil while the user speaks as themselves.
    public init?(rate: Double) {
        guard let voice = PingoVoice.current, let core = PingoCore.shared else {
            return nil
        }
        self.voice = voice
        self.higher = core.voiceHigher
        self.rate = rate
        self.usesNetwork = pingo_voice_needs_network(voice.rawValue) && PingoVoiceNet.shared.state != .unfit
        self.isWaiting = self.usesNetwork
        self.open()
        if self.engine == nil {
            return nil
        }
        if self.usesNetwork {
            PingoVoiceNet.shared.warm()
        }
    }

    deinit {
        pingo_voice_close(self.engine)
    }

    private func open() {
        pingo_voice_close(self.engine)
        if let me = PingoVoiceMe.numbers {
            self.engine = pingo_voice_open(self.voice.rawValue, self.higher, self.usesNetwork, self.rate, me)
        } else {
            self.engine = pingo_voice_open(self.voice.rawValue, self.higher, self.usesNetwork, self.rate, nil)
        }
    }

    /// The networks came, or this phone does without them.
    private func settle() {
        self.isWaiting = false
        if PingoVoiceNet.shared.state == .unfit {
            self.usesNetwork = false
            self.open()
            self.early.withUnsafeBufferPointer { pingo_voice_push(self.engine, $0.baseAddress, $0.count) }
        }
        self.early = []
    }

    public func feed(_ samples: UnsafeBufferPointer<Int16>) -> [Int16] {
        pingo_voice_push(self.engine, samples.baseAddress, samples.count)
        if self.isWaiting {
            self.early.append(contentsOf: samples)
            if PingoVoiceNet.shared.state == .cold {
                return []
            }
            self.settle()
        }
        if self.usesNetwork {
            PingoVoiceNet.shared.work(on: self.engine)
        }
        return self.pull()
    }

    /// The rest of the recording.
    public func finish() -> [Int16] {
        if self.isWaiting {
            _ = PingoVoiceNet.shared.load()
            self.settle()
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
            var isLoaded = false
            while true {
                switch pingo_voice_live_wait(isLoaded ? 60_000 : 0) {
                case 1:
                    isLoaded = net.load()
                    pingo_voice_live_network(isLoaded ? 1 : 2)
                case 2:
                    net.work(on: nil)
                    if net.state == .unfit {
                        isLoaded = false
                        pingo_voice_live_network(2)
                    }
                default:
                    // The call is over; the networks go away by themselves.
                    isLoaded = false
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
