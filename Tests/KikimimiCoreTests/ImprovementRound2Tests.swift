import Foundation
import XCTest
@testable import KikimimiCore

/// 訳語を、原語を軸に数える (段 3a の 2 回目、区切り G)
final class ImprovementTermsTests: XCTestCase {
    /// 見本から materiality => 重要性・engagement => 監査業務 が出る。機械の書き方は 重大性・エンゲージメント
    func testSyntheticSampleGivesBothTerms() throws {
        let memory = try ImprovementFixtures.syntheticMemory()
        let counted = ImprovementTerms.find(memory.sentences, target: "ja")
        // 見つけた物を全部残す (報告に書く)
        print("IMPROVE-TEST: found " + counted.found.map {
            "\($0.source) => \($0.translation) (machine \($0.machine ?? "-"), G \($0.group), P \($0.personHits), C \($0.support))"
        }.joined(separator: "; ") + "; skipped " + counted.skipped.map { "\($0.source) [\($0.candidates.joined(separator: "|"))]" }
            .joined(separator: "; "))
        let materiality = try XCTUnwrap(counted.found.first { $0.translation == "重要性" }, "\(counted.found)")
        XCTAssertEqual(materiality.source, "materiality")
        XCTAssertEqual(materiality.machine, "重大性")
        let engagement = try XCTUnwrap(counted.found.first { $0.translation == "監査業務" }, "\(counted.found)")
        XCTAssertEqual(engagement.source, "engagement")
        XCTAssertEqual(engagement.machine, "エンゲージメント")
        // 機械の訳がもう訳語を使っている語 (misstatement → 虚偽表示) は出ない
        XCTAssertFalse(counted.found.contains { $0.source.contains("misstatement") || $0.translation.contains("虚偽表示") })
        // 日本語へ訳す時は、ひらがなを含む訳語 (文体の並び「は、」「した。」・活用する語「確かめた」) は出ない
        for f in counted.found {
            XCTAssertTrue(ImprovementTerms.isJapaneseTerm(f.translation), f.translation)
        }
        XCTAssertFalse(counted.found.contains { $0.translation == "確かめた" })
        // 取り分けた直しは数に入らない
        for f in counted.found { XCTAssertFalse(f.corrections.contains(where: \.heldOut)) }
        let usable = memory.sentences.filter { !$0.heldOut && $0.source.lowercased().contains("materiality") }.count
        XCTAssertLessThanOrEqual(materiality.group, usable)
    }

    /// 同じ直しの中の 2 回は 1 件。3 件に満たなければ出ない
    func testOneCountPerCorrection() {
        typealias F = ImprovementFixtures
        let twice = [
            F.entry("The fee and the fee again.", "報酬と報酬。", "手数料と手数料。", minutes: 1),
            F.entry("A fee was paid.", "報酬を払った。", "手数料を払った。", minutes: 2),
            F.entry("We met on Monday.", "月曜日に会った。", "月曜日に会った。", minutes: 3),
            F.entry("The team ended early.", "チームは早く終えた。", "チームは早く終えた。", minutes: 4),
            F.entry("Lunch is at one.", "昼食は 1 時。", "昼食は 1 時。", minutes: 6),
            F.entry("The office opens at nine.", "事務所は 9 時に開く。", "事務所は 9 時に開く。", minutes: 7)
        ]
        XCTAssertFalse(ImprovementTerms.find(twice, target: "ja").found.contains { $0.translation == "手数料" },
                       "two corrections (one with the word twice) are not enough")
        let three = twice + [F.entry("Our fee rose.", "報酬が上がった。", "手数料が上がった。", minutes: 5)]
        let found = ImprovementTerms.find(three, target: "ja").found
        XCTAssertEqual(found.first { $0.translation == "手数料" }?.support, 3)
        // 取り分けた物は数えない
        let held = twice + [F.entry("Our fee rose.", "報酬が上がった。", "手数料が上がった。", heldOut: true, minutes: 5)]
        XCTAssertFalse(ImprovementTerms.find(held, target: "ja").found.contains { $0.translation == "手数料" })
    }

    /// 同じ訳語になる原語が、C も同じ時は、語の数の多い原語 (fee でなく audit fee)
    func testLongerSourceWins() {
        let found = ImprovementTerms.find(ImprovementFixtures.termEntries(), target: "ja").found
        let fee = found.filter { $0.translation == "監査手数料" }
        XCTAssertEqual(fee.map(\.source), ["audit fee"], "\(found)")
        XCTAssertEqual(fee.first?.support, 3)
    }

    /// 日本語へ訳す時、活用する語 (ひらがなを含む) は訳語にしない
    func testJapaneseTermsHaveNoHiragana() {
        typealias F = ImprovementFixtures
        let entries = [
            F.entry("We reviewed the plan.", "計画を確認した。", "計画を確かめた。", minutes: 1),
            F.entry("They reviewed the budget.", "予算を確認した。", "予算を確かめた。", minutes: 2),
            F.entry("She reviewed the contract.", "契約を確認した。", "契約を確かめた。", minutes: 3),
            F.entry("The meeting was moved.", "会議は移された。", "会議は移した。", minutes: 4),
            F.entry("Send the report by noon.", "正午までに報告書を送って。", "報告書は正午までに送る。", minutes: 5),
            F.entry("The team counted the stock.", "チームは在庫を数えた。", "チームは在庫を数えた。", minutes: 6),
            F.entry("Lunch is at one.", "昼食は 1 時。", "昼食は 1 時。", minutes: 7)
        ]
        let found = ImprovementTerms.find(entries, target: "ja").found
        XCTAssertFalse(found.contains { $0.source == "reviewed" }, "\(found)")
        XCTAssertTrue(found.allSatisfy { ImprovementTerms.isJapaneseTerm($0.translation) }, "\(found)")
        XCTAssertTrue(ImprovementTerms.isJapaneseTerm("監査手数料"))
        XCTAssertTrue(ImprovementTerms.isJapaneseTerm("エンゲージメント"))
        XCTAssertTrue(ImprovementTerms.isJapaneseTerm("KAM"))
        XCTAssertFalse(ImprovementTerms.isJapaneseTerm("確かめた"))
        XCTAssertFalse(ImprovementTerms.isJapaneseTerm("監査 報酬"))
    }

    /// 原文が日本語、訳す先が英語: 漢字の語を原語にし、英語の訳語を数える (ひらがなの条件は、日本語へ訳す時だけ)
    func testJapaneseSourceToEnglish() {
        func entry(_ source: String, _ machine: String, _ person: String, _ minutes: Int) -> RememberedTranslation {
            RememberedTranslation(source: source, sourceLanguage: "ja", target: "en", translation: person, machine: machine,
                                  heldOut: false, updated: ImprovementFixtures.date.addingTimeInterval(Double(minutes) * 60))
        }
        let entries = [
            entry("監査人は重要性を判断した。", "The auditor judged the significance.", "The auditor judged the materiality.", 1), // l10n: keep
            entry("重要性の基準を見直した。", "We reviewed the significance standard.", "We reviewed the materiality standard.", 2), // l10n: keep
            entry("今年の重要性は低い。", "This year's significance is low.", "This year's materiality is low.", 3), // l10n: keep
            entry("会議は月曜日に開いた。", "The meeting was on Monday.", "The meeting was held on Monday.", 4), // l10n: keep
            entry("報告書を送った。", "I sent the report.", "We sent the report.", 5), // l10n: keep
            entry("在庫を数えた。", "We counted the stock.", "We counted the inventory.", 6), // l10n: keep
            entry("昼食は一時です。", "Lunch is at one.", "Lunch is at one o'clock.", 7) // l10n: keep
        ]
        let found = ImprovementTerms.find(entries, target: "en").found
        XCTAssertEqual(found.map(\.source), ["重要性"], "\(found)")
        XCTAssertEqual(found.first?.translation, "materiality")
        XCTAssertEqual(found.first?.machine, "significance")
        XCTAssertEqual(found.first?.support, 3)
    }

    /// 語に分ける・原語の並びの条件 (字の種類で分ける)
    func testWords() {
        XCTAssertEqual(ImprovementTerms.words("子会社の重大性はグループよりも低いです。", language: "ja").prefix(3),
                       ["子会社", "の", "重大性"])
        // 英字の並びは、3 字以上の語を 1 つは含む物だけ
        let grams = ImprovementTerms.sourceGrams("It is an audit fee of 5", language: "en")
        XCTAssertTrue(grams.contains("audit fee"))
        XCTAssertFalse(grams.contains("it is"))
        XCTAssertFalse(grams.contains("5"))
        // 漢字・カタカナの語は 2 字以上。ひらがなだけの語は数えない
        XCTAssertTrue(ImprovementTerms.isContentWord("重要性"))
        XCTAssertTrue(ImprovementTerms.isContentWord("グループ"))
        XCTAssertFalse(ImprovementTerms.isContentWord("低"))
        XCTAssertFalse(ImprovementTerms.isContentWord("より"))
        XCTAssertFalse(ImprovementTerms.isContentWord("of"))
        let ja = ImprovementTerms.sourceGrams("子会社の重大性", language: "ja")
        XCTAssertTrue(ja.contains("重大性"))
        XCTAssertFalse(ja.contains("の"))
    }
}

/// 2 回目の直し (区切り F・R)
final class ImprovementRound2Tests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("improve-r2-" + UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private var proposalStore: ImprovementProposalStore { ImprovementProposalStore(directory: dir.appendingPathComponent("p")) }
    private var resultStore: ExamResultStore { ExamResultStore(directory: dir.appendingPathComponent("r")) }

    private func state(_ entries: [RememberedTranslation] = ImprovementFixtures.termEntries(),
                       ledger: CorrectionLedger = CorrectionLedger(), useLedger: Bool = false) -> ModelState {
        ModelState(settings: [.reuseTranslationMemory: .bool(true), .useLedger: .bool(useLedger)], ledger: ledger,
                   memory: TranslationMemory(sentences: entries))
    }

    private func request(_ state: ModelState, exams: [ExamSet], generator: FakeGenerator,
                         measure: Bool = true) -> ImprovementRequest {
        ImprovementRequest(state: state, exams: exams, language: .ja, generator: generator, modelName: "fake.gguf",
                           proposals: proposalStore, results: resultStore, measure: measure,
                           date: ImprovementFixtures.date, detector: nil)
    }

    /// 問題集: ja と fr の 1 問ずつ
    private func exam() -> ExamSet {
        ExamSet(id: "probe", translation: [
            TranslationEvalCase(id: "probe-ja", language: "en", lines: ["Our ZEBRA audit fee was paid."], target: "ja",
                                references: ["監査手数料を払った。"]),
            TranslationEvalCase(id: "probe-fr", language: "en", lines: ["Our ZEBRA invoice was paid."], target: "fr",
                                references: ["Notre facture a été payée."])
        ])
    }

    /// 偽の LLM: 依頼に決まり・訳語が入っている時だけ、目印の行の訳が人の訳に近づく (towards) か、遠ざかる
    private func steering(rules: String, towards: Bool) -> FakeGenerator {
        FakeGenerator { prompt in
            if prompt.system.hasPrefix("You study how one person corrects") { return rules }
            var out = ""
            let steered = prompt.user.contains("Preferences learned") || prompt.user.contains("監査手数料")
            for line in prompt.user.components(separatedBy: "\n") {
                guard line.hasPrefix("["), let close = line.firstIndex(of: "]"),
                      let n = Int(line[line.index(after: line.startIndex)..<close]) else { continue }
                if line.contains("ZEBRA") {
                    out += "[\(n)] " + (steered == towards ? "監査手数料を払った。" : "ゼブラの請求書。") + "\n"
                } else {
                    out += "[\(n)] 訳の文 \(n) です。\n"
                }
            }
            return out
        }
    }

    // MARK: F1・F2 測る範囲と行の数

    /// 測りは、案の訳す先の問題だけ (fr の行は走らせない)。行の数と「参考」が付く
    func testMeasuresOnlyTheTargetLines() throws {
        let g = ImprovementFixtures.generator(rules: "- Use the plain form (da/dearu).\n")
        let run = try ImprovementRunner.run(request(state(), exams: [exam()], generator: g))
        XCTAssertFalse(run.proposals.isEmpty)
        XCTAssertFalse(g.prompts.contains { $0.user.contains("ZEBRA invoice") }, "the fr line is not run")
        for p in run.proposals {
            let m = try XCTUnwrap(p.measurements.first)
            XCTAssertEqual(m.examID, "probe-translation-ja")
            XCTAssertEqual(m.lineCount, 1)
            XCTAssertEqual(m.referenceOnly, true)
        }
        // 訳す先の問題が無い問題集は noCases
        try? FileManager.default.removeItem(at: dir)
        let frOnly = ExamSet(id: "fr", translation: [exam().translation[1]])
        let run2 = try ImprovementRunner.run(request(state(), exams: [frOnly], generator: g))
        XCTAssertEqual(run2.proposals.first?.measurements.map(\.verdict), [.noCases])
        XCTAssertEqual(run2.proposals.first?.measurements.first?.lineCount, 0)
    }

    // MARK: G 用語集に在る訳語

    /// 用語集 (語彙のヒント) に訳語がもう在る時は、案にしない
    func testTermInGlossaryIsDropped() throws {
        let s = ModelState(settings: [.reuseTranslationMemory: .bool(true), .initialPrompt: .string("監査手数料、監査報酬")],
                           memory: TranslationMemory(sentences: ImprovementFixtures.termEntries()))
        let run = try ImprovementRunner.run(request(s, exams: [], generator: ImprovementFixtures.generator(), measure: false))
        XCTAssertFalse(run.proposals.contains { $0.kind == .term })
        XCTAssertEqual(run.rejected.filter { $0.kind == .term }.map(\.reason), [.alreadyInDictionary])
        XCTAssertEqual(run.termFindings.map(\.source), ["audit fee"])
    }

    // MARK: F3・F4

    /// 元になった文での確かめが付く (決まり: 近さ。訳語: 使った行の数)
    func testMaterialCheck() throws {
        let g = steering(rules: "- Use the plain form.\n", towards: true)
        let run = try ImprovementRunner.run(request(state(), exams: [exam()], generator: g))
        let rule = try XCTUnwrap(run.proposals.first { $0.kind == .translationRule })
        let rc = try XCTUnwrap(rule.materialCheck)
        XCTAssertEqual(rc.lines, 7)
        XCTAssertNotNil(rc.closenessBefore)
        XCTAssertNotNil(rc.closenessAfter)
        XCTAssertNil(rc.usedBefore)
        let term = try XCTUnwrap(run.proposals.first { $0.kind == .term }, "\(run.rejected)")
        let tc = try XCTUnwrap(term.materialCheck)
        XCTAssertEqual(tc.lines, 3)
        XCTAssertEqual(tc.usedBefore, 0)
        XCTAssertNil(tc.closenessBefore)
        XCTAssertNotNil(run.seconds[ImprovementStage.materialCheck.rawValue])
    }

    /// 同じ中身の案が、決めていないまま在る時は、新しく作らずに測りを新しくする (id と作った日はそのまま)。
    /// 決め終わった案は、そのまま (新しい案を作る)
    func testSameNewProposalIsRefreshed() throws {
        let g = ImprovementFixtures.generator(rules: "- Use the plain form.\n")
        let first = try ImprovementRunner.run(request(state(), exams: [exam()], generator: g))
        XCTAssertFalse(first.proposals.isEmpty)
        var later = request(state(), exams: [exam()], generator: g)
        later.date = ImprovementFixtures.date.addingTimeInterval(3600)
        let second = try ImprovementRunner.run(later)
        XCTAssertEqual(second.proposals.map(\.id), first.proposals.map(\.id))
        XCTAssertEqual(second.proposals.map(\.created), first.proposals.map(\.created))
        XCTAssertEqual(proposalStore.list().proposals.count, first.proposals.count)
        // 採用した案は、測り直さずに残し、同じ中身は新しい案になる
        var adopted = try XCTUnwrap(second.proposals.first)
        adopted.status = .adopted
        try proposalStore.save(adopted)
        let third = try ImprovementRunner.run(later)
        XCTAssertNotEqual(third.proposals.first?.id, adopted.id)
        XCTAssertEqual(proposalStore.list().proposals.count, first.proposals.count + 1)
    }
}
