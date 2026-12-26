import UIKit

/// Small snow between the wallpaper and the messages. Its frame is the part of the chat with messages, so nothing
/// falls on the keyboard. The flakes keep their own size and pace when the keyboard changes that frame.
public final class PingoChatSnow: UIView {
    private let snow = PingoSnowView(.chat)
    private var isRunning = true

    static let changed = Notification.Name("PingoChatSnowChanged")

    public static var isOn: Bool {
        return PingoCore.shared?.isOn(.chatSnow) == true
    }

    /// Calls back on the main thread when the switch changes and when the app is back on screen, while it is held.
    public final class Watch: NSObject {
        private let react: () -> Void

        public init(_ react: @escaping () -> Void) {
            self.react = react
            super.init()
            for name in [PingoChatSnow.changed, UIApplication.didBecomeActiveNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(self.happened), name: name, object: nil)
            }
        }

        @objc private func happened() {
            self.react()
        }
    }

    override public init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.clipsToBounds = true
        self.addSubview(self.snow)
        NotificationCenter.default.addObserver(self, selector: #selector(self.heatChanged), name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        self.followHeat()
    }

    /// Comes on any thread.
    @objc private func heatChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.followHeat()
        }
    }

    /// An overheated phone gets no snow until it cools down.
    private func followHeat() {
        let isHot = ProcessInfo.processInfo.thermalState == .critical
        self.snow.isHidden = isHot
        self.snow.setFalling(!isHot)
    }

    required init?(coder: NSCoder) { return nil }

    /// `size` is the room without a keyboard.
    public func update(size: CGSize, isDark: Bool) {
        guard size.width > 0, size.height > 0 else {
            return
        }
        self.snow.frame = CGRect(origin: .zero, size: size)
        self.snow.update(size: size, style: PingoStyle(isDark: isDark))
    }

    /// Freezes the flakes where they are while another screen covers the chat, and lets them go on from there.
    public func setRunning(_ running: Bool) {
        guard self.isRunning != running else {
            return
        }
        self.isRunning = running
        let layer = self.snow.layer
        if running {
            let stopped = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - stopped
        } else {
            let now = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = now
        }
    }
}
