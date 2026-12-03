import Foundation

/// 言いよどみ (フィラー) を、表示と書き出しの文から除く。保存した区間の文は変えない (呼ぶ側が、写しの文に掛ける)。
/// 語の一覧は判定に使う語なので、訳さない (docs/L10N.md の「訳さない物」)。
///
/// 日本語: 言いよどみの音だけ (えー・えーと・えっと・あー・あのー・うーん・んー・そのー・まあ など)。
/// 前が文の頭・句読点・空白で、後ろが読点「、」か文の終わりの時だけ除く (後ろの読点も一緒に)。
/// 「あの」(長音なし)・「その」・「うん」・「はい」・「そうですね」は、意味を持つ事が多いので除かない。
///
/// 英語: um・umm・uh・uhh・er・erm・hmm。前が文の頭か空白で、後ろがカンマ・ピリオド・三点・文の終わりの時だけ除く。
/// 「you know」「I mean」「well」「so」「ah」は、除かない。
///
/// 除いた結果が空 (フィラーだけの行) になる時は、元の文をそのまま返す (行を消さない)
public enum FillerFilter {
    public static func strip(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        let work = NSMutableString(string: text)
        let japanese = stripJapanese(work)
        let english = stripEnglish(work)
        guard japanese || english else { return text }
        let tidy = tidyUp(work as String)
        // 句読点と空白しか残らない時も、フィラーだけの行とみなす
        let meaningful = tidy.unicodeScalars.contains { !punctuationAndSpaces.contains($0) }
        return meaningful ? tidy : text
    }

    // MARK: 日本語

    /// 日本語のフィラー。長い形を先に書く (「えーと」を「えー」より先に試す)
    private static let japanesePattern = try? NSRegularExpression(
        pattern: "(?:^|(?<=[、。！？!?\\s]))(?:えー+っ?と|えっと|えー+|あのー+|あのお|あのう|あー+|うーん|んー|そのー+|そのお|まあ|まー)(?:、|$)", // l10n: keep (判定に使う語)
        options: [.anchorsMatchLines])

    /// 日本語のフィラーを除く (後ろの読点も一緒に)。1 つでも除いたら true
    private static func stripJapanese(_ work: NSMutableString) -> Bool {
        guard let regex = japanesePattern else { return false }
        let matches = regex.matches(in: work as String, range: NSRange(location: 0, length: work.length))
        guard !matches.isEmpty else { return false }
        // 後ろから除く (前の位置がずれないように)
        for match in matches.reversed() {
            work.replaceCharacters(in: match.range, with: "")
        }
        return true
    }

    // MARK: 英語

    /// 英語のフィラー (大文字小文字を区別しない)。後ろは、カンマ・ピリオド・三点・文の終わり
    private static let englishPattern = try? NSRegularExpression(
        pattern: "(?:^|(?<=\\s))(?:umm?|uhh?|erm?|hmm+)(?=,|\\.|…|$)",
        options: [.anchorsMatchLines, .caseInsensitive])

    /// 英語のフィラーを除く。1 つでも除いたら true。
    /// - 後ろがカンマ: 語と、後ろのカンマ・空白を除く。前にもカンマが在る時 (「let me, um, go」) は、
    ///   前のカンマが文の最初の語の後ろ (「So, uh, first」) なら残し、そうでなければ前のカンマも除く (「let me go」)。
    /// - 後ろがピリオド・三点・文の終わり: 語と、前のカンマ・空白を除く (「I think, uh.」→「I think.」)。
    /// - 文の頭の語を除いた時は、続く語の頭を大文字にする (「Um, thank you」→「Thank you」)
    private static func stripEnglish(_ work: NSMutableString) -> Bool {
        guard let regex = englishPattern else { return false }
        let matches = regex.matches(in: work as String, range: NSRange(location: 0, length: work.length))
        guard !matches.isEmpty else { return false }
        for match in matches.reversed() {
            let start = match.range.location
            var end = match.range.location + match.range.length
            let followedByComma = end < work.length && work.character(at: end) == comma
            if followedByComma {
                end += 1
                while end < work.length, isSpace(work.character(at: end)) { end += 1 }
            }
            // 前の空白と、その前のカンマ
            var before = start
            while before > 0, isSpace(work.character(at: before - 1)) { before -= 1 }
            let precededByComma = before > 0 && work.character(at: before - 1) == comma
            var from = start
            if precededByComma {
                let commaAt = before - 1
                if !followedByComma {
                    // 「I think, uh.」: 前のカンマから除く
                    from = commaAt
                } else if !isAfterFirstWord(work, commaAt) {
                    // 「let me, um, go」: 前のカンマから、後ろのカンマ・空白まで除き、空白を 1 つ置く
                    work.replaceCharacters(in: NSRange(location: commaAt, length: end - commaAt), with: " ")
                    continue
                }
            }
            let atSentenceStart = isSentenceStart(work, start)
            work.replaceCharacters(in: NSRange(location: from, length: end - from), with: "")
            if atSentenceStart { capitalize(work, at: from) }
        }
        return true
    }

    private static let comma = UInt16(UInt8(ascii: ","))

    private static func isSpace(_ unit: UInt16) -> Bool {
        unit == 0x20 || unit == 0x09 || unit == 0x3000 || unit == 0xA0
    }

    /// 位置 at が文の頭か (文の始め・行の始め・文の終わりの印 . ! ? … 。の後の空白の後)
    private static func isSentenceStart(_ work: NSMutableString, _ at: Int) -> Bool {
        var i = at
        while i > 0, isSpace(work.character(at: i - 1)) { i -= 1 }
        guard i > 0 else { return true }
        let previous = work.character(at: i - 1)
        return previous == 0x0A || previous == 0x0D || previous == 0x2E || previous == 0x21 || previous == 0x3F
            || previous == 0x2026 || previous == 0x3002
    }

    /// カンマ (位置 commaAt) の前の語が、文の最初の語か
    private static func isAfterFirstWord(_ work: NSMutableString, _ commaAt: Int) -> Bool {
        var i = commaAt
        // 語を戻る
        while i > 0, !isSpace(work.character(at: i - 1)), work.character(at: i - 1) != 0x0A,
              work.character(at: i - 1) != comma {
            i -= 1
        }
        guard i < commaAt else { return false }
        return isSentenceStart(work, i)
    }

    /// 位置 at から最初の文字が英語の小文字なら、大文字にする
    private static func capitalize(_ work: NSMutableString, at: Int) {
        var i = at
        while i < work.length, isSpace(work.character(at: i)) { i += 1 }
        guard i < work.length else { return }
        let unit = work.character(at: i)
        guard unit >= 0x61, unit <= 0x7A else { return }
        work.replaceCharacters(in: NSRange(location: i, length: 1), with: String(UnicodeScalar(UInt8(unit - 0x20))))
    }

    // MARK: 整え

    private static let punctuationAndSpaces: CharacterSet = {
        var set = CharacterSet.whitespacesAndNewlines
        set.formUnion(CharacterSet(charactersIn: "、。，,.…！？!?"))
        return set
    }()

    /// 除いた後の整え (行ごと): 重なった読点・カンマを 1 つに、空白の重なりを 1 つに、頭と終わりに残った読点・カンマ・空白を除く。
    /// 元の文に在った「, …」などは、そのまま残す
    private static func tidyUp(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n").map { line -> String in
            var s = line
            s = replace(s, "、{2,}", "、")
            s = replace(s, ",(?:[ \\t]*,)+", ",")
            s = replace(s, "[ \\t\\u3000]{2,}", " ")
            s = replace(s, "^[ \\t\\u3000、,]+", "")
            s = replace(s, "[ \\t\\u3000、,]+$", "")
            return s
        }
        return lines.joined(separator: "\n")
    }

    private static func replace(_ text: String, _ pattern: String, _ template: String) -> String {
        text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }
}
