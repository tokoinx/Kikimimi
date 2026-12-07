import Foundation
import XCTest
@testable import KikimimiCore

/// 見直しで見つかった、印の読み方・動作の値・発言の言語の見立ての欠点の直し
final class ChatCoreFixTests: XCTestCase {
    let catalog = ChatSettingsCatalog.items()

    private func parse(_ text: String) -> ChatParseResult { ChatActionParser.parse(text, catalog: catalog) }

    /// 1. 長さの上限で切れた答えの、終わりの閉じていない `[[` から後ろは、見える文から切り、rejected に入れる
    func testTruncatedTailIsCutAndReported() {
        let parsed = parse("訳します。\n[[do transl")
        XCTAssertEqual(parsed.visibleText, "訳します。")
        XCTAssertEqual(parsed.rejected, ["[[do transl"])
        XCTAssertTrue(parsed.actions.isEmpty)
        // 前に閉じた印が在っても、それは読み、終わりだけを切る
        let mixed = parse("要約します。\n[[do summarize]]\n[[do transl")
        XCTAssertEqual(mixed.actions.map(\.normalized), ["summarize"])
        XCTAssertEqual(mixed.visibleText, "要約します。")
        XCTAssertEqual(mixed.rejected, ["[[do transl"])
        // 流している途中の文・履歴の文も、同じに切る
        XCTAssertEqual(ChatActionParser.visiblePrefix("訳します。\n[[do transl"), "訳します。\n")
        XCTAssertFalse(ChatActionParser.stripMarkers("訳します。\n[[do transl").contains("[["))
    }

    /// 2. 前の閉じない `[[` は、後ろの本物の印を飲み込まない。その `[[` と後ろの文は残す
    func testEarlierUnclosedBracketDoesNotSwallowMarker() {
        let parsed = parse("Wiki は [[ で始めます。[[do summarize]]")
        XCTAssertEqual(parsed.visibleText, "Wiki は [[ で始めます。")
        XCTAssertEqual(parsed.actions.map(\.normalized), ["summarize"])
        XCTAssertTrue(parsed.rejected.isEmpty)
        // 設定の印でも同じ
        let setting = parse("[[ は印の始まり。[[set useVAD=off]]")
        XCTAssertEqual(setting.proposals.map(\.key), ["useVAD"])
        XCTAssertEqual(setting.visibleText, "[[ は印の始まり。")
    }

    /// 3. 自由な文を値に取る動作は、`=`・`:` の時だけ読む。Wiki のリンクのような物は仕事にしない
    func testFreeTextActionsNeedASeparator() {
        for marker in ["[[Ask HN]]", "[[Find out more]]", "[[Rename Page]]"] {
            let parsed = parse("See " + marker + ".")
            XCTAssertTrue(parsed.actions.isEmpty, marker)
            XCTAssertEqual(parsed.rejected, [marker], marker)
            XCTAssertFalse(parsed.visibleText.contains("[["), marker)
        }
        // `=`・`:` の形は、今までどおり
        XCTAssertEqual(parse("[[ask=What was decided?]]").actions.map(\.normalized), ["ask=What was decided?"])
        XCTAssertEqual(parse("[[find:budget]]").actions.map(\.normalized), ["find=budget"])
        XCTAssertEqual(parse("[[rename=Weekly]]").actions.map(\.normalized), ["rename=Weekly"])
    }

    /// 3. 決まった語から選ぶ動作は、値が通る時だけ、空白の区切りも読む
    func testChoiceActionsAcceptASpaceOnlyWithAValidValue() {
        let good: [(String, String)] = [("[[open 2]]", "open=2"), ("[[translate en]]", "translate=en"),
                                        ("[[minutes meeting]]", "minutes=meeting"), ("[[show models]]", "show=models"),
                                        ("[[export srt:translation]]", "export=srt:translation"),
                                        ("[[download speakers]]", "download=speakers")]
        for (marker, normalized) in good {
            XCTAssertEqual(parse(marker).actions.map(\.normalized), [normalized], marker)
        }
        for marker in ["[[open nine]]", "[[open 12]]", "[[show everything]]", "[[minutes party]]", "[[translate english please]]"] {
            let parsed = parse("x " + marker)
            XCTAssertTrue(parsed.actions.isEmpty, marker)
            XCTAssertEqual(parsed.rejected, [marker], marker)
            XCTAssertEqual(parsed.visibleText, "x", marker)
        }
        // 値の無い形は、大文字・小文字を問わず今までどおり
        XCTAssertEqual(parse("[[Summarize]]").actions.map(\.normalized), ["summarize"])
        XCTAssertEqual(parse("[[audit]]").actions.map(\.normalized), ["audit"])
        // 空白で区切った設定は読まない
        XCTAssertTrue(parse("[[useVAD off]]").proposals.isEmpty)
    }

    /// 4. 動作の値の、対になった囲みを 1 組だけ外す。外して空なら「値が無い」
    func testActionValuesLoseOneQuotePair() {
        XCTAssertEqual(parse("[[do rename=\"Weekly Sync\"]]").actions.first?.value, "Weekly Sync")
        XCTAssertEqual(parse("[[do find=\"budget\"]]").actions.first?.value, "budget")
        XCTAssertEqual(parse("[[do translate=\"en\"]]").actions.map(\.normalized), ["translate=en"])
        let pairs = ["'budget'", "“budget”", "‘budget’", "「budget」", "『budget』", " \"budget\" "]
        for quoted in pairs {
            XCTAssertEqual(ChatActions.request(name: "find", value: quoted)?.value, "budget", quoted)
        }
        // 1 組だけ外す。対にならない物は外さない
        XCTAssertEqual(ChatActions.request(name: "find", value: "\"'budget'\"")?.value, "'budget'")
        XCTAssertEqual(ChatActions.request(name: "find", value: "\"budget'")?.value, "\"budget'")
        // 空になれば、値の要る動作ははねる
        let empty = parse("[[do find=\"\"]]")
        XCTAssertTrue(empty.actions.isEmpty)
        XCTAssertEqual(empty.rejected, ["[[do find=\"\"]]"])
        XCTAssertNil(ChatActions.request(name: "find", value: "「」"))
        // 設定の側も、同じ関数で外す (「」も)
        XCTAssertEqual(ChatSettingItem.unquoted("「off」"), "off")
        XCTAssertEqual(parse("[[set useVAD=「off」]]").proposals.map(\.key), ["useVAD"])
    }

    /// 5. 発言の言語の見立て (かな・漢字・ラテンの字の割合)
    func testLanguageGuessByScriptShare() {
        let table: [(String, String, String)] = [
            ("What does すみません mean in this recording?", "en", "English"),
            ("What does すみません mean in this recording?", "ja", "English"),
            ("VAD無効", "ja", "Japanese"),
            ("下载9B模型", "zh", "Simplified Chinese"),
            ("beam search って何", "en", "Japanese"),
            ("翻訳先を English", "ja", "Japanese"),
            ("Qwen3.5 9B をダウンロードして", "en", "Japanese"),
            ("議事録作成依頼書類一式確認願", "ja", "Japanese"),
            ("What does 会議 mean?", "en", "English"),
            ("テスト", "en", "Japanese")
        ]
        for (text, ui, expected) in table {
            XCTAssertEqual(ChatLanguageGuess.name(of: text, uiLanguage: ui), expected, "\(text) (\(ui))")
        }
    }
}
