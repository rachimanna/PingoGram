import UIKit

/// Falling snow for chats and our pages: large soft flakes close by, crystals, and fine snow far away that falls slower.
/// Tinted in light chats, where white would not show. The system moves it by itself, so it costs the app nothing per frame.
final class PingoSnowView: UIView {
    enum Place {
        case page, chat
    }

    private struct Flake {
        let layer: CALayer
        let crystal: Int?
        let x, sway, turns, shift, angle, spin, duration, phase: CGFloat
    }

    private var flakes: [Flake] = []
    private var isDark: Bool?
    private var laidOut = CGSize.zero
    private var isFalling = false
    private var heat = PingoHeat.cool
    /// How many fall on a warm and on a hot phone.
    private static let fewer = 32, few = 18
    private let place: Place

    init(_ place: Place) {
        self.place = place
        super.init(frame: .zero)
        self.isUserInteractionEnabled = false
        self.clipsToBounds = true
        // Mixed, so that whichever part of them falls has all three kinds.
        for i in 0 ..< 56 {
            let isNear = i % 7 == 0, isCrystal = !isNear && i % 3 == 0
            let size: CGFloat = isNear ? .random(in: 9 ... 15) : isCrystal ? .random(in: 7 ... 12) : .random(in: 3 ... 6)
            let layer = CALayer()
            layer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            layer.opacity = isNear ? 0.55 : isCrystal ? 0.85 : 0.8
            self.layer.addSublayer(layer)
            self.flakes.append(Flake(
                layer: layer, crystal: isCrystal ? i / 3 % 6 : nil,
                x: (CGFloat(i) * 0.618).truncatingRemainder(dividingBy: 1), sway: .random(in: 7 ... 18),
                turns: Bool.random() ? 1 : 2, shift: .random(in: 0 ... 6.28), angle: .random(in: 0 ... 6.28),
                spin: (Bool.random() ? 1 : -1) * .random(in: 1.6 ... 4.2),
                duration: isNear ? .random(in: 8 ... 11) : isCrystal ? .random(in: 11 ... 16) : .random(in: 15 ... 23), phase: .random(in: 0 ... 1)
            ))
        }
        for name in [UIApplication.didBecomeActiveNotification, PingoHeat.changed, UIAccessibility.reduceMotionStatusDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(self.somethingChanged), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { return nil }

    /// Starts again if the system stopped it.
    @objc private func somethingChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }
            if self.reduced != UIAccessibility.isReduceMotionEnabled || self.heat != PingoHeat.current || (self.isFalling && self.flakes.first?.layer.animation(forKey: "fall") == nil) {
                self.restart()
            }
        }
    }

    private static func powder(_ white: UIColor) -> CGImage? {
        let size = CGSize(width: 6, height: 6)
        return UIGraphicsImageRenderer(size: size).image { context in
            let colors = [white.cgColor, white.withAlphaComponent(0.7).cgColor, white.withAlphaComponent(0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.34, 0.7]) else {
                return
            }
            let center = CGPoint(x: 3, y: 3)
            context.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: 4.2, options: [])
        }.cgImage
    }

    /// The crystal's own light and shade, turned blue.
    private static func tinted(_ crystal: CGImage, _ tint: UIColor) -> CGImage? {
        let size = CGSize(width: 40, height: 40), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let rect = CGRect(origin: .zero, size: size)
            UIImage(cgImage: crystal).draw(in: rect)
            tint.setFill()
            context.fill(rect, blendMode: .sourceAtop)
        }.cgImage
    }

    func update(size: CGSize, style: PingoStyle) {
        if self.isDark != style.isDark {
            self.isDark = style.isDark
            let tint = self.place == .chat && !style.isDark ? color(0x4f86aa) : nil
            let powder = PingoSnowView.powder(tint ?? .white)
            withoutAnimation {
                for flake in self.flakes where flake.crystal == nil {
                    flake.layer.contents = powder
                }
            }
            PingoAssets.load("pingo-snow-\(style.suffix)", "png") { [weak self] sheet in
                guard let self, self.isDark == style.isDark else {
                    return
                }
                let side = sheet.height
                let crystals = (0 ..< 6).map { i -> CGImage? in
                    let crystal = sheet.cropping(to: CGRect(x: i * side, y: 0, width: side, height: side))
                    return tint.flatMap { tint in crystal.flatMap { PingoSnowView.tinted($0, tint.withAlphaComponent(0.5)) } } ?? crystal
                }
                withoutAnimation {
                    for flake in self.flakes {
                        if let i = flake.crystal {
                            flake.layer.contents = crystals[i]
                        }
                    }
                }
            }
        }
        if self.laidOut != size {
            self.laidOut = size
            self.restart()
        }
    }

    func setFalling(_ falling: Bool) {
        if self.isFalling != falling {
            self.isFalling = falling
            self.restart()
        }
    }

    private var reduced = false

    private func restart() {
        let size = self.laidOut
        guard size.width > 0 else {
            return
        }
        self.reduced = UIAccessibility.isReduceMotionEnabled
        self.heat = PingoHeat.current
        let count = self.heat == .cool ? self.flakes.count : self.heat == .warm ? PingoSnowView.fewer : PingoSnowView.few
        for (i, flake) in self.flakes.enumerated() {
            let isLeftOut = i >= count
            func place(_ u: CGFloat) -> CGPoint {
                return CGPoint(x: flake.x * (size.width + 20) - 10 + sin(u * 2 * .pi * flake.turns + flake.shift) * flake.sway, y: -20 + u * (size.height + 40))
            }
            flake.layer.removeAllAnimations()
            withoutAnimation {
                flake.layer.isHidden = isLeftOut
                flake.layer.position = place(flake.phase)
                flake.layer.transform = CATransform3DMakeRotation(flake.angle, 0, 0, 1)
            }
            guard self.isFalling, !self.reduced, !isLeftOut else {
                continue
            }
            let path = CAKeyframeAnimation(keyPath: "position")
            path.values = (0 ... 24).map { NSValue(cgPoint: place(CGFloat($0) / 24)) }
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = flake.angle
            turn.toValue = flake.angle + flake.spin
            let group = CAAnimationGroup()
            group.animations = [path, turn]
            group.duration = CFTimeInterval(flake.duration)
            group.repeatCount = .infinity
            group.timeOffset = CFTimeInterval(flake.duration * flake.phase)
            group.isRemovedOnCompletion = false
            group.calm()
            flake.layer.add(group, forKey: "fall")
        }
    }
}
