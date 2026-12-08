import Accelerate
import Foundation

/// 録る物の選び (録音を始める時に、毎回選ぶ。覚えない)
public enum RecordingKind: String, CaseIterable, Sendable {
    /// マイクだけ (前からの録音)
    case microphone
    /// 会議 = マイク + この Mac の音
    case meeting
    /// この Mac の音だけ
    case systemOnly

    /// 混ぜる音 (マイクだけの録音は、混ぜる係を通らない)
    public var tracks: Set<RecordingMixer.Track> {
        switch self {
        case .microphone: return [.microphone]
        case .meeting: return [.microphone, .system]
        case .systemOnly: return [.system]
        }
    }

    /// この Mac の音を使うか (画面収録の許可が要る)
    public var usesSystemAudio: Bool { self != .microphone }
}

/// 2 つの音 (マイクと、この Mac の音) を、時刻で合わせて 1 本に混ぜる (16 kHz モノラル)。
///
/// 置き方: 届いたバッファの頭の時刻 (録音の始めからの秒) から位置を出す。その音の今の終わりから 50 ms 以内のずれ、
/// または終わりより前なら、終わりに続けて置く (つなぎ目で音が飛ばないように。前に来た物も捨てない)。
/// 50 ms より後ろなら、間を 0 で埋めてから置く。
/// 混ぜ方: 2 つの音が、どちらも届いた所までを足して −1…1 に切り、`mixed` に移して、音ごとの控えから消す
/// (持つのは、混ぜた 1 本と、短い控えだけ)。片方が 2 秒より遅れたら、遅れた方を無音として進める
/// (その後に古い時刻のバッファが来たら、進んだ所に続けて置く)。1 つの音だけの時は、その音がそのまま出る。
/// 安全に使える糸は 1 本だけ (複数の糸から使う時は、使う側が鍵をかける)
public struct RecordingMixer: Sendable {
    public enum Track: Int, CaseIterable, Sendable {
        case microphone
        case system
    }

    public static let sampleRate = 16_000.0
    /// 続けて置く、ずれの上限 (50 ms)
    public static let joinTolerance = 800
    /// 片方を待つ上限 (2 秒)。これより遅れた方は、無音として進める
    public static let maxLag = 32_000

    /// 混ぜ終わった音
    public private(set) var mixed: [Float] = []
    /// 音ごとの、まだ混ぜていない控え (混ぜ終わった所 = mixed.count から後ろ)
    private var pending: [[Float]] = [[], []]
    /// 音ごとの、まだ待つか (止まった音は、待たない)
    private var open: [Bool] = [false, false]
    /// 混ぜる音 (番号の順)
    private let tracks: [Track]
    /// いちばん後に混ぜた所の強さ (0…1。RMS)
    public private(set) var level: Float = 0

    public init(tracks: Set<Track>) {
        self.tracks = Track.allCases.filter { tracks.contains($0) }
        for track in self.tracks { open[track.rawValue] = true }
    }

    /// 音 track の今の終わり (録音の始めからのサンプルの数)
    public func end(of track: Track) -> Int {
        mixed.count + pending[track.rawValue].count
    }

    /// 音 track の、録音の始めから seconds 秒の所に、samples を置く
    public mutating func append(_ samples: [Float], track: Track, at seconds: Double) {
        guard tracks.contains(track), !samples.isEmpty else { return }
        let position = Int((seconds * Self.sampleRate).rounded())
        let end = end(of: track)
        if position - end > Self.joinTolerance {
            pending[track.rawValue].append(contentsOf: [Float](repeating: 0, count: position - end))
        }
        pending[track.rawValue].append(contentsOf: samples)
        mixReady(final: false)
    }

    /// 音 track が止まった (この後は待たない。届いていた分は混ぜる)
    public mutating func close(_ track: Track) {
        open[track.rawValue] = false
        mixReady(final: false)
    }

    /// 残りを全部混ぜて、混ぜた音を返す
    public mutating func finish() -> [Float] {
        mixReady(final: true)
        return mixed
    }

    /// 混ぜた音の、終わりの seconds 秒
    public func recent(seconds: Double) -> [Float] {
        Array(mixed.suffix(max(0, Int(seconds * Self.sampleRate))))
    }

    /// 混ぜてよい所まで混ぜる
    private mutating func mixReady(final: Bool) {
        guard !tracks.isEmpty else { return }
        var highest = Int.min
        var lowestOpen = Int.max
        for track in tracks {
            let end = end(of: track)
            highest = max(highest, end)
            if open[track.rawValue] { lowestOpen = min(lowestOpen, end) }
        }
        var upTo = highest
        if !final, lowestOpen != Int.max {
            // 遅れた方を、2 秒より前の所まで無音として進める
            upTo = max(lowestOpen, highest - Self.maxLag)
        }
        let count = upTo - mixed.count
        guard count > 0 else { return }
        // 足す・切る・強さは、まとめて計算する (1 つずつの計算は、試験の組み立て (最適化なし) で遅い)
        var chunk = [Float](repeating: 0, count: count)
        for track in tracks {
            let index = track.rawValue
            let take = min(count, pending[index].count)
            guard take > 0 else { continue }
            pending[index].withUnsafeBufferPointer { source in
                chunk.withUnsafeMutableBufferPointer { target in
                    guard let from = source.baseAddress, let to = target.baseAddress else { return }
                    vDSP_vadd(from, 1, to, 1, to, 1, vDSP_Length(take))
                }
            }
            pending[index].removeFirst(take)
        }
        var low: Float = -1
        var high: Float = 1
        var sum: Float = 0
        chunk.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            vDSP_vclip(base, 1, &low, &high, base, 1, vDSP_Length(count))
            vDSP_svesq(base, 1, &sum, vDSP_Length(count))
        }
        level = (sum / Float(count)).squareRoot()
        mixed.append(contentsOf: chunk)
    }
}

/// 届いたバッファの時刻の読み方を、1 つの音 (マイク、または Mac の音) について覚える係。
///
/// - 時刻が、届いた時の時計から 10 秒以内: 同じ時計と見て、時刻をそのまま使う。
/// - それより離れている (別の時計で数えた時刻): 時計の差 (届いた時 − 時刻) を 1 度だけ測り、後は「時刻 + 差」を使う。
///   信じたまま混ぜる係に渡すと、先の時刻なら、その間を 0 で埋めて (何時間・何日ぶん)、メモリを使い切る。
///   バッファごとに届いた時を使うと、届くのが 50 ms を超えて遅れるたびに、混ぜる係がその分の 0 を入れ、
///   録音が伸びて音が切れる (早く届いた分は詰めないので、伸びる向きにしか動かない。2026-12-08 に CI で起きた)。
///   時刻の間隔は、別の時計でも信じる (時計の進む速さは同じと見る)。
/// - 「時刻 + 差」が、届いた時から 10 秒を超えて離れたら (時計が飛んだ)、差を測り直す。
/// - 時刻が壊れている (nan・inf): 間隔も分からないので、届いた時から出す。
/// 安全に使える糸は 1 本だけ (複数の糸から使う時は、使う側が鍵をかける)
public struct RecordingStamp: Sendable {
    /// これより離れていたら、時刻を信じない (秒)
    public static let trust = 10.0

    /// 別の時計との差 (届いた時 − 時刻)。同じ時計の間は nil
    public private(set) var offset: Double?

    public init() {}

    /// stamp = バッファの頭の時刻、now = 届いた時のホストの時計の秒、duration = バッファの長さ (秒)。
    /// 返すのは、ホストの時計での、バッファの頭の時刻。
    /// 届いた時から出した頭の時刻は now - duration (バッファは、録り終えてから届く)
    public mutating func resolve(stamp: Double, now: Double, duration: Double) -> Double {
        let arrival = now - duration
        guard stamp.isFinite else { return arrival }
        if let offset, abs(stamp + offset - arrival) <= Self.trust { return stamp + offset }
        if abs(stamp - arrival) <= Self.trust {
            offset = nil
            return stamp
        }
        offset = arrival - stamp
        return arrival
    }
}
