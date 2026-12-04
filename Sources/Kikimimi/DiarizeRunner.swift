import Darwin
import Foundation
import KikimimiCore

/// 話者分離の作業役 (`Kikimimi --diarize-worker`) を、別のプロセスとして起こして待つ。
/// 作業役が落ちても、アプリは落ちない (macOS 14 では、Core ML の部品が落ちる事がある)。
/// 進みは、作業役の標準出力の `PROGRESS 0.42` の行から読む。中止は、プロセスを止める (止まらなければ 2 秒後に強く止める)。
/// アプリを閉じる時は、動いている作業役を全部止める (`terminateAll`)
enum DiarizeRunner {
    enum Outcome: Equatable {
        /// 終了コード 0 で、出力の JSON を読めた
        case finished(DiarizationOutput)
        /// 中止した
        case cancelled
        /// 0 以外で終わった・出力を読めなかった (理由の文。作業役のエラー出力の終わり)
        case failed(String)
        /// シグナルで止まった (落ちた)
        case crashed(Int32)
    }

    /// 確認用の口: 本物のモデルの代わりに、作業役の確認用の口を使う (確認の時だけ。ふだんは nil)
    enum TestMode: Equatable {
        /// 決まった結果を書く (`--selfcheck`。長さは秒)
        case result(duration: Double)
        /// 途中で SIGKILL で止まる (`--selfcheck-crash`)
        case crash
        /// 進みを出しながら、その秒だけ待ってから書く (中止の確かめ)
        case hold(seconds: Double, duration: Double)
    }

    @MainActor static var testMode: TestMode?
    /// 作業役を起こした回数 (確認が「分け直しでは起こさない」を数で見る)
    @MainActor static var launches = 0

    /// 動いている作業役 (アプリを閉じる時に止める)
    private static let running = ProcessTable()

    /// 作業役に渡す引数 (`--diarize-worker` の後ろ)。testMode が在れば、確認用の口
    @MainActor static func arguments(audio: URL, segmentation: URL, embedding: URL, output: URL) -> [String] {
        switch testMode {
        case .result(let duration)?:
            return ["--selfcheck", output.path, "--duration", String(duration)]
        case .crash?:
            return ["--selfcheck", output.path, "--selfcheck-crash"]
        case .hold(let seconds, let duration)?:
            return ["--selfcheck", output.path, "--duration", String(duration), "--selfcheck-hold", String(seconds)]
        case nil:
            return ["--audio", audio.path, "--segmentation", segmentation.path, "--embedding", embedding.path,
                    "--output", output.path]
        }
    }

    /// 作業役を起こして、終わるまで待つ。progress は、作業役の進み (0〜1) を、どのスレッドからでも渡す
    @MainActor static func run(arguments: [String], output: URL, cancel: CancelFlag,
                               progress: @escaping @Sendable (Double) -> Void) async -> Outcome {
        guard let executable = Bundle.main.executableURL else { return .failed("no executable") }
        launches += 1
        try? FileManager.default.removeItem(at: output)
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--diarize-worker"] + arguments
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        let lines = LineReader(progress: progress)
        out.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { lines.feed(data) }
        }
        let errors = TailBuffer()
        err.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { errors.append(data) }
        }
        let status: (reason: Process.TerminationReason, code: Int32)? = await withCheckedContinuation { cont in
            process.terminationHandler = { p in
                cont.resume(returning: (p.terminationReason, p.terminationStatus))
            }
            do {
                try process.run()
            } catch {
                // 起こせなかった時は、終わりの知らせ (terminationHandler) は来ない
                cont.resume(returning: nil)
                return
            }
            let pid = process.processIdentifier
            running.set(pid, process)
            // 中止を見張る (0.1 秒ごと)。止めて 2 秒たっても動いていれば、強く止める
            Task.detached {
                var stoppedAt: Date?
                while process.isRunning {
                    if cancel.isSet {
                        if stoppedAt == nil {
                            stoppedAt = Date()
                            process.terminate()
                        } else if let at = stoppedAt, Date().timeIntervalSince(at) > 2 {
                            kill(pid, SIGKILL)
                        }
                    }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
            }
        }
        if process.processIdentifier != 0 {
            let pid = process.processIdentifier
            running.set(pid, nil)
        }
        out.fileHandleForReading.readabilityHandler = nil
        err.fileHandleForReading.readabilityHandler = nil
        guard let status else { return .failed(L("Could not start the speaker separation process.")) }
        if cancel.isSet { return .cancelled }
        if status.reason == .uncaughtSignal { return .crashed(status.code) }
        guard status.code == 0 else { return .failed(errors.text) }
        guard let data = try? Data(contentsOf: output), let result = DiarizationOutput.decode(data) else {
            return .failed(L("The result of the speaker separation could not be read."))
        }
        return .finished(result)
    }

    /// 動いている作業役を全部止める (アプリを閉じる時)
    static func terminateAll() {
        for pid in running.takeAll() { kill(pid, SIGKILL) }
    }

    /// 動いている作業役の表 (pid → プロセス)
    private final class ProcessTable: @unchecked Sendable {
        private let lock = NSLock()
        private var table: [Int32: Process] = [:]

        func set(_ pid: Int32, _ process: Process?) {
            lock.lock(); table[pid] = process; lock.unlock()
        }

        func takeAll() -> [Int32] {
            lock.lock(); defer { lock.unlock() }
            let pids = Array(table.keys)
            table = [:]
            return pids
        }
    }

    /// 標準出力を行に分け、`PROGRESS x` の行を渡す
    private final class LineReader: @unchecked Sendable {
        private let lock = NSLock()
        private var pending = Data()
        private let progress: @Sendable (Double) -> Void

        init(progress: @escaping @Sendable (Double) -> Void) {
            self.progress = progress
        }

        func feed(_ data: Data) {
            lock.lock()
            pending.append(data)
            var values: [Double] = []
            while let newline = pending.firstIndex(of: 0x0A) {
                let line = String(decoding: pending[pending.startIndex..<newline], as: UTF8.self)
                pending.removeSubrange(pending.startIndex...newline)
                if line.hasPrefix("PROGRESS "), let value = Double(line.dropFirst(9)), value.isFinite {
                    values.append(min(max(value, 0), 1))
                }
            }
            // 行にならないまま長くなった出力は捨てる (作業役の出力は短い行だけ)
            if pending.count > 4096 { pending.removeAll() }
            lock.unlock()
            if let last = values.last { progress(last) }
        }
    }

    /// エラー出力の終わりの 600 バイト (知らせに出す)
    private final class TailBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func append(_ more: Data) {
            lock.lock()
            data.append(more)
            if data.count > 600 { data = data.suffix(600) }
            lock.unlock()
        }

        var text: String {
            lock.lock(); defer { lock.unlock() }
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
