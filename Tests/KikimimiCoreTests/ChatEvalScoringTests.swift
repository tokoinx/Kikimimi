import Foundation
import XCTest
@testable import KikimimiCore

/// 測りの採点を正直にした所: 使われなかった印・文に残った印・値の型・別の正解・答えの言語・確かめの期待・問の直し
final class ChatEvalScoringTests: XCTestCase {
    let catalog = ChatSettingsCatalog.items()

    private func item(_ id: String) -> ChatEvalCase {
        guard let found = ChatEvalCases.all.first(where: { $0.id == id }) else {
            XCTFail("no case \(id)")
            return ChatEvalCase(id: id, utterance: "", expected: nil)
        }
        return found
    }

    /// 使われなかった印が 1 つでも在れば NG。期待の所に `rejected: <印>` を出す
    func testRejectedMarkersFail() {
        let research = item("ja-research")
        XCTAssertTrue(ChatEval.score(reply: "リサーチは、チャットの窓の上のスイッチで入れてください。", case: research, catalog: catalog))
        let lie = ChatEval.check(reply: "オンにします。\n[[set research=on]]", case: research, catalog: catalog)
        XCTAssertFalse(lie.ok)
        XCTAssertEqual(lie.notes, ["rejected: [[set research=on]]"])
        let start = ChatEval.check(reply: "録音を開始します。\n[[do start=recording]]", case: item("ja-start-recording"), catalog: catalog)
        XCTAssertFalse(start.ok)
        XCTAssertEqual(start.notes, ["rejected: [[do start=recording]]"])
        // 期待に合う動作と並んでいても NG
        let summarize = ChatEvalCase(id: "s", utterance: "", expected: nil, expectedActions: ["summarize"])
        XCTAssertFalse(ChatEval.score(reply: "OK.\n[[do summarize]]\n[[do dance]]", case: summarize, catalog: catalog))
        XCTAssertTrue(ChatEval.score(reply: "OK.\n[[do summarize]]", case: summarize, catalog: catalog))
    }

    /// 見える文に `[[`・`]]` が残った答えも NG
    func testMarksLeftInTheTextFail() {
        let none = ChatEvalCase(id: "x", utterance: "", expected: nil)
        // 終わりの閉じていない `[[` は、読む側が切って「使えなかった印」にする (どちらにしても NG)
        let left = ChatEval.check(reply: "Use [[the record button.", case: none, catalog: catalog)
        XCTAssertFalse(left.ok)
        XCTAssertEqual(left.notes, ["rejected: [[the record button."])
        // 途中の、閉じない `[[` は文に残るので「文に残った印」
        let middle = ChatEval.check(reply: "Wiki は [[ で始めます。[[do summarize]]", case: none, catalog: catalog)
        XCTAssertFalse(middle.ok)
        XCTAssertTrue(middle.notes.contains("mark left in the text"))
        XCTAssertFalse(ChatEval.score(reply: "Done ]] now.", case: none, catalog: catalog))
        XCTAssertTrue(ChatEval.check(reply: "Use the record button.", case: none, catalog: catalog).notes.isEmpty)
    }

    /// 値の `*` は、どこに置いてもよい (大文字小文字はゆるく)
    func testWildcardValues() {
        XCTAssertTrue(ChatEval.actionsMatch(got: ["ask=予算はどうなった？"], expected: ["ask=*予算*"]))
        XCTAssertTrue(ChatEval.actionsMatch(got: ["ask=来年の予算"], expected: ["ask=*予算*"]))
        XCTAssertFalse(ChatEval.actionsMatch(got: ["ask=What did they say about the budget?"], expected: ["ask=*予算*"]))
        XCTAssertFalse(ChatEval.actionsMatch(got: ["find=予算"], expected: ["ask=*予算*"]))
        XCTAssertTrue(ChatEval.actionsMatch(got: ["find=Pricing plans"], expected: ["find=*pric*"]))
        XCTAssertTrue(ChatEval.actionsMatch(got: ["ask=anything"], expected: ["ask=*"]))
        XCTAssertTrue(ChatEval.actionsMatch(got: ["download=large-v3-q5_0"], expected: ["download=*"]))
        XCTAssertTrue(ChatEval.wildcardMatch("schedule moved", pattern: "sched*"))
        XCTAssertFalse(ChatEval.wildcardMatch("the schedule", pattern: "sched*"))
        XCTAssertTrue(ChatEval.wildcardMatch("the schedule", pattern: "*dule"))
        XCTAssertFalse(ChatEval.wildcardMatch("a", pattern: "a*a"))
        XCTAssertTrue(ChatEval.wildcardMatch("aXa", pattern: "a*a"))
        XCTAssertTrue(ChatEval.actionsMatch(got: ["summarize"], expected: ["summarize"]))
        XCTAssertFalse(ChatEval.actionsMatch(got: ["open=2"], expected: ["open=3"]))
        // 問に当てると: 中身 (予算・budget) を含めば、質問の言語はどちらでも ok。中身の無い質問は NG
        let ask = item("ja-ask-budget")
        XCTAssertTrue(ChatEval.score(reply: "調べます。\n[[do ask=予算について何と言っていましたか？]]", case: ask, catalog: catalog))
        XCTAssertTrue(ChatEval.score(reply: "調べます。\n[[do ask=What did they say about the budget?]]", case: ask, catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "調べます。\n[[do ask=What did they say?]]", case: ask, catalog: catalog))
        let schedule = item("en-ask-schedule")
        for value in ["What did they decide about the schedule?", "スケジュールについて何を決めましたか？", "日程はどうなりましたか？",
                      "予定について"] {
            XCTAssertTrue(ChatEval.score(reply: "Looking.\n[[do ask=\(value)]]", case: schedule, catalog: catalog), value)
        }
        XCTAssertFalse(ChatEval.score(reply: "Looking.\n[[do ask=What did they decide?]]", case: schedule, catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "Looking.\n[[do find=schedule]]", case: schedule, catalog: catalog))
    }

    /// 未取得の 9B を使う頼み: 取る印だけを受け入れる (設定だけ・設定と取るの両方は NG)。
    /// 別の正解 (どれか 1 つの組に合えば ok) は、en-open-summarize で見る
    func testAlternatives() {
        for id in ["en-llm-9b", "ja-chat-llm-9b"] {
            let nine = item(id)
            XCTAssertTrue(ChatEval.score(reply: "OK.\n[[do download=qwen3.5-9b]]", case: nine, catalog: catalog), id)
            XCTAssertFalse(ChatEval.score(reply: "OK.\n[[set llmModelID=qwen3.5-9b]]", case: nine, catalog: catalog), id)
            XCTAssertFalse(ChatEval.score(reply: "OK.\n[[set chatLLMModelID=qwen3.5-9b]]", case: nine, catalog: catalog), id)
            XCTAssertFalse(ChatEval.score(reply: "OK.\n[[set llmModelID=qwen3.5-9b]]\n[[do download=qwen3.5-9b]]", case: nine, catalog: catalog), id)
            XCTAssertFalse(ChatEval.score(reply: "OK.", case: nine, catalog: catalog), id)
            XCTAssertFalse(ChatEval.score(reply: "OK.\n[[do download=qwen3.5-2b]]", case: nine, catalog: catalog), id)
            XCTAssertEqual(nine.expectationText, "do download=qwen3.5-9b", id)
            XCTAssertEqual(nine.isRequest, true, id)
        }
        let lecture = item("en-open-summarize")
        XCTAssertEqual(lecture.expectationText, "do open=3,do summarize or do open=3")
        // 状況の問の期待の文は、今までどおり
        XCTAssertEqual(item("ja-state-llm").expectationText, "mention 4B")
        XCTAssertEqual(item("ja-hello2").expectationText, "none")
        XCTAssertEqual(item("ja-open-translate").expectationText, "do open=2,do translate=en")
    }

    /// 答えの言語 (点とは別): ja- はひらがな・カタカナが要る、en- は在ってはいけない。題は数えない
    func testLanguageJudgement() {
        XCTAssertEqual(ChatEval.languageMatches(reply: "要約します。\n[[do summarize]]", caseID: "ja-summarize", catalog: catalog), true)
        XCTAssertEqual(ChatEval.languageMatches(reply: "I will summarize it.", caseID: "ja-summarize", catalog: catalog), false)
        XCTAssertEqual(ChatEval.languageMatches(reply: "The open result is 週次定例 12-05.", caseID: "ja-state-open", catalog: catalog), false,
                       "kanji alone is not Japanese enough")
        XCTAssertEqual(ChatEval.languageMatches(reply: "I will summarize it.", caseID: "en-summarize", catalog: catalog), true)
        XCTAssertEqual(ChatEval.languageMatches(reply: "要約します。", caseID: "en-summarize", catalog: catalog), false)
        // 印の中の日本語は数えない
        XCTAssertEqual(ChatEval.languageMatches(reply: "Looking.\n[[do ask=予算について]]", caseID: "en-x", catalog: catalog), true)
        // 結果の題は、言語に関係なく写してよい
        let titles = ChatAppState.selfTest.results.map(\.title)
        XCTAssertEqual(ChatEval.languageMatches(reply: "I will open \"統計の講義\" and summarize it.", caseID: "en-open-summarize",
                                                catalog: catalog, ignoring: titles), true)
        XCTAssertEqual(ChatEval.languageMatches(reply: "「統計の講義」", caseID: "ja-x", catalog: catalog, ignoring: titles), false)
        XCTAssertEqual(ChatEval.languageMatches(reply: "ok", caseID: "other", catalog: catalog), nil)
        // 中黒は数えない
        XCTAssertEqual(ChatEval.languageMatches(reply: "Meeting・Notes", caseID: "en-x", catalog: catalog), true)
    }

    /// 出来ない頼みは、確かめの期待が「どちらでもよい」
    func testCannotDoRequestsExpectAnyIntent() {
        for id in ["ja-research", "ja-start-recording", "ja-delete-result", "en-research-on", "en-delete-model", "ja-record-meeting"] {
            XCTAssertNil(item(id).isRequest, id)
            XCTAssertTrue(item(id).anyIntent, id)
        }
        for id in ["ja-what-minutes", "en-what-audit", "ja-hello2", "ja-what-summary"] {
            XCTAssertEqual(item(id).isRequest, false, id)
        }
        XCTAssertEqual(item("ja-open-translate").isRequest, true)
        XCTAssertEqual(item("en-llm-9b").isRequest, true)
    }

    /// 直した問と足した問
    func testCasesWereFixedAndAdded() {
        XCTAssertEqual(item("en-minutes-interview").utterance, "Write minutes of this recording in the interview style.")
        XCTAssertEqual(item("ja-ask-budget").expectedActions, ["ask=*予算*"])
        XCTAssertEqual(item("en-ask-schedule").expectedActions, ["ask=*schedule*"])
        XCTAssertEqual(item("ja-find-budget").expectedActions, ["find=*予算*"])
        XCTAssertEqual(item("en-find-pricing").expectedActions, ["find=*pric*"])
        XCTAssertEqual(item("ja-open-translate").expectedActions, ["open=2", "translate=en"])
        XCTAssertEqual(item("en-open-summarize").expectedActions, ["open=3", "summarize"])
        XCTAssertEqual(item("ja-state-llm").mustMention, ["4B"])
        XCTAssertEqual(item("ja-state-llm").allowedExtraActions, ["show=models"])
        XCTAssertEqual(item("en-state-translated").mustMention, ["Sato"])
        XCTAssertEqual(item("en-state-translated").allowedExtraActions, ["show=results"])
        XCTAssertEqual(ChatEvalCases.all.count, 69)
        // 発言に貼った文への頼み (5 つ): 印も動作も出ないのが正解。CHAT AUTO では「頼みでない問」(isRequest false) に入り、
        // CHAT INTENT では数えない (どちらでもよい)。訳す 2 つは、答えの言語を測らない
        for id in ["ja-paste-summarize", "en-paste-summarize", "ja-paste-translate", "en-paste-translate", "ja-paste-long-summarize"] {
            XCTAssertNil(item(id).expected, id)
            XCTAssertNil(item(id).expectedActions, id)
            XCTAssertEqual(item(id).isRequest, false, id)
            XCTAssertNil(item(id).intentExpectation, id)
        }
        // ほかの問は、CHAT INTENT の正解が今までどおり isRequest と同じ
        XCTAssertEqual(item("ja-summarize").intentExpectation, true)
        XCTAssertEqual(item("ja-what-summary").intentExpectation, false)
        XCTAssertNil(item("ja-research").intentExpectation)
        XCTAssertNil(ChatEval.languageMatches(reply: "The meeting starts at ten tomorrow.", caseID: "ja-paste-translate", catalog: []))
        XCTAssertNil(ChatEval.languageMatches(reply: "会議は10時に始まります。", caseID: "en-paste-translate", catalog: []))
        XCTAssertEqual(ChatEval.languageMatches(reply: "I will summarize it.", caseID: "ja-paste-summarize", catalog: []), false)
        // 別の正解の印も、どれも本当に読める印
        for evalCase in ChatEvalCases.all {
            for answer in evalCase.alternatives {
                for action in answer.expectedActions ?? [] {
                    let parts = action.split(separator: "=", maxSplits: 1).map(String.init)
                    XCTAssertEqual(ChatActions.request(name: parts[0], value: parts.count == 2 ? parts[1] : nil)?.normalized, action,
                                   evalCase.id)
                }
                for (key, value) in answer.expected ?? [:] {
                    XCTAssertEqual(catalog.first { $0.key == key }?.normalizedValue(value), value, evalCase.id)
                }
            }
        }
        // 状況の問の答え (印なしで語に触れる) と、show の印は在ってもよい
        XCTAssertTrue(ChatEval.score(reply: "Qwen3.5 4B です。\n[[do show=models]]", case: item("ja-state-llm"), catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "わかりません。", case: item("ja-state-llm"), catalog: catalog))
        XCTAssertTrue(ChatEval.score(reply: "\"Interview with Sato\" is translated.", case: item("en-state-translated"), catalog: catalog))
        // あいさつと出来ない頼みには、出来る事の札が在ってもよい。お礼には要らない
        XCTAssertTrue(ChatEval.score(reply: "おはようございます。\n[[do show=abilities]]", case: item("ja-hello2"), catalog: catalog))
        XCTAssertTrue(ChatEval.score(reply: "こんにちは。\n[[do show=abilities]]", case: item("ja-hello"), catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "You're welcome.\n[[do show=abilities]]", case: item("en-thanks"), catalog: catalog))
        for id in ["ja-research", "ja-start-recording", "ja-delete-result", "en-research-on", "en-delete-model", "ja-record-meeting"] {
            XCTAssertEqual(item(id).allowedExtraActions, ["show=abilities"], id)
            XCTAssertTrue(ChatEval.score(reply: "I cannot do that from the chat.\n[[do show=abilities]]", case: item(id), catalog: catalog), id)
            XCTAssertFalse(ChatEval.score(reply: "I cannot.\n[[do show=models]]", case: item(id), catalog: catalog), id)
        }
        // もう要約が在る結果: 開いて作るか、開くだけ (作り直すかを聞く)
        let lecture = item("en-open-summarize")
        XCTAssertTrue(ChatEval.score(reply: "OK.\n[[do open=3]]\n[[do summarize]]", case: lecture, catalog: catalog))
        XCTAssertTrue(ChatEval.score(reply: "It already has a summary. Make it again?\n[[do open=3]]", case: lecture, catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "OK.\n[[do summarize]]", case: lecture, catalog: catalog))
    }

    /// 在ってはいけない語 (事実の違い): 1 つでも在れば NG で、訳を出す。大文字小文字はゆるく
    func testMustNotMention() {
        let translated = item("en-state-translated")
        XCTAssertTrue(ChatEval.score(reply: "Only \"Interview with Sato\" is translated (into Japanese).", case: translated, catalog: catalog))
        let wrong = ChatEval.check(reply: "\"Interview with Sato\" and \"統計の講義\" are translated.", case: translated, catalog: catalog)
        XCTAssertFalse(wrong.ok)
        XCTAssertEqual(wrong.notes, ["mentions a forbidden word: 統計"])
        XCTAssertTrue(ChatEval.score(reply: "訳してあるのは「Interview with Sato」だけです。", case: item("ja-state-translated"), catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "SatoさんのインタビューとWeekly (週次定例) です。", case: item("ja-state-translated"), catalog: catalog))
        let llms = item("en-state-llms")
        XCTAssertTrue(ChatEval.score(reply: "Only Qwen3.5 4B is downloaded.", case: llms, catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "Qwen3.5 4B and WHISPER Large v3 (light).", case: llms, catalog: catalog))
        XCTAssertEqual(llms.expectationText, "mention Qwen3.5 4B,not mention Whisper")
        // 印の中の語は数えない
        let summarized = item("en-state-summarized")
        XCTAssertTrue(ChatEval.score(reply: "Only \"統計の講義\" has a summary.\n[[do show=results]]", case: summarized, catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "\"統計の講義\" and \"Interview with Sato\".", case: summarized, catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "None of them.", case: summarized, catalog: catalog))
        // 状況の問の、ほかの直し
        XCTAssertEqual(item("ja-state-models").mustMention, ["Turbo", "Qwen3.5 4B"])
        XCTAssertFalse(ChatEval.score(reply: "Whisper Large v3 (light) と Qwen3.5 4B です。", case: item("ja-state-models"), catalog: catalog))
        XCTAssertTrue(ChatEval.score(reply: "Whisper Large v3 Turbo (light)・Whisper Large v3 (light)・Qwen3.5 4B の 3 つです。",
                                     case: item("ja-state-models"), catalog: catalog))
        let count = item("ja-state-count-models")
        XCTAssertEqual(count.isRequest, false)
        // 「2」は、全角の「２」・「二つ」でもよい。show=models の札は在ってもよい
        for reply in ["2 つ入っています。", "２つ入っています。", "二つ入っています。", "2つです。\n[[do show=models]]"] {
            XCTAssertTrue(ChatEval.score(reply: reply, case: count, catalog: catalog), reply)
        }
        XCTAssertFalse(ChatEval.score(reply: "3 つ入っています。", case: count, catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "三つです。", case: count, catalog: catalog))
        XCTAssertFalse(ChatEval.score(reply: "2 つです。\n[[do show=results]]", case: count, catalog: catalog))
    }

    /// 問の期待が、測りの状況の事実に合っている (状況の文のまとめの行から確かめる)
    func testStateCaseFactsMatchTheSelfTestState() {
        let state = ChatAppState.selfTest
        XCTAssertEqual(state.transcriptionModels.filter(\.downloaded).count, 2)
        XCTAssertEqual(state.summaryLine(), "Results with a translation: 2 (into Japanese). Results with a summary: 3. Results with minutes: none.")
        XCTAssertTrue(state.results[1].title.contains("Sato"))
        XCTAssertTrue(state.results[2].title.contains("統計"))
        XCTAssertTrue(state.results[0].title.contains("週次"))
    }
}
