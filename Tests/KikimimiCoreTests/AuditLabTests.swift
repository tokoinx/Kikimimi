import XCTest
@testable import KikimimiCore

/// 監査の、話の流れを見る段 (話題・音の関門・穴埋め) と、試しの口の検査
final class AuditLabTests: XCTestCase {
    // MARK: 音の近さ

    /// 落ちた時に、2 つの読みも書く (決めの直しに使う)
    private func readings(_ a: String, _ b: String, _ language: String) -> String {
        "\(a) / \(b): \(Phonetics.reading(a, language: language) ?? "nil") / \(Phonetics.reading(b, language: language) ?? "nil")"
    }

    func testJapaneseHomophonesAreSimilar() {
        let pairs = [("橋", "箸"), ("機会", "機械"), ("公園", "講演"), ("移動", "異動"), ("支持", "指示"),
                     ("起床", "気象"), ("感心", "関心"), ("保障", "保証"), ("日", "火"), ("電気", "天気"), ("四角", "近く"),
                     ("感心を持っています", "関心を持っています"), ("機関は", "期間は")]
        for (a, b) in pairs {
            XCTAssertEqual(Phonetics.isSimilar(a, b, language: "ja"), true, readings(a, b, "ja"))
        }
    }

    func testJapaneseDifferentSoundsAreNotSimilar() {
        // 「回しかけます」→「回し混ぜます」は、本物の音声認識の出力で、正しい行を自動で壊した直し
        let pairs = [("橋", "鍋"), ("強い日", "火日"), ("移動になります", "移ります"),
                     ("感心を持っています", "興味を持っています"), ("橋で", "鍋で"), ("強い日で", "中火で"),
                     ("回しかけます", "回し混ぜます"), ("かけ", "混ぜ"), ("検査", "見解"), ("あさっては", "明日は"),
                     ("家電", "年金")]
        for (a, b) in pairs {
            XCTAssertEqual(Phonetics.isSimilar(a, b, language: "ja"), false, readings(a, b, "ja"))
        }
    }

    func testEnglishHomophonesAreSimilar() {
        let pairs = [("break", "brake"), ("whether", "weather"), ("sight", "site"), ("principle", "principal"),
                     ("flower", "flour"), ("desert", "dessert"), ("aloud", "allowed"), ("there", "their"),
                     ("sale", "sail"), ("weak", "week"), ("patience", "patients"), ("whirled", "world"),
                     ("Kikimi", "Kikimimi")]
        for (a, b) in pairs {
            XCTAssertEqual(Phonetics.isSimilar(a, b, language: "en"), true, readings(a, b, "en"))
        }
    }

    func testEnglishDifferentWordsAreNotSimilar() {
        let pairs = [("cat", "dog"), ("machine", "chance"), ("far", "ahead"), ("too", "big"), ("seasick", "sick")]
        for (a, b) in pairs {
            XCTAssertEqual(Phonetics.isSimilar(a, b, language: "en"), false, readings(a, b, "en"))
        }
    }

    func testOnlyTheChangedPartDecides() {
        // 頭と尻の同じ字を除いた、変わった所だけで決める
        XCTAssertTrue(Phonetics.readingsAreSimilar(Array("kikimi"), Array("kikimimi")))
        XCTAssertTrue(Phonetics.readingsAreSimilar(Array("abc"), Array("abc")))
        XCTAssertFalse(Phonetics.readingsAreSimilar(Array("mawashikakemasu"), Array("mawashimazemasu")))
        XCTAssertFalse(Phonetics.readingsAreSimilar(Array("ab"), Array("abcdef")))
    }

    func testOtherScriptsHaveNoReading() {
        XCTAssertNil(Phonetics.reading("안녕하세요", language: "ko"))
        XCTAssertNil(Phonetics.isSimilar("사과", "사고", language: "ko"))
        XCTAssertNil(Phonetics.reading("你好世界", language: "zh"))
        XCTAssertNil(Phonetics.reading("привет", language: "ru"))
        XCTAssertNil(Phonetics.reading("สวัสดี", language: "th"))
    }

    func testKanaReading() {
        XCTAssertEqual(Phonetics.kanaReading("橋", language: "ja"), "はし")
        XCTAssertNil(Phonetics.kanaReading("bridge", language: "en"))
    }

    // MARK: 試しの口

    func testLabParsing() {
        XCTAssertEqual(AuditLab.parse(nil), AuditLab.Settings())
        let s = AuditLab.parse("context=0,topic=1,sound=0,roundtrip=0,homophones=1,unknown=3")
        XCTAssertEqual(s.contextCheck, false)
        XCTAssertEqual(s.topic, true)
        XCTAssertEqual(s.sound, false)
        XCTAssertEqual(s.roundtrip, false)
        XCTAssertEqual(s.homophones, true)
        // 試験は --eval-llm で起こしていないので、口は閉じていて、既定は入のまま
        XCTAssertFalse(AuditLab.isOpen)
        let options = AuditOptions()
        XCTAssertTrue(options.contextCheck && options.topic && options.sound && options.roundtrip && options.homophones)
    }

    func testDefaultPromptsAreUnchanged() {
        // 話題が無い時の見直しの文は、前の作りと同じ (追加学習の学習データも、この形)
        XCTAssertTrue(Auditor.systemPrompt(language: "en").contains("Most lines are fine. If you are not sure, skip the line.\nList"))
        XCTAssertTrue(Auditor.systemPrompt(language: "en").contains("subtitle segment.\nReport only"))
        XCTAssertEqual(Auditor.userPrompt(lines: ["a"], context: ["b"], glossary: nil),
                       "Earlier lines (context only, do not judge):\n- b\n\nLines to check:\n[1] a")
        XCTAssertEqual(Auditor.userPrompt(lines: ["a"], context: ["b"], glossary: nil, topic: nil),
                       Auditor.userPrompt(lines: ["a"], context: ["b"], glossary: nil))
    }

    func testUserPromptPutsTheTopicFirst() {
        let text = Auditor.userPrompt(lines: ["a"], context: ["b"], glossary: "X", topic: "A talk.")
        XCTAssertEqual(text, """
        Topic of this recording: A talk.

        Correct spellings of names and terms in this recording: X

        Earlier lines (context only, do not judge):
        - b

        Lines to check:
        [1] a
        """)
    }

    func testTopicLinesAreSpreadOverTheWholeRecording() {
        let lines = (1...100).map { "line \($0)" }
        // 全部が入る時は全部
        XCTAssertEqual(Auditor.topicLines(Array(lines.prefix(5)), cost: { _ in 10 }, maxTokens: 600).count, 5)
        // 入らない時は、同じ間隔で拾う (頭・中ほど・終わりが入る。順は元のまま)
        let shown = Auditor.topicLines(lines, cost: { _ in 10 }, maxTokens: 100)
        XCTAssertEqual(shown.count, 10)
        XCTAssertEqual(shown.first, "line 1")
        XCTAssertTrue(shown.contains("line 51"))
        XCTAssertEqual(shown.last, "line 91")
    }

    // MARK: 穴埋め

    func testJapaneseHoles() {
        let line = "次にキャベツを入れ、橋で大きく混ぜます。"
        let holes = HoleFill.japaneseHoles(line, glossary: nil)
        // 穴は、漢字だけの 2 字以上の語と、前後が漢字でない 1 字の語だけ (送りがなの在る語は穴にしない)
        XCTAssertEqual(holes.map(\.surface), ["次", "橋"])
        XCTAssertTrue(holes.contains { $0.surface == "橋" && $0.shown == "【はし】" })
        XCTAssertTrue(HoleFill.masked(line, holes: holes).contains("【はし】で"))
        XCTAssertEqual(HoleFill.japaneseHoles("フライパンを強い日で温めます。", glossary: nil).map(\.surface), ["日"])
        // 前後どちらかが漢字の 1 字の語・漢数字だけの語は、穴にしない
        let factory = HoleFill.japaneseHoles("三台の機械が、毎週月曜日に動きます。作業員は休みます。", glossary: nil).map(\.surface)
        XCTAssertTrue(factory.contains("機械"))
        XCTAssertFalse(factory.contains("台"))
        XCTAssertFalse(factory.contains("日"))
        XCTAssertFalse(factory.contains("員"))
        XCTAssertFalse(factory.contains("三"))
        XCTAssertFalse(HoleFill.japaneseHoles("機械を使う", glossary: "機械").contains { $0.surface == "機械" })
        // 読みの「'」は、ひらがなに直した後で除く
        XCTAssertEqual(HoleFill.japaneseHoles("原因を調べる", glossary: nil).first?.shown, "【げんいん】")
        // 穴の場所で置き換える (同じ語が 2 つ在っても、後ろだけを替える)
        let twice = "橋と橋"
        let both = HoleFill.japaneseHoles(twice, glossary: nil)
        XCTAssertEqual(both.count, 2)
        if both.count == 2 {
            XCTAssertEqual(HoleFill.apply([HoleFill.Candidate(mode: .roundtrip, index: 0, hole: both[1], right: "箸")], to: twice), "橋と箸")
        }
        XCTAssertEqual(HoleFill.roundtripExample()?.assistant, "[1] きょう=今日 / びょういん=病院 / けんさ=検査")
        // 答えの読みと「=」は、文法の決まった字。LLM が書けるのは、漢字の 1〜6 字だけ
        let grammar = HoleFill.grammar(mode: .roundtrip, holeLines: [both])
        XCTAssertTrue(grammar.contains("\"はし=\" word"), grammar)
        XCTAssertTrue(grammar.contains("[\\u4E00-\\u9FFF\\u3005]{1,6}"))
    }

    func testSmallTsuReading() {
        // 語の終わりの小さい「っ」は「つ」にならず、次の子音を重ねる
        XCTAssertEqual(Phonetics.reading("切って", language: "ja"), "kitte")
        XCTAssertEqual(Phonetics.reading("使っていて", language: "ja"), "tsukatteite")
        XCTAssertEqual(Phonetics.reading("原因", language: "ja"), "genin")
        XCTAssertEqual(Phonetics.kanaReading("原因", language: "ja"), "げんいん")
        XCTAssertEqual(Phonetics.kanaReading("切って", language: "ja"), "きって")
        // 注: OS の語の分け方は「切つ」も「ki~tsu」と読む (大きい つ も小さい っ と同じ読み)。
        // だから「切って」と「切つて」は、読みでは見分けられない (音の関門では「近い」になる)
    }

    func testEnglishHoles() {
        let line = "Press the break gently. Their car is here."
        let holes = HoleFill.englishHoles(line)
        XCTAssertEqual(holes.map(\.surface), ["break", "Their", "here"])
        XCTAssertEqual(HoleFill.masked(line, holes: holes),
                       "Press the {break|brake} gently. {Their|There|They're} car is {here|hear}.")
        let grammar = HoleFill.grammar(mode: .homophones, holeLines: [holes])
        XCTAssertTrue(grammar.contains("\"brake\""))
        XCTAssertTrue(grammar.contains("\"They're\""))
        XCTAssertEqual(HoleFill.apply([HoleFill.Candidate(mode: .homophones, index: 0, hole: holes[0], right: "brake")], to: line),
                       "Press the brake gently. Their car is here.")
        // アポストロフィの在る語も穴にする (' と ’)
        XCTAssertEqual(HoleFill.englishHoles("They’re late and you're early.").map(\.shown),
                       ["{They’re|Their|There}", "{you're|your}"])
        XCTAssertEqual(HoleFill.homophonesExample()?.user, "Lines:\n[1] The {whether|weather} was {fair|fare}, so we walked {threw|through} the park.")
        XCTAssertEqual(HoleFill.homophonesExample()?.assistant, "[1] weather / fair / through")
    }

    func testEnglishPluralHoles() {
        // 表の語に s を付けた形も穴にする (選択肢も s 付き)
        XCTAssertEqual(HoleFill.englishHoles("a ship with white sales").map(\.shown), ["{sales|sails}"])
        XCTAssertEqual(HoleFill.englishHoles("Check the breaks.").map(\.shown), ["{breaks|brakes}"])
        // 語尾が s・x・z・ch・sh・y の語を含む組は、s を付けない (berry/bury)
        XCTAssertEqual(HoleFill.englishHoles("two berrys").map(\.shown), [])
        // 表に在る語は、そのまま (patients は patience の組)
        XCTAssertEqual(HoleFill.englishHoles("patients").map(\.shown), ["{patients|patience}"])
    }

    // MARK: 見直しの流れ (偽の LLM)

    private func lines(_ texts: [String], language: String? = nil) -> [TranscriptSegment] {
        texts.enumerated().map { TranscriptSegment(start: Double($0.offset * 3), end: Double($0.offset * 3 + 2),
                                                   text: $0.element, language: language) }
    }

    private static let driving = ["Welcome to the driving class.", "Today we practice stopping.",
                                  "Press the break gently before the line.", "Keep both hands on the wheel."]

    /// 評価役への問い (1: … / 2: …) に、marker を含む方の番号で答える
    private static func vote(for marker: String, in prompt: LLMPrompt) -> String {
        for line in prompt.user.split(separator: "\n") where line.hasPrefix("1: ") || line.hasPrefix("2: ") {
            if line.contains(marker) { return String(line.prefix(1)) }
        }
        return "1"
    }

    /// 偽の LLM: 話題・穴埋め (英語)・見直し・評価役に答える
    private static func driver(topic: String, review: String = "END\n", fill: String = "[1] brake\n",
                               marker: String = "brake") -> FakeGenerator {
        FakeGenerator { prompt in
            if prompt.system == Auditor.topicSystemPrompt { return topic }
            if prompt.system == HoleFill.homophonesSystemPrompt { return fill }
            if prompt.system == HoleFill.roundtripSystemPrompt { return "" }
            if prompt.grammar == GBNF.choice { return vote(for: marker, in: prompt) }
            return review
        }
    }

    func testContextCheckOffAsksOnlyTheReviewAndTheJudge() throws {
        let fake = Self.driver(topic: "A driving lesson.")
        let report = try Auditor.audit(lines(Self.driving, language: "en"), language: "en",
                                       options: AuditOptions(contextCheck: false), generator: fake,
                                       modelName: "fake", shouldCancel: { false })
        XCTAssertTrue(report.changes.isEmpty)
        XCTAssertEqual(fake.prompts.count, 1)
        XCTAssertFalse(fake.prompts[0].user.contains("Topic of this recording"))
    }

    func testTopicAndHomophonesMakeAnAutomaticFix() throws {
        let fake = Self.driver(topic: "A driving lesson.")
        let report = try Auditor.audit(lines(Self.driving, language: "en"), language: "en", generator: fake,
                                       modelName: "fake", shouldCancel: { false })
        XCTAssertEqual(fake.prompts.first?.system, Auditor.topicSystemPrompt)
        let review = try XCTUnwrap(fake.prompts.first { $0.user.contains("Lines to check:") })
        XCTAssertTrue(review.user.hasPrefix("Topic of this recording: A driving lesson.\n\n"))
        let fill = try XCTUnwrap(fake.prompts.first { $0.system == HoleFill.homophonesSystemPrompt })
        XCTAssertTrue(fill.user.contains("[1] Press the {break|brake} gently before the line."))
        XCTAssertEqual(fill.examples.count, 1)
        let change = try XCTUnwrap(report.changes.first)
        XCTAssertEqual(change.replacement, "Press the brake gently before the line.")
        XCTAssertTrue(change.isConfident)
        XCTAssertEqual(change.reason, L("Mishearing: “%1$@” → “%2$@” (chosen from words that sound the same, to fit the flow of the talk)", "break", "brake"))
    }

    func testWithoutATopicHomophonesStaySuggestions() throws {
        // 話題の答えが空 (読めない): 話題なしで続け、同じ音の語の穴埋めは提案どまり
        let fake = Self.driver(topic: "   ")
        let report = try Auditor.audit(lines(Self.driving, language: "en"), language: "en", generator: fake,
                                       modelName: "fake", shouldCancel: { false })
        let change = try XCTUnwrap(report.changes.first)
        XCTAssertEqual(change.replacement, "Press the brake gently before the line.")
        XCTAssertFalse(change.isConfident)
        XCTAssertTrue(change.reason.contains(L("a correction made without knowing the topic of the recording")), change.reason)
        XCTAssertFalse(fake.prompts.contains { $0.user.contains("Topic of this recording") })
    }

    func testShortTranscriptSkipsTopicAndFill() throws {
        let fake = Self.driver(topic: "A driving lesson.")
        _ = try Auditor.audit(lines(Array(Self.driving.suffix(2)), language: "en"), language: "en", generator: fake,
                              modelName: "fake", shouldCancel: { false })
        XCTAssertFalse(fake.prompts.contains { $0.system == Auditor.topicSystemPrompt })
        XCTAssertFalse(fake.prompts.contains { $0.system == HoleFill.homophonesSystemPrompt })
    }

    func testSoundGateDropsAFixThatSoundsDifferent() throws {
        // 見直しが「wheel → steering」(音が違う) と直す: 音の関門で捨てる。提案にも残さず、評価役にも聞かない
        let fake = Self.driver(topic: "A driving lesson.", review: "[4] FIX wheel => steering\nEND\n", fill: "[1] break\n",
                               marker: "steering")
        let report = try Auditor.audit(lines(Self.driving, language: "en"), language: "en", generator: fake,
                                       modelName: "fake", shouldCancel: { false })
        XCTAssertFalse(report.changes.contains { $0.replacement?.contains("steering") == true })
        XCTAssertFalse(fake.prompts.contains { $0.grammar == GBNF.choice && $0.user.contains("steering") })
        // 前の作りでは、自動の直し
        let old = try Auditor.audit(lines(Self.driving, language: "en"), language: "en", options: AuditOptions(contextCheck: false),
                                    generator: Self.driver(topic: "", review: "[4] FIX wheel => steering\nEND\n", marker: "steering"),
                                    modelName: "fake", shouldCancel: { false })
        XCTAssertEqual(old.changes.first?.isConfident, true)
    }

    func testSoundGateKeepsAFixThatSoundsAlike() throws {
        // 見直しが「break → brake」(音が同じ) と直す: 関門を通り、評価役に聞かれる
        let fake = Self.driver(topic: "A driving lesson.", review: "[3] FIX break => brake\nEND\n", fill: "[1] break\n")
        let report = try Auditor.audit(lines(Self.driving, language: "en"), language: "en", generator: fake,
                                       modelName: "fake", shouldCancel: { false })
        XCTAssertTrue(fake.prompts.contains { $0.grammar == GBNF.choice && $0.user.contains("brake") })
        XCTAssertTrue(report.changes.contains { $0.replacement == "Press the brake gently before the line." })
    }

    func testAFailingTopicCallStopsTheAudit() {
        let fake = FakeGenerator { prompt in prompt.system == Auditor.topicSystemPrompt ? "" : "END\n" }
        let failing = ThrowingOnTopic(base: fake)
        XCTAssertThrowsError(try Auditor.review(lines(Self.driving, language: "en"), language: "en", options: AuditOptions(),
                                                generator: failing, shouldCancel: { false }, onProgress: { _, _ in })) {
            XCTAssertEqual($0 as? LLMError, .decodeFailed(-1))
        }
        // 止められた時は、足した呼び出しの前でも止まる
        XCTAssertThrowsError(try Auditor.review(lines(Self.driving, language: "en"), language: "en", options: AuditOptions(),
                                                generator: fake, shouldCancel: { true }, onProgress: { _, _ in })) {
            XCTAssertEqual($0 as? LLMError, .cancelled)
        }
    }

    func testRoundtripMakesAJapaneseFix() throws {
        let texts = ["今日は野菜炒めを作ります。", "まず、キャベツを切ります。", "次にキャベツを入れ、橋で大きく混ぜます。"]
        let fake = FakeGenerator { prompt in
            if prompt.system == Auditor.topicSystemPrompt { return "A cooking lesson." }
            if prompt.system == HoleFill.roundtripSystemPrompt {
                // 番号の行ごとに、穴の読み=書かれた語 (橋だけは箸) で答える
                var answer = ""
                for line in prompt.user.split(separator: "\n") where line.hasPrefix("[") {
                    let text = texts.first { HoleFill.masked($0, holes: HoleFill.japaneseHoles($0, glossary: nil)) == line.split(separator: " ", maxSplits: 1).last.map(String.init) }
                    guard let text else { continue }
                    let words = HoleFill.japaneseHoles(text, glossary: nil).map { $0.kana + "=" + ($0.surface == "橋" ? "箸" : $0.surface) }
                    answer += line.prefix(while: { $0 != " " }) + " " + words.joined(separator: " / ") + "\n"
                }
                return answer
            }
            if prompt.grammar == GBNF.choice { return Self.vote(for: "箸", in: prompt) }
            return "END\n"
        }
        let report = try Auditor.audit(lines(texts), language: "ja", generator: fake, modelName: "fake", shouldCancel: { false })
        let change = try XCTUnwrap(report.changes.first)
        XCTAssertEqual(change.replacement, "次にキャベツを入れ、箸で大きく混ぜます。")
        XCTAssertTrue(change.isConfident)
        XCTAssertEqual(change.wrong, "橋")
        XCTAssertEqual(change.right, "箸")
    }

    func testFillWinsATieWithTheReview() throws {
        // 同じ行に、見直しの FIX (break → brake) と穴埋めの候補 (同じ直し) が在り、票は同じ: 穴埋めを採る (1 区間 1 件)
        let fake = Self.driver(topic: "A driving lesson.", review: "[3] FIX break => brake\nEND\n")
        let report = try Auditor.audit(lines(Self.driving, language: "en"), language: "en", generator: fake,
                                       modelName: "fake", shouldCancel: { false })
        XCTAssertEqual(report.changes.count, 1)
        XCTAssertEqual(report.changes.first?.reason,
                       L("Mishearing: “%1$@” → “%2$@” (chosen from words that sound the same, to fit the flow of the talk)", "break", "brake"))
    }
}

/// 話題の問いで失敗する LLM (ほかの問いは base が答える)
private final class ThrowingOnTopic: TextGenerating {
    let base: FakeGenerator
    init(base: FakeGenerator) { self.base = base }
    var contextLength: Int { base.contextLength }
    func tokenCount(_ text: String) -> Int { base.tokenCount(text) }
    func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String {
        if prompt.system == Auditor.topicSystemPrompt { throw LLMError.decodeFailed(-1) }
        return try base.generate(prompt, shouldCancel: shouldCancel)
    }
}
