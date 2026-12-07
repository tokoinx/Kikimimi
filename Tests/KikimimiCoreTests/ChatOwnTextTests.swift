import XCTest
@testable import KikimimiCore

/// 発言が自分の文 (貼り付けた文など) を持つかの見立て (`ChatOwnText`)
final class ChatOwnTextTests: XCTestCase {
    private let pasteIDs = ["ja-paste-summarize", "en-paste-summarize", "ja-paste-translate", "en-paste-translate",
                            "ja-paste-long-summarize"]

    func testPastedTextIsOwnText() throws {
        for id in pasteIDs {
            let item = try XCTUnwrap(ChatEvalCases.all.first { $0.id == id }, id)
            XCTAssertTrue(ChatOwnText.hasOwnText(item.utterance), id)
        }
        XCTAssertTrue(ChatOwnText.hasOwnText("この録音を要約してください。\n箇条書きでお願いします。"))
    }

    func testShortRequestsAreNotOwnText() {
        for message in ["この録音を要約して", "Summarize this recording", "英語に翻訳して", "10:30 の会議の録音を要約して",
                        "https://example.com を読んで要約して", "お願い: 要約して", ""] {
            XCTAssertFalse(ChatOwnText.hasOwnText(message), message)
        }
    }

    /// 分かれ目 (改行・「:」) が無くても、長い発言は、自分の文を持つと見る
    func testLongMessageIsOwnText() {
        let sentence = "今日は朝から晴れていて、近くの公園では子どもたちが楽しそうにボールで遊んでいました。"
        let long = String(repeating: sentence, count: 5) + "この文を1行でまとめてください"
        XCTAssertEqual(ChatOwnText.parts(of: long).count, 1)
        XCTAssertTrue(ChatOwnText.hasOwnText(long))
        XCTAssertTrue(ChatOwnText.hasOwnText(String(repeating: "a", count: ChatOwnText.longMessageCharacters)))
        XCTAssertFalse(ChatOwnText.hasOwnText(String(repeating: "a", count: ChatOwnText.longMessageCharacters - 1)))
        // 前後の空白は、長さに数えない
        XCTAssertFalse(ChatOwnText.hasOwnText(String(repeating: " ", count: 300) + "この録音を要約して"))
    }

    func testPartsKeepTimesAndLinks() {
        XCTAssertEqual(ChatOwnText.parts(of: "10:30 の会議"), ["10:30 の会議"])
        XCTAssertEqual(ChatOwnText.parts(of: "https://example.com を読んで"), ["https://example.com を読んで"])
        XCTAssertEqual(ChatOwnText.parts(of: "訳して：明日\r\n晴れ: です"), ["訳して", "明日", "晴れ", "です"])
        XCTAssertEqual(ChatOwnText.parts(of: " \n : "), [])
    }

    /// 今在る測りの例 (貼った文の例のほか) を巻き込まない見張り
    func testOtherEvalCasesAreNotOwnText() {
        for item in ChatEvalCases.all where !pasteIDs.contains(item.id) {
            XCTAssertFalse(ChatOwnText.hasOwnText(item.utterance), item.id)
        }
    }
}
