import Foundation

/// もう在る物を作り直す・入れ替える動作の段 (状態を持たない決まり)。
/// - 要約が在る結果の `summarize`・議事録が在る結果の `minutes` (型が違っても): 作り直し
/// - 別の言語の訳が在る結果の `translate`: 訳し直し (今の訳を版に残して入れ替える)
/// - 答えがもう上限まで在る結果の `ask`: 一番古い答えが消える
/// どれも「確認」の段にする (LLM が結果を取り違えても、利用者の物を黙って書き換えない為)。ほかは一覧の段のまま
public enum ChatRedoRisk {
    /// 作り直し (要約・議事録) か、訳し直しになるか。結果は、`open=N` で結び付けた後の物で見る。
    /// `translationLanguage` は、その結果に今在る訳の言語 (訳が無ければ nil)
    public static func isRedo(_ request: ChatActionRequest, hasSummary: Bool, hasMinutes: Bool,
                              translationLanguage: String? = nil) -> Bool {
        switch request.name {
        case "summarize": return hasSummary
        case "minutes": return hasMinutes
        case "translate": return isRetranslation(request, translationLanguage: translationLanguage)
        default: return false
        }
    }

    /// 別の言語の訳が在る結果を訳す (訳し直し)。同じ言語の続き・訳が無い時は偽
    public static func isRetranslation(_ request: ChatActionRequest, translationLanguage: String?) -> Bool {
        guard request.name == "translate", let now = translationLanguage, !now.isEmpty else { return false }
        return TranslationTarget.normalized(now) != TranslationTarget.normalized(request.value ?? "")
    }

    /// 質問の答えが、もう上限まで在る (新しい答えを足すと、一番古い答えが消える)
    public static func dropsOldestAnswer(_ request: ChatActionRequest, answerCount: Int, maxAnswers: Int) -> Bool {
        request.name == "ask" && answerCount >= maxAnswers
    }

    /// その結果に対する段 (上のどれかなら「確認」、ほかは一覧の段)
    public static func risk(of request: ChatActionRequest, hasSummary: Bool, hasMinutes: Bool,
                            translationLanguage: String? = nil, answerCount: Int = 0,
                            maxAnswers: Int = Int.max) -> ChatActionRisk {
        if isRedo(request, hasSummary: hasSummary, hasMinutes: hasMinutes, translationLanguage: translationLanguage)
            || dropsOldestAnswer(request, answerCount: answerCount, maxAnswers: maxAnswers) {
            return .confirm
        }
        return request.risk
    }
}
