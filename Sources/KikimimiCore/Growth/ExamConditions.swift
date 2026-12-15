import Foundation

/// アプリが監査・翻訳の設定を作る所 (アプリの `makeAuditOptions`・`makeTranslationOptions`・`effectiveHint` は、ここを呼ぶ)。
/// テストの条件 (`ExamConditions`) も、ここを通す (アプリと同じ中身で測るため)
public enum AppTaskOptions {
    /// 語彙のヒント: 設定で書いたものに、学習した正しい語を足したもの。ledger は、台帳を使う設定が切なら nil
    public static func effectiveHint(_ hint: String, ledger: CorrectionLedger?) -> String {
        guard let ledger else { return hint }
        return ledger.glossary(adding: hint) ?? ""
    }

    /// 監査の設定 (利用者が設定に書いた監査への指示も、ここで入れる)
    public static func audit(glossary: String, ledger: CorrectionLedger?, decisions: [String: Bool], contextCheck: Bool,
                             instructions: String) -> AuditOptions {
        AuditOptions(glossary: glossary, ledger: ledger, decisions: decisions, contextCheck: contextCheck,
                     instructions: instructions)
    }

    /// 翻訳の設定 (利用者の翻訳への指示も、ここで入れる)
    public static func translation(glossary: String, instructions: String) -> TranslationOptions {
        TranslationOptions(glossary: glossary, instructions: instructions)
    }
}

/// テストを走らせる条件。2 通り:
/// - `evalDefaults`: 今の `--eval-llm` と同じ (設定・台帳・記憶を何も足さない。問題の語彙のヒントと訳語の対だけ)
/// - `init(state:)`: モデルの状態から作る (語彙のヒント・台帳の入切・文脈の確認・監査と翻訳のメモリ・記憶と reuse の入切)。
///   作る監査・翻訳の設定は、アプリが本番で作る物と同じ (`AppTaskOptions`)
public struct ExamConditions: Sendable {
    @frozen public enum Kind: String, Codable, Sendable {
        case evalDefaults
        case modelState
    }

    public var kind: Kind
    /// 語彙のヒント (設定の initialPrompt)
    public var hint: String
    /// 台帳を使うか
    public var useLedger: Bool
    public var ledger: CorrectionLedger
    /// 監査で、同じ音の語を話の流れで見直すか
    public var contextCheck: Bool
    /// 役目ごとのメモリ (設定のまま。LLM に渡す前に、監査・翻訳の側が整える)
    public var auditInstructions: String
    public var translationInstructions: String
    /// 訳の記憶と、次の翻訳に使うか
    public var memory: TranslationMemory
    public var reuseMemory: Bool

    /// 今の `--eval-llm` と同じ条件
    public static let evalDefaults = ExamConditions(kind: .evalDefaults, hint: "", useLedger: false, ledger: CorrectionLedger(),
                                                    contextCheck: true, auditInstructions: "", translationInstructions: "",
                                                    memory: TranslationMemory(), reuseMemory: false)

    init(kind: Kind, hint: String, useLedger: Bool, ledger: CorrectionLedger, contextCheck: Bool,
         auditInstructions: String, translationInstructions: String, memory: TranslationMemory, reuseMemory: Bool) {
        self.kind = kind
        self.hint = hint
        self.useLedger = useLedger
        self.ledger = ledger
        self.contextCheck = contextCheck
        self.auditInstructions = auditInstructions
        self.translationInstructions = translationInstructions
        self.memory = memory
        self.reuseMemory = reuseMemory
    }

    /// モデルの状態から作る
    public init(state: ModelState) {
        self.init(kind: .modelState, hint: state.string(.initialPrompt), useLedger: state.bool(.useLedger),
                  ledger: state.ledger, contextCheck: state.bool(.auditContextCheck),
                  auditInstructions: state.string(.auditInstructions),
                  translationInstructions: state.string(.translationInstructions),
                  memory: state.memory, reuseMemory: state.bool(.reuseTranslationMemory))
    }

    // MARK: 設定を作る (モデルの状態の条件だけ)

    /// 走らせる時の台帳 (使う設定が切なら nil。問題にした直しは抜く)
    func runLedger(_ exam: ExamSet) -> CorrectionLedger? {
        useLedger ? ledger.excluding(exam.ledgerExclusions) : nil
    }

    /// 問題の語彙のヒントと、設定の語彙のヒントを合わせた物 (設定の物を先に。空の物は入れない)
    static func combinedHint(_ hint: String, _ caseGlossary: String?) -> String {
        [hint, caseGlossary ?? ""].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// 問題 c の監査の設定 (アプリの `makeAuditOptions` と同じ作り。語彙のヒントは `effectiveHint` と同じ合わせ方)
    public func auditOptions(for c: AuditEvalCase, ledger: CorrectionLedger?) -> AuditOptions {
        let glossary = AppTaskOptions.effectiveHint(Self.combinedHint(hint, c.glossary), ledger: ledger)
        return AppTaskOptions.audit(glossary: glossary, ledger: ledger, decisions: [:], contextCheck: contextCheck,
                                    instructions: auditInstructions)
    }

    /// 問題 c の翻訳の設定 (アプリの `makeTranslationOptions` と同じ作り)
    public func translationOptions(for c: TranslationEvalCase, ledger: CorrectionLedger?) -> TranslationOptions {
        let glossary = AppTaskOptions.effectiveHint(Self.combinedHint(hint, c.glossary), ledger: ledger)
        return AppTaskOptions.translation(glossary: glossary, instructions: translationInstructions)
    }

    /// 問題 c の翻訳に渡す記憶の写し: アプリと同じく、reuse が切なら覚えた文も訳語の対も覚えた決まりも渡さない
    /// (止める検査は渡す。`TranslationMemory.lookup(target:reuse:)`)。それに、問題の訳語の対を足す
    /// (`--eval-llm` と同じ。同じ原語は問題の対を使う)。問題の行と同じ文は、走らせる側が記憶から抜く
    public func translationLookup(for c: TranslationEvalCase) -> TranslationMemoryLookup? {
        let own = LLMEval.termLookup(c)
        let target = c.targetLanguage
        let base = memory.lookup(target: target)
        let ownTerms = own?.terms ?? []
        let ownSources = Set(ownTerms.map { $0.source.lowercased() })
        let memoryTerms = reuseMemory ? base.terms.filter { !ownSources.contains($0.source.lowercased()) } : []
        let sentences = reuseMemory
            ? memory.sentences.filter { TranslationMemory.normalizedTarget($0.target) == base.target } : []
        // 覚えた決まりも、reuse が入の時だけ (アプリの `TranslationMemory.lookup(target:reuse:)` と同じ)
        let lookup = TranslationMemoryLookup(target: target, sentences: sentences, terms: ownTerms + memoryTerms,
                                             suppressedChecks: base.suppressedChecks,
                                             rules: reuseMemory ? memory.ruleList(target: target) : [])
        return lookup.isEmpty && lookup.terms.isEmpty && lookup.suppressedChecks.isEmpty && lookup.rules.isEmpty
            ? nil : lookup
    }

    /// 結果に残す、条件の要約
    public func summary(for exam: ExamSet) -> ExamConditionsSummary {
        let used = runLedger(exam)
        return ExamConditionsSummary(kind: kind, hintLength: hint.count, useLedger: kind == .modelState && useLedger,
                                     ledgerEntries: used?.corrections.count ?? 0,
                                     ledgerExcluded: kind == .modelState && useLedger
                                        ? ledger.corrections.count - (used?.corrections.count ?? 0) : 0,
                                     contextCheck: contextCheck,
                                     auditInstructionsLength: UserInstructions.cleaned(auditInstructions)?.count ?? 0,
                                     translationInstructionsLength: UserInstructions.cleaned(translationInstructions)?.count ?? 0,
                                     memorySentences: memory.sentences.count, memoryTerms: memory.terms.count,
                                     reuseMemory: reuseMemory)
    }
}

/// 結果に残す条件の要約
public struct ExamConditionsSummary: Codable, Hashable, Sendable {
    public var kind: ExamConditions.Kind
    /// 語彙のヒントの字数
    public var hintLength: Int
    public var useLedger: Bool
    /// 走らせた時の台帳の件数と、問題にしたので抜いた件数
    public var ledgerEntries: Int
    public var ledgerExcluded: Int
    public var contextCheck: Bool
    /// メモリの字数 (整えた後)
    public var auditInstructionsLength: Int
    public var translationInstructionsLength: Int
    public var memorySentences: Int
    public var memoryTerms: Int
    public var reuseMemory: Bool
}
