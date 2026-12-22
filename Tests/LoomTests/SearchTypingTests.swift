import Foundation
import XCTest
@testable import LoomCompiler
@testable import LoomCore

final class SearchTypingTests: XCTestCase {
    static let source = """
    state query = ""
    state chats = []
    state messages = []
    func matches(text, q) = q == "" || contains(lower(text), q)
    func at(text, q) = q == "" ? -1 : indexOf(lower(text), q)
    func marked(text, q) = at(text, q) < 0 ? [["text": text]] : [
        ["text": substring(text, 0, at(text, q))],
        ["text": substring(text, at(text, q), at(text, q) + count(q)), "color": "accent"],
        ["text": substring(text, at(text, q) + count(q))]
    ]
    state foundChats = []
    state foundMessages = []
    state marks = []
    on run() {
        let q = lower(trim(query))
        foundChats = filter(chats, c => matches(c.title, q) || matches(c.text, q))
        foundMessages = filter(messages, m => matches(m.text, q))
        marks = map(foundMessages, m => marked(m.text, q))
    }
    Text("x")
    """

    func runtime(_ chats: [Value], _ messages: [Value], query: String = "") throws -> LoomRuntime {
        let doc = try LoomCompiler.compile(Self.source)
        let runtime = LoomRuntime(document: doc, initialState: [
            "chats": .list(chats),
            "messages": .list(messages),
            "query": .string(query),
        ], trust: .app)
        XCTAssertTrue(runtime.handle("run"))
        return runtime
    }

    func chat(_ id: Int, _ title: String, _ text: String) -> Value {
        .record(["id": .int(id), "title": .string(title), "text": .string(text)])
    }

    func message(_ id: Int, _ text: String) -> Value {
        .record(["id": .int(id), "text": .string(text)])
    }

    func ids(_ runtime: LoomRuntime, _ name: String) -> [Int] {
        (runtime.value(of: name)?.asList ?? []).compactMap { item in
            guard case let .record(record) = item else { return nil }
            return record["id"]?.asInt
        }
    }

    func apply(_ runtime: LoomRuntime, _ query: String) {
        runtime.set("query", .string(query))
        XCTAssertTrue(runtime.handle("run"))
    }

    func lowered(_ text: String) -> String {
        VM.call(.lower, [.string(text)], nil).text
    }

    func expectedIndex(_ text: String, _ query: String) -> Int {
        let q = lowered(query)
        if q.isEmpty { return -1 }
        return VM.characterIndex(of: q, in: lowered(text), from: 0)
    }

    func expectedMarks(_ text: String, _ query: String) -> Value {
        let q = lowered(query.trimmingCharacters(in: .whitespacesAndNewlines))
        let at = q.isEmpty ? -1 : VM.characterIndex(of: q, in: lowered(text), from: 0)
        if at < 0 { return .list([.record(["text": .string(text)])]) }
        let start = VM.call(.substring, [.string(text), .int(0), .int(at)], nil)
        let mid = VM.call(.substring, [.string(text), .int(at), .int(at + q.count)], nil)
        let end = VM.call(.substring, [.string(text), .int(at + q.count)], nil)
        return .list([
            .record(["text": start]),
            .record(["text": mid, "color": .string("accent")]),
            .record(["text": end]),
        ])
    }

    func testEmptyQueryKeepsEveryRecord() throws {
        let runtime = try runtime(
            [chat(1, "Alpha", "station coffee"), chat(2, "Beta", "hello")],
            [message(1, "meet later"), message(2, "noop")]
        )
        XCTAssertEqual(ids(runtime, "foundChats"), [1, 2])
        XCTAssertEqual(ids(runtime, "foundMessages"), [1, 2])
        XCTAssertEqual(runtime.value(of: "marks"), .list([
            .list([.record(["text": .string("meet later")])]),
            .list([.record(["text": .string("noop")])]),
        ]))
    }

    func testASCIIIncrementalTypingAndBackspace() throws {
        let runtime = try runtime(
            [chat(1, "Station Hall", "near the bridge"), chat(2, "Cafe", "weekly sync")],
            [message(1, "the meeting moved"), message(2, "station coffee"), message(3, "plain text")]
        )
        apply(runtime, "s")
        XCTAssertEqual(ids(runtime, "foundChats"), [1, 2])
        XCTAssertEqual(ids(runtime, "foundMessages"), [2])
        apply(runtime, "st")
        XCTAssertEqual(ids(runtime, "foundChats"), [1])
        XCTAssertEqual(ids(runtime, "foundMessages"), [2])
        apply(runtime, "sta")
        XCTAssertEqual(ids(runtime, "foundMessages"), [2])
        apply(runtime, "station")
        XCTAssertEqual(ids(runtime, "foundChats"), [1])
        XCTAssertEqual(ids(runtime, "foundMessages"), [2])
        apply(runtime, "st")
        XCTAssertEqual(ids(runtime, "foundChats"), [1])
        XCTAssertEqual(ids(runtime, "foundMessages"), [2])
        apply(runtime, "")
        XCTAssertEqual(ids(runtime, "foundChats"), [1, 2])
        XCTAssertEqual(ids(runtime, "foundMessages"), [1, 2, 3])
        apply(runtime, "MEET")
        XCTAssertEqual(ids(runtime, "foundMessages"), [1])
    }

    func testCyrillicArabicAndCombiningPreserveFilterAndHighlights() throws {
        let records = [
            message(1, "ПРИВЕТ мир"),
            message(2, "привет завтра"),
            message(3, "عندما نلتقي"),
            message(4, "cafe\u{301} station"),
            message(5, "café Station"),
            message(6, "İstanbul"),
            message(7, "plain"),
        ]
        let runtime = try runtime([chat(1, "Olga", "нет совпадения")], records)
        apply(runtime, "при")
        XCTAssertEqual(ids(runtime, "foundMessages"), [1, 2])
        XCTAssertEqual(runtime.value(of: "marks")?.asList?[0], expectedMarks("ПРИВЕТ мир", "при"))
        XCTAssertEqual(runtime.value(of: "marks")?.asList?[1], expectedMarks("привет завтра", "при"))
        apply(runtime, "نلتقي")
        XCTAssertEqual(ids(runtime, "foundMessages"), [3])
        XCTAssertEqual(runtime.value(of: "marks")?.asList?[0], expectedMarks("عندما نلتقي", "نلتقي"))
        apply(runtime, "cafe")
        let cafeHits = records.compactMap { item -> Int? in
            guard case let .record(record) = item, let text = record["text"]?.text, let id = record["id"]?.asInt else { return nil }
            return lowered(text).contains(lowered("cafe")) ? id : nil
        }
        XCTAssertEqual(ids(runtime, "foundMessages"), cafeHits)
        apply(runtime, "station")
        XCTAssertEqual(ids(runtime, "foundMessages"), [4, 5])
        XCTAssertEqual(runtime.value(of: "marks")?.asList?[0], expectedMarks("cafe\u{301} station", "station"))
        XCTAssertEqual(runtime.value(of: "marks")?.asList?[1], expectedMarks("café Station", "station"))
        apply(runtime, "i")
        let istanbul = ids(runtime, "foundMessages")
        XCTAssertEqual(istanbul.contains(6), lowered("İstanbul").contains(lowered("i")))
        if istanbul.contains(6) {
            let marks = runtime.value(of: "marks")?.asList ?? []
            let index = istanbul.firstIndex(of: 6)!
            XCTAssertEqual(marks[index], expectedMarks("İstanbul", "i"))
        }
    }

    func testHighlightSpanIndicesMatchLowercasedSearch() throws {
        let samples: [(String, String)] = [
            ("Hello Station", "sta"),
            ("ПРИВЕТ мир", "ПРИ"),
            ("  مرحبا بالعالم", "بالعالم"),
            ("e\u{301}clair", "clair"),
            ("A\u{301}\u{316} xyz", "xyz"),
            ("Kelvin \u{212A}", "k"),
            ("station station", "station"),
        ]
        for (text, query) in samples {
            let runtime = try runtime([], [message(1, text)])
            apply(runtime, query)
            XCTAssertEqual(runtime.value(of: "marks")?.asList?.first, expectedMarks(text, query), "\(text) / \(query)")
            XCTAssertEqual(expectedIndex(text, query), VM.characterIndex(of: lowered(query), in: lowered(text), from: 0))
        }
    }

    func testLowerCacheKeepsByteDistinctSpellings() {
        let composed = LoomText.lower(.string("Café"))
        let decomposed = LoomText.lower(.string("Cafe\u{301}"))
        XCTAssertEqual(Array(composed.text.utf8), Array("café".utf8))
        XCTAssertEqual(Array(decomposed.text.utf8), Array("cafe\u{301}".utf8))
        XCTAssertEqual(Array(LoomText.lower(.string("Café")).text.utf8), Array("café".utf8))
        XCTAssertEqual(Array(LoomText.lower(.string("Cafe\u{301}")).text.utf8), Array("cafe\u{301}".utf8))
        XCTAssertEqual(Array(LoomText.lower(.string("İ")).text.utf8), [0x69, 0xCC, 0x87])
        XCTAssertEqual(Array(LoomText.lower(.string("\u{212A}")).text.utf8), [0x6B])
        XCTAssertEqual(Array(LoomText.lower(.string("ПРИВЕТ")).text.utf8), Array("привет".utf8))
        XCTAssertEqual(Array(LoomText.lower(.string("CHLOÉ")).text.utf8), Array("chloé".utf8))
    }

    func testIndexCacheRepeatsTheSameHighlightSearch() {
        let text = "the meeting near station"
        let query = "station"
        let first = VM.characterIndex(of: query, in: text, from: 0)
        let second = VM.characterIndex(of: query, in: text, from: 0)
        XCTAssertEqual(first, 17)
        XCTAssertEqual(second, first)
        XCTAssertEqual(VM.characterIndex(of: "meet", in: text, from: 0), 4)
        XCTAssertEqual(VM.characterIndex(of: query, in: "cafe\u{301} station", from: 0), 5)
    }

    func testBindFilterAndHighlightsFollowTheSearchDocument() throws {
        let doc = try LoomCompiler.compile("""
        state query = ""
        state chats = []
        state messages = []
        func matches(text, q) = q == "" || contains(lower(text), q)
        func at(text, q) = q == "" ? -1 : indexOf(lower(text), q)
        func marked(text, q) = at(text, q) < 0 ? [["text": text]] : [
            ["text": substring(text, 0, at(text, q))],
            ["text": substring(text, at(text, q), at(text, q) + count(q)), "color": "accent", "background": "accent@0.15", "backgroundPadding": 0],
            ["text": substring(text, at(text, q) + count(q))]
        ]
        VStack {
            let q = lower(trim(query))
            let foundChats = filter(chats, c => matches(c.title, q) || matches(c.text, q))
            let foundMessages = filter(messages, m => matches(m.text, q))
            Text("\\(count(foundChats) + count(foundMessages))")
            for c in foundChats key c.id {
                Text(spans: marked(c.title, q))
                Text(spans: marked(c.text, q))
            }
            for m in foundMessages key m.id {
                Text(spans: marked(m.text, q))
            }
        }
        """)
        let runtime = LoomRuntime(document: doc, initialState: [
            "chats": .list([chat(1, "Station Hall", "near the bridge"), chat(2, "Cafe", "weekly sync")]),
            "messages": .list([message(1, "the meeting moved"), message(2, "ПРИВЕТ station"), message(3, "عندما نلتقي")]),
            "query": .string(""),
        ], trust: .app)
        _ = runtime.flush()
        runtime.set("query", .string("s"))
        _ = runtime.flush()
        runtime.set("query", .string("st"))
        _ = runtime.flush()
        runtime.set("query", .string("station"))
        _ = runtime.flush()
        runtime.set("query", .string("st"))
        _ = runtime.flush()
        runtime.set("query", .string(""))
        _ = runtime.flush()
        runtime.set("query", .string("при"))
        _ = runtime.flush()
        runtime.set("query", .string("نلتقي"))
        _ = runtime.flush()
        XCTAssertEqual(runtime.value(of: "query"), .string("نلتقي"))
        var texts: [String] = []
        runtime.root.forEachDescendant { if $0.kind == .text { texts.append($0.style.text) } }
        XCTAssertTrue(texts.contains { $0.contains("نلتقي") })
        XCTAssertFalse(texts.contains { $0.contains("weekly sync") })
    }

    func testLatin1LoweringUsesTheScriptPath() {
        XCTAssertEqual(LoomText.lowerScripts("Chloé Dubois"), "chloé dubois")
        XCTAssertEqual(LoomText.lowerScripts("Zoë"), "zoë")
        XCTAssertEqual(Array(LoomText.lower(.string("ÀÉÎ")).text.utf8), Array("àéî".utf8))
        XCTAssertNil(LoomText.lowerScripts("İstanbul"))
    }

    func custom(_ source: String, items: [Value], query: String = "") throws -> LoomRuntime {
        let doc = try LoomCompiler.compile(source)
        let runtime = LoomRuntime(document: doc, initialState: [
            "items": .list(items),
            "query": .string(query),
        ], trust: .app)
        XCTAssertTrue(runtime.handle("run"))
        return runtime
    }

    func item(_ id: Int, t: String = "", title: String = "", text: String = "", author: String = "", unread: Bool = false) -> Value {
        .record([
            "id": .int(id),
            "t": .string(t),
            "title": .string(title),
            "text": .string(text),
            "author": .string(author),
            "unread": .bool(unread),
        ])
    }

    func testNegatedMatchWithEmptyQueryReturnsNoItems() throws {
        let runtime = try custom("""
        state query = ""
        state items = []
        state found = []
        func matches(text, q) = q == "" || contains(lower(text), q)
        on run() {
            let q = lower(trim(query))
            found = filter(items, x => !matches(x.t, q))
        }
        Text("x")
        """, items: [item(1, t: "alpha"), item(2, t: "beta")])
        XCTAssertEqual(ids(runtime, "found"), [])
        apply(runtime, "al")
        XCTAssertEqual(ids(runtime, "found"), [2])
        apply(runtime, "")
        XCTAssertEqual(ids(runtime, "found"), [])
    }

    func testMatchAndUnreadKeepsUnreadConstraint() throws {
        let runtime = try custom("""
        state query = ""
        state items = []
        state found = []
        func matches(text, q) = q == "" || contains(lower(text), q)
        on run() {
            let q = lower(trim(query))
            found = filter(items, c => matches(c.title, q) && c.unread)
        }
        Text("x")
        """, items: [
            item(1, title: "Alpha", unread: true),
            item(2, title: "Alpine", unread: false),
            item(3, title: "Beta", unread: true),
        ])
        XCTAssertEqual(ids(runtime, "found"), [1, 3])
        apply(runtime, "al")
        XCTAssertEqual(ids(runtime, "found"), [1])
        apply(runtime, "alp")
        XCTAssertEqual(ids(runtime, "found"), [1])
        apply(runtime, "")
        XCTAssertEqual(ids(runtime, "found"), [1, 3])
    }

    func testMatchOrUnreadKeepsUnreadItems() throws {
        let runtime = try custom("""
        state query = ""
        state items = []
        state found = []
        func matches(text, q) = q == "" || contains(lower(text), q)
        on run() {
            let q = lower(trim(query))
            found = filter(items, c => matches(c.title, q) || c.unread)
        }
        Text("x")
        """, items: [
            item(1, title: "Alpha", unread: false),
            item(2, title: "Beta", unread: true),
            item(3, title: "Gamma", unread: false),
        ])
        apply(runtime, "zz")
        XCTAssertEqual(ids(runtime, "found"), [2])
        apply(runtime, "")
        XCTAssertEqual(ids(runtime, "found"), [1, 2, 3])
    }

    func testTwoFiltersOverDifferentFieldsKeepSeparateMemos() throws {
        let runtime = try custom("""
        state query = ""
        state items = []
        state byText = []
        state byAuthor = []
        func matches(text, q) = q == "" || contains(lower(text), q)
        on run() {
            let q = lower(trim(query))
            byText = filter(items, c => matches(c.text, q))
            byAuthor = filter(items, c => matches(c.author, q))
        }
        Text("x")
        """, items: [
            item(1, text: "alpha", author: "bob"),
            item(2, text: "zzz", author: "alpha"),
            item(3, text: "alpine", author: "cara"),
            item(4, text: "plain", author: "alpine"),
        ])
        apply(runtime, "al")
        XCTAssertEqual(ids(runtime, "byText"), [1, 3])
        XCTAssertEqual(ids(runtime, "byAuthor"), [2, 4])
        apply(runtime, "alp")
        XCTAssertEqual(ids(runtime, "byText"), [1, 3])
        XCTAssertEqual(ids(runtime, "byAuthor"), [2, 4])
        apply(runtime, "alph")
        XCTAssertEqual(ids(runtime, "byText"), [1])
        XCTAssertEqual(ids(runtime, "byAuthor"), [2])
    }

    func testItemUsedAsQueryFallsBackToNormalEvaluation() throws {
        let runtime = try custom("""
        state query = ""
        state items = []
        state found = []
        func matches(text, q) = q == "" || contains(lower(text), q)
        on run() {
            found = filter(items, x => matches(x.t, x))
        }
        Text("x")
        """, items: [item(1, t: "alpha"), item(2, t: "beta")])
        XCTAssertEqual(ids(runtime, "found"), [])
        apply(runtime, "al")
        XCTAssertEqual(ids(runtime, "found"), [])
    }

    func testTwoRuntimesInParallelKeepIndependentMemos() throws {
        let chatsA = [chat(1, "Station Hall", "near the bridge"), chat(2, "Cafe", "weekly sync")]
        let chatsB = [chat(1, "Alpine Desk", "notes"), chat(2, "Harbor", "weekly sync")]
        let messagesA = [message(1, "the meeting moved"), message(2, "station coffee"), message(3, "plain text")]
        let messagesB = [message(1, "alpine tea"), message(2, "harbor lights"), message(3, "plain text")]
        let runtimeA = try runtime(chatsA, messagesA)
        let runtimeB = try runtime(chatsB, messagesB)
        let group = DispatchGroup()
        let queueA = DispatchQueue(label: "search-runtime-a")
        let queueB = DispatchQueue(label: "search-runtime-b")
        group.enter()
        queueA.async {
            for _ in 0..<8 {
                for query in ["s", "st", "sta", "station", "st", ""] {
                    runtimeA.set("query", .string(query))
                    XCTAssertTrue(runtimeA.handle("run"))
                }
            }
            group.leave()
        }
        group.enter()
        queueB.async {
            for _ in 0..<8 {
                for query in ["a", "al", "alp", "alph", "al", ""] {
                    runtimeB.set("query", .string(query))
                    XCTAssertTrue(runtimeB.handle("run"))
                }
            }
            group.leave()
        }
        XCTAssertEqual(group.wait(timeout: .now() + 10), .success)
        apply(runtimeA, "station")
        apply(runtimeB, "alp")
        XCTAssertEqual(ids(runtimeA, "foundChats"), [1])
        XCTAssertEqual(ids(runtimeA, "foundMessages"), [2])
        XCTAssertEqual(ids(runtimeB, "foundChats"), [1])
        XCTAssertEqual(ids(runtimeB, "foundMessages"), [1])
        apply(runtimeA, "")
        apply(runtimeB, "")
        XCTAssertEqual(ids(runtimeA, "foundChats"), [1, 2])
        XCTAssertEqual(ids(runtimeA, "foundMessages"), [1, 2, 3])
        XCTAssertEqual(ids(runtimeB, "foundChats"), [1, 2])
        XCTAssertEqual(ids(runtimeB, "foundMessages"), [1, 2, 3])
    }
}
