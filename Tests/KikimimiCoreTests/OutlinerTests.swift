import Foundation
import XCTest
@testable import KikimimiCore

/// 要約の試験の偽の LLM。問いを見て、answer が返す文を答える (問いは prompts に残す)
final class FakeOutlineLLM: TextGenerating, @unchecked Sendable {
    var prompts: [LLMPrompt] = []
    let answer: (LLMPrompt, Int) throws -> String

    init(answer: @escaping (LLMPrompt, Int) throws -> String) {
        self.answer = answer
    }

    var contextLength: Int { 8192 }
    func tokenCount(_ text: String) -> Int { text.utf8.count / 3 + 1 }

    func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String {
        prompts.append(prompt)
        return try answer(prompt, prompts.count - 1)
    }

    /// 話題の問い (まとまり) か
    static func isTopicPrompt(_ prompt: LLMPrompt) -> Bool { prompt.user.contains("Lines:\n") }
}

/// 要約とチャプター (`Outliner`): 答えの読み方・機械での確かめ・まとまりのつなぎ・文法・指示文
final class OutlinerTests: XCTestCase {
    /// n 行の区間 (3 秒ずつ。文は「Line k about …」)
    private func segments(_ count: Int) -> [TranscriptSegment] {
        (0..<count).map { TranscriptSegment(start: Double($0) * 3, end: Double($0) * 3 + 3, text: "Line \($0 + 1) of the talk.") }
    }

    private func outline(_ segments: [TranscriptSegment], language: String = "en", llm: FakeOutlineLLM,
                         cancel: @escaping () -> Bool = { false }, unread: ((Int) -> Void)? = nil) throws -> Outline {
        try Outliner.outline(segments: segments, outputLanguage: language, modelName: "fake", generator: llm,
                             shouldCancel: cancel, onUnread: unread ?? { _ in },
                             date: Date(timeIntervalSince1970: 1_800_000_000))
    }

    // MARK: 形どおりの答え

    func testWellFormedAnswerMakesTheOutline() throws {
        let segs = segments(10)
        let llm = FakeOutlineLLM { prompt, _ in
            FakeOutlineLLM.isTopicPrompt(prompt)
                ? "[1] Opening\n- The talk starts [2]\n[5] Main part\n- The main idea [6]\n- A detail [9]\nEND\n"
                : "- First sentence here [1]\n- Second sentence here [2]\nEND\n"
        }
        var unreadCount = -1
        let result = try outline(segs, llm: llm, unread: { unreadCount = $0 })
        XCTAssertEqual(unreadCount, 0)
        XCTAssertEqual(result.chapters.map(\.title), ["Opening", "Main part"])
        XCTAssertEqual(result.chapters.map(\.start), [segs[0].id, segs[4].id])
        XCTAssertEqual(result.chapters.map(\.time), [0, 12])
        XCTAssertEqual(result.chapters[0].points, [Outline.Point(text: "The talk starts", source: segs[1].id, time: 3)])
        XCTAssertEqual(result.chapters[1].points.map(\.text), ["The main idea", "A detail"])
        XCTAssertEqual(result.chapters[1].points.map(\.source), [segs[5].id, segs[8].id])
        // 全体の要点はチャプターごとの物で、元の区間は、そのチャプターの始まり
        XCTAssertEqual(result.summary, [Outline.Point(text: "First sentence here", source: segs[0].id, time: 0),
                                        Outline.Point(text: "Second sentence here", source: segs[4].id, time: 12)])
        XCTAssertEqual(result.language, "en")
        XCTAssertEqual(result.model, "fake")
        // 話題が 2 つなので、全体の要点は 1〜2 行 (話題の数まで)
        XCTAssertEqual(llm.prompts.count, 2)
        XCTAssertEqual(llm.prompts[1].grammar, Outliner.summaryGrammar(topics: 2))
        XCTAssertTrue(llm.prompts[1].user.contains("[1] Opening: The talk starts"), llm.prompts[1].user)
        XCTAssertTrue(llm.prompts[1].user.contains("[2] Main part: The main idea; A detail"), llm.prompts[1].user)
        // 手本のやりとりを 1 組見せる。文法は、行の数と話題の数の上限 (10 行 → 2) で縛る
        XCTAssertEqual(llm.prompts[0].examples, [Outliner.example])
        XCTAssertEqual(llm.prompts[0].grammar, Outliner.topicGrammar(lines: 10, maxTopics: 2))
        XCTAssertTrue(llm.prompts[0].user.hasPrefix("Lines:\n[1] Line 1 of the talk.\n[2] Line 2"), llm.prompts[0].user)
        // 書く言語は、行の後ろ (問いの最後の行) にも書く。手本の問いも同じ形 (手本は英語)
        XCTAssertTrue(llm.prompts[0].user.hasSuffix("[10] Line 10 of the talk.\n\nWrite the titles and the key points in English."),
                      llm.prompts[0].user)
        XCTAssertTrue(Outliner.example.user.hasSuffix("\n\nWrite the titles and the key points in English."))
    }

    func testTheFirstTopicStartsAtTheFirstLine() throws {
        let segs = segments(8)
        let llm = FakeOutlineLLM { _, _ in "[3] Topic\n- Point one [4]\nEND\n" }
        let result = try outline(segs, llm: llm)
        XCTAssertEqual(result.chapters.map(\.start), [segs[0].id])
        // 話題が 1 つ: 全体の要点は聞かずに、その話題の要点
        XCTAssertEqual(llm.prompts.count, 1)
        XCTAssertEqual(result.summary, [Outline.Point(text: "Point one", source: segs[0].id, time: 0)])
    }

    // MARK: 機械で直す

    func testRepeatedAndBackwardTopicsAreDropped() throws {
        let segs = segments(15)
        // [6] の 2 つ目は捨てる。[4] は並べると 1 と 6 の間に入るが、2 行しかないので、前の話題にまとめる
        let llm = FakeOutlineLLM { prompt, _ in
            FakeOutlineLLM.isTopicPrompt(prompt)
                ? "[1] A\n- Point a [2]\n[6] B\n- Point b [7]\n[6] C\n- Point c [8]\n[4] D\n- Point d [5]\nEND\n"
                : "- Sentence one [1]\n- Sentence two [2]\nEND\n"
        }
        let result = try outline(segs, llm: llm)
        XCTAssertEqual(result.chapters.map(\.title), ["A", "B"])
        XCTAssertEqual(result.chapters.map(\.start), [segs[0].id, segs[5].id])
        // まとめた D の要点は、A に足す (2 つまで)
        XCTAssertEqual(result.chapters[0].points.map(\.text), ["Point a", "Point d"])
        XCTAssertEqual(result.chapters[1].points.map(\.text), ["Point b"])
    }

    func testPointsOutsideTheTopicAreDropped() throws {
        let segs = segments(10)
        let llm = FakeOutlineLLM { prompt, _ in
            FakeOutlineLLM.isTopicPrompt(prompt)
                ? "[1] A\n- Says line seven [7]\n- In range [3]\n[6] B\n- Before the topic [5]\n- Bad number [11]\nEND\n"
                : "- Sentence one [1]\n- Sentence two [2]\nEND\n"
        }
        let result = try outline(segs, llm: llm)
        XCTAssertEqual(result.chapters[0].points.map(\.text), ["In range"])
        XCTAssertEqual(result.chapters[1].points, [])
        // 要点の無い話題の全体の要点は、話題の始まりを元にする
        XCTAssertEqual(result.summary[1].source, segs[5].id)
    }

    func testShortTopicsJoinThePreviousTopic() throws {
        let segs = segments(12)
        let llm = FakeOutlineLLM { prompt, _ in
            FakeOutlineLLM.isTopicPrompt(prompt)
                ? "[1] A\n- Point a [2]\n[5] B\n- Point b1 [5]\n- Point b2 [6]\n[7] C\n- Point c [8]\n[12] D\n- Point d [12]\nEND\n"
                : "- Sentence one [1]\n- Sentence two [2]\nEND\n"
        }
        let result = try outline(segs, llm: llm)
        // B (2 行) と D (1 行) は前にまとめる。要点は 2 つまで
        XCTAssertEqual(result.chapters.map(\.title), ["A", "C"])
        XCTAssertEqual(result.chapters[0].points.map(\.text), ["Point a", "Point b1"])
        XCTAssertEqual(result.chapters[1].points.map(\.text), ["Point c", "Point d"])
    }

    func testEmptyAndSymbolOnlyTextsAreDropped() throws {
        let segs = segments(10)
        let llm = FakeOutlineLLM { prompt, _ in
            FakeOutlineLLM.isTopicPrompt(prompt)
                ? "[1] Real\n- ... [2]\n- Kept [3]\n[6] —!?\n- Lost point [7]\nEND\n"
                : "- unused [1]\nEND\n"
        }
        let result = try outline(segs, llm: llm)
        XCTAssertEqual(result.chapters.map(\.title), ["Real"])
        XCTAssertEqual(result.chapters[0].points.map(\.text), ["Kept"])
    }

    // MARK: 読めない答え

    func testAnswerWithoutENDIsUnreadAndAllUnreadThrows() {
        let llm = FakeOutlineLLM { _, _ in "[1] Opening\n- The talk starts [2]\n" }
        var unread = 0
        XCTAssertThrowsError(try outline(segments(10), llm: llm, unread: { unread = $0 })) { error in
            XCTAssertEqual(error as? OutlineError, .unreadable)
        }
        XCTAssertEqual(unread, 1)
        let empty = FakeOutlineLLM { _, _ in "END\n" }
        XCTAssertThrowsError(try outline(segments(10), llm: empty)) { error in
            XCTAssertEqual(error as? OutlineError, .unreadable)
        }
    }

    func testNoTextThrows() {
        let llm = FakeOutlineLLM { _, _ in "END\n" }
        let blank = [TranscriptSegment(start: 0, end: 1, text: "  "), TranscriptSegment(start: 1, end: 2, text: "…")]
        XCTAssertThrowsError(try outline(blank, llm: llm)) { error in
            XCTAssertEqual(error as? OutlineError, .noText)
        }
        XCTAssertTrue(llm.prompts.isEmpty)
    }

    func testUnreadableSummaryFallsBackToTheChapterPoints() throws {
        let llm = FakeOutlineLLM { prompt, _ in
            FakeOutlineLLM.isTopicPrompt(prompt)
                ? "[1] A\n- Point a [2]\n[6] B\n- Point b [7]\nEND\n"
                : "- cut off"
        }
        var unread = 0
        let result = try outline(segments(10), llm: llm, unread: { unread = $0 })
        XCTAssertEqual(unread, 1)
        XCTAssertEqual(result.summary.map(\.text), ["Point a", "Point b"])
    }

    // MARK: 2 つのまとまり

    func testChunksPassThePreviousTitleAndJoinTheLinesBefore() throws {
        // 50 行: 20 行ずつ 3 つのまとまり (1〜20, 21〜40, 41〜50)
        let segs = segments(50)
        var topicCalls = 0
        let llm = FakeOutlineLLM { prompt, _ in
            guard FakeOutlineLLM.isTopicPrompt(prompt) else { return "- Sentence one [1]\n- Sentence two [2]\n- Sentence three [3]\nEND\n" }
            topicCalls += 1
            switch topicCalls {
            case 1: return "[1] First\n- Point a [2]\n[10] Second\n- Point b [11]\n- Point b2 [20]\nEND\n"
            case 2: return "[4] Third\n- Point c [5]\nEND\n"
            default: return "[3] Fourth\n- Point d [4]\nEND\n"
            }
        }
        let result = try outline(segs, llm: llm)
        let topicPrompts = llm.prompts.filter(FakeOutlineLLM.isTopicPrompt)
        XCTAssertEqual(topicPrompts.count, 3)
        XCTAssertFalse(topicPrompts[0].user.contains("The part before"))
        XCTAssertTrue(topicPrompts[1].user.hasPrefix("The part before this one ended with the topic: \"Second\". "), topicPrompts[1].user)
        XCTAssertTrue(topicPrompts[1].user.contains("\n\nLines:\n[1] Line 21 of the talk."), topicPrompts[1].user)
        XCTAssertTrue(topicPrompts[2].user.hasPrefix("The part before this one ended with the topic: \"Third\". "), topicPrompts[2].user)
        // まとまりの 1 つ目の話題の前の行 (21〜23 行目・41〜42 行目) は、前のチャプターの続き
        XCTAssertEqual(result.chapters.map(\.title), ["First", "Second", "Third", "Fourth"])
        XCTAssertEqual(result.chapters.map(\.start), [segs[0].id, segs[9].id, segs[23].id, segs[42].id])
        XCTAssertEqual(result.chapters[1].points.map(\.source), [segs[10].id, segs[19].id])
        XCTAssertEqual(result.chapters[2].points.map(\.source), [segs[24].id])
        XCTAssertEqual(result.chapters[3].points.map(\.source), [segs[43].id])
        // 要点は、どれもチャプターの範囲 (始まり〜次のチャプターの手前) の中
        let starts = result.chapters.map { chapter in segs.firstIndex { $0.id == chapter.start }! }
        for (i, chapter) in result.chapters.enumerated() {
            let end = i + 1 < starts.count ? starts[i + 1] : segs.count
            for point in chapter.points {
                let line = segs.firstIndex { $0.id == point.source }!
                XCTAssertTrue((starts[i]..<end).contains(line), "\(chapter.title): \(point.text)")
            }
        }
        // 4 話題: 全体の要点は 1〜5 行 (答えは 3 行)
        XCTAssertEqual(result.summary.count, 3)
        XCTAssertEqual(llm.prompts.last?.grammar, Outliner.summaryGrammar(topics: 4))
    }

    func testUnreadSecondChunkContinuesThePreviousTopic() throws {
        let segs = segments(50)
        var progress: [Int] = []
        var unread = 0
        let llm = FakeOutlineLLM { prompt, _ in
            guard FakeOutlineLLM.isTopicPrompt(prompt) else { return "- Sentence one [1]\n- Sentence two [2]\nEND\n" }
            if prompt.user.contains("The part before") { return "[2] Cut" }
            return "[1] First\n- Point a [2]\n[10] Second\n- Point b [11]\nEND\n"
        }
        let result = try Outliner.outline(segments: segs, outputLanguage: "en", modelName: "fake", generator: llm,
                                          shouldCancel: { false }, onProgress: { done, _ in progress.append(done) },
                                          onUnread: { unread = $0 })
        XCTAssertEqual(unread, 2)
        XCTAssertEqual(progress, [0, 1, 2, 3])
        XCTAssertEqual(result.chapters.map(\.title), ["First", "Second"])
    }

    // MARK: 中止と失敗

    func testCancelStopsBetweenCalls() {
        var calls = 0
        let llm = FakeOutlineLLM { _, _ in
            calls += 1
            return "[1] First\n- Point a [2]\nEND\n"
        }
        XCTAssertThrowsError(try outline(segments(50), llm: llm, cancel: { calls >= 1 })) { error in
            XCTAssertEqual(error as? LLMError, .cancelled)
        }
        XCTAssertEqual(calls, 1)
        // 呼ぶ前から中止
        let never = FakeOutlineLLM { _, _ in "END\n" }
        XCTAssertThrowsError(try outline(segments(5), llm: never, cancel: { true })) { error in
            XCTAssertEqual(error as? LLMError, .cancelled)
        }
        XCTAssertTrue(never.prompts.isEmpty)
    }

    func testLLMFailureIsThrownAsIs() {
        let llm = FakeOutlineLLM { _, _ in throw LLMError.decodeFailed(-1) }
        XCTAssertThrowsError(try outline(segments(10), llm: llm)) { error in
            XCTAssertEqual(error as? LLMError, .decodeFailed(-1))
        }
    }

    // MARK: 指示文と文法

    func testPromptsNameTheOutputLanguage() throws {
        let llm = FakeOutlineLLM { prompt, _ in
            FakeOutlineLLM.isTopicPrompt(prompt) ? "[1] A\n- Point a [2]\n[6] B\n- Point b [7]\nEND\n" : "- One sentence [1]\n- Two sentence [2]\nEND\n"
        }
        _ = try outline(segments(10), language: "ja", llm: llm)
        XCTAssertTrue(llm.prompts[0].system.contains("Write the titles and the key points in Japanese."), llm.prompts[0].system)
        XCTAssertTrue(llm.prompts[0].user.hasSuffix("\n\nWrite the titles and the key points in Japanese."), llm.prompts[0].user)
        XCTAssertTrue(llm.prompts[1].system.contains("at most five, in Japanese."), llm.prompts[1].system)
        XCTAssertTrue(llm.prompts[0].system.hasSuffix("End with END."))
        XCTAssertTrue(llm.prompts[0].system.contains("this part has at most 2 topics."), llm.prompts[0].system)
        XCTAssertTrue(Outliner.topicSystemPrompt(languageName: "Korean", maxTopics: 3).contains(" in Korean. "))
        XCTAssertTrue(Outliner.topicSystemPrompt(languageName: "Korean", maxTopics: 1).contains("This part gets one topic."))
        // 知らないコードは、訳す先の言語の決まりどおり日本語
        let other = FakeOutlineLLM { _, _ in "[1] A\n- Point a [2]\nEND\n" }
        let result = try outline(segments(5), language: "xx", llm: other)
        XCTAssertTrue(other.prompts[0].system.contains(" in Japanese. "))
        XCTAssertEqual(result.language, "ja")
    }

    func testMaxTopics() {
        // 短い録音 (240 行まで): まとまりの行の数 ÷ 5 の切り上げ (1〜4)
        XCTAssertEqual(Outliner.maxTopics(lines: 1, totalLines: 1), 1)
        XCTAssertEqual(Outliner.maxTopics(lines: 5, totalLines: 5), 1)
        XCTAssertEqual(Outliner.maxTopics(lines: 6, totalLines: 6), 2)
        XCTAssertEqual(Outliner.maxTopics(lines: 8, totalLines: 40), 2)
        XCTAssertEqual(Outliner.maxTopics(lines: 20, totalLines: 240), 4)
        // 中くらい (800 行まで): 2 つまで
        XCTAssertEqual(Outliner.maxTopics(lines: 20, totalLines: 241), 2)
        XCTAssertEqual(Outliner.maxTopics(lines: 4, totalLines: 800), 1)
        XCTAssertEqual(Outliner.maxTopics(lines: 20, totalLines: 800), 2)
        // 長い録音: 1 つ
        XCTAssertEqual(Outliner.maxTopics(lines: 20, totalLines: 801), 1)
        XCTAssertEqual(Outliner.maxTopics(lines: 20, totalLines: 8000), 1)
    }

    func testLongRecordingsGetFewerTopicsPerChunk() throws {
        // 300 行 (中くらい): どのまとまりも、文法と指示文で 2 つまで
        let llm = FakeOutlineLLM { prompt, _ in
            FakeOutlineLLM.isTopicPrompt(prompt) ? "[1] A\n- Point a [2]\nEND\n" : "- One sentence [1]\nEND\n"
        }
        _ = try outline(segments(300), llm: llm)
        let topicPrompts = llm.prompts.filter(FakeOutlineLLM.isTopicPrompt)
        XCTAssertEqual(topicPrompts.count, 15)
        XCTAssertTrue(topicPrompts.allSatisfy { $0.grammar == Outliner.topicGrammar(lines: 20, maxTopics: 2) })
        XCTAssertTrue(topicPrompts.allSatisfy { $0.system.contains("at most 2 topics") })
    }

    func testTopicGrammarShape() throws {
        let g = Outliner.topicGrammar(lines: 3, maxTopics: 2)
        XCTAssertTrue(g.hasPrefix("root ::= g1x2 \"END\\n\"\n"), g)
        XCTAssertTrue(g.contains("g1x2 ::= t1 g2x1? | g2x2"), g)
        XCTAssertTrue(g.contains("g2x1 ::= t2 | g3x1"), g)
        XCTAssertTrue(g.contains("g3x2 ::= t3"), g)
        XCTAssertTrue(g.contains("t2 ::= \"[2] \" title \"\\n\" p2 p2?"), g)
        XCTAssertTrue(g.contains("p2 ::= \"- \" point \" [\" n2 \"]\\n\""), g)
        XCTAssertTrue(g.contains("n2 ::= \"2\" | \"3\""), g)
        XCTAssertTrue(g.contains("title ::= [^\\x5B\\x5D\\r\\n]{2,80}"), g)
        XCTAssertTrue(g.contains("point ::= [^\\x5B\\x5D\\r\\n]{4,120}"), g)
        try assertWellFormed(g)
        try assertWellFormed(Outliner.topicGrammar(lines: 20, maxTopics: 4))
        try assertWellFormed(Outliner.topicGrammar(lines: 1, maxTopics: 1))
    }

    func testSummaryGrammarShape() throws {
        // 1〜min(5, 話題) 行。番号は行ごとに大きくなる (文の後ろの番号の所で分かれる)
        let g = Outliner.summaryGrammar(topics: 3)
        XCTAssertTrue(g.hasPrefix("root ::= s1x3 \"END\\n\"\n"), g)
        XCTAssertTrue(g.contains("s1x3 ::= \"- \" sentence \" [\" ( \"1]\\n\" s2x2? | \"2]\\n\" s3x2? | \"3]\\n\" )"), g)
        XCTAssertTrue(g.contains("s2x1 ::= \"- \" sentence \" [\" ( \"2]\\n\" | \"3]\\n\" )"), g)
        XCTAssertTrue(g.contains("sentence ::= [^\\x5B\\x5D\\r\\n]{4,160}"), g)
        XCTAssertTrue(Outliner.summaryGrammar(topics: 9).hasPrefix("root ::= s1x5 "))
        for n in [1, 2, 3, 7, 12, Outliner.maxSummaryInputChapters] { try assertWellFormed(Outliner.summaryGrammar(topics: n)) }
    }

    func testSummaryLinesMustGoForward() {
        // 番号が前の行より大きくない行と、範囲の外の番号の行は使わない。5 行まで
        let parsed = Outliner.parseSummary("- One [2]\n- Again [2]\n- Back [1]\n- Three [3]\n- Bad [9]\nEND\n", topics: 4)
        XCTAssertEqual(parsed.map(\.text), ["One", "Three"])
        let many = (1...8).map { "- Sentence \($0) [\($0)]" }.joined(separator: "\n") + "\nEND\n"
        XCTAssertEqual(Outliner.parseSummary(many, topics: 8).count, 5)
    }

    private func chapters(_ count: Int) -> [Outline.Chapter] {
        (0..<count).map { i in
            Outline.Chapter(title: "T\(i)", start: UUID(), time: Double(i),
                            points: [Outline.Point(text: "P\(i)", source: UUID(), time: Double(i))])
        }
    }

    func testSummaryInputFitsTheBudgetAndMapsBack() throws {
        let ten = chapters(10)
        // 収まる: 見出しと要点、全部
        let full = try XCTUnwrap(Outliner.summaryInput(ten, fits: { _ in true }))
        XCTAssertEqual(full.chapterIndices, Array(0..<10))
        XCTAssertTrue(full.prompt.contains("[3] T2: P2"), full.prompt)
        // 要点を入れると収まらない: 見出しだけ
        let titles = try XCTUnwrap(Outliner.summaryInput(ten, fits: { !$0.contains(": P") }))
        XCTAssertEqual(titles.chapterIndices, Array(0..<10))
        XCTAssertFalse(titles.prompt.contains("P2"), titles.prompt)
        // 見出しだけでも 4 行までしか収まらない: 3 個おき。問いの番号 k は、chapterIndices[k - 1] のチャプター
        let sparse = try XCTUnwrap(Outliner.summaryInput(ten, fits: { $0.split(separator: "\n").count <= 5 }))
        XCTAssertEqual(sparse.chapterIndices, [0, 3, 6, 9])
        XCTAssertEqual(sparse.prompt, "Outline:\n[1] T0\n[2] T3\n[3] T6\n[4] T9")
        // 何も収まらない
        XCTAssertNil(Outliner.summaryInput(ten, fits: { _ in false }))
        XCTAssertNil(Outliner.summaryInput([], fits: { _ in true }))
        // チャプターが多い時は、はじめから k 個おき (送るのは maxSummaryInputChapters まで)
        let many = try XCTUnwrap(Outliner.summaryInput(chapters(100), fits: { _ in true }))
        XCTAssertEqual(many.chapterIndices, Array(stride(from: 0, to: 100, by: 3)))
        XCTAssertLessThanOrEqual(many.chapterIndices.count, Outliner.maxSummaryInputChapters)
        XCTAssertTrue(many.prompt.contains("[2] T3: P3"), many.prompt)
    }

    func testSummaryOfManyChaptersPointsAtTheRightChapter() throws {
        // 2400 行 (長い録音): 20 行のまとまりごとに 1 話題 → 120 のチャプター。全体の要点は 3 個おき (40 まで) で聞き、番号を元のチャプターへ戻す
        var topicCalls = 0
        let llm = FakeOutlineLLM { prompt, _ in
            guard FakeOutlineLLM.isTopicPrompt(prompt) else { return "- About the second [2]\n- About the fifth [5]\nEND\n" }
            topicCalls += 1
            return "[1] Part \(topicCalls)\n- Point [2]\nEND\n"
        }
        let segs = segments(2400)
        let result = try outline(segs, llm: llm)
        XCTAssertEqual(result.chapters.count, 120)
        XCTAssertTrue(llm.prompts.last!.user.contains("[2] Part 4: Point"), String(llm.prompts.last!.user.prefix(200)))
        XCTAssertEqual(result.summary.map(\.source), [result.chapters[3].start, result.chapters[12].start])
        XCTAssertEqual(result.summary.map(\.time), [result.chapters[3].time, result.chapters[12].time])
    }

    func testFallbackSummarySpreadsOverTheChapters() {
        let twelve = chapters(12)
        let fallback = Outliner.fallbackSummary(twelve)
        // 12 のうち 0, 2, 4, 7, 9 番目 (はじめの 5 つでなく、全体から)
        XCTAssertEqual(fallback.map(\.text), ["P0", "P2", "P4", "P7", "P9"])
        XCTAssertEqual(fallback.map(\.source), [0, 2, 4, 7, 9].map { twelve[$0].start })
        // 要点の無いチャプターは見出し
        let bare = [Outline.Chapter(title: "Only a title", start: UUID(), time: 5, points: [])]
        XCTAssertEqual(Outliner.fallbackSummary(bare).map(\.text), ["Only a title"])
        XCTAssertEqual(Outliner.fallbackSummary([]), [])
    }

    // MARK: 話題の数の下限

    func testMinTopics() {
        // 短い録音 (240 行まで) で、12 行以上のまとまりは 2 つ以上
        XCTAssertEqual(Outliner.minTopics(lines: 20, totalLines: 40), 2)
        XCTAssertEqual(Outliner.minTopics(lines: 12, totalLines: 240), 2)
        XCTAssertEqual(Outliner.minTopics(lines: 11, totalLines: 40), 1)
        XCTAssertEqual(Outliner.minTopics(lines: 8, totalLines: 8), 1)
        // 長い録音の 2 つの段は 1
        XCTAssertEqual(Outliner.minTopics(lines: 20, totalLines: 241), 1)
        XCTAssertEqual(Outliner.minTopics(lines: 20, totalLines: 5000), 1)
    }

    func testTopicGrammarWithAMinimumOfTwo() throws {
        let g = Outliner.topicGrammar(lines: 3, maxTopics: 3, minTopics: 2)
        // 始めは h (2 つ以上)。h は、話題を 1 つ置いたら、続き (g、1 つ以上) を省けない
        XCTAssertTrue(g.hasPrefix("root ::= h1x3 \"END\\n\"\n"), g)
        XCTAssertTrue(g.contains("h1x3 ::= t1 g2x2 | h2x3"), g)
        XCTAssertTrue(g.contains("h2x2 ::= t2 g3x1\n"), g)
        XCTAssertFalse(g.contains("h3x"), g)
        XCTAssertFalse(g.contains("h1x3 ::= t1 g2x2?"), g)
        try assertWellFormed(g)
        try assertWellFormed(Outliner.topicGrammar(lines: 20, maxTopics: 4, minTopics: 2))
        // 下限 1 の時は、これまでと同じ文法
        XCTAssertEqual(Outliner.topicGrammar(lines: 20, maxTopics: 4, minTopics: 1), Outliner.topicGrammar(lines: 20, maxTopics: 4))
        // 1 行しかない・上限が 1 の時は、2 つを求めない
        XCTAssertTrue(Outliner.topicGrammar(lines: 1, maxTopics: 1, minTopics: 2).hasPrefix("root ::= g1x1 "))
    }

    func testFullChunksAskForTwoTopics() throws {
        // 20 行の短い録音: 文法は 2 つ以上、指示文も「two to 4」
        let llm = FakeOutlineLLM { prompt, _ in
            FakeOutlineLLM.isTopicPrompt(prompt) ? "[1] A\n- Point a [2]\n[11] B\n- Point b [12]\nEND\n" : "- One sentence [1]\nEND\n"
        }
        _ = try outline(segments(20), llm: llm)
        XCTAssertEqual(llm.prompts[0].grammar, Outliner.topicGrammar(lines: 20, maxTopics: 4, minTopics: 2))
        XCTAssertTrue(llm.prompts[0].system.contains("this part has two to 4 topics."), llm.prompts[0].system)
    }

    // MARK: まとまりのつなぎ目

    func testSameTopicTitles() {
        XCTAssertTrue(Outliner.isSameTopic("Factory tour details", "Factory tour details"))
        XCTAssertTrue(Outliner.isSameTopic("Factory Tour Details.", "factory  tour details"))
        XCTAssertTrue(Outliner.isSameTopic("海事ギャラリーの解説", "海事ギャラリーの解説"))
        XCTAssertTrue(Outliner.isSameTopic("ＡＢＣの話", "ABCの話。"))
        // 少しだけ違う (長い方の 2 割以内)
        XCTAssertTrue(Outliner.isSameTopic("Factory tour details", "Factory tour detail"))
        XCTAssertTrue(Outliner.isSameTopic("工場見学について説明します", "工場見学について説明しました"))
        // 長さが大きく違う (片方が、もう片方の一部) のは、2 割を超えるので別に見る
        XCTAssertFalse(Outliner.isSameTopic("工場見学について説明します", "工場見学について"))
        // 数字だけが違うのは、別の話題
        XCTAssertFalse(Outliner.isSameTopic("Part 1", "Part 2"))
        XCTAssertFalse(Outliner.isSameTopic("第一部の話", "第二部の話"))
        // 違う話題
        XCTAssertFalse(Outliner.isSameTopic("Factory tour details", "Working hours and rules"))
        XCTAssertFalse(Outliner.isSameTopic("会社の概要", "品質について"))
        XCTAssertFalse(Outliner.isSameTopic("Maritime gallery", "Portrait gallery"))
        XCTAssertFalse(Outliner.isSameTopic("", ""))
    }

    func testJoinChunkMergesTheSameTopicAtTheSeam() {
        let previous = [Outliner.RawTopic(start: 0, title: "Opening", points: [.init(text: "a", line: 1)]),
                        Outliner.RawTopic(start: 15, title: "Factory tour details",
                                          points: [.init(text: "b", line: 16), .init(text: "c", line: 17)])]
        let new = [Outliner.RawTopic(start: 20, title: "Factory tour details.",
                                     points: [.init(text: "d", line: 20), .init(text: "e", line: 21)]),
                   Outliner.RawTopic(start: 27, title: "Working hours", points: [.init(text: "f", line: 28)])]
        let joined = Outliner.joinChunk(new, to: previous)
        // 同じ話題の始まり (20) は捨て、要点は前の話題へ (行の順に 3 つまで)
        XCTAssertEqual(joined.map(\.start), [0, 15, 27])
        XCTAssertEqual(joined[1].points.map(\.text), ["b", "c", "d"])
        XCTAssertEqual(joined[2].points.map(\.text), ["f"])
        // 要点は、どれもチャプターの範囲の中 (15..<27)
        XCTAssertTrue(joined[1].points.allSatisfy { (15..<27).contains($0.line) })
        // 違う見出しは、そのまま新しいチャプター
        var other = new
        other[0].title = "Safety rules"
        XCTAssertEqual(Outliner.joinChunk(other, to: previous).map(\.start), [0, 15, 20, 27])
        // まとまりの 2 つ目の話題が同じ見出しでも、まとめない (つなぎ目だけを見る)
        let inside = [Outliner.RawTopic(start: 20, title: "Lunch", points: []),
                      Outliner.RawTopic(start: 25, title: "Factory tour details", points: [])]
        XCTAssertEqual(Outliner.joinChunk(inside, to: previous).map(\.start), [0, 15, 20, 25])
        // 前の話題が無い (1 つ目のまとまり) 時は、そのまま
        XCTAssertEqual(Outliner.joinChunk(new, to: []).map(\.start), [20, 27])
    }

    func testSeamMergeKeepsTheSummaryOnTheRightChapters() throws {
        // 40 行 → 20 行ずつ 2 つのまとまり。2 つ目の 1 つ目の話題は、前の最後の話題の続き (同じ見出し)
        var topicCalls = 0
        let llm = FakeOutlineLLM { prompt, _ in
            guard FakeOutlineLLM.isTopicPrompt(prompt) else { return "- About tour [2]\n- About rules [3]\nEND\n" }
            topicCalls += 1
            if topicCalls == 1 { return "[1] Opening\n- Point a [2]\n[10] Factory tour\n- Point b [11]\nEND\n" }
            return "[1] Factory tour\n- Point c [2]\n[8] Working rules\n- Point d [9]\n- Point e [12]\nEND\n"
        }
        let segs = segments(40)
        let result = try outline(segs, llm: llm)
        XCTAssertEqual(result.chapters.map(\.title), ["Opening", "Factory tour", "Working rules"])
        XCTAssertEqual(result.chapters.map(\.start), [segs[0].id, segs[9].id, segs[27].id])
        XCTAssertEqual(result.chapters[1].points.map(\.source), [segs[10].id, segs[21].id])
        XCTAssertEqual(result.chapters[2].points.map(\.source), [segs[28].id, segs[31].id])
        // 全体の要点の番号は、まとめた後のチャプターの番号
        XCTAssertTrue(llm.prompts.last!.user.contains("[2] Factory tour: Point b; Point c"), llm.prompts.last!.user)
        XCTAssertTrue(llm.prompts.last!.user.contains("[3] Working rules"), llm.prompts.last!.user)
        XCTAssertEqual(result.summary.map(\.source), [segs[9].id, segs[27].id])
    }

    /// GBNF の形: どの行も `名前 ::= 中身`、名前は 1 度だけ、中身で使う名前はどれも決めてあり、root が在る。
    /// 文字列 ("…") と文字の組 ([…]) の中は、名前として見ない
    private func assertWellFormed(_ grammar: String, file: StaticString = #filePath, line: UInt = #line) throws {
        var defined: [String] = []
        var used: Set<String> = []
        for row in grammar.split(separator: "\n") {
            let parts = row.components(separatedBy: " ::= ")
            XCTAssertEqual(parts.count, 2, "not a rule: \(row)", file: file, line: line)
            guard parts.count == 2 else { continue }
            defined.append(parts[0])
            var body = parts[1]
            body = body.replacingOccurrences(of: #""(?:[^"\\]|\\.)*""#, with: " ", options: .regularExpression)
            body = body.replacingOccurrences(of: #"\[(?:[^\]\\]|\\.)*\]"#, with: " ", options: .regularExpression)
            body = body.replacingOccurrences(of: #"\{\d+,\d+\}"#, with: " ", options: .regularExpression)
            for token in body.split(whereSeparator: { " |?*+()".contains($0) }) {
                XCTAssertNotNil(token.range(of: #"^[a-z][a-z0-9]*$"#, options: .regularExpression),
                                "unexpected token \(token) in \(row)", file: file, line: line)
                used.insert(String(token))
            }
        }
        XCTAssertEqual(defined.count, Set(defined).count, "a rule is defined twice", file: file, line: line)
        XCTAssertTrue(defined.contains("root"), file: file, line: line)
        XCTAssertEqual(used.subtracting(defined), [], "rules used but not defined", file: file, line: line)
    }

    // MARK: 上限と書き出し

    func testClippedCutsLongValues() {
        let id = UUID()
        let point = Outline.Point(text: String(repeating: "あ", count: 1000), source: id, time: 1)
        let chapter = Outline.Chapter(title: String(repeating: "見", count: 500), start: id, time: 0,
                                      points: Array(repeating: point, count: 9))
        let big = Outline(language: "ja", model: "m", date: Date(timeIntervalSince1970: 0),
                          summary: Array(repeating: point, count: 20), chapters: Array(repeating: chapter, count: 600))
        let cut = big.clipped()
        XCTAssertEqual(cut.summary.count, Outline.maxSummaryPoints)
        XCTAssertEqual(cut.chapters.count, Outline.maxChapters)
        XCTAssertEqual(cut.chapters[0].title.count, Outline.maxTitleLength)
        XCTAssertEqual(cut.chapters[0].points.count, Outline.maxPointsPerChapter)
        XCTAssertEqual(cut.chapters[0].points[0].text.count, Outline.maxPointLength)
        XCTAssertEqual(cut.summary[0].text.count, Outline.maxPointLength)
        XCTAssertEqual(cut.clipped(), cut)
    }

    func testMarkdown() {
        L10n.language = .ja
        defer { L10n.language = .en }
        let a = UUID(), b = UUID()
        let outline = Outline(language: "ja", model: "m", date: Date(timeIntervalSince1970: 0),
                              summary: [Outline.Point(text: "全体の要点", source: a, time: 65)],
                              chapters: [Outline.Chapter(title: "見出し\n2 行", start: b, time: 3725,
                                                         points: [Outline.Point(text: "要点", source: a, time: 3730)])])
        XCTAssertEqual(outline.markdown(title: "講演.m4a"), """
            # 講演.m4a

            ## 要点
            - 全体の要点 (01:05)

            ## チャプター

            ### 1:02:05 見出し 2 行
            - 要点 (1:02:10)

            """)
    }
}
