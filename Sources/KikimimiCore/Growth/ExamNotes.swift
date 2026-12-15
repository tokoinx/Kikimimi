import Foundation

/// テストの結果の画面に添える、正直な一言を決める所 (純粋な関数。判定の決まりは変えない。画面で数えない)。
/// 12-15 に本物の LLM で測って分かった事: 小さな差 (監査の 1 行・翻訳の chrF だけ) でも、判定は「悪くなった」になる。
/// 画面は、そう添える
public enum ExamNotes {
    /// 監査の判定が「良くなった」「悪くなった」で、前と違った行が 1 行だけ (「差は 1 行だけです」と添える)
    public static func isSingleLineAuditChange(_ comparison: ExamRoleComparison) -> Bool {
        guard comparison.role == .audit else { return false }
        switch comparison.verdict {
        case .better, .worse: return comparison.lines.count == 1
        case .same, .notComparable: return false
        }
    }

    /// 翻訳で、数える物 (訳せた・言語・数・語・写し・繰り返し) は変わらず、人の訳との近さ (chrF) だけが変わった
    public static func onlyChrFChanged(_ comparison: ExamRoleComparison) -> Bool {
        comparison.role == .translation && !comparison.changes.isEmpty
            && comparison.changes.allSatisfy { $0.name == "chrF" }
    }

    /// 人の訳が在る行の数 (まとめて訳した単位は、行の数で数える)
    public static func referenceLines(_ part: ExamTranslationPart) -> Int {
        part.lines.filter { $0.reference != nil }.reduce(0) { $0 + $1.lines.count }
    }

    /// 良くなった数と悪くなった数が、両方在る (判定は「悪くなった」。画面は、両方を隠さず並べる)
    public static func hasMixedChanges(_ comparison: ExamRoleComparison) -> Bool {
        comparison.changes.contains { $0.improved } && comparison.changes.contains { !$0.improved }
    }

    /// 判定は「変わらない」なのに、変わった数が在る (判定に数えない数だけが動いた・chrF が幅の内で動いた)
    public static func changedWithoutVerdict(_ comparison: ExamRoleComparison) -> Bool {
        comparison.verdict == .same && !comparison.changes.isEmpty
    }

    /// 判定は「悪くなった」で、良くなった数も在る
    public static func worseWithSomeBetter(_ comparison: ExamRoleComparison) -> Bool {
        comparison.verdict == .worse && hasMixedChanges(comparison)
    }

    /// 数の変化を、悪くなった組と良くなった組に分ける (それぞれ、元の順のまま)
    public static func split(_ changes: [ExamCountChange]) -> (worse: [ExamCountChange], better: [ExamCountChange]) {
        (changes.filter { !$0.improved }, changes.filter { $0.improved })
    }
}

/// テストにかかる時間の見積もり (純粋な関数)。
/// 同じ LLM で走らせた前の結果が在れば、その実測の秒/行。無ければ `ExamTiming` の値に、LLM の大きさの比を掛ける
/// (12-15 の実測: 4B (GGUF 2.74 GB) = 監査 2.30 秒/行・翻訳 1.57 秒/行、9B (5.68 GB) = 4.15・2.74。
/// 大きさの比 2.07 に、秒の比は 1.8 = 少し多めに出る向き)
public enum ExamEstimate {
    /// `ExamTiming` の値を測った LLM (Qwen3.5 4B) の GGUF の大きさ
    public static let referenceModelBytes: Int64 = 2_740_000_000

    /// 1 行あたりの秒。measured (同じ LLM の前の結果の実測) が在れば、それ。
    /// 無ければ `ExamTiming` の値 × (LLM の大きさ ÷ 4B の大きさ)。大きさが分からない時は `ExamTiming` の値のまま
    public static func secondsPerLine(_ role: ModelRole, modelBytes: Int64?, measured: Double?) -> Double {
        if let measured, measured > 0 { return measured }
        let base = ExamTiming.secondsPerLine(role)
        guard let modelBytes, modelBytes > 0 else { return base }
        return base * Double(modelBytes) / Double(referenceModelBytes)
    }

    /// 結果の、役目の実測の秒/行 (その役目が無い・行が 0 の時は nil)
    public static func measuredSecondsPerLine(_ result: ExamResult, role: ModelRole) -> Double? {
        switch role {
        case .audit:
            guard let part = result.audit, part.lineCount > 0, part.seconds > 0 else { return nil }
            return part.seconds / Double(part.lineCount)
        case .translation:
            guard let part = result.translation, part.lineCount > 0, part.seconds > 0 else { return nil }
            return part.seconds / Double(part.lineCount)
        case .transcription, .chat:
            return nil
        }
    }

    /// 問題集の見積もりの秒 (roles の役目の合計)
    public static func seconds(_ exam: ExamSet, roles: [ModelRole], modelBytes: Int64?, measured: [ModelRole: Double]) -> Double {
        roles.reduce(0) { sum, role in
            sum + Double(exam.lines(for: role)) * secondsPerLine(role, modelBytes: modelBytes, measured: measured[role])
        }
    }

    /// 画面に出す分 (切り上げ。0 秒より長ければ、少なくとも 1 分)
    public static func minutes(_ seconds: Double) -> Int {
        seconds <= 0 ? 0 : max(1, Int((seconds / 60).rounded(.up)))
    }
}
