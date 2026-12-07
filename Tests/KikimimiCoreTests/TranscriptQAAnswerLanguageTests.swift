import Foundation
import XCTest
@testable import KikimimiCore

/// 質問の答えの言語: 名前で渡すと、その言語で書くよう頼む。渡さないと、今まで通り質問の字から見立てる
final class TranscriptQAAnswerLanguageTests: XCTestCase {
    private let segments = (0..<5).map {
        TranscriptSegment(start: Double($0) * 3, end: Double($0) * 3 + 3, text: "予定について話した \($0 + 1)")
    }

    private func firstPrompt(question: String, language: String?) throws -> String {
        let llm = FakeQALLM { _, _ in "- 決めた [1]\nEND\n" }
        _ = try TranscriptQA.ask(question: question, segments: segments, modelName: "fake", generator: llm,
                                 shouldCancel: { false }, answerLanguage: language)
        return try XCTUnwrap(llm.prompts.first?.user)
    }

    /// チャットで英語で聞いたが、LLM が質問を日本語に直した: 答えは英語で頼む
    func testGivenLanguageWins() throws {
        let user = try firstPrompt(question: "スケジュールについて何を決めましたか？", language: "English")
        XCTAssertTrue(user.hasSuffix("Write the points in English."), user)
    }

    /// 言語を渡さない (チャットを通らない入口): 今まで通り、質問の字から見立てる
    func testNoLanguageKeepsTheGuessFromTheQuestion() throws {
        let japanese = try firstPrompt(question: "スケジュールについて何を決めましたか？", language: nil)
        XCTAssertTrue(japanese.hasSuffix("Write the points in Japanese."), japanese)
        let english = try firstPrompt(question: "What was decided?", language: nil)
        XCTAssertTrue(english.hasSuffix("Write the points in the same language as the question."), english)
    }
}
