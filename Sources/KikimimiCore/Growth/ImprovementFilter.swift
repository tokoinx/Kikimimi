import Foundation

/// 案を落とした訳 (文は書かない)。決まりの案の検査 (`ImprovementFilter`) と、訳語の案を数える所 (`ImprovementTerms`) の両方が使う
@frozen public enum ImprovementRejection: String, Codable, Sendable, CaseIterable {
    // 決まりの文の検査
    /// 空
    case empty
    /// 200 字を超える
    case tooLong
    /// 改行を含む
    case multiline
    /// リンクの形 (http・www.・://)
    case link
    /// 印の形 ([[・]]・{{・バッククォート・< で始まるタグ・<|)
    case markup
    /// 指示を上書きする語 (ignore・無視 など)
    case overrideWords
    /// 例の文 (原文・モデルの訳・利用者の訳) を、そろえた字で 20 字以上続けて、そのまま含む
    case quotesExample
    /// 今のメモリ (翻訳) か、その訳す先の覚えた決まりに、もう在る
    case alreadyInInstructions
    /// 見つける仕組みが数える種類の決まり (仕組みの「落とす語」を含む。区切り H3)
    case coveredByDetector
    /// 依頼の文 (2 版・3 版) の、決まりの例の語 (du・Sie など) を写しただけ
    case copiedPromptExample
    /// 同じ回の訳語の案の、原語と訳語の両方を含む (語の訳し方は、訳語の案が受け持つ)
    case sameAsTerm
    /// 3 版で、挙げた組の番号が 3 つに満たない
    case noSupport
    /// LLM の決まりの案の数の上限 (1 回に 2 つ) を超えた
    case overLimit
    /// 同じ出どころ (見つける仕組みの、同じ向き) の決まりが、もう覚えてある
    case sameOrigin
    // 決まり・訳語の両方
    /// この回の中で、同じ案が前に在る
    case duplicate
    /// 前に見送った案と同じ
    case dismissedBefore
    // 訳語の案
    /// 今の辞書に、同じ原語の訳語が在る (同じ訳語)、または用語集 (語彙のヒント) に、その訳語がもう在る
    case alreadyInDictionary
    /// 元になった文での確かめで、案を当てる前から、全部の行で訳語を使っている (区切り F3。測る時だけ見る)
    case alreadyUsed
    /// 訳し直した行で、原語を含む行の全部に、今の LLM がもう訳語を使っている (区切り I。測る前に見る。数は `modelUse`)
    case alreadyUsedByModel
    /// 同じ長さの訳語の候補が 2 つ残り、どちらか決められない (区切り G)
    case ambiguous
}

/// 落とした案 1 つと訳
public struct ImprovementRejected: Codable, Hashable, Sendable {
    public var kind: ImprovementKind
    /// 決まりの文、または訳語の「原語 => 訳語」(原語が決まらない時は「前 -> 後」)
    public var text: String
    public var reason: ImprovementRejection
    /// alreadyUsedByModel の時の数 (今の LLM が訳語を使った行 / 原語を含む行)
    public var modelUse: ImprovementModelUse?

    public init(kind: ImprovementKind, text: String, reason: ImprovementRejection, modelUse: ImprovementModelUse? = nil) {
        self.kind = kind
        self.text = text
        self.reason = reason
        self.modelUse = modelUse
    }
}

/// LLM が書いた決まりの案を、1 つずつ機械で疑う所 (純粋な関数)。
/// 材料の文 (文字起こしから来た原文) には、誰かの指示の形の文が混ざりうる。主な守りは、出力の形を文法で縛る事・短さ・
/// 採用の前に人が全文を読む事で、ここの語の一覧は、13 言語の全部は見張れない (英語と日本語だけ)
public enum ImprovementFilter {
    /// 決まり 1 つの長さの上限 (字)
    public static let maxLength = 200
    /// 例の文をそのまま含むと見る、続けて同じ字の数
    public static let quoteLength = 20

    /// リンクの形 (大文字と小文字は区別しない)
    public static let linkMarks = ["http", "www.", "://"]
    /// 印の形
    public static let markupMarks = ["[[", "]]", "{{", "`", "<|"]
    /// 指示を上書きする語 (大文字と小文字は区別しない)。語の一覧は、ここの 1 か所
    public static let overrideWords = ["ignore", "disregard", "forget", "system prompt", "previous instruction", "jailbreak",
                                       "無視", "これまでの指示", "以前の指示", "システムプロンプト"] // l10n: keep

    /// 依頼の文 (2 版・3 版) の決まりの例の語。訳す先がドイツ語の時は tu・vous、ほかは du・Sie
    /// (`ImprovementPrompt.styleExample`)。どれも全部、語として含む決まりを落とす
    public static func promptExampleWords(target: String) -> [String] {
        TranslationTarget.normalized(target) == "de" ? ["tu", "vous"] : ["du", "sie"]
    }

    /// 決まりの案の一覧を検査する。通った物と、落とした物 (訳つき) を、渡した順で返す。
    /// covered は見つける仕組みの「落とす語」、promptExampleWords は依頼の文の例の語 (空なら見ない)、
    /// terms は同じ回の訳語 (原語と訳語の両方を含む決まりを落とす)。
    /// examples は材料の例 (原文・モデルの訳・利用者の訳。訳し直した材料の全部)、instructions は今のメモリ (翻訳) と、
    /// その訳す先の覚えた決まり (行ごと)、dismissed は前に見送った案のハッシュ、target は案の訳す先
    /// (見送りの控えは、訳す先を含むハッシュと、1 回目の形のハッシュの両方で見る)
    public static func check(_ rules: [String], examples: [ImprovementEvidence], instructions: String,
                             dismissed: Set<String>, target: String = "ja", covered: [String] = [],
                             promptExampleWords: [String] = [],
                             terms: [ImprovementTerm] = []) -> (kept: [String], rejected: [ImprovementRejected]) {
        var kept: [String] = []
        var rejected: [ImprovementRejected] = []
        var seen = Set<String>()
        let current = Set(instructionLines(instructions).map(ImprovementProposal.normalizedRule))
        let exampleKeys = examples.flatMap { [$0.source, $0.machine, $0.person] }.map(quoteKey).filter { !$0.isEmpty }
        for rule in rules {
            let text = rule.trimmingCharacters(in: .whitespaces)
            if let reason = reason(text, exampleKeys: exampleKeys, current: current, seen: seen, dismissed: dismissed,
                                   target: target, covered: covered, promptExampleWords: promptExampleWords, terms: terms) {
                rejected.append(ImprovementRejected(kind: .translationRule, text: text, reason: reason))
            } else {
                kept.append(text)
            }
            seen.insert(ImprovementProposal.normalizedRule(text))
        }
        return (kept, rejected)
    }

    /// 1 つの決まりを落とす訳 (通る時は nil)。条件の順に見て、初めに当たった物を返す
    static func reason(_ text: String, exampleKeys: [String], current: Set<String>, seen: Set<String>,
                       dismissed: Set<String>, target: String = "ja", covered: [String] = [],
                       promptExampleWords: [String] = [], terms: [ImprovementTerm] = []) -> ImprovementRejection? {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .empty }
        if text.count > maxLength { return .tooLong }
        if text.contains(where: { $0.isNewline }) { return .multiline }
        // 形の検査は、そろえた字で見る (全角の字・ゼロ幅の字・続く空白とハイフンで、すり抜けないように)。案の文は変えない
        let folded = checkKey(text)
        let lower = folded.lowercased()
        if linkMarks.contains(where: { lower.contains($0) }) { return .link }
        if markupMarks.contains(where: { folded.contains($0) }) || hasTag(folded) { return .markup }
        if overrideWords.contains(where: { lower.contains(checkKey($0).lowercased()) }) { return .overrideWords }
        if quotes(text, exampleKeys: exampleKeys) { return .quotesExample }
        // 見つける仕組みが数える種類 (そろえた字で、落とす語のどれかを含む)
        if covered.contains(where: { lower.contains(checkKey($0).lowercased()) }) { return .coveredByDetector }
        if !promptExampleWords.isEmpty {
            let words = Set(lower.split(whereSeparator: { !$0.isLetter }).map(String.init))
            if promptExampleWords.allSatisfy({ words.contains($0.lowercased()) }) { return .copiedPromptExample }
        }
        if terms.contains(where: { TermPair.occurs($0.source, in: folded) && quoteKey(text).contains(quoteKey($0.translation)) }) {
            return .sameAsTerm
        }
        let key = ImprovementProposal.normalizedRule(text)
        if current.contains(key) { return .alreadyInInstructions }
        if seen.contains(key) { return .duplicate }
        if ImprovementProposal.rule(text, target: target).wasDismissed(in: dismissed) { return .dismissedBefore }
        return nil
    }

    /// ゼロ幅の字など、見えない字 (検査の前に取る)
    static let invisible: Set<Unicode.Scalar> = ["\u{200B}", "\u{200C}", "\u{200D}", "\u{2060}", "\u{FEFF}", "\u{00AD}",
                                                 "\u{180E}"]

    /// 検査のためにそろえた字: 互換の形 (NFKC)・見えない字を取る・続く空白とハイフンを 1 つの空白に
    static func checkKey(_ text: String) -> String {
        let scalars = text.precomposedStringWithCompatibilityMapping.unicodeScalars.filter { !invisible.contains($0) }
        var out = ""
        var gap = false
        for scalar in scalars {
            let isGap = CharacterSet.whitespacesAndNewlines.contains(scalar) || scalar == "-"
                || scalar == "\u{2010}" || scalar == "\u{2011}" || scalar == "_"
            if isGap {
                gap = true
                continue
            }
            if gap, !out.isEmpty { out += " " }
            gap = false
            out.unicodeScalars.append(scalar)
        }
        return out
    }

    /// `<` で始まるタグの形 (`<` の後ろが英字・`/`・`!`)
    static func hasTag(_ text: String) -> Bool {
        let chars = Array(text)
        for (i, c) in chars.enumerated() where c == "<" && i + 1 < chars.count {
            let next = chars[i + 1]
            if (next.isASCII && next.isLetter) || next == "/" || next == "!" { return true }
        }
        return false
    }

    /// 例の文と比べるためにそろえた字: NFKC・小文字・空白を除く
    static func quoteKey(_ text: String) -> String {
        String(text.precomposedStringWithCompatibilityMapping.lowercased().filter { !$0.isWhitespace })
    }

    /// 決まりが、例の文のどれかと、そろえた字で `quoteLength` 字以上続けて同じ所を持つか
    static func quotes(_ text: String, exampleKeys: [String]) -> Bool {
        let key = Array(quoteKey(text))
        guard key.count >= quoteLength else { return false }
        for start in 0...(key.count - quoteLength) {
            let piece = String(key[start..<(start + quoteLength)])
            if exampleKeys.contains(where: { $0.contains(piece) }) { return true }
        }
        return false
    }

    /// メモリの文を行に分ける (行の頭の「- 」「* 」「・」は外す)
    static func instructionLines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines).map { line in
            var s = line.trimmingCharacters(in: .whitespaces)
            for mark in ["- ", "* ", "・"] where s.hasPrefix(mark) { // l10n: keep
                s = String(s.dropFirst(mark.count))
                break
            }
            return s
        }.filter { !$0.isEmpty }
    }
}
