import Foundation

/// 文字起こしへの質問 1 つと、その答え。結果と一緒に保存する (版には入れない)。
/// 答えの要点には、どれも、それを言っている元の区間 (id と始まりの時刻) を持たせる (押すと、その行へ跳べる)。
/// 要点が 0 個の答えは「書かれていないようです」(見つからなかった)
public struct TranscriptAnswer: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// 根拠の区間 1 つ
    public struct Source: Codable, Sendable, Equatable, Hashable {
        /// 元の区間の id
        public var id: UUID
        /// 元の区間の始まり (秒)。区間がもう無い時に、近い行を探すのに使う
        public var time: TimeInterval

        public init(id: UUID, time: TimeInterval) {
            self.id = id
            self.time = time
        }
    }

    /// 答えの要点 1 つ (文と、根拠の区間)
    public struct Point: Codable, Sendable, Equatable, Hashable {
        public var text: String
        public var sources: [Source]

        public init(text: String, sources: [Source]) {
            self.text = text
            self.sources = sources
        }
    }

    public var id: UUID
    /// 利用者の質問 (整えた物)
    public var question: String
    /// 答えの要点。空なら「見つからなかった」
    public var points: [Point]
    /// 答えたモデルの名前
    public var model: String
    /// 答えた日時
    public var date: Date
    /// 読まなかった行の数 (LLM の答えを読めなかった行と、途中で止めた時に、まだ読んでいなかった行)
    public var unread: Int
    /// 利用者が途中で止めた答え (そこまでに見つかった要点だけ)。保存は true の時だけ書く (無ければ false と読む)
    public var partial: Bool

    public init(id: UUID = UUID(), question: String, points: [Point], model: String, date: Date, unread: Int = 0,
                partial: Bool = false) {
        self.id = id
        self.question = question
        self.points = points
        self.model = model
        self.date = date
        self.unread = unread
        self.partial = partial
    }

    private enum CodingKeys: String, CodingKey {
        case id, question, points, model, date, unread, partial
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        question = try c.decode(String.self, forKey: .question)
        points = try c.decode([Point].self, forKey: .points)
        model = try c.decode(String.self, forKey: .model)
        date = try c.decode(Date.self, forKey: .date)
        unread = try c.decode(Int.self, forKey: .unread)
        partial = try c.decodeIfPresent(Bool.self, forKey: .partial) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(question, forKey: .question)
        try c.encode(points, forKey: .points)
        try c.encode(model, forKey: .model)
        try c.encode(date, forKey: .date)
        try c.encode(unread, forKey: .unread)
        if partial { try c.encode(true, forKey: .partial) }
    }

    /// 答えが見つからなかったか
    public var isNotFound: Bool { points.isEmpty }

    // MARK: 長さ・数の上限 (保存ファイルを読む時にも掛ける)

    public static let maxQuestionLength = 500
    public static let maxPoints = 6
    public static let maxPointLength = 300
    public static let maxSourcesPerPoint = 4
    /// 結果 1 つに残す答えの数 (超えたら古い物から捨てる)
    public static let maxAnswers = 30

    /// 上限の長さ・数に切った物 (とても長い保存ファイルで、画面が止まらないように)
    public func clipped() -> TranscriptAnswer {
        var copy = self
        copy.question = TranscriptQA.tidyQuestion(question)
        copy.model = String(model.prefix(200))
        copy.unread = max(0, unread)
        copy.points = points.prefix(Self.maxPoints).map { point in
            Point(text: String(point.text.prefix(Self.maxPointLength)),
                  sources: Array(point.sources.prefix(Self.maxSourcesPerPoint)))
        }
        return copy
    }

    /// 答えの一覧を上限に切る (新しい方の maxAnswers 個。並びは古い順のまま)
    public static func clipped(_ list: [TranscriptAnswer]) -> [TranscriptAnswer] {
        list.suffix(maxAnswers).map { $0.clipped() }
    }

    /// 書き出し・コピーの Markdown の文 (題・質問ごとの見出し・要点の箇条書き。根拠の時刻は [mm:ss])。
    /// 見つからなかった答えは 1 行。決まった語は、今の画面の言語
    public static func markdown(title: String, answers: [TranscriptAnswer]) -> String {
        var lines: [String] = ["# " + Outline.oneLine(title), ""]
        for answer in answers {
            lines += answer.markdownLines()
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    /// 答え 1 つの Markdown の行 (見出し「## 質問」から)
    public func markdownLines() -> [String] {
        var lines = ["## " + Outline.oneLine(question)]
        if points.isEmpty {
            lines.append(L("The transcript does not seem to say."))
        } else {
            lines += points.map { point in
                let times = point.sources.map { "[\(TimeFormat.short($0.time))]" }.joined(separator: " ")
                return "- " + Outline.oneLine(point.text) + (times.isEmpty ? "" : " " + times)
            }
        }
        if let note = unreadNote {
            lines.append("_" + note + "_")
        }
        return lines
    }

    /// 読まなかった行の 1 行の知らせ (途中で止めた答えは、そう書く)。読まなかった行が無く、止めてもいなければ nil
    public var unreadNote: String? {
        if partial {
            return LPlural(unread, one: "This answer was stopped partway. Lines not read: %d.",
                           other: "This answer was stopped partway. Lines not read: %d.")
        }
        guard unread > 0 else { return nil }
        return LPlural(unread, one: "%d line could not be read.", other: "%d lines could not be read.")
    }
}

/// 質問に答えられなかった訳
public enum TranscriptQAError: LocalizedError, Equatable, Sendable {
    /// 質問が空
    case noQuestion
    /// 読む文が無い
    case noText
    /// LLM の答えを、どのまとまりでも読めなかった
    case unreadable

    public var errorDescription: String? {
        switch self {
        case .noQuestion: return L("Type a question.")
        case .noText: return L("There is no text to search for the answer.")
        case .unreadable: return L("The LLM’s answer could not be read, so there is no answer.")
        }
    }
}

/// 文字起こしへの質問に、Mac の中の LLM で答える。考え方は要約と同じ: 答えの形を文法で縛り、機械で確かめ、外れた物は捨てる。
/// 文字起こしを、行の番号つきのまとまりに分けて、まとまりごとに「この行だけを使って答える。答えが無ければ NONE」と聞く。
/// どの要点にも根拠の行の番号を書かせ、まとまりの外の番号の要点は使わない (根拠を示せない要点は出さない)。
/// まとまりが複数で、集めた要点が 7 つ以上の時だけ、もう 1 度聞いて 6 つまでにまとめる
public enum TranscriptQA {
    /// 1 つのまとまりの行の数と、重さ (トークン) の上限
    public static let maxLinesPerChunk = 120
    public static let maxTokensPerChunk = 2400
    /// まとまり 1 つの答えの要点の数の上限
    static let maxPointsPerChunk = 4
    /// 要点 1 つが示す行の番号の数の上限 (まとまりの答え・まとめの答え)
    static let maxLinesPerPoint = 2
    static let maxNotesPerPoint = 3
    /// まとまりの答え・まとめの答えに残すトークン
    static let answerTokens = 600
    static let combineAnswerTokens = 700
    /// 1 回の呼び出しの長さの目安 (要約と同じく 8192 で収まるように作る)
    static let maxContext = 8192

    // MARK: 質問と言語

    /// 質問を整える: 改行・制御文字を空白に、続く空白を 1 つに、前後の空白を除き、500 字までに切る
    public static func tidyQuestion(_ text: String) -> String {
        LibraryLabels.cleaned(text, limit: TranscriptAnswer.maxQuestionLength)
    }

    /// 質問の字から、答えを書く言語の英語の名前を決める。かな → 日本語、ハングル → 韓国語、タイ文字 → タイ語、
    /// キリル文字 → ロシア語、かなの無い漢字 → 中国語。ほか (ラテン文字など) は nil (指示文は「質問と同じ言語で」)
    public static func answerLanguageName(for question: String) -> String? {
        var han = false
        var cyrillic = false
        for scalar in question.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: return "Japanese"
            case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F: return "Korean"
            case 0x0E00...0x0E7F: return "Thai"
            case 0x0400...0x04FF: cyrillic = true
            case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF: han = true
            default: break
            }
        }
        if han { return "Chinese" }
        if cyrillic { return "Russian" }
        return nil
    }

    /// 問いの最後の 1 行 (書く言語)。行の後ろに置くと、元の言語に引かれにくい
    static func languageLine(_ languageName: String?) -> String {
        if let languageName { return "Write the points in \(languageName)." }
        return "Write the points in the same language as the question."
    }

    // MARK: 指示文 (LLM への指示文。訳さない)

    static let chunkSystemPrompt = """
    You answer a question about a transcript of a recording. Use only the numbered lines you are given; \
    each line is one segment of the recording, in order. \
    If the lines say something that answers the question, write one to four short points that answer it. \
    After each point, write the number of the line that says it, or two numbers if it comes from two lines, \
    like "- point [3]" or "- point [3, 4]". \
    If the lines do not answer the question, write only NONE. \
    Do not guess and do not add anything the lines do not say.
    Format:
    - point [line number]
    End with END.
    """

    static func linesBlock(_ lines: [String]) -> String {
        "Lines:\n" + lines.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
    }

    static func chunkUserPrompt(lines: [String], question: String, languageName: String?) -> String {
        linesBlock(lines) + "\n\nQuestion: " + question + "\n\n" + languageLine(languageName)
    }

    /// 手本のやりとり 2 組 (答えの在る物と、NONE の物)。手本は英語
    static let examples: [LLMExample] = {
        let lines = [
            "Good morning, everyone, and welcome to the garden club.",
            "Today we will talk about our trip in May.",
            "We will visit the rose garden in the city park.",
            "The bus leaves the station at nine.",
            "Please bring your own lunch and a hat.",
            "The trip costs ten dollars for members."
        ]
        return [
            LLMExample(user: chunkUserPrompt(lines: lines, question: "What should I bring on the trip?", languageName: "English"),
                       assistant: "- Your own lunch and a hat [5]\nEND\n"),
            LLMExample(user: chunkUserPrompt(lines: lines, question: "Who is the president of the club?", languageName: "English"),
                       assistant: "NONE\nEND\n")
        ]
    }()

    static let combineSystemPrompt = """
    You answer a question about a recording from numbered notes. Each note was taken from a different part of the recording. \
    Using only the notes, write the answer in at most six short points, in order. \
    Each point says one thing that its notes say. Notes that say the same thing become one point. \
    Do not join notes about different things into one point, and do not change what a note says. \
    After each point, write the numbers of the notes that say it (one to three), like "- point [2]" or "- point [2, 5]".
    End with END.
    """

    /// まとめの手本のやりとり (同じ事のメモは 1 つにし、違う事のメモは混ぜない)。手本は英語
    static let combineExample = LLMExample(
        user: combineUserPrompt(notes: [
            "Plants in pots need water every day",
            "Water plants early in the morning",
            "Do not pick the roses in the park",
            "Pot plants must be watered daily",
            "Bring a hat on the trip",
            "Keep dogs on a lead in the park",
            "Water early, before it gets hot"
        ], question: "What rules are given?", languageName: "English"),
        assistant: """
        - Plants in pots need water every day [1, 4]
        - Water plants early in the morning, before it gets hot [2, 7]
        - Do not pick the roses in the park [3]
        - Bring a hat on the trip [5]
        - Keep dogs on a lead in the park [6]
        END

        """)

    static func notesBlock(_ notes: [String]) -> String {
        "Notes:\n" + notes.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
    }

    static func combineUserPrompt(notes: [String], question: String, languageName: String?) -> String {
        notesBlock(notes) + "\n\nQuestion: " + question + "\n\n" + languageLine(languageName)
    }

    // MARK: 文法

    /// 番号 1〜count のどれか 1 つ (選ぶ 1 つの規則なので、行の数に比例する大きさ)
    static func numberRule(_ name: String, count: Int) -> String {
        "\(name) ::= " + (1...count).map { GBNF.literal(String($0)) }.joined(separator: " | ")
    }

    /// まとまりの答えの文法: `- 要点 [n]` か `- 要点 [n, m]` を 1〜4 行、または `NONE` の 1 行。最後に `END`。
    /// 番号は 1〜lines のどれか
    public static func chunkGrammar(lines count: Int) -> String {
        precondition(count > 0)
        let point = "p ::= \(GBNF.literal("- ")) text \(GBNF.literal(" [")) n (\(GBNF.literal(", ")) n)? \(GBNF.literal("]\n"))"
        return [
            "root ::= (p p? p? p? | \(GBNF.literal("NONE\n"))) \(GBNF.literal("END\n"))",
            point,
            numberRule("n", count: count),
            "text ::= \(Outliner.textCharacter){2,240}"
        ].joined(separator: "\n")
    }

    /// まとめの答えの文法: `- 要点 [k]`〜`- 要点 [k, l, m]` を 1〜maxPoints 行 (質問は 6、議事録の区切りは 12) と `END`。
    /// 番号は 1〜notes のどれか
    public static func combineGrammar(notes count: Int, maxPoints: Int = TranscriptAnswer.maxPoints) -> String {
        precondition(count > 0 && maxPoints > 0)
        let point = "p ::= \(GBNF.literal("- ")) text \(GBNF.literal(" [")) n (\(GBNF.literal(", ")) n)? "
            + "(\(GBNF.literal(", ")) n)? \(GBNF.literal("]\n"))"
        let points = (["p"] + Array(repeating: "p?", count: maxPoints - 1)).joined(separator: " ")
        return [
            "root ::= \(points) \(GBNF.literal("END\n"))",
            point,
            numberRule("n", count: count),
            "text ::= \(Outliner.textCharacter){2,240}"
        ].joined(separator: "\n")
    }

    // MARK: 答えを読む

    /// 読んだ要点 1 つ (文と、番号。番号は、まとまりの中の行か、まとめの時はメモの、1 始まり)
    struct RawPoint: Equatable {
        var text: String
        var numbers: [Int]
    }

    /// まとまりの答えの読み方: nil は書き切っていない答え (読めない)。空の配列は NONE (または使える要点が無い)
    static func parseAnswer(_ output: String, count: Int, maxNumbers: Int) -> [RawPoint]? {
        guard Auditor.isComplete(output) else { return nil }
        var points: [RawPoint] = []
        for raw in completeLines(of: output) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("-"), let point = parsePoint(line, count: count, maxNumbers: maxNumbers) else { continue }
            points.append(point)
        }
        return points
    }

    /// `- 文 [n]`・`- 文 [n, m]` を読む。範囲の外の番号は捨て、使える番号が無い・文が使えない時は nil
    static func parsePoint(_ line: String, count: Int, maxNumbers: Int) -> RawPoint? {
        let body = line.dropFirst().trimmingCharacters(in: .whitespaces)
        guard body.hasSuffix("]"), let open = body.lastIndex(of: "[") else { return nil }
        let inside = body[body.index(after: open)..<body.index(before: body.endIndex)]
        var numbers: [Int] = []
        for part in inside.split(separator: ",") {
            guard let n = Int(part.trimmingCharacters(in: .whitespaces)), (1...count).contains(n), !numbers.contains(n) else { continue }
            numbers.append(n)
        }
        numbers = Array(numbers.prefix(maxNumbers))
        let text = Outline.oneLine(String(body[..<open])).trimmingCharacters(in: .whitespaces)
        guard !numbers.isEmpty, Outliner.isUsable(text) else { return nil }
        return RawPoint(text: text, numbers: numbers)
    }

    /// 録音の中の行の位置 (0 始まり) で持つ要点
    struct Note: Equatable {
        var text: String
        var lines: [Int]
    }

    /// 同じ文 (比較用キーが同じ) の要点を 1 つにまとめる (根拠の行は合わせる。行の順。4 つまで)
    static func merged(_ notes: [Note]) -> [Note] {
        var out: [Note] = []
        var keys: [String] = []
        for note in notes {
            let key = TextSimilarity.key(note.text)
            if let i = keys.firstIndex(of: key) {
                out[i].lines = Array(Set(out[i].lines + note.lines)).sorted()
            } else {
                keys.append(key)
                out.append(note)
            }
        }
        return out.map { Note(text: $0.text, lines: Array(Set($0.lines).sorted().prefix(TranscriptAnswer.maxSourcesPerPoint))) }
    }

    /// まとめに送るメモを選ぶ。fits は、メモの一覧の文が呼び出しに収まるか。
    /// まず全部。収まらなければ、まとまりごとのメモを、どのまとまりからも同じ数まで (3, 2, 1 つ) に減らす。
    /// 1 つずつでも収まらなければ、まとまりを k 個おきに選ぶ。何も収まらない時は、はじめのメモ 1 つ
    static func notesForCombining(_ perChunk: [[Note]], fits: ([Note]) -> Bool) -> [Note] {
        let all = perChunk.flatMap { $0 }
        if fits(all) { return all }
        let most = perChunk.map(\.count).max() ?? 0
        if most > 1 {
            for each in stride(from: most - 1, through: 1, by: -1) {
                let picked = perChunk.flatMap { $0.prefix(each) }
                if fits(picked) { return picked }
            }
        }
        let nonEmpty = perChunk.filter { !$0.isEmpty }
        for step in 2...max(2, nonEmpty.count) {
            let picked = stride(from: 0, to: nonEmpty.count, by: step).compactMap { nonEmpty[$0].first }
            if fits(picked) { return picked }
        }
        return Array(all.prefix(1))
    }

    // MARK: 読む順

    /// まとまりを読む順 (まとまりの位置の並び)。質問と字の近い行の在るまとまりを先に読む。
    /// 点 = まとまりの中の行ごとの、質問との近さ (字の 3 つ組の重なり。行の原文と、訳が在れば訳の両方) の最大。
    /// 点が同じまとまりは、元の順。lineTexts[i] は、行 i の文 (原文と訳)
    public static func readingOrder(chunks: [[Int]], lineTexts: [[String]], question: String) -> [Int] {
        let questionGrams = MemoryExampleIndex.trigrams(TextSimilarity.key(question))
        guard !questionGrams.isEmpty else { return Array(chunks.indices) }
        func closeness(_ text: String) -> Double {
            let grams = MemoryExampleIndex.trigrams(TextSimilarity.key(text))
            guard !grams.isEmpty else { return 0 }
            let shared = MemoryExampleIndex.sharedCount(questionGrams, grams)
            return 2 * Double(shared) / Double(questionGrams.count + grams.count)
        }
        let scores = chunks.map { chunk in
            chunk.reduce(0.0) { best, line in lineTexts[line].reduce(best) { max($0, closeness($1)) } }
        }
        return chunks.indices.sorted { a, b in scores[a] != scores[b] ? scores[a] > scores[b] : a < b }
    }

    /// 要点を、文字起こしの順 (根拠のいちばん前の行の順。同じなら元の順) に並べる
    static func inTranscriptOrder(_ notes: [Note]) -> [Note] {
        notes.enumerated().sorted { a, b in
            let x = a.element.lines.first ?? 0, y = b.element.lines.first ?? 0
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
    }

    // MARK: 答える

    /// 質問に答える。question は利用者の文 (整えてから使う)。modelName は記録に残す名前。
    /// まとまりは、質問と字の近い物から読む (`readingOrder`)。答えの要点の並びは、文字起こしの順。
    /// onProgress には (済んだ呼び出し, 呼び出しの数) を渡す (まとめを聞く時は、数を 1 つ足す)。
    /// onFound には、まとまりを 1 つ読むたびに、そこまでに見つかった要点を、文字起こしの順で渡す。
    /// shouldFinishEarly が true になると (利用者の「止める」)、読み終えたまとまりまでで答えを作る
    /// (`partial`。まとめは聞かず、7 つ以上なら均等に 6 つ。生成の最中なら、その生成を取り消す)。要点が 0 なら `LLMError.cancelled`。
    /// 質問が空なら `.noQuestion`、文が無ければ `.noText`、どのまとまりの答えも読めなければ `.unreadable` を投げる。
    /// 中止 (`shouldCancel` → `LLMError.cancelled`) と LLM の失敗は、そのまま投げる。
    /// answerLanguage は、答えの言語の英語の名前 ("English" など)。nil なら、質問の字から見立てる (今まで通り)
    public static func ask(question: String, segments: [TranscriptSegment], modelName: String,
                           generator: any TextGenerating, shouldCancel: () -> Bool,
                           shouldFinishEarly: () -> Bool = { false },
                           onProgress: (_ done: Int, _ total: Int) -> Void = { _, _ in },
                           onFound: ([TranscriptAnswer.Point]) -> Void = { _ in },
                           answerLanguage: String? = nil,
                           date: Date = Date()) throws -> TranscriptAnswer {
        let question = tidyQuestion(question)
        guard !question.isEmpty else { throw TranscriptQAError.noQuestion }
        let (spoken, lines) = readableLines(segments)
        guard !spoken.isEmpty else { throw TranscriptQAError.noText }
        let chunks = lineChunks(lines, generator: generator)
        let order = readingOrder(chunks: chunks, lineTexts: spoken.map { [$0.text] + ($0.translation.map { [$0] } ?? []) },
                                 question: question)
        // 答えの言語: 呼ぶ側が名前で渡した時はそれ (チャットでは利用者の発言の言語)。無ければ質問の字から見立てる
        let languageName = answerLanguage ?? answerLanguageName(for: question)
        let context = min(generator.contextLength, maxContext)
        let exampleTokens = examples.reduce(0) { $0 + generator.tokenCount($1.user) + generator.tokenCount($1.assistant) }
        let systemTokens = generator.tokenCount(chunkSystemPrompt)
        // 生成の最中の「止める」も、生成を取り消す
        let stopGenerating = { shouldCancel() || shouldFinishEarly() }

        func point(_ note: Note) -> TranscriptAnswer.Point {
            TranscriptAnswer.Point(text: note.text, sources: note.lines.map {
                TranscriptAnswer.Source(id: spoken[$0].id, time: spoken[$0].start)
            })
        }
        var total = chunks.count
        var unread = 0
        var read = 0
        var readLines = 0
        // まとまりごとの要点 (元のまとまりの位置で持つ。読んでいない・読めなかったまとまりは nil)
        var perChunk: [[Note]?] = Array(repeating: nil, count: chunks.count)
        func found() -> [Note] { inTranscriptOrder(merged(perChunk.compactMap { $0 }.flatMap { $0 })) }
        /// 途中で止めた時の答え (要点が無ければ、取り消しと同じ)
        func stoppedAnswer() throws -> TranscriptAnswer {
            let notes = found()
            guard !notes.isEmpty else { throw LLMError.cancelled }
            let picked = evenly(notes, count: TranscriptAnswer.maxPoints)
            return TranscriptAnswer(question: question, points: picked.map(point), model: modelName, date: date,
                                    unread: lines.count - readLines + unread, partial: true).clipped()
        }
        onProgress(0, total)
        for (done, index) in order.enumerated() {
            if shouldCancel() { throw LLMError.cancelled }
            if shouldFinishEarly() { return try stoppedAnswer() }
            let chunk = chunks[index]
            let user = chunkUserPrompt(lines: chunk.map { lines[$0] }, question: question, languageName: languageName)
            let promptTokens = systemTokens + generator.tokenCount(user) + exampleTokens + 48
            guard context - promptTokens - 8 >= answerTokens else {
                throw LLMError.promptTooLong(tokens: promptTokens + answerTokens, limit: context)
            }
            let output: String
            do {
                output = try generator.generate(
                    LLMPrompt(system: chunkSystemPrompt, user: user, grammar: chunkGrammar(lines: chunk.count),
                              maxTokens: answerTokens, maxLineBytes: 800, examples: examples),
                    shouldCancel: stopGenerating)
            } catch LLMError.cancelled where !shouldCancel() && shouldFinishEarly() {
                return try stoppedAnswer()
            }
            if shouldCancel() { throw LLMError.cancelled }
            // 生成の間に「止める」: このまとまりの答えは使わない (読み終えたまとまりまで)
            if shouldFinishEarly() { return try stoppedAnswer() }
            readLines += chunk.count
            if let points = parseAnswer(output, count: chunk.count, maxNumbers: maxLinesPerPoint) {
                read += 1
                let notes = points.prefix(maxPointsPerChunk).map { Note(text: $0.text, lines: $0.numbers.map { chunk[$0 - 1] }) }
                perChunk[index] = merged(Array(notes))
            } else {
                unread += chunk.count
            }
            onProgress(done + 1, total)
            onFound(found().map(point))
        }
        guard read > 0 else { throw TranscriptQAError.unreadable }

        let notes = found()
        var answer: [Note]
        if notes.count <= TranscriptAnswer.maxPoints {
            // まとまりが 1 つ・集めた要点が 6 つまで: そのまま使う (まとめは聞かない。どれも NONE なら、見つからなかった)
            answer = notes
        } else {
            // 7 つ以上: メモに番号を振り、もう 1 度聞いて 6 つまでにまとめる (メモは文字起こしの順)
            if shouldCancel() { throw LLMError.cancelled }
            if shouldFinishEarly() { return try stoppedAnswer() }
            total += 1
            onProgress(chunks.count, total)
            let combineSystemTokens = generator.tokenCount(combineSystemPrompt)
                + generator.tokenCount(combineExample.user) + generator.tokenCount(combineExample.assistant)
            let room = context - combineSystemTokens - combineAnswerTokens - 48 - 8
            let picked = notesForCombining(perChunk.compactMap { $0 }.map { merged($0) }) { candidate in
                generator.tokenCount(combineUserPrompt(notes: candidate.map(\.text), question: question,
                                                       languageName: languageName)) <= room
            }
            let output: String
            do {
                output = try generator.generate(
                    LLMPrompt(system: combineSystemPrompt,
                              user: combineUserPrompt(notes: picked.map(\.text), question: question, languageName: languageName),
                              grammar: combineGrammar(notes: picked.count), maxTokens: combineAnswerTokens, maxLineBytes: 800,
                              examples: [combineExample]),
                    shouldCancel: stopGenerating)
            } catch LLMError.cancelled where !shouldCancel() && shouldFinishEarly() {
                return try stoppedAnswer()
            }
            if shouldCancel() { throw LLMError.cancelled }
            if shouldFinishEarly() { return try stoppedAnswer() }
            let parsed = parseAnswer(output, count: picked.count, maxNumbers: maxNotesPerPoint) ?? []
            let combined = parsed.map { point in
                Note(text: point.text, lines: point.numbers.flatMap { picked[$0 - 1].lines })
            }
            // まとめを読めなかった時は、メモを、全体から均等に 6 つ選んで使う (どの行も読んだので、読めなかった行には数えない)
            answer = combined.isEmpty ? evenly(notes, count: TranscriptAnswer.maxPoints) : merged(combined)
            onProgress(total, total)
        }
        let points = answer.prefix(TranscriptAnswer.maxPoints).map(point)
        return TranscriptAnswer(question: question, points: Array(points), model: modelName, date: date, unread: unread).clipped()
    }

    /// 読む行: 文字の在る区間 (記号だけの区間は除く) と、その 1 行の文 (改行は空白にする)。議事録 (MinutesMaker) も使う
    static func readableLines(_ segments: [TranscriptSegment]) -> (spoken: [TranscriptSegment], lines: [String]) {
        let spoken = segments.filter { !TextSimilarity.key($0.text).isEmpty }
        return (spoken, spoken.map { Outline.oneLine($0.text).trimmingCharacters(in: .whitespaces) })
    }

    /// 行を、まとまり (120 行・2400 トークンまで。行の位置の並び) に分ける。議事録 (MinutesMaker) も同じ分け方
    static func lineChunks(_ lines: [String], generator: any TextGenerating) -> [[Int]] {
        LLMChunker.chunks(Array(lines.indices), cost: { generator.tokenCount(lines[$0]) + 4 },
                          maxLines: maxLinesPerChunk, maxCost: maxTokensPerChunk)
    }

    /// 全体から均等に count 個を選ぶ (順は元のまま)
    static func evenly<T>(_ items: [T], count: Int) -> [T] {
        guard items.count > count, count > 0 else { return items }
        return (0..<count).map { items[$0 * items.count / count] }
    }
}
