import Foundation
import KikimimiCore
import KikimimiLLM
import KikimimiWhisper

/// `Kikimimi --selftest-llm <GGUF> [--cpu] [--strict] [--translate-to <code>]`
///
/// 画面を出さずに、LLM の読み込み・翻訳・監査をひと通り試して結果を表示する (動作確認・CI 用)。
/// whisper.framework と llama.framework を同じプロセスで使えることの確認も兼ねる。
/// 乱数の重みのモデル (CI) でも成り立つことだけを必ず確かめ、`--strict` では本物のモデルの答えの中身まで確かめる。
/// `--translate-to <code>` (13 言語のどれか) を付けると、翻訳の例をその言語へ訳す
/// (en なら日本語の数行、ほかは英語の数行を原文にする)。付けなければ、これまでどおり日本語へ訳す
enum LLMSelfTest {
    static func run(modelPath: String, useGPU: Bool, strict: Bool, translateTo: String? = nil) -> Int32 {
        let usage = "usage: Kikimimi --selftest-llm <model.gguf> [--cpu] [--strict] [--translate-to <code>]"
        guard !modelPath.isEmpty, FileManager.default.fileExists(atPath: modelPath) else {
            log(usage)
            return 2
        }
        let target = translateTo?.lowercased()
        if let target, !TranslationTarget.all.contains(target) {
            log("unknown language for --translate-to: \"\(target)\" (one of:\(TranslationTarget.all.joined(separator: " ")))")
            log(usage)
            return 2
        }
        log("whisper.cpp: " + WhisperContext.systemInfo.trimmingCharacters(in: .whitespacesAndNewlines))
        log("llama.cpp:   " + LlamaEngine.systemInfo.trimmingCharacters(in: .whitespacesAndNewlines))
        // 本物のエンジンの読み込みの失敗 (壊れたモデル・モデルでないファイル・壊れた差分)。ふだんの読み込みより前に行う:
        // llama.cpp がここで落ちた時に、どの確かめで落ちたかがすぐわかり、メモリもふだんのモデルと重ならない
        guard LLMFailureSelfTest.loadFailures(modelPath: modelPath, useGPU: useGPU) else {
            log("SELFTEST FAILED: a load-failure check of the real engine went wrong")
            return 1
        }
        do {
            var clock = Date()
            let engine = try LlamaEngine(modelPath: modelPath, options: LlamaOptions(gpuLayers: useGPU ? -1 : 0))
            log("loaded: \(engine.modelDescription), context \(engine.contextLength) tokens, \(engine.chatFormatDescription), \(seconds(since: clock)) (\(useGPU ? "GPU" : "CPU"))")

            // 生成そのものの確認: 文法で形を決めた答えが、そのとおりに返るか (乱数の重みのモデルでも成り立つ)
            clock = Date()
            let shaped = try engine.generate(
                LLMPrompt(system: "Answer with two short lines.", user: "[1] hello\n[2] world",
                          grammar: "root ::= \"[1] \" [a-z] [a-z]? \"\\n\" \"[2] \" [a-z] [a-z]? \"\\n\"", maxTokens: 32),
                shouldCancel: { false })
            let shapeOK = shaped.range(of: #"^\[1\] [a-z]{1,2}\n\[2\] [a-z]{1,2}\n$"#, options: .regularExpression) != nil
            log("generate: \(shaped.debugDescription), \(seconds(since: clock))")
            guard shapeOK else {
                log("SELFTEST FAILED: the grammar-shaped answer came back malformed")
                return 1
            }
            // 翻訳と同じ組み立て (手本のやりとり・日本語だけ) で答えが返る。かなを外してしまうと、ここで答えられない
            let japanese = try engine.generate(
                LLMPrompt(system: "Translate into Japanese.", user: "[1] we",
                          grammar: "root ::= \"[1] \" [ぁ-ん] [ぁ-ん]? \"\\n\"", maxTokens: 8,
                          maxLineBytes: 64, examples: Translator.examples, japaneseOnly: true),
                shouldCancel: { false })
            log("japanese only: \(japanese.debugDescription)")
            guard japanese.range(of: #"^\[1\] [ぁ-ん]{1,2}\n$"#, options: .regularExpression) != nil else {
                log("SELFTEST FAILED: the Japanese-only answer came back malformed: \(japanese.debugDescription)")
                return 1
            }
            // 日本語に出てこない字 (簡体字) は外し、かな・ふつうの漢字は外さない
            let bans = ["们", "这", "欢", "あ", "日", "本"].map { ($0, engine.isExcludedFromJapanese($0)) }
            log("excluded for Japanese: " + bans.map { "\($0.0)=\($0.1.map(String.init) ?? "-")" }.joined(separator: " "))
            let wrongBans = bans.filter { text, excluded in
                guard let excluded else { return false }
                return excluded != Script.containsNonJapaneseHan(text)
            }
            guard wrongBans.isEmpty else {
                log("SELFTEST FAILED: the Japanese-only token filter is wrong for \(wrongBans.map(\.0))")
                return 1
            }
            // 長すぎる文を断る・途中で止める。この後の翻訳・監査が、失敗の後でもふつうに動く事も見る
            guard LLMFailureSelfTest.generateFailures(engine: engine) else {
                log("SELFTEST FAILED: a generate-failure check of the real engine went wrong")
                return 1
            }

            let segments = [
                TranscriptSegment(start: 0, end: 3, text: "Welcome to today's session about building games in Roblocks Studio."),
                TranscriptSegment(start: 3, end: 6, text: "今日はよろしくお願いします。"),
                TranscriptSegment(start: 6, end: 9, text: "First, we will open a new place and add a part."),
                TranscriptSegment(start: 9, end: 12, text: "First, we will open a new place and add a part."),
                TranscriptSegment(start: 12, end: 15, text: "Then we press the play button to test it."),
            ]

            clock = Date()
            var translations: [UUID: String] = [:]
            // 訳す先を選んだ時は、その言語へ訳す例 (原文は、英語へ訳す時は日本語、ほかは英語)
            let sources = target.map { $0 == "en" ? japaneseSamples : englishSamples } ?? segments
            let failed: Int
            if let target {
                failed = try Translator.translate(sources, language: target == "en" ? "ja" : "en", target: target,
                                                  generator: engine, shouldCancel: { false }) { batch, _, _ in
                    for result in batch { translations[result.head] = result.text }
                }
                log("translate to \(target): \(translations.count) translated, \(failed) failed, \(seconds(since: clock))")
            } else {
                failed = try Translator.translate(segments, language: "en", generator: engine, shouldCancel: { false }) { batch, _, _ in
                    for result in batch { translations[result.head] = result.text }
                }
                log("translate: \(translations.count) translated, \(failed) failed, \(seconds(since: clock))")
            }
            for s in sources {
                log("  \(s.text)\n    => \(translations[s.id] ?? "(not translated)")")
            }

            clock = Date()
            // LLM の答えを読めなかった所の数 (書き切っていない答えなど)。ふだんの監査なら 0
            var unread = 0
            let report = try Auditor.audit(segments, language: "en", options: AuditOptions(glossary: "Roblox Studio"),
                                           generator: engine, modelName: engine.modelDescription, shouldCancel: { false },
                                           onUnread: { unread = $0 })
            log("audit: \(report.changes.count) findings, \(seconds(since: clock)), unread \(unread)")
            for c in report.changes {
                let state = c.isConfident ? "auto" : "suggest"
                log("  [\(state)] \(c.kind.rawValue) \(TimeFormat.short(c.original.start)) \(c.original.text)"
                    + (c.replacement.map { " -> \($0)" } ?? "") + " (\(c.reason))")
            }

            // 学習した直し (台帳) の自動の直しが、LLM の監査の後も残るか (一時の台帳で。本物の台帳は読まない・書かない)
            guard ledgerAuditCheck(engine: engine) else {
                log("SELFTEST FAILED: the learned correction did not survive the LLM audit")
                return 1
            }

            // 要約とチャプター: 内蔵の短い見本で、話題が 1 つ以上・どの要点の元の行も、その話題の範囲の中に在る
            guard outlineCheck(engine: engine, strict: strict) else {
                log("SELFTEST FAILED: the summary and chapters check went wrong")
                return 1
            }

            let duplicateRemoved = report.changes.contains { $0.original.id == segments[3].id && $0.kind == .delete && $0.isConfident }
            if let target {
                return check(target: target, sources: sources, translations: translations, failed: failed,
                             duplicateRemoved: duplicateRemoved, report: report, auditedFirst: segments[0].id, strict: strict)
            }
            let japaneseKept = translations[segments[1].id] == nil
            guard duplicateRemoved, japaneseKept, translations.count + failed == 4 else {
                log("SELFTEST FAILED: duplicate removed=\(duplicateRemoved), japanese kept=\(japaneseKept)")
                return 1
            }
            if strict {
                // 本物のモデル向け: 訳せていて、どれも日本語で、聞き間違い (Roblocks → Roblox) を直せている
                let allJapanese = translations.values.allSatisfy {
                    Script.isJapanese($0) && !Script.containsNonJapaneseHan($0)
                }
                let fixedName = report.changes.contains {
                    $0.original.id == segments[0].id && $0.kind == .fix && ($0.replacement ?? "").contains("Roblox")
                }
                guard translations.count >= 3, allJapanese, fixedName else {
                    log("SELFTEST FAILED (strict): translated=\(translations.count)/4, all Japanese=\(allJapanese), fixed Roblocks=\(fixedName)")
                    return 1
                }
            }
            log("SELFTEST OK" + (strict ? " (strict)" : ""))
            return 0
        } catch {
            log("SELFTEST FAILED: \(error.localizedDescription)")
            return 1
        }
    }

    /// 台帳つきの監査を、アプリと同じ順 (`AppModel.runPost(.audit)`、前の LLM の監査が無い時) で通す:
    /// 監査の前の行と AuditOptions (一時の台帳) を 1 回だけ決め、規則だけの `Auditor.audit` → `adopt`、
    /// 本物のエンジンつきの `Auditor.audit` → `adopt`。LLM の後に、(ア) 台帳の直しが文に残り、(イ) 監査の記録に、
    /// その直しが学習した直し (自動で当てた物) として残っている事を見る。LLM が何を言ったかは見ない
    /// (CI の小さいモデルの答えは、でたらめなので)。台帳はメモリの中だけ (ファイルを読まない・書かない)
    static func ledgerAuditCheck(engine: LlamaEngine) -> Bool {
        var ledger = CorrectionLedger()
        // 2 回反映した組は、自動で当てる組になる
        ledger.record(wrong: "Roblocks", right: "Roblox", language: "en", example: nil, accepted: true)
        ledger.record(wrong: "Roblocks", right: "Roblox", language: "en", example: nil, accepted: true)
        let segments = [
            TranscriptSegment(start: 0, end: 3, text: "Open Roblocks Studio first."),
            TranscriptSegment(start: 3, end: 6, text: "Then we add a part to the place."),
            TranscriptSegment(start: 6, end: 9, text: "Press the play button to test it."),
        ]
        let clock = Date()
        do {
            guard ledger.corrections.first?.isAutomatic == true else {
                log("LLM AUDIT LEDGER: NG (the temporary pair is not automatic)")
                return false
            }
            var transcript = Transcript(sourceName: "ledger check", segments: segments, language: "en")
            let before = transcript.segmentsBeforeAudit
            let options = AuditOptions(ledger: ledger, decisions: transcript.audit?.userDecisions ?? [:])
            transcript.adopt(try Auditor.audit(before, language: "en", options: options, generator: nil,
                                               modelName: nil, shouldCancel: { false }))
            let afterRules = transcript.segments.first { $0.id == segments[0].id }?.text ?? ""
            transcript.adopt(try Auditor.audit(before, language: "en", options: options, generator: engine,
                                               modelName: engine.modelDescription, shouldCancel: { false }))
            let text = transcript.segments.first { $0.id == segments[0].id }?.text ?? ""
            let change = transcript.audit?.change(forSegment: segments[0].id)
            let textKept = text.contains("Roblox") && !text.contains("Roblocks")
            let recorded = change?.origin == .ledger && change?.isApplied == true
            let llmRan = transcript.audit?.model != nil
            let ok = textKept && recorded && llmRan
            log("LLM AUDIT LEDGER: learned correction after the LLM audit \(ok ? "ok" : "NG")"
                + " (after rules \(afterRules.debugDescription), after the LLM \(text.debugDescription),"
                + " change origin \(change.map { $0.origin.rawValue } ?? "none"), applied \(change?.isApplied ?? false),"
                + " LLM audit recorded \(llmRan), \(seconds(since: clock)))")
            return ok
        } catch {
            log("LLM AUDIT LEDGER: NG (\(error.localizedDescription))")
            return false
        }
    }

    /// 要約の見本 (英語の 12 行。話題は 3 つ: 料理教室の始め・材料・焼き方)
    private static let outlineSamples: [TranscriptSegment] = [
        "Hello everyone, and welcome to our cooking class.", "Today we will bake a simple loaf of bread.",
        "The class takes about two hours.", "First, let us look at the ingredients.",
        "You need flour, water, salt, and a little yeast.", "Use warm water, not hot water, for the yeast.",
        "Mix everything in a large bowl for five minutes.", "Next, we bake the bread.",
        "Heat the oven to two hundred degrees.", "Bake the loaf for about forty minutes.",
        "Let it cool before you cut it.", "Thank you, and enjoy your bread."
    ].enumerated().map { TranscriptSegment(start: Double($0.offset) * 3, end: Double($0.offset) * 3 + 3, text: $0.element) }

    /// 要約とチャプターを、本物のエンジンで作る。話題が 1 つ以上で、どの見出し・要点も見本の区間を元にしていて、
    /// 話題は区間の順に並び、要点はその話題の範囲の中に在る事を見る。答えの中身 (文) は見ない (CI の小さいモデルの答えは、でたらめなので)。
    /// どのまとまりの答えも読めなかった時 (`OutlineError.unreadable`) は、--strict の時だけ失敗にする
    static func outlineCheck(engine: LlamaEngine, strict: Bool) -> Bool {
        let segments = outlineSamples
        let clock = Date()
        var unread = 0
        do {
            let outline = try Outliner.outline(segments: segments, outputLanguage: "en", modelName: engine.modelDescription,
                                               generator: engine, shouldCancel: { false }, onUnread: { unread = $0 })
            let order = Dictionary(segments.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
            let starts = outline.chapters.map { order[$0.start] ?? -1 }
            var inRange = true
            for (i, chapter) in outline.chapters.enumerated() {
                let end = i + 1 < starts.count ? starts[i + 1] : segments.count
                for point in chapter.points where !(starts[i]..<end).contains(order[point.source] ?? -1) { inRange = false }
            }
            // 全体の要点は、どれもチャプター 1 つの物 (元の区間は、そのチャプターの始まり)
            let chapterStarts = Set(outline.chapters.map(\.start))
            let known = outline.summary.allSatisfy { chapterStarts.contains($0.source) }
            let ordered = starts == starts.sorted() && Set(starts).count == starts.count && starts.first == 0
            let ok = !outline.chapters.isEmpty && inRange && known && ordered
            log("OUTLINE: \(ok ? "ok" : "NG") (\(outline.chapters.count) chapters, "
                + "\(outline.chapters.map(\.points.count).reduce(0, +)) points, summary \(outline.summary.count), unread \(unread), "
                + "points in their chapters \(inRange), summary lines at chapter starts \(known), chapters in order \(ordered), \(seconds(since: clock)))")
            for (i, chapter) in outline.chapters.enumerated() {
                log("  [\(starts[i] + 1)] \(chapter.title)")
                for point in chapter.points { log("    - \(point.text) [\((order[point.source] ?? -1) + 1)]") }
            }
            for point in outline.summary { log("  summary: \(point.text) [\((order[point.source] ?? -1) + 1)]") }
            return ok
        } catch OutlineError.unreadable where !strict {
            log("OUTLINE: no answer could be read (allowed without --strict), unread \(unread), \(seconds(since: clock))")
            return true
        } catch {
            log("OUTLINE: NG (\(error.localizedDescription))")
            return false
        }
    }

    /// 英語へ訳す時の原文 (日本語の 4 行)
    private static let japaneseSamples = [
        TranscriptSegment(start: 0, end: 3, text: "今日は、ゲームの作り方についてお話しします。", language: nil),
        TranscriptSegment(start: 3, end: 6, text: "まず、新しい場所を開いて、部品を 1 つ置きます。", language: nil),
        TranscriptSegment(start: 6, end: 9, text: "次に、再生のボタンを押して試してみましょう。", language: nil),
        TranscriptSegment(start: 9, end: 12, text: "全部で 10 分ほどかかります。", language: nil),
    ]

    /// 日本語のほかの言語へ訳す時の原文 (英語の 4 行)
    private static let englishSamples = [
        TranscriptSegment(start: 0, end: 3, text: "Welcome to today's session about building games.", language: nil),
        TranscriptSegment(start: 3, end: 6, text: "First, we will open a new place and add a part.", language: nil),
        TranscriptSegment(start: 6, end: 9, text: "Then we press the play button to test it.", language: nil),
        TranscriptSegment(start: 9, end: 12, text: "It takes about ten minutes in total.", language: nil),
    ]

    /// 訳す先を選んだ時の確かめ。乱数の重みのモデルでも成り立つこと (重なりが消えた・どの行も訳せたか訳せなかったか) を必ず見て、
    /// --strict では、3 行以上が訳す先の言語らしい訳か (ko・ru・th・zh・ja はその言語の文字を含むか、
    /// ほかは空でなく原文と違うか) と、聞き間違い (Roblocks → Roblox) を直せたかを見る
    private static func check(target: String, sources: [TranscriptSegment], translations: [UUID: String], failed: Int,
                              duplicateRemoved: Bool, report: AuditReport, auditedFirst: UUID, strict: Bool) -> Int32 {
        guard duplicateRemoved, translations.count + failed == sources.count else {
            log("SELFTEST FAILED: duplicate removed=\(duplicateRemoved), translated=\(translations.count) + failed=\(failed) of \(sources.count)")
            return 1
        }
        if strict {
            let good = sources.filter { s in
                translations[s.id].map { looksTranslated($0, source: s.text, into: target) } ?? false
            }.count
            let fixedName = report.changes.contains {
                $0.original.id == auditedFirst && $0.kind == .fix && ($0.replacement ?? "").contains("Roblox")
            }
            guard good >= 3, fixedName else {
                log("SELFTEST FAILED (strict): translated into \(target)=\(good)/\(sources.count), fixed Roblocks=\(fixedName)")
                return 1
            }
        }
        log("SELFTEST OK" + (strict ? " (strict)" : "") + " (translated into \(target))")
        return 0
    }

    /// 訳す先の言語らしい訳か。文字で見分けられる言語 (ko・ru・th・zh・ja) は、その言語の文字を含むか。
    /// ほかの言語 (ラテン文字) は、空でなく、原文と違うか
    static func looksTranslated(_ translation: String, source: String, into target: String) -> Bool {
        let t = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return false }
        let ranges: [ClosedRange<UInt32>]
        switch target {
        case "ko": ranges = [0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F]
        case "ru": ranges = [0x0400...0x04FF]
        case "th": ranges = [0x0E00...0x0E7F]
        case "zh": ranges = [0x4E00...0x9FFF]
        case "ja": ranges = [0x3040...0x30FF]
        default: return t != source.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return t.unicodeScalars.contains { s in ranges.contains { $0.contains(s.value) } }
    }

    private static func seconds(since date: Date) -> String {
        String(format: "%.2f s", Date().timeIntervalSince(date))
    }

    private static func log(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}
