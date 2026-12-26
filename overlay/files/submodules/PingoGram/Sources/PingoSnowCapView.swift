import UIKit

/// Snow lying on the bubble of a deleted message. The pictures are renders of a 3D model, made for several widths
/// and for the two corners a bubble can have, so the snow is never stretched much and follows the corner.
public final class PingoSnowCapView: UIView {
    /// Where the bubble's body is inside its picture (the rest is the tail), and which top corners are tight.
    private final class Outline {
        let left, right: CGFloat
        let tightLeft, tightRight: Bool

        init(_ left: CGFloat, _ right: CGFloat, _ tightLeft: Bool, _ tightRight: Bool) {
            self.left = left
            self.right = right
            self.tightLeft = tightLeft
            self.tightRight = tightRight
        }
    }

    private static let widths: [CGFloat] = [70, 100, 140, 190, 250, 330]
    /// Around the bubble's top edge in every picture.
    private static let margin: CGFloat = 4, above: CGFloat = 13, height: CGFloat = 36
    private static let outlines = NSCache<UIImage, Outline>()
    private static let marks = NSCache<UIColor, UIImage>()
    /// Unpacked pictures. The system empties this by itself when memory runs low.
    private static let pictures = NSCache<NSString, CGImage>()
    /// Messages whose snowfall was already shown, so scrolling back does not play it again.
    private nonisolated(unsafe) static var played = Set<String>()
    private nonisolated(unsafe) static var lastFalls: [CFTimeInterval] = []

    private var drawn: (size: CGSize, shape: UIImage)?
    private let cap = CALayer()
    private let parts = [CALayer(), CALayer(), CALayer()]

    override public init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        for part in self.parts {
            self.cap.addSublayer(part)
        }
        self.layer.addSublayer(self.cap)
    }

    required init?(coder: NSCoder) { return nil }

    /// `shape` is the bubble's own outline, one point larger than `size` on each side.
    public func update(size: CGSize, shape: UIImage, isDark: Bool, message: String, deletedAt: Int32) {
        // Telegram lays a bubble out again and again; nearly always nothing changed.
        if self.drawn?.size != size || self.drawn?.shape !== shape {
            self.drawn = (size, shape)
            self.draw(size: size, shape: shape)
        }
        let age = Date().timeIntervalSince1970 - Double(deletedAt)
        if age < 4, !self.cap.isHidden, PingoSnowCapView.played.insert(message).inserted, !UIAccessibility.isReduceMotionEnabled {
            self.settle(width: size.width, isDark: isDark)
        }
    }

    private func draw(size: CGSize, shape: UIImage) {
        self.frame = CGRect(origin: .zero, size: size)
        let outline = PingoSnowCapView.outline(of: shape)
        let width = size.width - outline.left - outline.right
        guard width > 24 else {
            self.cap.isHidden = true
            return
        }
        let drawn = PingoSnowCapView.widths.min { abs($0 - width) < abs($1 - width) } ?? 190
        // The ends keep their size, only the middle gives.
        let whole = drawn + PingoSnowCapView.margin * 2, end = min(floor(whole * 0.3), floor((width + PingoSnowCapView.margin * 2) / 2))
        let middle = width + PingoSnowCapView.margin * 2 - end * 2
        withoutAnimation {
            self.cap.isHidden = false
            self.cap.frame = CGRect(x: outline.left - PingoSnowCapView.margin, y: -PingoSnowCapView.above, width: width + PingoSnowCapView.margin * 2, height: PingoSnowCapView.height)
            let places: [(x: CGFloat, width: CGFloat, from: CGFloat, take: CGFloat, tight: Bool)] = [
                (0, end, 0, end, outline.tightLeft),
                (end, middle, end, whole - end * 2, outline.tightLeft),
                (end + middle, end, whole - end, end, outline.tightRight),
            ]
            for (part, place) in zip(self.parts, places) {
                self.fill(part, PingoSnowCapView.name(drawn, tight: place.tight))
                part.contentsRect = CGRect(x: place.from / whole, y: 0, width: place.take / whole, height: 1)
                part.frame = CGRect(x: place.x, y: 0, width: place.width, height: PingoSnowCapView.height)
            }
        }
    }

    private static func name(_ width: CGFloat, tight: Bool) -> String {
        return "pingo-cap-\(Int(width))-\(tight ? 8 : 16)@3x"
    }

    /// Unpacked away from the main thread, so even the first deleted message holds nothing up.
    private static func picture(_ name: String, _ done: @escaping (CGImage) -> Void) {
        if let ready = self.pictures.object(forKey: name as NSString) {
            return done(ready)
        }
        PingoAssets.load(name, "png") { picture in
            self.pictures.setObject(picture, forKey: name as NSString)
            done(picture)
        }
    }

    private func fill(_ part: CALayer, _ name: String) {
        part.name = name
        PingoSnowCapView.picture(name) { picture in
            // The bubble may have changed its width while the picture was loading.
            if part.name == name {
                withoutAnimation { part.contents = picture }
            }
        }
    }

    /// Reads the outline from the picture itself: the tail's side and the corners change with the message's
    /// neighbours and with the user's own bubble settings.
    private static func outline(of shape: UIImage) -> Outline {
        if let ready = self.outlines.object(forKey: shape) {
            return ready
        }
        let w = Int(ceil(shape.size.width)) * 2, h = Int(ceil(shape.size.height)) * 2
        var alpha = [UInt8](repeating: 0, count: max(1, w * h))
        alpha.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else {
                return
            }
            context.translateBy(x: 0, y: CGFloat(h))
            context.scaleBy(x: 2, y: -2)
            UIGraphicsPushContext(context)
            shape.draw(in: CGRect(origin: .zero, size: shape.size))
            UIGraphicsPopContext()
        }
        /// Empty points at both ends of a row, without the picture's own margin of one point.
        func empty(_ y: CGFloat) -> (left: CGFloat, right: CGFloat) {
            let row = min(h - 1, Int((y + 1) * 2)) * w
            let solid = (0 ..< w).filter { alpha[row + $0] > 127 }
            guard let first = solid.first, let last = solid.last else {
                return (0, 0)
            }
            return (max(0, CGFloat(first) / 2 - 1), max(0, CGFloat(w - 1 - last) / 2 - 1))
        }
        let body = empty(min(15, shape.size.height / 2 - 1)), top = empty(2)
        let outline = Outline(body.left, body.right, top.left - body.left < 5, top.right - body.right < 5)
        self.outlines.setObject(outline, forKey: shape)
        return outline
    }

    private func settle(width: CGFloat, isDark: Bool) {
        let appear = CABasicAnimation(keyPath: "opacity")
        appear.fromValue = 0
        appear.toValue = 1
        let land = CABasicAnimation(keyPath: "transform.translation.y")
        land.fromValue = -7
        land.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [appear, land]
        group.duration = 0.9
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        self.cap.add(group, forKey: "settle")

        // When a whole chat is deleted, only the first three bubbles get falling flakes.
        let now = CACurrentMediaTime()
        PingoSnowCapView.lastFalls.removeAll { now - $0 > 1.5 }
        guard PingoSnowCapView.lastFalls.count < 3 else {
            return
        }
        PingoSnowCapView.lastFalls.append(now)
        // After this layout pass, so the two do not share one frame.
        DispatchQueue.main.async { [weak self] in
            PingoSnowCapView.picture("pingo-snow-\(isDark ? "dark" : "light")") { sheet in
                self?.fall(sheet, width: width)
            }
        }
    }

    /// Eight crystals out of one picture, all removed together.
    private func fall(_ sheet: CGImage, width: CGFloat) {
        let flakes = CALayer(), now = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { flakes.removeFromSuperlayer() }
        for i in 0 ..< 8 {
            let flake = CALayer(), side = CGFloat.random(in: 7 ... 12)
            flake.contents = sheet
            flake.contentsRect = CGRect(x: CGFloat(i % 6) / 6, y: 0, width: 1.0 / 6, height: 1)
            flake.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            let from = CGPoint(x: .random(in: 0 ... max(1, width)), y: .random(in: -70 ... -34))
            flake.position = from
            flake.opacity = 0
            flakes.addSublayer(flake)
            let fall = CABasicAnimation(keyPath: "position")
            fall.fromValue = NSValue(cgPoint: from)
            fall.toValue = NSValue(cgPoint: CGPoint(x: from.x + .random(in: -12 ... 12), y: .random(in: -4 ... 1)))
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = 2.6
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 0]
            fade.keyTimes = [0, 0.25, 1]
            let group = CAAnimationGroup()
            group.animations = [fall, turn, fade]
            group.duration = .random(in: 0.9 ... 1.6)
            group.beginTime = now + .random(in: 0 ... 0.6)
            group.fillMode = .backwards
            flake.add(group, forKey: "fall")
        }
        self.layer.addSublayer(flakes)
        CATransaction.commit()
    }

    /// The little penguin before "растаяло в 14:32". Safe on any thread.
    public static func mark(_ tint: UIColor) -> UIImage? {
        if let ready = self.marks.object(forKey: tint) {
            return ready
        }
        guard let mark = PingoAssets.image("pingo-mark@3x", "png") else {
            return nil
        }
        let size = CGSize(width: 9, height: 11)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            tint.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            mark.draw(in: CGRect(origin: .zero, size: size), blendMode: .destinationIn, alpha: 1)
        }
        self.marks.setObject(image, forKey: tint)
        return image
    }
}
