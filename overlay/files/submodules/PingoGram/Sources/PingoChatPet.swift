import UIKit

/// Pixel Pingo skating along the top edge of the message field, or of a card in our settings. One small picture holds
/// all his poses, and the system plays them by itself: the app does no work while he moves. He never takes touches.
public final class PingoChatPet: UIView {
    static let changed = Notification.Name("PingoChatPetChanged")

    private enum Move {
        case skate, jump, rest

        /// Where his poses are in the picture.
        var poses: Range<Int> {
            switch self {
            case .skate: return 0 ..< 8
            case .jump: return 8 ..< 16
            case .rest: return 16 ..< 26
            }
        }
    }

    private static let poses = 26, cell = CGSize(width: 42, height: 36), step: CFTimeInterval = 0.22
    /// To the left end and back.
    private static let script: [(move: Move, steps: Int, way: Int)] = [(.skate, 24, -1), (.jump, 8, 0), (.rest, 10, 0), (.skate, 24, 1), (.rest, 10, 0), (.jump, 8, 0)]
    private static let turn = 42
    private nonisolated(unsafe) static var lastPicture: CGImage?

    private let sprite = CALayer()
    private let isAlwaysThere: Bool
    private var isBusy = false
    private var walk: CGFloat = -1

    /// In our settings he does not depend on the switch for chats.
    public init(isAlwaysThere: Bool = false) {
        self.isAlwaysThere = isAlwaysThere
        super.init(frame: .zero)
        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.isHidden = true
        self.sprite.magnificationFilter = .nearest
        self.sprite.anchorPoint = CGPoint(x: 0.5, y: 1)
        self.sprite.contentsRect = PingoChatPet.rect(PingoChatPet.script[2].move.poses.lowerBound)
        self.layer.addSublayer(self.sprite)
        let center = NotificationCenter.default
        for name in [PingoChatPet.changed, UIApplication.willEnterForegroundNotification, UIAccessibility.reduceMotionStatusDidChangeNotification, ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange] {
            center.addObserver(self, selector: #selector(self.somethingChanged), name: name, object: nil)
        }
        if let picture = PingoChatPet.lastPicture {
            self.sprite.contents = picture
        } else {
            PingoAssets.load("pingo-pixel", "png") { [weak self] picture in
                PingoChatPet.lastPicture = picture
                self?.sprite.contents = picture
            }
        }
    }

    required init?(coder: NSCoder) { return nil }

    /// How tall he is above the field.
    public static var height: CGFloat {
        return self.cell.height * self.dot
    }

    /// Whether the user wants him in chats.
    public static var isWanted: Bool {
        return PingoCore.shared?.isOn(.chatPet) == true
    }

    /// One of his pixels is a whole number of the screen's, so none looks thicker than the next.
    private static var dot: CGFloat {
        return UIScreen.main.scale >= 3 ? 5.0 / 3.0 : 1.5
    }

    private static func rect(_ pose: Int) -> CGRect {
        return CGRect(x: CGFloat(pose) / CGFloat(self.poses), y: 0, width: 1 / CGFloat(self.poses), height: 1)
    }

    /// `isBusy` is while the place above the field is taken, as by a recording or a list of suggestions.
    public func update(width: CGFloat, isBusy: Bool) {
        self.isBusy = isBusy
        let size = CGSize(width: PingoChatPet.cell.width * PingoChatPet.dot, height: PingoChatPet.height), walk = max(0, width - size.width)
        if walk != self.walk {
            self.walk = walk
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.sprite.bounds = CGRect(origin: .zero, size: size)
            self.sprite.position = CGPoint(x: walk + size.width / 2, y: size.height)
            CATransaction.commit()
            self.sprite.removeAllAnimations()
        }
        self.refresh()
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        self.refresh()
    }

    /// Some of these come on other threads.
    @objc private func somethingChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.refresh()
        }
    }

    private func refresh() {
        self.isHidden = self.isBusy || self.walk <= 0 || !(self.isAlwaysThere || PingoChatPet.isWanted)
        let info = ProcessInfo.processInfo
        let isCalm = UIAccessibility.isReduceMotionEnabled || info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
        if self.isHidden || self.window == nil || isCalm {
            self.sprite.removeAllAnimations()
        } else if self.sprite.animation(forKey: "life") == nil {
            self.sprite.add(self.life(), forKey: "life")
        }
    }

    private func life() -> CAAnimation {
        let total = PingoChatPet.script.reduce(0) { $0 + $1.steps }
        let right = self.sprite.position.x
        var rects: [CGRect] = [], places = [right], placeTimes: [NSNumber] = [0]
        for part in PingoChatPet.script {
            let poses = part.move.poses
            for step in 0 ..< part.steps {
                rects.append(PingoChatPet.rect(poses.lowerBound + step % poses.count))
            }
            places.append(part.way == 0 ? places[places.count - 1] : (part.way < 0 ? right - self.walk : right))
            placeTimes.append(NSNumber(value: Double(rects.count) / Double(total)))
        }
        let pose = CAKeyframeAnimation(keyPath: "contentsRect")
        pose.values = rects.map { NSValue(cgRect: $0) }
        pose.keyTimes = (0 ... total).map { NSNumber(value: Double($0) / Double(total)) }
        pose.calculationMode = .discrete
        let place = CAKeyframeAnimation(keyPath: "position.x")
        place.values = places
        place.keyTimes = placeTimes
        place.calculationMode = .linear
        let side = CAKeyframeAnimation(keyPath: "transform.scale.x")
        side.values = [-1, 1]
        side.keyTimes = [0, NSNumber(value: Double(PingoChatPet.turn) / Double(total)), 1]
        side.calculationMode = .discrete
        let life = CAAnimationGroup()
        life.animations = [pose, place, side]
        life.duration = Double(total) * PingoChatPet.step
        for animation in [pose, place, side] {
            animation.duration = life.duration
        }
        life.repeatCount = .infinity
        life.calm()
        return life
    }
}
