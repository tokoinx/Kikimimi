import Foundation
import XCTest
@testable import KikimimiCore

/// 窓「育成」の純粋な口: 戻す時の手順の並び・当てられない物を除く事・画面の文
final class TrainingTextTests: XCTestCase {
    override func setUp() {
        super.setUp()
        L10n.language = .ja
    }

    override func tearDown() {
        L10n.language = .en
        super.tearDown()
    }

    /// 手順は 差分 → 台帳 → 訳の記憶 → 設定 の順。当てられない物 (入っていない LLM・置き場に無い差分) は入らない
    func testRestoreStepsOrderAndBlocked() {
        let current = ModelStateTests.state()
        var target = ModelStateTests.state(settings: [.llmModelID: .string("qwen3.5-9b"), .useVAD: .bool(false),
                                                      .auditInstructions: .string("Other memory.")])
        target.ledger = CorrectionLedger()
        let missing = AdapterReference(kind: .translation, modelKey: "qwen3.5-4b", fileName: "x.gguf", size: 1,
                                       sha256: String(repeating: "e", count: 64))
        target.adapters = [missing]
        let plan = RestorePlan(current: current, target: target, installedLLMs: ["qwen3.5-4b"], installedWhisperModels: [],
                               availableAdapters: [])
        let steps = plan.steps(current: current, target: target)
        // 監査の差分は戻す先に無いので外す。翻訳の差分は置き場に無いので入れない
        XCTAssertEqual(steps.first, .removeAdapter(kind: current.adapters[0].kind, modelKey: current.adapters[0].modelKey))
        XCTAssertFalse(steps.contains(.installAdapter(missing)))
        XCTAssertTrue(steps.contains(.ledger))
        let ledgerIndex = steps.firstIndex(of: .ledger)!
        let settingIndexes = steps.indices.filter {
            if case .setting = steps[$0] { return true }
            return false
        }
        XCTAssertTrue(settingIndexes.allSatisfy { $0 > ledgerIndex })
        // 入っていない LLM の設定は入らない。ほかの設定は SettingKey の順
        XCTAssertFalse(steps.contains(.setting(key: .llmModelID, value: .string("qwen3.5-9b"))))
        let settingKeys = settingIndexes.compactMap { index -> SettingKey? in
            if case .setting(let key, _) = steps[index] { return key }
            return nil
        }
        XCTAssertEqual(settingKeys, SettingKey.modelStateKeys.filter { settingKeys.contains($0) })
        XCTAssertTrue(settingKeys.contains(.useVAD))
        XCTAssertTrue(settingKeys.contains(.auditInstructions))
        XCTAssertFalse(settingKeys.contains(.chatAutoApply))
    }

    /// 置き場に在る差分は入れる。同じ状態なら手順は無い
    func testRestoreStepsInstallAndEmpty() {
        let current = ModelStateTests.state()
        var target = current
        let other = AdapterReference(kind: current.adapters[0].kind, modelKey: current.adapters[0].modelKey, fileName: "y.gguf",
                                     size: 2, sha256: String(repeating: "f", count: 64))
        target.adapters = [other]
        let plan = RestorePlan(current: current, target: target, installedLLMs: [], installedWhisperModels: [],
                               availableAdapters: [other.sha256])
        XCTAssertEqual(plan.steps(current: current, target: target), [.installAdapter(other)])
        let same = RestorePlan(current: current, target: current, installedLLMs: [], installedWhisperModels: [],
                               availableAdapters: [])
        XCTAssertEqual(same.steps(current: current, target: current), [])
    }

    func testHead() {
        XCTAssertEqual(TrainingText.head("短い\n文"), "短い 文")
        XCTAssertEqual(TrainingText.head(String(repeating: "あ", count: 50)), String(repeating: "あ", count: 40) + "…")
    }

    func testOriginExamAndVerdictTexts() {
        XCTAssertEqual(TrainingText.originName(.manual), "手で保存")
        XCTAssertEqual(TrainingText.originName(.beforeRestore), "戻す前に自動で保存")
        XCTAssertEqual(TrainingText.examName(BuiltInExams.shortID), "標準・短い")
        XCTAssertEqual(TrainingText.examName("unknown-exam"), "unknown-exam")
        XCTAssertEqual(TrainingText.verdictName(.better), "良くなった")
        XCTAssertNil(TrainingText.verdictReason(.worse))
        XCTAssertEqual(TrainingText.verdictReason(.notComparable(.differentExam(before: "a", after: "b"))), "前のテストと問題が違います。")
    }

    func testHeadlines() {
        let summary = ModelVersionSummary(ModelStateTests.state())
        let memory = summary.instructionLengths.values.reduce(0, +)
        XCTAssertEqual(TrainingText.summaryLine(summary), "メモリ \(memory) 字・直し 3・訳 2・差分 1")
        XCTAssertEqual(TrainingText.translationHeadline(passed: 30, lines: 34, chrF: nil), ["34 行のうち 30 行が、形の検査を通りました。"])
        XCTAssertEqual(TrainingText.translationHeadline(passed: 30, lines: 34, chrF: 52.34).last, "人の訳との近さ (chrF): 52.3")
    }
}
