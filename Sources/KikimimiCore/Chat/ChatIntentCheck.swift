import Foundation

/// 利用者の発言が「設定を変えて・何かをして」と頼んでいるかを、LLM に短く聞く (チャットの答えに、設定の印か「安全」の段の動作が在る回だけ)。
/// 依頼は、今の発言だけから作る (前のやり取り・読んだページ・LLM の答えは入れない。外から来た文や答えに動かされないため)。
/// 指示の文と例は英語と日本語で、LLM への物なので訳さない。この確かめの文は、画面にも履歴にも読み上げにも出さない
public enum ChatIntentCheck {
    /// 答えの上限 (トークン数)。yes か no の 1 語だけを出させる
    public static let maxTokens = 4

    /// 指示の文 (決まった英語)
    static let systemText = """
    You check one message that a user wrote to the assistant of a Mac transcription app.
    Question: does the message ask the app to do or change something now (change a setting, download or switch a model, open, translate, summarize, write minutes, export or rename a recording, and so on)?
    A question about what something is, what the app can do, what is downloaded, or which value is good, is not a request. Talk that only mentions a feature is not a request.
    Answer with one word only: yes or no.
    """

    /// 答えを yes か no の 1 語に縛る文法
    public static let grammar = "root ::= \"yes\" | \"no\""

    /// 手本 (発言 → yes / no)。日本語と英語
    static let examples: [LLMExample] = [
        LLMExample(user: "What is VAD?", assistant: "no"),
        LLMExample(user: "Turn VAD off", assistant: "yes"),
        LLMExample(user: "遅いので速くして", assistant: "yes"), // l10n: keep (LLM への手本)
        LLMExample(user: "ビーム幅はどれくらいがいい？", assistant: "no"), // l10n: keep (LLM への手本)
        LLMExample(user: "It's slow, make it faster", assistant: "yes"),
        LLMExample(user: "What beam width is good?", assistant: "no"),
        LLMExample(user: "この録音を要約して", assistant: "yes"), // l10n: keep (LLM への手本)
        LLMExample(user: "Which models are downloaded?", assistant: "no"),
        LLMExample(user: "Download the 9B model", assistant: "yes"),
        LLMExample(user: "要約って何ができるの？", assistant: "no"), // l10n: keep (LLM への手本)
    ]

    /// 依頼を作る。渡すのは、今の発言だけ。
    /// `cache` は、ふつう `.side` (小さい別の文脈で読む。答えを作った主の文脈の使い回しを、この短い確かめで壊さない為。
    /// 指示と手本は毎回同じなので、2 回目からは、発言の分だけを読む)。別の文脈が無い Mac で、答えの後に確かめる時だけ `.none`
    public static func prompt(userText: String, cache: LLMCacheUse = .side) -> LLMPrompt {
        let message = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        return LLMPrompt(system: systemText, user: "Message: " + message, grammar: grammar, maxTokens: maxTokens,
                         examples: examples, cache: cache)
    }

    /// 長い発言を切る時の、字の数の段 (入らなければ、次の短い段で試す)
    public static let clipLengths = [1200, 600, 300, 150]

    /// 発言を `maxCharacters` 字以内にする。長い時は、頭と終わりを残して、間を「…」にする
    /// (頼みは、たいてい頭か終わりに在る)。短い文は、前後の空白を除いただけで、そのまま
    public static func clipped(_ text: String, maxCharacters: Int) -> String {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard message.count > maxCharacters, maxCharacters >= 3 else { return message }
        let room = maxCharacters - 1
        let headCount = (room + 1) / 2
        let tailCount = room - headCount
        let head = message.prefix(headCount).trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = message.suffix(tailCount).trimmingCharacters(in: .whitespacesAndNewlines)
        return head + "…" + tail
    }

    /// 別の文脈に入る依頼を作る。まず発言のまま、入らなければ `clipLengths` の順に短く切って試す。
    /// どれも入らなければ nil (「確かめていない」として扱う)。`fits` は、依頼が入るかを答える (エンジンの数え方)
    public static func fittedPrompt(userText: String, fits: (LLMPrompt) -> Bool) -> (prompt: LLMPrompt, clipped: Bool)? {
        let whole = prompt(userText: userText)
        if fits(whole) { return (whole, false) }
        let message = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        for length in clipLengths where length < message.count {
            let shorter = prompt(userText: clipped(message, maxCharacters: length))
            if fits(shorter) { return (shorter, true) }
        }
        return nil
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

/// 「頼んだ事をすぐ行う」の決まり (アプリは、ここで決めた事だけをする)。
/// 動作 (`[[do …]]`) は、危なさの段 (`ChatActionRisk`) ごとに決める。設定の変更は「安全」の段
public enum ChatAutoApply {
    /// 決める (設定の変更 = 「安全」の段)。
    /// - この回にページを読んだ: 札を出さない (前からの守り)。
    /// - すぐ変えるが切: 札。
    /// - この会話のどこかでページを読んだ: 札 (外から来た文が、後の回の答えに残りうるため)。
    /// - 確かめの答えが「頼んでいる」: すぐ当てる。それ以外 (頼んでいない・読めない・確かめていない = nil): 札
    public static func decide(autoApply: Bool, pagesReadThisTurn: Bool, pagesReadInConversation: Bool,
                              intentRequested: Bool?) -> ChatCardDecision {
        decide(risk: .safe, autoApply: autoApply, pagesReadThisTurn: pagesReadThisTurn,
               pagesReadInConversation: pagesReadInConversation, intentRequested: intentRequested)
    }

    /// 段ごとに決める。
    /// - どの段も、この回にページを読んだ時は札を出さない。
    /// - 見せる: いつも走る。
    /// - 聞く: すぐ変えるが切・会話でページを読んだ時は押すのを待つ。ほかは、確かめの答えによらず走る。
    /// - 安全: 上の `decide` と同じ。
    /// - 確認: いつも押すのを待つ
    public static func decide(risk: ChatActionRisk, autoApply: Bool, pagesReadThisTurn: Bool,
                              pagesReadInConversation: Bool, intentRequested: Bool?) -> ChatCardDecision {
        if pagesReadThisTurn { return .noCard }
        switch risk {
        case .show:
            return .apply
        case .ask:
            return autoApply && !pagesReadInConversation ? .apply : .pendingCard
        case .safe:
            guard autoApply, !pagesReadInConversation else { return .pendingCard }
            return intentRequested == true ? .apply : .pendingCard
        case .confirm:
            return .pendingCard
        }
    }

    /// 確かめの生成を走らせるか (すぐ変えるが入で、ページを読んでいない会話で、答えに設定の印か
    /// 「安全」の段の動作が在る時だけ。`hasProposals` には、その両方が在るかを渡す)
    public static func needsIntentCheck(autoApply: Bool, pagesReadThisTurn: Bool, pagesReadInConversation: Bool,
                                        hasProposals: Bool) -> Bool {
        autoApply && !pagesReadThisTurn && !pagesReadInConversation && hasProposals
    }
}
