import Foundation
import LoomCore
import LoomGeometry

enum LoomGlassPressMedia {
    static func isInside(_ e: Element, _ ancestor: Element) -> Bool {
        var p: Element? = e.parent
        while let x = p {
            if x === ancestor { return true }
            p = x.parent
        }
        return false
    }

    static func unpressedFrame(_ r: CGRect, press: LoomTransform3D, center: CGPoint, translation: CGPoint) -> CGRect {
        guard press.m11 != 0, press.m22 != 0 else { return r }
        return CGRect(x: center.x + (r.minX - center.x - translation.x) / press.m11, y: center.y + (r.minY - center.y - translation.y) / press.m22,
                      width: r.width / press.m11, height: r.height / press.m22)
    }

    static func pressGeometry(center: CGPoint, origin: CGPoint, mappedTranslation: CGPoint) -> (center: CGPoint, translation: CGPoint) {
        (center, CGPoint(x: mappedTranslation.x - origin.x, y: mappedTranslation.y - origin.y))
    }

    static func followTransform(press: LoomTransform3D?, center: CGPoint, translation: CGPoint, position: CGPoint) -> LoomTransform3D {
        var target = LoomTransform3D.identity
        guard let press else { return target }
        target.m11 = press.m11
        target.m22 = press.m22
        target.m41 = (press.m11 - 1) * (position.x - center.x) + translation.x
        target.m42 = (press.m22 - 1) * (position.y - center.y) + translation.y
        return target
    }
}
