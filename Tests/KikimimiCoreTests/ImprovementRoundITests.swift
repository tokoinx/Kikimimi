import XCTest
@testable import KikimimiCore

/// 区切り I (仕上げ): LLM の決まりは既定で切・見つける仕組みは同じ行で数える・文末の分け方・例の文・訳語の案・見積もり・小さい物
final class ImprovementRoundITests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("improve-i-" + UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private var proposalStore: ImprovementProposalStore { ImprovementProposalStore(directory: dir.appendingPathComponent("p")) }
    private var resultStore: ExamResultStore { ExamResultStore(directory: dir.appendingPathComponent("r")) }

    /// 既定のままの依頼 (llmRules・promptVersion・styleDetectors を渡さない)
    private func request(_ memory: TranslationMemory, exams: [ExamSet] = [], generator: FakeGenerator,
                         measure: Bool = false) -> ImprovementRequest {
        ImprovementRequest(state: ModelState(settings: [.reuseTranslationMemory: .bool(true)], memory: memory), exams: exams,
                           language: .ja, generator: generator, modelName: "fake.gguf", proposals: proposalStore,
                           results: resultStore, measure: measure, date: ImprovementFixtures.date, detector: nil)
    }

    /// 偽の LLM: 翻訳は、番号の行ごとに です・ます調の訳を返す。fixed の語を含む行は、その訳を返す
    private func generator(fixed: [(when: String, answer: String)] = []) -> FakeGenerator {
        FakeGenerator { prompt in
            if prompt.system.hasPrefix("You study how one person corrects") { return "- 数字は半角で書く。 [1, 2, 3]\n" } // l10n: keep
            guard prompt.system.lowercased().contains("translat") else { return "END\n" }
            var out = ""
            for line in prompt.user.components(separatedBy: "\n") {
                guard line.hasPrefix("["), let close = line.firstIndex(of: "]"),
                      let n = Int(line[line.index(after: line.startIndex)..<close]) else { continue }
                if let f = fixed.first(where: { line.contains($0.when) }) {
                    out += "[\(n)] \(f.answer)\n"
                } else {
                    out += "[\(n)] 訳の文 \(n) を確かめました。\n"
                }
            }
            return out
        }
    }

    private func exam() -> ExamSet {
        ExamSet(id: "standard-probe", translation: [
            TranslationEvalCase(id: "p-ja", language: "en", lines: ["We checked it.", "We sent it."], target: "ja",
                                references: ["確かめた。", "送った。"])
        ])
    }

    // MARK: I-1

    /// 既定のままでは、決まりを書かせる依頼が LLM に 1 回も行かない。段 rules も進みに出ない
    func testLLMRulesAreOffByDefault() throws {
        let g = generator()
        var stages: [ImprovementStage] = []
        let run = try ImprovementRunner.run(request(try ImprovementFixtures.syntheticMemory(), generator: g),
                                            onProgress: { stages.append($0.stage) })
        XCTAssertEqual(g.prompts.filter { $0.system.hasPrefix("You study") }.count, 0)
        XCTAssertFalse(g.prompts.isEmpty, "the retranslation still asks the LLM")
        XCTAssertFalse(stages.contains(.rules))
        XCTAssertNil(run.promptVersion)
        XCTAssertNil(run.rawAnswer)
        XCTAssertEqual(ImprovementPrompt.defaultVersion, .v3)
        XCTAssertFalse(run.proposals.contains { $0.kind == .translationRule && $0.detector == nil })
        XCTAssertTrue(run.proposals.contains { $0.detector == "ja.endings.plain" })
    }

    /// 1・2 版では、LLM の決まりに例を付けない
    func testVersions1And2HaveNoExamples() throws {
        for version in [ImprovementPromptVersion.v1, .v2] {
            let g = FakeGenerator { prompt in
                if prompt.system.hasPrefix("You study") { return "- 数字は半角で書く。\n" } // l10n: keep
                return ImprovementFixtures.generator().respond(prompt)
            }
            var r = request(try ImprovementFixtures.syntheticMemory(), generator: g)
            r.llmRules = true
            r.promptVersion = version
            let run = try ImprovementRunner.run(r)
            let p = try XCTUnwrap(run.proposals.first { $0.rule == "数字は半角で書く。" }, "\(version)") // l10n: keep
            XCTAssertNil(p.examples, "\(version)")
        }
    }

    // MARK: I-2

    /// 直しが 30 件・訳し直しが 20 行: 利用者の側の数えた数は 20 以下で、見た行の数が入る
    func testDetectorCountsTheSameLines() throws {
        let entries = (0..<30).map { i in
            ImprovementFixtures.entry("We checked item number \(i).", "項目 \(i) を確かめました。", "項目 \(i) を確かめた。",
                                      minutes: i)
        }
        let run = try ImprovementRunner.run(request(TranslationMemory(sentences: entries), generator: generator()))
        let f = try XCTUnwrap(run.styleFindings.first)
        XCTAssertLessThanOrEqual(f.personCounted, 20)
        XCTAssertEqual(f.lines, run.materialUsed - run.untranslatedLines)
        XCTAssertEqual(f.personCounted, f.lines)
        XCTAssertEqual(f.machineCounted, f.lines)
    }

    /// 機械の側で分けられた行が 4 の時は、見つけない。今の訳が空の行は、利用者の側からも外れる
    func testDetectorNeedsFiveOnBothSides() {
        let person = (0..<6).map { "項目 \($0) を確かめた。" }
        let machine = ["確かめました。", "送りました。", "終わりました。", "見ました。", "監査報告書", "付録を参照"]
        let d = StyleDetector.applicable(to: "ja")[0]
        XCTAssertNil(d.detect(StyleInput(person: person, machine: machine), target: "ja"))
        XCTAssertNotNil(d.detect(StyleInput(person: person, machine: Array(machine.prefix(4)) + ["残りました。", "来ました。"]),
                                 target: "ja"))
        func line(_ id: String, _ reference: String, _ output: String?) -> TranslationLineOutcome {
            TranslationLineOutcome(caseID: id, lines: [0], target: "ja", source: "s", reference: reference, output: output,
                                   kind: output == nil ? .untranslated : .translated)
        }
        let part = ExamTranslationPart(score: TranslationEvalScore(), byTarget: [:],
                                       lines: [line("a", "確かめた。", "確かめました。"), line("b", "送った。", ""),
                                               line("c", "見た。", nil), line("d", "来た。", " ")],
                                       details: [], cases: 4, lineCount: 4, seconds: 0, referenceOnly: false)
        XCTAssertEqual(ImprovementRunner.styleLines(part), [StyleInput.Pair(person: "確かめた。", machine: "確かめました。")])
    }

    // MARK: I-3

    func testJapaneseEndingCases() {
        let polite = ["確かめました。", "確かめましたが、", "送りますので", "そうですから。", "そうですけど", "よいでしょうかね?",
                      "ご確認ください。", "ご確認下さい", "ありません。", "行きましょう!", "そうですよね", "終わりました😊",
                      "確かめましたが".decomposedStringWithCanonicalMapping]
        let plain = ["確かめた。", "重要である。", "そうだが、", "必要か。", "見直す", "低い。", "行かない", "そうだろう",
                     "記録すること", "終わった❤️"]
        let none = ["付録を参照", "監査報告書", "3 月", "OK", "", "。"]
        for t in polite { XCTAssertEqual(StyleDetector.japaneseEnding(t), .polite, t) }
        for t in plain { XCTAssertEqual(StyleDetector.japaneseEnding(t), .plain, t) }
        for t in none { XCTAssertNil(StyleDetector.japaneseEnding(t), t) }
    }

    // MARK: I-4

    /// 囲みの字を含む訳は例の候補にならない。保存した例に 」 が在っても、依頼の行の 「 と 」 の数が合う。全角の空白は残る
    func testExampleQuotesAndSpaces() {
        let quoted = ImprovementEvidence(source: "s", machine: "x", person: "「確認済み」と表示する。")
        let a = ImprovementEvidence(source: "s", machine: "x", person: "監査の計画を決めた。")
        let b = ImprovementEvidence(source: "s", machine: "x", person: "数の合計を確かめた。")
        XCTAssertEqual(ImprovementExamples.choose([quoted, a, b], target: "ja").map(\.person), [b.person, a.person])
        let other = ImprovementEvidence(source: "s", machine: "x", person: "『確認済み』と表示した。")
        XCTAssertTrue(ImprovementExamples.choose([other, a], target: "ja").contains(other), "other quotes stay")
        let rule = TranslationRule(text: "常体にする。", target: "ja", examples: ["彼は「済み」と言った。", "確かめた。"]) // l10n: keep
        let line = rule.promptText
        XCTAssertEqual(line.filter { $0 == "「" }.count, line.filter { $0 == "」" }.count)
        XCTAssertEqual(line.filter { $0 == "「" }.count, 2)
        XCTAssertEqual(rule.examples.first, "彼は「済み」と言った。", "the stored example is not rewritten") // l10n: keep
        let en = TranslationRule(text: "Use plain words.", target: "en", examples: ["He said “done”.", "We checked it."])
        XCTAssertEqual(en.promptText.filter { $0 == "“" }.count, 2)
        XCTAssertEqual(TranslationRule.cleanedExample("  一つ　二つ  三つ\n\t 四つ "), "一つ　二つ  三つ 四つ")
        XCTAssertEqual(TranslationRule.cleanedExample("a\tb"), "a\tb")
    }

    // MARK: I-5

    /// 訳語: 今の LLM が原語を含む行の全部で使っていれば案にしない。一部なら案にして数を持つ。行が 0 なら数は nil
    func testTermAlreadyUsedByModel() throws {
        let all = try ImprovementRunner.run(request(TranslationMemory(sentences: ImprovementFixtures.termEntries()),
                                                    generator: generator(fixed: [("audit fee", "監査手数料の行だ。")])))
        let rejected = try XCTUnwrap(all.rejected.first { $0.reason == .alreadyUsedByModel }, "\(all.rejected)")
        XCTAssertEqual(rejected.text, "audit fee => 監査手数料")
        XCTAssertEqual(rejected.modelUse, ImprovementModelUse(used: 3, lines: 3))
        XCTAssertFalse(all.proposals.contains { $0.term?.source == "audit fee" })

        let some = try ImprovementRunner.run(request(TranslationMemory(sentences: ImprovementFixtures.termEntries()),
                                                     generator: generator(fixed: [("rose", "監査手数料が上がった。")])))
        let p = try XCTUnwrap(some.proposals.first { $0.term?.source == "audit fee" }, "\(some.rejected)")
        XCTAssertEqual(p.modelUse, ImprovementModelUse(used: 1, lines: 3))

        let none = try ImprovementRunner.run(request(TranslationMemory(sentences: ImprovementFixtures.termEntries()),
                                                     generator: generator(fixed: [("audit fee", "")])))
        let q = try XCTUnwrap(none.proposals.first { $0.term?.source == "audit fee" }, "\(none.rejected)")
        XCTAssertNil(q.modelUse)
    }

    // MARK: I-6

    /// 見積もりの幅 (少ない時 ≤ 多い時)。知らせた案の数が、実際に測った案の数と同じ
    func testEstimateRangeAndPlanned() throws {
        let range = ImprovementRunner.estimatedRange(materialLines: 20, maxRules: 1, maxTerms: 3, target: "ja", exams: [exam()],
                                                     modelBytes: nil, measured: nil)
        XCTAssertLessThan(range.lowerBound, range.upperBound)
        XCTAssertEqual(range.lowerBound, ImprovementRunner.estimatedSeconds(materialLines: 20, rules: 0, terms: 0, target: "ja",
                                                                             exams: [exam()], modelBytes: nil, measured: nil))
        var planned: [ImprovementProgress] = []
        let run = try ImprovementRunner.run(request(try ImprovementFixtures.syntheticMemory(), exams: [exam()],
                                                    generator: generator(), measure: true),
                                            onProgress: { if $0.stage == .planned { planned.append($0) } })
        XCTAssertEqual(planned.count, 1)
        XCTAssertEqual(planned.first?.plannedProposals, run.proposals.count)
        XCTAssertGreaterThan(run.proposals.count, 0)
        XCTAssertGreaterThanOrEqual(planned.first?.remainingSeconds ?? -1, 0)
    }

    // MARK: I-7

    /// 取り分けた直しは、例の文・見つける仕組み・LLM への依頼の文・材料の確かめ・訳語の数えの、どこにも入らない
    func testHeldOutCorrectionsGoNowhere() throws {
        var entries = try ImprovementFixtures.syntheticMemory().sentences
        for i in 0..<4 {
            entries.append(ImprovementFixtures.entry("ZZHELDOUT number \(i) was checked.", "ZZHELDOUT \(i) を確かめました。",
                                                     "取分印 \(i) を確かめた。", heldOut: true, minutes: 1000 + i))
        }
        let marks = ["ZZHELDOUT", "取分印"]
        func clean(_ text: String) -> Bool { !marks.contains { text.contains($0) } }
        let g = FakeGenerator { prompt in
            if prompt.system.hasPrefix("You study") { return "- 数字は半角で書く。 [1, 2, 3]\n" } // l10n: keep
            return ImprovementFixtures.generator().respond(prompt)
        }
        var r = request(TranslationMemory(sentences: entries), exams: [exam()], generator: g, measure: true)
        r.llmRules = true
        let run = try ImprovementRunner.run(r)
        XCTAssertEqual(run.heldOutExcluded, entries.filter(\.heldOut).count)
        XCTAssertGreaterThanOrEqual(run.heldOutExcluded, 4)
        // (a) 例の文 (b) 見つける仕組みに渡した訳 (訳し直した組) (c) 依頼の文の全部 (d) 材料の確かめ (e) 訳語の数え
        XCTAssertTrue(run.proposals.flatMap { $0.examples ?? [] }.allSatisfy(clean))
        XCTAssertTrue(run.retranslated.allSatisfy { clean($0.source) && clean($0.person) && clean($0.machine) })
        XCTAssertTrue(g.prompts.allSatisfy { clean($0.system) && clean($0.user) }, "a held-out mark reached the LLM")
        XCTAssertTrue(g.prompts.contains { $0.system.hasPrefix("You study") })
        XCTAssertTrue(run.proposals.flatMap(\.evidence).allSatisfy { clean($0.source) && clean($0.person) && clean($0.machine) })
        XCTAssertTrue(run.termFindings.allSatisfy { clean($0.source) && clean($0.translation) })
        XCTAssertTrue(run.rejected.allSatisfy { clean($0.text) })
        let f = try XCTUnwrap(run.styleFindings.first)
        XCTAssertEqual(f.lines, run.materialUsed - run.untranslatedLines)
    }

    /// 読み込みの上限: 訳す先ごとの、言葉の合計 600 字・例の合計 600 字を超えるファイル
    func testReadLimitsOnTotals() throws {
        let words = (0..<8).map { ["text": String(repeating: "あ", count: 150) + "\($0)", "target": "ja"] as [String: Any] }
        let examples = (0..<8).map { i in
            ["text": "Rule \(i).", "target": "en", "examples": (0..<3).map { _ in String(repeating: "e", count: 90) }] as [String: Any]
        }
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "rules": words + examples])
        let m = try JSONDecoder().decode(TranslationMemory.self, from: data)
        let ja = m.ruleList(target: "ja")
        XCTAssertLessThanOrEqual(ja.reduce(0) { $0 + $1.text.count }, TranslationRule.maxTotalLength)
        XCTAssertEqual(ja.count, 3)
        let en = m.ruleList(target: "en")
        XCTAssertEqual(en.count, 8, "the rules stay; only examples over the total are dropped")
        XCTAssertLessThanOrEqual(en.reduce(0) { $0 + $1.examples.reduce(0) { $0 + $1.count } },
                                 TranslationRule.maxExamplesTotalLength)
        XCTAssertEqual(en.reduce(0) { $0 + $1.examples.count }, 6)
    }

    // MARK: I-8

    func testSplitNumbersVariants() {
        XCTAssertEqual(ImprovementPrompt.splitNumbers("Use digits. [1, 4, 6]。", pairCount: 8).numbers, [1, 4, 6])
        XCTAssertEqual(ImprovementPrompt.splitNumbers("Use digits. [1, 4, 6] . ", pairCount: 8).numbers, [1, 4, 6])
        XCTAssertEqual(ImprovementPrompt.splitNumbers("Use digits. [1, 4, 6]．", pairCount: 8).text, "Use digits.")
        XCTAssertEqual(ImprovementPrompt.splitNumbers("数字は半角。［１、２、３］", pairCount: 8).numbers, [1, 2, 3]) // l10n: keep
        XCTAssertEqual(ImprovementPrompt.splitNumbers("数字は半角。［１、２、３］", pairCount: 8).text, "数字は半角。") // l10n: keep
        XCTAssertEqual(ImprovementPrompt.splitNumbers("A [1, ２, 3]", pairCount: 8).numbers, [1, 2, 3])
        XCTAssertEqual(ImprovementPrompt.splitNumbers("No numbers here.", pairCount: 8).text, "No numbers here.")
    }

    func testCoveredWordsForEndings() {
        let words = StyleDetector.applicable(to: "ja")[0].coveredWords
        for w in ["文末", "語尾", "断定調", "だ調", "です調", "ます調", "casual", "keigo", "honorific", "sentence ending"] {
            XCTAssertTrue(words.contains(w), w)
        }
        XCTAssertEqual(ImprovementFilter.check(["語尾は、だ調にそろえる。"], examples: [], instructions: "", dismissed: [], // l10n: keep
                                               target: "ja", covered: words).rejected.first?.reason, .coveredByDetector)
    }

    /// 問題集の名前が重ならない
    func testExamNameIsNotDoubled() {
        let standard = ExamSet(id: BuiltInExams.shortID + "-translation", translation: BuiltInExams.standardShort.translation)
        XCTAssertEqual(standard.translationOnly(target: "ja").id, "standard-short-translation-ja")
        XCTAssertEqual(exam().translationOnly(target: "ja").id, "standard-probe-translation-ja")
    }

    /// 書く先の守り: 大文字・小文字を区別しない (まだ無いファイルも、在る所まで親をたどる)
    func testToolPathsIgnoreCase() throws {
        let app = dir.appendingPathComponent("Guard/App")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        XCTAssertTrue(ToolPaths.isInside(dir.appendingPathComponent("GUARD/app/new/report.json").path, folder: app.path))
        XCTAssertTrue(ToolPaths.isInside(app.path.uppercased(), folder: app.path))
        XCTAssertFalse(ToolPaths.isInside(dir.appendingPathComponent("guard/apple/report.json").path, folder: app.path))
    }

    /// setRule: 例の上限は、言葉の上限とは別の訳 (examplesFull) で返す
    func testExamplesFullIsItsOwnReason() {
        var m = TranslationMemory()
        XCTAssertEqual(m.setRule(text: "A.", target: "en", examples: ["1", "2", "3", "4"]), .failure(.examplesFull))
        XCTAssertEqual(m.setRule(text: "A.", target: "en", examples: [String(repeating: "x", count: 101)]),
                       .failure(.examplesFull))
        for i in 0..<6 {
            _ = m.setRule(text: "Rule \(i).", target: "en", examples: [String(repeating: "y", count: 100)])
        }
        XCTAssertEqual(m.setRule(text: "B.", target: "en", examples: ["z"]), .failure(.examplesFull))
        XCTAssertEqual(m.setRule(text: String(repeating: "w", count: 201), target: "en"), .failure(.tooLong))
        guard case .notApplied(let reason) = ModelState(settings: [.reuseTranslationMemory: .bool(true)], memory: m)
            .applying({
                var p = ImprovementProposal.rule("C.", target: "en", created: ImprovementFixtures.date)
                p.examples = ["z"]
                return p
            }()) else { return XCTFail("applied") }
        XCTAssertEqual(reason, .examplesFull)
    }
}
