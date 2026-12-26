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
        DispatchQueue.global(qos: .userInitiated).async {
            guard let ready = self.image(name, "jpg")?.preparingForDisplay() else {
                return
            }
            DispatchQueue.main.async { done(ready) }
        }
    }

    /// Reads and unpacks a picture away from the main thread, so opening a page never stutters.
    static func load(_ name: String, _ type: String, _ done: @escaping (CGImage) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let ready = self.unpacked(name, type) else {
                return
            }
            DispatchQueue.main.async { done(ready) }
        }
    }
}

extension CAAnimation {
    /// For slow motion that never ends: half the frames look the same and let the phone rest.
    func calm() {
        self.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
    }
}

/// The colours of Telegram's own settings.
struct PingoStyle {
    let isDark: Bool
    var suffix: String { return self.isDark ? "dark" : "light" }
    var backdrop: UIColor { return self.isDark ? .black : color(0xefeff4) }
    var card: UIColor { return self.isDark ? color(0x1c1c1e) : .white }
    var pressed: UIColor { return self.isDark ? color(0x2c2c2e) : color(0xe5e5ea) }
    var text: UIColor { return self.isDark ? .white : .black }
    var secondary: UIColor { return self.isDark ? color(0x98989f) : color(0x6b6b70) }
    var line: UIColor { return self.isDark ? color(0x343437) : color(0xdcdce1) }
    var accent: UIColor { return self.isDark ? color(0x3e9bff) : color(0x0079e6) }
    var switchOff: UIColor { return self.isDark ? color(0x48484c) : color(0xdcdce1) }
    var switchOn: UIColor { return color(0x34c759) }
}

extension UILabel {
    /// The small grey heading above a card.
    static func pingoHeading(_ text: String? = nil) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.accessibilityTraits = .header
        return label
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
