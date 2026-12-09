import Foundation
import KikimimiCore
import KikimimiWhisper

/// 自動で、無音を飛ばさずに (VAD なしで) やり直した様子
struct VADRetryReport: Sendable {
    /// やり直すと決めた時の、初めの結果の様子
    var assessment: VADDropCheck.Assessment
    /// 初めの結果の文字の数 (空白を除く)
    var firstLetters: Int
    /// やり直した結果の文字の数 (やり直しが失敗した時は nil)
    var retryLetters: Int?
    /// やり直した結果を採った
    var usedRetry: Bool
    /// やり直しが失敗した時の知らせ
    var retryError: String?
}

/// 文字起こしの後に、話し声が在るのに文字にならなかった所を数えた様子 (UntranscribedSpeech)
struct UntranscribedCheck: Sendable {
    /// 数えた結果 (数えられなかった時は nil)
    var assessment: UntranscribedSpeech.Assessment?
    /// 数えられなかった理由 ("NO_VAD_MODEL"・"VAD_FAILED"・"CANCELLED")
    var notAssessedReason: String?
    /// 数えるのに掛かった時間 (ミリ秒。その場で VAD に掛けた時は、その時間も入れる)
    var elapsedMs: Int
    /// 文字起こしの中で求めた VAD の結果を使い回した (false なら、その場で VAD に掛けた。数えなかった時も false)
    var reusedMap: Bool
}

/// 文字起こしの結果と、自動のやり直しの様子
struct TranscriptionResult: Sendable {
    var output: WhisperOutput
    /// 自動で VAD なしでやり直した時だけ入る
    var vadRetry: VADRetryReport?
    /// 文字にならなかった所を数えた様子 (結果は変えない)
    var untranscribed: UntranscribedCheck
}

/// whisper.cpp の推論を専用のスレッドで回す。読み込んだモデルは使い回す。
final class TranscriptionService: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.kikimimi.transcribe", qos: .userInitiated)
    private let previewQueue = DispatchQueue(label: "local.kikimimi.preview", qos: .utility)
    private let lock = NSLock()
    private var context: WhisperContext?
    /// whisper.cpp は直前に VAD を使った実行の「時刻の対応表」を持ち続け、VAD なしの実行の時刻にも当ててしまう。
    /// そのため VAD を使ったあとに VAD なしで認識するときは、モデルを読み込み直す。`lock` で保護する。
    private var contextHasVADMap = false

    /// 読み込みも読み直しも要らず、すぐ認識に入れるか (状態表示用)
    func isReady(modelPath: String, vad: Bool) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return context?.modelPath == modelPath && context?.isUsable == true && (vad || !contextHasVADMap)
    }

    /// `queue` の上でだけ呼ぶ (読み込みは同時に 1 本)。数秒かかる読み込みの間はロックを持たない。
    /// - Parameter vad: これから VAD あり (true) / なし (false) で認識する。nil は時刻を使わない先読み。
    private func loadedContext(_ modelPath: String, vad: Bool?) throws -> WhisperContext {
        lock.lock()
        // 使えなくなったコンテキスト (whisper.cpp が内部の状態を解放した) は読み込み直す
        if let context, context.modelPath == modelPath, context.isUsable, !(vad == false && contextHasVADMap) {
            if vad == true { contextHasVADMap = true }
            lock.unlock()
            return context
        }
        context = nil // 先に古いモデルを手放してメモリを空ける
        contextHasVADMap = false
        lock.unlock()

        let loaded = try WhisperContext(modelPath: modelPath)

        lock.lock()
        context = loaded
        contextHasVADMap = (vad == true)
        lock.unlock()
        return loaded
    }

    /// 今のコンテキスト (読み込まない。無ければ nil)
    private func currentContext() -> WhisperContext? {
        lock.lock()
        defer { lock.unlock() }
        return context
    }

    /// 読み込んだモデルを手放す (メモリの少ない Mac で、LLM を動かす前に空ける)
    func unload() {
        queue.async {
            self.lock.lock()
            self.context = nil
            self.contextHasVADMap = false
            self.lock.unlock()
        }
    }

    /// モデルを先に読み込んでおく (録音中のプレビュー用)
    func preload(modelPath: String) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    _ = try self.loadedContext(modelPath, vad: nil)
                    cont.resume()
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// 文字起こしする。autoVADOff が true なら、VAD を使った結果が音を落としたらしい時に、VAD なしでやり直す
    /// (transcribeCheckingVAD)。やり直しを始める時に onVADRetry を呼ぶ (そこまでに出した区間は、使う側で消す)
    func transcribe(samples: [Float],
                    modelPath: String,
                    options: WhisperOptions,
                    autoVADOff: Bool = false,
                    onProgress: @escaping @Sendable (Double) -> Void,
                    onSegment: @escaping @Sendable (TranscriptSegment) -> Void,
                    onRestart: @escaping @Sendable () -> Void = {},
                    onVADRetry: @escaping @Sendable (VADDropCheck.Assessment) -> Void = { _ in },
                    onStage: @escaping @Sendable (TranscriptionStage) -> Void = { _ in },
                    shouldCancel: @escaping @Sendable () -> Bool) async throws -> TranscriptionResult {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<TranscriptionResult, Error>) in
            queue.async {
                do {
                    let result = try Self.transcribeCheckingVAD(
                        samples: samples, options: options, autoVADOff: autoVADOff,
                        transcribe: { runOptions in
                            try self.run(samples: samples, modelPath: modelPath, options: runOptions,
                                         onProgress: onProgress, onSegment: onSegment, onRestart: onRestart,
                                         onStage: onStage, shouldCancel: shouldCancel)
                        },
                        wholeSpeechMap: { mapOptions in
                            // 今のコンテキスト (文字起こしに使った物) の VAD を使う。whisper のモデルは読み込み直さない
                            guard let ctx = self.currentContext() else { throw WhisperError.failed(-1) }
                            return try ctx.wholeSpeechMap(samples, options: mapOptions)
                        },
                        onRetry: onVADRetry,
                        shouldCancel: shouldCancel
                    )
                    cont.resume(returning: result)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// VAD を使って文字起こしし、音が続いているのに結果の区間が少ない (VADDropCheck) 時は、同じ指定のまま VAD だけを外して、
    /// もう一度文字起こしする。文字の数が多いほうを採る (同じなら初めの結果)。
    /// やり直しが中止されたら中止を投げ、失敗したら初めの結果を返す。
    /// アプリ (TranscriptionService.transcribe) と診断 (WhisperSelfTest) の両方が、これを通る。
    /// - Parameters:
    ///   - autoVADOff: false なら、やり直さない (1 回だけ文字起こしする)
    ///   - transcribe: 1 回の文字起こし。結果と、VAD を本当に使ったか (VAD が動かず VAD なしになった時は false) を返す
    ///   - onRetry: やり直しを始める直前に呼ぶ
    ///   - wholeSpeechMap: 音の全体の VAD の結果をその場で求める (文字起こしの中で求めていなかった時だけ呼ぶ)
    /// 採った結果が決まった後に 1 度だけ、話し声が在るのに文字にならなかった所を数える (`checkUntranscribed`。結果は変えない)
    static func transcribeCheckingVAD(samples: [Float],
                                      options: WhisperOptions,
                                      autoVADOff: Bool,
                                      transcribe: (WhisperOptions) throws -> (output: WhisperOutput, usedVAD: Bool),
                                      wholeSpeechMap: (WhisperOptions) throws -> SpeechMap?,
                                      onRetry: (VADDropCheck.Assessment) -> Void,
                                      shouldCancel: () -> Bool) throws -> TranscriptionResult {
        let chosen = try chooseOutput(samples: samples, options: options, autoVADOff: autoVADOff, transcribe: transcribe,
                                      onRetry: onRetry, shouldCancel: shouldCancel)
        let untranscribed = checkUntranscribed(output: chosen.output, options: options, wholeSpeechMap: wholeSpeechMap,
                                               shouldCancel: shouldCancel)
        return TranscriptionResult(output: chosen.output, vadRetry: chosen.vadRetry, untranscribed: untranscribed)
    }

    /// 話し声が在るのに文字にならなかった所を数える。**失敗しても投げない** (文字起こしは済んでいるので、数えなかったと残すだけ)。
    /// 話し声は、文字起こしの中で求めた音の全体の VAD の結果 (output.speechMap) を使い回す。無ければ、元の設定に VAD のモデルが
    /// 在る時だけ、その場で VAD に掛ける。行は、採った結果の区間 (画面に出る物)
    static func checkUntranscribed(output: WhisperOutput, options: WhisperOptions,
                                   wholeSpeechMap: (WhisperOptions) throws -> SpeechMap?,
                                   shouldCancel: () -> Bool) -> UntranscribedCheck {
        let started = DispatchTime.now()
        func elapsed() -> Int { Int((DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000) }
        func notAssessed(_ reason: String) -> UntranscribedCheck {
            UntranscribedCheck(assessment: nil, notAssessedReason: reason, elapsedMs: elapsed(), reusedMap: false)
        }
        let map: SpeechMap
        let reused: Bool
        if let known = output.speechMap {
            map = known
            reused = true
        } else {
            guard options.vadModelPath != nil else { return notAssessed("NO_VAD_MODEL") }
            if shouldCancel() { return notAssessed("CANCELLED") }
            do {
                guard let found = try wholeSpeechMap(options) else { return notAssessed("NO_VAD_MODEL") }
                map = found
            } catch {
                return notAssessed(shouldCancel() ? "CANCELLED" : "VAD_FAILED")
            }
            if shouldCancel() { return notAssessed("CANCELLED") }
            reused = false
        }
        let assessment = UntranscribedSpeech.assess(map: map, segments: output.segments)
        return UntranscribedCheck(assessment: assessment, notAssessedReason: nil, elapsedMs: elapsed(), reusedMap: reused)
    }

    /// 1 回目を文字にし、VAD が音を落としたらしければ VAD なしでやり直して、採る結果を決める (transcribeCheckingVAD の前半)
    private static func chooseOutput(samples: [Float],
                                     options: WhisperOptions,
                                     autoVADOff: Bool,
                                     transcribe: (WhisperOptions) throws -> (output: WhisperOutput, usedVAD: Bool),
                                     onRetry: (VADDropCheck.Assessment) -> Void,
                                     shouldCancel: () -> Bool) throws -> (output: WhisperOutput, vadRetry: VADRetryReport?) {
        let first = try transcribe(options)
        guard autoVADOff, first.usedVAD else { return (first.output, nil) }
        if shouldCancel() { throw WhisperError.cancelled }
        let ranges = first.output.segments.map { min($0.start, $0.end)...max($0.start, $0.end) }
        let assessment = VADDropCheck.assess(samples: samples, sampleRate: MixedLanguageRules.sampleRate, segments: ranges)
        guard assessment.looksDropped else { return (first.output, nil) }

        // 同じ指定のまま、VAD だけを外す。日本語と英語が混ざっていると確かめて「日本語＋英語」で文字にしていたら、
        // やり直しも「日本語＋英語」にする (混ざっているかを確かめるのは VAD を使う時だけなので、外すと確かめられない)
        var plain = options
        plain.vadModelPath = nil
        if let probe = first.output.probe, probe.isMixed, !probe.candidates.isEmpty {
            plain.languageCandidates = probe.candidates
            plain.language = probe.candidates[0]
        } else if let analysis = first.output.languageAnalysis, analysis.policy == .auto, plain.languageCandidates.isEmpty,
                  let used = analysis.used, used != plain.language, !used.contains("+") {
            // 自動の設定で、初めの回が音から言語を決めて (VAD を使う時だけ判定できる) その言語で文字にしていたら、
            // やり直しも同じ言語にする (VAD を外すと判定できないので、外す前に決めた言語を使う)
            plain.language = used
        }
        let firstLetters = VADDropCheck.letterCount(of: first.output.segments)
        onRetry(assessment)
        do {
            var retry = try transcribe(plain).output
            if shouldCancel() { throw WhisperError.cancelled }
            let retryLetters = VADDropCheck.letterCount(of: retry.segments)
            let usesRetry = VADDropCheck.prefersRetry(first: first.output.segments, retry: retry.segments)
            let report = VADRetryReport(assessment: assessment, firstLetters: firstLetters, retryLetters: retryLetters,
                                        usedRetry: usesRetry, retryError: nil)
            guard usesRetry else { return (first.output, report) }
            // 混ざっているかを確かめた結果は、初めの実行の物を残す (アプリが「日本語＋英語」の印を付けるため)
            if retry.probe == nil { retry.probe = first.output.probe }
            // 言語の判定の記録も、初めの回の物を残す (やり直しは VAD が無いので、判定できない)
            if let analysis = first.output.languageAnalysis { retry.languageAnalysis = analysis }
            // 音の全体の VAD の結果も、初めの回の物を残す (同じ音。文字にならなかった所を数えるのに使う)
            if retry.speechMap == nil { retry.speechMap = first.output.speechMap }
            return (retry, report)
        } catch {
            if shouldCancel() || (error as? WhisperError) == .cancelled { throw WhisperError.cancelled }
            let report = VADRetryReport(assessment: assessment, firstLetters: firstLetters, retryLetters: nil,
                                        usedRetry: false, retryError: error.localizedDescription)
            return (first.output, report)
        }
    }

    /// 1 回の文字起こし。結果と、VAD を本当に使ったかを返す
    private func run(samples: [Float],
                     modelPath: String,
                     options: WhisperOptions,
                     onProgress: @escaping @Sendable (Double) -> Void,
                     onSegment: @escaping @Sendable (TranscriptSegment) -> Void,
                     onRestart: @escaping @Sendable () -> Void,
                     onStage: @escaping @Sendable (TranscriptionStage) -> Void,
                     shouldCancel: @escaping @Sendable () -> Bool) throws -> (output: WhisperOutput, usedVAD: Bool) {
        // WhisperContext と同じ条件 (パスがあり、ファイルが存在する) で VAD を使う
        let usesVAD = options.vadModelPath.map { FileManager.default.fileExists(atPath: $0) } ?? false
        let ctx = try loadedContext(modelPath, vad: usesVAD)
        do {
            let output = try ctx.transcribe(samples: samples, options: options,
                                            onProgress: onProgress, onSegment: onSegment, onStage: onStage,
                                            shouldCancel: shouldCancel)
            return (output, usesVAD)
        } catch WhisperError.failed(let code) where code == -7 && !shouldCancel() {
            // whisper.cpp が内部の状態を解放した (メモリ不足で KV キャッシュを作り直せなかった)。VAD とは関係ないので、
            // 読み込み直して同じ設定で 1 回だけやり直す (使えなくなったコンテキストは loadedContext が読み込み直す)
            let fresh = try loadedContext(modelPath, vad: usesVAD)
            onRestart() // そこまでに出した区間は、やり直しでもう一度出る
            let output = try fresh.transcribe(samples: samples, options: options,
                                              onProgress: onProgress, onSegment: onSegment, onStage: onStage,
                                              shouldCancel: shouldCancel)
            return (output, usesVAD)
        } catch WhisperError.failed where usesVAD && !shouldCancel() {
            // VAD モデルが読めない等。VAD なしでやり直す
            var plainOptions = options
            plainOptions.vadModelPath = nil
            let plain = try loadedContext(modelPath, vad: false)
            onRestart()
            let output = try plain.transcribe(samples: samples, options: plainOptions,
                                              onProgress: onProgress, onSegment: onSegment, onStage: onStage,
                                              shouldCancel: shouldCancel)
            return (output, false)
        }
    }

    /// 短い音 (声でのやりとりの 1 回の発言) を文字にする。ほかの推論が走っていれば、終わるまで待つ (プレビューと違い、nil にしない)。
    /// 本文だけを返す (時刻・進み具合は使わない)
    func transcribeShort(samples: [Float], modelPath: String, options: WhisperOptions) async throws -> String {
        let result = try await transcribe(samples: samples, modelPath: modelPath, options: options,
                                          onProgress: { _ in }, onSegment: { _ in }, shouldCancel: { false })
        return result.output.segments.map(\.text).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 録音中のプレビュー。モデルが読み込み済みで、ほかの推論が走っていないときだけ動く (本文だけを使う)。
    func preview(samples: [Float], modelPath: String, options: WhisperOptions) async -> String? {
        await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            previewQueue.async {
                self.lock.lock()
                let ctx = self.context?.modelPath == modelPath ? self.context : nil
                self.lock.unlock()
                guard let ctx, let output = try? ctx.transcribeIfIdle(samples: samples, options: options) else {
                    cont.resume(returning: nil)
                    return
                }
                cont.resume(returning: output.segments.map(\.text).joined(separator: " "))
            }
        }
    }
}
