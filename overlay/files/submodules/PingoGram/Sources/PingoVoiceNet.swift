import CoreML
import Foundation
import PingoCoreC

/// The two networks behind the living voices: one draws the new voice, the other hears who is speaking. They take
/// memory only while someone talks, and a phone that is too slow for them never uses them.
final class PingoVoiceNet: @unchecked Sendable {
    enum State {
        case cold
        case ready
        case unfit
    }

    static let shared = PingoVoiceNet()

    /// One piece of sound lasts 186 ms and must be ready much sooner.
    private static let slowest: TimeInterval = 0.13
    private static let idle: TimeInterval = 60

    private let loading = DispatchQueue(label: "app.pingogram.voice", qos: .userInitiated)
    private let lock = NSLock()
    private var current = State.cold
    private var lastUse: TimeInterval = 0
    /// Used under `working` only.
    private let working = NSLock()
    private var networks: PingoVoiceWorker?
    private var lateJobs = 0
    /// Where the networks are; a test puts them elsewhere.
    var folder = Bundle.main.bundleURL

    var state: State {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.current
    }

    private func set(_ state: State) {
        self.lock.lock()
        self.current = state
        self.lastUse = ProcessInfo.processInfo.systemUptime
        self.lock.unlock()
    }

    /// Begins loading without waiting for it.
    func warm() {
        if self.state == .cold {
            self.loading.async { self.loadHere() }
        }
    }

    /// Waits until the networks are loaded. False when this phone cannot use them.
    func load() -> Bool {
        self.loading.sync { self.loadHere() }
        return self.state == .ready
    }

    private func loadHere() {
        guard self.state == .cold else {
            return
        }
        guard #available(iOS 16.0, macOS 13.0, *), let networks = PingoVoiceNetworks(folder: self.folder), networks.time() < PingoVoiceNet.slowest else {
            self.set(.unfit)
            return
        }
        self.working.lock()
        self.networks = networks
        self.lateJobs = 0
        self.working.unlock()
        self.set(.ready)
        self.unloadLater()
    }

    private func unloadLater() {
        self.loading.asyncAfter(deadline: .now() + PingoVoiceNet.idle / 2) {
            self.lock.lock()
            let isIdle = ProcessInfo.processInfo.systemUptime - self.lastUse > PingoVoiceNet.idle
            self.lock.unlock()
            guard self.state == .ready else {
                return
            }
            if isIdle {
                self.unload(.cold)
            } else {
                self.unloadLater()
            }
        }
    }

    private func unload(_ state: State) {
        self.set(state)
        self.working.lock()
        self.networks = nil
        self.working.unlock()
    }

    /// Does everything `voice` waits for; nil is the voice of the call.
    func work(on voice: OpaquePointer?) {
        if self.state == .cold {
            _ = self.load()
        }
        self.working.lock()
        defer { self.working.unlock() }
        let worker = self.networks ?? PingoVoiceWorker()
        while true {
            let started = ProcessInfo.processInfo.systemUptime
            guard worker.job(on: voice) else {
                break
            }
            self.lock.lock()
            self.lastUse = ProcessInfo.processInfo.systemUptime
            self.lateJobs = self.lastUse - started > PingoVoiceNet.slowest ? self.lateJobs + 1 : 0
            let isLate = self.lateJobs >= 8
            self.lock.unlock()
            if isLate && self.networks != nil {
                self.networks = nil
                self.set(.unfit)
            }
        }
    }
}

/// Answers every job with silence: what is left to do when the networks went away in the middle of a phrase.
class PingoVoiceWorker {
    let spectrum = UnsafeMutablePointer<Float>.allocate(capacity: 513 * 48)
    let noise = UnsafeMutablePointer<Float>.allocate(capacity: 192 * 48)
    let mine = UnsafeMutablePointer<Float>.allocate(capacity: 256)
    let wants = UnsafeMutablePointer<Float>.allocate(capacity: 256)
    let heard = UnsafeMutablePointer<Float>.allocate(capacity: 513 * 172)

    init() {
        self.spectrum.initialize(repeating: 0, count: 513 * 48)
        self.noise.initialize(repeating: 0, count: 192 * 48)
        self.mine.initialize(repeating: 0, count: 256)
        self.wants.initialize(repeating: 0, count: 256)
        self.heard.initialize(repeating: 0, count: 513 * 172)
    }

    deinit {
        for numbers in [self.spectrum, self.noise, self.mine, self.wants, self.heard] {
            numbers.deallocate()
        }
    }

    /// False when there was nothing to do.
    func job(on voice: OpaquePointer?) -> Bool {
        switch pingo_voice_job(voice, self.spectrum, self.noise, self.mine, self.wants, self.heard) {
        case 1:
            self.draw { pingo_voice_drawn(voice, $0) }
        case 2:
            self.listen { who in
                if pingo_voice_listened(voice, who), let who {
                    PingoVoiceMe.keep(who)
                }
            }
        default:
            return false
        }
        return true
    }

    func draw(_ done: (UnsafePointer<Float>?) -> Void) {
        done(nil)
    }

    func listen(_ done: (UnsafePointer<Float>?) -> Void) {
        done(nil)
    }
}

/// The same arrays serve every job, so talking for an hour takes no more memory than a word.
@available(iOS 16.0, macOS 13.0, *)
private final class PingoVoiceNetworks: PingoVoiceWorker {
    private let drawing: MLModel
    private let listening: MLModel
    private var drawingInput: MLDictionaryFeatureProvider?
    private var listeningInput: MLDictionaryFeatureProvider?

    init?(folder: URL) {
        let settings = MLModelConfiguration()
        // The graphics chip is closed to apps in the background, where most calls go on.
        settings.computeUnits = .cpuAndNeuralEngine
        guard let drawing = try? MLModel(contentsOf: folder.appendingPathComponent("PingoVoice.mlmodelc"), configuration: settings),
              let listening = try? MLModel(contentsOf: folder.appendingPathComponent("PingoVoiceId.mlmodelc"), configuration: settings) else {
            NSLog("PingoGram: the voice networks did not load")
            return nil
        }
        self.drawing = drawing
        self.listening = listening
        super.init()
        self.drawingInput = PingoVoiceNetworks.input([
            "spectrum": (self.spectrum, 513, 48),
            "noise": (self.noise, 192, 48),
            "mine": (self.mine, 256, 1),
            "theirs": (self.wants, 256, 1),
        ])
        self.listeningInput = PingoVoiceNetworks.input(["spectrum": (self.heard, 513, 172)])
        if self.drawingInput == nil || self.listeningInput == nil {
            return nil
        }
    }

    private static func input(_ numbers: [String: (UnsafeMutablePointer<Float>, Int, Int)]) -> MLDictionaryFeatureProvider? {
        var arrays: [String: Any] = [:]
        for (name, (start, rows, columns)) in numbers {
            arrays[name] = try? MLMultiArray(dataPointer: start, shape: [1, NSNumber(value: rows), NSNumber(value: columns)], dataType: .float32, strides: [NSNumber(value: rows * columns), NSNumber(value: columns), 1], deallocator: nil)
        }
        return arrays.count == numbers.count ? try? MLDictionaryFeatureProvider(dictionary: arrays) : nil
    }

    /// How long one piece of sound takes. The first ones are always slower.
    func time() -> TimeInterval {
        var best = TimeInterval.infinity
        for _ in 0 ..< 3 {
            let started = ProcessInfo.processInfo.systemUptime
            self.draw { wave in
                if wave != nil {
                    best = min(best, ProcessInfo.processInfo.systemUptime - started)
                }
            }
        }
        return best
    }

    private func run(_ model: MLModel, _ input: MLDictionaryFeatureProvider?, _ output: String, _ count: Int, _ done: (UnsafePointer<Float>?) -> Void) {
        autoreleasepool {
            guard let input, let result = try? model.prediction(from: input).featureValue(for: output)?.multiArrayValue, result.dataType == .float32, result.count == count else {
                return done(nil)
            }
            // Its rows can have gaps between numbers.
            let step = result.shape.firstIndex { $0.intValue == count }.map { result.strides[$0].intValue } ?? 1
            let start = result.dataPointer.assumingMemoryBound(to: Float.self)
            if step == 1 {
                done(start)
            } else {
                (0 ..< count).map { start[$0 * step] }.withUnsafeBufferPointer { done($0.baseAddress) }
            }
        }
    }

    override func draw(_ done: (UnsafePointer<Float>?) -> Void) {
        self.run(self.drawing, self.drawingInput, "wave", 6144, done)
    }

    override func listen(_ done: (UnsafePointer<Float>?) -> Void) {
        self.run(self.listening, self.listeningInput, "voice", 256, done)
    }
}
