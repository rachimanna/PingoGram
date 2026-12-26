import UIKit

/// Snow that follows a sticker's own outline: it lies on whatever faces up near the top, a head, ears or a hat.
enum PingoStickerSnow {
    /// The outline is measured on a square of this many units; the picture has `above` more units on top.
    static let side = 160, above = 16
    private static let scale = 3

    private struct Point {
        var x: CGFloat
        /// The sticker's edge, from the top.
        var edge: CGFloat
        var depth: CGFloat
    }

    /// Nil when the picture is empty or has nothing to lie on. Slow enough to stay off the main thread.
    static func draw(on image: CGImage, isMirrored: Bool) -> CGImage? {
        let drifts = self.drifts(on: image, isMirrored: isMirrored)
        let width = self.side * self.scale, height = (self.side + self.above) * self.scale
        guard !drifts.isEmpty, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [UIColor(red: 0.99, green: 1, blue: 1, alpha: 1).cgColor, UIColor(red: 0.93, green: 0.96, blue: 0.99, alpha: 1).cgColor, UIColor(red: 0.73, green: 0.80, blue: 0.93, alpha: 1).cgColor] as CFArray, locations: [0, 0.5, 1]) else {
            return nil
        }
        // From here on in units, from the top, with zero at the sticker's top.
        let unit = CGFloat(self.scale)
        func flip() {
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: unit, y: -unit)
            context.translateBy(x: 0, y: CGFloat(self.above))
        }

        var shapes: [(path: CGPath, points: [Point], upper: [CGFloat], lower: [CGFloat])] = []
        for points in drifts {
            var upper = self.smooth(points.map { $0.edge - $0.depth }, 2)
            upper[0] = points[0].edge
            upper[points.count - 1] = points[points.count - 1].edge
            let lower = points.map { $0.edge + $0.depth * 0.28 * (1 + 0.5 * sin($0.x * 0.33)) }
            let path = CGMutablePath()
            var outline: [CGPoint] = []
            for i in points.indices {
                outline.append(CGPoint(x: points[i].x, y: upper[i]))
            }
            for i in points.indices.reversed() {
                outline.append(CGPoint(x: points[i].x, y: lower[i]))
            }
            path.addLines(between: outline)
            path.closeSubpath()
            shapes.append((path, points, upper, lower))
        }

        // The shadow falls on the sticker only, not on the chat behind it.
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -1.6 * unit), blur: 3.2 * unit, color: UIColor(red: 0.16, green: 0.24, blue: 0.4, alpha: 0.45).cgColor)
        flip()
        context.setFillColor(UIColor.white.cgColor)
        for shape in shapes {
            context.addPath(shape.path)
            context.fillPath()
        }
        context.restoreGState()
        context.saveGState()
        context.setBlendMode(.destinationIn)
        self.place(image, isMirrored: isMirrored, side: CGFloat(width), in: context)
        context.restoreGState()
        context.clear(CGRect(x: 0, y: width, width: width, height: height - width))

        flip()
        for shape in shapes {
            context.saveGState()
            context.addPath(shape.path)
            context.clip()
            for (i, point) in shape.points.enumerated() {
                context.saveGState()
                context.clip(to: CGRect(x: point.x, y: CGFloat(-self.above), width: 1, height: CGFloat(self.side + self.above)))
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: shape.upper[i]), end: CGPoint(x: 0, y: max(shape.lower[i], shape.upper[i] + 0.5)), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                context.restoreGState()
            }
            context.restoreGState()
        }
        return context.makeImage()
    }

    private static func place(_ image: CGImage, isMirrored: Bool, side: CGFloat, in context: CGContext) {
        if isMirrored {
            context.translateBy(x: side, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }

    private static func drifts(on image: CGImage, isMirrored: Bool) -> [[Point]] {
        let n = self.side
        var alpha = [UInt8](repeating: 0, count: n * n)
        alpha.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else {
                return
            }
            context.interpolationQuality = .medium
            self.place(image, isMirrored: isMirrored, side: CGFloat(n), in: context)
        }
        let tops = (0 ..< n).map { x -> Int? in
            return (0 ..< n - 1).first { alpha[$0 * n + x] > 110 && alpha[($0 + 1) * n + x] > 110 }
        }
        guard let highest = tops.compactMap({ $0 }).min() else {
            return []
        }
        // Not on feet and tails, and a jump in the outline is another part of the sticker.
        let limit = highest + max(24, (n - highest) * 45 / 100)
        var parts: [[(x: Int, y: Int)]] = [], part: [(x: Int, y: Int)] = []
        for x in 0 ... n {
            let top = x < n ? tops[x].flatMap { $0 < limit ? $0 : nil } : nil
            if let top, part.last.map({ abs($0.y - top) <= 6 }) ?? true {
                part.append((x, top))
                continue
            }
            if part.count >= 12 {
                parts.append(part)
            }
            part = []
            if let top {
                part.append((x, top))
            }
        }

        var result: [[Point]] = []
        for part in parts {
            let edge = self.smooth(part.map { CGFloat($0.y) }, 2), last = part.count - 1
            let depth = self.smooth((0 ... last).map { i -> CGFloat in
                let from = max(0, i - 3), to = min(last, i + 3)
                let slope = abs(edge[to] - edge[from]) / CGFloat(to - from)
                // Snow slides off what is steep and thins out towards the ends.
                let holds = max(0, min(1, 1 - (slope - 0.7) / 1.5))
                let end = min(1, CGFloat(min(i, last - i)) / min(14, CGFloat(part.count) / 2))
                let x = CGFloat(part[i].x)
                let lumps = 1 + 0.14 * sin(x * 0.19) + 0.07 * sin(x * 0.47 + 1)
                return 9.5 * holds * end.squareRoot() * lumps
            }, 3)
            var run: [Point] = []
            for i in 0 ... last + 1 {
                if i <= last, depth[i] > 0.8 {
                    run.append(Point(x: CGFloat(part[i].x), edge: edge[i], depth: depth[i]))
                    continue
                }
                if run.count >= 12 {
                    result.append(run)
                }
                run = []
            }
        }
        return result
    }

    private static func smooth(_ values: [CGFloat], _ radius: Int) -> [CGFloat] {
        return values.indices.map { i in
            let near = values[max(0, i - radius) ... min(values.count - 1, i + radius)]
            return near.reduce(0, +) / CGFloat(near.count)
        }
    }
}
