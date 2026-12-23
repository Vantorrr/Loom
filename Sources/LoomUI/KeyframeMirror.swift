import Foundation
import LoomCore
import LoomGeometry

final class LoomKeyframeMirror {
    let id: String
    weak var target: AnyObject?
    weak var layer: AnyObject?
    let flipped: Bool
    var applied: LoomKeyframes?
    var completion: (() -> Void)?
    let holdsLastFrame: Bool
    let completesWhenCut: Bool
    var removeTarget: (() -> Void)?
    var applyTarget: ((LoomKeyframes, Double, Float, Double, (() -> Void)?) -> Void)?

    init(id: String, target: AnyObject?, layer: AnyObject? = nil, flipped: Bool = true, holdsLastFrame: Bool, completesWhenCut: Bool = false, completion: (() -> Void)?) {
        self.id = id
        self.target = target
        self.layer = layer
        self.flipped = flipped
        self.holdsLastFrame = holdsLastFrame
        self.completesWhenCut = completesWhenCut
        self.completion = completion
    }

    var isGone: Bool { target == nil && layer == nil }

    func remove() {
        removeTarget?()
    }

    func apply(_ k: LoomKeyframes, maximumDuration: Double, maximumRepeats: Float, maximumBlur: Double, completion: (() -> Void)?) {
        applyTarget?(k, maximumDuration, maximumRepeats, maximumBlur, completion)
    }
}

enum LoomKeyframeMirroring {
    static let keyPrefix = "loom.mirror."
    static let maskName = "loom.mirror.mask"
    static let transformTracks = ["x", "y", "scale", "scaleX", "scaleY", "rotation"]
    static let keys = [keyPrefix + "transform", keyPrefix + "opacity", keyPrefix + "cornerRadius", keyPrefix + "blur"] + LoomKeyframes.maskTracks.map { keyPrefix + $0 }

    static func sample(_ values: [Double], times: [Double]?, at fraction: Double) -> Double {
        guard values.count > 1 else { return values.first ?? 0 }
        let keyTimes = times?.count == values.count ? times! : (0..<values.count).map { Double($0) / Double(values.count - 1) }
        if fraction <= keyTimes[0] { return values[0] }
        for i in 1..<values.count where fraction <= keyTimes[i] {
            let span = keyTimes[i] - keyTimes[i - 1]
            let t = span > 0 ? (fraction - keyTimes[i - 1]) / span : 1
            return values[i - 1] + (values[i] - values[i - 1]) * t
        }
        return values[values.count - 1]
    }

    static func ySign(flippedParent: Bool) -> Double {
        flippedParent ? 1 : -1
    }

    static func clampedDuration(_ duration: Double, maximum: Double) -> Double {
        min(duration, maximum)
    }

    static func clampedRepeats(_ repeats: Float, maximum: Float) -> Float {
        min(repeats, maximum)
    }

    static func clampedOpacity(_ value: Double, model: Double) -> Double {
        min(1, max(0, value)) * model
    }

    static func clampedRadius(_ value: Double) -> Double {
        max(0, value)
    }

    static func clampedBlur(_ value: Double, maximum: Double) -> Double {
        min(maximum, max(0, value))
    }

    static func transformPlan(_ k: LoomKeyframes) -> (present: [String], count: Int, uniform: Bool, times: [Double]?, fractions: [Double])? {
        let present = transformTracks.filter { k.values[$0] != nil }
        guard !present.isEmpty else { return nil }
        let counts = present.compactMap { k.values[$0]?.count }
        let count = counts.max() ?? 2
        let uniform = counts.allSatisfy { $0 == count }
        let times = uniform && k.times?.count == count ? k.times : nil
        let fractions = (0..<count).map { times?[$0] ?? Double($0) / Double(max(1, count - 1)) }
        return (present, count, uniform, times, fractions)
    }

    static func trackValue(_ k: LoomKeyframes, track: String, index: Int, fallback: Double, uniform: Bool, fractions: [Double]) -> Double {
        guard let values = k.values[track] else { return fallback }
        return uniform ? values[index] : sample(values, times: k.times?.count == values.count ? k.times : nil, at: fractions[index])
    }

    static func pose(x: Double, y: Double, scale: Double, scaleX: Double, scaleY: Double, rotation: Double, ySign: Double, size: CGSize, anchor: CGPoint, model: LoomTransform3D) -> LoomTransform3D {
        let sx = CGFloat(scale * scaleX), sy = CGFloat(scale * scaleY)
        let angle = CGFloat(rotation * .pi / 180 * ySign)
        let center = CGPoint(x: size.width * (0.5 - anchor.x), y: size.height * (0.5 - anchor.y))
        var t = LoomTransform3D.identity.translatedBy(x: center.x + CGFloat(x), y: center.y + CGFloat(y * ySign), z: 0)
        if angle != 0 { t = t.rotatedBy(angle: angle, x: 0, y: 0, z: 1) }
        t = t.scaledBy(x: sx, y: sy, z: 1)
        t = t.translatedBy(x: -center.x, y: -center.y, z: 0)
        return t.concatenating(model)
    }

    static func poses(_ k: LoomKeyframes, flippedParent: Bool, size: CGSize, anchor: CGPoint, model: LoomTransform3D) -> [LoomTransform3D]? {
        guard let plan = transformPlan(k) else { return nil }
        let sign = ySign(flippedParent: flippedParent)
        return (0..<plan.count).map { i in
            pose(
                x: trackValue(k, track: "x", index: i, fallback: 0, uniform: plan.uniform, fractions: plan.fractions),
                y: trackValue(k, track: "y", index: i, fallback: 0, uniform: plan.uniform, fractions: plan.fractions),
                scale: trackValue(k, track: "scale", index: i, fallback: 1, uniform: plan.uniform, fractions: plan.fractions),
                scaleX: trackValue(k, track: "scaleX", index: i, fallback: 1, uniform: plan.uniform, fractions: plan.fractions),
                scaleY: trackValue(k, track: "scaleY", index: i, fallback: 1, uniform: plan.uniform, fractions: plan.fractions),
                rotation: trackValue(k, track: "rotation", index: i, fallback: 0, uniform: plan.uniform, fractions: plan.fractions),
                ySign: sign,
                size: size,
                anchor: anchor,
                model: model
            )
        }
    }

    static func shouldHoldLastFrame(_ holdsLastFrame: Bool, repeatCount: Float) -> (removedOnCompletion: Bool, fillForwards: Bool) {
        if holdsLastFrame { return (false, true) }
        if repeatCount == .infinity { return (false, false) }
        return (true, false)
    }

    static func delayedBegin(delay: Double, maximumDuration: Double, since: Double?, now: Double) -> Double? {
        guard delay > 0 || since != nil else { return nil }
        return (since ?? now) + min(delay, maximumDuration)
    }

    static func completesImmediately(hasMotion: Bool) -> Bool {
        !hasMotion
    }
}
