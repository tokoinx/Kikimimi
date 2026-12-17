import Foundation
import XCTest
@testable import KikimimiCore

/// 保存したファイルの 1 バイトが壊れていても、アプリが落ちない事。
/// macOS 14 の JSONDecoder は、名前 (鍵) の文字列が JSON として正しくないと、投げずに落ちる (`JSONInput` の説明)。
/// 見る事: (1) 見張りが、UTF-8 として正しくない並びを、漏れなく断る。(2) 見張りを通して読む置き場が、名前の壊れたファイルを
/// 「読めない」として扱う。
/// (2026-12-17 より前は、0xA9 だけが見張りを抜けていた。見張りを通さずに読む「育成」の置き場は、ここでは見ていない)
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
}
