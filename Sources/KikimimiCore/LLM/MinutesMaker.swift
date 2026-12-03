import Foundation

/// 議事録の型 (会議・インタビュー・講義)。型ごとに、区切り (決まった事・宿題 など) の並びを持つ
public enum MinutesTemplate: String, Codable, CaseIterable, Identifiable, Sendable {
    case meeting
    case interview
    case lecture

    public var id: String { rawValue }

    /// 区切り 1 つ。key は保存用 (英小文字)。name・guide は LLM への指示に使う英語 (訳さない)。letter は答えの行の頭の記号
    public struct Section: Equatable, Sendable {
        public let key: String
        public let name: String
        public let guide: String
        public let letter: String

        /// 画面・書き出しの見出し (今の画面の言語)
        public var title: String { MinutesTemplate.title(of: key) }
    }

    /// 区切りの並び (記号は A から順)
    public var sections: [Section] {
        switch self {
        case .meeting:
            return [
                Section(key: "decisions", name: "Decisions",
                        guide: "what the people clearly decided or agreed on. Facts, plans and announcements that nobody decided are not decisions.",
                        letter: "A"),
                Section(key: "actions", name: "Action items",
                        guide: "a task that a person will do: who, what, and by when. Write a name or a date only if the lines say it.",
                        letter: "B"),
                Section(key: "discussion", name: "Main points discussed",
                        guide: "the main things that were reported, proposed or talked about, including facts and plans.", letter: "C"),
                Section(key: "open", name: "Open questions",
                        guide: "questions that were left open: not decided yet, or left for a later meeting (\"let's talk about it next time\").",
                        letter: "D")
            ]
        case .interview:
            return [
                Section(key: "background", name: "Who and background",
                        guide: "who is speaking, and their work or background.", letter: "A"),
                Section(key: "statements", name: "Main statements", guide: "the main things the speaker says.", letter: "B"),
                Section(key: "quotes", name: "Notable quotes",
                        guide: "short words of the speaker, copied exactly from the line in quotation marks (do not translate them).",
                        letter: "C"),
                Section(key: "followUp", name: "To check later",
                        guide: "facts or numbers the speaker said they were not sure about. Leave it out if the speaker was sure.", letter: "D")
            ]
        case .lecture:
            return [
                Section(key: "topic", name: "Topic", guide: "what the lecture is about.", letter: "A"),
                Section(key: "keyPoints", name: "Key points", guide: "the main things that are taught.", letter: "B"),
                Section(key: "terms", name: "Terms and definitions",
                        guide: "a term and what it means, like \"term: meaning\".", letter: "C"),
                Section(key: "tasks", name: "Assignments and next time",
                        guide: "homework or things the listeners must prepare, and the plan for the next class. Rules and today's schedule are not assignments.",
                        letter: "D")
            ]
        }
    }

    /// 型の名前 (今の画面の言語)
    public var displayName: String {
        switch self {
        case .meeting: return L("Meeting")
        case .interview: return L("Interview")
        case .lecture: return L("Lecture")
        }
    }

    /// LLM への指示で使う、録音の種類の英語の名前 (訳さない)
    var kind: String {
        switch self {
        case .meeting: return "meeting"
        case .interview: return "interview"
        case .lecture: return "lecture"
        }
    }

    /// 区切りの見出し (今の画面の言語)。知らない鍵は、そのまま
    static func title(of key: String) -> String {
        switch key {
        case "decisions": return L("Decisions")
        case "actions": return L("Action items")
        case "discussion": return L("Main points discussed")
        case "open": return L("Open questions")
        case "background": return L("Who and background")
        case "statements": return L("Main statements")
        case "quotes": return L("Notable quotes")
        case "followUp": return L("To check later")
        case "topic": return L("Topic")
        case "keyPoints": return L("Key points")
        case "terms": return L("Terms and definitions")
        case "tasks": return L("Assignments and next time")
        default: return key
        }
    }
}

/// 議事録 (決まった形の、区切りごとの項目)。結果と一緒に保存する (版には入れない)。
/// どの項目にも、それを言っている元の区間 (id と始まりの時刻) を持たせる (押すと、その行へ跳べる)
public struct Minutes: Codable, Sendable, Equatable, Hashable {
    /// 区切り 1 つの項目 (鍵は MinutesTemplate.Section.key)
    public struct Section: Codable, Sendable, Equatable, Hashable {
        public var key: String
        public var items: [TranscriptAnswer.Point]

        public init(key: String, items: [TranscriptAnswer.Point]) {
            self.key = key
            self.items = items
        }
    }

    public var template: MinutesTemplate
    /// 書いた言語のコード (訳す先の言語の設定)
    public var language: String
    /// 作ったモデルの名前
    public var model: String
    /// 作った日時
    public var date: Date
    /// 区切りごとの項目 (型の区切りの順)
    public var sections: [Section]
    /// 読めなかった行の数 (LLM の答えを読めなかったまとまりの行)
    public var unread: Int

    public init(template: MinutesTemplate, language: String, model: String, date: Date, sections: [Section], unread: Int = 0) {
        self.template = template
        self.language = language
        self.model = model
        self.date = date
        self.sections = sections
        self.unread = unread
    }

    // MARK: 長さ・数の上限 (保存ファイルを読む時にも掛ける)

    public static let maxItemsPerSection = 12
    public static let maxItemLength = 300
    public static let maxSourcesPerItem = 4

    /// 上限の長さ・数に切った物。型に無い鍵の区切りは捨て、区切りは型の順に並べる (同じ鍵が 2 つ在れば、先の物)
    public func clipped() -> Minutes {
        var copy = self
        copy.language = String(language.prefix(16))
        copy.model = String(model.prefix(200))
        copy.unread = max(0, unread)
        copy.sections = template.sections.compactMap { known in
            guard let section = sections.first(where: { $0.key == known.key }) else { return nil }
            return Section(key: known.key, items: section.items.prefix(Self.maxItemsPerSection).map { item in
                TranscriptAnswer.Point(text: String(item.text.prefix(Self.maxItemLength)),
                                       sources: Array(item.sources.prefix(Self.maxSourcesPerItem)))
            })
        }
        return copy
    }

    /// その区切りの項目 (無ければ空)
    public func items(for key: String) -> [TranscriptAnswer.Point] {
        sections.first { $0.key == key }?.items ?? []
    }

    /// 項目の数の合計
    public var itemCount: Int { sections.reduce(0) { $0 + $1.items.count } }

    /// 読めなかった行の 1 行の知らせ (無ければ nil)
    public var unreadNote: String? {
        guard unread > 0 else { return nil }
        return LPlural(unread, one: "%d line could not be read.", other: "%d lines could not be read.")
    }

    /// 書き出し・コピーの Markdown の文: 題 → 型の名前 → 区切りの見出しと、項目の箇条書き (根拠の時刻は [mm:ss])。
    /// 項目の無い区切りは「(なし)」の 1 行。決まった語は、今の画面の言語
    public func markdown(title: String) -> String {
        var lines: [String] = ["# " + Outline.oneLine(title), "", L("Minutes: %@", template.displayName), ""]
        for section in template.sections {
            lines.append("## " + section.title)
            let items = items(for: section.key)
            if items.isEmpty {
                lines.append(L("(none)"))
            } else {
                lines += items.map { "- " + Self.itemLine($0) }
            }
            lines.append("")
        }
        if let note = unreadNote {
            lines.append("_" + note + "_")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    /// Word (.docx) の塊: 題 (太字) → 型の名前 → 区切りの見出し (太字) と、項目 (「• 文 [mm:ss]」の段落)
    public func docxBlocks(title: String) -> [DocxWriter.Block] {
        var blocks: [DocxWriter.Block] = [.paragraph(Outline.oneLine(title), bold: true),
                                          .paragraph(L("Minutes: %@", template.displayName), bold: false)]
        for section in template.sections {
            blocks.append(.paragraph(section.title, bold: true))
            let items = items(for: section.key)
            if items.isEmpty {
                blocks.append(.paragraph(L("(none)"), bold: false))
            } else {
                blocks += items.map { .paragraph("• " + Self.itemLine($0), bold: false) }
            }
        }
        if let note = unreadNote { blocks.append(.paragraph(note, bold: false)) }
        return blocks
    }

    /// Word (.docx) のバイト列
    public func docx(title: String) -> Data {
        DocxWriter.document(docxBlocks(title: title))
    }

    /// 項目 1 つの文と時刻 (「文 [mm:ss] [mm:ss]」)
    static func itemLine(_ item: TranscriptAnswer.Point) -> String {
        let times = item.sources.map { "[\(TimeFormat.short($0.time))]" }.joined(separator: " ")
        return Outline.oneLine(item.text) + (times.isEmpty ? "" : " " + times)
    }
}

/// 議事録を作れなかった訳
public enum MinutesError: LocalizedError, Equatable, Sendable {
    /// 読む文が無い
    case noText
    /// LLM の答えを、どのまとまりでも読めなかった
    case unreadable

    public var errorDescription: String? {
        switch self {
        case .noText: return L("There is no text to make minutes from.")
        case .unreadable: return L("The LLM’s answer could not be read, so no minutes were made.")
        }
    }
}

/// 文字起こしから、Mac の中の LLM で、決まった形の議事録を作る。作りは質問 (TranscriptQA) と同じ:
/// 行の番号つきのまとまりに分け、まとまりごとに「区切りに当たる事を、1 行に 1 つ、記号と元の行の番号つきで」と聞く (文法で縛る)。
/// まとまりの外の番号の項目は使わない (根拠を示せない項目は出さない)。項目は区切りごとに文字起こしの順に並べ、ほぼ同じ文は 1 つにする。
/// 区切りの項目が 12 を超えた時だけ、その区切りを、もう 1 度聞いて 12 までにまとめる
public enum MinutesMaker {
    /// まとまり 1 つの答えの項目の数の上限 (8 では、40 行の会議でも決まった事・未決の事を落とした。
    /// 12 でも、会議の詰まった 120 行では未決の事を落とした。本物の LLM の測り)
    static let maxItemsPerChunk = 16
    /// 項目 1 つが示す行の番号の数の上限 (まとまりの答え)・メモの番号の数の上限 (まとめの答え)
    static let maxLinesPerItem = 2
    static let maxNotesPerItem = 3
    /// まとまりの答え・まとめの答えに残すトークン
    static let answerTokens = 2000
    static let combineAnswerTokens = 1600
    /// ほぼ同じ文とみなす、似ている度合い
    static let nearDuplicateRatio = 0.8

    // MARK: 指示文 (LLM への指示文。訳さない)

    static func chunkSystemPrompt(_ template: MinutesTemplate) -> String {
        let sections = template.sections.map { "\($0.letter) = \($0.name): \($0.guide)" }.joined(separator: "\n")
        return """
        You take the minutes of a \(template.kind) from a transcript. Use only the numbered lines you are given; \
        each line is one segment of the recording, in order.
        Put what the lines say into these sections:
        \(sections)
        Write one item per line. Start each item with the letter of its section, and after the item write the number of \
        the line that says it, or two numbers if it comes from two lines, like "A- item [3]" or "B- item [3, 4]". \
        Write at most sixteen items. Do not leave out an item that fits a section, but put an item only where it clearly \
        belongs; leave out greetings and small talk. Many recordings have nothing for some sections; then leave those \
        sections out. Write numbers and dates with digits. \
        If nothing in the lines fits any section, write only NONE. \
        Do not guess, and do not add anything the lines do not say, such as names or dates.
        Format:
        A- item [line number]
        End with END.
        """
    }

    /// 問いの最後の 1 行 (書く言語)
    static func languageLine(_ languageName: String) -> String {
        "Write the items in \(languageName)."
    }

    static func chunkUserPrompt(lines: [String], languageName: String) -> String {
        TranscriptQA.linesBlock(lines) + "\n\n" + languageLine(languageName)
    }

    /// 手本の答えの在るやりとり (型ごとに 1 つ。手本は英語)
    static func example(_ template: MinutesTemplate) -> LLMExample {
        switch template {
        case .meeting:
            return LLMExample(user: chunkUserPrompt(lines: [
                "Okay, let's start the weekly team meeting.",
                "First, the new website will go live on June 3.",
                "Everyone agreed to keep the old login page for one more month.",
                "Sales said many customers asked for a phone app.",
                "Oskar will send the test report to the client by Friday.",
                "We still don't know if the budget covers a second designer.",
                "Let's talk about that again next week.",
                "From next month, the café on the first floor closes at 5.",
                "By the way, did anyone watch the game last night?"
            ], languageName: "English"), assistant: """
            A- The new website goes live on June 3 [2]
            A- Keep the old login page for one more month [3]
            B- Oskar sends the test report to the client by Friday [5]
            C- Many customers asked for a phone app [4]
            C- From next month, the café on the first floor closes at 5 [8]
            D- Whether the budget covers a second designer (next week) [6, 7]
            END

            """)
        case .interview:
            return LLMExample(user: chunkUserPrompt(lines: [
                "Thank you for joining us today.",
                "I'm Dr. Okafor, and I have studied sea plants for twenty years.",
                "Most people think forests on land make most of the oxygen.",
                "In fact, the sea makes about half of it.",
                "I always say, the ocean is the lung we forget.",
                "I think last year's numbers were about ten percent lower, but I'd have to check."
            ], languageName: "English"), assistant: """
            A- Dr. Okafor has studied sea plants for 20 years [2]
            B- The sea makes about half of the oxygen, not only forests on land [3, 4]
            C- "The ocean is the lung we forget." [5]
            D- Whether last year's numbers were about ten percent lower [6]
            END

            """)
        case .lecture:
            return LLMExample(user: chunkUserPrompt(lines: [
                "Today's class is about how plants make food.",
                "This is called photosynthesis.",
                "Photosynthesis means using light to make sugar from water and air.",
                "Chlorophyll is the green part of the leaf that catches the light.",
                "Without light, the plant cannot make sugar.",
                "For next week, please read chapter five."
            ], languageName: "English"), assistant: """
            A- How plants make food (photosynthesis) [1, 2]
            B- Without light, the plant cannot make sugar [5]
            C- Photosynthesis: using light to make sugar from water and air [3]
            C- Chlorophyll: the green part of the leaf that catches the light [4]
            D- Read chapter five for next week [6]
            END

            """)
        }
    }

    /// 手本の NONE のやりとり (どの型も同じ。挨拶と雑談だけ)
    static let noneExample = LLMExample(user: chunkUserPrompt(lines: [
        "Can everyone hear me?",
        "Sorry, my camera is not working.",
        "It's really hot today, isn't it?",
        "Let me get some water first."
    ], languageName: "English"), assistant: "NONE\nEND\n")

    static func examples(_ template: MinutesTemplate) -> [LLMExample] {
        [example(template), noneExample]
    }

    /// 手本に出る人の名前 (英語とカタカナ)。手本の項目を写し取ると、文字起こしに無い名前が出る (本物の LLM で「Ken が…」が出た)。
    /// この名前が項目に在って、そのまとまりの行に無い時は、その項目を捨てる
    /// 名前のほか、手本にだけ出る長い言い回しも入れる (本物の LLM で、手本の「second designer」の項目が写された)。
    /// 「designer」のような 1 語のよく在る言葉は入れない (訳して出す時、行の「デザイナー」と項目の「designer」が合わず、
    /// 正しい項目を捨てるため)。言語をまたいだ組にして、組のどれかが行に在れば「行に在る」と見る
    static let exampleMarks: [[String]] = [
        ["Oskar", "オスカー"], // l10n: keep (画面に出ない、照らし合わせ用)
        ["Greta", "グレタ"], // l10n: keep (画面に出ない、照らし合わせ用)
        ["Bruno", "ブルーノ"], // l10n: keep (画面に出ない、照らし合わせ用)
        ["Okafor", "オカフォー"], // l10n: keep (画面に出ない、照らし合わせ用)
        ["second designer", "2 人目のデザイナー", "2人目のデザイナー", "二人目のデザイナー"], // l10n: keep (照らし合わせ用)
        ["old login page", "古いログインページ", "古いログイン画面"], // l10n: keep (画面に出ない、照らし合わせ用)
        ["lung we forget", "忘れている肺", "忘れられた肺", "忘れがちな肺"] // l10n: keep (画面に出ない、照らし合わせ用)
    ]

    /// 手本から写し取った項目か (手本の名前や言い回しが項目に在り、その組のどれもが、まとまりの行に無い)
    static func copiesExample(_ text: String, lines: [String]) -> Bool {
        exampleMarks.contains { group in
            group.contains { text.localizedCaseInsensitiveContains($0) }
                && !lines.contains { line in group.contains { line.localizedCaseInsensitiveContains($0) } }
        }
    }

    static func combineSystemPrompt(_ template: MinutesTemplate, section: MinutesTemplate.Section) -> String {
        """
        You tidy one section of the minutes of a \(template.kind). The section is "\(section.name)": \(section.guide)
        You are given numbered notes for this section, taken from different parts of the recording, in order. \
        Using only the notes, write at most twelve items, in order. Notes that say the same thing become one item. \
        Do not join notes about different things into one item, and do not change what a note says. \
        After each item, write the numbers of the notes it comes from (one to three), like "- item [2]" or "- item [2, 5]".
        End with END.
        """
    }

    static func combineUserPrompt(notes: [String], languageName: String) -> String {
        TranscriptQA.notesBlock(notes) + "\n\n" + languageLine(languageName)
    }

    /// まとめの手本 (同じ事のメモは 1 つにし、違う事のメモは混ぜない)。手本は英語
    static let combineExample = LLMExample(
        user: combineUserPrompt(notes: [
            "Oskar sends the test report by Friday",
            "Greta books the room for the next meeting",
            "Oskar will send the test report to the client this Friday",
            "Bruno checks the budget"
        ], languageName: "English"),
        assistant: """
        - Oskar sends the test report to the client by Friday [1, 3]
        - Greta books the room for the next meeting [2]
        - Bruno checks the budget [4]
        END

        """)

    // MARK: 文法

    /// まとまりの答えの文法: `記号- 項目 [n]` か `記号- 項目 [n, m]` を 1〜16 行、または `NONE` の 1 行。最後に `END`。
    /// 記号は型の区切りの物だけ、番号は 1〜lines のどれか
    public static func chunkGrammar(_ template: MinutesTemplate, lines count: Int) -> String {
        precondition(count > 0)
        let items = (["it"] + Array(repeating: "it?", count: maxItemsPerChunk - 1)).joined(separator: " ")
        return [
            "root ::= (\(items) | \(GBNF.literal("NONE\n"))) \(GBNF.literal("END\n"))",
            "it ::= sec \(GBNF.literal("- ")) text \(GBNF.literal(" [")) n (\(GBNF.literal(", ")) n)? \(GBNF.literal("]\n"))",
            "sec ::= " + template.sections.map { GBNF.literal($0.letter) }.joined(separator: " | "),
            TranscriptQA.numberRule("n", count: count),
            "text ::= \(Outliner.textCharacter){2,240}"
        ].joined(separator: "\n")
    }

    // MARK: 答えを読む

    /// 読んだ項目 1 つ (区切りの位置と、文と、まとまりの中の行の番号 (1 始まり))
    struct RawItem: Equatable {
        var section: Int
        var text: String
        var numbers: [Int]
    }

    /// まとまりの答えの読み方: nil は書き切っていない答え (読めない)。空の配列は NONE (または使える項目が無い)。
    /// 型に無い記号・範囲の外の番号だけの行は捨てる。16 まで
    static func parseChunk(_ output: String, template: MinutesTemplate, count: Int) -> [RawItem]? {
        guard Auditor.isComplete(output) else { return nil }
        let letters = template.sections.map(\.letter)
        var items: [RawItem] = []
        for raw in completeLines(of: output) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard let first = line.first, let section = letters.firstIndex(of: String(first)),
                  line.dropFirst().hasPrefix("-"),
                  let point = TranscriptQA.parsePoint(String(line.dropFirst()), count: count, maxNumbers: maxLinesPerItem)
            else { continue }
            items.append(RawItem(section: section, text: point.text, numbers: point.numbers))
        }
        return Array(items.prefix(maxItemsPerChunk))
    }

    /// ほぼ同じ文の項目を 1 つにまとめ (先の項目に、根拠の行を合わせる。4 つまで)、文字起こしの順に並べる
    static func mergedNear(_ notes: [TranscriptQA.Note]) -> [TranscriptQA.Note] {
        var out: [TranscriptQA.Note] = []
        for note in TranscriptQA.inTranscriptOrder(notes) {
            if let i = out.firstIndex(where: {
                TextSimilarity.key($0.text) == TextSimilarity.key(note.text)
                    || TextSimilarity.isNearDuplicate($0.text, note.text, minimumRatio: nearDuplicateRatio)
            }) {
                out[i].lines = Array(Set(out[i].lines + note.lines)).sorted()
            } else {
                out.append(note)
            }
        }
        return TranscriptQA.inTranscriptOrder(out.map {
            TranscriptQA.Note(text: $0.text, lines: Array($0.lines.prefix(Minutes.maxSourcesPerItem)))
        })
    }

    // MARK: 作る

    /// 議事録を作る。outputLanguage は書く言語 (要約と同じく、訳す先の言語の設定)。modelName は記録に残す名前。
    /// onProgress には (済んだ呼び出し, 呼び出しの数) を渡す (まとめ直しを聞く時は、その回数を数に足す)。
    /// 答えを読めなかったまとまりは飛ばして、その行の数を `unread` に足す。どのまとまりも読めなければ `.unreadable`、
    /// 文が無ければ `.noText` を投げる。中止 (`LLMError.cancelled`) と LLM の失敗は、そのまま投げる
    public static func make(template: MinutesTemplate, segments: [TranscriptSegment], outputLanguage: String, modelName: String,
                            generator: any TextGenerating, shouldCancel: () -> Bool,
                            onProgress: (_ done: Int, _ total: Int) -> Void = { _, _ in },
                            date: Date = Date()) throws -> Minutes {
        let language = TranslationTarget.normalized(outputLanguage)
        let languageName = TranslationTarget.englishName(for: language)
        let (spoken, lines) = TranscriptQA.readableLines(segments)
        guard !spoken.isEmpty else { throw MinutesError.noText }
        let chunks = TranscriptQA.lineChunks(lines, generator: generator)
        let context = min(generator.contextLength, TranscriptQA.maxContext)
        let system = chunkSystemPrompt(template)
        let shots = examples(template)
        let fixedTokens = generator.tokenCount(system)
            + shots.reduce(0) { $0 + generator.tokenCount($1.user) + generator.tokenCount($1.assistant) } + 48
        let sectionCount = template.sections.count
        // 区切りごとのメモ (録音の中の行の位置で持つ)
        var notes: [[TranscriptQA.Note]] = Array(repeating: [], count: sectionCount)
        var total = chunks.count
        var unread = 0
        var read = 0
        onProgress(0, total)
        for (done, chunk) in chunks.enumerated() {
            if shouldCancel() { throw LLMError.cancelled }
            let user = chunkUserPrompt(lines: chunk.map { lines[$0] }, languageName: languageName)
            let promptTokens = fixedTokens + generator.tokenCount(user)
            guard context - promptTokens - 8 >= answerTokens else {
                throw LLMError.promptTooLong(tokens: promptTokens + answerTokens, limit: context)
            }
            let output = try generator.generate(
                LLMPrompt(system: system, user: user, grammar: chunkGrammar(template, lines: chunk.count),
                          maxTokens: answerTokens, maxLineBytes: 800, examples: shots),
                shouldCancel: shouldCancel)
            if shouldCancel() { throw LLMError.cancelled }
            if let items = parseChunk(output, template: template, count: chunk.count) {
                read += 1
                let chunkLines = chunk.map { lines[$0] }
                for item in items where !copiesExample(item.text, lines: chunkLines) {
                    notes[item.section].append(TranscriptQA.Note(text: item.text, lines: item.numbers.map { chunk[$0 - 1] }))
                }
            } else {
                unread += chunk.count
            }
            onProgress(done + 1, total)
        }
        guard read > 0 else { throw MinutesError.unreadable }

        // 区切りごとに、ほぼ同じ文をまとめて、文字起こしの順に並べる。12 を超えた区切りだけ、まとめ直しを聞く
        let merged = notes.map(mergedNear)
        let over = merged.indices.filter { merged[$0].count > Minutes.maxItemsPerSection }
        total += over.count
        var finished = chunks.count
        if !over.isEmpty { onProgress(finished, total) }
        var result = merged
        for index in over {
            if shouldCancel() { throw LLMError.cancelled }
            result[index] = try combine(merged[index], template: template, section: template.sections[index],
                                        languageName: languageName, context: context, generator: generator,
                                        shouldCancel: shouldCancel)
            finished += 1
            onProgress(finished, total)
        }

        func point(_ note: TranscriptQA.Note) -> TranscriptAnswer.Point {
            TranscriptAnswer.Point(text: note.text, sources: note.lines.map {
                TranscriptAnswer.Source(id: spoken[$0].id, time: spoken[$0].start)
            })
        }
        let sections = template.sections.enumerated().map { offset, section in
            Minutes.Section(key: section.key, items: result[offset].prefix(Minutes.maxItemsPerSection).map(point))
        }
        return Minutes(template: template, language: language, model: modelName, date: date, sections: sections,
                       unread: unread).clipped()
    }

    /// 1 つの区切りのメモ (13 以上) を、もう 1 度聞いて 12 までにまとめる。メモが呼び出しに収まらない時は、
    /// 全体から均等に選んで減らしてから聞く。答えを読めなければ、メモを全体から均等に 12 選ぶ
    static func combine(_ notes: [TranscriptQA.Note], template: MinutesTemplate, section: MinutesTemplate.Section,
                        languageName: String, context: Int, generator: any TextGenerating,
                        shouldCancel: () -> Bool) throws -> [TranscriptQA.Note] {
        let system = combineSystemPrompt(template, section: section)
        let room = context - generator.tokenCount(system) - generator.tokenCount(combineExample.user)
            - generator.tokenCount(combineExample.assistant) - combineAnswerTokens - 56
        var picked = notes
        while picked.count > 1,
              generator.tokenCount(combineUserPrompt(notes: picked.map(\.text), languageName: languageName)) > room {
            picked = TranscriptQA.evenly(notes, count: max(1, picked.count * 3 / 4))
        }
        let output = try generator.generate(
            LLMPrompt(system: system, user: combineUserPrompt(notes: picked.map(\.text), languageName: languageName),
                      grammar: TranscriptQA.combineGrammar(notes: picked.count, maxPoints: Minutes.maxItemsPerSection),
                      maxTokens: combineAnswerTokens, maxLineBytes: 800, examples: [combineExample]),
            shouldCancel: shouldCancel)
        if shouldCancel() { throw LLMError.cancelled }
        let parsed = TranscriptQA.parseAnswer(output, count: picked.count, maxNumbers: maxNotesPerItem) ?? []
        guard !parsed.isEmpty else { return TranscriptQA.evenly(notes, count: Minutes.maxItemsPerSection) }
        let combined = parsed.map { item in
            TranscriptQA.Note(text: item.text, lines: Array(Set(item.numbers.flatMap { picked[$0 - 1].lines })).sorted())
        }
        return Array(mergedNear(combined).prefix(Minutes.maxItemsPerSection))
    }
}
