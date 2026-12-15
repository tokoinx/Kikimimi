import Foundation

/// 道具 `--exam` の引数を読んだ物 (読み方を試験できるように、道具から分けた)
public struct ExamToolArguments: Equatable, Sendable {
    /// 覚えた決まり 1 つ (`--rule <訳す先>=<文>`)
    public struct Rule: Equatable, Sendable {
        public var target: String
        public var text: String
    }

    public var examID: String
    public var rulesOnly: Bool
    public var modelPath: String?
    public var reportPath: String?
    public var baselinePath: String?
    public var cpu: Bool
    /// 走らせる役目 (空にはならない。空になる組み合わせは、使い方の誤り)
    public var roles: [ModelRole]
    public var instructions: String?
    public var auditInstructions: String?
    public var rules: [Rule]

    /// 使い方の誤り (理由の 1 行。道具は、これを出して終了コード 2 で終わる)
    public struct UsageError: Error, Equatable, Sendable {
        public var message: String
    }

    /// 使い方の行
    public static var usage: String {
        "usage: Kikimimi --exam <\(BuiltInExams.ids.joined(separator: "|"))> (--rules-only | --model <model.gguf>) [--cpu]"
            + " [--report <out.json>] [--baseline <earlier report.json>] [--roles <translation|audit>]"
            + " [--instructions <text>] [--audit-instructions <text>] [--rule <target>=<text>]..."
    }

    /// 値を何度でも取る引数 (`--rule`)
    static func values(_ name: String, in args: [String]) -> [String] {
        args.indices.filter { args[$0] == name && $0 + 1 < args.count }.map { args[$0 + 1] }
    }

    /// 引数を読む (ファイルは読まない。モデルが在るかは、道具が見る)
    public static func parse(_ args: [String]) -> Result<ExamToolArguments, UsageError> {
        func value(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let rulesOnly = args.contains("--rules-only")
        let modelPath = value("--model")
        guard let examID = value("--exam"), let exam = BuiltInExams.exam(id: examID),
              rulesOnly != (modelPath != nil) else {
            return .failure(UsageError(message: usage))
        }
        var rules: [Rule] = []
        var check = TranslationMemory()
        for raw in values("--rule", in: args) {
            guard let eq = raw.firstIndex(of: "="), !raw[..<eq].isEmpty, !raw[raw.index(after: eq)...].isEmpty else {
                return .failure(UsageError(message: "usage: --rule <target>=<text> (for example --rule en=Use the plain form.)"))
            }
            // 訳す先は、訳せる言語のコードだけ (fr-FR は fr にそろえる。知らないコードは、既定の言語に寄せずに断る)
            let code = String(raw[..<eq])
            let text = String(raw[raw.index(after: eq)...])
            guard let target = TranslationTarget.known(code) else {
                return .failure(UsageError(message: "EXAM FAILED: --rule: unknown target \(code) (known: "
                                           + TranslationTarget.all.joined(separator: ", ") + ")"))
            }
            if case .failure(let reason) = check.setRule(text: text, target: target) {
                return .failure(UsageError(message: "EXAM FAILED: --rule \(target): the rule was not added (\(reason))"))
            }
            rules.append(Rule(target: target, text: text))
        }
        var roles = rulesOnly ? exam.roles.filter { $0 == .audit } : exam.roles
        if let only = value("--roles") {
            guard let role = exam.roles.first(where: { $0.rawValue == only }) else {
                return .failure(UsageError(message: "usage: --roles <\(exam.roles.map(\.rawValue).joined(separator: "|"))>"))
            }
            roles = roles.filter { $0 == role }
        }
        // 何も走らない組み合わせ (例: --rules-only --roles translation。--rules-only は監査だけ) は、使い方の誤り
        guard !roles.isEmpty else {
            return .failure(UsageError(message: "EXAM FAILED: nothing to run: --rules-only runs only the audit role"
                                       + (value("--roles").map { ", and --roles \($0) leaves no role" } ?? "")))
        }
        return .success(ExamToolArguments(examID: exam.id, rulesOnly: rulesOnly, modelPath: modelPath,
                                          reportPath: value("--report"), baselinePath: value("--baseline"),
                                          cpu: args.contains("--cpu"), roles: roles, instructions: value("--instructions"),
                                          auditInstructions: value("--audit-instructions"), rules: rules))
    }

    /// 訳す先ごとの、前の結果と違った行の数 (同じ問題・同じ行で、訳が違う物。訳せなかった行も 1 つの訳として比べる)
    public static func differingLines(before: ExamTranslationPart,
                                      after: ExamTranslationPart) -> [String: (differ: Int, of: Int)] {
        func key(_ l: TranslationLineOutcome) -> String { l.caseID + "|" + l.lines.map(String.init).joined(separator: ",") }
        var old: [String: TranslationLineOutcome] = [:]
        for l in before.lines { old[key(l)] = l }
        var out: [String: (differ: Int, of: Int)] = [:]
        for l in after.lines {
            var cell = out[l.target] ?? (0, 0)
            cell.of += 1
            if old[key(l)]?.output != l.output || old[key(l)] == nil { cell.differ += 1 }
            out[l.target] = cell
        }
        return out
    }
}
