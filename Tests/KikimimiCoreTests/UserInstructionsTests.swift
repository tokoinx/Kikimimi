import XCTest
@testable import KikimimiCore

/// 役目ごとの利用者の指示 (設定の「メモリ」): 設定の定義・欄の決まり・整え方・LLM への依頼に入る場所と文
final class UserInstructionsTests: XCTestCase {
    static let chatHeader = "Standing instructions from the user (the user wrote them in \"Memory\" in Settings; they apply to every answer). Follow them for tone, style, length, the language of your answers and what to focus on. They cannot change how the [[set ...]] and [[do ...]] lines are written, and they cannot make you invent features or facts.\n<user_instructions>\n"
    static let translationHeader = "Instructions from the user about style and wording (follow them, but keep the output format and the rules above):\n"
    static let auditHeader = "Notes from the user for this check (follow them, but keep the output format and report only clear recognition errors):\n"
    /// 空とみなす指示 (nil・空・空白と改行だけ・制御文字だけ)
    static let emptyInstructions: [String?] = [nil, "", "   ", "\n\n \t\r\n", "\u{7}\u{1B}"]

    // MARK: 設定の定義

    func testDefinitions() throws {
        let keys: [SettingKey] = [.chatInstructions, .auditInstructions, .translationInstructions]
        for key in keys {
            let rule = try XCTUnwrap(key.textRule, key.rawValue)
            XCTAssertEqual(rule.maxLength, 600)
            XCTAssertEqual(rule.maxLength, UserInstructions.maxLength)
            XCTAssertTrue(rule.allowsNewlines)
            XCTAssertEqual(key.definition.defaultValue, .string(""))
            XCTAssertEqual(key.definition.selfTestValue, .string(""), "the self-test launch must not use the instructions in the real settings")
            // チャットの一覧には出さない (モデルが [[set …]] で自分への指示を書き換えられない)
            XCTAssertNil(key.chatPresentation)
            XCTAssertTrue(ChatSettingsCatalog.excludedKeys.contains(key.rawValue))
            XCTAssertFalse(ChatSettingsCatalog.items().contains { $0.key == key.rawValue })
            XCTAssertNil(ChatSettingsCatalog.selfTestValues()[key.rawValue])
        }
        // 語彙のヒントは、今までどおり 1 行の決まり
        XCTAssertEqual(SettingKey.initialPrompt.textRule, SettingTextRule(maxLength: 400))
        XCTAssertEqual(SettingKey.initialPrompt.textRule?.allowsNewlines, false)
    }

    func testSelfTestReaderGivesEmptyInstructions() throws {
        let name = "local.kikimimi.tests.instructions.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("Answer only in French.", forKey: SettingKey.chatInstructions.rawValue)
        XCTAssertEqual(SettingsReader(defaults: defaults, mode: .selfTest).string(.chatInstructions), "")
        XCTAssertEqual(SettingsReader(defaults: defaults, mode: .app).string(.chatInstructions), "Answer only in French.")
        XCTAssertEqual(SettingsReader(defaults: defaults, mode: .app).string(.auditInstructions), "")
    }

    // MARK: 欄の決まり (改行つき)

    func testFieldRuleWithNewlines() {
        let rule = SettingTextRule(maxLength: 8, allowsNewlines: true)
        // LF は残す。CRLF・CR は LF に直す
        XCTAssertEqual(rule.fieldValue(new: "a\nb", old: "a"), "a\nb")
        XCTAssertEqual(rule.fieldValue(new: "a\r\nb", old: "a"), "a\nb")
        XCTAssertEqual(rule.fieldValue(new: "a\rb", old: "a"), "a\nb")
        // タブなど、ほかの制御文字は空白
        XCTAssertEqual(rule.fieldValue(new: "a\tb\u{7}", old: ""), "a b ")
        XCTAssertEqual(rule.fieldValue(new: "a\u{202E}b", old: ""), "a b")
        // 上限を超えて長くなる入力は受けない。改行も 1 字と数える
        XCTAssertEqual(rule.fieldValue(new: "abcd\nefgh", old: "abcd\nefg"), "abcd\nefg")
        XCTAssertEqual(rule.fieldValue(new: "abc\nefgh", old: "abc\nefg"), "abc\nefgh")
        // 返した文を入れ直した後の 2 回目は、そのまま返る
        XCTAssertEqual(rule.fieldValue(new: "a\nb", old: "a\r\nb"), "a\nb")
        // チャットの確かめ: 改行は通す。タブは通さない
        XCTAssertTrue(rule.accepts("a\nb"))
        XCTAssertFalse(rule.accepts("a\tb"))
        XCTAssertFalse(rule.accepts("123456789"))
    }

    func testOneLineRuleIsUnchanged() {
        // 改行を許さない決まり (語彙のヒント) は、前と同じ動き
        let rule = SettingTextRule(maxLength: 5)
        XCTAssertFalse(rule.allowsNewlines)
        XCTAssertEqual(rule.fieldValue(new: "a\nb", old: "a"), "a b")
        // CRLF は、前と同じく 2 つの制御文字 = 空白 2 つ
        XCTAssertEqual(rule.fieldValue(new: "a\r\nb", old: "a"), "a  b")
        XCTAssertEqual(rule.fieldValue(new: "a\rb", old: "a"), "a b")
        XCTAssertEqual(rule.fieldValue(new: "abc\nde", old: "abc"), "abc")
        XCTAssertFalse(rule.accepts("a\nb"))
        XCTAssertEqual(rule, SettingTextRule(maxLength: 5, allowsNewlines: false))
    }

    // MARK: 整え方

    func testCleaned() {
        for empty in Self.emptyInstructions {
            XCTAssertNil(UserInstructions.cleaned(empty), String(describing: empty))
        }
        XCTAssertEqual(UserInstructions.cleaned("  Be brief.  \n"), "Be brief.")
        XCTAssertEqual(UserInstructions.cleaned("a\r\nb\rc"), "a\nb\nc")
        XCTAssertEqual(UserInstructions.cleaned("a\tb\u{7}c"), "a b c")
        XCTAssertEqual(UserInstructions.cleaned("a\n\n\n\n\nb\n\nc"), "a\n\nb\n\nc")
        XCTAssertEqual(UserInstructions.cleaned("a\r\n\r\n\r\nb"), "a\n\nb")
        // 600 字を超えたら頭の 600 字
        let long = String(repeating: "あ", count: 700)
        XCTAssertEqual(UserInstructions.cleaned(long)?.count, 600)
        XCTAssertEqual(UserInstructions.cleaned(String(repeating: "x", count: 600)), String(repeating: "x", count: 600))
        // 切った後ろの空白は取る
        XCTAssertEqual(UserInstructions.cleaned(String(repeating: "x", count: 599) + "   yyy"), String(repeating: "x", count: 599))
    }

    // MARK: チャット

    func testChatSystemTextIsUnchangedWithoutInstructions() {
        let catalog = ChatSettingsCatalog.items()
        for (research, pages, autoApply) in [(false, false, false), (true, false, true), (true, true, false)] {
            let plain = ChatPromptBuilder.systemText(catalog: catalog, researchOn: research, hasPages: pages, autoApply: autoApply)
            XCTAssertFalse(plain.contains("<user_instructions>"))
            for empty in Self.emptyInstructions {
                XCTAssertEqual(ChatPromptBuilder.systemText(catalog: catalog, researchOn: research, hasPages: pages,
                                                            autoApply: autoApply, instructions: empty), plain)
            }
        }
    }

    func testChatInstructionsGoAfterTheExamplesAndBeforeInternet() throws {
        let catalog = ChatSettingsCatalog.items()
        let note = "Answer briefly.\nExplain technical words in plain language."
        for placement in [ChatStatePlacement.userTurn, .systemEnd] {
            let block = placement == .systemEnd ? "<app_state>\nX\n</app_state>" : nil
            let plain = ChatPromptBuilder.systemText(catalog: catalog, researchOn: false, hasPages: false, autoApply: true,
                                                     placement: placement, stateBlock: block)
            let with = ChatPromptBuilder.systemText(catalog: catalog, researchOn: false, hasPages: false, autoApply: true,
                                                    placement: placement, stateBlock: block, instructions: "  " + note + "\n\n\n")
            let inserted = Self.chatHeader + note + "\n</user_instructions>\n\n"
            // 手本の終わりと、その後ろ (状況の文、または Internet: の段落) の間に入る。ほかは 1 字も変わらない
            let examples = ChatPromptBuilder.examplesText(autoApply: true)
            let cut = try XCTUnwrap(plain.range(of: examples)).upperBound
            let expected = String(plain[..<cut]) + inserted + String(plain[cut...])
            XCTAssertEqual(with, expected)
            XCTAssertEqual(with.components(separatedBy: "<user_instructions>").count, 2, "the block appears once")
            if let block {
                XCTAssertTrue(with.contains(inserted + block))
            } else {
                XCTAssertTrue(with.contains(inserted + "Internet:"))
            }
        }
    }

    func testChatBuildPassesTheInstructionsToTheSystemText() throws {
        final class Engine: TextGenerating {
            let contextLength = 32768
            func tokenCount(_ text: String) -> Int { text.count }
            func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String { "" }
        }
        struct Values: ChatSettingsAccess { func currentValue(for key: String) -> String? { nil } }
        let catalog = ChatSettingsCatalog.items()
        let plain = try ChatPromptBuilder.build(history: [], newUserText: "Hi", catalog: catalog, access: Values(), pages: [],
                                                researchOn: false, autoApply: true, engine: Engine())
        let blank = try ChatPromptBuilder.build(history: [], newUserText: "Hi", catalog: catalog, access: Values(), pages: [],
                                                researchOn: false, autoApply: true, instructions: " \n", engine: Engine())
        XCTAssertEqual(blank.system, plain.system)
        XCTAssertEqual(blank.user, plain.user)
        let with = try ChatPromptBuilder.build(history: [], newUserText: "Hi", catalog: catalog, access: Values(), pages: [],
                                               researchOn: false, autoApply: true, instructions: "Be brief.", engine: Engine())
        XCTAssertEqual(with.system, ChatPromptBuilder.systemText(catalog: catalog, researchOn: false, hasPages: false,
                                                                 autoApply: true, instructions: "Be brief."))
        XCTAssertEqual(with.user, plain.user, "the instructions go only into the system text")
        // 設定の画面が見せるアプリの指示は、本番と同じ関数の文
        XCTAssertEqual(BuiltInInstructions.chat(catalog: catalog, researchOn: false, autoApply: true), plain.system)
        XCTAssertEqual(BuiltInInstructions.chat(catalog: catalog, researchOn: false, autoApply: true, instructions: "Be brief."),
                       with.system)
    }

    // MARK: 翻訳

    func testTranslationUserPrompt() {
        let context = [(source: "Hi.", translation: "やあ。")]
        let terms = [TermPair(source: "Roblox", translation: "ロブロックス", target: "ja")]
        let plain = Translator.userPrompt(lines: ["Roblox is fun."], context: context, glossary: "Kikimimi", terms: terms)
        for empty in Self.emptyInstructions {
            XCTAssertEqual(Translator.userPrompt(lines: ["Roblox is fun."], context: context, glossary: "Kikimimi", terms: terms,
                                                 instructions: empty), plain)
        }
        let with = Translator.userPrompt(lines: ["Roblox is fun."], context: context, glossary: "Kikimimi", terms: terms,
                                         instructions: " Use a polite style. ")
        // 指示が在る時は、終わりの見出しに訳す先の名前が入る (段 3a の 2 回目、区切り E で決めた形)
        XCTAssertEqual(with, Self.translationHeader + "Use a polite style.\n\n"
            + plain.replacingOccurrences(of: "Lines to translate:", with: "Lines to translate into Japanese:"))
        XCTAssertTrue(plain.hasPrefix("Glossary (keep exactly as written): Kikimimi"))
        XCTAssertEqual(with.components(separatedBy: Self.translationHeader).count, 2)
    }

    /// 1 回の翻訳の依頼の全部 (まとめて訳す・1 行ずつ訳し直す) に、指示が 1 回ずつ入る。system の文は変わらない
    func testTranslationRunSendsTheInstructionsInEveryRequest() throws {
        let segments = (0..<3).map { TranscriptSegment(start: Double($0) * 2, end: Double($0) * 2 + 2, text: "Sentence \($0).") }
        func run(_ instructions: String?) throws -> FakeGenerator {
            let fake = FakeGenerator { prompt in
                let lines = prompt.user.split(separator: "\n").filter { $0.hasPrefix("[") }
                // まとめた依頼では 2 行目を抜く (1 行ずつ訳し直させる)
                if lines.count > 1 { return "[1] 文 0\n[3] 文 2\n" }
                return "[1] 文 1\n"
            }
            _ = try Translator.translate(segments, language: "en", options: TranslationOptions(instructions: instructions),
                                         generator: fake, shouldCancel: { false }) { _, _, _ in }
            return fake
        }
        let plain = try run(nil)
        let with = try run("Use a polite style.")
        XCTAssertEqual(plain.prompts.count, 2)
        XCTAssertEqual(with.prompts.count, 2)
        for (p, w) in zip(plain.prompts, with.prompts) {
            XCTAssertEqual(w.system, p.system)
            XCTAssertEqual(w.user, Self.translationHeader + "Use a polite style.\n\n"
                + p.user.replacingOccurrences(of: "Lines to translate:", with: "Lines to translate into Japanese:"))
        }
        XCTAssertEqual(try run("  \n").prompts.map(\.user), plain.prompts.map(\.user))
    }

    /// 文に分けた訳し直しの依頼にも、指示が入る
    func testSplitRetrySendsTheInstructions() throws {
        let fake = FakeGenerator { prompt in
            let lines = prompt.user.split(separator: "\n").filter { $0.hasPrefix("[") }
            return lines.indices.map { "[\($0 + 1)] 訳その\($0 + 1)。" }.joined(separator: "\n") + "\n"
        }
        let source = "This is the first sentence of the talk. This is the second sentence of the talk."
        _ = try Translator.splitRetry(source: source, sourceLanguage: "en", promptLanguage: "en", target: "ja",
                                      system: Translator.systemPrompt(language: "en"), context: [],
                                      options: TranslationOptions(instructions: "Use a polite style."),
                                      generator: fake, shouldCancel: { false })
        XCTAssertFalse(fake.prompts.isEmpty)
        for prompt in fake.prompts {
            XCTAssertTrue(prompt.user.hasPrefix(Self.translationHeader + "Use a polite style.\n\n"), prompt.user)
        }
    }

    // MARK: 監査

    func testAuditUserPrompt() {
        let plain = Auditor.userPrompt(lines: ["a", "b"], context: ["c"], glossary: "G", topic: "T")
        // 前の作りの文 (指示を足す前と同じ)
        XCTAssertEqual(plain, "Topic of this recording: T\n\nCorrect spellings of names and terms in this recording: G\n\n"
                       + "Earlier lines (context only, do not judge):\n- c\n\nLines to check:\n[1] a\n[2] b")
        for empty in Self.emptyInstructions {
            XCTAssertEqual(Auditor.userPrompt(lines: ["a", "b"], context: ["c"], glossary: "G", topic: "T", instructions: empty), plain)
        }
        let with = Auditor.userPrompt(lines: ["a", "b"], context: ["c"], glossary: "G", topic: "T",
                                      instructions: "These are lectures.\nLeave dialect as it is.")
        XCTAssertEqual(with, Self.auditHeader + "These are lectures.\nLeave dialect as it is.\n\n" + plain)
    }

    /// 見直しの依頼には指示が 1 回ずつ入り、話題・評価役の依頼と system の文には入らない
    func testAuditReviewSendsTheInstructionsOnlyToTheCheck() throws {
        let segments = [
            TranscriptSegment(start: 0, end: 2, text: "Welcome to the lecture about programming."),
            TranscriptSegment(start: 2, end: 4, text: "Today we look at the whirled of loops."),
            TranscriptSegment(start: 4, end: 6, text: "Loops repeat a block of code."),
            TranscriptSegment(start: 6, end: 8, text: "Let us write one now."),
        ]
        func run(_ instructions: String?) throws -> FakeGenerator {
            let fake = FakeGenerator { prompt in
                if prompt.user.contains("Lines to check") { return "[2] FIX whirled => world\nEND\n" }
                if prompt.system == Auditor.topicSystemPrompt { return "A lecture about loops in programming.\n" }
                return "2"
            }
            _ = try Auditor.review(segments, language: "en", options: AuditOptions(contextCheck: true, instructions: instructions),
                                   generator: fake, shouldCancel: { false }, onProgress: { _, _ in })
            return fake
        }
        let note = "These are lectures on programming."
        let plain = try run(nil)
        let with = try run(note)
        XCTAssertEqual(with.prompts.count, plain.prompts.count)
        var checks = 0
        for (p, w) in zip(plain.prompts, with.prompts) {
            XCTAssertEqual(w.system, p.system)
            if p.user.contains("Lines to check") {
                checks += 1
                XCTAssertEqual(w.user, Self.auditHeader + note + "\n\n" + p.user)
            } else {
                XCTAssertEqual(w.user, p.user, "topic, judge and fill-in requests do not carry the instructions")
            }
        }
        XCTAssertGreaterThan(checks, 0)
        XCTAssertEqual(try run(" ").prompts.map(\.user), plain.prompts.map(\.user))
    }

    // MARK: 文脈の長さ

    /// 600 字の指示と 400 字の語彙のヒントが付いても、行を目いっぱいまとめた依頼が文脈の長さ (8192) に収まる。
    /// トークン数 = 字数の偽物 (日本語の 1 字 = 1 トークンに近い、重い側の見積もり) で確かめる
    func testLongInstructionsStillFitTheContext() throws {
        final class CharEngine: TextGenerating {
            let contextLength = 8192
            var prompts: [LLMPrompt] = []
            var largest = 0
            func tokenCount(_ text: String) -> Int { text.count }
            func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String {
                prompts.append(prompt)
                let examples = prompt.examples.reduce(0) { $0 + $1.user.count + $1.assistant.count }
                let total = prompt.system.count + prompt.user.count + examples + prompt.maxTokens
                largest = max(largest, total)
                let lines = prompt.user.split(separator: "\n").filter { $0.hasPrefix("[") }
                if prompt.user.contains("Lines to check") { return "END\n" }
                return lines.indices.map { "[\($0 + 1)] 訳。" }.joined(separator: "\n") + "\n"
            }
        }
        let instructions = String(repeating: "指", count: 600)
        let glossary = String(repeating: "語", count: 400)
        // 1 行 40 字ほどの区間を 60 個 (監査の 1 まとまり 20 行・900 トークンの上限に届く長さ)
        let segments = (0..<60).map { i in
            TranscriptSegment(start: Double(i) * 3, end: Double(i) * 3 + 2,
                              text: "Line \(i) talks about the loop and the block of code here.")
        }
        let auditEngine = CharEngine()
        _ = try Auditor.review(segments, language: "en",
                               options: AuditOptions(glossary: glossary, contextCheck: false, instructions: instructions),
                               generator: auditEngine, shouldCancel: { false }, onProgress: { _, _ in })
        XCTAssertFalse(auditEngine.prompts.isEmpty)
        XCTAssertTrue(auditEngine.prompts.allSatisfy { $0.user.contains(instructions) })
        XCTAssertLessThanOrEqual(auditEngine.largest, 8192)
        XCTAssertTrue(auditEngine.prompts.allSatisfy { $0.maxTokens > 16 })

        let translateEngine = CharEngine()
        let failed = try Translator.translate(segments, language: "en",
                                              options: TranslationOptions(glossary: glossary, instructions: instructions),
                                              generator: translateEngine, shouldCancel: { false }) { _, _, _ in }
        XCTAssertEqual(failed, 0)
        XCTAssertTrue(translateEngine.prompts.allSatisfy { $0.user.contains(instructions) })
        XCTAssertLessThanOrEqual(translateEngine.largest, 8192)
    }

    // MARK: 追加学習のデータ

    /// 追加学習のデータは、指示を渡さない (前と同じ文)
    func testFineTuneDataDoesNotCarryInstructions() {
        let clean = ["The lecture starts now.", "We write a loop.", "The loop ends here."]
            .map { FineTuneData.CleanLine(text: $0, language: "en") }
        let records = FineTuneData.records(ledger: CorrectionLedger(), cleanLines: clean)
        XCTAssertFalse(records.isEmpty)
        for record in records {
            let user = record.messages[1].content
            XCTAssertFalse(user.contains("Notes from the user"), user)
            XCTAssertFalse(user.contains("Instructions from the user"), user)
        }
    }

    // MARK: アプリの指示を見せる口

    func testBuiltInInstructionsAreTheRealPrompts() {
        XCTAssertEqual(BuiltInInstructions.audit(language: "en"), Auditor.systemPrompt(language: "en"))
        XCTAssertEqual(BuiltInInstructions.audit(language: "ja+en"), Auditor.systemPrompt(language: "ja+en", mixed: ["ja", "en"]))
        XCTAssertEqual(BuiltInInstructions.translation(language: "en", target: "ja"), Translator.systemPrompt(language: "en", target: "ja"))
        XCTAssertEqual(BuiltInInstructions.translation(language: "ja", target: "fr"), Translator.systemPrompt(language: "ja", target: "fr"))
    }
}
