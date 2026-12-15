import Foundation
import XCTest
@testable import KikimimiCore

/// 自己改善の試験で使う見本と偽の LLM
enum ImprovementFixtures {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// 見本の直し (主の会話が書いた作り物。`Tests/Fixtures/improve-pairs-synthetic-ja.json`)。
    /// 好みは 3 つ: だ・である調、materiality =「重要性」、engagement =「監査業務」
    static func syntheticSamples() throws -> [ImprovementSample] {
        try ImprovementSample.decodeList(Data(contentsOf: root.appendingPathComponent(
            "Tests/Fixtures/improve-pairs-synthetic-ja.json")))
    }

    static func syntheticMemory() throws -> TranslationMemory {
        ImprovementSample.memory(try syntheticSamples(), start: ImprovementSample.fixedStart)
    }

    static let date = ModelStateTests.date

    static func entry(_ source: String, _ machine: String?, _ person: String, target: String = "ja", heldOut: Bool = false,
                      minutes: Int = 0) -> RememberedTranslation {
        RememberedTranslation(source: source, sourceLanguage: "en", target: target, translation: person, machine: machine,
                              heldOut: heldOut, updated: date.addingTimeInterval(Double(minutes) * 60))
    }

    /// 訳語を数える試験の記憶: 「監査報酬 → 監査手数料」を 3 件 (原文は audit fee を含む) と、ほかの直し 4 件 (取り分けなし)
    static func termEntries() -> [RememberedTranslation] {
        [
            entry("Our audit fee rose this year.", "今年は監査報酬が上がった。", "今年は監査手数料が上がった。", minutes: 1),
            entry("The audit fee fell sharply.", "監査報酬が大きく下がった。", "監査手数料が大きく下がった。", minutes: 2),
            entry("An audit fee is due next month.", "来月に監査報酬の支払いがある。", "来月に監査手数料の支払いがある。", minutes: 3),
            entry("We met the client on Monday.", "月曜日にクライアントに会った。", "月曜日に、顧客と会った。", minutes: 4),
            entry("The meeting was moved to Friday.", "会議は金曜日に移されました。", "会議は、金曜日に移した。", minutes: 5),
            entry("Please send the report by noon.", "正午までに報告書を送ってください。", "報告書は、正午までに送る。", minutes: 6),
            entry("The team finished the inventory count.", "チームは棚卸を終えました。", "チームは、棚卸を終えた。", minutes: 7)
        ]
    }

    /// 偽の LLM: 決まりを書かせる依頼には rules を、原語を選ばせる依頼には choice を、翻訳の依頼には、番号の行ごとに訳を返す
    /// (行に fixedWhen の語が在れば fixedAs を返す)
    static func generator(rules: String = "NONE", choice: String = "NONE", fixedWhen: String? = nil,
                          fixedAs: String = "") -> FakeGenerator {
        FakeGenerator { prompt in
            if prompt.system.hasPrefix("You study how one person corrects") { return rules }
            if prompt.system.hasPrefix("You match a word") { return choice }
            guard prompt.system.lowercased().contains("translat") else { return "END\n" }
            var out = ""
            for line in prompt.user.components(separatedBy: "\n") {
                guard line.hasPrefix("["), let close = line.firstIndex(of: "]"),
                      let n = Int(line[line.index(after: line.startIndex)..<close]) else { continue }
                if let fixedWhen, line.contains(fixedWhen) {
                    out += "[\(n)] \(fixedAs)\n"
                } else {
                    out += "[\(n)] 訳の文 \(n) です。\n"
                }
            }
            return out
        }
    }

    static func isTranslation(_ p: LLMPrompt) -> Bool {
        !p.system.hasPrefix("You study how one person corrects") && !p.system.hasPrefix("You match a word")
            && p.system.lowercased().contains("translat")
    }
}

/// 材料の選び方 (取り分けた物を入れない)
final class ImprovementMaterialTests: XCTestCase {
    func testSyntheticMaterialHasNoHeldOut() throws {
        let memory = try ImprovementFixtures.syntheticMemory()
        XCTAssertEqual(memory.sentences.count, 24)
        guard case .success(let m) = ImprovementMaterial.select(from: memory) else { return XCTFail("no material") }
        let held = memory.sentences.filter(\.heldOut).count
        XCTAssertEqual(m.target, "ja")
        XCTAssertEqual(m.heldOutExcluded, held)
        XCTAssertEqual(m.available, 24 - held)
        XCTAssertEqual(m.entries.count, min(20, 24 - held))
        XCTAssertFalse(m.entries.contains(where: \.heldOut))
        // 新しい順
        XCTAssertEqual(m.entries.map(\.updated), m.entries.map(\.updated).sorted(by: >))
    }

    /// 乱数で作った記憶でも、取り分けた物が 1 つも入らない
    func testRandomMemoryNeverUsesHeldOut() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<20 {
            var memory = TranslationMemory()
            for i in 0..<Int.random(in: 10...60, using: &rng) {
                let source = "Sentence \(UInt64.random(in: 0...UInt64.max, using: &rng)) number \(i)."
                memory.remember(source: source, sourceLanguage: "en", target: ["ja", "ko", "fr"].randomElement(using: &rng)!,
                                translation: "訳 \(i)", machine: "機械 \(i)", model: nil,
                                date: ImprovementFixtures.date.addingTimeInterval(Double(i)))
            }
            if case .success(let m) = ImprovementMaterial.select(from: memory) {
                XCTAssertFalse(m.entries.contains(where: \.heldOut))
                XCTAssertFalse(m.evaluationCases(detector: nil).contains { c in
                    memory.sentences.contains { $0.heldOut && $0.source == c.lines[0] }
                })
            }
        }
    }

    /// いちばん多い訳す先を選ぶ。同じ数なら、新しい直しが在る方
    func testTargetChoice() {
        typealias F = ImprovementFixtures
        let ja = (0..<6).map { F.entry("ja \($0)", "m", "p", target: "ja", minutes: $0) }
        let ko = (0..<8).map { F.entry("ko \($0)", "m", "p", target: "ko", minutes: $0) }
        let held = (0..<10).map { F.entry("fr \($0)", "m", "p", target: "fr", heldOut: true, minutes: $0) }
        guard case .success(let m) = ImprovementMaterial.select(from: TranslationMemory(sentences: ja + ko + held)) else {
            return XCTFail("no material")
        }
        XCTAssertEqual(m.target, "ko", "fr has more, but all held out")
        XCTAssertEqual(m.heldOutExcluded, 10)
        let koNewer = (0..<6).map { F.entry("ko \($0)", "m", "p", target: "ko", minutes: 100 + $0) }
        guard case .success(let m2) = ImprovementMaterial.select(from: TranslationMemory(sentences: ja + koNewer)) else {
            return XCTFail("no material")
        }
        XCTAssertEqual(m2.target, "ko")
    }

    func testLimitAndShortage() {
        typealias F = ImprovementFixtures
        let many = (0..<30).map { F.entry("s \($0)", "m", "p", minutes: $0) }
        guard case .success(let m) = ImprovementMaterial.select(from: TranslationMemory(sentences: many)) else {
            return XCTFail("no material")
        }
        XCTAssertEqual(m.entries.count, 20)
        XCTAssertEqual(m.entries.first?.source, "s 29")
        let few = (0..<4).map { F.entry("s \($0)", "m", "p", minutes: $0) }
            + (0..<3).map { F.entry("h \($0)", "m", "p", heldOut: true, minutes: $0) }
        guard case .failure(let shortage) = ImprovementMaterial.select(from: TranslationMemory(sentences: few)) else {
            return XCTFail("made material from 4 entries")
        }
        XCTAssertEqual(shortage, .notEnough(have: 4, need: 5))
        XCTAssertEqual(ImprovementMaterial.select(from: TranslationMemory()), .failure(.notEnough(have: 0, need: 5)))
    }

    /// 材料の問題と、自分の問題集の翻訳 (`evaluationCases`) に、同じ原文が無い
    func testMaterialCasesDoNotOverlapEvaluationCases() throws {
        let memory = try ImprovementFixtures.syntheticMemory()
        guard case .success(let m) = ImprovementMaterial.select(from: memory) else { return XCTFail("no material") }
        let material = Set(m.evaluationCases(detector: nil).flatMap(\.lines).map(TranslationMemory.normalizedSource))
        let held = Set(memory.evaluationCases(detector: nil).flatMap(\.lines).map(TranslationMemory.normalizedSource))
        XCTAssertFalse(held.isEmpty, "the sample has held-out sentences")
        XCTAssertTrue(material.isDisjoint(with: held))
        XCTAssertTrue(m.evaluationCases(detector: nil).allSatisfy { $0.domain == "material" && $0.target == "ja" })
    }
}

/// 訳語の案を数える
final class ImprovementTermsTests: XCTestCase {
    /// 見本から「重大性 → 重要性」が出る (取り分けで外れた後に残った数を見る)
    func testSyntheticSampleGivesMateriality() throws {
        let memory = try ImprovementFixtures.syntheticMemory()
        let all = ImprovementTerms.materials(memory.sentences, target: "ja")
        let counted = ImprovementTerms.count(all, target: "ja")
        let materiality = try XCTUnwrap(counted.first { $0.before == "重大性" && $0.after == "重要性" }, "\(counted)")
        XCTAssertGreaterThanOrEqual(materiality.support.count, 3)
        XCTAssertFalse(materiality.support.contains(where: \.heldOut))
        let ids = Set(materiality.support.map(\.id))
        XCTAssertEqual(ImprovementTerms.sourceCandidates(support: materiality.support,
                                                         others: all.filter { !ids.contains($0.id) }), ["materiality"])
        // 数えた物を残す (報告に書く): 支えた数・ほかの入れ替え
        print("IMPROVE-TEST: materiality support \(materiality.support.count) of \(all.count) usable;"
              + " counted: " + counted.map { "\($0.before) -> \($0.after) (\($0.support.count))" }.joined(separator: ", "))
    }

    /// 2 件では出ない
    func testTwoSupportsAreNotEnough() {
        let entries = Array(ImprovementFixtures.termEntries().prefix(2)) + ImprovementFixtures.termEntries().suffix(4)
        XCTAssertFalse(ImprovementTerms.count(entries, target: "ja").contains { $0.before == "監査報酬" })
        XCTAssertTrue(ImprovementTerms.count(ImprovementFixtures.termEntries(), target: "ja")
            .contains { $0.before == "監査報酬" && $0.after == "監査手数料" && $0.support.count == 3 })
    }

    /// 足しただけ・消しただけは拾わない。入れ替えは拾う
    func testInsertionsAreNotReplacements() {
        XCTAssertTrue(ImprovementTerms.replacements(machine: "the cat sat", person: "the big cat sat", target: "en").isEmpty)
        XCTAssertTrue(ImprovementTerms.replacements(machine: "the big cat sat", person: "the cat sat", target: "en").isEmpty)
        let r = ImprovementTerms.replacements(machine: "the cat sat", person: "the dog sat", target: "en")
        XCTAssertEqual(r.map(\.before), ["cat"])
        XCTAssertEqual(r.map(\.after), ["dog"])
        // 5 語を超える入れ替えは拾わない
        XCTAssertTrue(ImprovementTerms.replacements(machine: "x a b c d e y", person: "x f g h i j y", target: "en").isEmpty)
        // 日本語: 漢字の続く所は 1 つの語
        XCTAssertEqual(ImprovementTerms.words("子会社の重大性はグループよりも低いです。", language: "ja").prefix(3),
                       ["子会社", "の", "重大性"])
    }

    /// 原語の候補: 0・1・複数
    func testSourceCandidates() {
        typealias F = ImprovementFixtures
        let none = [F.entry("Alpha one.", "a", "b"), F.entry("Beta two.", "a", "b"), F.entry("Gamma three.", "a", "b")]
        XCTAssertEqual(ImprovementTerms.sourceCandidates(support: none, others: []), [])
        let entries = F.termEntries()
        let support = Array(entries.prefix(3)), others = Array(entries.suffix(4))
        XCTAssertEqual(ImprovementTerms.sourceCandidates(support: support, others: others), ["audit fee", "audit", "fee"])
        // ほかの材料の 3 割より多くに出る語は外す
        let common = others.map { F.entry($0.source + " Audit work.", $0.machine, $0.translation) }
        XCTAssertEqual(ImprovementTerms.sourceCandidates(support: support, others: common), ["audit fee", "fee"])
    }
}

/// 走らせる口 (偽の LLM)
final class ImprovementRunnerTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("improve-run-" + UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private var proposalStore: ImprovementProposalStore { ImprovementProposalStore(directory: dir.appendingPathComponent("p")) }
    private var resultStore: ExamResultStore { ExamResultStore(directory: dir.appendingPathComponent("r")) }

    private func state(_ entries: [RememberedTranslation] = ImprovementFixtures.termEntries(), terms: [TermPair] = [],
                       instructions: String = "", reuse: Bool = true, rules: [TranslationRule] = []) -> ModelState {
        ModelState(settings: [.reuseTranslationMemory: .bool(reuse), .translationInstructions: .string(instructions)],
                   memory: TranslationMemory(sentences: entries, terms: terms, rules: rules))
    }

    /// 測る問題集: 1 問・1 行 (目印の語と、訳語の原語を含む)
    private func exam(_ line: String = "Our ZEBRA audit fee was paid.") -> ExamSet {
        ExamSet(id: "probe", translation: [TranslationEvalCase(id: "probe-1", language: "en", lines: [line], target: "ja",
                                                               references: ["監査手数料を払った。"])])
    }

    private func request(_ state: ModelState, exams: [ExamSet], generator: FakeGenerator, measure: Bool = true,
                         previous: ExamResultStore? = nil) -> ImprovementRequest {
        ImprovementRequest(state: state, exams: exams, language: .ja, generator: generator, modelName: "fake.gguf",
                           proposals: proposalStore, results: resultStore, previousResults: previous, measure: measure,
                           date: ImprovementFixtures.date, detector: nil)
    }

    /// 1 回の翻訳で、目印の行を何回 LLM に送るか (偽の LLM は訳し直しをしないので、ふつう 1)
    private func callsPerRun(_ exam: ExamSet) throws -> Int {
        let g = ImprovementFixtures.generator()
        _ = try ExamRunner.runTranslation(exam, conditions: ExamConditions(state: state()), generator: g, detector: nil)
        return g.prompts.filter { $0.user.contains("ZEBRA") }.count
    }

    /// 案が出て、測った結果が付く。同じ回で、前の結果は 1 回しか走らせない
    func testProposalsAreMeasuredAndTheBaselineRunsOnce() throws {
        let g = ImprovementFixtures.generator(rules: "- Use the plain form (da/dearu).\n", choice: "audit fee")
        let run = try ImprovementRunner.run(request(state(), exams: [exam()], generator: g))
        XCTAssertFalse(run.cancelled)
        XCTAssertEqual(run.target, "ja")
        XCTAssertEqual(run.materialUsed, 7)
        XCTAssertEqual(run.proposals.map(\.kind), [.translationRule, .term], "\(run.rejected)")
        XCTAssertEqual(run.proposals.last?.term?.source, "audit fee")
        XCTAssertEqual(run.proposals.last?.term?.translation, "監査手数料")
        XCTAssertEqual(run.proposals.last?.support, 3)
        XCTAssertEqual(run.choiceAnswers, ["audit fee"])
        for p in run.proposals {
            XCTAssertEqual(p.measurements.count, 1)
            XCTAssertTrue(p.measurements[0].verdict.wasRun, "\(p.measurements)")
            XCTAssertNotNil(p.measurements[0].beforeResultID)
            XCTAssertEqual(p.stateFingerprint, state().fingerprint(for: .translation))
        }
        XCTAssertEqual(run.proposals[0].measurements[0].beforeResultID, run.proposals[1].measurements[0].beforeResultID)
        XCTAssertEqual(run.proposals.last?.measurements.first?.matchingLines, 1)
        // 前 1 回 + 案 2 つ
        let k = try callsPerRun(exam())
        XCTAssertGreaterThan(k, 0)
        XCTAssertEqual(g.prompts.filter { $0.user.contains("ZEBRA") }.count, 3 * k)
        // 置き場: 案 2 つ・結果 3 つ
        XCTAssertEqual(proposalStore.list().proposals.count, 2)
        XCTAssertEqual(resultStore.list().results.count, 3)
        XCTAssertNotNil(run.seconds[ImprovementStage.retranslate.rawValue])
        XCTAssertNotNil(run.seconds[ImprovementStage.baseline.rawValue])
    }

    /// 測らない時は、案を作るだけで、置き場に何も書かない
    func testNoMeasureWritesNothing() throws {
        let g = ImprovementFixtures.generator(rules: "- Use the plain form (da/dearu).\n", choice: "audit fee")
        let run = try ImprovementRunner.run(request(state(), exams: [exam()], generator: g, measure: false))
        XCTAssertEqual(run.proposals.count, 2)
        XCTAssertTrue(run.proposals.allSatisfy { $0.measurements.isEmpty })
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
    }

    /// 訳語が出ない問題集は走らせない (「この語が出る問題が無い」と残す)
    func testTermWithoutMatchingLinesIsNotRun() throws {
        let g = ImprovementFixtures.generator(rules: "- Use the plain form (da/dearu).\n", choice: "audit fee")
        let probe = exam("Our ZEBRA invoice was paid.")
        let run = try ImprovementRunner.run(request(state(), exams: [probe], generator: g))
        let term = try XCTUnwrap(run.proposals.first { $0.kind == .term })
        XCTAssertEqual(term.measurements.map(\.verdict), [.noMatchingLines])
        XCTAssertEqual(term.measurements.first?.matchingLines, 0)
        XCTAssertNil(term.measurements.first?.afterResultID)
        let k = try callsPerRun(probe)
        XCTAssertEqual(g.prompts.filter { $0.user.contains("ZEBRA") }.count, 2 * k, "baseline + the rule only")
        // 問題集に翻訳の問題が無い時も、走らせずに、そう残す
        let g2 = ImprovementFixtures.generator(rules: "- Use the plain form (da/dearu).\n")
        try? FileManager.default.removeItem(at: dir)
        let run2 = try ImprovementRunner.run(request(state(), exams: [ExamSet(id: "empty")], generator: g2))
        XCTAssertEqual(run2.proposals.first?.measurements.map(\.verdict), [.noCases])
    }

    /// 中止すると、測り終えた案だけが残る
    func testCancelKeepsOnlyMeasuredProposals() throws {
        let g = ImprovementFixtures.generator(rules: "- Use the plain form (da/dearu).\n", choice: "audit fee")
        let store = proposalStore
        let run = try ImprovementRunner.run(request(state(), exams: [exam()], generator: g),
                                            shouldCancel: { !store.list().proposals.isEmpty })
        XCTAssertTrue(run.cancelled)
        XCTAssertTrue(run.notices.contains(.cancelled))
        XCTAssertEqual(run.proposals.map(\.kind), [.translationRule])
        XCTAssertEqual(store.list().proposals.map(\.id), run.proposals.map(\.id))
    }

    /// 見送ったハッシュの案は出ない
    func testDismissedProposalsDoNotReturn() throws {
        let rule = "Use the plain form (da/dearu)."
        try proposalStore.recordDismissed(ImprovementProposal.contentHash(kind: .translationRule, rule: rule, term: nil))
        try proposalStore.recordDismissed(ImprovementProposal.term(ImprovementTerm(source: "audit fee", translation: "監査手数料",
                                                                                   target: "ja")).contentHash)
        let g = ImprovementFixtures.generator(rules: "- \(rule)\n", choice: "audit fee")
        let run = try ImprovementRunner.run(request(state(), exams: [exam()], generator: g))
        XCTAssertTrue(run.proposals.isEmpty)
        XCTAssertEqual(Set(run.rejected.map(\.reason)), [.dismissedBefore])
        XCTAssertEqual(run.rejected.count, 2)
    }

    /// 原語の選ばせ方: NONE・候補に無い答えは捨てる。もう辞書に在る・前から全部で使っている物 (測る時だけ) も落とす
    func testTermRejections() throws {
        func rejected(_ g: FakeGenerator, _ s: ModelState, measure: Bool = false) throws -> [ImprovementRejection] {
            try? FileManager.default.removeItem(at: dir)
            return try ImprovementRunner.run(request(s, exams: [exam()], generator: g, measure: measure)).rejected
                .filter { $0.kind == .term }.map(\.reason)
        }
        XCTAssertEqual(try rejected(ImprovementFixtures.generator(choice: "NONE"), state()), [.noSourceChosen])
        XCTAssertEqual(try rejected(ImprovementFixtures.generator(choice: "banana"), state()), [.choiceNotACandidate])
        let inDictionary = state(terms: [TermPair(source: "Audit fee", translation: "監査手数料", target: "ja")])
        XCTAssertEqual(try rejected(ImprovementFixtures.generator(choice: "audit fee"), inDictionary), [.alreadyInDictionary])
        // 元になった文での確かめで、audit fee の行が、前から全部「監査手数料」で訳されている
        let fixed = ImprovementFixtures.generator(choice: "audit fee", fixedWhen: "audit fee", fixedAs: "監査手数料を払う。")
        XCTAssertEqual(try rejected(fixed, state(), measure: true), [.alreadyUsed])
        XCTAssertEqual(try rejected(fixed, state()), [], "not checked without measuring")
        // 今の辞書に、同じ原語で別の訳語が在る時は、入れ替えの案
        let other = state(terms: [TermPair(source: "audit fee", translation: "監査報酬", target: "ja")])
        try? FileManager.default.removeItem(at: dir)
        let run = try ImprovementRunner.run(request(other, exams: [exam()],
                                                    generator: ImprovementFixtures.generator(choice: "audit fee"),
                                                    measure: false))
        XCTAssertEqual(run.proposals.first?.term?.replacing, "監査報酬")
        // 覚えた訳を使う設定が切なら、訳語の案は作らず、知らせる
        let off = try ImprovementRunner.run(request(state(reuse: false), exams: [exam()],
                                                    generator: ImprovementFixtures.generator(choice: "audit fee"),
                                                    measure: false))
        XCTAssertFalse(off.proposals.contains { $0.kind == .term })
        XCTAssertTrue(off.notices.contains(.termsNeedReuse))
    }

    /// 材料が足りない・今の訳が直しとほぼ同じ時は、決まりの案を作らずに知らせる
    func testNotices() throws {
        let g = ImprovementFixtures.generator(rules: "- Use the plain form.\n")
        let few = try ImprovementRunner.run(request(state(Array(ImprovementFixtures.termEntries().prefix(4))), exams: [],
                                                    generator: g))
        XCTAssertEqual(few.notices, [.notEnoughMaterial(have: 4, need: 5)])
        XCTAssertTrue(g.prompts.isEmpty)
        // 偽の翻訳が、利用者の訳とそろえて同じ文を返す (違いが 3 組に満たない)
        let same = FakeGenerator { prompt in
            if prompt.system.hasPrefix("You study how") { return "- Rule.\n" }
            if prompt.system.hasPrefix("You match a word") { return "NONE" }
            let entries = ImprovementFixtures.termEntries()
            var out = ""
            for line in prompt.user.components(separatedBy: "\n") where line.hasPrefix("[1] ") {
                let src = String(line.dropFirst(4))
                out += "[1] " + (entries.first { $0.source == src }?.translation ?? "x") + "\n"
            }
            return out
        }
        let run = try ImprovementRunner.run(request(state(), exams: [], generator: same, measure: false))
        XCTAssertTrue(run.notices.contains(.nearlySame(pairs: 0)), "\(run.notices)")
        XCTAssertFalse(same.prompts.contains { $0.system.hasPrefix("You study how") })
        // 覚えた決まりが一杯なら、決まりの案は当てずに知らせる (案は残す)
        let full = (0..<TranslationRule.maxPerTarget).map { TranslationRule(text: "Rule \($0).", target: "ja") }
        let g3 = ImprovementFixtures.generator(rules: "- Use the plain form in every sentence.\n")
        try? FileManager.default.removeItem(at: dir)
        let run3 = try ImprovementRunner.run(request(state(rules: full), exams: [exam()], generator: g3))
        let rule = try XCTUnwrap(run3.proposals.first { $0.kind == .translationRule })
        XCTAssertEqual(rule.notApplied, .rulesFull(count: 8, characters: 56))
        XCTAssertTrue(rule.measurements.isEmpty)
        XCTAssertTrue(run3.notices.contains(.rulesFull(count: 8, characters: 56)))
    }

    /// 本物の結果の置き場には、1 つも書かない (読めない一覧も、よけずにそのまま)。同じ条件の結果が在れば、前の結果に使う
    func testPreviousResultsAreOnlyRead() throws {
        let previousDir = dir.appendingPathComponent("real")
        let previous = ExamResultStore(directory: previousDir)
        // 同じ問題集・同じ状態・同じ LLM の、前の結果を 1 つ置き、一覧を読めなくしておく
        let s = state()
        let probe = exam()
        let part = try ExamRunner.runTranslation(probe, conditions: ExamConditions(state: s),
                                                 generator: ImprovementFixtures.generator(), detector: nil)
        let old = ExamResult(date: ImprovementFixtures.date, exam: probe, conditions: ExamConditions(state: s), state: s,
                             model: "fake.gguf", audit: nil, translation: part)
        try previous.save(old)
        try Data("{ broken".utf8).write(to: previousDir.appendingPathComponent("index.json"))
        func snapshot() throws -> [String: Data] {
            var out: [String: Data] = [:]
            for name in try FileManager.default.contentsOfDirectory(atPath: previousDir.path) {
                out[name] = try Data(contentsOf: previousDir.appendingPathComponent(name))
            }
            return out
        }
        let before = try snapshot()
        let g = ImprovementFixtures.generator(rules: "- Use the plain form (da/dearu).\n", choice: "audit fee")
        let run = try ImprovementRunner.run(request(s, exams: [probe], generator: g, previous: previous))
        XCTAssertEqual(try snapshot(), before)
        XCTAssertEqual(run.proposals.count, 2)
        XCTAssertTrue(run.proposals.allSatisfy { $0.measurements.first?.beforeResultID == old.id })
        // 前の結果は使い回したので、走らせたのは案の 2 回だけ
        XCTAssertEqual(g.prompts.filter { $0.user.contains("ZEBRA") }.count, 2 * (try callsPerRun(probe)))
        XCTAssertNil(run.seconds[ImprovementStage.baseline.rawValue])
    }

    /// 取り分けた答えが、どの依頼にも入らない。取り分けた原文は、案を書かせる依頼・原語を選ばせる依頼に入らない
    func testHeldOutAnswersAreNotInThePrompts() throws {
        var memory = try ImprovementFixtures.syntheticMemory()
        // 乱数の直しも足す (取り分けは、いつもの決まりで付く)
        for i in 0..<40 {
            memory.remember(source: "Random sentence \(UUID().uuidString) about engagement \(i).", sourceLanguage: "en",
                            target: "ja", translation: "ランダムな文 \(i) 番、監査業務について。",
                            machine: "ランダムな文 \(i) 番、エンゲージメントについて。", model: nil,
                            date: ImprovementSample.fixedStart.addingTimeInterval(Double(3600 + i)))
        }
        let held = memory.sentences.filter(\.heldOut)
        XCTAssertFalse(held.isEmpty)
        let s = ModelState(settings: [.reuseTranslationMemory: .bool(true)], memory: memory)
        let own = OwnExamBuilder.build(ledger: CorrectionLedger(), memory: memory, cleanLines: [], detector: nil)
        let g = ImprovementFixtures.generator(rules: "- Use the plain form.\n", choice: "engagement")
        let run = try ImprovementRunner.run(request(s, exams: [own], generator: g))
        XCTAssertNotNil(run.rawAnswer, "the rule prompt was sent")
        let all = g.prompts.map { $0.system + "\n" + $0.user }.joined(separator: "\n")
        let asked = g.prompts.filter { !ImprovementFixtures.isTranslation($0) }.map { $0.system + "\n" + $0.user }
            .joined(separator: "\n")
        for entry in held {
            XCTAssertFalse(all.contains(entry.translation), "held-out answer in a prompt: \(entry.translation)")
            XCTAssertFalse(asked.contains(entry.source), "held-out source in the improvement prompt: \(entry.source)")
        }
        // 見る事に意味が在る確かめ: 取り分けていない直しの利用者の訳は、案を書かせる依頼に入っている
        XCTAssertTrue(memory.sentences.contains { !$0.heldOut && asked.contains($0.translation) })
    }

    /// 案を書かせる依頼に、利用者のメモリが入らない (翻訳の依頼には入る)
    func testUserInstructionsAreNotInTheRulePrompt() throws {
        let marker = "QZXMARKER keep this word"
        let g = ImprovementFixtures.generator(rules: "- Use the plain form.\n", choice: "audit fee")
        _ = try ImprovementRunner.run(request(state(instructions: marker), exams: [exam()], generator: g))
        let rulePrompts = g.prompts.filter { !ImprovementFixtures.isTranslation($0) }
        XCTAssertFalse(rulePrompts.isEmpty)
        XCTAssertFalse(rulePrompts.contains { $0.system.contains("QZXMARKER") || $0.user.contains("QZXMARKER") })
        XCTAssertTrue(g.prompts.filter(ImprovementFixtures.isTranslation).contains { $0.user.contains("QZXMARKER") })
        // 依頼の文は、固定の英語 (画面の言語の名前と、訳す先の名前だけが入る)
        XCTAssertEqual(rulePrompts.first { $0.system.hasPrefix("You study") }?.system,
                       ImprovementPrompt.system(language: .ja, target: "ja"))
        XCTAssertTrue(ImprovementPrompt.system(language: .en, target: "ko").contains("written in English"))
        XCTAssertTrue(ImprovementPrompt.system(language: .en, target: "ko").contains("translating into Korean"))
    }

    /// 答えの読み方・文法・見積もり
    func testParseGrammarAndEstimate() {
        XCTAssertEqual(ImprovementPrompt.parse("NONE"), [])
        XCTAssertEqual(ImprovementPrompt.parse("- A.\n- B.\n- C"), ["A.", "B."], "an unfinished last line is dropped")
        XCTAssertTrue(ImprovementPrompt.grammar.contains("root ::= \"NONE\" | rule rule? rule?"))
        XCTAssertEqual(ImprovementPrompt.choiceGrammar(["a b", "c"]), "root ::= \"a b\" | \"c\" | \"NONE\"")
        // 訳し直し 20 行 + (前 1 + 案 2) × 34 行 = 122 行 × 3 秒
        let exam = BuiltInExams.standardShort
        XCTAssertEqual(ImprovementRunner.estimatedSeconds(materialLines: 20, proposals: 2, exams: [exam], modelBytes: nil,
                                                          measured: nil), 366)
        XCTAssertEqual(ImprovementRunner.estimatedSeconds(materialLines: 20, proposals: 2, exams: [exam], modelBytes: nil,
                                                          measured: 1.5), 183)
    }

    /// 長い文は 240 字で切り、入らない時は組を減らす
    func testShownPairsAreClippedAndFitTheContext() {
        let long = String(repeating: "x", count: 500)
        let pairs = (0..<10).map { ImprovementPair(source: long, machine: "m\($0)", person: "p\($0)", closeness: Double($0)) }
        let g = FakeGenerator { _ in "" }
        let shown = ImprovementPrompt.shownPairs(pairs, language: .ja, target: "ja", generator: g)
        XCTAssertEqual(shown.count, 8)
        XCTAssertEqual(shown[0].source.count, 240)
        g.contextLength = 1000
        let fewer = ImprovementPrompt.shownPairs(pairs, language: .ja, target: "ja", generator: g)
        XCTAssertLessThan(fewer.count, 8)
        XCTAssertLessThanOrEqual(g.tokenCount(ImprovementPrompt.system(language: .ja, target: "ja"))
                                 + g.tokenCount(ImprovementPrompt.user(target: "ja", pairs: fewer))
                                 + ImprovementPrompt.maxTokens, 1000)
    }
}
