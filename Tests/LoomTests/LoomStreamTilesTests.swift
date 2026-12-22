import XCTest
@testable import LoomGeometry

final class LoomStreamTilesTests: XCTestCase {
    func testSpansCoverTheCanvasWithoutGaps() {
        XCTAssertEqual(LoomStreamTiles.spans(height: 0), [])
        XCTAssertEqual(LoomStreamTiles.spans(height: 512), [LoomStreamTiles.Span(top: 0, height: 512)])
        XCTAssertEqual(
            LoomStreamTiles.spans(height: 1200),
            [
                LoomStreamTiles.Span(top: 0, height: 512),
                LoomStreamTiles.Span(top: 512, height: 512),
                LoomStreamTiles.Span(top: 1024, height: 176),
            ]
        )
        let spans = LoomStreamTiles.spans(height: 4097, bandHeight: 512)
        XCTAssertEqual(spans.first?.top, 0)
        XCTAssertEqual(spans.last?.end, 4097)
        XCTAssertEqual(spans.reduce(0) { $0 + $1.height }, 4097)
        XCTAssertTrue(zip(spans, spans.dropFirst()).allSatisfy { $0.end == $1.top })
    }

    func testKeptRowsMatchTheUnchangedPrefix() {
        let rows = LoomStreamTiles.keptPixelRows(
            unchangedTop: 40, originY: 6, outset: 3, scale: 2, canvasHeight: 200, previousHeight: 180
        )
        XCTAssertEqual(rows, 98)
        XCTAssertNil(LoomStreamTiles.keptPixelRows(
            unchangedTop: 40, originY: 6, outset: 3, scale: 2, canvasHeight: 90, previousHeight: 180
        ))
        XCTAssertNil(LoomStreamTiles.keptPixelRows(
            unchangedTop: 0, originY: 0, outset: 0, scale: 2, canvasHeight: 200, previousHeight: 180
        ))
    }

    func testFinishedBandsAreReusedAndTheTailIsCopied() {
        let finished = LoomStreamTiles.Span(top: 0, height: 512)
        let tail = LoomStreamTiles.Span(top: 512, height: 200)
        XCTAssertTrue(LoomStreamTiles.canReuse(span: finished, previousHeight: 512, keptRows: 600))
        XCTAssertFalse(LoomStreamTiles.canReuse(span: tail, previousHeight: 200, keptRows: 600))
        XCTAssertFalse(LoomStreamTiles.canReuse(span: finished, previousHeight: 500, keptRows: 600))
        XCTAssertEqual(LoomStreamTiles.copiedRows(span: tail, keptRows: 600), 88)
        XCTAssertEqual(LoomStreamTiles.copiedRows(span: finished, keptRows: 600), 512)
        XCTAssertEqual(LoomStreamTiles.copiedRows(span: LoomStreamTiles.Span(top: 1024, height: 100), keptRows: 600), 0)
    }

    func testDirtyTextRangeCoversTheBandAndTheKeptEdge() {
        let span = LoomStreamTiles.Span(top: 512, height: 512)
        let range = LoomStreamTiles.dirtyTextRange(
            span: span, keptTop: 240, scale: 2, outset: 3, originY: 6
        )
        XCTAssertEqual(range.lowerBound, LoomStreamTiles.textY(row: 512, scale: 2, outset: 3, originY: 6) - 1)
        XCTAssertEqual(range.upperBound, LoomStreamTiles.textY(row: 1024, scale: 2, outset: 3, originY: 6) + 1)
        let clipped = LoomStreamTiles.dirtyTextRange(
            span: span, keptTop: 400, scale: 2, outset: 3, originY: 6
        )
        XCTAssertEqual(clipped.lowerBound, 400)
        let fresh = LoomStreamTiles.dirtyTextRange(
            span: span, keptTop: nil, scale: 2, outset: 3, originY: 6
        )
        XCTAssertEqual(fresh.lowerBound, LoomStreamTiles.textY(row: 512, scale: 2, outset: 3, originY: 6) - 1)
    }

    func testViewportOverlapAndPrefixCount() {
        let span = LoomStreamTiles.Span(top: 512, height: 512)
        XCTAssertTrue(LoomStreamTiles.overlaps(span: span, scale: 2, visibleMinY: 200, visibleMaxY: 300))
        XCTAssertFalse(LoomStreamTiles.overlaps(span: span, scale: 2, visibleMinY: 0, visibleMaxY: 200))
        XCTAssertFalse(LoomStreamTiles.overlaps(span: span, scale: 2, visibleMinY: 600, visibleMaxY: 700))
        XCTAssertEqual(LoomStreamTiles.prefixCount(previous: [1, 2, 3, 4], next: [1, 2, 9]), 2)
        XCTAssertEqual(LoomStreamTiles.prefixCount(previous: [1, 2], next: [1, 2, 3]), 2)
        XCTAssertEqual(LoomStreamTiles.prefixCount(previous: [] as [Int], next: [1]), 0)
    }

    func testGrowingCanvasKeepsWholeBandsAndMarksOnlyTheChangedTail() {
        var height = 1800
        var keptRows = 0
        var reused = 0
        var redrawn = 0
        for step in 0..<12 {
            let next = height + (step.isMultiple(of: 3) ? 36 : 0)
            keptRows = LoomStreamTiles.keptPixelRows(
                unchangedTop: CGFloat(height - 48) / 2,
                originY: 6,
                outset: 3,
                scale: 2,
                canvasHeight: next,
                previousHeight: height
            ) ?? 0
            for span in LoomStreamTiles.spans(height: next) {
                if LoomStreamTiles.canReuse(span: span, previousHeight: span.height, keptRows: keptRows) {
                    reused += 1
                } else {
                    redrawn += 1
                    XCTAssertGreaterThanOrEqual(LoomStreamTiles.copiedRows(span: span, keptRows: keptRows), 0)
                }
            }
            height = next
        }
        XCTAssertGreaterThan(reused, redrawn)
        XCTAssertGreaterThan(redrawn, 0)
    }
}
