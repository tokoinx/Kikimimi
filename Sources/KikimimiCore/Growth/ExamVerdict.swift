import Foundation

/// 前の結果と後の結果を、役目ごとに比べた判定
@frozen public enum ExamVerdict: Equatable, Sendable {
    /// 悪くなった所が無く、良くなった所が 1 つ以上
    case better
    /// どちらでもない
    case same
    /// 悪くなった所が 1 つ以上 (`--eval-llm --baseline` の「悪くなった」と同じ条件)
    case worse
    /// 比べられない
    case notComparable(Reason)

    /// 比べられない訳
    @frozen public enum Reason: Equatable, Sendable {
        /// 問題集の中身 (指紋) が違う
        case differentExam(before: String, after: String)
        /// 問題の数か行の数が違う
        case differentSize(casesBefore: Int, casesAfter: Int, linesBefore: Int, linesAfter: Int)
        /// 前の結果に、この役目が無い
        case missingBefore
        /// 後の結果に、この役目が無い
        case missingAfter
    }
}

/// 変わった数 1 つ
public struct ExamCountChange: Equatable, Sendable {
    /// 数の名前 (`--eval-llm --baseline` の行と同じ英語の名前。例: "harmed"・"chrF")
    public var name: String
    /// 訳す先 (翻訳の時)
    public var target: String?
    public var before: Double
    public var after: Double
    /// 良くなった向きか
    public var improved: Bool
}

/// 前後で区分が変わった行 1 つ
public struct ExamLineChange: Equatable, Sendable {
    public var caseID: String
    /// 行の番号 (0 始まり。翻訳は、まとめて訳した行の全部)
    public var lines: [Int]
    /// 原文
    public var source: String
    /// 前と後の区分 (監査: `AuditLineOutcome.Kind` の名前。翻訳: 区分と印をつないだ物。例 "translated+copied")
    public var before: String
    public var after: String
    /// 前と後の出力
    public var outputBefore: String?
    public var outputAfter: String?
}

/// 役目 1 つの比べ
public struct ExamRoleComparison: Equatable, Sendable {
    public var role: ModelRole
    public var verdict: ExamVerdict
    /// 変わった数 (前と後で違う物だけ)
    public var changes: [ExamCountChange]
    /// 前後で区分が変わった行
    public var lines: [ExamLineChange]
}

/// テストの結果を比べる (純粋な関数。命令行の `--eval-llm --baseline` の判定も、ここの条件を使う)
public enum ExamComparison {
    /// 監査の「悪くなった」: 壊した + 間違って直した が増えた、または 直せた数 (提案を含む) が減った
    public static func auditIsWorse(_ now: AuditEvalScore, than before: AuditEvalScore) -> Bool {
        now.harmed + now.wrongFixes > before.harmed + before.wrongFixes
            || found(now) < found(before)
    }

    /// 監査の「良くなった」(悪くなった所が無い時に見る): 直せた数が増えた、または 壊した + 間違って直した が減った
    static func auditIsBetter(_ now: AuditEvalScore, than before: AuditEvalScore) -> Bool {
        found(now) > found(before) || now.harmed + now.wrongFixes < before.harmed + before.wrongFixes
    }

    /// 直せた数 (自動 + 提案)
    static func found(_ s: AuditEvalScore) -> Int { s.fixedAutomatically + s.fixedBySuggestion }

    /// 翻訳の「良くなった」(悪くなった所が無い時に見る): 訳す先のどれかで、訳せた・その言語・数・語が増えた、
    /// 写し・繰り返しが減った、chrF が 1.0 を超えて上がった (`tools/translation-eval/evaluate.py` と同じ幅)
    static func translationIsBetter(_ now: [String: TranslationEvalScore], than before: [String: TranslationEvalScore],
                                    closeness: Bool = true) -> Bool {
        for (target, a) in now {
            guard let b = before[target] else { continue }
            if a.translated > b.translated || a.inTarget > b.inTarget || a.numbersKept > b.numbersKept
                || a.termsKept > b.termsKept || a.copied < b.copied || a.repeated < b.repeated {
                return true
            }
            if closeness, let x = a.chrF, let y = b.chrF, x > y + LLMEval.chrFTolerance { return true }
        }
        return false
    }

    /// 翻訳の「悪くなった」を、点検の数だけで見る (chrF は見ない。案の測りの、標準の問題集の判定)
    static func translationChecksWorse(_ now: [String: TranslationEvalScore],
                                       than before: [String: TranslationEvalScore]) -> Bool {
        for (target, a) in now {
            guard let b = before[target] else { continue }
            if a.lines != b.lines || a.cases != b.cases { return true }
            if a.translated < b.translated || a.inTarget < b.inTarget || a.numbersKept < b.numbersKept
                || a.termsKept < b.termsKept || a.copied > b.copied || a.repeated > b.repeated {
                return true
            }
        }
        return false
    }

    /// 前の結果 before と後の結果 after を、役目ごと (どちらかに在る役目。監査・翻訳の順) に比べる
    public static func compare(before: ExamResult, after: ExamResult) -> [ExamRoleComparison] {
        let roles = [ModelRole.audit, .translation].filter { before.roles.contains($0) || after.roles.contains($0) }
        return roles.map { compare(role: $0, before: before, after: after) }
    }

    /// closeness が false の時、翻訳の判定は点検の数だけで決める (chrF の数は、変わった数としては残す)。
    /// 段 2 のテストの比べ (`compare(before:after:)`) は、いつも true
    static func compare(role: ModelRole, before: ExamResult, after: ExamResult,
                        closeness: Bool = true) -> ExamRoleComparison {
        func notComparable(_ reason: ExamVerdict.Reason) -> ExamRoleComparison {
            ExamRoleComparison(role: role, verdict: .notComparable(reason), changes: [], lines: [])
        }
        guard before.examFingerprint == after.examFingerprint else {
            return notComparable(.differentExam(before: before.examFingerprint, after: after.examFingerprint))
        }
        switch role {
        case .audit:
            guard let b = before.audit else { return notComparable(.missingBefore) }
            guard let a = after.audit else { return notComparable(.missingAfter) }
            guard a.cases == b.cases, a.lineCount == b.lineCount, a.score.cases == b.score.cases,
                  a.score.errorLines + a.score.cleanLines == b.score.errorLines + b.score.cleanLines else {
                return notComparable(.differentSize(casesBefore: b.cases, casesAfter: a.cases, linesBefore: b.lineCount,
                                                   linesAfter: a.lineCount))
            }
            let verdict: ExamVerdict = auditIsWorse(a.score, than: b.score) ? .worse
                : (auditIsBetter(a.score, than: b.score) ? .better : .same)
            return ExamRoleComparison(role: role, verdict: verdict, changes: auditChanges(a.score, b.score),
                                      lines: auditLineChanges(before: b.lines, after: a.lines))
        case .translation:
            guard let b = before.translation else { return notComparable(.missingBefore) }
            guard let a = after.translation else { return notComparable(.missingAfter) }
            guard a.cases == b.cases, a.lineCount == b.lineCount, a.score.lines == b.score.lines else {
                return notComparable(.differentSize(casesBefore: b.cases, casesAfter: a.cases, linesBefore: b.lineCount,
                                                   linesAfter: a.lineCount))
            }
            let worse = closeness ? !LLMEval.translationRegressions(a.byTarget, baseline: b.byTarget).isEmpty
                : translationChecksWorse(a.byTarget, than: b.byTarget)
            let verdict: ExamVerdict = worse ? .worse
                : (translationIsBetter(a.byTarget, than: b.byTarget, closeness: closeness) ? .better : .same)
            return ExamRoleComparison(role: role, verdict: verdict, changes: translationChanges(a.byTarget, b.byTarget),
                                      lines: translationLineChanges(before: b.lines, after: a.lines))
        case .transcription, .chat:
            return notComparable(.missingBefore)
        }
    }

    static func auditChanges(_ a: AuditEvalScore, _ b: AuditEvalScore) -> [ExamCountChange] {
        // (名前, 後, 前, 増えると良いか)
        let rows: [(String, Int, Int, Bool)] = [
            ("fixed automatically", a.fixedAutomatically, b.fixedAutomatically, true),
            ("fixed incl. suggestions", found(a), found(b), true),
            ("wrong fixes", a.wrongFixes, b.wrongFixes, false),
            ("missed", a.missed, b.missed, false),
            ("harmed", a.harmed, b.harmed, false),
            ("false suggestions", a.falseSuggestions, b.falseSuggestions, false)
        ]
        return rows.filter { $0.1 != $0.2 }.map {
            ExamCountChange(name: $0.0, target: nil, before: Double($0.2), after: Double($0.1), improved: ($0.1 > $0.2) == $0.3)
        }
    }

    static func translationChanges(_ now: [String: TranslationEvalScore],
                                   _ before: [String: TranslationEvalScore]) -> [ExamCountChange] {
        var out: [ExamCountChange] = []
        for target in now.keys.sorted() {
            guard let a = now[target], let b = before[target] else { continue }
            let rows: [(String, Int, Int, Bool)] = [
                ("translated", a.translated, b.translated, true),
                ("in the target language", a.inTarget, b.inTarget, true),
                ("numbers kept", a.numbersKept, b.numbersKept, true),
                ("terms kept", a.termsKept, b.termsKept, true),
                ("copied", a.copied, b.copied, false),
                ("repeated", a.repeated, b.repeated, false)
            ]
            for row in rows where row.1 != row.2 {
                out.append(ExamCountChange(name: row.0, target: target, before: Double(row.2), after: Double(row.1),
                                           improved: (row.1 > row.2) == row.3))
            }
            if let x = a.chrF, let y = b.chrF, x != y {
                out.append(ExamCountChange(name: "chrF", target: target, before: y, after: x, improved: x > y))
            }
        }
        return out
    }

    static func auditLineChanges(before: [AuditLineOutcome], after: [AuditLineOutcome]) -> [ExamLineChange] {
        var old: [String: AuditLineOutcome] = [:]
        for line in before { old[line.caseID + "\u{1}" + String(line.index)] = line }
        return after.compactMap { line in
            guard let b = old[line.caseID + "\u{1}" + String(line.index)], b.kind != line.kind else { return nil }
            return ExamLineChange(caseID: line.caseID, lines: [line.index], source: line.source, before: b.kind.rawValue,
                                  after: line.kind.rawValue, outputBefore: b.output, outputAfter: line.output)
        }
    }

    /// 翻訳の区分の名前 (区分と印をつなぐ)
    static func label(_ line: TranslationLineOutcome) -> String {
        var parts = [line.kind.rawValue]
        if line.notInTarget { parts.append("notInTarget") }
        if line.copied { parts.append("copied") }
        if line.repeated { parts.append("repeated") }
        return parts.joined(separator: "+")
    }

    /// 翻訳の行ごとの変化。同じ問題の同じ行の単位で比べる (文のまとめ方が前後で違う単位は、行ごとに見て、区分が違えば出す)
    static func translationLineChanges(before: [TranslationLineOutcome], after: [TranslationLineOutcome]) -> [ExamLineChange] {
        func byLine(_ list: [TranslationLineOutcome]) -> [String: TranslationLineOutcome] {
            var map: [String: TranslationLineOutcome] = [:]
            for unit in list {
                for index in unit.lines { map[unit.caseID + "\u{1}" + String(index)] = unit }
            }
            return map
        }
        let old = byLine(before)
        var seen = Set<String>()
        var out: [ExamLineChange] = []
        for unit in after {
            let key = unit.caseID + "\u{1}" + unit.lines.map(String.init).joined(separator: ",")
            guard seen.insert(key).inserted else { continue }
            let previous = unit.lines.compactMap { old[unit.caseID + "\u{1}" + String($0)] }
            guard let first = previous.first else { continue }
            let beforeLabel = Set(previous.map(label)).sorted().joined(separator: " | ")
            let afterLabel = label(unit)
            guard beforeLabel != afterLabel else { continue }
            out.append(ExamLineChange(caseID: unit.caseID, lines: unit.lines, source: unit.source, before: beforeLabel,
                                      after: afterLabel, outputBefore: first.output, outputAfter: unit.output))
        }
        return out
    }
}

// MARK: 命令行の --eval-llm --baseline の比べ

/// `--eval-llm … --baseline` の比べ (中身は Core。`LLMEvalRunner` は、ここの行を書いて、悪くなったら終了コード 3 を返す)
public enum LLMEvalComparison {
    /// 前の結果と比べる。害が増えた・正しく直せた数が減った・訳す先のどれかで訳の点検が悪くなったら worse。
    /// lines は、命令行に書く行 (書き方は、Core に移す前と 1 字も同じ)
    public static func compare(_ now: LLMEvalReport, with before: LLMEvalReport) -> (lines: [String], worse: Bool) {
        var lines: [String] = []
        func delta(_ name: String, _ a: Int, _ b: Int) -> String { "\(name) \(b) -> \(a) (\(a >= b ? "+" : "")\(a - b))" }
        let found = ExamComparison.found(now.audit)
        let foundBefore = ExamComparison.found(before.audit)
        lines.append("compared with \(before.model)\(before.adapter.map { " + " + $0 } ?? ""):")
        lines.append("  " + delta("fixed automatically", now.audit.fixedAutomatically, before.audit.fixedAutomatically)
                     + ", " + delta("fixed incl. suggestions", found, foundBefore))
        lines.append("  " + delta("harmed", now.audit.harmed, before.audit.harmed)
                     + ", " + delta("wrong fixes", now.audit.wrongFixes, before.audit.wrongFixes)
                     + ", " + delta("false suggestions", now.audit.falseSuggestions, before.audit.falseSuggestions))
        // 翻訳は、訳す先ごとに比べる (前の結果に無い訳す先は比べない)
        for target in now.translationByTarget.keys.sorted() {
            guard let a = now.translationByTarget[target], let b = before.translationByTarget[target] else { continue }
            let points = [b.chrF, a.chrF].map { $0.map { String(format: "%.2f", $0) } ?? "-" }
            lines.append("  \(target): " + delta("translated", a.translated, b.translated)
                         + ", " + delta("in the target language", a.inTarget, b.inTarget)
                         + ", " + delta("numbers kept", a.numbersKept, b.numbersKept)
                         + ", " + delta("terms kept", a.termsKept, b.termsKept)
                         + ", " + delta("copied", a.copied, b.copied)
                         + ", " + delta("repeated", a.repeated, b.repeated)
                         + ", chrF \(points[0]) -> \(points[1])")
        }
        let regressions = LLMEval.translationRegressions(now.translationByTarget, baseline: before.translationByTarget)
        for line in regressions { lines.append("  worse: " + line) }
        let worse = ExamComparison.auditIsWorse(now.audit, than: before.audit) || !regressions.isEmpty
        lines.append(worse ? "RESULT: WORSE than the baseline (do not use this change)" : "RESULT: not worse than the baseline")
        return (lines, worse)
    }
}
