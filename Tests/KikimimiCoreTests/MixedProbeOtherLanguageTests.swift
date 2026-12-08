import XCTest
@testable import KikimimiCore

/// 混ざりの確かめ (MixedProbe) を、日本語でも英語でもない音声で誤らせない (段 1A の 3.4) 試験。
/// 全部の言語の確率を返すエンジンでは、日本語と英語の確率の合計が 0.5 未満の区切りを証に数えない。
/// 全部の言語の確率を返さないエンジン (今までのにせ物) では、今と同じ結果になる
final class MixedProbeOtherLanguageTests: XCTestCase {
    private static func s(_ seconds: Double) -> Int { Int((seconds * 16_000).rounded()) }

    /// 候補 (ja・en) の確率だけを返すエンジン。日本語でも英語でもない発話には、候補どうしの比で
    /// 「日本語 0.7・英語 0.3」のように答える (候補の中だけで割合に直す、今の弱みをまねる)
    private final class CandidateOnlyEngine: MixedEngine {
        let utterances: [(range: Range<Int>, language: String)]
        var detections = 0

        init(_ utterances: [(range: Range<Int>, language: String)]) {
            self.utterances = utterances
        }

        func speechMap(of samples: [Float]) throws -> SpeechMap? {
            SpeechMap(spans: utterances.map(\.range), totalSamples: samples.count)
        }

        func language(of range: Range<Int>) -> String? {
            utterances.first { $0.range.overlaps(range) }?.language
        }

        func detectLanguage(_ samples: [Float], range: Range<Int>, candidates: [String]) throws -> [Float]? {
            detections += 1
            guard let language = language(of: range) else { return nil }
            let ja: Float
            switch language {
            case "ja": ja = 0.99
            case "en": ja = 0.01
            default: ja = 0.7
            }
            return candidates.map { $0 == "ja" ? ja : 1 - ja }
        }

        func decode(_ samples: [Float], range: Range<Int>, language: String, hint: String?, useVAD: Bool,
                    onProgress: (Double) -> Void, onSegment: (DecodedSegment) -> Void) throws -> [DecodedSegment] { [] }
    }

    /// 上と同じに答え、全部の言語の確率も返すエンジン
    private final class FullEngine: MixedEngine {
        let base: CandidateOnlyEngine
        var scoreCalls = 0

        init(_ base: CandidateOnlyEngine) {
            self.base = base
        }

        func speechMap(of samples: [Float]) throws -> SpeechMap? { try base.speechMap(of: samples) }

        func detectLanguage(_ samples: [Float], range: Range<Int>, candidates: [String]) throws -> [Float]? {
            try base.detectLanguage(samples, range: range, candidates: candidates)
        }

        func decode(_ samples: [Float], range: Range<Int>, language: String, hint: String?, useVAD: Bool,
                    onProgress: (Double) -> Void, onSegment: (DecodedSegment) -> Void) throws -> [DecodedSegment] { [] }

        func languageScores(_ samples: [Float], range: Range<Int>) throws -> [LanguageScore]? {
            scoreCalls += 1
            switch base.language(of: range) {
            case "ja"?: return [LanguageScore(code: "ja", probability: 0.99)]
            case "en"?: return [LanguageScore(code: "en", probability: 0.99)]
            case let other?:
                return [LanguageScore(code: other, probability: 0.95), LanguageScore(code: "ja", probability: 0.03),
                        LanguageScore(code: "en", probability: 0.01)]
            case nil: return nil
            }
        }
    }

    /// 発話 20 秒を 30 秒ごとに (2 つ続くと区切りの上限 28 秒を超えるので、発話 1 つが区切り 1 つになる)
    private func utterances(_ languages: [String]) -> [(range: Range<Int>, language: String)] {
        languages.enumerated().map { i, language in
            (Self.s(Double(i) * 30)..<Self.s(Double(i) * 30 + 20), language)
        }
    }

    private func samples(_ count: Int) -> [Float] { [Float](repeating: 0, count: Self.s(Double(count) * 30)) }

    func testKoreanIsNotTakenAsMixedWhenAllScoresAreKnown() throws {
        let spoken = utterances(Array(repeating: "ko", count: 8))
        // 候補の確率だけでは、韓国語の録音を「混ざっている」と見てしまう (今の弱み)
        let naive = try MixedProbe.run(samples: samples(8), engine: CandidateOnlyEngine(spoken), preferred: "ja")
        XCTAssertEqual(naive.decision, .mixed)
        // 全部の確率が分かれば、どの区切りも日本語でも英語でもないので、証に数えない
        let full = FullEngine(CandidateOnlyEngine(spoken))
        let result = try MixedProbe.run(samples: samples(8), engine: full, preferred: "ja")
        XCTAssertEqual(result.decision, .notMixed)
        XCTAssertEqual(result.detectedCount, 0)
        XCTAssertEqual(result.evidence, 0)
        XCTAssertEqual(result.probes.count, 8)
        XCTAssertTrue(result.probes.allSatisfy { $0.other == "ko" && $0.detected == nil && !$0.trusted })
        XCTAssertEqual(full.scoreCalls, 8)
        // 除いた区切りでは、候補の判定を呼ばない
        XCTAssertEqual(full.base.detections, 0)
        XCTAssertEqual(result.decisionResult.reasons, ["NO_JA_EN_DETECTED", "OTHER_LANGUAGE_CHUNKS"])
    }

    func testJapaneseAndEnglishGiveTheSameResultAsBefore() throws {
        let spoken = utterances(["ja", "ja", "en", "ja", "en", "ja", "ja", "en"])
        let before = try MixedProbe.run(samples: samples(8), engine: CandidateOnlyEngine(spoken), preferred: "ja")
        let after = try MixedProbe.run(samples: samples(8), engine: FullEngine(CandidateOnlyEngine(spoken)), preferred: "ja")
        XCTAssertEqual(after, before)
        XCTAssertEqual(after.decision, .mixed)
        XCTAssertTrue(after.probes.allSatisfy { $0.other == nil })
    }

    func testEnginesWithoutAllScoresKeepTheOldResult() throws {
        let spoken = utterances(["ja", "ko", "ja", "ko", "ja"])
        let engine = CandidateOnlyEngine(spoken)
        XCTAssertNil(try engine.languageScores(samples(5), range: 0..<10))
        let result = try MixedProbe.run(samples: samples(5), engine: engine, preferred: "ja")
        XCTAssertTrue(result.probes.allSatisfy { $0.other == nil })
        XCTAssertEqual(engine.detections, 5)
    }

    func testReusingEngineForwardsAllScores() throws {
        let full = FullEngine(CandidateOnlyEngine(utterances(["ko"])))
        let reusing = ReusingMixedEngine(full)
        XCTAssertEqual(try reusing.languageScores(samples(1), range: 0..<Self.s(20))?.first?.code, "ko")
        XCTAssertEqual(full.scoreCalls, 1)
    }

    /// 古い記録 (other の無い区切り) も読める
    func testOldProbeRecordsLoad() throws {
        let probe = try JSONDecoder().decode(MixedProbe.Probe.self, from: Data("""
        {"start": 0, "end": 5, "speech": 5, "detected": "ja", "confidence": 0.99, "trusted": true}
        """.utf8))
        XCTAssertNil(probe.other)
        XCTAssertEqual(probe.detected, "ja")
    }
}
