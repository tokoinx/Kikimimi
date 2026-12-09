import XCTest
@testable import KikimimiCore

/// 話し声が在るのに文字にならなかった所を数える (UntranscribedSpeech) の試験。
/// 表は、見本の Python (untranscribed_ref.py の SELF_TEST) と同じ入力・同じ答え (所は小数 3 桁まで)
final class UntranscribedSpeechTests: XCTestCase {
    typealias U = UntranscribedSpeech

    private struct Case {
        var name: String
        var speech: [(Double, Double)]
        var rows: [(Double, Double)]
        var holes: [(Double, Double, Double)]
        var notify: Bool
        var rules: U.Rules = .standard
    }

    private static func spans(_ list: [(Double, Double)]) -> [U.Span] {
        list.map { U.Span(start: $0.0, end: $0.1) }
    }

    private static func rounded(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }

    private static func run(_ c: Case) -> U.Assessment {
        U.assess(speech: spans(c.speech), rows: spans(c.rows), rules: c.rules)
    }

    private static func check(_ c: Case, file: StaticString = #filePath, line: UInt = #line) {
        let got = run(c)
        let gotHoles = got.holes.map { [rounded($0.start), rounded($0.end), rounded($0.speech)] }
        let want = c.holes.map { [rounded($0.0), rounded($0.1), rounded($0.2)] }
        XCTAssertEqual(gotHoles, want, c.name, file: file, line: line)
        XCTAssertEqual(got.shouldNotify, c.notify, c.name, file: file, line: line)
    }

    private static var regular: [(Double, Double)] {
        (0..<200).map { (i: Int) -> (Double, Double) in
            let base: Double = 10 * Double(i)
            return (100 + base, 109 + base)
        }
    }

    private static let nan = Double.nan
    private static let inf = Double.infinity

    private static var table: [Case] {
        [
            Case(name: "no speech", speech: [], rows: [(0, 5)], holes: [], notify: false),
            Case(name: "all covered", speech: [(1, 4), (6, 9)], rows: [(1.2, 3.9), (6.1, 8.8)], holes: [], notify: false),
            Case(name: "pad hides small edges", speech: [(10, 20)], rows: [(10.4, 19.6)], holes: [], notify: false),
            Case(name: "one hole of 3 s is counted but is below the notice limit", speech: [(0, 10)],
                 rows: [(0, 3), (7, 10)], holes: [(3.5, 6.5, 3.0)], notify: false),
            Case(name: "a hole shorter than 2 s is not counted", speech: [(0, 10)], rows: [(0, 4), (6.9, 10)],
                 holes: [], notify: false),
            Case(name: "pieces joined across a short silence", speech: [(0, 5), (5.6, 7.0), (7.9, 9.4), (12, 20)],
                 rows: [(0, 4.5), (12, 20)], holes: [(5.6, 9.4, 2.9)], notify: false),
            Case(name: "pieces not joined across a long silence", speech: [(0, 1.5), (3.0, 4.5)], rows: [],
                 holes: [], notify: false),
            Case(name: "a row between two pieces keeps them apart", speech: [(0, 12)], rows: [(4.9, 5.1)],
                 holes: [(0.0, 4.4, 4.4), (5.6, 12.0, 6.4)], notify: true),
            Case(name: "no rows at all: every speech span is a hole", speech: [(0, 6), (20, 26)], rows: [],
                 holes: [(0.0, 6.0, 6.0), (20.0, 26.0, 6.0)], notify: true),
            Case(name: "total of 10 s reaches the limit", speech: [(0, 5), (10, 15), (20, 30)], rows: [(20, 30)],
                 holes: [(0.0, 5.0, 5.0), (10.0, 15.0, 5.0)], notify: true),
            Case(name: "total just below 10 s does not", speech: [(0, 5), (10, 14.9), (20, 30)], rows: [(20, 30)],
                 holes: [(0.0, 5.0, 5.0), (10.0, 14.9, 4.9)], notify: false),
            Case(name: "long recording: the limit is 1 percent of the speech", speech: [(0, 12)] + regular,
                 rows: regular, holes: [(0.0, 12.0, 12.0)], notify: false),
            Case(name: "long recording: above 1 percent", speech: [(0, 19)] + regular,
                 rows: regular, holes: [(0.0, 19.0, 19.0)], notify: true),
            Case(name: "unordered and overlapping input", speech: [(8, 10), (0, 6), (5, 9)], rows: [(7, 9.5), (6.5, 8)],
                 holes: [(0.0, 6.0, 6.0)], notify: false),
            Case(name: "bad spans are ignored", speech: [(0, 4), (5, 5), (9, 7), (nan, 3)], rows: [(inf, 2), (3.4, 4)],
                 holes: [(0.0, 2.9, 2.9)], notify: false),
            Case(name: "a row of zero length still counts as text", speech: [(0, 3)], rows: [(1.5, 1.5)],
                 holes: [], notify: false),
            Case(name: "a row whose end is before its start is ignored", speech: [(0, 3)], rows: [(2.0, 1.0)],
                 holes: [(0.0, 3.0, 3.0)], notify: false),
            Case(name: "pieces on both sides of a row are never joined", speech: [(0, 10)], rows: [(5.0, 5.1)],
                 holes: [(0.0, 4.8, 4.8), (5.3, 10.0, 4.7)], notify: false, rules: U.Rules(textPadSeconds: 0.2)),
            Case(name: "a row in the silence between two pieces keeps them apart", speech: [(0, 1.5), (2.3, 3.8)],
                 rows: [(1.9, 1.9)], holes: [], notify: false, rules: U.Rules(textPadSeconds: 0.1)),
            Case(name: "without that row the two pieces are one place", speech: [(0, 1.5), (2.3, 3.8)], rows: [],
                 holes: [(0.0, 3.8, 3.0)], notify: false, rules: U.Rules(textPadSeconds: 0.1)),
            Case(name: "no pad and no joining", speech: [(0, 3), (3.5, 6)], rows: [(1, 2)], holes: [(3.5, 6.0, 2.5)],
                 notify: false, rules: U.Rules(textPadSeconds: 0.0, joinGapSeconds: 0.0)),
            Case(name: "a smaller notice limit", speech: [(0, 10)], rows: [(0, 3), (7, 10)], holes: [(3.5, 6.5, 3.0)],
                 notify: true, rules: U.Rules(noticeSeconds: 3.0))
        ]
    }

    private static func named(_ name: String) -> Case {
        guard let c = table.first(where: { $0.name == name }) else { fatalError("no case: \(name)") }
        return c
    }

    // MARK: - 見本と同じ表

    func testAllReferenceCases() {
        XCTAssertEqual(Self.table.count, 22)
        for c in Self.table { Self.check(c) }
    }

    func testStandardRules() {
        let r = U.Rules.standard
        XCTAssertEqual(r.textPadSeconds, 0.5)
        XCTAssertEqual(r.joinGapSeconds, 1.0)
        XCTAssertEqual(r.minimumHoleSeconds, 2.0)
        XCTAssertEqual(r.noticeSeconds, 10.0)
        XCTAssertEqual(r.noticeShare, 0.01)
    }

    // MARK: - 大事な決まり

    func testZeroLengthRowCountsAsText() {
        Self.check(Self.named("a row of zero length still counts as text"))
        Self.check(Self.named("a row whose end is before its start is ignored"))
    }

    func testNeverJoinedAcrossARow() {
        Self.check(Self.named("pieces on both sides of a row are never joined"))
        Self.check(Self.named("a row in the silence between two pieces keeps them apart"))
        Self.check(Self.named("a row between two pieces keeps them apart"))
    }

    func testJoinedAcrossAShortSilence() {
        Self.check(Self.named("pieces joined across a short silence"))
        Self.check(Self.named("without that row the two pieces are one place"))
        Self.check(Self.named("pieces not joined across a long silence"))
        // 所の話し声の長さに、すき間は入らない
        let a = Self.run(Self.named("pieces joined across a short silence"))
        XCTAssertEqual(a.holes.count, 1)
        XCTAssertEqual(a.holes[0].speech, 2.9, accuracy: 1e-9)
        XCTAssertEqual(a.holes[0].end - a.holes[0].start, 3.8, accuracy: 1e-9)
    }

    func testTenSecondLimit() {
        Self.check(Self.named("total of 10 s reaches the limit"))
        Self.check(Self.named("total just below 10 s does not"))
        let a = Self.run(Self.named("total of 10 s reaches the limit"))
        XCTAssertEqual(a.limitSeconds, 10.0)
        XCTAssertEqual(a.holeSeconds, 10.0, accuracy: 1e-9)
    }

    func testOnePercentLimit() {
        Self.check(Self.named("long recording: the limit is 1 percent of the speech"))
        Self.check(Self.named("long recording: above 1 percent"))
        let a = Self.run(Self.named("long recording: the limit is 1 percent of the speech"))
        // 話し声 = 12 + 200 × 9 = 1812 秒。下限は 18.12 秒
        XCTAssertEqual(a.speechSeconds, 1812, accuracy: 1e-6)
        XCTAssertEqual(a.limitSeconds, 18.12, accuracy: 1e-9)
    }

    func testTotals() {
        // 短い所も、行が無い話し声の合計 (uncoveredSeconds) には入る
        let a = Self.run(Self.named("a hole shorter than 2 s is not counted"))
        XCTAssertEqual(a.speechSeconds, 10)
        XCTAssertEqual(a.uncoveredSeconds, 6.4 - 4.5, accuracy: 1e-9)
        XCTAssertEqual(a.holes, [])
        XCTAssertEqual(a.holeSeconds, 0)
        XCTAssertFalse(a.shouldNotify)
    }

    // MARK: - アプリが使う口 (SpeechMap と区間)

    func testMapForm() {
        let rate = MixedLanguageRules.sampleRate
        // 0–10 秒と 20–28 秒が話し声。行は 0–3 秒と 7–10 秒
        let map = SpeechMap(spans: [0..<(10 * rate), (20 * rate)..<(28 * rate)], totalSamples: 30 * rate)
        let segments = [TranscriptSegment(start: 0, end: 3, text: "a"), TranscriptSegment(start: 7, end: 10, text: "b")]
        let a = U.assess(map: map, segments: segments)
        let b = U.assess(speech: [U.Span(start: 0, end: 10), U.Span(start: 20, end: 28)],
                         rows: [U.Span(start: 0, end: 3), U.Span(start: 7, end: 10)])
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.speechSeconds, 18, accuracy: 1e-9)
        // 3 + 8 = 11 秒 (10 秒以上なので知らせる)
        XCTAssertEqual(a.holes.map { [$0.start, $0.end, $0.speech] }, [[3.5, 6.5, 3.0], [20, 28, 8]])
        XCTAssertTrue(a.shouldNotify)
        // 標本の番号を秒にする (16 kHz)
        let half = SpeechMap(spans: [8_000..<40_000], totalSamples: 48_000)
        let c = U.assess(map: half, segments: [])
        XCTAssertEqual(c.holes, [U.Hole(start: 0.5, end: 2.5, speech: 2.0)])
    }

    func testLargeInputIsFast() {
        // 5,000 の話し声と 5,000 の行。話し声は 10 秒ごとに 4 秒、行はそのうち 1,000 番ごとを除いて全部を覆う
        var speech: [U.Span] = []
        var rows: [U.Span] = []
        for i in 0..<5_000 {
            let base: Double = Double(i) * 10
            speech.append(U.Span(start: base, end: base + 4))
            // 1,000 番ごとの行は、話し声から離れた所に置く (話し声の 4 秒がまるごと所になる)
            if i % 1_000 == 0 {
                rows.append(U.Span(start: base + 6, end: base + 7))
            } else {
                rows.append(U.Span(start: base, end: base + 4))
            }
        }
        let started = Date()
        let a = U.assess(speech: speech, rows: rows)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0)
        XCTAssertEqual(a.speechSeconds, 20_000, accuracy: 1e-6)
        XCTAssertEqual(a.holes.count, 5)
        XCTAssertEqual(a.holeSeconds, 20, accuracy: 1e-9)
        XCTAssertEqual(a.uncoveredSeconds, 20, accuracy: 1e-9)
        // 下限は max(10, 1 % × 20,000 = 200) = 200 秒。20 秒では知らせない
        XCTAssertEqual(a.limitSeconds, 200, accuracy: 1e-9)
        XCTAssertFalse(a.shouldNotify)
    }

    // MARK: - 判定の共通の型への写し

    func testDecisionNotify() {
        let a = Self.run(Self.named("no rows at all: every speech span is a hole"))
        let d = U.decision(assessment: a, notAssessedReason: nil, elapsedMs: 12)
        XCTAssertEqual(d.kind, .untranscribedSpeech)
        XCTAssertEqual(d.status, .selected)
        XCTAssertEqual(d.selected, ["notice"])
        XCTAssertEqual(d.reasons, ["HOLES_OVER_LIMIT"])
        XCTAssertEqual(d.provider, "rule:untranscribed-speech")
        XCTAssertEqual(d.scoreKind, .rule)
        XCTAssertEqual(d.elapsedMs, 12)
        XCTAssertEqual(d.scores.map(\.id), ["speechSeconds", "uncoveredSeconds", "holeSeconds", "holeCount", "limitSeconds"])
        XCTAssertEqual(d.scores.map(\.value), [12, 12, 12, 2, 10])
        XCTAssertEqual(DecisionValidator.check(d, candidates: nil), [])
        XCTAssertEqual(U.nextStep(assessment: a), "NOTICE_UNTRANSCRIBED")
    }

    func testDecisionNone() {
        let under = Self.run(Self.named("one hole of 3 s is counted but is below the notice limit"))
        let d1 = U.decision(assessment: under, notAssessedReason: nil, elapsedMs: 0)
        XCTAssertEqual(d1.status, .none)
        XCTAssertEqual(d1.selected, [])
        XCTAssertEqual(d1.reasons, ["HOLES_UNDER_LIMIT"])
        XCTAssertEqual(DecisionValidator.check(d1, candidates: nil), [])
        XCTAssertEqual(U.nextStep(assessment: under), "NO_NOTICE")

        let empty = Self.run(Self.named("all covered"))
        let d2 = U.decision(assessment: empty, notAssessedReason: nil, elapsedMs: 0)
        XCTAssertEqual(d2.status, .none)
        XCTAssertEqual(d2.reasons, ["NO_HOLES"])
        XCTAssertEqual(d2.scores.first { $0.id == "holeCount" }?.value, 0)
        XCTAssertEqual(DecisionValidator.check(d2, candidates: nil), [])
    }

    func testDecisionUnsupported() {
        for reason in ["NO_VAD_MODEL", "VAD_FAILED", "CANCELLED"] {
            let d = U.decision(assessment: nil, notAssessedReason: reason, elapsedMs: 3)
            XCTAssertEqual(d.kind, .untranscribedSpeech)
            XCTAssertEqual(d.status, .unsupported)
            XCTAssertEqual(d.selected, [])
            XCTAssertEqual(d.reasons, [reason])
            XCTAssertEqual(d.elapsedMs, 3)
            XCTAssertEqual(DecisionValidator.check(d, candidates: nil), [])
        }
        XCTAssertEqual(U.nextStep(assessment: nil), "NO_NOTICE")
        // 来歴の行にも出る
        let entry = DecisionTraceEntry(result: U.decision(assessment: nil, notAssessedReason: "NO_VAD_MODEL", elapsedMs: 0),
                                       target: "t", next: U.nextStep(assessment: nil))
        XCTAssertTrue(entry.line.hasPrefix("DECISION: kind=untranscribedSpeech status=unsupported selected=-"))
        XCTAssertFalse(entry.line.contains("problems="))
    }
}
