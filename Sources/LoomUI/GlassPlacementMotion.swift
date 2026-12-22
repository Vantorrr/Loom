import Foundation
import LoomGeometry

struct LoomGlassTimingCurve: Equatable {
    var x1: Float
    var y1: Float
    var x2: Float
    var y2: Float

    static let linear = LoomGlassTimingCurve(x1: 0, y1: 0, x2: 1, y2: 1)
    static let springPlacement = LoomGlassTimingCurve(x1: 0.5, y1: 1.133, x2: 1, y2: 1)
}

struct LoomGlassPlacementMotion {
    let start: Double
    let duration: Double
    let timing: LoomGlassTimingCurve
    let installed: Double?
    let beginTime: Double

    static func isGeometryPath(_ path: String) -> Bool {
        path == "position" || path.hasPrefix("position.") || path == "bounds" || path.hasPrefix("bounds.")
    }

    static func springDuration(mass: Double, stiffness: Double) -> Double {
        2 * .pi * sqrt(mass / stiffness)
    }

    static func accepts(isAdditive: Bool, outerSpeed: Float, geometrySpeed: Float, outerAutoreverses: Bool, geometryAutoreverses: Bool, outerRepeatCount: Float, geometryRepeatCount: Float, outerRepeatDuration: Double, geometryRepeatDuration: Double) -> Bool {
        !isAdditive && outerSpeed == 1 && geometrySpeed == 1 && !outerAutoreverses && !geometryAutoreverses && outerRepeatCount == 0 && geometryRepeatCount == 0 && outerRepeatDuration == 0 && geometryRepeatDuration == 0
    }

    init?(now: Double, beginTime: Double, installed: Double?, justInstalled: Bool, localNow: Double, convertedInstalled: Double?, isGroup: Bool, geometryBeginTime: Double, geometryTimeOffset: Double, outerTimeOffset: Double, isSpring: Bool, springMass: Double, springStiffness: Double, duration: Double, timing: LoomGlassTimingCurve) {
        self.installed = installed
        self.beginTime = beginTime
        let attachedAt = justInstalled ? nil : installed
        let outerStart = beginTime != 0 ? beginTime : attachedAt.map { _ in convertedInstalled ?? localNow } ?? localNow
        let innerStart = isGroup ? geometryBeginTime - geometryTimeOffset : 0
        start = now + (outerStart - outerTimeOffset + innerStart - localNow)
        if isSpring {
            self.duration = Self.springDuration(mass: springMass, stiffness: springStiffness)
            self.timing = .springPlacement
        } else {
            self.duration = duration
            self.timing = timing
        }
        guard start.isFinite, self.duration.isFinite, self.duration > 0, start + self.duration > now else { return nil }
    }

    func matches(isAdditive: Bool, outerSpeed: Float, geometrySpeed: Float, installationTime: Double?, animationBeginTime: Double) -> Bool {
        guard !isAdditive, outerSpeed == 1, geometrySpeed == 1 else { return false }
        if let installed {
            return installationTime == installed
        }
        return animationBeginTime == beginTime
    }

    func remaining(at now: Double) -> (duration: Double, timing: LoomGlassTimingCurve)? {
        let elapsed = max(0, now - start)
        guard elapsed < duration else { return nil }
        return (duration - elapsed, remainingTiming(at: elapsed / duration))
    }

    func remainingTiming(at time: Double) -> LoomGlassTimingCurve {
        guard time > 0 else { return timing }
        let p1 = CGPoint(x: CGFloat(timing.x1), y: CGFloat(timing.y1))
        let p2 = CGPoint(x: CGFloat(timing.x2), y: CGFloat(timing.y2))
        let end = CGPoint(x: 1, y: 1)
        func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        func rightCurve(at t: CGFloat) -> (start: CGPoint, first: CGPoint, second: CGPoint) {
            let left = mix(.zero, p1, t)
            let middle = mix(p1, p2, t)
            let right = mix(p2, end, t)
            let first = mix(middle, right, t)
            return (mix(mix(left, middle, t), first, t), first, right)
        }
        var low: CGFloat = 0, high: CGFloat = 1
        for _ in 0..<24 {
            let t = (low + high) / 2
            if rightCurve(at: t).start.x < CGFloat(time) { low = t } else { high = t }
        }
        let (offset, c1, c2) = rightCurve(at: (low + high) / 2)
        let x = 1 - offset.x, y = 1 - offset.y
        guard x > 0, abs(y) > 0.000001 else { return timing }
        return LoomGlassTimingCurve(x1: Float((c1.x - offset.x) / x), y1: Float((c1.y - offset.y) / y),
                                    x2: Float((c2.x - offset.x) / x), y2: Float((c2.y - offset.y) / y))
    }
}

struct LoomGlassPlacementGeometry {
    var position: CGPoint
    var bounds: CGRect
    let anchor: CGPoint

    init(position: CGPoint, bounds: CGRect, anchor: CGPoint) {
        self.position = position
        self.bounds = bounds
        self.anchor = anchor
    }

    var origin: CGPoint {
        CGPoint(x: position.x - anchor.x * bounds.width, y: position.y - anchor.y * bounds.height)
    }

    static func frame(position: CGPoint, bounds: CGRect, anchor: CGPoint, transformIsIdentity: Bool, layerFrame: CGRect) -> CGRect {
        guard !transformIsIdentity else { return layerFrame }
        let geometry = Self(position: position, bounds: bounds, anchor: anchor)
        return CGRect(origin: geometry.origin, size: geometry.bounds.size)
    }

    mutating func sample(path: String?, startsLater: Bool, fromPoint: CGPoint?, fromRect: CGRect?, fromSize: CGSize?, fromScalar: CGFloat?, presentationPosition: CGPoint?, presentationBounds: CGRect?) {
        switch path {
        case "position": position = (startsLater ? fromPoint : nil) ?? presentationPosition ?? position
        case "position.x": position.x = fromScalar ?? presentationPosition?.x ?? position.x
        case "position.y": position.y = fromScalar ?? presentationPosition?.y ?? position.y
        case "bounds": bounds = (startsLater ? fromRect : nil) ?? presentationBounds ?? bounds
        case "bounds.size": bounds.size = (startsLater ? fromSize : nil) ?? presentationBounds?.size ?? bounds.size
        case "bounds.origin": bounds.origin = (startsLater ? fromPoint : nil) ?? presentationBounds?.origin ?? bounds.origin
        case "bounds.size.width": bounds.size.width = fromScalar ?? presentationBounds?.width ?? bounds.width
        case "bounds.size.height": bounds.size.height = fromScalar ?? presentationBounds?.height ?? bounds.height
        case "bounds.origin.x": bounds.origin.x = fromScalar ?? presentationBounds?.origin.x ?? bounds.origin.x
        case "bounds.origin.y": bounds.origin.y = fromScalar ?? presentationBounds?.origin.y ?? bounds.origin.y
        default: break
        }
    }

    static func joiningOffset(sampled: LoomGlassPlacementGeometry, model: LoomGlassPlacementGeometry, isMember: Bool) -> (dx: CGFloat, dy: CGFloat, dw: CGFloat, dh: CGFloat) {
        let dw = sampled.bounds.width - model.bounds.width, dh = sampled.bounds.height - model.bounds.height
        var dx = sampled.position.x - model.position.x - model.anchor.x * dw
        var dy = sampled.position.y - model.position.y - model.anchor.y * dh
        if !isMember {
            dx -= sampled.bounds.minX - model.bounds.minX
            dy -= sampled.bounds.minY - model.bounds.minY
        }
        return (dx, dy, isMember ? dw : 0, isMember ? dh : 0)
    }
}
