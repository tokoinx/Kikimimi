import Foundation
import XCTest
@testable import KikimimiCore
@testable import KikimimiLLM

/// 「メモリ」(役目ごとの利用者の指示) が、依頼をどれだけ長くするかを、本物のモデルの語彙で量る。
///
/// 環境変数 KIKIMIMI_LLM_TEST_MODEL に GGUF の道が在る時だけ中身が走る。無い時は、何もせずに通る
/// (LlamaPrimeTests と同じ)。答えは作らない (語に分けるだけ)。量った数は "MEMTOKENS" の行に出す。
/// 文脈の長さに入り切る事も、ここで見る (入り切らなければ落ちる)
final class MemoryTokenCountTests: XCTestCase {
    nonisolated(unsafe) private static var shared: LlamaEngine?
    nonisolated(unsafe) private static var loadTried = false

    private var engine: LlamaEngine? {
        if !Self.loadTried {
            Self.loadTried = true
            if let path = ProcessInfo.processInfo.environment["KIKIMIMI_LLM_TEST_MODEL"], !path.isEmpty {
                Self.shared = try? LlamaEngine(modelPath: path)
                if Self.shared == nil { XCTFail("could not load \(path)") }
            }
        }
        return Self.shared
    }

    /// 600 字ちょうどの文 (同じ文の繰り返しを、600 字で切る)
    private static func text(_ sentence: String) -> String {
        var s = ""
        while s.count < UserInstructions.maxLength { s += sentence }
        return String(s.prefix(UserInstructions.maxLength))
    }

    /// 日本語 600 字 // l10n: keep (量りに使う文)
    static let japanese = text("短く答えてください。専門の言葉は、やさしい言葉で説明してください。方言は、そのまま残してください。") // l10n: keep (量りに使う文)
    /// 英語 600 字
    static let english = text("Answer briefly, and explain technical words in plain language. Leave dialect as it is. ")

    /// メモリの 3 通り (空・日本語 600 字・英語 600 字)
    static let memories: [(name: String, text: String?)] = [("empty", nil), ("ja600", japanese), ("en600", english)]

    private func log(_ s: String) {
        print("MEMTOKENS \(s)")
    }

    func testMemoryTokensAndTheContext() throws {
        guard let engine else { return }
        let context = engine.contextLength
        log("model \(ProcessInfo.processInfo.environment["KIKIMIMI_LLM_TEST_MODEL"] ?? ""), context \(context) tokens")
        log("memory text: ja600 \(Self.japanese.count) chars \(engine.tokenCount(Self.japanese)) tokens, "
            + "en600 \(Self.english.count) chars \(engine.tokenCount(Self.english)) tokens")

        // チャット: system の文 (今の一覧・リサーチ切・すぐ変える切)
        // 画面の言語で、設定の項目の名前が変わる (英語と日本語の画面の両方を量る)
        let catalog = ChatSettingsCatalog.items()
        let languageBefore = L10n.language
        defer { L10n.language = languageBefore }
        var chatBaseEnglish = 0
        for screen in [UILanguage.en, .ja] {
        L10n.language = screen
        log("chat, screen language \(screen.rawValue): page names line \(ChatPromptBuilder.settingsPageNamesText().count) chars, "
            + "\(engine.tokenCount(ChatPromptBuilder.settingsPageNamesText())) tokens")
        var chatBase = 0
        for memory in Self.memories {
            let system = BuiltInInstructions.chat(catalog: catalog, researchOn: false, autoApply: false, instructions: memory.text)
            let tokens = engine.tokenCount(system)
            if memory.text == nil {
                chatBase = tokens
                if screen == .en { chatBaseEnglish = tokens }
            }
            // 必ず要る分 (ChatPromptBuilder.build の fixed): system + 発言 (状況の欄と見出しを含む) + 答え 768 + 余り 64 + 枠 6×3。
            // 状況の欄の長さは、ここでは 1,500 トークン (結果が多い時の大きめの見積もり) と置く
            let fixed = tokens + 1500 + 768 + ChatPromptBuilder.margin + 6 * 3
            log("chat system (\(screen.rawValue) screen), memory \(memory.name): \(system.count) chars, \(tokens) tokens (+\(tokens - chatBase)); "
                + "fixed part with a 1500-token state and 768 for the answer: \(fixed) of \(context) (room \(context - fixed))")
            XCTAssertLessThan(fixed, context, "the chat must fit with memory \(memory.name) on the \(screen.rawValue) screen")
        }
        }
        L10n.language = languageBefore

        // 翻訳: system の文と、1 回の依頼 (送る行は上限の 500 トークンほど・語彙のヒント 400 字・直前の 3 行)
        let translationSystem = BuiltInInstructions.translation(language: "ja", target: "en")
        let lines = (1...10).map { "これは \($0) 行目の、長めの話し言葉の文です。今日は、録音の文字起こしと翻訳の確かめをしています。" } // l10n: keep (量りに使う文)
        let glossary = String(repeating: "ロブロックス, Roblox Studio, ききみみ, ", count: 14).prefix(400) // l10n: keep (量りに使う文)
        let contextLines = (1...3).map { (source: "前の行 \($0) の文です。", translation: "Line \($0) before.") } // l10n: keep (量りに使う文)
        var translationBase = 0
        for memory in Self.memories {
            let user = Translator.userPrompt(lines: lines, context: contextLines, glossary: String(glossary), instructions: memory.text)
            let shots = TranslationExamples.examples(for: "en")
            let exampleTokens = shots.reduce(0) { $0 + engine.tokenCount($1.user) + engine.tokenCount($1.assistant) + 16 }
            let promptTokens = engine.tokenCount(translationSystem) + engine.tokenCount(user) + exampleTokens + 32
            if memory.text == nil { translationBase = promptTokens }
            // 上限の 500 トークンの行を送る時の、答えの分の上限 (Translator.checkedTranslateLines の 2 つ目の式)
            let wanted = 32 + 500 * 4 + 10 * 12
            let budget = min(context - promptTokens - 8, wanted)
            log("translation request, memory \(memory.name): prompt \(promptTokens) tokens (+\(promptTokens - translationBase)); "
                + "answer budget \(budget) of the wanted \(wanted) (room left \(context - promptTokens - 8 - wanted))")
            XCTAssertEqual(budget, wanted, "translation must keep its full answer budget with memory \(memory.name)")
        }

        // 監査: system の文と、1 回の依頼 (20 行・語彙のヒント 400 字・話題 1 文・直前の 2 行)
        let auditSystem = BuiltInInstructions.audit(language: "ja")
        let auditLines = (1...20).map { "これは \($0) 行目の、長めの話し言葉の文です。今日は、録音の文字起こしの見直しをしています。" } // l10n: keep (量りに使う文)
        var auditBase = 0
        for memory in Self.memories {
            let user = Auditor.userPrompt(lines: auditLines, context: ["前の行です。", "その次の行です。"], // l10n: keep (量りに使う文)
                                          glossary: String(glossary), topic: "A talk about transcription.", instructions: memory.text)
            let promptTokens = engine.tokenCount(auditSystem) + engine.tokenCount(user) + 32
            if memory.text == nil { auditBase = promptTokens }
            let wanted = 48 + 20 * 32
            let budget = min(context - promptTokens - 8, wanted)
            log("audit request, memory \(memory.name): prompt \(promptTokens) tokens (+\(promptTokens - auditBase)); "
                + "answer budget \(budget) of the wanted \(wanted) (room left \(context - promptTokens - 8 - wanted))")
            XCTAssertEqual(budget, wanted, "audit must keep its full answer budget with memory \(memory.name)")
        }
        log("system prompts: chat (en screen) \(chatBaseEnglish) tokens, translation \(engine.tokenCount(translationSystem)) tokens, "
            + "audit \(engine.tokenCount(auditSystem)) tokens")
    }
}
