import Foundation

/// 案を当てられない訳 (文は書かない。画面の文は、画面の側が決める)
@frozen public enum ImprovementNotApplied: Codable, Hashable, Sendable {
    /// メモリ (翻訳) に足すと、上限を超えて切られる (今の字数・上限)
    case memoryFull(current: Int, limit: Int)
    /// 覚えた訳を使う設定が切なので、訳語は効かない
    case reuseOff
    /// 当てても、どの役目の指紋も変わらない (同じ中身が、もう入っている)
    case noEffect
    /// 中身が空 (決まりの文・原語・訳語のどれかが無い)
    case empty
}

/// 案を当てた結果
@frozen public enum ImprovementApplication: Sendable {
    /// 当てた仮の状態と、指紋の変わった役目 (`ModelRole.allCases` の順。空にはならない)
    case applied(ModelState, roles: [ModelRole])
    case notApplied(ImprovementNotApplied)
}

extension ModelState {
    /// 案を 1 つ当てた、仮の状態を返す (純粋な関数。元の状態は変えない)
    public func applying(_ proposal: ImprovementProposal) -> ImprovementApplication {
        var copy = self
        switch proposal.kind {
        case .translationRule:
            // 決まりは、改行の無い 1 文 (検査を通った物) を前提にする。前後の空白だけ取る
            let rule = (proposal.rule ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rule.isEmpty else { return .notApplied(.empty) }
            let current = string(.translationInstructions)
            let base = current.trimmingCharacters(in: .whitespacesAndNewlines)
            let combined = UserInstructions.cleaned(base) == nil ? rule : base + "\n" + rule
            // 切られずに全部残る時だけ当てる (切られると、足した決まりの後ろが LLM に届かない)。
            // 整えた文は、600 字を超えると頭の 600 字になるので、終わりが足した決まりのままかで見る
            guard let cleaned = UserInstructions.cleaned(combined), cleaned.hasSuffix(rule) else {
                return .notApplied(.memoryFull(current: UserInstructions.cleaned(current)?.count ?? 0,
                                               limit: UserInstructions.maxLength))
            }
            copy.settings[SettingKey.translationInstructions.rawValue] = .string(combined)
        case .term:
            guard let term = proposal.term, !TermPair.cleaned(term.source).isEmpty,
                  !TermPair.cleaned(term.translation).isEmpty, !TermPair.cleaned(term.target).isEmpty else {
                return .notApplied(.empty)
            }
            // 辞書は、覚えた訳を使う設定が入の時だけ翻訳に渡る (`ExamConditions.translationLookup`)
            guard bool(.reuseTranslationMemory) else { return .notApplied(.reuseOff) }
            copy.memory.setTerm(source: term.source, translation: term.translation, target: term.target,
                                date: proposal.created)
        }
        let roles = ModelRole.allCases.filter { fingerprint(for: $0) != copy.fingerprint(for: $0) }
        guard !roles.isEmpty else { return .notApplied(.noEffect) }
        return .applied(copy, roles: roles)
    }
}
