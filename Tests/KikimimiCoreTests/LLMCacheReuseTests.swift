import Foundation
import XCTest
@testable import KikimimiCore

/// 「前の回の覚えの、どこから使い回すか」の決め方 (本物のモデルが無くても走る)
final class LLMCacheReuseTests: XCTestCase {
    private func plan(_ previous: [Int32], _ current: [Int32], _ checkpoints: [Int] = [], recurrent: Bool = false) -> LLMCacheReuse.Plan {
        LLMCacheReuse.plan(previous: previous, current: current, checkpoints: checkpoints, usesCheckpoints: recurrent)
    }

    /// 最後の 1 トークンは必ず読む: 全部同じでも、1 つ少なく残す
    func testTheLastTokenIsAlwaysRead() {
        XCTAssertEqual(LLMCacheReuse.commonPrefix([1, 2, 3], [1, 2, 3]), 2)
        XCTAssertEqual(plan([1, 2, 3], [1, 2, 3]), .keep(2))
        XCTAssertEqual(plan([1, 2, 3, 4, 5], [1, 2, 3]), .keep(2))
        XCTAssertEqual(LLMCacheReuse.commonPrefix([1], [1]), 0)
        XCTAssertEqual(plan([1], [1]), .startOver)
    }

    /// 空の並び: 前が空・今が空は、初めから
    func testEmpty() {
        XCTAssertEqual(plan([], [1, 2]), .startOver)
        XCTAssertEqual(plan([1, 2], []), .startOver)
        XCTAssertEqual(LLMCacheReuse.commonPrefix([], []), 0)
    }

    /// ふつうのモデル: 頭から同じ所まで残す。初めから違えば、初めから
    func testPlainModelKeepsTheCommonHead() {
        XCTAssertEqual(plan([1, 2, 3, 4], [1, 2, 9, 9, 9]), .keep(2))
        XCTAssertEqual(plan([7, 2, 3], [1, 2, 3]), .startOver)
        // 今の並びが前より短い
        XCTAssertEqual(plan([1, 2, 3, 4, 5, 6], [1, 2, 3, 4]), .keep(3))
        // 前の並びが丸ごと今の頭
        XCTAssertEqual(plan([1, 2, 3], [1, 2, 3, 4, 5]), .keep(3))
    }

    /// 写しを使うモデル: 写し 1 = 3、写し 2 = 6 (並びは 1…8)
    func testRecurrentModelRestoresTheRightCheckpoint() {
        let previous: [Int32] = [1, 2, 3, 4, 5, 6, 7, 8]
        let checkpoints = [3, 6]
        // 前の並びが丸ごと今の頭: そのまま続きから
        XCTAssertEqual(plan(previous, previous + [9, 10], checkpoints, recurrent: true), .keep(8))
        // 写しまで全部同じで、その後で違う (写し 2 より後で違う) → 写し 2 から
        XCTAssertEqual(plan(previous, [1, 2, 3, 4, 5, 6, 7, 0], checkpoints, recurrent: true), .restore(count: 6))
        // 写しの位置ちょうどまで同じ → その写しから
        XCTAssertEqual(plan(previous, [1, 2, 3, 4, 5, 6, 0], checkpoints, recurrent: true), .restore(count: 6))
        // 写し 1 と 2 の間で違う → 写し 1 から
        XCTAssertEqual(plan(previous, [1, 2, 3, 4, 0], checkpoints, recurrent: true), .restore(count: 3))
        // 写し 1 より前で違う → 初めから
        XCTAssertEqual(plan(previous, [1, 2, 0], checkpoints, recurrent: true), .startOver)
        // 写しが無い → 初めから
        XCTAssertEqual(plan(previous, [1, 2, 3, 4, 0], [], recurrent: true), .startOver)
        // 今の並びが前より短い (最後の 1 つは読むので、同じ数は 4) → 写し 1 から
        XCTAssertEqual(plan(previous, [1, 2, 3, 4, 5], checkpoints, recurrent: true), .restore(count: 3))
    }

    /// 写しを足す: 今の位置以上の古い写しは捨てる。上限を超えたら、いちばん手前 (指示の文の終わり) は残して、次から捨てる
    func testCheckpointsAfterSaving() {
        XCTAssertEqual(LLMCacheReuse.checkpointsAfterSaving([], newCount: 5, limit: 4), [5])
        XCTAssertEqual(LLMCacheReuse.checkpointsAfterSaving([3, 6, 9], newCount: 6, limit: 4), [3, 6])
        XCTAssertEqual(LLMCacheReuse.checkpointsAfterSaving([3, 6, 9, 12], newCount: 15, limit: 4), [3, 9, 12, 15])
        XCTAssertEqual(LLMCacheReuse.checkpointsAfterSaving([3, 9, 12, 15], newCount: 20, limit: 4), [3, 12, 15, 20])
    }

    /// 決めた事の後に残す写し: 初めから → 空。残す・戻す → その位置以下だけ
    func testCheckpointsAfterAPlan() {
        XCTAssertEqual(LLMCacheReuse.checkpointsAfter(.startOver, checkpoints: [3, 6]), [])
        XCTAssertEqual(LLMCacheReuse.checkpointsAfter(.keep(5), checkpoints: [3, 6]), [3])
        XCTAssertEqual(LLMCacheReuse.checkpointsAfter(.keep(6), checkpoints: [3, 6]), [3, 6])
        XCTAssertEqual(LLMCacheReuse.checkpointsAfter(.restore(count: 3), checkpoints: [3, 6]), [3])
    }

    /// 筋書き: 写し [3800, 4300] → 4000 で分かれて 3800 へ戻す → 今度の並びを 4500 まで読んで写す →
    /// 次の回は、古い並びの 4300 へ戻さない (今度の並びの写しだけを使う)
    func testAnOldCheckpointIsNotUsedAfterRestoring() {
        func sequence(_ count: Int, changeFrom: Int, value: Int32) -> [Int32] {
            (0..<count).map { $0 < changeFrom ? Int32($0) : value }
        }
        let old = sequence(4400, changeFrom: 4400, value: 0)
        var checkpoints = [3800, 4300]
        // 今度の並びは 4000 から違う
        let now = sequence(4600, changeFrom: 4000, value: -1)
        let first = LLMCacheReuse.plan(previous: old, current: now, checkpoints: checkpoints, usesCheckpoints: true)
        XCTAssertEqual(first, .restore(count: 3800))
        checkpoints = LLMCacheReuse.checkpointsAfter(first, checkpoints: checkpoints)
        XCTAssertEqual(checkpoints, [3800])
        // 3800 から 4500 まで読み、4500 で写す
        checkpoints = LLMCacheReuse.checkpointsAfterSaving(checkpoints, newCount: 4500, limit: 4)
        XCTAssertEqual(checkpoints, [3800, 4500])
        // 次の回: 今度の並びと 4450 まで同じ → 4500 は越えるので使えず、3800 へ戻す (古い 4300 は残っていない)
        let readNow = Array(now.prefix(4500))
        let next = sequence(4600, changeFrom: 4450, value: -2).enumerated().map { $0.offset < 4450 ? readNow[$0.offset] : $0.element }
        let second = LLMCacheReuse.plan(previous: readNow, current: next, checkpoints: checkpoints, usesCheckpoints: true)
        XCTAssertEqual(second, .restore(count: 3800))
        // 写しを捨て忘れていたら、古い 4300 へ戻してしまう (それを選ばない事を、残っていた場合と比べて見る)
        let wrong = LLMCacheReuse.plan(previous: readNow, current: next, checkpoints: [3800, 4300, 4500], usesCheckpoints: true)
        XCTAssertEqual(wrong, .restore(count: 4300), "the scenario would pick the stale checkpoint if it were kept")
    }
}
