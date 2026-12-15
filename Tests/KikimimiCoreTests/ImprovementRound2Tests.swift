import Foundation
import XCTest
@testable import KikimimiCore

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
            if prompt.system.hasPrefix("You match a word") { return "audit fee" }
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
