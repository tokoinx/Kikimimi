import XCTest
@testable import KikimimiCore

/// アプリの確認の、「知らせの文が残る」を見る段の合否 (人の入力で閉じた時は通し、黙って消えた時は落とす)
final class NoticeKeptVerdictTests: XCTestCase {
    func testKeptPasses() {
        let verdict = NoticeKeptVerdict.judge(setRightAfter: true, stillThere: true, personInput: nil)
        XCTAssertEqual(verdict, .kept)
        XCTAssertTrue(verdict.passed)
    }

    /// 残っていれば、人の入力が届いていても、残った事として通す
    func testKeptWinsOverAPersonInput() {
        let verdict = NoticeKeptVerdict.judge(setRightAfter: true, stillThere: true,
                                              personInput: (input: "a key press", info: "keyCode 36"))
        XCTAssertEqual(verdict, .kept)
    }

    /// 消えていても、直前に人の入力が届いていれば、通して、その入力を書く
    func testClosedByAPersonPasses() {
        let verdict = NoticeKeptVerdict.judge(setRightAfter: true, stillThere: false,
                                              personInput: (input: "a key press", info: "keyCode 36"))
        XCTAssertEqual(verdict, .closedByPerson(input: "a key press", info: "keyCode 36"))
        XCTAssertTrue(verdict.passed)
        XCTAssertEqual(verdict.detail, "closed by a key press from a person during the check (keyCode 36)")
    }

    /// 消えていて、人の入力が届いていなければ、アプリの側が黙って消したので落とす
    func testClearedWithoutAPersonFails() {
        let verdict = NoticeKeptVerdict.judge(setRightAfter: true, stillThere: false, personInput: nil)
        XCTAssertEqual(verdict, .clearedSilently)
        XCTAssertFalse(verdict.passed)
    }

    /// 頼んだ直後に入っていなければ、後で何が在っても落とす
    func testNotSetFailsWhateverComesLater() {
        let inputs: [(input: String, info: String)?] = [nil, (input: "a mouse click", info: "left button")]
        for still in [true, false] {
            for input in inputs {
                let verdict = NoticeKeptVerdict.judge(setRightAfter: false, stillThere: still, personInput: input)
                XCTAssertEqual(verdict, .notSet)
                XCTAssertFalse(verdict.passed)
            }
        }
    }
}
