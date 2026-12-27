import UIKit

/// Where the pictures are. The app sets this once; the default suits a test app.
public enum PingoAssets {
    public nonisolated(unsafe) static var url: (_ name: String, _ type: String) -> URL? = { Bundle.main.url(forResource: $0, withExtension: $1) }

    static func image(_ name: String, _ type: String) -> UIImage? {
        guard let path = self.url(name, type)?.path else {
            return nil
        }
        return UIImage(contentsOfFile: path)
    }

    /// A picture already unpacked, so showing it costs the main thread nothing. Slow: call it away from there.
    static func unpacked(_ name: String, _ type: String) -> CGImage? {
        guard let image = self.image(name, type)?.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }

    /// A photo the way the system likes it on screen: unpacked away from the main thread and, for a JPEG, in less than
    /// half the memory.
    static func photo(_ name: String, _ done: @escaping (UIImage) -> Void) {
        if self.waitingPhotos[name] != nil {
            self.waitingPhotos[name]?.append(done)
            return
        }
        self.waitingPhotos[name] = [done]
        DispatchQueue.global(qos: .userInitiated).async {
            let photo = self.image(name, "jpg")?.preparingForDisplay()
            DispatchQueue.main.async {
                let waiting = self.waitingPhotos.removeValue(forKey: name) ?? []
                if let photo {
                    waiting.forEach { $0(photo) }
                }
            }
        }
    }

    /// Used on the main thread only.
    private nonisolated(unsafe) static var waitingPhotos: [String: [(UIImage) -> Void]] = [:]

    /// Reads and unpacks a picture away from the main thread, so opening a page never stutters.
    /// Several places can ask for the same one at once: it is read once and stays while memory lasts. Call it on the main
    /// thread.
    static func load(_ name: String, _ type: String, _ done: @escaping (CGImage) -> Void) {
        let key = "\(name).\(type)"
        if let ready = self.ready.object(forKey: key as NSString) {
            return done(ready)
        }
        if self.waiting[key] != nil {
            self.waiting[key]?.append(done)
            return
        }
        self.waiting[key] = [done]
        DispatchQueue.global(qos: .userInitiated).async {
            let picture = self.unpacked(name, type)
            DispatchQueue.main.async {
                if let picture {
                    self.ready.setObject(picture, forKey: key as NSString, cost: picture.bytesPerRow * picture.height)
                }
                let waiting = self.waiting.removeValue(forKey: key) ?? []
                if let picture {
                    waiting.forEach { $0(picture) }
                }
            }
        }
    }

    /// Used on the main thread only.
    private nonisolated(unsafe) static var waiting: [String: [(CGImage) -> Void]] = [:]
    /// The system empties it by itself when memory runs low.
    private nonisolated(unsafe) static let ready: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.totalCostLimit = 8 << 20
        return cache
    }()
}

extension CAAnimation {
    /// For slow motion that never ends: half the frames look the same and let the phone rest. A warm one rests more.
    func calm() {
        switch PingoHeat.current {
        case .cool:
            self.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        case .warm:
            self.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 20)
        case .hot:
            self.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 20, preferred: 15)
        }
    }
}

/// The colours of Telegram's own settings; the dark ones lean to the blue of the night photo.
struct PingoStyle {
    let isDark: Bool
    var suffix: String { return self.isDark ? "dark" : "light" }
    var backdrop: UIColor { return self.isDark ? color(0x152a45) : color(0xcfe0ec) }
    var card: UIColor { return self.isDark ? color(0x162238) : .white }
    /// Behind words that stand on the photo.
    var plate: UIColor { return self.card.withAlphaComponent(0.86) }
    var pressed: UIColor { return self.isDark ? color(0x24324c) : color(0xe5e5ea) }
    var text: UIColor { return self.isDark ? .white : .black }
    var secondary: UIColor { return self.isDark ? color(0xa3b1c6) : color(0x6b6b70) }
    var line: UIColor { return self.isDark ? color(0x2c3a54) : color(0xdcdce1) }
    var accent: UIColor { return self.isDark ? color(0x3e9bff) : color(0x0079e6) }
    var switchOff: UIColor { return self.isDark ? color(0x4a5973) : color(0xdcdce1) }
    var switchOn: UIColor { return color(0x34c759) }
}

/// Words that stand on the photo: a page's title, a heading above a card or a note below it, on a small plate like the dates in chats.
final class PingoPlateLabel: UIView {
    private let label = UILabel()
    private var isTitle = false

    var text: String? {
        get { return self.label.text }
        set { self.label.text = newValue }
    }

    /// A note takes as many lines as it needs.
    init(heading: Bool, _ text: String? = nil) {
        super.init(frame: .zero)
        self.isUserInteractionEnabled = false
        self.layer.cornerRadius = 14
        self.layer.cornerCurve = .continuous
        self.label.text = text
        self.label.font = .systemFont(ofSize: heading ? 15 : 14, weight: heading ? .medium : .regular)
        self.label.numberOfLines = heading ? 1 : 0
        if heading {
            self.label.accessibilityTraits = .header
        }
        self.addSubview(self.label)
    }

    convenience init(title: String) {
        self.init(heading: true, title)
        self.isTitle = true
        self.layer.cornerRadius = 17
        self.label.font = .systemFont(ofSize: 17, weight: .semibold)
        self.label.adjustsFontSizeToFitWidth = true
    }

    required init?(coder: NSCoder) { return nil }

    func apply(style: PingoStyle) {
        self.backgroundColor = style.plate
        self.label.textColor = style.isDark && !self.isTitle ? style.secondary : style.text
    }

    func placeInMiddle(of area: CGRect) {
        let width = min(ceil(self.label.sizeThatFits(area.size).width), area.width - 28)
        self.frame = CGRect(x: floor(area.midX - width / 2) - 14, y: area.midY - 17, width: width + 28, height: 34)
        self.label.frame = CGRect(x: 14, y: 0, width: width, height: 34)
    }

    /// Puts it over a card's left side, no wider than the card, and returns where it ends.
    func place(x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        let fit = self.label.sizeThatFits(CGSize(width: width - 24, height: .greatestFiniteMagnitude))
        let size = CGSize(width: min(ceil(fit.width), width - 24), height: ceil(fit.height))
        self.label.frame = CGRect(x: 12, y: 5, width: size.width, height: size.height)
        self.frame = CGRect(x: x + 6, y: y, width: size.width + 24, height: size.height + 10)
        return self.frame.maxY
    }
}

func color(_ rgb: UInt32, _ alpha: CGFloat = 1.0) -> UIColor {
    return UIColor(red: CGFloat((rgb >> 16) & 255) / 255.0, green: CGFloat((rgb >> 8) & 255) / 255.0, blue: CGFloat(rgb & 255) / 255.0, alpha: alpha)
}

func withoutAnimation(_ body: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    body()
    CATransaction.commit()
}
