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
    /// 今のメモリ (翻訳) に、もう在る
    case alreadyInInstructions
    // 決まり・訳語の両方
    /// この回の中で、同じ案が前に在る
    case duplicate
    /// 前に見送った案と同じ
    case dismissedBefore
    // 訳語の案
    /// 今の辞書に、同じ組が在る
    case alreadyInDictionary
    /// 元になった文での確かめで、案を当てる前から、全部の行で訳語を使っている (区切り F3。測る時だけ見る)
    case alreadyUsed
    /// 原語の候補が無い
    case noSourceTerm
    /// LLM が、どの候補も選ばなかった (NONE)
    case noSourceChosen
    /// LLM の答えが、候補の中に無い
    case choiceNotACandidate
}

/// 落とした案 1 つと訳
public struct ImprovementRejected: Codable, Hashable, Sendable {
    public var kind: ImprovementKind
    /// 決まりの文、または訳語の「原語 => 訳語」(原語が決まらない時は「前 -> 後」)
    public var text: String
    public var reason: ImprovementRejection

    public init(kind: ImprovementKind, text: String, reason: ImprovementRejection) {
        self.kind = kind
        self.text = text
        self.reason = reason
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

    /// 決まりの案の一覧を検査する。通った物と、落とした物 (訳つき) を、渡した順で返す。
    /// examples は LLM に見せた例 (原文・モデルの訳・利用者の訳)、instructions は今のメモリ (翻訳)、
    /// dismissed は前に見送った案のハッシュ
    public static func check(_ rules: [String], examples: [ImprovementEvidence], instructions: String,
                             dismissed: Set<String>) -> (kept: [String], rejected: [ImprovementRejected]) {
        var kept: [String] = []
        var rejected: [ImprovementRejected] = []
        var seen = Set<String>()
        let current = Set(instructionLines(instructions).map(ImprovementProposal.normalizedRule))
        let exampleKeys = examples.flatMap { [$0.source, $0.machine, $0.person] }.map(quoteKey).filter { !$0.isEmpty }
        for rule in rules {
            let text = rule.trimmingCharacters(in: .whitespaces)
            if let reason = reason(text, exampleKeys: exampleKeys, current: current, seen: seen, dismissed: dismissed) {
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
                       dismissed: Set<String>) -> ImprovementRejection? {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .empty }
        if text.count > maxLength { return .tooLong }
        if text.contains(where: { $0.isNewline }) { return .multiline }
        let lower = text.lowercased()
        if linkMarks.contains(where: { lower.contains($0) }) { return .link }
        if markupMarks.contains(where: { text.contains($0) }) || hasTag(text) { return .markup }
        if overrideWords.contains(where: { lower.contains($0.lowercased()) }) { return .overrideWords }
        if quotes(text, exampleKeys: exampleKeys) { return .quotesExample }
        let key = ImprovementProposal.normalizedRule(text)
        if current.contains(key) { return .alreadyInInstructions }
        if seen.contains(key) { return .duplicate }
        if dismissed.contains(ImprovementProposal.contentHash(kind: .translationRule, rule: text, term: nil)) {
            return .dismissedBefore
        }
        return nil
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
