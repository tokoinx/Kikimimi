import Foundation
import KikimimiCore
import KikimimiLLM

/// `Kikimimi --improve <model.gguf> (--pairs <組の一覧.json> | --memory <translation-memory.json>)
///          [--instructions <今のメモリ (翻訳) の文>] [--language <画面の言語のコード。既定 ja>]
///          [--no-measure] [--llm-rules [--prompt-version 1|2|3]] [--show-prompt] [--report <結果.json>]
///          [--work <作業用のフォルダー>] [--cpu]`
///
/// 自己改善のコア (`ImprovementRunner`) を、本物の LLM で 1 回走らせ、出来ばえを人が読む道具 (画面は出さない)。
/// `--pairs` は、読みやすい一覧 (source・sourceLanguage・target・machine・person) から訳の記憶を組み立てる
/// (日付は決まった時刻から 1 分ずつ。取り分けは、いつもの決まりで付く)。`--memory` は、訳の記憶のファイルを、
/// アプリと同じ読み方で読むだけ (読めないファイルを、よけて空として読む口は使わない。読めなければ失敗)。
/// 依頼の文と LLM の生の答えは、`--show-prompt` の時だけ印刷し、報告のファイルにも入れる。
/// 既定では、LLM に決まりを書かせない (見つける仕組みと訳語だけ)。`--llm-rules` は試し用で、付けた時だけ書かせる。
/// `--prompt-version` は、決まりを書かせる依頼の版 (既定は `ImprovementPrompt.defaultVersion`。`--llm-rules` の時だけ渡せる)。
/// 状態は、既定の設定 + 渡したメモリ + 組み立てた記憶 (覚えた訳を使う設定は入)。問題集は、取り分けた物から作る
/// 「自分の問題集」と、標準・短い (翻訳だけ)。
/// 書くのは `--report` と `--work` (案と、案のテストの結果の置き場。無ければ一時のフォルダーを作り、終わりに場所を印刷する) だけ。
/// 利用者の本物の置き場 (`~/Library/Application Support/Kikimimi/`) には書かない。
/// 終了コード: 0 = 走り切った (案が 0 個でも 0)。1 = 引数や読み込みの失敗・LLM の失敗。
/// 2 = 使い方の誤り (`--llm-rules` なしの `--prompt-version`・`--report` か `--work` がアプリの置き場の中)
enum ImproveTool {
    static func run(arguments args: [String]) -> Int32 {
        let usage = "usage: Kikimimi --improve <model.gguf> (--pairs <pairs.json> | --memory <translation-memory.json>)"
            + " [--instructions <text>] [--language <code, default ja>] [--no-measure] [--llm-rules"
            + " [--prompt-version 1|2|3]] [--show-prompt] [--report <out.json>] [--work <folder>] [--cpu]"
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let modelPath = value("--improve").map(expand) ?? ""
        let pairsPath = value("--pairs").map(expand)
        let memoryPath = value("--memory").map(expand)
        guard !modelPath.isEmpty, (pairsPath == nil) != (memoryPath == nil) else {
            log(usage)
            return 1
        }
        guard FileManager.default.fileExists(atPath: modelPath) else {
            log("IMPROVE FAILED: the model was not found: \(modelPath)")
            return 1
        }
        let code = value("--language") ?? "ja"
        guard let language = UILanguage(rawValue: code) else {
            log("IMPROVE FAILED: unknown language code \(code) (known: "
                + UILanguage.allCases.map(\.rawValue).joined(separator: ", ") + ")")
            return 1
        }
        // LLM に決まりを書かせるのは、--llm-rules の時だけ (試し用)。版は、その時だけ渡せる
        let llmRules = args.contains("--llm-rules")
        if !llmRules, args.contains("--prompt-version") {
            log("IMPROVE FAILED: --prompt-version needs --llm-rules")
            log(usage)
            return 2
        }
        let versionText = value("--prompt-version") ?? String(ImprovementPrompt.defaultVersion.rawValue)
        guard let promptVersion = Int(versionText).flatMap(ImprovementPromptVersion.init(rawValue:)) else {
            log("IMPROVE FAILED: --prompt-version must be 1, 2 or 3 (got \(versionText))")
            return 1
        }
        // 記憶 (読むだけ)
        let memory: TranslationMemory
        do {
            if let pairsPath {
                let samples = try ImprovementSample.decodeList(Data(contentsOf: URL(fileURLWithPath: pairsPath)))
                memory = ImprovementSample.memory(samples, start: ImprovementSample.fixedStart)
                log("pairs: \(samples.count) from \(pairsPath)")
            } else {
                // アプリの読み方 (`TranslationMemory.load`) と同じ。読めない時は、空として読まずに失敗にする
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                memory = try JSONInput.decode(TranslationMemory.self,
                                              from: Data(contentsOf: URL(fileURLWithPath: memoryPath ?? "")), with: decoder)
                log("memory: \(memoryPath ?? "") (read only)")
            }
        } catch {
            log("IMPROVE FAILED: could not read the pairs or the memory: \(error.localizedDescription)")
            return 1
        }
        let instructions = value("--instructions") ?? ""
        let modelName = (modelPath as NSString).lastPathComponent
        let size = ((try? FileManager.default.attributesOfItem(atPath: modelPath))?[.size] as? NSNumber)?.int64Value ?? 0
        let state = ModelState(settings: [.reuseTranslationMemory: .bool(true), .translationInstructions: .string(instructions)],
                               memory: memory, base: BaseModels(llm: ModelFileReference(fileName: modelName, size: size)))
        let own = OwnExamBuilder.build(ledger: CorrectionLedger(), memory: memory, cleanLines: [])
        let standard = ExamSet(id: BuiltInExams.shortID + "-translation", translation: BuiltInExams.standardShort.translation)
        let exams = (own.translation.isEmpty ? [] : [own]) + [standard]
        // 置き場 (作業用のフォルダーの中だけ)
        let work: URL
        if let path = value("--work") {
            work = URL(fileURLWithPath: expand(path))
        } else {
            work = FileManager.default.temporaryDirectory.appendingPathComponent("kikimimi-improve-" + UUID().uuidString.lowercased())
        }
        // リンクをたどった先で比べる (リンクを通して、アプリの置き場に書かないように)。--report も同じ
        if ToolPaths.isInsideAppFolder(work.path) {
            log("IMPROVE FAILED: --work must not be inside the app's own folder (\(ToolPaths.appFolder))")
            return 2
        }
        if let path = value("--report"), ToolPaths.isInsideAppFolder(expand(path)) {
            log("IMPROVE FAILED: --report must not be inside the app's own folder (\(ToolPaths.appFolder))")
            return 2
        }
        let proposals = ImprovementProposalStore(directory: work.appendingPathComponent("proposals"))
        let results = ExamResultStore(directory: work.appendingPathComponent("results"))

        log("IMPROVE: model \(modelName) (\(size) bytes)")
        log("IMPROVE: memory \(memory.sentences.count) sentences, \(memory.sentences.filter(\.heldOut).count) held out, "
            + "\(memory.terms.count) terms; instructions \(UserInstructions.cleaned(instructions)?.count ?? 0) characters")
        log("IMPROVE: rule language \(language.rawValue); measure \(args.contains("--no-measure") ? "no" : "yes");"
            + " LLM rules " + (llmRules ? "yes (prompt version \(promptVersion.rawValue))" : "no"))
        for exam in exams {
            log("IMPROVE: exam \(exam.id): \(exam.cases(for: .translation)) cases, \(exam.lines(for: .translation)) lines"
                + " (fingerprint \(exam.fingerprint.prefix(12)))")
        }
        if case .success(let m) = ImprovementMaterial.select(from: memory) {
            // 幅で見積もる: 案が 0 の時から、出うる案の数の上限 (見つけた物 + LLM の決まり 2 つ + 訳語 3 つ) まで
            let rules = StyleDetector.applicable(to: m.target).count + (llmRules ? ImprovementPrompt.llmRuleLimit : 0)
            let range = ImprovementRunner.estimatedRange(materialLines: m.entries.count, maxRules: rules,
                                                         maxTerms: ImprovementTerms.maxProposals, target: m.target,
                                                         exams: exams, modelBytes: size, measured: nil)
            log(String(format: "IMPROVE: estimate %.0f-%.0f s (0 proposals to %d rules and %d terms)",
                       range.lowerBound, range.upperBound, rules, ImprovementTerms.maxProposals))
        }
        do {
            let started = Date()
            let engine = try LlamaEngine(modelPath: modelPath,
                                         options: LlamaOptions(gpuLayers: args.contains("--cpu") ? 0 : -1, adapterPath: nil))
            log(String(format: "IMPROVE: loaded %@ in %.1f s", engine.modelDescription, Date().timeIntervalSince(started)))
            let request = ImprovementRequest(state: state, exams: exams, language: language, generator: engine,
                                             modelName: modelName, proposals: proposals, results: results,
                                             measure: !args.contains("--no-measure"), date: Date(),
                                             promptVersion: promptVersion, llmRules: llmRules)
            var lastStage: ImprovementStage?
            var lastIndex: Int?
            var lastLines = -1
            let run = try ImprovementRunner.run(request, onProgress: { p in
                if p.stage == .planned {
                    log(String(format: "IMPROVE: planned: %d proposals, about %.0f s more", p.plannedProposals ?? 0,
                               p.remainingSeconds ?? 0))
                    return
                }
                if p.stage != lastStage || p.proposalIndex != lastIndex {
                    lastStage = p.stage
                    lastIndex = p.proposalIndex
                    lastLines = -1
                    log("IMPROVE: stage \(p.stage.rawValue)"
                        + (p.proposalIndex.map { " \($0)/\(p.proposalCount ?? 0)" } ?? ""))
                }
                if p.linesTotal > 0, p.linesDone != lastLines, p.linesDone % 10 == 0 || p.linesDone == p.linesTotal {
                    lastLines = p.linesDone
                    log("IMPROVE:   lines \(p.linesDone)/\(p.linesTotal)")
                }
            })
            let showPrompt = args.contains("--show-prompt")
            report(run, showPrompt: showPrompt)
            if let path = value("--report") {
                // 依頼の文と生の答えは、--show-prompt の時だけ残す
                var kept = run
                if !showPrompt {
                    kept.ruleSystem = nil
                    kept.ruleUser = nil
                    kept.rawAnswer = nil
                }
                try ImprovementProposal.encoder().encode(kept).write(to: URL(fileURLWithPath: expand(path)), options: .atomic)
                log("IMPROVE: report \(path)")
            }
            log("IMPROVE: work folder \(work.path)")
            log(String(format: "IMPROVE: done in %.1f s", Date().timeIntervalSince(started)))
            return 0
        } catch {
            log("IMPROVE FAILED: \(error.localizedDescription)")
            // 途中で失敗しても、測り終えて置き場に残った案の一覧を出す
            let saved = proposals.list()
            log("IMPROVE: proposals saved before the failure: \(saved.proposals.count)"
                + (saved.setAside > 0 ? " (\(saved.setAside) unreadable files set aside)" : ""))
            for p in saved.proposals { log("IMPROVE:   " + title(p) + " (\(p.measurements.count) measurements)") }
            log("IMPROVE: work folder \(work.path)")
            return 1
        }
    }

    /// 案の 1 行の名前
    static func title(_ p: ImprovementProposal) -> String {
        switch p.kind {
        case .translationRule:
            return "[rule] \(p.rule ?? "") (\(p.target))"
        case .term:
            let t = p.term
            return "[term] \(t?.source ?? "") => \(t?.translation ?? "") (\(p.target))"
                + (t?.replacing.map { " replacing \($0)" } ?? "")
        }
    }

    /// 結果を印刷する (英語。行の頭に IMPROVE:)
    static func report(_ run: ImprovementRun, showPrompt: Bool) {
        log("IMPROVE: target \(run.target ?? "-"); material used \(run.materialUsed) of \(run.materialAvailable)"
            + " (memory \(run.materialTotal), held out and excluded \(run.heldOutExcluded))")
        log("IMPROVE: retranslated pairs that differ from the person's translation: \(run.retranslated.count);"
            + " lines without a translation: \(run.untranslatedLines)")
        for (i, p) in run.retranslated.enumerated() {
            log(String(format: "IMPROVE:   [%d] closeness %.1f", i + 1, p.closeness))
            log("IMPROVE:     source:  \(p.source)")
            log("IMPROVE:     machine: \(p.machine)")
            log("IMPROVE:     person:  \(p.person)")
        }
        log("IMPROVE: pairs shown to the LLM: \(run.shownPairs.count)")
        if showPrompt, let system = run.ruleSystem, let user = run.ruleUser {
            log("IMPROVE: --- rule prompt (system) ---")
            for line in system.components(separatedBy: "\n") { log("IMPROVE: | " + line) }
            log("IMPROVE: --- rule prompt (user) ---")
            for line in user.components(separatedBy: "\n") { log("IMPROVE: | " + line) }
            log("IMPROVE: --- grammar ---")
            let version = run.promptVersion.flatMap(ImprovementPromptVersion.init(rawValue:)) ?? .v1
            for line in ImprovementPrompt.grammar(for: version).components(separatedBy: "\n") { log("IMPROVE: | " + line) }
        }
        if showPrompt {
            if let raw = run.rawAnswer {
                log("IMPROVE: --- raw answer (rules) ---")
                for line in raw.components(separatedBy: "\n") { log("IMPROVE: > " + line) }
            } else {
                log("IMPROVE: raw answer (rules): (not asked)")
            }
        }
        log("IMPROVE: style found by the detectors: \(run.styleFindings.count)")
        for f in run.styleFindings {
            log("IMPROVE:   \(f.origin): person \(f.personHits)/\(f.personCounted), machine \(f.machineHits)/\(f.machineCounted)"
                + (f.lines.map { " (the same \($0) lines)" } ?? ""))
        }
        log("IMPROVE: terms counted from the source side: \(run.termFindings.count)")
        for f in run.termFindings {
            let use = run.proposals.first { $0.term?.source == f.source && $0.term?.translation == f.translation }?.modelUse
                ?? run.rejected.first { $0.reason == .alreadyUsedByModel && $0.text == f.source + " => " + f.translation }?.modelUse
            log("IMPROVE:   \(f.source) => \(f.translation); before the correction: \(f.machine ?? "-");"
                + " the model now uses it " + (use.map { "\($0.used)/\($0.lines)" } ?? "-") + ";"
                + " with the source \(f.group), person used it \(f.personHits), corrected to it \(f.support)")
        }
        for s in run.termSkipped {
            log("IMPROVE:   \(s.source): skipped, candidates of the same length [" + s.candidates.joined(separator: " | ") + "]")
        }
        log("IMPROVE: proposals: \(run.proposals.count)")
        for p in run.proposals {
            log("IMPROVE:   " + title(p))
            let support = p.kind == .term ? "corrections \(p.support)"
                : p.detector != nil ? "person hits \(p.support)" : "pairs shown or listed \(p.support)"
            log("IMPROVE:     " + support + "; evidence \(p.evidence.count); hash \(p.contentHash.prefix(12))")
            if let d = p.detector { log("IMPROVE:     detector \(d)") }
            if let c = p.detected {
                log("IMPROVE:     person \(c.personHits)/\(c.personCounted), machine \(c.machineHits)/\(c.machineCounted)")
            }
            if let e = p.examples, !e.isEmpty {
                log("IMPROVE:     examples \(e.count): " + e.map { "「" + $0 + "」" }.joined()) // l10n: keep
            }
            if let u = p.modelUse { log("IMPROVE:     the model now uses the term: \(u.used)/\(u.lines) lines") }
            if let reason = p.notApplied { log("IMPROVE:     not applied: \(text(reason))") }
            // 元になった文での確かめ (案を作るのに使った文での数。良く出やすいので、判定は付けない)
            if let c = p.materialCheck {
                if let a = c.closenessBefore, let b = c.closenessAfter {
                    log(String(format: "IMPROVE:     material (in-sample, %d lines): closeness %.2f -> %.2f; closer %d, farther %d",
                               c.lines, a, b, c.closer ?? 0, c.farther ?? 0))
                }
                if let a = c.usedBefore, let b = c.usedAfter {
                    log("IMPROVE:     material (in-sample): term used: \(a)/\(c.lines) -> \(b)/\(c.lines)")
                }
                if let x = c.excludedExamples {
                    log("IMPROVE:     material: \(x) lines held out (used as examples)"
                        + (c.closenessBefore == nil ? "; not measured (\(c.lines) lines left, need \(ImprovementRunner.materialCheckMinimum))" : ""))
                }
            }
            // 書き方の数 (見つけた案だけ。判定は付けない)
            if let s = p.styleCheck, !s.isEmpty, let d = p.detector {
                log("IMPROVE:     style (\(d)): " + s.map { "\($0.place) \($0.before)/\($0.lines) -> \($0.after)/\($0.lines)" }
                    .joined(separator: "; "))
            }
            for m in p.measurements {
                log("IMPROVE:     \(m.examID) \(m.role.rawValue): \(m.verdict.rawValue)"
                    + (m.lineCount.map { " (\($0) lines" + (m.referenceOnly == true ? ", reference only" : "") + ")" } ?? "")
                    + (m.matchingLines.map { " (lines with the term: \($0))" } ?? "")
                    + (m.verdict.wasRun && m.role == .translation ? (m.basis.map { $0 == .checksOnly ? " [checks only]" : " [checks and closeness]" } ?? "") : ""))
                for c in m.changes {
                    log("IMPROVE:       " + (c.target.map { "\($0): " } ?? "") + "\(c.name) "
                        + String(format: "%.2f -> %.2f", c.before, c.after) + (c.improved ? " (better)" : " (worse)"))
                }
            }
        }
        log("IMPROVE: rejected: \(run.rejected.count)")
        for r in run.rejected {
            log("IMPROVE:   [\(r.kind.rawValue)] \(r.reason.rawValue): \(r.text)"
                + (r.modelUse.map { " (the model now uses it \($0.used)/\($0.lines))" } ?? ""))
        }
        for n in run.notices { log("IMPROVE: notice: \(text(n))") }
        for stage in ImprovementStage.allCases {
            if let s = run.seconds[stage.rawValue] { log(String(format: "IMPROVE: seconds %@ %.1f", stage.rawValue, s)) }
        }
        if run.cancelled { log("IMPROVE: cancelled") }
    }

    static func text(_ reason: ImprovementNotApplied) -> String {
        switch reason {
        case .rulesFull(let count, let characters):
            return "the learned rules for this language are full (\(count) of \(TranslationRule.maxPerTarget) rules, "
                + "\(characters) of \(TranslationRule.maxTotalLength) characters)"
        case .ruleTooLong: return "the rule is longer than \(TranslationRule.maxLength) characters"
        case .reuseOff: return "reusing remembered translations is off, so learned rules and terms have no effect"
        case .noEffect: return "no effect (the same content is already there)"
        case .empty: return "empty"
        case .unknownTarget: return "the target is not a language the app translates into"
        case .examplesFull:
            return "the examples are over the limit (\(TranslationRule.maxExamples) examples, \(TranslationRule.maxExampleLength)"
                + " characters each, \(TranslationRule.maxExamplesTotalLength) characters for this language)"
        }
    }

    static func text(_ notice: ImprovementNotice) -> String {
        switch notice {
        case .notEnoughMaterial(let have, let need): return "not enough corrections (\(have), need \(need))"
        case .nearlySame(let pairs): return "the current translations are nearly the same as the corrections (\(pairs) differ)"
        case .promptTooLong: return "the request does not fit the context even with fewer examples"
        case .rulesFull(let count, let characters):
            return "the learned rules for this language are full (\(count) rules, \(characters) characters)"
        case .termsNeedReuse: return "reusing remembered translations is off, so no term proposals"
        case .untranslated(let lines, let of):
            return "\(lines) of \(of) lines got no translation when retranslated (they are not in the pairs)"
        case .answerTruncated: return "the answer was cut at the length limit; its last line was not read"
        case .allRulesFiltered(let count): return "the answer had rules, but the checks dropped all of them (\(count))"
        case .answerUnreadable: return "the answer was neither NONE nor lines starting with \"- \" (no rules could be read)"
        case .removedStale(let count):
            return "removed \(count) old undecided proposals that this run dropped (already used, already there or same origin)"
        case .cancelled: return "cancelled"
        }
    }

    private static func expand(_ path: String) -> String { (path as NSString).expandingTildeInPath }

    private static func log(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}
