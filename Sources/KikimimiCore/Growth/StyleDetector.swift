import Foundation

/// 書き方の癖を、コードが数えて見つけた物 (LLM は使わない)
public struct StyleFinding: Codable, Hashable, Sendable {
    /// 出どころの id (例: `ja.endings.plain`)。決まりの `origin` になる
    public var origin: String
    /// 決まりの言葉 (LLM へ渡す材料。画面の言語では訳さない)
    public var text: String
    /// 利用者の訳で当たった数 / 数えた数
    public var personHits: Int
    public var personCounted: Int
    /// 機械の訳で当たった数 / 数えた数
    public var machineHits: Int
    public var machineCounted: Int

    public init(origin: String, text: String, personHits: Int, personCounted: Int, machineHits: Int, machineCounted: Int) {
        self.origin = origin
        self.text = text
        self.personHits = personHits
        self.personCounted = personCounted
        self.machineHits = machineHits
        self.machineCounted = machineCounted
    }

    /// 訳が、見つけた書き方に当たるか (出どころの id で、仕組みの見分け方を引く)
    public func matches(_ translation: String) -> Bool {
        StyleDetector.matches(origin: origin, translation)
    }
}

/// 見つける時に数える訳 (利用者の訳と、機械の訳)
public struct StyleInput: Sendable {
    public var person: [String]
    public var machine: [String]

    public init(person: [String], machine: [String]) {
        self.person = person
        self.machine = machine
    }
}

/// 書き方の癖を見つける仕組み (表に並べる形。後で足せるように)
public struct StyleDetector: Sendable {
    /// 仕組みの id (例: `ja.endings`)。見つけた物の出どころの id は、これに向きを足した物 (`ja.endings.plain`)
    public let id: String
    /// 当てはまる訳す先
    public let targets: Set<String>
    /// LLM に決まりを書かせる依頼に足す、断りの句 (英語。「Do not write rules about <句>; ...」)
    public let exclusionPhrase: String
    /// LLM の決まりを落とす語 (`coveredByDetector`。この語のどれかを含む決まりは、この仕組みが数える種類)
    public let coveredWords: [String]
    let detectBody: @Sendable (StyleInput) -> StyleFinding?
    let matchBody: @Sendable (_ origin: String, _ translation: String) -> Bool?

    /// 訳す先 target に当てはまるなら、見つけた物を返す
    public func detect(_ input: StyleInput, target: String) -> StyleFinding? {
        guard applies(to: target) else { return nil }
        return detectBody(input)
    }

    public func applies(to target: String) -> Bool {
        targets.contains(TranslationTarget.known(target) ?? "")
    }

    /// 出どころの id が、この仕組みの物か
    public func owns(origin: String) -> Bool {
        origin.hasPrefix(id + ".")
    }

    /// 入っている仕組みの全部 (今は、日本語の文末だけ)
    public static let all: [StyleDetector] = [japaneseEndings]

    /// 訳す先 target に当てはまる仕組み
    public static func applicable(to target: String) -> [StyleDetector] {
        all.filter { $0.applies(to: target) }
    }

    /// 出どころの id の仕組みを引き、訳がその書き方に当たるかを見る (知らない id は false)
    public static func matches(origin: String, _ translation: String) -> Bool {
        for d in all where d.owns(origin: origin) {
            if let r = d.matchBody(origin, translation) { return r }
        }
        return false
    }

    /// 出どころの id の仕組み
    public static func detector(owning origin: String) -> StyleDetector? {
        all.first { $0.owns(origin: origin) }
    }

    // MARK: 日本語の文末 (ja.endings)

    /// 日本語の文の終わり方
    public enum JapaneseEnding: Sendable, Equatable {
        /// です・ます調 (敬体)
        case polite
        /// だ・である調 (常体)
        case plain
    }

    /// 数える件数の下限・利用者の訳の割合の下限・機械の訳との差の下限。
    /// 主の会話が決めた値 (測って決めた値ではない)
    public static let endingsMinimum = 5
    public static let endingsPersonRatio = 0.8
    public static let endingsGap = 0.3

    /// 決まりの言葉 (LLM へ渡す材料なので、画面の言語では訳さない)
    public static let plainRuleText = "文の終わりは、だ・である調 (常体) にする。です・ます調にしない。"
    public static let politeRuleText = "文の終わりは、です・ます調 (敬体) にする。だ・である調にしない。"

    static let politeEndings = ["ます", "です", "ません", "ました", "でした", "ましょう", "でしょう", "ください"]
    static let finalParticles = ["よね", "か", "ね", "よ"]

    /// 文の終わり方: 終わりの句読点・かっこ・空白を取り、「か・ね・よ・よね」が付いていれば取った後で見る。
    /// 敬体の語で終われば敬体、そうでなく終わりの字がひらがなら常体、どちらでもない (体言止めなど) は nil
    public static func japaneseEnding(_ text: String) -> JapaneseEnding? {
        var s = ImprovementExamples.trimmedEnd(text)
        if let p = finalParticles.first(where: { s.hasSuffix($0) && s.count > $0.count }) {
            s = String(s.dropLast(p.count))
            s = ImprovementExamples.trimmedEnd(s)
        }
        if politeEndings.contains(where: { s.hasSuffix($0) }) { return .polite }
        if let last = s.unicodeScalars.last, ImprovementTerms.isHiragana(last) { return .plain }
        return nil
    }

    static let japaneseEndings = StyleDetector(
        id: "ja.endings",
        targets: ["ja"],
        exclusionPhrase: "sentence endings or the level of politeness (desu/masu or da/dearu style)",
        coveredWords: ["です・ます", "ですます", "だ・である", "である調", "常体", "敬体", "丁寧", "敬語",
                       "polite", "plain form", "desu", "masu", "formal"],
        detectBody: { input in
            let person = input.person.compactMap(StyleDetector.japaneseEnding)
            let machine = input.machine.compactMap(StyleDetector.japaneseEnding)
            guard person.count >= StyleDetector.endingsMinimum, !machine.isEmpty else { return nil }
            for (style, origin, text) in [(StyleDetector.JapaneseEnding.plain, "ja.endings.plain", StyleDetector.plainRuleText),
                                          (StyleDetector.JapaneseEnding.polite, "ja.endings.polite", StyleDetector.politeRuleText)] {
                let p = person.filter { $0 == style }.count
                let m = machine.filter { $0 == style }.count
                let pr = Double(p) / Double(person.count), mr = Double(m) / Double(machine.count)
                // 小数の誤差で、ちょうど 30 ポイントの差を落とさないように、少し緩める
                if pr >= StyleDetector.endingsPersonRatio - 1e-9, pr - mr >= StyleDetector.endingsGap - 1e-9 {
                    return StyleFinding(origin: origin, text: text, personHits: p, personCounted: person.count,
                                        machineHits: m, machineCounted: machine.count)
                }
            }
            return nil
        },
        matchBody: { origin, translation in
            switch origin {
            case "ja.endings.plain": return StyleDetector.japaneseEnding(translation) == .plain
            case "ja.endings.polite": return StyleDetector.japaneseEnding(translation) == .polite
            default: return nil
            }
        }
    )
}
