import Foundation

// 今の決まり (混ざりの確かめ・VAD なしのやり直し・文字にならなかった所) の結果を、判定の共通の型に写す。
// **決まりの動きは変えない (写して残すだけ)。**

extension MixedProbe.Result {
    /// 共通の型への写し (provider は "rule:mixed-probe")。
    /// (`decision` は、もう確かめた結果 (MixedProbe.Decision) の名前なので、別の名前にしてある)
    public var decisionResult: DecisionResult {
        let status: DecisionResult.Status
        var reasons: [String]
        switch decision {
        case .mixed:
            status = .selected
            reasons = ["OTHER_LANGUAGE_EVIDENCE"]
        case .notMixed:
            status = .none
            reasons = [detectedCount == 0 ? "NO_JA_EN_DETECTED" : "NOT_MIXED"]
        case .skippedNoVAD:
            status = .unsupported
            reasons = ["NO_VAD"]
        case .skippedTooShort:
            status = .unsupported
            reasons = ["TOO_SHORT"]
        }
        // 日本語でも英語でもないと見て、証に数えなかった区切り (3.4)
        let others = probes.filter { $0.other != nil }.count
        if others > 0 { reasons.append("OTHER_LANGUAGE_CHUNKS") }
        // 初めの段だけで止めた (選んだ区切りの全部は判定しなかった)
        if stoppedEarly { reasons.append("FIRST_STAGE_ONLY") }
        let scores = [
            DecisionScore(id: "evidence", value: Double(evidence)),
            DecisionScore(id: "detected", value: Double(detectedCount)),
            DecisionScore(id: "probes", value: Double(probes.count)),
            DecisionScore(id: "probeable", value: Double(probeableChunks)),
            DecisionScore(id: "otherLanguage", value: Double(others)),
            DecisionScore(id: "selected", value: Double(selectedChunks ?? probes.count))
        ]
        return DecisionResult(kind: .mixedLanguage, status: status,
                              selected: status == .selected ? candidates : [],
                              scores: scores, scoreKind: .rule, reasons: reasons, provider: "rule:mixed-probe")
    }

    /// 来歴に残す「次にした事」の符号
    public var nextStep: String {
        isMixed ? "TRANSCRIBE_AS:" + candidates.joined(separator: "+") : "KEEP_SETTING"
    }
}

extension VADDropCheck {
    /// VAD なしでやり直した時の判定を、共通の型に写す (provider は "rule:vad-drop")。
    /// selected は採った方 ("withoutVAD" か "withVAD")
    public static func decision(assessment: Assessment, usedRetry: Bool, retryFailed: Bool) -> DecisionResult {
        var reasons = assessment.looksDropped ? ["LOOKS_DROPPED"] : ["NOT_DROPPED"]
        if retryFailed { reasons.append("RETRY_FAILED") }
        return DecisionResult(kind: .vadRetry, status: .selected, selected: [usedRetry ? "withoutVAD" : "withVAD"],
                              scores: [DecisionScore(id: "totalSeconds", value: assessment.totalSeconds),
                                       DecisionScore(id: "keptSeconds", value: assessment.keptSeconds),
                                       DecisionScore(id: "loudDroppedSeconds", value: assessment.loudDroppedSeconds)],
                              scoreKind: .rule, reasons: reasons, provider: "rule:vad-drop")
    }

    /// 来歴に残す「次にした事」の符号
    public static func nextStep(usedRetry: Bool) -> String {
        usedRetry ? "USE_RETRY" : "KEEP_FIRST"
    }
}

extension UntranscribedSpeech {
    /// 文字にならなかった所を数えた結果を、共通の型に写す (provider は "rule:untranscribed-speech")。
    /// 知らせる時は selected が ["notice"]。数えられなかった時 (assessment が nil) は unsupported で、理由は notAssessedReason
    public static func decision(assessment: Assessment?, notAssessedReason: String?, elapsedMs: Int) -> DecisionResult {
        guard let a = assessment else {
            return DecisionResult(kind: .untranscribedSpeech, status: .unsupported, scoreKind: .rule,
                                  reasons: [notAssessedReason ?? "NOT_ASSESSED"], provider: "rule:untranscribed-speech",
                                  elapsedMs: elapsedMs)
        }
        let scores = [
            DecisionScore(id: "speechSeconds", value: a.speechSeconds),
            DecisionScore(id: "uncoveredSeconds", value: a.uncoveredSeconds),
            DecisionScore(id: "holeSeconds", value: a.holeSeconds),
            DecisionScore(id: "holeCount", value: Double(a.holes.count)),
            DecisionScore(id: "limitSeconds", value: a.limitSeconds)
        ]
        let status: DecisionResult.Status
        let reason: String
        if a.shouldNotify {
            status = .selected
            reason = "HOLES_OVER_LIMIT"
        } else {
            status = .none
            reason = a.holes.isEmpty ? "NO_HOLES" : "HOLES_UNDER_LIMIT"
        }
        return DecisionResult(kind: .untranscribedSpeech, status: status, selected: a.shouldNotify ? ["notice"] : [],
                              scores: scores, scoreKind: .rule, reasons: [reason], provider: "rule:untranscribed-speech",
                              elapsedMs: elapsedMs)
    }

    /// 来歴に残す「次にした事」の符号
    public static func nextStep(assessment: Assessment?) -> String {
        assessment?.shouldNotify == true ? "NOTICE_UNTRANSCRIBED" : "NO_NOTICE"
    }
}
