import Foundation
import XCTest
@testable import KikimimiCore

/// テストの結果に添える一言 (1 行だけ・chrF だけ・両方の向き) と、時間の見積もり
final class ExamNotesTests: XCTestCase {
    private func line(_ id: String) -> ExamLineChange {
        ExamLineChange(caseID: id, lines: [0], source: "s", before: "fixed", after: "missed", outputBefore: nil, outputAfter: nil)
    }

    private func change(_ name: String, improved: Bool) -> ExamCountChange {
        ExamCountChange(name: name, target: "en", before: 1, after: 2, improved: improved)
    }

    func testSingleLineAuditChange() {
        let one = ExamRoleComparison(role: .audit, verdict: .worse, changes: [change("missed", improved: false)], lines: [line("a")])
        XCTAssertTrue(ExamNotes.isSingleLineAuditChange(one))
        var better = one
        better.verdict = .better
        XCTAssertTrue(ExamNotes.isSingleLineAuditChange(better))
        // 2 行なら言わない
        var two = one
        two.lines.append(line("b"))
        XCTAssertFalse(ExamNotes.isSingleLineAuditChange(two))
        // 「変わらない」「比べられない」では言わない
        var same = one
        same.verdict = .same
        XCTAssertFalse(ExamNotes.isSingleLineAuditChange(same))
        var other = one
        other.verdict = .notComparable(.missingBefore)
        XCTAssertFalse(ExamNotes.isSingleLineAuditChange(other))
        // 翻訳では言わない
        var translation = one
        translation.role = .translation
        XCTAssertFalse(ExamNotes.isSingleLineAuditChange(translation))
    }

    func testOnlyChrFChanged() {
        let chrF = ExamRoleComparison(role: .translation, verdict: .worse,
                                      changes: [change("chrF", improved: false), change("chrF", improved: true)], lines: [])
        XCTAssertTrue(ExamNotes.onlyChrFChanged(chrF))
        var counted = chrF
        counted.changes.append(change("copied", improved: false))
        XCTAssertFalse(ExamNotes.onlyChrFChanged(counted))
        var empty = chrF
        empty.changes = []
        XCTAssertFalse(ExamNotes.onlyChrFChanged(empty))
        var audit = chrF
        audit.role = .audit
        XCTAssertFalse(ExamNotes.onlyChrFChanged(audit))
    }

    func testMixedChangesAndReferenceLines() {
        let mixed = ExamRoleComparison(role: .translation, verdict: .worse,
                                       changes: [change("translated", improved: true), change("copied", improved: false)], lines: [])
        XCTAssertTrue(ExamNotes.hasMixedChanges(mixed))
        var oneWay = mixed
        oneWay.changes = [change("copied", improved: false)]
        XCTAssertFalse(ExamNotes.hasMixedChanges(oneWay))

        let lines = [
            TranslationLineOutcome(caseID: "a", lines: [0, 1], target: "en", source: "x", reference: "r", output: "o", kind: .translated),
            TranslationLineOutcome(caseID: "b", lines: [0], target: "en", source: "y", reference: nil, output: "o", kind: .translated),
            TranslationLineOutcome(caseID: "c", lines: [2], target: "fr", source: "z", reference: "r", output: nil, kind: .untranslated)
        ]
        let part = ExamTranslationPart(score: TranslationEvalScore(), byTarget: [:], lines: lines, details: [], cases: 3,
                                       lineCount: 4, seconds: 1, referenceOnly: true)
        XCTAssertEqual(ExamNotes.referenceLines(part), 3)
    }

    /// 判定と数の変化のつながりの添え書き (変わらないのに数が動いた・悪くなったのに良くなった数も在る) と、組に分ける事
    func testVerdictAndChanges() {
        let same = ExamRoleComparison(role: .audit, verdict: .same, changes: [change("missed", improved: false)], lines: [])
        XCTAssertTrue(ExamNotes.changedWithoutVerdict(same))
        var quiet = same
        quiet.changes = []
        XCTAssertFalse(ExamNotes.changedWithoutVerdict(quiet))
        var worse = same
        worse.verdict = .worse
        XCTAssertFalse(ExamNotes.changedWithoutVerdict(worse))
        XCTAssertFalse(ExamNotes.worseWithSomeBetter(worse))
        worse.changes.append(change("fixed", improved: true))
        XCTAssertTrue(ExamNotes.worseWithSomeBetter(worse))
        var better = worse
        better.verdict = .better
        XCTAssertFalse(ExamNotes.worseWithSomeBetter(better))

        let changes = [change("a", improved: true), change("b", improved: false), change("c", improved: true),
                       change("d", improved: false)]
        let parts = ExamNotes.split(changes)
        XCTAssertEqual(parts.worse.map(\.name), ["b", "d"])
        XCTAssertEqual(parts.better.map(\.name), ["a", "c"])
    }

    func testEstimate() {
        // 実測が在れば、それ
        XCTAssertEqual(ExamEstimate.secondsPerLine(.audit, modelBytes: 5_680_000_000, measured: 4.15), 4.15)
        // 無ければ、ExamTiming × 大きさの比
        XCTAssertEqual(ExamEstimate.secondsPerLine(.audit, modelBytes: ExamEstimate.referenceModelBytes, measured: nil),
                       ExamTiming.secondsPerLine(.audit))
        let nine = ExamEstimate.secondsPerLine(.translation, modelBytes: 5_480_000_000, measured: nil)
        XCTAssertEqual(nine, ExamTiming.secondsPerLine(.translation) * 2, accuracy: 0.0001)
        // 大きさが分からない・実測が 0 の時は、ExamTiming のまま
        XCTAssertEqual(ExamEstimate.secondsPerLine(.audit, modelBytes: nil, measured: 0), ExamTiming.secondsPerLine(.audit))

        let exam = BuiltInExams.standardShort
        let seconds = ExamEstimate.seconds(exam, roles: [.audit, .translation], modelBytes: nil, measured: [.audit: 1])
        XCTAssertEqual(seconds, Double(exam.lines(for: .audit)) * 1
                       + Double(exam.lines(for: .translation)) * ExamTiming.secondsPerLine(.translation), accuracy: 0.0001)
        XCTAssertEqual(ExamEstimate.minutes(0), 0)
        XCTAssertEqual(ExamEstimate.minutes(1), 1)
        XCTAssertEqual(ExamEstimate.minutes(60), 1)
        XCTAssertEqual(ExamEstimate.minutes(61), 2)
    }

    func testMeasuredSecondsPerLine() {
        var score = AuditEvalScore()
        score.cases = 1
        let audit = ExamAuditPart(score: score, lines: [], details: [], cases: 1, lineCount: 10, seconds: 23,
                                  referenceOnly: true)
        let result = ExamResult(exam: BuiltInExams.standardShort, conditions: .evalDefaults, model: "m", audit: audit,
                                translation: nil)
        XCTAssertEqual(ExamEstimate.measuredSecondsPerLine(result, role: .audit) ?? 0, 2.3, accuracy: 0.0001)
        XCTAssertNil(ExamEstimate.measuredSecondsPerLine(result, role: .translation))
    }
}
