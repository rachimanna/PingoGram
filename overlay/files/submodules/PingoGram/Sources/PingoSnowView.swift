import UIKit

/// Real snow crystals. The system moves them by itself, so falling snow costs the app nothing per frame.
final class PingoSnowView: UIView {
    enum Place {
        /// Our own pages: big crystals over a winter photo.
        case page
        /// Chats: only small ones, and tinted in the light theme, where white would not show.
        case chat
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
    private let place: Place

    init(_ place: Place) {
        self.place = place
        super.init(frame: .zero)
        self.isUserInteractionEnabled = false
        self.clipsToBounds = true
        let chat = place == .chat
        for i in 0 ..< (chat ? 44 : 24) {
            let big = !chat && i < 7, middle = i < (chat ? 26 : 14)
            let size: CGFloat = big ? .random(in: 17 ... 27) : middle ? .random(in: chat ? 8 ... 12.5 : 9 ... 13) : .random(in: 2.5 ... 4.5)
            let layer = CALayer()
            layer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            layer.opacity = big ? 0.95 : middle ? 0.8 : 0.6
            self.layer.addSublayer(layer)
            self.flakes.append(Flake(
                layer: layer, crystal: middle ? i % 6 : nil,
                x: (CGFloat(i) * 0.618).truncatingRemainder(dividingBy: 1), sway: big ? .random(in: 14 ... 26) : .random(in: 7 ... 15),
                turns: Bool.random() ? 1 : 2, shift: .random(in: 0 ... 6.28), angle: .random(in: 0 ... 6.28),
                spin: (Bool.random() ? 1 : -1) * .random(in: 1.6 ... 4.2),
                duration: big ? .random(in: 17 ... 23) : middle ? .random(in: chat ? 19 ... 27 : 25 ... 32) : .random(in: chat ? 28 ... 40 : 36 ... 48), phase: .random(in: 0 ... 1)
            ))
        }
    }

    required init?(coder: NSCoder) { return nil }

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

    private func restart() {
        let size = self.laidOut
        guard size.width > 0 else {
            return
        }
        let moves = self.isFalling && !UIAccessibility.isReduceMotionEnabled
        for flake in self.flakes {
            func place(_ u: CGFloat) -> CGPoint {
                return CGPoint(x: flake.x * (size.width + 20) - 10 + sin(u * 2 * .pi * flake.turns + flake.shift) * flake.sway, y: -30 + u * (size.height + 60))
            }
            flake.layer.removeAllAnimations()
            withoutAnimation {
                flake.layer.position = place(flake.phase)
                flake.layer.transform = CATransform3DMakeRotation(flake.angle, 0, 0, 1)
            }
            guard moves else {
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
