import Foundation

/// 監査の設定
public struct AuditOptions: Sendable {
    /// 固有名詞などの正しい表記 (設定の「語彙のヒント」)
    public var glossary: String?
    /// LLM に 1 度に見せる区間の数と、その長さの上限 (トークン数)
    public var maxLinesPerChunk: Int
    public var maxTokensPerChunk: Int
    /// 学習した直し (利用者が前に決めた直し)。LLM に聞く前に当て、利用者が断った直しは LLM が出しても捨てる
    public var ledger: CorrectionLedger?
    /// 前の監査で、利用者がこの文字起こしについて決めたこと (`AuditReport.userDecisions`)。
    /// 利用者がこの行では元に戻した「学習した直し」を、LLM の直しとまとめて反映し直さないために使う
    public var decisions: [String: Bool]
    /// 同じ音の語を、話の流れで見直す (設定の「同じ音の語を、話の流れで見直す」)。下の 4 つをまとめて切る口。
    /// false の時は、前の作りと同じ (話題・音の関門・穴埋めを行わない。LLM に渡す文も、直しの採り方も同じ)
    public var contextCheck: Bool
    /// 見直しの前に、録音の話題を LLM に 1 文で言わせ、見直しの文の頭に置く
    public var topic: Bool
    /// 音の関門: LLM の直しのうち、元の語と音が近くない物は、自動にせず提案どまりにする
    /// (聞き取りミスなら、正しい語は、書かれた語と音が同じか近いはず)
    public var sound: Bool
    /// 日本語の行の漢字の語を、読み (ひらがな) に戻し、漢字に書かせ直す (穴埋め)
    public var roundtrip: Bool
    /// 英語の行の、同じ音の組に在る語を、選択肢にして選ばせる (穴埋め)
    public var homophones: Bool
    /// 利用者が設定に書いた監査への指示 (どんな録音か・何を直さずに残すか)。見直しの依頼の user の部分の、いちばん前に入れる。
    /// 話題・評価役・穴埋めの依頼には入れない。空 (nil・空白だけ) の時は、依頼の文は、この口を足す前と 1 字も変わらない
    public var instructions: String?

    /// contextCheck などを省くと、既定 (入)。`--eval-llm` で起こした時だけ、実験用の環境変数で既定を変えられる (`AuditLab`)
    public init(glossary: String? = nil, maxLinesPerChunk: Int = 20, maxTokensPerChunk: Int = 900,
                ledger: CorrectionLedger? = nil, decisions: [String: Bool] = [:],
                contextCheck: Bool? = nil, topic: Bool? = nil, sound: Bool? = nil,
                roundtrip: Bool? = nil, homophones: Bool? = nil, instructions: String? = nil) {
        self.glossary = glossary
        self.instructions = instructions
        self.maxLinesPerChunk = maxLinesPerChunk
        self.maxTokensPerChunk = maxTokensPerChunk
        self.ledger = ledger
        self.decisions = decisions
        let lab = AuditLab.settings
        self.contextCheck = contextCheck ?? lab.contextCheck ?? true
        self.topic = topic ?? lab.topic ?? true
        self.sound = sound ?? lab.sound ?? true
        self.roundtrip = roundtrip ?? lab.roundtrip ?? true
        self.homophones = homophones ?? lab.homophones ?? true
    }
}

/// 監査役: 文字起こしの「繰り返し」と「聞き取りミス」を見つけて直す。
///
/// 1. 規則: すぐ前と同じ (またはほぼ同じ) 文がもう一度出ている区間を見つける。
/// 2. ローカル LLM: 文脈から見て明らかな聞き間違い (同音の別の語・固有名詞の崩れ) と、
///    実際には話していない文 (無音のところの定番フレーズなど) を見つける。
/// 3. 評価役: LLM の直しを、直す前と後のどちらが正しいか、並びを入れ替えて 2 回たずね直す。
///
/// 自動で反映するのは、取り違えようのないものだけ (同じ文がすき間なく 2 度・評価役が 2 回とも認めた小さな直し)。
/// 意味が変わりうる直し (数字・否定) や、本当にくり返して話した可能性のあるものは「提案」として残し、利用者が選ぶ。
public enum Auditor {
    // MARK: 規則

    /// 前の区間を何個まで見るか、どれだけ時間が空いていたら比べないか
    static let lookBack = 3
    static let maximumGap: TimeInterval = 10
    /// 同じ文の 2 度目を自動で消すのは、この長さ (比較用キーの文字数) 以上の文が、この秒数以内のすき間で続いたときだけ。
    /// 「よろしくお願いいたします」を何人かが順に言う、などの本当のくり返しは提案どまりにする
    static let confidentRepeatLength = 16
    static let confidentRepeatGap: TimeInterval = 1.0

    /// 句読点も含めた比較用の文 (「…木曜日です。」と「…木曜日ですか？」を区別する)
    static func punctuatedKey(_ text: String) -> String {
        let folded = text.precomposedStringWithCompatibilityMapping.lowercased()
        return folded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// 規則で見つかる繰り返しと、定番の誤認識
    public static func findRepeats(_ segments: [TranscriptSegment]) -> [AuditChange] {
        let keys = segments.map { TextSimilarity.key($0.text) }
        let stockPhrases = Set(HallucinationFilter.phrases.map(TextSimilarity.key))
        var flagged = Set<Int>()
        /// 自動で消す区間 (提案どまりのものは本文に残るので含めない)
        var removed = Set<Int>()
        var changes: [AuditChange] = []
        for i in segments.indices {
            // 無音や音楽のところで Whisper が出しがちな定番の文 (実際にそう話すこともあるので提案どまり)
            if stockPhrases.contains(keys[i]) {
                changes.append(AuditChange(kind: .delete, origin: .rule, original: segments[i],
                                           reason: L("Possibly a common misrecognition that tends to appear in silence or music"), isConfident: false))
                flagged.insert(i)
                continue
            }
            guard i > 0 else { continue }
            let ki = keys[i]
            guard ki.count >= 8 else { continue }
            var j = i - 1
            var looked = 0
            while j >= 0, looked < lookBack {
                defer { j -= 1 }
                if flagged.contains(j) { continue }
                looked += 1
                let gap = segments[i].start - segments[j].end
                guard gap <= maximumGap else { break }
                let kj = keys[j]
                guard !kj.isEmpty else { continue }
                let when = TimeFormat.short(segments[j].start)
                let finding: (reason: String, confident: Bool)?
                if ki == kj {
                    // 句読点まで同じ文が、すき間なく続く: 同じ音声を 2 度読んだもの。
                    // 句読点が違う (「〜です。」「〜ですか？」) ものは、聞き返しなど本当の発話なので見送る
                    if punctuatedKey(segments[i].text) != punctuatedKey(segments[j].text) {
                        finding = nil
                    } else {
                        // すぐ前の区間との比べっこのときだけ (あいだに「OK」などが入ったくり返しは本当の発話かもしれない)。
                        // あいだにあるのが自動で消す区間だけなら、すぐ前とみなす
                        let adjacent = (j + 1..<i).allSatisfy { removed.contains($0) }
                        // すき間は、すぐ前の区間 (あいだの写しを消したあとに隣り合う区間) から測る
                        let gapToPrevious = segments[i].start - segments[i - 1].end
                        let confident = adjacent && ki.count >= confidentRepeatLength && gapToPrevious <= confidentRepeatGap
                        finding = (confident
                                   ? L("Repeats the previous sentence (%@)", when)
                                   : L("Repeats the previous sentence (%@). It may really have been said twice, so needs review", when),
                                   confident)
                    }
                } else if min(ki.count, kj.count) >= 15, TextSimilarity.isNearDuplicate(ki, kj, minimumRatio: 0.85) {
                    // 言い直し (「月曜に」→「火曜に」) のこともあるので、自動では消さない
                    finding = (L("Nearly repeats the previous sentence (%@). It may be a rephrasing, so needs review", when), false)
                } else if ki.count >= 10, kj.contains(ki) {
                    finding = (L("Repeats part of the previous sentence (%@). Needs review", when), false)
                } else {
                    finding = nil
                }
                if let finding {
                    changes.append(AuditChange(kind: .delete, origin: .rule, original: segments[i],
                                               reason: finding.reason, isConfident: finding.confident))
                    flagged.insert(i)
                    if finding.confident { removed.insert(i) }
                    break
                }
            }
        }
        return changes
    }

    // MARK: 安全の基準

    /// 聞き取りミスの直しとして小さいか (言い換え・要約・翻訳ではないか)
    static func fixAssessment(original: String, replacement: String,
                              language: String?) -> (keep: Bool, confident: Bool) {
        let ko = Array(TextSimilarity.key(original)), kr = Array(TextSimilarity.key(replacement))
        guard !kr.isEmpty, ko != kr else { return (false, false) }
        // 言語が変わる直し (翻訳) は受け付けない
        if Script.isJapanese(original, transcriptLanguage: language)
            != Script.isJapanese(replacement, transcriptLanguage: language) {
            return (false, false)
        }
        let longest = max(ko.count, kr.count)
        // 半分を超える距離は数えきらずに打ち切る (1 万字どうしでも、すぐ戻る)。nil は「半分以上が変わる」
        guard let distance = TextSimilarity.distance(ko, kr, atMost: longest / 2 + 1) else { return (false, false) }
        let ratio = Double(kr.count) / Double(max(1, ko.count))
        // 半分以上が変わる直しは、聞き取りミスではなく書き換え
        guard Double(distance) <= Double(longest) * 0.5 else { return (false, false) }
        let allowed = min(20, max(2, Int((Double(ko.count) * 0.3).rounded(.up))))
        let confident = distance <= allowed && (0.7...1.4).contains(ratio)
        return (true, confident)
    }

    /// 否定の言い方 (足されたり消されたりすると、意味が逆になる)
    static let negationWords: Set<String> = ["not", "no", "never", "none", "nothing", "nobody", "neither", "nor", "cannot"]
    static let japaneseNegations = ["ない", "ません", "なかった", "ず", "ぬ", "無い"] // l10n: keep (判定に使う語)
    static let wordSeparators = CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted

    static func negationCount(_ text: String) -> Int {
        let lower = text.lowercased().replacingOccurrences(of: "’", with: "'")
        let words = lower.components(separatedBy: wordSeparators)
        let english = words.filter { negationWords.contains($0) || $0.hasSuffix("n't") }.count
        let japanese = japaneseNegations.reduce(0) { $0 + lower.components(separatedBy: $1).count - 1 }
        return english + japanese
    }

    /// 数を表す言葉 (英語)。「fifteen → fifty」のような聞き間違いは、音声を聞かない LLM には決められない
    static let numberWords: Set<String> = [
        "zero", "oh", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
        "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
        "hundred", "thousand", "million", "billion", "trillion", "dozen", "half", "quarter", "double", "triple",
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth",
        "once", "twice", "percent",
    ]

    static func numberWordsIn(_ text: String) -> [String] {
        text.lowercased().components(separatedBy: wordSeparators).filter { numberWords.contains($0) }
    }

    /// 自動では反映せず、確かめてもらうべき直しか (意味が変わりうる)。理由を返す
    static func meaningRisk(original: String, fixed: String, wrong: String, right: String) -> String? {
        if original.filter(\.isNumber) != fixed.filter(\.isNumber) || numberWordsIn(original) != numberWordsIn(fixed) {
            return L("a correction that changes a number")
        }
        if negationCount(original) != negationCount(fixed) { return L("a correction that adds or removes a negation") }
        let kw = TextSimilarity.key(wrong), kr = TextSimilarity.key(right)
        if kr.contains(kw) || kw.contains(kr) { return L("a correction that only adds or removes words") }
        if kr.count * 2 < kw.count { return L("a correction that removes many words") }
        // かなを漢字にする直し (こうせい → 構成 / 校正 / 厚生…) は、同じ音の候補から当て推量で選ぶことになる
        if !Script.hasHan(wrong) && Script.hasHan(right) { return L("a correction that adds new kanji") }
        return nil
    }

    /// 削除してよい裏付けがあるか: 近く (10 秒以内) に、同じかほぼ同じ文が「残る」形である。
    /// keep は消さずに残る区間 (同じ答えが消そうとしている区間は裏付けにしない)
    static func deletionIsBacked(_ index: Int, in segments: [TranscriptSegment], keep: (Int) -> Bool) -> Bool {
        let target = segments[index]
        let k = TextSimilarity.key(target.text)
        guard k.count >= 8 else { return false }
        return segments.indices.contains { j in
            guard j != index, keep(j), abs(segments[j].start - target.start) <= maximumGap else { return false }
            let kj = TextSimilarity.key(segments[j].text)
            guard kj.count >= 8 else { return false }
            return kj == k || TextSimilarity.isNearDuplicate(kj, k, minimumRatio: 0.85)
        }
    }

    /// 書き換えすぎ (聞き取りミスの指摘ではなく、文の手直し) とみなす、直し (FIX) の数か。
    /// 小さなまとまり (短い録音・最後の端数) では割合で、大きなまとまりでは数と割合で見る
    static func isTooMany(_ count: Int, of lines: Int) -> Bool {
        if lines < 10 { return count >= 2 && Double(count) >= Double(lines) * 0.5 }
        return count >= 4 && Double(count) > Double(lines) * 0.4
    }

    // MARK: LLM

    /// 「正しい語」のところに、語ではなく説明を書いている直しか (小さなモデルは「place (Note: "place" is a valid term …」
    /// 「… (No error)」のように、直しの形で感想を書くことがある。本物の Qwen3.5 2B の評価で、不要な提案の 4 分の 1 がこれだった)
    static func isCommentary(wrong: String, right: String) -> Bool {
        let brackets: [Character] = ["(", "（", "[", "［", "「", "\""]
        if brackets.contains(where: { right.contains($0) && !wrong.contains($0) }) { return true }
        // 感想の言い回し。「correct」「正しい」という語そのものは、聞き間違いの正しい語でもある (collect → correct) ので、
        // 「is correct」「正しいです」のように、感想として書く形だけを見る
        let lower = right.lowercased()
        let phrases = ["no error", "no change", "note:", "is correct", "are correct", "correct as", "already correct",
                       "誤りなし", "問題なし", "正しいです", "は正しい", "が正しい", "のままで", "修正不要", "変更なし"] // l10n: keep (判定に使う語)
        if phrases.contains(where: { lower.contains($0) && !wrong.lowercased().contains($0) }) {
            return true
        }
        // 聞き間違いの直しは、元の語と同じくらいの長さ。何倍にもなるのは書き足し
        return right.count > max(wrong.count * 3, wrong.count + 24)
    }

    enum Action: Equatable {
        case delete(String)
        /// 聞き間違えた語 → 正しい語 (行ぜんたいは書き直させない)
        case fix(wrong: String, right: String)
    }

    /// LLM の答えを読む (番号は 1 始まり)。同じ番号が何度も出たら最初のものを使う
    static func parse(_ output: String, count: Int) -> [Int: Action] {
        var actions: [Int: Action] = [:]
        for raw in completeLines(of: output) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]"),
                  let n = Int(line[line.index(after: line.startIndex)..<close]), (1...count).contains(n),
                  actions[n] == nil else { continue }
            let rest = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
            if rest.hasPrefix("DEL") {
                let note = rest.dropFirst(3).trimmingCharacters(in: .whitespaces)
                actions[n] = .delete(note)
            } else if rest.hasPrefix("FIX") {
                let parts = rest.dropFirst(3).components(separatedBy: "=>")
                guard parts.count == 2 else { continue }
                let wrong = parts[0].trimmingCharacters(in: .whitespaces)
                let right = parts[1].trimmingCharacters(in: .whitespaces)
                if !wrong.isEmpty, !right.isEmpty { actions[n] = .fix(wrong: wrong, right: right) }
            }
        }
        return actions
    }

    /// 見直しの答えを、終わりまで書き切ったか。最後の空でない行 (前後の空白を除く) が「END」なら書き切った。
    /// 空の答え・空白だけの答え・「END」の手前で切れた答え (答えの長さの上限など) は、書き切っていない
    /// (`parse` は END を読まないので、書き切っていない答えも「指摘なし」に見えてしまう。それを見分けるため)
    static func isComplete(_ output: String) -> Bool {
        let last = output.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty }
        return last == "END"
    }

    /// 語の一部になる文字 (漢字・かなを除く): 英字・キリル文字・ハングルなど、空白で語を区切る文字と数字。
    /// 漢字・かなは除くので、「Roblocksを」の「を」の前は語の切れ目になる
    static let wordCharacter = "[[\\p{L}\\p{N}'’]--[\\p{Han}\\p{Hiragana}\\p{Katakana}]]"

    /// 直す語の前後に付ける「切れ目」の条件
    /// (タイ・ラオ・クメール・ビルマの字で始まる・終わる語は、ここでは条件を付けず、`termRange` が OS の語の切れ目で見る)
    static func boundaries(for wrong: String) -> (leading: String, trailing: String) {
        func isSpacedLetter(_ c: Character) -> Bool {
            (c.isLetter || c == "'" || c == "’") && !c.unicodeScalars.contains { Script.isUnspacedCJK($0) }
                && !isUnspacedSoutheastAsian(c)
        }
        var leading = "", trailing = ""
        if let first = wrong.first {
            if first.isNumber {
                // 「115」の中の「15」や「1,500」の中の「500」は直さない
                leading = "(?<!\\p{N})(?<!\\p{N}[.,])"
            } else if isSpacedLetter(first) {
                leading = "(?<!\(wordCharacter))"
            }
        }
        if let last = wrong.last {
            if last.isNumber {
                trailing = "(?!\\p{N})(?![.,]\\p{N})"
            } else if isSpacedLetter(last) {
                trailing = "(?!\(wordCharacter))"
            }
        }
        return (leading, trailing)
    }

    /// 行に、その語があるか (語や数は切れ目で合わせる。「evaluate」の中の「lua」は数えない。大文字小文字は区別しない)
    static func containsTerm(_ text: String, _ term: String) -> Bool {
        let (leading, trailing) = boundaries(for: term)
        guard let regex = try? NSRegularExpression(pattern: leading + NSRegularExpression.escapedPattern(for: term) + trailing,
                                                   options: [.caseInsensitive]) else {
            return text.range(of: term, options: .caseInsensitive) != nil
        }
        return termRange(of: term, in: text, regex: regex) != nil
    }

    /// タイ・ラオ・クメール・ビルマの字か (字のかたまりの、どれかの字が当たれば)
    static func isUnspacedSoutheastAsian(_ c: Character) -> Bool {
        c.unicodeScalars.contains { Script.isUnspacedSoutheastAsian($0) }
    }

    /// 行 text の中で、regex (語 term と、`boundaries(for:)` の切れ目の条件) に合う最初の場所。無ければ nil。
    /// 語の間に空白を書かない文字 (タイ・ラオ・クメール・ビルマ) で始まる・終わる語は、前後に字が続いてよい代わりに、
    /// 場所の頭・尻が、OS の語の切れ目 (手で直した行から組を切り出す時と同じ `LineEdit.wordBreaks`) に合う事を求める。
    /// 切り出しが同じ切れ目まで語を広げているので、覚えた文そのものには当たり、長い語の中の一部には当たらない。
    /// 字のかたまりの途中 (声調・母音の印の前) も、切れ目でないので当たらない
    static func termRange(of term: String, in text: String, regex: NSRegularExpression) -> NSRange? {
        let checkHead = term.first.map(isUnspacedSoutheastAsian) ?? false
        let checkTail = term.last.map(isUnspacedSoutheastAsian) ?? false
        let all = NSRange(location: 0, length: NSString(string: text).length)
        guard checkHead || checkTail else { return regex.firstMatch(in: text, options: [], range: all)?.range }
        let breaks = LineEdit.wordBreaks(text)
        for match in regex.matches(in: text, options: [], range: all) {
            guard let r = Range(match.range, in: text) else { continue }
            if checkHead && !breaks.contains(r.lowerBound) { continue }
            if checkTail && !breaks.contains(r.upperBound) { continue }
            return match.range
        }
        return nil
    }

    /// 直し change (直す前の行 → 直した行) が、直す前の行の中の words の字 (どれか。大文字小文字は区別しない) に重なるか。
    /// 場所 (字の数で数えた位置) で見る: 頭と尻の同じ所を除いた、変わった所が、語の場所と重なれば重なり。
    /// 何も消さずに字を足すだけの直しは、語の中に足す時と、語に字 (文字・数字) をくっつける時 (Roblox → Robloxx) を、重なりと見る
    static func touches(_ change: AuditChange, words: [String]) -> Bool {
        guard let fixed = change.replacement else { return false }
        let text = change.original.text
        let before = Array(text), after = Array(fixed)
        var prefix = 0
        while prefix < before.count, prefix < after.count, before[prefix] == after[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < min(before.count, after.count) - prefix,
              before[before.count - 1 - suffix] == after[after.count - 1 - suffix] { suffix += 1 }
        // 直す前の行の中の、変わった所 [start, end)。足しただけなら start == end で、足した字は inserted
        let start = prefix, end = before.count - suffix
        let inserted = after[prefix..<(after.count - suffix)]
        func joins(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber } ?? false }
        for word in words where !word.isEmpty {
            var from = text.startIndex
            while from < text.endIndex, let r = text.range(of: word, options: .caseInsensitive, range: from..<text.endIndex) {
                let low = text.distance(from: text.startIndex, to: r.lowerBound)
                let high = text.distance(from: text.startIndex, to: r.upperBound)
                if start < end {
                    if start < high && end > low { return true }
                } else if (low < start && start < high)
                            || (start == high && joins(inserted.first))
                            || (start == low && joins(inserted.last)) {
                    return true
                }
                from = r.upperBound
            }
        }
        return false
    }

    /// 行の中の「聞き間違えた語」を「正しい語」に置き換える (最初の 1 か所だけ)。行に見つからなければ nil。
    /// 語や数は切れ目で合わせる (「can」を直すつもりで「scan」の中を、「15」を直すつもりで「115」の中を変えない)。
    /// 大文字小文字・記号だけが違う組は、LLM の直しとしては使わない (句読点や表記の好みを直したがるため)。
    /// 利用者が自分で決めた直し (学習した直し) は、surfaceOnly: true でそれも当てる (「T-pie」→「TPIE」)
    static func applyFix(to text: String, wrong: String, right: String, surfaceOnly: Bool = false) -> String? {
        guard surfaceOnly ? wrong != right : TextSimilarity.key(wrong) != TextSimilarity.key(right) else { return nil }
        let (leading, trailing) = boundaries(for: wrong)
        let pattern = leading + NSRegularExpression.escapedPattern(for: wrong) + trailing
        for options: NSRegularExpression.Options in [[], [.caseInsensitive]] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { continue }
            let ns = NSString(string: text)
            guard let found = termRange(of: wrong, in: text, regex: regex) else { continue }
            var replacement = right
            // 大文字小文字を無視して見つけた語が大文字で始まっていれば (文の頭など)、直した語もそろえる。
            // 正しい語に大文字が入っているとき (iPhone・eBay・macOS) は、書かれたとおりの表記を使う
            if !options.isEmpty, let first = ns.substring(with: found).first, first.isUppercase,
               let r = replacement.first, r.isLowercase, !replacement.contains(where: \.isUppercase) {
                replacement = r.uppercased() + replacement.dropFirst()
            }
            return ns.replacingCharacters(in: found, with: replacement)
        }
        return nil
    }

    /// mixed: 区間ごとの言語 (2 つ以上のとき。「日本語＋英語」で文字にしたもの)
    static func systemPrompt(language: String?, mixed: [String]? = nil) -> String {
        let lang = Script.englishName(for: language)
        let scope = mixed.map { "The transcript mixes \(Script.englishNames($0)); each line is in one of them. Keep each line's language." }
            ?? "The transcript is mostly in \(lang)."
        return """
        You are a careful proofreader of automatic speech recognition (ASR) transcripts. \
        \(scope) Each numbered line is one subtitle segment.
        Report only clear recognition errors:
        - FIX: a word or name was misheard (a similar-sounding wrong word, a broken proper noun, a word that makes no sense in context). \
        Write only the wrong words as they appear in the line and the correct words, like "[3] FIX whirled => world". \
        Keep the speaker's language. Never translate or rephrase, never add or remove particles, endings or small words, \
        and never fix punctuation, grammar or style.
        - DEL: the line is not real speech: a duplicate of a nearby line created by the recognizer, \
        or a typical hallucination such as "Thank you for watching." during silence or music.
        Skip every line that is fine. Most lines are fine. If you are not sure, skip the line.
        List the problems in line order, then write "END". If nothing is wrong, write only "END".
        """
    }

    /// topic: 録音の話題 (1 文)。nil なら、前の作りと同じ文 (追加学習の学習データ `FineTuneData` も、この形)。
    /// instructions: 利用者の指示。いちばん前 (話題の前) に置く。空の時は、指示を入れる前の文と 1 字も変わらない
    /// (`FineTuneData` は渡さない)
    static func userPrompt(lines: [String], context: [String], glossary: String?, topic: String? = nil,
                           instructions: String? = nil) -> String {
        var parts: [String] = []
        if let text = UserInstructions.cleaned(instructions) {
            parts.append("Notes from the user for this check (follow them, but keep the output format and report only clear recognition errors):\n"
                + text)
        }
        if let t = topic?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            parts.append("Topic of this recording: \(t)")
        }
        if let g = glossary?.trimmingCharacters(in: .whitespacesAndNewlines), !g.isEmpty {
            parts.append("Correct spellings of names and terms in this recording: \(g)")
        }
        if !context.isEmpty {
            parts.append("Earlier lines (context only, do not judge):\n" + context.map { "- \($0)" }.joined(separator: "\n"))
        }
        parts.append("Lines to check:\n" + lines.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n"))
        return parts.joined(separator: "\n\n")
    }

    // MARK: 話題

    /// 話題と穴埋めは、見直す行がこの数に満たない時は行わない (流れを見る材料が無い)
    static let minimumLinesForFlow = 3

    static let topicSystemPrompt = "You read the beginning of an automatic speech recognition (ASR) transcript. Say what the recording is about."

    static func topicUserPrompt(lines: [String]) -> String {
        "Transcript:\n" + lines.map { "- \($0)" }.joined(separator: "\n")
            + "\n\nIn one short sentence in English, what is this recording about?"
    }

    /// 話題を言わせる時に見せる行: 見直す文の全体から、同じ間隔で拾い、重さ maxTokens まで
    /// (短い録音なら全部。長い録音なら、頭・中ほど・終わりが入る)。順は元のまま
    static func topicLines(_ lines: [String], cost: (String) -> Int, maxTokens: Int) -> [String] {
        let spoken = lines.filter { !TextSimilarity.key($0).isEmpty }
        let costs = spoken.map(cost)
        let total = costs.reduce(0, +)
        let picked: [Int]
        if total <= maxTokens {
            picked = Array(spoken.indices)
        } else {
            let average = max(1, Double(total) / Double(max(1, spoken.count)))
            let count = max(1, min(spoken.count, Int(Double(maxTokens) / average)))
            picked = (0..<count).map { $0 * spoken.count / count }
        }
        var shown: [String] = []
        var used = 0
        for i in picked {
            if !shown.isEmpty && used + costs[i] > maxTokens { break }
            shown.append(spoken[i])
            used += costs[i]
        }
        return shown
    }

    /// 録音の話題を、LLM に 1 文で言わせる。空・読めない答えの時は nil (話題なしで続ける)。
    /// LLM の失敗 (投げる物) は、見直しと同じく、そのまま投げる
    static func recordingTopic(lines: [String], generator: any TextGenerating, shouldCancel: () -> Bool,
                               maxTokens: Int = 600) throws -> String? {
        let shown = topicLines(lines, cost: { generator.tokenCount($0) + 2 }, maxTokens: maxTokens)
        guard !shown.isEmpty else { return nil }
        AuditLab.log("topic lines: \(shown.count)")
        let output = try generator.generate(
            LLMPrompt(system: topicSystemPrompt, user: topicUserPrompt(lines: shown),
                      grammar: GBNF.oneLine(), maxTokens: 60, maxLineBytes: 400),
            shouldCancel: shouldCancel)
        let first = output.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let topic = first.trimmingCharacters(in: .whitespacesAndNewlines)
        // 文字の無い答え (記号だけなど) は、読めない答えとして話題なしにする
        return Script.hasLetters(topic) ? topic : nil
    }

    /// LLM で見直す。onChunk には、まとまりごとの結果を渡す (途中で止めても、見終えた所までを使えるように)。
    /// onUnread には、LLM の答えを読めなかった所の数 (書き切っていない見直しの答え・評価役の答えが 2 回とも読めない直し) を、
    /// 終わる前に 1 度だけ渡す。
    /// `options.contextCheck` が入の時は、加えて: 見直しの前に録音の話題を 1 度聞き (見直しの文の頭に置く)、
    /// まとまりごとに「穴埋め」(同じ音の語を機械で候補にし、LLM に選ばせる) を行い、音の近くない直しを提案どまりにする
    public static func review(_ segments: [TranscriptSegment], language: String?, options: AuditOptions,
                              generator: any TextGenerating, shouldCancel: () -> Bool,
                              onProgress: (_ done: Int, _ total: Int) -> Void,
                              onChunk: (_ changes: [AuditChange]) -> Void = { _ in },
                              onUnread: (Int) -> Void = { _ in }) throws -> [AuditChange] {
        let lines = segments.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let candidates = lines.indices.filter { !TextSimilarity.key(lines[$0]).isEmpty }
        let chunks = LLMChunker.chunks(candidates,
                                       cost: { generator.tokenCount(lines[$0]) + 4 },
                                       maxLines: options.maxLinesPerChunk,
                                       maxCost: options.maxTokensPerChunk)
        let spoken = Transcript(sourceName: "", segments: segments).spokenLanguages
        let system = systemPrompt(language: language, mixed: spoken.count >= 2 ? spoken : nil)
        var changes: [AuditChange] = []
        var unread = 0
        onProgress(0, chunks.count)
        // 話の流れを見る段 (話題・穴埋め)。見直す行が少なすぎる時は行わない
        let flowCheck = options.contextCheck && candidates.count >= minimumLinesForFlow
        var topic: String?
        if flowCheck && options.topic {
            if shouldCancel() { throw LLMError.cancelled }
            topic = try recordingTopic(lines: lines, generator: generator, shouldCancel: shouldCancel)
            AuditLab.log("topic: \(topic ?? "(none)")")
        }
        for (done, chunk) in chunks.enumerated() {
            if shouldCancel() { throw LLMError.cancelled }
            let contextStart = max(0, (chunk.first ?? 0) - 2)
            let context = Array(lines[contextStart..<(chunk.first ?? 0)])
            let user = userPrompt(lines: chunk.map { lines[$0] }, context: context, glossary: options.glossary, topic: topic,
                                  instructions: options.instructions)
            let promptTokens = generator.tokenCount(system) + generator.tokenCount(user) + 32
            // 答えは問題のある行だけの短い指摘 (1 行あたり十数トークン)
            let budget = min(generator.contextLength - promptTokens - 8, 48 + chunk.count * 32)
            // 問いが長すぎて答えの余地が無い (語彙のヒントが何千トークンもあるときなど): 見ていないのに「見終えた」ことにしない
            guard budget > 16 else {
                throw LLMError.promptTooLong(tokens: promptTokens, limit: generator.contextLength)
            }
            let longest = chunk.map { lines[$0].utf8.count }.max() ?? 0
            let output = try generator.generate(
                LLMPrompt(system: system, user: user, grammar: GBNF.auditActions(count: chunk.count), maxTokens: budget,
                          maxLineBytes: longest * 2 + 80),
                shouldCancel: shouldCancel
            )
            // 書き切っていない答え: 書き切った行の指摘は使うが、残りの行は見ていないかもしれない
            if !isComplete(output) { unread += 1 }
            let actions = parse(output, count: chunk.count).sorted(by: { $0.key < $1.key })
            // 同じ答えが消そうとしている区間は、ほかの削除の裏付けにしない (2 つの写しが互いを裏付けて両方消えるのを防ぐ)
            let deleting = Set(actions.compactMap { item -> Int? in
                if case .delete = item.value { return chunk[item.key - 1] }
                return nil
            })

            /// 直し (行 index を fixed にする。聞き間違えた語 wrong → 正しい語 right) を、今の道に流す:
            /// 学習した直しで断られた組・言語の変わる直しを除き、`fixAssessment` → 評価役 → `meaningRisk` で、自動か提案かを決める。
            /// 使わない直しは nil。使う直しは、評価役の票 (1・2) と一緒に返す。
            /// cap は、ほかが良くても自動にしない理由 (話題が分からない穴埋め)。filled は、穴埋めから来た直し
            func assessFix(index: Int, segment: TranscriptSegment, wrong: String, right: String, fixed: String,
                           lineLanguage: String?, cap: String?, filled: Bool) throws -> (change: AuditChange, votes: Int)? {
                // 利用者が前に元に戻した直しは、また出してきても使わない (評価役にも聞かない)
                if options.ledger?.blocks(wrong: wrong, right: right) == true { return nil }
                // 「日本語＋英語」: 行の言語 (日・英) が文字の上で変わる直しは、聞き取りミスの直しではなく訳なので使わない
                // (「Ruth先生」→「Ruth-san」のように、かなの無い日本語の行は、文字だけの判定では言語の変化に気づけない)
                if let own = segment.language,
                   Script.spokenLanguage(of: fixed, among: ["ja", "en"], fallback: own) != own {
                    return nil
                }
                let assessment = fixAssessment(original: segment.text, replacement: fixed, language: lineLanguage)
                guard assessment.keep else { return nil }
                // 評価役: 直す前と後のどちらが正しいかを、もう一度たずねる。どちらの並びでも直す前を選んだら捨てる
                let judged = try judgeVotes(original: segment.text, proposed: fixed,
                                            context: Array(lines[max(0, index - 2)..<index]), language: lineLanguage,
                                            generator: generator, shouldCancel: shouldCancel)
                AuditLab.log("judge\(filled ? " (fill)" : ""): \(segment.text) -> \(fixed): votes \(judged.votes)")
                // 2 回とも「1」でも「2」でもない答え: 直しを捨てる (今までどおり) が、読めなかった所として数える
                if judged.unreadable { unread += 1 }
                let votes = judged.votes
                guard votes > 0 else { return nil }
                // 行の大部分を差し替える直しは、聞き取りミスではなく書き換えの疑い
                let wholesale = TextSimilarity.key(wrong).count > TextSimilarity.key(segment.text).count * 6 / 10
                let risk = meaningRisk(original: segment.text, fixed: fixed, wrong: wrong, right: right)
                let confident = assessment.confident && !wholesale && risk == nil && votes == 2 && cap == nil
                let reason: String
                if confident {
                    reason = filled
                        ? L("Mishearing: “%1$@” → “%2$@” (chosen from words that sound the same, to fit the flow of the talk)", wrong, right)
                        : L("Mishearing: “%1$@” → “%2$@”", wrong, right)
                } else if let risk = risk ?? cap {
                    reason = L("Mishearing: “%1$@” → “%2$@” (needs review: %3$@)", wrong, right, risk)
                } else if votes < 2 {
                    reason = L("Mishearing: “%1$@” → “%2$@” (needs review: the reviewers disagreed)", wrong, right)
                } else {
                    reason = L("Mishearing: “%1$@” → “%2$@” (needs review: a large change)", wrong, right)
                }
                return (AuditChange(kind: .fix, origin: .llm, original: segment, replacement: fixed,
                                    reason: reason,
                                    isConfident: confident, wrong: wrong, right: right), votes)
            }

            var found: [AuditChange] = []
            // 穴埋め: 同じ区間に LLM の見直しの FIX も在れば、両方を評価役に通し、票の多い方を採る (同じ票なら穴埋め)。
            // 穴埋めの直しが在る区間では、LLM の見直しの DEL は使わない (1 区間 1 件)
            var filled: [Int: (change: AuditChange, votes: Int)] = [:]
            if flowCheck && (options.roundtrip || options.homophones) {
                filled = try fillChanges(chunk: chunk, segments: segments, lines: lines, language: language,
                                         options: options, context: context, topic: topic,
                                         generator: generator, shouldCancel: shouldCancel,
                                         assess: { index, segment, wrong, right, fixed, cap in
                                             try assessFix(index: index, segment: segment, wrong: wrong, right: right,
                                                           fixed: fixed, lineLanguage: segment.language ?? language,
                                                           cap: cap, filled: true)
                                         })
            }
            for (n, action) in actions {
                let index = chunk[n - 1]
                let segment = segments[index]
                if filled[index] != nil, case .delete = action { continue }
                switch action {
                case .delete(let note):
                    // 理由に別の行の文を書いている: 番号の取り違え (4B で実際にあった)。使わない
                    if noteQuotesAnotherLine(note, target: index, chunk: chunk, lines: lines) { continue }
                    let backed = deletionIsBacked(index, in: segments, keep: { !deleting.contains($0) })
                    // 近くに同じ文も無く、定番の誤認識でもない行を「消す」提案は、裏付けの無い当て推量。出さない
                    // (本物の Qwen3.5 2B の評価では、正しい 36 行のうち 9 行にこの提案が付いた。4B は定番の文の 2 行だけ)
                    // (ここでの裏付けは「近くに同じ文があるか」だけ。その文も消す提案に入っていても、提案としては出す)
                    guard backed || deletionIsBacked(index, in: segments, keep: { _ in true })
                            || HallucinationFilter.isStockPhrase(segment.text) else { continue }
                    // LLM の削除は提案どまり: 自動で消してよい「すき間なく同じ文が 2 度」は規則が先に消している。
                    // 規則が残したもの (聞き返し・間をあけたくり返し) を、LLM の判断で消さない
                    found.append(AuditChange(kind: .delete, origin: .llm, original: segment,
                                             reason: deletionReason(note, backed: backed), isConfident: false))
                case .fix(let wrong, let right):
                    // 指摘された語が行に無い・何も変わらない直しは使わない
                    // 「正しい語」に説明を書いている直しは使わない
                    if isCommentary(wrong: wrong, right: right) { continue }
                    guard let fixed = applyFix(to: segment.text, wrong: wrong, right: right) else { continue }
                    let lineLanguage = segment.language ?? language
                    // 音の関門: 聞き取りミスなら、正しい語は、書かれた語と音が同じか近い。近くない直しは、提案にも残さず捨てる
                    // (評価役にも聞かない。本物の音声認識の出力で測ると、音の違う直しは、どれも外れか不正確だった)。
                    // 読みが取れない文字の言語では、関門を掛けない
                    if options.contextCheck && options.sound,
                       Phonetics.isSimilar(wrong, right, language: lineLanguage) == false {
                        AuditLab.log("sound gate: \(wrong) => \(right) not similar; dropped")
                        continue
                    }
                    guard let kept = try assessFix(index: index, segment: segment, wrong: wrong, right: right, fixed: fixed,
                                                   lineLanguage: lineLanguage, cap: nil, filled: false) else { continue }
                    if let fill = filled[index] {
                        // 穴埋めと LLM の FIX の両方: 票の多い方 (同じなら穴埋め)
                        if kept.votes > fill.votes {
                            AuditLab.log("fill vs review [line \(index + 1)]: review wins (\(kept.votes) > \(fill.votes))")
                            filled[index] = nil
                            found.append(kept.change)
                        } else {
                            AuditLab.log("fill vs review [line \(index + 1)]: fill wins (\(fill.votes) >= \(kept.votes))")
                        }
                    } else {
                        found.append(kept.change)
                    }
                }
            }
            if !filled.isEmpty {
                // 穴埋めの直しも、行の順に並べる
                found += filled.values.map(\.change)
                let position = Dictionary(chunk.map { (segments[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
                found.sort { (position[$0.original.id] ?? 0) < (position[$1.original.id] ?? 0) }
            }
            // 半分近くの行を直したがる答えは、聞き取りミスの指摘ではなく書き換え。すべて提案どまりにする
            if isTooMany(found.filter { $0.kind == .fix }.count, of: chunk.count) {
                for k in found.indices { found[k].isConfident = false }
            }
            changes += found
            onChunk(found)
            onProgress(done + 1, chunks.count)
        }
        onUnread(unread)
        return changes
    }

    /// まとまり 1 つの穴埋め: 日本語の行は読みに戻して書かせ直し (roundtrip)、英語の行は同じ音の語から選ばせる (homophones)。
    /// 候補を区間ごとにまとめ、assess (今の道。cap は自動にしない理由) に通した物を、区間ごとに返す。
    /// 話題が無い時は、英語の同じ音の語の候補を自動にしない (話題なしで、正しい行を壊した事が在ったため)
    static func fillChanges(chunk: [Int], segments: [TranscriptSegment], lines: [String], language: String?,
                            options: AuditOptions, context: [String], topic: String?,
                            generator: any TextGenerating, shouldCancel: () -> Bool,
                            assess: (_ index: Int, _ segment: TranscriptSegment, _ wrong: String, _ right: String,
                                     _ fixed: String, _ cap: String?) throws -> (change: AuditChange, votes: Int)?)
        throws -> [Int: (change: AuditChange, votes: Int)] {
        var candidates: [HoleFill.Candidate] = []
        if options.roundtrip {
            if shouldCancel() { throw LLMError.cancelled }
            candidates += try HoleFill.candidates(
                mode: .roundtrip, chunk: chunk, lines: lines,
                isTarget: { Script.isJapanese(lines[$0], transcriptLanguage: segments[$0].language ?? language) },
                glossary: options.glossary, before: context, topic: topic,
                generator: generator, shouldCancel: shouldCancel)
        }
        if options.homophones {
            if shouldCancel() { throw LLMError.cancelled }
            candidates += try HoleFill.candidates(
                mode: .homophones, chunk: chunk, lines: lines,
                isTarget: { (segments[$0].language ?? language)?.lowercased() == "en" },
                glossary: options.glossary, before: context, topic: topic,
                generator: generator, shouldCancel: shouldCancel)
        }
        if shouldCancel() { throw LLMError.cancelled }
        var result: [Int: (change: AuditChange, votes: Int)] = [:]
        for (index, group) in Dictionary(grouping: candidates, by: \.index).sorted(by: { $0.key < $1.key }) {
            let segment = segments[index]
            // 穴の場所は、前後の空白を除いた行 (lines) の上の位置。元の文の前後の空白は、そのまま残す
            let lead = String(segment.text.prefix(while: { $0.isWhitespace || $0.isNewline }))
            let trail = String(segment.text.reversed().prefix(while: { $0.isWhitespace || $0.isNewline }).reversed())
            let filledLine = HoleFill.apply(group, to: lines[index])
            let fixed = lead + filledLine + trail
            let wrong: String, right: String
            if group.count == 1 {
                wrong = group[0].hole.surface
                right = group[0].right
            } else {
                // 穴が 2 つ以上: 最初の穴の頭から最後の穴の尻まで
                let low = group.map(\.hole.range.location).min() ?? 0
                let high = group.map { $0.hole.range.location + $0.hole.range.length }.max() ?? 0
                let delta = group.reduce(0) { $0 + NSString(string: $1.right).length - $1.hole.range.length }
                wrong = NSString(string: lines[index]).substring(with: NSRange(location: low, length: high - low))
                right = NSString(string: filledLine).substring(with: NSRange(location: low, length: high - low + delta))
            }
            if group.contains(where: { options.ledger?.blocks(wrong: $0.hole.surface, right: $0.right) == true }) { continue }
            let englishWithoutTopic = topic == nil && group.contains { $0.mode == .homophones }
            let cap = englishWithoutTopic ? L("a correction made without knowing the topic of the recording") : nil
            if let kept = try assess(index, segment, wrong, right, fixed, cap) {
                AuditLab.log("fill kept [line \(index + 1)]: \(wrong) => \(right) (votes \(kept.votes), \(kept.change.isConfident ? "automatic" : "suggestion"))")
                result[index] = kept
            }
        }
        return result
    }

    // MARK: 評価役

    static func judgeSystemPrompt(language: String?) -> String {
        let lang = Script.englishName(for: language)
        return """
        You check corrections of an automatic speech recognition (ASR) transcript in \(lang). \
        Two versions of one line are shown. Choose the one that is more likely to be what the speaker actually said: \
        natural, correct \(lang) that fits the context. Answer with the number only.
        """
    }

    /// 評価役: 直す前と直した後のどちらが正しいかを、並びを入れ替えて 2 回たずねる。直した後を選んだ回数 (0〜2) と、
    /// 2 回とも答えが「1」でも「2」でもなかったか (読めなかった) を返す
    /// (小さなモデルは「1 番目を選びがち」などの癖があるので、2 回とも選ばれたときだけ信じる)
    static func judgeVotes(original: String, proposed: String, context: [String], language: String?,
                           generator: any TextGenerating, shouldCancel: () -> Bool) throws -> (votes: Int, unreadable: Bool) {
        let system = judgeSystemPrompt(language: language)
        let contextText = context.isEmpty ? "" : "Context (the lines just before):\n" + context.map { "- \($0)" }.joined(separator: "\n") + "\n\n"
        func ask(_ first: String, _ second: String) throws -> String {
            let user = contextText + "Which version of the line is correct?\n1: \(first)\n2: \(second)"
            return try generator.generate(LLMPrompt(system: system, user: user, grammar: GBNF.choice, maxTokens: 2),
                                          shouldCancel: shouldCancel).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let first = try ask(original, proposed)
        let second = try ask(proposed, original)
        var votes = 0
        if first == "2" { votes += 1 }
        if second == "1" { votes += 1 }
        let readable = ["1", "2"]
        return (votes, !readable.contains(first) && !readable.contains(second))
    }

    /// 削除の理由に、対象とは別の行の文がそのまま書かれているか
    static func noteQuotesAnotherLine(_ note: String, target: Int, chunk: [Int], lines: [String]) -> Bool {
        let noteKey = TextSimilarity.key(note)
        guard noteKey.count >= 8 else { return false }
        let targetKey = TextSimilarity.key(lines[target])
        if targetKey.contains(noteKey) || noteKey.contains(targetKey) { return false }
        return chunk.contains { other in
            guard other != target else { return false }
            let otherKey = TextSimilarity.key(lines[other])
            return otherKey.count >= 8 && (noteKey.contains(otherKey) || otherKey.contains(noteKey))
        }
    }

    static func deletionReason(_ note: String, backed: Bool) -> String {
        let lower = note.lowercased()
        // 判定に使う語 (LLM の答えの文) なので訳さない
        let repeated = lower.contains("dup") || lower.contains("repeat") || note.contains("繰り返") || note.contains("重複") // l10n: keep
        if repeated {
            return backed ? L("Repetition (the same sentence is nearby. Needs review)") : L("Repetition (weak evidence, so needs review)")
        }
        return backed ? L("Possibly a sentence that was not actually said (the same sentence is nearby. Needs review)")
            : L("Possibly a sentence that was not actually said (weak evidence, so needs review)")
    }

    /// 規則 → LLM の順に見直し、1 区間 1 件にまとめた結果を返す。generator が nil なら規則だけ。
    /// onPartial には、規則の結果と、LLM が見終えたまとまりまでの結果を渡す (途中で止めたり失敗したりしても、そこまでを使える)。
    /// onUnread には、LLM の答えを読めなかった所の数を、LLM の見直しを終えた時に 1 度だけ渡す
    /// (規則だけの時と、途中で止めた・失敗した時は呼ばない。数は保存しない: AuditReport には入れない)
    public static func audit(_ segments: [TranscriptSegment], language: String?, options: AuditOptions = AuditOptions(),
                             generator: (any TextGenerating)?, modelName: String?,
                             shouldCancel: () -> Bool,
                             onProgress: (_ done: Int, _ total: Int) -> Void = { _, _ in },
                             onPartial: (AuditReport) -> Void = { _ in },
                             onUnread: (Int) -> Void = { _ in }) throws -> AuditReport {
        let ruleChanges = findRepeats(segments)
        let ruled = Set(ruleChanges.map(\.original.id))
        let removed = Set(ruleChanges.filter(\.isConfident).map(\.original.id))
        let order = Dictionary(segments.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let rest = segments.filter { !removed.contains($0.id) }
        // 学習した直し: LLM に聞く前に、規則として当てる (規則が消す区間と、規則の指摘がある区間には当てない)
        let ledgerChanges = (options.ledger?.fixes(for: rest, language: language) ?? []).filter { !ruled.contains($0.original.id) }
        // 反映される学習した直し (自信があるもの。利用者がこの行で決めていれば、その決定)。LLM には、これを当てた後の文を見せる。
        // 反映されないもの (利用者がこの行では元に戻した・確かめてもらう提案) は、LLM に見せず、LLM の直しともまとめない
        // 利用者がこの行で元に戻した直し (区間 → 直した文)。同じ語の直しを含む別の直し (LLM の直しとまとめ直したもの・
        // まとめたものの片方だけ) は、自動では反映せず、提案にとどめる
        var revertedTexts: [String: [String]] = [:]
        for (key, applied) in options.decisions where !applied {
            let parts = key.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3, parts[1] == "fix" else { continue }
            revertedTexts[String(parts[0]), default: []].append(String(parts[2]))
        }
        func revertedBefore(_ change: AuditChange) -> Bool {
            guard options.decisions[change.signature] == nil,
                  let texts = revertedTexts[change.original.id.uuidString] else { return false }
            return texts.contains { text in
                change.decisionPairs.contains { pair in
                    // 大文字小文字・記号だけが違う組は、表記まで同じかで見る (区別しないと、元の行にも「ある」ことになる)
                    if TextSimilarity.key(pair.wrong) == TextSimilarity.key(pair.right) {
                        return text.contains(pair.right) && !change.original.text.contains(pair.right)
                    }
                    return containsTerm(text, pair.right) && !containsTerm(change.original.text, pair.right)
                }
            }
        }
        func isOn(_ change: AuditChange) -> Bool {
            if let decided = options.decisions[change.signature] { return decided }
            return change.isConfident && !revertedBefore(change)
        }
        let learned = Dictionary(ledgerChanges.filter(isOn).map { ($0.original.id, $0) }, uniquingKeysWith: { first, _ in first })
        let pending = Dictionary(ledgerChanges.filter { !isOn($0) }.map { change -> (UUID, AuditChange) in
            var change = change
            if change.isConfident, options.decisions[change.signature] == nil {
                change.isConfident = false
                change.reason = L("%@ (You undid a correction on this line before. Needs review)", change.reason)
            }
            return (change.original.id, change)
        }, uniquingKeysWith: { first, _ in first })
        func report(_ llmChanges: [AuditChange], model: String?, partial: Bool) -> AuditReport {
            // 規則の指摘がある区間は規則を優先する (理由がはっきりしているため)
            var all = ruleChanges
            var kept = learned
            var suggested = pending
            for change in llmChanges where !ruled.contains(change.original.id) {
                guard let own = learned[change.original.id] else {
                    // 反映されない学習した直し (提案) がある行で、LLM が、その組の聞き間違えた字を、学習した直しと違う字に直した:
                    // 利用者が前に決めた組を、LLM の案で黙って置き換えない (学習した直しの提案を残す。自動の組の行と同じ考え方)
                    if let own = suggested[change.original.id], change.kind == .fix, change.replacement != own.replacement,
                       touches(change, words: (own.learned ?? []).map(\.wrong)) {
                        continue
                    }
                    // 反映されない学習した直し (提案) がある行に、LLM も指摘した (1 区間 1 件):
                    // LLM の自信のある直しなら、それを使う。提案どうしなら、利用者が前に決めた、学習した直しの提案を残す
                    if suggested[change.original.id] != nil, !(change.kind == .fix && change.isConfident && !revertedBefore(change)) {
                        continue
                    }
                    suggested[change.original.id] = nil
                    var change = change
                    // 利用者が前に直しを元に戻した行は、別の直しでも、確かめてもらってから反映する
                    if change.kind == .fix, change.isConfident, revertedBefore(change) {
                        change.isConfident = false
                        change.reason = L("%@ (You undid a correction on this line before. Needs review)", change.reason)
                    }
                    all.append(change)
                    continue
                }
                // 学習した直しを当てた行を、LLM がさらに直した: 自信のある直しなら 1 件にまとめる (元の区間は、学習した直しの前のもの)。
                // 自信の無い提案は捨てて、学習した直しだけを残す (1 区間 1 件)。
                // 学習した直しが書いた字 (正しい語) に重なる LLM の直しも、同じく捨てる (利用者が覚えさせた字を、黙って書き換えない)
                if change.kind == .fix, change.isConfident, !touches(change, words: (own.learned ?? []).map(\.right)) {
                    var merged = change
                    merged.original = own.original
                    merged.reason = own.reason + " / " + change.reason
                    merged.learned = own.learned
                    all.append(merged)
                    kept[change.original.id] = nil
                }
            }
            all += kept.values
            all += suggested.values
            all.sort { (order[$0.original.id] ?? 0) < (order[$1.original.id] ?? 0) }
            // 消す区間には、すぐ後ろの区間を覚えさせる (元に戻すときの場所)
            for i in all.indices where all[i].kind == .delete {
                if let at = order[all[i].original.id], at + 1 < segments.count { all[i].nextID = segments[at + 1].id }
            }
            return AuditReport(changes: all, model: model, reviewedCount: segments.count, isPartial: partial ? true : nil)
        }
        onPartial(report([], model: nil, partial: generator != nil))
        guard let generator else { return report([], model: nil, partial: false) }
        // LLM には、学習した直しを当てた後の文を見せる (正しい固有名詞が文脈に入る)
        let reviewed = rest.map { segment -> TranscriptSegment in
            guard let text = learned[segment.id]?.replacement else { return segment }
            var fixed = segment
            fixed.text = text
            return fixed
        }
        var soFar: [AuditChange] = []
        let llmChanges = try review(reviewed, language: language, options: options, generator: generator,
                                    shouldCancel: shouldCancel, onProgress: onProgress,
                                    onChunk: { chunk in
                                        soFar += chunk
                                        onPartial(report(soFar, model: modelName, partial: true))
                                    },
                                    onUnread: onUnread)
        return report(llmChanges, model: modelName, partial: false)
    }
}

/// LLM に渡すために、区間を「行数」と「長さ」の上限に収まるまとまりに分ける。
public enum LLMChunker {
    public static func chunks(_ indices: [Int], cost: (Int) -> Int, maxLines: Int, maxCost: Int) -> [[Int]] {
        var result: [[Int]] = []
        var current: [Int] = []
        var currentCost = 0
        for index in indices {
            let c = max(1, cost(index))
            if !current.isEmpty && (current.count >= maxLines || currentCost + c > maxCost) {
                result.append(current)
                current = []
                currentCost = 0
            }
            current.append(index)
            currentCost += c
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
