import UIKit

/// The outline penguin of the logo, drawn once per size.
enum PingoGlyph {
    /// Width to height, as drawn.
    static let ratio: CGFloat = 750.0 / 640.0

    /// A template: it takes the colour of the view that shows it.
    static func image(width: CGFloat, line: CGFloat, eye: CGFloat) -> UIImage {
        let size = CGSize(width: width, height: (width * PingoGlyph.ratio).rounded(.up))
        let image = UIGraphicsImageRenderer(size: size).image { renderer in
            let context = renderer.cgContext
            context.scaleBy(x: width / 640, y: width / 640)
            context.translateBy(x: -180, y: -136)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(line)
            let body = PingoGlyph.body()
            context.addPath(PingoGlyph.wings())
            context.strokePath()
            // The wings go behind the body.
            context.setBlendMode(.clear)
            context.addPath(body)
            context.fillPath()
            context.setBlendMode(.normal)
            context.move(to: CGPoint(x: 400, y: 844))
            context.addLine(to: CGPoint(x: 452, y: 844))
            context.move(to: CGPoint(x: 548, y: 844))
            context.addLine(to: CGPoint(x: 600, y: 844))
            context.addPath(body)
            context.strokePath()
            context.fillEllipse(in: CGRect(x: 524 - eye, y: 286 - eye, width: eye * 2, height: eye * 2))
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    private static func body() -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 608, y: 250))
        self.curves(path, [586, 202, 543, 174, 490, 174, 410, 174, 362, 236, 362, 312, 362, 390, 318, 440, 318, 584])
        self.curves(path, [318, 730, 390, 812, 500, 812, 610, 812, 682, 730, 682, 584, 682, 480, 646, 432, 622, 386])
        self.curves(path, [608, 358, 622, 342, 648, 332])
        path.addLine(to: CGPoint(x: 706, y: 310))
        path.addQuadCurve(to: CGPoint(x: 706, y: 287), control: CGPoint(x: 726, y: 299))
        path.closeSubpath()
        return path
    }

    private static func wings() -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 336, y: 474))
        self.curves(path, [272, 526, 236, 598, 232, 666, 230, 700, 260, 706, 279, 684, 298, 661, 314, 642, 330, 624])
        path.move(to: CGPoint(x: 664, y: 474))
        self.curves(path, [728, 526, 764, 598, 768, 666, 770, 700, 740, 706, 721, 684, 702, 661, 686, 642, 670, 624])
        return path
    }

    private static func curves(_ path: CGMutablePath, _ n: [CGFloat]) {
        for i in stride(from: 0, to: n.count, by: 6) {
            path.addCurve(to: CGPoint(x: n[i + 4], y: n[i + 5]), control1: CGPoint(x: n[i], y: n[i + 1]), control2: CGPoint(x: n[i + 2], y: n[i + 3]))
        }
    }
}

/// The penguin beside the name of a person who also uses PingoGram, with tiny stars and a short "Нажми".
public final class PingoProfileBadge: UIControl {
    public static let size = CGSize(width: 24, height: 29)
    /// Between the penguin and what stands to its right.
    public static let gap: CGFloat = 6

    private static let glyph = PingoGlyph.image(width: 24, line: 54, eye: 34)
    private static let brightStar = PingoProfileBadge.star(shadow: false)
    private static let shadedStar = PingoProfileBadge.star(shadow: true)
    /// Centre from the badge's corner, size, and when in the cycle each star lights up.
    private static let stars: [(CGPoint, CGFloat, Double)] = [
        (CGPoint(x: -5, y: 5.5), 8, 0), (CGPoint(x: 26, y: -1.5), 6, 0.7), (CGPoint(x: -7.5, y: 22), 5, 1.3), (CGPoint(x: 26, y: 30.5), 6, 1.8)
    ]

    public var open: (() -> Void)?

    private let picture = UIImageView(image: PingoProfileBadge.glyph)
    private let starLayers = PingoProfileBadge.stars.map { _ in CALayer() }
    private var hint: PingoHintView?
    private var hintColor = UIColor.black
    private var wantsHint = false, hintWasShown = false
    private var seal: PingoSeal?

    override public init(frame: CGRect) {
        super.init(frame: CGRect(origin: frame.origin, size: PingoProfileBadge.size))
        self.isHidden = true
        self.picture.frame = CGRect(origin: .zero, size: PingoProfileBadge.glyph.size)
        self.addSubview(self.picture)
        for (star, (center, side, _)) in zip(self.starLayers, PingoProfileBadge.stars) {
            // The picture has a margin for the shadow: 10 of its 16 points are the star.
            star.bounds = CGRect(x: 0, y: 0, width: side * 1.6, height: side * 1.6)
            star.position = center
            star.opacity = 0
            self.layer.addSublayer(star)
        }
        self.addTarget(self, action: #selector(self.pressed), for: .touchUpInside)
        self.isAccessibilityElement = true
        self.accessibilityLabel = "Пользуется PingoGram"
        self.accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { return nil }

    /// `color` is the name's own colour. The hint appears once per opened profile. In the user's own profile a
    /// verification mark may take the penguin's place.
    public func update(color: UIColor, isShown: Bool, showsHint: Bool, seal: PingoSeal? = nil, sealColor: UIColor? = nil) {
        let color = seal == nil ? color : sealColor ?? color
        if self.seal != seal {
            self.seal = seal
            self.picture.image = seal?.image(size: PingoSeal.nameSize) ?? PingoProfileBadge.glyph
            let size = self.picture.image?.size ?? .zero
            // The mark is smaller than the penguin and stands close to the name.
            self.picture.frame = seal == nil ? CGRect(origin: .zero, size: size) : CGRect(x: PingoProfileBadge.size.width - size.width + 1, y: (PingoProfileBadge.size.height - size.height) / 2, width: size.width, height: size.height)
            self.starLayers.forEach { $0.isHidden = seal != nil }
            self.isUserInteractionEnabled = seal == nil
            self.accessibilityTraits = seal == nil ? .button : .image
            self.accessibilityLabel = seal.map { $0.note ?? "Верифицирован" } ?? "Пользуется PingoGram"
            self.refresh()
        }
        if self.picture.tintColor != color || self.starLayers[0].contents == nil {
            self.picture.tintColor = color
            self.hintColor = color
            var white: CGFloat = 0
            color.getWhite(&white, alpha: nil)
            // White stars need a soft edge on a light page.
            let image = (white > 0.5 ? PingoProfileBadge.brightStar : PingoProfileBadge.shadedStar).cgImage
            withoutAnimation { self.starLayers.forEach { $0.contents = image } }
        }
        self.wantsHint = showsHint
        guard self.isHidden == isShown else {
            return
        }
        self.isHidden = !isShown
        self.refresh()
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        self.refresh()
    }

    private func refresh() {
        guard self.window != nil, !self.isHidden, self.seal == nil else {
            self.starLayers.forEach { $0.removeAnimation(forKey: "twinkle") }
            return
        }
        self.twinkle()
        if self.wantsHint, !self.hintWasShown {
            self.hintWasShown = true
            let hint = PingoHintView(color: self.hintColor)
            hint.layer.position = CGPoint(x: PingoProfileBadge.size.width / 2, y: -5)
            self.addSubview(hint)
            self.hint = hint
            hint.play { [weak self, weak hint] in
                hint?.removeFromSuperview()
                self?.hint = nil
            }
        }
    }

    private func twinkle() {
        guard !UIAccessibility.isReduceMotionEnabled else {
            withoutAnimation { self.starLayers.forEach { $0.opacity = 0.9 } }
            return
        }
        let now = CACurrentMediaTime()
        for (star, (_, _, delay)) in zip(self.starLayers, PingoProfileBadge.stars) where star.animation(forKey: "twinkle") == nil {
            let times: [NSNumber] = [0, 0.22, 0.4, 0.62, 1]
            let light = CAKeyframeAnimation(keyPath: "opacity")
            light.values = [0, 1, 0.9, 0, 0]
            light.keyTimes = times
            let grow = CAKeyframeAnimation(keyPath: "transform.scale")
            grow.values = [0.2, 1, 0.8, 0.2, 0.2]
            grow.keyTimes = times
            let turn = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            turn.values = [-0.35, 0, 0.14, -0.35, -0.35]
            turn.keyTimes = times
            let group = CAAnimationGroup()
            group.animations = [light, grow, turn]
            group.duration = 2.4
            group.repeatCount = .infinity
            group.calm()
            group.beginTime = now + delay
            group.isRemovedOnCompletion = false
            star.add(group, forKey: "twinkle")
        }
    }

    /// Small to look at, comfortable to hit; the hint can be pressed too.
    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return self.bounds.insetBy(dx: -10, dy: -8).contains(point) || self.hint?.frame.contains(point) == true
    }

    override public var isHighlighted: Bool {
        didSet {
            let scale: CGFloat = self.isHighlighted ? 0.86 : 1
            UIView.animate(withDuration: 0.15) { self.picture.transform = CGAffineTransform(scaleX: scale, y: scale) }
        }
    }

    @objc private func pressed() {
        self.hint?.removeFromSuperview()
        self.hint = nil
        self.open?()
    }

    private static func star(shadow: Bool) -> UIImage {
        return UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { renderer in
            let path = CGMutablePath()
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { return CGPoint(x: 3 + x / 2, y: 3 + y / 2) }
            path.move(to: at(10, 0))
            path.addCurve(to: at(20, 10), control1: at(10.9, 6.2), control2: at(13.8, 9.1))
            path.addCurve(to: at(10, 20), control1: at(13.8, 10.9), control2: at(10.9, 13.8))
            path.addCurve(to: at(0, 10), control1: at(9.1, 13.8), control2: at(6.2, 10.9))
            path.addCurve(to: at(10, 0), control1: at(6.2, 9.1), control2: at(9.1, 6.2))
            path.closeSubpath()
            let context = renderer.cgContext
            context.setFillColor(UIColor.white.cgColor)
            for (radius, tone) in shadow ? [(3, color(0x4a6f96, 0.7)), (1.2, color(0x33485f, 1))] : [(CGFloat(2.5), color(0xffffff, 0.6))] {
                context.setShadow(offset: .zero, blur: radius, color: tone.cgColor)
                context.addPath(path)
                context.fillPath()
            }
        }
    }
}

/// "Нажми" in a small bubble whose tail points at the penguin. Its anchor is the tip of the tail.
private final class PingoHintView: UIView {
    init(color fill: UIColor) {
        let label = UILabel()
        label.text = "Нажми"
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        var white: CGFloat = 0
        fill.getWhite(&white, alpha: nil)
        label.textColor = white > 0.5 ? .black : .white
        label.sizeToFit()
        let width = ceil(label.bounds.width) + 20, height: CGFloat = 27, tail: CGFloat = 5
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: height + tail))
        self.isUserInteractionEnabled = false
        self.isAccessibilityElement = false
        let shape = UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: width, height: height), cornerRadius: height / 2)
        let tip = CGPoint(x: width - 14, y: height + tail)
        let point = UIBezierPath()
        point.move(to: CGPoint(x: tip.x - 7, y: height - 2))
        point.addQuadCurve(to: CGPoint(x: tip.x - 1.5, y: tip.y - 1), controlPoint: CGPoint(x: tip.x - 5, y: height))
        point.addQuadCurve(to: CGPoint(x: tip.x + 1.5, y: tip.y - 1), controlPoint: tip)
        point.addQuadCurve(to: CGPoint(x: tip.x + 7, y: height - 2), controlPoint: CGPoint(x: tip.x + 5, y: height))
        point.close()
        for path in [shape, point] {
            let part = CAShapeLayer()
            part.path = path.cgPath
            part.fillColor = fill.cgColor
            self.layer.addSublayer(part)
        }
        label.center = CGPoint(x: width / 2, y: height / 2)
        self.addSubview(label)
        self.layer.anchorPoint = CGPoint(x: tip.x / width, y: 1)
        self.layer.opacity = 0
    }

    required init?(coder: NSCoder) { return nil }

    func play(_ done: @escaping () -> Void) {
        let length = 4.2
        let light = CAKeyframeAnimation(keyPath: "opacity")
        light.values = [0, 1, 1, 0]
        light.keyTimes = [0, 0.07, 0.92, 1]
        var parts: [CAAnimation] = [light]
        if !UIAccessibility.isReduceMotionEnabled {
            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = [0.5, 1.06, 1, 1, 0.8]
            scale.keyTimes = [0, 0.07, 0.11, 0.92, 1]
            let nod = CAKeyframeAnimation(keyPath: "transform.translation.y")
            nod.values = [0, 0, -3, 0, -3, 0, 0]
            nod.keyTimes = [0, 0.2, 0.3, 0.4, 0.5, 0.6, 1]
            nod.calculationMode = .cubic
            parts += [scale, nod]
        }
        let group = CAAnimationGroup()
        group.animations = parts
        group.duration = length
        group.beginTime = CACurrentMediaTime() + 0.5
        self.layer.add(group, forKey: "hint")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + length, execute: done)
    }
}
