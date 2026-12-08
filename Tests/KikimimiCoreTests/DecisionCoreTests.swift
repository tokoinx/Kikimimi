import XCTest
@testable import KikimimiCore

/// 判定の結果の形を確かめる (DecisionValidator) の試験
final class DecisionValidatorTests: XCTestCase {
    private func result(_ status: DecisionResult.Status, selected: [String] = [], scores: [(String, Double)] = [],
                        kind: DecisionScoreKind = .rawModelProbability, confidence: Double? = nil) -> DecisionResult {
        DecisionResult(kind: .spokenLanguage, status: status, selected: selected,
                       scores: scores.map { DecisionScore(id: $0.0, value: $0.1) }, scoreKind: kind,
                       confidence: confidence, provider: "test")
    }

    func testAWellFormedResultHasNoProblems() {
        let r = result(.selected, selected: ["ko"], scores: [("ko", 0.9), ("ja", 0.1)])
        XCTAssertEqual(DecisionValidator.check(r, candidates: nil), [])
        XCTAssertEqual(DecisionValidator.check(r, candidates: ["ko", "ja", "en"]), [])
        XCTAssertEqual(DecisionValidator.check(result(.uncertain), candidates: nil), [])
    }

    func testUnknownAndDuplicateIDs() {
        let r = result(.selected, selected: ["ko", "ko"], scores: [("ko", 0.9), ("xx", 0.1), ("xx", 0.0)])
        let problems = DecisionValidator.check(r, candidates: ["ko", "ja"])
        XCTAssertTrue(problems.contains(.unknownID("xx")))
        XCTAssertTrue(problems.contains(.duplicateID("ko")))
        XCTAssertTrue(problems.contains(.duplicateID("xx")))
        XCTAssertFalse(problems.contains(.unknownID("ko")))
        // 同じ問題は 1 度だけ
        XCTAssertEqual(problems.filter { $0 == .unknownID("xx") }.count, 1)
    }

    func testNotFiniteAndOutOfRange() {
        let r = result(.uncertain, scores: [("a", .nan), ("b", .infinity), ("c", 1.5), ("d", -0.1)], confidence: 2)
        let problems = DecisionValidator.check(r, candidates: nil)
        XCTAssertEqual(Set(problems), [.notFinite("a"), .notFinite("b"), .outOfRange("c"), .outOfRange("d"),
                                       .outOfRange("confidence")])
        // 確率でない点は、0…1 の外でもよい (数でない値は、どの種類でも問題)
        let rule = result(.none, scores: [("evidence", 5), ("x", .nan)], kind: .rule)
        XCTAssertEqual(DecisionValidator.check(rule, candidates: nil), [.notFinite("x")])
    }

    func testSelectionMustMatchTheStatus() {
        XCTAssertEqual(DecisionValidator.check(result(.selected), candidates: nil), [.selectedEmpty])
        XCTAssertEqual(DecisionValidator.check(result(.uncertain, selected: ["ko"]), candidates: nil), [.unexpectedSelection])
        XCTAssertEqual(DecisionValidator.code(.unknownID("x")), "UNKNOWN_ID:x")
    }

    /// 形の正しくない言語の判定は、使う側で「決めきれない」と同じに扱う (設定の言語のまま)
    func testInvalidAnalysisIsTreatedAsUncertain() {
        let bad = LanguageAnalysis(policy: .auto, setting: "auto", outcome: .single, languages: ["ko"],
                                   scores: [LanguageScore(code: "ko", probability: 1.7)])
        XCTAssertFalse(DecisionValidator.check(bad.decision, candidates: nil).isEmpty)
        XCTAssertEqual(SpokenLanguageDecision.languageToUse(bad, setting: "auto"), "auto")
    }
}

/// 判定の来歴 (DecisionTraceLog) と、今の決まりの写し (混ざりの確かめ・VAD なしのやり直し) の試験
final class DecisionTraceLogTests: XCTestCase {
    private func entry(_ n: Int) -> DecisionResult {
        DecisionResult(kind: .spokenLanguage, status: .selected, selected: ["l\(n)"], provider: "test", elapsedMs: n)
    }

    func testKeepsTheNewestThreeHundred() {
        let log = DecisionTraceLog()
        XCTAssertEqual(log.capacity, 300)
        for n in 0..<305 { log.record(entry(n), target: "t\(n)", next: "KEEP_SETTING") }
        let entries = log.entries()
        XCTAssertEqual(entries.count, 300)
        XCTAssertEqual(entries.first?.target, "t304")
        XCTAssertEqual(entries.last?.target, "t5")
        log.clear()
        XCTAssertEqual(log.entries(), [])
    }

    func testConcurrentWritesDoNotBreakIt() {
        let log = DecisionTraceLog(capacity: 50)
        DispatchQueue.concurrentPerform(iterations: 2000) { n in
            log.record(entry(n), target: "t\(n)", next: "X")
            if n % 10 == 0 { _ = log.entries() }
        }
        let entries = log.entries()
        XCTAssertEqual(entries.count, 50)
        XCTAssertEqual(Set(entries.map(\.target)).count, 50)
    }

    func testLine() {
        let e = DecisionTraceEntry(result: entry(7), target: "selftest-1", next: "TRANSCRIBE_AS:l7")
        XCTAssertEqual(e.line, "DECISION: kind=spokenLanguage status=selected selected=l7 provider=test ms=7"
                       + " next=TRANSCRIBE_AS:l7 target=selftest-1")
        let bad = DecisionTraceEntry(result: DecisionResult(kind: .vadRetry, status: .selected, provider: "p"),
                                     target: "t", next: "X")
        XCTAssertTrue(bad.line.hasSuffix(" problems=SELECTED_EMPTY"))
    }

    func testMixedProbeAndVADRetryAreCopiedWithoutChangingThem() {
        let mixed = MixedProbe.Result(decision: .mixed, probeableChunks: 10, probes: [], trusted: [:], majority: "ja",
                                      detectedCount: 8, evidence: 3, candidates: ["ja", "en"])
        let d = mixed.decisionResult
        XCTAssertEqual(d.kind, .mixedLanguage)
        XCTAssertEqual(d.status, .selected)
        XCTAssertEqual(d.selected, ["ja", "en"])
        XCTAssertEqual(d.provider, "rule:mixed-probe")
        XCTAssertEqual(d.scoreKind, .rule)
        XCTAssertEqual(mixed.nextStep, "TRANSCRIBE_AS:ja+en")
        XCTAssertEqual(DecisionValidator.check(d, candidates: nil), [])
        var plain = mixed
        plain.decision = .notMixed
        plain.candidates = []
        XCTAssertEqual(plain.decisionResult.status, .none)
        XCTAssertEqual(plain.decisionResult.selected, [])
        XCTAssertEqual(plain.nextStep, "KEEP_SETTING")
        plain.decision = .skippedNoVAD
        XCTAssertEqual(plain.decisionResult.status, .unsupported)

        let a = VADDropCheck.Assessment(totalSeconds: 60, keptSeconds: 10, loudDroppedSeconds: 30, looksDropped: true)
        let v = VADDropCheck.decision(assessment: a, usedRetry: true, retryFailed: false)
        XCTAssertEqual(v.kind, .vadRetry)
        XCTAssertEqual(v.selected, ["withoutVAD"])
        XCTAssertEqual(v.provider, "rule:vad-drop")
        XCTAssertEqual(v.reasons, ["LOOKS_DROPPED"])
        XCTAssertEqual(VADDropCheck.nextStep(usedRetry: true), "USE_RETRY")
        XCTAssertEqual(VADDropCheck.decision(assessment: a, usedRetry: false, retryFailed: true).reasons,
                       ["LOOKS_DROPPED", "RETRY_FAILED"])
        XCTAssertEqual(DecisionValidator.check(v, candidates: nil), [])
    }
}
