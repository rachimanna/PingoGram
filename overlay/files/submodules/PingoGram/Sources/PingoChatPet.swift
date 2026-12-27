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
            return self == .scoop ? poses.lowerBound + PingoChatPet.throwing[step % PingoChatPet.throwing.count] : poses.lowerBound + step % poses.count
        }

        /// Where his poses are in the picture.
        var poses: Range<Int> {
            switch self {
            case .skate: return 0 ..< 8
            case .jump: return 8 ..< 16
            case .rest: return 16 ..< 26
            case .scoop: return 26 ..< 36
            case .walk: return 40 ..< 44
            }
        }
    }

    static let cell = CGSize(width: 42, height: 36)
    private static let poses = 44, step: CFTimeInterval = 0.22
    /// To the left end and back.
    private static let script: [(move: Move, steps: Int, way: Int)] = [(.skate, 24, -1), (.jump, 8, 0), (.rest, 10, 0), (.skate, 24, 1), (.rest, 10, 0), (.jump, 8, 0)]
    private static let turns = [0, 42]
    /// He bends down, gathers snow, presses it into a ball, swings and throws. The ball leaves his hand at `release`.
    private static let throwing = [0, 1, 2, 1, 2, 3, 4, 3, 4, 5, 6, 7, 8, 9], release = 11
    /// In the picture: the ball, then how it bursts.
    private static let ball = 36, burst = 37 ..< 40
    /// Walks left through the snow, throws a ball to the right, comes back and throws one to the left.
    private static let snowScript: [(move: Move, steps: Int, way: Int)] = [(.walk, 36, -1), (.scoop, 14, 0), (.rest, 10, 0), (.walk, 36, 1), (.scoop, 14, 0), (.rest, 10, 0)]
    /// Steps at which he turns: left at first, then right, then left.
    private static let snowTurns = [0, 36, 96]
    private nonisolated(unsafe) static var lastPicture: CGImage?

    private let sprite = CALayer(), ball = CALayer(), snow = CAShapeLayer(), snowShade = CAShapeLayer()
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
    private enum Life { case none, still, moving }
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
        self.sprite.magnificationFilter = .nearest
        self.sprite.anchorPoint = CGPoint(x: 0.5, y: 1)
        self.ball.magnificationFilter = .nearest
        self.ball.anchorPoint = self.sprite.anchorPoint
        self.ball.opacity = 0
        self.dress(nil)
        self.snow.fillColor = UIColor(red: 0.945, green: 0.957, blue: 0.973, alpha: 1).cgColor
        self.snowShade.fillColor = UIColor(red: 0.71, green: 0.78, blue: 0.89, alpha: 1).cgColor
        // He stands in the snow: a little of it lies before his feet.
        for layer in [self.sprite, self.snowShade, self.snow, self.ball] {
            self.layer.addSublayer(layer)
        }
        let center = NotificationCenter.default
        for name in [PingoChatPet.changed, UIApplication.didBecomeActiveNotification, UIAccessibility.reduceMotionStatusDidChangeNotification, PingoHeat.changed] {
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
        self.ball.removeAllAnimations()
        self.sprite.contentsRect = self.rect(Move.rest.poses.lowerBound)
        self.ball.contentsRect = self.rect(PingoChatPet.ball)
        // A photo is smooth, the penguin is made of squares.
        self.sprite.magnificationFilter = skin == nil ? .nearest : .linear
        if let skin {
            self.sprite.contents = skin.picture
            self.ball.contents = skin.picture
        } else if let picture = PingoChatPet.lastPicture {
            self.sprite.contents = picture
            self.ball.contents = picture
        } else {
            PingoAssets.load("pingo-pixel", "png") { [weak self] picture in
                PingoChatPet.lastPicture = picture
                guard let self, self.skin == nil else {
                    return
                }
                self.sprite.contents = picture
                self.ball.contents = picture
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
        let place = (self.sprite.presentation() ?? self.sprite).frame.insetBy(dx: 8, dy: 0)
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

    static var size: CGSize {
        return CGSize(width: self.cell.width * self.dot, height: self.height)
    }

    private func rect(_ pose: Int) -> CGRect {
        let columns = self.skin == nil ? PingoChatPet.poses : PingoSkin.columns, rows = (PingoChatPet.poses + columns - 1) / columns
        return CGRect(x: CGFloat(pose % columns) / CGFloat(columns), y: CGFloat(pose / columns) / CGFloat(rows), width: 1 / CGFloat(columns), height: 1 / CGFloat(rows))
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
            self.ball.bounds = self.sprite.bounds
            self.ball.position = self.sprite.position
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

    /// Some of these come on other threads.
    @objc private func somethingChanged() {
        DispatchQueue.main.async { [weak self] in
            self?.refresh()
        }
    }

    /// Snow as coarse as he is, higher here and lower there, with a shaded lower edge.
    private func laySnow() {
        let width = self.showsSnow ? self.walk + PingoChatPet.cell.width * PingoChatPet.dot : 0
        guard width != self.snowWidth else {
            return
        }
        self.snowWidth = width
        let dot = PingoChatPet.dot, floor = PingoChatPet.height, count = Int(width / dot)
        let top = CGMutablePath(), shade = CGMutablePath()
        for i in 0 ..< count {
            let x = CGFloat(i)
            // Thins out towards both ends.
            let end = min(1, min(x, CGFloat(count - 1 - i)) / 7)
            let high = max(1, (end * (2.9 + 1.1 * sin(x * 0.21) + 0.9 * sin(x * 0.083 + 2))).rounded())
            let low: CGFloat = end < 1 ? 0 : (1 + sin(x * 0.37 + 1) + 0.7 * sin(x * 0.13)).rounded(.down).clamped(0, 2)
            top.addRect(CGRect(x: x * dot, y: floor - high * dot, width: dot, height: (high + low) * dot))
            shade.addRect(CGRect(x: x * dot, y: floor + low * dot, width: dot, height: dot))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.snow.path = count > 0 ? top : nil
        self.snowShade.path = count > 0 ? shade : nil
        CATransaction.commit()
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
        self.isHidden = self.isBusy || (self.walk <= 0 && !self.staysInPlace) || !(self.isAlwaysThere || PingoChatPet.isWanted)
        self.followSkin()
        // The system draws him by itself, so saving power is no reason to stop. A hot phone is: he stands and blinks.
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
            life = UIAccessibility.isReduceMotionEnabled || self.note != nil || self.heat == .hot ? .still : .moving
        }
        guard life != self.life || (life != .none && self.sprite.animation(forKey: "life") == nil) else {
            return
        }
        self.life = life
        self.ball.removeAllAnimations()
        switch life {
        case .none:
            self.hush()
            self.sprite.removeAllAnimations()
        case .still:
            self.sprite.add(self.resting(), forKey: "life")
        case .moving:
            let now = CACurrentMediaTime(), began = self.began ?? now
            self.began = began
            let animation = self.skating()
            animation.beginTime = self.sprite.convertTime(began, from: nil)
            self.sprite.add(animation, forKey: "life")
            if self.showsSnow {
                let flight = self.flying()
                flight.beginTime = animation.beginTime
                self.ball.add(flight, forKey: "life")
            }
        }
    }

    /// With "Reduce Motion" on he stays where he is and only looks around.
    private func resting() -> CAAnimation {
        let poses = Move.rest.poses
        let pose = CAKeyframeAnimation(keyPath: "contentsRect")
        pose.values = poses.map { NSValue(cgRect: self.rect($0)) }
        pose.calculationMode = .discrete
        pose.duration = Double(poses.count) * PingoChatPet.step
        pose.repeatCount = .infinity
        pose.isRemovedOnCompletion = false
        pose.calm()
        return pose
    }

    private func skating() -> CAAnimation {
        let script = self.showsSnow || self.staysInPlace ? PingoChatPet.snowScript : PingoChatPet.script
        let total = script.reduce(0) { $0 + $1.steps }
        let right = self.sprite.position.x
        var rects: [CGRect] = [], places = [right], placeTimes: [NSNumber] = [0]
        for part in script {
            for step in 0 ..< part.steps {
                rects.append(self.rect(part.move.pose(step)))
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
        let turns = self.staysInPlace ? [0] : self.showsSnow ? PingoChatPet.snowTurns : PingoChatPet.turns
        side.values = self.staysInPlace ? [1] : turns.indices.map { $0 % 2 == 0 ? -1 : 1 }
        side.keyTimes = turns.map { NSNumber(value: Double($0) / Double(total)) } + [1]
        side.calculationMode = .discrete
        let life = CAAnimationGroup()
        life.animations = [pose, place, side]
        life.duration = Double(total) * PingoChatPet.step
        for animation in [pose, place, side] {
            animation.duration = life.duration
        }
        life.repeatCount = .infinity
        // Otherwise the system drops it when the app goes to the background, and he stands still after that.
        life.isRemovedOnCompletion = false
        life.calm()
        return life
    }

    /// The snowball, in time with him: it flies in an arc to the other side of the edge and bursts there.
    private func flying() -> CAAnimation {
        let script = PingoChatPet.snowScript, total = Double(script.reduce(0) { $0 + $1.steps })
        let dot = PingoChatPet.dot, middle = self.sprite.bounds.width / 2, floor = PingoChatPet.height
        // From his hand down to the snow; the ball is drawn at the bottom of its picture.
        let hand = CGPoint(x: 11 * dot, y: 15 * dot), air = 4.0, frames = 16
        var places: [CGPoint] = [CGPoint(x: middle, y: floor)], placeTimes = [0.0]
        var rects = [self.rect(PingoChatPet.ball)], shown: [Float] = [0], times = [0.0]
        var start = 0.0
        for (i, part) in script.enumerated() {
            if part.move == .scoop {
                let way: CGFloat = i < 3 ? 1 : -1, leaves = start + Double(PingoChatPet.release)
                let from = middle + (i < 3 ? 0 : self.walk) + way * hand.x
                let to = middle + self.walk * (i < 3 ? 0.86 : 0.14)
                placeTimes.append(leaves / total - 0.0001)
                places.append(CGPoint(x: from, y: floor - hand.y))
                for k in 0 ... frames {
                    let u = CGFloat(k) / CGFloat(frames)
                    placeTimes.append((leaves + air * Double(u)) / total)
                    places.append(CGPoint(x: from + (to - from) * u, y: floor - hand.y * (1 - u) - 4 * u * (1 - u) * 14 * dot))
                }
                times.append(leaves / total)
                rects.append(self.rect(PingoChatPet.ball))
                shown.append(1)
                for (k, pose) in PingoChatPet.burst.enumerated() {
                    times.append((leaves + air + Double(k) * 0.7) / total)
                    rects.append(self.rect(pose))
                    shown.append(1)
                }
                times.append((leaves + air + 2.1) / total)
                rects.append(self.rect(PingoChatPet.ball))
                shown.append(0)
            }
            start += Double(part.steps)
        }
        let place = CAKeyframeAnimation(keyPath: "position")
        place.values = (places + [places[places.count - 1]]).map { NSValue(cgPoint: $0) }
        place.keyTimes = (placeTimes + [1]).map { NSNumber(value: $0) }
        place.calculationMode = .linear
        let pose = CAKeyframeAnimation(keyPath: "contentsRect")
        pose.values = rects.map { NSValue(cgRect: $0) }
        let light = CAKeyframeAnimation(keyPath: "opacity")
        light.values = shown
        for animation in [pose, light] {
            animation.keyTimes = (times + [1]).map { NSNumber(value: $0) }
            animation.calculationMode = .discrete
        }
        let life = CAAnimationGroup()
        life.animations = [place, pose, light]
        life.duration = total * PingoChatPet.step
        for animation in [place, pose, light] {
            animation.duration = life.duration
        }
        life.repeatCount = .infinity
        life.isRemovedOnCompletion = false
        life.calm()
        return life
    }
}

private extension CGFloat {
    func clamped(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
        return Swift.min(high, Swift.max(low, self))
    }
}
