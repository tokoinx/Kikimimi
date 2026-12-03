import Foundation
import XCTest
@testable import KikimimiCore

/// 何行もまとめて直す口 (Transcript.setLineTexts) の試験。
/// 結果が、1 行ずつ setLineText (と setLineLearned) を呼んだ時と、まったく同じである事と、5 万行でも速い事を見る
final class LineEditBatchTests: XCTestCase {
    /// 決まった順の乱数 (毎回同じ組を作る)
    private struct Rng {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        mutating func int(_ range: ClosedRange<Int>) -> Int {
            range.lowerBound + Int(next() % UInt64(range.count))
        }
        mutating func pick<T>(_ items: [T]) -> T { items[int(0...(items.count - 1))] }
    }

    private let pairA = AuditChange.Pair(wrong: "浜", right: "走")
    private let pairB = AuditChange.Pair(wrong: "two", right: "too")

    /// 監査の直し (反映済み・要確認・消す)・前からの直しの記録 (有効・古い・同じ区間の 2 つ)・訳のまとまりを持つ結果
    private func richTranscript() -> Transcript {
        let texts = ["浜って", "two", "two", "four", "五つ目", "six", "seven", "八つ目", "nine", "ten", "eleven", "twelve"]
        let segments = texts.enumerated().map { i, text in
            TranscriptSegment(start: Double(i) * 2, end: Double(i) * 2 + 1.5, text: text)
        }
        var t = Transcript(sourceName: "a", segments: segments, language: "ja", duration: Double(texts.count) * 2)
        let s = t.segments
        t.adopt(AuditReport(changes: [
            AuditChange(kind: .fix, origin: .llm, original: s[0], replacement: "浜っ手", reason: "r", isConfident: true),
            AuditChange(kind: .fix, origin: .llm, original: s[3], replacement: "for", reason: "r", isConfident: false),
            AuditChange(kind: .delete, origin: .rule, original: s[2], reason: "r", isConfident: true),
            AuditChange(kind: .fix, origin: .rule, original: s[8], replacement: "nine!", reason: "r", isConfident: true)
        ], model: "m", reviewedCount: 12))
        // 前からの直し: 有効な物 (覚えた組つき)、文が合わない古い物、同じ区間の古い物と新しい物
        t.setLineText("五つめ", forSegment: s[4].id, learned: pairA, date: Date(timeIntervalSince1970: 10))
        t.setLineText("SIX", forSegment: s[5].id, date: Date(timeIntervalSince1970: 11))
        t.lineEdits?.append(LineEdit(segmentID: s[6].id, heard: "seven", edited: "not the text", learned: pairB))
        t.lineEdits?.insert(LineEdit(segmentID: s[5].id, heard: "six", edited: "older"), at: 0)
        // 訳のまとまり: 9 と 10 を 1 つの訳に、11 は 1 つで、12 は壊れたまとまり (続きの区間が合わない)
        if let i = t.segments.firstIndex(where: { $0.id == s[9].id }) {
            t.segments[i].translation = "九と十"
            t.segments[i].translationCovers = [s[10].id]
        }
        if let i = t.segments.firstIndex(where: { $0.id == s[11].id }) { t.segments[i].translation = "十二" }
        if let i = t.segments.firstIndex(where: { $0.id == s[7].id }) {
            t.segments[i].translation = "八"
            t.segments[i].translationCovers = [UUID()]
        }
        return t
    }

    /// 前の applyLineTexts と同じ、1 行ずつ直す形
    private func oneByOne(_ t: inout Transcript, _ items: [Transcript.LineTextItem], date: Date) -> [Transcript.LineTextOutcome] {
        var out: [Transcript.LineTextOutcome] = []
        for item in items {
            let old = t.lineEdit(forSegment: item.id)?.learned
            let done: Bool
            switch item.learned {
            case .keep:
                done = t.setLineText(item.text, forSegment: item.id, date: date)
            case .set(let pair):
                done = t.setLineText(item.text, forSegment: item.id, learned: pair, date: date)
                    || (item.relearnWhenTextIsSame && t.setLineLearned(pair, forSegment: item.id))
            }
            if done { out.append(Transcript.LineTextOutcome(id: item.id, oldLearned: old, edit: t.lineEdit(forSegment: item.id))) }
        }
        return out
    }

    func testBatchEqualsOneByOneForManyMixes() throws {
        let base = richTranscript()
        let ids = base.segments.map(\.id) + [UUID()]
        let heard = base.heardTexts(forSegments: ids)
        let date = Date(timeIntervalSince1970: 5000)
        var rng = Rng(state: 7)
        var changedRuns = 0
        for run in 0..<600 {
            var items: [Transcript.LineTextItem] = []
            for _ in 0..<rng.int(1...10) {
                let id = rng.pick(ids)
                let current = base.segments.first { $0.id == id }?.text ?? "x"
                let text = rng.pick([current, heard[id] ?? "y", "new \(rng.int(0...3))", "", "  \(current)  ", "浜って", "走って",
                                     "two", "SIX", "五つめ", "line\twith\ntabs"])
                let learned: Transcript.LineTextItem.Learned = rng.pick([.keep, .set(nil), .set(pairA), .set(pairB)])
                items.append(Transcript.LineTextItem(id: id, text: text, learned: learned,
                                                     relearnWhenTextIsSame: rng.int(0...1) == 0))
            }
            var expected = base
            let expectedOutcomes = oneByOne(&expected, items, date: date)
            var batch = base
            let outcomes = batch.setLineTexts(items, date: date)
            XCTAssertEqual(outcomes, expectedOutcomes, "run \(run): outcomes")
            XCTAssertEqual(batch, expected, "run \(run): transcript")
            if !outcomes.isEmpty { changedRuns += 1 }
        }
        XCTAssertGreaterThan(changedRuns, 300, "most runs change something")
    }

    func testNamedCasesEqualOneByOne() throws {
        let base = richTranscript()
        let s = base.segments
        let date = Date(timeIntervalSince1970: 6000)
        let cases: [[Transcript.LineTextItem]] = [
            // 直しが在る行・監査の直しが在る行・聞き取った文に戻す行・変わらない行・無い id・同じ id が 2 回
            [.init(id: s[3].id, text: "五つ目"), .init(id: s[0].id, text: "走って"), .init(id: s[4].id, text: "五つ目"),
             .init(id: s[1].id, text: "two"), .init(id: UUID(), text: "none"), .init(id: s[0].id, text: "浜って")],
            // 文は変わらず、覚えた組だけ置き換える (有効な直しが在る行だけ変わる)
            [.init(id: s[3].id, text: "五つめ", learned: .set(pairB), relearnWhenTextIsSame: true),
             .init(id: s[4].id, text: "SIX", learned: .set(nil), relearnWhenTextIsSame: true)],
            // 訳のまとまりの続きの区間を直す (まとまりの訳が消える)・壊れたまとまりの行を直す
            [.init(id: s[9].id, text: "ten!"), .init(id: s[6].id, text: "eight"), .init(id: s[10].id, text: "twelve!")],
            // 空の文・空白だけの文 (何もしない)
            [.init(id: s[1].id, text: ""), .init(id: s[1].id, text: "   ")]
        ]
        for (n, items) in cases.enumerated() {
            var expected = base
            let expectedOutcomes = oneByOne(&expected, items, date: date)
            var batch = base
            XCTAssertEqual(batch.setLineTexts(items, date: date), expectedOutcomes, "case \(n)")
            XCTAssertEqual(batch, expected, "case \(n)")
        }
    }

    func testHeardTextsEqualsHeardText() throws {
        var t = richTranscript()
        t.setLineText("走って", forSegment: t.segments[0].id)
        let ids = t.segments.map(\.id) + [UUID()]
        let table = t.heardTexts(forSegments: ids)
        for id in ids { XCTAssertEqual(table[id], t.heardText(forSegment: id)) }
    }

    /// 5 万行のうち 2 万行を直す。1 行ずつ直すと数十秒かかった (行の数の 2 乗)。手元 (M 系の Mac・debug) で
    /// 約 0.5 秒。上限は 10 秒 (CI の Mac は遅く、ほかの試験と一緒に走るので、ゆとりを大きく取る。
    /// 行の数の 2 乗の作りに戻ると、分の単位になるので、10 秒でも見分けられる)
    func testFiftyThousandLinesAreFast() throws {
        let segments = (0..<50_000).map { i in TranscriptSegment(start: Double(i), end: Double(i) + 0.5, text: "line \(i)") }
        var t = Transcript(sourceName: "many", segments: segments, language: "en", duration: 50_000)
        // 前からの直しも少し入れておく (記録の表を作る所も通す)
        for i in stride(from: 0, to: 50_000, by: 997) { t.setLineText("edited \(i)", forSegment: t.segments[i].id) }
        let items = stride(from: 0, to: 50_000, by: 2).prefix(20_000).map { i in
            Transcript.LineTextItem(id: t.segments[i].id, text: "line \(i) replaced")
        }
        let started = Date()
        let outcomes = t.setLineTexts(items)
        let seconds = Date().timeIntervalSince(started)
        XCTAssertEqual(outcomes.count, 20_000)
        XCTAssertEqual(t.segments[4].text, "line 4 replaced")
        print("LineEditBatchTests: 20000 of 50000 lines in \(String(format: "%.2f", seconds)) s")
        XCTAssertLessThan(seconds, 10.0, "setLineTexts on 50,000 lines took \(seconds) s")
    }
}
