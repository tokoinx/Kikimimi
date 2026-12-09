import Foundation
import KikimimiCore
import KikimimiWhisper

/// 文字起こしの判定 (混ざりの確かめ・話している言語・VAD なしのやり直し・文字にならなかった所) を、来歴 (`DecisionTraceLog`) に残す。
/// アプリ (AppModel.run) と診断 (`--selftest-whisper`・`--selftest-language`) の両方が、ここを通る。
/// 1 回の文字起こし (または 1 回の判定) につき 1 度だけ呼ぶ (2 重に残さない)。
/// target は対象の短い札 (結果の id の頭 8 字・"selftest-1" など)。**ファイルの名前・本文・音は入れない**
enum TranscriptionTrace {
    static func record(_ result: TranscriptionResult, target: String, log: DecisionTraceLog = .shared) {
        record(probe: result.output.probe, language: result.output.languageAnalysis, vadRetry: result.vadRetry,
               untranscribed: result.untranscribed, target: target, log: log)
    }

    /// untranscribed は、文字起こしをした時だけ渡す (言語の判定だけの診断は nil)
    static func record(probe: MixedProbe.Result?, language: LanguageAnalysis?, vadRetry: VADRetryReport?,
                       untranscribed: UntranscribedCheck? = nil, target: String, log: DecisionTraceLog = .shared) {
        if let probe {
            log.record(probe.decisionResult, target: target, next: probe.nextStep)
        }
        if let language {
            log.record(language.decision, target: target, next: language.nextStep)
        }
        if let r = vadRetry {
            log.record(VADDropCheck.decision(assessment: r.assessment, usedRetry: r.usedRetry, retryFailed: r.retryError != nil),
                       target: target, next: VADDropCheck.nextStep(usedRetry: r.usedRetry))
        }
        if let u = untranscribed {
            log.record(UntranscribedSpeech.decision(assessment: u.assessment, notAssessedReason: u.notAssessedReason,
                                                    elapsedMs: u.elapsedMs),
                       target: target, next: UntranscribedSpeech.nextStep(assessment: u.assessment))
        }
    }

    /// 来歴の中身を、古い順に `DECISION: …` の行にする (診断の終わりに出す)
    static func lines(_ log: DecisionTraceLog = .shared) -> [String] {
        log.entries().reversed().map(\.line)
    }
}
