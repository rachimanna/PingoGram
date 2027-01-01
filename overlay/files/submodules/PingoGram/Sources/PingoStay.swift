import AVFoundation
import UIKit

/// Keeps the app connected while it is minimised. A message that was sent and deleted before the user looked never
/// comes from the server afterwards, so the only way to have it is to receive it right away. iOS lets an app run in the
/// background while it plays sound: this plays silence that mixes with everything else and steps aside for real sound.
///
/// Part of "Удалённые сообщения". Everything here but the player is used on the main thread.
public final class PingoStay {
    /// Whether the app keeps running now. When it is false, iOS may stop it at any moment and nothing may be left open.
    public private(set) var isOn = false

    private let beginTask: (String, @escaping () -> Void) -> UIBackgroundTaskIdentifier?
    private let endTask: (UIBackgroundTaskIdentifier) -> Void
    private let changed: () -> Void

    private var isInBackground = false
    private var othersPlay = false
    private var watch: [NSObjectProtocol] = []
    /// iOS gives this much time to get the sound going.
    private var task: UIBackgroundTaskIdentifier?
    /// Tells the checks of an older start from the current one.
    private var turn = 0

    private let queue = DispatchQueue(label: "app.pingogram.stay", qos: .utility)
    /// Used on the queue only.
    private var player: AVAudioPlayer?

    /// `changed` is called when `isOn` changes by itself.
    public init(beginTask: @escaping (String, @escaping () -> Void) -> UIBackgroundTaskIdentifier?, endTask: @escaping (UIBackgroundTaskIdentifier) -> Void, changed: @escaping () -> Void) {
        self.beginTask = beginTask
        self.endTask = endTask
        self.changed = changed
    }

    deinit {
        for item in self.watch {
            NotificationCenter.default.removeObserver(item)
        }
    }

    /// `othersPlay`: Telegram has sound of its own, or a call. That keeps the app running too.
    public func update(isInBackground: Bool, othersPlay: Bool) {
        let isInBackground = isInBackground && PingoCore.shared?.isOn(.keepDeleted) == true
        guard isInBackground != self.isInBackground || othersPlay != self.othersPlay else {
            return
        }
        self.isInBackground = isInBackground
        self.othersPlay = othersPlay
        self.isOn = isInBackground
        if isInBackground && !othersPlay {
            self.observe()
            self.play()
        } else {
            self.stop()
        }
    }

    private func play() {
        self.turn += 1
        let turn = self.turn
        if self.task == nil {
            self.task = self.beginTask("pingo-stay") { [weak self] in
                self?.giveUp()
            }
        }
        self.start()
        // Telegram lets go of its own sound a moment later than it says so, and that stops this one too.
        for delay in [2.0, 6.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                if let self, self.turn == turn {
                    self.start()
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [weak self] in
            self?.check(turn)
        }
    }

    private func check(_ turn: Int) {
        self.queue.async { [weak self] in
            let isPlaying = self?.player?.isPlaying == true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.turn == turn else {
                    return
                }
                if isPlaying {
                    self.finishTask()
                } else {
                    self.giveUp()
                }
            }
        }
    }

    /// Something else has the sound, a phone call for example. The app may be stopped now, until the sound is free again.
    private func giveUp() {
        self.turn += 1
        self.isOn = false
        self.changed()
        if let task = self.task {
            self.task = nil
            // What was being written gets a moment to finish.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [endTask = self.endTask] in
                endTask(task)
            }
        }
    }

    private func stop() {
        self.turn += 1
        // The audio session stays as it is: Telegram may be setting it up for its own sound at this very moment.
        self.queue.async { [weak self] in
            self?.player?.stop()
            self?.player = nil
        }
        self.finishTask()
    }

    private func finishTask() {
        if let task = self.task {
            self.task = nil
            self.endTask(task)
        }
    }

    private func observe() {
        guard self.watch.isEmpty else {
            return
        }
        // Both the beginning and the end of a phone call, unplugged headphones, a restart of the phone's sound.
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification, AVAudioSession.mediaServicesWereResetNotification] {
            self.watch.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.recover(isReset: name == AVAudioSession.mediaServicesWereResetNotification)
            })
        }
    }

    private func recover(isReset: Bool) {
        guard self.isInBackground && !self.othersPlay else {
            return
        }
        self.queue.async { [weak self] in
            if isReset {
                self?.player = nil
            }
            guard self?.player?.isPlaying != true else {
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isInBackground && !self.othersPlay else {
                    return
                }
                self.play()
                if !self.isOn {
                    self.isOn = true
                    self.changed()
                }
            }
        }
    }

    private func start() {
        self.queue.async { [weak self] in
            guard let self, self.player?.isPlaying != true else {
                return
            }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, options: [.mixWithOthers])
                try session.setActive(true)
                let player = try self.player ?? AVAudioPlayer(data: Self.silence, fileTypeHint: AVFileType.wav.rawValue)
                player.numberOfLoops = -1
                player.play()
                self.player = player
            } catch {
                // Someone else has the sound now. `check` sees that nothing plays.
                self.player = nil
            }
        }
    }

    /// Ten seconds of nothing: one channel, 8000 numbers a second, so it costs as little as sound can.
    private static let silence: Data = {
        let count: UInt32 = 8000 * 2 * 10
        var data = Data()
        func add<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        add(36 + count)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        add(UInt32(16))
        add(UInt16(1))
        add(UInt16(1))
        add(UInt32(8000))
        add(UInt32(16000))
        add(UInt16(2))
        add(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        add(count)
        data.append(Data(count: Int(count)))
        return data
    }()
}
