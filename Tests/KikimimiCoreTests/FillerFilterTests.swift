import XCTest
@testable import KikimimiCore

/// 言いよどみ (フィラー) を隠す関数 (`FillerFilter.strip`)。入力の行は、2026-12-03 に読み上げの音声を Whisper に掛けた出力そのまま
final class FillerFilterTests: XCTestCase {
    func testJapaneseFillersAreRemoved() {
        XCTAssertEqual(FillerFilter.strip("えー、本日は…"), "本日は…")
        XCTAssertEqual(FillerFilter.strip("あのお、最初に、えっと、今日の予定を確認します。"), "最初に、今日の予定を確認します。")
        XCTAssertEqual(FillerFilter.strip("うーん、そうですね、まあ、3時には終わると思います。"), "そうですね、3時には終わると思います。")
        XCTAssertEqual(FillerFilter.strip("えーと、次に、そのお、予算の話をします。"), "次に、予算の話をします。")
    }

    func testJapaneseWordsWithMeaningStay() {
        let line = "あの人が担当なので、あの資料を見てください。"
        XCTAssertEqual(FillerFilter.strip(line), line)
        XCTAssertEqual(FillerFilter.strip("まあまあです"), "まあまあです")
        XCTAssertEqual(FillerFilter.strip("その件は、はい、そうですね。"), "その件は、はい、そうですね。")
        XCTAssertEqual(FillerFilter.strip("うん、分かった。"), "うん、分かった。")
        // 後ろが読点でも文の終わりでもない「えー」(「えーっ!」など) は残す
        XCTAssertEqual(FillerFilter.strip("えーっ!本当に?"), "えーっ!本当に?")
    }

    func testEnglishFillersAreRemoved() {
        XCTAssertEqual(FillerFilter.strip("Um, thank you all for coming today."), "Thank you all for coming today.")
        XCTAssertEqual(FillerFilter.strip("So, uh, first, let me, um, go over the schedule, …"),
                       "So, first, let me go over the schedule, …")
        XCTAssertEqual(FillerFilter.strip("Uh, next, I mean, let's talk about the budget."),
                       "Next, I mean, let's talk about the budget.")
        XCTAssertEqual(FillerFilter.strip("I think, uh."), "I think.")
        XCTAssertEqual(FillerFilter.strip("It was good. Hmm, maybe not."), "It was good. Maybe not.")
        XCTAssertEqual(FillerFilter.strip("UMM, okay."), "Okay.")
    }

    func testEnglishWordsWithMeaningStay() {
        for line in ["You know, it works.", "Well, so, ah, I see.", "The umbrella is here.", "Her answer was err-free.",
                     "Uh-huh, right."] {
            XCTAssertEqual(FillerFilter.strip(line), line, line)
        }
    }

    func testOnlyFillersOrEmptyStayAsTheyAre() {
        XCTAssertEqual(FillerFilter.strip("えーと"), "えーと")
        XCTAssertEqual(FillerFilter.strip("えー、"), "えー、")
        XCTAssertEqual(FillerFilter.strip("Um."), "Um.")
        XCTAssertEqual(FillerFilter.strip(""), "")
        XCTAssertEqual(FillerFilter.strip("   "), "   ")
    }

    func testRowsHideFillersButTheTranscriptStays() {
        let segments = [TranscriptSegment(start: 0, end: 2, text: "えー、本日は晴れです。", translation: "Um, it is sunny today.")]
        let transcript = Transcript(sourceName: "a.wav", segments: segments, language: "ja", translationLanguage: "en")
        let cache = TranscriptRowCache()
        let job = UUID()
        let plain = cache.items(of: transcript, job: job, done: true, bilingual: true, query: "", target: "en")
        XCTAssertEqual(plain.first?.text, "えー、本日は晴れです。")
        let hidden = cache.items(of: transcript, job: job, done: true, bilingual: true, query: "", target: "en", hideFillers: true)
        XCTAssertEqual(hidden.first?.text, "本日は晴れです。")
        XCTAssertEqual(hidden.first?.translation, "It is sunny today.")
        // 切り替えて戻すと、元の文に戻る
        let back = cache.items(of: transcript, job: job, done: true, bilingual: true, query: "", target: "en")
        XCTAssertEqual(back.first?.text, "えー、本日は晴れです。")
        XCTAssertEqual(transcript.segments[0].text, "えー、本日は晴れです。")
    }

    func testExportHidesFillersOnlyWhenAsked() {
        let segments = [TranscriptSegment(start: 0, end: 2, text: "Um, thank you all for coming today."),
                        TranscriptSegment(start: 2, end: 4, text: "あのお、最初に、えっと、今日の予定を確認します。")]
        let transcript = Transcript(sourceName: "a.wav", segments: segments, language: "en")
        let shown = Exporter.render(transcript, as: .srt, hideFillers: true)
        XCTAssertTrue(shown.contains("Thank you all for coming today."), shown)
        XCTAssertTrue(shown.contains("最初に、今日の予定を確認します。"), shown)
        XCTAssertFalse(shown.contains("Um,"), shown)
        let kept = Exporter.render(transcript, as: .srt)
        XCTAssertTrue(kept.contains("Um, thank you"), kept)
        // txt (原文) も同じ。JSON は保存したままの全部入り
        XCTAssertFalse(Exporter.render(transcript, as: .txt, hideFillers: true).contains("えっと"))
        XCTAssertTrue(Exporter.render(transcript, as: .json, hideFillers: true).contains("えっと"))
    }
}
