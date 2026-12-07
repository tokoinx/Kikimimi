import Foundation
import XCTest
@testable import KikimimiCore

/// 先読みを走らせる・走らせない・止めるの決まり (モデルなしで見る)
final class ChatPrewarmTests: XCTestCase {
    private let ready = ChatPrewarmConditions(windowVisible: true, llmInstalled: true)

    func testRunsOnlyWhenTheWindowIsVisibleAndNothingElseUsesTheLLM() {
        XCTAssertTrue(ChatPrewarm.shouldRun(ready))
        var hidden = ready
        hidden.windowVisible = false
        XCTAssertFalse(ChatPrewarm.shouldRun(hidden))
    }

    func testEachReasonNotToRunStopsIt() {
        let changes: [(String, (inout ChatPrewarmConditions) -> Void)] = [
            ("no LLM", { $0.llmInstalled = false }),
            ("answering", { $0.isAnswering = true }),
            ("already priming", { $0.isPriming = true }),
            ("other LLM work", { $0.otherLLMWork = true }),
            ("recording or transcribing", { $0.recordingOrTranscribing = true }),
            ("little memory", { $0.memoryTight = true }),
            ("self-test", { $0.selfTest = true })
        ]
        for (name, change) in changes {
            var conditions = ready
            change(&conditions)
            XCTAssertFalse(ChatPrewarm.shouldRun(conditions), name)
        }
    }

    /// 走っている先読みは、窓を閉じた・録音や文字起こし・ほかの LLM の仕事で止める。発言を送っただけでは止めない
    func testStopRules() {
        var priming = ready
        priming.isPriming = true
        XCTAssertFalse(ChatPrewarm.shouldStop(priming))
        var sent = priming
        sent.isAnswering = true
        XCTAssertFalse(ChatPrewarm.shouldStop(sent), "sending a message does not stop the prime")
        var closed = priming
        closed.windowVisible = false
        XCTAssertTrue(ChatPrewarm.shouldStop(closed))
        var recording = priming
        recording.recordingOrTranscribing = true
        XCTAssertTrue(ChatPrewarm.shouldStop(recording))
        var audit = priming
        audit.otherLLMWork = true
        XCTAssertTrue(ChatPrewarm.shouldStop(audit))
    }
}
