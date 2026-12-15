import XCTest
@testable import KikimimiCore

/// 道具 (`--exam`) に条件を渡した時の、空のモデルの状態の条件が、条件を渡さない時 (`evalDefaults`) と同じ依頼を作る事
/// (言語が違うメモリの測り (区切り E) で、M0 と M1〜M4 の違いが、メモリの文だけから来るように)
final class ExamConditionsEquivalenceTests: XCTestCase {
    static func emptyState(instructions: String = "", auditInstructions: String = "") -> ModelState {
        ModelState(settings: [.initialPrompt: .string(""), .useLedger: .bool(false), .auditContextCheck: .bool(true),
                              .auditInstructions: .string(auditInstructions), .translationInstructions: .string(instructions),
                              .reuseTranslationMemory: .bool(false)])
    }

    func testEmptyStateMakesTheSameRequestsAsEvalDefaults() throws {
        let exam = BuiltInExams.standardShort
        func prompts(_ conditions: ExamConditions) throws -> [String] {
            let g = FakeGenerator { prompt in
                // 行の数だけ、番号つきの行を返す (中身は原文の写しでない短い文)
                let count = prompt.user.components(separatedBy: "\n").filter { $0.range(of: #"^\[\d+\] "#, options: .regularExpression) != nil }.count
                return (1...max(count, 1)).map { "[\($0)] x" }.joined(separator: "\n")
            }
            _ = try ExamRunner.runTranslation(exam, conditions: conditions, generator: g, detector: nil)
            _ = try ExamRunner.runAudit(exam, conditions: conditions, generator: g, modelName: "fake")
            return g.prompts.map { $0.system + "\u{1}" + $0.user + "\u{1}" + ($0.grammar ?? "") }
        }
        let base = try prompts(.evalDefaults)
        XCTAssertFalse(base.isEmpty)
        XCTAssertEqual(try prompts(ExamConditions(state: Self.emptyState())), base)
    }
}
