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

struct PingoStyle {
    let isDark: Bool
    var suffix: String { return self.isDark ? "dark" : "light" }
    var text: UIColor { return self.isDark ? .white : color(0x0b1620) }
    var secondary: UIColor { return self.isDark ? color(0xd3deea) : color(0x33485b) }
    var tint: UIColor { return self.isDark ? color(0x0e1a30, 0.44) : color(0xffffff, 0.58) }
    var edge: UIColor { return color(0xffffff, self.isDark ? 0.17 : 0.95) }
    var line: UIColor { return self.isDark ? color(0xffffff, 0.1) : color(0x143250, 0.12) }
    var switchOff: UIColor { return self.isDark ? color(0xbed0e6, 0.36) : color(0x465f78, 0.4) }
    var switchOn: UIColor { return color(0x2fae76) }
    var backdrop: UIColor { return self.isDark ? color(0x152a45) : color(0xcfe0ec) }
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
