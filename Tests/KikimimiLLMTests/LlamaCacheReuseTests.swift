import Foundation
import XCTest
import KikimimiCore
@testable import KikimimiLLM

/// 前の回と同じ頭を読み直さない (KV キャッシュの使い回し) を、本物のモデルで確かめる。
///
/// 環境変数 KIKIMIMI_LLM_TEST_MODEL に GGUF の道が在る時だけ中身が走る。無い時は、何もせずに通る
/// (CI では走らない。XCTSkip を使わないのは、件数の行の形を変えない為)。
/// 出力は貪欲法で乱数を使わないので、同じ依頼・同じ KV なら同じ文が出る。
final class LlamaCacheReuseTests: XCTestCase {
    /// モデルの読み込みは数秒かかるので、全部の試験で 1 つを使い回す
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

    private static let maxTokens = 40

    // MARK: - 依頼の材料

    /// 2,500 トークンほどの指示文 (チャットの指示文に似せた、毎回同じ頭)
    private static func longSystem(_ engine: LlamaEngine, targetTokens: Int = 2500) -> String {
        var s = "You are the assistant inside a Mac app that transcribes audio and video. Answer in the language the user writes in. Keep answers short: one or two sentences.\n\nReference notes (use them only when they are relevant):\n"
        var i = 1
        while engine.tokenCount(s) < targetTokens {
            s += "- Note \(i): setting\(i) controls feature number \(i). Values: on | off. Current: \(i % 2 == 0 ? "on" : "off"). It affects how line \(i) of a transcript is shown.\n"
            i += 1
        }
        return s
    }

    private static let examples = [
        LLMExample(user: "What is VAD?", assistant: "VAD finds the silent parts of a recording and skips them."),
        LLMExample(user: "Can you translate?", assistant: "Yes. Turn on translation in Settings."),
    ]

    private func prompt(_ system: String, _ examples: [LLMExample], _ user: String, _ cache: LLMCacheUse,
                        grammar: String? = nil, maxTokens: Int = LlamaCacheReuseTests.maxTokens) -> LLMPrompt {
        LLMPrompt(system: system, user: user, grammar: grammar, maxTokens: maxTokens, examples: examples, cache: cache)
    }

    private func run(_ engine: LlamaEngine, _ p: LLMPrompt) throws -> (text: String, stats: LlamaRunStats) {
        let text = try engine.generate(p, shouldCancel: { false })
        let stats = try XCTUnwrap(engine.lastStats)
        log("\(p.cache) -> cache=\(stats.cache) prompt=\(stats.promptTokens) reused=\(stats.reusedTokens) read=\(stats.readTokens) "
            + "readSec=\(String(format: "%.3f", stats.promptSeconds)) gen=\(stats.generatedTokens) "
            + "genSec=\(String(format: "%.3f", stats.generateSeconds)) text=\(text.debugDescription)")
        return (text, stats)
    }

    /// 同じ依頼を .none で走らせた答え (比べる元)
    private func reference(_ engine: LlamaEngine, _ p: LLMPrompt) throws -> String {
        var copy = p
        copy.cache = .none
        return try run(engine, copy).text
    }

    private func log(_ s: String) {
        print("KVTEST \(name): \(s)")
    }

    /// 2 つの文が頭から何文字同じか
    private func commonPrefix(_ a: String, _ b: String) -> Int {
        zip(a, b).prefix { $0 == $1 }.count
    }

    private func assertSame(_ got: String, _ want: String, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        if got != want {
            log("DIFFER \(what): same for \(commonPrefix(got, want)) chars")
        }
        XCTAssertEqual(got, want, what, file: file, line: line)
    }

    // MARK: - (a) 初めての .main は .none と同じ文

    func testFirstMainMatchesNone() throws {
        guard let engine else { return }
        let system = Self.longSystem(engine)
        let p = prompt(system, Self.examples, "Is the app free to use?", .main)
        let want = try reference(engine, p)
        // .none の後なので、覚えている並びは空 (全部読む)
        let first = try run(engine, p)
        XCTAssertEqual(first.stats.reusedTokens, 0)
        XCTAssertEqual(first.stats.cache, .main)
        assertSame(first.text, want, "first .main vs .none")
        log("usesCheckpoints=\(engine.usesCheckpoints) checkpointBytes=\(engine.checkpointBytes)")
    }

    // MARK: - (b) 頭が同じ 2 つの依頼: 2 つ目は頭を使い回す

    func testSharedHeadIsReused() throws {
        guard let engine else { return }
        let system = Self.longSystem(engine)
        let p1 = prompt(system, Self.examples, "Is the app free to use?", .main)
        let first = try run(engine, p1)
        // チャットと同じ形: 前の発言と答えが履歴に入り、新しい発言が来る
        let p2 = prompt(system, Self.examples + [LLMExample(user: p1.user, assistant: first.text)],
                        "Does it work without the internet?", .main)
        let second = try run(engine, p2)
        let head = engine.tokenCount(system)
        XCTAssertGreaterThanOrEqual(second.stats.reusedTokens, head, "reused should cover the system text")
        XCTAssertLessThan(second.stats.promptSeconds, first.stats.promptSeconds / 3, "second read should be much faster")
        let none = try run(engine, p2.withCache(.none))
        assertSame(second.text, none.text, "second .main vs .none")
        log("SPEED head=\(head) none.readSec=\(String(format: "%.3f", none.stats.promptSeconds)) (read \(none.stats.readTokens)) "
            + "main2.readSec=\(String(format: "%.3f", second.stats.promptSeconds)) (reused \(second.stats.reusedTokens), read \(second.stats.readTokens)) "
            + "main1.readSec=\(String(format: "%.3f", first.stats.promptSeconds))")
        log("checkpointBytes=\(engine.checkpointBytes)")
    }

    // MARK: - (c) .main → .none → .main: 3 つ目は使い回さない

    func testNoneInBetweenForgets() throws {
        guard let engine else { return }
        let system = Self.longSystem(engine, targetTokens: 800)
        let p = prompt(system, Self.examples, "How do I export subtitles?", .main)
        _ = try run(engine, p)
        let none = try run(engine, p.withCache(.none))
        let third = try run(engine, p)
        XCTAssertEqual(third.stats.reusedTokens, 0)
        assertSame(third.text, none.text, "third .main vs .none")
    }

    // MARK: - (d) .side は主の文脈の使い回しを壊さない。.side 同士も使い回す

    func testSideKeepsMainCache() throws {
        guard let engine else { return }
        let system = Self.longSystem(engine, targetTokens: 1500)
        let p1 = prompt(system, Self.examples, "Is the app free to use?", .main)
        _ = try run(engine, p1)
        let checkSystem = "Decide whether the user asks to change a setting. Answer with one word: yes or no."
        let s1 = prompt(checkSystem, [], "Please turn off skip silence.", .side, maxTokens: 4)
        let side1 = try run(engine, s1)
        XCTAssertEqual(side1.stats.cache, .side)
        XCTAssertTrue(engine.sideContextCreated)
        let s2 = prompt(checkSystem, [], "What is VAD?", .side, maxTokens: 4)
        let side2 = try run(engine, s2)
        XCTAssertEqual(side2.stats.cache, .side)
        XCTAssertGreaterThanOrEqual(side2.stats.reusedTokens, engine.tokenCount(checkSystem), "second .side reuses its head")
        let p2 = prompt(system, Self.examples, "Does it work without the internet?", .main)
        let main2 = try run(engine, p2)
        XCTAssertGreaterThanOrEqual(main2.stats.reusedTokens, engine.tokenCount(system), ".main reuse survives .side")
        // 出る文も、.none と同じ
        assertSame(main2.text, try reference(engine, p2), ".main after .side vs .none")
        assertSame(side1.text, try reference(engine, s1), "side1 vs .none")
        assertSame(side2.text, try reference(engine, s2), "side2 vs .none")
    }

    // MARK: - (e) 短くなった・全く違う・全部同じ依頼

    func testShorterDifferentAndSamePrompts() throws {
        guard let engine else { return }
        let system = Self.longSystem(engine, targetTokens: 1200)
        let long = prompt(system, Self.examples, "Is the app free to use?", .main)
        // 履歴を削った (古いやり取りを落とした)
        let shorter = prompt(system, Array(Self.examples.dropFirst()), "Is the app free to use?", .main)
        // 別の指示文
        let different = prompt("You are a poet. Answer with one short line.", [], "Write about the sea.", .main)
        let wants = try [long, shorter, different].map { try reference(engine, $0) }

        _ = try run(engine, long)
        let r1 = try run(engine, shorter)
        assertSame(r1.text, wants[1], "shorter vs .none")
        let r2 = try run(engine, different)
        assertSame(r2.text, wants[2], "different vs .none")
        _ = try run(engine, long)
        let r3 = try run(engine, long)
        XCTAssertGreaterThan(r3.stats.reusedTokens, 0, "same prompt again reuses")
        XCTAssertLessThan(r3.stats.reusedTokens, r3.stats.promptTokens, "the last token is always read")
        assertSame(r3.text, wants[0], "same again vs .none")
    }

    // MARK: - (f) 途中で取り消した後も、正しい文が出る

    func testCancelThenMain() throws {
        guard let engine else { return }
        let system = Self.longSystem(engine, targetTokens: 1000)
        let p = prompt(system, Self.examples, "Explain what the audit does, in detail.", .main, maxTokens: 60)
        let want = try reference(engine, p)
        // 出し始めて 5 回目の途中で取り消す
        var seen = 0
        XCTAssertThrowsError(try engine.generate(p, shouldCancel: { seen >= 5 }, onText: { _ in seen += 1 })) { error in
            XCTAssertEqual(error as? LLMError, .cancelled)
        }
        log("cancelled after \(seen) pieces; stats=\(String(describing: engine.lastStats))")
        // 読みの途中で取り消す (最初の 1 回の確かめは通し、2 回目で止める)
        var calls = 0
        let other = prompt(system, Self.examples, "Something else entirely, please.", .main)
        XCTAssertThrowsError(try engine.generate(other, shouldCancel: { calls += 1; return calls > 2 }))
        let after = try run(engine, p)
        assertSame(after.text, want, "after cancel vs .none")
    }

    // MARK: - (g) 文法つきの依頼を .side で

    func testGrammarOnSide() throws {
        guard let engine else { return }
        let grammar = #"root ::= "yes" | "no""#
        let checkSystem = "Decide whether the user asks to change a setting of the app. Answer yes or no."
        for user in ["Please turn off skip silence.", "What is VAD?", "Switch the display language to English."] {
            let p = prompt(checkSystem, [], user, .side, grammar: grammar, maxTokens: 4)
            let got = try run(engine, p)
            XCTAssertEqual(got.stats.cache, .side)
            XCTAssertTrue(["yes", "no"].contains(got.text), "grammar output: \(got.text)")
            assertSame(got.text, try reference(engine, p), "grammar .side vs .none")
        }
    }

    // MARK: - 入らない .side は誤りを返し、主の文脈の覚えに触らない・メモリの増え

    /// 名前の頭を 0 にして、いちばん先に走らせる (別の文脈を作る前後のメモリを測る為。試験は名前の順に走る)
    func test0LongSideFailsAndKeepsMainMemory() throws {
        guard let engine else { return }
        XCTAssertTrue(engine.canUseSideContext, "the side context can be used before it is made")
        let before = Self.footprint()
        let small = prompt("Answer yes or no.", [], "Is the sky blue?", .side, maxTokens: 2)
        let hadSide = engine.sideContextCreated
        _ = try run(engine, small)
        let after = Self.footprint()
        if !hadSide {
            log("MEMORY side context (1024 tokens): footprint +\((after - before) / 1_048_576) MB")
        }
        // 主の文脈に、長い頭を読ませておく
        let system = Self.longSystem(engine, targetTokens: 1500)
        _ = try run(engine, prompt(system, Self.examples, "Is the app free to use?", .main))
        let checkpoints = engine.checkpointBytes
        // 入らない .side: 誤りが返り、主の覚え (並び・写し) は残る
        let long = prompt(Self.longSystem(engine, targetTokens: 1200), [], "Is the sky blue?", .side, maxTokens: 8)
        XCTAssertFalse(engine.fitsSideContext(long))
        XCTAssertTrue(engine.fitsSideContext(small))
        XCTAssertThrowsError(try engine.generate(long, shouldCancel: { false })) { error in
            XCTAssertEqual(error as? LLMError, .sideContextUnavailable)
        }
        XCTAssertNil(engine.lastStats, "a request that failed before reading leaves no stats")
        XCTAssertEqual(engine.checkpointBytes, checkpoints, "the main checkpoints are kept")
        // 次の .main は、主の覚えを使い回せる
        let next = prompt(system, Self.examples, "Does it work without the internet?", .main)
        let main = try run(engine, next)
        XCTAssertGreaterThanOrEqual(main.stats.reusedTokens, engine.tokenCount(system), ".main reuse survives a failed .side")
        assertSame(main.text, try reference(engine, next), ".main after a failed .side vs .none")
        log("MEMORY checkpointBytes=\(engine.checkpointBytes) footprint=\(Self.footprint() / 1_048_576) MB")
    }

    /// この試験のプロセスが使っているメモリ (phys_footprint。アクティビティモニタの「メモリ」と同じ値)
    private static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }
}

private extension LLMPrompt {
    func withCache(_ cache: LLMCacheUse) -> LLMPrompt {
        var copy = self
        copy.cache = cache
        return copy
    }
}
