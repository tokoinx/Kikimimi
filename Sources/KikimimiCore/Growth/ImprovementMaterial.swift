import Foundation

/// 案の材料: 訳の記憶の、取り分けていない直し (`heldOut == false`) だけ。
/// 取り分けた物 (自分の問題集の答え) と、標準の問題集は、材料にも、LLM に見せる例にも使わない (答えを教えてから測る形になるため)
public struct ImprovementMaterial: Codable, Hashable, Sendable {
    /// 使う数の上限 (新しい順)
    public static let limit = 20
    /// これより少ない時は、案を作らない
    public static let minimum = 5

    /// 選んだ訳す先 (そろえた物)
    public var target: String
    /// 使う直し (新しい順。`limit` 件まで)
    public var entries: [RememberedTranslation]
    /// 記憶の全部の文の数
    public var total: Int
    /// 取り分けで外した数 (全部の訳す先)
    public var heldOutExcluded: Int
    /// 選んだ訳す先の、取り分けていない直しの数
    public var available: Int

    /// 材料を選べなかった訳
    @frozen public enum Shortage: Error, Equatable, Sendable {
        /// 材料が足りない (在る数・要る数)
        case notEnough(have: Int, need: Int)
    }

    /// 記憶から材料を選ぶ。取り分けていない直しを訳す先ごとに数え、いちばん多い訳す先 1 つを選ぶ
    /// (同じ数なら、新しい直しが在る方。それも同じなら、コードの順)。その訳す先の新しい順に 20 件まで。
    /// 訳す先は `TranslationTarget.known` でそろえ (`fr-FR` は fr)、訳せる言語でない直しは使わない
    public static func select(from memory: TranslationMemory) -> Result<ImprovementMaterial, Shortage> {
        let usable = memory.sentences.filter { !$0.heldOut }
        let heldOut = memory.sentences.count - usable.count
        var groups: [String: [RememberedTranslation]] = [:]
        for entry in usable {
            guard let target = TranslationTarget.known(entry.target) else { continue }
            groups[target, default: []].append(entry)
        }
        let best = groups.max { a, b in
            if a.value.count != b.value.count { return a.value.count < b.value.count }
            let la = a.value.map(\.updated).max() ?? .distantPast, lb = b.value.map(\.updated).max() ?? .distantPast
            if la != lb { return la < lb }
            return a.key > b.key
        }
        guard let best, best.value.count >= minimum else {
            return .failure(.notEnough(have: best?.value.count ?? 0, need: minimum))
        }
        let ordered = best.value.sorted { ($0.updated, $0.id.uuidString) > ($1.updated, $1.id.uuidString) }
        return .success(ImprovementMaterial(target: best.key, entries: Array(ordered.prefix(limit)), total: memory.sentences.count,
                                            heldOutExcluded: heldOut, available: best.value.count))
    }

    /// 材料を、翻訳の問題の形にする (`TranslationMemory.evaluationCases` と同じ作り。`domain: "material"`)。
    /// 1 件 = 1 場面 (行は原文 1 つ、人の訳は利用者の訳)。並びは材料の順 (新しい順)
    public func evaluationCases(detector: LanguageDetector? = LLMEval.defaultLanguageDetector) -> [TranslationEvalCase] {
        entries.map { entry in
            let short = String(entry.id.uuidString.lowercased().prefix(8))
            let language = entry.sourceLanguage.flatMap { $0.isEmpty ? nil : $0 } ?? detector?(entry.source) ?? "en"
            return TranslationEvalCase(id: "material-\(target)-\(short)", language: language, lines: [entry.source],
                                       target: target, references: [entry.translation], domain: "material")
        }
    }

    /// 材料の問題集 (訳し直しに使う)。ledgerExclusions は、台帳から抜く物 (自分の問題集と同じ物を渡す。
    /// 取り分けた台帳の直しが、語彙のヒントとして材料の訳し直しに入らないように)
    public func exam(detector: LanguageDetector? = LLMEval.defaultLanguageDetector,
                     ledgerExclusions: [ExamLedgerExclusion] = []) -> ExamSet {
        ExamSet(id: "improvement-material", translation: evaluationCases(detector: detector),
                ledgerExclusions: ledgerExclusions)
    }
}
