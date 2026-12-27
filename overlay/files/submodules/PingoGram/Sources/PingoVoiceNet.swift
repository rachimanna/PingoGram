import CoreML
import Foundation
import PingoCoreC
#if canImport(UIKit)
import os
import UIKit
#endif

/// The two networks behind the living voices: one draws the new voice, the other hears who is speaking. They take
/// memory only while someone talks, and a phone that is too slow for them never uses them.
final class PingoVoiceNet: @unchecked Sendable {
    enum State {
        case cold
        case ready
        case unfit
    }

    static let shared = PingoVoiceNet()

    /// How long one job may take when the pieces of a call last 186, 93, 46 and 35 ms. A slower phone gets longer pieces.
    private static let slowest: [TimeInterval] = [0.13, 0.055, 0.024, 0.015]
    private static let idle: TimeInterval = 60
    /// A recording must not wait for its voice when it is over.
    private static let useless: TimeInterval = 0.16

    private let loading = DispatchQueue(label: "app.pingogram.voice", qos: .userInitiated)
    private let lock = NSLock()
    private var current = State.cold
    private var lastUse: TimeInterval = 0
    /// When an unfit phone may try again.
    private var nextTry = TimeInterval.infinity
    private var speed: TimeInterval = .infinity
    /// Used under `working` only.
    private let working = NSLock()
    private var networks: PingoVoiceWorker?
    private var lateJobs = 0
    private var pace: UInt32 = 0
    /// What the phone keeps up with while it is cool.
    private var bestPace: UInt32 = 0
    /// iOS closes an app that keeps the processor busy in the background, and one that takes too much memory anywhere.
    /// The voice gets simpler before that.
    private var isInBackground = false
    private var watch: (time: TimeInterval, busy: TimeInterval)?
    private static let watchTime: TimeInterval = 8, mostBusy = 0.55, room = 160 << 20
    private var guards: [NSObjectProtocol] = []

    /// At launch, on the main thread.
    func start() {
        #if canImport(UIKit)
        guard self.guards.isEmpty else {
            return
        }
        let center = NotificationCenter.default
        func on(_ name: Notification.Name, _ act: @escaping @Sendable (PingoVoiceNet) -> Void) {
            self.guards.append(center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                if let self {
                    act(self)
                }
            })
        }
        on(UIApplication.didEnterBackgroundNotification) { $0.set(background: true) }
        on(UIApplication.willEnterForegroundNotification) { $0.set(background: false) }
        on(UIApplication.didReceiveMemoryWarningNotification) { $0.makeRoom() }
        on(PingoHeat.changed) { net in
            net.loading.async { net.followHeat() }
        }
        #endif
    }

    private func set(background: Bool) {
        self.lock.lock()
        self.isInBackground = background
        self.watch = nil
        self.lock.unlock()
    }

    /// Short pieces cost more, so a warm phone gets longer ones, and short ones again when it has cooled.
    private func followHeat() {
        self.working.lock()
        defer { self.working.unlock() }
        guard self.networks != nil else {
            return
        }
        self.pace = min(self.bestPace, PingoVoiceNet.mostPace)
        self.lateJobs = 0
        pingo_voice_live_pace(self.pace)
    }

    private static var mostPace: UInt32 {
        #if canImport(UIKit)
        switch PingoHeat.current {
        case .cool: return 3
        case .warm: return 2
        case .hot: return 0
        }
        #else
        return 3
        #endif
    }

    private func makeRoom() {
        self.loading.async {
            guard self.state == .ready else {
                return
            }
            NSLog("PingoGram: the voice networks go, memory is short")
            self.set(.unfit, again: 120)
            self.working.lock()
            self.networks = nil
            self.working.unlock()
        }
    }

    /// Before the networks are loaded: they need about a hundred megabytes for a moment.
    private var hasRoom: Bool {
        #if os(iOS)
        let free = os_proc_available_memory()
        return free == 0 || free > PingoVoiceNet.room
        #else
        return true
        #endif
    }

    /// How long all threads of the app worked, in seconds.
    private static var busy: TimeInterval {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return TimeInterval(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + TimeInterval(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }

    /// Looks every few seconds of a call in the background. True when the app has to work less.
    private func isTooBusy(_ now: TimeInterval) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard self.isInBackground else {
            return false
        }
        guard let last = self.watch else {
            self.watch = (now, PingoVoiceNet.busy)
            return false
        }
        guard now - last.time > PingoVoiceNet.watchTime else {
            return false
        }
        let busy = PingoVoiceNet.busy
        self.watch = (now, busy)
        return (busy - last.busy) / (now - last.time) > PingoVoiceNet.mostBusy
    }

    /// Where the networks are; a test puts them elsewhere.
    var folder = Bundle.main.bundleURL

    var state: State {
        self.lock.lock()
        defer { self.lock.unlock() }
        if self.current == .unfit && ProcessInfo.processInfo.systemUptime > self.nextTry {
            self.current = .cold
        }
        return self.current
    }

    private func set(_ state: State, again: TimeInterval = .infinity) {
        self.lock.lock()
        self.current = state
        self.lastUse = ProcessInfo.processInfo.systemUptime
        self.nextTry = self.lastUse + again
        self.lock.unlock()
    }

    /// Begins loading without waiting for it.
    func warm() {
        if self.state == .cold {
            self.loading.async { self.loadHere() }
        }
    }

    /// The first loading after an update takes long, as the phone prepares the networks for its chip. It happens before
    /// anyone waits for it.
    func prepare() {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        guard UserDefaults.standard.string(forKey: "PingoVoicePrepared") != build else {
            return
        }
        self.loading.asyncAfter(deadline: .now() + 5) {
            self.loadHere()
            if self.state == .ready {
                UserDefaults.standard.set(build, forKey: "PingoVoicePrepared")
            }
        }
    }

    /// Waits until the networks are loaded. False when this phone cannot use them, or when it takes too long.
    func load(within limit: TimeInterval = 60) -> Bool {
        if self.state == .cold {
            let loaded = DispatchSemaphore(value: 0)
            self.loading.async {
                self.loadHere()
                loaded.signal()
            }
            _ = loaded.wait(timeout: .now() + limit)
        }
        return self.state == .ready
    }

    private func loadHere() {
        guard self.state == .cold else {
            return
        }
        guard #available(iOS 16.0, macOS 13.0, *) else {
            self.set(.unfit)
            return
        }
        guard self.hasRoom else {
            NSLog("PingoGram: no memory for the voice networks")
            self.set(.unfit, again: 60)
            return
        }
        guard let networks = PingoVoiceNetworks(folder: self.folder) else {
            self.set(.unfit, again: 30)
            return
        }
        let speed = networks.time()
        guard speed < PingoVoiceNet.useless else {
            NSLog("PingoGram: the voice networks are too slow here, \(speed) s")
            self.set(.unfit, again: 300)
            return
        }
        self.working.lock()
        self.networks = networks
        self.lateJobs = 0
        self.speed = speed
        self.bestPace = PingoVoiceNet.slowest.lastIndex { speed < $0 * 0.75 }.map(UInt32.init) ?? 0
        self.pace = min(self.bestPace, PingoVoiceNet.mostPace)
        pingo_voice_live_pace(self.pace)
        self.working.unlock()
        self.set(.ready)
        self.unloadLater()
    }

    /// Whether this phone keeps up with a conversation.
    var isFastEnoughForCalls: Bool {
        self.working.lock()
        defer { self.working.unlock() }
        return self.speed < PingoVoiceNet.slowest[0]
    }

    private func unloadLater() {
        self.loading.asyncAfter(deadline: .now() + PingoVoiceNet.idle / 2) {
            self.lock.lock()
            let isIdle = ProcessInfo.processInfo.systemUptime - self.lastUse > PingoVoiceNet.idle
            self.lock.unlock()
            guard self.state == .ready else {
                return
            }
            if isIdle && !pingo_voice_live_goes_on() {
                self.set(.cold)
                self.working.lock()
                self.networks = nil
                self.working.unlock()
            } else {
                self.unloadLater()
            }
        }
    }

    /// Does everything `voice` waits for; nil is the voice of the call. False when a call cannot be kept up with.
    @discardableResult
    func work(on voice: OpaquePointer?) -> Bool {
        if self.state == .cold {
            _ = self.load(within: 3)
        }
        self.working.lock()
        defer { self.working.unlock() }
        // A call goes on with the pitch alone, and it is told so at once.
        if voice == nil && self.networks == nil {
            return false
        }
        let worker = self.networks ?? PingoVoiceWorker()
        while true {
            let started = ProcessInfo.processInfo.systemUptime
            guard worker.job(on: voice) else {
                return true
            }
            let ended = ProcessInfo.processInfo.systemUptime
            self.lock.lock()
            self.lastUse = ended
            self.lock.unlock()
            guard voice == nil, self.networks != nil else {
                continue
            }
            // A hot or busy phone gets longer pieces first, and a voice without the networks only when that is not enough.
            let isTooBusy = self.isTooBusy(ended)
            self.lateJobs = ended - started > PingoVoiceNet.slowest[Int(self.pace)] ? self.lateJobs + 1 : 0
            if self.lateJobs >= 6 || isTooBusy {
                self.lateJobs = 0
                if self.pace == 0 {
                    // Not again in this call: the speed is measured anew when the networks are loaded anew.
                    self.speed = .infinity
                    return false
                }
                self.pace -= 1
                self.bestPace = self.pace
                pingo_voice_live_pace(self.pace)
            }
        }
    }
}

/// Answers every job with nothing, and then the pitch alone is changed: for when the networks went away in the middle of
/// a phrase.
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
final class PingoVoiceNetworks: PingoVoiceWorker {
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

    /// The chip can be taken away for a moment, so it is asked twice.
    private func answer(_ model: MLModel, _ input: MLDictionaryFeatureProvider, _ output: String) -> MLMultiArray? {
        for _ in 0 ..< 2 {
            do {
                return try model.prediction(from: input).featureValue(for: output)?.multiArrayValue
            } catch {
                NSLog("PingoGram: a voice network failed, \(error)")
            }
        }
        return nil
    }

    private func run(_ model: MLModel, _ input: MLDictionaryFeatureProvider?, _ output: String, _ count: Int, _ done: (UnsafePointer<Float>?) -> Void) {
        autoreleasepool {
            guard let input, let result = self.answer(model, input, output), result.dataType == .float32, result.count == count else {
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
