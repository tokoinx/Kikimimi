import Foundation
import XCTest
@testable import KikimimiCore

/// 議事録 (`MinutesMaker`・`Minutes`): 型と区切り・指示文と文法・記号の読み分け・NONE・区切りごとの並べ方と同じ文のまとめ・
/// 12 を超えた時だけのまとめ直し・一部と全部の失敗・取り消し・上限・知らない型や鍵・Markdown と Word
final class MinutesMakerTests: XCTestCase {
    /// n 行の区間 (3 秒ずつ)
    private func segments(_ count: Int) -> [TranscriptSegment] {
        (0..<count).map { TranscriptSegment(start: Double($0) * 3, end: Double($0) * 3 + 3, text: "Line \($0 + 1) of the meeting.") }
    }

    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func make(_ segments: [TranscriptSegment], template: MinutesTemplate = .meeting, language: String = "en",
                      llm: FakeQALLM, cancel: @escaping () -> Bool = { false },
                      progress: ((Int, Int) -> Void)? = nil) throws -> Minutes {
        try MinutesMaker.make(template: template, segments: segments, outputLanguage: language, modelName: "fake",
                              generator: llm, shouldCancel: cancel, onProgress: progress ?? { _, _ in }, date: date)
    }

    private func texts(_ minutes: Minutes, _ key: String) -> [String] {
        minutes.items(for: key).map(\.text)
    }

    // MARK: 型と区切り

    func testTemplatesHaveFourSectionsWithLettersAndKeys() {
        XCTAssertEqual(MinutesTemplate.allCases, [.meeting, .interview, .lecture])
        XCTAssertEqual(MinutesTemplate.meeting.sections.map(\.key), ["decisions", "actions", "discussion", "open"])
        XCTAssertEqual(MinutesTemplate.interview.sections.map(\.key), ["background", "statements", "quotes", "followUp"])
        XCTAssertEqual(MinutesTemplate.lecture.sections.map(\.key), ["topic", "keyPoints", "terms", "tasks"])
        for template in MinutesTemplate.allCases {
            XCTAssertEqual(template.sections.map(\.letter), ["A", "B", "C", "D"])
            for section in template.sections {
                XCTAssertTrue(section.key.first?.isLowercase ?? false, section.key)
                XCTAssertTrue(section.key.allSatisfy { $0.isASCII && $0.isLetter }, section.key)
                XCTAssertNotEqual(section.title, section.key, "every key has a heading")
            }
        }
        XCTAssertEqual(MinutesTemplate.meeting.sections.map(\.title), ["Decisions", "Action items", "Main points discussed", "Open questions"])
        XCTAssertEqual(MinutesTemplate.lecture.displayName, "Lecture")
    }

    // MARK: 指示文と文法

    func testPromptGrammarAndExamples() throws {
        let segs = segments(10)
        let llm = FakeQALLM { _, _ in "NONE\nEND\n" }
        _ = try make(segs, language: "ja", llm: llm)
        XCTAssertEqual(llm.prompts.count, 1)
        let prompt = llm.prompts[0]
        XCTAssertTrue(prompt.system.hasPrefix("You take the minutes of a meeting"), prompt.system)
        for line in ["A = Decisions: ", "B = Action items: ", "C = Main points discussed: ", "D = Open questions: "] {
            XCTAssertTrue(prompt.system.contains(line), line)
        }
        XCTAssertTrue(prompt.system.contains("such as names or dates"), "the prompt forbids made-up names and dates")
        XCTAssertTrue(prompt.user.hasPrefix("Lines:\n[1] Line 1 of the meeting.\n"), prompt.user)
        XCTAssertTrue(prompt.user.hasSuffix("[10] Line 10 of the meeting.\n\nWrite the items in Japanese."), prompt.user)
        XCTAssertEqual(prompt.maxTokens, 2000)
        XCTAssertEqual(prompt.grammar, MinutesMaker.chunkGrammar(.meeting, lines: 10))
        XCTAssertEqual(prompt.examples.count, 2)
        XCTAssertTrue(prompt.examples[0].assistant.hasPrefix("A- "))
        XCTAssertEqual(prompt.examples[1].assistant, "NONE\nEND\n")
        // 型ごとに手本と区切りが変わる
        let lecture = FakeQALLM { _, _ in "NONE\nEND\n" }
        _ = try make(segs, template: .lecture, llm: lecture)
        XCTAssertTrue(lecture.prompts[0].system.contains("C = Terms and definitions: "))
        XCTAssertTrue(lecture.prompts[0].system.hasPrefix("You take the minutes of a lecture"))
        XCTAssertNotEqual(lecture.prompts[0].examples[0], prompt.examples[0])
        XCTAssertTrue(lecture.prompts[0].user.hasSuffix("Write the items in English."))
    }

    func testChunkGrammarAllowsOnlyTheTemplateLettersAndLineNumbers() {
        let grammar = MinutesMaker.chunkGrammar(.interview, lines: 3)
        XCTAssertTrue(grammar.contains("sec ::= " + ["A", "B", "C", "D"].map { GBNF.literal($0) }.joined(separator: " | ")), grammar)
        XCTAssertTrue(grammar.contains(TranscriptQA.numberRule("n", count: 3)), grammar)
        XCTAssertTrue(grammar.contains(GBNF.literal("NONE\n")))
        // 1 つのまとまりで 16 行まで
        let root = grammar.split(separator: "\n")[0]
        XCTAssertEqual(root.components(separatedBy: "it?").count - 1, 15, String(root))
        XCTAssertTrue(root.hasPrefix("root ::= (it "), String(root))
    }

    // MARK: 答えを読む

    func testLettersAreSortedIntoSectionsAndBadLinesAreDropped() throws {
        let segs = segments(10)
        let llm = FakeQALLM { _, _ in
            "A- Ship on June 3 [2]\nB- Ken writes the report by Friday [3, 4]\nE- Unknown letter [1]\nC- Out of range [99]\n"
                + "- No letter [1]\nD- Budget for a tester [7]\nC- Customers asked for an app [5]\nEND\n"
        }
        let minutes = try make(segs, llm: llm)
        XCTAssertEqual(minutes.template, .meeting)
        XCTAssertEqual(minutes.language, "en")
        XCTAssertEqual(minutes.model, "fake")
        XCTAssertEqual(minutes.date, date)
        XCTAssertEqual(minutes.unread, 0)
        XCTAssertEqual(minutes.sections.map(\.key), ["decisions", "actions", "discussion", "open"])
        XCTAssertEqual(texts(minutes, "decisions"), ["Ship on June 3"])
        XCTAssertEqual(texts(minutes, "actions"), ["Ken writes the report by Friday"])
        XCTAssertEqual(minutes.items(for: "actions")[0].sources.map(\.id), [segs[2].id, segs[3].id])
        XCTAssertEqual(texts(minutes, "discussion"), ["Customers asked for an app"])
        XCTAssertEqual(texts(minutes, "open"), ["Budget for a tester"])
        XCTAssertEqual(minutes.items(for: "open")[0].sources, [TranscriptAnswer.Source(id: segs[6].id, time: 18)])
    }

    func testParseChunkReadsAtMostSixteenItemsAndNeedsEnd() {
        let many = (1...20).map { "A- Item \($0) [1]\n" }.joined() + "END\n"
        XCTAssertEqual(MinutesMaker.parseChunk(many, template: .meeting, count: 3)?.count, 16)
        XCTAssertNil(MinutesMaker.parseChunk("A- Not finished [1]\n", template: .meeting, count: 3))
        XCTAssertEqual(MinutesMaker.parseChunk("NONE\nEND\n", template: .meeting, count: 3), [])
    }

    /// 手本の名前 (Oskar など) を写し取った項目は捨てる。その名前が文字起こしに在れば残す
    func testItemsCopiedFromTheExampleAreDropped() throws {
        var segs = segments(10)
        let llm = FakeQALLM { _, _ in
            "B- Oskar sends the test report by Friday [5]\nB- オスカーさんが報告を送る [6]\nB- Mika sends the plan [7]\nEND\n"
        }
        XCTAssertEqual(texts(try make(segs, llm: llm), "actions"), ["Mika sends the plan"])
        segs[2].text = "Oskar joined the team today."
        // 行に Oskar が在れば、同じ組のオスカーも行に在ると見る (訳して出した項目を捨てない)
        XCTAssertEqual(texts(try make(segs, llm: llm), "actions"),
                       ["Oskar sends the test report by Friday", "オスカーさんが報告を送る", "Mika sends the plan"])
        // 名前の無い手本の項目 (本物の LLM で「Whether the budget covers a second designer」が写された)
        XCTAssertTrue(MinutesMaker.copiesExample("Whether the budget covers a second designer", lines: ["Price is open."]))
        XCTAssertFalse(MinutesMaker.copiesExample("Hire a designer", lines: ["We will hire a designer."]))
        // 訳して出す時・言い換えた時は、1 語のよく在る言葉で捨てない
        XCTAssertFalse(MinutesMaker.copiesExample("Hire one more designer", lines: ["デザイナーをもう 1 人雇います。"]))
        XCTAssertFalse(MinutesMaker.copiesExample("Fix the login page by Friday", lines: ["ログイン画面を金曜までに直します。"]))
        // 手本の名前: 行に無ければ捨てる。行に別の言語の書き方 (オスカー) で在れば、捨てない
        XCTAssertTrue(MinutesMaker.copiesExample("Oskar sends the plan", lines: ["田中さんが計画を送ります。"]))
        XCTAssertFalse(MinutesMaker.copiesExample("Oskar sends the plan", lines: ["オスカーさんが計画を送ります。"]))
        for template in MinutesTemplate.allCases {
            let shown = MinutesMaker.examples(template).map { $0.user + $0.assistant }.joined()
            XCTAssertFalse(["Ken", "Mia", "Sara", "Lee"].contains { shown.contains($0 + " ") }, "example names are only the listed ones")
        }
    }

    func testAllNoneGivesEmptySections() throws {
        let llm = FakeQALLM { _, _ in "NONE\nEND\n" }
        let minutes = try make(segments(250), llm: llm)
        XCTAssertEqual(llm.prompts.count, 3)
        XCTAssertEqual(minutes.itemCount, 0)
        XCTAssertEqual(minutes.sections.count, 4)
        XCTAssertEqual(minutes.unread, 0)
    }

    // MARK: 並べ方とまとめ

    func testItemsAreInTranscriptOrderAndNearDuplicatesAreJoined() throws {
        let segs = segments(250)
        // まとまり: 120・120・10 行
        let llm = FakeQALLM { _, call in
            switch call {
            case 0: return "A- The new site goes live on June 3 [10]\nA- Keep the old sign-in screen [2]\nEND\n"
            case 1: return "A- The new site goes live on June 3. [5]\nB- Mia books a room [7]\nEND\n"
            default: return "A- The new site goes live on June 3 too [1]\nA- A different decision 2 [3]\nEND\n"
            }
        }
        var steps: [[Int]] = []
        let minutes = try make(segs, llm: llm, progress: { steps.append([$0, $1]) })
        XCTAssertEqual(llm.prompts.count, 3, "no combining for 12 items or fewer")
        XCTAssertEqual(steps, [[0, 3], [1, 3], [2, 3], [3, 3]])
        XCTAssertEqual(texts(minutes, "decisions"), ["Keep the old sign-in screen", "The new site goes live on June 3",
                                                     "A different decision 2"])
        XCTAssertEqual(minutes.items(for: "decisions")[1].sources.map(\.id), [segs[9].id, segs[124].id, segs[240].id],
                       "the same decision said in three chunks becomes one item with all its lines")
        XCTAssertEqual(texts(minutes, "actions"), ["Mia books a room"])
        XCTAssertEqual(minutes.items(for: "actions")[0].sources.map(\.id), [segs[126].id])
    }

    func testSectionsOverTwelveAreCombinedOnce() throws {
        let segs = segments(250)
        // 2 つのまとまりで決まった事 7 + 7 = 14 (12 を超える)、宿題 2 (超えない)
        let llm = FakeQALLM { prompt, call in
            if FakeQALLM.isCombine(prompt) { return "- Joined decision [1, 8]\n- Last decision [14]\nEND\n" }
            guard call < 2 else { return "NONE\nEND\n" }
            return (1...7).map { "A- Decision \(call * 7 + $0) [\($0)]\n" }.joined() + "B- Task \(call + 1) [9]\nEND\n"
        }
        var steps: [[Int]] = []
        let minutes = try make(segs, llm: llm, progress: { steps.append([$0, $1]) })
        XCTAssertEqual(llm.prompts.count, 4, "three chunks and one combining call")
        XCTAssertEqual(steps, [[0, 3], [1, 3], [2, 3], [3, 3], [3, 4], [4, 4]])
        let combine = try XCTUnwrap(llm.prompts.last)
        XCTAssertTrue(combine.system.contains("The section is \"Decisions\""), combine.system)
        XCTAssertEqual(combine.grammar, TranscriptQA.combineGrammar(notes: 14, maxPoints: 12))
        XCTAssertEqual(combine.examples, [MinutesMaker.combineExample])
        XCTAssertEqual(combine.user.split(separator: "\n").filter { $0.hasPrefix("[") }.count, 14)
        XCTAssertEqual(texts(minutes, "decisions"), ["Joined decision", "Last decision"])
        // メモ 1 (1 つ目のまとまりの 1 行目) とメモ 8 (2 つ目のまとまりの 1 行目)
        XCTAssertEqual(minutes.items(for: "decisions")[0].sources.map(\.id), [segs[0].id, segs[120].id])
        XCTAssertEqual(texts(minutes, "actions"), ["Task 1", "Task 2"])
    }

    func testUnreadableCombiningPicksTwelveEvenly() throws {
        let llm = FakeQALLM { prompt, call in
            if FakeQALLM.isCombine(prompt) { return "- Not finished [1]\n" }
            guard call < 2 else { return "NONE\nEND\n" }
            return (1...8).map { "C- Point \(call * 8 + $0) [\($0)]\n" }.joined() + "END\n"
        }
        let minutes = try make(segments(250), llm: llm)
        XCTAssertEqual(llm.prompts.count, 4)
        XCTAssertEqual(minutes.items(for: "discussion").count, 12)
        XCTAssertEqual(texts(minutes, "discussion").first, "Point 1")
    }

    // MARK: 失敗と取り消し

    func testUnreadableChunkIsSkippedAndCounted() throws {
        let llm = FakeQALLM { _, call in call == 1 ? "A- Cut off in the middle [1" : "A- Decision \(call) [1]\nEND\n" }
        let minutes = try make(segments(250), llm: llm)
        XCTAssertEqual(minutes.unread, 120)
        XCTAssertEqual(texts(minutes, "decisions"), ["Decision 0", "Decision 2"])
        XCTAssertNotNil(minutes.unreadNote)
    }

    func testAllUnreadableThrows() {
        let llm = FakeQALLM { _, _ in "garbage" }
        XCTAssertThrowsError(try make(segments(250), llm: llm)) { XCTAssertEqual($0 as? MinutesError, .unreadable) }
    }

    func testNoTextThrows() {
        let llm = FakeQALLM { _, _ in "NONE\nEND\n" }
        let blank = [TranscriptSegment(start: 0, end: 1, text: "…"), TranscriptSegment(start: 1, end: 2, text: " ")]
        XCTAssertThrowsError(try make(blank, llm: llm)) { XCTAssertEqual($0 as? MinutesError, .noText) }
        XCTAssertTrue(llm.prompts.isEmpty)
    }

    func testCancelAndLLMFailuresAreThrown() {
        var calls = 0
        let llm = FakeQALLM { _, _ in calls += 1; return "A- Decision [1]\nEND\n" }
        XCTAssertThrowsError(try make(segments(250), llm: llm, cancel: { calls >= 1 })) {
            XCTAssertEqual($0 as? LLMError, .cancelled)
        }
        XCTAssertEqual(calls, 1)
        let failing = FakeQALLM { _, _ in throw LLMError.decodeFailed(-1) }
        XCTAssertThrowsError(try make(segments(10), llm: failing)) { XCTAssertEqual($0 as? LLMError, .decodeFailed(-1)) }
    }

    // MARK: 上限・知らない鍵

    func testClippedCutsAndDropsUnknownSections() {
        let source = TranscriptAnswer.Source(id: UUID(), time: 1)
        let long = TranscriptAnswer.Point(text: String(repeating: "あ", count: 900), sources: Array(repeating: source, count: 9))
        let minutes = Minutes(template: .lecture, language: String(repeating: "x", count: 40), model: String(repeating: "m", count: 500),
                              date: date, sections: [
                                Minutes.Section(key: "tasks", items: [long]),
                                Minutes.Section(key: "decisions", items: [long]),
                                Minutes.Section(key: "topic", items: Array(repeating: long, count: 20)),
                                Minutes.Section(key: "topic", items: [])
                              ], unread: -2).clipped()
        XCTAssertEqual(minutes.sections.map(\.key), ["topic", "tasks"], "template order; unknown and repeated keys are dropped")
        XCTAssertEqual(minutes.sections[0].items.count, Minutes.maxItemsPerSection)
        XCTAssertEqual(minutes.sections[0].items[0].text.count, Minutes.maxItemLength)
        XCTAssertEqual(minutes.sections[0].items[0].sources.count, Minutes.maxSourcesPerItem)
        XCTAssertEqual(minutes.language.count, 16)
        XCTAssertEqual(minutes.model.count, 200)
        XCTAssertEqual(minutes.unread, 0)
        XCTAssertEqual(Minutes.maxItemsPerSection, 12)
        XCTAssertEqual(Minutes.maxItemLength, 300)
        XCTAssertEqual(Minutes.maxSourcesPerItem, 4)
    }

    func testUnknownTemplateDoesNotDecode() throws {
        let good = Minutes(template: .meeting, language: "en", model: "m", date: date, sections: [])
        let data = try JSONEncoder().encode(good)
        XCTAssertEqual(try JSONDecoder().decode(Minutes.self, from: data), good)
        let bad = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"meeting\"", with: "\"party\"")
        XCTAssertThrowsError(try JSONDecoder().decode(Minutes.self, from: Data(bad.utf8)))
    }

    // MARK: 試しの組

    /// 会議の試しの組 (道具 --minutes-llm で使う): 日本語と英語の会議が 40 行ずつ、正解の一覧つき
    func testMeetingFixtureReadsAndHasAnAnswerKey() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/llm-eval/minutes-meeting.json")
        let data = try Data(contentsOf: url)
        let set = try JSONDecoder().decode(LLMEvalSet.self, from: data)
        XCTAssertEqual(set.audit.map(\.id), ["ja-meeting-app", "en-meeting-office-move"])
        XCTAssertEqual(set.audit.map(\.expected.count), [40, 40])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let key = try XCTUnwrap(object["answerKey"] as? [String: [String: Any]])
        for scene in set.audit {
            let answers = try XCTUnwrap(key[scene.id], scene.id)
            XCTAssertEqual((answers["decisions"] as? [Any])?.count, 3, scene.id)
            XCTAssertEqual((answers["actions"] as? [Any])?.count, 3, scene.id)
            XCTAssertEqual((answers["open"] as? [Any])?.count, 2, scene.id)
        }
    }

    // MARK: 書き出し

    func testMarkdownAndWordShowEverySectionWithTimes() {
        let a = TranscriptAnswer.Source(id: UUID(), time: 3)
        let b = TranscriptAnswer.Source(id: UUID(), time: 75)
        let minutes = Minutes(template: .meeting, language: "en", model: "m", date: date, sections: [
            Minutes.Section(key: "decisions", items: [TranscriptAnswer.Point(text: "Go live\non June 3", sources: [a, b])]),
            Minutes.Section(key: "open", items: [TranscriptAnswer.Point(text: "Budget", sources: [b])])
        ], unread: 2)
        XCTAssertEqual(minutes.markdown(title: "Weekly\nmeeting"), """
        # Weekly meeting

        Minutes: Meeting

        ## Decisions
        - Go live on June 3 [00:03] [01:15]

        ## Action items
        (none)

        ## Main points discussed
        (none)

        ## Open questions
        - Budget [01:15]

        _2 lines could not be read._

        """)
        let blocks = minutes.docxBlocks(title: "Weekly meeting")
        XCTAssertEqual(blocks.first, .paragraph("Weekly meeting", bold: true))
        XCTAssertTrue(blocks.contains(.paragraph("Decisions", bold: true)))
        XCTAssertTrue(blocks.contains(.paragraph("• Go live on June 3 [00:03] [01:15]", bold: false)))
        XCTAssertEqual(blocks.filter { $0 == .paragraph("(none)", bold: false) }.count, 2)
        XCTAssertTrue(minutes.docx(title: "Weekly meeting").starts(with: [0x50, 0x4B]), "a zip file")
    }
}
