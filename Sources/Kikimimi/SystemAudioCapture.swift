// この Mac で鳴っている音 (会議の相手の声など) を取る所。本物 = ScreenCaptureKit (ScreenAudioCapture)、
// 確認用 = 決まった音を時刻つきで流す にせ物 (FakeSystemAudioSource)。
// 使う ScreenCaptureKit の物は、どれも macOS 13 から在る物だけ (macOS 15 からの captureMicrophone などは使わない)。

import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation
import KikimimiCore
import ScreenCaptureKit

enum SystemAudioError: LocalizedError {
    /// 画面収録とシステムオーディオ録音の許可が無い
    case permissionDenied
    /// 取り込むディスプレイが見つからない
    case noDisplay
    /// 途中で止まった (確認用の にせ物が使う)
    case stopped

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return L("Kikimimi is not allowed to record this Mac’s sound. In System Settings › Privacy & Security › Screen & System Audio Recording, allow Kikimimi, then open Kikimimi again.")
        case .noDisplay: return L("No display was found to record this Mac’s sound from.")
        case .stopped: return L("This Mac’s sound stopped.")
        }
    }
}

/// ホストの時計 (mach_absolute_time) の秒。マイクの AVAudioTime.hostTime と、Mac の音の CMSampleBuffer の表示時刻は、
/// どちらもこの時計で数える
enum HostClock {
    static func now() -> Double {
        AVAudioTime.seconds(forHostTime: mach_absolute_time())
    }
}

/// この Mac の音を取る口
@MainActor
protocol SystemAudioSource: AnyObject {
    /// 届いた音 (16 kHz モノラル Float と、そのバッファの頭のホストの時計の秒)。音の糸から呼ぶ
    var onSamples: (@Sendable ([Float], Double) -> Void)? { get set }
    /// 途中で止まった時 (メインの糸で呼ぶ)
    var onInterrupted: ((Error) -> Void)? { get set }
    func start() async throws
    func stop()
}

/// 本物: ScreenCaptureKit でメインのディスプレイの音を取る (絵は最小にして捨てる。ききみみ自身の音は取らない)
@MainActor
final class ScreenAudioCapture: SystemAudioSource {
    var onSamples: (@Sendable ([Float], Double) -> Void)?
    var onInterrupted: ((Error) -> Void)?
    /// 許可が無い時に、macOS の確認を出すか (利用者が録音を始めた時だけ true。道具は `--request` を付けた時だけ)
    var requestsPermission = true

    private var stream: SCStream?
    private var receiver: StreamReceiver?
    private let queue = DispatchQueue(label: "Kikimimi.SystemAudio", qos: .userInitiated)

    /// 初めに届いた音の形式 (道具が出す。届く前は nil)
    var firstFormat: String? { receiver?.firstFormat }

    func start() async throws {
        if !CGPreflightScreenCaptureAccess() {
            guard requestsPermission, CGRequestScreenCaptureAccess() else { throw SystemAudioError.permissionDenied }
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let mainID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainID }) ?? content.displays.first else {
            throw SystemAudioError.noDisplay
        }
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = Int(LiveRecorder.sampleRate)
        configuration.channelCount = 1
        // 絵は要らないので最小にする (幅 2・高さ 2・1 秒に 1 枚)
        configuration.width = 2
        configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        configuration.showsCursor = false
        let receiver = StreamReceiver(onSamples: onSamples) { [weak self] error in
            Task { @MainActor in self?.onInterrupted?(error) }
        }
        let stream = SCStream(filter: filter, configuration: configuration, delegate: receiver)
        try stream.addStreamOutput(receiver, type: .audio, sampleHandlerQueue: queue)
        // 絵の受け口も付ける (付けないと、記録に警告が流れる。届いた絵は捨てる)
        try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
        self.receiver = receiver
    }

    func stop() {
        guard let stream else { return }
        self.stream = nil
        receiver?.isStopping = true
        stream.stopCapture { _ in }
    }
}

/// ScreenCaptureKit の受け口 (音の糸で呼ばれる)。届いたバッファの本当の形式を見て、16 kHz モノラル Float でなければ直す
private final class StreamReceiver: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let onSamples: (@Sendable ([Float], Double) -> Void)?
    private let onStop: @Sendable (Error) -> Void
    private let lock = NSLock()
    private var converter: AVAudioConverter?
    private var converterInput: AVAudioFormat?
    private var format: String?
    private var stopping = false
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: RecordingMixer.sampleRate,
                                       channels: 1, interleaved: false)

    init(onSamples: (@Sendable ([Float], Double) -> Void)?, onStop: @escaping @Sendable (Error) -> Void) {
        self.onSamples = onSamples
        self.onStop = onStop
    }

    var firstFormat: String? {
        lock.lock()
        defer { lock.unlock() }
        return format
    }

    var isStopping: Bool {
        get { lock.lock(); defer { lock.unlock() }; return stopping }
        set { lock.lock(); stopping = newValue; lock.unlock() }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, let samples = convert(sampleBuffer) else { return }
        let seconds = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard seconds.isFinite, !samples.isEmpty else { return }
        onSamples?(samples, seconds)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        // 止めた後に届く知らせは、途中で止まった物ではない
        guard !isStopping else { return }
        onStop(error)
    }

    /// バッファを 16 kHz モノラル Float にする (形式を決め打ちしない)
    private func convert(_ sampleBuffer: CMSampleBuffer) -> [Float]? {
        guard let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let basic = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              let target else { return nil }
        var asbd = basic.pointee
        guard let input = AVAudioFormat(streamDescription: &asbd) else { return nil }
        let frames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(frames)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer, at: 0, frameCount: Int32(frames),
                                                                  into: buffer.mutableAudioBufferList)
        guard status == noErr else { return nil }
        lock.lock()
        if format == nil {
            format = "\(Int(asbd.mSampleRate)) Hz, \(asbd.mChannelsPerFrame) ch, \(asbd.mBitsPerChannel) bit, "
                + (input.commonFormat == .pcmFormatFloat32 ? "float32" : "\(input.commonFormat.rawValue)")
                + (input.isInterleaved ? ", interleaved" : ", non-interleaved")
        }
        lock.unlock()
        // そのままでよい形式
        if input.commonFormat == .pcmFormatFloat32, input.sampleRate == target.sampleRate, input.channelCount == 1,
           let channel = buffer.floatChannelData?[0] {
            return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        }
        // 直す (変換の係は、形式が変わった時だけ作り直す)
        if converterInput != input {
            converter = AVAudioConverter(from: input, to: target)
            converter?.downmix = true
            converterInput = input
        }
        guard let converter else { return nil }
        let ratio = target.sampleRate / input.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let converted = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        let source = ReceiverInput(buffer: buffer)
        var consumed = false
        var error: NSError?
        let result = converter.convert(to: converted, error: &error) { _, inputStatus in
            if consumed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            inputStatus.pointee = .haveData
            return source.buffer
        }
        guard result != .error, let channel = converted.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: channel, count: Int(converted.frameLength)))
    }
}

/// 変換の入力の閉包へ渡す包み (LiveRecorder の TapInput と同じ。閉包は、その場で同じ糸から呼ばれ、戻った後は使わない)
private struct ReceiverInput: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}

/// 確認用の にせ物: 決まった音を、本当の時の速さで、時刻つきで流す (本物の取り込みは起こさない)
@MainActor
final class FakeSystemAudioSource: SystemAudioSource {
    var onSamples: (@Sendable ([Float], Double) -> Void)?
    var onInterrupted: ((Error) -> Void)?
    /// 流す音 (16 kHz モノラル)
    let samples: [Float]
    /// 録音の始めから何秒の所で流し始めるか
    let startsAt: Double
    /// この秒 (録音の始めから) で、途中で止まった事にする (nil = 止まらない)
    let stopsAt: Double?
    /// 許可が無い事にする
    let denies: Bool
    /// 渡す時刻に足す秒 (別の時計で数えた時刻のまね。0 = ホストの時計)
    let stampOffset: Double
    /// 何番めのバッファ (0 始まり) を、何秒遅らせて渡すか (届くのが遅れるまね)。
    /// 渡す時刻は変えない。遅れた後のバッファは、追いつくまで待たずに配る
    let lateChunks: [Int: Double]
    private(set) var starts = 0
    private(set) var stops = 0
    private var task: Task<Void, Never>?

    init(samples: [Float], startsAt: Double = 0, stopsAt: Double? = nil, denies: Bool = false, stampOffset: Double = 0,
         lateChunks: [Int: Double] = [:]) {
        self.samples = samples
        self.startsAt = startsAt
        self.stopsAt = stopsAt
        self.denies = denies
        self.stampOffset = stampOffset
        self.lateChunks = lateChunks
    }

    func start() async throws {
        starts += 1
        if denies { throw SystemAudioError.permissionDenied }
        let origin = HostClock.now()
        task = Task { @MainActor [weak self] in
            await self?.play(origin: origin)
        }
    }

    private func play(origin: Double) async {
        let chunk = 1_600
        var offset = 0
        var index = 0
        while offset < samples.count, !Task.isCancelled {
            let at = startsAt + Double(offset) / LiveRecorder.sampleRate
            let wait = origin + at + (lateChunks[index] ?? 0) - HostClock.now()
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            if let stopsAt, at >= stopsAt {
                onInterrupted?(SystemAudioError.stopped)
                return
            }
            let end = min(samples.count, offset + chunk)
            onSamples?(Array(samples[offset..<end]), origin + at + stampOffset)
            offset = end
            index += 1
        }
    }

    func stop() {
        stops += 1
        task?.cancel()
        task = nil
    }
}
