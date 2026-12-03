import XCTest
@testable import KikimimiCore

/// すべて置き換える (ReplaceAll) の見通し
final class ReplaceAllTests: XCTestCase {
    private func segments(_ texts: [String]) -> [TranscriptSegment] {
        texts.enumerated().map { TranscriptSegment(start: Double($0.offset) * 2, end: Double($0.offset) * 2 + 2, text: $0.element) }
    }

    func testCountsMatchesAndLinesInOrder() {
        let s = segments(["The chart and the CHART.", "No match here.", "chart", "A Chart again, chart."])
        let plan = ReplaceAll.plan(segments: s, find: "chart", replacement: "graph", matchCase: false)
        XCTAssertEqual(plan.lines.map(\.segmentID), [s[0].id, s[2].id, s[3].id])
        XCTAssertEqual(plan.lines.map(\.matches), [2, 1, 2])
        XCTAssertEqual(plan.matchCount, 5)
        XCTAssertEqual(plan.lineCount, 3)
        XCTAssertEqual(plan.lines.map(\.after), ["The graph and the graph.", "graph", "A graph again, graph."])
        XCTAssertEqual(plan.lines[0].before, "The chart and the CHART.")
        XCTAssertEqual(plan.lines[1].start, 4)
        XCTAssertTrue(plan.skipped.isEmpty)
        XCTAssertEqual(plan.texts[s[2].id], "graph")
    }

    func testMatchCase() {
        let s = segments(["The chart and the CHART and the Chart."])
        let plan = ReplaceAll.plan(segments: s, find: "Chart", replacement: "Graph", matchCase: true)
        XCTAssertEqual(plan.matchCount, 1)
        XCTAssertEqual(plan.lines.first?.after, "The chart and the CHART and the Graph.")
    }

    func testEmptyOrBlankFindGivesAnEmptyPlan() {
        let s = segments(["a b c", "   "])
        for find in ["", " ", "\n", "\t  ", "\u{3000}"] {
            let plan = ReplaceAll.plan(segments: s, find: find, replacement: "x", matchCase: false)
            XCTAssertTrue(plan.isEmpty, find.debugDescription)
            XCTAssertEqual(plan.matchCount, 0)
            XCTAssertTrue(ReplaceAll.matchRanges(in: "a b c", find: find, matchCase: false).isEmpty)
        }
    }

    /// 置き換える語が探す語を含んでいても、置き換えた後を探し直さない (繰り返さない)
    func testReplacementContainingTheWordDoesNotLoop() {
        let s = segments(["aa a"])
        let plan = ReplaceAll.plan(segments: s, find: "a", replacement: "aa", matchCase: false)
        XCTAssertEqual(plan.matchCount, 3)
        XCTAssertEqual(plan.lines.first?.after, "aaaa aa")
    }

    /// 当たりは左から順に、重ならない
    func testMatchesDoNotOverlap() {
        let ranges = ReplaceAll.matchRanges(in: "aaaa", find: "aa", matchCase: true)
        XCTAssertEqual(ranges.count, 2)
        let plan = ReplaceAll.plan(segments: segments(["aaa"]), find: "aa", replacement: "b", matchCase: true)
        XCTAssertEqual(plan.lines.first?.after, "ba")
        XCTAssertEqual(plan.matchCount, 1)
    }

    /// 字は、そのままの字で探す (正規表現の記号も、ただの字)
    func testFindIsLiteral() {
        let s = segments(["price is $5.00 (approx.)", "pricexis"])
        let plan = ReplaceAll.plan(segments: s, find: "$5.00 (approx.)", replacement: "five dollars", matchCase: false)
        XCTAssertEqual(plan.lines.map(\.after), ["price is five dollars"])
        XCTAssertTrue(ReplaceAll.plan(segments: s, find: "e.i", replacement: "x", matchCase: false).isEmpty)
        XCTAssertTrue(ReplaceAll.plan(segments: s, find: ".*", replacement: "x", matchCase: false).isEmpty)
    }

    /// 空になる行・上限を超える行は、置き換えずに理由つきで残す。整えた後が同じ行は、変わる行に入れない
    func testSkippedLinesAndUnchangedLines() {
        let long = String(repeating: "y", count: SegmentTextLimit.maxLength - 10) + " word"
        let s = segments(["word", "word  word", long, "  word ", "a word b"])
        let empty = ReplaceAll.plan(segments: s, find: "word", replacement: "", matchCase: false)
        XCTAssertEqual(empty.skipped.map(\.segmentID), [s[0].id, s[1].id, s[3].id])
        XCTAssertTrue(empty.skipped.allSatisfy { $0.reason == .empty })
        XCTAssertEqual(empty.lines.map(\.after), [String(repeating: "y", count: SegmentTextLimit.maxLength - 10), "a b"])
        let tooLong = ReplaceAll.plan(segments: s, find: "word", replacement: String(repeating: "z", count: 20), matchCase: false)
        XCTAssertEqual(tooLong.skipped, [ReplaceAll.Skipped(segmentID: s[2].id, reason: .tooLong)])
        XCTAssertTrue(tooLong.lines.allSatisfy { $0.after.count <= SegmentTextLimit.maxLength })
        // 空白だけの違い (整えると同じ) は変わらない
        let same = ReplaceAll.plan(segments: segments(["a  b"]), find: "  ", replacement: " ", matchCase: false)
        XCTAssertTrue(same.isEmpty)
        XCTAssertTrue(same.skipped.isEmpty)
    }

    /// 当たりの多い長い行を長い語に置き換えても、何千万字の文を作らずに、すぐ「長すぎる」で残す
    func testHugeResultIsSkippedQuickly() {
        let s = segments([String(repeating: "y", count: 9_000)])
        let started = Date()
        let plan = ReplaceAll.plan(segments: s, find: "y", replacement: String(repeating: "x", count: 5_000), matchCase: false)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0)
        XCTAssertEqual(plan.skipped, [ReplaceAll.Skipped(segmentID: s[0].id, reason: .tooLong)])
        // 上限ちょうどまでなら置き換える (9,000 字 + 空白 + 999 字 = 10,000 字)
        let fits = ReplaceAll.plan(segments: segments([String(repeating: "y", count: 9_000) + " z"]), find: "z",
                                   replacement: String(repeating: "w", count: 999), matchCase: false)
        XCTAssertEqual(fits.lines.first?.after.count, SegmentTextLimit.maxLength)
    }

    /// 結合文字の一部だけには当てない。絵文字・日本語も、そのまま置き換える
    func testCombiningCharactersAndEmoji() {
        let decomposed = "cafe\u{301} cafe"
        let ranges = ReplaceAll.matchRanges(in: decomposed, find: "cafe", matchCase: true)
        // 「e + 結合のアクセント」の e だけには当てない (2 つ目の cafe だけ)
        for r in ranges {
            XCTAssertNotNil(String.Index(r.lowerBound, within: decomposed))
            XCTAssertNotNil(String.Index(r.upperBound, within: decomposed))
        }
        let plan = ReplaceAll.plan(segments: segments([decomposed, "😀 と 漢字かな 😀"]), find: "😀", replacement: "🎉",
                                   matchCase: false)
        XCTAssertEqual(plan.lines.map(\.after), ["🎉 と 漢字かな 🎉"])
        let japanese = ReplaceAll.plan(segments: segments(["ロブロクスで遊ぶ。ロブロクス!"]), find: "ロブロクス",
                                       replacement: "Roblox", matchCase: false)
        XCTAssertEqual(japanese.lines.first?.after, "Robloxで遊ぶ。Roblox!")
        XCTAssertEqual(japanese.matchCount, 2)
    }

    /// 同じ id の区間が在っても、初めの物だけを見る
    func testDuplicateIDsCountOnce() {
        let a = TranscriptSegment(start: 0, end: 1, text: "word")
        var b = TranscriptSegment(start: 1, end: 2, text: "word word")
        b.id = a.id
        let plan = ReplaceAll.plan(segments: [a, b], find: "word", replacement: "x", matchCase: false)
        XCTAssertEqual(plan.lineCount, 1)
        XCTAssertEqual(plan.texts.count, 1)
    }

    /// 見通しの通りに、行を直す道 (`Transcript.setLineText`) で置き換えると、思った文になり、訳は消える
    func testPlanAppliedThroughSetLineText() {
        var t = Transcript(sourceName: "x", segments: [
            TranscriptSegment(start: 0, end: 1, text: "chart one", translation: "訳 1"),
            TranscriptSegment(start: 1, end: 2, text: "nothing", translation: "訳 2")
        ])
        let plan = ReplaceAll.plan(segments: t.segments, find: "chart", replacement: "graph", matchCase: false)
        for (id, text) in plan.texts { t.setLineText(text, forSegment: id) }
        XCTAssertEqual(t.segments.map(\.text), ["graph one", "nothing"])
        XCTAssertEqual(t.segments.map(\.translation), [nil, "訳 2"])
        XCTAssertEqual(t.lineEdit(forSegment: t.segments[0].id)?.heard, "chart one")
    }
}
