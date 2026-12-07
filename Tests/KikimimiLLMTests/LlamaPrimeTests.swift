import Foundation
import XCTest
import KikimimiCore
@testable import KikimimiLLM

/// 先読み (`prime`: 依頼の頭だけを読んで、頭の覚えを作る) を、本物のモデルで確かめる。
///
/// 環境変数 KIKIMIMI_LLM_TEST_MODEL に GGUF の道が在る時だけ中身が走る。無い時は、何もせずに通る
/// (LlamaCacheReuseTests と同じ。XCTSkip を使わないのは、件数の行の形を変えない為)。
/// 出力は貪欲法で乱数を使わないので、同じ依頼・同じ覚えなら同じ文が出る。
final class LlamaPrimeTests: XCTestCase {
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

    /// 2,000 トークンほどの指示文 (毎回同じ頭)。`variant` を変えると、頭の初めから違う文になる
    private static func system(_ engine: LlamaEngine, variant: Int = 0) -> String {
        var s = "Variant \(variant). You are the assistant inside a Mac app that transcribes audio. Answer in one short sentence.\n\nNotes:\n"
        var i = 1
        while engine.tokenCount(s) < 2000 {
            s += "- Note \(i): setting\(i) controls feature \(i). Values: on | off. Current: \(i % 2 == 0 ? "on" : "off").\n"
            i += 1
        }
        return s
    }

    private func prompt(_ system: String, _ user: String, _ cache: LLMCacheUse = .main) -> LLMPrompt {
        LLMPrompt(system: system, user: user, maxTokens: 30, cache: cache)
    }

    /// 主の文脈の覚えを、違う頭で上書きして「冷えた」状態にする
    private func chill(_ engine: LlamaEngine, _ variant: Int) throws {
        _ = try engine.generate(prompt(Self.system(engine, variant: variant), "Hi"), shouldCancel: { false })
    }

    private func log(_ s: String) {
        print("PRIMETEST \(name): \(s)")
    }

    /// (a) 先読みの後の答えは、指示の文の分を読み直さない
    func testGenerateAfterPrimeReusesTheSystem() throws {
        guard let engine else { return }
        try chill(engine, 101)
        let system = Self.system(engine, variant: 1)
        let read = try engine.prime(prompt(system, ""), shouldCancel: { false })
        let systemTokens = engine.tokenCount(system)
        XCTAssertGreaterThanOrEqual(read, systemTokens)
        XCTAssertEqual(engine.lastStats?.generatedTokens, 0)
        XCTAssertEqual(engine.lastStats?.readTokens, read)
        _ = try engine.generate(prompt(system, "What can you do?"), shouldCancel: { false })
        let stats = try XCTUnwrap(engine.lastStats)
        log("prime read \(read), then reused \(stats.reusedTokens) read \(stats.readTokens) of \(stats.promptTokens)")
        XCTAssertGreaterThanOrEqual(stats.reusedTokens, systemTokens)
        XCTAssertLessThan(stats.readTokens, 100)
    }

    /// (b) 先読みを 2 度呼ぶと、2 度目は何も読まない
    func testPrimeTwiceReadsNothingTheSecondTime() throws {
        guard let engine else { return }
        try chill(engine, 102)
        let p = prompt(Self.system(engine, variant: 2), "")
        XCTAssertGreaterThan(try engine.prime(p, shouldCancel: { false }), 0)
        XCTAssertEqual(try engine.prime(p, shouldCancel: { false }), 0)
        XCTAssertEqual(engine.lastStats?.readTokens, 0)
        // 答えた後 (覚えの後ろに発言と答えが続いていても) も、頭が同じなら 0
        _ = try engine.generate(prompt(p.system, "Hello"), shouldCancel: { false })
        XCTAssertEqual(try engine.prime(p, shouldCancel: { false }), 0)
    }

    /// (c) 途中で止めた先読みの後の答えは、止めなかった時と同じ (読みかけの覚えを正しく捨てている)
    func testCancelledPrimeLeavesNoHalfMemory() throws {
        guard let engine else { return }
        let system = Self.system(engine, variant: 3)
        let question = prompt(system, "Is note 3 on?")
        var reference = question
        reference.cache = .none
        let want = try engine.generate(reference, shouldCancel: { false })
        try chill(engine, 103)
        // 束 1 つを読んだ後で止める
        var checks = 0
        XCTAssertThrowsError(try engine.prime(prompt(system, ""), shouldCancel: {
            checks += 1
            return checks > 2
        })) { error in
            guard case LLMError.cancelled = error else { return XCTFail("\(error)") }
        }
        let got = try engine.generate(question, shouldCancel: { false })
        log("after a cancelled prime: reused \(engine.lastStats?.reusedTokens ?? -1)")
        XCTAssertEqual(engine.lastStats?.reusedTokens, 0)
        XCTAssertEqual(got, want)
    }

    /// (d) 使い回さない依頼 (`cache: .none`) の先読みは、何も読まない
    func testPrimeDoesNothingWithoutTheMainCache() throws {
        guard let engine else { return }
        let before = engine.lastStats
        XCTAssertEqual(try engine.prime(prompt(Self.system(engine, variant: 4), "", .none), shouldCancel: { false }), 0)
        XCTAssertEqual(try engine.prime(prompt(Self.system(engine, variant: 4), "", .side), shouldCancel: { false }), 0)
        XCTAssertEqual(engine.lastStats, before)
    }

    /// (e) 先読みの後の答えは、先読みなしの答えと同じ
    func testAnswerAfterPrimeIsTheSame() throws {
        guard let engine else { return }
        let system = Self.system(engine, variant: 5)
        let question = prompt(system, "Which notes are on? Name two.")
        try chill(engine, 105)
        let without = try engine.generate(question, shouldCancel: { false })
        try chill(engine, 106)
        try engine.prime(prompt(system, ""), shouldCancel: { false })
        let with = try engine.generate(question, shouldCancel: { false })
        XCTAssertEqual(with, without)
    }

    /// (f) 先読みの途中で旗を立てると、次の束へ進まずに戻る。その後の答えは、先読みなしと同じ
    func testPrimeStopsWithinABatch() throws {
        guard let engine else { return }
        let system = Self.system(engine, variant: 7)
        let question = prompt(system, "Is note 5 on?")
        // 束 1 つの秒を測る (冷えた状態からの先読みの秒 / 束の数)
        try chill(engine, 107)
        var clock = Date()
        let read = try engine.prime(prompt(system, ""), shouldCancel: { false })
        let full = Date().timeIntervalSince(clock)
        let batches = max(1, (read + 511) / 512)
        let batchSeconds = full / Double(batches)
        // 始めてから 0.05 秒で旗を立てる (初めの束の途中)
        try chill(engine, 108)
        clock = Date()
        let start = clock
        XCTAssertThrowsError(try engine.prime(prompt(system, ""), shouldCancel: { Date().timeIntervalSince(start) > 0.05 })) { error in
            guard case LLMError.cancelled = error else { return XCTFail("\(error)") }
        }
        let stopped = Date().timeIntervalSince(clock)
        log(String(format: "prime %.2f s for %d tokens (%d batches, %.2f s each); stopped after %.3f s", full, read, batches,
                   batchSeconds, stopped))
        // ゆるい上限: 束 1 つぶん + 余り。Metal では、止める口 (abort_callback) は束を GPU へ渡す前にしか見られず、
        // 束の途中では止まらない (測った値: 4B で束 2.88 秒・止まるまで 3.48 秒)。なので、ここでは
        // 「束 1 つを読み終えたら必ず止まる (2 つ目の束へ進まない)」を見る
        XCTAssertLessThan(stopped, 0.05 + batchSeconds * 1.6 + 0.5, "stopped after at most one batch")
        // 止めた後は、読みかけを捨ててあり、答えは先読みなしと同じ
        var reference = question
        reference.cache = .none
        let want = try engine.generate(reference, shouldCancel: { false })
        let got = try engine.generate(question, shouldCancel: { false })
        XCTAssertEqual(engine.lastStats?.reusedTokens, 0)
        XCTAssertEqual(got, want)
    }
}
