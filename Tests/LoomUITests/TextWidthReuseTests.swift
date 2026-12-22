import AppKit
import CoreText
import XCTest
@testable import LoomCore
@testable import LoomUI

final class TextWidthReuseTests: XCTestCase {
    private func key(_ text: String, size: CGFloat = 14, limit: Int = 0, align: Align = .start, markdown: String = "", truncation: UInt8 = 0, spans: Value = .null) -> TextKey {
        TextKey(text: text, font: FontSpec(size: size), lineLimit: limit, align: align, strike: false, underline: false, markdown: markdown, spans: spans, truncation: truncation)
    }

    private func system() -> TextSystem {
        let ts = TextSystem(theme: .light)
        ts.sharedBoxes = nil
        return ts
    }

    private func assertMatch(_ box: TextBox, _ expected: TextBox, _ label: String) {
        XCTAssertEqual(box.size, expected.size, label)
        XCTAssertEqual(box.origins, expected.origins, label)
        XCTAssertEqual(box.truncated, expected.truncated, label)
        XCTAssertEqual(box.lines.map { CTLineGetStringRange($0).location }, expected.lines.map { CTLineGetStringRange($0).location }, label)
        XCTAssertEqual(box.lines.map { CTLineGetStringRange($0).length }, expected.lines.map { CTLineGetStringRange($0).length }, label)
        XCTAssertEqual(box.drawnGlyphs, expected.drawnGlyphs, label)
        XCTAssertEqual(box.drawnPositions, expected.drawnPositions, label)
    }

    func testWideningInsideTheBreakRangeReusesTheCachedBox() throws {
        let ts = system()
        let k = key("A message that is long enough to wrap onto a second line in a narrow column of a chat list")
        let first = try XCTUnwrap(ts.box(for: k, width: 150))
        XCTAssertGreaterThan(first.lines.count, 1)
        let layouts = ts.layouts
        var reused = 0
        for w in stride(from: CGFloat(151), through: 230, by: 1) where first.serves(w) {
            let box = try XCTUnwrap(ts.box(for: k, width: w))
            XCTAssertTrue(box === first, "width \(w)")
            reused += 1
        }
        XCTAssertGreaterThan(reused, 0)
        XCTAssertEqual(ts.layouts, layouts)
    }

    func testServesAgreesWithColdShapingAcrossWidthsAndScripts() throws {
        let samples: [(String, String, Int, Align)] = [
            ("Short title", "", 0, .start),
            ("A message that is long enough to wrap onto a second line in a narrow column of a chat list", "", 0, .start),
            ("A message that is long enough to wrap onto a second line in a narrow column of a chat list", "", 0, .center),
            ("Line one\nline two is a bit longer\n\nfour", "", 0, .start),
            ("Supercalifragilisticexpialidocious is a long word that cannot break anywhere at all", "", 0, .end),
            ("self-contained hyphen-words and a/b/c paths in a sentence that wraps across lines", "", 0, .start),
            ("Emoji 👩‍👩‍👧‍👦 and ‘quotes’ — with a dash, and نص عربي mixed in", "", 0, .start),
            ("日本語の文章が折り返されるときのテスト文字列です", "", 0, .start),
            ("**Bold** text with a [link](https://example.com) inside a sentence that wraps", "bold", 0, .start),
            ("A **bold** start, a [link](https://example.com) and enough words to wrap over several lines of the bubble", "rich", 0, .start),
            ("Single line with trailing spaces   ", "", 0, .start),
            ("Cafe\u{301} with friends and colleagues meeting after lunch", "", 0, .start),
        ]
        var served = 0
        var widened = 0
        for (text, markdown, limit, align) in samples {
            let warm = system()
            for base in stride(from: CGFloat(72), through: 280, by: 26) {
                let box = try XCTUnwrap(warm.box(for: key(text, limit: limit, align: align, markdown: markdown), width: base))
                for w in stride(from: CGFloat(40), through: 320, by: 3) where box.serves(w) {
                    let cold = system()
                    let direct = try XCTUnwrap(cold.layout(key(text, limit: limit, align: align, markdown: markdown), width: w, generation: nil))
                    assertMatch(box, direct, "'\(text)' base=\(base) w=\(w)")
                    served += 1
                    if w > base { widened += 1 }
                }
            }
        }
        XCTAssertGreaterThan(served, 800)
        XCTAssertGreaterThan(widened, 80)
    }

    func testNarrowingPastTheUsedWidthReshapesAndWideningPastTheNextBreakReshapes() throws {
        let ts = system()
        let cold = system()
        let k = key("Several ordinary words that wrap when the column becomes narrow enough")
        let wide = try XCTUnwrap(ts.box(for: k, width: 220))
        XCTAssertGreaterThan(wide.lines.count, 1)
        let narrowWidth = max(24, wide.size.width - 8)
        XCTAssertFalse(wide.serves(narrowWidth))
        let layouts = ts.layouts
        let narrowed = try XCTUnwrap(ts.box(for: k, width: narrowWidth))
        XCTAssertGreaterThan(ts.layouts, layouts)
        assertMatch(narrowed, try XCTUnwrap(cold.layout(k, width: narrowWidth, generation: nil)), "narrow")
        var probe = wide.width + 1
        while probe < wide.width + 240, wide.serves(probe) { probe += 1 }
        XCTAssertFalse(wide.serves(probe))
        let widened = try XCTUnwrap(ts.box(for: k, width: probe))
        assertMatch(widened, try XCTUnwrap(cold.layout(k, width: probe, generation: nil)), "wide")
    }

    func testTruncationAndLineLimitDoNotReuseADifferentConstraint() throws {
        let samples = [
            key("The quarterly report shows steady growth across regions while analysts expect new markets", limit: 1),
            key("The quarterly report shows steady growth across regions while analysts expect new markets", limit: 2),
            key("Anna-Maria Kowalski-Brandt von Hohenberg und Weissenfels", limit: 1, truncation: 1),
            key("ملف طويل يحتاج إلى اختصار في نهاية السطر الظاهر", limit: 1, truncation: 2),
        ]
        for k in samples {
            let ts = system()
            let cold = system()
            let box = try XCTUnwrap(ts.box(for: k, width: 120))
            XCTAssertTrue(box.truncated || box.lines.count == k.lineLimit || k.lineLimit == 0)
            for w: CGFloat in [96, 108, 132, 150] where w != 120 {
                if box.truncated {
                    XCTAssertFalse(box.serves(w) && w > box.width, "\(k.text) \(w)")
                }
                let next = try XCTUnwrap(ts.box(for: k, width: w))
                assertMatch(next, try XCTUnwrap(cold.layout(k, width: w, generation: nil)), "\(k.text) \(w)")
            }
        }
    }

    func testFontAndSpanChangesMissTheWidthCache() throws {
        let ts = system()
        let text = "Shared words that wrap in a compact column of the thread"
        let regular = try XCTUnwrap(ts.box(for: key(text, size: 13), width: 140))
        let larger = try XCTUnwrap(ts.box(for: key(text, size: 17), width: 140))
        XCTAssertFalse(regular === larger)
        XCTAssertNotEqual(regular.size, larger.size)
        var spanned = key("", size: 13)
        spanned.spans = .list([
            .record(["text": .string("Shared "), "color": .string("accent")]),
            .record(["text": .string("words that wrap in a compact column of the thread")]),
        ])
        let rich = try XCTUnwrap(ts.box(for: spanned, width: 140))
        XCTAssertFalse(rich === regular)
        let again = try XCTUnwrap(ts.box(for: key(text, size: 13), width: 140))
        XCTAssertTrue(again === regular)
    }

    func testTypesetterCacheEvictionStillMatchesColdShaping() throws {
        let warm = system()
        let cold = system()
        var keys: [TextKey] = []
        for i in 0..<320 {
            keys.append(key("Eviction sample \(i) keeps enough words to wrap when the sidebar narrows during a drag"))
        }
        for k in keys {
            _ = try XCTUnwrap(warm.layout(k, width: 180, generation: nil))
        }
        for k in keys.prefix(12) {
            for w: CGFloat in [180, 140, 210, 96] {
                let box = try XCTUnwrap(warm.layout(k, width: w, generation: nil))
                assertMatch(box, try XCTUnwrap(cold.layout(k, width: w, generation: nil)), "\(k.text) \(w)")
            }
        }
    }

    func testCachedMeasureHitsWhenOnlyTheWidthStaysInsideTheSameBreaks() throws {
        let ts = system()
        let k = key("Preview text that wraps onto two lines inside a chat row when the divider moves")
        let first = try XCTUnwrap(ts.box(for: k, width: 168))
        XCTAssertTrue(ts.isCached(k, width: 168))
        var hits = 0
        for w in stride(from: first.size.width, through: 168, by: 1) where first.serves(w) {
            XCTAssertTrue(ts.isCached(k, width: w), "\(w)")
            hits += 1
        }
        XCTAssertGreaterThan(hits, 0)
        if first.lines.count > 1 {
            var w = CGFloat(169)
            while w < 240, first.serves(w) {
                XCTAssertTrue(ts.isCached(k, width: w), "\(w)")
                w += 1
            }
        }
    }
}
