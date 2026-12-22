import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class HistoryPrependTests: XCTestCase {
    private static let source = """
    state messages = []
    ScrollView(anchor: .bottom) {
        List(spacing: 0) {
            for m, i in messages key m.id {
                if i == 0 || m.day != messages[i - 1].day { Text(m.day).sticky().id("d" + str(m.id)) }
                Text(m.text).id(str(m.id))
            }
        }
    }
    """

    private static func messages(_ count: Int, from first: Int) -> [Value] {
        (0..<count).map { i in
            let id = first + i
            return .record(["id": .int(id), "day": .string("d\(id / 8)"), "text": .string("m\(id)")])
        }
    }

    private func session(_ items: [Value]) throws -> LoomLayoutSession {
        LoomLayoutSession(document: try LoomCompiler.compile(Self.source), state: ["messages": .list(items)], measurer: FixedMeasurer(), visibleRowsOnly: true)
    }

    private func scroll(of session: LoomLayoutSession, size: CGSize) throws -> Element {
        let root = session.layout(in: size)
        var found: Element?
        func walk(_ e: Element) {
            if found == nil, e.kind == .scroll { found = e }
            for c in e.children { walk(c) }
        }
        walk(root)
        return try XCTUnwrap(found)
    }

    private func visibleRows(_ scroll: Element) -> [String: CGRect] {
        var rows: [String: CGRect] = [:]
        func walk(_ e: Element) {
            if e.kind == .text, !e.style.id.isEmpty, let list = e.layoutParent {
                let frame = e.frame.offsetBy(dx: list.frame.minX - scroll.scrollOffset.x, dy: list.frame.minY - scroll.scrollOffset.y)
                if frame.intersects(CGRect(origin: .zero, size: scroll.frame.size)) { rows[e.style.id] = frame }
            }
            for c in e.children { walk(c) }
        }
        walk(scroll)
        return rows
    }

    func testPrependingHistoryKeepsVisibleRowsAndStickyHeadersInPlace() throws {
        let size = CGSize(width: 320, height: 480)
        let session = try session(Self.messages(400, from: 1000))
        let scroll = try scroll(of: session, size: size)
        scroll.scrollOffset.y = 1800
        scroll.sticksToBottom = false
        for _ in 0..<3 { _ = session.layout(in: size) }
        let before = visibleRows(scroll)
        XCTAssertGreaterThan(before.count, 4)
        let rows = try XCTUnwrap(session.runtime.lazyForEaches.first)
        let realized = rows.children.count
        let stickyBefore = rows.stickyRows ?? []
        XCTAssertFalse(stickyBefore.isEmpty)
        let measures = session.engine.measureCount
        let page = Self.messages(100, from: 900)
        XCTAssertTrue(session.runtime.applyListOps("messages", page.enumerated().map { .insert(at: $0.offset, record: $0.element) }))
        _ = session.layout(in: size)
        XCTAssertEqual(visibleRows(scroll).mapValues(\.minY), before.mapValues(\.minY))
        XCTAssertLessThan(session.engine.measureCount - measures, realized)
        var items = Self.messages(400, from: 1000)
        items.insert(contentsOf: page, at: 0)
        let fresh = try self.session(items)
        _ = fresh.layout(in: size)
        let freshRows = try XCTUnwrap(fresh.runtime.lazyForEaches.first)
        XCTAssertEqual(rows.stickyRows, freshRows.stickyRows)
        XCTAssertEqual(rows.rowCount, 500)
        XCTAssertEqual(stickyBefore.map { $0 + 100 }.filter { $0 < 500 }.allSatisfy { (rows.stickyRows ?? []).contains($0) }, true)
    }

    func testScrollingUpThenPrependingKeepsTheAnchorRow() throws {
        let size = CGSize(width: 320, height: 480)
        let session = try session(Self.messages(300, from: 500))
        let scroll = try scroll(of: session, size: size)
        scroll.scrollOffset.y = 900
        scroll.sticksToBottom = false
        for _ in 0..<3 { _ = session.layout(in: size) }
        for _ in 0..<8 {
            scroll.scrollOffset.y -= 70
            _ = session.layout(in: size)
        }
        let before = visibleRows(scroll)
        XCTAssertGreaterThan(before.count, 3)
        let page = Self.messages(100, from: 400)
        XCTAssertTrue(session.runtime.applyListOps("messages", page.enumerated().map { .insert(at: $0.offset, record: $0.element) }))
        _ = session.layout(in: size)
        XCTAssertEqual(visibleRows(scroll).mapValues(\.minY), before.mapValues(\.minY))
    }
}
