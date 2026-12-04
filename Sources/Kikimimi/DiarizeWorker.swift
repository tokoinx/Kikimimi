import Darwin
import Foundation
import KikimimiCore
import KikimimiDiarizer

/// 話者分離の作業役。アプリが、自分自身を別のプロセスとして起こす (分離の部品が落ちても、アプリは落ちない):
///
///     Kikimimi --diarize-worker --audio <ファイル> --segmentation <フォルダ> --embedding <フォルダ> --output <json> [--threshold <f>]
///
/// 音声を 16 kHz にして話者を分け、結果 (`DiarizationOutput`) を output に書く。進みは標準出力に `PROGRESS 0.42` の行で出す。
/// 終了コード: 0 = 書いた、1 = 読み込み・分離の失敗、2 = 使い方の誤り。
/// 確認用の口 (モデルを使わない): `--selfcheck <json>` は決まった結果を書いて 0 で終わる (`--duration <秒>` で長さ)。
/// `--selfcheck-crash` は、途中で SIGKILL で止まる (落ちた記録の .ips を増やさないため)。`--selfcheck-hold <秒>` は、
/// 進みを出しながら、その秒だけ待ってから書く (中止の確かめ)
enum DiarizeWorker {
    static func run(arguments args: [String]) -> Int32 {
        setvbuf(stdout, nil, _IOLBF, 0)
        func value(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        // 分け直し (モデルを使わない。アプリが話者の数を変える時と同じ SpeakerClustering を、残した結果に当てる。測る道具)
        if let input = value("--cluster") {
            guard let output = value("--output"), let count = value("--count").flatMap(Int.init), count >= 1 else {
                fail("usage: Kikimimi --diarize-worker --cluster <in.json> --count <n> --output <out.json>")
                return 2
            }
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: input)), var result = DiarizationOutput.decode(data) else {
                fail("could not read \(input)")
                return 1
            }
            let labels = SpeakerClustering.cluster(result.spans, count: count)
            for i in result.spans.indices { result.spans[i].speaker = labels[i] }
            return write(result.cleaned(), to: URL(fileURLWithPath: output))
        }
        // モデルの取得 (取得の道を確かめる道具。アプリと同じ DiarizerModelStore を使う)。root はモデルの置き場の根。
        // --stop-at <秒> の時は、その秒がたったら中止する (中止した後に半端な物が残らない事を見る)。終了コード 3 = 中止した
        if let root = value("--fetch-models") {
            let stopAt = value("--stop-at").flatMap(Double.init)
            return fetchModels(root: URL(fileURLWithPath: root, isDirectory: true), stopAt: stopAt)
        }
        // 確認用の口
        if let path = value("--selfcheck") {
            let duration = value("--duration").flatMap(Double.init) ?? 600
            if args.contains("--selfcheck-crash") {
                progress(0.3)
                raise(SIGKILL)
            }
            if let hold = value("--selfcheck-hold").flatMap(Double.init), hold > 0 {
                let steps = max(1, Int(hold * 10))
                for k in 0..<steps {
                    progress(Double(k) / Double(steps))
                    Thread.sleep(forTimeInterval: 0.1)
                }
            }
            progress(1)
            return write(DiarizationOutput.selfCheck(duration: duration), to: URL(fileURLWithPath: path))
        }
        guard let audio = value("--audio"), let segmentation = value("--segmentation"),
              let embedding = value("--embedding"), let output = value("--output") else {
            fail("usage: Kikimimi --diarize-worker --audio <file> --segmentation <folder> --embedding <folder> --output <json> [--threshold <f>]")
            return 2
        }
        var threshold: Float?
        if let text = value("--threshold") {
            guard let t = Float(text), t.isFinite, t > 0, t < 2 else {
                fail("--threshold must be a number between 0 and 2")
                return 2
            }
            threshold = t
        }
        let samples: [Float]
        do {
            samples = try decode(URL(fileURLWithPath: audio))
        } catch {
            fail("could not read the audio: \(error)")
            return 1
        }
        progress(0.02)
        do {
            let result = try SpeakerDiarizer.run(samples: samples, segmentation: URL(fileURLWithPath: segmentation),
                                                 embedding: URL(fileURLWithPath: embedding), threshold: threshold) { p in
                progress(0.02 + 0.97 * min(max(p, 0), 1))
            }
            progress(1)
            return write(result, to: URL(fileURLWithPath: output))
        } catch {
            fail("speaker separation failed: \(error)")
            return 1
        }
    }

    /// 進みの行 (親が読む)
    static func progress(_ value: Double) {
        print(String(format: "PROGRESS %.3f", min(max(value, 0), 1)))
    }

    private static func fail(_ message: String) {
        FileHandle.standardError.write(Data((message + "\n").utf8))
    }

    private static func write(_ output: DiarizationOutput, to url: URL) -> Int32 {
        do {
            try output.encoded().write(to: url, options: .atomic)
            return 0
        } catch {
            fail("could not write \(url.path): \(error)")
            return 1
        }
    }

    /// モデルを root の下 (`Diarizer/`) へ取得する。stopAt (秒) がたったら中止する
    private static func fetchModels(root: URL, stopAt: Double?) -> Int32 {
        final class Outcome: @unchecked Sendable {
            var code: Int32 = 1
        }
        let outcome = Outcome()
        let done = DispatchSemaphore(value: 0)
        let store = DiarizerModelStore(root: root)
        let task = Task.detached {
            do {
                try await store.download { fraction in
                    progress(fraction)
                }
                outcome.code = 0
            } catch is CancellationError {
                outcome.code = 3
            } catch let error as URLError where error.code == .cancelled {
                outcome.code = 3
            } catch {
                fail("download failed: \(error.localizedDescription)")
                outcome.code = 1
            }
            done.signal()
        }
        if let stopAt {
            Thread.sleep(forTimeInterval: max(0, stopAt))
            task.cancel()
        }
        done.wait()
        return outcome.code
    }

    /// 音声を 16 kHz モノラルにする (アプリと同じ読み込み)
    private static func decode(_ url: URL) throws -> [Float] {
        final class Result: @unchecked Sendable {
            var samples: [Float] = []
            var error: Error?
        }
        let result = Result()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do { result.samples = try await AudioDecoder.decode(url: url) } catch { result.error = error }
            done.signal()
        }
        guard done.wait(timeout: .now() + 1800) == .success else {
            throw AudioDecoder.DecodeError.cannotRead(url.lastPathComponent)
        }
        if let error = result.error { throw error }
        return result.samples
    }
}
