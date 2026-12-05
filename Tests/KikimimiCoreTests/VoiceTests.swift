import Foundation
import XCTest
@testable import KikimimiCore

/// 声でのやりとりの純粋な計算: 区切り (VoiceEndpoint)・読み上げる文の切り方 (ReadAloudChunker)・読み上げる形 (SpeechText)
final class VoiceTests: XCTestCase {
    // MARK: 区切り

    /// 強さ level の音を seconds 秒 (440 Hz の正弦波。level は RMS)
    private func tone(_ level: Float, seconds: Double) -> [Float] {
        let count = Int(seconds * 16_000)
        let amplitude = level * Float(2).squareRoot()
        return (0..<count).map { amplitude * Float(sin(2 * Double.pi * 440 * Double($0) / 16_000)) }
    }

    private func silence(_ seconds: Double, level: Float = 0) -> [Float] {
        level == 0 ? [Float](repeating: 0, count: Int(seconds * 16_000)) : tone(level, seconds: seconds)
    }

    func testVoiceThenSilenceFinishes() {
        var endpoint = VoiceEndpoint()
        XCTAssertEqual(endpoint.append(silence(0.5)), .waiting)
        XCTAssertEqual(endpoint.append(tone(0.1, seconds: 1)), .speaking)
        // 1.1 秒の間では、まだ切らない (息つぎ)
        XCTAssertEqual(endpoint.append(silence(1.1)), .speaking)
        XCTAssertEqual(endpoint.append(silence(0.1)), .finished(.endOfSpeech))
        XCTAssertTrue(endpoint.heardVoice)
        // 区切りの後は、何を入れても変わらない
        XCTAssertEqual(endpoint.append(tone(0.2, seconds: 1)), .finished(.endOfSpeech))
    }

    func testShortPauseInsideSpeechDoesNotFinish() {
        var endpoint = VoiceEndpoint()
        endpoint.append(silence(0.3))
        endpoint.append(tone(0.1, seconds: 1))
        endpoint.append(silence(0.6))
        XCTAssertEqual(endpoint.append(tone(0.1, seconds: 1)), .speaking)
        XCTAssertEqual(endpoint.append(silence(1.2)), .finished(.endOfSpeech))
    }

    func testNoSpeechForEightSeconds() {
        var endpoint = VoiceEndpoint()
        XCTAssertEqual(endpoint.append(silence(7.9, level: 0.003)), .waiting)
        XCTAssertEqual(endpoint.append(silence(0.1, level: 0.003)), .finished(.noSpeech))
        XCTAssertFalse(endpoint.heardVoice)
        // 確認用に縮めた長さ
        var short = VoiceEndpoint(noSpeechLimit: 1.5)
        XCTAssertEqual(short.append(silence(1.5)), .finished(.noSpeech))
    }

    func testHighNoiseFloorRaisesTheThreshold() {
        // 雑音の底 0.05 は、上限 0.02 に収める: 境は 0.06
        var endpoint = VoiceEndpoint()
        endpoint.append(silence(0.3, level: 0.05))
        XCTAssertEqual(endpoint.threshold ?? 0, 0.06, accuracy: 0.0001)
        // 底と同じ強さの音は、声にしない
        XCTAssertEqual(endpoint.append(silence(2, level: 0.05)), .waiting)
        XCTAssertEqual(endpoint.append(tone(0.2, seconds: 0.5)), .speaking)
        // 静かな部屋 (底 0) では、境は下限の 0.01
        var quiet = VoiceEndpoint()
        quiet.append(silence(0.3))
        XCTAssertEqual(quiet.threshold ?? 0, 0.01, accuracy: 0.0001)
        XCTAssertEqual(quiet.append(tone(0.008, seconds: 1)), .waiting)
    }

    func testTooLong() {
        var endpoint = VoiceEndpoint()
        endpoint.append(silence(0.3))
        // 話し続けて 60 秒
        XCTAssertEqual(endpoint.append(tone(0.1, seconds: 59.6)), .speaking)
        XCTAssertEqual(endpoint.append(tone(0.1, seconds: 0.1)), .finished(.tooLong))
        XCTAssertTrue(endpoint.heardVoice)
    }

    func testShortClickIsNotVoice() {
        var endpoint = VoiceEndpoint()
        endpoint.append(silence(0.3))
        // 0.1 秒だけの強い音 (机をたたく音など) は、声にしない
        for _ in 0..<5 {
            XCTAssertEqual(endpoint.append(tone(0.5, seconds: 0.1)), .waiting)
            XCTAssertEqual(endpoint.append(silence(0.5)), .waiting)
        }
        XCTAssertFalse(endpoint.heardVoice)
    }

    func testOddSizedBuffersAreJoined() {
        // 枠の長さに合わない大きさのバッファでも、同じに数える
        var endpoint = VoiceEndpoint()
        let all = silence(0.3) + tone(0.1, seconds: 1) + silence(1.3)
        var state = VoiceEndpoint.State.waiting
        var offset = 0
        while offset < all.count {
            let end = min(all.count, offset + 777)
            state = endpoint.append(Array(all[offset..<end]))
            offset = end
        }
        XCTAssertEqual(state, .finished(.endOfSpeech))
    }

    // MARK: 文の切り方

    func testJapaneseSentences() {
        var chunker = ReadAloudChunker()
        XCTAssertEqual(chunker.take("まず設定を開いてください。次に「VAD」を切", final: false), ["まず設定を開いてください。"])
        XCTAssertEqual(chunker.take("まず設定を開いてください。次に「VAD」を切ってください！それで終わり", final: false),
                       ["次に「VAD」を切ってください！"])
        XCTAssertEqual(chunker.take("まず設定を開いてください。次に「VAD」を切ってください！それで終わりです", final: true),
                       ["それで終わりです"])
    }

    func testEnglishSentencesAndDecimals() {
        var chunker = ReadAloudChunker()
        // 途中の「3.」は、続きが来るかもしれないので切らない
        XCTAssertEqual(chunker.take("Open the settings first. Set it to 3.", final: false), ["Open the settings first."])
        XCTAssertEqual(chunker.take("Open the settings first. Set it to 3.5 seconds. Done?", final: false),
                       ["Set it to 3.5 seconds."])
        XCTAssertEqual(chunker.take("Open the settings first. Set it to 3.5 seconds. Done? Yes, that is all.", final: true),
                       ["Done? Yes, that is all."])
    }

    func testShortFragmentsAreJoined() {
        var chunker = ReadAloudChunker()
        // 「はい。」(3 字) は、次の文とつなぐ
        XCTAssertEqual(chunker.take("はい。", final: false), [])
        XCTAssertEqual(chunker.take("はい。設定を開いてください。", final: false), ["はい。設定を開いてください。"])
        // final では、短くても返す
        var last = ReadAloudChunker()
        XCTAssertEqual(last.take("OK.", final: true), ["OK."])
    }

    func testNewlineEndsASentence() {
        var chunker = ReadAloudChunker()
        XCTAssertEqual(chunker.take("- Open the settings window\n- Turn off the switch\n", final: false),
                       ["- Open the settings window", "- Turn off the switch"])
    }

    func testRewrittenTextIsNotReadTwice() {
        var chunker = ReadAloudChunker()
        XCTAssertEqual(chunker.take("This is the first sentence. ", final: false), ["This is the first sentence."])
        // 前の文の続きでない文: すでに切り出した長さより先だけを見る
        XCTAssertEqual(chunker.take("THIS IS THE FIRST SENTENCE. And the second sentence. ", final: false),
                       ["And the second sentence."])
        // 短くなった (書き換えで縮んだ): 何も返さず、落ちない
        XCTAssertEqual(chunker.take("Short", final: false), [])
        XCTAssertEqual(chunker.take("Short", final: true), [])
    }

    func testCodeAndMarksAreNotRead() {
        var chunker = ReadAloudChunker()
        let text = "Run **this** command:\n```\nswift build\n```\nThen check the `output` here. See https://example.com/page for more."
        let spoken = chunker.take(text, final: true)
        XCTAssertEqual(spoken, ["Run this command:", "Then check the output here.", "See for more."])
        XCTAssertFalse(spoken.joined().contains("swift build"))
        // 閉じていないコードは、書いている途中でも読まない
        var open = ReadAloudChunker()
        XCTAssertEqual(open.take("Type:\n```\nlet value = 1. ", final: false), [])
        XCTAssertEqual(open.take("Type:\n```\nlet value = 1. \n```\nThat is all for now.", final: true),
                       ["Type: That is all for now."])
    }

    // MARK: 読み上げる形

    func testPlainText() {
        XCTAssertEqual(SpeechText.plain("## Title\n> quoted **bold** _it_ `code`"), "Title quoted bold it code")
        XCTAssertEqual(SpeechText.plain("```\nonly code\n```"), "")
        XCTAssertEqual(SpeechText.plain("詳しくは https://example.com/a?b=1 を見てください。"), "詳しくは を見てください。")
        XCTAssertEqual(SpeechText.plain("   \n\t  "), "")
        XCTAssertEqual(SpeechText.plain("a  b\n\nc"), "a b c")
    }
}
