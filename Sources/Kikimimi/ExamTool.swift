import Foundation
import KikimimiCore
import KikimimiLLM

/// `Kikimimi --exam <standard-short|standard-full> [--rules-only | --model <model.gguf>] [--cpu]
///          [--report <結果.json>] [--baseline <前の結果.json>]
///          [--roles <translation|audit>] [--instructions <文>] [--audit-instructions <文>] [--rule <訳す先>=<文>]…`
///
/// 標準のテスト (アプリに入れた問題集 `BuiltInExams`) を、画面を出さずに走らせる。
/// 条件は、今の `--eval-llm` と同じ (`ExamConditions.evalDefaults`。利用者の設定・台帳・記憶を読まない・書かない)。
/// 走らせる口は、次の回の画面が呼ぶ物と同じ (`ExamRunner`)。`--report` に結果 (`ExamResult`) を書き、
/// `--baseline` が在れば、役目ごとの判定 (`ExamComparison`) を 1 行ずつ書く。終了コード: 悪くなった = 3、使い方の誤り = 2、
/// 失敗 = 1、ほかは 0。
///
/// 条件を渡す口 (依頼の文を測るため): `--roles` はその役目だけを走らせる。`--instructions`・`--audit-instructions` は
/// メモリ (翻訳・監査) の文、`--rule <訳す先>=<文>` (何度でも) は覚えた決まり (この時は、覚えた訳を使う、を入にする)。
/// どれかを渡すと、条件はモデルの状態の形 (`ExamConditions(state:)`) で作る (語彙のヒント・台帳・記憶の文は空)。
/// 何も渡さない時は、今までと同じ (`evalDefaults`)
enum ExamTool {
    /// 値を何度でも取る引数 (`--rule`)
    static func values(_ name: String, in args: [String]) -> [String] {
        args.indices.filter { args[$0] == name && $0 + 1 < args.count }.map { args[$0 + 1] }
    }

    /// 渡した条件から、テストの条件を作る (何も渡さない時は nil = `evalDefaults`)
    static func conditions(instructions: String?, auditInstructions: String?, rules: [(target: String, text: String)])
        -> ExamConditions? {
        guard instructions != nil || auditInstructions != nil || !rules.isEmpty else { return nil }
        var memory = TranslationMemory()
        for rule in rules { memory.setRule(text: rule.text, target: rule.target) }
        let state = ModelState(settings: [.initialPrompt: .string(""), .useLedger: .bool(false),
                                          .auditContextCheck: .bool(true),
                                          .auditInstructions: .string(auditInstructions ?? ""),
                                          .translationInstructions: .string(instructions ?? ""),
                                          .reuseTranslationMemory: .bool(!rules.isEmpty)],
                               memory: memory)
        return ExamConditions(state: state)
    }

    /// 訳す先ごとの、前の結果と違った行の数 (同じ問題・同じ行で、訳が違う物。訳せなかった行も 1 つの訳として比べる)
    static func differingLines(before: ExamTranslationPart, after: ExamTranslationPart) -> [String: (differ: Int, of: Int)] {
        func key(_ l: TranslationLineOutcome) -> String { l.caseID + "|" + l.lines.map(String.init).joined(separator: ",") }
        var old: [String: TranslationLineOutcome] = [:]
        for l in before.lines { old[key(l)] = l }
        var out: [String: (differ: Int, of: Int)] = [:]
        for l in after.lines {
            var cell = out[l.target] ?? (0, 0)
            cell.of += 1
            if old[key(l)]?.output != l.output || old[key(l)] == nil { cell.differ += 1 }
            out[l.target] = cell
        }
        return out
    }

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
                + " [--report <out.json>] [--baseline <earlier report.json>] [--roles <translation|audit>]"
                + " [--instructions <text>] [--audit-instructions <text>] [--rule <target>=<text>]...")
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
        var rules: [(target: String, text: String)] = []
        for raw in values("--rule", in: args) {
            guard let eq = raw.firstIndex(of: "="), !raw[..<eq].isEmpty, !raw[raw.index(after: eq)...].isEmpty else {
                log("usage: --rule <target>=<text> (for example --rule en=Use the plain form.)")
                return 2
            }
            // 訳す先は、訳せる言語のコードだけ (fr-FR は fr にそろえる。知らないコードは、既定の言語に寄せずに断る)
            let code = String(raw[..<eq])
            let text = String(raw[raw.index(after: eq)...])
            guard let target = TranslationTarget.known(code) else {
                log("EXAM FAILED: --rule: unknown target \(code) (known: " + TranslationTarget.all.joined(separator: ", ") + ")")
                return 2
            }
            var check = TranslationMemory()
            for r in rules { check.setRule(text: r.text, target: r.target) }
            if case .failure(let reason) = check.setRule(text: text, target: target) {
                log("EXAM FAILED: --rule \(target): the rule was not added (\(reason))")
                return 2
            }
            rules.append((target, text))
        }
        let given = conditions(instructions: value("--instructions"), auditInstructions: value("--audit-instructions"),
                               rules: rules)
        let conditions = given ?? ExamConditions.evalDefaults
        var roles = rulesOnly ? exam.roles.filter { $0 == .audit } : exam.roles
        if let only = value("--roles") {
            guard let role = exam.roles.first(where: { $0.rawValue == only }) else {
                log("usage: --roles <\(exam.roles.map(\.rawValue).joined(separator: "|"))>")
                return 2
            }
            roles = roles.filter { $0 == role }
        }
        log("exam: \(exam.id) (fingerprint \(exam.fingerprint.prefix(12)))")
        for role in exam.roles {
            log("  \(role.rawValue): \(exam.cases(for: role)) cases, \(exam.lines(for: role)) lines, estimated "
                + String(format: "%.0f s", exam.estimatedSeconds(for: role))
                + (exam.isReferenceOnly(role) ? " (reference only: fewer than \(ExamTiming.referenceLineMinimum) lines)" : "")
                + (roles.contains(role) ? "" : (rulesOnly ? " (skipped: --rules-only)" : " (skipped: --roles)")))
        }
        if given != nil {
            log("conditions: no settings, learned corrections or remembered translations, plus:")
            if let text = value("--instructions") { log("  translation memory: \(text)") }
            if let text = value("--audit-instructions") { log("  audit memory: \(text)") }
            for rule in rules { log("  learned rule (\(rule.target)): \(rule.text)") }
        } else {
            log("conditions: same as --eval-llm (no settings, learned corrections or translation memory)")
        }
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
            if let before = baseline.translation, let after = translation {
                let differ = differingLines(before: before, after: after)
                log("  translation lines that differ from the baseline, by target:")
                for target in differ.keys.sorted() {
                    if let cell = differ[target] { log("    \(target): \(cell.differ) of \(cell.of)") }
                }
            }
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
