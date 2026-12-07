import Foundation
import XCTest
@testable import KikimimiCore

/// もう在る要約・議事録を作り直す・別の言語へ訳し直す・答えの上限で古い答えが消える動作は「確認」の段。
/// どれでもない時は、一覧の段のまま
final class ChatRedoRiskTests: XCTestCase {
    private func request(_ name: String, _ value: String? = nil) throws -> ChatActionRequest {
        try XCTUnwrap(ChatActions.request(name: name, value: value))
    }

    func testSummarizeIsConfirmOnlyWhenASummaryExists() throws {
        let summarize = try request("summarize")
        XCTAssertEqual(ChatRedoRisk.risk(of: summarize, hasSummary: false, hasMinutes: false), .safe)
        XCTAssertEqual(ChatRedoRisk.risk(of: summarize, hasSummary: false, hasMinutes: true), .safe)
        XCTAssertEqual(ChatRedoRisk.risk(of: summarize, hasSummary: true, hasMinutes: false), .confirm)
        XCTAssertTrue(ChatRedoRisk.isRedo(summarize, hasSummary: true, hasMinutes: false))
    }

    func testMinutesIsConfirmWhenAnyMinutesExist() throws {
        for template in ["meeting", "lecture", "interview"] {
            let minutes = try request("minutes", template)
            XCTAssertEqual(ChatRedoRisk.risk(of: minutes, hasSummary: false, hasMinutes: false), .safe, template)
            XCTAssertEqual(ChatRedoRisk.risk(of: minutes, hasSummary: true, hasMinutes: false), .safe, template)
            XCTAssertEqual(ChatRedoRisk.risk(of: minutes, hasSummary: false, hasMinutes: true), .confirm, template)
        }
    }

    /// 「確認」の段は、確かめが yes でも押すのを待つ
    func testConfirmWaitsEvenWhenAsked() throws {
        let risk = ChatRedoRisk.risk(of: try request("summarize"), hasSummary: true, hasMinutes: false)
        XCTAssertEqual(ChatAutoApply.decide(risk: risk, autoApply: true, pagesReadThisTurn: false,
                                            pagesReadInConversation: false, intentRequested: true), .pendingCard)
    }

    /// 訳: 同じ言語の続きは上げない。別の言語の訳が在る時は確認。訳が無い時は上げない
    func testTranslateIsConfirmOnlyIntoAnotherLanguage() throws {
        let english = try request("translate", "en")
        XCTAssertEqual(ChatRedoRisk.risk(of: english, hasSummary: false, hasMinutes: false, translationLanguage: "en"), english.risk)
        XCTAssertFalse(ChatRedoRisk.isRetranslation(english, translationLanguage: "en"))
        XCTAssertEqual(ChatRedoRisk.risk(of: english, hasSummary: false, hasMinutes: false, translationLanguage: "ja"), .confirm)
        XCTAssertTrue(ChatRedoRisk.isRetranslation(english, translationLanguage: "ja"))
        XCTAssertTrue(ChatRedoRisk.isRedo(english, hasSummary: false, hasMinutes: false, translationLanguage: "ja"))
        XCTAssertEqual(ChatRedoRisk.risk(of: english, hasSummary: false, hasMinutes: false, translationLanguage: nil), english.risk)
        XCTAssertEqual(ChatRedoRisk.risk(of: english, hasSummary: false, hasMinutes: false, translationLanguage: ""), english.risk)
        XCTAssertFalse(ChatRedoRisk.isRetranslation(english, translationLanguage: nil))
        // 訳し直しは、確かめが yes でも押すのを待つ
        let risk = ChatRedoRisk.risk(of: english, hasSummary: false, hasMinutes: false, translationLanguage: "ko")
        XCTAssertEqual(ChatAutoApply.decide(risk: risk, autoApply: true, pagesReadThisTurn: false,
                                            pagesReadInConversation: false, intentRequested: true), .pendingCard)
    }

    /// 質問: 答えが上限まで在る結果では確認 (一番古い答えが消える)。上限より少なければ今の段
    func testAskIsConfirmWhenTheAnswersAreFull() throws {
        let ask = try request("ask", "What was decided?")
        XCTAssertEqual(ChatRedoRisk.risk(of: ask, hasSummary: false, hasMinutes: false, answerCount: 29, maxAnswers: 30), ask.risk)
        XCTAssertFalse(ChatRedoRisk.dropsOldestAnswer(ask, answerCount: 29, maxAnswers: 30))
        XCTAssertEqual(ChatRedoRisk.risk(of: ask, hasSummary: false, hasMinutes: false, answerCount: 30, maxAnswers: 30), .confirm)
        XCTAssertTrue(ChatRedoRisk.dropsOldestAnswer(ask, answerCount: 30, maxAnswers: 30))
        // ほかの動作は、答えの数に関わらない
        let summarize = try request("summarize")
        XCTAssertFalse(ChatRedoRisk.dropsOldestAnswer(summarize, answerCount: 30, maxAnswers: 30))
        XCTAssertEqual(ChatRedoRisk.risk(of: summarize, hasSummary: false, hasMinutes: false, answerCount: 30, maxAnswers: 30), .safe)
    }

    /// ほかの動作 (監査を含む) は、在る物に関わらず今までの段
    func testOtherActionsKeepTheirRisk() throws {
        for (name, value) in [("audit", nil), ("ask", "What?"), ("translate", "en"), ("export", "srt"), ("show", "models")] as [(String, String?)] {
            let action = try request(name, value)
            XCTAssertEqual(ChatRedoRisk.risk(of: action, hasSummary: true, hasMinutes: true), action.risk, name)
            XCTAssertFalse(ChatRedoRisk.isRedo(action, hasSummary: true, hasMinutes: true), name)
        }
    }
}
