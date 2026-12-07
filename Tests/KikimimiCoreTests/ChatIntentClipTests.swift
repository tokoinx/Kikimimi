import Foundation
import XCTest
@testable import KikimimiCore

/// 「頼んでいるか」の確かめの発言を、小さい別の文脈に入る長さに切る
final class ChatIntentClipTests: XCTestCase {
    func testShortTextStaysAsItIs() {
        XCTAssertEqual(ChatIntentCheck.clipped("  ビームサーチを切って  ", maxCharacters: 150), "ビームサーチを切って")
        XCTAssertEqual(ChatIntentCheck.clipped("Turn VAD off", maxCharacters: 12), "Turn VAD off")
    }

    func testLongJapaneseKeepsHeadAndTail() {
        let text = "これは長い文です。" + String(repeating: "あいうえお", count: 200) + "この文を1行でまとめてください"
        let clipped = ChatIntentCheck.clipped(text, maxCharacters: 150)
        XCTAssertLessThanOrEqual(clipped.count, 150)
        XCTAssertTrue(clipped.hasPrefix("これは長い文です。"))
        XCTAssertTrue(clipped.hasSuffix("この文を1行でまとめてください"))
        XCTAssertTrue(clipped.contains("…"))
    }

    func testLongEnglishKeepsHeadAndTail() {
        let text = "Please read this. " + String(repeating: "Lorem ipsum dolor sit amet. ", count: 100) + "Summarize it in one line."
        let clipped = ChatIntentCheck.clipped(text, maxCharacters: 300)
        XCTAssertLessThanOrEqual(clipped.count, 300)
        XCTAssertTrue(clipped.hasPrefix("Please read this."))
        XCTAssertTrue(clipped.hasSuffix("Summarize it in one line."))
    }

    /// 入るまで短くする。どれも入らなければ nil。短い発言は切らない
    func testFittedPromptShortensUntilItFits() throws {
        let long = String(repeating: "あ", count: 2000) + "まとめて"
        let fitted = try XCTUnwrap(ChatIntentCheck.fittedPrompt(userText: long, fits: { $0.user.count <= 400 }))
        XCTAssertTrue(fitted.clipped)
        XCTAssertEqual(fitted.prompt.cache, .side)
        XCTAssertTrue(fitted.prompt.user.hasSuffix("まとめて"))
        XCTAssertLessThanOrEqual(fitted.prompt.user.count, 400)
        XCTAssertNil(ChatIntentCheck.fittedPrompt(userText: long, fits: { _ in false }))
        let short = try XCTUnwrap(ChatIntentCheck.fittedPrompt(userText: "Turn VAD off", fits: { _ in true }))
        XCTAssertFalse(short.clipped)
        XCTAssertEqual(short.prompt.user, "Message: Turn VAD off")
        XCTAssertEqual(ChatIntentCheck.prompt(userText: "x", cache: .none).cache, .none)
    }
}
