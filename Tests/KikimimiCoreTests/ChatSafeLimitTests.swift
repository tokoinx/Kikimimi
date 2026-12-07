import Foundation
import XCTest
@testable import KikimimiCore

/// 1 回の答えで押さずに始める「安全」の仕事は 1 つだけ。仕事が在る時、いっしょに書かれた設定は待つ
final class ChatSafeLimitTests: XCTestCase {
    private typealias Step = ChatActionSequence.Step

    private func decisions(_ steps: [Step]) -> [ChatCardDecision] { steps.map(\.decision) }

    /// 訳の仕事 + 設定 2 つ: 仕事だけ始め、設定は待つ
    func testAJobMakesTheSettingsWait() {
        let steps = [Step(risk: .safe, decision: .apply), Step(risk: .safe, decision: .apply), Step(risk: .safe, decision: .apply)]
        let limited = ChatSafeLimit.limit(steps, kinds: [.setting, .setting, .job])
        XCTAssertEqual(decisions(limited), [.pendingCard, .pendingCard, .apply])
    }

    /// 仕事 2 つ: 初めの 1 つだけ始める
    func testOnlyTheFirstJobStarts() {
        let steps = [Step(risk: .safe, decision: .apply), Step(risk: .safe, decision: .apply)]
        XCTAssertEqual(decisions(ChatSafeLimit.limit(steps, kinds: [.job, .job])), [.apply, .pendingCard])
    }

    /// 設定だけ: 全部すぐ変える (今のまま)
    func testSettingsAloneAreAllApplied() {
        let steps = [Step(risk: .safe, decision: .apply), Step(risk: .safe, decision: .apply)]
        XCTAssertEqual(decisions(ChatSafeLimit.limit(steps, kinds: [.setting, .setting])), [.apply, .apply])
    }

    /// 見せる・聞く・確認の段は対象の外。待つと決まった仕事は、数に入らない
    func testOtherTiersAndWaitingJobsAreLeftAlone() {
        let steps = [
            Step(risk: .show, decision: .apply),
            Step(risk: .ask, decision: .apply),
            Step(risk: .safe, decision: .pendingCard),
            Step(risk: .confirm, decision: .pendingCard),
            Step(risk: .safe, decision: .apply),
            Step(risk: .safe, decision: .apply)
        ]
        let limited = ChatSafeLimit.limit(steps, kinds: [.job, .job, .job, .job, .job, .job])
        XCTAssertEqual(decisions(limited), [.apply, .apply, .pendingCard, .pendingCard, .apply, .pendingCard])
        XCTAssertEqual(limited.map(\.risk), steps.map(\.risk))
    }

    /// すぐ行う物が無い時は、何も変えない
    func testNothingToApplyChangesNothing() {
        let steps = [Step(risk: .safe, decision: .pendingCard), Step(risk: .safe, decision: .noCard)]
        XCTAssertEqual(decisions(ChatSafeLimit.limit(steps, kinds: [.setting, .job])), [.pendingCard, .noCard])
    }

    /// open は数えない: open + 要約は両方走る。open + 設定 (仕事なし) も両方。open + 設定 + 要約は、設定だけ待つ
    func testOpenIsNotCounted() throws {
        let apply = Step(risk: .safe, decision: .apply)
        XCTAssertEqual(decisions(ChatSafeLimit.limit([apply, apply], kinds: [.free, .job])), [.apply, .apply])
        XCTAssertEqual(decisions(ChatSafeLimit.limit([apply, apply], kinds: [.setting, .free])), [.apply, .apply])
        XCTAssertEqual(decisions(ChatSafeLimit.limit([apply, apply, apply], kinds: [.setting, .free, .job])),
                       [.pendingCard, .apply, .apply])
        let open = try XCTUnwrap(ChatActions.request(name: "open", value: "2"))
        let summarize = try XCTUnwrap(ChatActions.request(name: "summarize", value: nil))
        XCTAssertEqual(ChatSafeLimit.kind(of: open), .free)
        XCTAssertEqual(ChatSafeLimit.kind(of: summarize), .job)
    }

    /// 待たせた設定が前に在っても、後ろの仕事は走る (plan が止めない)。決まりで待った段は、後ろを止める
    func testHeldBackStepsDoNotStopThePlan() {
        let apply = Step(risk: .safe, decision: .apply)
        let limited = ChatSafeLimit.limit([apply, apply, apply], kinds: [.setting, .setting, .job])
        XCTAssertEqual(limited.map(\.heldBack), [true, true, false])
        var ran: [Int] = []
        let outcomes = ChatActionSequence.plan(limited) { index in
            ran.append(index)
            return .ran
        }
        XCTAssertEqual(ran, [2])
        XCTAssertEqual(outcomes, [.waiting, .waiting, .ran])
        // 決まり (ChatAutoApply) で待った段は、今まで通り後ろを止める
        let plain = ChatActionSequence.plan([Step(risk: .safe, decision: .pendingCard), apply]) { _ in .ran }
        XCTAssertEqual(plain, [.waiting, .waiting])
    }
}
