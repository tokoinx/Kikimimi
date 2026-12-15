import Foundation

// 段 3「自己改善」: 利用者が直した訳から、モデル自身が「こう変えると良くなりそうだ」という案を作り、
// テストで測ってから見せる。採用するかは人が決める (この回は、採用して本物を変える道を作らない)

/// 案の種類
@frozen public enum ImprovementKind: String, Codable, Sendable, CaseIterable {
    /// メモリ (翻訳) に足す、短い決まりの 1 文
    case translationRule
    /// 辞書に足す、訳語の 1 組
    case term
}

/// 案の状態
@frozen public enum ImprovementStatus: String, Codable, Sendable {
    /// まだ決めていない
    case new
    /// 採用した
    case adopted
    /// 見送った
    case dismissed
}

/// 訳語の案の中身
public struct ImprovementTerm: Codable, Hashable, Sendable {
    /// 原語
    public var source: String
    /// 訳語
    public var translation: String
    /// 訳す先の言語のコード (そろえた物)
    public var target: String
    /// 今の辞書に在る、同じ原語の訳語 (在れば = 入れ替えの案)
    public var replacing: String?

    public init(source: String, translation: String, target: String, replacing: String? = nil) {
        self.source = source
        self.translation = translation
        self.target = target
        self.replacing = replacing
    }
}

/// 案の元になった直し 1 つ
public struct ImprovementEvidence: Codable, Hashable, Sendable {
    /// 原文
    public var source: String
    /// モデルの訳 (決まりの案は、今のモデルで訳し直した訳。訳語の案は、直す前の機械の訳)
    public var machine: String
    /// 利用者の訳
    public var person: String

    public init(source: String, machine: String, person: String) {
        self.source = source
        self.machine = machine
        self.person = person
    }
}

/// 測った判定 (`ExamVerdict` の写しと、走らせなかった訳)
@frozen public enum ImprovementVerdict: String, Codable, Sendable {
    case better
    case same
    case worse
    /// 比べられない (問題集の中身・数が違う)
    case notComparable
    /// 問題集に、その役目の問題が無い (走らせていない)
    case noCases
    /// 訳語の案で、問題集に、その原語が出る行が無い (走らせていない。「変わらない」とは別)
    case noMatchingLines

    public init(_ verdict: ExamVerdict) {
        switch verdict {
        case .better: self = .better
        case .same: self = .same
        case .worse: self = .worse
        case .notComparable: self = .notComparable
        }
    }

    /// 走らせて比べた判定か (走らせていない時は false)
    public var wasRun: Bool {
        switch self {
        case .better, .same, .worse, .notComparable: return true
        case .noCases, .noMatchingLines: return false
        }
    }
}

/// 変わった数の短い写し (結果の置き場は 100 件で古い物が消えるので、案の側にも残す)
public struct ImprovementCountChange: Codable, Hashable, Sendable {
    public var name: String
    public var target: String?
    public var before: Double
    public var after: Double
    public var improved: Bool

    public init(name: String, target: String?, before: Double, after: Double, improved: Bool) {
        self.name = name
        self.target = target
        self.before = before
        self.after = after
        self.improved = improved
    }

    public init(_ change: ExamCountChange) {
        self.init(name: change.name, target: change.target, before: change.before, after: change.after,
                  improved: change.improved)
    }
}

/// 案を 1 つの問題集・1 つの役目で測った結果
public struct ImprovementMeasurement: Codable, Hashable, Sendable {
    public var examID: String
    public var examFingerprint: String
    public var role: ModelRole
    public var verdict: ImprovementVerdict
    /// 訳語の案で、その原語が出る行の数 (決まりの案は nil)
    public var matchingLines: Int?
    /// 前と後の結果の id (案のテストの結果の置き場。走らせなかった時は nil)
    public var beforeResultID: String?
    public var afterResultID: String?
    /// 変わった数
    public var changes: [ImprovementCountChange]
    /// 測った行の数と、行が少なくて「参考」か (`ExamTiming.referenceLineMinimum` より少ない)。1 回目の案には無い
    public var lineCount: Int?
    public var referenceOnly: Bool?
    /// 判定の決め方 (区切り H3。前の案には無い)。標準の問題集は点検の数だけ、あなたの問題集は点検と近さ (chrF)
    public var basis: ImprovementVerdictBasis?

    public init(examID: String, examFingerprint: String, role: ModelRole, verdict: ImprovementVerdict,
                matchingLines: Int? = nil, beforeResultID: String? = nil, afterResultID: String? = nil,
                changes: [ImprovementCountChange] = []) {
        self.examID = examID
        self.examFingerprint = examFingerprint
        self.role = role
        self.verdict = verdict
        self.matchingLines = matchingLines
        self.beforeResultID = beforeResultID
        self.afterResultID = afterResultID
        self.changes = changes
    }
}

/// 案の測りの判定の決め方
@frozen public enum ImprovementVerdictBasis: String, Codable, Sendable {
    /// 点検の数だけ (訳せた・その言語・数・語・写し・繰り返し)。標準の問題集 (見本の訳は、作った側の書き方なので、
    /// 書き方の決まりが狙いどおりに効いても、近さは下がりうる)
    case checksOnly
    /// 点検の数と、近さ (chrF の 1.0 を超える動き)。あなたの問題集 (見本の訳 = 利用者の訳)
    case checksAndCloseness
}

/// 書き方に当たった行の数 (前 → 後) と、数えた行の数
public struct ImprovementStyleCount: Codable, Hashable, Sendable {
    /// 数えた所 (`material` = 元になった文での確かめ、ほかは問題集の id)
    public var place: String
    public var before: Int
    public var after: Int
    public var lines: Int

    public init(place: String, before: Int, after: Int, lines: Int) {
        self.place = place
        self.before = before
        self.after = after
        self.lines = lines
    }
}

/// 見つけた案の数 (利用者の訳・機械の訳で、書き方に当たった数 / 数えた数)
public struct ImprovementDetectedCounts: Codable, Hashable, Sendable {
    public var personHits: Int
    public var personCounted: Int
    public var machineHits: Int
    public var machineCounted: Int

    public init(_ f: StyleFinding) {
        personHits = f.personHits
        personCounted = f.personCounted
        machineHits = f.machineHits
        machineCounted = f.machineCounted
    }
}

/// 訳語を、今の LLM がもう使っている数 (区切り I。訳し直した行のうち、原語を含む行 lines と、その今の訳が訳語を含む行 used)
public struct ImprovementModelUse: Codable, Hashable, Sendable {
    public var used: Int
    public var lines: Int

    public init(used: Int, lines: Int) {
        self.used = used
        self.lines = lines
    }
}

/// 元になった文での確かめ (区切り F3)。案を作るのに使った文での数なので、良く出やすい (判定は付けない)
public struct ImprovementMaterialCheck: Codable, Hashable, Sendable {
    /// 確かめた行の数
    public var lines: Int
    /// 決まり: 利用者の訳との近さ (行ごとの chrF) の平均の、前・後と、近づいた行・遠ざかった行の数 (1.0 を超えた差)
    public var closenessBefore: Double?
    public var closenessAfter: Double?
    public var closer: Int?
    public var farther: Int?
    /// 訳語: 訳語が訳に入っている行の数の、前・後
    public var usedBefore: Int?
    public var usedAfter: Int?
    /// 決まり: 案の例に使った組を外した行の数 (区切り H3。依頼の文に入っている文で測ると、良く出るため)。
    /// 外して 3 行に満たない時は、測らず、近さは nil
    public var excludedExamples: Int?

    public init(lines: Int, closenessBefore: Double? = nil, closenessAfter: Double? = nil, closer: Int? = nil,
                farther: Int? = nil, usedBefore: Int? = nil, usedAfter: Int? = nil, excludedExamples: Int? = nil) {
        self.lines = lines
        self.closenessBefore = closenessBefore
        self.closenessAfter = closenessAfter
        self.closer = closer
        self.farther = farther
        self.usedBefore = usedBefore
        self.usedAfter = usedAfter
        self.excludedExamples = excludedExamples
    }
}

/// 案 1 つ (`ImprovementProposalStore` に 1 ファイルで置く)
public struct ImprovementProposal: Codable, Hashable, Sendable, Identifiable {
    /// 書き方の番号
    public static let currentFormat = 1
    /// 元になった直しを、いくつまで持つか
    public static let evidenceLimit = 3

    public var id: String
    public var format: Int
    public var created: Date
    public var kind: ImprovementKind
    /// 決まりの文 (決まりの案だけ)
    public var rule: String?
    /// 訳語 (訳語の案だけ)
    public var term: ImprovementTerm?
    /// 訳す先の言語のコード
    public var target: String
    /// 元になった直し (3 つまで)
    public var evidence: [ImprovementEvidence]
    /// 支えた数。訳語の案 = 利用者が訳語に直した直しの数。決まりの案 = LLM に見せた組の数 (支えた直しの数ではない)
    public var support: Int
    /// 測った時の、翻訳の役目の指紋 (`ModelState.fingerprint(for: .translation)`)
    public var stateFingerprint: String
    /// 当てられなかった訳 (当てられた時は nil)
    public var notApplied: ImprovementNotApplied?
    /// 測った結果 (問題集 × 役目)
    public var measurements: [ImprovementMeasurement]
    /// 元になった文での確かめ (1 回目の案には無い)
    public var materialCheck: ImprovementMaterialCheck?
    /// 決まりに添える例 (利用者の訳と 1 字も違わない。前後の空白を取り、改行をたたむ、は除く)。無い時は nil か空
    public var examples: [String]?
    /// 出どころ (見つける仕組みの id。例: `ja.endings.plain`)。LLM が書いた案・訳語の案は nil
    public var detector: String?
    /// 見つけた案の数 (見つけた案だけ)
    public var detected: ImprovementDetectedCounts?
    /// 書き方の数 (見つけた案だけ。元になった文での確かめと、問題集ごと。判定は付けない)
    public var styleCheck: [ImprovementStyleCount]?
    /// 訳語の案だけ: 訳し直した行のうち原語を含む行で、今の LLM がもう訳語を使っていた数 (原語を含む行が 0 の時は nil)
    public var modelUse: ImprovementModelUse?
    public var status: ImprovementStatus
    /// 採用・見送りを決めた日
    public var decided: Date?
    /// 採用の前に残した版の id (アプリが後で入れる)
    public var versionBeforeAdoption: String?
    /// そろえた中身のハッシュ (`contentHash(...)`)
    public var contentHash: String

    public init(id: String = UUID().uuidString.lowercased(), created: Date = Date(), kind: ImprovementKind,
                rule: String? = nil, term: ImprovementTerm? = nil, target: String, evidence: [ImprovementEvidence] = [],
                support: Int = 0, stateFingerprint: String = "", notApplied: ImprovementNotApplied? = nil,
                measurements: [ImprovementMeasurement] = [], status: ImprovementStatus = .new, decided: Date? = nil,
                versionBeforeAdoption: String? = nil) {
        self.id = id
        format = Self.currentFormat
        self.created = created
        self.kind = kind
        self.rule = rule
        self.term = term
        self.target = TranslationTarget.known(target) ?? TranslationMemory.normalizedTarget(target)
        self.evidence = Array(evidence.prefix(Self.evidenceLimit))
        self.support = support
        self.stateFingerprint = stateFingerprint
        self.notApplied = notApplied
        self.measurements = measurements
        self.status = status
        self.decided = decided
        self.versionBeforeAdoption = versionBeforeAdoption
        contentHash = Self.contentHash(kind: kind, rule: rule, term: term, target: self.target)
    }

    /// 決まりの案を作る
    public static func rule(_ text: String, target: String, created: Date = Date()) -> ImprovementProposal {
        ImprovementProposal(created: created, kind: .translationRule, rule: text, target: target)
    }

    /// 訳語の案を作る
    public static func term(_ term: ImprovementTerm, created: Date = Date()) -> ImprovementProposal {
        ImprovementProposal(created: created, kind: .term, term: term, target: term.target)
    }

    // MARK: そろえる・ハッシュ

    /// 決まりの文をそろえる: NFKC・小文字・続く空白を 1 つ・前後の空白を取る・文末の句読点を取る
    /// (覚えた決まりの重なりの見方 `TranslationRule.normalized` と同じ)
    public static func normalizedRule(_ text: String) -> String {
        TranslationRule.normalized(text)
    }

    /// 訳語の語をそろえる: NFKC・小文字・続く空白を 1 つ・前後の空白を取る
    public static func normalizedTerm(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.lowercased()
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// そろえた中身のハッシュ。決まり = そろえた文 + 訳す先 (同じ文でも、訳す先が違えば別の案。
    /// 例は入れない: 見送った決まりが、例が変わっただけで戻らないように)。
    /// 訳語 = そろえた原語 + 訳す先 + そろえた訳語。target は決まりだけが使う (訳語は、訳語の訳す先を使う)
    public static func contentHash(kind: ImprovementKind, rule: String?, term: ImprovementTerm?, target: String) -> String {
        switch kind {
        case .translationRule:
            let t = TranslationTarget.known(target) ?? TranslationMemory.normalizedTarget(target)
            return ModelDigest.sha256(normalizedRule(rule ?? "") + "\u{1}" + t)
        case .term:
            guard let term else { return ModelDigest.sha256("") }
            return ModelDigest.sha256(normalizedTerm(term.source) + "\u{1}" + TranslationMemory.normalizedTarget(term.target)
                                      + "\u{1}" + normalizedTerm(term.translation))
        }
    }

    /// 1 回目の決まりのハッシュ (訳す先を含まない)。前の形で残った見送りは、どの訳す先の同じ文にも当たる
    public static func legacyRuleHash(_ rule: String) -> String {
        ModelDigest.sha256(normalizedRule(rule))
    }

    /// 前に見送ったか (今のハッシュか、決まりなら 1 回目の形のハッシュが、見送りの控えに在る)
    public func wasDismissed(in dismissed: Set<String>) -> Bool {
        dismissed.contains(contentHash) || (kind == .translationRule && dismissed.contains(Self.legacyRuleHash(rule ?? "")))
    }

    /// 決め終わったか (採用・見送り)
    public var isDecided: Bool { status != .new }

    // MARK: 読み書き

    public static func encoder() -> JSONEncoder { ExamResult.encoder() }

    public static func decoder() -> JSONDecoder { ExamResult.decoder() }
}
