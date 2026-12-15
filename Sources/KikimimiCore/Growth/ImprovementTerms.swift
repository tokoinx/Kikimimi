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

    /// 日本語へ訳す時の訳語に使える字か: 漢字・カタカナ・「ー」・英数字 (全角も) だけ。ひらがな・空白・記号は使えない
    static func isJapaneseTerm(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { s in
            isKanji(s) || isKatakana(s) || (s.isASCII && CharacterSet.alphanumerics.contains(s))
                || (0xFF10...0xFF19).contains(s.value) || (0xFF21...0xFF3A).contains(s.value)
                || (0xFF41...0xFF5A).contains(s.value)
        }
    }

    // MARK: 訳語の候補

    /// 字の並びの前後の句読点・空白を取る
    static func trimmed(_ text: Substring) -> String {
        String(text).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines)
            .union(.symbols))
    }

    /// 文の中の、2〜20 字の字の並び (前後の句読点・空白を取った物。文字を 1 つは含む)
    static func pieces(_ text: String) -> Set<String> {
        let chars = Array(text)
        var out = Set<String>()
        for start in chars.indices {
            var end = start + minTermLength
            while end <= min(chars.count, start + maxTermLength) {
                let piece = trimmed(Substring(String(chars[start..<end])))
                if piece.count >= minTermLength, piece.count <= maxTermLength, piece.contains(where: \.isLetter) {
                    out.insert(piece)
                }
                end += 1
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
        let personPieces = all.map { pieces($0.translation) }
        var byTerm: [String: Finding] = [:]
        var skipped: [Skipped] = []
        for (source, members) in groups.sorted(by: { $0.key < $1.key }) {
            guard members.count >= minimumSupport,
                  Double(members.count) <= commonRatio * Double(all.count) else { continue }
            let need = Int((personRatio * Double(members.count)).rounded(.up))
            var counts: [String: Int] = [:]
            for i in members {
                for piece in personPieces[i] { counts[piece, default: 0] += 1 }
            }
            let memberSet = Set(members)
            let outside = all.indices.filter { !memberSet.contains($0) }
            var kept: [String] = []
            for (piece, p) in counts where p >= need {
                if japanese, !isJapaneseTerm(piece) { continue }
                let fixed = members.filter { has(all[$0].translation, piece) && !has(all[$0].machine ?? "", piece) }
                guard fixed.count >= minimumSupport else { continue }
                let outsideHits = outside.filter { personPieces[$0].contains(piece) }.count
                guard outside.isEmpty || Double(outsideHits) <= outsideRatio * Double(outside.count) else { continue }
                kept.append(piece)
            }
            // もっと長い候補に含まれる物は捨てる
            let longest = kept.filter { a in !kept.contains { b in b != a && b.count > a.count && has(b, a) } }
            guard let maxLength = longest.map(\.count).max() else { continue }
            let top = longest.filter { $0.count == maxLength }
            guard top.count == 1, let term = top.first else {
                skipped.append(Skipped(source: source, candidates: top.sorted()))
                continue
            }
            let fixed = members.filter { has(all[$0].translation, term) && !has(all[$0].machine ?? "", term) }
            let p = members.filter { has(all[$0].translation, term) }.count
            let corrections = fixed.map { all[$0] }
            let finding = Finding(source: source, translation: term, machine: machineForm(corrections), group: members.count,
                                  personHits: p, corrections: corrections)
            if let other = byTerm[term] {
                // 同じ訳語になる原語が複数: C の多い方。同じなら、語の数の多い方 (`fee` は `legal fee` にも当たるので、
                // `audit fee` を取る)。それも同じなら、字の多い方・字の順
                let wa = words(finding.source, language: finding.corrections.first?.sourceLanguage).count
                let wb = words(other.source, language: other.corrections.first?.sourceLanguage).count
                let better = finding.support != other.support ? finding.support > other.support
                    : wa != wb ? wa > wb
                    : finding.source.count != other.source.count ? finding.source.count > other.source.count
                    : finding.source < other.source
                if better { byTerm[term] = finding }
            } else {
                byTerm[term] = finding
            }
        }
        let found = byTerm.values.sorted { a, b in
            a.support != b.support ? a.support > b.support : (a.source, a.translation) < (b.source, b.translation)
        }
        return (found, skipped)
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
