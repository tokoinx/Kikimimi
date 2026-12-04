import AVFoundation
import Foundation
import KikimimiCore

enum RecorderError: LocalizedError {
    case microphoneDenied
    case noInputDevice
    case formatUnsupported

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            return L("Microphone access is not allowed. Turn on “ききみみ” in System Settings › Privacy & Security › Microphone.")
        case .noInputDevice: return L("No input device (microphone) was found.")
        case .formatUnsupported: return L("The microphone’s audio format is not supported.")
        }
    }
}

/// オーディオスレッドから書き込み、メインスレッドから読む録音バッファ
final class SampleStore: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []

    func append(_ pointer: UnsafePointer<Float>, count: Int) {
        lock.lock()
        samples.append(contentsOf: UnsafeBufferPointer(start: pointer, count: count))
        lock.unlock()
    }

    func all() -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        return samples
    }

    func tail(_ count: Int) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        return Array(samples.suffix(count))
    }
}

/// マイク入力を 16 kHz モノラルで録る。
///
/// 録音中に入力デバイスが変わる (AirPods の接続など) と AVAudioEngine は自分で止まるので、
/// 新しいエンジンを作って同じバッファに録り続ける。
@MainActor
final class LiveRecorder {
    static let sampleRate: Double = 16_000

    var onLevel: ((Float) -> Void)?
    /// 入力デバイスの変更後に録音を続けられなかったとき (メインスレッドで呼ばれる)
    var onInterrupted: ((Error) -> Void)?
    /// 会議の録音の時だけ: バッファごとに、16 kHz モノラルの音と、その頭のホストの時計の秒を渡す (音の糸から呼ぶ)。
    /// start の前に入れる。マイクだけの録音では nil (前と同じ道)
    var onTimedSamples: (@Sendable ([Float], Double) -> Void)?
    /// 全部の音を手元に持つか (会議の録音では、混ぜる係が持つので持たない)。start の前に入れる
    var keepsSamples = true

    private var engine = AVAudioEngine()
    private let store = SampleStore()
    private(set) var isRunning = false
    private var configObserver: NSObjectProtocol?
    /// 確認用: 本物のマイクの代わりに流す音 (nil = 本物のマイク)。本物のマイクにも、マイクの許可にも触らない
    private let testFeed: [Float]?
    private var feedTask: Task<Void, Never>?

    init(testFeed: [Float]? = nil) {
        self.testFeed = testFeed
    }

    func start() async throws {
        if let testFeed {
            startTestFeed(testFeed)
            isRunning = true
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw RecorderError.microphoneDenied
        }
        try startEngine()
        isRunning = true
    }

    private func startEngine() throws {
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw RecorderError.noInputDevice
        }
        guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate,
                                         channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: inputFormat, to: target) else {
            throw RecorderError.formatUnsupported
        }
        converter.downmix = true

        let level: @Sendable (Float) -> Void = { [weak self] value in
            Task { @MainActor in self?.onLevel?(value) }
        }
        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat,
                         block: Self.makeTapBlock(converter: converter, target: target,
                                                  inputFormat: inputFormat, store: store, level: level,
                                                  keeps: keepsSamples, timed: onTimedSamples))
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        // queue: nil にして、エンジン内部のスレッドがメインスレッドを待たないようにする
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            Task { @MainActor in self?.handleConfigurationChange() }
        }
    }

    private func removeConfigObserver() {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
            self.configObserver = nil
        }
    }

    /// デバイス・サンプルレート・チャンネル数が変わるとエンジンは止まる。新しいエンジンで録音を続ける。
    private func handleConfigurationChange() {
        guard isRunning, !engine.isRunning else { return } // 重複や古い通知は無視
        removeConfigObserver()
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        engine = AVAudioEngine()
        do {
            try startEngine()
        } catch {
            isRunning = false
            onInterrupted?(error)
        }
    }

    /// 録音を止めて、全体の音声を返す
    func stop() -> [Float] {
        if testFeed != nil {
            feedTask?.cancel()
            feedTask = nil
            isRunning = false
            return store.all()
        }
        removeConfigObserver()
        if isRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            isRunning = false
        }
        return store.all()
    }

    func recentSamples(seconds: Double) -> [Float] {
        store.tail(Int(seconds * Self.sampleRate))
    }

    /// オーディオスレッドで実行されるタップ処理。MainActor に隔離されないよう nonisolated で作る。
    nonisolated private static func makeTapBlock(converter: AVAudioConverter,
                                                 target: AVAudioFormat,
                                                 inputFormat: AVAudioFormat,
                                                 store: SampleStore,
                                                 level: @escaping @Sendable (Float) -> Void,
                                                 keeps: Bool,
                                                 timed: (@Sendable ([Float], Double) -> Void)?) -> AVAudioNodeTapBlock {
        let ratio = target.sampleRate / inputFormat.sampleRate
        return { buffer, when in
            let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            let input = TapInput(buffer: buffer)
            var consumed = false
            var conversionError: NSError?
            let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
                if consumed {
                    inputStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                inputStatus.pointee = .haveData
                return input.buffer
            }
            guard status != .error, converted.frameLength > 0, let channels = converted.floatChannelData else { return }
            let count = Int(converted.frameLength)
            // バッファの頭の時刻 (ホストの時計の秒)。会議の録音の時だけ使う
            var seconds: Double?
            if timed != nil {
                seconds = when.isHostTimeValid ? AVAudioTime.seconds(forHostTime: when.hostTime)
                    : HostClock.now() - Double(buffer.frameLength) / inputFormat.sampleRate
            }
            deliver(channels[0], count: count, seconds: seconds, store: store, level: level, keeps: keeps, timed: timed)
        }
    }

    /// 16 kHz モノラルにした音を渡す (本物のマイクのタップと、確認用の音の両方がここを通る)。
    /// マイクだけの録音 (keeps = true・timed = nil) では、前と同じく、全部を持ち、強さを知らせるだけ
    nonisolated private static func deliver(_ samples: UnsafePointer<Float>, count: Int, seconds: Double?,
                                            store: SampleStore, level: @escaping @Sendable (Float) -> Void,
                                            keeps: Bool, timed: (@Sendable ([Float], Double) -> Void)?) {
        if keeps { store.append(samples, count: count) }
        if let timed, let seconds { timed(Array(UnsafeBufferPointer(start: samples, count: count)), seconds) }
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        level((sum / Float(count)).squareRoot())
    }

    /// 確認用の音を、本当の時の速さで 0.1 秒ずつ流す (本物のマイクのタップと同じく deliver を通る)
    private func startTestFeed(_ samples: [Float]) {
        let store = store
        let keeps = keepsSamples
        let timed = onTimedSamples
        let level: @Sendable (Float) -> Void = { [weak self] value in
            Task { @MainActor in self?.onLevel?(value) }
        }
        let origin = HostClock.now()
        feedTask = Task { @MainActor in
            let chunk = 1_600
            var offset = 0
            while offset < samples.count, !Task.isCancelled {
                let at = Double(offset) / Self.sampleRate
                let wait = origin + at - HostClock.now()
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                let end = min(samples.count, offset + chunk)
                samples[offset..<end].withUnsafeBufferPointer { pointer in
                    if let base = pointer.baseAddress {
                        Self.deliver(base, count: end - offset, seconds: origin + at, store: store, level: level,
                                     keeps: keeps, timed: timed)
                    }
                }
                offset = end
            }
        }
    }
}

/// タップに届いた音声を、変換の入力の閉包へ渡すための包み (新しい SDK では、その閉包が `@Sendable` になっている)。
/// 安全な理由: 変換 (`convert`) は、この閉包をその場で同じスレッドから呼び、戻った後は使わない。
private struct TapInput: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}
