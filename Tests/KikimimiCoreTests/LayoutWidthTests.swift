import XCTest
@testable import KikimimiCore

/// LAYOUT CHECK の横の見張りの、数だけの計算 (LayoutWidth・LayoutProblems) の試験
final class LayoutWidthTests: XCTestCase {
    func testInsideTheEdgeIsNotPast() {
        XCTAssertEqual(LayoutWidth.pastRight(itemMaxX: 870, edge: 880), 0)
        XCTAssertEqual(LayoutWidth.pastLeft(itemMinX: 230, edge: 220), 0)
    }

    func testWithinTheSlackIsNotPast() {
        XCTAssertEqual(LayoutWidth.pastRight(itemMaxX: 880.5, edge: 880), 0)
        XCTAssertEqual(LayoutWidth.pastLeft(itemMinX: 219.5, edge: 220), 0)
    }

    func testPastTheEdgeGivesThePoints() {
        XCTAssertEqual(LayoutWidth.pastRight(itemMaxX: 998, edge: 880), 118)
        XCTAssertEqual(LayoutWidth.pastRight(itemMaxX: 880.6, edge: 880), 0.6, accuracy: 0.0001)
        XCTAssertEqual(LayoutWidth.pastLeft(itemMinX: 198, edge: 220), 22)
    }

    func testExcess() {
        // 欄の字を描く幅 166 pt に、210 pt の薄い字
        XCTAssertEqual(LayoutWidth.excess(210, over: 166), 44)
        XCTAssertEqual(LayoutWidth.excess(166.4, over: 166), 0)
        XCTAssertEqual(LayoutWidth.excess(120, over: 166), 0)
    }

    func testAligned() {
        XCTAssertTrue(LayoutWidth.aligned(880, 880))
        XCTAssertTrue(LayoutWidth.aligned(879, 880))
        XCTAssertFalse(LayoutWidth.aligned(870, 880))
        XCTAssertFalse(LayoutWidth.aligned(890, 880))
    }

    func testPoints() {
        XCTAssertEqual(LayoutWidth.points(117.6), 118)
        XCTAssertEqual(LayoutWidth.points(-0.4), 0)
    }

    func testProblemsKeepTheLargestOfTheSameKey() {
        var problems = LayoutProblems()
        problems.add(key: "de|360|bilingual|W1c", amount: 20, text: "a 20")
        problems.add(key: "ru|360|bilingual|W1c", amount: 5, text: "b 5")
        problems.add(key: "de|360|bilingual|W1c", amount: 118, text: "a 118")
        problems.add(key: "de|360|bilingual|W1c", amount: 50, text: "a 50")
        XCTAssertEqual(problems.count, 2)
        XCTAssertEqual(problems.texts(limit: 40), ["a 118", "b 5"])
    }

    func testProblemsAreCutAtTheLimit() {
        var problems = LayoutProblems()
        for i in 0..<45 {
            problems.add(key: "k\(i)", amount: 1, text: "t\(i)")
        }
        let texts = problems.texts(limit: 40)
        XCTAssertEqual(texts.count, 41)
        XCTAssertEqual(texts.first, "t0")
        XCTAssertEqual(texts[39], "t39")
        XCTAssertEqual(texts.last, "… and 5 more width problems")
    }

    func testNoProblems() {
        let problems = LayoutProblems()
        XCTAssertTrue(problems.isEmpty)
        XCTAssertEqual(problems.texts(limit: 40), [])
    }
}
