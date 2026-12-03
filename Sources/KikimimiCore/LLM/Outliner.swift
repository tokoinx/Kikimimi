import Foundation

/// 文字起こしの要約とチャプター (話題ごとの見出しと要点、全体の要点)。結果と一緒に保存する (版には入れない)。
/// どの見出し・要点にも、元になった区間 (id と始まりの時刻) を持たせる (押すと、その行へ跳べる)
public struct Outline: Codable, Sendable, Equatable, Hashable {
    /// 要点 1 つ (文と、それを言っている区間)
    public struct Point: Codable, Sendable, Equatable, Hashable {
        public var text: String
        /// 元の区間の id
        public var source: UUID
        /// 元の区間の始まり (秒)。区間がもう無い時に、近い行を探すのに使う
        public var time: TimeInterval

        public init(text: String, source: UUID, time: TimeInterval) {
            self.text = text
            self.source = source
            self.time = time
        }
    }

    /// 話題 1 つ (チャプター)
    public struct Chapter: Codable, Sendable, Equatable, Hashable, Identifiable {
        public var id: UUID
        public var title: String
        /// 話題の始まりの区間の id
        public var start: UUID
        /// その区間の始まり (秒)
        public var time: TimeInterval
        /// その話題の要点 (0〜2。保存ファイルを読む時は 4 つまで)
        public var points: [Point]

        public init(id: UUID = UUID(), title: String, start: UUID, time: TimeInterval, points: [Point]) {
            self.id = id
            self.title = title
            self.start = start
            self.time = time
            self.points = points
        }
    }

    /// 書いた言語のコード (訳す先の言語の設定)
    public var language: String
    /// 作ったモデルの名前
    public var model: String
    /// 作った日時
    public var date: Date
    /// 全体の要点 (1〜5)。どれも、チャプター 1 つの物で、元の区間は、そのチャプターの始まり
    public var summary: [Point]
    public var chapters: [Chapter]

    public init(language: String, model: String, date: Date, summary: [Point], chapters: [Chapter]) {
        self.language = language
        self.model = model
        self.date = date
        self.summary = summary
        self.chapters = chapters
    }

    // MARK: 長さの上限 (保存ファイルを読む時にも掛ける)

    public static let maxTitleLength = 80
    public static let maxPointLength = 300
    public static let maxChapters = 500
    public static let maxPointsPerChapter = 4
    public static let maxSummaryPoints = 8

    /// 上限の長さ・数に切った物 (とても長い保存ファイルで、画面が止まらないように)
    public func clipped() -> Outline {
        func clip(_ point: Point) -> Point {
            Point(text: String(point.text.prefix(Self.maxPointLength)), source: point.source, time: point.time)
        }
        var copy = self
        copy.language = String(language.prefix(16))
        copy.model = String(model.prefix(200))
        copy.summary = summary.prefix(Self.maxSummaryPoints).map(clip)
        copy.chapters = chapters.prefix(Self.maxChapters).map { chapter in
            Chapter(id: chapter.id, title: String(chapter.title.prefix(Self.maxTitleLength)), start: chapter.start,
                    time: chapter.time, points: chapter.points.prefix(Self.maxPointsPerChapter).map(clip))
        }
        return copy
    }

    /// 書き出し・コピーの Markdown の文 (題・「要点」の箇条書き・「チャプター」)。見出しの語は、今の画面の言語
    public func markdown(title: String) -> String {
        var lines: [String] = ["# " + Self.oneLine(title), ""]
        if !summary.isEmpty {
            lines.append("## " + L("Key points"))
            lines += summary.map { "- \(Self.oneLine($0.text)) (\(TimeFormat.short($0.time)))" }
            lines.append("")
        }
        if !chapters.isEmpty {
            lines.append("## " + L("Chapters"))
            for chapter in chapters {
                lines.append("")
                lines.append("### \(TimeFormat.short(chapter.time)) \(Self.oneLine(chapter.title))")
                lines += chapter.points.map { "- \(Self.oneLine($0.text)) (\(TimeFormat.short($0.time)))" }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    /// 改行を空白にした 1 行 (Markdown の形を崩さないように)
    static func oneLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).joined(separator: " ")
    }
}

/// 要約を作れなかった訳
public enum OutlineError: LocalizedError, Equatable, Sendable {
    /// 要約する文が無い
    case noText
    /// LLM の答えを、どのまとまりでも読めなかった
    case unreadable

    public var errorDescription: String? {
        switch self {
        case .noText: return L("There is no text to summarize.")
        case .unreadable: return L("The LLM’s answer could not be read, so no summary was made.")
        }
    }
}

/// 文字起こしから、Mac の中の LLM で、話題ごとの見出しと要点 (チャプター) と、全体の要点を作る。
/// 考え方は監査と同じ: 答えの形を文法で縛り、機械で確かめ、外れた物は捨てる。
/// どの見出し・要点にも元の行の番号を書かせ、その行が話題の範囲に無い要点は使わない (根拠を示せない要点は出さない)
public enum Outliner {
    /// 1 つのまとまりの行の数と、重さ (トークン) の上限
    public static let maxLinesPerChunk = 20
    public static let maxTokensPerChunk = 700
    /// 話題の最小の行の数 (これより短い話題は、前の話題にまとめる)
    static let minimumTopicLines = 3
    /// 話題ごとの要点の数の上限
    static let pointsPerTopic = 2

    /// チャプターの密度の段 (録音全体の行の数で決める)。長い録音ほど、まとまりごとの話題を減らす
    /// (2 時間の録音で、チャプターが何百にもならないように)。
    /// 短い録音 (shortRecordingLines 行まで): まとまりごとに、行の数 ÷ 5 の切り上げ (1〜4)。
    /// 中くらい (mediumRecordingLines 行まで): まとまりごとに 2 つまで。それより長い録音: まとまりごとに 1 つ
    static let shortRecordingLines = 240
    static let mediumRecordingLines = 800
    static let topicsPerChunkShort = 4
    static let topicsPerChunkMedium = 2
    static let topicsPerChunkLong = 1

    /// 短い録音で、話題を 2 つ以上にするまとまりの行の数。話は、ふつう 7 行ほどで話題が変わるので、20 行のまとまりが
    /// 話題 1 つだけという事は少ない。それなのに LLM は、話題を 1 つ書くと止まる事が在った (round 2 の測りで、
    /// 2 つ目のまとまりが、前の話題の続きを 1 つ書いて終わり、28・33 行目などの境目を落とした)
    static let minLinesForTwoTopics = 12

    /// 1 つのまとまりの話題の数の下限: 短い録音で、minLinesForTwoTopics 行以上のまとまりは 2。ほかは 1。
    /// 無理に分けた 1〜2 行の話題は、読んだ後の mergeShortTopics で前の話題にまとまる
    static func minTopics(lines: Int, totalLines: Int) -> Int {
        totalLines <= shortRecordingLines && lines >= minLinesForTwoTopics ? 2 : 1
    }

    /// 1 つのまとまりの話題の数の上限。lines はまとまりの行の数、totalLines は録音全体の行の数
    static func maxTopics(lines: Int, totalLines: Int) -> Int {
        let byLength = max(1, min(topicsPerChunkShort, (lines + 4) / 5))
        if totalLines <= shortRecordingLines { return byLength }
        if totalLines <= mediumRecordingLines { return min(topicsPerChunkMedium, byLength) }
        return topicsPerChunkLong
    }

    // MARK: 指示文 (LLM への指示文。訳さない)

    static func topicSystemPrompt(languageName: String, maxTopics: Int, minTopics: Int = 1) -> String {
        let count: String
        if maxTopics == 1 {
            count = "This part gets one topic. It may start after line 1 only if the first lines continue the previous topic."
        } else if minTopics >= 2 {
            count = "A topic covers several lines; this part has two to \(maxTopics) topics."
        } else {
            count = "A topic covers several lines; this part has at most \(maxTopics) topics."
        }
        return """
        You make an outline of a speech transcript. Each numbered line is one segment of the recording, in order. \
        Split the lines into topics. For each topic, write one line with the number of the first line of the topic \
        and a short title of a few words. \
        Then write one or two key points that are said in that topic, each followed by the number of the line that says it. \
        Write the titles and the key points in \(languageName). Use only what the lines say; do not add anything. \
        \(count)
        Format:
        [first line number] title
        - key point [line number]
        End with END.
        """
    }

    static func linesBlock(_ lines: [String]) -> String {
        "Lines:\n" + lines.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
    }

    /// 問いの最後の 1 行 (書く言語)。行の後ろに置くと、元の言語に引かれにくい
    static func languageLine(_ languageName: String) -> String {
        "Write the titles and the key points in \(languageName)."
    }

    /// まとまりの問い。previousTitle は、前のまとまりの最後の見出し (2 つ目からのまとまり)
    static func topicUserPrompt(lines: [String], previousTitle: String?, languageName: String) -> String {
        var text = ""
        if let previousTitle {
            text += "The part before this one ended with the topic: \"\(previousTitle)\". "
                + "If the first lines continue that topic, start your first topic where the next topic begins.\n\n"
        }
        return text + linesBlock(lines) + "\n\n" + languageLine(languageName)
    }

    /// 手本のやりとり (8 行の短い英語の話と、その答え)
    static let example = LLMExample(
        user: linesBlock([
            "Good morning, everyone, and welcome to the garden club.",
            "Today we will talk about two things.",
            "First, watering in summer.",
            "Water your plants early in the morning, before it gets hot.",
            "Plants in pots need water every day.",
            "Next, our trip in May.",
            "We will visit the rose garden in the city park.",
            "The bus leaves the station at nine."
        ]) + "\n\n" + languageLine("English"),
        assistant: """
        [1] Watering in summer
        - Water plants early in the morning, before it gets hot [4]
        - Plants in pots need water every day [5]
        [6] Trip to the rose garden in May
        - The club will visit the rose garden in the city park [7]
        - The bus leaves the station at nine [8]
        END

        """)

    static func summarySystemPrompt(languageName: String) -> String {
        "You write the main points of a recording from its outline. Write one short sentence for each of the most important topics, "
            + "at most five, in \(languageName). After each sentence, write the number of its topic, like \"- sentence [2]\". "
            + "Use only what the outline says. Do not repeat a topic; give the topics in order."
    }

    /// 全体の要点を聞く時の、チャプターの一覧の文。full は見出しと要点、そうでなければ見出しだけ。
    /// chapters は送るチャプター (番号は 1 から振り直す)
    static func summaryUserPrompt(_ chapters: [Outline.Chapter], full: Bool = true) -> String {
        "Outline:\n" + chapters.enumerated().map { index, chapter in
            let points = full ? chapter.points.map(\.text).joined(separator: "; ") : ""
            return "[\(index + 1)] \(chapter.title)" + (points.isEmpty ? "" : ": " + points)
        }.joined(separator: "\n")
    }

    /// 全体の要点を聞く時に送るチャプターの数の上限 (文法の大きさと、答えを縛る重さを抑える)
    static let maxSummaryInputChapters = 40
    /// 全体の要点の行の数の上限
    static let maxSummaryLines = 5

    /// 全体の要点を聞く時の入力: 問いの文と、問いの中の番号 (1 から) が指すチャプターの位置 (0 から) の対応
    struct SummaryInput: Equatable {
        var prompt: String
        var chapterIndices: [Int]
    }

    /// 全体の要点を聞く時の入力を決める。fits は、問いの文が呼び出しの重さに収まるか。
    /// まず、全部のチャプターを見出しと要点で。収まらなければ見出しだけ。それも収まらなければ、k 個おきのチャプター
    /// (k を 2, 3, … と増やす)。送るチャプターは maxSummaryInputChapters まで (多い時は、はじめから k 個おき)。
    /// 何も収まらない時は nil
    static func summaryInput(_ chapters: [Outline.Chapter], fits: (String) -> Bool) -> SummaryInput? {
        guard !chapters.isEmpty else { return nil }
        let firstStep = max(1, (chapters.count + maxSummaryInputChapters - 1) / maxSummaryInputChapters)
        for step in firstStep...chapters.count {
            let indices = Array(stride(from: 0, to: chapters.count, by: step))
            let picked = indices.map { chapters[$0] }
            if step == firstStep {
                let full = summaryUserPrompt(picked, full: true)
                if fits(full) { return SummaryInput(prompt: full, chapterIndices: indices) }
            }
            let titles = summaryUserPrompt(picked, full: false)
            if fits(titles) { return SummaryInput(prompt: titles, chapterIndices: indices) }
        }
        return nil
    }

    /// 全体の要点が読めなかった時の代わり: チャプターを、全体から均等に (はじめの 5 つでなく) 5 つまで選び、
    /// それぞれの 1 つ目の要点 (無ければ見出し) を、そのチャプターの始まりの区間で
    static func fallbackSummary(_ chapters: [Outline.Chapter]) -> [Outline.Point] {
        let count = min(maxSummaryLines, chapters.count)
        guard count > 0 else { return [] }
        let indices = (0..<count).map { $0 * chapters.count / count }
        return indices.map { index in
            let chapter = chapters[index]
            return Outline.Point(text: chapter.points.first?.text ?? chapter.title, source: chapter.start, time: chapter.time)
        }
    }

    // MARK: 文法

    /// 見出し・要点の文の字 (`[`・`]`・改行を含まない)
    static let textCharacter = "[^\\x5B\\x5D\\r\\n]"

    /// 番号 from〜to のどれか
    private static func numberRule(_ name: String, from: Int, to: Int) -> String {
        "\(name) ::= " + (from...to).map { GBNF.literal(String($0)) }.joined(separator: " | ")
    }

    /// まとまりの答えの文法: 話題 (`[k] 見出し` と、要点 1〜2 行 `- 要点 [m]`) を、始まりの番号の小さい順に 1〜maxTopics 個、
    /// 最後に `END`。要点の番号は、その話題の始まり (k) から行の数までのどれか
    /// (話題の終わりは、次の話題が決まるまで分からないので、そこは読んだ後に機械で見る)。
    /// 番号の順と数を同時に縛るため、「k 行目から先で、あと c 個まで」の規則 g_k_c を、行と数の組ごとに作る
    /// minTopics が 2 の時は、「k 行目から先で、2 つ以上 c 個まで」の規則 h_k_c から始める (1 つ書いて終わる答えを許さない)
    public static func topicGrammar(lines count: Int, maxTopics: Int, minTopics: Int = 1) -> String {
        precondition(count > 0 && maxTopics > 0)
        let atLeastTwo = minTopics >= 2 && count >= 2 && maxTopics >= 2
        var rules: [String] = []
        func g(_ k: Int, _ c: Int) -> String { "g\(k)x\(c)" }
        func h(_ k: Int, _ c: Int) -> String { "h\(k)x\(c)" }
        rules.append("root ::= \(atLeastTwo ? h(1, maxTopics) : g(1, maxTopics)) \(GBNF.literal("END\n"))")
        if atLeastTwo {
            // h_k_c: k 行目で始まる話題を置き、その先に 1 つ以上 (g) 続ける か、k 行目を飛ばす (残りの行が 2 つ以上ある時だけ)
            for k in 1..<count {
                for c in 2...maxTopics {
                    var rule = "t\(k) \(g(k + 1, c - 1))"
                    if k + 1 < count { rule += " | \(h(k + 1, c))" }
                    rules.append("\(h(k, c)) ::= \(rule)")
                }
            }
        }
        for k in 1...count {
            for c in 1...maxTopics {
                // k 行目で始まる話題を置き、その先へ続ける (続きは無くてもよい) か、k 行目を飛ばす
                var take = "t\(k)"
                if k < count && c > 1 { take += " \(g(k + 1, c - 1))?" }
                let rule = k < count ? "\(take) | \(g(k + 1, c))" : take
                rules.append("\(g(k, c)) ::= \(rule)")
            }
        }
        for k in 1...count {
            rules.append("t\(k) ::= \(GBNF.literal("[\(k)] ")) title \(GBNF.literal("\n")) p\(k) p\(k)?")
            rules.append("p\(k) ::= \(GBNF.literal("- ")) point \(GBNF.literal(" [")) n\(k) \(GBNF.literal("]\n"))")
            rules.append(numberRule("n\(k)", from: k, to: count))
        }
        rules.append("title ::= \(textCharacter){2,80}")
        rules.append("point ::= \(textCharacter){4,120}")
        return rules.joined(separator: "\n")
    }

    /// 全体の要点の答えの文法: `- 文 [番号]` を 1〜min(5, topics) 行と、`END`。番号は 1〜topics で、行ごとに大きくなる
    /// (どのチャプターも 1 度まで)。番号の順と行の数を同時に縛るため、「番号 k から先で、あと c 行まで」の規則 s_k_c を作り、
    /// 文の後ろの番号の所で分かれる (文を書く間は、分かれない)
    public static func summaryGrammar(topics: Int) -> String {
        precondition(topics > 0)
        let most = min(maxSummaryLines, topics)
        func s(_ k: Int, _ c: Int) -> String { "s\(k)x\(c)" }
        var rules = ["root ::= \(s(1, most)) \(GBNF.literal("END\n"))"]
        for k in 1...topics {
            for c in 1...most {
                let choices = (k...topics).map { j -> String in
                    var item = GBNF.literal("\(j)]\n")
                    if j < topics && c > 1 { item += " \(s(j + 1, c - 1))?" }
                    return item
                }
                rules.append("\(s(k, c)) ::= \(GBNF.literal("- ")) sentence \(GBNF.literal(" [")) ( " + choices.joined(separator: " | ") + " )")
            }
        }
        rules.append("sentence ::= \(textCharacter){4,160}")
        return rules.joined(separator: "\n")
    }

    // MARK: 答えを読む

    /// 要点 1 つ (文と、それを言っている行の番号か位置)
    struct PointRef: Equatable {
        var text: String
        var line: Int
    }

    /// 話題 1 つ。読んだ直後は、番号がまとまりの中の 1 始まり。まとめた後は、録音の中の行の位置 (0 始まり)
    struct RawTopic: Equatable {
        var start: Int
        var title: String
        var points: [PointRef]
    }

    /// 答えを、最後の空でない行が「END」か (書き切ったか)
    static func isComplete(_ output: String) -> Bool {
        Auditor.isComplete(output)
    }

    /// 書き切った行から、話題を読む (形の合わない行は飛ばす。話題の前の要点は使わない)
    static func parseTopics(_ output: String) -> [RawTopic] {
        var topics: [RawTopic] = []
        for raw in completeLines(of: output) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("["), let close = line.firstIndex(of: "]"),
               let n = Int(line[line.index(after: line.startIndex)..<close]) {
                let title = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
                topics.append(RawTopic(start: n, title: title, points: []))
            } else if line.hasPrefix("-"), let point = parsePoint(line), !topics.isEmpty {
                topics[topics.count - 1].points.append(point)
            }
        }
        return topics
    }

    /// `- 文 [番号]` を読む
    static func parsePoint(_ line: String) -> PointRef? {
        let body = line.dropFirst().trimmingCharacters(in: .whitespaces)
        guard body.hasSuffix("]"), let open = body.lastIndex(of: "["),
              let n = Int(body[body.index(after: open)..<body.index(before: body.endIndex)]) else { return nil }
        let text = body[..<open].trimmingCharacters(in: .whitespaces)
        return PointRef(text: text, line: n)
    }

    /// 文として使えるか (空・記号だけの文は使わない)
    static func isUsable(_ text: String) -> Bool {
        Script.hasLetters(text) || text.unicodeScalars.contains { CharacterSet.decimalDigits.contains($0) }
    }

    /// まとまり 1 つの話題を、機械で確かめて直す (番号は、まとまりの中の 1 始まり。行の数 count)。
    /// 始まりの番号の順に並べ、同じ番号の 2 つ目からと、範囲の外の番号の話題を捨てる。見出しが空・記号だけの話題も捨てる。
    /// 要点は、その話題の範囲 (始まり〜次の話題の手前) に在る行を示している物だけ、2 つまで残す。
    /// firstAtLineOne の時は、1 つ目の話題の始まりを 1 行目にする (録音の始めのまとまり)
    static func checkedTopics(_ raw: [RawTopic], count: Int, firstAtLineOne: Bool) -> [RawTopic] {
        var topics: [RawTopic] = []
        for topic in raw.enumerated().sorted(by: { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }).map(\.element) {
            guard (1...count).contains(topic.start) else { continue }
            if let last = topics.last, topic.start <= last.start { continue }
            var cleaned = topic
            cleaned.title = Outline.oneLine(topic.title).trimmingCharacters(in: .whitespaces)
            guard isUsable(cleaned.title) else { continue }
            topics.append(cleaned)
        }
        if firstAtLineOne, !topics.isEmpty { topics[0].start = 1 }
        for i in topics.indices {
            let end = i + 1 < topics.count ? topics[i + 1].start - 1 : count
            let range = topics[i].start...max(topics[i].start, end)
            var kept: [PointRef] = []
            for point in topics[i].points where range.contains(point.line) {
                let text = Outline.oneLine(point.text).trimmingCharacters(in: .whitespaces)
                guard isUsable(text), !kept.contains(where: { $0.text == text }), kept.count < pointsPerTopic else { continue }
                kept.append(PointRef(text: text, line: point.line))
            }
            topics[i].points = kept
        }
        return topics
    }

    /// 話題 (録音の中の行の位置 start と、要点の行の位置) の一覧で、minimumTopicLines 行に満たない話題を、前の話題にまとめる
    /// (要点は前の話題に足し、2 つまで)。1 つ目の話題は、前が無いので、そのまま
    static func mergeShortTopics(_ topics: [RawTopic], totalLines: Int) -> [RawTopic] {
        var merged: [RawTopic] = []
        for (i, topic) in topics.enumerated() {
            let end = i + 1 < topics.count ? topics[i + 1].start : totalLines
            if end - topic.start < minimumTopicLines, !merged.isEmpty {
                for point in topic.points where merged[merged.count - 1].points.count < pointsPerTopic
                    && !merged[merged.count - 1].points.contains(where: { $0.text == point.text }) {
                    merged[merged.count - 1].points.append(point)
                }
                continue
            }
            merged.append(topic)
        }
        return merged
    }

    /// 全体の要点の答えを読む (書き切った行から。番号が 1〜topics で、前の行の番号より大きい行だけ、文として使える物だけ、
    /// maxSummaryLines 行まで)
    static func parseSummary(_ output: String, topics: Int) -> [PointRef] {
        var found: [PointRef] = []
        for raw in completeLines(of: output) where found.count < maxSummaryLines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("-"), let point = parsePoint(line), (1...topics).contains(point.line),
                  point.line > (found.last?.line ?? 0) else { continue }
            let text = Outline.oneLine(point.text).trimmingCharacters(in: .whitespaces)
            guard isUsable(text) else { continue }
            found.append(PointRef(text: text, line: point.line))
        }
        return found
    }

    // MARK: まとまりのつなぎ目

    /// つなぎ目で「同じ話題」と見る、見出しの違いの上限 (長い方の見出しの比較用キーの長さに対する、編集距離の割合)
    static let sameTopicDistanceRatio = 0.2

    /// 2 つの見出しが、同じか、ほとんど同じか (比較用キー (大文字小文字・全角半角・空白・句読点をそろえた物) が同じか、
    /// 編集距離が、長い方のキーの sameTopicDistanceRatio 以下)。ただし、数字が違えば別の話題 (「Part 1」と「Part 2」、
    /// 「第一部」と「第二部」は 1 字違いだが、別の話題。漢数字も数字として見る)
    static func isSameTopic(_ a: String, _ b: String) -> Bool {
        let x = TextSimilarity.key(a)
        let y = TextSimilarity.key(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y { return true }
        let numerals: (Character) -> Bool = { $0.isNumber || "〇一二三四五六七八九十百千万".contains($0) } // l10n: keep (画面の文でなく、比べる字の一覧)
        guard x.filter(numerals) == y.filter(numerals) else { return false }
        let longer = max(x.count, y.count)
        let limit = Int((Double(longer) * sameTopicDistanceRatio).rounded(.down))
        guard limit > 0 else { return false }
        return TextSimilarity.distance(Array(x), Array(y), atMost: limit) != nil
    }

    /// 2 つ目からのまとまりの話題 (録音の中の行の位置) を、それまでの話題につなぐ。まとまりの 1 つ目の話題の見出しが、
    /// 前のまとまりの最後の話題と同じ (ほとんど同じ) なら、新しいチャプターにしない: その始まりを捨て、要点を前の話題に渡す
    /// (前の話題の範囲が、その話題の終わりまで伸びるので、要点は範囲の中のまま。要点は行の順に pointsPerTopic + 1 まで)。
    /// まとまりの中の話題どうしは、まとめない (LLM が分けて書いた話題)
    static func joinChunk(_ new: [RawTopic], to topics: [RawTopic]) -> [RawTopic] {
        guard let first = new.first, let last = topics.last, isSameTopic(first.title, last.title) else { return topics + new }
        var joined = topics
        var points = last.points
        for point in first.points where !points.contains(where: { $0.text == point.text }) {
            points.append(point)
        }
        joined[joined.count - 1].points = Array(points.sorted { $0.line < $1.line }.prefix(pointsPerTopic + 1))
        return joined + new.dropFirst()
    }

    // MARK: 作る

    /// 要約を作る。outputLanguage は書く言語 (訳す先の言語の設定)。modelName は記録に残す名前。
    /// onProgress には (済んだまとまり, まとまりの数) を渡す。onUnread には、答えを読めなかったまとまりの数
    /// (全体の要点の答えを読めなかった時も 1 つ数える) を、終わる前に 1 度だけ渡す。
    /// どのまとまりも読めなかった時は `OutlineError.unreadable`、文が無い時は `OutlineError.noText` を投げる。
    /// 中止 (`LLMError.cancelled`) と LLM の失敗は、そのまま投げる
    public static func outline(segments: [TranscriptSegment], outputLanguage: String, modelName: String,
                               generator: any TextGenerating, shouldCancel: () -> Bool,
                               onProgress: (_ done: Int, _ total: Int) -> Void = { _, _ in },
                               onUnread: (Int) -> Void = { _ in },
                               date: Date = Date()) throws -> Outline {
        let language = TranslationTarget.normalized(outputLanguage)
        let languageName = TranslationTarget.englishName(for: language)
        // 要約する行: 文字の在る区間 (記号だけの区間は除く)。改行は空白にする
        let spoken = segments.filter { !TextSimilarity.key($0.text).isEmpty }
        guard !spoken.isEmpty else { throw OutlineError.noText }
        let lines = spoken.map { Outline.oneLine($0.text).trimmingCharacters(in: .whitespaces) }
        let chunks = LLMChunker.chunks(Array(lines.indices), cost: { generator.tokenCount(lines[$0]) + 4 },
                                       maxLines: maxLinesPerChunk, maxCost: maxTokensPerChunk)
        var unread = 0
        var read = 0
        // 録音の中の行の位置で持つ話題
        var topics: [RawTopic] = []
        onProgress(0, chunks.count)
        for (done, chunk) in chunks.enumerated() {
            if shouldCancel() { throw LLMError.cancelled }
            let chunkLines = chunk.map { lines[$0] }
            let user = topicUserPrompt(lines: chunkLines, previousTitle: topics.last?.title, languageName: languageName)
            let most = maxTopics(lines: chunk.count, totalLines: lines.count)
            let least = minTopics(lines: chunk.count, totalLines: lines.count)
            let system = topicSystemPrompt(languageName: languageName, maxTopics: most, minTopics: least)
            let promptTokens = generator.tokenCount(system) + generator.tokenCount(user)
                + generator.tokenCount(example.user) + generator.tokenCount(example.assistant) + 48
            // 答え: 話題ごとに、見出し (80 字まで) と要点 2 つ (120 字まで)
            let budget = min(generator.contextLength - promptTokens - 8, 32 + most * 360)
            guard budget > 64 else {
                throw LLMError.promptTooLong(tokens: promptTokens, limit: generator.contextLength)
            }
            let output = try generator.generate(
                LLMPrompt(system: system, user: user, grammar: topicGrammar(lines: chunk.count, maxTopics: most, minTopics: least),
                          maxTokens: budget, maxLineBytes: 600, examples: [example]),
                shouldCancel: shouldCancel)
            if shouldCancel() { throw LLMError.cancelled }
            // 書き切っていない答え・話題が 1 つも読めない答え: このまとまりは話題なし (前の話題の続き)。
            // 2 つ目からのまとまりは、1 つ目の話題が 1 行目より後で始まってよい (その前の行は、前のまとまりの最後のチャプターの続き。
            // チャプターの範囲は、始まりから次のチャプターの手前までなので、作りからそうなる)
            let checked = isComplete(output)
                ? checkedTopics(parseTopics(output), count: chunk.count, firstAtLineOne: topics.isEmpty && done == 0)
                : []
            if checked.isEmpty {
                unread += 1
            } else {
                read += 1
                let placed = checked.map { topic in
                    RawTopic(start: chunk[topic.start - 1], title: topic.title,
                             points: topic.points.map { PointRef(text: $0.text, line: chunk[$0.line - 1]) })
                }
                // つなぎ目: 前のまとまりの最後の話題の続きを、新しいチャプターにしない
                topics = joinChunk(placed, to: topics)
            }
            onProgress(done + 1, chunks.count)
        }
        guard read > 0, !topics.isEmpty else {
            onUnread(unread)
            throw OutlineError.unreadable
        }
        // 録音の始めのまとまりを読めなかった時も、1 つ目の話題は録音の始めから
        topics[0].start = 0
        topics = mergeShortTopics(topics, totalLines: lines.count)
        let chapters = topics.map { topic in
            Outline.Chapter(title: topic.title, start: spoken[topic.start].id, time: spoken[topic.start].start,
                            points: topic.points.map {
                                Outline.Point(text: $0.text, source: spoken[$0.line].id, time: spoken[$0.line].start)
                            })
        }
        // 全体の要点: どれも、チャプター 1 つの物 (元の区間は、そのチャプターの始まり。行 1 つの根拠は示さない)
        let summary: [Outline.Point]
        if chapters.count >= 2 {
            if shouldCancel() { throw LLMError.cancelled }
            let system = summarySystemPrompt(languageName: languageName)
            let answerTokens = 32 + maxSummaryLines * 180
            let room = generator.contextLength - generator.tokenCount(system) - answerTokens - 48
            if let input = summaryInput(chapters, fits: { generator.tokenCount($0) <= room }) {
                let output = try generator.generate(
                    LLMPrompt(system: system, user: input.prompt,
                              grammar: summaryGrammar(topics: input.chapterIndices.count), maxTokens: answerTokens,
                              maxLineBytes: 700),
                    shouldCancel: shouldCancel)
                if shouldCancel() { throw LLMError.cancelled }
                let parsed = isComplete(output) ? parseSummary(output, topics: input.chapterIndices.count) : []
                if parsed.isEmpty {
                    unread += 1
                    summary = fallbackSummary(chapters)
                } else {
                    summary = parsed.map { item in
                        let chapter = chapters[input.chapterIndices[item.line - 1]]
                        return Outline.Point(text: item.text, source: chapter.start, time: chapter.time)
                    }
                }
            } else {
                // チャプターの一覧が、どうしても呼び出しに収まらない: 聞かずに代える
                summary = fallbackSummary(chapters)
            }
        } else {
            // 話題が 1 つ: 聞かずに、その話題の要点を全体の要点にする (元の区間は、そのチャプターの始まり)
            summary = (chapters.first?.points ?? []).map { point in
                Outline.Point(text: point.text, source: chapters[0].start, time: chapters[0].time)
            }
        }
        onUnread(unread)
        return Outline(language: language, model: modelName, date: date, summary: summary, chapters: chapters).clipped()
    }
}
