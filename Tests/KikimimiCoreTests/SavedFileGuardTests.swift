import Foundation
import XCTest
@testable import KikimimiCore

/// 保存したファイルの 1 バイトが壊れていても、アプリが落ちない事。
/// macOS 14 の JSONDecoder は、名前 (鍵) の文字列が JSON として正しくないと、投げずに落ちる (`JSONInput` の説明)。
/// 見る事: (1) 見張りが、UTF-8 として正しくない並びを、漏れなく断る。(2) アプリの置き場の全部が、名前の壊れたファイルを
/// 「読めない」として扱う。(3) 見張りを通さずに読む所が、知らないうちに増えない。
/// (2026-12-17 より前は、0xA9 だけが見張りを抜け、「育成」の置き場 3 つは、見張りを通していなかった。そのうち版とテストの結果の一覧は、起動のたびに読む)
final class SavedFileGuardTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-saved-files-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    /// 名前の中に在ると、JSONDecoder が落ちるバイト (制御文字・続きのバイトだけ・0xA9・UTF-8 に無いバイト)
    private static let badBytes: [UInt8] = [0x01, 0x80, 0xA9, 0xFF]

    /// ファイルの初めの名前の、頭の 1 字を替える (`{"format"…` → `{"<そのバイト>ormat"…`)
    private func breakFirstName(_ url: URL, _ byte: UInt8) throws {
        var bytes = [UInt8](try Data(contentsOf: url))
        let quote = try XCTUnwrap(bytes.firstIndex(of: 0x22))
        bytes[quote + 1] = byte
        try Data(bytes).write(to: url)
    }

    private func folder(_ name: String, _ byte: UInt8) -> URL {
        root.appendingPathComponent("\(name)-\(String(byte, radix: 16))", isDirectory: true)
    }

    // MARK: (1) 見張り

    /// UTF-8 として正しくない並びを全部断り、正しい並びは断らない。答え合わせは、Swift の標準の読み方で行う
    /// (正しくない所を U+FFFD に替えるので、替わった並びは、正しくない)
    func testGuardFollowsUTF8() {
        var wrong: [String] = []
        func check(_ bytes: [UInt8]) {
            let isValid = Array(String(decoding: bytes, as: UTF8.self).utf8) == bytes
            let refused = JSONInput.problemOffset(in: Data([0x22] + bytes + [0x22])) != nil
            if refused == isValid { wrong.append(bytes.map { String($0, radix: 16) }.joined(separator: " ")) }
        }
        // 0x5D から: 文字列の区切り (`"` と `\`) と制御文字は、ほかの決まりで断る物なので、ここでは使わない
        let others = UInt8(0x5D)...UInt8(0xFF)
        for a in UInt8(0x80)...UInt8(0xFF) {
            check([a])
            for b in others {
                check([a, b])
                check([b, a])
            }
        }
        // 長さと範囲の境目の字を、1 バイトずつ全部の値に替える・途中で切る
        for value: UInt32 in [0x7F, 0x80, 0x7FF, 0x800, 0xFFF, 0x1000, 0xCFFF, 0xD000, 0xD7FF, 0xE000, 0xFFFD, 0xFFFF,
                              0x10000, 0x3FFFF, 0x40000, 0xFFFFF, 0x100000, 0x10FFFF] {
            guard let scalar = UnicodeScalar(value) else { continue }
            let bytes = Array(String(scalar).utf8)
            check(bytes)
            for cut in bytes.indices.dropFirst() { check(Array(bytes.prefix(cut))) }
            for i in bytes.indices {
                for byte in others {
                    var changed = bytes
                    changed[i] = byte
                    check(changed)
                }
            }
        }
        XCTAssertEqual(wrong, [])
    }

    /// 名前の 1 字を、256 通りのどのバイトに替えても、落ちずに、読めるか投げるか
    func testAnyByteInANameDoesNotCrash() {
        struct Saved: Decodable { var title: String? }
        var read: [UInt8] = []
        for byte in UInt8.min...UInt8.max {
            var bytes = Array(#"{"title":"meeting"}"#.utf8)
            bytes[2] = byte
            if (try? JSONInput.decode(Saved.self, from: Data(bytes), with: JSONDecoder())) != nil { read.append(byte) }
        }
        // 読めるのは、ふつうの字 (0x20〜0x7F。名前を閉じる `"` と、知らない逃がしになる `\` を除く) だけ
        XCTAssertEqual(read, (UInt8(0x20)...UInt8(0x7F)).filter { $0 != 0x22 && $0 != 0x5C })
    }

    // MARK: (2) 置き場

    /// 版の置き場 (起動のたびに一覧を読む): 一覧・見出し・状態・差分の掃除
    func testModelVersions() throws {
        for byte in Self.badBytes {
            let store = ModelVersionStore(directory: folder("versions", byte))
            var state = ModelStateTests.state()
            state.adapters = []
            let saved = try store.save(state, label: "kept", origin: .manual, date: ModelStateTests.date).info
            // 一覧が壊れている: よけて、版のフォルダーの見出しから作り直す
            try breakFirstName(store.indexURL, byte)
            let listing = store.list()
            XCTAssertEqual(listing.versions, [saved])
            XCTAssertNotNil(listing.setAside)
            // 見出しも壊れている: 状態から作り直す (札は空)
            try breakFirstName(store.infoURL(saved.id), byte)
            XCTAssertEqual(store.list().versions.map(\.id), [saved.id])
            XCTAssertEqual(store.list().versions.map(\.label), [""])
            // 状態も壊れている: 読めないの印
            try breakFirstName(store.stateURL(saved.id), byte)
            XCTAssertThrowsError(try store.load(saved.id))
            XCTAssertEqual(store.list().versions.map(\.isUnreadable), [true])
            // 別の版を消す時の、差分の掃除 (残っている状態を全部読む)
            state.settings[SettingKey.useVAD.rawValue] = .bool(false)
            let other = try store.save(state, origin: .manual).info
            try store.delete(other.id)
            XCTAssertEqual(store.list().versions.map(\.id), [saved.id])
        }
    }

    /// テストの結果の置き場 (起動のたびに一覧を読む): 一覧・結果・前の結果を探す所
    func testExamResults() throws {
        let exam = BuiltInExams.standardShort
        let audit = try ExamRunner.runAudit(ExamSet(id: exam.id, audit: Array(exam.audit.prefix(1))), conditions: .evalDefaults,
                                            generator: nil, modelName: nil)
        for byte in Self.badBytes {
            let store = ExamResultStore(directory: folder("results", byte))
            let good = ExamResult(date: ModelStateTests.date, exam: exam, conditions: .evalDefaults, model: "good", audit: audit,
                                  translation: nil)
            let bad = ExamResult(date: ModelStateTests.date.addingTimeInterval(1), exam: exam, conditions: .evalDefaults,
                                 model: "bad", audit: audit, translation: nil)
            try store.save(good)
            try store.save(bad)
            // 一覧が壊れている: よけて、結果のファイルから作り直す
            try breakFirstName(store.indexURL, byte)
            let listing = store.list()
            XCTAssertEqual(listing.results.map(\.id), [bad.id, good.id])
            XCTAssertNotNil(listing.setAside)
            // 結果が壊れている: 一覧に入れず、ファイルは残す
            try breakFirstName(store.resultURL(bad.id), byte)
            XCTAssertThrowsError(try store.load(bad.id))
            XCTAssertEqual(store.list().results.map(\.id), [good.id])
            XCTAssertTrue(FileManager.default.fileExists(atPath: store.resultURL(bad.id).path))
            // 自己改善が、前の結果を探す所 (置き場の .json を全部読む。よけた一覧も、壊れた結果も在る)
            XCTAssertNil(ImprovementRunner.findBaseline(exam: exam, role: .audit, state: ModelStateTests.state(), model: "bad",
                                                        stores: [store]))
        }
    }

    /// 自己改善の案の置き場: 案・見送りの控え
    func testProposals() throws {
        for byte in Self.badBytes {
            let store = ImprovementProposalStore(directory: folder("proposals", byte))
            let good = ImprovementProposalTests.sample("Rule good.")
            let bad = ImprovementProposalTests.sample("Rule bad.")
            try store.save(good)
            try store.save(bad)
            try breakFirstName(store.proposalURL(bad.id), byte)
            XCTAssertThrowsError(try store.load(bad.id))
            let listing = store.list()
            XCTAssertEqual(listing.proposals.map(\.id), [good.id])
            XCTAssertEqual(listing.setAside, 1)
            try store.recordDismissed("abc")
            try breakFirstName(store.dismissedURL, byte)
            XCTAssertEqual(store.dismissedHashes(), [])
        }
    }

    /// 結果のライブラリ・学習した直し・覚えた訳 (どれも起動の時に読む)
    func testLibraryAndLearnedFiles() throws {
        for byte in Self.badBytes {
            let library = LibraryStore(root: folder("library", byte))
            let good = SavedDocument(title: "good", createdAt: ModelStateTests.date,
                                     transcript: Transcript(sourceName: "a.wav", segments: [TranscriptSegment(start: 0, end: 1, text: "a")],
                                                            duration: 1, elapsed: 1))
            var bad = good
            bad.id = UUID()
            bad.title = "bad"
            try library.save(good)
            try library.save(bad)
            try breakFirstName(library.documentURL(for: bad.id), byte)
            XCTAssertNil(library.load(id: bad.id))
            let loaded = library.loadAll()
            XCTAssertEqual(loaded.documents.map(\.title), ["good"])
            XCTAssertEqual(loaded.setAside.count, 1)

            let files = folder("learned", byte)
            try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
            let ledger = files.appendingPathComponent("ledger.json")
            try Data(#"{"corrections":[]}"#.utf8).write(to: ledger)
            try breakFirstName(ledger, byte)
            XCTAssertNotNil(CorrectionLedger.loadKeepingUnreadable(from: ledger).setAside)
            let memory = files.appendingPathComponent("memory.json")
            try Data(#"{"sentences":[]}"#.utf8).write(to: memory)
            try breakFirstName(memory, byte)
            XCTAssertNotNil(TranslationMemory.loadKeepingUnreadable(from: memory).setAside)
        }
    }

    // MARK: (3) 読む所

    /// 保存した物・外から来た物を JSON として読む所は、見張り (`JSONInput.decode`) を通す。
    /// 直に JSONDecoder で読んでよいのは、下の所だけ (数も見る)。新しく読む所を足す時は、`JSONInput.decode` を使う
    func testJSONIsReadThroughTheGuard() throws {
        let allowed: [String: Int] = [
            // アプリに入っている物
            "KikimimiCore/Catalog/ModelCatalogData.swift": 1,
            "KikimimiCore/Growth/ExamSet.swift": 1,
            // 話者を分ける別のプロセスが、その場で書いて渡す物 (保存しない)
            "KikimimiCore/Speakers/DiarizationOutput.swift": 1,
            // 命令の道具と確認用の起動に、人が渡すファイル
            "KikimimiCore/Growth/ImprovementSamples.swift": 1,
            "Kikimimi/AskTool.swift": 1,
            "Kikimimi/ExamTool.swift": 1,
            "Kikimimi/LLMEvalRunner.swift": 6,
            "Kikimimi/LanguageSelfTest.swift": 1,
            "Kikimimi/MinutesTool.swift": 1,
            "Kikimimi/OutlineTool.swift": 1,
            "Kikimimi/TrainingExport.swift": 1,
            "Kikimimi/WhisperSelfTest.swift": 1
        ]
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)
        let walker = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        // `<受け手>.decode(<型>.self, from:` (行をまたぐ形も)。受け手が JSONInput の物は数えない
        let call = try NSRegularExpression(pattern: #"([A-Za-z_]+|\))\s*\.decode\(\s*[^()]*?\.self\s*,\s*from:"#)
        var found: [String: Int] = [:]
        var guarded = 0
        for case let url as URL in walker where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8) as NSString
            for match in call.matches(in: text as String, range: NSRange(location: 0, length: text.length)) {
                if text.substring(with: match.range(at: 1)) == "JSONInput" {
                    guarded += 1
                } else {
                    found[String(url.path.dropFirst(sources.path.count + 1)), default: 0] += 1
                }
            }
        }
        XCTAssertEqual(found, allowed)
        // 探す形が古くなって、何も見ていない事が無いように
        XCTAssertGreaterThan(guarded, 10)
    }
}
