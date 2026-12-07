import Foundation
import XCTest
@testable import KikimimiCore

/// チャットが頼んだ事をすぐ行う (agent) の決まりと、モデルの名前をそろえた所を見る
final class ChatAgentTests: XCTestCase {
    override func tearDown() {
        L10n.language = .en
        super.tearDown()
    }

    // MARK: 頼んでいるかの確かめ

    /// 依頼は、今の発言だけから作る (前のやり取り・ページ・答えは入らない)。指示と手本は決まった物
    func testIntentPromptUsesOnlyTheCurrentMessage() {
        let message = "  Turn VAD off  "
        let prompt = ChatIntentCheck.prompt(userText: message)
        XCTAssertEqual(prompt.user, "Message: Turn VAD off")
        XCTAssertEqual(prompt.system, ChatIntentCheck.systemText)
        XCTAssertEqual(prompt.examples, ChatIntentCheck.examples)
        XCTAssertEqual(prompt.maxTokens, 4)
        // 答えは yes か no の 1 語に、文法で縛る
        XCTAssertEqual(prompt.grammar, "root ::= \"yes\" | \"no\"")
        // 別の発言でも、指示と手本は同じ (発言のほかに変わる物が無い)
        let other = ChatIntentCheck.prompt(userText: "What is VAD?")
        XCTAssertEqual(other.system, prompt.system)
        XCTAssertEqual(other.examples, prompt.examples)
        // 決まった文に、ページの区切り・答えの印・前の会話の手がかりが無い
        let fixed = prompt.system + prompt.examples.map { $0.user + $0.assistant }.joined()
        for word in ["web_page", "[[set", "Assistant:", "history"] {
            XCTAssertFalse(fixed.contains(word), word)
        }
        // 手本は 10 個で、日本語と英語、yes と no の両方が在る (動作の手本も在る)
        XCTAssertEqual(prompt.examples.count, 10)
        XCTAssertTrue(prompt.examples.contains { $0.user == "Download the 9B model" && $0.assistant == "yes" })
        XCTAssertTrue(prompt.examples.contains { $0.user == "Which models are downloaded?" && $0.assistant == "no" })
        XCTAssertTrue(prompt.system.contains("download or switch a model"))
        XCTAssertTrue(prompt.examples.contains { $0.assistant == "yes" })
        XCTAssertTrue(prompt.examples.contains { $0.assistant == "no" })
        XCTAssertTrue(prompt.examples.contains { $0.user.unicodeScalars.contains { $0.value >= 0x3040 } })
        XCTAssertTrue(prompt.examples.allSatisfy { ["yes", "no"].contains($0.assistant) })
    }

    func testIntentAnswerParsing() {
        for yes in ["yes", "Yes.", "YES", " yes, the user asks", "yes\n", "Yes!"] {
            XCTAssertTrue(ChatIntentCheck.isRequested(yes), yes)
        }
        for no in ["no", "No.", "", "   ", "maybe", "yesterday", "yess", "I think yes", "<think>yes</think>", "はい", "yes1"] {
            XCTAssertFalse(ChatIntentCheck.isRequested(no), no)
        }
    }

    // MARK: すぐ当てるかの決まり

    /// すべての組み合わせ: ページを読んだ回は札なし。すぐ変えるが切・会話でページを読んだ・頼んでいない・読めない・
    /// 確かめていない時は札。すぐ変えるが入で、ページを読んでいない会話で、頼んでいる時だけ当てる
    func testDecisionForEveryCombination() {
        let intents: [Bool?] = [true, false, nil]
        var applyCount = 0
        for autoApply in [true, false] {
            for thisTurn in [true, false] {
                for conversation in [true, false] {
                    for intent in intents {
                        let got = ChatAutoApply.decide(autoApply: autoApply, pagesReadThisTurn: thisTurn,
                                                       pagesReadInConversation: conversation, intentRequested: intent)
                        let expected: ChatCardDecision
                        if thisTurn {
                            expected = .noCard
                        } else if autoApply && !conversation && intent == true {
                            expected = .apply
                        } else {
                            expected = .pendingCard
                        }
                        XCTAssertEqual(got, expected, "autoApply \(autoApply), this turn \(thisTurn), conversation \(conversation), intent \(String(describing: intent))")
                        if got == .apply { applyCount += 1 }
                    }
                }
            }
        }
        XCTAssertEqual(applyCount, 1)
    }

    /// 確かめの生成は、すぐ変えるが入で、ページを読んでいない会話で、印の在る回だけ
    func testIntentCheckRunsOnlyWhenItCanMatter() {
        for autoApply in [true, false] {
            for thisTurn in [true, false] {
                for conversation in [true, false] {
                    for proposals in [true, false] {
                        let got = ChatAutoApply.needsIntentCheck(autoApply: autoApply, pagesReadThisTurn: thisTurn,
                                                                 pagesReadInConversation: conversation, hasProposals: proposals)
                        XCTAssertEqual(got, autoApply && !thisTurn && !conversation && proposals)
                    }
                }
            }
        }
    }

    // MARK: 一覧

    func testCatalogHas24ItemsAndNeverTheAgentSwitchOrResearch() {
        let items = ChatSettingsCatalog.items()
        XCTAssertEqual(items.count, 24)
        let keys = items.map(\.key)
        XCTAssertFalse(keys.contains(SettingKey.chatAutoApply.rawValue))
        XCTAssertFalse(keys.contains(ChatSettingsCatalog.researchKey))
        XCTAssertTrue(ChatSettingsCatalog.excludedKeys.contains(SettingKey.chatAutoApply.rawValue))
        XCTAssertTrue(ChatSettingsCatalog.excludedKeys.contains(ChatSettingsCatalog.researchKey))
        XCTAssertNil(SettingKey.chatAutoApply.chatPresentation)
        // チャットの LLM: "same" は保存の空の文。名前でも受ける
        let chatLLM = try? XCTUnwrap(items.first { $0.key == SettingKey.chatLLMModelID.rawValue })
        XCTAssertEqual(chatLLM?.normalizedValue("same"), "same")
        XCTAssertEqual(chatLLM?.normalizedValue("SAME"), "same")
        XCTAssertEqual(chatLLM?.normalizedValue("qwen3.5-9b"), "qwen3.5-9b")
        XCTAssertNil(chatLLM?.normalizedValue("file:mine.gguf"))
        XCTAssertNil(chatLLM?.normalizedValue(""))
        XCTAssertEqual(ChatSettingsCatalog.storedValue(chat: "same", for: .chatLLMModelID), "")
        XCTAssertEqual(ChatSettingsCatalog.chatValue(stored: "", for: .chatLLMModelID), "same")
        XCTAssertEqual(ChatSettingsCatalog.chatValue(stored: "qwen3.5-2b", for: .chatLLMModelID), "qwen3.5-2b")
        // ほかの鍵は、そのまま
        XCTAssertEqual(ChatSettingsCatalog.storedValue(chat: "same", for: .initialPrompt), "same")
        XCTAssertEqual(ChatSettingsCatalog.chatValue(stored: "", for: .initialPrompt), "")
    }

    // MARK: 名前

    func testWhisperProductName() throws {
        L10n.language = .en
        let spec = try XCTUnwrap(ModelCatalog.all.first)
        XCTAssertEqual(spec.productName, "Whisper " + spec.displayName)
        L10n.language = .ja
        // 「Whisper」は訳さず、後ろの名前だけが今の言語になる
        XCTAssertEqual(spec.productName, "Whisper " + spec.displayName)
        XCTAssertTrue(spec.productName.hasPrefix("Whisper "))
        // チャットの札の値の名前も同じ
        guard case .choice(let whisper)? = ChatSettingsCatalog.items().first(where: { $0.key == "modelID" })?.kind else {
            return XCTFail()
        }
        XCTAssertEqual(whisper.map(\.displayName), ModelCatalog.all.map(\.productName))
        XCTAssertTrue(whisper.allSatisfy { $0.englishName.hasPrefix("Whisper ") })
    }

    // MARK: 指示の文

    final class CountingEngine: TextGenerating {
        var contextLength: Int { 32768 }
        func tokenCount(_ text: String) -> Int { text.count / 4 + 1 }
        func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String { "" }
    }

    struct NoValues: ChatSettingsAccess {
        func currentValue(for key: String) -> String? { nil }
    }

    /// すぐ変える時は「変えます」の文、切の時は「案を出した」の文。リサーチの 3 つの文は、どちらでも同じ
    func testSystemTextFollowsAutoApplyAndKeepsTheResearchText() {
        let catalog = ChatSettingsCatalog.items()
        for (researchOn, hasPages) in [(false, false), (true, true), (true, false)] {
            let on = ChatPromptBuilder.systemText(catalog: catalog, researchOn: researchOn, hasPages: hasPages,
                                                  autoApply: true)
            let off = ChatPromptBuilder.systemText(catalog: catalog, researchOn: researchOn, hasPages: hasPages,
                                                   autoApply: false)
            XCTAssertNotEqual(on, off)
            XCTAssertTrue(on.contains("The app applies these lines right away"))
            XCTAssertTrue(on.contains("Assistant: I will turn off “Skip silence (VAD)”."))
            XCTAssertFalse(on.contains("say that you proposed the change"))
            XCTAssertTrue(off.contains("say that you proposed the change"))
            XCTAssertFalse(off.contains("The app applies these lines right away"))
            // 問いには印を書かない、の文は、どちらにも在る
            for text in [on, off] {
                XCTAssertTrue(text.contains("If the user only asks a question, answer it and do not write [[set ...]]."))
                XCTAssertTrue(text.contains("A question about a setting (what it does, whether it is on, which value is good) is not a request to change it."))
            }
            // リサーチの文 (Internet: で始まる所から後) は、すぐ変えるの入り切りで変わらない
            let onTail = on.range(of: "Internet: ").map { String(on[$0.lowerBound...]) }
            let offTail = off.range(of: "Internet: ").map { String(off[$0.lowerBound...]) }
            XCTAssertNotNil(onTail)
            XCTAssertEqual(onTail, offTail)
        }
        // 既定 (autoApply を渡さない) は、今までどおり「案を出す」の文
        let plain = ChatPromptBuilder.systemText(catalog: catalog, researchOn: false, hasPages: false)
        XCTAssertTrue(plain.contains("say that you proposed the change"))
        // build にも渡る
        let built = try? ChatPromptBuilder.build(history: [], newUserText: "Turn VAD off", catalog: catalog, access: NoValues(),
                                                 pages: [], researchOn: false, autoApply: true, engine: CountingEngine())
        XCTAssertTrue(built?.system.contains("The app applies these lines right away") == true)
    }
}
