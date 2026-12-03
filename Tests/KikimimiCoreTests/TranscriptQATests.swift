import Foundation
import XCTest
@testable import KikimimiCore

/// 質問の試験の偽の LLM。問いを見て、answer が返す文を答える (問いは prompts に残す)
final class FakeQALLM: TextGenerating, @unchecked Sendable {
    var prompts: [LLMPrompt] = []
    let answer: (LLMPrompt, Int) throws -> String
    var context = 8192

    init(answer: @escaping (LLMPrompt, Int) throws -> String) {
        self.answer = answer
    }

    var contextLength: Int { context }
    func tokenCount(_ text: String) -> Int { text.utf8.count / 3 + 1 }

    func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String {
        prompts.append(prompt)
        return try answer(prompt, prompts.count - 1)
    }

    /// まとめの問いか
    static func isCombine(_ prompt: LLMPrompt) -> Bool { prompt.user.hasPrefix("Notes:\n") }
}

/// 文字起こしへの質問 (`TranscriptQA`): まとまりの分け方・まとめ・答えの読み方・文法・上限・言語・Markdown
final class TranscriptQATests: XCTestCase {
    /// n 行の区間 (3 秒ずつ)
    private func segments(_ count: Int) -> [TranscriptSegment] {
        (0..<count).map { TranscriptSegment(start: Double($0) * 3, end: Double($0) * 3 + 3, text: "Line \($0 + 1) of the talk.") }
    }

    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func ask(_ segments: [TranscriptSegment], question: String = "Why?", llm: FakeQALLM,
                     cancel: @escaping () -> Bool = { false },
                     finishEarly: @escaping () -> Bool = { false },
                     progress: ((Int, Int) -> Void)? = nil,
                     found: (([TranscriptAnswer.Point]) -> Void)? = nil) throws -> TranscriptAnswer {
        try TranscriptQA.ask(question: question, segments: segments, modelName: "fake", generator: llm,
                             shouldCancel: cancel, shouldFinishEarly: finishEarly, onProgress: progress ?? { _, _ in },
                             onFound: found ?? { _ in }, date: date)
    }

    /// まとまりの問いの行の数 (「[k] 」で始まる行)
    private func lineCount(_ prompt: LLMPrompt) -> Int {
        prompt.user.split(separator: "\n").filter { $0.hasPrefix("[") }.count
    }

    // MARK: まとまり 1 つ

    func testOneChunkAnswerIsUsedAsIs() throws {
        let segs = segments(10)
        let llm = FakeQALLM { _, _ in "- The talk starts [2]\n- The main idea [5, 6]\nEND\n" }
        var steps: [[Int]] = []
        let answer = try ask(segs, llm: llm, progress: { steps.append([$0, $1]) })
        XCTAssertEqual(llm.prompts.count, 1)
        XCTAssertEqual(answer.question, "Why?")
        XCTAssertEqual(answer.points.map(\.text), ["The talk starts", "The main idea"])
        XCTAssertEqual(answer.points[0].sources, [TranscriptAnswer.Source(id: segs[1].id, time: 3)])
        XCTAssertEqual(answer.points[1].sources.map(\.id), [segs[4].id, segs[5].id])
        XCTAssertEqual(answer.model, "fake")
        XCTAssertEqual(answer.date, date)
        XCTAssertEqual(answer.unread, 0)
        XCTAssertEqual(steps, [[0, 1], [1, 1]])
        // 問いの形: 行、質問、書く言語 (最後の行)。手本は 2 組 (答えの在る物と NONE)。文法は行の数で縛る
        let prompt = llm.prompts[0]
        XCTAssertTrue(prompt.user.hasPrefix("Lines:\n[1] Line 1 of the talk.\n"), prompt.user)
        XCTAssertTrue(prompt.user.hasSuffix("[10] Line 10 of the talk.\n\nQuestion: Why?\n\n"
                                            + "Write the points in the same language as the question."), prompt.user)
        XCTAssertEqual(prompt.examples, TranscriptQA.examples)
        XCTAssertEqual(prompt.examples.count, 2)
        XCTAssertTrue(prompt.examples[0].assistant.hasPrefix("- "))
        XCTAssertEqual(prompt.examples[1].assistant, "NONE\nEND\n")
        XCTAssertEqual(prompt.grammar, TranscriptQA.chunkGrammar(lines: 10))
        XCTAssertEqual(prompt.maxTokens, 600)
    }

    func testAllNoneGivesNotFoundWithoutCombining() throws {
        let segs = segments(400)
        let llm = FakeQALLM { _, _ in "NONE\nEND\n" }
        let answer = try ask(segs, llm: llm)
        XCTAssertTrue(answer.isNotFound)
        XCTAssertEqual(answer.unread, 0)
        XCTAssertEqual(llm.prompts.count, 4, "400 lines in chunks of 120: 4 calls and no combining")
        XCTAssertFalse(llm.prompts.contains { FakeQALLM.isCombine($0) })
    }

    // MARK: まとまりが複数

    func testFewNotesFromSeveralChunksAreUsedWithoutCombining() throws {
        let segs = segments(300)
        // 1 つ目と 3 つ目のまとまりにだけ答えが在る (合わせて 3 つ)
        let llm = FakeQALLM { _, k in
            switch k {
            case 0: return "- First note [3]\n- Second note [4]\nEND\n"
            case 2: return "- Third note [1, 2]\nEND\n"
            default: return "NONE\nEND\n"
            }
        }
        var steps: [[Int]] = []
        let answer = try ask(segs, llm: llm, progress: { steps.append([$0, $1]) })
        XCTAssertEqual(llm.prompts.count, 3)
        XCTAssertEqual(llm.prompts.map(lineCount), [120, 120, 60])
        XCTAssertEqual(answer.points.map(\.text), ["First note", "Second note", "Third note"])
        // 3 つ目のまとまりの 1・2 行目は、録音の 241・242 行目
        XCTAssertEqual(answer.points[2].sources.map(\.id), [segs[240].id, segs[241].id])
        XCTAssertEqual(steps, [[0, 3], [1, 3], [2, 3], [3, 3]])
    }

    func testManyNotesAreCombinedOnce() throws {
        let segs = segments(360)
        // 3 つのまとまりから 3 つずつ (9 つ)。まとめは、メモ 1・2 と、メモ 9 を使う
        let llm = FakeQALLM { prompt, k in
            if FakeQALLM.isCombine(prompt) { return "- Combined one [1, 2]\n- Combined two [9]\nEND\n" }
            return "- Note \(k)a [1]\n- Note \(k)b [2]\n- Note \(k)c [3]\nEND\n"
        }
        var steps: [[Int]] = []
        let answer = try ask(segs, llm: llm, progress: { steps.append([$0, $1]) })
        XCTAssertEqual(llm.prompts.count, 4, "3 chunks and one combining call")
        let combine = try XCTUnwrap(llm.prompts.last)
        XCTAssertTrue(FakeQALLM.isCombine(combine))
        XCTAssertTrue(combine.user.contains("[1] Note 0a\n[2] Note 0b\n[3] Note 0c\n[4] Note 1a"), combine.user)
        XCTAssertTrue(combine.user.hasSuffix("Question: Why?\n\nWrite the points in the same language as the question."))
        XCTAssertEqual(combine.grammar, TranscriptQA.combineGrammar(notes: 9))
        XCTAssertEqual(answer.points.map(\.text), ["Combined one", "Combined two"])
        // メモの番号を、元の行に戻す (メモ 1・2 は 1・2 行目、メモ 9 は 3 つ目のまとまりの 3 行目 = 243 行目)
        XCTAssertEqual(answer.points[0].sources.map(\.id), [segs[0].id, segs[1].id])
        XCTAssertEqual(answer.points[1].sources.map(\.id), [segs[242].id])
        // まとめを聞く時は、数を 1 つ足す
        XCTAssertEqual(steps, [[0, 3], [1, 3], [2, 3], [3, 3], [3, 4], [4, 4]])
    }

    func testCombinedSourcesHaveNoDuplicatesAndAtMostFour() throws {
        let segs = segments(240)
        let llm = FakeQALLM { prompt, k in
            if FakeQALLM.isCombine(prompt) { return "- All of it [1, 2, 3]\n- Again [1, 1]\nEND\n" }
            return (1...4).map { "- Note \(k)-\($0) [\($0), \($0 + 1)]\n" }.joined() + "END\n"
        }
        let answer = try ask(segs, llm: llm)
        XCTAssertEqual(llm.prompts.count, 3)
        // メモ 1〜3 の行: 1,2 / 2,3 / 3,4 → 重ねずに 4 つまで
        XCTAssertEqual(answer.points[0].sources.map(\.id), [segs[0].id, segs[1].id, segs[2].id, segs[3].id])
        XCTAssertEqual(answer.points[1].sources.map(\.id), [segs[0].id, segs[1].id])
    }

    func testCombiningThatCannotBeReadFallsBackToEvenlyPickedNotes() throws {
        let segs = segments(360)
        let llm = FakeQALLM { prompt, k in
            if FakeQALLM.isCombine(prompt) { return "- cut off" }
            return "- Note \(k)a [1]\n- Note \(k)b [2]\n- Note \(k)c [3]\nEND\n"
        }
        let answer = try ask(segs, llm: llm)
        XCTAssertEqual(answer.points.count, TranscriptAnswer.maxPoints)
        XCTAssertEqual(answer.points.first?.text, "Note 0a")
        XCTAssertEqual(answer.unread, 0, "every line was read")
    }

    func testNotesThatDoNotFitAreReducedEvenlyPerChunk() throws {
        // 小さい文脈: 全部のメモは入らない。まとまりごとに同じ数へ減らす (減らしても、読めなかった行には数えない)
        let segs = segments(600)
        let long = String(repeating: "word ", count: 150)
        let llm = FakeQALLM { prompt, k in
            if FakeQALLM.isCombine(prompt) { return "- Short [1]\nEND\n" }
            return (1...4).map { "- \(long)\(k)-\($0) [\($0)]\n" }.joined() + "END\n"
        }
        llm.context = 5200
        let answer = try ask(segs, llm: llm)
        let combine = try XCTUnwrap(llm.prompts.last)
        XCTAssertTrue(FakeQALLM.isCombine(combine))
        let notes = combine.user.split(separator: "\n").filter { $0.hasPrefix("[") }
        // 20 のメモは入らないが、まとまりごとに 3 つずつ (15) なら入る。どのまとまり (0〜4) からも、はじめの 3 つ
        let perChunk = (0..<5).map { k in notes.filter { $0.contains(" \(k)-") }.count }
        XCTAssertEqual(perChunk, [3, 3, 3, 3, 3])
        XCTAssertFalse(notes.contains { $0.hasSuffix("-4") })
        XCTAssertEqual(answer.unread, 0)
        XCTAssertEqual(answer.points.map(\.text), ["Short"])
    }

    // MARK: 失敗・中止

    func testAChunkThatCannotBeReadIsCountedAsUnreadLines() throws {
        let segs = segments(300)
        let llm = FakeQALLM { _, k in k == 1 ? "- cut off before the end [2]" : "- Note \(k) [1]\nEND\n" }
        let answer = try ask(segs, llm: llm)
        XCTAssertEqual(answer.unread, 120, "the second chunk had 120 lines")
        XCTAssertEqual(answer.points.map(\.text), ["Note 0", "Note 2"])
    }

    func testEveryChunkUnreadableThrows() {
        let llm = FakeQALLM { _, _ in "garbage" }
        XCTAssertThrowsError(try ask(segments(300), llm: llm)) { error in
            XCTAssertEqual(error as? TranscriptQAError, .unreadable)
        }
        XCTAssertEqual(llm.prompts.count, 3)
    }

    func testLLMFailureIsThrown() {
        let llm = FakeQALLM { _, _ in throw LLMError.decodeFailed(-1) }
        XCTAssertThrowsError(try ask(segments(10), llm: llm)) { error in
            XCTAssertEqual(error as? LLMError, .decodeFailed(-1))
        }
    }

    func testCancelStopsBetweenCalls() {
        var calls = 0
        let llm = FakeQALLM { _, _ in calls += 1; return "- Note [1]\nEND\n" }
        XCTAssertThrowsError(try ask(segments(360), llm: llm, cancel: { calls >= 1 })) { error in
            XCTAssertEqual(error as? LLMError, .cancelled)
        }
        XCTAssertEqual(calls, 1)
        // 始める前に中止
        let idle = FakeQALLM { _, _ in "NONE\nEND\n" }
        XCTAssertThrowsError(try ask(segments(10), llm: idle, cancel: { true })) { error in
            XCTAssertEqual(error as? LLMError, .cancelled)
        }
        XCTAssertTrue(idle.prompts.isEmpty)
    }

    func testEmptyQuestionAndNoText() {
        let llm = FakeQALLM { _, _ in "NONE\nEND\n" }
        XCTAssertThrowsError(try ask(segments(5), question: " \n\t ", llm: llm)) { error in
            XCTAssertEqual(error as? TranscriptQAError, .noQuestion)
        }
        let symbols = [TranscriptSegment(start: 0, end: 1, text: "…"), TranscriptSegment(start: 1, end: 2, text: "  ")]
        XCTAssertThrowsError(try ask(symbols, llm: llm)) { error in
            XCTAssertEqual(error as? TranscriptQAError, .noText)
        }
        XCTAssertTrue(llm.prompts.isEmpty)
    }

    // MARK: 機械で直す

    func testOutOfRangeNumbersAndEmptyPointsAreDropped() throws {
        let segs = segments(5)
        let llm = FakeQALLM { _, _ in
            "- Beyond the lines [9]\n- Half good [2, 7]\n- [3]\n- No number\n- Same text [1]\n- same  text [4]\n- Zero [0]\nEND\n"
        }
        let answer = try ask(segs, llm: llm)
        // 要点は文字起こしの順 (根拠のいちばん前の行の順)
        XCTAssertEqual(answer.points.map(\.text), ["Same text", "Half good"])
        XCTAssertEqual(answer.points[1].sources.map(\.id), [segs[1].id])
        // 同じ文の要点は 1 つにまとめ、根拠の行を合わせる
        XCTAssertEqual(answer.points[0].sources.map(\.id), [segs[0].id, segs[3].id])
    }

    func testMoreThanFourPointsInAChunkAreCut() throws {
        let llm = FakeQALLM { _, _ in (1...5).map { "- Point \($0) [\($0)]\n" }.joined() + "END\n" }
        let answer = try ask(segments(5), llm: llm)
        XCTAssertEqual(answer.points.map(\.text), ["Point 1", "Point 2", "Point 3", "Point 4"])
    }

    // MARK: 文法

    func testChunkGrammarIsASmallChoiceOfLineNumbers() {
        let grammar = TranscriptQA.chunkGrammar(lines: 3)
        XCTAssertTrue(grammar.contains("n ::= \"1\" | \"2\" | \"3\""), grammar)
        XCTAssertTrue(grammar.contains("root ::= (p p? p? p? | \"NONE\\n\") \"END\\n\""), grammar)
        XCTAssertTrue(grammar.contains("p ::= \"- \" text \" [\" n (\", \" n)? \"]\\n\""), grammar)
        // 行の数に比例する大きさ (行 × 数の組の規則は作らない)
        let big = TranscriptQA.chunkGrammar(lines: 120)
        XCTAssertEqual(big.split(separator: "\n").count, 4)
        XCTAssertTrue(big.contains("| \"120\"\n"))
        XCTAssertLessThan(big.utf8.count, 1500)
        let combine = TranscriptQA.combineGrammar(notes: 9)
        XCTAssertTrue(combine.contains("root ::= p p? p? p? p? p? \"END\\n\""), combine)
        XCTAssertTrue(combine.contains("n ::= \"1\" | \"2\" | \"3\" | \"4\" | \"5\" | \"6\" | \"7\" | \"8\" | \"9\""), combine)
        XCTAssertFalse(combine.contains("NONE"))
    }

    // MARK: 上限

    func testClippedCutsEveryLimit() {
        let source = TranscriptAnswer.Source(id: UUID(), time: 1)
        let answer = TranscriptAnswer(question: String(repeating: "問", count: 900),
                                      points: Array(repeating: TranscriptAnswer.Point(text: String(repeating: "あ", count: 999),
                                                                                       sources: Array(repeating: source, count: 9)),
                                                    count: 10),
                                      model: String(repeating: "m", count: 500), date: date, unread: -3)
        let clipped = answer.clipped()
        XCTAssertEqual(clipped.question.count, TranscriptAnswer.maxQuestionLength)
        XCTAssertEqual(clipped.points.count, TranscriptAnswer.maxPoints)
        XCTAssertEqual(clipped.points[0].text.count, TranscriptAnswer.maxPointLength)
        XCTAssertEqual(clipped.points[0].sources.count, TranscriptAnswer.maxSourcesPerPoint)
        XCTAssertEqual(clipped.model.count, 200)
        XCTAssertEqual(clipped.unread, 0)
        XCTAssertEqual(clipped.id, answer.id)
        let list = (0..<35).map { TranscriptAnswer(question: "Q\($0)", points: [], model: "m", date: date) }
        let kept = TranscriptAnswer.clipped(list)
        XCTAssertEqual(kept.count, TranscriptAnswer.maxAnswers)
        XCTAssertEqual(kept.first?.question, "Q5", "the oldest answers are dropped")
        XCTAssertEqual(kept.last?.question, "Q34")
        XCTAssertEqual([TranscriptAnswer.maxQuestionLength, TranscriptAnswer.maxPoints, TranscriptAnswer.maxPointLength,
                        TranscriptAnswer.maxSourcesPerPoint, TranscriptAnswer.maxAnswers], [500, 6, 300, 4, 30])
    }

    func testQuestionIsTidied() {
        XCTAssertEqual(TranscriptQA.tidyQuestion("  What\n\nis\tit?\u{0007}  "), "What is it?")
        XCTAssertEqual(TranscriptQA.tidyQuestion("\u{200B}何の\u{202E}話?"), "何の話?")
        XCTAssertEqual(TranscriptQA.tidyQuestion(String(repeating: "a", count: 600)).count, 500)
    }

    func testALongQuestionIsCutAndStillAsked() throws {
        let llm = FakeQALLM { _, _ in "NONE\nEND\n" }
        let question = String(repeating: "長い質問です。", count: 400)
        let answer = try ask(segments(120), question: question, llm: llm)
        XCTAssertEqual(answer.question.count, TranscriptAnswer.maxQuestionLength)
        XCTAssertEqual(llm.prompts.count, 1)
        XCTAssertTrue(llm.prompts[0].user.contains("Question: " + answer.question + "\n\n"))
    }

    func testPromptTooLongWhenTheContextIsTiny() {
        let llm = FakeQALLM { _, _ in "NONE\nEND\n" }
        llm.context = 1000
        XCTAssertThrowsError(try ask(segments(120), llm: llm)) { error in
            guard case LLMError.promptTooLong = error else { return XCTFail("\(error)") }
        }
        XCTAssertTrue(llm.prompts.isEmpty)
    }

    // MARK: 言語

    func testAnswerLanguage() {
        XCTAssertEqual(TranscriptQA.answerLanguageName(for: "工場の見学はいつですか"), "Japanese")
        XCTAssertEqual(TranscriptQA.answerLanguageName(for: "カメラ?"), "Japanese")
        XCTAssertEqual(TranscriptQA.answerLanguageName(for: "견학은 언제입니까?"), "Korean")
        XCTAssertEqual(TranscriptQA.answerLanguageName(for: "ทัศนศึกษาเมื่อไร"), "Thai")
        XCTAssertEqual(TranscriptQA.answerLanguageName(for: "Когда экскурсия?"), "Russian")
        XCTAssertEqual(TranscriptQA.answerLanguageName(for: "参观是什么时候"), "Chinese")
        XCTAssertNil(TranscriptQA.answerLanguageName(for: "When is the factory tour?"))
        XCTAssertNil(TranscriptQA.answerLanguageName(for: "¿Cuándo es la visita?"))
        XCTAssertNil(TranscriptQA.answerLanguageName(for: "123?"))
        // 書く言語の行は、問いの最後
        let llm = FakeQALLM { _, _ in "NONE\nEND\n" }
        _ = try? ask(segments(3), question: "見学はいつ?", llm: llm)
        XCTAssertTrue(llm.prompts.first?.user.hasSuffix("Question: 見学はいつ?\n\nWrite the points in Japanese.") ?? false)
    }

    // MARK: Markdown

    func testMarkdown() {
        let answers = [
            TranscriptAnswer(question: "When\nis it?", points: [
                TranscriptAnswer.Point(text: "At nine", sources: [TranscriptAnswer.Source(id: UUID(), time: 65),
                                                                  TranscriptAnswer.Source(id: UUID(), time: 3600)]),
                TranscriptAnswer.Point(text: "On Monday", sources: [])
            ], model: "m", date: date, unread: 2),
            TranscriptAnswer(question: "Who?", points: [], model: "m", date: date)
        ]
        let text = TranscriptAnswer.markdown(title: "Talk", answers: answers)
        XCTAssertEqual(text, [
            "# Talk", "",
            "## When is it?",
            "- At nine [\(TimeFormat.short(65))] [\(TimeFormat.short(3600))]",
            "- On Monday",
            "_" + LPlural(2, one: "%d line could not be read.", other: "%d lines could not be read.") + "_",
            "",
            "## Who?",
            L("The transcript does not seem to say."),
            ""
        ].joined(separator: "\n"))
        XCTAssertTrue(text.contains("[01:05]"), text)
    }

    // MARK: 読む順

    func testReadingOrderPutsChunksWithTheQuestionWordsFirst() {
        let texts = [["The bus leaves the station."], ["Lunch is at noon."], ["The factory tour starts at nine."], ["Bring a hat."]]
        let chunks = [[0], [1], [2], [3]]
        XCTAssertEqual(TranscriptQA.readingOrder(chunks: chunks, lineTexts: texts, question: "When does the factory tour start?").first, 2)
        // 点が同じ (どれも重ならない) まとまりは、元の順
        XCTAssertEqual(TranscriptQA.readingOrder(chunks: chunks, lineTexts: texts, question: "Xyz?"), [0, 1, 2, 3])
        // 質問と文字起こしの言語が違う: どれも 0 点で、元の順
        XCTAssertEqual(TranscriptQA.readingOrder(chunks: chunks, lineTexts: texts, question: "工場の見学はいつですか?"), [0, 1, 2, 3])
        // 訳も見る (原文は英語、訳が日本語)
        let translated = [["The bus leaves."], ["Lunch is at noon.", "昼食は正午です。"], ["The tour starts at nine.", "工場の見学は九時からです。"]]
        XCTAssertEqual(TranscriptQA.readingOrder(chunks: [[0], [1], [2]], lineTexts: translated, question: "工場の見学はいつですか?"),
                       [2, 0, 1])
        // まとまりの点は、中の行の最大
        XCTAssertEqual(TranscriptQA.readingOrder(chunks: [[0, 1], [2, 3]], lineTexts: texts, question: "factory tour"), [1, 0])
    }

    func testChunksAreReadInOrderOfClosenessButPointsStayInTranscriptOrder() throws {
        var segs = segments(300)
        segs[250].text = "The factory tour starts at nine."
        let llm = FakeQALLM { _, k in "- Note \(k) [1]\nEND\n" }
        var found: [[String]] = []
        let answer = try ask(segs, question: "When does the factory tour start?", llm: llm,
                             found: { found.append($0.map(\.text)) })
        XCTAssertEqual(llm.prompts.count, 3)
        XCTAssertTrue(llm.prompts[0].user.contains("The factory tour starts at nine."), "the chunk with the question's words is read first")
        // 要点は文字起こしの順 (3 つ目のまとまりの要点が、最初に読まれても最後)
        XCTAssertEqual(answer.points.map(\.text), ["Note 1", "Note 2", "Note 0"])
        XCTAssertEqual(answer.points.map { $0.sources[0].id }, [segs[0].id, segs[120].id, segs[240].id])
        // 途中の要点: まとまりを読むたびに 1 回、そこまでの要点を文字起こしの順で
        XCTAssertEqual(found, [["Note 0"], ["Note 1", "Note 0"], ["Note 1", "Note 2", "Note 0"]])
        XCTAssertFalse(answer.partial)
    }

    // MARK: 早く終える

    func testFinishingEarlyKeepsThePointsFoundSoFar() throws {
        let segs = segments(300)
        var stop = false
        // 2 つ目の生成の間に「止める」: そのまとまりの答えは使わない
        let llm = FakeQALLM { _, k in
            if k == 1 { stop = true }
            return "- Note \(k) [2]\nEND\n"
        }
        let answer = try ask(segs, llm: llm, finishEarly: { stop })
        XCTAssertEqual(llm.prompts.count, 2)
        XCTAssertTrue(answer.partial)
        XCTAssertEqual(answer.points.map(\.text), ["Note 0"])
        XCTAssertEqual(answer.unread, 180, "the second and third chunks (120 + 60 lines) were not read")
        XCTAssertTrue(answer.markdownLines().contains("_" + LPlural(180, one: "This answer was stopped partway. Lines not read: %d.",
                                                                     other: "This answer was stopped partway. Lines not read: %d.") + "_"))
    }

    func testFinishingEarlyWithSevenOrMorePointsPicksSixWithoutCombining() throws {
        let segs = segments(360)
        var stop = false
        let llm = FakeQALLM { _, k in
            if k == 2 { stop = true }
            return (1...4).map { "- Note \(k)-\($0) [\($0)]\n" }.joined() + "END\n"
        }
        let answer = try ask(segs, llm: llm, finishEarly: { stop })
        XCTAssertEqual(llm.prompts.count, 3)
        XCTAssertFalse(llm.prompts.contains { FakeQALLM.isCombine($0) }, "no combining when stopped")
        XCTAssertTrue(answer.partial)
        XCTAssertEqual(answer.points.count, TranscriptAnswer.maxPoints)
        XCTAssertEqual(answer.points.first?.text, "Note 0-1")
        XCTAssertEqual(answer.unread, 120)
    }

    func testFinishingEarlyWithNoPointsIsACancel() {
        var stop = false
        let llm = FakeQALLM { _, k in
            if k == 1 { stop = true }
            return "NONE\nEND\n"
        }
        XCTAssertThrowsError(try ask(segments(300), llm: llm, finishEarly: { stop })) { error in
            XCTAssertEqual(error as? LLMError, .cancelled)
        }
        let idle = FakeQALLM { _, _ in "- Note [1]\nEND\n" }
        XCTAssertThrowsError(try ask(segments(10), llm: idle, finishEarly: { true })) { error in
            XCTAssertEqual(error as? LLMError, .cancelled)
        }
        XCTAssertTrue(idle.prompts.isEmpty)
    }

    func testFinishingEarlyDuringAGenerationThatIsCancelled() throws {
        var stop = false
        // 本物のエンジンと同じく、生成の最中の取り消しで LLMError.cancelled を投げる
        let llm = FakeQALLM { _, k in
            if k == 1 { stop = true; throw LLMError.cancelled }
            return "- Note \(k) [1]\nEND\n"
        }
        let answer = try ask(segments(300), llm: llm, finishEarly: { stop })
        XCTAssertTrue(answer.partial)
        XCTAssertEqual(answer.points.map(\.text), ["Note 0"])
        XCTAssertEqual(answer.unread, 180)
    }

    func testPartialIsWrittenOnlyWhenTrueAndKeptByClipped() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let plain = TranscriptAnswer(question: "Q", points: [], model: "m", date: date)
        let plainJSON = String(decoding: try encoder.encode(plain), as: UTF8.self)
        XCTAssertFalse(plainJSON.contains("partial"))
        XCTAssertEqual(try JSONDecoder().decode(TranscriptAnswer.self, from: Data(plainJSON.utf8)), plain)
        let stopped = TranscriptAnswer(question: "Q", points: [], model: "m", date: date, unread: 5, partial: true)
        let stoppedJSON = try encoder.encode(stopped)
        XCTAssertTrue(String(decoding: stoppedJSON, as: UTF8.self).contains("\"partial\":true"))
        XCTAssertEqual(try JSONDecoder().decode(TranscriptAnswer.self, from: stoppedJSON), stopped)
        XCTAssertTrue(stopped.clipped().partial)
        XCTAssertEqual(stopped.unreadNote, LPlural(5, one: "This answer was stopped partway. Lines not read: %d.",
                                                   other: "This answer was stopped partway. Lines not read: %d."))
        XCTAssertNil(plain.unreadNote)
    }
}
