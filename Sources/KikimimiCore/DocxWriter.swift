import Foundation

/// Word (.docx) の書き手。純粋な関数で、外の道具に頼らない。
/// docx は zip の入れ物なので、無圧縮 (stored) の zip を自分で書く (ローカルヘッダ・中央ディレクトリ・終わりの記録。CRC32 の表も自分で持つ)。
/// 入れる物は `[Content_Types].xml`・`_rels/.rels`・`word/document.xml` の 3 つだけ (Word・Pages・macOS の textutil が読める最小の形)
public enum DocxWriter {
    /// 文書の 1 つの塊
    public enum Block: Equatable, Sendable {
        /// 段落 (bold なら太字)。文の中の改行は、Word の改行にする
        case paragraph(String, bold: Bool)
        /// 表。header は見出しの行 (太字)、rows は中身の行。列の数は header に合わせる
        case table(header: [String], rows: [[String]])
    }

    /// 塊の並びから、docx のバイト列を作る
    public static func document(_ blocks: [Block]) -> Data {
        ZipWriter.stored([
            ("[Content_Types].xml", Data(contentTypes.utf8)),
            ("_rels/.rels", Data(relationships.utf8)),
            ("word/document.xml", Data(documentXML(blocks).utf8))
        ])
    }

    // MARK: 中身の XML

    static let contentTypes = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
    <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
    <Default Extension="xml" ContentType="application/xml"/>\
    <Override PartName="/word/document.xml" \
    ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>\
    </Types>
    """

    static let relationships = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
    <Relationship Id="rId1" \
    Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" \
    Target="word/document.xml"/>\
    </Relationships>
    """

    /// `word/document.xml` の文
    static func documentXML(_ blocks: [Block]) -> String {
        var body = ""
        for block in blocks {
            switch block {
            case .paragraph(let text, let bold):
                body += paragraph(text, bold: bold)
            case .table(let header, let rows):
                body += table(header: header, rows: rows)
                // 表の直後に空の段落を置く (表で終わる文書を、読めない道具が在るため)
                body += "<w:p/>"
            }
        }
        return "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
            + "<w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body>"
            + body
            + "<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/>"
            + "<w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\" w:header=\"720\" w:footer=\"720\" w:gutter=\"0\"/>"
            + "</w:sectPr></w:body></w:document>"
    }

    /// 段落 1 つ。文の中の改行は `<w:br/>` にする
    static func paragraph(_ text: String, bold: Bool) -> String {
        "<w:p>" + run(text, bold: bold) + "</w:p>"
    }

    /// 文の塊 (run)。改行ごとに `<w:t>` を分け、間に `<w:br/>` を置く
    static func run(_ text: String, bold: Bool) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var out = "<w:r>"
        if bold { out += "<w:rPr><w:b/></w:rPr>" }
        for (i, line) in lines.enumerated() {
            if i > 0 { out += "<w:br/>" }
            out += "<w:t xml:space=\"preserve\">" + escape(String(line)) + "</w:t>"
        }
        return out + "</w:r>"
    }

    /// 表。列の幅は、1 列目 (時刻) を狭く、残りを等しく分ける (A4 の本文の幅 9026 dxa)
    static func table(header: [String], rows: [[String]]) -> String {
        let columns = max(1, header.count)
        let first = columns > 1 ? 1300 : 9026
        let rest = columns > 1 ? (9026 - first) / (columns - 1) : 0
        let widths = (0..<columns).map { $0 == 0 ? first : rest }
        var out = "<w:tbl><w:tblPr><w:tblW w:w=\"0\" w:type=\"auto\"/><w:tblBorders>"
        for side in ["top", "left", "bottom", "right", "insideH", "insideV"] {
            out += "<w:\(side) w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"auto\"/>"
        }
        out += "</w:tblBorders><w:tblLayout w:type=\"fixed\"/></w:tblPr><w:tblGrid>"
        for width in widths { out += "<w:gridCol w:w=\"\(width)\"/>" }
        out += "</w:tblGrid>"
        func row(_ cells: [String], bold: Bool) -> String {
            var r = "<w:tr>"
            for i in 0..<columns {
                let text = i < cells.count ? cells[i] : ""
                r += "<w:tc><w:tcPr><w:tcW w:w=\"\(widths[i])\" w:type=\"dxa\"/></w:tcPr>"
                r += paragraph(text, bold: bold) + "</w:tc>"
            }
            return r + "</w:tr>"
        }
        out += row(header, bold: true)
        for cells in rows { out += row(cells, bold: false) }
        return out + "</w:tbl>"
    }

    /// XML に入れる文: `&`・`<`・`>`・`"` を逃がし、XML 1.0 で使えない字 (タブ・改行・復帰のほかの制御文字、
    /// 対になっていないサロゲート、U+FFFE・U+FFFF) を除く。タブは空白にする
    static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x26: out += "&amp;"
            case 0x3C: out += "&lt;"
            case 0x3E: out += "&gt;"
            case 0x22: out += "&quot;"
            case 0x09: out += " "
            case 0x0A, 0x0D: out += " "
            case 0x00...0x1F, 0xFFFE, 0xFFFF: continue
            // 0x7F〜0x9F は XML 1.0 で書けるが、文書の中で意味を持たないので除く
            case 0x7F...0x9F: continue
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

/// 無圧縮 (stored) の zip を書く。名前は ASCII だけを使う前提 (docx の部品の名前)
public enum ZipWriter {
    /// 項目 (名前・中身) の並びから、zip のバイト列を作る
    public static func stored(_ entries: [(name: String, data: Data)]) -> Data {
        var out = Data()
        var central = Data()
        // 日付は 1980-01-01 00:00 に決める (同じ中身なら、いつ作っても同じバイト列になる)
        let dosTime: UInt16 = 0
        let dosDate: UInt16 = (1 << 5) | 1
        for entry in entries {
            let name = Data(entry.name.utf8)
            let crc = CRC32.checksum(entry.data)
            let size = UInt32(clamping: entry.data.count)
            let offset = UInt32(clamping: out.count)
            // ローカルヘッダ
            out.appendLE(UInt32(0x0403_4B50))
            out.appendLE(UInt16(20))      // 読むのに要る版 (2.0)
            out.appendLE(UInt16(0))       // 印
            out.appendLE(UInt16(0))       // 無圧縮
            out.appendLE(dosTime)
            out.appendLE(dosDate)
            out.appendLE(crc)
            out.appendLE(size)            // 縮めた大きさ
            out.appendLE(size)            // 元の大きさ
            out.appendLE(UInt16(clamping: name.count))
            out.appendLE(UInt16(0))       // 足しの欄の長さ
            out.append(name)
            out.append(entry.data)
            // 中央ディレクトリの 1 項目
            central.appendLE(UInt32(0x0201_4B50))
            central.appendLE(UInt16(20))  // 作った版
            central.appendLE(UInt16(20))  // 読むのに要る版
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(dosTime)
            central.appendLE(dosDate)
            central.appendLE(crc)
            central.appendLE(size)
            central.appendLE(size)
            central.appendLE(UInt16(clamping: name.count))
            central.appendLE(UInt16(0))   // 足しの欄
            central.appendLE(UInt16(0))   // 注釈
            central.appendLE(UInt16(0))   // ディスクの番号
            central.appendLE(UInt16(0))   // 中の属性
            central.appendLE(UInt32(0))   // 外の属性
            central.appendLE(offset)
            central.append(name)
        }
        let centralOffset = UInt32(clamping: out.count)
        out.append(central)
        // 終わりの記録
        out.appendLE(UInt32(0x0605_4B50))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(clamping: entries.count))
        out.appendLE(UInt16(clamping: entries.count))
        out.appendLE(UInt32(clamping: central.count))
        out.appendLE(centralOffset)
        out.appendLE(UInt16(0))
        return out
    }
}

/// CRC32 (zip が使う、多項式 0xEDB88320 の物)。表は初めて使う時に 1 度だけ作る
public enum CRC32 {
    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1
        }
        return c
    }

    public static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for byte in bytes {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

extension Data {
    /// 小さい方の桁から先に (little endian) 足す
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }
}
