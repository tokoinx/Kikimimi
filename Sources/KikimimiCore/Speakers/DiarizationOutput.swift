import Foundation

/// 話者分離の作業役 (`--diarize-worker`) が書く結果。結果のフォルダの `speakers.json` にも、この形で残す
/// (話者の数を変える時に、作業役を走らせずに、ここから分け直すため)
public struct DiarizationOutput: Codable, Equatable, Sendable {
    /// 話している 1 区切り (話者の番号は、初めて出た順に 0 から)
    public struct Span: Codable, Equatable, Sendable {
        public var start: Double
        public var end: Double
        public var speaker: Int
        /// 声の特徴 (分け直しに使う。無い時は空)
        public var embedding: [Float]

        public init(start: Double, end: Double, speaker: Int, embedding: [Float] = []) {
            self.start = start
            self.end = end
            self.speaker = speaker
            self.embedding = embedding
        }

        public var duration: Double { end - start }
    }

    /// 音声の長さ (秒)
    public var duration: Double
    public var spans: [Span]

    /// 区切りの数の上限 (20 時間の音声でも、ふつうは数千)
    public static let maxSpans = 50_000
    /// 声の特徴の長さの上限 (WeSpeaker は 256)
    public static let maxEmbeddingLength = 1024
    /// 話者の番号の上限 (これより多い番号は、読む時に捨てる)
    public static let maxSpeakers = SpeakerMark.maxSpeakers

    public init(duration: Double, spans: [Span]) {
        self.duration = duration
        self.spans = spans
    }

    /// 作業役が、分離の部品の答え (話者の名前は文字) から作る。時間の順に並べ、話者の番号を初めて出た順に振る
    public static func make(duration: Double, raw: [(start: Double, end: Double, label: String, embedding: [Float])]) -> DiarizationOutput {
        var numbers: [String: Int] = [:]
        let sorted = raw.enumerated().sorted { a, b in
            a.element.start != b.element.start ? a.element.start < b.element.start : a.offset < b.offset
        }
        var spans: [Span] = []
        for (_, item) in sorted {
            let number: Int
            if let known = numbers[item.label] {
                number = known
            } else {
                number = numbers.count
                numbers[item.label] = number
            }
            spans.append(Span(start: item.start, end: item.end, speaker: number, embedding: item.embedding))
        }
        return DiarizationOutput(duration: duration, spans: spans).cleaned()
    }

    /// 壊れた値を捨てた物: 長さが数でない・負、区切りの時間が数でない・負・終わりが始まり以前、番号が負・上限以上、
    /// 声の特徴が長すぎる・数でない値を含む (特徴だけを空にする)。区切りは上限まで。番号は、残った区切りで初めて出た順に振り直す
    public func cleaned() -> DiarizationOutput {
        let length = duration.isFinite && duration >= 0 ? duration : 0
        var kept: [Span] = []
        for span in spans where kept.count < Self.maxSpans {
            guard span.start.isFinite, span.end.isFinite, span.start >= 0, span.end > span.start,
                  span.speaker >= 0, span.speaker < Self.maxSpeakers else { continue }
            var copy = span
            if copy.embedding.count > Self.maxEmbeddingLength || copy.embedding.contains(where: { !$0.isFinite }) {
                copy.embedding = []
            }
            kept.append(copy)
        }
        kept.sort { $0.start < $1.start }
        var numbers: [Int: Int] = [:]
        for i in kept.indices {
            let old = kept[i].speaker
            if let new = numbers[old] {
                kept[i].speaker = new
            } else {
                let new = numbers.count
                numbers[old] = new
                kept[i].speaker = new
            }
        }
        return DiarizationOutput(duration: length, spans: kept)
    }

    /// 話者の数 (番号の最大 + 1)
    public var speakerCount: Int { (spans.map(\.speaker).max() ?? -1) + 1 }

    /// JSON から読む (読めなければ nil)。読んだ物は、いつも `cleaned()` を通す
    public static func decode(_ data: Data) -> DiarizationOutput? {
        guard let output = try? JSONDecoder().decode(DiarizationOutput.self, from: data) else { return nil }
        return output.cleaned()
    }

    /// JSON に書く (同じ中身なら、同じバイト)
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// 確認用の決まった結果 (`--diarize-worker --selfcheck`。モデルを使わない)。
    /// 長さ duration の音声を、10 秒ごとに 2 人が代わる代わる話し、20 秒ごとに 3 人目が 2 秒だけ話す形
    public static func selfCheck(duration: Double) -> DiarizationOutput {
        var spans: [Span] = []
        var t = 0.0
        var turn = 0
        let total = max(duration, 1)
        while t < total, spans.count < maxSpans - 1 {
            let end = min(t + 10, total)
            let speaker = turn % 2
            spans.append(Span(start: t, end: end, speaker: speaker,
                              embedding: speaker == 0 ? [1, 0, 0] : [0, 1, 0]))
            if turn % 2 == 1, end - t > 4 {
                spans.append(Span(start: t + 1, end: t + 3, speaker: 2, embedding: [0, 0, 1]))
            }
            t = end
            turn += 1
        }
        return DiarizationOutput(duration: total, spans: spans).cleaned()
    }
}
