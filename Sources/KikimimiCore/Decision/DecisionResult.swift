import Foundation

// 判定 (Decision Engine) の共通の型。
// 状態を持たない・画面に寄らない・CI で試せる形にしてある。どの判定も、結果をこの形に写して残す
// (来歴の DecisionTraceLog・診断の `DECISION:` の行)。

/// 判定の種類
public enum DecisionKind: String, Codable, Sendable {
    /// 話している言語 (音から決める)
    case spokenLanguage
    /// 日本語と英語が混ざっているか (MixedProbe)
    case mixedLanguage
    /// VAD が音を落としたので、VAD なしでやり直すか (VADDropCheck)
    case vadRetry
    /// 話し声が在るのに文字にならなかった所が多いので、知らせるか (UntranscribedSpeech)
    case untranscribedSpeech
}

/// 点の種類。種類の違う点は混ぜない。どれも「% の自信」として画面に出さない
public enum DecisionScoreKind: String, Codable, Sendable {
    /// 決まりの数 (区切りの数・秒など)
    case rule
    /// モデルの生の確率 (確かめた自信の値ではない)
    case rawModelProbability
    /// 似ている度合い
    case similarity
    /// 対数の確率
    case logProbability
    /// 点が無い
    case none
}

/// 点 1 つ (id は言語のコードや数の名前)
public struct DecisionScore: Codable, Hashable, Sendable {
    public var id: String
    public var value: Double

    public init(id: String, value: Double) {
        self.id = id
        self.value = value
    }
}

/// 判定の結果 (保存できる)
public struct DecisionResult: Codable, Hashable, Sendable {
    public enum Status: String, Codable, Sendable {
        /// 選んだ (selected に 1 つ以上)
        case selected
        /// 選ぶ物が無かった (発話が無い・混ざっていない など)
        case none
        /// 決めきれなかった
        case uncertain
        /// 判定できない条件だった (VAD が無い など)
        case unsupported
        case error
        case timeout
        case cancelled
        case blocked
    }

    public var kind: DecisionKind
    public var status: Status
    public var selected: [String]
    public var scores: [DecisionScore]
    public var scoreKind: DecisionScoreKind
    /// 校正した自信 (0…1)。校正した時だけ入れる。今は、どこも入れない (nil)
    public var confidence: Double?
    /// 理由の符号 (英大文字と _)
    public var reasons: [String]
    /// 判定したもの ("rule:mixed-probe"・"whisper-lid:ggml-large-v3-turbo-q5_0" など)
    public var provider: String
    public var elapsedMs: Int

    public init(kind: DecisionKind, status: Status, selected: [String] = [], scores: [DecisionScore] = [],
                scoreKind: DecisionScoreKind = .none, confidence: Double? = nil, reasons: [String] = [],
                provider: String, elapsedMs: Int = 0) {
        self.kind = kind
        self.status = status
        self.selected = selected
        self.scores = scores
        self.scoreKind = scoreKind
        self.confidence = confidence
        self.reasons = reasons
        self.provider = provider
        self.elapsedMs = elapsedMs
    }
}

/// 判定の結果の形を確かめる。**直さない (見つけるだけ)**。
/// 問題が在る結果を使う側は、その結果を「決めきれなかった (uncertain)」として扱う
public enum DecisionValidator {
    public enum Problem: Hashable, Sendable {
        /// 候補に無い id (selected か scores)
        case unknownID(String)
        /// 同じ id が 2 度在る (selected か scores の中で)
        case duplicateID(String)
        /// 数でない値 (NaN・無限)
        case notFinite(String)
        /// 確率の種類なのに 0…1 の外
        case outOfRange(String)
        /// 状態が selected なのに、選んだ物が無い
        case selectedEmpty
        /// 状態が selected でないのに、選んだ物が在る
        case unexpectedSelection
    }

    /// candidates が nil なら、候補に在るかは見ない
    public static func check(_ result: DecisionResult, candidates: [String]?) -> [Problem] {
        var problems: [Problem] = []
        let allowed = candidates.map(Set.init)
        func duplicates(_ ids: [String]) {
            var seen = Set<String>()
            var reported = Set<String>()
            for id in ids where !seen.insert(id).inserted && reported.insert(id).inserted {
                problems.append(.duplicateID(id))
            }
        }
        if let allowed {
            var reported = Set<String>()
            for id in result.selected + result.scores.map(\.id)
            where !allowed.contains(id) && reported.insert(id).inserted {
                problems.append(.unknownID(id))
            }
        }
        duplicates(result.selected)
        duplicates(result.scores.map(\.id))
        for score in result.scores {
            if !score.value.isFinite {
                problems.append(.notFinite(score.id))
            } else if result.scoreKind == .rawModelProbability, !(0...1).contains(score.value) {
                problems.append(.outOfRange(score.id))
            }
        }
        if let c = result.confidence {
            if !c.isFinite {
                problems.append(.notFinite("confidence"))
            } else if !(0...1).contains(c) {
                problems.append(.outOfRange("confidence"))
            }
        }
        if result.status == .selected, result.selected.isEmpty { problems.append(.selectedEmpty) }
        if result.status != .selected, !result.selected.isEmpty { problems.append(.unexpectedSelection) }
        return problems
    }

    /// 問題の短い符号 (診断の行に出す)
    public static func code(_ problem: Problem) -> String {
        switch problem {
        case .unknownID(let id): return "UNKNOWN_ID:\(id)"
        case .duplicateID(let id): return "DUPLICATE_ID:\(id)"
        case .notFinite(let id): return "NOT_FINITE:\(id)"
        case .outOfRange(let id): return "OUT_OF_RANGE:\(id)"
        case .selectedEmpty: return "SELECTED_EMPTY"
        case .unexpectedSelection: return "UNEXPECTED_SELECTION"
        }
    }
}
