import Foundation
import LoomCore
import LoomGeometry

enum LoomKeyframeGeometry {
    static let matrixKey = "loom.kf.matrix"
    static let maskKey = "loom.kf.maskRect"
    static let maskName = "loom.kf.mask"
    static let marker = "loom.kf.matrix"
    static let serialKey = "loom.kf.serial"
    static let startKey = "loom.kf.start"
    static let vertices = 12
    static var serial = 0

    static func foldsOffset(_ k: LoomKeyframes, _ track: String) -> Bool {
        guard track == "x" || track == "y", let frames = k.lists["matrix"] else { return false }
        return k.values[track]?.count == frames.count
    }

    static func matrix(_ v: Value) -> LoomTransform3D? {
        let list: [Value]
        switch v {
        case let .list(l): list = l
        case let .record(r):
            guard case let .list(l)? = r["matrix"] ?? r["value"] else { return nil }
            list = l
        default: return nil
        }
        let n = list.map { CGFloat($0.asDouble ?? 0) }
        if n.count == 6 {
            return LoomTransform3D(affine: LoomTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5]))
        }
        guard n.count == 16 else { return nil }
        return LoomTransform3D(m11: n[0], m12: n[1], m13: n[2], m14: n[3], m21: n[4], m22: n[5], m23: n[6], m24: n[7], m31: n[8], m32: n[9], m33: n[10], m34: n[11], m41: n[12], m42: n[13], m43: n[14], m44: n[15])
    }

    static func matrices(_ k: LoomKeyframes, model: LoomTransform3D) -> [LoomTransform3D]? {
        guard let frames = k.lists["matrix"], frames.count >= 2 else { return nil }
        let xs = foldsOffset(k, "x") ? k.values["x"] : nil
        let ys = foldsOffset(k, "y") ? k.values["y"] : nil
        return frames.enumerated().map { index, frame in
            var t = (matrix(frame) ?? .identity).concatenating(model)
            let dx = CGFloat(xs?[index] ?? 0), dy = CGFloat(ys?[index] ?? 0)
            if dx != 0 || dy != 0 { t = t.concatenating(LoomTransform3D.identity.translatedBy(x: dx, y: dy, z: 0)) }
            return t
        }
    }

    static func rects(_ k: LoomKeyframes) -> [CGRect]? {
        guard let frames = k.lists["maskRect"], frames.count >= 2 else { return nil }
        return frames.map { frame in
            let n = (frame.asList ?? []).map { CGFloat($0.asDouble ?? 0) }
            guard n.count == 4 else { return .zero }
            return CGRect(x: n[0], y: n[1], width: n[2], height: n[3]).standardized
        }
    }

    static func maskPolygons(_ k: LoomKeyframes, bounds: CGRect, anchorPoint: CGPoint, transform: LoomTransform3D) -> [[CGPoint]]? {
        guard let rects = rects(k) else { return nil }
        let poses = matrices(k, model: transform).flatMap { $0.count == rects.count ? $0 : nil }
        let anchor = CGPoint(x: bounds.minX + anchorPoint.x * bounds.width, y: bounds.minY + anchorPoint.y * bounds.height)
        return rects.enumerated().map { index, rect in
            padded(polygon(rect, bounds: bounds, anchor: anchor, transform: poses?[index] ?? transform), origin: bounds.origin)
        }
    }

    static func padded(_ points: [CGPoint], origin: CGPoint) -> [CGPoint] {
        var padded = points.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
        if padded.isEmpty { padded = [.zero] }
        while padded.count < vertices { padded.append(padded[padded.count - 1]) }
        return Array(padded.prefix(vertices))
    }

    static func polygon(_ rect: CGRect, bounds: CGRect, anchor a: CGPoint, transform t: LoomTransform3D) -> [CGPoint] {
        let shift = CGPoint(x: a.x - bounds.minX, y: a.y - bounds.minY)
        func forward(_ q: CGPoint) -> CGPoint? {
            let x = q.x - a.x, y = q.y - a.y
            let w = x * t.m14 + y * t.m24 + t.m44
            guard w > 1e-6 else { return nil }
            return CGPoint(x: shift.x + (x * t.m11 + y * t.m21 + t.m41) / w, y: shift.y + (x * t.m12 + y * t.m22 + t.m42) / w)
        }
        let m = [[t.m11, t.m12, t.m14], [t.m21, t.m22, t.m24], [t.m41, t.m42, t.m44]]
        let c00 = m[1][1] * m[2][2] - m[1][2] * m[2][1], c01 = m[1][2] * m[2][0] - m[1][0] * m[2][2], c02 = m[1][0] * m[2][1] - m[1][1] * m[2][0]
        let det = m[0][0] * c00 + m[0][1] * c01 + m[0][2] * c02
        guard abs(det) > 1e-12 else { return [] }
        let inv = [
            [c00 / det, (m[0][2] * m[2][1] - m[0][1] * m[2][2]) / det, (m[0][1] * m[1][2] - m[0][2] * m[1][1]) / det],
            [c01 / det, (m[0][0] * m[2][2] - m[0][2] * m[2][0]) / det, (m[0][2] * m[1][0] - m[0][0] * m[1][2]) / det],
            [c02 / det, (m[0][1] * m[2][0] - m[0][0] * m[2][1]) / det, (m[0][0] * m[1][1] - m[0][1] * m[1][0]) / det],
        ]
        func backward(_ p: CGPoint) -> CGPoint {
            let x = p.x - shift.x, y = p.y - shift.y
            let X = x * inv[0][0] + y * inv[1][0] + inv[2][0]
            let Y = x * inv[0][1] + y * inv[1][1] + inv[2][1]
            let W = x * inv[0][2] + y * inv[1][2] + inv[2][2]
            guard abs(W) > 1e-9 else { return a }
            return CGPoint(x: a.x + X / W, y: a.y + Y / W)
        }
        var quad: [CGPoint] = []
        for grow in [max(bounds.width, bounds.height), 0] {
            let b = bounds.insetBy(dx: -grow, dy: -grow)
            let corners = [CGPoint(x: b.minX, y: b.minY), CGPoint(x: b.maxX, y: b.minY), CGPoint(x: b.maxX, y: b.maxY), CGPoint(x: b.minX, y: b.maxY)].compactMap(forward)
            if corners.count == 4 {
                quad = corners
                break
            }
        }
        guard !quad.isEmpty else { return [] }
        return clip(quad, to: rect).map(backward)
    }

    static func clip(_ polygon: [CGPoint], to r: CGRect) -> [CGPoint] {
        var out = polygon
        let edges: [(CGPoint) -> CGFloat] = [{ $0.x - r.minX }, { r.maxX - $0.x }, { $0.y - r.minY }, { r.maxY - $0.y }]
        for inside in edges {
            guard !out.isEmpty else { break }
            let input = out
            out = []
            for (index, current) in input.enumerated() {
                let previous = input[(index + input.count - 1) % input.count]
                let dc = inside(current), dp = inside(previous)
                if dc >= 0 {
                    if dp < 0 { out.append(cross(previous, current, dp, dc)) }
                    out.append(current)
                } else if dp >= 0 {
                    out.append(cross(previous, current, dp, dc))
                }
            }
        }
        return out
    }

    private static func cross(_ a: CGPoint, _ b: CGPoint, _ da: CGFloat, _ db: CGFloat) -> CGPoint {
        let f = da / (da - db)
        return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
    }

    static func conjugated(_ m: LoomTransform3D, sx: CGFloat, sy: CGFloat, pivot: CGPoint) -> LoomTransform3D {
        let sx = sx == 0 ? 1 : sx, sy = sy == 0 ? 1 : sy
        let space = LoomTransform3D.identity.scaledBy(x: 1 / sx, y: 1 / sy, z: 1).concatenating(m).concatenating(LoomTransform3D.identity.scaledBy(x: sx, y: sy, z: 1))
        var t = LoomTransform3D.identity.translatedBy(x: -pivot.x, y: -pivot.y, z: 0).concatenating(space).concatenating(LoomTransform3D.identity.translatedBy(x: pivot.x, y: pivot.y, z: 0))
        t.m13 = 0
        t.m23 = 0
        t.m33 = 1
        t.m43 = 0
        return t
    }

    static func mirrored(_ values: [LoomTransform3D], source: LoomTransform3D, sx: CGFloat, sy: CGFloat, pivot: CGPoint) -> [LoomTransform3D] {
        let inverse = source.checkedInverse() ?? source
        return values.map { conjugated(inverse.concatenating($0), sx: sx, sy: sy, pivot: pivot) }
    }

    static func nextSerial() -> Int {
        serial += 1
        return serial
    }
}
