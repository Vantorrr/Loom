import AppKit
import LoomCore
import LoomGeometry

extension LoomTransform3D {
    init(_ t: CATransform3D) {
        self.init(m11: t.m11, m12: t.m12, m13: t.m13, m14: t.m14, m21: t.m21, m22: t.m22, m23: t.m23, m24: t.m24, m31: t.m31, m32: t.m32, m33: t.m33, m34: t.m34, m41: t.m41, m42: t.m42, m43: t.m43, m44: t.m44)
    }

    var caTransform3D: CATransform3D {
        CATransform3D(m11: m11, m12: m12, m13: m13, m14: m14, m21: m21, m22: m22, m23: m23, m24: m24, m31: m31, m32: m32, m33: m33, m34: m34, m41: m41, m42: m42, m43: m43, m44: m44)
    }
}

extension LoomKeyframeGeometry {
    static func matrices(_ k: LoomKeyframes, model: CATransform3D) -> [CATransform3D]? {
        matrices(k, model: LoomTransform3D(model))?.map(\.caTransform3D)
    }

    static func maskPaths(_ k: LoomKeyframes, layer l: CALayer) -> [CGPath]? {
        guard let polygons = maskPolygons(k, bounds: l.bounds, anchorPoint: l.anchorPoint, transform: LoomTransform3D(l.transform)) else { return nil }
        return polygons.map { path($0, origin: .zero) }
    }

    static func path(_ points: [CGPoint], origin: CGPoint) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: padded(points, origin: origin))
        path.closeSubpath()
        return path
    }

    static func mask(of layer: CALayer?) -> CAShapeLayer? {
        var link = layer?.mask
        while let current = link {
            if current.name == maskName { return current as? CAShapeLayer }
            link = current.mask
        }
        return nil
    }

    static func attach(_ mask: CAShapeLayer, to layer: CALayer) {
        guard Self.mask(of: layer) !== mask else { return }
        var host = layer
        while let next = host.mask { host = next }
        host.mask = mask
    }

    @discardableResult
    static func detachMask(from layer: CALayer?) -> CAShapeLayer? {
        var host = layer
        while let current = host, let next = current.mask {
            if next.name == maskName {
                current.mask = next.mask
                next.mask = nil
                return next as? CAShapeLayer
            }
            host = next
        }
        return nil
    }

    static func install(_ paths: [CGPath], on l: CALayer, animation: CAAnimation) {
        let mask = mask(of: l) ?? CAShapeLayer()
        mask.name = maskName
        mask.fillColor = CGColor(gray: 0, alpha: 1)
        mask.frame = l.bounds
        mask.path = paths.last
        mask.setValue(nextSerial(), forKey: serialKey)
        mask.setValue(CACurrentMediaTime(), forKey: startKey)
        attach(mask, to: l)
        mask.add(animation, forKey: maskKey)
    }

    static func conjugated(_ m: CATransform3D, _ g: LoomNativeFollow.Geometry) -> CATransform3D {
        conjugated(LoomTransform3D(m), sx: g.sx, sy: g.sy, pivot: g.pivot).caTransform3D
    }

    static func mirror(_ keyframes: CAKeyframeAnimation, source: CALayer, geometry g: LoomNativeFollow.Geometry) -> [(String, CAAnimation)] {
        guard let raw = keyframes.values else { return [] }
        let values = raw.compactMap { ($0 as? NSValue)?.caTransform3DValue }
        guard values.count == raw.count, !values.isEmpty else { return [] }
        let mirrored = mirrored(values.map(LoomTransform3D.init), source: LoomTransform3D(source.transform), sx: g.sx, sy: g.sy, pivot: g.pivot)
        keyframes.values = mirrored.map { NSValue(caTransform3D: $0.caTransform3D) }
        keyframes.isAdditive = true
        return [("", keyframes)]
    }
}

extension LoomView {
    func syncKeyframeMask(_ view: NSView, _ e: Element, detached: CAShapeLayer?) {
        guard let source = e.renderObject as? LoomLayer, let sourceMask = LoomKeyframeGeometry.mask(of: source),
              source.keyframes?.lists["maskRect"] != nil, let layer = view.layer else { return }
        let serial = sourceMask.value(forKey: LoomKeyframeGeometry.serialKey) as? Int
        if let detached, detached.value(forKey: LoomKeyframeGeometry.serialKey) as? Int == serial, detached.bounds.size == layer.bounds.size {
            LoomKeyframeGeometry.attach(detached, to: layer)
            return
        }
        let mask = detached ?? CAShapeLayer()
        mask.removeAllAnimations()
        mask.name = LoomKeyframeGeometry.maskName
        mask.fillColor = CGColor(gray: 0, alpha: 1)
        mask.frame = layer.bounds
        mask.setValue(serial, forKey: LoomKeyframeGeometry.serialKey)
        var flip = CGAffineTransform.identity
        if view.isFlipped != isFlipped { flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: layer.bounds.height) }
        func placed(_ path: CGPath?) -> CGPath? { path.flatMap { $0.copy(using: &flip) } }
        mask.path = placed(sourceMask.path)
        if let animation = sourceMask.animation(forKey: LoomKeyframeGeometry.maskKey)?.copy() as? CAKeyframeAnimation {
            animation.values = animation.values?.compactMap { value in CFGetTypeID(value as CFTypeRef) == CGPath.typeID ? placed(value as! CGPath) : nil }
            animation.delegate = nil
            if animation.beginTime != 0 {
                animation.beginTime = mask.convertTime(sourceMask.convertTime(animation.beginTime, to: nil), from: nil)
            } else if let start = sourceMask.value(forKey: LoomKeyframeGeometry.startKey) as? CFTimeInterval {
                animation.beginTime = mask.convertTime(start, from: nil)
                animation.fillMode = .backwards
            }
            mask.add(animation, forKey: LoomKeyframeGeometry.maskKey)
        }
        LoomKeyframeGeometry.attach(mask, to: layer)
    }
}
