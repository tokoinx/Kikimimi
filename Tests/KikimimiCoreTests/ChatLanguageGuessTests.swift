import Foundation
import XCTest
@testable import KikimimiCore

/// 発言の言語の見立てと、発言の前の見出し (種類と言語)
final class ChatLanguageGuessTests: XCTestCase {
    private func name(_ text: String, _ ui: String) -> String { ChatLanguageGuess.name(of: text, uiLanguage: ui) }

    /// OS の版で揺れない、はっきりした文だけを使う
    func testGuesses() {
        XCTAssertEqual(name("VAD を切って", "en"), "Japanese")
        XCTAssertEqual(name("Turn off skip silence, please.", "ja"), "English")
        XCTAssertEqual(name("Thanks!", "ja"), "English")
        XCTAssertEqual(name("ok", "es"), "Spanish")
        XCTAssertEqual(name("ok", "ja"), "English")
        XCTAssertEqual(name("翻訳", "ja"), "Japanese")
        XCTAssertEqual(name("翻訳", "zh"), "Simplified Chinese")
        XCTAssertEqual(name("¿Puedes traducir esta grabación al inglés, por favor? Muchas gracias por tu ayuda.", "ja"), "Spanish")
        XCTAssertEqual(name("Pouvez-vous traduire cet enregistrement en anglais, s'il vous plaît ? Merci beaucoup.", "ja"), "French")
        XCTAssertEqual(name("Kannst du diese Aufnahme bitte ins Englische übersetzen? Vielen Dank für deine Hilfe.", "ja"), "German")
        XCTAssertEqual(name("이 녹음을 영어로 번역해 주세요. 정말 감사합니다.", "ja"), "Korean")
        XCTAssertEqual(name("ช่วยแปลการบันทึกนี้เป็นภาษาอังกฤษให้หน่อยได้ไหม ขอบคุณมาก", "ja"), "Thai")
        XCTAssertEqual(name("Пожалуйста, переведите эту запись на английский язык. Большое спасибо.", "ja"), "Russian")
        XCTAssertEqual(name("", "ja"), "Japanese")
        XCTAssertEqual(name("123", "fr"), "French")
    }

    /// 決め手が無い時の、字の種類と画面の言語
    func testFallbacks() {
        XCTAssertEqual(name("안녕", "en"), "Korean")
        XCTAssertEqual(name("สวัสดี", "en"), "Thai")
        XCTAssertEqual(name("Привет", "en"), "Russian")
        XCTAssertEqual(name("ok", "de"), "German")
        XCTAssertEqual(name("ok", "zh"), "English")
        XCTAssertEqual(name("!!!", "zh"), "Simplified Chinese")
        XCTAssertEqual(name("?", "system"), "English")
        XCTAssertEqual(name("?", ""), "English")
        // 中黒だけでは日本語にしない
        XCTAssertEqual(name("A・B", "en"), "English")
    }

    /// 見出しは、種類と言語で決まる。build は、今の発言と画面の言語から言語を決める
    func testLabelsAndBuild() throws {
        XCTAssertEqual(ChatPromptBuilder.messageLabel(kind: .request, language: "Japanese"), "User request (answer in Japanese):")
        XCTAssertEqual(ChatPromptBuilder.messageLabel(kind: .notRequest, language: "Japanese"),
                       "User message, not a request (answer in Japanese):")
        XCTAssertEqual(ChatPromptBuilder.messageLabel(kind: .unknown, language: "Japanese"), "User message (answer in Japanese):")

        struct Values: ChatSettingsAccess {
            let ui: String?
            func currentValue(for key: String) -> String? { key == SettingKey.uiLanguage.rawValue ? ui : nil }
        }
        final class Engine: TextGenerating {
            var contextLength: Int { 32768 }
            func tokenCount(_ text: String) -> Int { text.count / 4 + 1 }
            func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String { "" }
        }
        let catalog = ChatSettingsCatalog.items()
        func user(_ text: String, ui: String?, kind: ChatMessageKind) throws -> LLMPrompt {
            try ChatPromptBuilder.build(history: [], newUserText: text, catalog: catalog, access: Values(ui: ui), pages: [],
                                        researchOn: false, autoApply: true, state: .selfTest, kind: kind, engine: Engine())
        }
        let ja = try user("要約して", ui: "en", kind: .request)
        XCTAssertTrue(ja.user.hasSuffix("</app_state>\n\nUser request (answer in Japanese):\n要約して"))
        let en = try user("Thanks!", ui: "ja", kind: .notRequest)
        XCTAssertTrue(en.user.hasSuffix("\n\nUser message, not a request (answer in English):\nThanks!"))
        let unknown = try user("ok", ui: "es", kind: .unknown)
        XCTAssertTrue(unknown.user.hasSuffix("\n\nUser message (answer in Spanish):\nok"))
        // system の文は、種類と言語で変わらない
        XCTAssertEqual(ja.system, en.system)
        XCTAssertEqual(ja.system, unknown.system)
    }
}
