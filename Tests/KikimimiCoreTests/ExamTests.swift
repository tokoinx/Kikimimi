import Foundation
import XCTest
@testable import KikimimiCore

/// 偽の LLM の答え: 翻訳の依頼には、番号の付いた行ごとに決まった訳を返し、ほかには END だけを返す
private func fakeAnswer(_ prompt: LLMPrompt) -> String {
    guard prompt.system.lowercased().contains("translat") else { return "END\n" }
    var out = ""
    for line in prompt.user.components(separatedBy: "\n") {
        guard line.hasPrefix("["), let close = line.firstIndex(of: "]"), let n = Int(line[line.index(after: line.startIndex)..<close])
        else { continue }
        out += "[\(n)] 訳の文 \(n)。\n"
    }
    return out
}

/// 標準の問題集 (埋めた写し = 元のファイル)
final class BuiltInExamsTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func fixture(_ name: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent("Tests/Fixtures/llm-eval/" + name), encoding: .utf8)
    }

    /// 埋めた文が、元のファイルと同じ (ずれたら、台本で作り直す)
    func testEmbeddedTextEqualsTheFiles() throws {
        let names = BuiltInExams.embeddedFiles.map(\.name)
        XCTAssertEqual(names, ["seed.json", "context.json", "context-long.json", "translation-mini.json", "translation-terms.json"])
        XCTAssertEqual(Set(names), Set(BuiltInExams.shortFiles + BuiltInExams.fullFiles))
        for (name, json) in BuiltInExams.embeddedFiles {
            let file = try Self.fixture(name)
            // 複数行の文字列は、閉じの前の改行を含まない。台本は、改行で終わらない文に改行を足して入れる
            XCTAssertTrue(json + "\n" == (file.hasSuffix("\n") ? file : file + "\n"),
                          "Sources/KikimimiCore/Growth/BuiltInExamsGenerated.swift is out of date with \(name)."
                          + " Run: /usr/bin/python3 -I tools/llm-eval/embed_exams.py")
        }
    }

    /// 埋めた写しを読んだ物 = 元のファイルを読んだ物
    func testEmbeddedSetsDecodeLikeTheFiles() throws {
        for name in BuiltInExams.embeddedFiles.map(\.name) {
            let file = try JSONDecoder().decode(LLMEvalSet.self, from: Data(Self.fixture(name).utf8))
            XCTAssertEqual(BuiltInExams.set(named: name), file, name)
            XCTAssertFalse(file.audit.isEmpty && file.translation.isEmpty, name)
        }
        let short = try BuiltInExams.shortFiles.map { try JSONDecoder().decode(LLMEvalSet.self, from: Data(Self.fixture($0).utf8)) }
        XCTAssertEqual(BuiltInExams.standardShort, ExamSet(id: BuiltInExams.shortID, sets: short))
    }

    /// 行の数と見積もり (報告の表と同じ数)
    func testSizesAndEstimates() {
        let short = BuiltInExams.standardShort
        XCTAssertEqual([short.cases(for: .audit), short.lines(for: .audit)], [12, 50])
        XCTAssertEqual([short.cases(for: .translation), short.lines(for: .translation)], [16, 34])
        XCTAssertEqual(short.estimatedSeconds(), 202)
        XCTAssertFalse(short.isReferenceOnly(.audit))
        XCTAssertFalse(short.isReferenceOnly(.translation), "34 lines are not fewer than 30")
        // 短い方の翻訳は、詳しい方と同じ問題
        XCTAssertEqual(short.translation, BuiltInExams.standardFull.translation)
        let full = BuiltInExams.standardFull
        XCTAssertEqual([full.cases(for: .audit), full.lines(for: .audit)], [30, 259])
        XCTAssertEqual([full.cases(for: .translation), full.lines(for: .translation)], [16, 34])
        XCTAssertEqual(full.estimatedSeconds(), 620)
        XCTAssertFalse(full.isReferenceOnly(.translation))
        XCTAssertEqual(full.roles, [.audit, .translation])
        // 指紋は中身で決まる (id は入らない)
        XCTAssertNotEqual(short.fingerprint, full.fingerprint)
        var renamed = short
        renamed.id = "other"
        XCTAssertEqual(renamed.fingerprint, short.fingerprint)
        XCTAssertEqual(BuiltInExams.exam(id: "standard-full"), full)
        XCTAssertNil(BuiltInExams.exam(id: "nope"))
    }
}

/// 利用者のデータから作る問題集
final class OwnExamTests: XCTestCase {
    static func ledger(_ n: Int) -> CorrectionLedger {
        CorrectionLedger(corrections: (0..<n).map { i in
            LearnedCorrection(wrong: "wrongword\(i)", right: "rightword\(i)", language: "en", accepted: 2,
                              example: "We talked about wrongword\(i) today.", updated: ModelStateTests.date)
        })
    }

    func testHeldOutCorrectionsBecomeProblems() {
        let ledger = Self.ledger(60)
        let clean = (0..<200).map { FineTuneData.CleanLine(text: "Clean line number \($0).", language: "en") }
            + [FineTuneData.CleanLine(text: "This mentions wrongword3 so it is not clean.", language: "en")]
        let exam = OwnExamBuilder.build(ledger: ledger, memory: ModelStateTests.memory(), cleanLines: clean, detector: nil)
        let held = ledger.corrections.filter(OwnExamBuilder.isHeldOut)
        XCTAssertFalse(held.isEmpty)
        XCTAssertLessThan(held.count, 30, "about one in five")
        let errors = exam.audit.filter { $0.id.hasPrefix("ledger-") }
        XCTAssertEqual(errors.count, held.count)
        XCTAssertEqual(exam.ledgerExclusions.map(\.wrong).sorted(), held.map(\.wrong).sorted())
        for c in errors {
            XCTAssertEqual(c.lines.count, 1)
            XCTAssertNotEqual(c.lines, c.expected)
            XCTAssertTrue(c.expected[0].contains("rightword"))
            XCTAssertEqual(c.language, "en")
        }
        // 直す必要の無い行は、誤りの問題の 2 倍まで。台帳の誤りの語を含む行は使わない
        let cleanCases = exam.audit.filter { $0.id.hasPrefix("clean-") }
        XCTAssertEqual(cleanCases.count, held.count * OwnExamBuilder.cleanLinesPerError)
        XCTAssertFalse(cleanCases.contains { $0.lines[0].contains("wrongword") })
        XCTAssertTrue(cleanCases.allSatisfy { $0.lines == $0.expected })
        // 毎回同じ (乱数を使わない。並べ替えても同じ)
        var shuffled = ledger
        shuffled.corrections.reverse()
        XCTAssertEqual(OwnExamBuilder.build(ledger: shuffled, memory: ModelStateTests.memory(), cleanLines: clean.reversed(),
                                            detector: nil), exam)
        // 翻訳は、記憶の取り分けた直しと同じ
        XCTAssertEqual(exam.translation, ModelStateTests.memory().evaluationCases(detector: nil))
        // 走らせる間は、問題にした直しを台帳の規則から抜く
        let used = ledger.excluding(exam.ledgerExclusions)
        XCTAssertEqual(used.corrections.count, ledger.corrections.count - held.count)
        XCTAssertFalse(used.corrections.contains(where: OwnExamBuilder.isHeldOut))
        let state = ModelState(settings: [.useLedger: .bool(true)], ledger: ledger)
        XCTAssertEqual(ExamConditions(state: state).runLedger(exam)?.corrections.count, used.corrections.count)
    }

    func testReferenceOnlyAndEmpty() {
        let small = OwnExamBuilder.build(ledger: Self.ledger(60), memory: TranslationMemory(), cleanLines: [], detector: nil)
        XCTAssertTrue(small.isReferenceOnly(.audit), "a few lines are only a reference")
        XCTAssertEqual(small.roles, [.audit])
        let empty = OwnExamBuilder.build(ledger: CorrectionLedger(), memory: TranslationMemory(), cleanLines: [], detector: nil)
        XCTAssertEqual(empty.roles, [])
        XCTAssertFalse(empty.isReferenceOnly(.audit))
        // 例の行の無い直し・効いていない直しは、問題にしない
        var ledger = Self.ledger(60)
        for i in ledger.corrections.indices { ledger.corrections[i].example = nil }
        XCTAssertEqual(OwnExamBuilder.build(ledger: ledger, memory: TranslationMemory(), cleanLines: [], detector: nil).audit, [])
    }

    /// 取り分けのハッシュは、訳の記憶の取り分けと同じ関数
    func testHeldOutUsesTheSharedHash() {
        let c = LearnedCorrection(wrong: " Roblocks ", right: "Roblox", language: "en")
        XCTAssertEqual(OwnExamBuilder.isHeldOut(c),
                       TranslationMemory.stableHash("Roblocks\u{1}Roblox\u{1}en") % 5 == 0)
    }
}

/// テストの条件 (アプリの作り方と同じ中身になる事)
final class ExamConditionsTests: XCTestCase {
    func testAuditAndTranslationOptionsFollowTheApp() {
        let state = ModelStateTests.state(settings: [.translationInstructions: .string("Polite.")])
        let conditions = ExamConditions(state: state)
        let c = AuditEvalCase(id: "x", language: "en", glossary: "Kikimimi", lines: ["a"], expected: ["a"])
        let exam = ExamSet(id: "e", audit: [c])
        let ledger = conditions.runLedger(exam)
        XCTAssertEqual(ledger, state.ledger)
        let options = conditions.auditOptions(for: c, ledger: ledger)
        // アプリの作り方: 語彙のヒント = effectiveHint (台帳の語 + 設定のヒント)。ここでは問題の語彙のヒントを設定のヒントの後ろに足す
        let hint = "Roblox, Kikimimi, Kikimimi"
        let app = AppTaskOptions.audit(glossary: AppTaskOptions.effectiveHint(hint, ledger: state.ledger), ledger: state.ledger,
                                       decisions: [:], contextCheck: true, instructions: "Keep brand names.")
        XCTAssertEqual(options.glossary, app.glossary)
        XCTAssertEqual(options.ledger, app.ledger)
        XCTAssertEqual(options.decisions, app.decisions)
        XCTAssertEqual(options.contextCheck, app.contextCheck)
        XCTAssertEqual(options.topic, app.topic)
        XCTAssertEqual(options.sound, app.sound)
        XCTAssertEqual(options.roundtrip, app.roundtrip)
        XCTAssertEqual(options.homophones, app.homophones)
        XCTAssertEqual(options.instructions, "Keep brand names.")
        XCTAssertEqual(options.maxLinesPerChunk, app.maxLinesPerChunk)
        // 学習した語 (ききみみ) が前に、設定のヒントが後ろに入る (`CorrectionLedger.glossary(adding:)` の並び)
        XCTAssertEqual(options.glossary, "ききみみ, Roblox, Kikimimi, Kikimimi")
        let t = TranslationEvalCase(id: "t", language: "en", glossary: nil, lines: ["Welcome to the class."], target: "ja")
        let translation = conditions.translationOptions(for: t, ledger: ledger)
        let appTranslation = AppTaskOptions.translation(glossary: AppTaskOptions.effectiveHint("Roblox, Kikimimi",
                                                                                               ledger: state.ledger),
                                                        instructions: "Polite.")
        XCTAssertEqual(translation.glossary, appTranslation.glossary)
        XCTAssertEqual(translation.instructions, appTranslation.instructions)
        XCTAssertEqual(translation.splitRetry, appTranslation.splitRetry)
        XCTAssertEqual(translation.memoryExamples, appTranslation.memoryExamples)
        XCTAssertEqual(translation.contextLines, appTranslation.contextLines)
        // 台帳を使う設定が切: 台帳を渡さず、語彙のヒントは設定のままに
        let off = ExamConditions(state: ModelStateTests.state(settings: [.useLedger: .bool(false)]))
        XCTAssertNil(off.runLedger(exam))
        XCTAssertEqual(off.auditOptions(for: c, ledger: nil).glossary, "Roblox, Kikimimi, Kikimimi")
        XCTAssertEqual(AppTaskOptions.effectiveHint("hint", ledger: nil), "hint")
        XCTAssertEqual(AppTaskOptions.effectiveHint("", ledger: CorrectionLedger()), "")
    }

    /// 翻訳の記憶の写し: reuse の入切は、アプリの `lookup(target:reuse:)` と同じ。問題の訳語の対は足す
    func testTranslationLookupFollowsReuse() {
        let t = TranslationEvalCase(id: "t", language: "en", lines: ["Welcome to the class."], target: "ja",
                                    terms: [TranslationEvalTerm(source: "class", translation: "授業")])
        let on = ExamConditions(state: ModelStateTests.state())
        let lookupOn = on.translationLookup(for: t)
        XCTAssertEqual(lookupOn?.count, 2)
        XCTAssertEqual(Set(lookupOn?.terms.map(\.source) ?? []), ["class", "Roblox"])
        let off = ExamConditions(state: ModelStateTests.state(settings: [.reuseTranslationMemory: .bool(false)]))
        let lookupOff = off.translationLookup(for: t)
        XCTAssertEqual(lookupOff?.count, 0)
        XCTAssertEqual(lookupOff?.terms.map(\.source), ["class"])
        let appOff = ModelStateTests.memory().lookup(target: "ja", reuse: false)
        XCTAssertNil(appOff)
        // 対も記憶も無ければ nil (アプリの「記憶が無い」と同じ)
        let bare = TranslationEvalCase(id: "b", language: "en", lines: ["x"], target: "ja")
        XCTAssertNil(off.translationLookup(for: bare))
    }

    /// アプリの監査・翻訳の設定と語彙のヒントは、Core の `AppTaskOptions` を呼んで作る (テストと同じ所)
    func testTheAppBuildsItsOptionsThroughAppTaskOptions() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let post = try String(contentsOf: root.appendingPathComponent("Sources/Kikimimi/AppModel+PostTasks.swift"), encoding: .utf8)
        let model = try String(contentsOf: root.appendingPathComponent("Sources/Kikimimi/AppModel.swift"), encoding: .utf8)
        func body(of signature: String, in text: String) -> String? {
            guard let start = text.range(of: signature) else { return nil }
            let rest = text[start.upperBound...]
            guard let end = rest.range(of: "\n    }") else { return nil }
            return String(rest[..<end.lowerBound])
        }
        let audit = try XCTUnwrap(body(of: "func makeAuditOptions(", in: post))
        XCTAssertTrue(audit.contains("AppTaskOptions.audit(") && !audit.contains("AuditOptions("), audit)
        let translation = try XCTUnwrap(body(of: "func makeTranslationOptions(", in: post))
        XCTAssertTrue(translation.contains("AppTaskOptions.translation(") && !translation.contains("TranslationOptions("))
        let hint = try XCTUnwrap(body(of: "var effectiveHint: String {", in: model))
        XCTAssertTrue(hint.contains("AppTaskOptions.effectiveHint(initialPrompt, ledger: useLedger ? ledger : nil)"), hint)
    }
}

/// 走らせる口: 命令行の既定 (`--eval-llm` と同じ条件) が、前の呼び方と 1 字も変わらない事
final class ExamRunnerTests: XCTestCase {
    func testEvalDefaultsSendTheSamePromptsAsTheOldCalls() throws {
        let exam = BuiltInExams.standardShort
        // 監査 (偽の LLM)
        let oldAudit = FakeGenerator(fakeAnswer)
        let old = try LLMEval.runAudit(exam.audit, generator: oldAudit, modelName: "fake")
        let newAudit = FakeGenerator(fakeAnswer)
        var progress: [ExamRunner.Progress] = []
        let part = try ExamRunner.runAudit(exam, conditions: .evalDefaults, generator: newAudit, modelName: "fake",
                                           onProgress: { progress.append($0) })
        XCTAssertFalse(oldAudit.prompts.isEmpty)
        XCTAssertEqual(newAudit.prompts, oldAudit.prompts)
        XCTAssertEqual(part.details, old.details)
        var a = part.score, b = old.score
        a.seconds = 0
        b.seconds = 0
        XCTAssertEqual(a, b)
        XCTAssertEqual(progress.last, ExamRunner.Progress(role: .audit, casesDone: 12, casesTotal: 12, linesDone: 50, linesTotal: 50))
        XCTAssertEqual(progress.count, 12)
        // 翻訳 (偽の LLM)
        let oldTranslation = FakeGenerator(fakeAnswer)
        let oldT = try LLMEval.runTranslation(exam.translation, generator: oldTranslation, detector: nil)
        let newTranslation = FakeGenerator(fakeAnswer)
        let partT = try ExamRunner.runTranslation(exam, conditions: .evalDefaults, generator: newTranslation, detector: nil)
        XCTAssertFalse(oldTranslation.prompts.isEmpty)
        XCTAssertEqual(newTranslation.prompts, oldTranslation.prompts)
        XCTAssertEqual(partT.details, oldT.details)
        XCTAssertEqual(partT.score.translated, oldT.score.translated)
        XCTAssertEqual(partT.byTarget.keys.sorted(), oldT.byTarget.keys.sorted())
        XCTAssertEqual(partT.lineCount, 34)
        XCTAssertFalse(partT.referenceOnly)
        // 規則だけ (LLM なし) も同じ
        let rules = try LLMEval.runAudit(exam.audit, generator: nil, modelName: nil)
        let rulesPart = try ExamRunner.runAudit(exam, conditions: .evalDefaults, generator: nil, modelName: nil)
        XCTAssertEqual(rulesPart.details, rules.details)
    }

    /// 新しい口 (問題ごとの設定・記憶の写し) に、前と同じ設定を渡すと、前と同じ依頼の文になる
    func testOptionHooksWithOldValuesSendTheSamePrompts() throws {
        let exam = BuiltInExams.standardShort
        let ledger = OwnExamTests.ledger(3)
        let oldGen = FakeGenerator(fakeAnswer)
        _ = try LLMEval.runAudit(exam.audit, generator: oldGen, modelName: "m", ledger: ledger)
        let newGen = FakeGenerator(fakeAnswer)
        _ = try LLMEval.runAudit(exam.audit, generator: newGen, modelName: "m", ledger: ledger, options: { c in
            AuditOptions(glossary: ledger.glossary(adding: c.glossary) ?? c.glossary, ledger: ledger)
        })
        XCTAssertEqual(newGen.prompts, oldGen.prompts)
        let oldT = FakeGenerator(fakeAnswer)
        _ = try LLMEval.runTranslation(exam.translation, generator: oldT, detector: nil)
        let newT = FakeGenerator(fakeAnswer)
        _ = try LLMEval.runTranslation(exam.translation, generator: newT, options: { TranslationOptions(glossary: $0.glossary) },
                                       lookup: { LLMEval.termLookup($0) }, detector: nil)
        XCTAssertEqual(newT.prompts, oldT.prompts)
    }

    /// 1 行ごとの区分の数が、点の数と合う。モデルの状態の条件では、メモリが依頼に入り、問題にした直しは使わない
    func testLineOutcomesMatchTheScoreAndStateConditionsApply() throws {
        // 規則だけ・台帳あり: 前から在る問題の誤りの語を、台帳で直す
        var ledger = CorrectionLedger()
        _ = ledger.teach(wrong: "Roblocks", right: "Roblox")
        _ = ledger.teach(wrong: "Kikimimy", right: "Kikimimi")
        let state = ModelState(settings: [.useLedger: .bool(true), .auditInstructions: .string("MEMORY-FOR-AUDIT"),
                                          .translationInstructions: .string("MEMORY-FOR-TRANSLATION")], ledger: ledger)
        let exam = BuiltInExams.standardShort
        let part = try ExamRunner.runAudit(exam, conditions: ExamConditions(state: state), generator: nil, modelName: nil)
        func count(_ kind: AuditLineOutcome.Kind) -> Int { part.lines.filter { $0.kind == kind }.count }
        XCTAssertEqual(part.lines.count, 50)
        XCTAssertEqual(count(.fixed), part.score.fixedAutomatically)
        XCTAssertEqual(count(.fixedBySuggestion), part.score.fixedBySuggestion)
        XCTAssertEqual(count(.wrongFix), part.score.wrongFixes)
        XCTAssertEqual(count(.missed), part.score.missed)
        XCTAssertEqual(count(.harmed), part.score.harmed)
        XCTAssertEqual(count(.falseSuggestion), part.score.falseSuggestions)
        XCTAssertEqual(count(.clean) + count(.harmed) + count(.falseSuggestion), part.score.cleanLines)
        XCTAssertEqual(part.score.errorLines, 14)
        // メモリは、監査・翻訳の依頼に入る
        let gen = FakeGenerator(fakeAnswer)
        _ = try ExamRunner.runAudit(exam, conditions: ExamConditions(state: state), generator: gen, modelName: "m")
        XCTAssertTrue(gen.prompts.contains { $0.user.contains("MEMORY-FOR-AUDIT") })
        XCTAssertFalse(gen.prompts.contains { $0.user.contains("MEMORY-FOR-TRANSLATION") })
        let genT = FakeGenerator(fakeAnswer)
        let partT = try ExamRunner.runTranslation(exam, conditions: ExamConditions(state: state), generator: genT, detector: nil)
        XCTAssertTrue(genT.prompts.contains { $0.user.contains("MEMORY-FOR-TRANSLATION") })
        XCTAssertEqual(partT.lines.reduce(0) { $0 + $1.lines.count }, 34)
        // 自分の問題集: 問題にした直しは、走らせる間、台帳から抜く (自分の答えを見て直さない)
        let own = OwnExamBuilder.build(ledger: OwnExamTests.ledger(60), memory: TranslationMemory(), cleanLines: [], detector: nil)
        let ownState = ModelState(settings: [.useLedger: .bool(true)], ledger: OwnExamTests.ledger(60))
        let ownPart = try ExamRunner.runAudit(own, conditions: ExamConditions(state: ownState), generator: nil, modelName: nil)
        XCTAssertEqual(ownPart.score.fixedAutomatically, 0)
        XCTAssertEqual(ownPart.score.missed, own.ledgerExclusions.count)
        // 抜かなければ、全部直る (抜く事が効いている確かめ)
        var leaked = own
        leaked.ledgerExclusions = []
        let leakedPart = try ExamRunner.runAudit(leaked, conditions: ExamConditions(state: ownState), generator: nil,
                                                 modelName: nil)
        XCTAssertEqual(leakedPart.score.fixedAutomatically, own.ledgerExclusions.count)
    }

    func testResultAndHeadline() throws {
        let exam = BuiltInExams.standardShort
        let audit = try ExamRunner.runAudit(exam, conditions: .evalDefaults, generator: nil, modelName: nil)
        let translation = try ExamRunner.runTranslation(exam, conditions: .evalDefaults, generator: FakeGenerator(fakeAnswer),
                                                        detector: nil)
        let state = ModelStateTests.state()
        let result = ExamResult(exam: exam, conditions: .evalDefaults, state: state, versionID: "v1", model: "fake.gguf",
                                audit: audit, translation: translation)
        XCTAssertEqual(result.examFingerprint, exam.fingerprint)
        XCTAssertEqual(result.stateFingerprints, state.fingerprints)
        XCTAssertEqual(result.roles, [.audit, .translation])
        XCTAssertEqual(result.conditions.kind, .evalDefaults)
        XCTAssertFalse(result.conditions.useLedger)
        let h = result.headline
        XCTAssertEqual(h.auditErrorLines, 14)
        XCTAssertEqual(h.auditFound, audit.score.fixedAutomatically + audit.score.fixedBySuggestion)
        XCTAssertEqual(h.auditHarmed, audit.score.harmed)
        XCTAssertEqual(h.translationLines, 34)
        XCTAssertEqual(h.translationPassed, translation.lines.filter(\.passed).reduce(0) { $0 + $1.lines.count })
        XCTAssertEqual(h.translationChrF, translation.score.chrF)
        let data = try ExamResult.encoder().encode(result)
        XCTAssertEqual(try ExamResult.decoder().decode(ExamResult.self, from: data).id, result.id)
        XCTAssertEqual(try ExamResult.encoder().encode(ExamResult.decoder().decode(ExamResult.self, from: data)), data)
    }
}

/// 判定の表と、命令行の比べの文
final class ExamVerdictTests: XCTestCase {
    private func audit(fixed: Int = 5, suggested: Int = 1, wrong: Int = 0, missed: Int = 4, harmed: Int = 0,
                       falseSuggestions: Int = 0, clean: Int = 40, cases: Int = 12) -> AuditEvalScore {
        var s = AuditEvalScore()
        s.cases = cases
        s.errorLines = fixed + suggested + wrong + missed
        s.fixedAutomatically = fixed
        s.fixedBySuggestion = suggested
        s.wrongFixes = wrong
        s.missed = missed
        s.cleanLines = clean
        s.harmed = harmed
        s.falseSuggestions = falseSuggestions
        return s
    }

    private func translation(lines: Int = 10, translated: Int = 10, inTarget: Int = 10, copied: Int = 0,
                             chrF: Double? = 50) -> TranslationEvalScore {
        var s = TranslationEvalScore()
        s.cases = 3
        s.lines = lines
        s.translated = translated
        s.inTarget = inTarget
        s.copied = copied
        s.chrF = chrF
        return s
    }

    private func result(_ a: AuditEvalScore?, _ t: [String: TranslationEvalScore]?, exam: ExamSet = BuiltInExams.standardShort,
                        lineCount: Int? = nil) -> ExamResult {
        let auditPart = a.map {
            ExamAuditPart(score: $0, lines: [], details: [], cases: $0.cases, lineCount: lineCount ?? ($0.errorLines + $0.cleanLines),
                          seconds: 1, referenceOnly: false)
        }
        let translationPart = t.map { byTarget -> ExamTranslationPart in
            var total = TranslationEvalScore()
            for s in byTarget.values { total.add(s) }
            return ExamTranslationPart(score: total, byTarget: byTarget, lines: [], details: [], cases: total.cases,
                                       lineCount: total.lines, seconds: 1, referenceOnly: false)
        }
        return ExamResult(exam: exam, conditions: .evalDefaults, model: "m", audit: auditPart, translation: translationPart)
    }

    private func verdict(_ before: ExamResult, _ after: ExamResult, _ role: ModelRole) -> ExamVerdict? {
        ExamComparison.compare(before: before, after: after).first { $0.role == role }?.verdict
    }

    func testAuditVerdicts() {
        let base = result(audit(), nil)
        XCTAssertEqual(verdict(base, result(audit(), nil), .audit), .same)
        XCTAssertEqual(verdict(base, result(audit(fixed: 6, missed: 3), nil), .audit), .better)
        // 提案が自動になっただけ (見つけた数は同じ) は「同じ」
        XCTAssertEqual(verdict(base, result(audit(fixed: 6, suggested: 0), nil), .audit), .same)
        XCTAssertEqual(verdict(base, result(audit(fixed: 4, missed: 5), nil), .audit), .worse)
        XCTAssertEqual(verdict(base, result(audit(harmed: 1, clean: 40), nil), .audit), .worse)
        XCTAssertEqual(verdict(base, result(audit(fixed: 4, wrong: 1), nil), .audit), .worse)
        // 直せた数が増えても、壊した数が増えたら悪くなった
        XCTAssertEqual(verdict(base, result(audit(fixed: 7, missed: 2, harmed: 1), nil), .audit), .worse)
        // 壊した数が減った
        let harmedBase = result(audit(harmed: 2), nil)
        XCTAssertEqual(verdict(harmedBase, result(audit(harmed: 0), nil), .audit), .better)
        // 余計な提案は、判定を変えない (変わった数には出る)
        let c = ExamComparison.compare(before: base, after: result(audit(falseSuggestions: 3), nil))
        XCTAssertEqual(c.first?.verdict, .same)
        XCTAssertEqual(c.first?.changes.map(\.name), ["false suggestions"])
        XCTAssertEqual(c.first?.changes.first?.improved, false)
    }

    /// 監査にも、問題や行の数が違う時の守り (前は無かった)
    func testAuditNotComparable() {
        let base = result(audit(), nil)
        XCTAssertEqual(verdict(base, result(audit(clean: 41), nil), .audit),
                       .notComparable(.differentSize(casesBefore: 12, casesAfter: 12, linesBefore: 50, linesAfter: 51)))
        XCTAssertEqual(verdict(base, result(audit(cases: 13), nil), .audit),
                       .notComparable(.differentSize(casesBefore: 12, casesAfter: 13, linesBefore: 50, linesAfter: 50)))
        let other = result(audit(), nil, exam: BuiltInExams.standardFull)
        XCTAssertEqual(verdict(base, other, .audit),
                       .notComparable(.differentExam(before: BuiltInExams.standardShort.fingerprint,
                                                     after: BuiltInExams.standardFull.fingerprint)))
        // 片方にその役目が無い
        let both = result(audit(), ["ja": translation()])
        XCTAssertEqual(verdict(base, both, .translation), .notComparable(.missingBefore))
        XCTAssertEqual(verdict(both, base, .translation), .notComparable(.missingAfter))
    }

    func testTranslationVerdicts() {
        let base = result(nil, ["ja": translation(), "fr": translation()])
        XCTAssertEqual(verdict(base, base, .translation), .same)
        XCTAssertEqual(verdict(base, result(nil, ["ja": translation(chrF: 51), "fr": translation()]), .translation), .same,
                       "chrF up by 1.0 or less is the same")
        XCTAssertEqual(verdict(base, result(nil, ["ja": translation(chrF: 51.5), "fr": translation()]), .translation), .better)
        XCTAssertEqual(verdict(base, result(nil, ["ja": translation(chrF: 48.5), "fr": translation()]), .translation), .worse)
        XCTAssertEqual(verdict(base, result(nil, ["ja": translation(inTarget: 9), "fr": translation()]), .translation), .worse)
        XCTAssertEqual(verdict(base, result(nil, ["ja": translation(copied: 1), "fr": translation()]), .translation), .worse)
        // 1 つの訳す先が良くなり、ほかが悪くなったら、悪くなった
        XCTAssertEqual(verdict(base, result(nil, ["ja": translation(chrF: 60), "fr": translation(translated: 9)]), .translation),
                       .worse)
        let copiedBase = result(nil, ["ja": translation(copied: 2), "fr": translation()])
        XCTAssertEqual(verdict(copiedBase, result(nil, ["ja": translation(copied: 0), "fr": translation()]), .translation), .better)
        // 行の数が違う
        XCTAssertEqual(verdict(base, result(nil, ["ja": translation(lines: 11), "fr": translation()]), .translation),
                       .notComparable(.differentSize(casesBefore: 6, casesAfter: 6, linesBefore: 20, linesAfter: 21)))
        let changes = ExamComparison.compare(before: base, after: result(nil, ["ja": translation(chrF: 60), "fr": translation()]))
        XCTAssertEqual(changes.first?.changes, [ExamCountChange(name: "chrF", target: "ja", before: 50, after: 60, improved: true)])
    }

    /// 前後で区分が変わった行の一覧
    func testChangedLines() {
        func line(_ id: String, _ i: Int, _ kind: AuditLineOutcome.Kind) -> AuditLineOutcome {
            AuditLineOutcome(caseID: id, index: i, source: "s\(i)", expected: "e", output: kind == .fixed ? "e" : "s\(i)",
                             suggested: "s", kind: kind)
        }
        let changed = ExamComparison.auditLineChanges(before: [line("a", 0, .missed), line("a", 1, .clean)],
                                                      after: [line("a", 0, .fixed), line("a", 1, .clean)])
        XCTAssertEqual(changed.map(\.lines), [[0]])
        XCTAssertEqual(changed.first?.before, "missed")
        XCTAssertEqual(changed.first?.after, "fixed")
        var t1 = TranslationLineOutcome(caseID: "t", lines: [0, 1], target: "ja", source: "a b", reference: nil, output: "x",
                                        kind: .translated)
        var t2 = t1
        t2.copied = true
        XCTAssertEqual(ExamComparison.translationLineChanges(before: [t1], after: [t1]), [])
        let tc = ExamComparison.translationLineChanges(before: [t1], after: [t2])
        XCTAssertEqual(tc.first?.before, "translated")
        XCTAssertEqual(tc.first?.after, "translated+copied")
        t1.lines = [0]
        XCTAssertEqual(ExamComparison.translationLineChanges(before: [t1], after: [t2]).count, 1)
    }

    /// 命令行の `--eval-llm --baseline` の比べの文 (Core に移す前と 1 字も同じ)
    func testEvalLLMComparisonLines() {
        func report(_ a: AuditEvalScore, _ t: [String: TranslationEvalScore], model: String) -> LLMEvalReport {
            LLMEvalReport(model: model, adapter: model == "new.gguf" ? "lora.gguf" : nil, ledgerEntries: 0, sets: ["s.json"],
                          audit: a, translation: TranslationEvalScore(), translationByTarget: t, details: [])
        }
        let before = report(audit(), ["ja": translation(), "fr": translation()], model: "old.gguf")
        let now = report(audit(fixed: 6, missed: 3, harmed: 1), ["ja": translation(inTarget: 9, chrF: 47.25)], model: "new.gguf")
        let result = LLMEvalComparison.compare(now, with: before)
        XCTAssertTrue(result.worse)
        XCTAssertEqual(result.lines, [
            "compared with old.gguf:",
            "  fixed automatically 5 -> 6 (+1), fixed incl. suggestions 6 -> 7 (+1)",
            "  harmed 0 -> 1 (+1), wrong fixes 0 -> 0 (+0), false suggestions 0 -> 0 (+0)",
            "  ja: translated 10 -> 10 (+0), in the target language 10 -> 9 (-1), numbers kept 0 -> 0 (+0), "
                + "terms kept 0 -> 0 (+0), copied 0 -> 0 (+0), repeated 0 -> 0 (+0), chrF 50.00 -> 47.25",
            "  worse: ja: in the target language 10 -> 9",
            "  worse: ja: chrF 50.00 -> 47.25",
            "RESULT: WORSE than the baseline (do not use this change)"
        ])
        // 前の結果のほうが直せた数が多い (7 > 6) ので、逆向きも悪くなった
        let reverse = LLMEvalComparison.compare(before, with: now)
        XCTAssertEqual(reverse.lines.first, "compared with new.gguf + lora.gguf:")
        XCTAssertTrue(reverse.worse)
        let same = LLMEvalComparison.compare(before, with: before)
        XCTAssertEqual(same.lines.last, "RESULT: not worse than the baseline")
        XCTAssertFalse(same.worse)
    }
}

/// テストの結果の置き場
final class ExamResultStoreTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-exam-results-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func result(_ i: Int) throws -> ExamResult {
        let exam = BuiltInExams.standardShort
        let audit = try ExamRunner.runAudit(ExamSet(id: exam.id, audit: Array(exam.audit.prefix(1))), conditions: .evalDefaults,
                                            generator: nil, modelName: nil)
        return ExamResult(date: ModelStateTests.date.addingTimeInterval(Double(i)), exam: exam, conditions: .evalDefaults,
                          model: "m\(i)", audit: audit, translation: nil)
    }

    func testSaveListLoadDelete() throws {
        let store = ExamResultStore(directory: root)
        let a = try result(1), b = try result(2)
        XCTAssertNil(try store.save(a))
        try store.save(b)
        XCTAssertEqual(store.list().results.map(\.id), [b.id, a.id])
        XCTAssertEqual(store.list().results.first?.headline, b.headline)
        XCTAssertEqual(store.list().results.first?.roles, [.audit])
        let loaded = try store.load(a.id)
        XCTAssertEqual(loaded.id, a.id)
        XCTAssertEqual(loaded.audit?.lines, a.audit?.lines)
        try store.delete(a.id)
        XCTAssertEqual(store.list().results.map(\.id), [b.id])
        XCTAssertThrowsError(try store.load(a.id))
        XCTAssertThrowsError(try store.delete(a.id))
    }

    func testKeepsTheNewest100() throws {
        let store = ExamResultStore(directory: root)
        let template = try result(0)
        for i in 0..<(ExamResultStore.limit + 2) {
            var r = template
            r.id = UUID().uuidString.lowercased()
            r.date = ModelStateTests.date.addingTimeInterval(Double(i))
            try store.save(r)
        }
        let listed = store.list().results
        XCTAssertEqual(listed.count, ExamResultStore.limit)
        XCTAssertEqual(listed.last?.date, ModelStateTests.date.addingTimeInterval(2))
        let files = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0 != "index.json" }
        XCTAssertEqual(files.count, ExamResultStore.limit)
    }

    /// 読めない index は、名前を変えてよけ、結果のファイルから一覧を作り直す
    func testUnreadableIndexIsSetAsideAndRebuilt() throws {
        let store = ExamResultStore(directory: root)
        let first = try result(1)
        try store.save(first)
        try Data("[broken".utf8).write(to: store.indexURL)
        let listing = store.list()
        XCTAssertEqual(listing.results.map(\.id), [first.id])
        XCTAssertEqual(listing.results.first, ExamResultSummary(first))
        XCTAssertTrue(listing.setAside?.lastPathComponent.hasPrefix("index.unreadable-") ?? false)
        let next = try result(2)
        try store.save(next)
        XCTAssertEqual(store.list().results.map(\.id), [next.id, first.id])
        XCTAssertNil(store.list().setAside)
    }

    /// index が無い時も、結果のファイルから作り直す。読めない結果のファイルは、一覧に入れず、消さない
    func testMissingIndexIsRebuiltAndUnreadableFilesAreKept() throws {
        let store = ExamResultStore(directory: root)
        let a = try result(1), b = try result(2)
        try store.save(a)
        try store.save(b)
        try FileManager.default.removeItem(at: store.indexURL)
        let broken = root.appendingPathComponent("0123abcd-broken.json")
        try Data("{ nope".utf8).write(to: broken)
        let listing = store.list()
        XCTAssertEqual(listing.results.map(\.id), [b.id, a.id])
        XCTAssertNil(listing.setAside)
        XCTAssertTrue(FileManager.default.fileExists(atPath: broken.path))
        // 作り直した後の保存・消すは、今までどおり
        try store.delete(a.id)
        XCTAssertEqual(store.list().results.map(\.id), [b.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: broken.path))
    }
}

/// 自分の問題集で、答え (取り分けた直しの正しい語・取り分けた訳) が、LLM への依頼の文に入らない事。
/// (台帳のほかの直しが同じ正しい語を持つ時に、それが語彙のヒントに入るのは、学びが効いた形なので、そのままでよい。
/// ここでは、その語を持つ直しが、ほかに無い場合で見る)
final class OwnExamLeakTests: XCTestCase {
    /// 正しい語が、互いの頭と重ならない台帳 ("rightword1x" は "rightword10x" の頭にならない)
    private static func ledger() -> CorrectionLedger {
        CorrectionLedger(corrections: (0..<60).map { i in
            LearnedCorrection(wrong: "wrongword\(i)x", right: "rightword\(i)x", language: "en", accepted: 2,
                              example: "We talked about wrongword\(i)x today.", updated: ModelStateTests.date)
        })
    }

    private static func memory() -> TranslationMemory {
        TranslationMemory(sentences: (0..<40).map { i in
            RememberedTranslation(source: "This is the test sentence number \(i) for the memory.", sourceLanguage: "en",
                                  target: "ja", translation: "記憶のための試しの文、番号 \(i) 番です。",
                                  heldOut: TranslationMemory.isHeldOut(TranslationMemory.normalizedSource(
                                    "This is the test sentence number \(i) for the memory.")),
                                  updated: ModelStateTests.date)
        })
    }

    func testHeldOutAnswersAreNotInThePrompts() throws {
        let ledger = Self.ledger()
        let memory = Self.memory()
        let exam = OwnExamBuilder.build(ledger: ledger, memory: memory, cleanLines: [], detector: nil)
        let held = ledger.corrections.filter(OwnExamBuilder.isHeldOut)
        let kept = ledger.corrections.filter { !OwnExamBuilder.isHeldOut($0) }
        XCTAssertFalse(held.isEmpty)
        XCTAssertFalse(exam.translation.isEmpty, "the memory has held-out sentences")
        let state = ModelState(settings: [.useLedger: .bool(true), .reuseTranslationMemory: .bool(true)], ledger: ledger,
                               memory: memory)
        let conditions = ExamConditions(state: state)
        // 監査
        let auditGen = FakeGenerator(fakeAnswer)
        _ = try ExamRunner.runAudit(exam, conditions: conditions, generator: auditGen, modelName: "m")
        let auditText = auditGen.prompts.map { $0.system + "\n" + $0.user }.joined(separator: "\n")
        XCTAssertFalse(auditGen.prompts.isEmpty)
        for c in held { XCTAssertFalse(auditText.contains(c.right), "held-out answer in the audit prompt: \(c.right)") }
        // 見る事に意味が在る確かめ: 取り分けていない直しの正しい語は、語彙のヒントに入っている
        XCTAssertTrue(kept.contains { auditText.contains($0.right) })
        // 翻訳
        let translationGen = FakeGenerator(fakeAnswer)
        _ = try ExamRunner.runTranslation(exam, conditions: conditions, generator: translationGen, detector: nil)
        let translationText = translationGen.prompts.map { $0.system + "\n" + $0.user }.joined(separator: "\n")
        XCTAssertFalse(translationGen.prompts.isEmpty)
        for c in held { XCTAssertFalse(translationText.contains(c.right), "held-out answer in the translation prompt: \(c.right)") }
        for entry in memory.sentences where entry.heldOut {
            XCTAssertFalse(translationText.contains(entry.translation), "held-out translation in the prompt: \(entry.translation)")
        }
    }
}

/// 途中で取り消すと、取り消しの失敗を投げ、途中までの部分を返さない
final class ExamCancelTests: XCTestCase {
    func testCancelThrowsWithoutAPart() {
        let exam = BuiltInExams.standardShort
        var calls = 0
        let cancelSoon: () -> Bool = {
            calls += 1
            return calls > 3
        }
        var audit: ExamAuditPart?
        XCTAssertThrowsError(audit = try ExamRunner.runAudit(exam, conditions: .evalDefaults, generator: FakeGenerator(fakeAnswer),
                                                             modelName: "m", shouldCancel: cancelSoon)) { error in
            XCTAssertEqual(error as? LLMError, .cancelled, "\(error)")
        }
        XCTAssertNil(audit)
        calls = 0
        var translation: ExamTranslationPart?
        XCTAssertThrowsError(translation = try ExamRunner.runTranslation(exam, conditions: .evalDefaults,
                                                                         generator: FakeGenerator(fakeAnswer), detector: nil,
                                                                         shouldCancel: cancelSoon)) { error in
            XCTAssertEqual(error as? LLMError, .cancelled, "\(error)")
        }
        XCTAssertNil(translation)
    }
}

/// 指紋: JSON にできなかった時は、空のデータの指紋にせず、ほかと合わない 1 回きりの印にする
final class ExamFingerprintTests: XCTestCase {
    func testUnencodableBodyNeverMatches() {
        let a = ExamSet.fingerprint(of: nil)
        let b = ExamSet.fingerprint(of: nil)
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(a.hasPrefix("unencodable-"))
        XCTAssertNotEqual(a, ModelDigest.sha256(Data()))
        XCTAssertEqual(ExamSet.fingerprint(of: Data("x".utf8)), ModelDigest.sha256(Data("x".utf8)))
        XCTAssertEqual(BuiltInExams.standardShort.fingerprint, BuiltInExams.standardShort.fingerprint)
    }
}
