// 会議の録音 (マイク + この Mac の音) と、この Mac の音だけの録音: 2 つの音を、時刻で合わせて 1 本に混ぜる。
// マイクだけの録音は、ここを通らない (LiveRecorder のまま)。

import Foundation
import KikimimiCore

/// 録音の係 (マイクだけの LiveRecorder と、会議の MeetingRecorder)。AppModel は、この口だけを使う
@MainActor
protocol RecordingSession: AnyObject {
    /// 録音を止めて、全体の音 (16 kHz モノラル) を返す
    func stop() -> [Float]
    /// 終わりの seconds 秒の音 (プレビュー用)
    func recentSamples(seconds: Double) -> [Float]
}

extension LiveRecorder: RecordingSession {}

/// 混ぜる係に鍵をかけた物 (マイクの音の糸と、Mac の音の糸の両方から足す)
final class LockedMixer: @unchecked Sendable {
    private let lock = NSLock()
    private var mixer: RecordingMixer

    init(tracks: Set<RecordingMixer.Track>) {
        mixer = RecordingMixer(tracks: tracks)
    }

    func append(_ samples: [Float], track: RecordingMixer.Track, at seconds: Double) {
        lock.lock()
        mixer.append(samples, track: track, at: seconds)
        lock.unlock()
    }

    func close(_ track: RecordingMixer.Track) {
        lock.lock()
        mixer.close(track)
        lock.unlock()
    }

    func finish() -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        return mixer.finish()
    }

    func recent(seconds: Double) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        return mixer.recent(seconds: seconds)
    }
}

/// 会議の録音の係: Mac の音を先に始め (許可が無ければ、マイクも始めない)、次にマイクを始める。
/// 時刻は、録音を始めた時のホストの時計を 0 にして、混ぜる係に渡す (届いた時から大きく離れた時刻は信じない)
@MainActor
final class MeetingRecorder: RecordingSession {
    let kind: RecordingKind
    /// 2 つの音の強さの大きい方 (メインの糸で呼ぶ)
    var onLevel: ((Float) -> Void)?
    /// マイクが止まった時 (前のマイクだけの録音と同じ扱いにする)
    var onMicrophoneInterrupted: ((Error) -> Void)?
    /// Mac の音が途中で止まった時 (マイクは録り続ける)
    var onSystemInterrupted: ((Error) -> Void)?
    /// Mac の音が途中で止まったか
    private(set) var systemStopped = false

    private let microphone: LiveRecorder?
    private let system: any SystemAudioSource
    private let mixer: LockedMixer
    private var microphoneLevel: Float = 0
    private var systemLevel: Float = 0

    init(kind: RecordingKind, microphone: LiveRecorder?, system: any SystemAudioSource) {
        self.kind = kind
        self.microphone = kind == .meeting ? microphone : nil
        self.system = system
        self.mixer = LockedMixer(tracks: kind.tracks)
    }

    func start() async throws {
        let origin = HostClock.now()
        let mixer = mixer
        let systemLevel: @Sendable (Float) -> Void = { [weak self] value in
            Task { @MainActor in self?.setLevel(system: value) }
        }
        system.onSamples = { @Sendable samples, seconds in
            // 時刻が別の時計の物なら、届いた時から出した時刻を使う (RecordingStamp)
            let stamp = RecordingStamp.resolve(stamp: seconds, now: HostClock.now(),
                                               duration: Double(samples.count) / RecordingMixer.sampleRate)
            mixer.append(samples, track: .system, at: stamp - origin)
            var sum: Float = 0
            for value in samples { sum += value * value }
            systemLevel((sum / Float(max(1, samples.count))).squareRoot())
        }
        system.onInterrupted = { [weak self] error in
            self?.systemDidStop(error)
        }
        try await system.start()
        guard let microphone else { return }
        microphone.keepsSamples = false
        microphone.onTimedSamples = { @Sendable samples, seconds in
            let stamp = RecordingStamp.resolve(stamp: seconds, now: HostClock.now(),
                                               duration: Double(samples.count) / RecordingMixer.sampleRate)
            mixer.append(samples, track: .microphone, at: stamp - origin)
        }
        microphone.onLevel = { [weak self] value in
            self?.setLevel(microphone: value)
        }
        microphone.onInterrupted = { [weak self] error in
            self?.onMicrophoneInterrupted?(error)
        }
        do {
            try await microphone.start()
        } catch {
            system.stop()
            throw error
        }
    }

    func stop() -> [Float] {
        system.stop()
        _ = microphone?.stop()
        return mixer.finish()
    }

    func recentSamples(seconds: Double) -> [Float] {
        mixer.recent(seconds: seconds)
    }

    private func setLevel(microphone value: Float? = nil, system other: Float? = nil) {
        if let value { microphoneLevel = value }
        if let other { systemLevel = systemStopped ? 0 : other }
        onLevel?(max(microphoneLevel, systemLevel))
    }

    private func systemDidStop(_ error: Error) {
        guard !systemStopped else { return }
        systemStopped = true
        system.stop()
        mixer.close(.system)
        systemLevel = 0
        onSystemInterrupted?(error)
    }
}
