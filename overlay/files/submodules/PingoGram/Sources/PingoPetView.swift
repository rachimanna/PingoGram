import UIKit

/// Draws Pingo and passes the finger to him. All he does is decided in Rust (`PingoPet`).
public final class PingoPetView: UIView {
    /// How big he is. Everything of his is measured at 1 and shrunk together, so his step still matches his feet.
    private static let scale: CGFloat = 0.85
    private static let side: CGFloat = 100
    private static let feet = CGPoint(x: 50, y: 87)
    private static let columns = 16, rows = 13, restFrame = 24

    private let world = UIView()
    private let shadow = CAGradientLayer()
    private let sprite = CALayer()
    private let grip = UIView()
    private let grab = UILongPressGestureRecognizer()
    private var pet: PingoPet?
    private var link: CADisplayLink?
    private var last: PingoPet.Pose?
    private var trail: [(time: CFTimeInterval, point: CGPoint)] = []
    private var pressed: (time: CFTimeInterval, point: CGPoint) = (0, .zero)
    private var ledges: [CGFloat] = []
    private var isActive = false
    private var isLoaded = false
    private var lastTick: CFTimeInterval = 0

    /// The part that takes touches, for hosts whose own swipes must not compete with it.
    public var touchView: UIView { return self.grip }
    var grabRecognizer: UIGestureRecognizer { return self.grab }

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.shadow.type = .radial
        self.shadow.colors = [color(0x081428, 0.5).cgColor, color(0x081428, 0).cgColor]
        self.shadow.startPoint = CGPoint(x: 0.5, y: 0.5)
        self.shadow.endPoint = CGPoint(x: 1, y: 1)
        self.shadow.bounds = CGRect(x: 0, y: 0, width: 64, height: 12)
        self.shadow.opacity = 0
        self.sprite.bounds = CGRect(x: 0, y: 0, width: PingoPetView.side, height: PingoPetView.side)
        self.sprite.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        self.sprite.isHidden = true
        self.world.layer.anchorPoint = .zero
        self.world.transform = CGAffineTransform(scaleX: PingoPetView.scale, y: PingoPetView.scale)
        self.addSubview(self.world)
        self.world.layer.addSublayer(self.shadow)
        self.world.layer.addSublayer(self.sprite)

        self.grip.bounds = CGRect(x: 0, y: 0, width: 80, height: 90)
        self.grip.isAccessibilityElement = true
        self.grip.accessibilityLabel = "Пингвин Pingo"
        self.grip.accessibilityTraits = .button
        self.grip.isHidden = true
        self.world.addSubview(self.grip)
        self.grab.minimumPressDuration = 0
        self.grab.allowableMovement = .greatestFiniteMagnitude
        self.grab.addTarget(self, action: #selector(self.onGrab(_:)))
        self.grip.addGestureRecognizer(self.grab)

        PingoAssets.load("pingo-sprites", "png") { [weak self] sheet in
            guard let self else {
                return
            }
            withoutAnimation {
                self.sprite.contents = sheet
            }
            self.grip.isHidden = false
            self.isLoaded = true
            self.pet?.enter()
            self.updateLink()
        }
    }

    required init?(coder: NSCoder) { return nil }

    deinit {
        self.link?.invalidate()
    }

    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return !self.grip.isHidden && self.grip.frame.contains(self.convert(point, to: self.world))
    }

    override public func accessibilityElementCount() -> Int { return 1 }
    override public func accessibilityElement(at index: Int) -> Any? { return self.grip }

    func update(size: CGSize, ledges: [CGFloat]) {
        guard size.width > 0, size.height > 0 else {
            return
        }
        let changed = ledges != self.ledges || size != self.bounds.size
        self.frame = CGRect(origin: .zero, size: size)
        let scale = PingoPetView.scale, room = CGSize(width: size.width / scale, height: size.height / scale), shelves = ledges.map { $0 / scale }
        self.world.bounds = CGRect(origin: .zero, size: room)
        self.world.center = .zero
        if let pet = self.pet {
            if changed {
                pet.layout(size: room, ledges: shelves)
            }
        } else {
            self.pet = PingoPet(size: room, ledges: shelves)
        }
        self.ledges = ledges
        if self.link == nil && changed {
            self.updateLink()
        }
    }

    func setActive(_ active: Bool) {
        guard self.isActive != active else {
            return
        }
        self.isActive = active
        if active && self.isLoaded {
            self.pet?.enter()
        }
        self.updateLink()
    }

    private func updateLink() {
        guard self.isActive, self.isLoaded, let pet = self.pet else {
            self.link?.invalidate()
            self.link = nil
            return
        }
        if UIAccessibility.isReduceMotionEnabled && self.trail.isEmpty {
            // No walking about: he is simply there. A touch still wakes him.
            var pose = pet.step(0.034)
            for _ in 0 ..< 3000 where pose.frame != PingoPetView.restFrame || pose.feet.x < 40 {
                pose = pet.step(0.034)
            }
            self.show(pose)
            return
        }
        if self.link == nil {
            let link = CADisplayLink(target: DisplayTarget(self), selector: #selector(DisplayTarget.tick(_:)))
            if #available(iOS 15.0, *) {
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            }
            link.add(to: .main, forMode: .common)
            self.link = link
            self.lastTick = 0
        }
    }

    fileprivate func tick(_ link: CADisplayLink) {
        guard let pet = self.pet else {
            return
        }
        let elapsed = self.lastTick == 0 ? link.targetTimestamp - link.timestamp : link.timestamp - self.lastTick
        self.lastTick = link.timestamp
        let pose = pet.step(elapsed)
        self.show(pose)
        if UIAccessibility.isReduceMotionEnabled && self.trail.isEmpty && pose.frame == PingoPetView.restFrame {
            self.link?.invalidate()
            self.link = nil
        }
    }

    private func show(_ pose: PingoPet.Pose) {
        guard pose != self.last else {
            return
        }
        withoutAnimation {
            if pose.frame != self.last?.frame {
                let w = 1 / CGFloat(PingoPetView.columns), h = 1 / CGFloat(PingoPetView.rows)
                self.sprite.contentsRect = CGRect(x: CGFloat(pose.frame % PingoPetView.columns) * w, y: CGFloat(pose.frame / PingoPetView.columns) * h, width: w, height: h)
            }
            // Only now: before its first frame the picture is the whole sheet.
            self.sprite.isHidden = false
            let center = CGPoint(x: pose.feet.x, y: pose.feet.y - PingoPetView.feet.y + PingoPetView.side / 2)
            self.sprite.position = center
            var turn = CATransform3DMakeRotation(pose.degrees * .pi / 180, 0, 0, 1)
            if pose.isMirrored {
                turn = CATransform3DScale(turn, -1, 1, 1)
            }
            self.sprite.transform = turn
            self.shadow.position = CGPoint(x: pose.feet.x, y: pose.shadowY)
            self.shadow.opacity = Float(pose.shadowAlpha)
            self.grip.center = CGPoint(x: center.x, y: center.y + 1)
        }
        self.last = pose
    }

    @objc private func onGrab(_ recognizer: UILongPressGestureRecognizer) {
        let point = recognizer.location(in: self.world), now = CACurrentMediaTime()
        switch recognizer.state {
        case .began:
            self.pressed = (now, point)
            self.trail = [(now, point)]
            self.pet?.grab(at: point)
            self.updateLink()
        case .changed:
            self.trail.append((now, point))
            if self.trail.count > 12 {
                self.trail.removeFirst()
            }
            self.pet?.drag(to: point)
        default:
            let recent = self.trail.filter { now - $0.time < 0.11 }
            self.trail = []
            if recognizer.state == .ended, now - self.pressed.time < 0.26, hypot(point.x - self.pressed.point.x, point.y - self.pressed.point.y) < 6 {
                self.pet?.hop()
                return
            }
            var velocity = CGPoint.zero
            if recognizer.state == .ended, let a = recent.first, let b = recent.last, b.time > a.time {
                let t = CGFloat(b.time - a.time)
                velocity = CGPoint(x: (b.point.x - a.point.x) / t, y: (b.point.y - a.point.y) / t)
            }
            self.pet?.release(velocity: velocity)
        }
    }
}

/// CADisplayLink holds its target strongly; this keeps the view free to go away.
private final class DisplayTarget: NSObject {
    private weak var view: PingoPetView?

    init(_ view: PingoPetView) {
        self.view = view
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let view = self.view else {
            link.invalidate()
            return
        }
        view.tick(link)
    }
}
