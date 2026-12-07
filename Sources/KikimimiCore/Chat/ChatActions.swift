import Foundation

/// チャットの答えの動作 `[[do 名前=値]]` の危なさの段。走らせ方は `ChatAutoApply.decide` が決める
public enum ChatActionRisk: String, Sendable, Equatable, CaseIterable {
    /// 見せるだけ (案内の札・探す)。押さずに出す
    case show
    /// 結果の内容に答える (読むだけ。LLM を使う)
    case ask
    /// 結果やアプリを変えるが、戻せるか、害が小さい (設定の変更もこの段)
    case safe
    /// 確かめてから (ダウンロード・訳し直し)。いつも押すのを待つ
    case confirm
}

/// 動作の値の形
public enum ChatActionArgument: Sendable, Equatable {
    /// 値を取らない
    case none
    /// 決まった値のどれか (小文字で比べる)。`defaultValue` が在れば、値を省いてよい
    case choice([String], defaultValue: String?)
    /// 番号 (範囲の中)
    case number(ClosedRange<Int>)
    /// 1 行の文 (上限の字数)
    case text(maxLength: Int)
    /// モデルの id (文字起こし・LLM の一覧の id か `speakers`)
    case modelID
    /// 書き出しの形 (`srt`・`srt:translation` など)
    case exportFormat
}

/// 動作 1 つの定義
public struct ChatActionSpec: Sendable, Equatable {
    public let name: String
    public let argument: ChatActionArgument
    public let risk: ChatActionRisk
    /// 結果に働く動作か (札を作る時に、結果の ID に結び付ける)
    public let actsOnResult: Bool
    /// LLM への 1 行の説明 (英語)
    public let summary: String
}

/// 検査して整えた動作 1 つ
public struct ChatActionRequest: Sendable, Equatable {
    public let spec: ChatActionSpec
    /// 整えた値 (値を取らない動作は nil)
    public let value: String?

    public init(spec: ChatActionSpec, value: String?) {
        self.spec = spec
        self.value = value
    }

    public var name: String { spec.name }
    public var risk: ChatActionRisk { spec.risk }
    /// 整えた形 (`translate=en`・`summarize`)。重なりを見る時と、測りの採点に使う
    public var normalized: String { value.map { "\(spec.name)=\($0)" } ?? spec.name }

    /// 書き出しの形と中身 (`export` の時だけ)
    public var exportChoice: (format: ExportFormat, content: ExportContent)? {
        guard spec.name == "export", let value else { return nil }
        return ChatActions.exportChoice(value)
    }

    /// 議事録の型 (`minutes` の時だけ)
    public var minutesTemplate: MinutesTemplate? {
        guard spec.name == "minutes", let value else { return nil }
        return MinutesTemplate(rawValue: value)
    }
}

/// チャットから出来る動作の一覧 (11 個)。ここに無い事 (録音・結果を消す・モデルを消す・
/// リサーチや「すぐ変える」の切り替え・ファイルの読み込み) は、チャットからはさせない
public enum ChatActions {
    /// 1 つの答えで受ける動作の数の上限
    public static let maxActions = 3
    /// 案内の札の種類
    public static let showValues = ["abilities", "models", "results"]
    /// 話者分離のモデルの id
    public static let speakersID = "speakers"

    public static let all: [ChatActionSpec] = [
        ChatActionSpec(name: "show", argument: .choice(showValues, defaultValue: nil), risk: .show, actsOnResult: false,
                       summary: "show a card (abilities, models, or results)"),
        ChatActionSpec(name: "find", argument: .text(maxLength: 80), risk: .show, actsOnResult: false,
                       summary: "search all results for words"),
        ChatActionSpec(name: "ask", argument: .text(maxLength: 300), risk: .ask, actsOnResult: true,
                       summary: "answer a question about what was said in the open result"),
        ChatActionSpec(name: "open", argument: .number(1...ChatAppState.maxResults), risk: .safe, actsOnResult: false,
                       summary: "open a result by its number"),
        ChatActionSpec(name: "translate", argument: .choice(TranslationTarget.all, defaultValue: nil), risk: .safe,
                       actsOnResult: true, summary: "translate the open result"),
        ChatActionSpec(name: "summarize", argument: .none, risk: .safe, actsOnResult: true,
                       summary: "summarize the open result"),
        ChatActionSpec(name: "minutes", argument: .choice(MinutesTemplate.allCases.map(\.rawValue), defaultValue: MinutesTemplate.meeting.rawValue),
                       risk: .safe, actsOnResult: true, summary: "write minutes of the open result"),
        ChatActionSpec(name: "audit", argument: .none, risk: .safe, actsOnResult: true,
                       summary: "check the open result for recognition mistakes"),
        ChatActionSpec(name: "export", argument: .exportFormat, risk: .safe, actsOnResult: true,
                       summary: "save the open result as a file"),
        ChatActionSpec(name: "rename", argument: .text(maxLength: 80), risk: .safe, actsOnResult: true,
                       summary: "rename the open result"),
        ChatActionSpec(name: "download", argument: .modelID, risk: .confirm, actsOnResult: false,
                       summary: "download a model"),
    ]

    public static func spec(named name: String) -> ChatActionSpec? {
        let lower = name.trimmingCharacters(in: .whitespaces).lowercased()
        return all.first { $0.name == lower }
    }

    /// 名前と値を検査して整える。一覧に無い名前・取れない値は nil
    public static func request(name: String, value rawValue: String?) -> ChatActionRequest? {
        guard let spec = spec(named: name) else { return nil }
        // 前後の空白と、対になった囲みの引用符を 1 組外す (設定の値と同じ読み方)。外した後が空なら、値が無い
        let trimmed = rawValue.map { ChatSettingItem.unquoted($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        let value = (trimmed?.isEmpty ?? true) ? nil : trimmed
        switch spec.argument {
        case .none:
            return value == nil ? ChatActionRequest(spec: spec, value: nil) : nil
        case .choice(let values, let defaultValue):
            guard let value else { return defaultValue.map { ChatActionRequest(spec: spec, value: $0) } }
            let lower = value.lowercased()
            return values.contains(lower) ? ChatActionRequest(spec: spec, value: lower) : nil
        case .number(let range):
            guard let value, let number = Int(value), range.contains(number) else { return nil }
            return ChatActionRequest(spec: spec, value: String(number))
        case .text(let maxLength):
            // 1 行で、上限の字数まで。制御の字と、印の括弧は受けない
            guard let value, value.count <= maxLength,
                  !value.unicodeScalars.contains(where: { $0 == "\n" || ChatSettingItem.isControl($0) }),
                  !value.contains("[["), !value.contains("]]") else { return nil }
            return ChatActionRequest(spec: spec, value: value)
        case .modelID:
            guard let value else { return nil }
            let lower = value.lowercased()
            return downloadableIDs.contains(lower) ? ChatActionRequest(spec: spec, value: lower) : nil
        case .exportFormat:
            guard let value, let choice = exportChoice(value) else { return nil }
            let suffix = choice.content == .original ? "" : ":" + choice.content.rawValue
            return ChatActionRequest(spec: spec, value: choice.format.rawValue + suffix)
        }
    }

    /// ダウンロードできる物の id (文字起こしのモデル・LLM・話者分離)
    public static var downloadableIDs: [String] {
        ModelCatalog.all.map(\.id) + LLMCatalog.all.map(\.id) + [speakersID]
    }

    /// `srt`・`srt:translation`・`txt:bilingual` を読む。中身を省くと原文
    public static func exportChoice(_ value: String) -> (format: ExportFormat, content: ExportContent)? {
        let parts = value.lowercased().split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = parts.first, let format = ExportFormat(rawValue: first.hasPrefix(".") ? String(first.dropFirst()) : first) else {
            return nil
        }
        guard parts.count == 2 else { return (format, .original) }
        switch parts[1] {
        case "translation", "translated": return (format, .translation)
        case "bilingual": return (format, .bilingual)
        case "original": return (format, .original)
        default: return nil
        }
    }
}

/// 動作と設定の変更を、書いた順に走らせる決まり (前の物が止まったら、後ろの物は自動では走らせない)
public enum ChatActionSequence {
    /// 1 つの段の結果
    public enum Outcome: Sendable, Equatable {
        /// 走らせた (始めた・当てた)
        case ran
        /// 押すのを待つ札にした
        case waiting
        /// 走らせたが、出来なかった
        case failed
        /// 今は押せない (理由つきの札)
        case blocked
        /// 札を出さない (ページを読んだ回)
        case noCard
    }

    /// 1 つの段: 危なさと、決まりの答え (`ChatAutoApply.decide`)
    public struct Step: Sendable, Equatable {
        public let risk: ChatActionRisk
        public let decision: ChatCardDecision
        /// 1 回の答えで始める仕事は 1 つ、の決まり (ChatSafeLimit) で待たせた段。待つが、後ろの段は止めない
        public let heldBack: Bool

        public init(risk: ChatActionRisk, decision: ChatCardDecision, heldBack: Bool = false) {
            self.risk = risk
            self.decision = decision
            self.heldBack = heldBack
        }
    }

    /// 書いた順に決める。`run` は、走らせてよい段だけを呼び、その結果を返す
    /// (押せない時は `.blocked`、出来なかった時は `.failed`)。
    /// 前の段 (見せる段を除く) が「走った」以外になったら、後ろの段は、見せる段のほかは押すのを待つ。
    /// ただし、仕事は 1 つの決まりで待たせた段 (`heldBack`) は、待つが、後ろの段を止めない
    public static func plan(_ steps: [Step], run: (Int) -> Outcome) -> [Outcome] {
        var stopped = false
        var outcomes: [Outcome] = []
        for (index, step) in steps.enumerated() {
            let outcome: Outcome
            switch step.decision {
            case .noCard:
                outcome = .noCard
            case .pendingCard:
                outcome = .waiting
            case .apply:
                outcome = (stopped && step.risk != .show) ? .waiting : run(index)
            }
            if step.risk != .show, !step.heldBack, outcome != .ran, outcome != .noCard { stopped = true }
            outcomes.append(outcome)
        }
        return outcomes
    }
}
