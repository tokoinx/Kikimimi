import Foundation

/// 決まりに添える例の文を、利用者の訳から選ぶ (LLM は使わない。同じ入力なら、同じ結果)。
/// 主の会話の試し (12-16) で、決まりの言葉に、利用者の訳の例を 3 つ添えると、4B も決まりを守った
public enum ImprovementExamples {
    /// 選ぶ数
    public static let count = 3
    /// これより少なく取れた時は、例なし (空) にする
    public static let minimum = 2
    /// 字で区切らない訳す先 (文末の鍵を、終わりの 1 字にする。長さの条件も違う)
    public static let characterTargets: Set<String> = ["ja", "zh", "ko"]
    /// 例の長さの範囲 (字): 字で区切らない訳す先と、ほか
    public static let characterRange = 8...40
    public static let wordRange = 20...90

    /// 例を選ぶ。pairs は訳す先の、取り分けていない直し (原文・機械の訳・利用者の訳)。
    /// matching が在れば、その利用者の訳が当たる物だけを候補にする。選んだ組を、選んだ順に返す (2 つに満たなければ空)。
    /// 例の文は `example(_:)` (利用者の訳の、前後の空白を取り、改行を含む空白をたたんだ物。ほかは 1 字も変えない)
    public static func choose(_ pairs: [ImprovementEvidence], target: String, count: Int = count,
                              matching: ((String) -> Bool)? = nil) -> [ImprovementEvidence] {
        let t = TranslationTarget.known(target) ?? TranslationTarget.normalized(target)
        let byCharacter = characterTargets.contains(t)
        let range = byCharacter ? characterRange : wordRange
        // 1. 候補: 利用者の訳が 1 行で、機械の訳と違い、長さが範囲の中 (条件が在れば、それに当たる物)。
        //    依頼の行で例を囲む字 (ja は 「 」、ほかは “ ”) を含む訳は、候補にしない (ほかの引用符は外さない)
        let quotes = TranslationRule.exampleQuotes(target: t)
        var seen = Set<String>()
        var candidates: [ImprovementEvidence] = []
        for pair in pairs {
            let person = pair.person.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !person.contains(where: \.isNewline) else { continue }
            let shown = example(pair)
            guard range.contains(shown.count), !shown.contains(quotes.open), !shown.contains(quotes.close),
                  shown != TranslationRule.cleanedExample(pair.machine),
                  matching?(person) ?? true,
                  seen.insert(shown).inserted else { continue }
            candidates.append(pair)
        }
        // 2・3. 文末の鍵ごとに分け、数の多い鍵から (同じ数なら鍵の字の順)、短い物 (同じ長さなら字の順) を 1 つずつ取る
        var groups: [String: [ImprovementEvidence]] = [:]
        for c in candidates { groups[endingKey(example(c), byCharacter: byCharacter), default: []].append(c) }
        let keys = groups.keys.sorted { a, b in
            let ca = groups[a]?.count ?? 0, cb = groups[b]?.count ?? 0
            return ca != cb ? ca > cb : a < b
        }
        for key in keys {
            groups[key]?.sort { a, b in
                let x = example(a), y = example(b)
                return x.count != y.count ? x.count < y.count : x < y
            }
        }
        var chosen: [ImprovementEvidence] = []
        var taken = Set<String>()
        var progressed = true
        while chosen.count < count, progressed {
            progressed = false
            for key in keys where chosen.count < count {
                // 先に取った例と、初めの 4 字が同じ物は飛ばして、その鍵の次の候補を見る
                guard let pick = groups[key]?.first(where: { c in
                    let s = example(c)
                    return !taken.contains(s) && !chosen.contains { String(example($0).prefix(4)) == String(s.prefix(4)) }
                }) else { continue }
                chosen.append(pick)
                taken.insert(example(pick))
                progressed = true
            }
        }
        // 4. 2 つ取れなければ、例なし
        return chosen.count >= minimum ? chosen : []
    }

    /// 組から作る例の文 (利用者の訳の、前後の空白を取り、改行を含む空白の連なりを 1 つにたたんだ物)
    public static func example(_ pair: ImprovementEvidence) -> String {
        TranslationRule.cleanedExample(pair.person)
    }

    /// 文末の鍵: 終わりの句読点・かっこ・空白を取った後の、終わりの 1 字 (字で区切らない訳す先) か、終わりの 1 語 (小文字)
    static func endingKey(_ text: String, byCharacter: Bool) -> String {
        let s = trimmedEnd(text)
        if byCharacter { return s.last.map(String.init) ?? "" }
        return (s.split(whereSeparator: { $0.isWhitespace }).last.map(String.init) ?? "").lowercased()
    }

    /// 終わりの句読点・かっこ・記号・空白と、異体字の印 (U+FE00〜FE0F・U+E0100〜E01EF)・ゼロ幅の接ぎ (U+200D) を取る。
    /// 結合文字の全部は取らない (濁点が落ちるため)
    static func trimmedEnd(_ text: String) -> String {
        var scalars = Substring(text).unicodeScalars
        while let last = scalars.last, ending.contains(last) { scalars.removeLast() }
        return String(scalars)
    }

    static let ending = CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines).union(.symbols)
        .union(CharacterSet(charactersIn: Unicode.Scalar(0xFE00)!...Unicode.Scalar(0xFE0F)!))
        .union(CharacterSet(charactersIn: Unicode.Scalar(0xE0100)!...Unicode.Scalar(0xE01EF)!))
        .union(CharacterSet(charactersIn: "\u{200D}"))
}
