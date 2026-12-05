import Foundation

/// 読み上げる前の文の直し: コード・記号の印・URL を読まず、空白をまとめる
public enum SpeechText {
    /// ``` で囲んだコードを外す (閉じていない ``` は、そこから終わりまでをコードとみなして外す)
    public static func removingCode(_ text: String) -> String {
        var result = ""
        var rest = Substring(text)
        while let open = rest.range(of: "```") {
            result += rest[..<open.lowerBound]
            let after = rest[open.upperBound...]
            guard let close = after.range(of: "```") else { return result }
            rest = after[close.upperBound...]
        }
        result += rest
        return result
    }

    /// 読み上げる形にする: コード (```) を外し、URL を外し、`*`・`_`・`#`・`>`・バッククォートの印を外し、空白をまとめる
    public static func plain(_ text: String) -> String {
        var text = removingCode(text)
        // URL は読まない (長く、意味の無い音になるため)
        text = text.replacingOccurrences(of: #"(https?://|www\.)[^\s)\]>」』]+"#, with: " ", options: .regularExpression)
        // 印の記号を外す
        text = text.replacingOccurrences(of: #"[*_#>`]"#, with: "", options: .regularExpression)
        // 空白 (改行を含む) をまとめる
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// 少しずつ伸びる答えの見える文から、新しく終わった文だけを切り出す (文ごとに読み上げるため)。
/// 返す文は、SpeechText.plain を通した物 (空になった文は返さない)
public struct ReadAloudChunker: Sendable {
    /// これより短い切れ端 (字の数) は、次の文とつないで読む (「はい。」だけを 1 つにしない)
    public static let minimumLength = 8

    /// コードを外した文のうち、もう切り出した所の長さ (字の数)
    private var consumed = 0
    /// 短いので、まだ返していない切れ端
    private var carry = ""

    public init() {}

    /// 見える文 (visiblePrefix を通した物) を受け取り、新しく終わった文を返す。final なら、残りを全部返す。
    /// 前の文の続きでない文 (書き換え) が来ても、すでに切り出した長さより先だけを見る (2 度読まない)
    public mutating func take(_ visible: String, final: Bool) -> [String] {
        let chars = Array(SpeechText.removingCode(visible))
        guard consumed < chars.count || (final && !carry.isEmpty) else { return [] }
        var out: [String] = []
        var start = min(consumed, chars.count)
        var index = start
        while index < chars.count {
            let c = chars[index]
            var ends = false
            if c == "\n" || "。！？".contains(c) {
                ends = true
            } else if ".!?".contains(c) {
                // 半角は、後ろが空白か、文の終わり (final の時だけ。途中では、続きが来るかもしれない: 「3.5」など)
                if index + 1 < chars.count {
                    ends = chars[index + 1].isWhitespace
                } else {
                    ends = final
                }
            }
            index += 1
            guard ends else { continue }
            // 閉じのかっこ・引用符は、前の文に付ける
            while index < chars.count, "」』)）\"'”’".contains(chars[index]) { index += 1 }
            emit(String(chars[start..<index]), force: false, into: &out)
            start = index
        }
        consumed = start
        if final {
            emit(String(chars[start..<chars.count]), force: true, into: &out)
            consumed = chars.count
        }
        return out
    }

    private mutating func emit(_ piece: String, force: Bool, into out: inout [String]) {
        let text = carry + piece
        let plain = SpeechText.plain(text)
        if !force, plain.count < Self.minimumLength {
            carry = text
            return
        }
        carry = ""
        if !plain.isEmpty { out.append(plain) }
    }
}
