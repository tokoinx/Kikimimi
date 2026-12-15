import Foundation

/// 案を当てられない訳 (文は書かない。画面の文は、画面の側が決める)
@frozen public enum ImprovementNotApplied: Codable, Hashable, Sendable {
    /// 覚えた決まりが、その訳す先の上限に届いている (今の数・今の合計の字数。上限は `TranslationRule` の定数)
    case rulesFull(count: Int, characters: Int)
    /// 決まりが、1 つの長さの上限 (`TranslationRule.maxLength`) を超える
    case ruleTooLong
    /// 覚えた訳を使う設定が切なので、訳語も覚えた決まりも効かない
    case reuseOff
    /// 当てても、どの役目の指紋も変わらない (同じ中身が、もう入っている)
    case noEffect
    /// 中身が空 (決まりの文・原語・訳語のどれかが無い)
    case empty
    /// 訳す先が、訳せる言語のコードでない
    case unknownTarget
    /// 例の上限に当たる (例の数・1 つの長さ・その訳す先の例の合計の字数。上限は `TranslationRule` の定数)
    case examplesFull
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
            // 決まりは、覚えた決まり (訳す先ごと) に足す。メモリ (翻訳) の文は触らない
            // (メモリの文は、どの訳す先への翻訳にも入るので、日本語で書いた決まりで、ほかの言語への訳が崩れた)。
            // 改行は空白に畳む (検査を通った物は 1 行のはず)
            let rule = (proposal.rule ?? "").split(whereSeparator: { $0.isNewline }).joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
            guard !rule.isEmpty, !TermPair.cleaned(proposal.target).isEmpty else { return .notApplied(.empty) }
            // 覚えた決まりは、覚えた訳を使う設定が入の時だけ翻訳に渡る (`ExamConditions.translationLookup`)
            guard bool(.reuseTranslationMemory) else { return .notApplied(.reuseOff) }
            // 見つけた案で、同じ仕組みの逆の向き (例: ja.endings.polite と ja.endings.plain) の決まりが在る時は、古い方を消して置き換える
            if let origin = proposal.detector, let owner = StyleDetector.detector(owning: origin) {
                let target = TranslationTarget.known(proposal.target) ?? proposal.target
                for old in copy.memory.ruleList(target: target) {
                    if let o = old.origin, o != origin, owner.owns(origin: o) { copy.memory.removeRule(old.id) }
                }
            }
            // 言葉・例・出どころを足す (例は、指紋に入る)
            switch copy.memory.setRule(text: rule, target: proposal.target, date: proposal.created,
                                       examples: proposal.examples ?? [], origin: proposal.detector) {
            case .success: break
            case .failure(let reason):
                switch reason {
                case .empty: return .notApplied(.empty)
                case .unknownTarget: return .notApplied(.unknownTarget)
                case .duplicate: return .notApplied(.noEffect)
                case .tooLong, .multiline: return .notApplied(.ruleTooLong)
                case .examplesFull: return .notApplied(.examplesFull)
                case .tooMany, .tooMuchText:
                    let same = copy.memory.ruleList(target: proposal.target)
                    return .notApplied(.rulesFull(count: same.count, characters: same.reduce(0) { $0 + $1.text.count }))
                }
            }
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
