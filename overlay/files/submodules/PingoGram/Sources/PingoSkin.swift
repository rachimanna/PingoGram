import UIKit
import Vision

/// The user's own photo in Pingo's place. What the photo is of is cut out of it on the phone, and from that alone all
/// the poses are drawn once, so while he walks it costs what the penguin costs.
public enum PingoSkin {
    public enum Failure: Error {
        /// The file is not a picture, or it cannot be read.
        case unreadable
        case notSaved
    }

    /// Of the cut out picture that is kept.
    private static let side: CGFloat = 512
    /// His poses in a grid: a single row would be wider than the phone's graphics allow.
    static let columns = 11
    private static let queue = DispatchQueue(label: "pingo.skin", qos: .userInitiated)
    /// These are used on the main thread only. The drawn poses go away with the last Pingo that shows them.
    private nonisolated(unsafe) static weak var sheet: Sheet?
    private nonisolated(unsafe) static var waiting: [(Sheet?) -> Void] = []
    private nonisolated(unsafe) static var known: Bool?

    final class Sheet {
        let picture: CGImage
        init(_ picture: CGImage) { self.picture = picture }
    }

    private static var file: URL {
        return URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/PingoGram-settings/pet.png")
    }

    static var isOn: Bool {
        if let known = self.known {
            return known
        }
        let isThere = FileManager.default.fileExists(atPath: self.file.path)
        self.known = isThere
        return isThere
    }

    /// Cuts the figure out and puts it on. `done` comes on the main thread.
    public static func put(on photo: Data, _ done: @escaping @Sendable (Failure?) -> Void) {
        self.queue.async {
            autoreleasepool {
                var failure: Failure?
                if let picture = self.read(photo), let figure = self.outlined(self.figure(picture)), let data = UIImage(cgImage: figure).pngData() {
                    do {
                        try FileManager.default.createDirectory(at: self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try data.write(to: self.file, options: .atomic)
                    } catch {
                        failure = .notSaved
                    }
                } else {
                    failure = .unreadable
                }
                let result = failure
                DispatchQueue.main.async {
                    if result == nil {
                        self.changed()
                    }
                    done(result)
                }
            }
        }
    }

    static func takeOff() {
        self.queue.async {
            try? FileManager.default.removeItem(at: self.file)
            DispatchQueue.main.async {
                self.changed()
            }
        }
    }

    private static func changed() {
        self.known = nil
        self.sheet = nil
        NotificationCenter.default.post(name: PingoChatPet.changed, object: nil)
    }

    /// All the poses, drawn away from the main thread. Nil if the file is gone.
    static func load(dot: CGFloat, _ done: @escaping (Sheet?) -> Void) {
        if let sheet = self.sheet {
            return done(sheet)
        }
        self.waiting.append(done)
        guard self.waiting.count == 1 else {
            return
        }
        // As fine as the screen, so nothing is drawn larger than it is shown.
        let scale = Int((dot * UIScreen.main.scale).rounded())
        self.queue.async {
            let picture = autoreleasepool { () -> CGImage? in
                guard let figure = UIImage(contentsOfFile: self.file.path)?.cgImage, let own = PingoAssets.unpacked("pingo-pixel", "png") else {
                    return nil
                }
                return self.drawn(figure, own: own, scale: CGFloat(scale))
            }
            DispatchQueue.main.async {
                let sheet = picture.map(Sheet.init)
                self.sheet = sheet
                let waiting = self.waiting
                self.waiting = []
                waiting.forEach { $0(sheet) }
            }
        }
    }

    // MARK: Cutting out

    private static func canvas(_ width: Int, _ height: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info)
    }

    /// Small from the start and the right way up: a photo from the camera never gets unpacked whole.
    private static func read(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 1024,
        ]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary), let context = self.canvas(small.width, small.height) else {
            return nil
        }
        context.draw(small, in: CGRect(x: 0, y: 0, width: small.width, height: small.height))
        return context.makeImage()
    }

    /// What the photo is of. A picture without a background is ready as it is, and one where nothing stands out
    /// becomes a card.
    private static func figure(_ photo: CGImage) -> CGImage {
        if let bounds = self.filled(photo), self.isCutOut(photo) {
            return photo.cropping(to: bounds) ?? photo
        }
        if let cut = self.person(photo) ?? self.lifted(photo), let bounds = self.filled(cut), bounds.width * bounds.height > CGFloat(photo.width * photo.height) / 100 {
            return cut.cropping(to: bounds) ?? cut
        }
        return self.card(photo)
    }

    private static func lifted(_ photo: CGImage) -> CGImage? {
        guard #available(iOS 17.0, *) else {
            return nil
        }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: photo, options: [:])
        guard (try? handler.perform([request])) != nil, let result = request.results?.first,
              let mask = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler) else {
            return nil
        }
        return self.cut(photo, mask)
    }

    /// Somebody without what they hold on to or stand beside.
    private static func person(_ photo: CGImage) -> CGImage? {
        let humans = VNDetectHumanRectanglesRequest(), faces = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: photo, options: [:]).perform([humans, faces])
        // Otherwise a pet or a drawing would be cut by a rule that knows only people.
        guard humans.results?.isEmpty == false || faces.results?.isEmpty == false else {
            return nil
        }
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        guard (try? VNImageRequestHandler(cgImage: photo, options: [:]).perform([request])) != nil, let mask = request.results?.first?.pixelBuffer else {
            return nil
        }
        return self.cut(photo, mask)
    }

    private static func cut(_ photo: CGImage, _ mask: CVPixelBuffer) -> CGImage? {
        guard let context = self.canvas(photo.width, photo.height) else {
            return nil
        }
        let image = CIImage(cvPixelBuffer: mask), all = CGRect(x: 0, y: 0, width: photo.width, height: photo.height)
        // Grey, as a mask must be.
        guard let grey = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()]).createCGImage(image, from: image.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray()) else {
            return nil
        }
        context.interpolationQuality = .high
        context.clip(to: all, mask: grey)
        context.draw(photo, in: all)
        return context.makeImage()
    }

    /// The middle of the photo with round corners.
    private static func card(_ photo: CGImage) -> CGImage {
        let side = min(photo.width, photo.height), all = CGRect(x: 0, y: 0, width: side, height: side)
        guard let middle = photo.cropping(to: CGRect(x: (photo.width - side) / 2, y: (photo.height - side) / 2, width: side, height: side)), let context = self.canvas(side, side) else {
            return photo
        }
        context.addPath(CGPath(roundedRect: all, cornerWidth: CGFloat(side) * 0.24, cornerHeight: CGFloat(side) * 0.24, transform: nil))
        context.clip()
        context.draw(middle, in: all)
        return context.makeImage() ?? photo
    }

    /// How much there is at each place, from the top row down.
    private static func alphas(_ picture: CGImage) -> (values: [UInt8], width: Int, height: Int)? {
        let width = picture.width, height = picture.height
        guard let context = self.canvas(width, height) else {
            return nil
        }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else {
            return nil
        }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        return ((0 ..< width * height).map { bytes[$0 * 4 + 3] }, width, height)
    }

    private static func isCutOut(_ picture: CGImage) -> Bool {
        guard let (values, width, height) = self.alphas(picture) else {
            return false
        }
        return values.lazy.filter { $0 < 16 }.count > width * height / 20
    }

    private static func filled(_ picture: CGImage) -> CGRect? {
        guard let (values, width, height) = self.alphas(picture) else {
            return nil
        }
        var left = width, right = -1, top = height, bottom = -1
        for y in 0 ..< height {
            for x in 0 ..< width where values[y * width + x] > 100 {
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
            }
        }
        return right > left && bottom > top ? CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1) : nil
    }

    /// With a white edge, like a sticker, so he is seen on any chat background.
    private static func outlined(_ figure: CGImage) -> CGImage? {
        let scale = min(1, self.side / CGFloat(max(figure.width, figure.height)))
        let size = CGSize(width: CGFloat(figure.width) * scale, height: CGFloat(figure.height) * scale), edge = ceil(size.height / 45)
        let width = Int(ceil(size.width + 2 * edge)), height = Int(ceil(size.height + edge)), all = CGRect(x: 0, y: 0, width: width, height: height)
        guard let shade = self.canvas(width, height), let context = self.canvas(width, height) else {
            return nil
        }
        // He stands on the bottom row; there is no edge under his feet.
        let place = CGRect(origin: CGPoint(x: edge, y: 0), size: size)
        for i in 0 ..< 20 {
            let angle = CGFloat(i) / 10 * .pi
            shade.draw(figure, in: place.offsetBy(dx: cos(angle) * edge, dy: sin(angle) * edge))
        }
        shade.setBlendMode(.sourceIn)
        shade.setFillColor(UIColor.white.cgColor)
        shade.fill(all)
        if let white = shade.makeImage() {
            context.draw(white, in: all)
        }
        context.interpolationQuality = .high
        context.draw(figure, in: place)
        return context.makeImage()
    }

    // MARK: Drawing the poses

    /// Where his legs part, both counted from the top left as a part of the whole. Nil when he has none to move.
    private static func legs(_ figure: CGImage) -> (hip: CGFloat, middle: CGFloat)? {
        guard let (values, width, height) = self.alphas(figure) else {
            return nil
        }
        var hip = height, middles = 0.0, rows = 0, missed = 0
        for y in stride(from: height - 1, to: height * 45 / 100, by: -1) {
            var runs: [(from: Int, to: Int)] = [], start: Int?
            for x in 0 ... width {
                let isFilled = x < width && values[y * width + x] > 128
                if isFilled, start == nil {
                    start = x
                } else if !isFilled, let from = start {
                    if x - from > width / 25 {
                        runs.append((from, x))
                    }
                    start = nil
                }
            }
            if runs.count == 2 {
                hip = y
                middles += Double(runs[0].to + runs[1].from) / 2
                rows += 1
                missed = 0
            } else {
                missed += 1
                if missed > height / 20 {
                    break
                }
            }
        }
        guard rows > height / 20 else {
            return nil
        }
        return (min(0.93, CGFloat(hip) / CGFloat(height)), CGFloat(middles / Double(rows)) / CGFloat(width))
    }

    private enum Step {
        case none, left, right, both
    }

    /// How he stands in every pose of the penguin's picture: how high, how far he leans, how much he squats, which leg
    /// is up. Nil is for the snowball, which stays as it is.
    private static let stances: [(lift: CGFloat, lean: CGFloat, height: CGFloat, step: Step)?] = {
        let skate: [(CGFloat, CGFloat, CGFloat, Step)] = [(0, 3, 1, .none), (0, 5, 0.98, .left), (0, 6, 0.97, .left), (0, 6, 1, .left), (0, 6, 1, .left), (0, 6, 1, .left), (0, 4, 1, .left), (0, 3, 1, .none)]
        let jump: [(CGFloat, CGFloat, CGFloat, Step)] = [(0, 0, 0.94, .none), (0, 0, 0.92, .none), (2, 0, 1, .both), (3, 0, 1, .both), (3, 0, 1, .both), (2, 0, 1, .both), (0, 0, 0.92, .none), (0, 0, 1, .none)]
        let rest: [(CGFloat, CGFloat, CGFloat, Step)] = zip([0, 0, 0, 0, -2, -3, -2, 0, 0, 0], [1, 1, 0.985, 0.985, 1, 1, 1, 0.985, 0.985, 1]).map { (0, $0, $1, .none) }
        let throwing: [(CGFloat, CGFloat, CGFloat, Step)] = [(0, 10, 0.93, .none), (0, 14, 0.9, .none), (0, 14, 0.9, .none), (0, 2, 1, .none), (0, 0, 1, .none), (0, -8, 0.98, .none), (0, -11, 0.98, .none), (0, 11, 1, .right), (0, 6, 0.97, .none), (0, 0, 1, .none)]
        let walk: [(CGFloat, CGFloat, CGFloat, Step)] = [(0, 0, 1, .none), (0.5, 3, 1, .left), (0, 0, 1, .none), (0.5, -3, 1, .right)]
        return (skate + jump + rest + throwing).map { ($0.0, $0.1, $0.2, $0.3) } + [nil, nil, nil, nil] + walk.map { ($0.0, $0.1, $0.2, $0.3) }
    }()

    private static func drawn(_ figure: CGImage, own: CGImage, scale: CGFloat) -> CGImage? {
        let cell = PingoChatPet.cell, poses = self.stances.count, rows = (poses + self.columns - 1) / self.columns
        let width = cell.width * scale, height = cell.height * scale
        guard let context = self.canvas(Int(width) * self.columns, Int(height) * rows) else {
            return nil
        }
        let legs = self.legs(figure)
        // The figure in two parts, or three if it has legs.
        let whole = CGSize(width: figure.width, height: figure.height), hip = legs?.hip ?? 1, middle = legs?.middle ?? 0.5
        func part(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGImage? {
            return figure.cropping(to: CGRect(x: x * whole.width, y: y * whole.height, width: width * whole.width, height: height * whole.height).integral)
        }
        let body = part(0, 0, 1, min(1, hip + 0.01)), left = legs == nil ? nil : part(0, hip, middle, 1 - hip), right = legs == nil ? nil : part(middle, hip, 1 - middle, 1 - hip)
        let fit = min(32 * scale / whole.height, 28 * scale / whole.width), size = CGSize(width: whole.width * fit, height: whole.height * fit)
        let legHeight = size.height * (1 - hip), top = size.height * hip, bodyHeight = size.height * min(1, hip + 0.01)
        for (i, stance) in self.stances.enumerated() {
            context.saveGState()
            // Rows go down in the picture and up here.
            context.translateBy(x: CGFloat(i % self.columns) * width, y: CGFloat(rows - 1 - i / self.columns) * height)
            context.clip(to: CGRect(x: 0, y: 0, width: width, height: height))
            if let stance {
                context.saveGState()
                context.interpolationQuality = .high
                // Without legs to move he hops along.
                let hop: CGFloat = legs == nil && (stance.step == .left || stance.step == .right) ? 2.2 : 0
                context.translateBy(x: width / 2, y: (stance.lift + hop) * scale)
                context.scaleBy(x: 1 / stance.height.squareRoot(), y: stance.height)
                let up = 1.8 * scale
                if let left {
                    context.draw(left, in: CGRect(x: -size.width / 2, y: stance.step == .left || stance.step == .both ? up : 0, width: size.width * middle, height: legHeight))
                }
                if let right {
                    context.draw(right, in: CGRect(x: size.width * (middle - 0.5), y: stance.step == .right || stance.step == .both ? up : 0, width: size.width * (1 - middle), height: legHeight))
                }
                context.translateBy(x: 0, y: legHeight)
                context.rotate(by: -stance.lean * .pi / 180)
                if let body {
                    context.draw(body, in: CGRect(x: -size.width / 2, y: top - bodyHeight, width: size.width, height: bodyHeight))
                }
                context.restoreGState()
            }
            if let sprite = own.cropping(to: CGRect(x: CGFloat(i) * cell.width, y: 0, width: cell.width, height: cell.height)) {
                context.interpolationQuality = .none
                if stance == nil {
                    context.draw(sprite, in: CGRect(x: 0, y: 0, width: width, height: height))
                } else if (26 ... 32).contains(i) {
                    self.drawSnow(of: sprite, in: context, scale: scale)
                }
            }
            context.restoreGState()
        }
        return context.makeImage()
    }

    /// The heap he gathers and the ball in his hand: whatever is white beside the penguin.
    private static func drawSnow(of sprite: CGImage, in context: CGContext, scale: CGFloat) {
        let width = sprite.width, height = sprite.height
        guard let small = self.canvas(width, height) else {
            return
        }
        small.draw(sprite, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = small.data else {
            return
        }
        // Blue, green, red, alpha.
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        for y in 0 ..< height {
            for x in 0 ..< width where x < 13 || x > 35 {
                let pixel = bytes + (y * width + x) * 4
                guard pixel[3] > 0, pixel[2] >= 0xa0, pixel[0] >= 0xd6 else {
                    continue
                }
                context.setFillColor(red: CGFloat(pixel[2]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[0]) / 255, alpha: 1)
                // The ball behind him moves away from his head.
                context.fill(CGRect(x: CGFloat(x < 13 ? x - 5 : x) * scale, y: CGFloat(height - 1 - y) * scale, width: scale, height: scale))
            }
        }
    }
}
