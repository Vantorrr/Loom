import AppKit
import LoomCore
import LoomGeometry

extension LoomKeyframeMirror {
    convenience init(id: String, target: NSView?, layer: CALayer? = nil, flipped: Bool = true, holdsLastFrame: Bool, completesWhenCut: Bool = false, completion: (() -> Void)?) {
        self.init(id: id, target: target as AnyObject?, layer: layer as AnyObject?, flipped: flipped, holdsLastFrame: holdsLastFrame, completesWhenCut: completesWhenCut, completion: completion)
        removeTarget = { [weak self] in
            guard let self else { return }
            if let target = self.target as? NSView { LoomKeyframeMirroring.remove(from: target) }
            if let layer = self.layer as? CALayer { LoomKeyframeMirroring.remove(from: layer) }
        }
        applyTarget = { [weak self] k, maximumDuration, maximumRepeats, maximumBlur, completion in
            guard let self else { return }
            if let target = self.target as? NSView {
                LoomKeyframeMirroring.apply(k, to: target, maximumDuration: maximumDuration, maximumRepeats: maximumRepeats, maximumBlur: maximumBlur, holdsLastFrame: self.holdsLastFrame, completesWhenCut: self.completesWhenCut, completion: completion)
            } else if let layer = self.layer as? CALayer {
                LoomKeyframeMirroring.apply(k, to: layer, flippedParent: self.flipped, flipped: self.flipped, maximumDuration: maximumDuration, maximumRepeats: maximumRepeats, maximumBlur: maximumBlur, holdsLastFrame: self.holdsLastFrame, completesWhenCut: self.completesWhenCut, completion: completion)
            }
        }
    }
}

public extension CALayer {
    var loomPosition: CGPoint { CGPoint(x: position.x + transform.m41, y: position.y + transform.m42) }

    func stopLoomMotion() {
        for key in animationKeys() ?? [] where key.hasPrefix(LoomKeyframeMirroring.keyPrefix) { removeAnimation(forKey: key) }
    }
}

extension LoomKeyframeMirroring {
    static func remove(from view: NSView) {
        guard let layer = view.layer else { return }
        remove(from: layer)
    }

    static func remove(from layer: CALayer) {
        for key in keys { layer.removeAnimation(forKey: key) }
        if layer.mask?.name == maskName { layer.mask = nil }
    }

    @discardableResult
    static func apply(_ k: LoomKeyframes, to view: NSView, maximumDuration: Double, maximumRepeats: Float, maximumBlur: Double = 0, holdsLastFrame: Bool = false, completesWhenCut: Bool = false, completion: (() -> Void)?) -> Bool {
        if view.layer == nil { view.wantsLayer = true }
        guard let layer = view.layer else { return false }
        return apply(k, to: layer, flippedParent: view.superview?.isFlipped ?? false, flipped: view.isFlipped, maximumDuration: maximumDuration, maximumRepeats: maximumRepeats, maximumBlur: maximumBlur, holdsLastFrame: holdsLastFrame, completesWhenCut: completesWhenCut, completion: completion)
    }

    static func hasBlurFilter(_ layer: CALayer) -> Bool {
        layer.filters?.contains { ($0 as? NSObject)?.value(forKey: "name") as? String == "gaussianBlur" } == true
    }

    @discardableResult
    static func apply(_ k: LoomKeyframes, to layer: CALayer, flippedParent flippedSuperview: Bool, flipped: Bool, maximumDuration: Double, maximumRepeats: Float, maximumBlur: Double = 0, holdsLastFrame: Bool = false, completesWhenCut: Bool = false, completion: (() -> Void)?) -> Bool {
        remove(from: layer)
        let duration = clampedDuration(k.duration, maximum: maximumDuration)
        let timing = LoomKeyframeTiming(k)
        var end = completion.map { done in
            LoomAnimationCompletion { finished in
                if finished || completesWhenCut { done() }
            }
        }
        func make(_ path: String, _ values: [Any], additive: Bool, track: String?, times: [Double]?) -> CAAnimation {
            let a = CAKeyframeAnimation(keyPath: path)
            a.values = values
            if let times, times.count == values.count { a.keyTimes = times.map { NSNumber(value: $0) } }
            a.timingFunctions = timing.functions(for: track, values: values.count)
            a.isAdditive = additive
            a.duration = duration
            a.repeatCount = clampedRepeats(k.repeatCount, maximum: maximumRepeats)
            a.autoreverses = k.autoreverse
            let hold = shouldHoldLastFrame(holdsLastFrame, repeatCount: a.repeatCount)
            if !hold.removedOnCompletion { a.isRemovedOnCompletion = false }
            if hold.fillForwards { a.fillMode = .forwards }
            if let begin = delayedBegin(delay: k.delay, maximumDuration: maximumDuration, since: k.since.map { layer.convertTime($0, from: nil) }, now: layer.convertTime(CACurrentMediaTime(), from: nil)) {
                a.beginTime = begin
                a.fillMode = holdsLastFrame ? .both : .backwards
            }
            if let delegate = end {
                a.delegate = delegate
                end = nil
            }
            return a
        }
        let ySign = ySign(flippedParent: flippedSuperview)
        if let transforms = poses(k, flippedParent: flippedSuperview, size: layer.bounds.size, anchor: layer.anchorPoint, model: LoomTransform3D(layer.transform)),
           let plan = transformPlan(k) {
            layer.add(make("transform", transforms.map { NSValue(caTransform3D: $0.caTransform3D) }, additive: false, track: plan.present.count == 1 ? plan.present[0] : nil, times: plan.times), forKey: keyPrefix + "transform")
        }
        if let opacities = k.values["opacity"] {
            let model = Double(layer.opacity)
            layer.add(make("opacity", opacities.map { NSNumber(value: clampedOpacity($0, model: model)) }, additive: false, track: "opacity", times: k.times), forKey: keyPrefix + "opacity")
        }
        if let radii = k.values["cornerRadius"] {
            layer.add(make("cornerRadius", radii.map { NSNumber(value: clampedRadius($0)) }, additive: false, track: "cornerRadius", times: k.times), forKey: keyPrefix + "cornerRadius")
        }
        if let radii = k.values["blur"], maximumBlur > 0 {
            if !hasBlurFilter(layer) { layer.filters = (layer.filters ?? []) + [LoomBlur.filter(0)] }
            layer.add(make(LoomBlur.keyPath, radii.map { NSNumber(value: clampedBlur($0, maximum: maximumBlur)) }, additive: false, track: "blur", times: k.times), forKey: keyPrefix + "blur")
        }
        if k.values.keys.contains(where: LoomKeyframes.maskTracks.contains) {
            let down = layer.superlayer.map { layer.convert(CGPoint(x: 0, y: 1), to: $0).y - layer.convert(CGPoint.zero, to: $0).y } ?? (flipped == flippedSuperview ? 1 : -1)
            Renderer.applyKeyframeMask(k, to: layer, name: maskName, ySign: ySign * (down < 0 ? -1 : 1)) { path, values, additive, track in
                make(path, values, additive: additive, track: track, times: k.times)
            }
            if let mask = layer.mask, mask.name == maskName {
                for track in LoomKeyframes.maskTracks {
                    if let animation = mask.animation(forKey: "loom.kf." + track) {
                        mask.removeAnimation(forKey: "loom.kf." + track)
                        mask.add(animation, forKey: keyPrefix + track)
                    }
                }
            }
        }
        if let end {
            DispatchQueue.main.async { end.animationDidStop(CAAnimation(), finished: true) }
        }
        return true
    }
}

extension LoomView {
    @discardableResult
    public func mirrorKeyframes(of id: String, onto target: NSView, holdsLastFrame: Bool = false, completesWhenCut: Bool = false, completion: (() -> Void)? = nil) -> Bool {
        stopMirroringKeyframes(onto: target)
        let mirror = LoomKeyframeMirror(id: id, target: target, holdsLastFrame: holdsLastFrame, completesWhenCut: completesWhenCut, completion: completion)
        keyframeMirrors.append(mirror)
        sync(mirror)
        return mirror.applied != nil
    }

    @discardableResult
    public func mirrorKeyframes(of id: String, onto layer: CALayer, flipped: Bool = true, holdsLastFrame: Bool = false, completesWhenCut: Bool = false, completion: (() -> Void)? = nil) -> Bool {
        stopMirroringKeyframes(onto: layer)
        let mirror = LoomKeyframeMirror(id: id, target: nil, layer: layer, flipped: flipped, holdsLastFrame: holdsLastFrame, completesWhenCut: completesWhenCut, completion: completion)
        keyframeMirrors.append(mirror)
        sync(mirror)
        return mirror.applied != nil
    }

    public func stopMirroringKeyframes(onto target: NSView) {
        keyframeMirrors.removeAll { mirror in
            guard mirror.target === target || mirror.isGone else { return false }
            mirror.remove()
            return true
        }
    }

    public func stopMirroringKeyframes(onto layer: CALayer) {
        keyframeMirrors.removeAll { mirror in
            guard mirror.layer === layer || mirror.isGone else { return false }
            mirror.remove()
            return true
        }
    }

    public func forgetKeyframeMirrors() {
        keyframeMirrors.removeAll()
    }

    func syncKeyframeMirrors() {
        keyframeMirrors.removeAll { $0.isGone }
        for mirror in keyframeMirrors { sync(mirror) }
    }

    private func sync(_ mirror: LoomKeyframeMirror) {
        guard !mirror.isGone else { return }
        let frames = element(id: mirror.id)?.style.keyframes
        guard frames != mirror.applied else { return }
        mirror.applied = frames
        guard let frames else {
            mirror.remove()
            return
        }
        let completion = mirror.completion
        mirror.completion = nil
        mirror.apply(frames, maximumDuration: renderer.limits.duration, maximumRepeats: renderer.limits.repeats, maximumBlur: Double(renderer.limits.blur), completion: completion)
    }
}
