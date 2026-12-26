import UIKit

/// A deleted message and where its snow lies. Nil when the message was not deleted.
public struct PingoSnow {
    public enum Place {
        /// On a bubble with this outline; the picture is one point larger than the bubble on each side.
        case bubble(UIImage)
        /// On a photo without a bubble. `tight` is for square corners.
        case photo(tight: Bool)
        /// Along the top of a round video.
        case circle
        /// Along the sticker's own outline. `picture` gives what is drawn now and where, nil while it is loading.
        case sticker(picture: () -> (image: CGImage, frame: CGRect, isMirrored: Bool)?)
    }

    public let place: Place
    public let frame: CGRect
    public let isDark: Bool
    let message: String
    let deletedAt: Int32

    public init?(account: Int64, peer: Int64, space: Int32, id: Int32, place: Place, frame: CGRect, isDark: Bool) {
        guard let time = PingoCore.shared?.deletionTime(account: account, peer: peer, space: space, id: id) else {
            return nil
        }
        self.place = place
        self.frame = frame
        self.isDark = isDark
        self.message = "\(peer):\(space):\(id)"
        self.deletedAt = Int32(time)
    }
}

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

    private final class Sticker {
        let snow: CGImage?
        /// The sticker inside its row's frame.
        let frame: CGRect
        /// How large the picture was: a preview is replaced by a better one.
        let width: Int

        init(snow: CGImage?, frame: CGRect, width: Int) {
            self.snow = snow
            self.frame = frame
            self.width = width
        }
    }

    private static let stickers: NSCache<NSString, Sticker> = {
        let cache = NSCache<NSString, Sticker>()
        cache.countLimit = 40
        return cache
    }()
    private static let queue = DispatchQueue(label: "app.pingogram.sticker-snow", qos: .userInitiated)
    /// The sticker this view shows now; rows are reused while a picture is being made.
    private var sticker: String?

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

    /// Puts exactly this snow on `host`, under `below` or above everything. Rows are reused, so this also takes away
    /// what the previous message left.
    public static func show(_ snow: [PingoSnow], on host: UIView, below: UIView? = nil) {
        var views = host.subviews.compactMap { $0 as? PingoSnowCapView }
        for item in snow {
            let view = views.isEmpty ? PingoSnowCapView() : views.removeFirst()
            if let below, below.superview === host {
                host.insertSubview(view, belowSubview: below)
            } else {
                host.addSubview(view)
            }
            view.show(item)
        }
        for view in views {
            view.removeFromSuperview()
        }
    }

    private func show(_ snow: PingoSnow) {
        let size = snow.frame.size
        if case .sticker = snow.place {
        } else {
            self.sticker = nil
        }
        switch snow.place {
        case let .bubble(shape):
            self.update(size: size, shape: shape, isDark: snow.isDark, message: snow.message, deletedAt: snow.deletedAt)
        case let .photo(tight):
            self.drawn = nil
            self.draw(size: size, outline: Outline(0, 0, tight, tight))
            self.settleOnce(width: size.width, ground: 0, isDark: snow.isDark, message: snow.message, deletedAt: snow.deletedAt)
        case .circle:
            // Drawn around a circle of 212 points, with 16 points of room on each side.
            let scale = size.width / 212
            self.drawWhole("pingo-cap-round@3x", frame: CGRect(x: -16 * scale, y: -16 * scale, width: 244 * scale, height: 80 * scale))
            self.settleOnce(width: size.width, ground: 0, isDark: snow.isDark, message: snow.message, deletedAt: snow.deletedAt)
        case let .sticker(picture):
            if self.sticker != snow.message {
                self.sticker = snow.message
                withoutAnimation { self.cap.isHidden = true }
            }
            self.showSticker(snow, picture: picture, attempts: 12)
        }
        withoutAnimation { self.frame = snow.frame }
    }

    /// What a node shows, when that is an ordinary picture.
    public static func image(_ contents: Any?) -> CGImage? {
        guard let contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else {
            return nil
        }
        return (contents as! CGImage)
    }

    private func showSticker(_ snow: PingoSnow, picture: @escaping () -> (image: CGImage, frame: CGRect, isMirrored: Bool)?, attempts: Int) {
        let key = snow.message as NSString
        let ready = PingoSnowCapView.stickers.object(forKey: key)
        if let ready {
            self.apply(ready, snow)
        }
        guard let current = picture() else {
            if ready == nil {
                // Still loading. A dice or a line of emoji never has a picture and gets a drift instead.
                guard attempts > 0 else {
                    return self.apply(Sticker(snow: nil, frame: .zero, width: 0), snow)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    if let self, self.sticker == snow.message, self.superview != nil {
                        self.showSticker(snow, picture: picture, attempts: attempts - 1)
                    }
                }
            }
            return
        }
        guard ready?.width != current.image.width else {
            return
        }
        PingoSnowCapView.queue.async { [weak self] in
            let sticker = Sticker(snow: PingoStickerSnow.draw(on: current.image, isMirrored: current.isMirrored), frame: current.frame.offsetBy(dx: -snow.frame.minX, dy: -snow.frame.minY), width: current.image.width)
            PingoSnowCapView.stickers.setObject(sticker, forKey: key)
            DispatchQueue.main.async {
                if let self, self.sticker == snow.message {
                    self.apply(sticker, snow)
                }
            }
        }
    }

    private func apply(_ sticker: Sticker, _ snow: PingoSnow) {
        let size = snow.frame.size, ground: CGFloat
        if let picture = sticker.snow {
            let unit = sticker.frame.height / CGFloat(PingoStickerSnow.side), above = unit * CGFloat(PingoStickerSnow.above)
            self.drawWhole(nil, frame: CGRect(x: sticker.frame.minX, y: sticker.frame.minY - above, width: sticker.frame.width, height: sticker.frame.height + above))
            withoutAnimation { self.parts[0].contents = picture }
            ground = sticker.frame.minY + size.height * 0.12
        } else {
            // 148 by 36 points; its ground is 29 points down.
            let width = min(max(size.width * 0.8, 60), 170), scale = width / 148
            self.drawWhole("pingo-drift@3x", frame: CGRect(x: (size.width - width) / 2, y: size.height - 29 * scale, width: width, height: 36 * scale))
            ground = size.height - 14 * scale
        }
        self.settleOnce(width: size.width, ground: ground, isDark: snow.isDark, message: snow.message, deletedAt: snow.deletedAt)
    }

    private func drawWhole(_ name: String?, frame: CGRect) {
        self.drawn = nil
        withoutAnimation {
            self.cap.isHidden = false
            self.cap.frame = frame
            for (i, part) in self.parts.enumerated() {
                part.isHidden = i != 0
            }
            self.parts[0].contentsRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            self.parts[0].frame = CGRect(origin: .zero, size: frame.size)
        }
        if let name {
            self.fill(self.parts[0], name)
        } else {
            self.parts[0].name = nil
        }
    }

    /// `shape` is the bubble's own outline, one point larger than `size` on each side.
    public func update(size: CGSize, shape: UIImage, isDark: Bool, message: String, deletedAt: Int32) {
        // Telegram lays a bubble out again and again; nearly always nothing changed.
        if self.drawn?.size != size || self.drawn?.shape !== shape {
            self.drawn = (size, shape)
            self.draw(size: size, outline: PingoSnowCapView.outline(of: shape))
        }
        self.settleOnce(width: size.width, ground: 0, isDark: isDark, message: message, deletedAt: deletedAt)
    }

    private func settleOnce(width: CGFloat, ground: CGFloat, isDark: Bool, message: String, deletedAt: Int32) {
        let age = Date().timeIntervalSince1970 - Double(deletedAt)
        if age < 4, !self.cap.isHidden, PingoSnowCapView.played.insert(message).inserted, !UIAccessibility.isReduceMotionEnabled {
            self.settle(width: width, ground: ground, isDark: isDark)
        }
    }

    private func draw(size: CGSize, outline: Outline) {
        self.frame = CGRect(origin: .zero, size: size)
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
                part.isHidden = false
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

    private func settle(width: CGFloat, ground: CGFloat, isDark: Bool) {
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
                self?.fall(sheet, width: width, ground: ground)
            }
        }
    }

    /// Eight crystals out of one picture, all removed together.
    private func fall(_ sheet: CGImage, width: CGFloat, ground: CGFloat) {
        let flakes = CALayer(), now = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { flakes.removeFromSuperlayer() }
        for i in 0 ..< 8 {
            let flake = CALayer(), side = CGFloat.random(in: 7 ... 12)
            flake.contents = sheet
            flake.contentsRect = CGRect(x: CGFloat(i % 6) / 6, y: 0, width: 1.0 / 6, height: 1)
            flake.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            let from = CGPoint(x: .random(in: 0 ... max(1, width)), y: ground + .random(in: -70 ... -34))
            flake.position = from
            flake.opacity = 0
            flakes.addSublayer(flake)
            let fall = CABasicAnimation(keyPath: "position")
            fall.fromValue = NSValue(cgPoint: from)
            fall.toValue = NSValue(cgPoint: CGPoint(x: from.x + .random(in: -12 ... 12), y: ground + .random(in: -4 ... 1)))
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
