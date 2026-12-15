import Foundation

/// テストの見積もりの元 (1 行あたりの秒。Qwen3.5 4B・M1 で記録に在る速さ)。見積もりは、ここの値だけから作る
public enum ExamTiming {
    /// 役目ごとの、1 行あたりの秒。qwen3.5-4b で測った値から決めた (2026-12-15):
    /// 監査は standard-short で 2.3 秒/行、README の記録で 2.0〜2.3 秒/行。
    /// 翻訳は standard-short で 1.4 秒/行、README の記録 (translation-terms) で 3.7 秒/行。その間の 3 秒にする
    public static func secondsPerLine(_ role: ModelRole) -> Double {
        switch role {
        case .audit: return 2.0
        case .translation: return 3.0
        case .transcription, .chat: return 0
        }
    }

    /// この行の数より少ない役目の結果は「参考」(数が少なく、たまたまの差が大きい。`tools/translation-eval/evaluate.py` と同じ 30 行)
    public static let referenceLineMinimum = 30
}

/// 走らせる間、台帳の規則から抜く直し (問題にした直し。自分の答えを見て直さないように)
public struct ExamLedgerExclusion: Codable, Hashable, Sendable {
    public var wrong: String
    public var right: String

    public init(wrong: String, right: String) {
        self.wrong = wrong
        self.right = right
    }
}

/// テストの問題集: 監査の問題と翻訳の問題 (`--eval-llm` の場面と同じ形)
public struct ExamSet: Codable, Hashable, Sendable {
    public var id: String
    public var audit: [AuditEvalCase]
    public var translation: [TranslationEvalCase]
    /// 走らせる間、台帳の規則から抜く直し (利用者のデータから作った問題集だけ)
    public var ledgerExclusions: [ExamLedgerExclusion]

    public init(id: String, audit: [AuditEvalCase] = [], translation: [TranslationEvalCase] = [],
                ledgerExclusions: [ExamLedgerExclusion] = []) {
        self.id = id
        self.audit = audit
        self.translation = translation
        self.ledgerExclusions = ledgerExclusions
    }

    /// 場面のまとまり (`LLMEvalSet`) をつないで作る
    public init(id: String, sets: [LLMEvalSet]) {
        self.init(id: id, audit: sets.flatMap(\.audit), translation: sets.flatMap(\.translation))
    }

    /// 訳す先 target へ訳す問題だけの問題集 (監査の問題は入れない)。id は「<id>-translation-<訳す先>」。
    /// 台帳から抜く物は、そのまま
    public func translationOnly(target: String) -> ExamSet {
        let t = TranslationTarget.normalized(target)
        // 名前が、もう「-translation」で終わる時は、重ねない (例: standard-short-translation → standard-short-translation-ja)
        return ExamSet(id: id + (id.hasSuffix("-translation") ? "-" : "-translation-") + t,
                       translation: translation.filter { TranslationTarget.normalized($0.targetLanguage) == t },
                       ledgerExclusions: ledgerExclusions)
    }

    private struct Body: Encodable {
        var audit: [AuditEvalCase]
        var translation: [TranslationEvalCase]
        var ledgerExclusions: [ExamLedgerExclusion]
    }

    /// 問題の中身の指紋 (SHA-256 の 16 進)。id は入れない (同じ中身なら同じ指紋)。
    /// 中身を JSON にできなかった時は、ほかのどの指紋とも合わない、1 回きりの印を返す
    /// (空のデータから作ると、違う問題集どうしが同じ指紋になり、比べられない物を比べてしまうため。合わなければ「比べられない」になる)
    public var fingerprint: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return Self.fingerprint(of: try? encoder.encode(Body(audit: audit, translation: translation,
                                                             ledgerExclusions: ledgerExclusions)))
    }

    /// 指紋を作る。data が nil (JSON にできなかった) なら、1 回きりの印 ("unencodable-" と UUID)
    static func fingerprint(of data: Data?) -> String {
        guard let data else { return "unencodable-" + UUID().uuidString.lowercased() }
        return ModelDigest.sha256(data)
    }

    /// 問題の在る役目 (監査・翻訳の順)
    public var roles: [ModelRole] {
        var out: [ModelRole] = []
        if !audit.isEmpty { out.append(.audit) }
        if !translation.isEmpty { out.append(.translation) }
        return out
    }

    /// 役目の問題の数
    public func cases(for role: ModelRole) -> Int {
        switch role {
        case .audit: return audit.count
        case .translation: return translation.count
        case .transcription, .chat: return 0
        }
    }

    /// 役目の行の数
    public func lines(for role: ModelRole) -> Int {
        switch role {
        case .audit: return audit.reduce(0) { $0 + $1.lines.count }
        case .translation: return translation.reduce(0) { $0 + $1.lines.count }
        case .transcription, .chat: return 0
        }
    }

    /// 役目の結果が「参考」か (問題が在って、行が 30 行未満)
    public func isReferenceOnly(_ role: ModelRole) -> Bool {
        let n = lines(for: role)
        return n > 0 && n < ExamTiming.referenceLineMinimum
    }

    /// 見積もりの秒 (役目ごと)
    public func estimatedSeconds(for role: ModelRole) -> Double {
        Double(lines(for: role)) * ExamTiming.secondsPerLine(role)
    }

    /// 見積もりの秒 (全部)。roles を渡すと、その役目だけ
    public func estimatedSeconds(roles: [ModelRole]? = nil) -> Double {
        (roles ?? self.roles).reduce(0) { $0 + estimatedSeconds(for: $1) }
    }
}

// MARK: 標準の問題集

/// アプリに入れる標準の問題集。材料は `Tests/Fixtures/llm-eval/` の、このプロジェクトが手で書いた場面だけ。
/// SwiftPM の resources は使わず、台本 (`tools/llm-eval/embed_exams.py`) が JSON の文を Swift のソースに埋める
/// (`BuiltInExamsGenerated.swift`。元のファイルと同じ事は `BuiltInExamsTests` が見る)
public enum BuiltInExams {
    public static let shortID = "standard-short"
    public static let fullID = "standard-full"

    /// 短い方 (Qwen3.5 4B で約 3〜4 分): 前から在る問題 (監査 12・翻訳 3) と、人の訳つきの翻訳 3 と、訳語の対つきの翻訳 10。
    /// 翻訳は詳しい方と同じ 16 問題・34 行 (30 行に満たないと、判定がいつも「参考」になるため)
    static let shortFiles = ["seed.json", "translation-mini.json", "translation-terms.json"]
    /// 詳しい方 (約 10 分): 短い方に、文の流れが頼りの監査 (16 場面と、40 行 × 2) を足す
    static let fullFiles = ["seed.json", "context.json", "context-long.json", "translation-mini.json", "translation-terms.json"]

    /// 埋めた場面を読む。読めない文は、空の場面にする (`BuiltInExamsTests` が、全部読める事を見る)
    static func set(named name: String) -> LLMEvalSet {
        guard let json = embeddedFiles.first(where: { $0.name == name })?.json,
              let set = try? JSONDecoder().decode(LLMEvalSet.self, from: Data(json.utf8)) else {
            return LLMEvalSet(name: name)
        }
        return set
    }

    /// 1 回だけ読む (画面が描くたびに呼ぶので、埋めた JSON を読み直さない)
    public static let standardShort = ExamSet(id: shortID, sets: shortFiles.map(set(named:)))
    public static let standardFull = ExamSet(id: fullID, sets: fullFiles.map(set(named:)))

    /// 標準の問題集の id の一覧
    public static let ids = [shortID, fullID]

    /// id から標準の問題集を返す (知らない id は nil)
    public static func exam(id: String) -> ExamSet? {
        switch id {
        case shortID: return standardShort
        case fullID: return standardFull
        default: return nil
        }
    }
}

// MARK: 利用者のデータから作る問題集

/// 利用者のデータ (台帳・訳の記憶) から作る問題集。
/// 翻訳は、訳の記憶の取り分けた直し (`TranslationMemory.evaluationCases`)。
/// 監査は、台帳の効いている直しのうち、例の行が在り、訳と同じ決まりで取り分けた物 (5 件に 1 件) から作る
public enum OwnExamBuilder {
    public static let examID = "own"

    /// 直す必要の無い行を、誤りの問題の何倍まで足すか
    public static let cleanLinesPerError = 2

    /// 監査の問題に取り分ける直しか。誤り・正しい形・言語をそろえた文の FNV-1a 64 で決める
    /// (ハッシュは、訳の記憶の取り分けと同じ関数 `TranslationMemory.isHeldOut`)
    public static func isHeldOut(_ c: LearnedCorrection) -> Bool {
        TranslationMemory.isHeldOut(heldOutKey(c))
    }

    static func heldOutKey(_ c: LearnedCorrection) -> String {
        [TranslationMemory.normalizedSource(c.wrong), TranslationMemory.normalizedSource(c.right),
         TranslationMemory.normalizedSource(c.language ?? "")].joined(separator: "\u{1}")
    }

    /// 問題集を作る。cleanLines は、直す必要の無かった行 (`FineTuneData` と同じ物を、アプリが渡す)
    public static func build(ledger: CorrectionLedger, memory: TranslationMemory, cleanLines: [FineTuneData.CleanLine],
                             detector: LanguageDetector? = LLMEval.defaultLanguageDetector) -> ExamSet {
        // 誤りの問題: 1 件 = 1 問 (行 = 例の行、正解 = 直した行。直し方は `FineTuneData` と同じ `Auditor.applyFix`)
        var audit: [AuditEvalCase] = []
        var exclusions: [ExamLedgerExclusion] = []
        let held = ledger.corrections.filter { $0.isActive && isHeldOut($0) }
            .sorted { CorrectionLedger.key($0.wrong, $0.right) < CorrectionLedger.key($1.wrong, $1.right) }
        for c in held {
            guard let example = c.example, !example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let fixed = Auditor.applyFix(to: example, wrong: c.wrong, right: c.right) else { continue }
            let language = c.language.flatMap { $0.isEmpty ? nil : $0 } ?? detector?(example) ?? "en"
            let short = String(c.id.uuidString.lowercased().prefix(8))
            audit.append(AuditEvalCase(id: "ledger-\(short)", language: language, lines: [example], expected: [fixed]))
            exclusions.append(ExamLedgerExclusion(wrong: c.wrong, right: c.right))
        }
        // 直す必要の無い行: 誤りの問題の 2 倍まで。台帳の誤りの語 (効いている・止めた直し) を含む行は使わない
        // (`FineTuneData` の選び方と同じ)。選ぶ順は、そろえた文の FNV-1a 64 の小さい順 (乱数は使わない)
        let decided = ledger.corrections.filter { $0.isActive || $0.isBlocked }
        var seen = Set<String>()
        var pool: [(hash: UInt64, key: String, text: String, line: FineTuneData.CleanLine)] = []
        for line in cleanLines {
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = TranslationMemory.normalizedSource(text)
            guard !key.isEmpty, !decided.contains(where: { text.range(of: $0.wrong, options: .caseInsensitive) != nil }),
                  seen.insert(key).inserted else { continue }
            pool.append((TranslationMemory.stableHash(key), key, text, line))
        }
        pool.sort { ($0.hash, $0.key) < ($1.hash, $1.key) }
        for item in pool.prefix(audit.count * cleanLinesPerError) {
            let language = item.line.language.flatMap { $0.isEmpty ? nil : $0 } ?? detector?(item.text) ?? "en"
            let id = "clean-" + String(String(item.hash, radix: 16).suffix(8))
            audit.append(AuditEvalCase(id: id, language: language, lines: [item.text], expected: [item.text]))
        }
        return ExamSet(id: examID, audit: audit, translation: memory.evaluationCases(detector: detector),
                       ledgerExclusions: exclusions)
    }
}

extension CorrectionLedger {
    /// 問題にした直しを抜いた台帳 (テストを走らせる間だけ使う)
    public func excluding(_ exclusions: [ExamLedgerExclusion]) -> CorrectionLedger {
        guard !exclusions.isEmpty else { return self }
        let keys = Set(exclusions.map { Self.key($0.wrong, $0.right) })
        var out = self
        out.corrections.removeAll { keys.contains(Self.key($0.wrong, $0.right)) }
        return out
    }
}
