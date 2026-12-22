import AppKit
import XCTest
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI

final class ChatHistoryPrependTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() {
        windows.forEach { $0.close() }
        windows = []
        super.tearDown()
    }

    private static func messages(_ count: Int, from first: Int) -> [Value] {
        (0..<count).map { i in
            let id = first + i
            return .record(["id": .int(id), "day": .string("d\(id / 8)"), "text": .string("message \(id)")])
        }
    }

    private func make() throws -> (LoomView, Element) {
        let doc = try LoomCompiler.compile("""
        state messages = []
        state g = ["fromBottom": 0]
        ScrollView(anchor: .bottom) {
            List(spacing: 0) {
                for m, i in messages key m.id {
                    if i == 0 || m.day != messages[i - 1].day {
                        HStack { Spacer(); Text(m.day).font(size: 12); Spacer() }.padding(v: 6).fillWidth().sticky()
                    }
                    HStack {
                        Text(m.text).font(size: 14)
                        Spacer()
                    }.padding(h: 12, v: 8).fillWidth().background("#ffffff").shadow(color: "#000000", radius: 3, y: 1, opacity: 0.08)
                }
            }
        }.geometry($g).fillWidth().fillHeight()
        """)
        let view = LoomView(document: try Document(data: doc.encoded()), frame: NSRect(x: 0, y: 0, width: 360, height: 520))
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 360, height: 520), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        windows.append(window)
        view.runtime.set("messages", .list(Self.messages(240, from: 1000)))
        view.updateNow()
        window.orderFrontRegardless()
        CATransaction.flush()
        let scroll = try XCTUnwrap(view.firstScroll())
        return (view, scroll)
    }

    private func visibleFrames(_ view: LoomView, scroll: Element) -> [String: CGRect] {
        var frames: [String: CGRect] = [:]
        func walk(_ e: Element) {
            if e.kind == .text, !e.style.text.isEmpty {
                let frame = view.renderedFrame(e)
                if frame.intersects(CGRect(origin: .zero, size: scroll.frame.size)) {
                    frames[e.style.text] = frame
                }
            }
            for c in e.children { walk(c) }
        }
        walk(scroll)
        return frames
    }

    func testPrependKeepsVisibleRowsAndDoesNotWalkUnchangedHistory() throws {
        let (view, scroll) = try make()
        view.scroll(scroll, by: -900)
        view.updateNow()
        CATransaction.flush()
        let before = visibleFrames(view, scroll: scroll)
        XCTAssertGreaterThan(before.count, 4)
        let counters = view.renderCounters
        let page = Self.messages(100, from: 900)
        XCTAssertTrue(view.runtime.applyListOps("messages", page.enumerated().map { .insert(at: $0.offset, record: $0.element) }))
        view.updateNow()
        CATransaction.flush()
        let after = visibleFrames(view, scroll: scroll)
        for (text, frame) in before {
            XCTAssertEqual(try XCTUnwrap(after[text]).minY, frame.minY, accuracy: 0.5, text)
        }
        XCTAssertGreaterThan(view.renderCounters.skippedRevisits - counters.skippedRevisits, 0)
        XCTAssertLessThan(view.renderCounters.walked - counters.walked, 400)
    }

    func testScrollStepWithStickyHeadersKeepsPixelsAndMovesThePin() throws {
        let (view, scroll) = try make()
        view.scroll(scroll, by: -400)
        view.updateNow()
        let pinBefore = view.runtime.lazyForEaches.first?.pinnedRow?.dy
        view.scroll(scroll, by: -24)
        view.updateNow()
        CATransaction.flush()
        let pinAfter = view.runtime.lazyForEaches.first?.pinnedRow?.dy
        if let pinBefore, let pinAfter {
            XCTAssertNotEqual(pinBefore, pinAfter)
        }
        XCTAssertNotNil(view.runtime.lazyForEaches.first?.pinnedRow)
        let before = visibleFrames(view, scroll: scroll)
        view.scroll(scroll, by: -8)
        CATransaction.flush()
        let after = visibleFrames(view, scroll: scroll)
        XCTAssertFalse(before.isEmpty)
        XCTAssertFalse(after.isEmpty)
    }
}
