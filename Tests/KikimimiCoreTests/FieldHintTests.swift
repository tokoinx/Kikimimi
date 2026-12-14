import Foundation
import XCTest
@testable import KikimimiCore

/// 欄の薄い字 (欄が空の時に出る案内。placeholder) の鍵と、その訳を見る試験。
///
/// なぜ在るか:
/// 2026-12-14 に、結果の画面の検索の欄の薄い字 "Search results" が、8 つの言語
/// (es・fr・id・ko・pt・ru・vi・zh) で、名詞の「検索の結果」に訳されているのが見つかった。
/// 正しい意味は、日本語の訳「結果を検索」(動作)。英語の鍵が名詞にも動詞にも読めたので、取り違えた。
///
/// この試験がする事:
/// - コードから、薄い字として出る鍵を全部読み取り、下の一覧 `hints` と同じかを見る。
///   欄を足した人は、ここで落ちるので、「何をする欄か」を 1 行書く事になる。その意味で訳す。
/// - 一度見つかった取り違えの訳 (`wrongValues`) が、表に戻っていない事を見る。
///
/// 足し方:
/// - 欄を足して `testEveryFieldHintIsListed` が落ちたら、`hints` に「鍵: 何をする欄か」を 1 行足す。
///   訳は、英語の鍵だけで決めず、その意味で書く (名詞と動詞を取り違えない。docs/L10N.md の「欄の薄い字」)。
/// - 取り違えの訳を直したら、直す前の訳を `wrongValues` に足す (同じ取り違えが戻らないように)。
///
/// 読み取らない物: `TextEditor` に重ねた自作の薄い字 (`NotesPane.swift` のメモが空の時の文)。
/// 部品の形から薄い字と分からないので、ここでは見ない。
final class FieldHintTests: XCTestCase {

    /// 薄い字の鍵 → 何をする欄か (訳す時の意味)
    static let hints: [String: String] = [
        "Search results": "開いている結果の行を検索する欄 (「結果を検索」という動作。名詞の「検索の結果」ではない)",
        "Search all results": "すべての結果をまとめて検索する欄 (「すべての結果を検索」という動作。名詞の「すべての検索結果」ではない)",
        "Type what you hear": "聞き取り (書き取り) の練習で、聞こえたとおりに文を打つ欄 (打つように促す命令の形)",
        "Ask about the transcript": "文字起こしについて、AI に質問を打つ欄 (「質問する」という動作)",
        "Message": "チャットで、送る文を打つ欄 (名詞の「メッセージ」。動詞の「メッセージを送る」ではない)",
        "Name (optional)":"履歴に残す版に付ける名前を入れる欄。空でもよい (名詞の「名前」)",
        "Name": "話し手・フォルダ・タグなどの名前を入れる欄 (名詞。動詞の「名付ける」ではない)",
        "Find": "置き換えで、探す語を入れる欄 (日本語は「探す語」。行の見出しにも使う)",
        "Replace with": "置き換えで、新しく入れる語を入れる欄 (「置き換える語」)",
        "Misheard term": "聞き間違えた語を入れる欄 (名詞の「語」。「聞き間違い」そのものではない)",
        "Right term": "聞き間違いの正しい語を入れる欄 (名詞の「正しい語」)",
        "Misheard term (e.g. Roblocks)": "設定で、聞き間違えた語を入れる欄。例つき (名詞の「語」)",
        "Right term (e.g. Roblox)": "設定で、正しい語を入れる欄。例つき (名詞の「正しい語」)",
        "Word in the original": "訳語の決まりで、原文の語を入れる欄 (名詞の「原文の語」)",
        "Translation to use": "訳語の決まりで、使う訳語を入れる欄 (名詞の「使う訳語」)",
        "Example: %@": "設定の「語彙のヒント」の欄の薄い字。入れる語の例を見せる (「例: …」)"
    ]

    /// 鍵 → 言語 → 入れてはいけない訳 (一度入って、直した取り違え)
    static let wrongValues: [String: [UILanguage: [String]]] = [
        // 2026-12-14: 名詞の「検索の結果」に訳されていた (正しくは「結果を検索」という動作)
        "Search results": [
            .es: ["Resultados de la búsqueda"],
            .fr: ["Résultats de la recherche"],
            .id: ["Hasil pencarian"],
            .ko: ["검색 결과"],
            .pt: ["Resultados da busca"],
            .ru: ["Результаты поиска"],
            .vi: ["Kết quả tìm kiếm"],
            .zh: ["搜索结果"]
        ]
    ]

    // MARK: 試験

    /// コードの薄い字の鍵が、一覧と過不足なく同じ
    func testEveryFieldHintIsListed() throws {
        let scan = try FieldHintScan.run()
        XCTAssertEqual(scan.unreadable, [],
                       "欄の薄い字が読み取れない呼び出しが在る。欄の薄い字は、`L(\"…\")` を直に書く")
        let listed = Set(Self.hints.keys)
        for key in scan.keys.subtracting(listed).sorted() {
            XCTFail("欄の薄い字の鍵 \"\(key)\" が、一覧 (`FieldHintTests.hints`) に無い。何をする欄かを 1 行で書いて足す。訳は、英語の鍵だけで決めず、その意味で書く (名詞と動詞を取り違えない。docs/L10N.md の「欄の薄い字」)。")
        }
        for key in listed.subtracting(scan.keys).sorted() {
            XCTFail("一覧の鍵 \"\(key)\" は、もう欄の薄い字として使われていない。一覧から消す。")
        }
    }

    /// 一度直した取り違えの訳が、表に戻っていない
    func testWrongHintsDoNotComeBack() {
        for (key, byLanguage) in Self.wrongValues.sorted(by: { $0.key < $1.key }) {
            XCTAssertNotNil(Self.hints[key], "`wrongValues` の鍵 \"\(key)\" が、一覧 (`hints`) に無い")
            for (language, values) in byLanguage.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                let now = L10nTables.tables[language]?[key]
                for value in values where now == value {
                    XCTFail("鍵 \"\(key)\" の \(language.rawValue) の訳が「\(value)」。名詞の『検索の結果』の意味の訳。欄の案内 (何をする欄か) の意味で訳す")
                }
            }
        }
    }

    /// 読み取りそのもの (文字列の見本で)
    func testScannerItself() {
        func scan(_ text: String) -> FieldHintScan {
            var s = FieldHintScan()
            s.collect("Sample.swift", text)
            return s
        }
        // 形 A: 1 つ目の引数が薄い字
        XCTAssertEqual(scan(#"TextField(L("a"), text: $x)"#).keys, ["a"])
        // 形 B: prompt: が在れば、薄い字はそちらだけ
        XCTAssertEqual(scan(#"TextField(L("label"), text: $x, prompt: Text(L("hint")))"#).keys, ["hint"])
        // 空の見出し: 薄い字なし
        let empty = scan(#"TextField("", text: $x, axis: .vertical)"#)
        XCTAssertEqual(empty.keys, [])
        XCTAssertEqual(empty.unreadable, [])
        // 何行にも分かれた呼び出し (かっこの中にかっこ・閉じかっこが在る)
        let multi = """
        TextField(L("Wrong"), text: Binding(
            get: { a.b },
            set: { value in f(value) }
        ), prompt: Text(L("Hint")))
        .labelsHidden()
        """
        XCTAssertEqual(scan(multi).keys, ["Hint"])
        // 置き換えの引数が続く鍵
        XCTAssertEqual(scan(#"TextField(L("Label"), text: $x, prompt: Text(L("Example: %@", y)))"#).keys, ["Example: %@"])
        XCTAssertEqual(scan(#"TextField(L("Example: %@", y), text: $x)"#).keys, ["Example: %@"])
        // 鍵の中の \" とかっこ (数えない)
        XCTAssertEqual(scan(#"TextField(L("Say \"hi\" (now)"), text: $x)"#).keys, [#"Say "hi" (now)"#])
        XCTAssertEqual(scan(#"TextField(L("a)b"), text: $x, prompt: Text(L("c(d")))"#).keys, ["c(d"])
        // 1 つ目の引数が変数: 読めない呼び出し
        let variable = scan(#"TextField(title, text: $x)"#)
        XCTAssertEqual(variable.keys, [])
        XCTAssertEqual(variable.unreadable.count, 1)
        // 似た名前の部品・別の物の .TextField( は拾わない
        XCTAssertEqual(scan(#"MyTextField(L("m"), text: $x)"#).keys, [])
        XCTAssertEqual(scan(#"Foo.TextField(L("m"), text: $x)"#).keys, [])
        // 注釈の行は拾わない
        XCTAssertEqual(scan(#"    // TextField(L("c"), text: $x)"#).keys, [])
        // SecureField と .searchable の prompt:
        XCTAssertEqual(scan(#"SecureField(L("s"), text: $x)"#).keys, ["s"])
        XCTAssertEqual(scan(#"List {}.searchable(text: $q, prompt: Text(L("q")))"#).keys, ["q"])
        XCTAssertEqual(scan(#"List {}.searchable(text: $q)"#).keys, [])
        // 行の終わりの注釈の中のかっこは数えない
        XCTAssertEqual(scan("TextField(L(\"e\"), text: $x // a (b\n)").keys, ["e"])
    }
}

/// `Sources` の Swift から、欄の薄い字の鍵を読み取る。
/// 読むファイルと注釈の行の除き方は、`L10nTests.swift` の `SourceScan` と同じ。
struct FieldHintScan {
    /// 薄い字の鍵
    var keys: Set<String> = []
    /// 読めなかった呼び出し (ファイル:行 と形)
    var unreadable: [String] = []

    static func run() throws -> FieldHintScan {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sources = root.appendingPathComponent("Sources")
        guard let walker = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        var scan = FieldHintScan()
        var count = 0
        for case let url as URL in walker where url.pathExtension == "swift" {
            let path = String(url.path.dropFirst(sources.path.count + 1))
            guard !SourceScan.skipsEntirely(path) else { continue }
            scan.collect(path, try String(contentsOf: url, encoding: .utf8))
            count += 1
        }
        guard count > 0 else { throw CocoaError(.fileReadNoSuchFile) }
        return scan
    }

    // TextField( / SecureField( (前が識別子の字や . でない物) と、.searchable(
    private static let field = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_.])(TextField|SecureField)\(|\.(searchable)\("#)
    private static let literal = #""((?:[^"\\\n]|\\.)*)""#
    // 引数の頭の L("…") / LKey("…")
    private static let leadingKey = try! NSRegularExpression(pattern: #"^(?:L|LKey)\(\s*"# + literal)
    // 引数の中のどこかの L("…") / LKey("…")
    private static let anyKey = try! NSRegularExpression(pattern: #"(?<![A-Za-z0-9_.])(?:L|LKey)\(\s*"# + literal)
    private static let anyLiteral = try! NSRegularExpression(pattern: "^" + literal)

    /// 注釈だけの行を消す (`SourceScan` と同じ)
    private static func withoutCommentLines(_ text: String) -> String {
        text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("//") ? "" : $0
        }.joined(separator: "\n")
    }

    mutating func collect(_ path: String, _ text: String) {
        let code = Self.withoutCommentLines(text)
        let ns = code as NSString
        for match in Self.field.matches(in: code, range: NSRange(location: 0, length: ns.length)) {
            let isSearchable = match.range(at: 2).location != NSNotFound
            let name = isSearchable ? "searchable" : ns.substring(with: match.range(at: 1))
            let start = match.range.location + match.range.length
            let line = ns.substring(to: match.range.location).components(separatedBy: "\n").count
            let place = "\(path):\(line) \(name)("
            guard let args = Self.arguments(Array(ns.substring(from: start))) else {
                unreadable.append(place + " (閉じかっこが見つからない)")
                continue
            }
            // いちばん外の深さの prompt: が在れば、薄い字はそこ
            if let prompt = args.first(where: { $0.hasPrefix("prompt:") }) {
                let value = String(prompt.dropFirst("prompt:".count))
                if let key = Self.firstKey(value, regex: Self.anyKey) {
                    keys.insert(key)
                } else {
                    unreadable.append(place + " prompt: に L(\"…\") が無い")
                }
                continue
            }
            // .searchable の prompt: なし: 薄い字は、決まりの文 (ここでは見ない)
            if isSearchable { continue }
            // prompt: なし: 1 つ目の引数が薄い字
            guard let first = args.first else {
                unreadable.append(place + " 引数が無い")
                continue
            }
            if let key = Self.firstKey(first, regex: Self.leadingKey) {
                keys.insert(key)
            } else if Self.has(first, Self.anyLiteral) {
                // 文字列のリテラル ("" など): L を通らないので、訳す鍵ではない
                continue
            } else {
                unreadable.append(place + " 1 つ目の引数が L(\"…\") でない: \(first)")
            }
        }
    }

    /// 開きかっこの後から、対応する閉じかっこまでを読み、いちばん外の深さの引数に分ける。
    /// 文字列のリテラルの中 (\" も) と、行の終わりの注釈の中のかっこは数えない。
    private static func arguments(_ chars: [Character]) -> [String]? {
        var args: [String] = []
        var current = ""
        var depth = 0
        var inString = false
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inString {
                current.append(c)
                if c == "\\", i + 1 < chars.count {
                    current.append(chars[i + 1])
                    i += 2
                    continue
                }
                if c == "\"" { inString = false }
                i += 1
                continue
            }
            if c == "/", i + 1 < chars.count, chars[i + 1] == "/" {
                while i < chars.count, chars[i] != "\n" { i += 1 }
                continue
            }
            switch c {
            case "\"":
                inString = true
                current.append(c)
            case "(", "[", "{":
                depth += 1
                current.append(c)
            case ")", "]", "}":
                if depth == 0 {
                    if c != ")" { return nil }
                    let last = current.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !last.isEmpty || !args.isEmpty { args.append(last) }
                    return args
                }
                depth -= 1
                current.append(c)
            case "," where depth == 0:
                args.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            default:
                current.append(c)
            }
            i += 1
        }
        return nil
    }

    private static func firstKey(_ text: String, regex: NSRegularExpression) -> String? {
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return SourceScan.unescape(ns.substring(with: m.range(at: 1)))
    }

    private static func has(_ text: String, _ regex: NSRegularExpression) -> Bool {
        regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }
}
