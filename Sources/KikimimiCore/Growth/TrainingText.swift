import Foundation

// 窓「育成」(概要・テスト・履歴) が使う、純粋な口: 戻す時に当てる順の手順と、画面の文を作る所。
// 判定の決まり・指紋の作り方・置き場の形は変えない (それは ModelState・ExamVerdict・ModelVersionStore に在る)。

// MARK: 戻す時の手順

/// 戻す時に当てる手順 1 つ。並びは、差分 (LoRA) → 台帳 → 訳の記憶 → 設定 (`RestorePlan.steps`)
public enum TrainingRestoreStep: Equatable, Sendable {
    /// 履歴の置き場の差分の中身を、差分の置き場へ入れる (前の差分は入れ替わる)
    case installAdapter(AdapterReference)
    /// その種類・その LLM の差分を外す (戻す先には無い)
    case removeAdapter(kind: AdapterKind, modelKey: String)
    /// 台帳 (学習した直し) を、戻す先の物に入れ替える
    case ledger
    /// 訳の記憶 (覚えた訳・訳語・止めた検査) を、戻す先の物に入れ替える
    case memory
    /// 設定 1 つを、戻す先の値にする
    case setting(key: SettingKey, value: SettingValue)
}

/// 差分 (LoRA) を比べる・戻すかの決まり。
/// 状態が持つ差分は、その時に選んでいた LLM の物だけなので、LLM が違う 2 つの状態の差分は、別の LLM の話で、比べられない。
/// 「戻す」が変える物は、「戻す前」の保存が持っている物だけにする (そうでないと、戻すを取り消せない)
public enum TrainingAdapterRule {
    /// 2 つの状態で、選んでいる LLM (設定 `llmModelID` の値) が同じか
    public static func sameLLM(_ current: ModelState, _ target: ModelState) -> Bool {
        current.value(.llmModelID) == target.value(.llmModelID)
    }

    /// LLM が違い、どちらかに差分が在る (= 差分を比べず、戻す時も触らない。画面は 1 行で、そう言う)
    public static func notCompared(_ current: ModelState, _ target: ModelState) -> Bool {
        !sameLLM(current, target) && (!current.adapters.isEmpty || !target.adapters.isEmpty)
    }
}

extension RestorePlan {
    /// 当てる手順 (差分 → 台帳 → 訳の記憶 → 設定の順)。当てられない物 (`blocked`) は入らない。
    /// 差分の手順は、LLM が同じ時だけ入る (`TrainingAdapterRule`)。
    /// 台帳と記憶は、中身が違う時だけ入る。設定は `SettingKey.allCases` の順で、状態に入る設定だけ
    /// (`chatAutoApply` のような、状態に入らない設定は、決して入らない)
    public func steps(current: ModelState, target: ModelState) -> [TrainingRestoreStep] {
        var out: [TrainingRestoreStep] = []
        let adapterChanges = TrainingAdapterRule.sameLLM(current, target) ? diff.adapters : []
        for change in adapterChanges {
            if let after = change.after {
                // 中身が置き場に在る物だけ (無い物は blocked に入っている)
                if adapters.contains(after) { out.append(.installAdapter(after)) }
            } else if change.before != nil {
                out.append(.removeAdapter(kind: change.kind, modelKey: change.modelKey))
            }
        }
        if current.ledger != target.ledger { out.append(.ledger) }
        if current.memory != target.memory { out.append(.memory) }
        for key in SettingKey.modelStateKeys {
            if let value = settings[key.rawValue] { out.append(.setting(key: key, value: value)) }
        }
        return out
    }
}

// MARK: 画面の文

/// 窓「育成」の文を作る所 (今の画面の言語)
public enum TrainingText {
    /// メモリの文の頭 (改行は空白にし、limit 字を超える時は切って「…」を付ける)
    public static func head(_ text: String, limit: Int = 40) -> String {
        let flat = text.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        guard flat.count > limit else { return flat }
        return String(flat.prefix(limit)) + "…"
    }

    /// 版の出どころの名前 (一覧の印・札が無い時の名前)
    public static func originName(_ origin: ModelVersionOrigin) -> String {
        switch origin {
        case .manual: return L("Saved by you")
        case .beforeRestore: return L("Saved automatically before going back")
        case .exam: return L("Saved automatically for a test")
        case .beforeAdoption: return L("Saved automatically before adopting a result")
        case .beforeTraining: return L("Saved automatically before fine-tuning")
        }
    }

    /// 版の数の要約 (一覧の 1 行。メモリは 3 つの役目の字数の合計)
    public static func summaryLine(_ summary: ModelVersionSummary) -> String {
        let memory = summary.instructionLengths.values.reduce(0, +)
        return L("Memory: %1$d characters, corrections: %2$d, translations: %3$d, adapters: %4$d",
                 memory, summary.ledgerEntries, summary.memorySentences, summary.adapters)
    }

    /// 問題集の名前 (知らない id は、id のまま)
    public static func examName(_ id: String) -> String {
        switch id {
        case BuiltInExams.shortID: return L("Standard, short")
        case BuiltInExams.fullID: return L("Standard, detailed")
        case OwnExamBuilder.examID: return L("Your question set")
        default: return id
        }
    }

    /// 監査の見出し (数えた数をそのまま出す。合成の点は作らない)
    public static func auditHeadline(_ score: AuditEvalScore) -> String {
        L("Found %1$d of %2$d lines that needed fixing (%3$d fixed automatically, %4$d suggested). Correct lines broken: %5$d",
          score.fixedAutomatically + score.fixedBySuggestion, score.errorLines, score.fixedAutomatically,
          score.fixedBySuggestion, score.harmed)
    }

    /// 翻訳の見出し (形の検査を通った行の数と、人の訳が在る時は chrF)
    public static func translationHeadline(passed: Int, lines: Int, chrF: Double?) -> [String] {
        var out = [L("%1$d of %2$d lines passed the form checks.", passed, lines)]
        if let chrF { out.append(L("Closeness to the human translation (chrF): %.1f", chrF)) }
        return out
    }

    /// 結果の一覧の 1 行の見出し (要約の数から。役目の無い所は出さない)
    public static func shortHeadline(_ h: ExamHeadline) -> String {
        var parts: [String] = []
        if let errors = h.auditErrorLines, let found = h.auditFound {
            parts.append(L("Audit: found %1$d of %2$d", found, errors))
        }
        if let lines = h.translationLines, let passed = h.translationPassed {
            parts.append(L("Translation: %1$d of %2$d passed", passed, lines))
        }
        return parts.joined(separator: L(", "))
    }

    /// 変わった数の名前 (`ExamCountChange.name` の英語の名前から。知らない名前は、そのまま)
    public static func countName(_ name: String) -> String {
        switch name {
        case "fixed automatically": return L("Fixed automatically")
        case "fixed incl. suggestions": return L("Found (including suggestions)")
        case "wrong fixes": return L("Wrong fixes")
        case "missed": return L("Missed")
        case "harmed": return L("Correct lines broken")
        case "false suggestions": return L("Suggestions on correct lines")
        case "translated": return L("Translated")
        case "in the target language": return L("In the target language")
        case "numbers kept": return L("Numbers kept")
        case "terms kept": return L("Terms kept")
        case "copied": return L("Copied from the source")
        case "repeated": return L("Repeated")
        default: return name
        }
    }

    /// 前と違った行の、区分の名前 (監査: `AuditLineOutcome.Kind`。翻訳: 区分と印を + でつないだ物。前の単位が
    /// いくつかの時は " | " でつながる)。知らない名前は、そのまま
    public static func lineKindText(_ label: String) -> String {
        label.components(separatedBy: " | ").map { unit in
            unit.components(separatedBy: "+").map { part -> String in
                switch part {
                case "fixed": return L("Fixed")
                case "fixedBySuggestion": return L("Fixed by a suggestion")
                case "wrongFix": return L("Wrong fix")
                case "missed": return L("Missed")
                case "harmed": return L("Broke a correct line")
                case "falseSuggestion": return L("Suggestion on a correct line")
                case "clean": return L("Correct")
                case "translated": return L("Translated")
                case "asSource": return L("Kept as the source")
                case "untranslated": return L("Not translated")
                case "notInTarget": return L("Not in the target language")
                case "copied": return L("Copied from the source")
                case "repeated": return L("Repeated")
                default: return part
                }
            }.joined(separator: L(", "))
        }.joined(separator: " / ")
    }

    /// 前との判定の札の語 (色だけで分けない。語を必ず出す)
    public static func verdictName(_ verdict: ExamVerdict) -> String {
        switch verdict {
        case .better: return L("Better")
        case .same: return L("No change")
        case .worse: return L("Worse")
        case .notComparable: return L("Cannot compare")
        }
    }

    /// 比べられない訳 (1 行)。比べられる判定には nil
    public static func verdictReason(_ verdict: ExamVerdict) -> String? {
        guard case .notComparable(let reason) = verdict else { return nil }
        switch reason {
        case .differentExam: return L("The questions are different from the earlier test.")
        case .differentSize: return L("The number of questions is different from the earlier test.")
        case .missingBefore: return L("The earlier test has no result for this.")
        case .missingAfter: return L("This test has no result for this.")
        }
    }
}
