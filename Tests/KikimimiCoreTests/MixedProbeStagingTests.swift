import XCTest
@testable import KikimimiCore

/// 混ざりの確かめ (MixedProbe) を、段を踏んで軽くする形の試験。
/// 初めに選んだ区切りの半分 (8 個以上) を判定し、全部が同じ 1 つの言語で、もう一方の言語の気配が無ければ止める。
/// そうでなければ残りも判定し、今までと同じ決め方 (`decide`) で決める
final class MixedProbeStagingTests: XCTestCase {
    private static func s(_ seconds: Double) -> Int { Int((seconds * 16_000).rounded()) }

    /// 区切り 1 個への答え
    private enum Answer {
        /// 日本語の確率 (英語は 1 − これ)
        case ja(Double)
        /// 日本語でも英語でもない言語 (全部の言語の確率を返すエンジンで、その言語が 0.95)
        case other(String)
        /// 判定できない
        case none
    }

    private static let japanese = Answer.ja(0.99)
    private static let english = Answer.ja(0.01)

    /// 表どおりに答えるエンジン。発話 20 秒を 30 秒ごとに置くので、発話 1 つが区切り 1 つになる
    /// (区切りが 24 個以下なら、選んだ区切りの番号 = 表の番号)
    private final class TableEngine: MixedEngine {
        let answers: [Answer]
        let allScores: Bool
        /// エンジンの判定 (候補の判定か、全部の言語の確率) を呼んだ区切りの番号 (呼んだ順)
        var calls: [Int] = []

        init(_ answers: [Answer], allScores: Bool = false) {
            self.answers = answers
            self.allScores = allScores
        }

        static func span(_ i: Int) -> Range<Int> {
            MixedProbeStagingTests.s(Double(i) * 30)..<MixedProbeStagingTests.s(Double(i) * 30 + 20)
        }

        var samples: [Float] { [Float](repeating: 0, count: MixedProbeStagingTests.s(Double(answers.count) * 30)) }

        func index(of range: Range<Int>) -> Int? {
            answers.indices.first { Self.span($0).overlaps(range) }
        }

        func speechMap(of samples: [Float]) throws -> SpeechMap? {
            SpeechMap(spans: answers.indices.map(Self.span), totalSamples: samples.count)
        }

        func detectLanguage(_ samples: [Float], range: Range<Int>, candidates: [String]) throws -> [Float]? {
            guard let i = index(of: range) else { return nil }
            if !allScores { calls.append(i) }
            switch answers[i] {
            case .ja(let p): return candidates.map { $0 == "ja" ? Float(p) : Float(1 - p) }
            case .other: return candidates.map { $0 == "ja" ? 0.7 : 0.3 }
            case .none: return nil
            }
        }

        func decode(_ samples: [Float], range: Range<Int>, language: String, hint: String?, useVAD: Bool,
                    onProgress: (Double) -> Void, onSegment: (DecodedSegment) -> Void) throws -> [DecodedSegment] { [] }

        func languageScores(_ samples: [Float], range: Range<Int>) throws -> [LanguageScore]? {
            guard allScores, let i = index(of: range) else { return nil }
            calls.append(i)
            switch answers[i] {
            case .ja(let p):
                return [LanguageScore(code: "ja", probability: p), LanguageScore(code: "en", probability: 1 - p)]
                    .sorted { $0.probability > $1.probability }
            case .other(let code):
                return [LanguageScore(code: code, probability: 0.95), LanguageScore(code: "ja", probability: 0.03),
                        LanguageScore(code: "en", probability: 0.01)]
            case .none:
                return nil
            }
        }
    }

    private func run(_ answers: [Answer], allScores: Bool = false, staging: MixedProbe.Staging = .standard,
                     preferred: String = "ja") throws -> (result: MixedProbe.Result, engine: TableEngine) {
        let engine = TableEngine(answers, allScores: allScores)
        let result = try MixedProbe.run(samples: engine.samples, engine: engine, preferred: preferred, staging: staging)
        return (result, engine)
    }

    /// 24 個の区切り。changes の番号だけ別の答え
    private func table(_ changes: [Int: Answer] = [:], base: Answer = japanese, count: Int = 24) -> [Answer] {
        (0..<count).map { changes[$0] ?? base }
    }

    /// 初めの段の番号 (24 個のとき): 前の半分は 1, 3, …, 11、後ろの半分は 1 つずらして 12, 14, …, 22
    private let firstOf24 = [1, 3, 5, 7, 9, 11, 12, 14, 16, 18, 20, 22]

    // MARK: - a, b: 数と番号

    func testFirstStageCount() {
        let expected = [4: 4, 8: 8, 9: 8, 12: 8, 16: 8, 17: 9, 20: 10, 24: 12]
        for (selected, count) in expected {
            XCTAssertEqual(MixedProbe.firstStageCount(selected: selected, staging: .standard), count, "selected \(selected)")
        }
        for selected in 0...30 {
            XCTAssertEqual(MixedProbe.firstStageCount(selected: selected, staging: .all), selected)
        }
        // 割合は 0…1 に丸める。有限でなければ全部
        XCTAssertEqual(MixedProbe.firstStageCount(selected: 24, staging: .init(firstShare: 2, firstMin: 0)), 24)
        XCTAssertEqual(MixedProbe.firstStageCount(selected: 24, staging: .init(firstShare: -1, firstMin: 3)), 3)
        XCTAssertEqual(MixedProbe.firstStageCount(selected: 24, staging: .init(firstShare: .nan, firstMin: 3)), 24)
    }

    /// 標準の設定 (半分・下限 8) での初めの段の番号 (9…24 個)。
    /// tools/language-clips/staging.py の --self-test の表と同じ物。片方を変えたら、もう片方も変える
    private static let standardFirstStage: [Int: [Int]] = [
        9: [0, 1, 3, 4, 5, 6, 7, 8],
        10: [0, 2, 3, 4, 5, 6, 7, 9],
        11: [1, 2, 3, 5, 6, 7, 8, 9],
        12: [1, 2, 4, 5, 6, 7, 9, 10],
        13: [1, 2, 4, 6, 7, 8, 10, 11],
        14: [1, 3, 4, 6, 7, 9, 10, 12],
        15: [1, 3, 5, 7, 8, 9, 11, 13],
        16: [1, 3, 5, 7, 8, 10, 12, 14],
        17: [1, 3, 5, 7, 8, 9, 11, 13, 15],
        18: [1, 3, 5, 7, 8, 10, 12, 14, 16],
        19: [1, 3, 5, 7, 9, 10, 11, 13, 15, 17],
        20: [1, 3, 5, 7, 9, 10, 12, 14, 16, 18],
        21: [1, 3, 5, 7, 9, 10, 11, 13, 15, 17, 19],
        22: [1, 3, 5, 7, 9, 10, 12, 14, 16, 18, 20],
        23: [1, 3, 5, 7, 9, 11, 12, 13, 15, 17, 19, 21],
        24: [1, 3, 5, 7, 9, 11, 12, 14, 16, 18, 20, 22]
    ]

    /// 数が firstStageCount と同じ・小さい順で重なりが無い・0 以上 selected 未満
    private func checkShape(_ indices: [Int], selected: Int, staging: MixedProbe.Staging,
                            file: StaticString = #filePath, line: UInt = #line) {
        let note = "selected \(selected), staging \(staging)"
        XCTAssertEqual(indices.count, MixedProbe.firstStageCount(selected: selected, staging: staging), note,
                       file: file, line: line)
        XCTAssertTrue(zip(indices, indices.dropFirst()).allSatisfy { $0 < $1 }, note, file: file, line: line)
        XCTAssertTrue(indices.allSatisfy { (0..<selected).contains($0) }, note, file: file, line: line)
    }

    func testFirstStageIndices() {
        // 決めた表とぴったり同じ
        for (selected, expected) in Self.standardFirstStage {
            XCTAssertEqual(MixedProbe.firstStageIndices(selected: selected, staging: .standard), expected,
                           "selected \(selected)")
        }
        XCTAssertEqual(MixedProbe.firstStageIndices(selected: 24, staging: .standard), firstOf24)
        // 8 個以下は全部
        for selected in 0...8 {
            XCTAssertEqual(MixedProbe.firstStageIndices(selected: selected, staging: .standard), Array(0..<selected))
        }
        for selected in 0...24 {
            XCTAssertEqual(MixedProbe.firstStageIndices(selected: selected, staging: .all), Array(0..<selected))
        }
        // 標準の設定: 形と、選ばれない区切りが 2 個続かない事と、偶数番・奇数番の両方を見る事
        for selected in 0...200 {
            let indices = MixedProbe.firstStageIndices(selected: selected, staging: .standard)
            checkShape(indices, selected: selected, staging: .standard)
            guard selected >= 9 else { continue }
            let picked = Set(indices)
            for i in 0..<(selected - 1) {
                XCTAssertTrue(picked.contains(i) || picked.contains(i + 1),
                              "selected \(selected): \(i) と \(i + 1) が両方とも外れている")
            }
            XCTAssertTrue(indices.contains { $0 % 2 == 0 }, "selected \(selected): 偶数番が無い")
            XCTAssertTrue(indices.contains { $0 % 2 == 1 }, "selected \(selected): 奇数番が無い")
        }
        // ほかの設定でも形は保つ
        for share in [0.1, 0.25, 1.0 / 3, 0.6, 0.75, 0.9] {
            for minimum in [0, 1, 4, 12] {
                let staging = MixedProbe.Staging(firstShare: share, firstMin: minimum)
                for selected in 0...200 {
                    checkShape(MixedProbe.firstStageIndices(selected: selected, staging: staging),
                               selected: selected, staging: staging)
                }
            }
        }
    }

    // MARK: - c: 1 つの言語の録音は、初めの段で止まる

    func testJapaneseOnlyStopsAfterTheFirstStage() throws {
        let (r, engine) = try run(table(count: 40))
        XCTAssertEqual(r.probeableChunks, 40)
        XCTAssertEqual(r.probes.count, 12)
        XCTAssertEqual(r.selectedChunks, 24)
        XCTAssertTrue(r.stoppedEarly)
        XCTAssertEqual(r.decision, .notMixed)
        XCTAssertEqual(r.majority, "ja")
        XCTAssertEqual(engine.calls.count, 12)
        // 段を踏まなければ、24 個を判定する
        let (all, allEngine) = try run(table(count: 40), staging: .all)
        XCTAssertEqual(all.probes.count, 24)
        XCTAssertEqual(all.selectedChunks, 24)
        XCTAssertFalse(all.stoppedEarly)
        XCTAssertEqual(all.decision, .notMixed)
        XCTAssertEqual(allEngine.calls.count, 24)
    }

    // MARK: - d: 初めの段に、もう一方の言語が在れば、全部を判定して前と同じ結果

    func testOtherLanguageInTheFirstStageChecksEverything() throws {
        for changes in [[1: Self.english], [1: Self.english, 4: Self.english, 10: Self.english]] {
            let (staged, engine) = try run(table(changes))
            let (all, _) = try run(table(changes), staging: .all)
            XCTAssertEqual(engine.calls.count, 24)
            XCTAssertFalse(staged.stoppedEarly)
            XCTAssertEqual(staged.decision, all.decision)
            XCTAssertEqual(staged.evidence, all.evidence)
            XCTAssertEqual(staged.detectedCount, all.detectedCount)
            XCTAssertEqual(staged.probes, all.probes)
            XCTAssertEqual(staged, all)
        }
        XCTAssertEqual(try run(table([1: Self.english])).result.decision, .notMixed)
        XCTAssertEqual(try run(table([1: Self.english, 4: Self.english, 10: Self.english])).result.decision, .mixed)
    }

    // MARK: - e: 分かっている見落とし

    /// **分かっている見落としを固定する試験。** 英語の区切りが、初めの段でない位置 (0, 2, 4) にだけ 3 個在ると、
    /// 段を踏まなければ「混ざっている」(3 / 24 = 12.5%) のに、段を踏むと初めの段で止まって「混ざっていない」になる。
    /// 位置が偶然なら、24 個中ちょうど 3 個の証が初めの段に 1 個も入らないのは 10.9% (MixedProbe の説明)。
    /// 見落としを減らす直しをしたら、この試験の期待を変える
    func testKnownMissWhenEvidenceIsOnlyOutsideTheFirstStage() throws {
        let answers = table([0: Self.english, 2: Self.english, 4: Self.english])
        XCTAssertEqual(try run(answers, staging: .all).result.decision, .mixed)
        let (r, engine) = try run(answers)
        XCTAssertEqual(r.decision, .notMixed)
        XCTAssertTrue(r.stoppedEarly)
        XCTAssertEqual(r.probes.count, 12)
        XCTAssertEqual(engine.calls, firstOf24)
    }

    /// **分かっている見落とし (もう 1 つ)。** 英語が 0・2・4・6・8・10 (前の半分の、初めの段で見ない側だけ) に在ると、
    /// 段を踏まなければ「混ざっている」のに、段を踏むと初めの段で止まって「混ざっていない」になる。
    /// 片方の半分の、見ない側にしか気配が無い時は、真ん中でずらした今の位置でも見落とす
    func testKnownMissWhenEvidenceIsOnlyOnTheUnseenSideOfOneHalf() throws {
        let english = Dictionary(uniqueKeysWithValues: [0, 2, 4, 6, 8, 10].map { ($0, Self.english) })
        let answers = table(english)
        XCTAssertEqual(try run(answers, staging: .all).result.decision, .mixed)
        let (r, engine) = try run(answers)
        XCTAssertEqual(r.decision, .notMixed)
        XCTAssertTrue(r.stoppedEarly)
        XCTAssertEqual(r.probes.count, 12)
        XCTAssertEqual(engine.calls, firstOf24)
    }

    /// 1 つおきに並ぶ気配 (日本語と英語を 1 文ずつ交互に話す録音) は、偶数番に在っても奇数番に在っても、
    /// 初めの段のどちらかの半分で見つかり、止まらずに全部を判定する。
    /// 前の位置 (1, 3, …, 23) では、気配が偶数番だけに在る時に、初めの段で止まっていた
    func testSignsAtEveryOtherChunkAreFoundAtEitherParity() throws {
        for start in [0, 1] {
            let positions = Array(stride(from: start, to: 24, by: 2))
            // 弱い気配 (もう一方の言語の確率 0.10)
            let weak = Dictionary(uniqueKeysWithValues: positions.map { ($0, Answer.ja(0.90)) })
            let (r, engine) = try run(table(weak))
            XCTAssertFalse(r.stoppedEarly, "start \(start)")
            XCTAssertEqual(r.probes.count, 24, "start \(start)")
            XCTAssertEqual(engine.calls.count, 24, "start \(start)")
            // 英語なら、混ざっている
            let english = Dictionary(uniqueKeysWithValues: positions.map { ($0, Self.english) })
            let (mixed, mixedEngine) = try run(table(english))
            XCTAssertEqual(mixed.decision, .mixed, "start \(start)")
            XCTAssertFalse(mixed.stoppedEarly, "start \(start)")
            XCTAssertEqual(mixedEngine.calls.count, 24, "start \(start)")
        }
    }

    // MARK: - f: 弱い気配

    func testWeakSignOfTheOtherLanguage() throws {
        // 英語の確率 0.06 (0.05 以上): 気配あり。残りも判定する
        let (weak, weakEngine) = try run(table([5: .ja(0.94)]))
        XCTAssertEqual(weak.probes.count, 24)
        XCTAssertFalse(weak.stoppedEarly)
        XCTAssertEqual(weakEngine.calls.count, 24)
        // 英語の確率 0.04 (0.05 未満): 気配なし。止まる
        let (faint, faintEngine) = try run(table([5: .ja(0.96)]))
        XCTAssertEqual(faint.probes.count, 12)
        XCTAssertTrue(faint.stoppedEarly)
        XCTAssertEqual(faintEngine.calls.count, 12)
        // 英語の録音でも同じ (日本語の確率 0.06 で気配あり)
        XCTAssertEqual(try run(table([7: .ja(0.06)], base: Self.english), preferred: "en").result.probes.count, 24)
        XCTAssertEqual(try run(table([7: .ja(0.04)], base: Self.english), preferred: "en").result.probes.count, 12)
    }

    // MARK: - g: 日本語でも英語でもない区切り

    func testOtherLanguages() throws {
        // 全部が韓国語: 初めの段で止まる
        let (korean, koreanEngine) = try run(table(base: .other("ko")), allScores: true)
        XCTAssertEqual(korean.probes.count, 12)
        XCTAssertTrue(korean.stoppedEarly)
        XCTAssertEqual(korean.decision, .notMixed)
        XCTAssertTrue(korean.probes.allSatisfy { $0.other == "ko" })
        XCTAssertEqual(koreanEngine.calls.count, 12)
        // 韓国語と日本語が混じる: 残りも判定する
        let (withJapanese, _) = try run(table([3: Self.japanese], base: .other("ko")), allScores: true)
        XCTAssertEqual(withJapanese.probes.count, 24)
        XCTAssertFalse(withJapanese.stoppedEarly)
        // 日本語の中に韓国語が 1 個: 残りも判定する
        XCTAssertEqual(try run(table([3: .other("ko")]), allScores: true).result.probes.count, 24)
        // 韓国語と中国語 (仲間でない): 残りも判定する
        XCTAssertEqual(try run(table([9: .other("zh")], base: .other("ko")), allScores: true).result.probes.count, 24)
        // インドネシア語とマレー語 (仲間): 止まる
        let (malay, _) = try run(table([9: .other("ms")], base: .other("id")), allScores: true)
        XCTAssertEqual(malay.probes.count, 12)
        XCTAssertTrue(malay.stoppedEarly)
    }

    // MARK: - h: 判定できなかった区切り

    func testUndetectedChunkInTheFirstStageChecksEverything() throws {
        let (r, engine) = try run(table([3: .none]))
        XCTAssertEqual(r.probes.count, 24)
        XCTAssertFalse(r.stoppedEarly)
        XCTAssertEqual(r.detectedCount, 23)
        XCTAssertEqual(engine.calls.count, 24)
        XCTAssertFalse(MixedProbe.isSettled([], staging: .standard))
    }

    // MARK: - i: 古い記録

    func testOldResultRecordsLoad() throws {
        let r = try JSONDecoder().decode(MixedProbe.Result.self, from: Data("""
        {"decision": "notMixed", "probeableChunks": 30,
         "probes": [{"start": 0, "end": 5, "speech": 5, "detected": "ja", "confidence": 0.99, "trusted": true}],
         "trusted": {"ja": 1}, "majority": "ja", "detectedCount": 1, "evidence": 0, "candidates": []}
        """.utf8))
        XCTAssertNil(r.selectedChunks)
        XCTAssertFalse(r.stoppedEarly)
        XCTAssertEqual(r.probes.count, 1)
        XCTAssertFalse(r.decisionResult.reasons.contains("FIRST_STAGE_ONLY"))
        XCTAssertEqual(r.decisionResult.scores.first { $0.id == "selected" }?.value, 1)
        // 書いて読み直しても同じ
        let (staged, _) = try run(table())
        XCTAssertEqual(try JSONDecoder().decode(MixedProbe.Result.self, from: JSONEncoder().encode(staged)), staged)
    }

    // MARK: - j: 来歴

    func testDecisionResultRecordsTheFirstStage() throws {
        let (staged, _) = try run(table())
        let d = staged.decisionResult
        XCTAssertEqual(d.reasons, ["NOT_MIXED", "FIRST_STAGE_ONLY"])
        XCTAssertEqual(d.scores.first { $0.id == "selected" }?.value, 24)
        XCTAssertEqual(d.scores.first { $0.id == "probes" }?.value, 12)
        XCTAssertEqual(DecisionValidator.check(d, candidates: nil), [])

        let (all, _) = try run(table(), staging: .all)
        XCTAssertFalse(all.decisionResult.reasons.contains("FIRST_STAGE_ONLY"))
        XCTAssertEqual(all.decisionResult.scores.first { $0.id == "selected" }?.value, 24)
        XCTAssertEqual(DecisionValidator.check(all.decisionResult, candidates: nil), [])

        let (mixed, _) = try run(table([1: Self.english, 4: Self.english, 10: Self.english]))
        XCTAssertEqual(mixed.decisionResult.reasons, ["OTHER_LANGUAGE_EVIDENCE"])
        XCTAssertEqual(DecisionValidator.check(mixed.decisionResult, candidates: nil), [])
    }

    // MARK: - k: 時刻の順

    func testProbesAreInTimeOrderAfterTheSecondStage() throws {
        let (r, engine) = try run(table([1: Self.english]))
        XCTAssertEqual(r.probes.count, 24)
        XCTAssertEqual(r.probes.map(\.start), r.probes.map(\.start).sorted())
        XCTAssertEqual(Set(r.probes.map(\.start)).count, 24)
        // エンジンは、初めの段を時刻の順に、次に残りを時刻の順に呼ぶ
        XCTAssertEqual(engine.calls, firstOf24 + (0..<24).filter { !firstOf24.contains($0) })
    }

    // MARK: - l: 中止

    func testCancelWhileCheckingTheRest() throws {
        let engine = TableEngine(table([1: Self.english]))
        XCTAssertThrowsError(try MixedProbe.run(samples: engine.samples, engine: engine, preferred: "ja",
                                                shouldCancel: { engine.calls.count >= 15 })) { error in
            XCTAssertEqual(error as? MixedPipelineError, .cancelled)
        }
        XCTAssertEqual(engine.calls.count, 15)
    }

    // MARK: - m: 選んだ区切りが少ない時は段を踏まない

    func testFewChunksAreAllChecked() throws {
        let (staged, engine) = try run(table(count: 6))
        let (all, _) = try run(table(count: 6), staging: .all)
        XCTAssertEqual(staged.probes.count, 6)
        XCTAssertEqual(staged.selectedChunks, 6)
        XCTAssertFalse(staged.stoppedEarly)
        XCTAssertEqual(engine.calls.count, 6)
        XCTAssertEqual(staged, all)
        // 8 個ちょうども、全部を判定する
        XCTAssertEqual(try run(table(count: 8)).result.probes.count, 8)
        XCTAssertFalse(try run(table(count: 8)).result.stoppedEarly)
    }
}
