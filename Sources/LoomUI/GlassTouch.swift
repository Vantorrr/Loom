import Foundation
import LoomCore
import LoomGeometry

enum LoomGlassTouching {
    static let key = "loom.glassPress"
    static let liftOnMass: CGFloat = 1.36
    static let liftOnStiffness: CGFloat = 568
    static let liftOnDamping: CGFloat = 39.7
    static let liftOffMass: CGFloat = 2
    static let liftOffStiffness: CGFloat = 460
    static let liftOffDamping: CGFloat = 21.8

    static func field(_ v: Value, _ name: String) -> Value? {
        guard case let .record(r) = v else { return nil }
        return r[name]
    }

    static func isInteractive(_ e: Element) -> Bool {
        let v = e.style.backdrop
        guard field(v, "material")?.text == "glass" else { return false }
        return field(v, "interactive")?.isTruthy ?? false
    }

    static func target(_ e: Element) -> Element? {
        var c: Element? = e
        while let x = c {
            if isInteractive(x) { return x }
            c = x.parent
        }
        return ancestorPressed(e)
    }

    static func ancestorPressed(_ e: Element) -> Element? {
        for child in e.children {
            if isInteractive(child), field(child.style.backdrop, "ancestorPress")?.isTruthy == true { return child }
            if child.kind.isTransparent, let found = ancestorPressed(child) { return found }
        }
        return nil
    }

    static func stretch(from start: CGPoint, to p: CGPoint, tracking: Bool) -> CGPoint {
        tracking ? CGPoint(x: p.x - start.x, y: p.y - start.y) : .zero
    }

    static func pressTransform(size: CGSize, tracking: Bool, stretch: CGPoint) -> LoomTransform3D {
        let width = max(1, size.width), height = max(1, size.height)
        let aspect = width / height
        guard tracking else { return .identity }
        let base = 1 + 4 / (width < height ? height : width)
        let x = stretch.x / aspect
        let length = (x * x + stretch.y * stretch.y).squareRoot()
        guard length != 0 else { return LoomTransform3D.identity.scaledBy(x: base, y: base, z: 1) }
        let normal = CGPoint(x: x / length, y: stretch.y / length)
        let k = -1 / ((length / height) / (5 * aspect) + 1) + 1
        let extra = (height + 16 / aspect) / height - 1
        let t = extra * k * aspect
        var m = LoomTransform3D.identity
        if abs(normal.x) > abs(normal.y) {
            let d = abs(normal.x) - abs(normal.y)
            m.m11 = base * (1 + t * d)
            m.m22 = base * (1 / (1 + t * d))
        } else {
            let d = abs(normal.y) - abs(normal.x)
            m.m11 = base * (1 / (1 + t * d))
            m.m22 = base * (1 + t * d)
        }
        m.m41 = normal.x * 24 * k
        m.m42 = normal.y * 24 * k
        return m
    }
}
