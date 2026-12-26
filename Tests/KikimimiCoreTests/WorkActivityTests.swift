import XCTest
@testable import KikimimiCore

/// 仕事が在る間だけ、知らせを 1 つ持つか (WorkActivity)
final class WorkActivityTests: XCTestCase {
    /// 数えるだけの口: 始めた理由の文・渡した札・終えた札を覚える
    private final class CountingHost: WorkActivityHost {
        final class Token {}
        var reasons: [String] = []
        var given: [AnyObject] = []
        var ended: [AnyObject] = []

        func beginWorkActivity(reason: String) -> AnyObject {
            let token = Token()
            reasons.append(reason)
            given.append(token)
            return token
        }

        func endWorkActivity(_ token: AnyObject) {
            ended.append(token)
        }
    }

    func testNothingIsHeldAtFirst() {
        let host = CountingHost()
        let activity = WorkActivity(host: host)
        XCTAssertFalse(activity.isHeld)
        XCTAssertEqual(activity.beginCount, 0)
        XCTAssertEqual(activity.endCount, 0)
        XCTAssertTrue(host.given.isEmpty)
        XCTAssertTrue(host.ended.isEmpty)
    }

    func testWorkStartsOneActivityWithTheReason() {
        let host = CountingHost()
        let activity = WorkActivity(host: host)
        XCTAssertTrue(activity.update(busy: true))
        XCTAssertTrue(activity.isHeld)
        XCTAssertEqual(activity.beginCount, 1)
        XCTAssertEqual(host.reasons, [WorkActivity.reason])
        XCTAssertTrue(host.ended.isEmpty)
    }

    func testRepeatedWorkDoesNotStartASecondActivity() {
        let host = CountingHost()
        let activity = WorkActivity(host: host)
        XCTAssertTrue(activity.update(busy: true))
        for _ in 0..<5 { XCTAssertFalse(activity.update(busy: true)) }
        XCTAssertTrue(activity.isHeld)
        XCTAssertEqual(activity.beginCount, 1)
        XCTAssertEqual(host.given.count, 1)
        XCTAssertTrue(host.ended.isEmpty)
    }

    func testTheEndGetsTheSameToken() throws {
        let host = CountingHost()
        let activity = WorkActivity(host: host)
        activity.update(busy: true)
        XCTAssertTrue(activity.update(busy: false))
        XCTAssertFalse(activity.isHeld)
        XCTAssertEqual(activity.endCount, 1)
        XCTAssertEqual(host.ended.count, 1)
        XCTAssertTrue(try XCTUnwrap(host.ended.first) === XCTUnwrap(host.given.first))
    }

    func testRepeatedNoWorkEndsOnlyOnce() {
        let host = CountingHost()
        let activity = WorkActivity(host: host)
        // 持っていない時の偽は、口を呼ばない
        XCTAssertFalse(activity.update(busy: false))
        XCTAssertTrue(host.given.isEmpty)
        XCTAssertTrue(host.ended.isEmpty)
        activity.update(busy: true)
        XCTAssertTrue(activity.update(busy: false))
        for _ in 0..<5 { XCTAssertFalse(activity.update(busy: false)) }
        XCTAssertEqual(activity.endCount, 1)
        XCTAssertEqual(host.ended.count, 1)
    }

    func testThreeRoundsBalance() {
        let host = CountingHost()
        let activity = WorkActivity(host: host)
        for round in 1...3 {
            activity.update(busy: true)
            XCTAssertEqual(host.given.count - host.ended.count, 1, "round \(round)")
            activity.update(busy: false)
            XCTAssertEqual(host.given.count - host.ended.count, 0, "round \(round)")
        }
        XCTAssertEqual(activity.beginCount, 3)
        XCTAssertEqual(activity.endCount, 3)
        XCTAssertEqual(host.given.count, 3)
        XCTAssertEqual(host.ended.count, 3)
        // どの回も、その回に渡した札で終わる
        for (given, ended) in zip(host.given, host.ended) { XCTAssertTrue(given === ended) }
    }

    func testLettingGoWhileHeldEndsTheActivity() throws {
        let host = CountingHost()
        var activity: WorkActivity? = WorkActivity(host: host)
        activity?.update(busy: true)
        XCTAssertTrue(host.ended.isEmpty)
        activity = nil
        XCTAssertNil(activity)
        XCTAssertEqual(host.ended.count, 1)
        XCTAssertTrue(try XCTUnwrap(host.ended.first) === XCTUnwrap(host.given.first))
    }

    func testLettingGoWhileNotHeldDoesNotCallTheHost() {
        let host = CountingHost()
        var activity: WorkActivity? = WorkActivity(host: host)
        activity?.update(busy: true)
        activity?.update(busy: false)
        activity = nil
        XCTAssertNil(activity)
        XCTAssertEqual(host.ended.count, 1)
    }

    /// 理由の文は、macOS の一覧に出るので、空でなく、ASCII だけ
    func testTheReasonIsPlainASCII() {
        XCTAssertFalse(WorkActivity.reason.isEmpty)
        XCTAssertTrue(WorkActivity.reason.utf8.allSatisfy { (0x20...0x7E).contains($0) })
    }
}
