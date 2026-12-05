// 道具 `--voice-probe`: 声でのやりとりの本物の部品を確かめる。音を鳴らさずに、読み上げの音をバッファに取り
// (AVSpeechSynthesizer.write)、16 kHz モノラルに直して区切り (VoiceEndpoint) に通し、文字起こしのモデルが在れば、
// 本物の Whisper で文字に戻して、元の文と並べて出す。画面は出さない。マイクは使わない。設定は読まず・書かない。
// モデルの置き場は読むだけ。

import AVFoundation
import Foundation
import KikimimiCore
import KikimimiWhisper

/// `Kikimimi --voice-probe [--text <文>] [--language <コード>] [--model <ggml の場所>]`
///
/// 終了コード: 0 = 読み上げの音が取れ、区切りが付いた (Whisper は、モデルが在る時だけ)、2 = 引数が使えない、
/// 5 = 読み上げの音が取れない、6 = 区切りが「話し終わり」にならない、7 = Whisper が失敗した
enum VoiceProbe {
    static func run(arguments: [String]) -> Never {
        func value(_ flag: String) -> String? {
            guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        let text = value("--text") ?? "Hello. This is a short test of reading an answer aloud."
        let language = value("--language") ?? SpeechLanguage.pick(for: text, fallback: "en")
        guard !text.isEmpty, !language.isEmpty else {
            print("usage: Kikimimi --voice-probe [--text <text>] [--language <code>] [--model <ggml file>]")
            exit(2)
        }
        let model = value("--model")
        Task { @MainActor in
            let code = await probe(text: text, language: language, modelPath: model)
            exit(code)
        }
        dispatchMain()
    }

    /// 読み上げの音を受け取る所 (読み上げの係の糸から呼ばれる)
    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var samples: [Float] = []
        private var buffers = 0
        private var sourceRate = 0.0
        private var converter: AVAudioConverter?
        private var converterInput: AVAudioFormat?
        private var done = false
        private var waiter: CheckedContinuation<Void, Never>?
        private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: VoiceEndpoint.sampleRate,
                                           channels: 1, interleaved: false)

        func add(_ buffer: AVAudioBuffer) {
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            lock.lock()
            defer { lock.unlock() }
            // 長さ 0 のバッファが、読み終えた印
            if pcm.frameLength == 0 {
                finishLocked()
                return
            }
            buffers += 1
            sourceRate = pcm.format.sampleRate
            guard let target else { return }
            if converterInput != pcm.format {
                converter = AVAudioConverter(from: pcm.format, to: target)
                converter?.downmix = true
                converterInput = pcm.format
            }
            guard let converter else { return }
            let capacity = AVAudioFrameCount((Double(pcm.frameLength) * target.sampleRate / pcm.format.sampleRate).rounded(.up)) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            let input = ProbeInput(buffer: pcm)
            var consumed = false
            var error: NSError?
            let status = converter.convert(to: out, error: &error) { _, inputStatus in
                if consumed {
                    inputStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                inputStatus.pointee = .haveData
                return input.buffer
            }
            guard status != .error, let channel = out.floatChannelData?[0] else { return }
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(out.frameLength)))
        }

        func finish() {
            lock.lock()
            defer { lock.unlock() }
            finishLocked()
        }

        private func finishLocked() {
            guard !done else { return }
            done = true
            waiter?.resume()
            waiter = nil
        }

        func wait() async {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.lock()
                if done {
                    lock.unlock()
                    continuation.resume()
                } else {
                    waiter = continuation
                    lock.unlock()
                }
            }
        }

        func snapshot() -> (samples: [Float], buffers: Int, rate: Double) {
            lock.lock()
            defer { lock.unlock() }
            return (samples, buffers, sourceRate)
        }
    }

    @MainActor
    private static func probe(text: String, language: String, modelPath: String?) async -> Int32 {
        // 1. 読み上げの音を、鳴らさずにバッファに取る
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        let voice = SpeechLanguage.voice(for: language)
        utterance.voice = voice
        let collector = Collector()
        synthesizer.write(utterance) { buffer in collector.add(buffer) }
        // 読み終えた印が来ない時のために、60 秒で打ち切る
        let timeout = Task {
            try? await Task.sleep(for: .seconds(60))
            collector.finish()
        }
        await collector.wait()
        timeout.cancel()
        let result = collector.snapshot()
        let seconds = Double(result.samples.count) / VoiceEndpoint.sampleRate
        let loudest = result.samples.map { abs($0) }.max() ?? 0
        print("VOICE PROBE: voice \(voice.map { "\"\($0.name)\" (\($0.language))" } ?? "default") for \(language); "
              + "\(result.buffers) buffers, " + String(format: "%.2f s of speech", seconds)
              + " (\(Int(result.rate)) Hz → 16000 Hz), " + String(format: "loudest %.3f", loudest))
        guard result.samples.count > Int(VoiceEndpoint.sampleRate / 4), loudest > 0.01 else {
            print("VOICE PROBE FAILED: no speech sound was made")
            return 5
        }

        // 2. 区切り: 0.5 秒の無音 + 読み上げ + 2 秒の無音
        let padded = [Float](repeating: 0, count: 8_000) + result.samples + [Float](repeating: 0, count: 32_000)
        var endpoint = VoiceEndpoint()
        var state = VoiceEndpoint.State.waiting
        var finishedAt = 0.0
        var offset = 0
        while offset < padded.count {
            let end = min(padded.count, offset + 1_600)
            state = endpoint.append(Array(padded[offset..<end]))
            offset = end
            if case .finished = state {
                finishedAt = endpoint.elapsed
                break
            }
        }
        print("VOICE PROBE: endpoint \(state)" + String(format: " at %.1f s (speech ends at %.1f s)", finishedAt, 0.5 + seconds))
        guard state == .finished(.endOfSpeech) else {
            print("VOICE PROBE FAILED: the endpoint did not find the end of speech")
            return 6
        }

        // 3. 文字起こしのモデルが在れば、本物の Whisper で文字に戻す (モデルの置き場は読むだけ)
        guard let path = modelPath ?? installedModelPath() else {
            print("VOICE PROBE: Whisper skipped (no transcription model in \(ModelStore().directory.path); pass --model)")
            print("VOICE PROBE OK")
            return 0
        }
        let candidates = Languages.candidates(for: String(language.prefix(2))) ?? []
        let options = WhisperOptions(
            language: candidates.first ?? String(language.prefix(2)),
            languageCandidates: candidates,
            useBeamSearch: false,
            singleSegment: true,
            noTimestamps: true,
            filterHallucinations: true
        )
        let started = Date()
        do {
            let heard = try await TranscriptionService().transcribeShort(samples: result.samples, modelPath: path, options: options)
            print("VOICE PROBE: said \"\(text)\", heard \"\(heard)\" ("
                  + (path as NSString).lastPathComponent + String(format: ", %.1f s)", Date().timeIntervalSince(started)))
        } catch {
            print("VOICE PROBE FAILED: Whisper: \(error.localizedDescription)")
            return 7
        }
        print("VOICE PROBE OK")
        return 0
    }

    /// 取得済みの文字起こしのモデル (軽い turbo を先に)。無ければ nil
    private static func installedModelPath() -> String? {
        let store = ModelStore()
        let installed = ModelCatalog.all.filter { store.isInstalled($0) }
        let pick = installed.first { $0.id.contains("turbo") } ?? installed.first
        return pick.map { store.url(for: $0).path }
    }
}

/// 変換の入力の閉包へ渡す包み (閉包は、その場で同じ糸から呼ばれ、戻った後は使わない)
private struct ProbeInput: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}
