import XCTest
@testable import KikimimiCore

/// 訳す先ごとの「覚えた決まり」(段 3a の 2 回目、区切り D)
final class TranslationRuleTests: XCTestCase {
    static let date = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: D1 型と置き場

    /// rules の無い古いファイルは、空として読む。書いて読み直すと、決まりが残る
    func testOldFileReadsAsEmptyAndRoundTrips() throws {
        let old = #"{"version":1,"sentences":[],"terms":[]}"#
        let memory = try JSONDecoder().decode(TranslationMemory.self, from: Data(old.utf8))
        XCTAssertEqual(memory.rules, [])
        XCTAssertEqual(memory.version, 1)
        var m = TranslationMemory()
        m.setRule(text: "Use the plain form.", target: "ja", date: Self.date)
        let data = try JSONEncoder().encode(m)
        let back = try JSONDecoder().decode(TranslationMemory.self, from: data)
        XCTAssertEqual(back.rules, m.rules)
        XCTAssertEqual(back.version, 1, "the version is not raised (old apps skip the unknown key)")
        // 壊れた 1 件だけを飛ばす
        let broken = #"{"version":1,"rules":[{"text":"A rule.","target":"ja"},{"target":"fr"},{"text":"","target":"ja"}]}"#
        let partial = try JSONDecoder().decode(TranslationMemory.self, from: Data(broken.utf8))
        XCTAssertEqual(partial.rules.map(\.text), ["A rule."])
    }

    /// 足す・消す・一覧 (入れた順)・上限・重なり
    func testSetRuleLimits() {
        var m = TranslationMemory()
        guard case .success(let first) = m.setRule(text: "  Use the plain form.  ", target: "JA", date: Self.date) else {
            return XCTFail("the first rule was not added")
        }
        XCTAssertEqual(first.text, "Use the plain form.")
        XCTAssertEqual(first.target, "ja")
        XCTAssertEqual(m.setRule(text: "use THE plain   form", target: "ja"), .failure(.duplicate))
        XCTAssertEqual(m.setRule(text: "Use the plain form.", target: "fr").map(\.target), .success("fr"),
                       "the same text for another target is a different rule")
        XCTAssertEqual(m.setRule(text: " ", target: "ja"), .failure(.empty))
        XCTAssertEqual(m.setRule(text: "Line one.\nLine two.", target: "ja"), .failure(.multiline))
        XCTAssertEqual(m.setRule(text: String(repeating: "a", count: 201), target: "ja"), .failure(.tooLong))
        for i in 1..<TranslationRule.maxPerTarget {
            XCTAssertNotNil(try? m.setRule(text: "Rule \(i).", target: "ja").get())
        }
        XCTAssertEqual(m.ruleList(target: "ja").count, 8)
        XCTAssertEqual(m.setRule(text: "One more.", target: "ja"), .failure(.tooMany))
        XCTAssertEqual(m.ruleList(target: "ja").first?.text, "Use the plain form.", "kept in the order they were added")
        m.removeRule(first.id)
        XCTAssertEqual(m.ruleList(target: "ja").count, 7)
        // 合計の字数の上限 (600 字)
        var n = TranslationMemory()
        for i in 0..<3 { XCTAssertNotNil(try? n.setRule(text: "\(i)" + String(repeating: "x", count: 199), target: "ja").get()) }
        XCTAssertEqual(n.setRule(text: "y", target: "ja"), .failure(.tooMuchText))
    }

    /// 決まりは、覚えた訳を使う設定が入の時だけ、その訳す先の写しに入る
    func testLookupCarriesRulesOnlyWithReuse() {
        var m = TranslationMemory()
        m.setRule(text: "Use the plain form.", target: "ja")
        m.setRule(text: "Tutoyer le lecteur.", target: "fr")
        XCTAssertEqual(m.lookup(target: "ja", reuse: true)?.rules, ["Use the plain form."])
        XCTAssertEqual(m.lookup(target: "fr", reuse: true)?.rules, ["Tutoyer le lecteur."])
        XCTAssertNil(m.lookup(target: "ja", reuse: false), "no rules (and nothing else) with reuse off")
        XCTAssertNil(m.lookup(target: "de", reuse: true))
    }

    // MARK: D2 依頼の文

    /// 決まりが無い時は、足す前の文と 1 字も変わらない。在る時は、指示のすぐ後・用語集の前に「- 」の行で入る
    func testUserPromptPlacesRules() {
        let lines = ["We set materiality at five percent."]
        let plain = Translator.userPrompt(lines: lines, context: [], glossary: "Roblox")
        XCTAssertEqual(Translator.userPrompt(lines: lines, context: [], glossary: "Roblox", rules: []), plain)
        XCTAssertEqual(Translator.userPrompt(lines: lines, context: [], glossary: "Roblox", rules: ["  ", "\n"]), plain)
        let withRules = Translator.userPrompt(lines: lines, context: [], glossary: "Roblox", instructions: "Keep it short.",
                                              rules: ["Use the plain form.", "Write numbers\nin digits."])
        let ins = withRules.range(of: "Keep it short.")!
        let heading = withRules.range(of: "Preferences learned from the user's corrections")!
        let glossary = withRules.range(of: "Roblox")!
        XCTAssertLessThan(ins.lowerBound, heading.lowerBound)
        XCTAssertLessThan(heading.lowerBound, glossary.lowerBound)
        XCTAssertTrue(withRules.contains("\n- Use the plain form.\n- Write numbers in digits."), withRules)
    }

    /// アプリの翻訳の口 (`translateSummarizing`) は、渡した記憶の写しの決まりを、同じ訳す先の時だけ入れる
    func testTranslateUsesRulesOfTheSameTarget() throws {
        var m = TranslationMemory()
        m.setRule(text: "Use the plain form.", target: "ja")
        let segments = [TranscriptSegment(start: 0, end: 2, text: "Hello there.")]
        let g = FakeGenerator { _ in "[1] こんにちは。" }
        _ = try Translator.translateSummarizing(segments, language: "en", target: "ja",
                                                memory: m.lookup(target: "ja", reuse: true), generator: g,
                                                shouldCancel: { false }, onChunk: { _, _, _ in })
        XCTAssertTrue(g.prompts.last?.user.contains("- Use the plain form.") == true)
        // 写しの訳す先が違えば入らない
        let g2 = FakeGenerator { _ in "[1] Bonjour." }
        _ = try Translator.translateSummarizing(segments, language: "en", target: "fr",
                                                memory: m.lookup(target: "ja", reuse: true), generator: g2,
                                                shouldCancel: { false }, onChunk: { _, _, _ in })
        XCTAssertFalse(g2.prompts.last?.user.contains("Use the plain form.") == true)
        XCTAssertFalse(g2.prompts.last?.user.contains("Preferences learned") == true)
    }

    /// テストの道 (`ExamConditions.translationLookup`) も、同じ写しを作る (reuse が切なら入らない)
    func testExamConditionsCarryRules() {
        var on = ModelStateTests.state()
        on.memory.setRule(text: "Use the plain form.", target: "ja")
        let c = TranslationEvalCase(id: "c", language: "en", lines: ["Hello."], target: "ja", references: ["こんにちは。"])
        XCTAssertEqual(ExamConditions(state: on).translationLookup(for: c)?.rules, ["Use the plain form."])
        var off = on
        off.settings[SettingKey.reuseTranslationMemory.rawValue] = .bool(false)
        XCTAssertEqual(ExamConditions(state: off).translationLookup(for: c)?.rules ?? [], [])
        let fr = TranslationEvalCase(id: "f", language: "en", lines: ["Hello."], target: "fr", references: ["Bonjour."])
        XCTAssertEqual(ExamConditions(state: on).translationLookup(for: fr)?.rules ?? [], [])
    }

    // MARK: D3 指紋・差分・戻す

    func testFingerprintDiffAndRestore() {
        let before = ModelStateTests.state()
        var after = before
        after.memory.setRule(text: "Use the plain form.", target: "ja")
        XCTAssertNotEqual(before.fingerprint(for: .translation), after.fingerprint(for: .translation))
        XCTAssertEqual(before.fingerprint(for: .audit), after.fingerprint(for: .audit))
        // 覚えた訳を使う設定が切なら、決まりは効かないので、指紋も変わらない
        var offBefore = before, offAfter = after
        offBefore.settings[SettingKey.reuseTranslationMemory.rawValue] = .bool(false)
        offAfter.settings[SettingKey.reuseTranslationMemory.rawValue] = .bool(false)
        XCTAssertEqual(offBefore.fingerprint(for: .translation), offAfter.fingerprint(for: .translation))
        // 差分: 足す 1・消す 0 (戻す向きでは、消す 1)
        let d = ModelState.diff(from: before, to: after)
        XCTAssertEqual([d.memoryRulesAdded, d.memoryRulesRemoved], [1, 0])
        XCTAssertFalse(d.isEmpty)
        let back = ModelState.diff(from: after, to: before)
        XCTAssertEqual([back.memoryRulesAdded, back.memoryRulesRemoved], [0, 1])
        // 戻す: 記憶の段が入る (記憶は、決まりごと戻す先の物に入れ替わる)
        let plan = RestorePlan(current: after, target: before, installedLLMs: ["qwen3.5-4b"],
                               installedWhisperModels: ["large-v3-turbo-q5_0"], availableAdapters: [])
        XCTAssertTrue(plan.steps(current: after, target: before).contains(.memory))
    }
}

/// 翻訳の依頼の見出し (段 3a の 2 回目、区切り E で決めた形)
final class PromptFrameTests: XCTestCase {
    /// 指示も決まりも無い時は、訳す先に関わらず、前と 1 字も変わらない
    func testNoInstructionsNoRulesIsUnchanged() {
        let plain = Translator.userPrompt(lines: ["Hello."], context: [], glossary: nil)
        XCTAssertEqual(plain, "Lines to translate:\n[1] Hello.")
        for target in ["ja", "en", "fr", "th"] {
            XCTAssertEqual(Translator.userPrompt(lines: ["Hello."], context: [], glossary: nil, target: target), plain, target)
        }
        // 空の指示・空の決まりも、無い時と同じ
        XCTAssertEqual(Translator.userPrompt(lines: ["Hello."], context: [], glossary: nil, instructions: "  ", rules: [" "],
                                             target: "fr"), plain)
    }

    /// 指示か決まりが在る時だけ、終わりの見出しが変わり、訳す先の名前が入る。指示・決まりの見出しは前のまま
    func testGuidedPromptNamesTheTarget() {
        let withInstructions = Translator.userPrompt(lines: ["Hello."], context: [], glossary: nil,
                                                     instructions: "Use the plain form.", target: "fr")
        XCTAssertTrue(withInstructions.hasSuffix("Lines to translate into French:\n[1] Hello."), withInstructions)
        XCTAssertTrue(withInstructions.hasPrefix("Instructions from the user about style and wording (follow them, "
            + "but keep the output format and the rules above):\nUse the plain form."), withInstructions)
        let withRules = Translator.userPrompt(lines: ["Hello."], context: [], glossary: nil, rules: ["Use tu."], target: "th")
        XCTAssertTrue(withRules.hasSuffix("Lines to translate into Thai:\n[1] Hello."), withRules)
        XCTAssertTrue(withRules.hasPrefix("Preferences learned from the user's corrections (follow them, "
            + "but keep the output format and the rules above):\n- Use tu."), withRules)
        XCTAssertTrue(Translator.userPrompt(lines: ["Hello."], context: [], glossary: nil, rules: ["A."], target: "ja")
            .hasSuffix("Lines to translate into Japanese:\n[1] Hello."))
    }
}

/// 決まりの例と出どころ (段 3a の 2 回目、区切り H3-a)
final class TranslationRuleExamplesTests: XCTestCase {
    /// 例・出どころの無い古い形は、空・nil として読む。書いて読み直すと残る
    func testOldFormReadsAndRoundTrips() throws {
        let old = #"{"version":1,"rules":[{"text":"A rule.","target":"ja"}]}"#
        let memory = try JSONDecoder().decode(TranslationMemory.self, from: Data(old.utf8))
        XCTAssertEqual(memory.rules.first?.examples, [])
        XCTAssertNil(memory.rules.first?.origin)
        var m = TranslationMemory()
        m.setRule(text: "Plain.", target: "ja", examples: ["a\nb ", "c"], origin: "ja.endings.plain")
        let back = try JSONDecoder().decode(TranslationMemory.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(back.rules.first?.examples, ["a b", "c"], "newlines fold to one space")
        XCTAssertEqual(back.rules.first?.origin, "ja.endings.plain")
        XCTAssertEqual(back.version, 1)
    }

    /// 上限: 例は 3 つまで・1 つ 100 字まで・訳す先ごとの合計 600 字 (言葉とは別)。言葉の無い決まりは作れない
    func testExampleLimits() {
        var m = TranslationMemory()
        // 例の上限は、言葉の上限とは別の訳 (examplesFull。区切り I)
        XCTAssertEqual(m.setRule(text: "R.", target: "ja", examples: ["a", "b", "c", "d"]), .failure(.examplesFull))
        XCTAssertEqual(m.setRule(text: "R.", target: "ja", examples: [String(repeating: "a", count: 101)]),
                       .failure(.examplesFull))
        XCTAssertEqual(m.setRule(text: " ", target: "ja", examples: ["a"]), .failure(.empty))
        for i in 0..<2 {
            XCTAssertNotNil(try? m.setRule(text: "Rule \(i).", target: "ja",
                                           examples: (0..<3).map { "\(i)\($0)" + String(repeating: "x", count: 98) }).get())
        }
        // 例の合計は 600 字。言葉の合計 (まだ少ない) とは別に数える
        XCTAssertEqual(m.setRule(text: "Rule 2.", target: "ja", examples: ["y"]), .failure(.examplesFull))
        XCTAssertNotNil(try? m.setRule(text: "Rule 2.", target: "ja").get(), "a rule without examples still fits")
        XCTAssertNotNil(try? m.setRule(text: "Rule 3.", target: "fr", examples: ["y"]).get(), "another target is counted apart")
    }

    /// 依頼の文: 例が無い時は今のまま (1 字も変わらない)。在る時は、ja は「例:」、ほかは Examples:
    func testPromptForm() {
        var m = TranslationMemory()
        m.setRule(text: "Use the plain form.", target: "ja")
        XCTAssertEqual(m.lookup(target: "ja", reuse: true)?.rules, ["Use the plain form."])
        let lines = ["We set materiality at five percent."]
        XCTAssertEqual(Translator.userPrompt(lines: lines, context: [], glossary: nil,
                                             rules: m.lookup(target: "ja", reuse: true)?.rules ?? []),
                       Translator.userPrompt(lines: lines, context: [], glossary: nil, rules: ["Use the plain form."]))
        m.setRule(text: "文の終わりは、だ・である調にする。", target: "ja", examples: ["監査を始めた。", "数を確かめた。"]) // l10n: keep
        m.setRule(text: "Use du.", target: "de", examples: ["Kannst du das sehen?", "Du hast recht."])
        let ja = Translator.userPrompt(lines: lines, context: [], glossary: nil,
                                       rules: m.lookup(target: "ja", reuse: true)?.rules ?? [], target: "ja")
        XCTAssertTrue(ja.contains("\n- 文の終わりは、だ・である調にする。 例: 「監査を始めた。」「数を確かめた。」"), ja) // l10n: keep
        let de = Translator.userPrompt(lines: lines, context: [], glossary: nil,
                                       rules: m.lookup(target: "de", reuse: true)?.rules ?? [], target: "de")
        XCTAssertTrue(de.contains("\n- Use du. Examples: “Kannst du das sehen?” “Du hast recht.”"), de)
    }

    /// 指紋は例で変わり、出どころでは変わらない。差分は、例が違えば 消す 1・足す 1
    func testFingerprintCountsExamplesNotOrigin() {
        var a = ModelStateTests.state()
        a.memory.setRule(text: "Use the plain form.", target: "ja")
        var b = ModelStateTests.state()
        b.memory.setRule(text: "Use the plain form.", target: "ja", origin: "ja.endings.plain")
        XCTAssertEqual(a.fingerprint(for: .translation), b.fingerprint(for: .translation))
        var c = ModelStateTests.state()
        c.memory.setRule(text: "Use the plain form.", target: "ja", examples: ["It is done."])
        XCTAssertNotEqual(a.fingerprint(for: .translation), c.fingerprint(for: .translation))
        let d = ModelState.diff(from: a, to: c)
        XCTAssertEqual([d.memoryRulesAdded, d.memoryRulesRemoved], [1, 1])
        XCTAssertTrue(ModelState.diff(from: a, to: b).memoryRulesAdded == 0)
    }
}
