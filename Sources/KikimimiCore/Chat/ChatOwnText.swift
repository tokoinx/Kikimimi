import Foundation

/// 発言が、頼みの文のほかに、まとまった文 (貼り付けた文など) を持っているかの見立て (状態を持たない決まり)。
/// 持っている時、利用者が指しているのは、その文かもしれない (「この文を訳して: …」)。
/// LLM と頼みの確かめは、これを取り違える事が在るので、アプリは、設定も仕事も押さずには当てず、札で待つ
public enum ChatOwnText {
    /// 分けた部分の字の数の合計が、これ以上なら、まとまった文を持つと見る (仮の値)
    public static let minTotalCharacters = 20

    /// 発言を、改行と「:」「：」で分けた、空でない部分 (前後の空白は除く)。
    /// 半角の「:」は、前後が両方とも数字の時 (時刻 10:30) と、すぐ後ろが「/」の時 (https://) は分けない
    public static func parts(of message: String) -> [String] {
        let characters = Array(message)
        var parts: [String] = []
        var current = ""
        for index in characters.indices {
            let character = characters[index]
            var splits = false
            // \u{FF1A} = 全角の「：」
            if character.isNewline || character == "\u{FF1A}" {
                splits = true
            } else if character == ":" {
                let before = index > characters.startIndex ? characters[index - 1] : nil
                let after = index + 1 < characters.endIndex ? characters[index + 1] : nil
                let isTime = before?.isNumber == true && after?.isNumber == true
                let isLink = after == "/"
                splits = !isTime && !isLink
            }
            if splits {
                parts.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        parts.append(current)
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// 発言そのものが、この字数以上なら、分かれ目が無くても、まとまった文を持つと見る (仮の値)。
    /// アプリへの頼みは短い。長い発言は、貼った文か、話の中身を持っている事が多い
    public static let longMessageCharacters = 200

    /// 長い発言 (`longMessageCharacters` 字以上)。または、部分が 2 つ以上で、字の数の合計が `minTotalCharacters` 以上
    public static func hasOwnText(_ message: String) -> Bool {
        if message.trimmingCharacters(in: .whitespacesAndNewlines).count >= longMessageCharacters { return true }
        let pieces = parts(of: message)
        return pieces.count >= 2 && pieces.reduce(0) { $0 + $1.count } >= minTotalCharacters
    }
}
