import XCTest
@testable import KikimimiCore

/// 結果の保存 (ライブラリ)・メモ・版
final class LibraryStoreTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-library-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private var store: LibraryStore { LibraryStore(root: root) }

    /// 訳・文の続き・区間の言語・監査 (秒より細かい日時つき) の入った文字起こし
    private func richTranscript() -> Transcript {
        let a = TranscriptSegment(start: 0, end: 2.5, text: "Have you ever", translation: "これまでに、オーケストラで",
                                  translationCovers: nil, language: "en")
        let b = TranscriptSegment(start: 2.5, end: 4, text: "played in an orchestra?", language: "en")
        var head = a
        head.translationCovers = [b.id]
        let c = TranscriptSegment(start: 4, end: 6.25, text: "はい、あります。", language: "ja")
        let change = AuditChange(kind: .fix, origin: .llm, original: c, replacement: "はい、あります!", reason: "テスト",
                                 isConfident: false)
        let audit = AuditReport(changes: [change], model: "test-llm", reviewedCount: 3,
                                date: Date(timeIntervalSinceReferenceDate: 815_000_000.123_456_7),
                                userDecisions: ["k": true], isPartial: nil)
        return Transcript(sourceName: "talk.m4a", segments: [head, b, c], language: "en", model: "small",
                          duration: 6.25, elapsed: 1.5, audit: audit, translationModel: "test-llm")
    }

    private func document(title: String = "talk.m4a", createdAt: Date = Date(timeIntervalSince1970: 1_800_000_000),
                          notes: String = "") -> SavedDocument {
        SavedDocument(title: title, sourcePath: "/Users/me/Music/talk.m4a", isRecording: false,
                      createdAt: createdAt, updatedAt: createdAt.addingTimeInterval(10), languageCode: "en",
                      autoMixedFrom: "ja", transcript: richTranscript(), notes: notes)
    }

    // MARK: 保存と読み込み

    func testSaveThenLoadAllRoundTrip() throws {
        let notes = "理解したこと:\n- orchestra = オーケストラ\n\n"
        let doc = document(notes: notes)
        try store.save(doc)
        let loaded = store.loadAll()
        XCTAssertTrue(loaded.setAside.isEmpty)
        XCTAssertEqual(loaded.documents.count, 1)
        let back = try XCTUnwrap(loaded.documents.first)
        XCTAssertEqual(back, doc)
        XCTAssertEqual(back.transcript, doc.transcript, "dates with fractions of a second come back exactly")
        XCTAssertEqual(back.notes, notes)
        XCTAssertEqual(back.transcript.segments[0].translationCovers, [doc.transcript.segments[1].id])
        XCTAssertEqual(back.transcript.segments[2].language, "ja")
        XCTAssertEqual(back.transcript.audit?.date, doc.transcript.audit?.date)
        XCTAssertEqual(store.load(id: doc.id), doc)
    }

    func testVADSkippedMarkIsWrittenOnlyWhenSetAndRoundTrips() throws {
        var doc = document()
        try store.save(doc)
        var json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("vadSkippedAutomatically"), "the mark is not written when it is false")
        XCTAssertEqual(store.load(id: doc.id)?.vadSkippedAutomatically, false)
        doc.vadSkippedAutomatically = true
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertTrue(json.contains("\"vadSkippedAutomatically\" : true"))
        XCTAssertEqual(store.load(id: doc.id), doc)
    }

    /// 監査・翻訳の後の知らせ: 在る時だけ書き、読み直すと同じ。項目の無い古いファイルは nil。書き方の番号は 1 のまま
    func testPostNoteIsWrittenOnlyWhenSetAndRoundTrips() throws {
        var doc = document()
        try store.save(doc)
        var json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("postNote"), "no key when there is no notice")
        XCTAssertNil(store.load(id: doc.id)?.postNote, "an old document without the key reads as nil")
        doc.postNote = "LLM の答えを 2 か所で読めなかったため… \"quoted\" \\ \u{0} 🎧\n2 行目"
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertTrue(json.contains("\"postNote\""), json)
        XCTAssertTrue(json.contains("\"formatVersion\" : 1"), "the format number stays 1")
        XCTAssertEqual(store.load(id: doc.id)?.postNote, doc.postNote)
        XCTAssertEqual(store.load(id: doc.id), doc)
        // 空の知らせは、書かない (無いのと同じ)
        doc.postNote = ""
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("postNote"))
        XCTAssertNil(store.load(id: doc.id)?.postNote)
    }

    /// とても長い知らせは、読み込みで上限の長さに切る (読み込みで止まらないように)
    func testVeryLongPostNoteIsCutWhenRead() throws {
        var doc = document()
        doc.postNote = String(repeating: "あ", count: SavedDocument.maxPostNoteLength * 50) + "終"
        try store.save(doc)
        let back = try XCTUnwrap(store.load(id: doc.id)?.postNote)
        XCTAssertEqual(back.count, SavedDocument.maxPostNoteLength)
        XCTAssertTrue(back.allSatisfy { $0 == "あ" })
        XCTAssertEqual(SavedDocument.maxPostNoteLength, 2_000)
    }

    /// 知らせは、版には入らない (版は、文字起こしと訳とメモだけ)
    func testPostNoteIsNotInVersions() throws {
        var doc = document(notes: "メモ")
        doc.postNote = "翻訳できませんでした: test"
        try store.save(doc)
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_500))
        let data = try Data(contentsOf: store.versionURL(documentID: doc.id, versionID: doc.versions[0].id))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("postNote"))
        XCTAssertEqual(store.load(id: doc.id)?.postNote, "翻訳できませんでした: test", "the document itself keeps it")
    }

    private func sampleOutline(_ doc: SavedDocument) -> Outline {
        let segments = doc.transcript.segments
        return Outline(language: "ja", model: "Qwen3.5 4B", date: Date(timeIntervalSinceReferenceDate: 815_000_000.25),
                       summary: [Outline.Point(text: "要点 \"quoted\" \\ 🎧", source: segments[0].id, time: segments[0].start)],
                       chapters: [Outline.Chapter(title: "はじめに", start: segments[0].id, time: 0,
                                                  points: [Outline.Point(text: "オーケストラの話", source: segments[1].id,
                                                                         time: segments[1].start)]),
                                  Outline.Chapter(title: "答え", start: segments[2].id, time: segments[2].start, points: [])])
    }

    /// 要約: 在る時だけ書き、読み直すと同じ。項目の無い古いファイルは nil。書き方の番号は 1 のまま
    func testOutlineIsWrittenOnlyWhenSetAndRoundTrips() throws {
        var doc = document()
        try store.save(doc)
        var json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("outline"), "no key when there is no summary")
        XCTAssertNil(store.load(id: doc.id)?.outline, "an old document without the key reads as nil")
        doc.outline = sampleOutline(doc)
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertTrue(json.contains("\"outline\""), json)
        XCTAssertTrue(json.contains("\"formatVersion\" : 1"), "the format number stays 1")
        XCTAssertEqual(store.load(id: doc.id)?.outline, doc.outline)
        XCTAssertEqual(store.load(id: doc.id), doc)
        // 外すと、書かない
        doc.outline = nil
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("outline"))
    }

    /// とても長い要約は、読み込みで上限に切る。読めない形の要約は、無いのと同じにして、文書の残りは読む
    func testVeryLongOrBrokenOutlineIsCutOrDroppedWhenRead() throws {
        var doc = document()
        var big = sampleOutline(doc)
        big.chapters = Array(repeating: Outline.Chapter(title: String(repeating: "見", count: 900), start: UUID(), time: 1,
                                                        points: Array(repeating: big.summary[0], count: 10)),
                             count: Outline.maxChapters + 50)
        big.summary = Array(repeating: Outline.Point(text: String(repeating: "あ", count: 5000), source: UUID(), time: 2), count: 30)
        doc.outline = big
        try store.save(doc)
        let back = try XCTUnwrap(store.load(id: doc.id)?.outline)
        XCTAssertEqual(back, big.clipped())
        XCTAssertEqual(back.chapters.count, Outline.maxChapters)
        XCTAssertEqual(back.summary.count, Outline.maxSummaryPoints)
        XCTAssertEqual(back.summary[0].text.count, Outline.maxPointLength)
        // 形の壊れた要約 (文字列でなく数): 文書は読め、要約だけが nil
        let url = store.documentURL(for: doc.id)
        var json = try String(contentsOf: url, encoding: .utf8)
        let range = try XCTUnwrap(json.range(of: "\"outline\" : {"))
        json.replaceSubrange(range, with: "\"outline\" : 12, \"unused\" : {")
        try json.write(to: url, atomically: true, encoding: .utf8)
        let reread = try XCTUnwrap(store.load(id: doc.id))
        XCTAssertNil(reread.outline)
        XCTAssertEqual(reread.transcript, doc.transcript)
    }

    /// 要約は、版には入らない
    func testOutlineIsNotInVersions() throws {
        var doc = document(notes: "メモ")
        doc.outline = sampleOutline(doc)
        try store.save(doc)
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_500))
        let data = try Data(contentsOf: store.versionURL(documentID: doc.id, versionID: doc.versions[0].id))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("outline"))
        XCTAssertEqual(store.load(id: doc.id)?.outline, doc.outline, "the document itself keeps it")
    }

    private func sampleAnswers(_ doc: SavedDocument) -> [TranscriptAnswer] {
        let segments = doc.transcript.segments
        return [
            TranscriptAnswer(question: "何の話? \"quoted\" \\ 🎧", points: [
                TranscriptAnswer.Point(text: "オーケストラの話", sources: [TranscriptAnswer.Source(id: segments[1].id, time: segments[1].start),
                                                                    TranscriptAnswer.Source(id: segments[2].id, time: segments[2].start)])
            ], model: "Qwen3.5 4B", date: Date(timeIntervalSinceReferenceDate: 815_000_000.25), unread: 3),
            TranscriptAnswer(question: "Who is the conductor?", points: [], model: "Qwen3.5 4B",
                             date: Date(timeIntervalSinceReferenceDate: 815_000_100.5)),
            TranscriptAnswer(question: "途中で止めた質問", points: [
                TranscriptAnswer.Point(text: "最初の要点", sources: [TranscriptAnswer.Source(id: segments[0].id, time: segments[0].start)])
            ], model: "Qwen3.5 4B", date: Date(timeIntervalSinceReferenceDate: 815_000_200), unread: 40, partial: true)
        ]
    }

    /// 質問と答え: 在る時だけ書き、読み直すと同じ。項目の無い古いファイルは nil。書き方の番号は 1 のまま。2 度書いても同じバイト
    func testAnswersAreWrittenOnlyWhenSetAndRoundTrip() throws {
        var doc = document()
        try store.save(doc)
        var json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("answers"), "no key when there are no answers")
        XCTAssertNil(store.load(id: doc.id)?.answers, "an old document without the key reads as nil")
        doc.answers = sampleAnswers(doc)
        try store.save(doc)
        let first = try Data(contentsOf: store.documentURL(for: doc.id))
        json = String(decoding: first, as: UTF8.self)
        XCTAssertTrue(json.contains("\"answers\""), json)
        XCTAssertTrue(json.contains("\"formatVersion\" : 1"), "the format number stays 1")
        // 途中で止めた印は、止めた答えにだけ書く (1 つだけ)
        XCTAssertEqual(json.components(separatedBy: "\"partial\" : true").count, 2, json)
        XCTAssertFalse(json.contains("\"partial\" : false"))
        XCTAssertEqual(store.load(id: doc.id)?.answers?.map(\.partial), [false, false, true])
        XCTAssertEqual(store.load(id: doc.id)?.answers, doc.answers)
        XCTAssertEqual(store.load(id: doc.id), doc)
        try store.save(doc)
        XCTAssertEqual(try Data(contentsOf: store.documentURL(for: doc.id)), first, "two saves give the same bytes")
        // 空にすると、書かない
        doc.answers = []
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("answers"))
        XCTAssertNil(store.load(id: doc.id)?.answers)
    }

    /// 多すぎる・長すぎる答えは、読み込みで上限に切る。読めない答えは 1 つずつ捨てる。配列でない時は、無いのと同じ
    func testTooManyOrBrokenAnswersAreCutOrDroppedWhenRead() throws {
        var doc = document()
        let sample = sampleAnswers(doc)[0]
        var long = sample
        long.question = String(repeating: "問", count: 2000)
        long.points = Array(repeating: TranscriptAnswer.Point(text: String(repeating: "あ", count: 5000),
                                                              sources: Array(repeating: sample.points[0].sources[0], count: 9)),
                            count: 20)
        long.unread = -4
        doc.answers = (0..<40).map { k in
            var a = k == 39 ? long : sample
            a.id = UUID()
            a.question = k == 39 ? a.question : "質問 \(k)"
            return a
        }
        try store.save(doc)
        let back = try XCTUnwrap(store.load(id: doc.id)?.answers)
        XCTAssertEqual(back.count, TranscriptAnswer.maxAnswers)
        XCTAssertEqual(back.first?.question, "質問 10", "the oldest answers are dropped")
        let last = try XCTUnwrap(back.last)
        XCTAssertEqual(last.question.count, TranscriptAnswer.maxQuestionLength)
        XCTAssertEqual(last.points.count, TranscriptAnswer.maxPoints)
        XCTAssertEqual(last.points[0].text.count, TranscriptAnswer.maxPointLength)
        XCTAssertEqual(last.points[0].sources.count, TranscriptAnswer.maxSourcesPerPoint)
        XCTAssertEqual(last.unread, 0)
        // 1 つだけ壊す (問いが文字列でなく数): その答えだけを捨て、ほかは読む
        let url = store.documentURL(for: doc.id)
        var json = try String(contentsOf: url, encoding: .utf8)
        let range = try XCTUnwrap(json.range(of: "\"question\" : \"質問 12\""))
        json.replaceSubrange(range, with: "\"question\" : 12")
        try json.write(to: url, atomically: true, encoding: .utf8)
        let partly = try XCTUnwrap(store.load(id: doc.id)?.answers)
        // ファイルには 40 の答えが在る (書く時は切らない)。壊した 1 つを捨てた 39 から、新しい 30 を読む
        XCTAssertEqual(partly.count, TranscriptAnswer.maxAnswers)
        XCTAssertFalse(partly.contains { $0.question == "質問 12" })
        XCTAssertEqual(partly.first?.question, "質問 9")
        // 配列でない: 文書は読め、答えだけが nil
        let whole = try XCTUnwrap(json.range(of: "\"answers\" : ["))
        json.replaceSubrange(whole, with: "\"answers\" : 7, \"unused\" : [")
        try json.write(to: url, atomically: true, encoding: .utf8)
        let reread = try XCTUnwrap(store.load(id: doc.id))
        XCTAssertNil(reread.answers)
        XCTAssertEqual(reread.transcript, doc.transcript)
    }

    /// 質問と答えは、版には入らない
    func testAnswersAreNotInVersions() throws {
        var doc = document(notes: "メモ")
        doc.answers = sampleAnswers(doc)
        try store.save(doc)
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_500))
        let data = try Data(contentsOf: store.versionURL(documentID: doc.id, versionID: doc.versions[0].id))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("answers"))
        XCTAssertEqual(store.load(id: doc.id)?.answers, doc.answers, "the document itself keeps it")
    }

    private func sampleMinutes(_ doc: SavedDocument) -> Minutes {
        let segments = doc.transcript.segments
        func source(_ k: Int) -> TranscriptAnswer.Source { TranscriptAnswer.Source(id: segments[k].id, time: segments[k].start) }
        return Minutes(template: .meeting, language: "ja", model: "Qwen3.5 4B",
                       date: Date(timeIntervalSinceReferenceDate: 815_000_300.5), sections: [
                        Minutes.Section(key: "decisions", items: [
                            TranscriptAnswer.Point(text: "決まった事 \"quoted\" \\ 🎧", sources: [source(0), source(1)])
                        ]),
                        Minutes.Section(key: "actions", items: []),
                        Minutes.Section(key: "discussion", items: [TranscriptAnswer.Point(text: "話した事", sources: [source(2)])]),
                        Minutes.Section(key: "open", items: [])
                       ], unread: 5)
    }

    /// 議事録: 在る時だけ書き、読み直すと同じ。項目の無い古いファイルは nil。書き方の番号は 1 のまま。2 度書いても同じバイト
    func testMinutesAreWrittenOnlyWhenSetAndRoundTrip() throws {
        var doc = document()
        try store.save(doc)
        var json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("minutes"), "no key when there are no minutes")
        XCTAssertNil(store.load(id: doc.id)?.minutes, "an old document without the key reads as nil")
        doc.minutes = sampleMinutes(doc)
        try store.save(doc)
        let first = try Data(contentsOf: store.documentURL(for: doc.id))
        json = String(decoding: first, as: UTF8.self)
        XCTAssertTrue(json.contains("\"minutes\""), json)
        XCTAssertTrue(json.contains("\"template\" : \"meeting\""), json)
        XCTAssertTrue(json.contains("\"formatVersion\" : 1"), "the format number stays 1")
        XCTAssertEqual(store.load(id: doc.id)?.minutes, doc.minutes)
        XCTAssertEqual(store.load(id: doc.id), doc)
        try store.save(doc)
        XCTAssertEqual(try Data(contentsOf: store.documentURL(for: doc.id)), first, "two saves give the same bytes")
        // 外すと、書かない
        doc.minutes = nil
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("minutes"))
        XCTAssertNil(store.load(id: doc.id)?.minutes)
    }

    /// 多すぎる・長すぎる項目は、読み込みで上限に切る。型に無い区切りは捨てる。知らない型・壊れた形の議事録は、無いのと同じにして、
    /// 文書の残りは読む
    func testTooLongOrUnknownMinutesAreCutOrDroppedWhenRead() throws {
        var doc = document()
        var big = sampleMinutes(doc)
        let item = big.sections[0].items[0]
        big.sections[0].items = Array(repeating: TranscriptAnswer.Point(text: String(repeating: "あ", count: 900),
                                                                       sources: Array(repeating: item.sources[0], count: 9)),
                                      count: 30)
        big.sections.insert(Minutes.Section(key: "party", items: [item]), at: 0)
        big.unread = -3
        doc.minutes = big
        try store.save(doc)
        let back = try XCTUnwrap(store.load(id: doc.id)?.minutes)
        XCTAssertEqual(back, big.clipped())
        XCTAssertEqual(back.sections.map(\.key), ["decisions", "actions", "discussion", "open"], "the unknown section is dropped")
        XCTAssertEqual(back.sections[0].items.count, Minutes.maxItemsPerSection)
        XCTAssertEqual(back.sections[0].items[0].text.count, Minutes.maxItemLength)
        XCTAssertEqual(back.sections[0].items[0].sources.count, Minutes.maxSourcesPerItem)
        XCTAssertEqual(back.unread, 0)
        // 知らない型: 文書は読め、議事録だけが nil
        let url = store.documentURL(for: doc.id)
        var json = try String(contentsOf: url, encoding: .utf8)
        let range = try XCTUnwrap(json.range(of: "\"template\" : \"meeting\""))
        json.replaceSubrange(range, with: "\"template\" : \"party\"")
        try json.write(to: url, atomically: true, encoding: .utf8)
        var reread = try XCTUnwrap(store.load(id: doc.id))
        XCTAssertNil(reread.minutes)
        XCTAssertEqual(reread.transcript, doc.transcript)
        // 形の壊れた議事録 (物でなく数)
        let whole = try XCTUnwrap(json.range(of: "\"minutes\" : {"))
        json.replaceSubrange(whole, with: "\"minutes\" : 3, \"unused\" : {")
        try json.write(to: url, atomically: true, encoding: .utf8)
        reread = try XCTUnwrap(store.load(id: doc.id))
        XCTAssertNil(reread.minutes)
        XCTAssertEqual(reread.transcript, doc.transcript)
    }

    /// 議事録は、版には入らない
    func testMinutesAreNotInVersions() throws {
        var doc = document(notes: "メモ")
        doc.minutes = sampleMinutes(doc)
        try store.save(doc)
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_500))
        let data = try Data(contentsOf: store.versionURL(documentID: doc.id, versionID: doc.versions[0].id))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("minutes"))
        XCTAssertEqual(store.load(id: doc.id)?.minutes, doc.minutes, "the document itself keeps it")
    }

    /// 名前・フォルダ・タグ: 読み直すと同じ。フォルダとタグは、在る時だけ書く。項目の無い古いファイルは nil。書き方の番号は 1 のまま
    func testTitleFolderAndTagsRoundTripAndAreWrittenOnlyWhenSet() throws {
        var doc = document()
        try store.save(doc)
        var json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("\"folder\""), "no key when there is no folder")
        XCTAssertFalse(json.contains("\"tags\""), "no key when there are no tags")
        XCTAssertNil(store.load(id: doc.id)?.folder, "an old document without the key reads as nil")
        XCTAssertNil(store.load(id: doc.id)?.tags)
        doc.title = "授業 第 3 回 \"quoted\" 🎧"
        doc.folder = "授業"
        doc.tags = ["English", "復習"]
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertTrue(json.contains("\"folder\" : \"授業\""), json)
        XCTAssertTrue(json.contains("\"tags\""), json)
        XCTAssertTrue(json.contains("\"formatVersion\" : 1"), "the format number stays 1")
        XCTAssertEqual(store.load(id: doc.id), doc)
        XCTAssertEqual(store.loadAll().documents.first, doc)
        // 外すと (空のタグも)、書かない
        doc.folder = nil
        doc.tags = []
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("\"folder\""))
        XCTAssertFalse(json.contains("\"tags\""))
        XCTAssertNil(store.load(id: doc.id)?.tags, "an empty list reads back as nil")
    }

    /// ファイルに書かれたフォルダとタグは、読む時に整える (重なり・空・長すぎ・順)。読めない形の時は、無いのと同じにして、文書の残りは読む
    func testFolderAndTagsAreTidiedOrDroppedWhenRead() throws {
        let doc = document()
        try store.save(doc)
        let url = store.documentURL(for: doc.id)
        var json = try String(contentsOf: url, encoding: .utf8)
        let anchor = "\"formatVersion\" : 1"
        XCTAssertTrue(json.contains(anchor))
        let longFolder = String(repeating: "f", count: 500)
        json = json.replacingOccurrences(of: anchor, with: anchor + ", \"folder\" : \" \(longFolder)\\n\", "
                                         + "\"tags\" : [\"#b\", \"a\", \"B\", \"\", \"  \", \"\\u202Ec\"]")
        try json.write(to: url, atomically: true, encoding: .utf8)
        var back = try XCTUnwrap(store.load(id: doc.id))
        XCTAssertEqual(back.folder, String(repeating: "f", count: LibraryLabels.maxFolderLength))
        XCTAssertEqual(back.tags, ["a", "b", "c"])
        XCTAssertEqual(back.transcript, doc.transcript)
        // 形の壊れたフォルダとタグ (数・文字列でない並び): 文書は読め、フォルダとタグだけが nil
        try store.save(doc)
        json = try String(contentsOf: url, encoding: .utf8)
        json = json.replacingOccurrences(of: anchor, with: anchor + ", \"folder\" : 12, \"tags\" : [1, {\"a\" : 2}]")
        try json.write(to: url, atomically: true, encoding: .utf8)
        back = try XCTUnwrap(store.load(id: doc.id))
        XCTAssertNil(back.folder)
        XCTAssertNil(back.tags)
        XCTAssertEqual(back.title, doc.title)
        // 空白だけのフォルダ・空の並び
        try store.save(doc)
        json = try String(contentsOf: url, encoding: .utf8)
        json = json.replacingOccurrences(of: anchor, with: anchor + ", \"folder\" : \"  \", \"tags\" : []")
        try json.write(to: url, atomically: true, encoding: .utf8)
        back = try XCTUnwrap(store.load(id: doc.id))
        XCTAssertNil(back.folder)
        XCTAssertNil(back.tags)
    }

    /// フォルダとタグは、版には入らない (版は、文字起こしと訳とメモだけ)。同じ物を 2 度書くと、同じバイト
    func testFolderAndTagsAreNotInVersionsAndSaveIdentically() throws {
        var doc = document(notes: "メモ")
        doc.title = "名前を変えた結果"
        doc.folder = "授業"
        doc.tags = ["English", "復習"]
        try store.save(doc)
        let first = try Data(contentsOf: store.documentURL(for: doc.id))
        try store.save(doc)
        XCTAssertEqual(try Data(contentsOf: store.documentURL(for: doc.id)), first, "two saves write identical bytes")
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_500))
        let data = try Data(contentsOf: store.versionURL(documentID: doc.id, versionID: doc.versions[0].id))
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(text.contains("\"folder\""))
        XCTAssertFalse(text.contains("\"tags\""))
        XCTAssertFalse(text.contains("名前を変えた結果"))
        let back = try XCTUnwrap(store.load(id: doc.id))
        XCTAssertEqual(back.folder, "授業", "the document itself keeps them")
        XCTAssertEqual(back.tags, ["English", "復習"])
    }

    /// 訳した言語の記録: 入れた時だけ書き、読み直せる。記録の無い古い document.json は nil (その訳は日本語)
    func testTranslationLanguageIsWrittenOnlyWhenSetAndRoundTrips() throws {
        var doc = document()
        try store.save(doc)
        var json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("translationLanguage"), "old documents and unset values have no key")
        let old = try XCTUnwrap(store.load(id: doc.id))
        XCTAssertNil(old.transcript.translationLanguage)
        XCTAssertEqual(old.transcript.translationTarget(default: "en"), "ja", "an old result with translations was translated into Japanese")
        doc.transcript.translationLanguage = "en"
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertTrue(json.contains("\"translationLanguage\" : \"en\""), json)
        XCTAssertEqual(store.load(id: doc.id), doc)
        XCTAssertEqual(store.load(id: doc.id)?.transcript.translationTarget(default: "ja"), "en")
    }

    func testNotesLiveOnlyInNotesFile() throws {
        let notes = "メモの本文 > [00:01] quote\n"
        let doc = document(notes: notes)
        try store.save(doc)
        let json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("メモの本文"))
        XCTAssertFalse(json.contains("\"notes\""))
        XCTAssertTrue(json.contains("/Users/me/Music/talk.m4a"), "slashes are not escaped")
        let data = try Data(contentsOf: store.notesURL(for: doc.id))
        XCTAssertEqual(data, Data(notes.utf8))
        XCTAssertEqual(store.notesURL(for: doc.id).lastPathComponent, "notes.md")
        XCTAssertEqual(store.folder(for: doc.id).lastPathComponent, doc.id.uuidString)

        try store.saveNotes(id: doc.id, text: "書きかえた")
        XCTAssertEqual(try String(contentsOf: store.notesURL(for: doc.id), encoding: .utf8), "書きかえた")
        XCTAssertEqual(store.loadAll().documents.first?.notes, "書きかえた")
    }

    func testMissingNotesFileMeansEmptyNotes() throws {
        let doc = document(notes: "x")
        try store.save(doc)
        try FileManager.default.removeItem(at: store.notesURL(for: doc.id))
        XCTAssertEqual(store.loadAll().documents.first?.notes, "")
    }

    func testSaveNotesOnMissingFolderCreatesNothing() throws {
        let id = UUID()
        try store.saveNotes(id: id, text: "hello")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folder(for: id).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func testLoadAllSortsNewestFirst() throws {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let old = document(title: "old", createdAt: base)
        let new = document(title: "new", createdAt: base.addingTimeInterval(3600))
        let middle = document(title: "middle", createdAt: base.addingTimeInterval(60))
        for d in [old, new, middle] { try store.save(d) }
        XCTAssertEqual(store.loadAll().documents.map(\.title), ["new", "middle", "old"])
    }

    func testEmptyOrMissingRootLoadsNothing() {
        let loaded = store.loadAll()
        XCTAssertTrue(loaded.documents.isEmpty)
        XCTAssertTrue(loaded.setAside.isEmpty)
    }

    func testUnreadableDocumentIsSetAsideAndOthersLoad() throws {
        let good = document(title: "good")
        let bad = document(title: "bad")
        try store.save(good)
        try store.save(bad)
        try Data("{ not json".utf8).write(to: store.documentURL(for: bad.id))
        // ID の名前でないフォルダや、document.json の無いフォルダは見ない
        try FileManager.default.createDirectory(at: root.appendingPathComponent("not-an-id"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: store.folder(for: UUID()), withIntermediateDirectories: true)

        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let loaded = store.loadAll(date: date)
        XCTAssertEqual(loaded.documents.map(\.title), ["good"])
        XCTAssertEqual(loaded.setAside.count, 1)
        let aside = try XCTUnwrap(loaded.setAside.first)
        XCTAssertEqual(aside.deletingLastPathComponent().lastPathComponent, bad.id.uuidString)
        XCTAssertTrue(aside.lastPathComponent.hasPrefix("document.unreadable-"))
        XCTAssertTrue(aside.lastPathComponent.hasSuffix(".json"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: aside.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.documentURL(for: bad.id).path))
        XCTAssertEqual(try String(contentsOf: aside, encoding: .utf8), "{ not json")
        // 2 回目は、もう飛ばすだけ
        let again = store.loadAll(date: date)
        XCTAssertEqual(again.documents.map(\.title), ["good"])
        XCTAssertTrue(again.setAside.isEmpty)
    }

    /// 新しい版のアプリが書いたファイル (書き方の番号が今より大きい) は、一覧に入れず、newer に入れ、ファイルに触れない。
    /// 番号が今と同じファイルと、番号の無い古いファイルは、今までどおり読める
    func testNewerFormatIsLeftAloneAndOthersLoad() throws {
        let current = document(title: "current")
        try store.save(current)
        // 番号の無い古いファイル
        let old = document(title: "old")
        try store.save(old)
        let oldURL = store.documentURL(for: old.id)
        var oldJSON = try String(contentsOf: oldURL, encoding: .utf8)
        oldJSON = oldJSON.replacingOccurrences(of: "\"formatVersion\" : 1,", with: "")
        XCTAssertFalse(oldJSON.contains("formatVersion"))
        try Data(oldJSON.utf8).write(to: oldURL)
        // 新しい版が書いたファイル (今の形では読めない項目も在る)
        let id = UUID()
        let newerJSON = """
        { "formatVersion" : 2, "id" : "\(id.uuidString)", "transcript" : "a new shape", "createdAt" : 5 }
        """
        try FileManager.default.createDirectory(at: store.folder(for: id), withIntermediateDirectories: true)
        let newerURL = store.documentURL(for: id)
        try Data(newerJSON.utf8).write(to: newerURL)
        let before = try Data(contentsOf: newerURL)
        let folderBefore = try FileManager.default.contentsOfDirectory(atPath: store.folder(for: id).path)

        let loaded = store.loadAll()
        XCTAssertEqual(Set(loaded.documents.map(\.title)), ["current", "old"])
        XCTAssertTrue(loaded.setAside.isEmpty)
        XCTAssertEqual(loaded.newer.map(\.standardizedFileURL), [newerURL.standardizedFileURL])
        XCTAssertNil(store.load(id: id))
        XCTAssertEqual(store.load(id: old.id)?.title, "old")
        XCTAssertEqual(store.load(id: current.id)?.title, "current")
        // ファイルは、読む前と後で同じバイト。名前も変えず、ほかのファイルも作らない
        XCTAssertEqual(try Data(contentsOf: newerURL), before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.folder(for: id).path), folderBefore)
        // 2 回目も同じ
        XCTAssertEqual(store.loadAll().newer.count, 1)
        XCTAssertEqual(try Data(contentsOf: newerURL), before)
    }

    func testUnknownKeysAndMissingOptionalKeysLoad() throws {
        let id = UUID()
        let segID = UUID()
        let json = """
        {
          "id" : "\(id.uuidString)",
          "createdAt" : "2026-11-12T10:20:30Z",
          "futureField" : { "anything" : [1, 2, 3] },
          "transcript" : {
            "sourceName" : "rec.wav",
            "segments" : [ { "id" : "\(segID.uuidString)", "start" : 0, "end" : 1, "text" : "Hello" } ],
            "duration" : 1,
            "elapsed" : 0.5
          },
          "versions" : [ { "id" : "\(UUID().uuidString)", "origin" : "somethingNew", "savedAt" : "2026-11-12T10:20:31.5Z" } ]
        }
        """
        try FileManager.default.createDirectory(at: store.folder(for: id), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: store.documentURL(for: id))
        let loaded = store.loadAll()
        XCTAssertTrue(loaded.setAside.isEmpty)
        let doc = try XCTUnwrap(loaded.documents.first)
        XCTAssertEqual(doc.id, id)
        XCTAssertEqual(doc.formatVersion, 1)
        XCTAssertEqual(doc.title, "rec.wav")
        XCTAssertNil(doc.sourcePath)
        XCTAssertFalse(doc.isRecording)
        XCTAssertNil(doc.languageCode)
        XCTAssertNil(doc.autoMixedFrom)
        XCTAssertFalse(doc.vadSkippedAutomatically)
        XCTAssertEqual(doc.updatedAt, doc.createdAt)
        XCTAssertEqual(doc.transcript.segments.map(\.text), ["Hello"])
        XCTAssertEqual(doc.notes, "")
        XCTAssertTrue(doc.versions.isEmpty, "the version file is missing")

        // 版の見出しの知らない origin は manual、無い項目はふつうの値
        let info = try LibraryStore.decoder().decode(VersionInfo.self, from: Data("""
        { "id" : "\(UUID().uuidString)", "origin" : "somethingNew", "savedAt" : "2026-11-12T10:20:31.5Z", "extra" : 1 }
        """.utf8))
        XCTAssertEqual(info.origin, .manual)
        XCTAssertEqual(info.label, "")
        XCTAssertEqual(info.segmentCount, 0)
        XCTAssertEqual(info.savedAt.timeIntervalSince1970, 1_794_478_831.5, accuracy: 0.000_1)
    }

    func testTwoSavesWriteIdenticalBytes() throws {
        var doc = document(notes: "メモ\n")
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_100.25))
        let first = try Data(contentsOf: store.documentURL(for: doc.id))
        let otherRoot = root.appendingPathComponent("other", isDirectory: true)
        let other = LibraryStore(root: otherRoot)
        try other.save(doc)
        try store.save(doc)
        XCTAssertEqual(try Data(contentsOf: store.documentURL(for: doc.id)), first)
        XCTAssertEqual(try Data(contentsOf: other.documentURL(for: doc.id)), first)
        // キーは名前の順
        let text = String(decoding: first, as: UTF8.self)
        let keys = ["\"autoMixedFrom\"", "\"createdAt\"", "\"formatVersion\"", "\"id\"", "\"isRecording\"",
                    "\"languageCode\"", "\"sourcePath\"", "\"title\"", "\"transcript\"", "\"updatedAt\"", "\"versions\""]
        let positions = keys.compactMap { text.range(of: "\n  " + $0)?.lowerBound }
        XCTAssertEqual(positions.count, keys.count)
        XCTAssertEqual(positions, positions.sorted())
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.versionURL(documentID: doc.id, versionID: doc.versions[0].id).path))
        XCTAssertEqual(store.versionURL(documentID: doc.id, versionID: doc.versions[0].id).lastPathComponent,
                       doc.versions[0].id.uuidString + ".json")
    }

    func testDatesRoundTripExactly() throws {
        let samples: [Double] = [0, 815_000_000, 815_000_000.5, 815_000_000.123_456_789, 815_000_000.000_012_5,
                                 -1.75, 1e-7, 815_000_000.999_999_9, Date().timeIntervalSinceReferenceDate]
        for t in samples {
            let date = Date(timeIntervalSinceReferenceDate: t)
            let text = LibraryDate.string(from: date)
            XCTAssertTrue(text.hasSuffix("Z"), text)
            XCTAssertEqual(LibraryDate.date(from: text), date, text)
        }
        XCTAssertEqual(LibraryDate.string(from: Date(timeIntervalSince1970: 1_794_478_830)), "2026-11-12T10:20:30Z")
        // ほかの書き方 (時差つき) も読める
        XCTAssertEqual(LibraryDate.date(from: "2026-11-12T19:20:30.5+09:00"), Date(timeIntervalSince1970: 1_794_478_830.5))
        XCTAssertNil(LibraryDate.date(from: "yesterday"))
    }

    // MARK: 版

    func testAddAndLoadVersion() throws {
        var doc = document(notes: "最初のメモ")
        try store.save(doc)
        let date = Date(timeIntervalSince1970: 1_800_000_500)
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: date)
        XCTAssertEqual(doc.versions.count, 1)
        let info = doc.versions[0]
        XCTAssertEqual(info.label, "A")
        XCTAssertEqual(info.origin, .manual)
        XCTAssertEqual(info.savedAt, date)
        XCTAssertEqual(info.segmentCount, 3)
        XCTAssertEqual(info.noteLength, 5)
        let version = try store.loadVersion(documentID: doc.id, versionID: info.id)
        XCTAssertEqual(version.info, info)
        XCTAssertEqual(version.transcript, doc.transcript)
        XCTAssertEqual(version.notes, "最初のメモ")
        // 一覧は document.json にも入る
        XCTAssertEqual(store.loadAll().documents.first?.versions, [info])

        doc.notes = "次のメモ"
        doc = try store.addVersion(to: doc, label: "", origin: .manual, date: date.addingTimeInterval(1))
        XCTAssertEqual(doc.versions.map(\.label), ["", "A"])
        XCTAssertEqual(store.loadAll().documents.first?.versions, doc.versions)
        XCTAssertThrowsError(try store.loadVersion(documentID: doc.id, versionID: UUID()))
    }

    func testOverwriteWithNoVersionAddsOne() throws {
        var doc = document(notes: "n")
        doc = try store.overwriteLatestVersion(of: doc, label: "X", date: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(doc.versions.count, 1)
        XCTAssertEqual(doc.versions[0].origin, .manual)
        XCTAssertEqual(doc.versions[0].label, "X")
        XCTAssertEqual(try store.loadVersion(documentID: doc.id, versionID: doc.versions[0].id).notes, "n")
    }

    func testOverwriteWithOnlyAutomaticVersionAddsManualOne() throws {
        var doc = document(notes: "n")
        doc = try store.addVersion(to: doc, label: "戻す前の状態", origin: .beforeRestore, date: Date(timeIntervalSince1970: 1_800_000_000))
        let auto = doc.versions[0]
        doc.notes = "m"
        doc = try store.overwriteLatestVersion(of: doc, label: "X", date: Date(timeIntervalSince1970: 1_800_000_010))
        XCTAssertEqual(doc.versions.count, 2)
        XCTAssertEqual(doc.versions.map(\.origin), [.manual, .beforeRestore])
        XCTAssertEqual(doc.versions[1], auto)
        XCTAssertEqual(try store.loadVersion(documentID: doc.id, versionID: auto.id).notes, "n")
    }

    /// 「訳し直す前」の版: 保存して読み直せ、自動の版として扱う (「いちばん新しい版に上書き」で飛ばす)
    func testBeforeRetranslationVersionRoundTripsAndStaysAutomatic() throws {
        var doc = document(notes: "n")
        try store.save(doc)
        doc = try store.addVersion(to: doc, label: "訳す先の言語を変える前", origin: .beforeRetranslation,
                                   date: Date(timeIntervalSince1970: 1_800_000_000))
        let auto = doc.versions[0]
        XCTAssertEqual(auto.origin, .beforeRetranslation)
        // 書いた形は、名前の文字列
        let text = String(decoding: try Data(contentsOf: store.documentURL(for: doc.id)), as: UTF8.self)
        XCTAssertTrue(text.contains("\"origin\" : \"beforeRetranslation\""), text)
        // 一覧と版の中身から読み直せる
        XCTAssertEqual(store.loadAll().documents.first?.versions, [auto])
        XCTAssertEqual(try store.loadVersion(documentID: doc.id, versionID: auto.id).info.origin, .beforeRetranslation)
        // 自分で残した版ではない
        XCTAssertNil(doc.latestManualVersion)
        doc.notes = "m"
        doc = try store.overwriteLatestVersion(of: doc, label: "X", date: Date(timeIntervalSince1970: 1_800_000_010))
        XCTAssertEqual(doc.versions.map(\.origin), [.manual, .beforeRetranslation])
        XCTAssertEqual(doc.versions[1], auto)
        XCTAssertEqual(try store.loadVersion(documentID: doc.id, versionID: auto.id).notes, "n")
    }

    /// 新しい値を足す前の形 (manual と beforeRestore だけ) の版の見出しは、今までどおり読める
    func testVersionOriginsWrittenBeforeRetranslationExistedStillLoad() throws {
        let decoder = LibraryStore.decoder()
        let manual = try decoder.decode(VersionInfo.self, from: Data("""
        { "id" : "\(UUID().uuidString)", "label" : "A", "noteLength" : 3, "origin" : "manual", "savedAt" : "2026-11-12T10:20:31.5Z", "segmentCount" : 2 }
        """.utf8))
        XCTAssertEqual(manual.origin, .manual)
        XCTAssertEqual(manual.label, "A")
        let restore = try decoder.decode(VersionInfo.self, from: Data("""
        { "id" : "\(UUID().uuidString)", "label" : "戻す前の状態", "noteLength" : 0, "origin" : "beforeRestore", "savedAt" : "2026-11-12T10:20:31.5Z", "segmentCount" : 2 }
        """.utf8))
        XCTAssertEqual(restore.origin, .beforeRestore)
        // origin の無い古い見出しは、自分で残した版
        let bare = try decoder.decode(VersionInfo.self, from: Data("""
        { "id" : "\(UUID().uuidString)", "savedAt" : "2026-11-12T10:20:31.5Z" }
        """.utf8))
        XCTAssertEqual(bare.origin, .manual)
    }

    func testOverwriteReplacesManualVersionUnderNewerAutomaticOne() throws {
        var doc = document(notes: "a")
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: t0)
        let manual = doc.versions[0]
        doc.notes = "auto"
        doc = try store.addVersion(to: doc, label: "戻す前の状態", origin: .beforeRestore, date: t0.addingTimeInterval(1))
        let auto = doc.versions[0]
        doc.notes = "c は長いメモ"
        doc.transcript.segments.removeLast()
        let t2 = t0.addingTimeInterval(2)
        doc = try store.overwriteLatestVersion(of: doc, label: "C", date: t2)
        XCTAssertEqual(doc.versions.count, 2)
        XCTAssertEqual(doc.versions[0].id, manual.id, "keeps the id")
        XCTAssertEqual(doc.versions[0].label, "C")
        XCTAssertEqual(doc.versions[0].savedAt, t2)
        XCTAssertEqual(doc.versions[0].segmentCount, 2)
        XCTAssertEqual(doc.versions[0].noteLength, 7)
        XCTAssertEqual(doc.versions[1], auto)
        let content = try store.loadVersion(documentID: doc.id, versionID: manual.id)
        XCTAssertEqual(content.notes, "c は長いメモ")
        XCTAssertEqual(content.transcript.segments.count, 2)
        XCTAssertEqual(content.info, doc.versions[0])
        XCTAssertEqual(try store.loadVersion(documentID: doc.id, versionID: auto.id).notes, "auto")
        XCTAssertEqual(store.loadAll().documents.first?.versions, doc.versions)
        XCTAssertEqual(doc.latestManualVersion?.id, manual.id)
    }

    func testDeleteVersion() throws {
        var doc = document()
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_000))
        doc = try store.addVersion(to: doc, label: "B", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_001))
        let a = doc.versions[1]
        doc = try store.deleteVersion(of: doc, versionID: a.id)
        XCTAssertEqual(doc.versions.map(\.label), ["B"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.versionURL(documentID: doc.id, versionID: a.id).path))
        XCTAssertEqual(store.loadAll().documents.first?.versions.map(\.label), ["B"])
        // もう無い版を消しても失敗しない
        doc = try store.deleteVersion(of: doc, versionID: a.id)
        XCTAssertEqual(doc.versions.count, 1)
    }

    func testIndexEntryWithMissingFileIsDroppedAtLoad() throws {
        var doc = document()
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_000))
        doc = try store.addVersion(to: doc, label: "B", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_001))
        try FileManager.default.removeItem(at: store.versionURL(documentID: doc.id, versionID: doc.versions[0].id))
        XCTAssertEqual(store.loadAll().documents.first?.versions.map(\.label), ["A"])
    }

    func testRestoringEachCombination() {
        let doc = document(notes: "いまのメモ")
        var old = doc.transcript
        old.segments = [TranscriptSegment(start: 0, end: 1, text: "old")]
        let version = DocumentVersion(info: VersionInfo(savedAt: Date(), segmentCount: 1, noteLength: 6),
                                      transcript: old, notes: "古いメモ")
        let both = doc.restoring(version, transcript: true, notes: true)
        XCTAssertEqual(both.transcript, old)
        XCTAssertEqual(both.notes, "古いメモ")
        let onlyTranscript = doc.restoring(version, transcript: true, notes: false)
        XCTAssertEqual(onlyTranscript.transcript, old)
        XCTAssertEqual(onlyTranscript.notes, "いまのメモ")
        let onlyNotes = doc.restoring(version, transcript: false, notes: true)
        XCTAssertEqual(onlyNotes.transcript, doc.transcript)
        XCTAssertEqual(onlyNotes.notes, "古いメモ")
        XCTAssertEqual(doc.restoring(version, transcript: false, notes: false), doc)
        for d in [both, onlyTranscript, onlyNotes] {
            XCTAssertEqual(d.id, doc.id)
            XCTAssertEqual(d.versions, doc.versions)
            XCTAssertEqual(d.updatedAt, doc.updatedAt)
        }
    }

    func testCopiedFolderLoadsUnderItsOwnName() throws {
        let doc = document(notes: "写したメモ")
        try store.save(doc)
        let copyID = UUID()
        try FileManager.default.copyItem(at: store.folder(for: doc.id), to: store.folder(for: copyID))
        let loaded = store.loadAll().documents
        XCTAssertEqual(Set(loaded.map(\.id)), [doc.id, copyID])
        let copy = try XCTUnwrap(loaded.first { $0.id == copyID })
        XCTAssertEqual(copy.notes, "写したメモ")
        // 保存し直しても、元のフォルダは変わらない
        var changed = copy
        changed.title = "copy"
        try store.save(changed)
        XCTAssertEqual(store.load(id: doc.id)?.title, doc.title)
        XCTAssertEqual(store.load(id: copyID)?.title, "copy")
    }

    func testDeleteRemovesFolderAndSaveNotesDoesNotBringItBack() throws {
        var doc = document(notes: "x")
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_000))
        try store.delete(id: doc.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folder(for: doc.id).path))
        try store.saveNotes(id: doc.id, text: "後から")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.folder(for: doc.id).path))
        XCTAssertTrue(store.loadAll().documents.isEmpty)
        // 無いものを消しても失敗しない
        XCTAssertNoThrow(try store.delete(id: doc.id))
    }

    func testDefaultRoot() {
        XCTAssertEqual(LibraryStore.defaultRoot(environment: ["KIKIMIMI_LIBRARY_DIR": "/tmp/lib"]).path, "/tmp/lib")
        let standard = LibraryStore.defaultRoot(environment: [:])
        XCTAssertEqual(standard.lastPathComponent, "Library")
        XCTAssertEqual(standard.deletingLastPathComponent().lastPathComponent, "Kikimimi")
    }

    // MARK: メモに引用

    func testNoteQuoteLine() {
        XCTAssertEqual(NoteQuote.line(time: 142.7, text: "Have you ever played?"), "> [02:22] Have you ever played?\n")
        XCTAssertEqual(NoteQuote.line(time: 5, text: " Hi "), "> [00:05] Hi\n")
        XCTAssertEqual(NoteQuote.line(time: 3723, text: "Long talk"), "> [1:02:03] Long talk\n")
        XCTAssertEqual(NoteQuote.line(time: 61, text: "one\ntwo\r\nthree"), "> [01:01] one two three\n")
    }

    func testNoteQuoteAppending() {
        let quote = "> [00:05] Hi\n"
        XCTAssertEqual(NoteQuote.appending(quote, to: ""), quote)
        XCTAssertEqual(NoteQuote.appending(quote, to: "メモ"), "メモ\n\n" + quote)
        XCTAssertEqual(NoteQuote.appending(quote, to: "メモ\n"), "メモ\n\n" + quote)
        XCTAssertEqual(NoteQuote.appending(quote, to: "メモ\n\n"), "メモ\n\n" + quote)
        // 続けて引用しても、引用の間に空の行が 1 つ
        let twice = NoteQuote.appending("> [00:09] Bye\n", to: NoteQuote.appending(quote, to: ""))
        XCTAssertEqual(twice, quote + "\n> [00:09] Bye\n")
    }
}
