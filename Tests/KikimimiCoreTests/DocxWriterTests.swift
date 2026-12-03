import Foundation
import XCTest
@testable import KikimimiCore

/// Word (.docx) の書き出し (`DocxWriter`・`ZipWriter`・`CRC32`・`Exporter.docx`)
final class DocxWriterTests: XCTestCase {
    override func setUp() {
        super.setUp()
        L10n.language = .ja
    }

    override func tearDown() {
        L10n.language = .en
        super.tearDown()
    }

    func testCRC32() {
        XCTAssertEqual(CRC32.checksum(Data("hello".utf8)), 0x3610_A686)
        XCTAssertEqual(CRC32.checksum(Data()), 0)
    }

    /// zip の中の項目 (名前・中身・CRC32) を、中央ディレクトリから読む (試験のための小さい読み手)
    static func readZip(_ data: Data) -> [(name: String, data: Data, crc: UInt32)]? {
        let bytes = [UInt8](data)
        func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
        func u32(_ i: Int) -> UInt32 {
            UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16 | UInt32(bytes[i + 3]) << 24
        }
        guard bytes.count >= 22 else { return nil }
        let end = bytes.count - 22
        guard u32(end) == 0x0605_4B50 else { return nil }
        let count = u16(end + 10)
        var at = Int(u32(end + 16))
        var entries: [(String, Data, UInt32)] = []
        for _ in 0..<count {
            guard at + 46 <= bytes.count, u32(at) == 0x0201_4B50 else { return nil }
            let crc = u32(at + 16)
            let size = Int(u32(at + 20))
            let nameLength = u16(at + 28)
            let local = Int(u32(at + 42))
            let name = String(decoding: bytes[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            guard u32(local) == 0x0403_4B50, u16(local + 8) == 0 else { return nil }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + size <= bytes.count else { return nil }
            entries.append((name, Data(bytes[start..<(start + size)]), crc))
            at += 46 + nameLength
        }
        return entries.map { (name: $0.0, data: $0.1, crc: $0.2) }
    }

    func testZipShape() throws {
        let data = DocxWriter.document([.paragraph("Title", bold: true), .paragraph("hello", bold: false)])
        XCTAssertEqual(Array(data.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
        let entries = try XCTUnwrap(Self.readZip(data))
        XCTAssertEqual(entries.map(\.name), ["[Content_Types].xml", "_rels/.rels", "word/document.xml"])
        for entry in entries {
            XCTAssertEqual(CRC32.checksum(entry.data), entry.crc, entry.name)
        }
    }

    func testDocumentXMLParses() throws {
        let data = DocxWriter.document([.paragraph("A & B < C > \"D\"\nnext line\ttab", bold: false),
                                        .table(header: ["時刻", "原文", "訳"], rows: [["00:01", "x\u{1}y", "😀"]])])
        let entries = try XCTUnwrap(Self.readZip(data))
        for entry in entries {
            XCTAssertTrue(XMLParser(data: entry.data).parse(), entry.name)
        }
        let xml = String(decoding: entries[2].data, as: UTF8.self)
        XCTAssertTrue(xml.contains("A &amp; B &lt; C &gt; &quot;D&quot;"))
        XCTAssertTrue(xml.contains("<w:br/>"))
        XCTAssertFalse(xml.contains("\u{1}"))
    }

    private func sample() -> Transcript {
        let segments = [
            TranscriptSegment(start: 0, end: 2, text: "Tom & Jerry <live> \"quoted\"", translation: "トムとジェリー (生) 「引用」"),
            TranscriptSegment(start: 65, end: 67, text: "絵文字も 😀👍🏽 入る", translation: nil),
            TranscriptSegment(start: 3700, end: 3702, text: "Last line.\nSecond part.", translation: "最後の行。")
        ]
        return Transcript(sourceName: "会議 & memo.wav", segments: segments, language: "en", translationLanguage: "ja")
    }

    func testOriginalParagraphs() throws {
        let entries = try XCTUnwrap(Self.readZip(Exporter.docx(sample())))
        let xml = String(decoding: entries[2].data, as: UTF8.self)
        XCTAssertTrue(xml.contains("<w:b/></w:rPr><w:t xml:space=\"preserve\">会議 &amp; memo.wav</w:t>"))
        XCTAssertTrue(xml.contains("[00:00] Tom &amp; Jerry &lt;live&gt;"))
        XCTAssertTrue(xml.contains("[01:05] 絵文字も 😀👍🏽 入る"))
        XCTAssertTrue(xml.contains("[1:01:40] Last line.</w:t><w:br/><w:t xml:space=\"preserve\">Second part."))
    }

    func testBilingualTable() throws {
        let entries = try XCTUnwrap(Self.readZip(Exporter.docx(sample(), content: .bilingual)))
        let xml = String(decoding: entries[2].data, as: UTF8.self)
        XCTAssertTrue(xml.contains("<w:tbl>"))
        // 見出しは、Markdown の書き出しの見出しの鍵と同じ訳
        for heading in ["時刻", "原文", "日本語訳"] {
            XCTAssertTrue(xml.contains(">\(heading)</w:t>"), heading)
        }
        XCTAssertTrue(xml.contains("トムとジェリー (生) 「引用」"))
        XCTAssertTrue(XMLParser(data: entries[2].data).parse())
    }

    /// macOS が本当に読めるか: textutil で文に戻し、全部の行の文が入っているかを見る (textutil が無い所では飛ばす)
    func testTextutilReadsTheDocument() throws {
        let textutil = URL(fileURLWithPath: "/usr/bin/textutil")
        guard FileManager.default.isExecutableFile(atPath: textutil.path) else {
            throw XCTSkip("textutil is not here")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("kikimimi-docx-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for content in [ExportContent.original, .bilingual] {
            let file = folder.appendingPathComponent("sample-\(content.rawValue).docx")
            try Exporter.renderData(sample(), as: .docx, content: content).write(to: file)
            let process = Process()
            process.executableURL = textutil
            process.arguments = ["-convert", "txt", "-stdout", file.path]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            try process.run()
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0, content.rawValue)
            let text = String(decoding: output, as: UTF8.self)
            var expected = ["会議 & memo.wav", "Tom & Jerry <live> \"quoted\"", "絵文字も 😀👍🏽 入る", "Last line.", "Second part."]
            if content == .bilingual { expected += ["トムとジェリー (生) 「引用」", "最後の行。", "日本語訳"] }
            for line in expected {
                XCTAssertTrue(text.contains(line), "\(content.rawValue): \(line) is missing in:\n\(text)")
            }
        }
    }
}
