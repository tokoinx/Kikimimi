// 道具 `--system-audio-probe`: 本物の ScreenCaptureKit で、この Mac の音を n 秒取り、形式・バッファの数・時刻のすき間の最大・
// いちばん大きい音を出して、WAV を書く (会議の録音の、本物の取り込みを確かめる)。画面は出さない。設定は読まず・書かない。

import Foundation
import KikimimiCore

/// `Kikimimi --system-audio-probe --seconds <n> --output <wav> [--request]`
///
/// 許可が無い時は、macOS の確認を出さずに `PERMISSION DENIED` と出して、終了コード 4 で終わる
/// (`--request` を付けた時だけ、macOS の確認を出す)。終了コード: 0 = 取れた、2 = 引数が使えない、
/// 4 = 許可が無い、5 = 始められない・音が 1 つも届かない、6 = WAV を書けない
enum SystemAudioProbe {
    static func run(arguments: [String]) -> Never {
        func value(_ flag: String) -> String? {
            guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        guard let seconds = value("--seconds").flatMap(Double.init), seconds > 0, seconds <= 600,
              let output = value("--output") else {
            print("usage: Kikimimi --system-audio-probe --seconds <n> --output <wav> [--request]")
            exit(2)
        }
        let request = arguments.contains("--request")
        Task { @MainActor in
            let code = await capture(seconds: seconds, output: URL(fileURLWithPath: (output as NSString).expandingTildeInPath),
                                     request: request)
            exit(code)
        }
        dispatchMain()
    }

    /// 届いたバッファの控え (音の糸から足す)
    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var buffers = 0
        private(set) var samples: [Float] = []
        private(set) var largestGap = 0.0
        private var lastEnd: Double?

        func add(_ values: [Float], at seconds: Double) {
            lock.lock()
            defer { lock.unlock() }
            buffers += 1
            if let lastEnd { largestGap = max(largestGap, seconds - lastEnd) }
            lastEnd = seconds + Double(values.count) / RecordingMixer.sampleRate
            samples.append(contentsOf: values)
        }

        func snapshot() -> (buffers: Int, samples: [Float], gap: Double) {
            lock.lock()
            defer { lock.unlock() }
            return (buffers, samples, largestGap)
        }
    }

    @MainActor
    private static func capture(seconds: Double, output: URL, request: Bool) async -> Int32 {
        let capture = ScreenAudioCapture()
        capture.requestsPermission = request
        let collected = Collected()
        capture.onSamples = { @Sendable values, at in collected.add(values, at: at) }
        var interrupted: Error?
        capture.onInterrupted = { interrupted = $0 }
        do {
            try await capture.start()
        } catch SystemAudioError.permissionDenied {
            print("PERMISSION DENIED: this Mac’s sound cannot be recorded (Screen & System Audio Recording is not allowed)")
            return 4
        } catch {
            print("SYSTEM AUDIO PROBE FAILED: could not start: \(error.localizedDescription)")
            return 5
        }
        try? await Task.sleep(for: .seconds(seconds))
        capture.stop()
        try? await Task.sleep(for: .seconds(0.3))
        let result = collected.snapshot()
        let loudest = result.samples.map { abs($0) }.max() ?? 0
        print("SYSTEM AUDIO PROBE: format \(capture.firstFormat ?? "none"), buffers \(result.buffers), "
              + String(format: "%.2f s of sound, largest gap between buffers %.1f ms, loudest %.3f",
                       Double(result.samples.count) / LiveRecorder.sampleRate, result.gap * 1000, loudest)
              + (interrupted.map { ", stopped partway: \($0.localizedDescription)" } ?? ""))
        guard result.buffers > 0 else {
            print("SYSTEM AUDIO PROBE FAILED: no sound buffer arrived")
            return 5
        }
        do {
            try WAV.encode(samples: result.samples, sampleRate: Int(LiveRecorder.sampleRate)).write(to: output)
        } catch {
            print("SYSTEM AUDIO PROBE FAILED: could not write \(output.path): \(error.localizedDescription)")
            return 6
        }
        print("SYSTEM AUDIO PROBE OK: wrote \(output.path)")
        return 0
    }
}
