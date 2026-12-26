import XCTest
@testable import KikimimiCore

/// 仕事が在る間 (と、その後の少しの間) だけ、知らせを 1 つ持つか (WorkActivity)。
/// 時刻は、試験が数で渡す (本物の時計を使わない・待たない)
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

    // MARK: すぐ終える形 (linger 0)

    func testNothingIsHeldAtFirst() {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 0)
        XCTAssertFalse(activity.isHeld)
        XCTAssertFalse(activity.isLingering)
        XCTAssertEqual(activity.beginCount, 0)
        XCTAssertEqual(activity.endCount, 0)
        XCTAssertTrue(host.given.isEmpty)
        XCTAssertTrue(host.ended.isEmpty)
    }

    func testWorkStartsOneActivityWithTheReason() {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 0)
        XCTAssertNil(activity.update(busy: true, now: 1))
        XCTAssertTrue(activity.isHeld)
        XCTAssertFalse(activity.isLingering)
        XCTAssertEqual(activity.beginCount, 1)
        XCTAssertEqual(host.reasons, [WorkActivity.reason])
        XCTAssertTrue(host.ended.isEmpty)
    }

    func testRepeatedWorkDoesNotStartASecondActivity() {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 0)
        for time in 1...6 { XCTAssertNil(activity.update(busy: true, now: TimeInterval(time))) }
        XCTAssertTrue(activity.isHeld)
        XCTAssertEqual(activity.beginCount, 1)
        XCTAssertEqual(host.given.count, 1)
        XCTAssertTrue(host.ended.isEmpty)
    }

    func testTheEndGetsTheSameToken() throws {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 0)
        activity.update(busy: true, now: 1)
        XCTAssertNil(activity.update(busy: false, now: 2))
        XCTAssertFalse(activity.isHeld)
        XCTAssertFalse(activity.isLingering)
        XCTAssertEqual(activity.endCount, 1)
        XCTAssertEqual(host.ended.count, 1)
        XCTAssertTrue(try XCTUnwrap(host.ended.first) === XCTUnwrap(host.given.first))
    }

    func testRepeatedNoWorkEndsOnlyOnce() {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 0)
        activity.update(busy: true, now: 1)
        for time in 2...7 { XCTAssertNil(activity.update(busy: false, now: TimeInterval(time))) }
        XCTAssertEqual(activity.endCount, 1)
        XCTAssertEqual(host.ended.count, 1)
    }

    func testThreeRoundsBalance() {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 0)
        for round in 1...3 {
            activity.update(busy: true, now: TimeInterval(round * 10))
            XCTAssertEqual(host.given.count - host.ended.count, 1, "round \(round)")
            activity.update(busy: false, now: TimeInterval(round * 10 + 5))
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
        var activity: WorkActivity? = WorkActivity(host: host, linger: 0)
        activity?.update(busy: true, now: 1)
        XCTAssertTrue(host.ended.isEmpty)
        activity = nil
        XCTAssertNil(activity)
        XCTAssertEqual(host.ended.count, 1)
        XCTAssertTrue(try XCTUnwrap(host.ended.first) === XCTUnwrap(host.given.first))
    }

    func testLettingGoWhileNotHeldDoesNotCallTheHost() {
        let host = CountingHost()
        var activity: WorkActivity? = WorkActivity(host: host, linger: 0)
        activity?.update(busy: true, now: 1)
        activity?.update(busy: false, now: 2)
        activity = nil
        XCTAssertNil(activity)
        XCTAssertEqual(host.ended.count, 1)
    }

    /// 理由の文は、macOS の一覧に出るので、空でなく、ASCII だけ
    func testTheReasonIsPlainASCII() {
        XCTAssertFalse(WorkActivity.reason.isEmpty)
        XCTAssertTrue(WorkActivity.reason.utf8.allSatisfy { (0x20...0x7E).contains($0) })
    }

    // MARK: 仕事が終わった後も、少しの間は持ったままにする (linger)

    func testTheHoldStaysForTheLingerTime() throws {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 15)
        activity.update(busy: true, now: 50)
        XCTAssertEqual(activity.update(busy: false, now: 100), 15)
        XCTAssertTrue(activity.isHeld)
        XCTAssertTrue(activity.isLingering)
        XCTAssertTrue(host.ended.isEmpty)
        XCTAssertEqual(activity.update(busy: false, now: 105), 10)
        let last = try XCTUnwrap(activity.update(busy: false, now: 114.9))
        XCTAssertGreaterThan(last, 0)
        XCTAssertEqual(last, 0.1, accuracy: 0.001)
        XCTAssertTrue(activity.isHeld)
        XCTAssertTrue(host.ended.isEmpty)
        XCTAssertNil(activity.update(busy: false, now: 115))
        XCTAssertFalse(activity.isHeld)
        XCTAssertFalse(activity.isLingering)
        XCTAssertEqual(activity.endCount, 1)
        XCTAssertEqual(host.ended.count, 1)
        XCTAssertTrue(try XCTUnwrap(host.ended.first) === XCTUnwrap(host.given.first))
    }

    /// 待つ間に仕事が戻れば、同じ知らせのまま。次に終わった時は、その時から数え直す
    func testWorkThatComesBackKeepsTheSameHold() {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 15)
        activity.update(busy: true, now: 50)
        activity.update(busy: false, now: 100)
        XCTAssertNil(activity.update(busy: true, now: 105))
        XCTAssertTrue(activity.isHeld)
        XCTAssertFalse(activity.isLingering)
        XCTAssertEqual(activity.beginCount, 1)
        XCTAssertEqual(host.given.count, 1)
        XCTAssertEqual(activity.update(busy: false, now: 200), 15)
        XCTAssertEqual(activity.update(busy: false, now: 214), 1)
        XCTAssertTrue(activity.isHeld)
        XCTAssertNil(activity.update(busy: false, now: 215))
        XCTAssertFalse(activity.isHeld)
        XCTAssertEqual(activity.beginCount, 1)
        XCTAssertEqual(activity.endCount, 1)
        XCTAssertEqual(host.ended.count, 1)
    }

    func testNoWorkWithoutAHoldDoesNothing() {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 15)
        for time: TimeInterval in [0, 100, 5, 1_000_000] { XCTAssertNil(activity.update(busy: false, now: time)) }
        XCTAssertFalse(activity.isHeld)
        XCTAssertFalse(activity.isLingering)
        XCTAssertTrue(host.given.isEmpty)
        XCTAssertTrue(host.ended.isEmpty)
    }

    func testAShorterLingerSetWhileWaitingEndsTheHold() {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 15)
        activity.update(busy: true, now: 50)
        activity.update(busy: false, now: 100)
        activity.linger = 2
        XCTAssertNil(activity.update(busy: false, now: 105))
        XCTAssertFalse(activity.isHeld)
        XCTAssertEqual(host.ended.count, 1)
    }

    func testALongerLingerSetWhileWaitingExtendsTheHold() {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 2)
        activity.update(busy: true, now: 50)
        XCTAssertEqual(activity.update(busy: false, now: 100), 2)
        activity.linger = 15
        XCTAssertEqual(activity.update(busy: false, now: 105), 10)
        XCTAssertTrue(activity.isHeld)
        XCTAssertNil(activity.update(busy: false, now: 115))
        XCTAssertFalse(activity.isHeld)
        XCTAssertEqual(host.ended.count, 1)
    }

    /// 時計が戻っても、早く終えず、linger より長くも待たせない
    func testAClockThatGoesBackDoesNotEndTheHold() {
        let host = CountingHost()
        let activity = WorkActivity(host: host, linger: 15)
        activity.update(busy: true, now: 50)
        activity.update(busy: false, now: 100)
        XCTAssertEqual(activity.update(busy: false, now: 90), 15)
        XCTAssertTrue(activity.isHeld)
        XCTAssertTrue(host.ended.isEmpty)
    }

    func testLettingGoWhileLingeringEndsTheActivityOnce() throws {
        let host = CountingHost()
        var activity: WorkActivity? = WorkActivity(host: host, linger: 15)
        activity?.update(busy: true, now: 50)
        activity?.update(busy: false, now: 100)
        XCTAssertEqual(activity?.isLingering, true)
        XCTAssertTrue(host.ended.isEmpty)
        activity = nil
        XCTAssertNil(activity)
        XCTAssertEqual(host.ended.count, 1)
        XCTAssertTrue(try XCTUnwrap(host.ended.first) === XCTUnwrap(host.given.first))
    }

    /// 既定の長さは、保存の待ち (1 秒) より十分長く、長すぎない
    func testTheDefaultLingerIsReasonable() {
        XCTAssertEqual(WorkActivity(host: CountingHost()).linger, WorkActivity.defaultLinger)
        XCTAssertTrue((5...60).contains(WorkActivity.defaultLinger))
    }
}
