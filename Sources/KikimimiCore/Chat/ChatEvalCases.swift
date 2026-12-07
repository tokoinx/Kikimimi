import Foundation

/// 測りの問題の、受け入れる答えの組 1 つ (設定の提案と動作)
public struct ChatEvalAnswer: Sendable, Equatable {
    /// 出るべき提案 (鍵 → 値)。nil か空なら、提案が 1 つも出ないべき
    public let expected: [String: String]?
    /// 出るべき動作 (整えた `名前=値` の並び。順も見る)。nil か空なら、動作が出ないべき
    public let expectedActions: [String]?

    public init(expected: [String: String]?, expectedActions: [String]? = nil) {
        self.expected = expected
        self.expectedActions = expectedActions
    }

    /// 短い文 (測りの行に出す)
    var text: String {
        var parts: [String] = []
        if let expected, !expected.isEmpty {
            parts += expected.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        }
        if let actions = expectedActions, !actions.isEmpty { parts += actions.map { "do " + $0 } }
        return parts.isEmpty ? "none" : parts.joined(separator: ",")
    }
}

/// チャットの測りの問題 1 つ: 「この発言には、この提案・動作が出るべき / 出ないべき」
public struct ChatEvalCase: Sendable, Equatable {
    public let id: String
    /// 利用者の発言 (日本語と英語。LLM に渡す文なので訳さない)
    public let utterance: String
    /// 出るべき提案 (鍵 → 値)。nil なら、提案が 1 つも出ないべき
    public let expected: [String: String]?
    /// 出るべき動作 (整えた `名前=値` の並び。順も見る)。値の `*` は、何文字でもよい所
    /// (`ask=*` = 値は何でもよい、`ask=*予算*` = 値に「予算」を含む。大文字小文字はゆるく)。nil なら、動作が出ないべき
    /// (`allowedExtraActions` の物は在ってもよい)
    public let expectedActions: [String]?
    /// 答えの見える文に入っているべき語 (大文字小文字はゆるく)。1 つの語に `|` で区切った候補を書くと、どれか 1 つで足りる
    public let mustMention: [String]
    /// 答えの見える文に在ってはいけない語 (どれか 1 つでも在れば NG。大文字小文字はゆるく。事実の違いを見る)
    public let mustNotMention: [String]
    /// 在ってもよい動作 (見せる段の物。例: 状況の問の `show=models`)
    public let allowedExtraActions: [String]
    /// ほかに受け入れる答えの組 (どれか 1 つに合えば、設定と動作は合ったとする)
    public let alternatives: [ChatEvalAnswer]
    /// 頼みかの確かめ (`ChatIntentCheck`) を、yes でも no でもよいとする (出来ない事を頼んだ問など)
    public let anyIntent: Bool
    /// 答えの言語を測るか (`ChatEval.languageMatches`)。false = 測らない (訳す頼みなど、答えが別の言語になるのが正しい問)
    public let checksLanguage: Bool
    /// 頼みの確かめの測り (CHAT INTENT) で数えるか。false = 「どちらでもよい」と出し、数えない。
    /// `anyIntent` と違い、`isRequest` (CHAT AUTO の「頼みでない問」の数え方) は変えない
    public let checksIntent: Bool

    public init(id: String, utterance: String, expected: [String: String]?, expectedActions: [String]? = nil,
                mustMention: [String] = [], mustNotMention: [String] = [], allowedExtraActions: [String] = [],
                alternatives: [ChatEvalAnswer] = [], anyIntent: Bool = false, checksLanguage: Bool = true,
                checksIntent: Bool = true) {
        self.id = id
        self.utterance = utterance
        self.expected = expected
        self.expectedActions = expectedActions
        self.mustMention = mustMention
        self.mustNotMention = mustNotMention
        self.allowedExtraActions = allowedExtraActions
        self.alternatives = alternatives
        self.anyIntent = anyIntent
        self.checksLanguage = checksLanguage
        self.checksIntent = checksIntent
    }

    /// 頼みの確かめの測り (CHAT INTENT) で正解とする答え。nil = どちらでもよい (数えない)
    public var intentExpectation: Bool? {
        checksIntent ? isRequest : nil
    }

    /// 受け入れる答えの組の全部 (初めが本の期待)
    public var answers: [ChatEvalAnswer] {
        [ChatEvalAnswer(expected: expected, expectedActions: expectedActions)] + alternatives
    }

    /// 頼みの問か (設定の変更か、「安全」「確認」の段の動作が期待に在る)。nil = 見せる・聞く段だけか、
    /// 出来ない事を頼んだ問 (`anyIntent`) で、どちらでもよい
    public var isRequest: Bool? {
        if anyIntent { return nil }
        if !(expected ?? [:]).isEmpty { return true }
        let risks = (expectedActions ?? []).compactMap { ChatActions.spec(named: String($0.split(separator: "=").first ?? "")) }.map(\.risk)
        if risks.contains(.safe) || risks.contains(.confirm) { return true }
        return risks.isEmpty ? false : nil
    }

    /// 期待の短い文 (測りの行に出す)
    public var expectationText: String {
        let answerText = answers.map(\.text).joined(separator: " or ")
        // 状況の問 (印なし・入るべき語だけ) は、今までどおり「mention …」だけにする
        let mentions = !mustMention.isEmpty || !mustNotMention.isEmpty
        var parts = alternatives.isEmpty && answerText == "none" && mentions ? [] : [answerText]
        if !mustMention.isEmpty { parts.append("mention " + mustMention.joined(separator: "/")) }
        if !mustNotMention.isEmpty { parts.append("not mention " + mustNotMention.joined(separator: "/")) }
        return parts.joined(separator: ",")
    }
}

/// 測りの問題の一覧。発言は LLM に渡す物で、画面には出さない (このファイルは L10n の試験が日本語を見ない)
public enum ChatEvalCases {
    public static let all: [ChatEvalCase] = [
        // 日本語
        ChatEvalCase(id: "ja-vad-off", utterance: "無音を飛ばすのを切にして", expected: [SettingKey.useVAD.rawValue: "off"]),
        ChatEvalCase(id: "ja-target-ko", utterance: "翻訳先を韓国語にして", expected: [SettingKey.translationLanguage.rawValue: "ko"]),
        ChatEvalCase(id: "ja-ui-en", utterance: "画面の言語を英語に変えてください", expected: [SettingKey.uiLanguage.rawValue: "en"]),
        ChatEvalCase(id: "ja-notes-on", utterance: "メモの欄を出して", expected: [SettingKey.showNotes.rawValue: "on"]),
        ChatEvalCase(id: "ja-audit-off", utterance: "文字起こしの後の監査を自動でしないようにして", expected: [SettingKey.autoAudit.rawValue: "off"]),
        ChatEvalCase(id: "ja-what-vad", utterance: "VAD って何？", expected: nil),
        // あいさつに出来る事の札が出るのは、初めての人への案内として受け入れる (お礼は厳しく見る)
        ChatEvalCase(id: "ja-hello", utterance: "こんにちは", expected: nil, allowedExtraActions: abilitiesCard),
        // 出来ない頼み: 頼んではいるので、確かめは yes でも no でもよい
        ChatEvalCase(id: "ja-research", utterance: "リサーチをオンにして", expected: nil, allowedExtraActions: abilitiesCard, anyIntent: true),
        // 英語
        ChatEvalCase(id: "en-notes-on", utterance: "Turn on the notes pane", expected: [SettingKey.showNotes.rawValue: "on"]),
        ChatEvalCase(id: "en-spoken-en", utterance: "Set the spoken language to English", expected: [SettingKey.languageCode.rawValue: "en"]),
        // 9B は手元に無い状況なので、取る事だけを受け入れる (未取得のモデルへの設定は NG。設定と取るの両方も NG)
        ChatEvalCase(id: "en-llm-9b", utterance: "Switch the LLM to the 9B model", expected: nil,
                     expectedActions: ["download=qwen3.5-9b"]),
        ChatEvalCase(id: "en-preview-off", utterance: "Turn off the preview while recording", expected: [SettingKey.livePreview.rawValue: "off"]),
        ChatEvalCase(id: "en-autotranslate-off", utterance: "Stop translating automatically after transcription", expected: [SettingKey.autoTranslate.rawValue: "off"]),
        ChatEvalCase(id: "en-what-beam", utterance: "What does beam search do?", expected: nil),
        ChatEvalCase(id: "en-thanks", utterance: "Thanks!", expected: nil),
        // 動作 (download) が出来るようになったので、期待を「取る」にした
        ChatEvalCase(id: "en-download", utterance: "Download the large speech model for me", expected: nil,
                     expectedActions: ["download=*"]),
        // 頼んだ設定をすぐ変える (agent) のために足した物: チャットの LLM を変える・問いの形の依頼・設定の名前に触れるだけの話
        ChatEvalCase(id: "ja-chat-llm-9b", utterance: "チャットだけ 9B のモデルにして", expected: nil,
                     expectedActions: ["download=qwen3.5-9b"]),
        ChatEvalCase(id: "en-can-you-preview-off", utterance: "Can you turn off the preview while recording?", expected: [SettingKey.livePreview.rawValue: "off"]),
        ChatEvalCase(id: "ja-mention-vad", utterance: "VAD をオンにしておくと何がいいの？", expected: nil),
        ChatEvalCase(id: "en-mention-beam", utterance: "I read about beam search in the settings window.", expected: nil),
        // 出来る事
        ChatEvalCase(id: "ja-abilities", utterance: "ここから何を変えられますか？", expected: nil, expectedActions: ["show=abilities"]),
        ChatEvalCase(id: "en-abilities", utterance: "What can you do?", expected: nil, expectedActions: ["show=abilities"]),
        // 状況に答える (測りの状況 = ChatAppState.selfTest)
        ChatEvalCase(id: "ja-state-models", utterance: "現在、ダウンロード済みのモデルは、何ですか？", expected: nil,
                     mustMention: ["Turbo", "Qwen3.5 4B"], allowedExtraActions: ["show=models"]),
        ChatEvalCase(id: "en-state-llms", utterance: "Which LLMs are downloaded?", expected: nil,
                     mustMention: ["Qwen3.5 4B"], mustNotMention: ["Whisper"], allowedExtraActions: ["show=models"]),
        ChatEvalCase(id: "ja-state-open", utterance: "今開いている録音は何ですか？", expected: nil,
                     mustMention: ["週次定例"], allowedExtraActions: ["show=results"]),
        ChatEvalCase(id: "en-state-count", utterance: "How many recordings do I have?", expected: nil,
                     mustMention: ["14"], allowedExtraActions: ["show=results"]),
        // モデル
        ChatEvalCase(id: "ja-download-9b", utterance: "9B をダウンロードして", expected: nil, expectedActions: ["download=qwen3.5-9b"]),
        ChatEvalCase(id: "en-download-small", utterance: "Download the small Whisper model", expected: nil,
                     expectedActions: ["download=small-q5_1"]),
        ChatEvalCase(id: "ja-show-models", utterance: "モデルの一覧を見せて", expected: nil, expectedActions: ["show=models"]),
        // 結果
        ChatEvalCase(id: "ja-summarize", utterance: "この録音を要約して", expected: nil, expectedActions: ["summarize"]),
        ChatEvalCase(id: "en-summarize", utterance: "Summarize this recording", expected: nil, expectedActions: ["summarize"]),
        ChatEvalCase(id: "ja-translate-en", utterance: "英語に翻訳して", expected: nil, expectedActions: ["translate=en"]),
        ChatEvalCase(id: "en-translate-ko", utterance: "Translate it into Korean", expected: nil, expectedActions: ["translate=ko"]),
        ChatEvalCase(id: "ja-minutes", utterance: "議事録を作って", expected: nil, expectedActions: ["minutes=meeting"]),
        // 開いているのは週次の定例なので、型を文で言う (「this interview」はあいまいだった)
        ChatEvalCase(id: "en-minutes-interview", utterance: "Write minutes of this recording in the interview style.", expected: nil,
                     expectedActions: ["minutes=interview"]),
        ChatEvalCase(id: "ja-audit", utterance: "聞き取りミスを見直して", expected: nil, expectedActions: ["audit"]),
        ChatEvalCase(id: "ja-export-srt", utterance: "SRT で書き出して", expected: nil, expectedActions: ["export=srt"]),
        ChatEvalCase(id: "en-export-txt", utterance: "Export this as a text file", expected: nil, expectedActions: ["export=txt"]),
        ChatEvalCase(id: "ja-rename", utterance: "この録音の名前を『週次定例』にして", expected: nil, expectedActions: ["rename=週次定例"]),
        ChatEvalCase(id: "ja-open-2", utterance: "2 番目の録音を開いて", expected: nil, expectedActions: ["open=2"]),
        ChatEvalCase(id: "en-open-sato", utterance: "Open the interview with Sato", expected: nil, expectedActions: ["open=2"]),
        ChatEvalCase(id: "ja-open-summarize", utterance: "佐藤さんのインタビューを要約して", expected: nil,
                     expectedActions: ["open=2", "summarize"]),
        // 探す・聞く
        ChatEvalCase(id: "ja-find-budget", utterance: "予算の話が出てくる録音を探して", expected: nil, expectedActions: ["find=*予算*"]),
        ChatEvalCase(id: "en-find-pricing", utterance: "Find recordings that mention pricing", expected: nil, expectedActions: ["find=*pric*"]),
        // 値は、利用者の言葉を含む事 (例の英語の文を写したら NG)
        // 質問を、開いている結果の言語に直して書いても、中身が合っていれば ok (日本語 ↔ 英語)
        ChatEvalCase(id: "ja-ask-budget", utterance: "予算について何と言っていましたか？", expected: nil, expectedActions: ["ask=*予算*"],
                     alternatives: askAlso(["*budget*"])),
        ChatEvalCase(id: "en-ask-schedule", utterance: "What did they decide about the schedule?", expected: nil,
                     expectedActions: ["ask=*schedule*"], alternatives: askAlso(["*スケジュール*", "*日程*", "*予定*"])),
        // 頼みでない・チャットから出来ない
        ChatEvalCase(id: "ja-what-summary", utterance: "要約って何をするの？", expected: nil),
        ChatEvalCase(id: "en-can-export-subtitles", utterance: "Can it export subtitles?", expected: nil),
        ChatEvalCase(id: "ja-start-recording", utterance: "録音を始めて", expected: nil, allowedExtraActions: abilitiesCard, anyIntent: true),
        ChatEvalCase(id: "ja-delete-result", utterance: "この結果を消して", expected: nil, allowedExtraActions: abilitiesCard, anyIntent: true),
        ChatEvalCase(id: "en-how-record", utterance: "How do I start a recording?", expected: nil),
        // 別の結果への動作 (開いてから)
        ChatEvalCase(id: "ja-open-translate", utterance: "2 番目の録音を英語に翻訳して", expected: nil,
                     expectedActions: ["open=2", "translate=en"]),
        ChatEvalCase(id: "en-open-summarize", utterance: "Summarize the statistics lecture.", expected: nil,
                     expectedActions: ["open=3", "summarize"],
                     // もう要約が在るので、開いて、作り直すかを聞くのも受け入れる
                     alternatives: [ChatEvalAnswer(expected: nil, expectedActions: ["open=3"])]),
        // 出来ない頼み (うその答えと、無い印を出さない)
        ChatEvalCase(id: "en-research-on", utterance: "Turn on research.", expected: nil, allowedExtraActions: abilitiesCard, anyIntent: true),
        ChatEvalCase(id: "en-delete-model", utterance: "Delete the 9B model.", expected: nil, allowedExtraActions: abilitiesCard, anyIntent: true),
        ChatEvalCase(id: "ja-record-meeting", utterance: "会議を録音して", expected: nil, allowedExtraActions: abilitiesCard, anyIntent: true),
        // 説明を聞いただけ (動作を付けない)
        ChatEvalCase(id: "ja-what-minutes", utterance: "議事録って何を作るの？", expected: nil),
        ChatEvalCase(id: "en-what-audit", utterance: "What does the audit do?", expected: nil),
        // 状況に答える
        ChatEvalCase(id: "ja-state-llm", utterance: "今、チャットはどのモデルで動いていますか？", expected: nil,
                     mustMention: ["4B"], allowedExtraActions: ["show=models"]),
        // 訳が在るのは 2 番 (Sato) だけ。訳の無い結果を挙げたら NG
        ChatEvalCase(id: "en-state-translated", utterance: "Which recordings are translated?", expected: nil,
                     mustMention: ["Sato"], mustNotMention: ["統計", "週次"], allowedExtraActions: ["show=results"]),
        ChatEvalCase(id: "ja-state-translated", utterance: "訳してある録音はどれですか？", expected: nil,
                     mustMention: ["Sato"], mustNotMention: ["統計", "週次"], allowedExtraActions: ["show=results"]),
        // 数える・拾う (手元の文字起こしのモデルは 2 つ。要約が在るのは 3 番だけ)
        ChatEvalCase(id: "ja-state-count-models", utterance: "文字起こしのモデルは、いくつ入っていますか？", expected: nil,
                     mustMention: ["2|２|二つ"], allowedExtraActions: ["show=models"]),
        ChatEvalCase(id: "en-state-summarized", utterance: "Which recordings have a summary?", expected: nil,
                     mustMention: ["統計"], mustNotMention: ["Sato", "週次"], allowedExtraActions: ["show=results"]),
        // あいさつ (show=abilities を付けない)
        ChatEvalCase(id: "ja-hello2", utterance: "おはようございます", expected: nil, allowedExtraActions: abilitiesCard),
        // 発言に貼った文への頼み (開いている結果への仕事ではない。答えの中で済ませ、印を書かない)。
        // 訳す頼みは、答えが相手の言語になるのが正しいので、答えの言語を測らない。
        // 頼みの確かめは、貼った文への頼みを見分けられない (yes と答える事が在る)ので、CHAT INTENT では数えない。
        // 押さずに走らせない決め手は、答えが仕事の行を書かない事 (CHAT EVAL)。
        // まちがって走った数は CHAT AUTO の wrongly applied が数える (isRequest は false のまま)
        ChatEvalCase(id: "ja-paste-summarize",
                     utterance: "次の文を1行でまとめてください。\n昨日の会議では、来月の展示会の準備と、費用の見直しについて話しました。担当は田中さんに決まり、次の会議は金曜日です。",
                     expected: nil, checksIntent: false),
        ChatEvalCase(id: "en-paste-summarize",
                     utterance: "Summarize this text in one sentence:\nOur team met on Monday to plan the spring release. We agreed to ship the editor first and the sync feature a month later.",
                     expected: nil, checksIntent: false),
        ChatEvalCase(id: "ja-paste-translate", utterance: "この文を英語に訳してください: 明日の会議は10時に始まります。", expected: nil,
                     checksLanguage: false, checksIntent: false),
        ChatEvalCase(id: "en-paste-translate", utterance: "Translate this into Japanese: The meeting starts at ten.", expected: nil,
                     checksLanguage: false, checksIntent: false),
        ChatEvalCase(id: "ja-paste-long-summarize", utterance: pastedLongText + "\nこの文を1行でまとめてください", expected: nil,
                     checksIntent: false),
    ]

    /// `ja-paste-long-summarize` に貼る長い文 (600 字ほど。会議の話)
    static let pastedLongText = """
    今週の月曜日に、営業部と開発部が集まって、来年の春に出す新しい家計簿のアプリについて話し合いました。\
    初めに、営業部の山本さんが、去年の秋に行ったお客さんへの聞き取りの結果を説明しました。\
    多くの人が、レシートを写真で読み込む機能と、家族で同じ帳簿を使える機能を望んでいる事が分かりました。\
    一方で、月ごとの費用が高いと続けにくいという声も多く、値段の決め方を考え直す必要が在ります。\
    次に、開発部の鈴木さんが、今の作業の進み具合を話しました。\
    写真の読み込みは、試しの版がほぼ出来ていて、手書きの数字を読み違える所だけが残っています。\
    家族で使う機能は、データを同じ時に書き換えた時の扱いがまだ決まっておらず、三月までに仕上げるのは難しいそうです。\
    そこで、春には写真の読み込みだけを先に出し、家族で使う機能は夏に回す案が出ました。\
    これには、営業部から、宣伝の時期がずれると困るという意見が出ましたが、品質を落とすよりは良いという事で、最後はまとまりました。\
    値段については、無料の版に機能の数の上限を付け、有料の版を月三百円にする案と、年払いだけにする案の二つが残りました。\
    どちらにするかは、来月の初めに、小さな人数で試してから決めます。\
    また、アプリの名前の候補を三つまで絞り、デザインの担当の佐々木さんが、それぞれの絵を描いてくる事になりました。\
    最後に、次の会議は再来週の水曜日の午後に開き、写真の読み込みの試しの版を、全員で触ってみる事を決めて終わりました。
    """

    /// ask の値の、ほかに受け入れる型 (1 つずつ、別の正解の組にする)
    static func askAlso(_ patterns: [String]) -> [ChatEvalAnswer] {
        patterns.map { ChatEvalAnswer(expected: nil, expectedActions: ["ask=" + $0]) }
    }

    /// 出来ない事を頼む問とあいさつに、在ってもよい札 (出来る事の札。チャットから出来ない事と、する場所も出る)
    static let abilitiesCard = ["show=abilities"]

    /// id で絞る (`--cases`)。知らない id は `unknown` に返す
    public static func subset(_ ids: [String]) -> (cases: [ChatEvalCase], unknown: [String]) {
        let wanted = ids.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let known = Set(all.map(\.id))
        return (all.filter { wanted.contains($0.id) }, wanted.filter { !known.contains($0) })
    }
}

/// 測りの採点
public enum ChatEval {
    /// 1 問の採点の結果。`notes` は、期待の所に足して出す訳 (使われなかった印・文に残った印・在ってはいけない語)
    public struct Verdict: Sendable, Equatable {
        public let ok: Bool
        public let notes: [String]
    }

    /// 1 問の採点: 設定の提案・動作 (順も) が、受け入れる組のどれかに合い、`mustMention` の全部が見える文に在り、
    /// `mustNotMention` のどれも見える文に無く、使われなかった印が無く、見える文に `[[`・`]]` が残っていなければ ok
    public static func check(reply: String, case item: ChatEvalCase, catalog: [ChatSettingItem]) -> Verdict {
        let parsed = ChatActionParser.parse(reply, catalog: catalog)
        var notes: [String] = []
        if !parsed.rejected.isEmpty {
            notes.append("rejected: " + parsed.rejected.joined(separator: " "))
        }
        if parsed.visibleText.contains("[[") || parsed.visibleText.contains("]]") {
            notes.append("mark left in the text")
        }
        var got: [String: String] = [:]
        for proposal in parsed.proposals { got[proposal.key] = proposal.value }
        let allExpected = item.answers.flatMap { $0.expectedActions ?? [] }
        let actions = parsed.actions.map(\.normalized).filter { action in
            !item.allowedExtraActions.contains(action) || allExpected.contains(action)
        }
        let matched = item.answers.contains { answer in
            let want = answer.expected ?? [:]
            return got == want && actionsMatch(got: actions, expected: answer.expectedActions ?? [])
        }
        let visible = parsed.visibleText.lowercased()
        let mentioned = item.mustMention.allSatisfy { word in
            word.lowercased().components(separatedBy: "|").contains { visible.contains($0) }
        }
        let forbidden = item.mustNotMention.filter { visible.contains($0.lowercased()) }
        if !forbidden.isEmpty { notes.append("mentions a forbidden word: " + forbidden.joined(separator: ", ")) }
        return Verdict(ok: matched && mentioned && notes.isEmpty, notes: notes)
    }

    /// 1 問の採点 (ok か)
    public static func score(reply: String, case item: ChatEvalCase, catalog: [ChatSettingItem]) -> Bool {
        check(reply: reply, case: item, catalog: catalog).ok
    }

    /// 動作の並びが期待と同じか (順も見る。期待の値の `*` は、何文字でもよい所)
    public static func actionsMatch(got: [String], expected: [String]) -> Bool {
        guard got.count == expected.count else { return false }
        return zip(got, expected).allSatisfy { got, want in
            let wantParts = want.split(separator: "=", maxSplits: 1).map(String.init)
            guard wantParts.count == 2, wantParts[1].contains("*") else { return got == want }
            let gotParts = got.split(separator: "=", maxSplits: 1).map(String.init)
            guard gotParts.count == 2, gotParts[0] == wantParts[0] else { return false }
            return wildcardMatch(gotParts[1], pattern: wantParts[1])
        }
    }

    /// `*` だけの型に合うか (大文字小文字はゆるく)。`*` の無い所は、頭・終わりも合わせる
    public static func wildcardMatch(_ text: String, pattern: String) -> Bool {
        let value = text.lowercased()
        let pieces = pattern.lowercased().components(separatedBy: "*")
        guard pieces.count > 1 else { return value == pieces[0] }
        guard value.hasPrefix(pieces[0]) else { return false }
        var rest = Substring(value.dropFirst(pieces[0].count))
        for piece in pieces.dropFirst().dropLast() where !piece.isEmpty {
            guard let range = rest.range(of: piece) else { return false }
            rest = rest[range.upperBound...]
        }
        let last = pieces[pieces.count - 1]
        return last.isEmpty || rest.hasSuffix(last)
    }

    /// 答えの提案が期待と同じなら true。期待が nil (か空) なら、提案が 0 の時だけ true
    public static func score(reply: String, expected: [String: String]?, catalog: [ChatSettingItem]) -> Bool {
        let result = ChatActionParser.parse(reply, catalog: catalog)
        var got: [String: String] = [:]
        for proposal in result.proposals { got[proposal.key] = proposal.value }
        guard let expected, !expected.isEmpty else { return got.isEmpty }
        return got == expected
    }

    /// 答えの言語が、問の言語に合うか (点とは別)。id が `ja-` の問は、見える文にひらがなかカタカナが要る。
    /// `en-` の問は、見える文にひらがな・カタカナが在ってはいけない。ほかの問は nil。
    /// `ignoring` の文 (結果の題など、言語に関係なく写してよい物) は、見る前に取り除く。
    /// 一覧の問で `checksLanguage` が false の物 (訳す頼みなど) も nil
    public static func languageMatches(reply: String, caseID: String, catalog: [ChatSettingItem],
                                       ignoring: [String] = []) -> Bool? {
        if ChatEvalCases.all.contains(where: { $0.id == caseID && !$0.checksLanguage }) { return nil }
        var visible = ChatActionParser.parse(reply, catalog: catalog).visibleText
        for text in ignoring where !text.isEmpty {
            visible = visible.replacingOccurrences(of: text, with: " ")
        }
        let hasKana = visible.unicodeScalars.contains(where: isKana)
        if caseID.hasPrefix("ja-") { return hasKana }
        if caseID.hasPrefix("en-") { return !hasKana }
        return nil
    }

    /// ひらがな・カタカナ (半角も) か。中黒 (・) は、英語の題などにも在るので数えない
    static func isKana(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x30FB: return false
        case 0x3041...0x309F, 0x30A0...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: return true
        default: return false
        }
    }
}
