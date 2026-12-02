import Foundation

/// 監査の「穴埋め」: 誤りの候補を機械で作り、LLM には「探す」のでなく「選ぶ・変換する」だけをさせる
/// (小さい LLM は「誤りを探せ」と頼むと見送りがちなため)。
/// - roundtrip: 日本語の行の漢字の語を、ひらがなの読み (【】) に戻し、漢字に書かせ直す。読みが同じで、元と違う漢字なら候補
/// - homophones: 英語の行の、同じ音の組 (`Homophones`) に在る語を、選択肢 ({a|b}) にして選ばせる。元と違う語なら候補
/// 作った候補は、呼ぶ側 (`Auditor.fillChanges`) が、今の道 (評価役など) に流す
enum HoleFill {
    enum Mode {
        case roundtrip
        case homophones
    }

    /// 行の中の穴 1 つ
    struct Hole {
        /// 行の中の場所 (NSString の位置)
        var range: NSRange
        /// 書かれていた語
        var surface: String
        /// roundtrip: 書かれていた語のローマ字の読み。homophones: 使わない
        var reading: String
        /// roundtrip: 書かれていた語の、ひらがなの読み (答えの形 `よみ=漢字` の、決まった字)。homophones: 使わない
        var kana: String
        /// LLM に見せる形 (【よみ】 / {a|b})
        var shown: String
        /// homophones: 選択肢 (元の語が先頭)
        var choices: [String]
    }

    /// 穴埋めが作った候補 (行の index と、その行の穴の場所での置き換え)
    struct Candidate {
        var mode: Mode
        var index: Int
        var hole: Hole
        var right: String
    }

    // MARK: 穴を作る

    /// 漢数字だけの語 (穴にしない)
    static let kanjiNumerals = Set("一二三四五六七八九十百千万億兆〇") // l10n: keep (判定に使う字)

    /// 漢字か (「々」も含む)
    static func isKanji(_ c: Character) -> Bool {
        c.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) || $0.value == 0x3005 }
    }

    /// 日本語の行の穴: (a) 漢字だけで出来た 2 字以上の語、(b) 漢字 1 字の語で、前の字も後ろの字も漢字でない物 (「橋で」の橋)。
    /// 穴にしない: 送りがなを含む語・漢数字だけの語・前後どちらかが漢字の 1 字の語 (三台の台)・語彙のヒントの中の語・読みが取れない語
    static func japaneseHoles(_ line: String, glossary: String?) -> [Hole] {
        let ns = NSString(string: line)
        let string = line as CFString
        guard let tokenizer = CFStringTokenizerCreate(nil, string, CFRangeMake(0, CFStringGetLength(string)),
                                                      kCFStringTokenizerUnitWord, Locale(identifier: "ja") as CFLocale) else { return [] }
        var holes: [Hole] = []
        while CFStringTokenizerAdvanceToNextToken(tokenizer).rawValue != 0 {
            let token = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let range = NSRange(location: token.location, length: token.length)
            let surface = ns.substring(with: range)
            guard !surface.isEmpty, surface.allSatisfy(isKanji),
                  !surface.allSatisfy({ kanjiNumerals.contains($0) }) else { continue }
            if surface.count == 1 {
                // 1 字の語は、前後の字が漢字でない時だけ (三台の台・月曜日の日・作業員の員は除く)
                let before = range.location > 0 ? ns.substring(with: NSRange(location: range.location - 1, length: 1)).first : nil
                let afterAt = range.location + range.length
                let after = afterAt < ns.length ? ns.substring(with: NSRange(location: afterAt, length: 1)).first : nil
                if before.map(isKanji) == true || after.map(isKanji) == true { continue }
            }
            if let glossary, glossary.contains(surface) { continue }
            guard let latin = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription) as? String
            else {
                AuditLab.log("roundtrip: no reading for \(surface)")
                continue
            }
            let reading = Phonetics.clean(latin)
            guard !reading.isEmpty, let kana = Phonetics.kana(fromRomaji: latin) else {
                AuditLab.log("roundtrip: no kana reading for \(surface) (\(latin))")
                continue
            }
            holes.append(Hole(range: range, surface: surface, reading: reading, kana: kana, shown: "【\(kana)】", choices: []))
        }
        return holes
    }

    /// 語の組 group の、複数形 (s を付けた形) の組。組の全部の語に s を付けられる時だけ
    /// (語尾が s・x・z・ch・sh・y の語を含む組は、s を付けるだけでは複数形にならないので、作らない)
    static func pluralGroup(_ group: [String]) -> [String]? {
        let endings = ["s", "x", "z", "ch", "sh", "y"]
        guard group.allSatisfy({ word in !word.contains("'") && !endings.contains(where: { word.hasSuffix($0) }) }) else { return nil }
        return group.map { $0 + "s" }
    }

    /// 語 key (小文字) が入る組。表に無ければ、複数形 (表の語 + s) の組を探す
    static func homophoneGroup(_ key: String) -> [String]? {
        if let group = Homophones.englishIndex[key] { return group }
        guard key.count > 2, key.hasSuffix("s"), let group = Homophones.englishIndex[String(key.dropLast())] else { return nil }
        return pluralGroup(group)
    }

    /// 英語の行の穴: 同じ音の組の表に在る語 (アポストロフィの在る語 they're・you're も。' と ’ の両方)。
    /// 表の語に s を付けた形 (sales・sails) も、同じ組の s を付けた形を選択肢にして穴にする
    static func englishHoles(_ line: String) -> [Hole] {
        guard let regex = try? NSRegularExpression(pattern: "(?<![A-Za-z'’])[A-Za-z]+(?:['’][A-Za-z]+)?(?![A-Za-z'’])") else { return [] }
        let ns = NSString(string: line)
        var holes: [Hole] = []
        for match in regex.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            let surface = ns.substring(with: match.range)
            let key = surface.lowercased().replacingOccurrences(of: "’", with: "'")
            guard let group = homophoneGroup(key) else { continue }
            let capital = surface.first?.isUppercase == true
            // 書かれた語が ’ を使っていれば、選択肢も ’ にそろえる
            let curly = surface.contains("’")
            func shaped(_ word: String) -> String {
                let w = curly ? word.replacingOccurrences(of: "'", with: "’") : word
                return capital ? w.prefix(1).uppercased() + w.dropFirst() : w
            }
            let others = group.filter { $0 != key }.map(shaped)
            let choices = [surface] + others
            holes.append(Hole(range: match.range, surface: surface, reading: "", kana: "",
                              shown: "{" + choices.joined(separator: "|") + "}", choices: choices))
        }
        return holes
    }

    /// 穴を見せる形に置き換えた行
    static func masked(_ line: String, holes: [Hole]) -> String {
        var text = NSString(string: line)
        for hole in holes.sorted(by: { $0.range.location > $1.range.location }) {
            text = NSString(string: text.replacingCharacters(in: hole.range, with: hole.shown))
        }
        return text as String
    }

    // MARK: LLM に聞く

    static let roundtripSystemPrompt = "You are a Japanese input method. In each numbered line of a speech transcript, "
        + "some words are written as hiragana readings inside 【】. For every 【】, in order, write the kanji spelling "
        + "that fits the topic and the flow of the talk. Keep the same reading. Answer with one line for each numbered line: "
        + "the number, then each reading with its kanji spelling as reading=kanji, separated by \" / \", "
        + "like \"[2] きかい=機械 / かこう=加工\"." // l10n: keep (LLM への指示文)

    static let homophonesSystemPrompt = """
    You proofread an automatic speech recognition (ASR) transcript in English. In each numbered line, some words are shown \
    as choices inside { }, like {break|brake}. The words in one { } sound the same. For every { }, in order, choose the word \
    that fits the topic and the flow of the talk. Answer with one line for each numbered line: the number, then the chosen \
    words separated by " / ", like "[3] brake / their".
    """

    /// 見せる行: 穴の在る行には番号 (1 から)、無い行は「- 元の文」
    static func linesBlock(_ lines: [(text: String, holes: [Hole])]) -> String {
        var number = 0
        return "Lines:\n" + lines.map { item -> String in
            guard !item.holes.isEmpty else { return "- \(item.text)" }
            number += 1
            return "[\(number)] " + masked(item.text, holes: item.holes)
        }.joined(separator: "\n")
    }

    static func userPrompt(lines: [(text: String, holes: [Hole])], before: [String], topic: String?) -> String {
        var text = ""
        if let topic, !topic.isEmpty { text += "Topic of this recording: \(topic)\n\n" }
        if !before.isEmpty { text += "Earlier lines (context only):\n" + before.map { "- \($0)" }.joined(separator: "\n") + "\n\n" }
        return text + linesBlock(lines)
    }

    /// 手本 (roundtrip)。実際の語の分け方と合うように、同じ穴を作る関数に通して作る
    static func roundtripExample() -> LLMExample? {
        let sentence = "今日は病院で検査を受けます。" // l10n: keep (LLM に見せる手本)
        let holes = japaneseHoles(sentence, glossary: nil)
        guard !holes.isEmpty else { return nil }
        return LLMExample(user: linesBlock([(sentence, holes)]),
                          assistant: "[1] " + holes.map { $0.kana + "=" + $0.surface }.joined(separator: " / "))
    }

    /// 手本 (homophones)。同じ穴を作る関数に通して作る
    static func homophonesExample() -> LLMExample? {
        let sentence = "The whether was fair, so we walked threw the park."
        let holes = englishHoles(sentence)
        guard holes.map(\.surface) == ["whether", "fair", "threw"] else { return nil }
        return LLMExample(user: linesBlock([(sentence, holes)]), assistant: "[1] weather / fair / through")
    }

    /// 答えの文法: 番号の在る行ごとに、穴の数だけの語 (" / " 区切り)。
    /// roundtrip は、穴ごとに「よみ=漢字」で、読みと「=」は文法の決まった字 (LLM が書けるのは「=」の後の漢字だけ。答えがずれない)
    static func grammar(mode: Mode, holeLines: [[Hole]]) -> String {
        var rules: [String] = []
        var root: [String] = []
        for (k, holes) in holeLines.enumerated() {
            let items: [String] = holes.enumerated().map { j, hole in
                switch mode {
                case .roundtrip: return GBNF.literal(hole.kana + "=") + " word"
                case .homophones: return "c\(k + 1)x\(j + 1)"
                }
            }
            rules.append("l\(k + 1) ::= \(GBNF.literal("[\(k + 1)] ")) " + items.joined(separator: " \(GBNF.literal(" / ")) ")
                         + " \(GBNF.literal("\n"))")
            root.append("l\(k + 1)")
            if mode == .homophones {
                for (j, hole) in holes.enumerated() {
                    rules.append("c\(k + 1)x\(j + 1) ::= " + hole.choices.map(GBNF.literal).joined(separator: " | "))
                }
            }
        }
        // 1 語は、漢字 (U+4E00〜U+9FFF) と「々」(U+3005) だけの 1〜6 字
        if mode == .roundtrip { rules.append("word ::= [\\u4E00-\\u9FFF\\u3005]{1,6}") }
        return (["root ::= " + root.joined(separator: " ")] + rules).joined(separator: "\n")
    }

    /// まとまり (chunk の行) の穴埋めを 1 回聞き、候補を返す
    static func candidates(mode: Mode, chunk: [Int], lines: [String], isTarget: (Int) -> Bool, glossary: String?,
                           before: [String], topic: String?,
                           generator: any TextGenerating, shouldCancel: () -> Bool) throws -> [Candidate] {
        let name = mode == .roundtrip ? "roundtrip" : "homophones"
        let items: [(index: Int, holes: [Hole])] = chunk.map { index in
            guard isTarget(index) else { return (index, []) }
            switch mode {
            case .roundtrip: return (index, japaneseHoles(lines[index], glossary: glossary))
            case .homophones: return (index, englishHoles(lines[index]))
            }
        }
        let holeItems = items.filter { !$0.holes.isEmpty }
        guard !holeItems.isEmpty else { return [] }
        let shown = items.map { (text: lines[$0.index], holes: $0.holes) }
        let user = userPrompt(lines: shown, before: before, topic: topic)
        let system = mode == .roundtrip ? roundtripSystemPrompt : homophonesSystemPrompt
        let examples = (mode == .roundtrip ? roundtripExample() : homophonesExample()).map { [$0] } ?? []
        let holeCount = holeItems.reduce(0) { $0 + $1.holes.count }
        let started = Date()
        let output = try generator.generate(
            LLMPrompt(system: system, user: user, grammar: grammar(mode: mode, holeLines: holeItems.map(\.holes)),
                      maxTokens: 16 + holeItems.count * 8 + holeCount * 12, maxLineBytes: 600, examples: examples),
            shouldCancel: shouldCancel)
        AuditLab.log("\(name): \(holeItems.count) lines, \(holeCount) holes, \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        AuditLab.log("\(name) asked: " + user)
        AuditLab.log("\(name) answered: " + output)
        // 答えを読む: 行ごとに、穴の数と語の数が合う時だけ使う
        var answers: [Int: [String]] = [:]
        for raw in completeLines(of: output) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]"),
                  let n = Int(line[line.index(after: line.startIndex)..<close]), answers[n] == nil else { continue }
            // roundtrip の答えは「よみ=漢字」。「=」の後ろだけを使う
            answers[n] = line[line.index(after: close)...].components(separatedBy: "/").map { item in
                let word = item.split(separator: "=", omittingEmptySubsequences: false).last.map(String.init) ?? item
                return word.trimmingCharacters(in: .whitespaces)
            }
        }
        var found: [Candidate] = []
        for (k, item) in holeItems.enumerated() {
            let tag = "\(name) [line \(item.index + 1)] \(lines[item.index])"
            guard let words = answers[k + 1], words.count == item.holes.count else {
                AuditLab.log("\(tag): answer does not match the holes (\(answers[k + 1]?.count ?? 0) for \(item.holes.count))")
                continue
            }
            for (hole, word) in zip(item.holes, words) {
                let label = mode == .roundtrip ? "\(hole.shown): \(hole.surface) -> \(word)" : "\(hole.surface) -> \(word)"
                if word == hole.surface {
                    AuditLab.log("\(tag): \(label) (same)")
                    continue
                }
                switch mode {
                case .roundtrip:
                    let readingMatches = Phonetics.japaneseReading(word) == hole.reading
                    guard Script.hasHan(word), readingMatches else {
                        AuditLab.log("\(tag): \(label) (dropped: \(Script.hasHan(word) ? "reading \(Phonetics.japaneseReading(word) ?? "-") differs" : "no kanji"))")
                        continue
                    }
                case .homophones:
                    guard word.lowercased() != hole.surface.lowercased() else {
                        AuditLab.log("\(tag): \(label) (same)")
                        continue
                    }
                }
                AuditLab.log("\(tag): \(label) (candidate)")
                found.append(Candidate(mode: mode, index: item.index, hole: hole, right: word))
            }
        }
        return found
    }

    /// 行に、候補を穴の場所で当てる (後ろから)。同じ語が行に 2 つ在っても取り違えない
    static func apply(_ candidates: [Candidate], to line: String) -> String {
        var text = NSString(string: line)
        for c in candidates.sorted(by: { $0.hole.range.location > $1.hole.range.location }) {
            text = NSString(string: text.replacingCharacters(in: c.hole.range, with: c.right))
        }
        return text as String
    }
}
