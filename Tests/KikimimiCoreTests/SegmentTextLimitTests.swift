import XCTest
@testable import KikimimiCore

/// 区間 1 つの文と訳の上限 (`SegmentTextLimit`)。
/// 読み込みの 3 つの道 (loadAll・load・loadVersion) は、上限を超える文の在る結果を断り、
/// アプリが書く道 (行を直す・訳を直す・監査の直し・機械の訳) は、上限を超える文を区間に入れない
final class SegmentTextLimitTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-segment-limit-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private var store: LibraryStore { LibraryStore(root: root) }
    private let max = SegmentTextLimit.maxLength

    private func document(text: String, translation: String? = nil) -> SavedDocument {
        let segment = TranscriptSegment(start: 0, end: 1, text: text, translation: translation)
        let next = TranscriptSegment(start: 1, end: 2, text: "next")
        return SavedDocument(title: "limit", createdAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
                             transcript: Transcript(sourceName: "m.wav", segments: [segment, next], duration: 2, elapsed: 1))
    }

    /// 保存して、版を 1 つ残し、3 つの道で読む。読めた数 (load・loadVersion・loadAll) と、とっておいたファイルの数を返す
    private func readBack(_ doc: SavedDocument) throws -> (load: Bool, version: Bool, all: Bool, setAside: Int) {
        let saved = try store.addVersion(to: doc, label: "v", origin: .manual)
        let versionID = try XCTUnwrap(saved.versions.first?.id)
        // loadAll は読めないファイルの名前を変えるので、ほかの 2 つを先に読む
        let one = store.load(id: doc.id) != nil
        let version = (try? store.loadVersion(documentID: doc.id, versionID: versionID)) != nil
        let all = store.loadAll()
        return (one, version, all.documents.contains { $0.id == doc.id }, all.setAside.count)
    }

    // MARK: 読み込み

    func testTextAtTheLimitIsRead() throws {
        let read = try readBack(document(text: String(repeating: "a", count: max)))
        XCTAssertTrue(read.load)
        XCTAssertTrue(read.version)
        XCTAssertTrue(read.all)
        XCTAssertEqual(read.setAside, 0)
    }

    func testTextOverTheLimitIsRefusedByAllThreeWays() throws {
        let doc = document(text: String(repeating: "a", count: max + 1))
        let read = try readBack(doc)
        XCTAssertFalse(read.load, "load(id:) returns nil")
        XCTAssertFalse(read.version, "loadVersion throws")
        XCTAssertFalse(read.all, "loadAll does not read it")
        XCTAssertEqual(read.setAside, 1, "loadAll sets the file aside")
        let names = try FileManager.default.contentsOfDirectory(atPath: store.folder(for: doc.id).path)
        XCTAssertFalse(names.contains(LibraryStore.documentFileName))
        XCTAssertTrue(names.contains { $0.hasPrefix("document.unreadable-") })
    }

    func testTranslationAtTheLimitIsRead() throws {
        let read = try readBack(document(text: "a", translation: String(repeating: "あ", count: max)))
        XCTAssertTrue(read.load)
        XCTAssertTrue(read.version)
        XCTAssertTrue(read.all)
        XCTAssertEqual(read.setAside, 0)
    }

    func testTranslationOverTheLimitIsRefusedByAllThreeWays() throws {
        let read = try readBack(document(text: "a", translation: String(repeating: "あ", count: max + 1)))
        XCTAssertFalse(read.load)
        XCTAssertFalse(read.version)
        XCTAssertFalse(read.all)
        XCTAssertEqual(read.setAside, 1)
    }

    /// 元に戻すと区間に入る文 (行の直しの聞き取った文・直した訳の前の機械の訳・監査の直しの前の文) も見る
    func testTextsThatComeBackOnRevertAreChecked() {
        let long = String(repeating: "a", count: max + 1)
        var t = document(text: "short").transcript
        XCTAssertFalse(SegmentTextLimit.refuses(t))
        let id = t.segments[0].id
        t.lineEdits = [LineEdit(segmentID: id, heard: long, edited: "short")]
        XCTAssertTrue(SegmentTextLimit.refuses(t), "heard text of a line edit")
        t.lineEdits = nil
        t.translationReview = [TranslationNote(head: id, signature: "s", origin: TranslationNote.edited, machine: long)]
        XCTAssertTrue(SegmentTextLimit.refuses(t), "machine translation kept under an edited one")
        t.translationReview = nil
        var original = t.segments[0]
        original.text = long
        t.audit = AuditReport(changes: [AuditChange(kind: .fix, origin: .llm, original: original, replacement: "short",
                                                    reason: "r", isConfident: true, isApplied: true)],
                              model: nil, reviewedCount: 1)
        XCTAssertTrue(SegmentTextLimit.refuses(t), "text before an audit fix")
    }

    /// 字の数は、見た目の 1 字で数える (絵文字の組み合わせも 1 字)
    func testCountsCharactersNotUTF16() {
        let family = "👨‍👩‍👧"
        XCTAssertTrue(SegmentTextLimit.fits(String(repeating: family, count: max)))
        XCTAssertFalse(SegmentTextLimit.fits(String(repeating: family, count: max + 1)))
    }

    // MARK: アプリが書く道

    func testLineEditKeepsTheSavedTextWithinTheLimit() {
        var t = document(text: "short").transcript
        let id = t.segments[0].id
        XCTAssertTrue(t.setLineText(String(repeating: "b", count: max + 50), forSegment: id))
        XCTAssertEqual(t.segments[0].text.count, max)
        XCTAssertEqual(t.lineEdit(forSegment: id)?.edited.count, max)
        XCTAssertFalse(SegmentTextLimit.refuses(t))
        // 切った所が空白なら、後ろの空白は残さない
        let spaced = String(repeating: "c", count: max - 1) + " " + String(repeating: "d", count: 20)
        XCTAssertEqual(LineEdit.normalized(spaced), String(repeating: "c", count: max - 1))
    }

    func testTranslationEditKeepsTheSavedTextWithinTheLimit() {
        var t = document(text: "short", translation: "みじかい").transcript
        let id = t.segments[0].id
        XCTAssertNotNil(t.setUserTranslation(String(repeating: "あ", count: max + 50), for: id))
        XCTAssertEqual(t.segments[0].translation?.count, max)
        XCTAssertFalse(SegmentTextLimit.refuses(t))
    }

    func testAuditFixOverTheLimitIsNotApplied() {
        var t = document(text: "short").transcript
        let change = AuditChange(kind: .fix, origin: .llm, original: t.segments[0],
                                 replacement: String(repeating: "e", count: max + 1), reason: "r", isConfident: true)
        XCTAssertFalse(t.apply(change))
        XCTAssertEqual(t.segments[0].text, "short")
        let fits = AuditChange(kind: .fix, origin: .llm, original: t.segments[0],
                               replacement: String(repeating: "e", count: max), reason: "r", isConfident: true)
        XCTAssertTrue(t.apply(fits))
    }

    func testMachineTranslationOverTheLimitIsNotPlaced() {
        var t = document(text: "short").transcript
        let id = t.segments[0].id
        let sources = [id: "short"]
        XCTAssertFalse(t.apply(TranslationResult(head: id, covers: [], text: String(repeating: "あ", count: max + 1)),
                               sources: sources))
        XCTAssertNil(t.segments[0].translation)
        XCTAssertTrue(t.apply(TranslationResult(head: id, covers: [], text: String(repeating: "あ", count: max)),
                              sources: sources))
    }

    /// 入力の欄: 上限を超えて長くなる入力は受けない。短くする編集は受ける (設定の欄と同じ決まり)
    func testFieldValue() {
        let full = String(repeating: "a", count: max)
        XCTAssertEqual(SegmentTextLimit.fieldValue(new: full, old: ""), full)
        XCTAssertEqual(SegmentTextLimit.fieldValue(new: full + "b", old: full), full)
        XCTAssertEqual(SegmentTextLimit.fieldValue(new: String(repeating: "a", count: max + 5), old: "x"), "x")
        let over = String(repeating: "a", count: max + 9)
        XCTAssertEqual(SegmentTextLimit.fieldValue(new: String(over.dropLast()), old: over), String(over.dropLast()))
    }

    /// 入力の欄: 断ったか (欄の下に 1 行を出すか) の決め。断るのは、上限を超えて長くなる入力だけ
    func testFieldResult() {
        let full = String(repeating: "a", count: max)
        let over = String(repeating: "a", count: max + 9)
        // 断る: 上限を超えて長くなる
        let refused = SegmentTextLimit.fieldResult(new: full + "b", old: full)
        XCTAssertEqual(refused.kept, full)
        XCTAssertTrue(refused.refused)
        let pasted = SegmentTextLimit.fieldResult(new: String(repeating: "a", count: max + 5), old: "x")
        XCTAssertEqual(pasted.kept, "x")
        XCTAssertTrue(pasted.refused)
        // 受ける: 上限の内 (ちょうど上限も)・空にする
        XCTAssertEqual(SegmentTextLimit.fieldResult(new: full, old: "").kept, full)
        XCTAssertFalse(SegmentTextLimit.fieldResult(new: full, old: "").refused)
        XCTAssertFalse(SegmentTextLimit.fieldResult(new: "", old: full).refused)
        XCTAssertFalse(SegmentTextLimit.fieldResult(new: "abc", old: "ab").refused)
        // 受ける: 上限を超えていても、短くなる編集・長さの変わらない編集
        let shorter = SegmentTextLimit.fieldResult(new: String(over.dropLast()), old: over)
        XCTAssertEqual(shorter.kept, String(over.dropLast()))
        XCTAssertFalse(shorter.refused)
        XCTAssertFalse(SegmentTextLimit.fieldResult(new: String(over.dropLast()) + "b", old: over).refused)
    }

    /// 断った時の 1 行: 数は、画面の言語の区切りで出る
    func testRefusalNotice() {
        let saved = L10n.language
        defer { L10n.language = saved }
        L10n.language = .ja
        XCTAssertEqual(SegmentTextLimit.refusalNotice(), "この欄は 10,000 字までなので、入力した分は入っていません。")
        L10n.language = .en
        XCTAssertEqual(SegmentTextLimit.refusalNotice(),
                       "This field takes up to 10,000 characters, so what you entered was not added.")
        L10n.language = .de
        XCTAssertTrue(SegmentTextLimit.refusalNotice().contains("10.000"), SegmentTextLimit.refusalNotice())
    }
}
