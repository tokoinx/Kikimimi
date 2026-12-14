import XCTest
@testable import KikimimiCore

/// 画面から読んだ題と、訳の表から作った文の比べ方 (UITextMatch) の試験
final class UITextMatchTests: XCTestCase {
    func testTheSameTextIsTheSame() {
        XCTAssertTrue(UITextMatch.same("Votre fichier : a.gguf", "Votre fichier : a.gguf"))
        XCTAssertTrue(UITextMatch.same("", ""))
    }

    func testNoBreakSpaceMatchesAPlainSpace() {
        // 訳の表の文 (U+00A0) と、AppKit が返した題 (U+0020)
        XCTAssertTrue(UITextMatch.same("Votre fichier\u{00A0}: a.gguf", "Votre fichier : a.gguf"))
        XCTAssertTrue(UITextMatch.same("Votre fichier : a.gguf", "Votre fichier\u{00A0}: a.gguf"))
    }

    func testNarrowNoBreakSpaceMatchesAPlainSpace() {
        XCTAssertTrue(UITextMatch.same("Traduire en\u{202F}: anglais", "Traduire en : anglais"))
        XCTAssertTrue(UITextMatch.same("a\u{202F}b\u{00A0}c", "a\u{00A0}b\u{202F}c"))
    }

    func testOneOtherCharacterMakesItDifferent() {
        XCTAssertFalse(UITextMatch.same("Votre fichier\u{00A0}: a.gguf", "Votre fichier : a.ggufx"))
        XCTAssertFalse(UITextMatch.same("Votre fichier : a.gguf", "Votre fichier ; a.gguf"))
    }

    func testCaseMatters() {
        XCTAssertFalse(UITextMatch.same("Votre fichier : a.gguf", "votre fichier : a.gguf"))
    }

    func testTheNumberOfSpacesMatters() {
        XCTAssertFalse(UITextMatch.same("Votre fichier : a", "Votre fichier  : a"))
        XCTAssertFalse(UITextMatch.same("Votre fichier\u{00A0}\u{00A0}: a", "Votre fichier : a"))
        XCTAssertFalse(UITextMatch.same("Votre fichier : a", "Votre fichier: a"))
    }

    func testOtherSpacesAreNotChanged() {
        // 改行しない空白の 2 つだけを替える (タブ・全角の空白・改行は、そのまま)
        XCTAssertFalse(UITextMatch.same("a\tb", "a b"))
        XCTAssertFalse(UITextMatch.same("a\u{3000}b", "a b"))
        XCTAssertEqual(UITextMatch.plainSpaces("a\u{00A0}b\u{202F}c\u{3000}d"), "a b c\u{3000}d")
    }
}
