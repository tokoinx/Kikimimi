import XCTest
@testable import KikimimiCore

/// 音から話している言語を決める (SpokenLanguageDecision) の試験。窓は手で作る (whisper は使わない)
final class SpokenLanguageDecisionTests: XCTestCase {
    private typealias D = SpokenLanguageDecision

    /// 窓を 1 つ作る (scores は (言語, 確率) を高い順に)
    private func window(_ scores: [(String, Double)], speech: Double = 10, at start: Double = 0) -> LanguageWindow {
        LanguageWindow(start: start, end: start + speech, speech: speech,
                       top: scores.map { LanguageScore(code: $0.0, probability: $0.1) })
    }

    private func decide(_ windows: [LanguageWindow], setting: String = "auto", speech: Double? = 60) -> LanguageAnalysis {
        D.decide(windows: windows, policy: D.policy(for: setting), setting: setting, speechSeconds: speech)
    }

    // MARK: 決まる

    func testThreeAgreeingWindowsAreSingle() {
        let a = decide((0..<3).map { window([("ko", 0.98), ("ja", 0.01)], at: Double($0) * 20) })
        XCTAssertEqual(a.outcome, .single)
        XCTAssertEqual(a.languages, ["ko"])
        XCTAssertEqual(a.reasons, ["MULTI_WINDOW_AGREEMENT"])
        XCTAssertEqual(a.scores.first?.code, "ko")
        XCTAssertEqual(a.scores.first?.probability ?? 0, 0.98, accuracy: 1e-9)
        XCTAssertNil(a.mismatch)
        XCTAssertEqual(a.windows.count, 3)
    }

    func testOneWindowNeedsAHigherScore() {
        let sure = decide([window([("ko", 0.9), ("ja", 0.05)])])
        XCTAssertEqual(sure.outcome, .single)
        XCTAssertEqual(sure.reasons, ["SINGLE_WINDOW"])
        let unsure = decide([window([("ko", 0.8), ("ja", 0.15)])])
        XCTAssertEqual(unsure.outcome, .uncertain)
        XCTAssertEqual(unsure.reasons, ["LOW_MARGIN"])
        XCTAssertEqual(unsure.languages, [])
    }

    func testAlternatingLanguagesAreMixed() {
        // 韓国語 (長い) と英語 (短い) が交代する
        let windows = [
            window([("ko", 0.95), ("en", 0.03)], speech: 20, at: 0),
            window([("en", 0.95), ("ko", 0.03)], speech: 10, at: 20),
            window([("ko", 0.95), ("en", 0.03)], speech: 20, at: 30),
            window([("en", 0.95), ("ko", 0.03)], speech: 10, at: 50)
        ]
        let a = decide(windows)
        XCTAssertEqual(a.outcome, .mixed)
        XCTAssertEqual(a.languages, ["ko", "en"])
        XCTAssertEqual(a.reasons, ["LANGUAGES_ALTERNATE"])
        XCTAssertEqual(a.decision.status, .selected)
        XCTAssertEqual(a.decision.selected, ["ko", "en"])
    }

    func testFewWindowsNeedOnlyOneStrongWindowEachForMixed() {
        let a = decide([window([("ko", 0.95)], at: 0), window([("en", 0.95)], at: 10)])
        XCTAssertEqual(a.outcome, .mixed)
        XCTAssertEqual(Set(a.languages), ["ko", "en"])
        // 窓が 4 つ以上なら、強い窓が 1 つだけの言語は数えない
        let four = decide([window([("ko", 0.95)], at: 0), window([("ko", 0.95)], at: 10),
                           window([("ko", 0.6), ("en", 0.3)], at: 20), window([("en", 0.95)], at: 30)])
        XCTAssertNotEqual(four.outcome, .mixed)
    }

    /// 混ざりの検査を、1 つに決まるかより先に行う (強い ja の窓が在れば、zh の点が高くても混ざり)
    func testMixedIsCheckedBeforeSingle() {
        let a = decide([window([("zh", 0.98), ("ja", 0.01)], speech: 15, at: 0),
                        window([("ja", 0.98), ("zh", 0.01)], speech: 15, at: 20),
                        window([("zh", 0.98), ("ja", 0.01)], speech: 23, at: 40)])
        XCTAssertEqual(a.outcome, .mixed)
        XCTAssertEqual(a.languages, ["zh", "ja"])
        // 窓が 4 つ以上なら、強い窓が 1 つだけの言語は混ざりに数えず、多い方に決まる
        let b = decide([window([("en", 0.98)], at: 0), window([("ja", 0.98)], at: 10),
                        window([("ja", 0.98)], at: 20), window([("ja", 0.98)], at: 30)])
        XCTAssertEqual(b.outcome, .single)
        XCTAssertEqual(b.languages, ["ja"])
    }

    /// 自動の設定で入れ替わっている時は、重みの多い方の言語で文字にする (固定・「日本語＋英語」は設定のまま)
    func testMixedUsesTheLargerLanguageOnlyForAuto() {
        let windows = [window([("ko", 0.95)], speech: 20, at: 0), window([("en", 0.95)], speech: 10, at: 20),
                       window([("ko", 0.95)], speech: 20, at: 30), window([("en", 0.95)], speech: 10, at: 50)]
        var auto = decide(windows)
        XCTAssertEqual(auto.outcome, .mixed)
        XCTAssertEqual(D.languageToUse(auto, setting: "auto"), "ko")
        auto.used = D.languageToUse(auto, setting: "auto")
        XCTAssertEqual(auto.nextStep, "TRANSCRIBE_AS:ko")
        XCTAssertEqual(D.languageToUse(decide(windows, setting: "ja"), setting: "ja"), "ja")
        XCTAssertEqual(D.languageToUse(decide(windows, setting: "ja+en"), setting: "ja+en"), "ja+en")
        // 形が正しくない・空の時は設定のまま
        var empty = auto
        empty.languages = []
        XCTAssertEqual(D.languageToUse(empty, setting: "auto"), "auto")
    }

    // MARK: 時間の予算

    func testNeedsMoreWindowsOnlyWhenTheFirstLooksForeign() {
        func s(_ code: String, _ p: Double) -> [LanguageScore] { [LanguageScore(code: code, probability: p)] }
        XCTAssertFalse(D.needsMoreWindows(first: s("ja", 0.99), setting: "ja", policy: .fixed))
        XCTAssertTrue(D.needsMoreWindows(first: s("ko", 0.95), setting: "ja", policy: .fixed))
        // 確率が strongMin 未満・同じ仲間・判定できなかった時は、残りを判定しない
        XCTAssertFalse(D.needsMoreWindows(first: s("ko", 0.70), setting: "ja", policy: .fixed))
        XCTAssertFalse(D.needsMoreWindows(first: s("ms", 0.99), setting: "id", policy: .fixed))
        XCTAssertFalse(D.needsMoreWindows(first: [], setting: "ja", policy: .fixed))
        // 「日本語＋英語」は 2 つとも自分の言語。自動はいつも残りも判定する
        XCTAssertFalse(D.needsMoreWindows(first: s("en", 0.99), setting: "ja+en", policy: .pair))
        XCTAssertTrue(D.needsMoreWindows(first: s("ko", 0.99), setting: "ja+en", policy: .pair))
        XCTAssertTrue(D.needsMoreWindows(first: s("ja", 0.99), setting: "auto", policy: .auto))
    }

    func testSampleRegions() {
        let regions = D.sampleRegions(duration: 3600)
        XCTAssertEqual(regions, [555..<645, 1755..<1845, 2955..<3045])
        for duration in [3600.0, 271, 280, 100, 30, 1] {
            let r = D.sampleRegions(duration: duration)
            XCTAssertFalse(r.isEmpty, "\(duration)")
            XCTAssertLessThanOrEqual(r.count, 3)
            for (k, region) in r.enumerated() {
                XCTAssertGreaterThanOrEqual(region.lowerBound, 0)
                XCTAssertLessThanOrEqual(region.upperBound, duration)
                if k > 0 { XCTAssertGreaterThanOrEqual(region.lowerBound, r[k - 1].upperBound, "\(duration)") }
            }
        }
        XCTAssertEqual(D.sampleRegions(duration: 0), [])
        XCTAssertEqual(SpokenLanguageRules.standard.shortRecordingSpeech, 150)
        XCTAssertEqual(SpokenLanguageRules.standard.sampledVADMinDuration, 270)
        XCTAssertEqual(SpokenLanguageRules.standard.sampledVADRegion, 90)
        XCTAssertEqual(SpokenLanguageRules.standard.maxWindows, 3)
    }

    func testShiftedChunk() {
        let c = SpeechChunk(range: 10..<50, spans: [10..<20, 30..<50])
        let s = D.shifted(c, by: 1000)
        XCTAssertEqual(s.range, 1010..<1050)
        XCTAssertEqual(s.spans, [1010..<1020, 1030..<1050])
        XCTAssertEqual(s.speechSamples, c.speechSamples)
    }

    // MARK: 決めきれない・発話が無い

    func testSmallMarginIsUncertain() {
        let a = decide((0..<3).map { window([("ja", 0.55), ("zh", 0.40)], at: Double($0) * 10) })
        XCTAssertEqual(a.outcome, .uncertain)
        XCTAssertEqual(a.reasons, ["LOW_MARGIN"])
        XCTAssertEqual(a.decision.status, .uncertain)
        XCTAssertEqual(a.decision.selected, [])
    }

    func testScatteredWindowsAreUncertain() {
        let a = decide([window([("ja", 0.9)], at: 0), window([("ko", 0.6)], at: 10), window([("zh", 0.6)], at: 20),
                        window([("en", 0.6)], at: 30), window([("ru", 0.6)], at: 40)])
        XCTAssertEqual(a.outcome, .uncertain)
        XCTAssertEqual(a.reasons, ["WINDOWS_DISAGREE"])
    }

    func testShortSpeechIsNoSpeech() {
        let a = decide([window([("ko", 0.99)])], speech: 0.5)
        XCTAssertEqual(a.outcome, .noSpeech)
        XCTAssertEqual(a.reasons, ["NO_SPEECH"])
        XCTAssertEqual(a.decision.status, .none)
        // 発話の長さが分からない時は、窓から決める
        XCTAssertEqual(decide([window([("ko", 0.99)])], speech: nil).outcome, .single)
    }

    func testNoUsableWindowsIsUncertain() {
        XCTAssertEqual(decide([], speech: 20).reasons, ["NO_WINDOWS"])
        let empty = decide([LanguageWindow(start: 0, end: 5, speech: 5, top: [])], speech: 20)
        XCTAssertEqual(empty.outcome, .uncertain)
        XCTAssertEqual(empty.reasons, ["NO_WINDOWS"])
    }

    // MARK: 食い違い

    func testFixedJapaneseButKoreanAudioIsAMismatch() {
        let a = decide((0..<3).map { window([("ko", 0.97), ("ja", 0.01)], at: Double($0) * 10) }, setting: "ja")
        XCTAssertEqual(a.policy, .fixed)
        XCTAssertEqual(a.outcome, .single)
        XCTAssertEqual(a.mismatch, "ko")
        XCTAssertEqual(a.nextStep, "NOTICE_MISMATCH")
        // 固定の言語の設定は、食い違っても変えない
        XCTAssertEqual(D.languageToUse(a, setting: "ja"), "ja")
    }

    func testNoMismatchForTheSameFamily() {
        let a = decide((0..<3).map { window([("ms", 0.97), ("id", 0.02)], at: Double($0) * 10) }, setting: "id")
        XCTAssertEqual(a.outcome, .single)
        XCTAssertNil(a.mismatch)
        XCTAssertTrue(D.sameFamily("zh", "yue"))
        XCTAssertTrue(D.sameFamily("gl", "pt"))
        XCTAssertFalse(D.sameFamily("es", "pt"))
    }

    func testNoMismatchWhileTheSettingLanguageStillScores() {
        let a = decide((0..<3).map { window([("ko", 0.86), ("ja", 0.12)], at: Double($0) * 10) }, setting: "ja")
        XCTAssertEqual(a.outcome, .single)
        XCTAssertNil(a.mismatch)
    }

    func testNoMismatchForShortSpeech() {
        let a = decide((0..<3).map { window([("ko", 0.97)], speech: 3, at: Double($0) * 10) }, setting: "ja")
        XCTAssertEqual(a.outcome, .single)
        XCTAssertNil(a.mismatch)
    }

    func testAutoNeverMismatchesAndUsesTheDecidedLanguage() {
        let a = decide((0..<3).map { window([("ko", 0.97)], at: Double($0) * 10) })
        XCTAssertNil(a.mismatch)
        XCTAssertEqual(D.languageToUse(a, setting: "auto"), "ko")
        // 決まらなければ、設定のまま
        let unsure = decide([window([("ko", 0.6)])])
        XCTAssertEqual(D.languageToUse(unsure, setting: "auto"), "auto")
    }

    func testPairMismatchesOnlyOutsideJapaneseAndEnglish() {
        let ko = decide((0..<3).map { window([("ko", 0.97)], at: Double($0) * 10) }, setting: "ja+en")
        XCTAssertEqual(ko.policy, .pair)
        XCTAssertEqual(ko.mismatch, "ko")
        XCTAssertEqual(D.languageToUse(ko, setting: "ja+en"), "ja+en")
        let en = decide((0..<3).map { window([("en", 0.97)], at: Double($0) * 10) }, setting: "ja+en")
        XCTAssertNil(en.mismatch)
    }

    // MARK: まとめ方

    func testWindowWeightIsCappedAtThirtySeconds() {
        let a = decide([window([("ja", 1.0)], speech: 90, at: 0), window([("ko", 1.0)], speech: 30, at: 90)])
        XCTAssertEqual(a.scores.first { $0.code == "ja" }?.probability ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(a.scores.first { $0.code == "ko" }?.probability ?? 0, 0.5, accuracy: 1e-9)
    }

    func testScoresAreCutToTheTopFive() {
        let codes = ["ko", "ja", "en", "zh", "ru", "de", "fr", "es"]
        let a = decide([window(codes.enumerated().map { ($0.element, 0.9 - Double($0.offset) * 0.1) })])
        XCTAssertEqual(a.scores.map(\.code), Array(codes.prefix(5)))
    }

    func testStoredWindowsAreCapped() {
        let windows = (0..<30).map { window([("ko", 0.99)], at: Double($0) * 10) }
        XCTAssertEqual(decide(windows).windows.count, D.maxStoredWindows)
    }

    func testPolicyForSetting() {
        XCTAssertEqual(D.policy(for: "auto"), .auto)
        XCTAssertEqual(D.policy(for: ""), .auto)
        XCTAssertEqual(D.policy(for: "ja"), .fixed)
        XCTAssertEqual(D.policy(for: "ja+en"), .pair)
    }

    func testDecisionMapping() {
        let notChecked = LanguageAnalysis.notChecked(setting: "zh", reason: "NO_VAD", provider: "whisper-lid:m")
        XCTAssertEqual(notChecked.decision.status, .unsupported)
        XCTAssertEqual(notChecked.decision.reasons, ["NO_VAD"])
        XCTAssertEqual(notChecked.nextStep, "KEEP_SETTING")
        var single = decide((0..<3).map { window([("ko", 0.97)], at: Double($0) * 10) })
        single.provider = "whisper-lid:m"
        single.elapsedMs = 42
        single.used = "ko"
        let d = single.decision
        XCTAssertEqual(d.kind, .spokenLanguage)
        XCTAssertEqual(d.status, .selected)
        XCTAssertEqual(d.selected, ["ko"])
        XCTAssertEqual(d.scoreKind, .rawModelProbability)
        XCTAssertNil(d.confidence)
        XCTAssertEqual(d.provider, "whisper-lid:m")
        XCTAssertEqual(d.elapsedMs, 42)
        XCTAssertEqual(single.nextStep, "TRANSCRIBE_AS:ko")
        XCTAssertEqual(DecisionValidator.check(d, candidates: nil), [])
    }

    func testSummaryFields() {
        var a = decide((0..<5).map { window([("ko", 0.98), ("ja", 0.01)], at: Double($0) * 10) }, speech: 28.4)
        a.used = "ko"
        a.elapsedMs = 2012
        XCTAssertEqual(a.summaryFields, "policy=auto outcome=single languages=ko used=ko mismatch=- windows=5"
                       + " speech=28.4s top=ko:0.98,ja:0.01 reasons=MULTI_WINDOW_AGREEMENT ms=2012")
    }

    // MARK: 窓の選び方

    private func chunk(_ startSeconds: Double, speech: Double) -> SpeechChunk {
        let a = Int(startSeconds * 16_000), b = a + Int(speech * 16_000)
        return SpeechChunk(range: a..<b, spans: [a..<b])
    }

    func testPickWindowsTakesTheLongestInEachGroup() {
        // 同じ長さなら、組 (0..<3・3..<6・6..<10) ごとに早い方
        let chunks = (0..<10).map { chunk(Double($0) * 10, speech: 5) }
        XCTAssertEqual(D.pickWindows(chunks, max: 3), [chunks[0], chunks[3], chunks[6]])
        // 25 秒の区切りが、5 秒の区切りに負けない (mix-ko-en で起きた事)
        let mixed = [chunk(0, speech: 5), chunk(10, speech: 25), chunk(40, speech: 23), chunk(70, speech: 9)]
        XCTAssertEqual(D.pickWindows(mixed, max: 3), [mixed[0], mixed[1], mixed[2]])
        XCTAssertEqual(D.pickWindows(mixed, max: 1), [mixed[1]])
        XCTAssertEqual(D.longest([chunk(0, speech: 4), chunk(10, speech: 4)]), chunk(0, speech: 4))
        XCTAssertEqual(D.pickWindows(Array(chunks.prefix(2)), max: 3), Array(chunks.prefix(2)))
        // 3 秒未満の区切りは使わない
        XCTAssertEqual(D.pickWindows([chunk(0, speech: 2), chunk(10, speech: 4)], max: 3), [chunk(10, speech: 4)])
    }

    func testPickWindowsFallsBackToTheLongestShortChunk() {
        XCTAssertEqual(D.pickWindows([chunk(0, speech: 1), chunk(5, speech: 2)], max: 3), [chunk(5, speech: 2)])
        // 発話の合計が 1 秒に届かなければ、選ばない
        XCTAssertEqual(D.pickWindows([chunk(0, speech: 0.3), chunk(5, speech: 0.4)], max: 3), [])
        XCTAssertEqual(D.pickWindows([], max: 3), [])
    }

    func testTopScoresAndEvenly() {
        let top = D.topScores([("ja", 0.2), ("ko", 0.7), ("en", 0.0005), ("zh", 0.1)])
        XCTAssertEqual(top.map(\.code), ["ko", "ja", "zh"])
        XCTAssertEqual(D.topScores((0..<20).map { ("l\($0)", 0.04) }).count, 8)
        let windows = (0..<10).map { window([("ko", 0.9)], at: Double(9 - $0) * 10) }
        let picked = D.evenly(windows, max: 3)
        XCTAssertEqual(picked.map(\.start), [10, 50, 80])
        XCTAssertEqual(D.evenly(windows, max: 20).count, 10)
    }

    // MARK: 保存

    func testAnalysisRoundTripsAndOldTranscriptsLoad() throws {
        var a = decide((0..<3).map { window([("ko", 0.97), ("ja", 0.01)], at: Double($0) * 10) }, setting: "ja")
        a.used = "ja"
        a.provider = "whisper-lid:ggml-large-v3-turbo-q5_0"
        a.elapsedMs = 400
        let back = try JSONDecoder().decode(LanguageAnalysis.self, from: JSONEncoder().encode(a))
        XCTAssertEqual(back, a)

        var t = Transcript(sourceName: "a", segments: [TranscriptSegment(start: 0, end: 1, text: "x")], language: "ja")
        t.languageAnalysis = a
        XCTAssertEqual(try JSONDecoder().decode(Transcript.self, from: JSONEncoder().encode(t)), t)

        // 前の版の document.json (languageAnalysis が無い) も読める。無い結果は、その項目を書かない
        let old = try JSONDecoder().decode(Transcript.self, from: Data("""
        {"sourceName": "a", "segments": [], "language": "ja", "duration": 3, "elapsed": 1}
        """.utf8))
        XCTAssertNil(old.languageAnalysis)
        XCTAssertEqual(old.language, "ja")
        let written = String(decoding: try LibraryStore.encoder().encode(old), as: UTF8.self)
        XCTAssertFalse(written.contains("languageAnalysis"))
    }

    func testBrokenAnalysisDoesNotBreakTheTranscript() throws {
        let broken = try JSONDecoder().decode(Transcript.self, from: Data("""
        {"sourceName": "a", "segments": [], "duration": 3, "elapsed": 1, "languageAnalysis": {"policy": "nope"}}
        """.utf8))
        XCTAssertNil(broken.languageAnalysis)
        XCTAssertEqual(broken.duration, 3)
    }
}
