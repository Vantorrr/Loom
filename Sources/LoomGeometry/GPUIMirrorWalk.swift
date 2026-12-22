import Foundation

public enum LoomGPUIMirrorWalk {
    public static func skipsHidden(_ isHidden: Bool) -> Bool { isHidden }

    public static func unseenMotionPath(_ path: String) -> Bool {
        path.hasPrefix("filters.")
    }

    public static func unseenMotion(_ paths: [String]) -> Bool {
        !paths.isEmpty && paths.allSatisfy(unseenMotionPath)
    }

    public static func reusesEmission(clean: Bool, redrawn: Bool, unseenMotion: Bool) -> Bool {
        clean && (!redrawn || unseenMotion)
    }

    public static func skipsBelowCover(index: Int, coverIndex: Int) -> Bool {
        index < coverIndex
    }

    public static func covers(hidden: Bool, opacity: Float, hasFilter: Bool, cornerRadius: CGFloat, transformIdentity: Bool,
                              frame: LoomRect, bounds: LoomRect, hasMask: Bool, backgroundAlpha: UInt8, opaqueContents: Bool) -> Bool {
        guard !hidden, opacity == 1, !hasFilter, cornerRadius == 0, transformIdentity, !hasMask else { return false }
        guard contains(frame.insetBy(dx: -0.01, dy: -0.01), bounds) else { return false }
        return backgroundAlpha == 255 || opaqueContents
    }

    public static func covered(frame: LoomRect, cover: LoomRect, hidden: Bool, animated: Bool, dirty: Bool,
                               shadowOpacity: Float, masksToBounds: Bool) -> Bool {
        guard !hidden, !animated, !dirty, shadowOpacity <= 0, masksToBounds else { return false }
        return contains(cover.insetBy(dx: -0.01, dy: -0.01), frame)
    }

    public static func contains(_ outer: LoomRect, _ inner: LoomRect) -> Bool {
        guard !outer.isNull, !inner.isNull, !outer.isEmpty else { return false }
        return inner.minX >= outer.minX && inner.minY >= outer.minY && inner.maxX <= outer.maxX && inner.maxY <= outer.maxY
    }
}
