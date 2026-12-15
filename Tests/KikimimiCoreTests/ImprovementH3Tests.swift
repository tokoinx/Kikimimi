import XCTest
@testable import KikimimiCore

/// 決まり = 言葉 + 例 (区切り H3-c): 見つける仕組みとのつなぎ・LLM の決まりの検査・測り・書き方の数・判定
final class ImprovementH3Tests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("improve-h3-" + UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private var proposalStore: ImprovementProposalStore { ImprovementProposalStore(directory: dir.appendingPathComponent("p")) }
    private var resultStore: ExamResultStore { ExamResultStore(directory: dir.appendingPathComponent("r")) }

    private func state(rules: [TranslationRule] = [], terms: [TermPair] = []) throws -> ModelState {
        var memory = try ImprovementFixtures.syntheticMemory()
        memory.rules = rules
        memory.terms = terms
        return ModelState(settings: [.reuseTranslationMemory: .bool(true)], memory: memory)
    }

    private func request(_ state: ModelState, exams: [ExamSet] = [], generator: FakeGenerator, measure: Bool = false,
                         version: ImprovementPromptVersion = .v2, llmRules: Bool = true) -> ImprovementRequest {
        ImprovementRequest(state: state, exams: exams, language: .ja, generator: generator, modelName: "fake.gguf",
                           proposals: proposalStore, results: resultStore, measure: measure, date: ImprovementFixtures.date,
                           detector: nil, promptVersion: version, llmRules: llmRules)
    }

    /// 偽の LLM: 決まりを書かせる依頼には rules。翻訳は、覚えた決まりが依頼に在る時だけ だ・である調、無ければ です・ます調
    private func generator(rules: String = "NONE") -> FakeGenerator {
        FakeGenerator { prompt in
            if prompt.system.hasPrefix("You study how one person corrects") { return rules }
            guard prompt.system.lowercased().contains("translat") else { return "END\n" }
            let plain = prompt.user.contains("Preferences learned")
            var out = ""
            for line in prompt.user.components(separatedBy: "\n") {
                guard line.hasPrefix("["), let close = line.firstIndex(of: "]"),
                      let n = Int(line[line.index(after: line.startIndex)..<close]) else { continue }
                out += plain ? "[\(n)] 訳の文 \(n) を確かめた。\n" : "[\(n)] 訳の文 \(n) を確かめました。\n"
            }
            return out
        }
    }

    /// 標準の問題集の代わり: ja の 1 問 (2 行)
    private func exam() -> ExamSet {
        ExamSet(id: "standard-probe", translation: [
            TranslationEvalCase(id: "p-ja", language: "en", lines: ["We checked it.", "We sent it."], target: "ja",
                                references: ["確かめた。", "送った。"])
        ])
    }

    // MARK: つなぎ

    /// 作り物の見本で、見つけた案 (ja.endings.plain) が先頭に出る。例は利用者の訳と 1 字も違わない
    func testDetectedProposalComesFirstWithPersonExamples() throws {
        let s = try state()
        let run = try ImprovementRunner.run(request(s, generator: generator()))
        let first = try XCTUnwrap(run.proposals.first)
        XCTAssertEqual(first.detector, "ja.endings.plain")
        XCTAssertEqual(first.rule, StyleDetector.plainRuleText)
        XCTAssertEqual(run.styleFindings.map(\.origin), ["ja.endings.plain"])
        let examples = try XCTUnwrap(first.examples)
        XCTAssertGreaterThanOrEqual(examples.count, 2)
        let persons = Set(s.memory.sentences.map { TranslationRule.cleanedExample($0.translation) })
        XCTAssertTrue(examples.allSatisfy { persons.contains($0) }, "\(examples)")
        XCTAssertTrue(examples.allSatisfy { StyleDetector.matches(origin: "ja.endings.plain", $0) })
        let counts = try XCTUnwrap(first.detected)
        XCTAssertGreaterThanOrEqual(counts.personCounted, 5)
        XCTAssertEqual(counts.machineHits, 0, "the fake machine writes desu/masu")
        // 並び: 見つけた物 → 訳語 → LLM の決まり
        XCTAssertEqual(run.proposals.map { $0.detector != nil ? "detected" : $0.kind.rawValue }.prefix(3),
                       ["detected", ImprovementKind.term.rawValue, ImprovementKind.term.rawValue])
    }

    /// 同じ出どころの決まりが在れば、案は出ない。逆の向きは、案を出し、当てる時に置き換える
    func testSameOriginAndOppositeDirection() throws {
        let same = TranslationRule(text: "Plain.", target: "ja", origin: "ja.endings.plain")
        // 覚えた決まりがあっても です・ます調で訳す偽の LLM (今の訳が、まだ決まりに従っていない時)
        let run = try ImprovementRunner.run(request(try state(rules: [same]), generator: ImprovementFixtures.generator(),
                                                    llmRules: false))
        XCTAssertFalse(run.proposals.contains { $0.detector != nil })
        XCTAssertTrue(run.rejected.contains { $0.reason == .sameOrigin })
        let opposite = TranslationRule(text: StyleDetector.politeRuleText, target: "ja", origin: "ja.endings.polite")
        let s = try state(rules: [opposite])
        let run2 = try ImprovementRunner.run(request(s, generator: ImprovementFixtures.generator(), llmRules: false))
        let p = try XCTUnwrap(run2.proposals.first { $0.detector == "ja.endings.plain" })
        guard case .applied(let after, _) = s.applying(p) else { return XCTFail("not applied") }
        XCTAssertEqual(after.memory.ruleList(target: "ja").map(\.origin), ["ja.endings.plain"])
        XCTAssertEqual(after.memory.ruleList(target: "ja").first?.examples, p.examples)
    }

    /// LLM の決まり: 落とす語を含む物 (coveredByDetector)・依頼の例を写した物・同じ回の訳語と同じ物は落ちる。
    /// 断りの句は、仕組みが何も見つけていなくても足す。--no-llm-rules の時は、LLM に書かせない
    func testLLMRuleChecks() throws {
        let rules = "- 文末は、です・ます調にしない。\n- Use \"du\", not \"Sie\".\n- materiality は 重要性 と訳す。\n- 数字は半角で書く。\n" // l10n: keep
        let g = generator(rules: rules)
        let run = try ImprovementRunner.run(request(try state(), generator: g))
        let reasons = Dictionary(uniqueKeysWithValues: run.rejected.filter { $0.kind == .translationRule }.map { ($0.text, $0.reason) })
        XCTAssertEqual(reasons["文末は、です・ます調にしない。"], .coveredByDetector) // l10n: keep
        XCTAssertEqual(reasons["Use \"du\", not \"Sie\"."], .copiedPromptExample)
        XCTAssertEqual(reasons["materiality は 重要性 と訳す。"], .sameAsTerm) // l10n: keep
        XCTAssertEqual(run.proposals.filter { $0.kind == .translationRule && $0.detector == nil }.map(\.rule), ["数字は半角で書く。"]) // l10n: keep
        let system = try XCTUnwrap(g.prompts.first { $0.system.hasPrefix("You study") }?.system)
        XCTAssertTrue(system.contains("Do not write rules about sentence endings or the level of politeness"
                                      + " (desu/masu or da/dearu style); those are counted separately."))
        // 訳す先が ja でなければ、断りの句は無い。1 版には足さない
        XCTAssertFalse(ImprovementPrompt.system(language: .ja, target: "fr", version: .v2).contains("counted separately"))
        XCTAssertFalse(ImprovementPrompt.system(language: .ja, target: "ja", version: .v1,
                                                exclusions: ["x"]).contains("counted separately"))
        XCTAssertTrue(ImprovementPrompt.system(language: .ja, target: "de", version: .v2).contains("\"tu\", not \"vous\""))
        XCTAssertEqual(ImprovementFilter.promptExampleWords(target: "de"), ["tu", "vous"])
        // LLM に書かせない
        let quiet = generator(rules: "- 数字は半角で書く。\n") // l10n: keep
        let off = try ImprovementRunner.run(request(try state(), generator: quiet, llmRules: false))
        XCTAssertFalse(quiet.prompts.contains { $0.system.hasPrefix("You study") })
        XCTAssertNil(off.promptVersion)
        XCTAssertFalse(off.proposals.contains { $0.kind == .translationRule && $0.detector == nil })
    }

    /// 3 版: 番号の読み方 (足りない・範囲の外・重なり)。挙げた組が元になった直しで、support はその数
    func testVersion3Numbers() throws {
        XCTAssertEqual(ImprovementPrompt.splitNumbers("Use digits. [1, 4, 6]", pairCount: 8).numbers, [1, 4, 6])
        XCTAssertEqual(ImprovementPrompt.splitNumbers("Use digits. [1, 4, 6]", pairCount: 8).text, "Use digits.")
        XCTAssertEqual(ImprovementPrompt.splitNumbers("A. [2, 2, 9, 0, 3]", pairCount: 8).numbers, [2, 3])
        XCTAssertEqual(ImprovementPrompt.splitNumbers("A without numbers.", pairCount: 8).numbers, [])
        let g = generator(rules: "- 数字は半角で書く。 [1, 2, 3]\n- 読点を多く打つ。 [1, 1, 9]\n") // l10n: keep
        let run = try ImprovementRunner.run(request(try state(), generator: g, version: .v3))
        XCTAssertTrue(run.rejected.contains { $0.reason == .noSupport && $0.text.hasPrefix("読点を多く打つ。") }) // l10n: keep
        let p = try XCTUnwrap(run.proposals.first { $0.rule == "数字は半角で書く。" }, "\(run.rejected)") // l10n: keep
        XCTAssertEqual(p.support, 3)
        XCTAssertEqual(p.evidence, Array(run.shownPairs.prefix(3).map(\.evidence)))
        let system = try XCTUnwrap(g.prompts.first { $0.system.hasPrefix("You study") }?.system)
        XCTAssertTrue(system.contains("in square brackets, like [1, 4, 6]."))
        XCTAssertTrue(system.contains("ending with the example numbers in square brackets."))
        let listed = Set(run.shownPairs.prefix(3).map { TranslationRule.cleanedExample($0.person) })
        XCTAssertTrue((p.examples ?? []).allSatisfy { listed.contains($0) })
    }

    // MARK: 測り

    /// 測る時: 例の組を外して確かめ、書き方の数 (元になった文・問題集) を写す。標準の問題集は点検の数だけで判定する
    func testMeasuringHoldsOutExamplesAndCountsStyle() throws {
        let run = try ImprovementRunner.run(request(try state(), exams: [exam()], generator: generator(), measure: true,
                                                    llmRules: false))
        let p = try XCTUnwrap(run.proposals.first { $0.detector == "ja.endings.plain" })
        let check = try XCTUnwrap(p.materialCheck)
        let excluded = try XCTUnwrap(check.excludedExamples)
        // 外した数 == 材料の中に在る例の組の数 (この見本では 0 より大きい。区切り I で、0 でも通る穴を塞いだ)
        guard case .success(let material) = ImprovementMaterial.select(from: try state().memory) else {
            return XCTFail("no material")
        }
        let inMaterial = Set(material.entries.map { TranslationRule.cleanedExample($0.translation) })
        let expected = (p.examples ?? []).filter { inMaterial.contains($0) }.count
        XCTAssertGreaterThan(expected, 0)
        XCTAssertEqual(excluded, expected)
        XCTAssertEqual(check.lines + excluded, run.materialUsed)
        let styles = try XCTUnwrap(p.styleCheck)
        XCTAssertEqual(styles.map(\.place), ["material", "standard-probe"])
        XCTAssertEqual(styles[0].before, 0)
        XCTAssertEqual(styles[0].after, styles[0].lines)
        XCTAssertEqual([styles[1].before, styles[1].after, styles[1].lines], [0, 2, 2])
        XCTAssertEqual(p.measurements.first?.basis, .checksOnly)
    }

    /// 判定: 標準の問題集の点検だけの見方。点検の数が減れば worse、chrF だけなら変わらない。段 2 の比べは前と同じ
    func testChecksOnlyVerdict() {
        var a = TranslationEvalScore(), b = TranslationEvalScore()
        a.lines = 2
        a.cases = 1
        a.translated = 2
        a.chrF = 80
        b = a
        b.chrF = 60
        XCTAssertFalse(ExamComparison.translationChecksWorse(["ja": b], than: ["ja": a]))
        XCTAssertFalse(ExamComparison.translationIsBetter(["ja": a], than: ["ja": b], closeness: false))
        XCTAssertTrue(ExamComparison.translationIsBetter(["ja": a], than: ["ja": b]))
        XCTAssertFalse(LLMEval.translationRegressions(["ja": b], baseline: ["ja": a]).isEmpty, "stage 2 still counts chrF")
        b.translated = 1
        XCTAssertTrue(ExamComparison.translationChecksWorse(["ja": b], than: ["ja": a]))
    }

    /// もう要らない古い案: 今回落ちた案と同じハッシュで new のまま在る物は消え、数を知らせる。見送った案は触らない
    func testStaleProposalsAreRemoved() throws {
        let term = ImprovementTerm(source: "materiality", translation: "重要性", target: "ja")
        let old = ImprovementProposal.term(term, created: ImprovementFixtures.date)
        try proposalStore.save(old)
        var decided = ImprovementProposal.term(ImprovementTerm(source: "engagement", translation: "監査業務", target: "ja"),
                                               created: ImprovementFixtures.date)
        decided.status = .dismissed
        try proposalStore.save(decided)
        // 辞書にもう在る → 訳語の案は alreadyInDictionary で落ちる
        let s = try state(terms: [TermPair(source: "materiality", translation: "重要性", target: "ja"),
                                  TermPair(source: "engagement", translation: "監査業務", target: "ja")])
        let run = try ImprovementRunner.run(request(s, exams: [exam()], generator: generator(), measure: true, llmRules: false))
        XCTAssertEqual(run.removedStale, 1)
        XCTAssertTrue(run.notices.contains(.removedStale(count: 1)))
        let left = proposalStore.list().proposals
        XCTAssertFalse(left.contains { $0.id == old.id })
        XCTAssertTrue(left.contains { $0.id == decided.id })
    }
}
