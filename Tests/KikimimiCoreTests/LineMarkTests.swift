import XCTest
@testable import KikimimiCore

/// 行の色の印 (LineMark): 付ける・外す・取り除く・保存と版で行って戻る・一覧の行・ハイライトの書き出し
final class LineMarkTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-marks-\(UUID().uuidString)", isDirectory: true)
        L10n.language = .en
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        L10n.language = .en
    }

    private func transcript(_ count: Int = 5) -> Transcript {
        let segments = (0..<count).map { i in
            TranscriptSegment(start: Double(i) * 2, end: Double(i) * 2 + 2, text: "Line \(i).",
                              translation: i % 2 == 0 ? "行 \(i)。" : nil, language: "en")
        }
        return Transcript(sourceName: "talk.m4a", segments: segments, language: "en", duration: Double(count) * 2,
                          translationLanguage: "ja")
    }

    // MARK: 付ける・外す・取り除く

    func testSetChangeAndRemove() {
        var t = transcript()
        let ids = t.segments.map(\.id)
        XCTAssertNil(t.marks)
        XCTAssertTrue(t.setMark(.yellow, forSegments: [ids[1], ids[3]]))
        XCTAssertEqual(t.mark(forSegment: ids[1]), .yellow)
        XCTAssertEqual(t.mark(forSegment: ids[3]), .yellow)
        XCTAssertNil(t.mark(forSegment: ids[0]))
        // 同じ色をもう 1 度: 変わらない
        XCTAssertFalse(t.setMark(.yellow, forSegments: [ids[1]]))
        // 色を変える: 1 つの区間に印は 1 つ
        XCTAssertTrue(t.setMark(.pink, forSegments: [ids[1]]))
        XCTAssertEqual(t.mark(forSegment: ids[1]), .pink)
        XCTAssertEqual(t.marks?.filter { $0.segmentID == ids[1] }.count, 1)
        XCTAssertEqual(t.validMarks, [ids[1]: .pink, ids[3]: .yellow])
        // 外す
        XCTAssertTrue(t.setMark(nil, forSegments: [ids[1], ids[3]]))
        XCTAssertNil(t.marks, "no marks are written as nil, not as an empty list")
        XCTAssertFalse(t.setMark(nil, forSegments: [ids[0]]))
        // 無い区間には付けない
        XCTAssertFalse(t.setMark(.green, forSegments: [UUID()]))
        XCTAssertNil(t.marks)
        // 同じ id を 2 回渡しても 1 つ
        XCTAssertTrue(t.setMark(.blue, forSegments: [ids[2], ids[2]]))
        XCTAssertEqual(t.marks?.count, 1)
    }

    func testPruneDropsMissingSegmentsAndDuplicates() {
        var t = transcript()
        let ids = t.segments.map(\.id)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        t.marks = [LineMark(segmentID: ids[0], color: .yellow, date: date), LineMark(segmentID: UUID(), color: .green, date: date),
                   LineMark(segmentID: ids[0], color: .blue, date: date), LineMark(segmentID: ids[2], color: .pink, date: date)]
        // 区間が無い印は無い物、同じ区間は後の物
        XCTAssertEqual(t.validMarks, [ids[0]: .blue, ids[2]: .pink])
        XCTAssertEqual(t.mark(forSegment: ids[0]), .blue)
        t.pruneMarks()
        XCTAssertEqual(t.marks?.map(\.segmentID), [ids[0], ids[2]])
        XCTAssertEqual(t.marks?.map(\.color), [.blue, .pink])
        // 区間を消した後は、その印も取り除く
        t.segments.removeAll { $0.id == ids[0] || $0.id == ids[2] }
        XCTAssertTrue(t.validMarks.isEmpty)
        t.pruneMarks()
        XCTAssertNil(t.marks)
    }

    /// 文を直しても (行を直す・すべて置き換える)、印は区間に残る
    func testLineEditKeepsTheMark() {
        var t = transcript()
        let id = t.segments[1].id
        t.setMark(.green, forSegments: [id])
        XCTAssertTrue(t.setLineText("Changed line.", forSegment: id))
        XCTAssertEqual(t.mark(forSegment: id), .green)
    }

    // MARK: 読み書き

    func testUnknownColourReadsAsYellowAndOldFileLoads() throws {
        let id = UUID()
        let json = """
        {"segmentID": "\(id.uuidString)", "color": "violet", "date": 0}
        """
        let mark = try JSONDecoder().decode(LineMark.self, from: Data(json.utf8))
        XCTAssertEqual(mark.color, .yellow)
        // 印の項目の無い古い結果も読める (nil)
        let old = try JSONDecoder().decode(Transcript.self, from: Data("""
        {"sourceName": "a", "segments": [], "duration": 0, "elapsed": 0}
        """.utf8))
        XCTAssertNil(old.marks)
        // 印が無ければ、"marks" を書かない
        let written = String(decoding: try LibraryStore.encoder().encode(transcript()), as: UTF8.self)
        XCTAssertFalse(written.contains("\"marks\""))
    }

    func testRoundTripThroughSavedDocumentAndVersion() throws {
        var t = transcript()
        let ids = t.segments.map(\.id)
        t.setMark(.yellow, forSegments: [ids[0]], date: Date(timeIntervalSince1970: 1_800_000_000.5))
        t.setMark(.blue, forSegments: [ids[3]], date: Date(timeIntervalSince1970: 1_800_000_001.25))
        let store = LibraryStore(root: root)
        var doc = SavedDocument(title: "talk.m4a", createdAt: Date(timeIntervalSince1970: 1_800_000_000), transcript: t)
        try store.save(doc)
        let json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertTrue(json.contains("\"marks\""))
        XCTAssertTrue(json.contains("\"color\" : \"blue\""))
        XCTAssertEqual(store.load(id: doc.id)?.transcript, t)
        XCTAssertEqual(store.load(id: doc.id)?.transcript.validMarks, [ids[0]: .yellow, ids[3]: .blue])
        XCTAssertEqual(store.load(id: doc.id)?.formatVersion, 1)
        // 版に入り、版から読んでも同じ
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_100))
        let version = try store.loadVersion(documentID: doc.id, versionID: doc.versions[0].id)
        XCTAssertEqual(version.transcript.marks, t.marks)
        // 2 回書いても同じバイト列
        let first = try Data(contentsOf: store.documentURL(for: doc.id))
        try store.save(doc)
        XCTAssertEqual(try Data(contentsOf: store.documentURL(for: doc.id)), first)
        // JSON の書き出しにも入る
        XCTAssertTrue(Exporter.json(t).contains("\"marks\""))
    }

    // MARK: 一覧の行

    func testRowsCarryTheMarkAndMarkedOnlyFilters() {
        var t = transcript(6)
        let ids = t.segments.map(\.id)
        t.setMark(.green, forSegments: [ids[1]])
        t.setMark(.pink, forSegments: [ids[4]])
        let cache = TranscriptRowCache()
        let all = cache.items(of: t, job: UUID(), done: true, bilingual: false, query: "")
        XCTAssertEqual(all.map(\.mark), [nil, .green, nil, nil, .pink, nil])
        let job = UUID()
        let only = cache.items(of: t, job: job, done: true, bilingual: false, query: "", markedOnly: true)
        XCTAssertEqual(only.map(\.id), [ids[1], ids[4]])
        // 検索語と一緒に
        XCTAssertEqual(cache.items(of: t, job: job, done: true, bilingual: false, query: "Line 4", markedOnly: true).map(\.id),
                       [ids[4]])
        // フィラーを隠しても、印は残る
        let hidden = cache.items(of: t, job: job, done: true, bilingual: false, query: "", hideFillers: true, markedOnly: true)
        XCTAssertEqual(hidden.map(\.mark), [.green, .pink])
        // 印が無い時は、何も出ない
        XCTAssertTrue(TranscriptRowCache().items(of: transcript(), job: job, done: true, bilingual: false, query: "",
                                                 markedOnly: true).isEmpty)
    }

    /// 対訳の行: 訳のまとまりの区間のうち、印の在る初めの区間の色
    func testBilingualRowTakesTheFirstMarkOfItsSegments() {
        var t = transcript(4)
        // 0 番の訳が 1 番も含む (1 行にまとまる)
        t.segments[0].translationCovers = [t.segments[1].id]
        let ids = t.segments.map(\.id)
        t.setMark(.blue, forSegments: [ids[1]])
        let rows = TranscriptRowCache().items(of: t, job: UUID(), done: true, bilingual: true, query: "", target: "ja")
        XCTAssertEqual(rows.first?.segmentIDs, [ids[0], ids[1]])
        XCTAssertEqual(rows.first?.mark, .blue)
        t.setMark(.yellow, forSegments: [ids[0]])
        let again = TranscriptRowCache().items(of: t, job: UUID(), done: true, bilingual: true, query: "", target: "ja",
                                               markedOnly: true)
        XCTAssertEqual(again.map(\.id), [ids[0]])
        XCTAssertEqual(again.first?.mark, .yellow)
    }

    /// 印を変えると、一覧は作り直す (覚えた行を返さない)。末尾に足す道も、印を比べる
    func testChangingAMarkRebuildsRows() {
        let cache = TranscriptRowCache()
        let job = UUID()
        var t = transcript()
        _ = cache.items(of: t, job: job, done: false, bilingual: false, query: "")
        t.setMark(.yellow, forSegments: [t.segments[0].id])
        t.segments.append(TranscriptSegment(start: 20, end: 22, text: "New."))
        let rows = cache.items(of: t, job: job, done: false, bilingual: false, query: "")
        XCTAssertFalse(cache.lastItemsWasAppend)
        XCTAssertEqual(rows.first?.mark, .yellow)
        // 印が同じなら、末尾に足す道を通り、足した行には印が無い
        t.segments.append(TranscriptSegment(start: 22, end: 24, text: "Newer."))
        let more = cache.items(of: t, job: job, done: false, bilingual: false, query: "", markedOnly: false)
        XCTAssertTrue(cache.lastItemsWasAppend)
        XCTAssertNil(more.last?.mark)
        XCTAssertEqual(more.first?.mark, .yellow)
    }

    // MARK: ハイライトの書き出し

    func testHighlightsMarkdownWithOneColour() {
        var t = transcript()
        let ids = t.segments.map(\.id)
        t.setMark(.yellow, forSegments: [ids[3], ids[0]])
        XCTAssertEqual(Exporter.highlightsMarkdown(t, title: "Talk", bilingual: false),
                       "# Talk\n\n- [00:00] Line 0.\n- [00:06] Line 3.\n")
        // 対訳: 訳の在る行は、次の行に字下げして訳
        XCTAssertEqual(Exporter.highlightsMarkdown(t, title: "Talk", bilingual: true, target: "ja"),
                       "# Talk\n\n- [00:00] Line 0.\n  行 0。\n- [00:06] Line 3.\n")
    }

    func testHighlightsMarkdownGroupsByColourWhenSeveralAreUsed() {
        var t = transcript()
        let ids = t.segments.map(\.id)
        t.setMark(.pink, forSegments: [ids[0]])
        t.setMark(.yellow, forSegments: [ids[2], ids[4]])
        XCTAssertEqual(Exporter.highlightsMarkdown(t, title: "Talk", bilingual: false),
                       "# Talk\n\n## Yellow\n\n- [00:04] Line 2.\n- [00:08] Line 4.\n\n## Pink\n\n- [00:00] Line 0.\n")
        L10n.language = .ja
        XCTAssertTrue(Exporter.highlightsMarkdown(t, title: "Talk", bilingual: false).contains("## 黄色\n"))
        L10n.language = .en
    }

    func testHighlightsMarkdownHonoursHideFillersAndEmptyMarks() {
        var t = Transcript(sourceName: "a", segments: [
            TranscriptSegment(start: 0, end: 1, text: "Um, thank you all."),
            TranscriptSegment(start: 1, end: 2, text: "Okay.")
        ])
        XCTAssertEqual(Exporter.highlightsMarkdown(t, title: "T", bilingual: false), "# T\n\n")
        t.setMark(.green, forSegments: t.segments.map(\.id))
        let shown = Exporter.highlightsMarkdown(t, title: "T", bilingual: false, hideFillers: true)
        XCTAssertEqual(shown, "# T\n\n- [00:00] Thank you all.\n- [00:01] Okay.\n")
        XCTAssertTrue(Exporter.highlightsMarkdown(t, title: "T", bilingual: false).contains("- [00:00] Um, thank you all."))
    }
}
