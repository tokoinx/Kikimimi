import Foundation
import KikimimiCore

/// 「日本語＋英語」の文字起こし (KikimimiCore の MixedPipeline) に、whisper.cpp をつなぐ。
/// 推論は WhisperContext の中で行い、呼び出しはすべて WhisperContext のロックを持ったまま進む
/// (VAD → 判定 → 文字起こし → 点検と直し の途中で、ライブプレビューが割り込まない)。
///
/// 言語の判定は、範囲ごとに **全部の言語の確率を 1 度だけ** 計算して覚える。候補 (ja・en) の確率も、
/// 全部の言語の確率も、その覚えから答える (同じ範囲でエンコーダーを 2 回通さない)。
/// 覚えた範囲と確率・VAD・掛かった時間は、後で言語の判定の記録 (LanguageAnalysis) を作るのに使う
final class WhisperEngine: MixedEngine {
    private let context: WhisperContext
    private let options: WhisperOptions
    private let shouldCancel: () -> Bool

    /// 判定した範囲と、全部の言語の確率 (言語の番号の順。判定できなかったら nil)。判定した順
    private var measured: [(range: Range<Int>, probs: [Float]?)] = []
    /// 範囲 → measured の番号
    private var index: [String: Int] = [:]
    /// VAD の結果 (最後に求めた物)。VAD を使わない設定なら nil
    private(set) var map: SpeechMap?
    private var detectSeconds = 0.0
    private var vadSeconds = 0.0

    init(context: WhisperContext, options: WhisperOptions, shouldCancel: @escaping () -> Bool) {
        self.context = context
        self.options = options
        self.shouldCancel = shouldCancel
    }

    /// サンプルの数を秒にする (16 kHz)
    private static func seconds(_ samples: Int) -> Double { Double(samples) / Double(MixedLanguageRules.sampleRate) }

    /// 言語の判定 (エンコーダーを通した分) に掛かった時間の合計 (ミリ秒)
    var detectMs: Int { Int((detectSeconds * 1000).rounded()) }
    /// VAD に掛かった時間の合計 (ミリ秒)
    var vadMs: Int { Int((vadSeconds * 1000).rounded()) }
    /// VAD の発話の合計 (秒。VAD を使わなかったら nil)
    var speechSeconds: Double? {
        map.map { Self.seconds($0.totalSpeechSamples) }
    }

    func speechMap(of samples: [Float]) throws -> SpeechMap? {
        let started = Date()
        defer { vadSeconds += Date().timeIntervalSince(started) }
        let found = try context.speechMap(samples, options: options)
        map = found
        return found
    }

    func detectLanguage(_ samples: [Float], range: Range<Int>, candidates: [String]) throws -> [Float]? {
        try probabilities(samples, range: range).map { WhisperContext.pick($0, candidates: candidates) }
    }

    func languageScores(_ samples: [Float], range: Range<Int>) throws -> [LanguageScore]? {
        try probabilities(samples, range: range).map(WhisperContext.topScores)
    }

    /// range の全部の言語の確率 (覚えていれば、それを返す)
    private func probabilities(_ samples: [Float], range: Range<Int>) throws -> [Float]? {
        if shouldCancel() { throw WhisperError.cancelled }
        let key = "\(samples.count):\(range.lowerBound)-\(range.upperBound)"
        if let i = index[key] { return measured[i].probs }
        let started = Date()
        let probs = context.languageProbabilities(samples, range: range, threads: options.threads)
        detectSeconds += Date().timeIntervalSince(started)
        index[key] = measured.count
        measured.append((range, probs))
        return probs
    }

    /// 判定した範囲を、言語の窓にする (時刻の順に、全体に均等に max 個まで)。
    /// 発話の秒は VAD の結果から (VAD が無ければ、範囲の長さ)
    func windows(max count: Int) -> [LanguageWindow] {
        let all = measured.map { item -> LanguageWindow in
            let speech = map.map { Self.seconds($0.speechSamples(in: item.range)) }
                ?? Self.seconds(item.range.count)
            let top = item.probs.map { Array(WhisperContext.topScores($0).prefix(SpokenLanguageDecision.maxScores)) } ?? []
            return LanguageWindow(start: Self.seconds(item.range.lowerBound),
                                  end: Self.seconds(item.range.upperBound), speech: speech, top: top)
        }
        return SpokenLanguageDecision.evenly(all, max: count)
    }

    func decode(_ samples: [Float], range: Range<Int>, language: String, hint: String?, useVAD: Bool,
                onProgress: (Double) -> Void, onSegment: (DecodedSegment) -> Void) throws -> [DecodedSegment] {
        // whisper のコールバックは whisper_full の中でだけ呼ばれる (戻ったあとには残らない)
        try withoutActuallyEscaping(onProgress) { progress in
            try withoutActuallyEscaping(onSegment) { segment in
                try context.decode(samples, range: range, language: language, hint: hint, useVAD: useVAD,
                                   options: options, onProgress: progress, onSegment: segment,
                                   shouldCancel: shouldCancel)
            }
        }
    }
}
