import Foundation

/// 「話し声が在るのに、文字にならなかった所」を数える (文字起こしが終わった後に、1 度だけ)。
/// VAD (silero) が話し声と決めた区間から、結果の行の区間 (前と後ろを少し広げた物) を引き、残りを「所」にまとめる。
/// 知らせるかどうかを決めるだけで、結果は変えない。
///
/// 決まり (見本の Python と同じ決まり・同じ答え):
/// 0. 話し声の区間: 数でない物・終わりが始め以下の物を捨て、時刻の順に並べ、重なる物・つながる物をまとめる。
///    行: 数でない物・終わりが始めより前の物を捨てる (始めと終わりが同じ行は、字が在るので残す)。
/// 1. 行は、前と後ろに textPadSeconds 秒ずつ広げ、重なりをまとめる (whisper の時刻と VAD の境目のずれを吸う)。
/// 2. 話し声の区間から、広げた行を引いた残りが「かけら」。
/// 3. 隣り合うかけらは、すき間が joinGapSeconds 秒以下で、すき間の中に (広げた) 行が 1 つも無い時だけ、1 つの「所」にまとめる。
///    所の話し声の長さ = かけらの長さの合計 (すき間は入れない)。
/// 4. 話し声の長さが minimumHoleSeconds 秒以上の所だけを数える。
/// 5. 数えた所の、話し声の長さの合計が、max(noticeSeconds, noticeShare × 話し声の全体の長さ) 以上なら、知らせる。
public enum UntranscribedSpeech {
    /// 入力の区間 (秒)。正しくない値 (数でない・終わりが始め以下) も受け取り、中で捨てる
    public struct Span: Hashable, Sendable {
        public var start: Double
        public var end: Double

        public init(start: Double, end: Double) {
            self.start = start
            self.end = end
        }
    }

    /// 数え方の決まり
    public struct Rules: Sendable, Equatable {
        /// 行を前と後ろに広げる秒
        public var textPadSeconds: Double
        /// かけらを 1 つの所にまとめる、すき間の秒の上限
        public var joinGapSeconds: Double
        /// 数える所の、話し声の長さの下限 (秒)
        public var minimumHoleSeconds: Double
        /// 知らせる合計の秒の下限
        public var noticeSeconds: Double
        /// 知らせる合計の、話し声の全体に対する割合
        public var noticeShare: Double

        public init(textPadSeconds: Double = 0.5, joinGapSeconds: Double = 1.0, minimumHoleSeconds: Double = 2.0,
                    noticeSeconds: Double = 10.0, noticeShare: Double = 0.01) {
            self.textPadSeconds = textPadSeconds
            self.joinGapSeconds = joinGapSeconds
            self.minimumHoleSeconds = minimumHoleSeconds
            self.noticeSeconds = noticeSeconds
            self.noticeShare = noticeShare
        }

        public static let standard = Rules()
    }

    /// 話し声が在るのに行が無い所 (秒)。speech = その中の話し声の長さ (まとめた時のすき間は入れない)
    public struct Hole: Codable, Hashable, Sendable {
        public var start: Double
        public var end: Double
        public var speech: Double

        public init(start: Double, end: Double, speech: Double) {
            self.start = start
            self.end = end
            self.speech = speech
        }
    }

    /// 数えた結果
    public struct Assessment: Sendable, Equatable {
        /// 話し声の全体 (秒)
        public var speechSeconds: Double
        /// 行が無い話し声の全部 (数えない短い所も入れた合計。秒)
        public var uncoveredSeconds: Double
        /// 数える所 (minimumHoleSeconds 以上)。時刻の順。全部
        public var holes: [Hole]
        /// holes の speech の合計 (秒)
        public var holeSeconds: Double
        /// 知らせる合計の下限 = max(noticeSeconds, noticeShare × speechSeconds)
        public var limitSeconds: Double
        /// holes が空でなく、holeSeconds >= limitSeconds
        public var shouldNotify: Bool

        public init(speechSeconds: Double, uncoveredSeconds: Double, holes: [Hole], holeSeconds: Double,
                    limitSeconds: Double, shouldNotify: Bool) {
            self.speechSeconds = speechSeconds
            self.uncoveredSeconds = uncoveredSeconds
            self.holes = holes
            self.holeSeconds = holeSeconds
            self.limitSeconds = limitSeconds
            self.shouldNotify = shouldNotify
        }
    }

    /// 結果と一緒に残す形。知らせる時 (shouldNotify) だけ作る。所は、始めから maxStoredHoles 個まで
    public struct Record: Codable, Hashable, Sendable {
        /// 話し声の全体 (秒)
        public var speechSeconds: Double
        /// 数えた所の話し声の合計 (全部の分。秒)
        public var holeSeconds: Double
        /// 数えた所の数 (全部の分)
        public var holeCount: Int
        /// 時刻の順。始めから maxStoredHoles 個まで
        public var holes: [Hole]
        /// 残す所の数の上限
        public static let maxStoredHoles = 100

        public init(speechSeconds: Double, holeSeconds: Double, holeCount: Int, holes: [Hole]) {
            self.speechSeconds = speechSeconds
            self.holeSeconds = holeSeconds
            self.holeCount = holeCount
            self.holes = holes
        }

        /// 知らせない時 (shouldNotify でない時) は nil。秒は、小数 2 けたに丸める
        public init?(assessment: Assessment) {
            guard assessment.shouldNotify else { return nil }
            speechSeconds = Record.rounded(assessment.speechSeconds)
            holeSeconds = Record.rounded(assessment.holeSeconds)
            holeCount = assessment.holes.count
            holes = assessment.holes.prefix(Record.maxStoredHoles).map {
                Hole(start: Record.rounded($0.start), end: Record.rounded($0.end), speech: Record.rounded($0.speech))
            }
        }

        /// 読み込んだ物を整える: 所の数を上限で切り、数 (holeCount) を、残した所の数より小さくしない
        public func clipped() -> Record {
            var copy = self
            if copy.holes.count > Record.maxStoredHoles { copy.holes = Array(copy.holes.prefix(Record.maxStoredHoles)) }
            copy.holeCount = max(copy.holeCount, copy.holes.count)
            return copy
        }

        /// 小数 2 けたに丸める
        static func rounded(_ value: Double) -> Double {
            (value * 100).rounded() / 100
        }
    }

    /// 正しくない区間 (数でない・終わりが始め以下) を捨て、時刻の順に並べ、重なる物・つながる物をまとめる
    private static func cleaned(_ spans: [Span]) -> [Span] {
        let good = spans.filter { $0.start.isFinite && $0.end.isFinite && $0.end > $0.start }
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.end < $1.end }
        var out: [Span] = []
        out.reserveCapacity(good.count)
        for s in good {
            if let last = out.last, s.start <= last.end {
                out[out.count - 1].end = max(last.end, s.end)
            } else {
                out.append(s)
            }
        }
        return out
    }

    /// 話し声の区間と、結果の行の区間 (どちらも秒) から数える。入力の順は問わない
    public static func assess(speech: [Span], rows: [Span], rules: Rules = .standard) -> Assessment {
        let speech = cleaned(speech)
        // 行: 数でない物・終わりが始めより前の物を捨てる (長さ 0 の行は残す)
        let kept = rows.filter { $0.start.isFinite && $0.end.isFinite && $0.end >= $0.start }
        let pad = rules.textPadSeconds
        // 広げた行 (広げても幅が 0 の行は、何も覆わないので消える)
        let padded = cleaned(kept.map { Span(start: $0.start - pad, end: $0.end + pad) })

        // 2. かけら (話し声から、広げた行を引いた残り)
        var pieces: [Span] = []
        var k = 0
        for s in speech {
            var cursor = s.start
            while k < padded.count, padded[k].end <= s.start { k += 1 }
            var j = k
            while j < padded.count, padded[j].start < s.end {
                if padded[j].start > cursor { pieces.append(Span(start: cursor, end: padded[j].start)) }
                cursor = max(cursor, padded[j].end)
                j += 1
            }
            if cursor < s.end { pieces.append(Span(start: cursor, end: s.end)) }
        }

        // 3. まとめる (すき間が短く、すき間の中に行が無い時だけ)
        var places: [Hole] = []
        for p in pieces {
            var joined = false
            if let last = places.last, p.start - last.end <= rules.joinGapSeconds {
                // 始めが last.end 以上の、初めの広げた行 (二分探索)
                let i = firstIndex(in: padded, startingAtOrAfter: last.end)
                let rowBetween = i < padded.count && padded[i].end <= p.start
                joined = !rowBetween
            }
            if joined {
                places[places.count - 1].end = p.end
                places[places.count - 1].speech += p.end - p.start
            } else {
                places.append(Hole(start: p.start, end: p.end, speech: p.end - p.start))
            }
        }

        // 4. 数える所
        let holes = places.filter { $0.speech >= rules.minimumHoleSeconds }
        var speechSeconds = 0.0
        for s in speech { speechSeconds += s.end - s.start }
        var uncovered = 0.0
        for p in pieces { uncovered += p.end - p.start }
        var holeSeconds = 0.0
        for h in holes { holeSeconds += h.speech }
        // 5. 知らせるか
        let limit = max(rules.noticeSeconds, rules.noticeShare * speechSeconds)
        return Assessment(speechSeconds: speechSeconds, uncoveredSeconds: uncovered, holes: holes,
                          holeSeconds: holeSeconds, limitSeconds: limit,
                          shouldNotify: !holes.isEmpty && holeSeconds >= limit)
    }

    /// 上と同じ判定を、VAD の区間 (標本の番号) と、結果の区間から行う (アプリが使う口)
    public static func assess(map: SpeechMap, segments: [TranscriptSegment], rules: Rules = .standard) -> Assessment {
        let rate = Double(MixedLanguageRules.sampleRate)
        let speech = map.spans.map { Span(start: Double($0.lowerBound) / rate, end: Double($0.upperBound) / rate) }
        let rows = segments.map { Span(start: $0.start, end: $0.end) }
        return assess(speech: speech, rows: rows, rules: rules)
    }

    /// 始めが value 以上の、初めの区間の番号 (無ければ spans.count)。spans は始めの順
    private static func firstIndex(in spans: [Span], startingAtOrAfter value: Double) -> Int {
        var lo = 0, hi = spans.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if spans[mid].start < value { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}
