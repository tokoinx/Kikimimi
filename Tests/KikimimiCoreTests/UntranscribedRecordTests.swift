import XCTest
@testable import KikimimiCore

/// 文字にならなかった所の記録 (`UntranscribedSpeech.Record`) と、保存の形 (`SavedDocument` の 2 つの項目)
final class UntranscribedRecordTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-untranscribed-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private var store: LibraryStore { LibraryStore(root: root) }

    private typealias Hole = UntranscribedSpeech.Hole

    private func assessment(holes: [Hole], speech: Double = 300, notify: Bool = true) -> UntranscribedSpeech.Assessment {
        let total = holes.reduce(0) { $0 + $1.speech }
        return UntranscribedSpeech.Assessment(speechSeconds: speech, uncoveredSeconds: total + 1, holes: holes,
                                              holeSeconds: total, limitSeconds: 10, shouldNotify: notify)
    }

    private func sampleRecord() -> UntranscribedSpeech.Record {
        UntranscribedSpeech.Record(speechSeconds: 160, holeSeconds: 15.6, holeCount: 3,
                                   holes: [Hole(start: 20.5, end: 25, speech: 4), Hole(start: 150.3, end: 158, speech: 7.2),
                                           Hole(start: 170.1, end: 174.6, speech: 4.4)])
    }

    private func document() -> SavedDocument {
        let segments = [TranscriptSegment(start: 0, end: 2, text: "こんにちは。"),
                        TranscriptSegment(start: 2, end: 4, text: "今日は確認です。")]
        let transcript = Transcript(sourceName: "talk.m4a", segments: segments, language: "ja", model: "small",
                                    duration: 4, elapsed: 1)
        let created = Date(timeIntervalSince1970: 1_800_000_000)
        return SavedDocument(title: "talk.m4a", sourcePath: "/Users/me/Music/talk.m4a", createdAt: created,
                             updatedAt: created.addingTimeInterval(10), languageCode: "ja", transcript: transcript)
    }

    // MARK: 記録

    func testNoRecordWhenNotNotifying() {
        let a = assessment(holes: [Hole(start: 1, end: 4, speech: 3)], notify: false)
        XCTAssertNil(UntranscribedSpeech.Record(assessment: a))
    }

    func testRecordKeepsCountsAndSeconds() throws {
        let holes = [Hole(start: 10, end: 14, speech: 4), Hole(start: 60, end: 70, speech: 8.5)]
        let record = try XCTUnwrap(UntranscribedSpeech.Record(assessment: assessment(holes: holes, speech: 280)))
        XCTAssertEqual(record.speechSeconds, 280)
        XCTAssertEqual(record.holeSeconds, 12.5)
        XCTAssertEqual(record.holeCount, 2)
        XCTAssertEqual(record.holes, holes)
    }

    func testRecordKeepsAtMost100PlacesButCountsAll() throws {
        let holes = (0..<130).map { Hole(start: Double($0) * 10, end: Double($0) * 10 + 3, speech: 3) }
        let record = try XCTUnwrap(UntranscribedSpeech.Record(assessment: assessment(holes: holes, speech: 2000)))
        XCTAssertEqual(UntranscribedSpeech.Record.maxStoredHoles, 100)
        XCTAssertEqual(record.holes.count, 100)
        XCTAssertEqual(record.holes, Array(holes.prefix(100)), "the first places in time order are kept")
        XCTAssertEqual(record.holeCount, 130)
        XCTAssertEqual(record.holeSeconds, 390, "the total covers all places")
    }

    func testRecordRoundsSecondsTo2Decimals() throws {
        let holes = [Hole(start: 12.344_9, end: 15.005_1, speech: 2.666_666)]
        let a = UntranscribedSpeech.Assessment(speechSeconds: 100.123_456, uncoveredSeconds: 3, holes: holes,
                                               holeSeconds: 12.345_678, limitSeconds: 10, shouldNotify: true)
        let record = try XCTUnwrap(UntranscribedSpeech.Record(assessment: a))
        XCTAssertEqual(record.speechSeconds, 100.12)
        XCTAssertEqual(record.holeSeconds, 12.35)
        XCTAssertEqual(record.holes, [Hole(start: 12.34, end: 15.01, speech: 2.67)])
    }

    // MARK: 保存の形

    /// 在る時だけ書き、読み直すと同じ。書き方の番号は 1 のまま
    func testFieldsAreWrittenOnlyWhenSetAndRoundTrip() throws {
        var doc = document()
        try store.save(doc)
        var json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertFalse(json.contains("untranscribed"), "nothing is written when there is no record and the notice is not closed")
        XCTAssertNil(store.load(id: doc.id)?.untranscribedSpeech)
        XCTAssertEqual(store.load(id: doc.id)?.untranscribedNoticeDismissed, false)
        doc.untranscribedSpeech = sampleRecord()
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertTrue(json.contains("\"untranscribedSpeech\""))
        XCTAssertFalse(json.contains("untranscribedNoticeDismissed"), "the closed mark is written only when true")
        XCTAssertEqual(store.load(id: doc.id), doc)
        doc.untranscribedNoticeDismissed = true
        try store.save(doc)
        json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertTrue(json.contains("\"untranscribedNoticeDismissed\" : true"))
        let back = try XCTUnwrap(store.load(id: doc.id))
        XCTAssertEqual(back, doc)
        XCTAssertEqual(back.formatVersion, 1)
        XCTAssertEqual(SavedDocument.currentFormatVersion, 1)
    }

    /// 2 つの項目の無い古いファイルは、nil と false で読む
    func testOldDocumentWithoutTheKeysLoads() throws {
        let id = UUID()
        let json = """
        {
          "id" : "\(id.uuidString)",
          "createdAt" : "2026-11-12T10:20:30Z",
          "transcript" : { "sourceName" : "rec.wav", "segments" : [], "duration" : 1, "elapsed" : 0.5 }
        }
        """
        let doc = try LibraryStore.decoder().decode(SavedDocument.self, from: Data(json.utf8))
        XCTAssertEqual(doc.id, id)
        XCTAssertNil(doc.untranscribedSpeech)
        XCTAssertFalse(doc.untranscribedNoticeDismissed)
    }

    /// 読めない形の記録・閉じた印は捨て、文書の残りは読む
    func testBrokenValuesAreIgnoredAndTheRestLoads() throws {
        let id = UUID()
        for broken in ["{\"holes\" : \"nope\"}", "[1, 2]", "\"text\"", "{\"speechSeconds\" : 1}"] {
            let json = """
            {
              "id" : "\(id.uuidString)",
              "title" : "rec",
              "languageCode" : "ja",
              "untranscribedSpeech" : \(broken),
              "untranscribedNoticeDismissed" : "yes",
              "transcript" : { "sourceName" : "rec.wav", "segments" : [], "duration" : 3, "elapsed" : 0.5 }
            }
            """
            let doc = try LibraryStore.decoder().decode(SavedDocument.self, from: Data(json.utf8))
            XCTAssertNil(doc.untranscribedSpeech, broken)
            XCTAssertFalse(doc.untranscribedNoticeDismissed, broken)
            XCTAssertEqual(doc.title, "rec")
            XCTAssertEqual(doc.languageCode, "ja")
            XCTAssertEqual(doc.transcript.duration, 3)
        }
    }

    /// 上限より多い所を書いたファイルは、上限で切って読む。数は、残した所の数より小さくしない
    func testTooManyPlacesAreClippedWhenRead() throws {
        var doc = document()
        let holes = (0..<140).map { Hole(start: Double($0) * 10, end: Double($0) * 10 + 3, speech: 3) }
        doc.untranscribedSpeech = UntranscribedSpeech.Record(speechSeconds: 2000, holeSeconds: 420, holeCount: 2, holes: holes)
        try store.save(doc)
        let back = try XCTUnwrap(store.load(id: doc.id)?.untranscribedSpeech)
        XCTAssertEqual(back.holes.count, 100)
        XCTAssertEqual(back.holeCount, 100)
    }

    /// 版には入れない (文書そのものは持つ)
    func testFieldsAreNotInVersions() throws {
        var doc = document()
        doc.untranscribedSpeech = sampleRecord()
        doc.untranscribedNoticeDismissed = true
        try store.save(doc)
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_500))
        let data = try Data(contentsOf: store.versionURL(documentID: doc.id, versionID: doc.versions[0].id))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("untranscribed"))
        let back = store.load(id: doc.id)
        XCTAssertEqual(back?.untranscribedSpeech, sampleRecord(), "the document itself keeps it")
        XCTAssertEqual(back?.untranscribedNoticeDismissed, true)
    }

    /// 2 度書いても同じバイト
    func testTwoSavesWriteIdenticalBytes() throws {
        var doc = document()
        doc.untranscribedSpeech = sampleRecord()
        doc.untranscribedNoticeDismissed = true
        try store.save(doc)
        let first = try Data(contentsOf: store.documentURL(for: doc.id))
        let other = LibraryStore(root: root.appendingPathComponent("other", isDirectory: true))
        try other.save(doc)
        try store.save(doc)
        XCTAssertEqual(try Data(contentsOf: store.documentURL(for: doc.id)), first)
        XCTAssertEqual(try Data(contentsOf: other.documentURL(for: doc.id)), first)
    }
}
