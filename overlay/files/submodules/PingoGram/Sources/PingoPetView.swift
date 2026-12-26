import UIKit

/// Draws Pingo and passes the finger to him. All he does is decided in Rust (`PingoPet`).
public final class PingoPetView: UIView {
    /// How big he is. Everything of his is measured at 1 and shrunk together, so his step still matches his feet.
    private static let scale: CGFloat = 0.85
    private static let side: CGFloat = 100
    private static let feet = CGPoint(x: 50, y: 87)
    private static let restFrame = 24
    /// Eight frames to a picture. Only a few pictures are unpacked at a time: all 26 would take 48 MB.
    private static let framesInStrip = 8, strips = 26, kept = 5
    private static let reader = DispatchQueue(label: "app.pingogram.pet", qos: .userInitiated)

    private let world = UIView()
    private let shadow = CAGradientLayer()
    private let sprite = CALayer()
    private let grip = UIView()
    private let grab = UILongPressGestureRecognizer()
    private var pet: PingoPet?
    private var link: CADisplayLink?
    private var last: PingoPet.Pose?
    /// Unpacked pictures, the one used last at the end.
    private var ready: [(index: Int, image: CGImage)] = []
    private var asked = Set<Int>()
    private var shownStrip: Int?
    private var shownFrame: Int?
    private var isDragged = false
    private var stillTime: CFTimeInterval = 0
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

        self.ask(for: PingoPetView.restFrame / PingoPetView.framesInStrip)
        self.ask(for: 0)
    }

    private func ask(for strip: Int) {
        guard strip < PingoPetView.strips, !self.ready.contains(where: { $0.index == strip }), self.asked.insert(strip).inserted else {
            return
        }
        PingoPetView.reader.async { [weak self] in
            let image = PingoAssets.unpacked("pingo-pet-\(strip)", "png")
            DispatchQueue.main.async {
                guard let self, let image else {
                    return
                }
                self.asked.remove(strip)
                self.ready.append((strip, image))
                if self.ready.count > PingoPetView.kept, let old = self.ready.firstIndex(where: { $0.index != self.shownStrip }) {
                    self.ready.remove(at: old)
                }
                if strip == 0, !self.isLoaded {
                    self.grip.isHidden = false
                    self.isLoaded = true
                    self.pet?.enter()
                    self.updateLink()
                } else if self.link == nil, let last = self.last {
                    self.showFrame(last.frame)
                }
            }
        }
    }

    /// Until its picture is unpacked, a few milliseconds, the frame before stays.
    private func showFrame(_ frame: Int) {
        let strip = frame / PingoPetView.framesInStrip, column = frame % PingoPetView.framesInStrip
        guard let at = self.ready.firstIndex(where: { $0.index == strip }) else {
            self.ask(for: strip)
            return
        }
        withoutAnimation {
            if self.shownStrip != strip {
                self.shownStrip = strip
                self.ready.append(self.ready.remove(at: at))
                self.sprite.contents = self.ready.last?.image
            }
            let width = 1 / CGFloat(PingoPetView.framesInStrip)
            self.sprite.contentsRect = CGRect(x: CGFloat(column) * width, y: 0, width: width, height: 1)
            // Only now: before its first frame the picture is empty.
            self.sprite.isHidden = false
        }
        self.shownFrame = frame
        if column >= 3 {
            self.ask(for: strip + 1)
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
        } else if !active {
            self.ready.removeAll { $0.index != self.shownStrip }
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
            link.add(to: .main, forMode: .common)
            self.link = link
            self.lastTick = 0
            self.pace()
        }
    }

    /// All the frames there are only under a finger; next to none while he stands or sleeps.
    private func pace() {
        guard let link = self.link else {
            return
        }
        let range = self.isDragged ? CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            : self.stillTime > 0.3 ? CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            : CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        if link.preferredFrameRateRange != range {
            link.preferredFrameRateRange = range
        }
    }

    fileprivate func tick(_ link: CADisplayLink) {
        guard let pet = self.pet else {
            return
        }
        let elapsed = self.lastTick == 0 ? link.targetTimestamp - link.timestamp : link.timestamp - self.lastTick
        self.lastTick = link.timestamp
        let pose = pet.step(elapsed)
        let isStill = pose.feet == self.last?.feet && pose.degrees == self.last?.degrees
        self.stillTime = isStill ? self.stillTime + elapsed : 0
        self.pace()
        self.show(pose)
        if UIAccessibility.isReduceMotionEnabled && self.trail.isEmpty && pose.frame == PingoPetView.restFrame {
            self.link?.invalidate()
            self.link = nil
        }
    }

    private func show(_ pose: PingoPet.Pose) {
        if pose.frame != self.shownFrame {
            self.showFrame(pose.frame)
        }
        guard pose != self.last else {
            return
        }
        withoutAnimation {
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
            self.isDragged = true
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
            self.isDragged = false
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
