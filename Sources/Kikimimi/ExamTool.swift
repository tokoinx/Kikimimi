import Foundation
import KikimimiCore
import KikimimiLLM

/// `Kikimimi --exam <standard-short|standard-full> [--rules-only | --model <model.gguf>] [--cpu]
///          [--report <結果.json>] [--baseline <前の結果.json>]`
///
/// 標準のテスト (アプリに入れた問題集 `BuiltInExams`) を、画面を出さずに走らせる。
/// 条件は、今の `--eval-llm` と同じ (`ExamConditions.evalDefaults`。利用者の設定・台帳・記憶を読まない・書かない)。
/// 走らせる口は、次の回の画面が呼ぶ物と同じ (`ExamRunner`)。`--report` に結果 (`ExamResult`) を書き、
/// `--baseline` が在れば、役目ごとの判定 (`ExamComparison`) を 1 行ずつ書く。終了コード: 悪くなった = 3、使い方の誤り = 2、
/// 失敗 = 1、ほかは 0
enum ExamTool {
    static func run(arguments args: [String]) -> Int32 {
        func value(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let rulesOnly = args.contains("--rules-only")
        let modelPath = value("--model").map(expand)
        guard let examID = value("--exam"), let exam = BuiltInExams.exam(id: examID),
              rulesOnly != (modelPath != nil) else {
            log("usage: Kikimimi --exam <\(BuiltInExams.ids.joined(separator: "|"))> (--rules-only | --model <model.gguf>) [--cpu]"
                + " [--report <out.json>] [--baseline <earlier report.json>]")
            return 2
        }
        if let modelPath, !FileManager.default.fileExists(atPath: modelPath) {
            log("EXAM FAILED: the model was not found: \(modelPath)")
            return 1
        }
        // 前の結果は、何かを書く前に読んでおく (--report と同じファイルでも、上書きする前の値と比べる)
        var baseline: ExamResult?
        if let path = value("--baseline") {
            do {
                baseline = try ExamResult.decoder().decode(ExamResult.self, from: Data(contentsOf: URL(fileURLWithPath: expand(path))))
            } catch {
                log("EXAM FAILED: could not read the baseline \(path): \(error.localizedDescription)")
                return 1
            }
        }
        let conditions = ExamConditions.evalDefaults
        let roles = rulesOnly ? exam.roles.filter { $0 == .audit } : exam.roles
        log("exam: \(exam.id) (fingerprint \(exam.fingerprint.prefix(12)))")
        for role in exam.roles {
            log("  \(role.rawValue): \(exam.cases(for: role)) cases, \(exam.lines(for: role)) lines, estimated "
                + String(format: "%.0f s", exam.estimatedSeconds(for: role))
                + (exam.isReferenceOnly(role) ? " (reference only: fewer than \(ExamTiming.referenceLineMinimum) lines)" : "")
                + (roles.contains(role) ? "" : " (skipped: --rules-only)"))
        }
        log("conditions: same as --eval-llm (no settings, learned corrections or translation memory)")
        do {
            var engine: LlamaEngine?
            if let modelPath {
                let started = Date()
                engine = try LlamaEngine(modelPath: modelPath,
                                         options: LlamaOptions(gpuLayers: args.contains("--cpu") ? 0 : -1, adapterPath: nil))
                log(String(format: "loaded %@ in %.1f s", engine?.modelDescription ?? "", Date().timeIntervalSince(started)))
            }
            let report: (ExamRunner.Progress) -> Void = { p in
                if p.casesDone % 5 == 0 || p.casesDone == p.casesTotal {
                    log("  \(p.role.rawValue) \(p.casesDone)/\(p.casesTotal) (lines \(p.linesDone)/\(p.linesTotal))")
                }
            }
            var audit: ExamAuditPart?
            if roles.contains(.audit) {
                audit = try ExamRunner.runAudit(exam, conditions: conditions, generator: engine,
                                                modelName: engine?.modelDescription, onProgress: report)
            }
            var translation: ExamTranslationPart?
            if let engine, roles.contains(.translation) {
                translation = try ExamRunner.runTranslation(exam, conditions: conditions, generator: engine, onProgress: report)
            }
            let result = ExamResult(exam: exam, conditions: conditions,
                                    model: modelPath.map { ($0 as NSString).lastPathComponent } ?? "(rules only)",
                                    audit: audit, translation: translation)
            for line in (audit?.details ?? []) + (translation?.details ?? []) { log("  " + line) }
            if let audit {
                log(audit.score.summary)
                log(String(format: "audit: %.1f s, %.2f s/line", audit.seconds,
                           audit.lineCount > 0 ? audit.seconds / Double(audit.lineCount) : 0))
            }
            if let translation {
                log(translation.score.summary)
                for line in LLMEval.translationTable(translation.byTarget) { log("  " + line) }
                log(String(format: "translation: %.1f s, %.2f s/line", translation.seconds,
                           translation.lineCount > 0 ? translation.seconds / Double(translation.lineCount) : 0))
            }
            log("headline: " + headline(result.headline))
            if let path = value("--report") {
                try ExamResult.encoder().encode(result).write(to: URL(fileURLWithPath: expand(path)), options: .atomic)
                log("report: \(path)")
            }
            guard let baseline else { return 0 }
            log("compared with \(baseline.model) (\(baseline.examID), \(ISO8601DateFormatter().string(from: baseline.date))):")
            var worse = false
            for c in ExamComparison.compare(before: baseline, after: result) {
                log("  \(c.role.rawValue): \(verdictText(c.verdict))")
                for change in c.changes {
                    log("    " + (change.target.map { "\($0): " } ?? "") + change.name + " "
                        + number(change.before) + " -> " + number(change.after) + (change.improved ? " (better)" : " (worse)"))
                }
                for line in c.lines {
                    log("    [\(line.caseID) \(line.lines.map { String($0 + 1) }.joined(separator: "-"))] "
                        + "\(line.before) -> \(line.after): \(line.source)")
                }
                if c.verdict == .worse { worse = true }
            }
            log(worse ? "RESULT: WORSE than the baseline" : "RESULT: not worse than the baseline")
            return worse ? 3 : 0
        } catch {
            log("EXAM FAILED: \(error.localizedDescription)")
            return 1
        }
    }

    static func verdictText(_ verdict: ExamVerdict) -> String {
        switch verdict {
        case .better: return "better"
        case .same: return "same"
        case .worse: return "worse"
        case .notComparable(let reason):
            switch reason {
            case .differentExam: return "not comparable (a different exam)"
            case .differentSize(let cb, let ca, let lb, let la):
                return "not comparable (cases \(cb) -> \(ca), lines \(lb) -> \(la))"
            case .missingBefore: return "not comparable (not in the baseline)"
            case .missingAfter: return "not comparable (not in this run)"
            }
        }
    }

    static func headline(_ h: ExamHeadline) -> String {
        var parts: [String] = []
        if let errors = h.auditErrorLines, let found = h.auditFound, let harmed = h.auditHarmed {
            parts.append("audit found \(found) of \(errors) lines to fix, harmed \(harmed)")
        }
        if let lines = h.translationLines, let passed = h.translationPassed {
            parts.append("translation passed the checks on \(passed) of \(lines) lines, chrF "
                         + (h.translationChrF.map { String(format: "%.2f", $0) } ?? "-"))
        }
        return parts.isEmpty ? "-" : parts.joined(separator: " | ")
    }

    private static func number(_ x: Double) -> String {
        x == x.rounded() ? String(Int(x)) : String(format: "%.2f", x)
    }

    private static func expand(_ path: String) -> String { (path as NSString).expandingTildeInPath }

    private static func log(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}
