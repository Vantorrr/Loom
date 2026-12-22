import AppKit

extension LoomGlassPlacementMotion {
    private static let installationKey = "loomGlassMotionInstallation"

    static func recordInstallation(of animation: CAAnimation, at time: CFTimeInterval) {
        animation.setValue(time, forKey: installationKey)
    }

    static func geometry(_ animation: CAAnimation) -> CABasicAnimation? {
        let child: CAAnimation
        if let group = animation as? CAAnimationGroup {
            guard let animations = group.animations, animations.count == 1 else { return nil }
            child = animations[0]
        } else {
            child = animation
        }
        guard let basic = child as? CABasicAnimation, let path = basic.keyPath, isGeometryPath(path) else { return nil }
        return basic
    }

    static func hasUnitLayerSpeed(from layer: CALayer) -> Bool {
        var current: CALayer? = layer
        while let layer = current {
            guard layer.speed == 1 else { return false }
            current = layer.superlayer
        }
        return true
    }

    static func installationTime(of animation: CAAnimation) -> CFTimeInterval? {
        animation.value(forKey: installationKey) as? Double
    }

    func matches(_ animation: CAAnimation) -> Bool {
        guard let geometry = Self.geometry(animation) else { return false }
        return matches(isAdditive: geometry.isAdditive, outerSpeed: animation.speed, geometrySpeed: geometry.speed, installationTime: Self.installationTime(of: animation), animationBeginTime: animation.beginTime)
    }

    init?(_ outer: CAAnimation, geometry: CABasicAnimation, on layer: CALayer, now: CFTimeInterval, justInstalled: Bool) {
        guard Self.accepts(isAdditive: geometry.isAdditive, outerSpeed: outer.speed, geometrySpeed: geometry.speed, outerAutoreverses: outer.autoreverses, geometryAutoreverses: geometry.autoreverses, outerRepeatCount: outer.repeatCount, geometryRepeatCount: geometry.repeatCount, outerRepeatDuration: outer.repeatDuration, geometryRepeatDuration: geometry.repeatDuration) else { return nil }
        let installed = Self.installationTime(of: outer)
        let localNow = layer.convertTime(now, from: nil)
        let convertedInstalled = installed.map { layer.convertTime($0, from: nil) }
        let spring = geometry as? CASpringAnimation
        let timing = LoomGlassTimingCurve(geometry.timingFunction ?? CAMediaTimingFunction(name: .linear))
        self.init(now: now, beginTime: outer.beginTime, installed: installed, justInstalled: justInstalled, localNow: localNow, convertedInstalled: convertedInstalled, isGroup: outer is CAAnimationGroup, geometryBeginTime: geometry.beginTime, geometryTimeOffset: geometry.timeOffset, outerTimeOffset: outer.timeOffset, isSpring: spring != nil, springMass: Double(spring?.mass ?? 0), springStiffness: Double(spring?.stiffness ?? 1), duration: geometry.duration, timing: timing)
    }

    func transition(at now: CFTimeInterval) -> LoomGlassTransition? {
        guard let remaining = remaining(at: now) else { return nil }
        return LoomGlassTransition(duration: remaining.duration, timingFunction: remaining.timing.media)
    }
}

extension LoomGlassPlacementGeometry {
    init(_ layer: CALayer) {
        self.init(position: layer.position, bounds: layer.bounds, anchor: layer.anchorPoint)
    }

    static func frame(_ layer: CALayer) -> CGRect {
        frame(position: layer.position, bounds: layer.bounds, anchor: layer.anchorPoint, transformIsIdentity: CATransform3DIsIdentity(layer.transform), layerFrame: layer.frame)
    }

    mutating func sample(_ geometry: CABasicAnimation, on layer: CALayer, startsLater: Bool) {
        let from = startsLater ? geometry.fromValue as? NSValue : nil
        let presentation = layer.presentation()
        let scalar = (from as? NSNumber).map { CGFloat($0.doubleValue) }
        sample(path: geometry.keyPath, startsLater: startsLater, fromPoint: from?.pointValue, fromRect: from?.rectValue, fromSize: from?.sizeValue, fromScalar: scalar, presentationPosition: presentation?.position, presentationBounds: presentation?.bounds)
    }
}

extension Renderer {
    func blendingGlassMotion(from member: CALayer, to group: CALayer, joining: Bool, now: CFTimeInterval)
        -> (motion: LoomGlassPlacementMotion, initialFrame: CGRect, layer: CALayer, key: String)? {
        guard LoomGlassPlacementMotion.hasUnitLayerSpeed(from: member) else { return nil }
        var initialFrame = joining ? Self.unpressedGlassFrame(member, in: group) : .zero
        var best: (motion: LoomGlassPlacementMotion, layer: CALayer, key: String)?
        var current: CALayer? = member
        while let layer = current, layer !== group {
            var sampled: LoomGlassPlacementGeometry?
            for key in layer.animationKeys() ?? [] {
                guard let outer = layer.animation(forKey: key), let geometry = LoomGlassPlacementMotion.geometry(outer) else { continue }
                let installed = LoomGlassPlacementMotion.installationTime(of: outer)
                if geometry.isAdditive || (installed == nil && (layer as? LoomLayer)?.mayMove == true) { return nil }
                let fresh = installed.map { $0 >= (glassMotionPassStart ?? .infinity) } ?? false
                guard joining || fresh else { continue }
                guard outer.speed == 1, geometry.speed == 1 else { return nil }
                guard let motion = LoomGlassPlacementMotion(outer, geometry: geometry, on: layer, now: now, justInstalled: fresh) else { continue }
                if best.map({ $0.motion.start + $0.motion.duration < motion.start + motion.duration }) ?? true {
                    best = (motion, layer, key)
                }
                if joining {
                    var start = sampled ?? LoomGlassPlacementGeometry(layer)
                    start.sample(geometry, on: layer, startsLater: fresh || now <= motion.start)
                    sampled = start
                }
            }
            if let sampled {
                let model = LoomGlassPlacementGeometry(layer)
                let offset = LoomGlassPlacementGeometry.joiningOffset(sampled: sampled, model: model, isMember: layer === member)
                initialFrame.origin.x += offset.dx
                initialFrame.origin.y += offset.dy
                initialFrame.size.width += offset.dw
                initialFrame.size.height += offset.dh
            }
            current = layer.superlayer
        }
        guard current === group, let best else { return nil }
        return (best.motion, joining ? snap(initialFrame) : .zero, best.layer, best.key)
    }
}
