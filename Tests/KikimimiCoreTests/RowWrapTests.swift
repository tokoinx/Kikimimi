import XCTest
@testable import KikimimiCore

/// 部品をまとまりごと次の行へ送る時の、行の分け方 (RowWrap) の試験
final class RowWrapTests: XCTestCase {
    func testNoItemsMakeNoLines() {
        XCTAssertEqual(RowWrap.lines(widths: [], available: 100, spacing: 12, maxLines: 3), [])
    }

    func testEverythingFitsOnOneLine() {
        // 100 + 12 + 80 + 12 + 60 = 264
        XCTAssertEqual(RowWrap.lines(widths: [100, 80, 60], available: 264, spacing: 12, maxLines: 3), [[0, 1, 2]])
    }

    func testOnePointShortSendsTheLastItemToTheNextLine() {
        XCTAssertEqual(RowWrap.lines(widths: [100, 80, 60], available: 263, spacing: 12, maxLines: 3), [[0, 1], [2]])
    }

    func testRoundingWithinTheToleranceStillFits() {
        // 264.4 は、使える幅 264 を 0.4 pt だけ超える (丸めのずれ)。次の行へ送らない
        XCTAssertEqual(RowWrap.lines(widths: [100.4, 80, 60], available: 264, spacing: 12, maxLines: 3), [[0, 1, 2]])
    }

    func testItemsWrapAsWholeUnits() {
        // 幅 200 の行: 120 | 120 | 120 (120 + 12 + 120 = 252 は入らない)
        XCTAssertEqual(RowWrap.lines(widths: [120, 120, 120], available: 200, spacing: 12, maxLines: 3), [[0], [1], [2]])
    }

    func testTheLastAllowedLineTakesTheRest() {
        // 上限が 2 行の時: 2 行目には、入りきらなくても残りを全部並べる
        XCTAssertEqual(RowWrap.lines(widths: [120, 120, 120, 120], available: 200, spacing: 12, maxLines: 2), [[0], [1, 2, 3]])
    }

    func testOneLineLimitNeverWraps() {
        XCTAssertEqual(RowWrap.lines(widths: [120, 120, 120], available: 10, spacing: 12, maxLines: 1), [[0, 1, 2]])
        // 上限が 0 以下でも、1 行とみなす
        XCTAssertEqual(RowWrap.lines(widths: [120, 120], available: 10, spacing: 12, maxLines: 0), [[0, 1]])
    }

    func testAnItemWiderThanTheLineStaysAloneOnItsLine() {
        XCTAssertEqual(RowWrap.lines(widths: [300, 50, 50], available: 200, spacing: 12, maxLines: 3), [[0], [1, 2]])
    }

    func testZeroWidthAsksForOneItemPerLineUpToTheLimit() {
        // macOS が、とても狭い幅で高さを尋ねた時の形: 行は上限までしか増えない
        XCTAssertEqual(RowWrap.lines(widths: [50, 50, 50, 50, 50], available: 0, spacing: 12, maxLines: 3), [[0], [1], [2, 3, 4]])
    }

    func testAnEndlessLineKeepsEverythingTogether() {
        XCTAssertEqual(RowWrap.lines(widths: [500, 500, 500], available: .infinity, spacing: 12, maxLines: 3), [[0, 1, 2]])
    }

    func testEveryItemIsPlacedOnceAndInOrder() {
        let widths: [Double] = [40, 90, 15, 120, 60, 75, 30, 110]
        for available in stride(from: 0.0, through: 700.0, by: 35.0) {
            for limit in 1...4 {
                let lines = RowWrap.lines(widths: widths, available: available, spacing: 8, maxLines: limit)
                XCTAssertEqual(lines.flatMap { $0 }, Array(widths.indices), "available \(available), limit \(limit)")
                XCTAssertLessThanOrEqual(lines.count, limit, "available \(available), limit \(limit)")
                XCTAssertFalse(lines.contains { $0.isEmpty }, "available \(available), limit \(limit)")
                // 上限の行より前の行は、どれも使える幅に収まる (1 つだけで広い部品の行を除く)
                for line in lines.dropLast() where line.count > 1 {
                    let used = line.map { widths[$0] }.reduce(0, +) + 8 * Double(line.count - 1)
                    XCTAssertLessThanOrEqual(used, available + RowWrap.tolerance, "available \(available), limit \(limit)")
                }
            }
        }
    }
}
