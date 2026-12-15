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
    /// 見た行の数 (利用者の訳と機械の訳を組で見た行。古い結果では nil)
    public var lines: Int?

    public init(origin: String, text: String, personHits: Int, personCounted: Int, machineHits: Int, machineCounted: Int,
                lines: Int? = nil) {
        self.origin = origin
        self.text = text
        self.personHits = personHits
        self.personCounted = personCounted
        self.machineHits = machineHits
        self.machineCounted = machineCounted
        self.lines = lines
    }

    /// 訳が、見つけた書き方に当たるか (出どころの id で、仕組みの見分け方を引く)
    public func matches(_ translation: String) -> Bool {
        StyleDetector.matches(origin: origin, translation)
    }
}

/// 見つける時に数える訳: 同じ行の、利用者の訳と今の機械の訳の組 (区切り I。両方を同じ行で数える)
public struct StyleInput: Sendable {
    public struct Pair: Sendable, Equatable {
        public var person: String
        public var machine: String

        public init(person: String, machine: String) {
            self.person = person
            self.machine = machine
        }
    }

    public var pairs: [Pair]

    public init(pairs: [Pair]) {
        self.pairs = pairs
    }

    /// 並べた 2 つを、同じ位置どうしで組にする (長い方の余りは使わない)
    public init(person: [String], machine: [String]) {
        pairs = zip(person, machine).map { Pair(person: $0, machine: $1) }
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

    static let politeEndings = ["ます", "です", "ません", "ました", "でした", "ましょう", "でしょう", "ください", "下さい"]
    /// 敬体の語の後ろに付く語 (長い物から当てる)。終わりから 2 回まで外して見る
    static let trailingWords = ["けれども", "けれど", "けど", "ので", "から", "よね", "が", "か", "ね", "よ", "し"]

    /// 文の終わり方。
    /// 1. NFC にそろえ、終わりの句読点・かっこ・記号・空白・異体字の印・ゼロ幅の接ぎを取る。
    /// 2. 終わりから「けれども・けど・ので・から・が・か・ね・よ・し」などを 2 回まで外しながら見て、外す前・1 回・2 回の
    ///    どれかが敬体の語 (ます・です・ました・ください など) で終われば敬体。
    /// 3. そうでなく、外す前の文の終わりの字がひらがななら常体。どちらでもない (体言止めなど) は nil
    public static func japaneseEnding(_ text: String) -> JapaneseEnding? {
        let base = ImprovementExamples.trimmedEnd(text.precomposedStringWithCanonicalMapping)
        var s = base
        for round in 0...2 {
            if politeEndings.contains(where: { s.hasSuffix($0) }) { return .polite }
            guard round < 2, let w = trailingWords.first(where: { s.hasSuffix($0) && s.count > $0.count }) else { break }
            s = ImprovementExamples.trimmedEnd(String(s.dropLast(w.count)))
        }
        if let last = base.unicodeScalars.last, ImprovementTerms.isHiragana(last) { return .plain }
        return nil
    }

    static let japaneseEndings = StyleDetector(
        id: "ja.endings",
        targets: ["ja"],
        exclusionPhrase: "sentence endings or the level of politeness (desu/masu or da/dearu style)",
        coveredWords: ["です・ます", "ですます", "だ・である", "である調", "常体", "敬体", "丁寧", "敬語",
                       "polite", "plain form", "desu", "masu", "formal",
                       "文末", "語尾", "断定調", "だ調", "です調", "ます調",
                       "casual", "keigo", "honorific", "sentence ending"],
        detectBody: { input in
            // 両方を、同じ行で数える。分けられた数が、利用者の側・機械の側のどちらも 5 以上の時だけ見つける
            let person = input.pairs.compactMap { StyleDetector.japaneseEnding($0.person) }
            let machine = input.pairs.compactMap { StyleDetector.japaneseEnding($0.machine) }
            guard person.count >= StyleDetector.endingsMinimum, machine.count >= StyleDetector.endingsMinimum else { return nil }
            for (style, origin, text) in [(StyleDetector.JapaneseEnding.plain, "ja.endings.plain", StyleDetector.plainRuleText),
                                          (StyleDetector.JapaneseEnding.polite, "ja.endings.polite", StyleDetector.politeRuleText)] {
                let p = person.filter { $0 == style }.count
                let m = machine.filter { $0 == style }.count
                let pr = Double(p) / Double(person.count), mr = Double(m) / Double(machine.count)
                // 小数の誤差で、ちょうど 30 ポイントの差を落とさないように、少し緩める
                if pr >= StyleDetector.endingsPersonRatio - 1e-9, pr - mr >= StyleDetector.endingsGap - 1e-9 {
                    return StyleFinding(origin: origin, text: text, personHits: p, personCounted: person.count,
                                        machineHits: m, machineCounted: machine.count, lines: input.pairs.count)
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
