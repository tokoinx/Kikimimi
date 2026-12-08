import Foundation

/// 「日本語」「英語」「自動判定」で文字にする前に、日本語と英語が混ざった録音かどうかを確かめる。
///
/// 「日本語＋英語」と同じ VAD と区切りを作り、録音全体から均等に選んだ区切り (発話 3 秒以上、最大 24 個) の言語を、
/// 日本語か英語かで判定する (下に書く段を踏む形で。全部を判定するとは限らない)。
/// 判定の確率の合計が多い側を「多い側の言語」とし、もう一方の言語の確率が 0.25 以上の区切りを
/// 「もう一方の言語がある区切り」と数える (もう一方の言語と判定された区切りと、どちらか確かでない区切りの両方)。
/// これが 2 個以上、かつ判定できた区切りの 10% 以上あれば「混ざっている」とする。
/// 1 つの言語だけの録音では、区切りの判定は確か (日本語の話で 0.977 以上、英語で 0.998 以上) なので数に入らない。
/// 英語の講師と日本語の通訳が短く交代する講演では、ほとんどの区切りに両方の言語が入って判定が確かでなくなり、
/// どちらかの言語と確かに判定される区切りが少ないので、確かでない区切りも混ざっている証として数える。
/// 混ざっていれば「日本語＋英語」で文字にし、混ざっていなければ、今までどおり 1 つの言語で文字にする。
///
/// 判定は段を踏む (`Staging`)。選んだ区切りのうち、初めに半分 (8 個以上) を、全体から 1 つおきに判定する。
/// ただし真ん中で 1 つずらす (24 個なら、1 始まりで 2・4・…・12 番目と 13・15・…・23 番目)。日本語と英語を交互に話す録音では、
/// 気配が 1 つおきに並ぶ事が在り、ずらさないと、気配の無い側だけを見て止まる事が在る為 (`firstStageIndices`)。
/// その全部が同じ 1 つの言語で、もう一方の言語の確率がどれも 0.05 未満なら、そこで止めて「混ざっていない」とする。
/// そうでなければ、残りも判定し、全部の判定から上と同じ決め方で決める。選んだ区切りが 8 個以下なら、全部を判定する。
/// 理由 (2026-12-08、M1・Large v3 Turbo で測った。下の数は、真ん中でずらす前の、均等な位置で数えた物):
/// 区切り 1 個の判定は約 1.6 秒で、日本語だけの 5 分の録音では
/// 文字起こし 71.8 秒のうち 36.3 秒がこの確かめだった。5 分の音声 20 個 (読み上げの声と、朗読の切り貼り) の
/// 区切りごとの確率で数えると、半分なら、決めた位置では 20 個とも結果が変わらず、位置をずらした全部の選び方でも、
/// 見落としは、混ざり 11 個のうち 1 個 (17 通りのうち 2 通り) だった。3 分の 1 では 3 個で見落としが出て、
/// 4 分の 1 では、決めた位置でも 2 個が変わった。1 つの言語だけの録音の区切りは、もう一方の言語の確率が
/// 0.023 以下 (本物の日本語の講演。読み上げと朗読では 0.001 以下) なので、気配のしきい値は、その 2 倍ほどの 0.05。
/// 見落とし: 混ざりの証の区切りが、初めの段に 1 個も入らなければ見落とす。位置が偶然なら、24 個中ちょうど 3 個の時に
/// 10.9%、4 個で 4.7%、6 個で 0.7%。8 個以下で段を踏まないのは、数が少ないと見落としが大きいため (8 個中 2 個で 21%)。
/// 真ん中でずらした理由 (2026-12-09。同じ 20 個を、Large v3 Turbo・その軽量版・Large v3 軽量版で数えた): 均等な位置では、
/// 1 文ずつ交互の音声 1 個が、Large v3 軽量版で、位置の取り方 2 通りのうち 1 通りで見落としになった。ずらした位置では、
/// 3 つのモデルとも、決めた位置でも、位置をずらした全部の選び方でも、見落としは 0 個だった (初めに見る数は同じ)。
/// 片方の半分の、見ない側にしか気配が無い時は、今も見落とす (上の 10.9% などの値は、位置の取り方に依らない)。
public enum MixedProbe {
    private typealias R = MixedLanguageRules

    /// 判定する言語 (「日本語＋英語」の候補と同じ)
    public static let languages = ["ja", "en"]
    /// 判定する区切りの数の上限
    public static let maxProbes = 24
    /// 判定する区切りの、発話の長さの下限 (秒)
    public static let minSpeechSeconds = 3.0
    /// 判定できる区切りがこれより少なければ確かめない (短い録音)
    public static let minProbeableChunks = 4
    /// 「もう一方の言語がある区切り」とする、多い側でない言語の確率の下限
    public static let minOtherProbability = 0.25
    /// 「もう一方の言語がある区切り」の数の下限
    public static let minEvidenceChunks = 2
    /// 「もう一方の言語がある区切り」の、判定できた区切りに占める割合の下限
    public static let minEvidenceShare = 0.10
    /// エンジンが全部の言語の確率を返せる時、日本語と英語の確率の合計がこれより小さい区切りは、
    /// 日本語でも英語でもない (韓国語など) と見て「判定できなかった」として扱う (混ざりの証に数えない)。
    /// 候補の中だけで割合に直すと、ほかの言語の音声でも「日本語 0.7・英語 0.3」のように見えてしまうため
    public static let minCandidateShare = 0.5

    /// 段を踏む確かめ方の決まり
    public struct Staging: Codable, Hashable, Sendable {
        /// 初めの段で判定する割合 (選んだ区切りのうち)
        public var firstShare: Double
        /// 初めの段で判定する数の下限 (選んだ区切りがこれ以下なら、全部を判定する = 段を踏まない)
        public var firstMin: Int
        /// 初めの段の区切りで、判定されなかった側の言語 (日本語か英語) の確率がこれ以上なら「気配あり」(残りも判定する)
        public var maxOther: Double

        public init(firstShare: Double = 0.5, firstMin: Int = 8, maxOther: Double = 0.05) {
            self.firstShare = firstShare
            self.firstMin = firstMin
            self.maxOther = maxOther
        }

        /// アプリの既定
        public static let standard = Staging()
        /// 段を踏まない (選んだ区切りを全部判定する。前の動き。診断と試験で使う)
        public static let all = Staging(firstShare: 1, firstMin: 0, maxOther: 0)
    }

    /// 確かめた結果
    public enum Decision: String, Codable, Hashable, Sendable {
        /// 混ざっている (「日本語＋英語」で文字にする)
        case mixed
        /// 混ざっていない (今までどおり)
        case notMixed
        /// VAD を使えないので確かめなかった (VAD が無いと「日本語＋英語」の区切りが当てにならない)
        case skippedNoVAD
        /// 判定できる区切りが少ない (短い録音) ので確かめなかった
        case skippedTooShort
    }

    /// 判定した区切り 1 つ (診断用。数値は秒)
    public struct Probe: Codable, Hashable, Sendable {
        public var start: Double
        public var end: Double
        public var speech: Double
        public var detected: String?
        public var confidence: Double?
        public var trusted: Bool
        /// 日本語でも英語でもないと見た時の、候補の外の 1 位の言語 (診断用。この区切りは証に数えない)
        public var other: String? = nil

        /// language の確率 (日本語と英語の 2 つで判定するので、判定されなかった側は 1 − 確からしさ)。判定できなかったら nil
        public func probability(of language: String) -> Double? {
            guard let detected, let confidence else { return nil }
            return detected == language ? confidence : 1 - confidence
        }
    }

    public struct Result: Codable, Hashable, Sendable {
        public var decision: Decision
        /// 判定できる区切り (発話 3 秒以上) の数
        public var probeableChunks: Int
        /// 判定した区切り
        public var probes: [Probe]
        /// 言語ごとの、信じられる判定の数 (診断用。決めるのには使わない)
        public var trusted: [String: Int]
        /// 多い側の言語 (判定の確率の合計が多い側。判定できた区切りが無ければ nil)
        public var majority: String?
        /// 判定できた区切りの数
        public var detectedCount: Int
        /// 「もう一方の言語がある区切り」の数 (多い側でない言語の確率が 0.25 以上)
        public var evidence: Int
        /// 「日本語＋英語」で文字にするときの候補 (混ざっていたときだけ。先頭が既定の言語)
        public var candidates: [String]
        /// 判定に選んだ区切りの数 (最大 24)。古い記録には無い (nil)
        public var selectedChunks: Int? = nil

        public var isMixed: Bool { decision == .mixed }
        /// 初めの段だけで止めた (選んだ区切りの全部は判定しなかった)
        public var stoppedEarly: Bool { selectedChunks.map { probes.count < $0 } ?? false }
        public var trustedCount: Int { trusted.values.reduce(0, +) }
        /// 信じられなかった (または判定できなかった) 区切りの数
        public var untrustedCount: Int { probes.count - trustedCount }
    }

    /// 判定する区切りを選ぶ: 発話 3 秒以上の区切りから、録音全体に均等に最大 maxProbes 個
    public static func probeChunks(_ chunks: [SpeechChunk]) -> (probeable: Int, selected: [SpeechChunk]) {
        let usable = chunks.filter { $0.speechSeconds >= minSpeechSeconds }
        guard usable.count > maxProbes else { return (usable.count, usable) }
        var selected: [SpeechChunk] = []
        for i in 0..<maxProbes {
            let index = min(usable.count - 1, Int((Double(i) + 0.5) * Double(usable.count) / Double(maxProbes)))
            selected.append(usable[index])
        }
        return (usable.count, selected)
    }

    /// 判定の結果から決める。preferred は利用者の設定の言語 ("ja" / "en" / "auto")。
    /// 多い側の言語は、判定の確率の合計が多い側 (同じなら利用者の言語。自動判定なら日本語)。
    /// 候補は、利用者の言語を先に (自動判定なら、多い側の言語を先に)
    public static func decide(_ probes: [Probe], probeableChunks: Int, preferred: String) -> Result {
        var trusted: [String: Int] = [:]
        for p in probes where p.trusted {
            if let language = p.detected { trusted[language, default: 0] += 1 }
        }
        let detected = probes.filter { $0.detected != nil && $0.confidence != nil }
        var sums: [String: Double] = [:]
        for p in detected {
            for language in languages { sums[language, default: 0] += p.probability(of: language) ?? 0 }
        }
        var majority: String?
        if !detected.isEmpty {
            let ja = sums["ja"] ?? 0, en = sums["en"] ?? 0
            // 同じ (足す順の誤差は無視する)
            if abs(ja - en) < 1e-9 {
                majority = languages.contains(preferred) ? preferred : "ja"
            } else {
                majority = en > ja ? "en" : "ja"
            }
        }
        var evidence = 0
        if let majority {
            let other = languages.filter { $0 != majority }
            for p in detected where other.contains(where: { (p.probability(of: $0) ?? 0) >= minOtherProbability }) {
                evidence += 1
            }
        }
        var result = Result(decision: .notMixed, probeableChunks: probeableChunks, probes: probes, trusted: trusted,
                            majority: majority, detectedCount: detected.count, evidence: evidence, candidates: [])
        guard probeableChunks >= minProbeableChunks else {
            result.decision = .skippedTooShort
            return result
        }
        if let majority, evidence >= minEvidenceChunks, Double(evidence) >= minEvidenceShare * Double(detected.count) {
            result.decision = .mixed
            let first = languages.contains(preferred) ? preferred : majority
            result.candidates = [first] + languages.filter { $0 != first }
        }
        return result
    }

    /// 初めの段で判定する数: 選んだ区切りの firstShare (切り上げ)。ただし firstMin 以上、選んだ数以下
    public static func firstStageCount(selected: Int, staging: Staging) -> Int {
        guard staging.firstShare.isFinite else { return selected }
        let share = min(1, max(0, staging.firstShare))
        let wanted = Int((Double(selected) * share).rounded(.up))
        return min(selected, max(staging.firstMin, wanted))
    }

    /// 初めの段で判定する区切りの番号 (選んだ区切りの中の番号。小さい順)。
    /// 選んだ数を、判定する数で等しく分けた間ごとに 1 個。前の半分は間の後ろ寄り (3/4 の所)、後ろの半分は間の前寄り (1/4 の所) を選ぶ。
    /// 24 個なら、1 始まりで 2・4・…・12 番目と 13・15・…・23 番目 (0 始まりで 1, 3, …, 11, 12, 14, …, 22)。
    /// 真ん中で 1 つずらすのは、日本語と英語を 1 文ずつ交互に話す録音で、気配が 1 つおきに並んだ時に、気配の無い側だけを見て止まらない為
    /// (全体に 1 つおきなら、前か後ろの半分で当たる。片方の半分の、見ない側にしか無い時は、見落とす)。
    /// ずらしても、選ばれない区切りが 2 個続く所は出来ない (標準の設定で)。計算は整数だけで行う
    public static func firstStageIndices(selected: Int, staging: Staging) -> [Int] {
        let count = firstStageCount(selected: selected, staging: staging)
        guard count < selected else { return Array(0..<max(0, selected)) }
        guard count > 0 else { return [] }
        let half = count / 2
        var indices: [Int] = []
        for i in 0..<count {
            let quarters = 4 * i + (i < half ? 3 : 1)
            var index = min(selected - 1, quarters * selected / (4 * count))
            if let last = indices.last, index <= last {
                index = last + 1
            }
            indices.append(index)
        }
        // 念の為の守り (理屈の上では起きない): 選んだ数をはみ出したら、前の均等な並びにする
        if let last = indices.last, last >= selected {
            return evenIndices(selected: selected, count: count)
        }
        return indices
    }

    /// 選んだ数から、count 個を全体に均等に選ぶ (probeChunks と同じ式。前の初めの段の位置)
    private static func evenIndices(selected: Int, count: Int) -> [Int] {
        (0..<count).map { i in
            min(selected - 1, Int((Double(i) + 0.5) * Double(selected) / Double(count)))
        }
    }

    /// 初めの段の判定だけで「混ざっていない」と決めてよいか。
    /// どれも日本語でも英語でもない同じ仲間の言語か、どれも同じ 1 つの言語 (日本語か英語) で、
    /// もう一方の言語の確率がどれも maxOther 未満なら true。判定できなかった区切りが在れば false
    public static func isSettled(_ probes: [Probe], staging: Staging) -> Bool {
        guard let first = probes.first else { return false }
        if let firstOther = first.other {
            return probes.allSatisfy { p in
                guard let other = p.other else { return false }
                return SpokenLanguageDecision.sameFamily(firstOther, other)
            }
        }
        guard let language = first.detected else { return false }
        return probes.allSatisfy { p in
            guard p.other == nil, let detected = p.detected, let confidence = p.confidence else { return false }
            return detected == language && 1 - confidence < staging.maxOther
        }
    }

    /// 区切り 1 個を判定する (エンジンの判定 1 回。全部の言語の確率が分かるエンジンでは、その 1 回も)
    private static func probe<Engine: MixedEngine>(_ chunk: SpeechChunk, samples: [Float], engine: Engine) throws -> Probe {
        // 全部の言語の確率が分かれば、日本語でも英語でもない区切りを除く (分からないエンジンでは今までどおり)
        var other: String?
        if let scores = try engine.languageScores(samples, range: chunk.range) {
            let share = scores.filter { languages.contains($0.code) }.reduce(0) { $0 + $1.probability }
            if share < minCandidateShare {
                other = scores.first { !languages.contains($0.code) }?.code ?? "?"
            }
        }
        let guess = other != nil ? nil : try engine.detectLanguage(samples, range: chunk.range, candidates: languages)
            .flatMap { LanguageGuess(probabilities: $0, candidates: languages) }
        return Probe(start: R.seconds(chunk.range.lowerBound), end: R.seconds(chunk.range.upperBound),
                     speech: chunk.speechSeconds, detected: guess?.language, confidence: guess?.confidence,
                     trusted: LanguagePlanner.isTrusted(guess, speechSeconds: chunk.speechSeconds),
                     other: other)
    }

    /// 確かめる。preferred は利用者の設定の言語 ("ja" / "en" / "auto")。
    /// staging は段の踏み方 (アプリは `.standard`。`.all` なら選んだ区切りを全部判定する)。
    /// engine の VAD が使えなければ (speechMap が nil) 確かめない。中止されたら MixedPipelineError.cancelled
    public static func run<Engine: MixedEngine>(samples: [Float], engine: Engine, preferred: String,
                                                 staging: Staging = .standard,
                                                 shouldCancel: () -> Bool = { false }) throws -> Result {
        func checkCancel() throws {
            if shouldCancel() { throw MixedPipelineError.cancelled }
        }
        try checkCancel()
        guard !samples.isEmpty, let map = try engine.speechMap(of: samples) else {
            return Result(decision: .skippedNoVAD, probeableChunks: 0, probes: [], trusted: [:], majority: nil,
                          detectedCount: 0, evidence: 0, candidates: [])
        }
        try checkCancel()
        // 「日本語＋英語」と同じ区切り (話者の切り替わりは使わない)
        let picked = probeChunks(SpeechChunker.chunks(map))
        guard picked.probeable >= minProbeableChunks else {
            return decide([], probeableChunks: picked.probeable, preferred: preferred)
        }
        let selected = picked.selected
        // 初めの段: 選んだ区切りから 1 つおきに (真ん中で 1 つずらして)、時刻の順に判定する
        let firstIndices = firstStageIndices(selected: selected.count, staging: staging)
        var found: [Int: Probe] = [:]
        for index in firstIndices {
            try checkCancel()
            found[index] = try probe(selected[index], samples: samples, engine: engine)
        }
        let firstProbes = firstIndices.compactMap { found[$0] }
        if firstIndices.count < selected.count, isSettled(firstProbes, staging: staging) {
            try checkCancel()
            var result = decide(firstProbes, probeableChunks: picked.probeable, preferred: preferred)
            result.selectedChunks = selected.count
            return result
        }
        // 残りも時刻の順に判定し、全部を区切りの順に並べて決める
        for index in selected.indices where found[index] == nil {
            try checkCancel()
            found[index] = try probe(selected[index], samples: samples, engine: engine)
        }
        try checkCancel()
        let probes = selected.indices.compactMap { found[$0] }
        var result = decide(probes, probeableChunks: picked.probeable, preferred: preferred)
        result.selectedChunks = selected.count
        return result
    }
}

/// 確かめるときの VAD と判定を覚えておき、続けて「日本語＋英語」で文字にするときに使い回す
/// (同じ音声・同じ範囲・同じ候補なら、whisper は同じ値を返す。2 時間の録音で VAD と確かめの判定 (最大 24 回) を繰り返さない)
public final class ReusingMixedEngine<Base: MixedEngine>: MixedEngine {
    private let base: Base
    private var map: (count: Int, map: SpeechMap?)?
    private var detections: [String: [Float]?] = [:]

    public init(_ base: Base) {
        self.base = base
    }

    public func speechMap(of samples: [Float]) throws -> SpeechMap? {
        if let map, map.count == samples.count { return map.map }
        let found = try base.speechMap(of: samples)
        map = (samples.count, found)
        return found
    }

    public func detectLanguage(_ samples: [Float], range: Range<Int>, candidates: [String]) throws -> [Float]? {
        let key = "\(samples.count):\(range.lowerBound)-\(range.upperBound):\(candidates.joined(separator: ","))"
        if let known = detections[key] { return known }
        let probs = try base.detectLanguage(samples, range: range, candidates: candidates)
        detections[key] = probs
        return probs
    }

    public func decode(_ samples: [Float], range: Range<Int>, language: String, hint: String?, useVAD: Bool,
                       onProgress: (Double) -> Void, onSegment: (DecodedSegment) -> Void) throws -> [DecodedSegment] {
        try base.decode(samples, range: range, language: language, hint: hint, useVAD: useVAD,
                        onProgress: onProgress, onSegment: onSegment)
    }

    /// 全部の言語の確率は、元のエンジンに任せる (元のエンジンが範囲ごとに覚える)
    public func languageScores(_ samples: [Float], range: Range<Int>) throws -> [LanguageScore]? {
        try base.languageScores(samples, range: range)
    }
}
