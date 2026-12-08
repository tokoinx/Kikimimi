import Foundation

/// 言語 1 つの点 (whisper の言語判定の生の確率)
public struct LanguageScore: Codable, Hashable, Sendable {
    public var code: String
    public var probability: Double

    public init(code: String, probability: Double) {
        self.code = code
        self.probability = probability
    }
}

/// 判定した窓 1 つ (秒)
public struct LanguageWindow: Codable, Hashable, Sendable {
    public var start: Double
    public var end: Double
    /// 窓の中の発話の秒
    public var speech: Double
    /// 確率の高い順 (上位 5 まで)。判定できなかった窓は空
    public var top: [LanguageScore]

    public init(start: Double, end: Double, speech: Double, top: [LanguageScore]) {
        self.start = start
        self.end = end
        self.speech = speech
        self.top = top
    }
}

/// 結果に残す、言語の判定の記録
public struct LanguageAnalysis: Codable, Hashable, Sendable {
    /// 設定の種類 (自動・1 つに固定・日本語＋英語)
    public enum Policy: String, Codable, Sendable { case auto, fixed, pair }
    public enum Outcome: String, Codable, Sendable {
        /// 1 つの言語に決まった
        case single
        /// 2 つの言語が入れ替わっている
        case mixed
        /// 決めきれなかった
        case uncertain
        /// 発話が無い (短すぎる)
        case noSpeech
        /// 判定しなかった (VAD が無い など)
        case notChecked
    }

    public var policy: Policy
    /// 利用者の設定のコード ("auto"・"ja"・"ja+en"…)
    public var setting: String
    public var outcome: Outcome
    /// single は 1 つ、mixed は多い順。ほかは空
    public var languages: [String]
    /// 窓をまとめた点 (上位 5)
    public var scores: [LanguageScore]
    /// 判定した窓 (保存するのは 24 個まで)
    public var windows: [LanguageWindow]
    /// 理由の符号
    public var reasons: [String]
    /// 実際に文字起こしに使う (使った) 言語 ("ko"・"auto"・"ja+en")
    public var used: String?
    /// 設定と食い違った時の、音の言語
    public var mismatch: String?
    /// "whisper-lid:<モデルのファイル名 (拡張子なし)>"
    public var provider: String
    /// 判定に掛かった時間 (VAD は含めない。判定の呼び出しの合計)
    public var elapsedMs: Int
    /// VAD の発話の合計 (分かる時)
    public var speechSeconds: Double?

    public init(policy: Policy, setting: String, outcome: Outcome, languages: [String] = [],
                scores: [LanguageScore] = [], windows: [LanguageWindow] = [], reasons: [String] = [],
                used: String? = nil, mismatch: String? = nil, provider: String = "", elapsedMs: Int = 0,
                speechSeconds: Double? = nil) {
        self.policy = policy
        self.setting = setting
        self.outcome = outcome
        self.languages = languages
        self.scores = scores
        self.windows = windows
        self.reasons = reasons
        self.used = used
        self.mismatch = mismatch
        self.provider = provider
        self.elapsedMs = elapsedMs
        self.speechSeconds = speechSeconds
    }

    /// 判定しなかった記録 (理由を 1 つ付ける)
    public static func notChecked(setting: String, reason: String, provider: String = "") -> LanguageAnalysis {
        LanguageAnalysis(policy: SpokenLanguageDecision.policy(for: setting), setting: setting, outcome: .notChecked,
                         reasons: [reason], provider: provider)
    }

    /// 共通の型への写し
    public var decision: DecisionResult {
        let status: DecisionResult.Status
        switch outcome {
        case .single, .mixed: status = .selected
        case .uncertain: status = .uncertain
        case .noSpeech: status = .none
        case .notChecked: status = .unsupported
        }
        return DecisionResult(kind: .spokenLanguage, status: status,
                              selected: status == .selected ? languages : [],
                              scores: scores.map { DecisionScore(id: $0.code, value: $0.probability) },
                              scoreKind: .rawModelProbability, confidence: nil, reasons: reasons,
                              provider: provider, elapsedMs: elapsedMs)
    }

    /// 来歴に残す「次にした事」の符号
    public var nextStep: String {
        if mismatch != nil { return "NOTICE_MISMATCH" }
        if policy == .auto { return "TRANSCRIBE_AS:" + (used ?? "auto") }
        return "KEEP_SETTING"
    }
}

extension LanguageAnalysis {
    /// 診断の行の中身 (`policy=auto outcome=single languages=ko used=ko mismatch=- windows=5 speech=28.4s
    /// top=ko:0.98,ja:0.01 reasons=MULTI_WINDOW_AGREEMENT ms=2012`)。無い物は `-`
    public var summaryFields: String {
        func list(_ items: [String]) -> String { items.isEmpty ? "-" : items.joined(separator: ",") }
        let speech = speechSeconds.map { String(format: "%.1fs", $0) } ?? "-"
        let top = list(scores.map { "\($0.code):" + String(format: "%.2f", $0.probability) })
        return "policy=\(policy.rawValue) outcome=\(outcome.rawValue) languages=\(list(languages)) used=\(used ?? "-")"
            + " mismatch=\(mismatch ?? "-") windows=\(windows.count) speech=\(speech) top=\(top)"
            + " reasons=\(list(reasons)) ms=\(elapsedMs)"
    }
}

/// 言語の決め方のしきい値 (1 か所に持つ。初めの値。測って直す)
public struct SpokenLanguageRules: Codable, Hashable, Sendable {
    /// 発話の合計がこれより短ければ「発話が無い」(秒)
    public var minSpeechTotal = 1.0
    /// 窓の 1 位の確率がこれ以上なら、その言語に 1 票
    public var voteMin = 0.50
    /// 1 つに決める、まとめた点の下限
    public var selectMin = 0.70
    /// 1 つに決める、1 位と 2 位の点の差の下限
    public var marginMin = 0.25
    /// 1 つに決める、1 位の言語の票の重みの割合の下限
    public var agreeMin = 0.70
    /// 窓が 1 つの時に、1 つに決める点の下限
    public var singleWindowMin = 0.85
    /// 「強い窓」の 1 位の確率の下限 (混ざりの証)
    public var strongMin = 0.80
    /// 混ざりの、言語ごとの強い窓の重みの割合の下限
    public var mixedShareMin = 0.15
    /// 食い違いと言う、音の言語の点の下限
    public var mismatchMin = 0.85
    /// 食い違いと言う、設定の言語の点の上限
    public var mismatchMaxOwn = 0.10
    /// 食い違いと言う、窓の発話の合計の下限 (秒)
    public var mismatchMinSpeech = 10.0
    /// 窓の重みの上限 (秒)
    public var maxWindowWeight = 30.0
    /// 窓の発話の長さの下限 (秒)。`MixedProbe.minSpeechSeconds` と同じ
    public var minWindowSpeech = 3.0
    /// これより短い録音 (秒) では、判定に時間を足さない (固定の設定は判定しない。自動の設定は窓 1 つだけ)
    public var shortRecordingSpeech = 150.0
    /// これより長い録音 (秒) では、全体の VAD を走らせず、3 つの範囲だけを VAD に掛ける
    public var sampledVADMinDuration = 270.0
    /// 3 つの範囲の、1 つの長さ (秒)
    public var sampledVADRegion = 90.0
    /// 判定する窓の数の上限 (混ざりの確かめが走らなかった時)
    public var maxWindows = 3

    public init() {}

    public static let standard = SpokenLanguageRules()
}

/// 音から「何語で話しているか」を決める (純粋な関数だけ)
public enum SpokenLanguageDecision {
    /// 取り違えやすい言語の仲間 (食い違いと言わない)
    public static let families: [[String]] = [
        ["id", "ms"], ["zh", "yue"], ["no", "nn"], ["hr", "sr", "bs"], ["hi", "ur"], ["es", "gl"], ["pt", "gl"]
    ]
    /// 保存する窓の数の上限
    public static let maxStoredWindows = 24
    /// まとめた点として残す数
    public static let maxScores = 5

    /// 設定のコードから、設定の種類を決める ("auto" → 自動、"ja+en" → 日本語＋英語、ほか → 固定)
    public static func policy(for setting: String) -> LanguageAnalysis.Policy {
        if setting.isEmpty || setting == "auto" { return .auto }
        return setting.contains("+") ? .pair : .fixed
    }

    /// a と b が同じ仲間 (同じ言語も含む)
    public static func sameFamily(_ a: String, _ b: String) -> Bool {
        a == b || families.contains { $0.contains(a) && $0.contains(b) }
    }

    /// 窓から決める。used・provider・elapsedMs は呼ぶ側が入れる
    public static func decide(windows: [LanguageWindow], policy: LanguageAnalysis.Policy, setting: String,
                              speechSeconds: Double?, rules: SpokenLanguageRules = .standard) -> LanguageAnalysis {
        var analysis = LanguageAnalysis(policy: policy, setting: setting, outcome: .uncertain,
                                        windows: Array(windows.prefix(maxStoredWindows)), speechSeconds: speechSeconds)
        // 1. 発話が無い
        if let speechSeconds, speechSeconds < rules.minSpeechTotal {
            analysis.outcome = .noSpeech
            analysis.reasons = ["NO_SPEECH"]
            return analysis
        }
        // 2. 使える窓が無い
        let usable = windows.filter { !$0.top.isEmpty }
        guard !usable.isEmpty else {
            analysis.reasons = ["NO_WINDOWS"]
            return analysis
        }
        // 3. まとめる (重み = 発話の秒、上限 30 秒。重みが全部 0 なら同じ重み)
        var weights = usable.map { min(max(0, $0.speech.isFinite ? $0.speech : 0), rules.maxWindowWeight) }
        if weights.reduce(0, +) <= 0 { weights = usable.map { _ in 1 } }
        let total = weights.reduce(0, +)
        var points: [String: Double] = [:]
        for (window, w) in zip(usable, weights) {
            for score in window.top where score.probability.isFinite {
                points[score.code, default: 0] += w * score.probability
            }
        }
        let ranked = points.map { LanguageScore(code: $0.key, probability: $0.value / total) }
            .sorted { $0.probability != $1.probability ? $0.probability > $1.probability : $0.code < $1.code }
        analysis.scores = Array(ranked.prefix(maxScores))
        let l1 = ranked.first?.code ?? ""
        let s1 = ranked.first?.probability ?? 0
        let s2 = ranked.count > 1 ? ranked[1].probability : 0

        // 4. 票 (窓の 1 位の確率が voteMin 以上なら、その言語に重みぶんの票)
        var votes: [String: Double] = [:]
        for (window, w) in zip(usable, weights) where window.top[0].probability >= rules.voteMin {
            votes[window.top[0].code, default: 0] += w
        }
        let agree = (votes[l1] ?? 0) / total

        // 5. 2 つの言語が入れ替わっている (強い窓を持つ言語が 2 つ)。
        // 1 つに決まるかより先に見る (多い方の言語の点が高くても、少ない方の言語の強い窓が在れば、混ざっている)
        var strongCount: [String: Int] = [:]
        var strongWeight: [String: Double] = [:]
        for (window, w) in zip(usable, weights) where window.top[0].probability >= rules.strongMin {
            strongCount[window.top[0].code, default: 0] += 1
            strongWeight[window.top[0].code, default: 0] += w
        }
        let minStrong = usable.count <= 3 ? 1 : 2
        let alternating = strongCount.keys
            .filter { (strongCount[$0] ?? 0) >= minStrong && (strongWeight[$0] ?? 0) / total >= rules.mixedShareMin }
            .sorted {
                let a = strongWeight[$0] ?? 0, b = strongWeight[$1] ?? 0
                return a != b ? a > b : $0 < $1
            }
        if alternating.count >= 2 {
            analysis.outcome = .mixed
            analysis.languages = Array(alternating.prefix(2))
            analysis.reasons = ["LANGUAGES_ALTERNATE"]
            return analysis
        }

        // 6. 1 つに決まる
        let isSingle: Bool
        if usable.count >= 2 {
            isSingle = s1 >= rules.selectMin && s1 - s2 >= rules.marginMin && agree >= rules.agreeMin
        } else {
            isSingle = s1 >= rules.singleWindowMin
        }
        if isSingle {
            analysis.outcome = .single
            analysis.languages = [l1]
            analysis.reasons = [usable.count >= 2 ? "MULTI_WINDOW_AGREEMENT" : "SINGLE_WINDOW"]
            analysis.mismatch = mismatch(l1: l1, s1: s1, points: points, total: total, usable: usable,
                                         policy: policy, setting: setting, rules: rules)
            return analysis
        }

        // 7. 決めきれない
        analysis.reasons = [usable.count >= 2 && agree < rules.agreeMin ? "WINDOWS_DISAGREE" : "LOW_MARGIN"]
        return analysis
    }

    /// 8. 設定と食い違っているか (1 つに決まった時だけ。自動の設定では、いつも nil)
    private static func mismatch(l1: String, s1: Double, points: [String: Double], total: Double,
                                 usable: [LanguageWindow], policy: LanguageAnalysis.Policy, setting: String,
                                 rules: SpokenLanguageRules) -> String? {
        let own: [String]
        switch policy {
        case .auto: return nil
        case .fixed: own = [setting]
        case .pair: own = setting.split(separator: "+").map(String.init)
        }
        guard !own.contains(l1), !own.contains(where: { sameFamily($0, l1) }) else { return nil }
        let ownScore = own.reduce(0) { $0 + (points[$1] ?? 0) / total }
        let speech = usable.reduce(0) { $0 + max(0, $1.speech) }
        guard ownScore <= rules.mismatchMaxOwn, s1 >= rules.mismatchMin, speech >= rules.mismatchMinSpeech else { return nil }
        return l1
    }

    /// 判定する窓を選ぶ: 発話 3 秒以上の区切りを、時刻の順に count 個の続きの組に分け
    /// (i 番目の組 = 番号が i*n/count ..< (i+1)*n/count)、組ごとに、発話がいちばん長い区切りを 1 つ (同じ長さなら早い方)。
    /// 使える区切りが count 以下なら全部。
    /// 3 秒以上の区切りが 1 つも無く、発話の合計が minSpeechTotal 以上なら、いちばん長い区切りを 1 つ
    /// (`MixedProbe.probeChunks` の選び方とは別。あちらは均等に間引く)
    public static func pickWindows(_ chunks: [SpeechChunk], max count: Int,
                                   rules: SpokenLanguageRules = .standard) -> [SpeechChunk] {
        guard count > 0 else { return [] }
        let usable = chunks.filter { $0.speechSeconds >= rules.minWindowSpeech }
        if usable.isEmpty {
            let speech = chunks.reduce(0) { $0 + $1.speechSeconds }
            guard speech >= rules.minSpeechTotal, let longest = longest(chunks) else { return [] }
            return [longest]
        }
        guard usable.count > count else { return usable }
        let n = usable.count
        var selected: [SpeechChunk] = []
        for i in 0..<count {
            let group = Array(usable[(i * n / count)..<((i + 1) * n / count)])
            if let best = longest(group) { selected.append(best) }
        }
        return selected
    }

    /// 発話がいちばん長い区切り (同じ長さなら早い方)
    public static func longest(_ chunks: [SpeechChunk]) -> SpeechChunk? {
        var best: SpeechChunk?
        for chunk in chunks where best == nil || chunk.speechSamples > best!.speechSamples {
            best = chunk
        }
        return best
    }

    /// 固定の言語の設定で、段を踏んで判定する時に、残りの窓も判定するか:
    /// 初めの窓 (発話がいちばん長い物) の 1 位が、設定の言語と同じ仲間でなく、確率が strongMin 以上の時だけ。
    /// 判定できなかった (1 位が無い) 時は、残りを判定しない。自動の設定では、いつも残りも判定する
    public static func needsMoreWindows(first: [LanguageScore], setting: String, policy: LanguageAnalysis.Policy,
                                        rules: SpokenLanguageRules = .standard) -> Bool {
        let own: [String]
        switch policy {
        case .auto: return true
        case .fixed: own = [setting]
        case .pair: own = setting.split(separator: "+").map(String.init)
        }
        guard let top = first.first else { return false }
        return !own.contains { sameFamily($0, top.code) } && top.probability >= rules.strongMin
    }

    /// 長い録音で、全体の VAD の代わりに VAD に掛ける範囲 (秒): 長さの 1/6・3/6・5/6 を中心にした
    /// sampledVADRegion 秒の範囲 3 つ。音声の外に出さず、重ならないように前の範囲の終わりから始め、時刻の順
    public static func sampleRegions(duration: Double, rules: SpokenLanguageRules = .standard) -> [Range<Double>] {
        guard duration > 0, duration.isFinite else { return [] }
        let half = max(0, rules.sampledVADRegion) / 2
        var regions: [Range<Double>] = []
        var previousEnd = 0.0
        for k in [1.0, 3.0, 5.0] {
            let center = duration * k / 6
            let start = max(previousEnd, max(0, center - half))
            let end = min(duration, center + half)
            guard start < end else { continue }
            regions.append(start..<end)
            previousEnd = end
        }
        return regions
    }

    /// 区切りを offset サンプルずらす (切り出した音声の区切りを、元の音声の位置へ)
    public static func shifted(_ chunk: SpeechChunk, by offset: Int) -> SpeechChunk {
        SpeechChunk(range: (chunk.range.lowerBound + offset)..<(chunk.range.upperBound + offset),
                    spans: chunk.spans.map { ($0.lowerBound + offset)..<($0.upperBound + offset) },
                    forcedCutBefore: chunk.forcedCutBefore)
    }

    /// 文字起こしに使う言語: 自動の設定で、1 つに決まった時はその言語、入れ替わっている時は重みの多い方の言語
    /// (whisper が先頭 30 秒で決めるより、全体から選んだ窓で多かった言語の方が確か)。ほかは設定のまま
    /// (固定の言語・「日本語＋英語」の設定は、食い違っても変えない。形の正しくない結果は「決めきれない」と同じに扱う)
    public static func languageToUse(_ analysis: LanguageAnalysis, setting: String) -> String {
        guard analysis.policy == .auto, analysis.outcome == .single || analysis.outcome == .mixed,
              let language = analysis.languages.first,
              !language.isEmpty, DecisionValidator.check(analysis.decision, candidates: nil).isEmpty else { return setting }
        return language
    }

    /// 全部の言語の確率 (言語の番号の順) から、確率の高い順に上位 limit まで (minimum 未満は捨てる)
    public static func topScores(_ probabilities: [(code: String, probability: Double)], limit: Int = 8,
                                 minimum: Double = 0.001) -> [LanguageScore] {
        let kept = probabilities.filter { $0.probability.isFinite && $0.probability >= minimum }
            .sorted { $0.probability != $1.probability ? $0.probability > $1.probability : $0.code < $1.code }
        return kept.prefix(limit).map { LanguageScore(code: $0.code, probability: $0.probability) }
    }

    /// 窓を均等に max 個まで選ぶ (時刻の順)
    public static func evenly(_ windows: [LanguageWindow], max count: Int) -> [LanguageWindow] {
        let sorted = windows.sorted { $0.start != $1.start ? $0.start < $1.start : $0.end < $1.end }
        guard count > 0, sorted.count > count else { return count > 0 ? sorted : [] }
        var out: [LanguageWindow] = []
        for i in 0..<count {
            out.append(sorted[min(sorted.count - 1, Int((Double(i) + 0.5) * Double(sorted.count) / Double(count)))])
        }
        return out
    }
}
