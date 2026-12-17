import Foundation

/// テストの監査の結果
public struct ExamAuditPart: Codable, Hashable, Sendable {
    public var score: AuditEvalScore
    /// 1 行ごとの結果 (問題の順)
    public var lines: [AuditLineOutcome]
    /// 正解と違った行の文 (命令行の `--eval-llm` が書く文と同じ形)
    public var details: [String]
    public var cases: Int
    public var lineCount: Int
    /// かかった秒
    public var seconds: Double
    /// 行が少なく、結果は参考
    public var referenceOnly: Bool
}

/// テストの翻訳の結果
public struct ExamTranslationPart: Codable, Hashable, Sendable {
    public var score: TranslationEvalScore
    /// 訳す先ごとの点
    public var byTarget: [String: TranslationEvalScore]
    /// 訳の単位ごとの結果 (問題の順)
    public var lines: [TranslationLineOutcome]
    public var details: [String]
    public var cases: Int
    public var lineCount: Int
    public var seconds: Double
    public var referenceOnly: Bool
}

/// 見出しに使う数 (新しい合成の点は作らない。今在る点から取る)
public struct ExamHeadline: Codable, Hashable, Sendable {
    /// 監査: 直すべき行の数と、そのうち見つけた行 (自動で直した + 提案で直した)、正しい行を壊した数
    public var auditErrorLines: Int?
    public var auditFound: Int?
    public var auditHarmed: Int?
    /// 翻訳: 行の数と、形の検査を通った行の数 (訳が付き、訳す先の言語で、写しでも繰り返しでもない)、chrF (人の訳が在る時)
    public var translationLines: Int?
    public var translationPassed: Int?
    public var translationChrF: Double?
}

/// テストの結果 1 回分 (`ExamResultStore` に置く。命令行の `--exam --report` が書く JSON)
public struct ExamResult: Codable, Hashable, Sendable, Identifiable {
    /// 書き方の番号
    public static let currentFormat = 1

    public var id: String
    public var format: Int
    public var date: Date
    /// 問題集の id と、中身の指紋
    public var examID: String
    public var examFingerprint: String
    /// 走らせた時のモデルの状態の、役目ごとの指紋 (鍵は役目の名前。`--eval-llm` と同じ条件の時は空)
    public var stateFingerprints: [String: String]
    /// 走らせた時の版の id (在れば)
    public var versionID: String?
    /// LLM の名前 (規則だけの時は "(rules only)")
    public var model: String
    /// 使った差分の名前 (鍵は役目の名前)
    public var adapters: [String: String]
    public var conditions: ExamConditionsSummary
    public var audit: ExamAuditPart?
    public var translation: ExamTranslationPart?

    public init(id: String = UUID().uuidString.lowercased(), date: Date = Date(), exam: ExamSet, conditions: ExamConditions,
                state: ModelState? = nil, versionID: String? = nil, model: String, adapters: [String: String] = [:],
                audit: ExamAuditPart?, translation: ExamTranslationPart?) {
        self.id = id
        format = Self.currentFormat
        self.date = date
        examID = exam.id
        examFingerprint = exam.fingerprint
        stateFingerprints = state?.fingerprints ?? [:]
        self.versionID = versionID
        self.model = model
        self.adapters = adapters
        self.conditions = conditions.summary(for: exam)
        self.audit = audit
        self.translation = translation
    }

    /// 結果の在る役目 (監査・翻訳の順)
    public var roles: [ModelRole] {
        var out: [ModelRole] = []
        if audit != nil { out.append(.audit) }
        if translation != nil { out.append(.translation) }
        return out
    }

    /// 見出しの数
    public var headline: ExamHeadline {
        var h = ExamHeadline()
        if let audit {
            h.auditErrorLines = audit.score.errorLines
            h.auditFound = audit.score.fixedAutomatically + audit.score.fixedBySuggestion
            h.auditHarmed = audit.score.harmed
        }
        if let translation {
            h.translationLines = translation.score.lines
            h.translationPassed = translation.lines.filter(\.passed).reduce(0) { $0 + $1.lines.count }
            h.translationChrF = translation.score.chrF
        }
        return h
    }

    // MARK: 読み書き

    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

// MARK: 走らせる口

/// テストを走らせる口 (役目ごと。エンジンは `TextGenerating` で受ける)。
/// アプリの画面と命令行の `--exam` の両方が、ここを通す (命令行だけの別の道を作らない)
public enum ExamRunner {
    /// 進み
    public struct Progress: Equatable, Sendable {
        public var role: ModelRole
        /// 済んだ問題の数・全部の数
        public var casesDone: Int
        public var casesTotal: Int
        /// 済んだ行の数・全部の数
        public var linesDone: Int
        public var linesTotal: Int
    }

    /// 監査を走らせる。generator が nil なら、規則と (条件の) 台帳だけ
    public static func runAudit(_ exam: ExamSet, conditions: ExamConditions, generator: (any TextGenerating)?,
                                modelName: String?, shouldCancel: () -> Bool = { false },
                                onProgress: (Progress) -> Void = { _ in }) throws -> ExamAuditPart {
        let cases = exam.audit
        let linesTotal = exam.lines(for: .audit)
        var lines: [AuditLineOutcome] = []
        var linesDone = 0
        let started = Date()
        func progress(_ done: Int, _ total: Int) {
            linesDone = cases.prefix(done).reduce(0) { $0 + $1.lines.count }
            onProgress(Progress(role: .audit, casesDone: done, casesTotal: total, linesDone: linesDone, linesTotal: linesTotal))
        }
        let result: (score: AuditEvalScore, details: [String])
        switch conditions.kind {
        case .evalDefaults:
            // 今の --eval-llm と同じ呼び方 (台帳なし・問題の語彙のヒントだけ)
            result = try LLMEval.runAudit(cases, generator: generator, modelName: modelName, shouldCancel: shouldCancel,
                                          onCase: progress, onLines: { found, _ in lines += found })
        case .modelState:
            let ledger = conditions.runLedger(exam)
            result = try LLMEval.runAudit(cases, generator: generator, modelName: modelName, ledger: ledger,
                                          options: { conditions.auditOptions(for: $0, ledger: ledger) },
                                          shouldCancel: shouldCancel, onCase: progress,
                                          onLines: { found, _ in lines += found })
        }
        return ExamAuditPart(score: result.score, lines: lines, details: result.details, cases: cases.count,
                             lineCount: linesTotal, seconds: Date().timeIntervalSince(started),
                             referenceOnly: exam.isReferenceOnly(.audit))
    }

    /// 翻訳を走らせる
    public static func runTranslation(_ exam: ExamSet, conditions: ExamConditions, generator: any TextGenerating,
                                      detector: LanguageDetector? = LLMEval.defaultLanguageDetector,
                                      shouldCancel: () -> Bool = { false },
                                      onProgress: (Progress) -> Void = { _ in }) throws -> ExamTranslationPart {
        let cases = exam.translation
        let linesTotal = exam.lines(for: .translation)
        let started = Date()
        func progress(_ done: Int, _ total: Int) {
            let linesDone = cases.prefix(done).reduce(0) { $0 + $1.lines.count }
            onProgress(Progress(role: .translation, casesDone: done, casesTotal: total, linesDone: linesDone,
                                linesTotal: linesTotal))
        }
        let result: (score: TranslationEvalScore, byTarget: [String: TranslationEvalScore], details: [String],
                     outputs: [LLMEval.TranslationOutput])
        switch conditions.kind {
        case .evalDefaults:
            // 今の --eval-llm と同じ呼び方 (台帳・記憶なし。問題の訳語の対は渡す)
            result = try LLMEval.runTranslation(cases, generator: generator, detector: detector, shouldCancel: shouldCancel,
                                                onCase: progress)
        case .modelState:
            let ledger = conditions.runLedger(exam)
            result = try LLMEval.runTranslation(cases, generator: generator,
                                                options: { conditions.translationOptions(for: $0, ledger: ledger) },
                                                lookup: { conditions.translationLookup(for: $0) },
                                                detector: detector, shouldCancel: shouldCancel, onCase: progress)
        }
        let lines = result.outputs.flatMap { LLMEval.lineOutcomes($0, detector: detector) }
        return ExamTranslationPart(score: result.score, byTarget: result.byTarget, lines: lines, details: result.details,
                                   cases: cases.count, lineCount: linesTotal, seconds: Date().timeIntervalSince(started),
                                   referenceOnly: exam.isReferenceOnly(.translation))
    }
}

// MARK: 結果の置き場

/// テストの結果の要約 (一覧に出す。`index.json` の 1 件)
public struct ExamResultSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var date: Date
    public var examID: String
    public var examFingerprint: String
    public var versionID: String?
    public var model: String
    public var roles: [ModelRole]
    public var headline: ExamHeadline

    public init(_ r: ExamResult) {
        id = r.id
        date = r.date
        examID = r.examID
        examFingerprint = r.examFingerprint
        versionID = r.versionID
        model = r.model
        roles = r.roles
        headline = r.headline
    }
}

/// テストの結果の置き場。`index.json` (要約の一覧。新しい順) と `<id>.json` (結果)。
/// 新しい 100 個まで残す。書き込みは atomic。`index.json` が読めない時は、名前を変えてよける (履歴の置き場と同じ)。
/// index が無い・読めない時は、`<id>.json` から一覧を作り直す (読めない結果のファイルは、一覧に入れず、消さずに残す)
public struct ExamResultStore: Sendable {
    public let directory: URL
    /// 残す数
    public static let limit = 100
    public static let currentFormat = 1

    public init(directory: URL) {
        self.directory = directory
    }

    public enum StoreError: Error, Equatable {
        case notFound(String)
    }

    /// 一覧の結果
    public struct Listing: Sendable {
        /// 要約 (新しい順)
        public var results: [ExamResultSummary]
        /// 読めなかった index.json をよけた場所 (よけた時だけ)
        public var setAside: URL?
    }

    private struct Index: Codable {
        var format: Int
        var results: [ExamResultSummary]
    }

    var indexURL: URL { directory.appendingPathComponent("index.json") }

    func resultURL(_ id: String) -> URL { directory.appendingPathComponent(id + ".json") }

    private func readIndex(date: Date = Date()) -> (Index, URL?) {
        if let data = try? Data(contentsOf: indexURL), !data.isEmpty,
           let index = try? JSONInput.decode(Index.self, from: data, with: ExamResult.decoder()) {
            return (index, nil)
        }
        var aside: URL?
        if FileManager.default.fileExists(atPath: indexURL.path) {
            let url = directory.appendingPathComponent("index.unreadable-\(ModelVersionStore.stamp(date)).json")
            if (try? FileManager.default.moveItem(at: indexURL, to: url)) != nil { aside = url }
        }
        return (Index(format: Self.currentFormat, results: rebuiltSummaries()), aside)
    }

    /// 結果のファイル (`<id>.json`) から、要約の一覧を作り直す (新しい順)。読めないファイルは入れない (消さない)
    private func rebuiltSummaries() -> [ExamResultSummary] {
        let entries = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var out: [ExamResultSummary] = []
        for url in entries where url.pathExtension == "json" {
            let id = url.deletingPathExtension().lastPathComponent
            guard ModelVersionStore.isSafeID(id), id != "index", let result = try? load(id), result.id == id else { continue }
            out.append(ExamResultSummary(result))
        }
        return out.sorted { $0.date > $1.date }
    }

    private func writeIndex(_ index: Index) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try ExamResult.encoder().encode(index).write(to: indexURL, options: .atomic)
    }

    /// 結果を保存する。古い物から、100 個を超えた分を消す。よけた index.json の場所を返す (よけた時だけ)
    @discardableResult
    public func save(_ result: ExamResult) throws -> URL? {
        guard ModelVersionStore.isSafeID(result.id) else { throw StoreError.notFound(result.id) }
        var (index, aside) = readIndex()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try ExamResult.encoder().encode(result).write(to: resultURL(result.id), options: .atomic)
        index.results.removeAll { $0.id == result.id }
        index.results.append(ExamResultSummary(result))
        index.results.sort { $0.date > $1.date }
        let dropped = index.results.dropFirst(Self.limit).map(\.id)
        index.results = Array(index.results.prefix(Self.limit))
        try writeIndex(index)
        for id in dropped { try? FileManager.default.removeItem(at: resultURL(id)) }
        return aside
    }

    /// 要約の一覧 (新しい順)
    public func list() -> Listing {
        let (index, aside) = readIndex()
        return Listing(results: index.results, setAside: aside)
    }

    /// 結果を読む
    public func load(_ id: String) throws -> ExamResult {
        guard ModelVersionStore.isSafeID(id) else { throw StoreError.notFound(id) }
        return try JSONInput.decode(ExamResult.self, from: Data(contentsOf: resultURL(id)), with: ExamResult.decoder())
    }

    /// 結果を消す
    public func delete(_ id: String) throws {
        var (index, _) = readIndex()
        guard ModelVersionStore.isSafeID(id), index.results.contains(where: { $0.id == id }) else {
            throw StoreError.notFound(id)
        }
        index.results.removeAll { $0.id == id }
        try writeIndex(index)
        let url = resultURL(id)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
