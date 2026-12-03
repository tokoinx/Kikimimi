import XCTest
@testable import KikimimiCore

/// 保存した結果の名前・フォルダ・タグを整える決まりと、左の一覧の並び (LibraryLabels)
final class LibraryLabelsTests: XCTestCase {
    // MARK: 名前

    func testTitleIsOneTidyLine() {
        XCTAssertEqual(LibraryLabels.title("  会議の\n録音\t 2026 \r\n "), "会議の 録音 2026")
        XCTAssertEqual(LibraryLabels.title("a\u{0}b\u{7}c"), "a b c", "control characters become spaces")
        XCTAssertEqual(LibraryLabels.title("a\u{2028}b"), "a b")
        XCTAssertEqual(LibraryLabels.title("talk.m4a"), "talk.m4a")
    }

    func testEmptyOrBlankTitleIsRefused() {
        for text in ["", " ", "\n\t", "\u{3000}", "\u{200B}\u{200E}", "\u{202E}", "\u{0}\u{1}"] {
            XCTAssertNil(LibraryLabels.title(text), text.debugDescription)
        }
    }

    func testLongTitleIsCutWithoutATrailingSpace() {
        let long = String(repeating: "あ", count: 500)
        XCTAssertEqual(LibraryLabels.title(long)?.count, LibraryLabels.maxTitleLength)
        // 上限の所に空白が来ても、終わりに空白を残さない
        let spaced = String(repeating: "x", count: LibraryLabels.maxTitleLength - 1) + " yz"
        let cut = LibraryLabels.title(spaced)
        XCTAssertEqual(cut, String(repeating: "x", count: LibraryLabels.maxTitleLength - 1))
        XCTAssertTrue(LibraryLabels.wouldCut(spaced, limit: LibraryLabels.maxTitleLength))
        XCTAssertFalse(LibraryLabels.wouldCut(String(repeating: "x", count: LibraryLabels.maxTitleLength), limit: LibraryLabels.maxTitleLength))
        XCTAssertFalse(LibraryLabels.wouldCut("  short  ", limit: 10))
        // とても長い文も、すぐ終わる
        let started = Date()
        XCTAssertEqual(LibraryLabels.title(String(repeating: "y ", count: 2_000_000))?.count, LibraryLabels.maxTitleLength - 1)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0)
    }

    /// 文字の向きを変える印・幅の無い空白は除く。絵文字 (つなぐ印つき)・結合文字は、そのまま
    func testDirectionMarksAreRemovedAndEmojiKept() {
        XCTAssertEqual(LibraryLabels.title("abc\u{202E}def\u{202C}"), "abcdef")
        XCTAssertEqual(LibraryLabels.title("\u{200F}שלום\u{200E} talk"), "שלום talk")
        XCTAssertEqual(LibraryLabels.title("👨‍👩‍👧‍👦 家族"), "👨‍👩‍👧‍👦 家族")
        XCTAssertEqual(LibraryLabels.title("cafe\u{301}"), "cafe\u{301}")
        XCTAssertEqual(LibraryLabels.title(String(repeating: "😀", count: 300))?.count, LibraryLabels.maxTitleLength)
    }

    // MARK: フォルダ

    func testFolder() {
        XCTAssertNil(LibraryLabels.folder(nil))
        XCTAssertNil(LibraryLabels.folder("   "))
        XCTAssertEqual(LibraryLabels.folder(" 授業\n2026 "), "授業 2026")
        XCTAssertEqual(LibraryLabels.folder(String(repeating: "f", count: 100))?.count, LibraryLabels.maxFolderLength)
    }

    // MARK: タグ

    func testTagDropsTheHashAndIsShort() {
        XCTAssertEqual(LibraryLabels.tag("#会議"), "会議")
        XCTAssertEqual(LibraryLabels.tag("  ## English  "), "English")
        XCTAssertEqual(LibraryLabels.tag("a#b"), "a#b", "only the head is dropped")
        XCTAssertNil(LibraryLabels.tag("###"))
        XCTAssertNil(LibraryLabels.tag(" # "))
        XCTAssertEqual(LibraryLabels.tag(String(repeating: "t", count: 100))?.count, LibraryLabels.maxTagLength)
        XCTAssertTrue(LibraryLabels.wouldCut("#" + String(repeating: "t", count: 41), limit: LibraryLabels.maxTagLength, isTag: true))
        XCTAssertFalse(LibraryLabels.wouldCut("#" + String(repeating: "t", count: 40), limit: LibraryLabels.maxTagLength, isTag: true))
    }

    func testTagsAreDeduplicatedSortedAndLimited() {
        XCTAssertEqual(LibraryLabels.tags(["b", "#A", "a", " ", "B", "c"]), ["A", "b", "c"],
                       "the first spelling wins, case-insensitively")
        XCTAssertEqual(LibraryLabels.tags(["item 10", "item 9", "Item 1"]), ["Item 1", "item 9", "item 10"],
                       "numbers are compared as numbers")
        let many = (0..<30).map { "tag\($0)" }
        let kept = LibraryLabels.tags(many)
        XCTAssertEqual(kept.count, LibraryLabels.maxTags)
        XCTAssertEqual(Set(kept), Set(many.prefix(LibraryLabels.maxTags)), "the first ones are kept")
        XCTAssertEqual(LibraryLabels.tags(kept), kept, "tidying twice gives the same")
        XCTAssertEqual(LibraryLabels.tags([]), [])
    }

    /// 並べ方は、渡した順・地域に依らず、いつも同じ (同じと見る物も、字の番号で決める)
    func testOrderingIsDeterministic() {
        let names = ["b", "B", "ｂ", "a", "あ", "ア", "10", "9", "Z", "z", "é", "e\u{301}"]
        let sorted = names.sorted(by: LibraryLabels.ordered)
        XCTAssertEqual(names.reversed().sorted(by: LibraryLabels.ordered), sorted)
        XCTAssertEqual(names.shuffled().sorted(by: LibraryLabels.ordered), sorted)
        XCTAssertLessThan(sorted.firstIndex(of: "9")!, sorted.firstIndex(of: "10")!)
        for a in names {
            XCTAssertFalse(LibraryLabels.ordered(a, a))
            for b in names where a != b {
                XCTAssertNotEqual(LibraryLabels.ordered(a, b), LibraryLabels.ordered(b, a), "\(a) vs \(b)")
            }
        }
    }

    // MARK: 一覧の並び

    private let ids = (0..<6).map { _ in UUID() }

    func testGroupsPutLooseResultsFirstThenFoldersByName() {
        let entries = [
            LibraryLabels.Entry(id: ids[0], folder: "Work", tags: []),
            LibraryLabels.Entry(id: ids[1], folder: nil, tags: ["x"]),
            LibraryLabels.Entry(id: ids[2], folder: "archive", tags: []),
            LibraryLabels.Entry(id: ids[3], folder: "Work", tags: ["X"]),
            LibraryLabels.Entry(id: ids[4], folder: nil, tags: []),
            LibraryLabels.Entry(id: ids[5], folder: "folder 10", tags: [])
        ]
        let groups = LibraryLabels.groups(entries)
        XCTAssertEqual(groups.map(\.folder), [nil, "archive", "folder 10", "Work"])
        XCTAssertEqual(groups.map(\.ids), [[ids[1], ids[4]], [ids[2]], [ids[5]], [ids[0], ids[3]]],
                       "each group keeps the list order")
        XCTAssertEqual(groups.flatMap(\.ids).count, entries.count)
        XCTAssertEqual(Set(groups.map(\.id)).count, groups.count)
        XCTAssertEqual(LibraryLabels.allFolders(entries), ["archive", "folder 10", "Work"])
        XCTAssertEqual(LibraryLabels.allTags(entries), ["x"], "the first spelling in list order")

        // タグで絞る: 大文字と小文字を区別しない。空のまとまりは出さない
        let filtered = LibraryLabels.groups(entries, tagFilter: "X")
        XCTAssertEqual(filtered.map(\.folder), [nil, "Work"])
        XCTAssertEqual(filtered.map(\.ids), [[ids[1]], [ids[3]]])
        XCTAssertEqual(LibraryLabels.groups(entries, tagFilter: "none"), [])
    }

    func testNoFolderGivesOneGroupInListOrder() {
        let entries = ids.map { LibraryLabels.Entry(id: $0, folder: nil, tags: []) }
        XCTAssertEqual(LibraryLabels.groups(entries), [LibraryLabels.Group(folder: nil, ids: ids)])
        XCTAssertEqual(LibraryLabels.groups([]), [])
        // 同じ id が 2 度在っても、1 度だけ
        XCTAssertEqual(LibraryLabels.groups(entries + entries).flatMap(\.ids), ids)
    }

    func testGroupsAreTheSameForAnyFolderOrder() {
        let folders = ["b", "a", "C", "a", nil, "b"]
        let entries = zip(ids, folders).map { LibraryLabels.Entry(id: $0, folder: $1, tags: []) }
        let first = LibraryLabels.groups(entries)
        // 並びは、フォルダの名前で決まる (一覧の順を変えても、まとまりの順は同じ)
        XCTAssertEqual(LibraryLabels.groups(entries.reversed()).map(\.folder), first.map(\.folder))
        XCTAssertEqual(first.map(\.folder), [nil, "a", "b", "C"])
    }
}
