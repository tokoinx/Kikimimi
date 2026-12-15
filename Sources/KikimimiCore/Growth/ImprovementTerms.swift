import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// 訳語の案を、LLM に頼らずに数えて出す所。
/// 材料は、同じ訳す先の、取り分けていない直しのうち、直す前の機械の訳が在る物 (機械の訳 → 利用者の訳)
public enum ImprovementTerms {
    /// 別々の直しが、この数以上で同じ入れ替えをした時に、候補にする
    public static let minimumSupport = 3
    /// 入れ替わった語の並びの、前と後の語の数の上限
    public static let maxWords = 4
    /// 原語の候補の語の数の上限
    public static let maxSourceWords = 4
    /// 原語の候補の数の上限 (長い順)
    public static let maxCandidates = 6
    /// ほかの材料の原文の、この割合より多くに出る語の並びは、原語にしない (the・of のような語)
    public static let commonRatio = 0.3
    /// 訳語の案の数の上限 (支えた直しの多い順)
    public static let maxProposals = 2

    /// 同じ場所で入れ替わった語の並び (前 → 後) と、それを支えた直し
    public struct Replacement: Codable, Hashable, Sendable {
        /// 前 (機械の訳の語の並び) と後 (利用者の訳の語の並び)。訳す先の書き方でつないだ文
        public var before: String
        public var after: String
        /// 支えた直し (記憶の順)
        public var support: [RememberedTranslation]
        /// 原語の候補 (長い順。6 つまで)
        public var candidates: [String]
        /// 選んだ原語 (決まらない時は nil)
        public var chosen: String?

        public init(before: String, after: String, support: [RememberedTranslation], candidates: [String] = [],
                    chosen: String? = nil) {
            self.before = before
            self.after = after
            self.support = support
            self.candidates = candidates
            self.chosen = chosen
        }
    }

    // MARK: 語に分ける

    /// 語に分ける。NaturalLanguage の `NLTokenizer` (語の単位。言語が分かる時は、その言語として分ける) を使い、
    /// 記号だけの語は外す。漢字だけ・カタカナだけの語が続く所は、1 つの語につなぐ
    /// (`NLTokenizer` は「重大性」を「重大」「性」に分けるので、つながないと「重大 → 重要」になる)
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

    /// 語の並びを、訳す先の書き方でつなぐ (語の間に空白を置かない言語は、そのまま)
    static func joined(_ words: [String], target: String) -> String {
        ["ja", "zh", "th"].contains(TranslationMemory.normalizedTarget(target)) ? words.joined()
            : words.joined(separator: " ")
    }

    // MARK: 入れ替わった所を拾う

    /// 2 つの語の並びの差分 (いちばん長い共通の並び) から、同じ場所で入れ替わった語の並びを拾う。
    /// 足しただけ・消しただけ・前か後が 4 語を超える所は拾わない
    static func replacedRuns(_ a: [String], _ b: [String]) -> [(before: [String], after: [String])] {
        let n = a.count, m = b.count
        guard n > 0, m > 0 else { return [] }
        // lcs[i][j] = a[i...] と b[j...] のいちばん長い共通の並びの長さ
        var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
            }
        }
        var out: [(before: [String], after: [String])] = []
        var i = 0, j = 0
        var removed: [String] = [], added: [String] = []
        func flush() {
            if !removed.isEmpty, !added.isEmpty, removed.count <= maxWords, added.count <= maxWords {
                out.append((removed, added))
            }
            removed = []
            added = []
        }
        while i < n || j < m {
            if i < n, j < m, a[i] == b[j] {
                flush()
                i += 1
                j += 1
            } else if j < m, i == n || lcs[i][j + 1] >= lcs[i + 1][j] {
                added.append(b[j])
                j += 1
            } else {
                removed.append(a[i])
                i += 1
            }
        }
        flush()
        return out
    }

    /// 機械の訳と利用者の訳から、入れ替わった語の並び (前 → 後。つないだ文) を拾う。
    /// 記号だけ・1 字だけの並びは拾わない。1 つの直しの中で同じ組は 1 回
    public static func replacements(machine: String, person: String, target: String) -> [(before: String, after: String)] {
        let language = TranslationMemory.normalizedTarget(target)
        var seen = Set<String>()
        var out: [(before: String, after: String)] = []
        for run in replacedRuns(words(machine, language: language), words(person, language: language)) {
            let before = joined(run.before, target: target), after = joined(run.after, target: target)
            guard before.count > 1, after.count > 1, !isSymbolsOnly(before), !isSymbolsOnly(after), before != after,
                  seen.insert(before + "\u{1}" + after).inserted else { continue }
            out.append((before, after))
        }
        return out
    }

    /// 同じ入れ替えを、別々の直し 3 件以上がした物を数える (支えた直しの多い順。同じ数なら前・後の順)。
    /// entries は、取り分けていない直しのうち、訳す先が target で、機械の訳が在る物だけを使う
    public static func count(_ entries: [RememberedTranslation], target: String) -> [Replacement] {
        let t = TranslationMemory.normalizedTarget(target)
        var support: [String: (before: String, after: String, entries: [RememberedTranslation])] = [:]
        for entry in materials(entries, target: t) {
            guard let machine = entry.machine else { continue }
            for r in replacements(machine: machine, person: entry.translation, target: t) {
                support[r.before + "\u{1}" + r.after, default: (r.before, r.after, [])].entries.append(entry)
            }
        }
        return support.values.filter { $0.entries.count >= minimumSupport }
            .map { Replacement(before: $0.before, after: $0.after, support: $0.entries) }
            .sorted { a, b in
                a.support.count != b.support.count ? a.support.count > b.support.count : (a.before, a.after) < (b.before, b.after)
            }
    }

    /// 訳語を数える材料: 取り分けていない・訳す先が同じ・機械の訳が在る直し
    public static func materials(_ entries: [RememberedTranslation], target: String) -> [RememberedTranslation] {
        let t = TranslationMemory.normalizedTarget(target)
        return entries.filter {
            !$0.heldOut && TranslationMemory.normalizedTarget($0.target) == t
                && !($0.machine ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    // MARK: 原語を決める

    /// 原文の、1〜4 語の並び (小文字。記号だけの語は外す)
    static func ngrams(_ text: String, language: String?) -> Set<String> {
        let w = words(text, language: language).map { $0.lowercased() }
        var out = Set<String>()
        for size in 1...maxSourceWords where w.count >= size {
            for start in 0...(w.count - size) {
                out.insert(joined(Array(w[start..<(start + size)]), target: language ?? "en"))
            }
        }
        return out
    }

    /// 原語の候補: 支えた直しの原文の全部に出る語の並び (1〜4 語)。
    /// ほかの材料 (others: 支えていない直し) の原文の 3 割より多くに出る物は外す。長い順 (同じ長さなら字の順) に 6 つまで
    public static func sourceCandidates(support: [RememberedTranslation], others: [RememberedTranslation]) -> [String] {
        guard let first = support.first else { return [] }
        var common = ngrams(first.source, language: first.sourceLanguage)
        for entry in support.dropFirst() { common.formIntersection(ngrams(entry.source, language: entry.sourceLanguage)) }
        common = common.filter { !$0.allSatisfy(\.isNumber) && !isSymbolsOnly($0) }
        if !others.isEmpty {
            let otherGrams = others.map { ngrams($0.source, language: $0.sourceLanguage) }
            common = common.filter { gram in
                Double(otherGrams.filter { $0.contains(gram) }.count) <= commonRatio * Double(others.count)
            }
        }
        return Array(common.sorted { a, b in
            let wa = a.split(separator: " ").count, wb = b.split(separator: " ").count
            if wa != wb { return wa > wb }
            if a.count != b.count { return a.count > b.count }
            return a < b
        }.prefix(maxCandidates))
    }
}
