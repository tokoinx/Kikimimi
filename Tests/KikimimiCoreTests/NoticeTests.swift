import XCTest
@testable import KikimimiCore

/// 知らせの窓の中身 (文と、関わるファイル。いつも一緒に入れる)
final class NoticeTests: XCTestCase {
    private let a = URL(fileURLWithPath: "/tmp/a/document.unreadable-1.json")
    private let b = URL(fileURLWithPath: "/tmp/b/document.json")

    func testAppendKeepsFilesWithTheMessage() {
        var notice = Notice()
        notice.append("first", files: [a])
        XCTAssertEqual(notice.message, "first")
        XCTAssertEqual(notice.files, [a])
        notice.append("second", files: [b])
        XCTAssertEqual(notice.message, "first\n\nsecond")
        XCTAssertEqual(notice.files, [a, b])
    }

    func testAppendAfterAPlainMessageKeepsTheMessage() {
        var notice = Notice()
        notice.set("other notice")
        notice.append("files", files: [a])
        XCTAssertEqual(notice.message, "other notice\n\nfiles")
        XCTAssertEqual(notice.files, [a])
    }

    /// ほかの所が別の知らせを入れた時・知らせを消した時は、前のファイルが残らない
    func testSettingAMessageClearsFiles() {
        var notice = Notice()
        notice.append("files", files: [a, b])
        notice.set("another notice")
        XCTAssertEqual(notice.message, "another notice")
        XCTAssertTrue(notice.files.isEmpty)
        notice.append("files", files: [a])
        notice.set(nil)
        XCTAssertNil(notice.message)
        XCTAssertTrue(notice.files.isEmpty)
    }

    func testEmptyTextChangesNothing() {
        var notice = Notice()
        notice.append("", files: [a])
        XCTAssertNil(notice.message)
        XCTAssertTrue(notice.files.isEmpty)
    }
}
