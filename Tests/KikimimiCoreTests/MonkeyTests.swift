import XCTest
@testable import KikimimiCore

// でたらめな入力を、たくさん入れてみる試験 (モンキーテスト) の見本。
//
// ねらい: 人が思いつく例だけでなく、「ふつうは来ない値」(とても大きい数・空・壊れた文・長い文) を
// 機械に作らせて、落ちる所・止まる所・行って戻らない所を見つける。
//
// 新しい試験を足す時は、下の 3 つの形のどれかをまねる (どれも `monkey(…, make:, check:)` を呼ぶだけ):
//   形 1「落ちない」        どんな入力でも、関数が戻ってくる (落ちると、試験の実行ごと止まる)
//   形 2「行って戻る」      書いて読むと、元と同じになる
//   形 3「時間の内に終わる」 入力が長くても、決めた秒数の内に戻ってくる
//
// 失敗の読み方:
//   - 決まりが破れた時: 失敗の文に、試験の名前・種 (seed)・回の番号・入力が出る。
//   - 落ちた時 (実行ごと止まる): 最後に試していた入力が、一時フォルダの `kikimimi-monkey-last.txt` に残る
//     (場所は `MonkeyTrail.url`。`cat "$TMPDIR/kikimimi-monkey-last.txt"`)。
//   - 同じ入力をもう 1 度作る: `KIKIMIMI_MONKEY_SEED=<種> swift test --filter MonkeyTests/<試験の名前>`
//   - 手元で長く回す (ゲリラ的に試す時): `KIKIMIMI_MONKEY_ROUNDS=5000 swift test --filter MonkeyTests`
//
// 決まり: 乱数は、必ず `Monkey` (種を決めた乱数) から取る。`Int.random(in:)` をそのまま使うと、
// 失敗した入力を、もう 1 度作れない。

// MARK: - 道具 (ほかの試験からも使う)

/// 種を決めた乱数 (SplitMix64)。同じ種なら、いつも同じ並びになる。
/// 中身は KikimimiCore の `SeededRandom` (画面を触る確認 `--selftest-monkey` も、同じ物を使う)
typealias Monkey = SeededRandom

/// よく落ちる原因になる値の集まり。試験ごとに、ここから選ぶ (足りない値は、ここへ足す)。
/// 数と文のかけらは、KikimimiCore の `HostileValues` に在る (画面を触る確認も使うので、そちらへ足す)
enum MonkeyPool {
    /// 秒数・長さなどの、端の値
    static var doubles: [Double] { HostileValues.doubles }

    /// JSON に書ける数だけ (無限大と NaN は、JSON に書けない)
    static var finiteDoubles: [Double] { doubles.filter(\.isFinite) }

    /// 文のかけら。空・空白・改行の仲間・区切りの記号・絵文字・向きを変える印・とても長い文
    static var textFragments: [String] { HostileValues.textFragments }

    /// HTML のかけら。閉じないタグ・題名・注釈・script・文字参照・タグの中の `<`
    static let markupFragments: [String] = [
        "<", ">", "</", "<title>", "</title>", "</title >", "<TITLE a=1>", "<titlex>", "<title", "</title",
        "<!--", "-->", "<script>", "</script>", "<script", "<style>", "</style>", "<p>", "</p>", "<br>", "<br/>",
        "<td>", "<a href=\"x\">", "<a b", "&", "&amp;", "&lt;", "&#12354;", "&#x1F600;", "&#0;", "&#xD800;",
        "&unknown;", "\n", " ", "text", "漢字", "😀", "<svg><title>s</title></svg>", "<img src=\"a<b\">"
    ]

    /// URL のかけら。名前・利用者名・ポート・IP の直書き・内の名前・句読点
    static let urlFragments: [String] = [
        "https://", "http://", "HTTPS://", "ftp://", "user:pw@", "@", "example.com", "a.co", "news.example.org",
        ":443", ":8080", ":0", ":", "[::1]", "127.0.0.1", "0x7f.1", "localhost", "a.local", "b.internal", "xn--p1ai",
        "/path", "/", "?q=1", "#frag", "%2e", "%40", ".", "..", ")", "(", "]", "[", ",", "'", " ", "\n",
        "日本.jp", "a_b.com", "-a.com", "a.com.", "😀"
    ]

    /// JSON のかけら。名前 (鍵) と文字列の中の、そのままの制御文字・壊れた逃がし (`\\u` の続き)・とても大きい数・UTF-8 でないバイト
    static let jsonFragments: [[UInt8]] = [
        "{", "}", "[", "]", "\"", "\\", "\\u", "\\u0001", "\\uD800", "\\uDC00", "\\uZZZZ", "\\x", ":", ",", " ",
        "0", "-", "1e999", "-1e-999", "1.5", "true", "null", "a", "id", "duration", "é", "😀",
        "\u{0}", "\u{1}", "\u{1c}", "\u{1f}", "\t", "\n", "\r", "\u{7f}"
    ].map { Array($0.utf8) } + [[0xFF], [0xC0, 0x80], [0xE3, 0x81], [0xED, 0xA0, 0x80]]

    /// チャットの答えに出る動作の印のかけら (閉じない印・入れ子・大文字・空の値)
    static let chatMarkerFragments: [String] = [
        "[[", "]]", "[", "]", "set ", "SET ", "set:", "set\t", "open", "open settings", "=", "==", " ", "\n",
        "on", "off", "true", "no", "ja", "en", "ko", "xx", "1", "-1", "1e300", "useVAD", "showNotes",
        "translationLanguage", "uiLanguage", "modelID", "llmModelID", "unknownKey", "text", "漢字", "😀",
        // 印を取り除くと、前後がつながって新しい印になる形 (`[[se` + `[[set a=b]]` + `t c=d]]`)
        "[[se", "t showNotes=on]]", "[[op", "en]]", "[[set useVAD=off]]"
    ]
}

/// 落ちた時のための足あと。危ない呼び出しの前に、何を試していたかを 1 行だけ書いておく
enum MonkeyTrail {
    static let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("kikimimi-monkey-last.txt")

    static func mark(_ name: String, seed: UInt64, round: Int, input: String) {
        let line = "\(name) seed \(seed) round \(round) input \(input.prefix(400))\n"
        try? Data(line.utf8).write(to: url)
    }
}

/// 裏で走らせた仕事の答えを受け取る入れ物 (`finishes(within:)` の仕事から、答えを持ち帰るため)。
/// 書くのは裏の仕事、読むのは終わるのを待った後だけなので、同時には触らない
final class MonkeyBox<Value>: @unchecked Sendable {
    var value: Value
    init(_ value: Value) { self.value = value }
}

extension XCTestCase {
    /// でたらめな入力を作って (make)、決まりを見る (check)。
    /// check は、決まりが守られていれば nil、破れていれば、その訳の文を返す。
    /// - seeds: 種。環境変数 `KIKIMIMI_MONKEY_SEED` が在れば、その 1 つだけ
    /// - rounds: 種ごとの回の数。環境変数 `KIKIMIMI_MONKEY_ROUNDS` が在れば、その数
    func monkey<Input>(_ name: String, seeds: [UInt64] = [1, 2, 3], rounds: Int = 200,
                       file: StaticString = #filePath, line: UInt = #line,
                       make: (inout Monkey) -> Input,
                       describe: (Input) -> String = { String(describing: $0) },
                       check: (Input) throws -> String?) {
        let environment = ProcessInfo.processInfo.environment
        let useSeeds = environment["KIKIMIMI_MONKEY_SEED"].flatMap { UInt64($0) }.map { [$0] } ?? seeds
        let useRounds = environment["KIKIMIMI_MONKEY_ROUNDS"].flatMap { Int($0) } ?? rounds
        for seed in useSeeds {
            var rng = Monkey(seed: seed)
            for round in 0..<useRounds {
                let input = make(&rng)
                let shown = describe(input)
                MonkeyTrail.mark(name, seed: seed, round: round, input: shown)
                do {
                    if let broken = try check(input) {
                        XCTFail("\(name): \(broken) (seed \(seed), round \(round), input \(shown.prefix(400)))",
                                file: file, line: line)
                        return
                    }
                } catch {
                    XCTFail("\(name): threw \(error) (seed \(seed), round \(round), input \(shown.prefix(400)))",
                            file: file, line: line)
                    return
                }
            }
        }
    }

    /// work が、seconds 秒の内に終わるかを見る。終わらなければ false を返す
    /// (work は裏で走り続けるので、呼んだ試験は、そこで失敗にして終わる)
    func finishes(within seconds: Double, _ work: @escaping @Sendable () -> Void) -> Bool {
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            work()
            done.signal()
        }
        return done.wait(timeout: .now() + seconds) == .success
    }
}

// MARK: - 見本の試験

final class MonkeyTests: XCTestCase {
    // 形 1「落ちない」: 時刻の文字は、どんな秒数でも作れる (保存ファイルに、変な数が入っていても落ちない)
    func testTimeFormatTakesAnySeconds() {
        monkey("time format", rounds: 100,
               make: { rng in rng.pick(MonkeyPool.doubles) },
               check: { seconds in
                   let short = TimeFormat.short(seconds)
                   let srt = TimeFormat.srt(seconds)
                   let vtt = TimeFormat.vtt(seconds)
                   if short.isEmpty { return "short is empty" }
                   if srt.range(of: #"^\d{2,}:\d{2}:\d{2},\d{3}$"#, options: .regularExpression) == nil {
                       return "srt has an unexpected shape: \(srt)"
                   }
                   if vtt.range(of: #"^\d{2,}:\d{2}:\d{2}\.\d{3}$"#, options: .regularExpression) == nil {
                       return "vtt has an unexpected shape: \(vtt)"
                   }
                   return nil
               })
    }

    // 形 1「落ちない」: 保存ファイルから読んだ、変な区間 (終わりが始まりより前・とても大きい時刻・変な文) でも、
    // どの書き出しの形も作れる。区間は、JSON から読んで作る (作る時の直しを通らない値を入れるため)
    func testExportTakesHostileSegments() {
        monkey("export", rounds: 60,
               make: { rng -> String in
                   var items: [String] = []
                   for _ in 0..<rng.int(0...6) {
                       let start = rng.pick(MonkeyPool.finiteDoubles)
                       let end = rng.pick(MonkeyPool.finiteDoubles)
                       let text = rng.text(from: MonkeyPool.textFragments, pieces: 0...3)
                       let translation = rng.int(0...2) == 0 ? "null" : Self.jsonString(rng.text(from: MonkeyPool.textFragments, pieces: 0...2))
                       items.append("{\"id\":\"\(UUID().uuidString)\",\"start\":\(start),\"end\":\(end),"
                           + "\"text\":\(Self.jsonString(text)),\"translation\":\(translation)}")
                   }
                   return "[" + items.joined(separator: ",") + "]"
               },
               describe: { json in String(json.prefix(400)) },
               check: { json in
                   let segments = try LibraryStore.decoder().decode([TranscriptSegment].self, from: Data(json.utf8))
                   let transcript = Transcript(sourceName: "monkey.wav", segments: segments, language: "en",
                                               translationLanguage: "ja")
                   for format in ExportFormat.allCases {
                       for content in ExportContent.available(for: format) {
                           _ = Exporter.render(transcript, as: format, content: content)
                       }
                   }
                   return nil
               })
    }

    // 形 1「落ちない」: SRT・WebVTT は、どんな文でも、書き出す行の数だけ字幕が在り (時刻の印 `-->` は時刻の行にだけ)、
    // 字幕の 1 枚の中に空の行が無い (区間の文の `-->` や空の行で、字幕の区切りが壊れない。2026-11-29 に足した)
    func testSubtitlesKeepOneCuePerRow() {
        monkey("subtitle cues", rounds: 150,
               make: { rng -> Transcript in
                   let fragments = MonkeyPool.textFragments.filter { $0.count < 100 } + ["--", ">", "-->", "\n\n", " \n ", "\r", "->"]
                   var segments = (0..<rng.int(0...5)).map { i in
                       TranscriptSegment(start: Double(i), end: Double(i) + 0.5, text: rng.text(from: fragments, pieces: 0...6))
                   }
                   for i in segments.indices where rng.int(0...1) == 0 {
                       segments[i].translation = rng.text(from: fragments, pieces: 0...4)
                   }
                   return Transcript(sourceName: "m", segments: segments, language: "en", translationLanguage: "ja")
               },
               describe: { t in t.segments.map { "\($0.text.debugDescription)/\(($0.translation ?? "nil").debugDescription)" }
                   .joined(separator: ", ") },
               check: { transcript in
                   for content in ExportContent.allCases {
                       let rows = Exporter.rows(transcript, content, target: "ja").count
                       if let broken = Self.cueProblem(Exporter.srt(transcript, content: content, target: "ja"), rows: rows, srt: true) {
                           return "srt \(content): \(broken)"
                       }
                       if let broken = Self.cueProblem(Exporter.vtt(transcript, content: content, target: "ja"), rows: rows, srt: false) {
                           return "vtt \(content): \(broken)"
                       }
                   }
                   return nil
               })
    }

    /// 字幕の形の崩れ (無ければ nil)。字幕の 1 枚は「(SRT は番号の行) 時刻の行 文の行… 空の行」。
    /// 空の行 (空白だけの行も) は、字幕を読む道具が区切りと見るので、1 枚の中に在ると、そこで切れる
    static func cueProblem(_ text: String, rows: Int, srt: Bool) -> String? {
        var lines = text.components(separatedBy: CharacterSet.newlines)
        if !srt {
            guard lines.first == "WEBVTT" else { return "no WEBVTT header" }
            lines.removeFirst()
        }
        func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }
        var cues = 0
        var i = 0
        while i < lines.count {
            if blank(lines[i]) { i += 1; continue }
            if srt {
                guard lines[i] == String(cues + 1) else { return "line \(i) is \(lines[i].debugDescription), not the number \(cues + 1)" }
                i += 1
            }
            guard i < lines.count, lines[i].contains("-->") else { return "no time line for cue \(cues + 1)" }
            cues += 1
            i += 1
            while i < lines.count, !blank(lines[i]) {
                if lines[i].contains("-->") { return "cue \(cues) has --> in its text" }
                i += 1
            }
        }
        return cues == rows ? nil : "\(cues) cues for \(rows) rows"
    }

    // 形 2「行って戻る」: ライブラリの日時は、書いて読むと、元とまったく同じ値になる
    func testLibraryDateRoundTrips() {
        monkey("library date", rounds: 300,
               make: { rng -> Double in
                   // 1970 年から 2100 年ごろまでの、秒より細かい所の在る時刻
                   let whole = Double(rng.int(-978_307_200...3_124_224_000))
                   let fraction = rng.pick([0, 0.5, 0.123_456, 1e-5, 0.999_999, Double(rng.int(0...999_999)) / 1_000_000])
                   return whole + fraction
               },
               check: { t in
                   let date = Date(timeIntervalSinceReferenceDate: t)
                   let text = LibraryDate.string(from: date)
                   guard let back = LibraryDate.date(from: text) else { return "could not read back \(text)" }
                   return back == date ? nil : "\(text) reads back as \(back.timeIntervalSinceReferenceDate), not \(t)"
               })
    }

    // 形 1「落ちない」: 日時でない文を読んでも、落ちずに nil か日時を返す
    func testLibraryDateTakesAnyText() {
        let fragments = ["2026", "-11-", "12", "T", "10:20:30", "Z", ".", "123456789012345678901234567890",
                         "e5", "+09:00", "٣", "１２", "\u{200F}", " ", "T.", "..", "Z.5Z", "", "-", ":"]
        monkey("library date text", rounds: 300,
               make: { rng in rng.text(from: fragments, pieces: 0...8) },
               check: { text in
                   _ = LibraryDate.date(from: text)
                   return nil
               })
    }

    // 形 3「時間の内に終わる」: Web ページの読み取りは、わざと作った長いページでも、15 秒の内に終わる
    // (読む長さの上限いっぱいの、閉じないタグ・閉じない題名・閉じない注釈)
    func testWebPageTextFinishesOnHostilePages() {
        let limit = WebPageText.maxHTMLLength
        let cases: [(name: String, html: String)] = [
            ("only <", String(repeating: "<", count: limit)),
            ("unclosed titles", String(repeating: "<title>", count: limit / 7)),
            ("unclosed comments", String(repeating: "<!--", count: limit / 4)),
            ("unclosed scripts", String(repeating: "<script>", count: limit / 8)),
            ("ampersands", String(repeating: "&", count: limit)),
            ("open tags with text", String(repeating: "<a b", count: limit / 4))
        ]
        for item in cases {
            let html = item.html
            MonkeyTrail.mark("web page text", seed: 0, round: 0, input: item.name)
            // 手元 (M 系の Mac、試験の組み立て) では、いちばん遅い "only <" で 2 秒ほど。直す前は、3.2 万字で 6.5 秒
            // (長さの 2 乗) だったので、上限の長さでは何時間もかかる。CI の遅い Mac でも余るように 15 秒にする
            let ok = finishes(within: 15) { _ = WebPageText.extract(html: html) }
            XCTAssertTrue(ok, "WebPageText.extract did not finish in 15 s for: \(item.name) (\(html.count) characters)")
            if !ok { return }
        }
    }

    // MARK: - 見張りの試験 (2026-11-28 に足した)

    // 形 1「落ちない」: 時刻の文字は、範囲の外の値を端の値にする (無限大・とても大きい値は上限、負の値・NaN は 0)
    func testTimeRangeClampsAnySeconds() {
        monkey("time range", rounds: 100,
               make: { rng in rng.pick(MonkeyPool.doubles) },
               check: { seconds in
                   let clamped = TimeRange.clamped(seconds)
                   if !(clamped >= 0 && clamped <= TimeRange.maxSeconds) { return "clamped to \(clamped)" }
                   if seconds >= 0, seconds <= TimeRange.maxSeconds, clamped != seconds { return "changed \(seconds) to \(clamped)" }
                   if seconds > TimeRange.maxSeconds, TimeFormat.srt(seconds) != "99999:59:59,000" {
                       return "srt of a too large value is \(TimeFormat.srt(seconds))"
                   }
                   return nil
               })
    }

    // 形 1「落ちない」: 保存ファイルの区間・長さに変な数が在っても、読み込んだ後は、どの時刻も使える範囲に入り、
    // 終わりは始まりより前にならない (読み込む所で 1 度だけ直す。LibraryStore.loadAll・load・loadVersion)
    func testLibraryStoreClampsHostileTimes() throws {
        let root = try Self.temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LibraryStore(root: root)
        monkey("library times", rounds: 15,
               make: { rng -> String in
                   var items: [String] = []
                   for _ in 0..<rng.int(0...4) {
                       items.append("{\"id\":\"\(UUID().uuidString)\",\"start\":\(rng.pick(MonkeyPool.finiteDoubles)),"
                           + "\"end\":\(rng.pick(MonkeyPool.finiteDoubles)),\"text\":\"a\"}")
                   }
                   return "{\"sourceName\":\"m.wav\",\"segments\":[" + items.joined(separator: ",") + "],"
                       + "\"duration\":\(rng.pick(MonkeyPool.finiteDoubles)),\"elapsed\":\(rng.pick(MonkeyPool.finiteDoubles))}"
               },
               check: { transcriptJSON in
                   let id = UUID()
                   let folder = root.appendingPathComponent(id.uuidString, isDirectory: true)
                   try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                   defer { try? FileManager.default.removeItem(at: folder) }
                   let version = UUID()
                   let document = "{\"formatVersion\":1,\"id\":\"\(id.uuidString)\",\"title\":\"m\",\"isRecording\":false,"
                       + "\"createdAt\":\"2026-11-28T10:00:00Z\",\"updatedAt\":\"2026-11-28T10:00:00Z\","
                       + "\"transcript\":\(transcriptJSON),\"versions\":[]}"
                   try Data(document.utf8).write(to: folder.appendingPathComponent("document.json"))
                   let versions = folder.appendingPathComponent("versions", isDirectory: true)
                   try FileManager.default.createDirectory(at: versions, withIntermediateDirectories: true)
                   let versionJSON = "{\"info\":{\"id\":\"\(version.uuidString)\",\"savedAt\":\"2026-11-28T10:00:00Z\","
                       + "\"label\":\"\",\"origin\":\"manual\"},\"transcript\":\(transcriptJSON),\"notes\":\"\"}"
                   try Data(versionJSON.utf8).write(to: versions.appendingPathComponent(version.uuidString + ".json"))
                   guard let one = store.load(id: id) else { return "load(id:) could not read the document" }
                   let all = store.loadAll().documents.filter { $0.id == id }
                   guard all.count == 1 else { return "loadAll read \(all.count) documents" }
                   let kept = try store.loadVersion(documentID: id, versionID: version)
                   for (name, t) in [("load", one.transcript), ("loadAll", all[0].transcript), ("loadVersion", kept.transcript)] {
                       if let broken = Self.timeProblem(in: t) { return "\(name): \(broken)" }
                   }
                   return nil
               })
    }

    // 形 1「落ちない」: 保存ファイルに同じ ID の区間が在っても、読み込んだ後は、区間の ID がどれも違う
    // (読み込む所で 1 度だけ直す。LibraryStore.loadAll・load・loadVersion)。同じ ID のままだと、行を直す画面が
    // `Dictionary(uniqueKeysWithValues:)` で落ちた (2026-11-29、画面を触る確認 --selftest-monkey の種 3 で見つけた)。
    // 初めの区間の ID は変えない (訳のまとまり・直しの記録は、そちらを指したまま)。同じファイルなら、何度読んでも同じ ID
    func testLibraryStoreMakesSegmentIDsUnique() throws {
        let root = try Self.temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LibraryStore(root: root)
        monkey("library segment ids", rounds: 15,
               make: { rng -> [UUID] in
                   let pool = (0..<rng.int(1...3)).map { _ in UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", rng.int(0...5)))! }
                   return (0..<rng.int(0...6)).map { _ in rng.pick(pool) }
               },
               describe: { ids in ids.map { String($0.uuidString.suffix(2)) }.joined(separator: " ") },
               check: { ids in
                   let items = ids.enumerated().map { i, id in
                       "{\"id\":\"\(id.uuidString)\",\"start\":\(i),\"end\":\(i + 1),\"text\":\"t\(i)\"}"
                   }
                   let transcriptJSON = "{\"sourceName\":\"m.wav\",\"segments\":[" + items.joined(separator: ",") + "],\"duration\":9,\"elapsed\":1}"
                   let id = UUID()
                   let folder = root.appendingPathComponent(id.uuidString, isDirectory: true)
                   try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                   defer { try? FileManager.default.removeItem(at: folder) }
                   let version = UUID()
                   let document = "{\"formatVersion\":1,\"id\":\"\(id.uuidString)\",\"title\":\"m\",\"isRecording\":false,"
                       + "\"createdAt\":\"2026-11-28T10:00:00Z\",\"updatedAt\":\"2026-11-28T10:00:00Z\","
                       + "\"transcript\":\(transcriptJSON),\"versions\":[]}"
                   try Data(document.utf8).write(to: folder.appendingPathComponent("document.json"))
                   let versions = folder.appendingPathComponent("versions", isDirectory: true)
                   try FileManager.default.createDirectory(at: versions, withIntermediateDirectories: true)
                   let versionJSON = "{\"info\":{\"id\":\"\(version.uuidString)\",\"savedAt\":\"2026-11-28T10:00:00Z\","
                       + "\"label\":\"\",\"origin\":\"manual\"},\"transcript\":\(transcriptJSON),\"notes\":\"\"}"
                   try Data(versionJSON.utf8).write(to: versions.appendingPathComponent(version.uuidString + ".json"))
                   guard let one = store.load(id: id), let again = store.load(id: id) else { return "load(id:) could not read the document" }
                   let all = store.loadAll().documents.filter { $0.id == id }
                   guard all.count == 1 else { return "loadAll read \(all.count) documents" }
                   let kept = try store.loadVersion(documentID: id, versionID: version)
                   for (name, t) in [("load", one.transcript), ("loadAll", all[0].transcript), ("loadVersion", kept.transcript)] {
                       let read = t.segments.map(\.id)
                       if Set(read).count != read.count { return "\(name): the same segment ID twice" }
                       if read.count != ids.count { return "\(name): \(read.count) segments, not \(ids.count)" }
                       for (i, original) in ids.enumerated() where ids.firstIndex(of: original) == i && read[i] != original {
                           return "\(name): the first segment with an ID got a new ID"
                       }
                       if t.segments.map(\.text) != ids.indices.map({ "t\($0)" }) { return "\(name): the texts changed" }
                   }
                   if again.transcript.segments.map(\.id) != one.transcript.segments.map(\.id) { return "two loads give different IDs" }
                   return nil
               })
    }

    // 形 1「落ちない」: ライブラリのフォルダに、でたらめなバイト・正しい JSON の一部を壊した物が在っても、
    // 読み込みは落ちず、どのフォルダも「読めた」か「名前を変えてとっておいた」のどちらかになる
    func testLibraryLoadAllTakesBrokenFolders() throws {
        let root = try Self.temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LibraryStore(root: root)
        let good = try LibraryStore.encoder().encode(SavedDocument(
            title: "m", createdAt: Date(timeIntervalSinceReferenceDate: 800_000_000.5),
            transcript: Transcript(sourceName: "m.wav", segments: [TranscriptSegment(start: 1, end: 2, text: "a")],
                                   duration: 3, elapsed: 1)))
        monkey("library load all", rounds: 12,
               make: { rng -> [Data] in
                   (0..<rng.int(1...4)).map { _ -> Data in
                       var bytes = [UInt8](good)
                       switch rng.int(0...4) {
                       case 0: // でたらめなバイト
                           return Data((0..<rng.int(0...64)).map { _ in UInt8(truncatingIfNeeded: rng.next()) })
                       case 1: // 途中で切る
                           return Data(bytes.prefix(rng.int(0...bytes.count)))
                       case 2: // 1 バイトを変える
                           let i = rng.int(0...(bytes.count - 1))
                           bytes[i] = UInt8(truncatingIfNeeded: rng.next())
                           return Data(bytes)
                       case 3: // 数を、とても大きい数にする
                           let text = String(decoding: bytes, as: UTF8.self)
                               .replacingOccurrences(of: "\"duration\" : 3", with: "\"duration\" : 1e300")
                           return Data(text.utf8)
                       default:
                           return Data(bytes)
                       }
                   }
               },
               describe: { files in files.map { String(decoding: $0.prefix(80), as: UTF8.self) }.joined(separator: " | ") },
               check: { files in
                   var ids: [UUID] = []
                   for data in files {
                       let id = UUID()
                       let folder = root.appendingPathComponent(id.uuidString, isDirectory: true)
                       try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                       try data.write(to: folder.appendingPathComponent("document.json"))
                       ids.append(id)
                   }
                   defer { for id in ids { try? FileManager.default.removeItem(at: root.appendingPathComponent(id.uuidString)) } }
                   let result = store.loadAll()
                   let read = Set(result.documents.map(\.id))
                   for id in ids {
                       let folder = root.appendingPathComponent(id.uuidString, isDirectory: true)
                       let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                       let asideFile = names.contains { $0.hasPrefix("document.unreadable-") }
                       let aside = result.setAside.contains { $0.deletingLastPathComponent().lastPathComponent == id.uuidString }
                       if read.contains(id) {
                           if aside || asideFile { return "\(id) was read and also set aside" }
                       } else if !(aside && asideFile && !names.contains("document.json")) {
                           return "\(id) was neither read nor set aside (files \(names))"
                       }
                   }
                   for document in result.documents {
                       if let broken = Self.timeProblem(in: document.transcript) { return broken }
                   }
                   return nil
               })
    }

    // 形 1「落ちない」: 保存ファイルの区間の文・訳が、どんな長さ (上限の前後) でも、読めた結果は、どの区間も上限の内。
    // 上限を超える区間の在る結果は、読まずに「とっておく」(読み込む所で 1 度だけ断る。LibraryStore.loadAll・load・loadVersion)。
    // 1 MB の 1 行の結果を選ぶと、メインスレッドが 20 秒を超えて止まった (2026-11-29、--selftest-monkey の種 1〜4 で見つけた)
    func testLibraryStoreReadsOnlySegmentsWithinTheLimit() throws {
        let root = try Self.temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LibraryStore(root: root)
        let max = SegmentTextLimit.maxLength
        monkey("library segment text limit", rounds: 6,
               make: { rng -> [(text: Int, translation: Int?)] in
                   (0..<rng.int(1...3)).map { _ in
                       (text: rng.int((max - 2)...(max + 2)), translation: rng.int(0...1) == 1 ? rng.int((max - 2)...(max + 2)) : nil)
                   }
               },
               describe: { items in items.map { "text \($0.text) translation \($0.translation.map(String.init) ?? "none")" }
                   .joined(separator: ", ") },
               check: { items in
                   let segments = items.enumerated().map { i, item in
                       TranscriptSegment(start: Double(i), end: Double(i + 1), text: String(repeating: "a", count: item.text),
                                         translation: item.translation.map { String(repeating: "あ", count: $0) })
                   }
                   let doc = SavedDocument(title: "m", createdAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
                                           transcript: Transcript(sourceName: "m.wav", segments: segments, duration: 9, elapsed: 1))
                   let saved = try store.addVersion(to: doc, label: "v", origin: .manual)
                   defer { try? FileManager.default.removeItem(at: store.folder(for: doc.id)) }
                   let fits = items.allSatisfy { $0.text <= max && ($0.translation ?? 0) <= max }
                   let one = store.load(id: doc.id)
                   let version = try? store.loadVersion(documentID: doc.id, versionID: saved.versions[0].id)
                   let all = store.loadAll()
                   let read = all.documents.filter { $0.id == doc.id }
                   let aside = all.setAside.filter { $0.deletingLastPathComponent().lastPathComponent == doc.id.uuidString }
                   for t in [one?.transcript, version?.transcript] + read.map(\.transcript) {
                       guard let t else { continue }
                       if SegmentTextLimit.refuses(t) { return "a read result has a segment over the limit" }
                   }
                   if fits {
                       if one == nil || version == nil || read.count != 1 || !aside.isEmpty {
                           return "a result within the limit was not read (load \(one != nil), version \(version != nil), "
                               + "loadAll \(read.count), set aside \(aside.count))"
                       }
                   } else if one != nil || version != nil || !read.isEmpty || aside.count != 1 {
                       return "a result over the limit was read (load \(one != nil), version \(version != nil), "
                           + "loadAll \(read.count), set aside \(aside.count))"
                   }
                   return nil
               })
    }

    // 形 1「落ちない」: ファイルから読む JSON は、見張り (JSONInput) を通せば、どんな壊れ方でも落ちずに、読めるか投げるか。
    // macOS 14 の JSONDecoder は、名前の中のそのままの制御文字 (`{"<0x01>":0}`) で、投げずに落ちる (2026-11-28 に見つけた)
    func testJSONInputTakesAnyBytes() {
        struct Probe: Decodable { var id: String?; var duration: Double?; var a: [Int]? }
        XCTAssertThrowsError(try JSONInput.decode([String: Int].self, from: Data([0x7B, 0x22, 0x01, 0x22, 0x3A, 0x30, 0x7D]),
                                                  with: JSONDecoder()))
        XCTAssertEqual(try JSONInput.decode([String: Int].self, from: Data(#"{"\u0001":0}"#.utf8), with: JSONDecoder()), ["\u{1}": 0])
        XCTAssertThrowsError(try JSONInput.decode([String: Int].self, from: Data([0x7B, 0x22, 0xFF, 0x22, 0x3A, 0x30, 0x7D]),
                                                  with: JSONDecoder()))
        monkey("json input", rounds: 400,
               make: { rng -> [UInt8] in
                   // 半分は、名前の形 (`{"` + かけら + `":0}`) にする (落ちるのは、名前の中だったので)
                   var bytes: [UInt8] = Array("{\"".utf8)
                   for _ in 0..<rng.int(0...12) { bytes += rng.pick(MonkeyPool.jsonFragments) }
                   if rng.int(0...1) == 0 { bytes += Array("\":0}".utf8) }
                   return bytes
               },
               describe: { bytes in String(decoding: bytes, as: UTF8.self).debugDescription },
               check: { bytes in
                   let data = Data(bytes)
                   _ = try? JSONInput.decode(Probe.self, from: data, with: JSONDecoder())
                   _ = try? JSONInput.decode([String: Double].self, from: data, with: LibraryStore.decoder())
                   _ = try? JSONInput.decode(SavedDocument.self, from: data, with: LibraryStore.decoder())
                   return nil
               })
    }

    // 形 2「行って戻る」: 正しい JSON は、見張り (JSONInput) が断らない (断ると、利用者の結果が「読めない」扱いになる)。
    // (1) アプリが書いた保存の形 (変な文・制御文字・絵文字・\u{0} を含む結果) は、必ず通り、元と同じに読める
    func testJSONInputPassesWhatTheAppWrites() {
        monkey("json input passes the library encoder", rounds: 150,
               make: { rng -> SavedDocument in
                   let fragments = MonkeyPool.textFragments + ["\u{1}", "\u{1f}", "\u{7f}", "\u{8}", "\u{c}", "/", "\u{FEFF}", "\u{10FFFF}"]
                   let segments = (0..<rng.int(0...4)).map { i in
                       TranscriptSegment(start: Double(i), end: Double(i) + 1, text: rng.text(from: fragments, pieces: 0...4),
                                         translation: rng.int(0...1) == 0 ? nil : rng.text(from: fragments, pieces: 0...3))
                   }
                   return SavedDocument(title: rng.text(from: fragments, pieces: 0...4),
                                        sourcePath: rng.int(0...1) == 0 ? nil : rng.text(from: fragments, pieces: 1...3),
                                        createdAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
                                        transcript: Transcript(sourceName: rng.text(from: fragments, pieces: 0...2), segments: segments))
               },
               describe: { document in document.title.prefix(80).debugDescription },
               check: { document in
                   let data = try LibraryStore.encoder().encode(document)
                   if let offset = JSONInput.problemOffset(in: data) { return "refused at byte \(offset)" }
                   var back = try JSONInput.decode(SavedDocument.self, from: data, with: LibraryStore.decoder())
                   back.notes = document.notes
                   return back == document ? nil : "reads back differently"
               })
    }

    // (2) JSONSerialization が書いた物 (でたらめな名前と値。逃がしの書き方が JSONEncoder と違う) も、必ず通り、元と同じに読める
    func testJSONInputPassesJSONSerialization() {
        monkey("json input passes JSONSerialization", rounds: 300,
               make: { rng -> [String: String] in
                   let fragments = MonkeyPool.textFragments + ["\u{1}", "\u{1f}", "\u{7f}", "\u{8}", "\u{c}", "/", "\u{FEFF}", "</", "\u{D7FF}", "\u{E000}"]
                   var object: [String: String] = [:]
                   for _ in 0..<rng.int(0...5) {
                       object[rng.text(from: fragments, pieces: 0...3)] = rng.text(from: fragments, pieces: 0...4)
                   }
                   return object
               },
               describe: { object in object.map { "\($0.key.prefix(30).debugDescription):\($0.value.prefix(30).debugDescription)" }
                   .joined(separator: ", ") },
               check: { object in
                   for options in [JSONSerialization.WritingOptions(), [.prettyPrinted, .sortedKeys], [.withoutEscapingSlashes]] {
                       let data = try JSONSerialization.data(withJSONObject: object, options: options)
                       if let offset = JSONInput.problemOffset(in: data) {
                           return "refused at byte \(offset) of \(String(decoding: data, as: UTF8.self).debugDescription.prefix(200))"
                       }
                       let back = try JSONInput.decode([String: String].self, from: data, with: JSONDecoder())
                       if back != object { return "reads back differently (options \(options.rawValue))" }
                   }
                   return nil
               })
    }

    // (3) 手で書いた正しい例: どの逃がしも、対になったサロゲート、文字列の外の空白 (タブ・改行・復帰)、頭の BOM
    func testJSONInputPassesHandWrittenValidJSON() throws {
        let cases: [(json: String, value: [String: String])] = [
            (#"{"a":"\" \\ \/ \b \f \n \r \t \u00e9 \u00E9"}"#, ["a": "\" \\ / \u{8} \u{c} \n \r \t é é"]),
            (#"{"\" \\ \/ \b \f \n \r \t \u00e9":"k"}"#, ["\" \\ / \u{8} \u{c} \n \r \t é": "k"]),
            (#"{"e":"\ud83d\ude00","\uD83D\uDE00":"\uD83D\uDE00x"}"#, ["e": "😀", "😀": "😀x"]),
            ("{\t\"a\"\n:\r\n\"b\" ,\r\"c\" : \"\\u0000\\u001f\"\t}\n", ["a": "b", "c": "\u{0}\u{1f}"]),
            ("\u{FEFF}{\"a\":\"b\"}", ["a": "b"]),
            ("{\"a\":\"é😀\u{7f}\u{10FFFF}\"}", ["a": "é😀\u{7f}\u{10FFFF}"]),
            ("{}", [:]),
            ("  {  }  ", [:])
        ]
        for item in cases {
            let data = Data(item.json.utf8)
            XCTAssertNil(JSONInput.problemOffset(in: data), "refused \(item.json.debugDescription)")
            XCTAssertEqual(try? JSONInput.decode([String: String].self, from: data, with: JSONDecoder()), item.value,
                           item.json.debugDescription)
        }
        // 数・真偽・null・入れ子 (文字列の外の物) も通る
        struct Other: Decodable, Equatable { var n: Double; var t: Bool; var f: Bool; var z: Int?; var a: [[Int]]; var o: [String: String] }
        let other = Data(#"{"n":-1.5e-3,"t":true,"f":false,"z":null,"a":[[1,2],[]],"o":{"b":"\/"}}"#.utf8)
        XCTAssertNil(JSONInput.problemOffset(in: other))
        XCTAssertEqual(try JSONInput.decode(Other.self, from: other, with: JSONDecoder()),
                       Other(n: -0.0015, t: true, f: false, z: nil, a: [[1, 2], []], o: ["b": "/"]))
    }

    // 形 2「行って戻る」: でたらめに作った結果を、保存の形で書いて読むと、元と同じ (メモは別のファイルなので除く)
    func testSavedDocumentRoundTrips() {
        monkey("saved document", rounds: 80,
               make: { rng -> SavedDocument in
                   let segments = (0..<rng.int(0...5)).map { _ -> TranscriptSegment in
                       let start = Double(rng.int(0...360_000)) / 8
                       return TranscriptSegment(start: start, end: start + Double(rng.int(0...80)) / 8,
                                                text: rng.text(from: MonkeyPool.textFragments, pieces: 0...3),
                                                translation: rng.int(0...1) == 0 ? nil
                                                    : rng.text(from: MonkeyPool.textFragments, pieces: 0...2),
                                                language: rng.pick([nil, "en", "ja"]))
                   }
                   let transcript = Transcript(sourceName: rng.text(from: MonkeyPool.textFragments, pieces: 0...2),
                                               segments: segments, language: rng.pick([nil, "en", "ja"]),
                                               model: rng.pick([nil, "small-q5_1"]),
                                               duration: Double(rng.int(0...360_000)) / 4,
                                               elapsed: Double(rng.int(0...10_000)) / 16,
                                               translationLanguage: rng.pick([nil, "ja", "ko"]))
                   let created = Date(timeIntervalSinceReferenceDate: Double(rng.int(-978_307_200...3_124_224_000))
                                      + Double(rng.int(0...999_999)) / 1_000_000)
                   return SavedDocument(title: rng.text(from: MonkeyPool.textFragments, pieces: 0...3),
                                        sourcePath: rng.int(0...1) == 0 ? nil : rng.text(from: MonkeyPool.textFragments, pieces: 1...2),
                                        isRecording: rng.int(0...1) == 0, createdAt: created,
                                        languageCode: rng.pick([nil, "en", "ja"]), vadSkippedAutomatically: rng.int(0...1) == 0,
                                        transcript: transcript,
                                        // 監査・翻訳の後の知らせ (変な文のかけらを含む。無い時も在る)
                                        postNote: rng.int(0...2) == 0 ? nil
                                            : rng.text(from: MonkeyPool.textFragments, pieces: 0...4),
                                        // 要約 (変な文のかけら・端の時刻・多すぎる数を含む。無い時も在る)
                                        outline: rng.int(0...2) == 0 ? nil : Self.randomOutline(&rng),
                                        // 文字にならなかった所の記録 (端の時刻・残した所より小さい数を含む。無い時も在る)
                                        untranscribedSpeech: rng.int(0...2) == 0 ? nil : Self.randomUntranscribed(&rng),
                                        untranscribedNoticeDismissed: rng.int(0...1) == 0)
               },
               describe: { document in "\(document.title.prefix(60)) / \(document.transcript.segments.count) segments" },
               check: { document in
                   let data = try LibraryStore.encoder().encode(document)
                   var back = try LibraryStore.decoder().decode(SavedDocument.self, from: data)
                   back.notes = document.notes
                   // 空の知らせは、無いのと同じに読む。長い知らせは、上限で切って読む
                   var expected = document
                   expected.postNote = document.postNote.flatMap {
                       $0.isEmpty ? nil : String($0.prefix(SavedDocument.maxPostNoteLength))
                   }
                   // 要約は、上限で切って読む
                   expected.outline = document.outline?.clipped()
                   // 文字にならなかった所の記録も、整えて読む
                   expected.untranscribedSpeech = document.untranscribedSpeech?.clipped()
                   return back == expected ? nil : "reads back differently"
               })
    }

    /// でたらめな、文字にならなかった所の記録 (所は 0〜120 個。数は、残した所より小さい事も在る)
    private static func randomUntranscribed(_ rng: inout Monkey) -> UntranscribedSpeech.Record {
        let holes = (0..<rng.int(0...120)).map { _ -> UntranscribedSpeech.Hole in
            let start = Double(rng.int(0...360_000)) / 8
            return UntranscribedSpeech.Hole(start: start, end: start + Double(rng.int(0...80)) / 8,
                                            speech: Double(rng.int(0...80)) / 8)
        }
        return UntranscribedSpeech.Record(speechSeconds: Double(rng.int(0...360_000)) / 4,
                                          holeSeconds: Double(rng.int(0...10_000)) / 4,
                                          holeCount: rng.int(0...200), holes: holes)
    }

    // 形 1「落ちない」: チャットの答えに、どんな印のかけらが在っても落ちない。出てくる案の鍵は、目録に在る鍵だけ。
    // 見える文に、閉じた動作の印 (`[[set …]]`・`[[open …]]`) が残らない (印を取り除いて、前後がつながってできた印も)
    func testChatActionParserTakesAnyText() {
        let catalog = ChatSettingsCatalog.items()
        let keys = Set(catalog.map(\.key))
        monkey("chat action parser", rounds: 300,
               make: { rng -> String in
                   let fragments = MonkeyPool.chatMarkerFragments + MonkeyPool.textFragments.prefix(8)
                   var text = rng.text(from: fragments, pieces: 0...14)
                   // 3 回に 1 回は、印のかけらで印をはさむ (取り除いた後に、前後がつながる形)
                   if rng.int(0...2) == 0 {
                       text = rng.pick(["[[se", "[[", "[[op", "[[s"]) + rng.pick(["[[set useVAD=off]]", "[[open]]"])
                           + rng.pick(["t showNotes=on]]", "en]]", "set showNotes=on]]", "et a=b]]"]) + text
                   }
                   return text
               },
               check: { text in
                   let result = ChatActionParser.parse(text, catalog: catalog)
                   if let key = result.proposals.map(\.key).first(where: { !keys.contains($0) }) { return "proposal for \(key)" }
                   if result.proposals.count > ChatActionParser.maxProposals { return "\(result.proposals.count) proposals" }
                   let left = ChatActionParser.findMarkers(in: result.visibleText)
                   if let marker = left.first { return "the visible text keeps \(marker.raw)" }
                   let blocked = ChatActionParser.parse(text, catalog: catalog, allowSettings: false)
                   if !blocked.proposals.isEmpty { return "proposals although settings are not allowed" }
                   _ = ChatActionParser.visiblePrefix(text)
                   return nil
               })
    }

    // 形 1「落ちない」: 変な URL のかけらをつないでも落ちない。isAllowed が通した URL は、https で、利用者名が無く、
    // ポートが無いか 443 で、名前に `:` が無い
    func testChatURLsTakeAnyText() {
        monkey("chat urls", rounds: 400,
               make: { rng in rng.text(from: MonkeyPool.urlFragments, pieces: 1...8) },
               check: { text in
                   let urls = ChatURLs.urls(in: text)
                   if urls.count > ChatURLs.maxCount { return "\(urls.count) URLs" }
                   for url in urls + [URL(string: text)].compactMap({ $0 }) where ChatURLs.isAllowed(url) {
                       if url.scheme?.lowercased() != "https" { return "allowed \(url) (scheme)" }
                       if url.user != nil || url.password != nil { return "allowed \(url) (user)" }
                       if let port = url.port, port != 443 { return "allowed \(url) (port)" }
                       if url.host?.contains(":") != false { return "allowed \(url) (host)" }
                   }
                   return nil
               })
    }

    // 形 1「落ちない」: すべて置き換えるは、どんな探す語・置き換える語でも落ちない (空・とても長い・正規表現に見える・
    // 絵文字・結合文字)。変わる行の文は、空でなく、上限を超えず、整えた形のまま。当たりの場所は、字の切れ目に在る。
    // 見通しの通りに行を直す道で置き換えても、上限を超える行ができない
    func testReplaceAllTakesAnyText() {
        let fragments = MonkeyPool.textFragments + [".*", "(a|b)+", "[^x]", "\\d", "$", "^", "?", "e", "E", "\u{301}", "ß", "SS",
                                                    "İ", "ı", "a", "aa", String(repeating: "y", count: 9_000)]
        monkey("replace all", rounds: 120,
               make: { rng -> (texts: [String], find: String, replacement: String, matchCase: Bool) in
                   let texts = (0..<rng.int(1...6)).map { _ in rng.text(from: fragments, pieces: 1...4) }
                   // 半分は、行の文の一部を探す (当たる形)
                   var find = rng.text(from: fragments, pieces: 0...2)
                   if rng.int(0...1) == 0, let text = texts.first, !text.isEmpty {
                       let chars = Array(text)
                       let from = rng.int(0...(chars.count - 1))
                       find = String(chars[from..<min(chars.count, from + rng.int(1...4))])
                   }
                   return (texts, find, rng.text(from: fragments, pieces: 0...3), rng.int(0...1) == 0)
               },
               describe: { "\($0.find.debugDescription.prefix(60)) → \($0.replacement.debugDescription.prefix(60)) in \($0.texts.count) lines" },
               check: { input in
                   let segments = input.texts.enumerated().map {
                       TranscriptSegment(start: Double($0.offset), end: Double($0.offset) + 1, text: $0.element)
                   }
                   let plan = ReplaceAll.plan(segments: segments, find: input.find, replacement: input.replacement,
                                              matchCase: input.matchCase)
                   for line in plan.lines {
                       if line.after.isEmpty { return "an empty line in the plan" }
                       if line.after.count > SegmentTextLimit.maxLength { return "a line of \(line.after.count) characters" }
                       if LineEdit.normalized(line.after) != line.after { return "the planned text is not normalized" }
                   }
                   for text in input.texts {
                       for r in ReplaceAll.matchRanges(in: text, find: input.find, matchCase: input.matchCase)
                       where String.Index(r.lowerBound, within: text) == nil || String.Index(r.upperBound, within: text) == nil {
                           return "a match inside a character"
                       }
                   }
                   var t = Transcript(sourceName: "m", segments: segments)
                   for (id, text) in plan.texts { t.setLineText(text, forSegment: id) }
                   let changed = zip(segments, t.segments).filter { $0.text != $1.text }.map(\.1)
                   if changed.count != plan.lineCount { return "\(changed.count) lines changed, planned \(plan.lineCount)" }
                   if let long = changed.first(where: { !SegmentTextLimit.fits($0.text) }) {
                       return "a changed line of \(long.text.count) characters"
                   }
                   return nil
               })
    }

    // 形 2「行って戻る」: でたらめな色の印を付け外ししても、保存の形で書いて読むと同じ。印は 1 つの区間に 1 つまで、
    // 在る区間だけ。空になれば nil (書かない)
    func testRandomMarksRoundTrip() {
        monkey("marks", rounds: 150,
               make: { rng -> (count: Int, ops: [(index: Int, color: LineMark.Color?)]) in
                   let count = rng.int(1...8)
                   let ops = (0..<rng.int(0...12)).map { _ in
                       (rng.int(0...(count + 1)), rng.int(0...4) == 0 ? nil : rng.pick(LineMark.Color.allCases))
                   }
                   return (count, ops)
               },
               describe: { "\($0.count) segments, \($0.ops.count) changes" },
               check: { input in
                   var t = Transcript(sourceName: "m", segments: (0..<input.count).map {
                       TranscriptSegment(start: Double($0), end: Double($0) + 1, text: "line \($0)")
                   })
                   var expected: [UUID: LineMark.Color] = [:]
                   for op in input.ops {
                       // 範囲の外の番号は、無い区間 (付けない)
                       let id = op.index < input.count ? t.segments[op.index].id : UUID()
                       t.setMark(op.color, forSegments: [id], date: Date(timeIntervalSince1970: Double(op.index)))
                       if op.index < input.count { expected[id] = op.color }
                   }
                   if t.validMarks != expected { return "marks \(t.validMarks.count), expected \(expected.count)" }
                   if let marks = t.marks {
                       if marks.isEmpty { return "an empty list of marks is kept" }
                       if Set(marks.map(\.segmentID)).count != marks.count { return "two marks on one segment" }
                   }
                   let data = try LibraryStore.encoder().encode(t)
                   let back = try LibraryStore.decoder().decode(Transcript.self, from: data)
                   return back == t ? nil : "reads back differently"
               })
    }

    // 形 1「落ちない」: でたらめな名前・フォルダ・タグを整えると、2 度かけても同じで、上限の内の 1 行。
    // 空白で始まらず終わらず、改行・制御文字・向きを変える印が無い。タグは重ならず、並び、上限の数まで。
    // 左の一覧の並びは、どの結果も 1 度だけ入り、絞ると、そのタグの結果だけ
    func testLibraryLabelsTakeAnyText() {
        monkey("library labels", rounds: 150,
               make: { rng -> (texts: [String], folders: [Int]) in
                   let texts = (0..<rng.int(1...30)).map { _ in rng.text(from: MonkeyPool.textFragments + ["#", "##", "a#"], pieces: 0...4) }
                   return (texts, texts.map { _ in rng.int(0...3) })
               },
               describe: { "\($0.texts.count) texts" },
               check: { input in
                   func tidy(_ out: String, _ limit: Int) -> String? {
                       if out.count > limit { return "\(out.count) characters (limit \(limit))" }
                       if out.first == " " || out.last == " " { return "a space at an end" }
                       if out.contains("  ") { return "two spaces in a row" }
                       let bad = out.unicodeScalars.first { scalar in
                           scalar.properties.generalCategory == .control || LibraryLabels.isRemoved(scalar)
                               || scalar == "\n" || scalar == "\u{2028}"
                       }
                       if let bad { return "a U+\(String(bad.value, radix: 16)) is left" }
                       return nil
                   }
                   for text in input.texts {
                       if let title = LibraryLabels.title(text) {
                           if let problem = tidy(title, LibraryLabels.maxTitleLength) { return "title: \(problem)" }
                           if LibraryLabels.title(title) != title { return "title is not stable" }
                       }
                       if let folder = LibraryLabels.folder(text) {
                           if let problem = tidy(folder, LibraryLabels.maxFolderLength) { return "folder: \(problem)" }
                           if LibraryLabels.folder(folder) != folder { return "folder is not stable" }
                       }
                       if let tag = LibraryLabels.tag(text) {
                           if let problem = tidy(tag, LibraryLabels.maxTagLength) { return "tag: \(problem)" }
                           if tag.hasPrefix("#") { return "tag starts with #" }
                           if LibraryLabels.tag(tag) != tag { return "tag is not stable" }
                       }
                   }
                   let tags = LibraryLabels.tags(input.texts)
                   if tags.count > LibraryLabels.maxTags { return "\(tags.count) tags" }
                   if Set(tags.map(LibraryLabels.key)).count != tags.count { return "a tag twice" }
                   if tags != tags.sorted(by: LibraryLabels.ordered) { return "tags are not sorted" }
                   if LibraryLabels.tags(tags) != tags { return "tags are not stable" }
                   // 一覧の並び: フォルダは 3 つ + 無し。タグは、文から 2 つずつ
                   let folderNames = [nil, "A", "b", "a 10"]
                   let entries = input.texts.enumerated().map { i, _ in
                       LibraryLabels.Entry(id: UUID(), folder: folderNames[input.folders[i]],
                                           tags: LibraryLabels.tags(Array(input.texts[i...].prefix(2))))
                   }
                   let groups = LibraryLabels.groups(entries)
                   if groups.flatMap(\.ids).sorted(by: { $0.uuidString < $1.uuidString })
                       != entries.map(\.id).sorted(by: { $0.uuidString < $1.uuidString }) {
                       return "a result is missing or twice in the groups"
                   }
                   if groups.contains(where: \.ids.isEmpty) { return "an empty group" }
                   if let i = groups.firstIndex(where: { $0.folder == nil }), i != 0 { return "the results without a folder are not first" }
                   for tag in LibraryLabels.allTags(entries) {
                       let shown = Set(LibraryLabels.groups(entries, tagFilter: tag).flatMap(\.ids))
                       let expected = Set(entries.filter { $0.tags.contains { LibraryLabels.key($0) == LibraryLabels.key(tag) } }.map(\.id))
                       if shown != expected || shown.isEmpty { return "the filter #\(tag) shows \(shown.count), expected \(expected.count)" }
                   }
                   return nil
               })
    }

    // 形 1「落ちない」: 直した文を整えるのは、2 度かけても同じ
    func testLineEditNormalizedIsStable() {
        monkey("line edit normalized", rounds: 300,
               make: { rng in rng.text(from: MonkeyPool.textFragments + ["\u{3000}", "\u{3000}\u{3000}", "\u{85}", "\u{7F}"],
                                       pieces: 0...8) },
               check: { text in
                   let once = LineEdit.normalized(text)
                   let twice = LineEdit.normalized(once)
                   return once == twice ? nil : "normalized twice is \(twice.debugDescription), once \(once.debugDescription)"
               })
    }

    // 形 1「落ちない」: メモへの引用は、どんな時刻と文でも、終わりに改行が 1 つで、途中に改行が無い
    func testNoteQuoteIsOneLine() {
        monkey("note quote", rounds: 300,
               make: { rng in (rng.pick(MonkeyPool.doubles), rng.text(from: MonkeyPool.textFragments, pieces: 0...6)) },
               check: { input in
                   let (time, text) = input
                   let line = NoteQuote.line(time: time, text: text)
                   guard line.hasSuffix("\n"), !line.hasSuffix("\n\n") else { return "does not end with one newline" }
                   if line.dropLast().contains(where: \.isNewline) { return "has a newline inside: \(line.debugDescription)" }
                   return nil
               })
    }

    // 形 1「落ちない」: JSON の書き出しは、どんな結果でも JSON として読める
    func testExportedJSONReadsBack() {
        monkey("export json", rounds: 100,
               make: { rng -> Transcript in
                   let segments = (0..<rng.int(0...5)).map { _ in
                       TranscriptSegment(start: rng.pick(MonkeyPool.finiteDoubles), end: rng.pick(MonkeyPool.finiteDoubles),
                                         text: rng.text(from: MonkeyPool.textFragments, pieces: 0...3))
                   }
                   return Transcript(sourceName: rng.text(from: MonkeyPool.textFragments, pieces: 0...2), segments: segments,
                                     duration: rng.pick(MonkeyPool.finiteDoubles))
               },
               describe: { t in t.segments.map { "\($0.start)-\($0.end) \($0.text.prefix(30).debugDescription)" }.joined(separator: ", ") },
               check: { transcript in
                   let json = Exporter.render(transcript, as: .json)
                   let object = try JSONSerialization.jsonObject(with: Data(json.utf8))
                   guard let dictionary = object as? [String: Any],
                         (dictionary["segments"] as? [Any])?.count == transcript.segments.count else {
                       return "the JSON does not hold the segments"
                   }
                   return nil
               })
    }

    // 形 1「落ちない」: WAV の読み取りは、でたらめなバイト・正しい頭の一部を壊した物でも落ちない (読めなければ投げる)
    func testWAVDecodeTakesBrokenBytes() {
        let good = [UInt8](WAV.encode(samples: (0..<64).map { Float($0) / 64 }, sampleRate: 16_000))
        monkey("wav decode", rounds: 400,
               make: { rng -> [UInt8] in
                   var bytes = rng.int(0...3) == 0 ? (0..<rng.int(0...80)).map { _ in UInt8(truncatingIfNeeded: rng.next()) } : good
                   if rng.int(0...1) == 0 { bytes = Array(bytes.prefix(rng.int(0...bytes.count))) }
                   for _ in 0..<rng.int(0...4) where !bytes.isEmpty {
                       // 頭の 44 バイトの中 (大きさ・形式・チャンネルの数) を、よく壊す
                       let i = rng.int(0...(min(bytes.count, 44) - 1))
                       bytes[i] = rng.pick([0, 1, 2, 0x7F, 0x80, 0xFF, UInt8(truncatingIfNeeded: rng.next())])
                   }
                   return bytes
               },
               describe: { bytes in bytes.prefix(48).map { String(format: "%02x", $0) }.joined() },
               check: { bytes in
                   if let decoded = try? WAV.decode(Data(bytes)), decoded.samples.contains(where: { !$0.isFinite }) {
                       return "decoded samples that are not numbers"
                   }
                   return nil
               })
    }

    // 形 3「時間の内に終わる」: タグのかけらの寄せ集めで落ちず、5 秒の内に終わる。題名は 1 行
    func testWebPageTextTakesTagFragments() {
        monkey("web page fragments", rounds: 150,
               make: { rng in rng.text(from: MonkeyPool.markupFragments, pieces: 0...40) },
               check: { html in
                   let box = MonkeyBox<(title: String, text: String)>((title: "", text: ""))
                   let ok = finishes(within: 5) { box.value = WebPageText.extract(html: html) }
                   guard ok else { return "did not finish in 5 s" }
                   let page = box.value
                   // 文の中にタグの形が残る事は在る (`<` を中に含むタグ・文字参照の `&lt;` は、文として残す決まり) ので、見ない
                   if page.title.contains("\n") { return "the title has a newline" }
                   return nil
               })
    }

    // 形 1「落ちない」: 聞き取りの後の掃除 (決まり文句・繰り返し) と、数の抜けの数え方は、変な文でも落ちない
    func testTextFiltersTakeAnyText() {
        let fragments = MonkeyPool.textFragments + ["2025", "1,000", "3.14", "-7", "１２３", "二十", "ok ok ok ", "Thank you.", "ご視聴ありがとうございました"]
        monkey("text filters", rounds: 80,
               make: { rng -> [String] in (0..<rng.int(0...5)).map { _ in rng.text(from: fragments, pieces: 0...6) } },
               describe: { texts in texts.map { $0.prefix(60).debugDescription }.joined(separator: ", ") },
               check: { texts in
                   for text in texts {
                       _ = HallucinationFilter.isStockPhrase(text)
                       _ = HallucinationFilter.shouldDrop(text: text, noSpeechProbability: 0.9)
                       _ = RepetitionFilter.collapseInlineRepeats(text)
                   }
                   let segments = texts.enumerated().map { i, text in
                       TranscriptSegment(start: Double(i), end: Double(i) + 0.5, text: text)
                   }
                   let cleaned = RepetitionFilter.clean(segments)
                   if cleaned.count > segments.count { return "clean made \(cleaned.count) segments from \(segments.count)" }
                   let lost = LLMEval.numbersLost(sources: texts, translation: texts.last ?? "")
                   if lost.lost.count > lost.checked { return "lost \(lost.lost.count) of \(lost.checked) numbers" }
                   return nil
               })
    }

    // 形 1「落ちない」: 起動の印 (launch-state.json) に、でたらめなバイト (JSON のかけら・UTF-8 でないバイト) が入っていても、
    // 読む所が落ちず、「終わりまで行かなかった」として返る。読んでいる結果の ID は、段階が reading の時だけ (2026-11-29 に足した)
    func testLaunchGuardTakesAnyBytes() throws {
        let root = try Self.temporaryLibrary()
        defer { try? FileManager.default.removeItem(at: root) }
        let guardian = LaunchGuard(root: root, appVersion: "monkey")
        let real = Array(String(decoding: try LibraryStore.encoder().encode(
            LaunchGuard.State(startedAt: Date(), appVersion: "v", stage: .reading, readingID: UUID())), as: UTF8.self).utf8)
        monkey("launch guard", rounds: 150,
               make: { rng -> [UInt8] in
                   var bytes: [UInt8] = []
                   // 本物の印の途中までに、かけらをつなげる形と、かけらだけの形
                   if rng.int(0...1) == 0 { bytes += real.prefix(rng.int(0...real.count)) }
                   for _ in 0..<rng.int(0...12) { bytes += rng.pick(MonkeyPool.jsonFragments) }
                   return bytes
               },
               describe: { bytes in String(decoding: bytes, as: UTF8.self) },
               check: { bytes in
                   try Data(bytes).write(to: guardian.url)
                   guard let found = guardian.leftover() else { return "a file is there, but no leftover was reported" }
                   if found.resultID != nil, found.stage != .reading { return "a result ID outside the reading stage" }
                   // とっておいたファイルの並びも、落ちずに読め、保存先の中の物だけを返す
                   let base = root.standardizedFileURL.path + "/"
                   if let outside = guardian.setAsideFiles().first(where: { !$0.standardizedFileURL.path.hasPrefix(base) }) {
                       return "a set-aside file outside the library: \(outside.path)"
                   }
                   return nil
               })
    }

    // MARK: - ネットワークの答えと、編集距離の打ち切り (2026-12-02 に足した)

    // 形 1「落ちない」: Hugging Face の tree API の答え (ネットワークから来たデータ) は、見張り (JSONInput) を通して読むので、
    // 名前の壊れた JSON でも落ちずに nil になる。正しい答えは、JSONDecoder でじかに読んだのと同じに読める
    func testTreeResponseTakesAnyBytes() throws {
        // macOS 14 の JSONDecoder が落ちる形 (JSONInput の説明に在る物)
        let crashing: [[UInt8]] = [
            [0x5B, 0x7B, 0x22, 0x01, 0x22, 0x3A, 0x30, 0x7D, 0x5D],
            [0x5B, 0x7B, 0x22, 0xFF, 0x22, 0x3A, 0x30, 0x7D, 0x5D],
            Array(#"[{"\q":0}]"#.utf8), Array(#"[{"\uZZZZ":0}]"#.utf8),
            Array(#"[{"\uD800":0}]"#.utf8), Array(#"[{"\uDC00":0}]"#.utf8)
        ]
        for bytes in crashing {
            XCTAssertNil(HFFileEntry.entries(fromTreeResponse: Data(bytes)))
        }
        let valid = """
        [{"type":"file","oid":"1","size":1500,"path":"README.md"},
         {"type":"file","oid":"4","size":135,"path":"Qwen_Qwen3.5-4B-Q4_K_M.gguf",
          "lfs":{"oid":"\(String(repeating: "c", count: 64))","size":2780000000,"pointerSize":135}}]
        """
        let data = Data(valid.utf8)
        let read = try XCTUnwrap(HFFileEntry.entries(fromTreeResponse: data))
        XCTAssertEqual(read, try JSONDecoder().decode([HFFileEntry].self, from: data))
        XCTAssertEqual(read.count, 2)
        XCTAssertEqual(read[1].fileSize, 2_780_000_000)
        XCTAssertNil(HFFileEntry.entries(fromTreeResponse: Data("{}".utf8)))
        monkey("tree response", rounds: 300,
               make: { rng -> [UInt8] in
                   var bytes: [UInt8] = Array("[{\"".utf8)
                   for _ in 0..<rng.int(0...12) { bytes += rng.pick(MonkeyPool.jsonFragments) }
                   if rng.int(0...1) == 0 { bytes += Array("\":\"file\"}]".utf8) }
                   return bytes
               },
               describe: { bytes in String(decoding: bytes, as: UTF8.self).debugDescription },
               check: { bytes in
                   _ = HFFileEntry.entries(fromTreeResponse: Data(bytes))
                   return nil
               })
    }

    /// 編集距離の試験に使う文のかけら (同じ字が出やすいよう、少なめ)
    static let distanceFragments: [String] = ["a", "b", "c", "ab", "あ", "い", "漢", "😀", "e\u{301}", " ", "1"]

    /// 2 つ目の文を、1 つ目から作る (同じ・頭だけ違う・尻だけ違う・少し変える・まったく別・空)
    static func companion(of a: String, _ rng: inout Monkey) -> String {
        let pieces = distanceFragments
        switch rng.int(0...6) {
        case 0: return a
        case 1: return rng.text(from: pieces, pieces: 0...3) + a
        case 2: return a + rng.text(from: pieces, pieces: 0...3)
        case 3: return ""
        case 4: return rng.text(from: pieces, pieces: 0...14)
        default:
            var chars = Array(a)
            for _ in 0..<rng.int(1...3) {
                let kind = rng.int(0...2)
                let piece = Character(rng.pick(pieces.filter { $0.count == 1 }))
                if kind == 0 || chars.isEmpty {
                    chars.insert(piece, at: rng.int(0...chars.count))
                } else if kind == 1 {
                    chars.remove(at: rng.int(0...(chars.count - 1)))
                } else {
                    chars[rng.int(0...(chars.count - 1))] = piece
                }
            }
            return String(chars)
        }
    }

    // 形 2「行って戻る」の仲間: 打ち切りつきの距離は、打ち切り無しの距離が limit 以下なら同じ値、超えるなら nil
    func testBoundedDistanceMatchesFullDistance() {
        let fixed: [(String, String, Int)] = [
            ("", "", 0), ("", "abc", 3), ("abc", "", 2), ("abc", "abc", 0), ("kitten", "sitting", 3),
            ("kitten", "sitting", 2), ("xabc", "yabc", 0), ("abcx", "abcy", 1), ("a", "b", 0), ("ab", "ba", 1)
        ]
        for (a, b, limit) in fixed {
            let full = TextSimilarity.distance(Array(a), Array(b))
            XCTAssertEqual(TextSimilarity.distance(Array(a), Array(b), atMost: limit), full <= limit ? full : nil,
                           "\(a) / \(b) / limit \(limit)")
        }
        monkey("bounded distance", rounds: 400,
               make: { rng -> (String, String, Int) in
                   let a = rng.text(from: Self.distanceFragments, pieces: 0...14)
                   let b = Self.companion(of: a, &rng)
                   let limit = rng.int(0...3) == 0 ? rng.int(0...40) : rng.int(0...6)
                   return (a, b, limit)
               },
               describe: { "\($0.0.debugDescription) / \($0.1.debugDescription) / limit \($0.2)" },
               check: { a, b, limit in
                   let full = TextSimilarity.distance(Array(a), Array(b))
                   let bounded = TextSimilarity.distance(Array(a), Array(b), atMost: limit)
                   let expected: Int? = full <= limit ? full : nil
                   return bounded == expected ? nil : "full \(full), bounded \(String(describing: bounded))"
               })
    }

    // 形 2「行って戻る」の仲間: isNearDuplicate の答えは、打ち切りを入れる前の決め方 (下に写した式) と同じ
    func testNearDuplicateMatchesTheOldRule() {
        func oldRule(_ a: String, _ b: String, minimumRatio: Double) -> Bool {
            let ka = TextSimilarity.key(a), kb = TextSimilarity.key(b)
            guard ka.filter(\.isNumber) == kb.filter(\.isNumber) else { return false }
            return TextSimilarity.ratio(ka, kb) >= minimumRatio
        }
        let fragments = Self.distanceFragments + ["2", "二", "A", "B", ".", "、", "Ａ", "ﾊﾟ", "\n"]
        let ratios: [Double] = [0, 0.5, 0.8, 0.85, 0.9, 0.99, 1, 1.2, -0.5, .infinity, -.infinity, .nan]
        monkey("near duplicate", rounds: 400,
               make: { rng -> (String, String, Double) in
                   let a = rng.text(from: fragments, pieces: 0...20)
                   let b = Self.companion(of: a, &rng)
                   let ratio = rng.int(0...1) == 0 ? rng.pick(ratios) : Double(rng.int(0...100)) / 100
                   return (a, b, ratio)
               },
               describe: { "\($0.0.debugDescription) / \($0.1.debugDescription) / \($0.2)" },
               check: { a, b, ratio in
                   let now = TextSimilarity.isNearDuplicate(a, b, minimumRatio: ratio)
                   let before = oldRule(a, b, minimumRatio: ratio)
                   return now == before ? nil : "now \(now), before \(before)"
               })
    }

    // 形 3「時間の内に終わる」: 1 万字 (区間の文の上限) どうしの isNearDuplicate と、監査の直しの見積もりが、すぐ終わる。
    // 打ち切り無しでは、本番の組み立てで 1 回 1.9 秒かかった (2026-12-02 に測った)。
    // 打ち切りを入れた後、試験の組み立てで測ると、1 字だけ違う物は 0.02 秒、まったく違う物は 1.7 秒 (2026-12-02、M 系の Mac)
    func testNearDuplicateFinishesOnLongTexts() {
        let length = SegmentTextLimit.maxLength
        var rng = Monkey(seed: 7)
        let base = String((0..<length).map { _ in Character(rng.pick(["a", "b", "c", "d", "e", "f", "g", "h"])) })
        var changed = Array(base)
        changed[length / 2] = changed[length / 2] == "a" ? "z" : "a"
        let nearlySame = String(changed)
        MonkeyTrail.mark("near duplicate long", seed: 7, round: 0, input: "one character differs")
        let box = MonkeyBox(false)
        XCTAssertTrue(finishes(within: 2) {
            box.value = TextSimilarity.isNearDuplicate(base, nearlySame, minimumRatio: 0.85)
            _ = Auditor.fixAssessment(original: base, replacement: nearlySame, language: "en")
        }, "one character differs: did not finish in 2 s")
        XCTAssertTrue(box.value)
        // まったく違う 2 つの文 (使う字が重ならない)
        let other = String((0..<length).map { _ in Character(rng.pick(["あ", "い", "う", "え", "お", "か", "き"])) })
        MonkeyTrail.mark("near duplicate long", seed: 7, round: 1, input: "entirely different")
        let farBox = MonkeyBox(true)
        XCTAssertTrue(finishes(within: 10) {
            farBox.value = TextSimilarity.isNearDuplicate(base, other, minimumRatio: 0.85)
            _ = Auditor.fixAssessment(original: base, replacement: other, language: "en")
        }, "entirely different: did not finish in 10 s")
        XCTAssertFalse(farBox.value)
    }

    /// 結果の時刻のうち、使える範囲の外の物・終わりが始まりより前の物 (無ければ nil)
    static func timeProblem(in t: Transcript) -> String? {
        func bad(_ x: Double) -> Bool { !(x >= 0 && x <= TimeRange.maxSeconds) }
        if bad(t.duration) || bad(t.elapsed) { return "duration \(t.duration), elapsed \(t.elapsed)" }
        for s in t.segments where bad(s.start) || bad(s.end) || s.end < s.start {
            return "segment \(s.start)-\(s.end)"
        }
        return nil
    }

    /// 試験だけに使う、一時のライブラリのフォルダ (利用者の本物のライブラリには触らない)
    static func temporaryLibrary() throws -> URL {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("kikimimi-monkey-library-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// 文を、JSON の文字列の形にする (試験の入力を作るため)
    static func jsonString(_ text: String) -> String {
        let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: - 横断検索・フィラー・docx (2026-12-03 に足した)

extension MonkeyTests {
    // 形 1「落ちない」: 横断検索は、でたらめな検索語と文でも落ちず、当たりの数と切り出しが食い違わない
    func testLibrarySearchTakesAnyText() {
        let fragments = MonkeyPool.textFragments.filter { $0.count < 200 } + ["a", "A", "ａ", "é", "e", "予算", "\n", "…"]
        monkey("library search", rounds: 120,
               make: { rng -> (sources: [LibrarySearch.Source], query: String) in
                   let sources = (0..<rng.int(0...4)).map { r in
                       LibrarySearch.Source(id: UUID(), name: rng.text(from: fragments, pieces: 0...2),
                                            segments: (0..<rng.int(0...6)).map { i in
                           TranscriptSegment(start: Double(i), end: Double(i) + 1, text: rng.text(from: fragments, pieces: 0...5),
                                             translation: rng.int(0...1) == 0 ? nil : rng.text(from: fragments, pieces: 0...3))
                       })
                   }
                   return (sources, rng.text(from: fragments, pieces: 0...2))
               },
               describe: { "query \($0.query.debugDescription), \($0.sources.count) results" },
               check: { input in
                   let results = LibrarySearch.search(input.sources, query: input.query)
                   for result in results {
                       if result.hits.count > result.total { return "more hits shown than counted" }
                       for hit in result.hits {
                           let count = hit.snippet.count
                           if hit.matchOffset < 0 || hit.matchLength < 0 || hit.matchOffset + hit.matchLength > count {
                               return "the match \(hit.matchOffset)+\(hit.matchLength) is outside the snippet of \(count)"
                           }
                       }
                   }
                   return nil
               })
    }

    // 形 3「時間の内に終わる」: 200 結果 × 500 行を、短い時間 (debug で 2 秒) の内に探し終わる
    func testLibrarySearchFinishesOnALargeLibrary() {
        var rng = Monkey(seed: 11)
        let words = ["budget", "meeting", "schedule", "予算", "会議", "確認します", "thank you", "next", "資料", "today"]
        let sources = (0..<200).map { r in
            LibrarySearch.Source(id: UUID(), name: "Recording \(r).wav", segments: (0..<500).map { i in
                TranscriptSegment(start: Double(i) * 3, end: Double(i) * 3 + 3,
                                  text: (0..<8).map { _ in rng.pick(words) }.joined(separator: " "),
                                  translation: i % 2 == 0 ? (0..<6).map { _ in rng.pick(words) }.joined(separator: " ") : nil)
            })
        }
        MonkeyTrail.mark("library search large", seed: 11, round: 0, input: "200 results x 500 lines")
        let box = MonkeyBox(0)
        XCTAssertTrue(finishes(within: 2) {
            box.value = LibrarySearch.search(sources, query: "zzz-not-there").count
            _ = LibrarySearch.search(sources, query: "予算")
        }, "200 results x 500 lines: did not finish in 2 s")
        XCTAssertEqual(box.value, 0)
    }

    // 形 1「落ちない」: フィラーを除く関数は、どんな文でも落ちず、中身の在る文を空にしない
    func testFillerFilterTakesAnyText() {
        let fragments = MonkeyPool.textFragments.filter { $0.count < 200 }
            + ["えー", "えーと", "、", "。", "あのー", "まあ", "um", "Uh", ",", ".", " ", "…", "hmm", "so"]
        monkey("filler filter", rounds: 200,
               make: { rng in rng.text(from: fragments, pieces: 0...8) },
               describe: { $0.debugDescription },
               check: { text in
                   let out = FillerFilter.strip(text)
                   if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                       return "made \(text.debugDescription) empty"
                   }
                   return nil
               })
    }

    // 形 1「落ちない」: docx は、でたらめな文 (制御文字・壊れたサロゲート・とても長い文) でも、XMLParser で読める文書になる
    func testDocxTakesHostileText() {
        monkey("docx", rounds: 60,
               make: { rng -> Transcript in
                   let segments = (0..<rng.int(0...5)).map { i in
                       TranscriptSegment(start: Double(i), end: Double(i) + 1,
                                         text: rng.text(from: MonkeyPool.textFragments, pieces: 0...4),
                                         translation: rng.int(0...1) == 0 ? nil : rng.text(from: MonkeyPool.textFragments, pieces: 0...3))
                   }
                   return Transcript(sourceName: rng.text(from: MonkeyPool.textFragments, pieces: 0...2), segments: segments,
                                     language: "en", translationLanguage: "ja")
               },
               describe: { String(describing: $0.segments.map(\.text)).prefix(400).description },
               check: { transcript in
                   for content in ExportContent.allCases {
                       let data = Exporter.renderData(transcript, as: .docx, content: content, hideFillers: content == .translation)
                       guard let entries = DocxWriterTests.readZip(data), entries.count == 3 else {
                           return "\(content.rawValue): the zip could not be read"
                       }
                       for entry in entries where !XMLParser(data: entry.data).parse() {
                           return "\(content.rawValue): \(entry.name) is not well-formed XML"
                       }
                   }
                   return nil
               })
    }

    /// でたらめな要約 (保存の形の試験に使う)
    static func randomOutline(_ rng: inout Monkey) -> Outline {
        func point(_ rng: inout Monkey) -> Outline.Point {
            Outline.Point(text: rng.text(from: MonkeyPool.textFragments, pieces: 0...3), source: UUID(),
                          time: rng.pick(MonkeyPool.finiteDoubles))
        }
        let chapters = (0..<rng.pick([0, 1, 3, 9, 230])).map { _ -> Outline.Chapter in
            Outline.Chapter(title: rng.text(from: MonkeyPool.textFragments, pieces: 0...3), start: UUID(),
                            time: rng.pick(MonkeyPool.finiteDoubles), points: (0..<rng.int(0...6)).map { _ in point(&rng) })
        }
        return Outline(language: rng.pick(["ja", "en", "", "xx"]), model: rng.text(from: MonkeyPool.textFragments, pieces: 0...2),
                       date: Date(timeIntervalSinceReferenceDate: Double(rng.int(-978_307_200...3_124_224_000))),
                       summary: (0..<rng.int(0...10)).map { _ in point(&rng) }, chapters: chapters)
    }

    // 形 1「落ちない」: 要約を作る時に、LLM がどんな答え (番号の飛び・戻り・範囲の外・閉じない括弧・END の無い答え) を返しても落ちない。
    // 出来た要約は、どの見出し・要点も、渡した区間を元にしていて、話題は区間の順に並び、要点は話題ごとに 2 つまで
    func testOutlinerTakesAnyAnswer() {
        let pieces = ["[", "]", "[1] ", "[2] ", "[3] ", "[7] ", "[40] ", "[0] ", "[-1] ", "[99999999999999999999] ", "- ", "-", " [",
                      "1", "2", "5", "]\n", "\n", "END", "END\n", "Topic", "要点の文", "  ", "…", "😀", "\u{0}", "\r\n",
                      "Opening of the talk", "key point here", "[1] Title\n- point text [2]\n", "[4] Next\n- other point [5]\n"]
        monkey("outliner answers", rounds: 150,
               make: { rng -> (lines: Int, answers: [String]) in
                   (rng.pick([1, 2, 5, 9, 41, 85]), (0..<4).map { _ in rng.text(from: pieces, pieces: 0...14) })
               },
               describe: { "\($0.lines) lines, answers \($0.answers.map(\.debugDescription))" },
               check: { input in
                   let segments = (0..<input.lines).map {
                       TranscriptSegment(start: Double($0) * 2, end: Double($0) * 2 + 2, text: "Line \($0) text")
                   }
                   let ids = Set(segments.map(\.id))
                   let order = Dictionary(segments.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
                   var calls = 0
                   let llm = FakeOutlineLLM { _, _ in
                       defer { calls += 1 }
                       return input.answers[calls % input.answers.count]
                   }
                   let result: Outline
                   do {
                       result = try Outliner.outline(segments: segments, outputLanguage: "en", modelName: "m", generator: llm,
                                                     shouldCancel: { false })
                   } catch let error as OutlineError {
                       return error == .unreadable ? nil : "unexpected \(error)"
                   }
                   if result.chapters.isEmpty { return "no chapters without an error" }
                   let starts = result.chapters.map { order[$0.start] ?? -1 }
                   if starts.first != 0 { return "the first chapter does not start at the first line" }
                   if starts != starts.sorted() || Set(starts).count != starts.count { return "chapters out of order: \(starts)" }
                   let points = result.summary + result.chapters.flatMap(\.points)
                   if !points.allSatisfy({ ids.contains($0.source) }) { return "a point has an unknown line" }
                   if result.chapters.contains(where: { $0.points.count > 2 }) { return "more than 2 points in a chapter" }
                   if result.summary.count > 5 { return "more than 5 summary points" }
                   for (i, chapter) in result.chapters.enumerated() {
                       let end = i + 1 < starts.count ? starts[i + 1] : segments.count
                       for p in chapter.points where !((starts[i]..<end).contains(order[p.source] ?? -1)) {
                           return "a point is outside its chapter"
                       }
                   }
                   return nil
               })
    }
}
