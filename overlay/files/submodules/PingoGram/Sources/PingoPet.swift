import CoreGraphics
import PingoCoreC

/// Pingo's brain. Main thread only; call `step` once per screen refresh.
public final class PingoPet {
    public struct Pose: Equatable, Sendable {
        public let feet: CGPoint
        public let degrees: CGFloat
        public let shadowY: CGFloat
        public let shadowAlpha: CGFloat
        public let frame: Int
        public let isMirrored: Bool
    }

    private let handle: OpaquePointer

    /// `ledges` are the tops of the cards he can stand on, from top to bottom.
    public init(size: CGSize, ledges: [CGFloat]) {
        self.handle = pingo_pet_new(Float(size.width), Float(size.height), ledges.map(Float.init), ledges.count, UInt32.random(in: 1 ... .max))
    }

    deinit {
        pingo_pet_free(self.handle)
    }

    public func layout(size: CGSize, ledges: [CGFloat]) {
        pingo_pet_layout(self.handle, Float(size.width), Float(size.height), ledges.map(Float.init), ledges.count)
    }

    public func enter() { pingo_pet_enter(self.handle) }
    public func hop() { pingo_pet_hop(self.handle) }
    public func grab(at point: CGPoint) { pingo_pet_grab(self.handle, Float(point.x), Float(point.y)) }
    public func drag(to point: CGPoint) { pingo_pet_drag(self.handle, Float(point.x), Float(point.y)) }
    public func release(velocity: CGPoint) { pingo_pet_release(self.handle, Float(velocity.x), Float(velocity.y)) }

    public func step(_ interval: Double) -> Pose {
        let v = pingo_pet_step(self.handle, Float(interval))
        return Pose(
            feet: CGPoint(x: CGFloat(v.x), y: CGFloat(v.y)),
            degrees: CGFloat(v.degrees),
            shadowY: CGFloat(v.shadow_y),
            shadowAlpha: CGFloat(v.shadow_alpha),
            frame: Int(v.frame),
            isMirrored: v.mirrored != 0
        )
    }
}
