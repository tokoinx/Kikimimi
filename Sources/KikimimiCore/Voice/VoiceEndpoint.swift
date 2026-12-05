import Foundation

/// 声でのやりとりの「区切り」: マイクの音 (16 kHz モノラル) を順に入れると、話し終わって黙ったか・何も話されないままか・
/// 長すぎるかを決める。純粋な計算 (時計を見ない。入れた音の長さだけで数える)
public struct VoiceEndpoint: Sendable {
    /// 区切りが付いた訳
    public enum Reason: Equatable, Sendable {
        /// 話し終わって、黙った
        case endOfSpeech
        /// 声が 1 度も無いまま、待つ長さを超えた
        case noSpeech
        /// 長すぎる (声が在れば、そこまでを送る)
        case tooLong
    }

    public enum State: Equatable, Sendable {
        /// まだ声が無い
        case waiting
        /// 声が在った (話している・話した後の間)
        case speaking
        case finished(Reason)
    }

    public static let sampleRate = 16_000.0
    /// 強さを測る枠の長さ (秒)。0.1 秒なら、話し始め・話し終わりを、遅れなく見られる
    public static let frameSeconds = 0.1
    /// 雑音の底を測る、初めの枠の数 (押してすぐは、まだ話していない事が多い)
    public static let floorFrames = 3
    /// 雑音の底の下限と上限。静かすぎる部屋で、小さな音まで声にしないため・うるさい所で、声まで底にしないため
    public static let floorRange: ClosedRange<Float> = 0.002...0.02
    /// 声とみなす強さの下限 (静かな部屋でも、これより弱い音は声にしない)
    public static let minimumVoiceLevel: Float = 0.01
    /// 雑音の底の何倍を超えたら声か
    public static let voiceOverFloor: Float = 3
    /// 声とみなすのに続く枠の数 (1 枠だけの、机をたたく音などは、声にしない)
    public static let voiceFrames = 2
    /// 声の後、これだけ黙ったら話し終わり (秒)。文の間の息つぎ (0.5 秒ほど) では切らない
    public static let silenceAfterSpeech = 1.2
    /// 何も話されないまま、これだけたったら止める (秒)
    public static let noSpeechLimit = 8.0
    /// 1 回に聞く長さの上限 (秒)。文字にする時間と、LLM へ送る文の長さを抑える
    public static let maxLength = 60.0

    private let noSpeechAfter: Double
    private var pending: [Float] = []
    private var floorLevels: [Float] = []
    private var floor: Float?
    private var frames = 0
    private var loudRun = 0
    private var silentFrames = 0
    public private(set) var state: State = .waiting
    /// 声が在ったか
    public var heardVoice: Bool { voiced }

    private var voiced = false

    /// noSpeechLimit は、確認の時だけ短くする
    public init(noSpeechLimit: Double = VoiceEndpoint.noSpeechLimit) {
        noSpeechAfter = noSpeechLimit
    }

    /// これまでに入れた音の長さ (秒。枠にした分)
    public var elapsed: Double { Double(frames) * Self.frameSeconds }

    /// 今の声の強さの境 (雑音の底がまだ無い時は nil)
    public var threshold: Float? {
        floor.map { max(Self.minimumVoiceLevel, $0 * Self.voiceOverFloor) }
    }

    /// 音を足して、今の状態を返す。区切りが付いた後は、何を入れても変わらない
    @discardableResult
    public mutating func append(_ samples: [Float]) -> State {
        if case .finished = state { return state }
        pending.append(contentsOf: samples)
        let size = Int(Self.sampleRate * Self.frameSeconds)
        var start = 0
        while pending.count - start >= size {
            var sum: Float = 0
            for i in start..<(start + size) { sum += pending[i] * pending[i] }
            start += size
            addFrame((sum / Float(size)).squareRoot())
            if case .finished = state { break }
        }
        pending.removeFirst(start)
        return state
    }

    /// 枠の強さを 1 つ入れる
    public mutating func addFrame(_ level: Float) {
        if case .finished = state { return }
        frames += 1
        if floor == nil {
            floorLevels.append(level)
            if floorLevels.count >= Self.floorFrames {
                let sorted = floorLevels.sorted()
                let median = sorted[sorted.count / 2]
                floor = min(max(median, Self.floorRange.lowerBound), Self.floorRange.upperBound)
            }
        } else if let threshold {
            if level > threshold {
                loudRun += 1
                if loudRun >= Self.voiceFrames {
                    voiced = true
                    state = .speaking
                }
                if voiced { silentFrames = 0 }
            } else {
                loudRun = 0
                if voiced { silentFrames += 1 }
            }
        }
        if voiced, Double(silentFrames) * Self.frameSeconds >= Self.silenceAfterSpeech - 1e-9 {
            state = .finished(.endOfSpeech)
        } else if elapsed >= Self.maxLength - 1e-9 {
            state = .finished(.tooLong)
        } else if !voiced, elapsed >= noSpeechAfter - 1e-9 {
            state = .finished(.noSpeech)
        }
    }
}
