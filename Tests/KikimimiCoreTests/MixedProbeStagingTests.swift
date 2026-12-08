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

    /// 初めの段の番号 (24 個のとき): 1, 3, 5, …, 23
    private let firstOf24 = Array(stride(from: 1, through: 23, by: 2))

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

    func testFirstStageIndices() {
        for selected in 1...24 {
            let indices = MixedProbe.firstStageIndices(selected: selected, staging: .standard)
            XCTAssertEqual(indices.count, MixedProbe.firstStageCount(selected: selected, staging: .standard), "selected \(selected)")
            XCTAssertEqual(indices, indices.sorted(), "selected \(selected)")
            XCTAssertEqual(Set(indices).count, indices.count, "selected \(selected)")
            XCTAssertTrue(indices.allSatisfy { (0..<selected).contains($0) }, "selected \(selected)")
            XCTAssertEqual(MixedProbe.firstStageIndices(selected: selected, staging: .all), Array(0..<selected))
        }
        XCTAssertEqual(MixedProbe.firstStageIndices(selected: 24, staging: .standard), firstOf24)
        XCTAssertEqual(MixedProbe.firstStageIndices(selected: 6, staging: .standard), Array(0..<6))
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
        XCTAssertEqual(engine.calls, firstOf24 + Array(stride(from: 0, through: 22, by: 2)))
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
