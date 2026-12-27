import UIKit

/// How much work the phone can take from us. Charging warms it by itself, so everything that moves gets fewer
/// frames and less snow already then, and fewer still on a phone that is really hot. Nothing stops: the user asked for it.
public enum PingoHeat: Int, Sendable {
    case cool, warm, hot

    /// Posted on the main thread.
    static let changed = Notification.Name("PingoHeatChanged")

    private static let lock = NSLock()
    private nonisolated(unsafe) static var level = PingoHeat.cool
    private nonisolated(unsafe) static var watch: [NSObjectProtocol] = []

    /// Safe on any thread.
    static var current: PingoHeat {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.level
    }

    /// At launch, on the main thread.
    public static func start() {
        guard self.watch.isEmpty else {
            return
        }
        UIDevice.current.isBatteryMonitoringEnabled = true
        for name in [ProcessInfo.thermalStateDidChangeNotification, UIDevice.batteryStateDidChangeNotification, Notification.Name.NSProcessInfoPowerStateDidChange] {
            self.watch.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                DispatchQueue.main.async {
                    self.look()
                }
            })
        }
        self.look()
    }

    private static func look() {
        let level: PingoHeat
        switch ProcessInfo.processInfo.thermalState {
        case .serious, .critical:
            level = .hot
        case .fair:
            level = .warm
        default:
            level = [.charging, .full].contains(UIDevice.current.batteryState) || ProcessInfo.processInfo.isLowPowerModeEnabled ? .warm : .cool
        }
        self.lock.lock()
        let isNew = self.level != level
        self.level = level
        self.lock.unlock()
        if isNew {
            NotificationCenter.default.post(name: self.changed, object: nil)
        }
    }
}
