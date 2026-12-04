import XCTest
@testable import KikimimiCore

/// 話者の数を指定した時の分け直し (SpeakerClustering) と、行への話者の付け方 (SpeakerAssign)
final class SpeakerClusteringTests: XCTestCase {
    private typealias Span = DiarizationOutput.Span

    /// 声の向き (3 人分) と、少しのずれ
    private func voice(_ who: Int, _ wobble: Float = 0) -> [Float] {
        var v: [Float] = [0, 0, 0, 0]
        v[who] = 1
        v[3] = wobble
        return v
    }

    func testThreeVoicesAreSplitEvenWhenTheWorkerFoundTwo() {
        // 作業役は 2 人 (0・1) と見たが、本当は 3 人 (1 と 2 が混ざっている)
        let spans = [Span(start: 0, end: 5, speaker: 0, embedding: voice(0)),
                     Span(start: 5, end: 10, speaker: 1, embedding: voice(1)),
                     Span(start: 10, end: 15, speaker: 1, embedding: voice(2)),
                     Span(start: 15, end: 20, speaker: 0, embedding: voice(0, 0.1)),
                     Span(start: 20, end: 25, speaker: 1, embedding: voice(1, 0.1)),
                     Span(start: 25, end: 30, speaker: 1, embedding: voice(2, 0.1))]
        XCTAssertEqual(SpeakerClustering.cluster(spans, count: 3), [0, 1, 2, 0, 1, 2])
        XCTAssertEqual(SpeakerClustering.cluster(spans, count: 1), [0, 0, 0, 0, 0, 0])
    }

    func testAnOutlierDoesNotTakeAWholeSpeaker() {
        // 2.5 秒だけの外れた区切り (どの声からも遠い) が在っても、3 人の声を分ける (本物の 3 人の音声で起きた形)
        var spans: [Span] = []
        for k in 0..<9 { spans.append(Span(start: Double(k) * 5, end: Double(k) * 5 + 5, speaker: 0, embedding: voice(k % 3))) }
        spans.append(Span(start: 50, end: 52.5, speaker: 0, embedding: [0.5, 0.5, 0.5, -0.5]))
        let labels = SpeakerClustering.cluster(spans, count: 3)
        XCTAssertEqual(Array(labels.prefix(9)), [0, 1, 2, 0, 1, 2, 0, 1, 2])
        XCTAssertTrue((0...2).contains(labels[9]))
    }

    func testShortAndFeaturelessSpansGoToTheNearestSpeaker() {
        let spans = [Span(start: 0, end: 5, speaker: 0, embedding: voice(0)),
                     Span(start: 5, end: 10, speaker: 1, embedding: voice(1)),
                     Span(start: 10, end: 10.3, speaker: 1, embedding: voice(0)),   // 短い: 声の近い 0 へ
                     Span(start: 11, end: 12, speaker: 1, embedding: []),          // 特徴なし: 作業役で同じ番号 (1) の多い方へ
                     Span(start: 12, end: 17, speaker: 0, embedding: voice(0, 0.2))]
        XCTAssertEqual(SpeakerClustering.cluster(spans, count: 2), [0, 1, 0, 1, 0])
    }

    func testFewerSpansThanSpeakersAndNoFeatures() {
        let two = [Span(start: 0, end: 5, speaker: 0, embedding: voice(0)),
                   Span(start: 5, end: 10, speaker: 0, embedding: voice(1))]
        // 区切りが 2 つなら、4 人を頼んでも 2 人
        XCTAssertEqual(SpeakerClustering.cluster(two, count: 4), [0, 1])
        // 特徴が 1 つも無い時は、作業役の番号のまま (頼んだ数の中に詰める)
        let bare = [Span(start: 0, end: 5, speaker: 3), Span(start: 5, end: 9, speaker: 1)]
        XCTAssertEqual(SpeakerClustering.cluster(bare, count: 2), [0, 1])
        XCTAssertEqual(SpeakerClustering.cluster([], count: 2), [])
    }

    func testManySpansStayFast() {
        // 3000 区切り (2 時間ほど): 長い順に 600 を分け、残りは近い中心へ
        var spans: [Span] = []
        for k in 0..<3000 {
            spans.append(Span(start: Double(k) * 2, end: Double(k) * 2 + 1 + Double(k % 5) * 0.2, speaker: k % 2,
                              embedding: voice(k % 3, Float(k % 7) * 0.01)))
        }
        let started = Date()
        let labels = SpeakerClustering.cluster(spans, count: 3)
        XCTAssertLessThan(Date().timeIntervalSince(started), 30)
        XCTAssertEqual(Set(labels), [0, 1, 2])
        XCTAssertEqual(labels[3], labels[0])
    }

    // MARK: 行へ付ける

    private func segment(_ start: Double, _ end: Double) -> TranscriptSegment {
        TranscriptSegment(start: start, end: end, text: "x")
    }

    func testLongestOverlapWinsAndNearbyWithinOneSecond() {
        let spans = [Span(start: 0, end: 4, speaker: 0), Span(start: 4, end: 10, speaker: 1),
                     Span(start: 20, end: 22, speaker: 0), Span(start: 22, end: 24, speaker: 1)]
        let segments = [segment(1, 6),     // 0 と 3 秒、1 と 2 秒 → 0
                        segment(3, 9),     // 1 と 5 秒 → 1
                        segment(21, 23),   // 同じ 1 秒ずつ → 先に始まる 0
                        segment(10.5, 11), // 重なりなし、0.5 秒前に 1 → 1
                        segment(14, 15),   // 1 秒より遠い → 付けない
                        segment(25, 24)]   // 終わりが始まりより前 (壊れた区間) → 付けない
        let result = SpeakerAssign.assign(segments, spans: spans)
        XCTAssertEqual(result[segments[0].id], 0)
        XCTAssertEqual(result[segments[1].id], 1)
        XCTAssertEqual(result[segments[2].id], 0)
        XCTAssertEqual(result[segments[3].id], 1)
        XCTAssertNil(result[segments[4].id])
        XCTAssertEqual(result[segments[5].id], 1)
        // labels を渡すと、そちらの番号
        let relabeled = SpeakerAssign.assign([segments[1]], spans: spans, labels: [2, 3, 2, 3])
        XCTAssertEqual(relabeled[segments[1].id], 3)
        XCTAssertTrue(SpeakerAssign.assign(segments, spans: []).isEmpty)
    }

    func testAssignIsFastForLongResults() {
        let spans = (0..<5000).map { Span(start: Double($0) * 2, end: Double($0) * 2 + 2, speaker: $0 % 3) }
        let segments = (0..<50_000).map { segment(Double($0) * 0.2, Double($0) * 0.2 + 0.3) }
        let started = Date()
        let result = SpeakerAssign.assign(segments, spans: spans)
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
        XCTAssertEqual(result.count, 50_000)
    }
}
