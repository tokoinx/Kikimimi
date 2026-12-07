import Foundation
import XCTest
@testable import KikimimiCore

/// 印の書き方のゆるさ: `do` の抜け・set と do の取り違え・読めない `[[…]]` を見える文に残さない事
final class ChatLenientMarksTests: XCTestCase {
    let catalog = ChatSettingsCatalog.items()

    /// 本物のモデルが書いた、`do` の抜けた 4 つの形は、`[[do …]]` と同じに読む
    func testMarkersWithoutDoAreActions() {
        let cases: [(String, String)] = [("[[show=models]]", "show=models"), ("[[open=1]]", "open=1"),
                                         ("[[open=2]]", "open=2"), ("[[open 2]]", "open=2")]
        for (marker, normalized) in cases {
            let parsed = ChatActionParser.parse("OK.\n" + marker, catalog: catalog)
            XCTAssertEqual(parsed.actions.map(\.normalized), [normalized], marker)
            XCTAssertEqual(parsed.visibleText, "OK.", marker)
            XCTAssertTrue(parsed.rejected.isEmpty, marker)
            // 正しい形と、読んだ結果が全く同じ
            let proper = ChatActionParser.parse("OK.\n[[do \(normalized)]]", catalog: catalog)
            XCTAssertEqual(parsed, proper, marker)
        }
        XCTAssertEqual(ChatActionParser.parse("[[summarize]]", catalog: catalog).actions.map(\.normalized), ["summarize"])
        XCTAssertEqual(ChatActionParser.parse("[[translate=EN]]", catalog: catalog).actions.map(\.normalized), ["translate=en"])
        // 設定の画面を開く印は、今までどおり
        let settings = ChatActionParser.parse("[[open settings=llm]]", catalog: catalog)
        XCTAssertEqual(settings.opens, [ChatOpenSettings(page: .llm)])
        XCTAssertTrue(settings.actions.isEmpty)
    }

    /// `do` の抜けた形も、ページを読んだ回は 1 つも通さない (正しい形と同じ守り)
    func testMarkersWithoutDoAreRejectedOnPageTurns() {
        let parsed = ChatActionParser.parse("x\n[[show=models]]\n[[open 2]]\n[[set summarize]]\n[[do useVAD=off]]",
                                            catalog: catalog, allowSettings: false)
        XCTAssertTrue(parsed.actions.isEmpty)
        XCTAssertTrue(parsed.proposals.isEmpty)
        XCTAssertEqual(parsed.rejected, ["[[show=models]]", "[[open 2]]", "[[set summarize]]", "[[do useVAD=off]]"])
        XCTAssertEqual(parsed.visibleText, "x")
    }

    /// 読めない `[[…]]` は見える文・流している途中の文・履歴に残さず、rejected に入れる
    func testUnreadableBracketsDoNotStayVisible() {
        let parsed = ChatActionParser.parse("See [[foo bar]] here.", catalog: catalog)
        XCTAssertEqual(parsed.visibleText, "See  here.")
        XCTAssertEqual(parsed.rejected, ["[[foo bar]]"])
        XCTAssertFalse(ChatActionParser.stripMarkers("a [[foo bar]] b").contains("[["))
        XCTAssertFalse(ChatActionParser.visiblePrefix("a [[foo bar]] b [[do summ").contains("[["))
    }

    /// `[[do 鍵=値]]` (鍵が設定の鍵) は `[[set 鍵=値]]` と同じに読む。設定と同じ検査を通す
    func testDoWithASettingKeyIsASetting() {
        let parsed = ChatActionParser.parse("OK.\n[[do useVAD=off]]", catalog: catalog)
        XCTAssertEqual(parsed, ChatActionParser.parse("OK.\n[[set useVAD=off]]", catalog: catalog))
        XCTAssertEqual(parsed.proposals.map(\.key), ["useVAD"])
        XCTAssertTrue(parsed.actions.isEmpty)
        // 取れない値は、設定と同じく当てない
        XCTAssertEqual(ChatActionParser.parse("[[do useVAD=maybe]]", catalog: catalog).rejected, ["[[do useVAD=maybe]]"])
        // チャットから変えない鍵は、読み替えても当てない
        XCTAssertEqual(ChatActionParser.parse("[[do chatAutoApply=off]]", catalog: catalog).rejected, ["[[do chatAutoApply=off]]"])
    }

    /// `[[set 名前=値]]`・`[[set 名前]]` (名前が動作) は `[[do 名前=値]]` と同じに読む
    func testSetWithAnActionNameIsAnAction() {
        XCTAssertEqual(ChatActionParser.parse("[[set translate=en]]", catalog: catalog).actions.map(\.normalized), ["translate=en"])
        XCTAssertEqual(ChatActionParser.parse("[[set summarize]]", catalog: catalog).actions.map(\.normalized), ["summarize"])
        let set = ChatActionParser.parse("OK.\n[[set open=2]]", catalog: catalog)
        XCTAssertEqual(set, ChatActionParser.parse("OK.\n[[do open=2]]", catalog: catalog))
        // 値の検査は動作と同じ
        XCTAssertEqual(ChatActionParser.parse("[[set translate=xx]]", catalog: catalog).rejected, ["[[set translate=xx]]"])
    }

    /// `[[do 鍵]]` (設定の鍵で値なし) は、値を推し量らずに当てない
    func testDoWithASettingKeyAndNoValueIsRejected() {
        let parsed = ChatActionParser.parse("OK.\n[[do showNotes]]", catalog: catalog)
        XCTAssertTrue(parsed.proposals.isEmpty)
        XCTAssertTrue(parsed.actions.isEmpty)
        XCTAssertEqual(parsed.rejected, ["[[do showNotes]]"])
        XCTAssertEqual(parsed.visibleText, "OK.")
    }

    /// 設定でも動作でもない名前は当てず、見える文にも残さない (録音・調べ物は、チャットから出来ない事のまま)
    func testUnknownNamesAreRejectedAndHidden() {
        for marker in ["[[do start=recording]]", "[[set research=on]]", "[[do showNotes]]", "[[record=start]]", "[[delete]]",
                       "[[research on]]", "[[]]", "[[open]]", "[[openai]]"] {
            let parsed = ChatActionParser.parse("x " + marker + " y", catalog: catalog)
            XCTAssertTrue(parsed.actions.isEmpty, marker)
            XCTAssertTrue(parsed.proposals.isEmpty, marker)
            XCTAssertEqual(parsed.rejected, [marker], marker)
            XCTAssertFalse(parsed.visibleText.contains("[["), marker)
        }
    }
}
