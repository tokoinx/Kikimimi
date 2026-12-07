import Foundation

/// 1 回の答えで、押さずに始める「安全」の段の仕事は 1 つだけ、の決まり。
/// 「頼んでいるか」の確かめは発言ごとに 1 回で、印ごとではない。「英語に訳して」に LLM が
/// `[[set translationLanguage=en]]` `[[set autoTranslate=on]]` `[[do translate=en]]` と書くと、確かめの yes で 3 つとも当たり、
/// 頼んでいない `autoTranslate=on` (残る設定) まで変わってしまう。そこで、仕事 (`do`) が在る回は、初めの 1 つだけを行い、
/// ほかの「安全」の仕事と、全部の設定は、押すのを待つ札にする
public enum ChatSafeLimit {
    /// 段の種類
    public enum Kind: Sendable, Equatable {
        /// 設定の印 `set`
        case setting
        /// 仕事の印 `do` (訳・要約・議事録・監査・書き出し・名前)
        case job
        /// 数えない印: `open` (結果を選ぶだけ。後ろの行が働く結果を決めるので、仕事といっしょに走らせる)
        case free
    }

    /// 動作の印の種類 (`open` は数えない。ほかは仕事)
    public static func kind(of request: ChatActionRequest) -> Kind {
        request.name == "open" ? .free : .job
    }

    /// 段の並びの決まりの答えを直す。`kinds[i]` は、i 番目の段の種類。
    /// 対象は、決まりが「すぐ行う」と答えた、段が「安全」の物だけ (見せる・聞く・確認の段は、そのまま)。
    /// - 「安全」の仕事が 1 つ以上在る: 書かれた順の初めの仕事だけ、すぐ行う。ほかの「安全」の仕事と、「安全」の設定は待つ
    /// - 仕事が無く、設定だけ: そのまま (全部すぐ変える)
    /// - `.free` の段は、いつもそのまま
    /// 待たせた段には `heldBack` を付ける (`plan` は、それで後ろの段を止めない。設定の後に書かれた仕事も走る)
    public static func limit(_ steps: [ChatActionSequence.Step], kinds: [Kind]) -> [ChatActionSequence.Step] {
        precondition(steps.count == kinds.count, "steps and kinds must have the same length")
        func applies(_ i: Int) -> Bool { steps[i].risk == .safe && steps[i].decision == .apply }
        guard let first = steps.indices.first(where: { applies($0) && kinds[$0] == .job }) else { return steps }
        return steps.indices.map { i in
            guard applies(i), i != first, kinds[i] != .free else { return steps[i] }
            return ChatActionSequence.Step(risk: steps[i].risk, decision: .pendingCard, heldBack: true)
        }
    }
}
