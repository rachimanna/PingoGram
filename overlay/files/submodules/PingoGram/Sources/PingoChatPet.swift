import UIKit

/// Pixel Pingo skating along the top edge of the message field, or of a card in our settings. One small picture holds
/// all his poses, and the system plays them by itself: the app does no work while he moves. He takes touches only while a
/// newer PingoGram is out: a tap on him opens the window about it.
public final class PingoChatPet: UIView {
    static let changed = Notification.Name("PingoChatPetChanged")

    private enum Move {
        case skate, jump, rest, scoop, walk

        /// The poses in the order they are shown.
        func pose(_ step: Int) -> Int {
            let poses = self.poses
            return poses.lowerBound + (self == .scoop ? PingoChatPet.throwing[step / 2 % PingoChatPet.throwing.count] : (self == .walk ? step : step / 2) % poses.count)
        }

        /// Where his poses are in the picture.
        var poses: Range<Int> {
            switch self {
            case .skate: return 0 ..< 8
            case .jump: return 8 ..< 16
            case .rest: return 16 ..< 26
            case .scoop: return 26 ..< 36
            case .walk: return 36 ..< 40
            }
        }
    }

    /// A part of what he does: how long, where along the edge he ends up (0 is left, 1 is right), which way he looks, and
    /// where the snowball lands if he throws one.
    private struct Part {
        let move: Move
        let steps: Int
        let end: CGFloat
        let looksLeft: Bool
        var target: CGFloat?
    }

    static let cell = CGSize(width: 42, height: 36)
    static let poses = 40
    /// He takes a pose for one step when he walks and for two otherwise.
    private static let step: CFTimeInterval = 0.11
    /// To the left end and back on skates.
    private static let script = [
        Part(move: .skate, steps: 48, end: 0, looksLeft: true), Part(move: .jump, steps: 16, end: 0, looksLeft: true), Part(move: .rest, steps: 20, end: 0, looksLeft: true),
        Part(move: .skate, steps: 48, end: 1, looksLeft: false), Part(move: .rest, steps: 20, end: 1, looksLeft: false), Part(move: .jump, steps: 16, end: 1, looksLeft: false),
    ]
    /// He gathers snow, presses it into a ball, swings and throws. The ball leaves his hand at `release`.
    private static let throwing = [0, 1, 2, 1, 2, 1, 2, 3, 4, 3, 4, 5, 6, 6, 7, 8, 9, 9], release = 28
    /// Through the snow: a ball ahead of him halfway, and one across the whole edge from each end.
    private static let snowScript = [
        Part(move: .walk, steps: 44, end: 0.5, looksLeft: true), Part(move: .scoop, steps: 36, end: 0.5, looksLeft: true, target: 0.03),
        Part(move: .walk, steps: 44, end: 0, looksLeft: true), Part(move: .rest, steps: 12, end: 0, looksLeft: false), Part(move: .scoop, steps: 36, end: 0, looksLeft: false, target: 0.8), Part(move: .rest, steps: 20, end: 0, looksLeft: false),
        Part(move: .walk, steps: 44, end: 0.5, looksLeft: false), Part(move: .scoop, steps: 36, end: 0.5, looksLeft: false, target: 0.97),
        Part(move: .walk, steps: 44, end: 1, looksLeft: false), Part(move: .rest, steps: 12, end: 1, looksLeft: true), Part(move: .scoop, steps: 36, end: 1, looksLeft: true, target: 0.2), Part(move: .rest, steps: 20, end: 1, looksLeft: true),
    ]
    /// Where he stands above the edge when it lies under snow. The snow in front of him hides his soles.
    private static let depth: CGFloat = 6

    private let sprite = CALayer(), ball = CALayer(), snow = CALayer(), puff = CALayer()
    /// Crumbs that fly when he digs and when a ball bursts.
    private let crumbs = (0 ..< 7).map { _ in CALayer() }
    private let isAlwaysThere: Bool, isInSnow: Bool, staysInPlace: Bool
    /// The poses of the user's own skin, if there is one. Without it he is the penguin.
    private var skin: PingoSkin.Sheet?
    private var isLoadingSkin = false
    /// Whether he is among snow now.
    private var showsSnow = false
    private var snowWidth: CGFloat = 0
    private var isBusy = false
    private var walk: CGFloat = -1
    /// When he set out. A new width or a page that comes back finds him where he would be anyway.
    private var began: CFTimeInterval?
    private enum Life { case none, still, moving, asleep }
    private var idleTimer: Timer?
    private var sleepingSince: CFTimeInterval?
    private var sleepMark: UILabel?
    private static let idleDelay: TimeInterval = 40
    private var life = Life.none
    private var heat = PingoHeat.cool
    /// What he says about an update, now and then.
    private var note: UILabel?
    private static let noteTime: TimeInterval = 8

    /// In our settings he does not depend on the switches for chats.
    public init(isAlwaysThere: Bool = false, isInSnow: Bool = false, staysInPlace: Bool = false) {
        self.isAlwaysThere = isAlwaysThere
        self.isInSnow = isInSnow
        self.staysInPlace = staysInPlace
        super.init(frame: .zero)
        self.isUserInteractionEnabled = !isAlwaysThere
        self.accessibilityElementsHidden = true
        self.isHidden = true
        if !isAlwaysThere {
            self.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapped)))
        }
        self.sprite.anchorPoint = CGPoint(x: 0.5, y: 1)
        self.dress(nil)
        // The corners of the snow keep their shape, its middle is as long as the edge.
        self.snow.contentsScale = 3
        self.snow.contentsCenter = CGRect(x: 0.08, y: 0, width: 0.84, height: 1)
        // From one picture: the ball, three crumbs and the snow dust.
        func part(_ x: CGFloat, _ side: CGFloat, _ layer: CALayer) {
            layer.contentsRect = CGRect(x: x / 49, y: 0, width: side / 49, height: side / 22)
            layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            layer.opacity = 0
        }
        part(0, 12, self.ball)
        part(27, 22, self.puff)
        for (i, crumb) in self.crumbs.enumerated() {
            part(12 + CGFloat(i % 3) * 5, 5, crumb)
        }
        // The snow lies before his feet, and a ball that lands goes into it.
        for layer in [self.sprite, self.ball, self.snow, self.puff] + self.crumbs {
            self.layer.addSublayer(layer)
        }
        let center = NotificationCenter.default
        for name in [PingoChatPet.changed, UIApplication.didBecomeActiveNotification, PingoHeat.changed] {
            center.addObserver(self, selector: #selector(self.somethingChanged), name: name, object: nil)
        }
    }

    /// Puts on the user's skin or takes it off. The place he is at does not change.
    private func dress(_ skin: PingoSkin.Sheet?) {
        self.skin = skin
        self.life = .none
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.sprite.removeAllAnimations()
        self.sprite.contentsRect = self.rect(Move.rest.poses.lowerBound)
        // One of the penguin's squares is not a whole number of pixels, so they are drawn twice as large and smoothed at
        // the edges: none looks thicker than the next. Magnified, on the skin page, they stay sharp.
        self.sprite.magnificationFilter = skin == nil && self.staysInPlace ? .nearest : .linear
        if let skin {
            self.sprite.contents = skin.picture
        } else {
            PingoAssets.load("pingo-walk", "png") { [weak self] picture in
                if let self, self.skin == nil {
                    withoutAnimation {
                        self.sprite.contents = picture
                    }
                }
            }
        }
        CATransaction.commit()
    }

    private func followSkin() {
        guard !self.isLoadingSkin else {
            return
        }
        if !PingoSkin.isOn {
            if self.skin != nil {
                self.dress(nil)
            }
            return
        }
        // Nobody sees him now, so the poses need not be in memory.
        guard !self.isHidden, self.window != nil else {
            return
        }
        self.isLoadingSkin = true
        PingoSkin.load(dot: PingoChatPet.dot) { [weak self] skin in
            guard let self else {
                return
            }
            self.isLoadingSkin = false
            if self.skin !== skin {
                self.dress(skin)
                self.refresh()
            }
        }
    }

    required init?(coder: NSCoder) { return nil }

    /// He is touched where he is seen, not where he set out from. Everything beside him belongs to the chat.
    override public func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !self.isAlwaysThere, !self.isHidden, self.life != .none, PingoUpdate.found != nil else {
            return nil
        }
        let place = (self.sprite.presentation() ?? self.sprite).frame.insetBy(dx: -1, dy: -4)
        return place.contains(point) || self.note?.frame.contains(point) == true ? self : nil
    }

    @objc private func tapped() {
        guard PingoUpdate.found != nil else {
            return
        }
        self.window?.endEditing(true)
        PingoUpdate.show?()
    }

    override public func accessibilityActivate() -> Bool {
        self.tapped()
        return PingoUpdate.found != nil
    }

    /// He stands still beside it. It is blue with white letters, so it can be read on any chat background.
    private func say(_ text: String) {
        let note = UILabel()
        note.text = text
        note.font = .systemFont(ofSize: 14, weight: .semibold)
        note.textColor = .white
        note.textAlignment = .center
        note.adjustsFontSizeToFitWidth = true
        note.minimumScaleFactor = 0.7
        note.backgroundColor = UIColor(red: 0, green: 0.408, blue: 0.812, alpha: 1)
        note.layer.cornerRadius = 15
        note.layer.cornerCurve = .continuous
        note.clipsToBounds = true
        self.note = note
        self.addSubview(note)
        self.placeNote()
        self.turn(left: true)
        self.began = nil
        if !UIAccessibility.isReduceMotionEnabled {
            note.alpha = 0
            UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseOut) {
                note.alpha = 1
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + PingoChatPet.noteTime) { [weak self, weak note] in
            guard let self, let note, self.note === note else {
                return
            }
            self.hush()
            self.refresh()
        }
    }

    private func placeNote() {
        guard let note = self.note else {
            return
        }
        let end = self.walk + 6, width = min(ceil(note.intrinsicContentSize.width) + 24, end)
        note.frame = CGRect(x: end - width, y: floor((PingoChatPet.height - 30) / 2) - 4, width: width, height: 30)
    }

    private func hush() {
        guard let note = self.note else {
            return
        }
        self.note = nil
        self.turn(left: false)
        UIView.animate(withDuration: 0.15, animations: {
            note.alpha = 0
        }, completion: { _ in
            note.removeFromSuperview()
        })
    }

    private func turn(left: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.sprite.transform = CATransform3DMakeScale(left ? -1 : 1, 1, 1)
        CATransaction.commit()
    }

    /// How tall he is above the field.
    public static var height: CGFloat {
        return self.cell.height * self.dot + self.depth
    }

    /// Whether the user wants him in chats.
    public static var isWanted: Bool {
        return PingoCore.shared?.isOn(.chatPet) == true
    }

    /// A sixth larger than one point: his cell is still a whole number of pixels on every screen.
    static let dot: CGFloat = 7 / 6

    static var size: CGSize {
        return CGSize(width: self.cell.width * self.dot, height: self.cell.height * self.dot)
    }

    private func rect(_ pose: Int) -> CGRect {
        let columns = self.skin == nil ? PingoChatPet.poses : PingoSkin.columns, rows = (PingoChatPet.poses + columns - 1) / columns
        return CGRect(x: CGFloat(pose % columns) / CGFloat(columns), y: CGFloat(pose / columns) / CGFloat(rows), width: 1 / CGFloat(columns), height: 1 / CGFloat(rows))
    }

    /// `isBusy` is while the place above the field is taken, as by a recording or a list of suggestions.
    public func update(width: CGFloat, isBusy: Bool) {
        self.isBusy = isBusy
        let size = PingoChatPet.size, walk = max(0, width - size.width)
        if walk != self.walk {
            self.walk = walk
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.sprite.bounds = CGRect(origin: .zero, size: size)
            self.sprite.position = CGPoint(x: walk + size.width / 2, y: PingoChatPet.height)
            CATransaction.commit()
            self.placeNote()
            self.life = .none
        }
        self.refresh()
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        self.refresh()
    }

    /// Actual edits, not changes to the field's height, cursor or keyboard.
    public func inputChanged() {
        guard !self.isAlwaysThere else { return }
        if self.sleepingSince != nil {
            self.wake()
            self.refresh()
        } else {
            self.idleTimer?.fireDate = Date(timeIntervalSinceNow: Self.idleDelay)
        }
    }

    private func wake() {
        if let since = self.sleepingSince, let began = self.began {
            self.began = began + (CACurrentMediaTime() - since)
        }
        self.sleepingSince = nil
        self.sleepMark?.removeFromSuperview()
        self.sleepMark = nil
    }

    private func scheduleSleep(after delay: TimeInterval) {
        guard !self.isAlwaysThere, self.idleTimer == nil else { return }
        self.idleTimer = Timer.scheduledTimer(timeInterval: delay, target: self, selector: #selector(self.restIfIdle(_:)), userInfo: nil, repeats: false)
    }

    @objc private func restIfIdle(_ timer: Timer) {
        guard timer === self.idleTimer else { return }
        self.idleTimer = nil
        guard self.life == .moving, self.window != nil, let began = self.began else { return }
        let now = CACurrentMediaTime()
        let steps = Double(self.script.reduce(0) { $0 + $1.steps })
        var phase = ((now - began) / PingoChatPet.step).truncatingRemainder(dividingBy: steps)
        for part in self.script {
            if phase < Double(part.steps) {
                // Finish any jump or throw before resting on the edge.
                if part.move == .jump || part.move == .scoop {
                    self.scheduleSleep(after: (Double(part.steps) - phase) * PingoChatPet.step + 0.02)
                    return
                }
                break
            }
            phase -= Double(part.steps)
        }
        self.sleepingSince = now
        self.refresh()
    }

    private func showSleep() {
        let visible = self.sprite.presentation() ?? self.sprite
        let x = min(self.walk + Self.size.width / 2, max(Self.size.width / 2, visible.position.x))
        let left = visible.transform.m11 < 0
        let sleep = CAAnimationGroup()
        func hold(_ key: String, _ value: Any) -> CABasicAnimation {
            let animation = CABasicAnimation(keyPath: key)
            animation.fromValue = value
            animation.toValue = value
            animation.duration = 1
            return animation
        }
        // His existing blink frame, including when a custom skin is worn.
        sleep.animations = [hold("contentsRect", NSValue(cgRect: self.rect(25))), hold("position.x", x), hold("transform.scale.x", left ? -1 : 1)]
        sleep.duration = 1
        sleep.repeatCount = .infinity
        self.sprite.add(sleep, forKey: "life")
        let mark = self.sleepMark ?? UILabel()
        mark.isUserInteractionEnabled = false
        mark.isAccessibilityElement = false
        mark.text = "z Z"
        mark.textColor = .white
        mark.shadowColor = UIColor.black.withAlphaComponent(0.65)
        mark.shadowOffset = CGSize(width: 0, height: 1)
        mark.font = .systemFont(ofSize: 11, weight: .bold)
        mark.sizeToFit()
        mark.frame.origin = CGPoint(x: x > self.bounds.midX ? x - 24 : x + 7, y: 1)
        if self.sleepMark == nil {
            self.sleepMark = mark
            self.addSubview(mark)
        }
        let breath = CABasicAnimation(keyPath: "opacity")
        breath.fromValue = 0.45
        breath.toValue = 1
        breath.duration = 1.4
        breath.autoreverses = true
        breath.repeatCount = .infinity
        mark.layer.add(breath, forKey: "sleep")
    }

    /// Some of these come on other threads.
    @objc private func somethingChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.refresh()
        }
    }

    private func laySnow() {
        let width = self.showsSnow ? self.walk + PingoChatPet.size.width : 0
        guard width != self.snowWidth else {
            return
        }
        self.snowWidth = width
        withoutAnimation {
            // The edge is in the middle of the picture: half of the snow lies on it, half hangs down.
            self.snow.frame = CGRect(x: 0, y: PingoChatPet.height - 13, width: width, height: 26)
            self.sprite.position.y = PingoChatPet.height - (width > 0 ? PingoChatPet.depth : 0)
        }
        guard width > 0, self.snow.contents == nil else {
            return
        }
        PingoAssets.load("pingo-ledge@3x", "png") { [weak self] picture in
            withoutAnimation {
                self?.snow.contents = picture
            }
        }
        PingoAssets.load("pingo-snowball@3x", "png") { [weak self] picture in
            guard let self else {
                return
            }
            withoutAnimation {
                for layer in [self.ball, self.puff] + self.crumbs {
                    layer.contents = picture
                }
            }
        }
    }

    private func refresh() {
        let showsSnow = self.isAlwaysThere ? self.isInSnow : PingoCore.shared?.isOn(.petSnow) == true
        if showsSnow != self.showsSnow || self.heat != PingoHeat.current {
            self.heat = PingoHeat.current
            if showsSnow != self.showsSnow {
                self.showsSnow = showsSnow
                self.began = nil
            }
            self.life = .none
        }
        if self.walk >= 0 {
            self.laySnow()
        }
        withoutAnimation { self.snow.isHidden = !self.showsSnow }
        self.isHidden = self.isBusy || (self.walk <= 0 && !self.staysInPlace) || !(self.isAlwaysThere || PingoChatPet.isWanted)
        self.followSkin()
        // The system draws him by itself, so neither saving power nor a warm phone is a reason to stop: he only gets fewer
        // frames. "Reduce Motion" is about screens that fly and zoom; he is small, and the user asked for him.
        let life: Life
        if self.isHidden || self.window == nil {
            life = .none
        } else {
            if !self.isAlwaysThere {
                let version = PingoUpdate.found
                self.accessibilityElementsHidden = version == nil
                self.isAccessibilityElement = version != nil
                self.accessibilityTraits = .button
                self.accessibilityLabel = "Пинго: вышло обновление"
                // Only when he comes on screen, so he never jumps to another place.
                if self.life == .none && self.note == nil && self.sprite.animation(forKey: "life") == nil && PingoUpdate.takeReminder() {
                    self.say("Обнови меня")
                }
            }
            life = self.note != nil ? .still : (self.sleepingSince == nil ? .moving : .asleep)
        }
        if life == .moving {
            self.scheduleSleep(after: Self.idleDelay)
        } else {
            self.idleTimer?.invalidate()
            self.idleTimer = nil
            if life != .asleep { self.wake() }
        }
        guard life != self.life || (life != .none && self.sprite.animation(forKey: "life") == nil) else {
            return
        }
        self.life = life
        for layer in [self.ball, self.puff] + self.crumbs {
            layer.removeAllAnimations()
        }
        switch life {
        case .none:
            self.hush()
            self.sprite.removeAllAnimations()
        case .still:
            self.sprite.add(self.resting(), forKey: "life")
        case .asleep:
            self.showSleep()
        case .moving:
            let now = CACurrentMediaTime(), began = self.began ?? now
            self.began = began
            let begins = self.sprite.convertTime(began, from: nil)
            func play(_ animation: CAAnimation, on layer: CALayer) {
                animation.beginTime = begins
                layer.add(animation, forKey: "life")
            }
            play(self.walking(), on: self.sprite)
            if self.showsSnow {
                self.throwBalls(play)
            }
        }
    }

    /// While he says something he stays where he is and only looks around.
    private func resting() -> CAAnimation {
        let poses = Move.rest.poses
        let pose = CAKeyframeAnimation(keyPath: "contentsRect")
        pose.values = poses.map { NSValue(cgRect: self.rect($0)) }
        pose.calculationMode = .discrete
        pose.duration = Double(poses.count) * PingoChatPet.step * 2
        pose.repeatCount = .infinity
        pose.isRemovedOnCompletion = false
        pose.calm()
        return pose
    }

    private var script: [Part] {
        return self.showsSnow || self.staysInPlace ? PingoChatPet.snowScript : PingoChatPet.script
    }

    /// Animations of one layer that go round together with him.
    private func looped(_ animations: [CAKeyframeAnimation]) -> CAAnimation {
        let life = CAAnimationGroup()
        life.animations = animations
        life.duration = Double(self.script.reduce(0) { $0 + $1.steps }) * PingoChatPet.step
        for animation in animations {
            animation.duration = life.duration
        }
        life.repeatCount = .infinity
        // Otherwise the system drops it when the app goes to the background, and he stands still after that.
        life.isRemovedOnCompletion = false
        life.calm()
        return life
    }

    /// `keys` are the steps from the start at which the values are reached.
    private func track(_ path: String, _ keys: [(at: Double, value: Any)], jumps: Bool = false) -> CAKeyframeAnimation {
        let total = Double(self.script.reduce(0) { $0 + $1.steps }), track = CAKeyframeAnimation(keyPath: path)
        track.values = keys.map { $0.value }
        track.keyTimes = keys.map { NSNumber(value: min(1, $0.at / total)) }
        track.calculationMode = jumps ? .discrete : .linear
        if jumps {
            track.keyTimes?.append(1)
        }
        return track
    }

    private func place(_ part: CGFloat) -> CGFloat {
        return PingoChatPet.size.width / 2 + self.walk * part
    }

    private func walking() -> CAAnimation {
        var poses: [(at: Double, value: Any)] = [], places: [(at: Double, value: Any)] = [(0, self.place(1))], sides: [(at: Double, value: Any)] = []
        var at = 0.0
        for part in self.script {
            sides.append((at, part.looksLeft && !self.staysInPlace ? -1 : 1))
            for step in 0 ..< part.steps {
                let pose = part.move.pose(step)
                if step == 0 || pose != part.move.pose(step - 1) {
                    poses.append((at + Double(step), NSValue(cgRect: self.rect(pose))))
                }
            }
            at += Double(part.steps)
            places.append((at, self.place(part.end)))
        }
        return self.looped([self.track("contentsRect", poses, jumps: true), self.track("position.x", places), self.track("transform.scale.x", sides, jumps: true)])
    }

    /// The snow he throws, in time with him: a ball grows under his hand, he lifts and presses it, swings, and it flies in
    /// an arc and bursts where it lands.
    private func throwBalls(_ play: (CAAnimation, CALayer) -> Void) {
        let ground = PingoChatPet.height - PingoChatPet.depth, dot = PingoChatPet.dot
        var spots: [(at: Double, value: Any)] = [], sizes: [(at: Double, value: Any)] = [], lights: [(at: Double, value: Any)] = [(0, 0)]
        var dust = (spots: [(at: Double, value: Any)](), sizes: [(at: Double, value: Any)](), lights: [(at: Double, value: Any)]())
        var pieces = self.crumbs.map { _ in (spots: [(at: Double, value: Any)](), lights: [(at: Double, value: Any)]()) }

        /// Crumbs fly up from `x` and fall back, some of them `way`.
        func scatter(at: Double, x: CGFloat, way: CGFloat, force: CGFloat) {
            for i in pieces.indices {
                let side = CGFloat(i) / CGFloat(pieces.count - 1) * 2 - 1, high = force * (7 + CGFloat(i * 5 % 7) * 1.6), far = force * (side * 11 + way * 5), long = 3.4 + Double(i * 3 % 5) * 0.5
                pieces[i].lights += [(at - 0.01, 0), (at, 1), (at + long * 0.75, 1), (at + long, 0)]
                pieces[i].spots.append((at - 0.01, NSValue(cgPoint: CGPoint(x: x, y: ground))))
                for k in 0 ... 6 {
                    let u = CGFloat(k) / 6
                    pieces[i].spots.append((at + long * Double(u), NSValue(cgPoint: CGPoint(x: x + far * u, y: ground - 4 * high * u * (1 - u) + 1))))
                }
            }
        }
        func smoke(at: Double, x: CGFloat, size: CGFloat, light: Float) {
            let spot = NSValue(cgPoint: CGPoint(x: x, y: ground - 3 * size))
            dust.spots += [(at - 0.01, spot), (at + 6, spot)]
            dust.sizes += [(at - 0.01, 0.3 * size), (at + 1.5, size), (at + 6, 1.35 * size)]
            dust.lights += [(at - 0.01, 0), (at, light), (at + 1.5, light * 0.8), (at + 6, 0)]
        }

        var at = 0.0, from: CGFloat = 1
        for part in self.script {
            if let target = part.target {
                let way: CGFloat = part.looksLeft ? -1 : 1, x = self.place(from)
                func hand(_ side: CGFloat, _ high: CGFloat) -> NSValue {
                    return NSValue(cgPoint: CGPoint(x: x + way * side * dot, y: ground - high * dot))
                }
                // The hand of a photo swings closer to its head.
                let back: CGFloat = self.skin == nil ? 0 : 5
                let low = hand(18, 3), held = hand(20, 14), up = hand(-13 - back, 22), over = hand(3, 37), leaves = at + Double(PingoChatPet.release)
                spots += [(at, low), (at + 13, low), (at + 14.5, held), (at + 21.5, held), (at + 22.3, over), (at + 23, up), (leaves - 1, up), (leaves - 0.5, over)]
                sizes += [(at, 0.2), (at + 2, 0.2), (at + 4, 0.45), (at + 6, 0.45), (at + 8, 0.72), (at + 10, 0.72), (at + 12, 1), (at + 16, 1), (at + 17, 0.86), (at + 18, 1), (at + 19, 0.88), (at + 20, 0.95)]
                lights += [(at + 2, 0), (at + 2.5, 1)]
                for (i, dig) in [2.0, 6, 10].enumerated() where i != 1 {
                    scatter(at: at + dig, x: x + way * 18 * dot, way: way, force: 0.55)
                }
                smoke(at: at + 6, x: x + way * 18 * dot, size: 0.55, light: 0.6)

                // It leaves the hand in front of him and falls into the snow.
                let begin = CGPoint(x: x + way * 17 * dot, y: ground - 21 * dot), end = CGPoint(x: self.place(target), y: ground + 2)
                let far = abs(end.x - begin.x), air = min(13, max(5, Double(far) / 26)), high = 10 + far * 0.09
                for k in 0 ... 14 {
                    let u = CGFloat(k) / 14
                    spots.append((leaves + air * Double(u), NSValue(cgPoint: CGPoint(x: begin.x + (end.x - begin.x) * u, y: begin.y + (end.y - begin.y) * u * u - 4 * high * u * (1 - u)))))
                }
                let lands = leaves + air
                lights += [(lands - 0.05, 1), (lands, 0)]
                sizes += [(lands, 0.95), (lands + 0.1, 0.2)]
                scatter(at: lands, x: end.x, way: way, force: 1)
                smoke(at: lands, x: end.x, size: 1, light: 0.95)
            }
            at += Double(part.steps)
            from = part.end
        }
        /// From the first step to the last, as the system wants it.
        func whole(_ keys: [(at: Double, value: Any)]) -> [(at: Double, value: Any)] {
            guard let first = keys.first, let last = keys.last else {
                return keys
            }
            return (first.at > 0 ? [(0, first.value)] : []) + keys + (last.at < at ? [(at, last.value)] : [])
        }
        play(self.looped([self.track("position", whole(spots)), self.track("transform.scale", whole(sizes)), self.track("opacity", whole(lights))]), self.ball)
        play(self.looped([self.track("position", whole(dust.spots)), self.track("transform.scale", whole(dust.sizes)), self.track("opacity", whole(dust.lights))]), self.puff)
        for (piece, crumb) in zip(pieces, self.crumbs) {
            play(self.looped([self.track("position", whole(piece.spots)), self.track("opacity", whole(piece.lights))]), crumb)
        }
    }
}
