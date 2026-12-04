import Foundation
import KikimimiCore
// FluidAudio は、このモジュールの中だけで使う (internal import + library evolution。アプリ本体からは型が見えない)。
// 使うのは古い方式の DiarizerManager だけ (新しい方式は、macOS 14 で多く落ちた)
internal import FluidAudio

/// 話者分離の作業役が使う、FluidAudio の DiarizerManager の包み。
/// アプリ本体のプロセスでは呼ばない (`--diarize-worker` の別のプロセスの中だけ。落ちても、アプリは落ちない)
public enum SpeakerDiarizer {
    /// 話者分離の誤り
    public enum Failure: Error, CustomStringConvertible {
        case modelMissing(String)
        case audioTooShort

        public var description: String {
            switch self {
            case .modelMissing(let path): return "model folder not found: \(path)"
            case .audioTooShort: return "the audio is too short"
            }
        }
    }

    /// 既定の、話者をまとめる閾値 (FluidAudio の既定と同じ)
    public static let defaultThreshold: Float = 0.7

    /// 16 kHz の音声 samples を、話者ごとの区切りに分ける。モデルは、手元のフォルダ 2 つ (取得はしない)。
    /// progress は 0〜1 (FluidAudio が呼ぶ)
    public static func run(samples: [Float], segmentation: URL, embedding: URL, threshold: Float? = nil,
                           progress: @escaping (Double) -> Void) throws -> DiarizationOutput {
        // 何も取得させない (モデルが無ければ、取得せずに失敗する)
        ModelHub.offlineMode = true
        for url in [segmentation, embedding] where !FileManager.default.fileExists(atPath: url.path) {
            throw Failure.modelMissing(url.path)
        }
        guard samples.count >= 16_000 else { throw Failure.audioTooShort }
        let models = try DiarizerModels.load(localSegmentationModel: segmentation, localEmbeddingModel: embedding,
                                             configuration: nil)
        var config = DiarizerConfig.default
        if let threshold, threshold.isFinite, threshold > 0, threshold < 2 { config.clusteringThreshold = threshold }
        let manager = DiarizerManager(config: config)
        manager.initialize(models: models)
        defer { manager.cleanup() }
        let result = try manager.performCompleteDiarization(samples, sampleRate: 16_000, progressHandler: progress)
        let raw = result.segments.map { segment in
            (start: Double(segment.startTimeSeconds), end: Double(segment.endTimeSeconds),
             label: segment.speakerId, embedding: segment.embedding)
        }
        return DiarizationOutput.make(duration: Double(samples.count) / 16_000, raw: raw)
    }
}
