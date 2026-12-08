import XCTest
@testable import KikimimiCore

/// 行の話者 (SpeakerMark): 付ける・変える・名前・まとめる・消す・保存と版・壊れた値・古いファイル・一覧の行・書き出し・作業役の結果
final class SpeakerMarkTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-speakers-\(UUID().uuidString)", isDirectory: true)
        L10n.language = .en
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        L10n.language = .en
    }

    private func transcript(_ count: Int = 6) -> Transcript {
        let segments = (0..<count).map { i in
            TranscriptSegment(start: Double(i) * 2, end: Double(i) * 2 + 2, text: "Line \(i).",
                              translation: i % 2 == 0 ? "行 \(i)。" : nil, language: "en")
        }
        return Transcript(sourceName: "talk.m4a", segments: segments, language: "en", duration: Double(count) * 2,
                          translationLanguage: "ja")
    }

    // MARK: 付ける・変える・名前・まとめる・消す

    func testAssignRenameMergeAndClear() {
        var t = transcript()
        let ids = t.segments.map(\.id)
        XCTAssertFalse(t.hasSpeakers)
        XCTAssertEqual(t.speakerCount, 0)
        XCTAssertTrue(t.setSpeakers([ids[0]: 0, ids[1]: 1, ids[2]: 0, ids[3]: 2, ids[4]: 1]))
        XCTAssertEqual(t.speakerCount, 3)
        XCTAssertEqual(t.speakerName(forSegment: ids[3]), "Speaker 3")
        XCTAssertNil(t.speakerName(forSegment: ids[5]))
        // 名前を変える (整えて、上限で切る)・空で既定の名前に戻す
        XCTAssertTrue(t.renameSpeaker(1, to: "  Ada\nLovelace  "))
        XCTAssertEqual(t.speakerName(1), "Ada Lovelace")
        XCTAssertTrue(t.renameSpeaker(2, to: String(repeating: "x", count: 60)))
        XCTAssertEqual(t.speakerName(2).count, SpeakerMark.maxNameLength)
        XCTAssertFalse(t.renameSpeaker(1, to: "Ada Lovelace"))
        // 行の話者を変える・外す
        XCTAssertTrue(t.setSpeaker(2, forSegments: [ids[0], UUID()]))
        XCTAssertEqual(t.speaker(forSegment: ids[0]), 2)
        XCTAssertTrue(t.setSpeaker(nil, forSegments: [ids[0]]))
        XCTAssertNil(t.speaker(forSegment: ids[0]))
        XCTAssertFalse(t.setSpeaker(SpeakerMark.maxSpeakers, forSegments: [ids[0]]))
        // 新しい話者
        let added = t.addSpeaker()
        XCTAssertEqual(added, 3)
        XCTAssertTrue(t.setSpeaker(3, forSegments: [ids[5]]))
        XCTAssertEqual(t.speakerName(forSegment: ids[5]), "Speaker 4")
        // 話者 1 (番号 1) を話者 0 にまとめる: 後ろの番号を詰め、名前の表も詰める
        XCTAssertTrue(t.mergeSpeaker(1, into: 0))
        XCTAssertEqual(t.speaker(forSegment: ids[1]), 0)
        XCTAssertEqual(t.speaker(forSegment: ids[3]), 1)
        XCTAssertEqual(t.speaker(forSegment: ids[5]), 2)
        XCTAssertEqual(t.speakerName(1).count, SpeakerMark.maxNameLength)
        XCTAssertEqual(t.speakerCount, 3)
        XCTAssertFalse(t.mergeSpeaker(0, into: 0))
        XCTAssertFalse(t.mergeSpeaker(7, into: 0))
        // 全部消す
        XCTAssertTrue(t.clearSpeakers())
        XCTAssertNil(t.speakers)
        XCTAssertNil(t.speakerNames)
        XCTAssertFalse(t.clearSpeakers())
    }

    func testPruneDropsMissingSegmentsBadNumbersAndDuplicates() {
        var t = transcript()
        let ids = t.segments.map(\.id)
        t.speakers = [SpeakerMark(segmentID: ids[0], speaker: 0), SpeakerMark(segmentID: UUID(), speaker: 1),
                      SpeakerMark(segmentID: ids[1], speaker: -3), SpeakerMark(segmentID: ids[2], speaker: 99),
                      SpeakerMark(segmentID: ids[0], speaker: 1)]
        t.speakerNames = ["", "Bo", "", "", ""]
        XCTAssertEqual(t.validSpeakers, [ids[0]: 1])
        t.pruneSpeakers()
        XCTAssertEqual(t.speakers, [SpeakerMark(segmentID: ids[0], speaker: 1)])
        XCTAssertEqual(t.speakerNames, ["", "Bo"])
        // 消えた行の印は残らない
        t.segments.remove(at: 0)
        t.pruneSpeakers()
        XCTAssertNil(t.speakers)
        XCTAssertEqual(t.speakerNames, ["", "Bo"])
    }

    // MARK: 保存・版・壊れた値・古いファイル

    func testRoundTripThroughSavedDocumentAndVersion() throws {
        var t = transcript()
        let ids = t.segments.map(\.id)
        t.setSpeakers([ids[0]: 0, ids[1]: 1, ids[2]: 0])
        t.renameSpeaker(0, to: "Mia")
        let store = LibraryStore(root: root)
        var doc = SavedDocument(title: "talk.m4a", createdAt: Date(timeIntervalSince1970: 1_800_000_000), transcript: t)
        try store.save(doc)
        let json = try String(contentsOf: store.documentURL(for: doc.id), encoding: .utf8)
        XCTAssertTrue(json.contains("\"speakers\""))
        XCTAssertTrue(json.contains("\"speakerNames\""))
        XCTAssertEqual(store.load(id: doc.id)?.transcript, t)
        doc = try store.addVersion(to: doc, label: "A", origin: .manual, date: Date(timeIntervalSince1970: 1_800_000_100))
        let version = try store.loadVersion(documentID: doc.id, versionID: doc.versions[0].id)
        XCTAssertEqual(version.transcript.speakers, t.speakers)
        XCTAssertEqual(version.transcript.speakerNames, t.speakerNames)
        let first = try Data(contentsOf: store.documentURL(for: doc.id))
        try store.save(doc)
        XCTAssertEqual(try Data(contentsOf: store.documentURL(for: doc.id)), first)
        XCTAssertTrue(Exporter.json(t).contains("\"speakerNames\""))
    }

    /// Transcript の読み方は手で書いている (`init(from:)`)。項目を足して読み方に足し忘れると、その項目は黙って消える。
    /// 項目の数で見張り、全部の項目を入れた結果が、書いて読んでそのまま戻る事を見る
    func testTranscriptFieldCountMatchesDecoder() throws {
        XCTAssertEqual(Mirror(reflecting: Transcript(sourceName: "a")).children.count, 15,
                       "Transcript に項目を足したら、init(from:) にも足して、この数を直す")
        var t = transcript()
        let ids = t.segments.map(\.id)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        t.model = "large-v3"
        t.elapsed = 3
        t.audit = AuditReport(changes: [], model: "m", reviewedCount: 6, date: date)
        t.translationModel = "tm"
        t.translationReview = [TranslationNote(head: ids[0], signature: "s", origin: "machine")]
        t.lineEdits = [LineEdit(segmentID: ids[1], heard: "Line 1", edited: "Line 1.", date: date)]
        t.marks = [LineMark(segmentID: ids[2], color: .green, date: date)]
        t.setSpeakers([ids[0]: 0, ids[3]: 1])
        t.renameSpeaker(1, to: "Bo")
        t.languageAnalysis = LanguageAnalysis(policy: .auto, setting: "auto", outcome: .single, languages: ["en"],
                                              scores: [LanguageScore(code: "en", probability: 0.98)], used: "en")
        let mirror = Mirror(reflecting: t)
        for child in mirror.children {
            if let optional = child.value as? any OptionalProtocolForTest {
                XCTAssertFalse(optional.isNone, "\(child.label ?? "?") が空のまま")
            }
        }
        let back = try JSONDecoder().decode(Transcript.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(back, t)
    }

    func testOldFileLoadsAndNothingIsWrittenWithoutSpeakers() throws {
        let old = try JSONDecoder().decode(Transcript.self, from: Data("""
        {"sourceName": "a", "segments": [], "duration": 0, "elapsed": 0}
        """.utf8))
        XCTAssertNil(old.speakers)
        XCTAssertNil(old.speakerNames)
        let written = String(decoding: try LibraryStore.encoder().encode(transcript()), as: UTF8.self)
        XCTAssertFalse(written.contains("\"speakers\""))
        XCTAssertFalse(written.contains("\"speakerNames\""))
    }

    func testBrokenSpeakerFieldsDoNotBreakTheTranscript() throws {
        let t = transcript(2)
        let id = t.segments[0].id.uuidString
        var json = String(decoding: try JSONEncoder().encode(t), as: UTF8.self)
        json.removeLast()
        // 話者の項目が壊れている: 結果は読めて、話者だけが無い
        let broken = json + #","speakers": [{"segmentID": 5}], "speakerNames": "no"}"#
        let read = try JSONDecoder().decode(Transcript.self, from: Data(broken.utf8))
        XCTAssertEqual(read.segments, t.segments)
        XCTAssertNil(read.speakers)
        XCTAssertNil(read.speakerNames)
        // 範囲の外の番号・長すぎる名前・多すぎる名前は、読む時に整える
        let names = (0..<30).map { "\"" + String(repeating: "n", count: $0 == 0 ? 80 : 1) + "\"" }.joined(separator: ",")
        let odd = json + #","speakers": [{"segmentID": "\#(id)", "speaker": 0}, {"segmentID": "\#(id)", "speaker": 400}],"#
            + #""speakerNames": [\#(names)]}"#
        let cleaned = try JSONDecoder().decode(Transcript.self, from: Data(odd.utf8))
        XCTAssertEqual(cleaned.speakers, [SpeakerMark(segmentID: t.segments[0].id, speaker: 0)])
        XCTAssertEqual(cleaned.speakerNames?.count, SpeakerMark.maxSpeakers)
        XCTAssertEqual(cleaned.speakerNames?.first?.count, SpeakerMark.maxNameLength)
    }

    // MARK: 一覧の行

    func testRowsCarryTheSpeakerAndRebuildWhenItChanges() {
        var t = transcript()
        let ids = t.segments.map(\.id)
        let cache = TranscriptRowCache()
        let job = UUID()
        let plain = cache.items(of: t, job: job, done: true, bilingual: false, query: "")
        XCTAssertTrue(plain.allSatisfy { $0.speaker == nil })
        t.setSpeakers([ids[0]: 0, ids[1]: 1])
        t.renameSpeaker(1, to: "Bo")
        let rows = cache.items(of: t, job: job, done: true, bilingual: false, query: "")
        XCTAssertEqual(rows[0].speaker, SpeakerTag(number: 0, name: "Speaker 1"))
        XCTAssertEqual(rows[1].speaker, SpeakerTag(number: 1, name: "Bo"))
        XCTAssertNil(rows[2].speaker)
        // 対訳の行は、話者の在る初めの区間の話者
        t.segments[2].translationCovers = [ids[3]]
        t.segments[3].translation = nil
        t.setSpeakers([ids[3]: 1])
        let units = cache.items(of: t, job: job, done: true, bilingual: true, query: "")
        XCTAssertEqual(units.first { $0.id == ids[2] }?.speaker?.number, 1)
    }

    /// 画面の言語を変えると、同じ表でも行を作り直し、行の話者の既定の名前が新しい言語になる
    func testDefaultSpeakerNameFollowsTheLanguage() {
        var t = transcript()
        t.setSpeakers([t.segments[0].id: 0])
        let cache = TranscriptRowCache()
        let job = UUID()
        L10n.language = .en
        XCTAssertEqual(cache.items(of: t, job: job, done: true, bilingual: false, query: "").first?.speaker?.name, "Speaker 1")
        L10n.language = .ja
        XCTAssertEqual(cache.items(of: t, job: job, done: true, bilingual: false, query: "").first?.speaker?.name, "話者 1")
        XCTAssertEqual(cache.items(of: t, job: job, done: true, bilingual: false, query: "").first?.speakerColumn, ["話者 1"])
    }

    /// 話者の列: 話者の在る結果では、どの行 (話者の無い行も) が同じ名前の全部を持ち、名前を変える・まとめる・
    /// 足すと、どの行の物も変わる。話者の無い結果は nil (列を作らない)
    func testEveryRowCarriesTheSameSpeakerColumn() {
        var t = transcript()
        let ids = t.segments.map(\.id)
        let cache = TranscriptRowCache()
        let job = UUID()
        func columns(_ bilingual: Bool = false, hideFillers: Bool = false) -> [[String]?] {
            cache.items(of: t, job: job, done: true, bilingual: bilingual, query: "", hideFillers: hideFillers)
                .map(\.speakerColumn)
        }
        XCTAssertTrue(columns().allSatisfy { $0 == nil })
        t.setSpeakers([ids[0]: 0, ids[1]: 1])
        XCTAssertEqual(Set(columns().map { $0 ?? [] }), [["Speaker 1", "Speaker 2"]])
        XCTAssertEqual(Set(columns(true).map { $0 ?? [] }), [["Speaker 1", "Speaker 2"]])
        XCTAssertEqual(Set(columns(hideFillers: true).map { $0 ?? [] }), [["Speaker 1", "Speaker 2"]])
        // 名前を変える (長い名前は行に出す短い名前)
        t.renameSpeaker(1, to: "Bartholomew Longname")
        XCTAssertEqual(Set(columns().map { $0 ?? [] }), [["Speaker 1", SpeakerMark.shortName("Bartholomew Longname")]])
        XCTAssertEqual(SpeakerMark.shortName("Bartholomew Longname").count, SpeakerMark.maxShown)
        // 足す (行に付けた話者だけが入る)
        let added = t.addSpeaker()
        XCTAssertNotNil(added)
        t.setSpeaker(added, forSegments: [ids[4]])
        XCTAssertEqual(Set(columns().map { $0 ?? [] }),
                       [["Speaker 1", SpeakerMark.shortName("Bartholomew Longname"), "Speaker 3"]])
        // まとめる
        t.mergeSpeaker(1, into: 0)
        let merged = columns()
        XCTAssertEqual(Set(merged.map { $0?.count ?? 0 }).count, 1)
        XCTAssertFalse(merged[0]?.contains(SpeakerMark.shortName("Bartholomew Longname")) ?? true)
        // 消す
        t.clearSpeakers()
        XCTAssertTrue(columns().allSatisfy { $0 == nil })
    }

    // MARK: 書き出し

    func testExportsNameTheSpeakerOnceAndPlainResultsDoNotChange() {
        var t = transcript(3)
        let before = ExportFormat.allCases.flatMap { format in
            ExportContent.available(for: format).map { Exporter.render(t, as: format, content: $0, target: "ja") }
        }
        let ids = t.segments.map(\.id)
        t.setSpeakers([ids[0]: 0, ids[1]: 1])
        t.renameSpeaker(1, to: "Bo")
        XCTAssertEqual(Exporter.txt(t), "Speaker 1: Line 0.\nBo: Line 1.\nLine 2.\n")
        XCTAssertTrue(Exporter.txt(t, content: .bilingual).contains("] Speaker 1: Line 0.\n        行 0。"))
        XCTAssertTrue(Exporter.txt(t, content: .translation).hasPrefix("Speaker 1: 行 0。\n"))
        XCTAssertTrue(Exporter.markdown(t).contains("- **00:02** Bo: Line 1."))
        XCTAssertTrue(Exporter.markdown(t, content: .bilingual).contains("| Speaker 1: Line 0. | 行 0。 |"))
        let csv = Exporter.csv(t)
        XCTAssertTrue(csv.hasPrefix("start,end,text,speaker\n"))
        XCTAssertTrue(csv.contains("\"Line 1.\",\"Bo\"\n"))
        XCTAssertTrue(csv.hasSuffix("\"Line 2.\",\"\"\n"))
        XCTAssertTrue(Exporter.render(t, as: .docx).contains("Speaker 1: Line 0."))
        // 字幕には付けない
        XCTAssertFalse(Exporter.srt(t).contains("Speaker"))
        XCTAssertFalse(Exporter.vtt(t).contains("Speaker"))
        // 言いよどみを隠す時も付く
        XCTAssertTrue(Exporter.render(t, as: .txt, hideFillers: true).hasPrefix("Speaker 1: "))
        // 話者を消すと、前と同じ出力
        t.clearSpeakers()
        let after = ExportFormat.allCases.flatMap { format in
            ExportContent.available(for: format).map { Exporter.render(t, as: format, content: $0, target: "ja") }
        }
        XCTAssertEqual(after, before)
    }

    // MARK: 作業役の結果

    func testDiarizationOutputNumbersByFirstAppearanceAndDropsBadValues() throws {
        let out = DiarizationOutput.make(duration: 30, raw: [
            (start: 10, end: 12, label: "S7", embedding: [1, 0]),
            (start: 0, end: 4, label: "S3", embedding: [0, 1]),
            (start: 5, end: 5, label: "S3", embedding: []),
            (start: .nan, end: 9, label: "S1", embedding: []),
            (start: 20, end: 25, label: "S7", embedding: [Float.infinity])
        ])
        XCTAssertEqual(out.spans.map(\.start), [0, 10, 20])
        XCTAssertEqual(out.spans.map(\.speaker), [0, 1, 1])
        XCTAssertEqual(out.spans[2].embedding, [])
        XCTAssertEqual(out.speakerCount, 2)
        // 同じ中身なら同じバイト。読み直すと同じ
        XCTAssertEqual(try out.encoded(), try out.encoded())
        XCTAssertEqual(DiarizationOutput.decode(try out.encoded()), out)
        XCTAssertNil(DiarizationOutput.decode(Data("{".utf8)))
        // 上限より多い番号は捨てる
        let wide = DiarizationOutput(duration: 5, spans: [.init(start: 0, end: 1, speaker: 500)]).cleaned()
        XCTAssertTrue(wide.spans.isEmpty)
        // 確認用の決まった結果
        let check = DiarizationOutput.selfCheck(duration: 60)
        XCTAssertEqual(check.speakerCount, 3)
        XCTAssertEqual(check, check.cleaned())
    }

    /// README のライセンスの行は、モデルの取得元の版 (`DiarizerModelSpec.revision`) への URL を持つ。
    /// リンク切れの検査 (`make check-links`) は、文書の URL としてそれを見るので、版を変えた時に README を
    /// 直し忘れると、検査が古い版を見続ける。ここで、2 つの README が今の版を書いている事を見る
    func testReadmesNameTheDiarizerModelRevision() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let link = "https://huggingface.co/\(DiarizerModelSpec.repository)/tree/\(DiarizerModelSpec.revision)"
        for name in ["README.md", "README.en.md"] {
            let text = try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
            XCTAssertTrue(text.contains(link), "\(name) should link to the pinned model revision: \(link)")
        }
    }

    func testDiarizerModelFilesArePickedOnlyFromTheTwoFolders() {
        func entry(_ path: String, _ type: String = "file", size: Int64? = 10) -> HFFileEntry {
            HFFileEntry(type: type, path: path, size: size, lfs: nil)
        }
        let picked = DiarizerModelSpec.files(from: [
            entry("pyannote_segmentation.mlmodelc/coremldata.bin"),
            entry("pyannote_segmentation.mlmodelc/weights", "directory"),
            entry("pyannote_segmentation.mlmodelc/weights/weight.bin"),
            entry("wespeaker_v2.mlmodelc/model.mil"),
            entry("Segmentation.mlmodelc/model.mil"),
            entry("config.json"),
            entry("wespeaker_v2.mlmodelc/../evil"),
            entry("wespeaker_v2.mlmodelc/huge.bin", size: 1 << 40)
        ])
        XCTAssertEqual(picked?.map(\.path), ["pyannote_segmentation.mlmodelc/coremldata.bin",
                                             "pyannote_segmentation.mlmodelc/weights/weight.bin",
                                             "wespeaker_v2.mlmodelc/model.mil"])
        XCTAssertNil(DiarizerModelSpec.files(from: [entry("pyannote_segmentation.mlmodelc/a")]))
        XCTAssertEqual(DiarizerModelSpec.downloadURL(path: "wespeaker_v2.mlmodelc/model.mil")?.absoluteString,
                       "https://huggingface.co/FluidInference/speaker-diarization-coreml/resolve/"
                       + DiarizerModelSpec.revision + "/wespeaker_v2.mlmodelc/model.mil")
    }
}

/// 試験の中で、Optional の項目が空かを見るための印
private protocol OptionalProtocolForTest {
    var isNone: Bool { get }
}

extension Optional: OptionalProtocolForTest {
    var isNone: Bool { self == nil }
}
