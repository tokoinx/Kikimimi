import XCTest
@testable import KikimimiCore

/// ライブラリ全部の結果から探す (`LibrarySearch.search`)
final class LibrarySearchTests: XCTestCase {
    private func source(_ name: String, _ lines: [(String, String?)]) -> LibrarySearch.Source {
        let segments = lines.enumerated().map { i, line in
            TranscriptSegment(start: Double(i) * 2, end: Double(i) * 2 + 2, text: line.0, translation: line.1)
        }
        return LibrarySearch.Source(id: UUID(), name: name, segments: segments)
    }

    func testEmptyQueryFindsNothing() {
        let a = source("a.wav", [("hello", nil)])
        XCTAssertTrue(LibrarySearch.search([a], query: "").isEmpty)
        XCTAssertTrue(LibrarySearch.search([a], query: "  \n ").isEmpty)
    }

    func testTextAndTranslationAreSearched() {
        let a = source("a.wav", [("The budget is ready.", "予算の準備ができました。"),
                                 ("Nothing here.", "ここには無い。"),
                                 ("Budget again.", "また予算。")])
        let b = source("b.wav", [("No match.", nil)])
        let results = LibrarySearch.search([a, b], query: "予算")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].id, a.id)
        XCTAssertEqual(results[0].total, 2)
        XCTAssertEqual(results[0].hits.map(\.field), [.translation, .translation])
        XCTAssertEqual(results[0].hits.map(\.segmentID), [a.segments[0].id, a.segments[2].id])
        XCTAssertEqual(results[0].hits[1].start, 4)
        // 文と訳の両方に当たる区間は、文の当たり 1 つ
        let both = source("c.wav", [("budget 予算", "予算 budget")])
        let found = LibrarySearch.search([both], query: "budget")
        XCTAssertEqual(found.first?.total, 1)
        XCTAssertEqual(found.first?.hits.first?.field, .text)
    }

    func testNameOnlyResultsAreListed() {
        let a = source("Meeting notes.wav", [("hello", nil)])
        let results = LibrarySearch.search([a], query: "meeting")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].total, 0)
        XCTAssertTrue(results[0].hits.isEmpty)
    }

    func testCaseWidthAndDiacriticsAreIgnored() {
        let a = source("a.wav", [("ＡＢＣ　ｄｅｆ", nil), ("Café au lait", nil), ("abc", nil), ("ｶﾀｶﾅ", nil)])
        XCTAssertEqual(LibrarySearch.search([a], query: "abc").first?.total, 2)
        XCTAssertEqual(LibrarySearch.search([a], query: "DEF").first?.total, 1)
        XCTAssertEqual(LibrarySearch.search([a], query: "cafe").first?.total, 1)
        XCTAssertEqual(LibrarySearch.search([a], query: "カタカナ").first?.total, 1)
    }

    func testLimitsKeepOnlyTheCount() {
        let many = (0..<30).map { ("word \($0)", String?.none) }
        let sources = (0..<20).map { source("r\($0).wav", many) }
        let results = LibrarySearch.search(sources, query: "word")
        XCTAssertEqual(results.count, 20)
        XCTAssertEqual(results.map(\.total), Array(repeating: 30, count: 20))
        XCTAssertEqual(results[0].hits.count, LibrarySearch.perResultLimit)
        XCTAssertEqual(results[0].hidden, 10)
        XCTAssertEqual(results.map(\.hits.count).reduce(0, +), LibrarySearch.totalLimit)
        // 全体の上限 300 = 20 件 × 15 結果。16 結果目からは、見せる当たりが無く、数だけ
        XCTAssertEqual(results[15].hits.count, 0)
        XCTAssertEqual(results[15].hidden, 30)
        // 並びは、渡した順
        XCTAssertEqual(results.map(\.id), sources.map(\.id))
    }

    func testSnippetCutsAroundTheMatch() {
        let long = String(repeating: "a", count: 50) + "TARGET" + String(repeating: "b", count: 50)
        let a = source("a.wav", [(long, nil), ("short TARGET\nline", nil)])
        let hits = LibrarySearch.search([a], query: "target").first?.hits ?? []
        XCTAssertEqual(hits.count, 2)
        let first = hits[0]
        XCTAssertEqual(first.snippet, "…" + String(repeating: "a", count: 30) + "TARGET" + String(repeating: "b", count: 30) + "…")
        XCTAssertEqual(first.matchOffset, 31)
        XCTAssertEqual(first.matchLength, 6)
        // 短い文は切らない。改行は空白にする
        XCTAssertEqual(hits[1].snippet, "short TARGET line")
        XCTAssertEqual(hits[1].matchOffset, 6)
        let marked = Array(hits[1].snippet)[hits[1].matchOffset..<(hits[1].matchOffset + hits[1].matchLength)]
        XCTAssertEqual(String(marked), "TARGET")
    }

    func testStopsWhenAsked() {
        let a = source("a.wav", [("x", nil)])
        XCTAssertTrue(LibrarySearch.search([a, a], query: "x", shouldStop: { true }).isEmpty)
    }
}
