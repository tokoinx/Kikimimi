import Foundation

/// 利用者の発言が「設定を変えて」と頼んでいるかを、LLM に短く聞く (チャットの答えに設定の印が在る回だけ)。
/// 依頼は、今の発言だけから作る (前のやり取り・読んだページ・LLM の答えは入れない。外から来た文や答えに動かされないため)。
/// 指示の文と例は英語と日本語で、LLM への物なので訳さない。この確かめの文は、画面にも履歴にも読み上げにも出さない
public enum ChatIntentCheck {
    /// 答えの上限 (トークン数)。yes か no の 1 語だけを出させる
    public static let maxTokens = 4

    /// 指示の文 (決まった英語)
    static let systemText = """
    You check one message that a user wrote to the assistant of a Mac app.
    Question: does the message ask to change a setting of the app (turn something on or off, switch a model, change a language, make it faster, and so on)?
    A question about what a setting does, or which value is good, is not a request. Talk that only mentions a setting is not a request.
    Answer with one word only: yes or no.
    """

    /// 手本 (発言 → yes / no)。日本語と英語
    static let examples: [LLMExample] = [
        LLMExample(user: "What is VAD?", assistant: "no"),
        LLMExample(user: "Turn VAD off", assistant: "yes"),
        LLMExample(user: "遅いので速くして", assistant: "yes"), // l10n: keep (LLM への手本)
        LLMExample(user: "ビーム幅はどれくらいがいい？", assistant: "no"), // l10n: keep (LLM への手本)
        LLMExample(user: "It's slow, make it faster", assistant: "yes"),
        LLMExample(user: "What beam width is good?", assistant: "no"),
    ]

    /// 依頼を作る。渡すのは、今の発言だけ
    public static func prompt(userText: String) -> LLMPrompt {
        let message = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        return LLMPrompt(system: systemText, user: "Message: " + message, maxTokens: maxTokens, examples: examples)
    }

    /// 答えを読む。小文字にして、頭が「yes」(その後は終わりか、字でない物) なら、頼んでいる。
    /// それ以外 (no・空・読めない物) は、頼んでいない扱い (札で確かめる側に倒す)
    public static func isRequested(_ answer: String) -> Bool {
        let text = answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard text.hasPrefix("yes") else { return false }
        let rest = text.dropFirst(3)
        guard let next = rest.unicodeScalars.first else { return true }
        return !CharacterSet.letters.contains(next) && !CharacterSet.decimalDigits.contains(next)
    }
}

/// チャットの答えの設定の印を、どう扱うか
public enum ChatCardDecision: Sendable, Equatable {
    /// 押さずに、すぐ当てる (当てられなければ、押すのを待つ札にする)
    case apply
    /// 押すのを待つ札にする
    case pendingCard
    /// 札を出さない (ページを読んだ回)
    case noCard
}

/// 「頼んだ設定をすぐ変える」の決まり (アプリは、ここで決めた事だけをする)
public enum ChatAutoApply {
    /// 決める。
    /// - この回にページを読んだ: 札を出さない (前からの守り)。
    /// - すぐ変えるが切: 札。
    /// - この会話のどこかでページを読んだ: 札 (外から来た文が、後の回の答えに残りうるため)。
    /// - 確かめの答えが「頼んでいる」: すぐ当てる。それ以外 (頼んでいない・読めない・確かめていない = nil): 札
    public static func decide(autoApply: Bool, pagesReadThisTurn: Bool, pagesReadInConversation: Bool,
                              intentRequested: Bool?) -> ChatCardDecision {
        if pagesReadThisTurn { return .noCard }
        guard autoApply, !pagesReadInConversation else { return .pendingCard }
        return intentRequested == true ? .apply : .pendingCard
    }

    /// 確かめの生成を走らせるか (すぐ変えるが入で、ページを読んでいない会話で、答えに設定の印が在る時だけ)
    public static func needsIntentCheck(autoApply: Bool, pagesReadThisTurn: Bool, pagesReadInConversation: Bool,
                                        hasProposals: Bool) -> Bool {
        autoApply && !pagesReadThisTurn && !pagesReadInConversation && hasProposals
    }
}
