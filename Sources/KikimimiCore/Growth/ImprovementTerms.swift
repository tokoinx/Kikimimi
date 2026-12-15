import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// 訳語の案を、LLM に頼らずに数えて出す所 (原語を軸に数える)。
/// 材料は、同じ訳す先の、取り分けていない直しのうち、直す前の機械の訳が在る物 (新しい順に 500 件まで)。
/// 1. 原文の 1〜3 語の並び S を取る。2. S を含む直し G が 3 件以上の S だけを見る。
/// 3. 利用者の訳の字の並び A のうち、G の 8 割以上の利用者の訳に在り、そのうち機械の訳に無い物 (= 利用者が A に直した件 C) が
///    3 件以上で、G の外の利用者の訳には 3 割以下しか無い物 (文体の癖を落とす)。長い物を残し、同じ長さが 2 つ残れば見送る。
/// 4. 同じ A になる S が複数在る時は、C の多い S (同じなら、語の数の多い S。`fee` より `audit fee`)。
/// 訳す先が日本語の時は、ひらがなを 1 字でも含む A を訳語にしない (活用する語を訳語にすると、形が変わっただけの行を
/// 訳語の検査が「守っていない」と数えるため)。
/// 原文が、語の間に空白の無い言語 (日本語・中国語・タイ語) の時の語の切れ目は、試していない (README の既知の制限)
public enum ImprovementTerms {
    /// 材料の数の上限 (新しい順)
    public static let materialLimit = 500
    /// 原語の並びの語の数の上限
    public static let maxSourceWords = 3
    /// G (原語を含む直し) と C (利用者が訳語に直した直し) の、要る数
    public static let minimumSupport = 3
    /// 利用者の訳が訳語を含む割合の、G の中での下限
    public static let personRatio = 0.8
    /// G の外の利用者の訳が訳語を含む割合の上限
    public static let outsideRatio = 0.3
    /// 材料の原文の、この割合を超えて出る並びは、原語にしない
    public static let commonRatio = 0.5
    /// 訳語の字の数 (下限・上限)
    public static let minTermLength = 2
    public static let maxTermLength = 20
    /// 1 回に出す訳語の案の数の上限 (C の多い順)
    public static let maxProposals = 3

    /// 数えて見つけた訳語 1 つ
    public struct Finding: Codable, Hashable, Sendable {
        /// 原語 S (小文字の、語の並び)
        public var source: String
        /// 訳語 A
        public var translation: String
        /// 機械の書き方 B (C の全部の機械の訳に在り、C のどの利用者の訳にも無い、いちばん長い字の並び。無い時は nil)
        public var machine: String?
        /// G の数 (原語を含む直し)・P の数 (そのうち利用者の訳が訳語を含む物)
        public var group: Int
        public var personHits: Int
        /// C (利用者が訳語に直した直し。新しい順)
        public var corrections: [RememberedTranslation]

        public var support: Int { corrections.count }
    }

    /// 1 つの原語で見送った訳 (報告に出す)
    public struct Skipped: Codable, Hashable, Sendable {
        public var source: String
        public var candidates: [String]
    }

    // MARK: 語に分ける

    /// 語に分ける。NaturalLanguage の `NLTokenizer` (語の単位。言語が分かる時は、その言語として分ける) を使い、
    /// 記号だけの語は外す。漢字だけ・カタカナだけの語が続く所は、1 つの語につなぐ
    public static func words(_ text: String, language: String?) -> [String] {
        var tokens: [String] = []
        #if canImport(NaturalLanguage)
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        if let language, !language.isEmpty {
            tokenizer.setLanguage(NLLanguage(rawValue: language.lowercased() == "zh" ? "zh-Hans" : language.lowercased()))
        }
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            tokens.append(String(text[range]))
            return true
        }
        #else
        tokens = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        #endif
        tokens = tokens.filter { !isSymbolsOnly($0) }
        var out: [String] = []
        for token in tokens {
            if let last = out.last, let a = runKind(last), a == runKind(token) {
                out[out.count - 1] = last + token
            } else {
                out.append(token)
            }
        }
        return out
    }

    /// 記号・空白だけか
    static func isSymbolsOnly(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy {
            CharacterSet.punctuationCharacters.contains($0) || CharacterSet.symbols.contains($0)
                || CharacterSet.whitespacesAndNewlines.contains($0)
        }
    }

    /// 漢字だけなら 1、カタカナ (長音の印を含む) だけなら 2、ほかは nil
    static func runKind(_ text: String) -> Int? {
        let scalars = text.unicodeScalars
        guard !scalars.isEmpty else { return nil }
        if scalars.allSatisfy({ (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value)
            || (0xF900...0xFAFF).contains($0.value) || $0.value == 0x3005 }) { return 1 }
        if scalars.allSatisfy({ (0x30A0...0x30FF).contains($0.value) || (0x31F0...0x31FF).contains($0.value) }) { return 2 }
        return nil
    }

    /// 語の並びを、その言語の書き方でつなぐ (語の間に空白を置かない言語は、そのまま)
    static func joined(_ words: [String], language: String) -> String {
        ["ja", "zh", "th"].contains(TranslationMemory.normalizedTarget(language)) ? words.joined()
            : words.joined(separator: " ")
    }

    // MARK: 材料

    /// 訳語を数える材料: 取り分けていない・訳す先が同じ・機械の訳が在る直し (新しい順に 500 件まで)。
    /// 訳す先は `TranslationTarget.known` でそろえる (知らないコードの直しは使わない)
    public static func materials(_ entries: [RememberedTranslation], target: String) -> [RememberedTranslation] {
        guard let t = TranslationTarget.known(target) else { return [] }
        return Array(entries.filter {
            !$0.heldOut && TranslationTarget.known($0.target) == t
                && !($0.machine ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.sorted { ($0.updated, $0.id.uuidString) > ($1.updated, $1.id.uuidString) }.prefix(materialLimit))
    }

    // MARK: 原語の並び

    /// 原文の、1〜3 語の並び (小文字。記号だけの語は外す)。並びの語のどれか 1 つが、条件を満たす物だけ
    /// (`isContentWord`)。数字だけの並びは外す
    static func sourceGrams(_ text: String, language: String?) -> Set<String> {
        let w = words(text, language: language).map { $0.lowercased() }
        var out = Set<String>()
        for size in 1...maxSourceWords where w.count >= size {
            for start in 0...(w.count - size) {
                let piece = Array(w[start..<(start + size)])
                let gram = joined(piece, language: language ?? "en")
                if gram.allSatisfy({ $0.isNumber || $0.isWhitespace }) { continue }
                guard piece.contains(where: isContentWord) else { continue }
                out.insert(gram)
            }
        }
        return out
    }

    /// 原語の並びに数える語か (字の種類で分ける): ひらがなだけの語は数えない。英字を含む語は 3 字以上。
    /// 漢字・カタカナを含む語は 2 字以上。ほかの字の語 (ハングル・キリル文字など) は、そのまま数える
    static func isContentWord(_ word: String) -> Bool {
        let scalars = word.unicodeScalars
        if !scalars.isEmpty, scalars.allSatisfy({ isHiragana($0) }) { return false }
        if scalars.contains(where: { $0.isASCII && CharacterSet.letters.contains($0) }) { return word.count >= 3 }
        if scalars.contains(where: { isKanji($0) || isKatakana($0) }) { return word.count >= 2 }
        return true
    }

    static func isHiragana(_ s: Unicode.Scalar) -> Bool { (0x3041...0x309F).contains(s.value) }

    static func isKanji(_ s: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(s.value) || (0x3400...0x4DBF).contains(s.value) || (0xF900...0xFAFF).contains(s.value)
            || s.value == 0x3005
    }

    /// カタカナ (長音の印「ー」・中黒を含む。半角のカタカナも)
    static func isKatakana(_ s: Unicode.Scalar) -> Bool {
        (0x30A0...0x30FF).contains(s.value) || (0x31F0...0x31FF).contains(s.value) || (0xFF66...0xFF9F).contains(s.value)
    }

    /// 英数字か (全角も)
    static func isAlphanumeric(_ s: Unicode.Scalar) -> Bool {
        (s.isASCII && CharacterSet.alphanumerics.contains(s)) || (0xFF10...0xFF19).contains(s.value)
            || (0xFF21...0xFF3A).contains(s.value) || (0xFF41...0xFF5A).contains(s.value)
    }

    /// 日本語へ訳す時の訳語に使える字か。使える物: 漢字・カタカナ (「ー」を含む)・英数字 (全角も)・記号 `& % + - . /`・
    /// 英数字の間の半角の空白 1 つ (`Roblox Studio`・`R&D`・`Q&A` が残る)。
    /// 外す物: ひらがな・日本語の句読点とかっこ (、。・「」『』（）［］【】 など)・英数字の間でない空白・ほかの字
    static func isJapaneseTerm(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        for (i, s) in scalars.enumerated() {
            if s == " " {
                guard i > 0, i + 1 < scalars.count, isAlphanumeric(scalars[i - 1]), isAlphanumeric(scalars[i + 1]) else {
                    return false
                }
                continue
            }
            // 中黒 (・) はカタカナの範囲に在るが、句読点として外す
            if s.value == 0x30FB || s.value == 0xFF65 { return false }
            if isKanji(s) || isKatakana(s) || isAlphanumeric(s) || "&%+-./".unicodeScalars.contains(s) { continue }
            return false
        }
        return true
    }

    /// どの訳す先でも、訳語・原語に使えるか: 改行・制御の字・`=>` を含まない (依頼の `S => A` の行の形が崩れるため)
    static func isUsableTerm(_ text: String) -> Bool {
        !text.contains("=>") && !text.unicodeScalars.contains {
            CharacterSet.newlines.contains($0) || CharacterSet.controlCharacters.contains($0)
        }
    }

    // MARK: 訳語の候補

    /// 字の並びの前後から取る字 (句読点・空白・記号)。呼ぶたびに作らないように、1 度だけ作る
    static let trimSet = CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines).union(.symbols)

    /// 字の並びの前後の句読点・空白を取る
    static func trimmed(_ text: Substring) -> String {
        String(text).trimmingCharacters(in: trimSet)
    }

    /// 文の中の、2〜20 字の字の並び (前後の句読点・空白を取った物。文字を 1 つは含む)
    /// (前後を取った並びは、頭と終わりが取る字でない 2〜20 字の並びと同じなので、そこだけを作る。字ごとの印は 1 度だけ作る)
    static func pieces(_ text: String) -> Set<String> {
        // 字の境目の位置 (並びは、元の文の切れ端として作る。字を 1 つずつつなぐより速い)
        var bounds = Array(text.indices)
        bounds.append(text.endIndex)
        let chars = Array(text)
        let trim = chars.map { c in c.unicodeScalars.allSatisfy { trimSet.contains($0) } }
        let letter = chars.map(\.isLetter)
        var out = Set<String>()
        for start in chars.indices where !trim[start] {
            var hasLetter = letter[start]
            var last = start + minTermLength - 1
            while last < chars.count, last - start + 1 <= maxTermLength {
                hasLetter = hasLetter || letter[last]
                if !trim[last], hasLetter { out.insert(String(text[bounds[start]..<bounds[last + 1]])) }
                last += 1
            }
        }
        return out
    }

    /// `pieces` と同じ並び (2〜20 字・頭と終わりが取る字でない・文字を含む) の、鍵と位置 (字の番号。start...last)。
    /// 鍵は、字の値 (Unicode の値) から作る 64 ビットの数 (FNV-1a)。同じ並びなら、いつも同じ鍵 (起動ごとに変わらない)
    static func pieceKeys(_ chars: [Character]) -> [(key: UInt64, start: Int, last: Int)] {
        let offset: UInt64 = 14_695_981_039_346_656_037
        let prime: UInt64 = 1_099_511_628_211
        let trim = chars.map { c in c.unicodeScalars.allSatisfy { trimSet.contains($0) } }
        let letter = chars.map(\.isLetter)
        let codes = chars.map { c in c.unicodeScalars.reduce(offset) { ($0 ^ UInt64($1.value)) &* prime } }
        var out: [(key: UInt64, start: Int, last: Int)] = []
        out.reserveCapacity(chars.count * maxTermLength)
        for start in chars.indices where !trim[start] {
            var h = (offset ^ codes[start]) &* prime
            var hasLetter = letter[start]
            var last = start + 1
            while last < chars.count, last - start + 1 <= maxTermLength {
                h = (h ^ codes[last]) &* prime
                hasLetter = hasLetter || letter[last]
                if !trim[last], hasLetter { out.append((h, start, last)) }
                last += 1
            }
        }
        return out
    }

    /// 字の並びとして含むか (大文字と小文字は区別しない)
    static func has(_ text: String, _ piece: String) -> Bool {
        text.range(of: piece, options: [.caseInsensitive]) != nil
    }

    // MARK: 数える

    /// 原語を軸に、訳語を数える。見つけた物 (C の多い順。同じなら原語の字の順) と、あいまいで見送った原語を返す
    public static func find(_ entries: [RememberedTranslation], target: String)
        -> (found: [Finding], skipped: [Skipped]) {
        let all = materials(entries, target: target)
        guard all.count >= minimumSupport else { return ([], []) }
        let japanese = TranslationTarget.normalized(target) == "ja"
        let grams = all.map { sourceGrams($0.source, language: $0.sourceLanguage) }
        var groups: [String: [Int]] = [:]
        for (i, set) in grams.enumerated() {
            for g in set { groups[g, default: []].append(i) }
        }
        // 利用者の訳の字の並び (小文字にそろえる。英語で Materiality と materiality を 1 つに数える)。
        // 手間を減らすため、並びは文字列を作らず、字の値から作る鍵 (`pieceKeys`) で数える
        let lowered = all.map { Array($0.translation.lowercased()) }
        let personKeys = lowered.map { chars in pieceKeys(chars) }
        var global: [UInt64: Int] = [:]
        for refs in personKeys {
            for key in Set(refs.map(\.key)) { global[key, default: 0] += 1 }
        }
        // 3 件より少ない直しにしか無い並びは、どの原語でも数が足りない (P ≥ 3 が要る) ので、先に外す。
        // 残った並びには番号を付け、文字列にし、どの直しに在るかを、ビットの並びで持つ
        let width = (all.count + 63) / 64
        var slot: [UInt64: Int] = [:]
        var names: [String] = []
        var bits: [[UInt64]] = []
        var pruned: [[Int]] = []
        for (i, refs) in personKeys.enumerated() {
            var kept: [Int] = []
            for ref in refs where (global[ref.key] ?? 0) >= minimumSupport {
                let id: Int
                if let known = slot[ref.key] {
                    id = known
                } else {
                    id = names.count
                    slot[ref.key] = id
                    names.append(String(lowered[i][ref.start...ref.last]))
                    bits.append([UInt64](repeating: 0, count: width))
                }
                if bits[id][i / 64] & (UInt64(1) << UInt64(i % 64)) == 0 {
                    bits[id][i / 64] |= UInt64(1) << UInt64(i % 64)
                    kept.append(id)
                }
            }
            pruned.append(kept)
        }
        let globalCount = bits.map { $0.reduce(0) { $0 + $1.nonzeroBitCount } }
        // 機械の訳に在るか (残した並びだけ)。「利用者が直して入れた」(利用者の訳に在り、機械の訳に無い) を、ビットで数える
        var machineBits = [[UInt64]](repeating: [UInt64](repeating: 0, count: width), count: bits.count)
        for (i, entry) in all.enumerated() {
            for ref in pieceKeys(Array((entry.machine ?? "").lowercased())) {
                guard let id = slot[ref.key] else { continue }
                machineBits[id][i / 64] |= UInt64(1) << UInt64(i % 64)
            }
        }
        func count(_ a: [UInt64], _ b: [UInt64], inverted: Bool = false) -> Int {
            a.withUnsafeBufferPointer { pa in
                b.withUnsafeBufferPointer { pb in
                    var n = 0
                    for k in 0..<width { n &+= (pa[k] & (inverted ? ~pb[k] : pb[k])).nonzeroBitCount }
                    return n
                }
            }
        }
        // 候補を集める時の印 (原語ごとに番号を変える。集合を作り直さないため)
        var stamp = [Int](repeating: -1, count: names.count)
        var round = 0
        var byTerm: [String: Finding] = [:]
        var skipped: [Skipped] = []
        for (source, members) in groups.sorted(by: { $0.key < $1.key }) {
            guard members.count >= minimumSupport,
                  Double(members.count) <= commonRatio * Double(all.count),
                  isUsableTerm(source) else { continue }
            let need = Int((personRatio * Double(members.count)).rounded(.up))
            var memberBits = [UInt64](repeating: 0, count: width)
            for i in members { memberBits[i / 64] |= UInt64(1) << UInt64(i % 64) }
            // need 件以上の直しに在る並びは、初めの (件数 - need + 1) 件のどれかに必ず在る。候補は、そこからだけ作る
            round += 1
            var candidates: [Int] = []
            for i in members.prefix(members.count - need + 1) {
                for id in pruned[i] where stamp[id] != round {
                    stamp[id] = round
                    candidates.append(id)
                }
            }
            let outsideCount = all.count - members.count
            var kept: [String] = []
            for id in candidates where globalCount[id] >= need {
                let b = bits[id]
                guard count(b, memberBits) >= need else { continue }
                let piece = names[id]
                if japanese, !isJapaneseTerm(piece) { continue }
                guard isUsableTerm(piece) else { continue }
                // 直した数: 原語を含む直しのうち、利用者の訳に在り、機械の訳に無い物
                let fixedBits = (0..<width).map { b[$0] & ~machineBits[id][$0] }
                guard count(fixedBits, memberBits) >= minimumSupport else { continue }
                let outsideHits = count(b, memberBits, inverted: true)
                guard outsideCount == 0 || Double(outsideHits) <= outsideRatio * Double(outsideCount) else { continue }
                kept.append(piece)
            }
            // もっと長い候補に含まれる物は捨てる
            let longest = kept.filter { a in !kept.contains { b in b != a && b.count > a.count && has(b, a) } }
            guard let maxLength = longest.map(\.count).max() else { continue }
            let top = longest.filter { $0.count == maxLength }
            guard top.count == 1, let lower = top.first else {
                skipped.append(Skipped(source: source, candidates: top.sorted()))
                continue
            }
            // 案に出す書き方は、利用者の訳でいちばん多い書き方 (同じ数なら字の順)
            let term = displayForm(lower, in: members.map { all[$0].translation })
            let fixed = members.filter { has(all[$0].translation, term) && !has(all[$0].machine ?? "", term) }
            let p = members.filter { has(all[$0].translation, term) }.count
            let corrections = fixed.map { all[$0] }
            let finding = Finding(source: source, translation: term, machine: machineForm(corrections), group: members.count,
                                  personHits: p, corrections: corrections)
            if let other = byTerm[lower] {
                // 同じ訳語になる原語が複数: C の多い方。同じなら、語の数の多い方 (`fee` は `legal fee` にも当たるので、
                // `audit fee` を取る)。それも同じなら、字の多い方・字の順
                let wa = words(finding.source, language: finding.corrections.first?.sourceLanguage).count
                let wb = words(other.source, language: other.corrections.first?.sourceLanguage).count
                let better = finding.support != other.support ? finding.support > other.support
                    : wa != wb ? wa > wb
                    : finding.source.count != other.source.count ? finding.source.count > other.source.count
                    : finding.source < other.source
                if better { byTerm[lower] = finding }
            } else {
                byTerm[lower] = finding
            }
        }
        let found = byTerm.values.sorted { a, b in
            a.support != b.support ? a.support > b.support : (a.source, a.translation) < (b.source, b.translation)
        }
        return (found, skipped)
    }

    /// 小文字の並び lower の、訳の中での書き方のうち、いちばん多い物 (同じ数なら字の順。見つからなければ lower)
    static func displayForm(_ lower: String, in texts: [String]) -> String {
        var forms: [String: Int] = [:]
        for text in texts {
            var range = text.startIndex..<text.endIndex
            while let r = text.range(of: lower, options: [.caseInsensitive], range: range) {
                forms[String(text[r]), default: 0] += 1
                range = r.upperBound..<text.endIndex
            }
        }
        return forms.max { a, b in a.value != b.value ? a.value < b.value : a.key > b.key }?.key ?? lower
    }

    /// 機械の書き方 B: C の全部の機械の訳に在り、C のどの利用者の訳にも無い、いちばん長い字の並び (無ければ nil)
    static func machineForm(_ corrections: [RememberedTranslation]) -> String? {
        guard let shortest = corrections.compactMap(\.machine).min(by: { $0.count < $1.count }) else { return nil }
        let candidates = pieces(shortest).filter { piece in
            corrections.allSatisfy { has($0.machine ?? "", piece) && !has($0.translation, piece) }
        }
        return candidates.max { a, b in a.count != b.count ? a.count < b.count : a > b }
    }
}
