import Foundation

public enum LoomStreamTiles {
    public static let defaultBandHeight = 512

    public struct Span: Equatable, Sendable {
        public var top: Int
        public var height: Int

        public init(top: Int, height: Int) {
            self.top = top
            self.height = height
        }

        public var end: Int { top + height }
    }

    public static func spans(height: Int, bandHeight: Int = defaultBandHeight) -> [Span] {
        guard height > 0, bandHeight > 0 else { return [] }
        var result: [Span] = []
        var top = 0
        while top < height {
            let spanHeight = min(bandHeight, height - top)
            result.append(Span(top: top, height: spanHeight))
            top += spanHeight
        }
        return result
    }

    public static func keptPixelRows(
        unchangedTop: CGFloat,
        originY: CGFloat,
        outset: CGFloat,
        scale: CGFloat,
        canvasHeight: Int,
        previousHeight: Int
    ) -> Int? {
        guard canvasHeight > 0, previousHeight > 0, scale > 0 else { return nil }
        let rows = Int(((unchangedTop + originY + outset) * scale).rounded(.up))
        return rows > 0 && rows <= min(canvasHeight, previousHeight) ? rows : nil
    }

    public static func canReuse(span: Span, previousHeight: Int, keptRows: Int) -> Bool {
        previousHeight == span.height && span.end <= keptRows
    }

    public static func copiedRows(span: Span, keptRows: Int) -> Int {
        max(0, min(keptRows - span.top, span.height))
    }

    public static func textY(row: Int, scale: CGFloat, outset: CGFloat, originY: CGFloat) -> CGFloat {
        CGFloat(row) / scale - outset - originY
    }

    public static func dirtyTextRange(
        span: Span,
        keptTop: CGFloat?,
        scale: CGFloat,
        outset: CGFloat,
        originY: CGFloat,
        pad: CGFloat = 1
    ) -> ClosedRange<CGFloat> {
        let first = max(keptTop ?? -.infinity, textY(row: span.top, scale: scale, outset: outset, originY: originY) - pad)
        let last = max(first, textY(row: span.end, scale: scale, outset: outset, originY: originY) + pad)
        return first...last
    }

    public static func overlaps(span: Span, scale: CGFloat, visibleMinY: CGFloat, visibleMaxY: CGFloat) -> Bool {
        guard scale > 0, span.height > 0 else { return false }
        let top = CGFloat(span.top) / scale
        let bottom = CGFloat(span.end) / scale
        return bottom >= visibleMinY && top <= visibleMaxY
    }

    public static func prefixCount<T: Equatable>(previous: [T], next: [T]) -> Int {
        var count = 0
        let limit = min(previous.count, next.count)
        while count < limit, previous[count] == next[count] { count += 1 }
        return count
    }
}
