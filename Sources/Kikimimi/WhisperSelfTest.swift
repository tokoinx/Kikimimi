import Foundation
import KikimimiCore
import KikimimiWhisper
#if canImport(Darwin)
import Darwin
#endif

/// `Kikimimi --selftest-whisper <音声> [--model <bin>] [--vad <bin>] [--languages ja,en] [--from 秒] [--to 秒]
///  [--no-vad] [--cpu] [--greedy] [--hint 語彙] [--auto-mixed] [--probe-all] [--auto-vad-off] [--report <json>] [--expect <json>]`
///
/// 画面を出さずに文字起こしをして、区切りごとの言語の判定・文字にした範囲・点検と直し・区間ごとの言語・時間・メモリを表示する
/// (「日本語＋英語」の動作確認・CI 用)。モデルと VAD は、指定が無ければアプリが取得したもの。
/// --expect の JSON (`{"intervals": [{"start": 0, "end": 10, "language": "en"}], "maxSegmentSeconds": 30}`) を
/// 満たさなければ 1 で終わる。
/// 言語の判定の記録は、いつも確かめる (多言語のモデルなのに無い・形が正しくない時は 1)。
/// --expect-language <コード> は、その言語 1 つに決まり、その言語で文字にした事も確かめる。
/// --auto-mixed は、1 つの言語 (--languages ja / en / auto) のときに、アプリの「自動で日本語＋英語にする」と同じく、
/// 文字にする前に日本語と英語が混ざっているかを確かめる (結果と数を表示する)。
/// --probe-all は、その確かめで段を踏まず、選んだ区切りを全部判定する (段を踏む前の動きと比べる為)。
/// --no-vad は、VAD を使わない (取得済みの VAD が在っても)。--auto-vad-off は、アプリの「音が続いているのに文字が少ない時は、
/// 無音を飛ばさずにやり直す」と同じく、VAD を使った結果が音を落としたらしければ VAD なしでやり直し、文字の多いほうを採る。
enum WhisperSelfTest {
    struct Expectation: Decodable {
        struct Interval: Decodable {
            var start: Double
            var end: Double
            var language: String
        }

        var intervals: [Interval]
        var maxSegmentSeconds: Double?
        /// 切り替わりの位置は ±1.5 秒ずれうるので、区間の両端からこれだけ内側だけを確かめる
        var margin: Double?
    }

    /// --report に書く内容
    struct Output: Encodable {
        struct Segment: Encodable {
            var start: Double
            var end: Double
            var language: String?
            var text: String
        }

        var audio: String
        var model: String
        var languages: [String]
        /// --from (秒)。segments と report の時刻は、どちらもファイルの始めから数える
        var from: Double
        var audioSeconds: Double
        var wallSeconds: Double
        var peakFootprintMB: Double?
        var language: String?
        var segments: [Segment]
        var report: MixedReport?
        /// --auto-mixed で確かめた結果
        var probe: MixedProbe.Result?
        /// --auto-vad-off の、自動のやり直しの様子 (やり直さなかったら retried が false)
        var vadRetry: VADRetry?
        /// 途中の区間が届いた様子 (アプリが LiveSegmentBuffer へ渡すのと同じ onSegment で数える)
        var liveArrivals: LiveArrivals?
        /// 音から決めた、話している言語の記録 (窓の時刻はファイルの始めから)
        var languageAnalysis: LanguageAnalysis?
        /// 話し声が在るのに文字にならなかった所 (所の時刻は segments と同じく、ファイルの始めから)
        var untranscribed: Untranscribed
    }

    /// --report に書く、文字にならなかった所を数えた様子 (数えなかった時は notAssessedReason だけ)
    struct Untranscribed: Encodable {
        var speechSeconds: Double?
        var uncoveredSeconds: Double?
        var holeSeconds: Double?
        var limitSeconds: Double?
        var notify: Bool?
        var reusedMap: Bool
        var elapsedMs: Int
        /// 数えた所の全部
        var holes: [UntranscribedSpeech.Hole]?
        var notAssessedReason: String?
    }

    /// 途中の区間が、どれだけまとまって届いたか (知らせるだけ。OK・FAILED には使わない)
    struct LiveArrivals: Encodable {
        var count: Int
        /// 初めに届いてから最後に届くまでの秒
        var spanSeconds: Double
        /// 幅 0.25・0.5・1.0・3.0 秒の窓に入った数の最大
        var mostWithin025: Int
        var mostWithin05: Int
        var mostWithin1: Int
        var mostWithin3: Int
        var longestGapSeconds: Double
        /// VAD なしでのやり直しの回数 (数は、やり直しの前の分も含めて、実行の全体で数える)
        var restarts: Int
    }

    /// --auto-vad-off で、VAD なしでやり直したか・どちらを採ったか
    struct VADRetry: Encodable {
        var retried: Bool
        /// "first" (初めの、VAD を使った結果) か "withoutVAD" (やり直した結果)
        var adopted: String
        var totalSeconds: Double?
        var keptSeconds: Double?
        var loudDroppedSeconds: Double?
        var firstLetters: Int?
        var retryLetters: Int?
        var retryError: String?
    }

    static func run(arguments args: [String]) -> Int32 {
        func value(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        guard let audioPath = value("--selftest-whisper"), FileManager.default.fileExists(atPath: audioPath) else {
            log("usage: Kikimimi --selftest-whisper <audio> [--model <ggml.bin>] [--vad <silero.bin>] [--no-vad] [--languages ja,en]"
                + " [--from s] [--to s] [--cpu] [--greedy] [--hint words] [--auto-mixed] [--probe-all] [--auto-vad-off]"
                + " [--report out.json] [--expect expect.json] [--expect-language code]")
            return 2
        }
        let store = ModelStore()
        let modelPath = value("--model") ?? defaultModelPath(store)
        guard let modelPath, FileManager.default.fileExists(atPath: modelPath) else {
            log("SELFTEST FAILED: no speech model. Download one in the app, or pass --model <ggml.bin>")
            return 2
        }
        // --no-vad: VAD を使わない (取得済みの VAD が在っても)
        let vadPath: String? = args.contains("--no-vad") ? nil
            : value("--vad") ?? (store.isVADInstalled ? store.vadURL.path : nil)
        let autoVADOff = args.contains("--auto-vad-off")
        let codes = (value("--languages") ?? "ja,en").replacingOccurrences(of: "+", with: ",")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let candidates = codes.count >= 2 ? codes : []
        let language = codes.first ?? "ja"
        let useGPU = !args.contains("--cpu")
        // --from / --to は秒 (149) か [時:]分:秒 (2:29)。読めない値で黙ってファイル全体を文字にしない
        var cut: [String: Double] = [:]
        for name in ["--from", "--to"] where args.contains(name) {
            guard let text = value(name), let seconds = Self.seconds(text) else {
                log("usage: \(name) takes seconds (149) or m:ss (2:29), not \"\(value(name) ?? "")\"")
                return 2
            }
            cut[name] = seconds
        }

        log("whisper.cpp: " + WhisperContext.systemInfo.trimmingCharacters(in: .whitespacesAndNewlines))
        log("model: \(modelPath) (\(useGPU ? "GPU" : "CPU"))")
        log("VAD: \(vadPath ?? "none")" + (autoVADOff ? " (auto-vad-off: run again without VAD if sound was dropped)" : ""))
        let autoMixed = args.contains("--auto-mixed")
        log("languages: \(candidates.isEmpty ? language : candidates.joined(separator: "+"))"
            + (autoMixed && candidates.isEmpty ? " (auto-mixed: check for Japanese + English first)" : ""))

        do {
            var clock = Date()
            // 範囲が決まっていれば、そこだけを読む (2 時間の録音の全体を読むと、8 GB の Mac では数分と 0.5 GB かかる)
            let fromSeconds = max(0, cut["--from"] ?? 0)
            let toSeconds = cut["--to"].map { max($0, fromSeconds) }
            log("reading \((audioPath as NSString).lastPathComponent) …")
            let samples = try decode(URL(fileURLWithPath: audioPath), from: fromSeconds, to: toSeconds)
            guard !samples.isEmpty else {
                log("SELFTEST FAILED: no audio in that range (check --from / --to against the length of the recording)")
                return 2
            }
            let rate = Double(MixedLanguageRules.sampleRate)
            let offset = fromSeconds
            let audioSeconds = Double(samples.count) / rate
            log(String(format: "audio: %@, %.1f s from %.1f s (decoded in %.1f s)", (audioPath as NSString).lastPathComponent,
                       audioSeconds, offset, Date().timeIntervalSince(clock)))

            clock = Date()
            var context: WhisperContext? = try WhisperContext(modelPath: modelPath, useGPU: useGPU)
            log(String(format: "loaded in %.1f s", Date().timeIntervalSince(clock)))
            var options = WhisperOptions(language: language, languageCandidates: candidates,
                                         useBeamSearch: !args.contains("--greedy"), vadModelPath: vadPath,
                                         initialPrompt: value("--hint"), autoMixedLanguage: autoMixed)
            // --probe-all: 混ざりの確かめで、選んだ区切りを全部判定する (段を踏む前の動きと比べる為)
            if args.contains("--probe-all") { options.mixedProbeStaging = .all }
            var peak = footprintMB() ?? 0
            var nextReport = 0.05
            clock = Date()
            // whisper.cpp は VAD を使った実行の時刻の対応表を持ち続けるので、VAD のあとに VAD なしで動かす時は読み込み直す
            // (アプリの TranscriptionService と同じ)
            var contextUsedVAD = false
            // 途中の区間が届いた時刻 (単調に進む時計の秒)。やり直しの前の分も含める
            var arrivals: [Double] = []
            var restarts = 0
            // アプリと同じ関数を通す (--auto-vad-off の時だけ、VAD が音を落としたらしければ VAD なしでやり直す)
            let result = try TranscriptionService.transcribeCheckingVAD(
                samples: samples, options: options, autoVADOff: autoVADOff,
                transcribe: { runOptions in
                    let usesVAD = runOptions.vadModelPath.map { FileManager.default.fileExists(atPath: $0) } ?? false
                    if !usesVAD, contextUsedVAD || context == nil {
                        context = nil // 先に古いモデルを手放してメモリを空ける
                        let reload = Date()
                        context = try WhisperContext(modelPath: modelPath, useGPU: useGPU)
                        contextUsedVAD = false
                        log(String(format: "loaded again in %.1f s", Date().timeIntervalSince(reload)))
                    }
                    guard let ctx = context else { throw WhisperError.modelLoadFailed(modelPath) }
                    if usesVAD { contextUsedVAD = true }
                    let output = try ctx.transcribe(samples: samples, options: runOptions, onProgress: { p in
                        peak = max(peak, footprintMB() ?? 0)
                        if p >= nextReport {
                            log(String(format: "  … %3.0f%%  %.0f s", p * 100, Date().timeIntervalSince(clock)))
                            nextReport = (p / 0.05).rounded(.down) * 0.05 + 0.05
                        }
                    }, onSegment: { s in
                        arrivals.append(ProcessInfo.processInfo.systemUptime)
                        log(String(format: "  [%@] %@ %@", TimeFormat.short(s.start + offset), tag(s.language), s.text))
                    }, onStage: { stage in
                        switch stage {
                        case .checkingLanguages:
                            log("checking whether Japanese and English are mixed …")
                        case .checkedLanguages(let probe):
                            printProbe(probe, offset: offset)
                        case .analyzedLanguage(let analysis):
                            log("spoken language: \(analysis.outcome.rawValue)"
                                + " \(analysis.languages.isEmpty ? "-" : analysis.languages.joined(separator: ","))"
                                + ", transcribing as \(analysis.used ?? "-")")
                        }
                    })
                    return (output, usesVAD)
                },
                wholeSpeechMap: { mapOptions in
                    // 今のコンテキストの VAD を使う (whisper のモデルは読み込み直さない)
                    guard let ctx = context else { throw WhisperError.modelLoadFailed(modelPath) }
                    return try ctx.wholeSpeechMap(samples, options: mapOptions)
                },
                onRetry: { a in
                    log(String(format: "VAD: sound was dropped (%.1f s kept of %.1f s, %.1f s of loud sound dropped),"
                               + " running again without VAD", a.keptSeconds, a.totalSeconds, a.loudDroppedSeconds))
                    nextReport = 0.05
                    restarts += 1
                },
                shouldCancel: { false }
            )
            let output = result.output
            if let r = result.vadRetry {
                if let letters = r.retryLetters {
                    log("VAD: \(r.usedRetry ? "used the result without VAD" : "kept the result with VAD")"
                        + " (\(r.firstLetters) letters with VAD, \(letters) without)")
                } else {
                    log("VAD: the run without VAD failed (\(r.retryError ?? "-")), kept the result with VAD"
                        + " (\(r.firstLetters) letters)")
                }
            } else if autoVADOff {
                log("VAD: no need to run again without VAD")
            }
            let wall = Date().timeIntervalSince(clock)
            peak = max(peak, footprintMB() ?? 0)

            if let r = output.report { printReport(r, offset: offset) }
            log("result:")
            for s in output.segments {
                log(String(format: "  [%@-%@] %@ %@", TimeFormat.short(s.start + offset), TimeFormat.short(s.end + offset),
                           tag(s.language), s.text))
            }
            let transcript = Transcript(sourceName: "", segments: output.segments, language: output.language)
            log(String(format: "summary: %@, %d segments, %.1f s for %.1f s of audio (%.2f x real time), peak memory %.0f MB",
                       transcript.languageLabel ?? "-", output.segments.count, wall, audioSeconds,
                       audioSeconds > 0 ? wall / audioSeconds : 0, peak))
            let liveArrivals = LiveArrivals(count: arrivals.count,
                                            spanSeconds: (arrivals.max() ?? 0) - (arrivals.min() ?? 0),
                                            mostWithin025: ArrivalBursts.mostWithin(0.25, times: arrivals),
                                            mostWithin05: ArrivalBursts.mostWithin(0.5, times: arrivals),
                                            mostWithin1: ArrivalBursts.mostWithin(1.0, times: arrivals),
                                            mostWithin3: ArrivalBursts.mostWithin(3.0, times: arrivals),
                                            longestGapSeconds: ArrivalBursts.longestGap(times: arrivals),
                                            restarts: restarts)
            log(String(format: "WHISPER: live segments: n %d over %.1f s; most within 0.25 s %d, 0.5 s %d, 1.0 s %d, 3.0 s %d;"
                       + " longest gap %.1f s", liveArrivals.count, liveArrivals.spanSeconds, liveArrivals.mostWithin025,
                       liveArrivals.mostWithin05, liveArrivals.mostWithin1, liveArrivals.mostWithin3,
                       liveArrivals.longestGapSeconds) + (restarts > 0 ? "; restarts \(restarts)" : ""))
            // 音から決めた言語 (アプリが結果に残す物と同じ)
            log("LANGUAGE ANALYSIS: " + (output.languageAnalysis.map { "setting=\($0.setting) " + $0.summaryFields
                + " provider=\($0.provider)" } ?? "none (not a multilingual model, or empty audio)"))
            // 話し声が在るのに文字にならなかった所 (アプリと同じ関数で数えた物。時刻は結果の行と同じくファイルの始めから)
            log(untranscribedLine(result.untranscribed, rows: output.segments.count, offset: offset))
            // 判定の来歴 (アプリと同じ関数で残す。対象の札は "selftest-1")
            TranscriptionTrace.record(result, target: "selftest-1")
            for line in TranscriptionTrace.lines() { log(line) }

            if let path = value("--report") {
                let out = Output(audio: audioPath, model: modelPath, languages: codes, from: offset, audioSeconds: audioSeconds,
                                 wallSeconds: wall, peakFootprintMB: peak > 0 ? peak : nil, language: output.language,
                                 segments: output.segments.map {
                                     Output.Segment(start: $0.start + offset, end: $0.end + offset, language: $0.language,
                                                    text: $0.text)
                                 },
                                 report: output.report.map { shifted($0, by: offset) },
                                 probe: output.probe.map { shifted($0, by: offset) },
                                 vadRetry: autoVADOff ? vadRetryOutput(result.vadRetry) : nil,
                                 liveArrivals: liveArrivals,
                                 languageAnalysis: output.languageAnalysis.map { shifted($0, by: offset) },
                                 untranscribed: untranscribedOutput(result.untranscribed, offset: offset))
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                try encoder.encode(out).write(to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
                log("report: \(path)")
            }
            // 言語の判定の記録: 多言語のモデルなら必ず在り、形が正しい事。--expect-language の時は、その言語に決まった事
            var failures = languageFailures(output.languageAnalysis, multilingual: context?.isMultilingual ?? true,
                                            expected: value("--expect-language"))
            if let path = value("--expect") {
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                let expectation = try JSONDecoder().decode(Expectation.self, from: data)
                failures += check(output.segments, offset: offset, against: expectation, candidates: candidates)
            }
            guard failures.isEmpty else {
                for f in failures { log("SELFTEST FAILED: \(f)") }
                return 1
            }
            log("SELFTEST OK")
            return 0
        } catch {
            log("SELFTEST FAILED: \(error.localizedDescription)")
            return 1
        }
    }

    /// 言語の判定の記録の確かめ (合わない物の説明を返す)。
    /// 多言語のモデルなのに記録が無い・記録の形が正しくない (DecisionValidator) 時と、expected (--expect-language) が在るのに
    /// 1 つに決まっていない・その言語でない・その言語で文字にしていない時
    static func languageFailures(_ analysis: LanguageAnalysis?, multilingual: Bool, expected: String?) -> [String] {
        guard let analysis else {
            if multilingual { return ["no language analysis from a multilingual model"] }
            return expected.map { ["no language analysis (expected \($0))"] } ?? []
        }
        var failures: [String] = []
        let problems = DecisionValidator.check(analysis.decision, candidates: nil)
        if !problems.isEmpty {
            failures.append("language analysis is not well formed: " + problems.map(DecisionValidator.code).joined(separator: ","))
        }
        if let expected {
            if analysis.outcome != .single || analysis.languages != [expected] || analysis.used != expected {
                failures.append("spoken language is \(analysis.outcome.rawValue) \(analysis.languages.joined(separator: ","))"
                                + " (transcribed as \(analysis.used ?? "-")), expected \(expected)")
            }
        }
        return failures
    }

    /// 指定が無い時のモデル: 利用者の設定のモデル (取得済みなら)。一覧に無いモデルは既定のモデルに直す
    /// (`--selftest-language` も同じ決め方)
    static func defaultModelPath(_ store: ModelStore) -> String? {
        let savedID = SettingsReader().string(.modelID) ?? ModelCatalog.defaultModelID
        let spec = ModelCatalog.spec(id: savedID) ?? ModelCatalog.spec(id: ModelCatalog.defaultModelID) ?? ModelCatalog.all[0]
        return store.isInstalled(spec) ? store.url(for: spec).path : nil
    }

    /// --report に書く、自動のやり直しの様子
    private static func vadRetryOutput(_ r: VADRetryReport?) -> VADRetry {
        guard let r else { return VADRetry(retried: false, adopted: "first") }
        return VADRetry(retried: true, adopted: r.usedRetry ? "withoutVAD" : "first",
                        totalSeconds: r.assessment.totalSeconds, keptSeconds: r.assessment.keptSeconds,
                        loudDroppedSeconds: r.assessment.loudDroppedSeconds, firstLetters: r.firstLetters,
                        retryLetters: r.retryLetters, retryError: r.retryError)
    }

    /// 診断の `UNTRANSCRIBED:` の行 (所の時刻に offset (--from) を足す。at= は 30 個まで)
    static func untranscribedLine(_ u: UntranscribedCheck, rows: Int, offset: Double) -> String {
        guard let a = u.assessment else { return "UNTRANSCRIBED: not assessed (\(u.notAssessedReason ?? "-"))" }
        let at = a.holes.isEmpty ? "-" : a.holes.prefix(30).map { h -> String in
            let t = h.start + offset
            let minutes = (t / 60).rounded(.down)
            return String(format: "%d:%04.1f+%.1f", Int(minutes), t - minutes * 60, h.speech)
        }.joined(separator: ",")
        return String(format: "UNTRANSCRIBED: speech=%.1fs rows=%d no_text=%.1fs places=%d place_seconds=%.1f limit=%.1f",
                      a.speechSeconds, rows, a.uncoveredSeconds, a.holes.count, a.holeSeconds, a.limitSeconds)
            + " notice=\(a.shouldNotify ? "yes" : "no") map=\(u.reusedMap ? "reused" : "computed") ms=\(u.elapsedMs) at=\(at)"
    }

    /// --report に書く、文字にならなかった所 (所の時刻に offset (--from) を足す)
    private static func untranscribedOutput(_ u: UntranscribedCheck, offset: Double) -> Untranscribed {
        guard let a = u.assessment else {
            return Untranscribed(reusedMap: u.reusedMap, elapsedMs: u.elapsedMs, notAssessedReason: u.notAssessedReason)
        }
        return Untranscribed(speechSeconds: a.speechSeconds, uncoveredSeconds: a.uncoveredSeconds,
                             holeSeconds: a.holeSeconds, limitSeconds: a.limitSeconds, notify: a.shouldNotify,
                             reusedMap: u.reusedMap, elapsedMs: u.elapsedMs,
                             holes: a.holes.map {
                                 UntranscribedSpeech.Hole(start: $0.start + offset, end: $0.end + offset, speech: $0.speech)
                             })
    }

    /// 期待と合っているか (合わないものの説明を返す)
    static func check(_ segments: [TranscriptSegment], offset: Double, against e: Expectation,
                      candidates: [String]) -> [String] {
        var failures: [String] = []
        let margin = e.margin ?? 1.5
        for interval in e.intervals {
            let a = interval.start + margin, b = interval.end - margin
            guard a < b else { continue }
            let inside = segments.filter { s in
                let mid = (s.start + s.end) / 2 + offset
                return mid >= a && mid <= b
            }
            if inside.isEmpty {
                failures.append(String(format: "no text in %.1f-%.1f s (expected %@)", interval.start, interval.end,
                                       interval.language))
                continue
            }
            for s in inside {
                let spoken = s.language ?? Script.spokenLanguage(of: s.text, among: candidates.isEmpty ? ["ja", "en"] : candidates,
                                                                fallback: "?")
                if spoken != interval.language {
                    failures.append(String(format: "%.1f-%.1f s is %@, expected %@: %@", s.start + offset, s.end + offset,
                                           spoken, interval.language, s.text))
                }
            }
        }
        if let longest = e.maxSegmentSeconds {
            for s in segments where s.duration > longest {
                failures.append(String(format: "segment %.1f-%.1f s is longer than %.0f s", s.start + offset, s.end + offset, longest))
            }
        }
        return failures
    }

    /// 秒数 (149, 149.5) か [時:]分:秒 (2:29, 1:02:29.5) を秒にする。0 以上の有限の値でなければ nil
    static func seconds(_ text: String) -> Double? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for (i, part) in parts.enumerated() {
            guard let v = Double(part), v.isFinite, v >= 0 else { return nil }
            // 分・秒は 60 未満、時・分は整数
            if i > 0, v >= 60 { return nil }
            if i < parts.count - 1, v != v.rounded() { return nil }
            total = total * 60 + v
        }
        return total
    }

    /// 診断の記録の時刻に offset (--from) を足す (長さ・秒数はそのまま)
    static func shifted(_ report: MixedReport, by offset: Double) -> MixedReport {
        guard offset != 0 else { return report }
        var r = report
        for i in r.chunks.indices {
            r.chunks[i].start += offset
            r.chunks[i].end += offset
        }
        for i in r.switches.indices {
            r.switches[i].start += offset
            r.switches[i].end += offset
            r.switches[i].bracketStart += offset
            r.switches[i].bracketEnd += offset
            r.switches[i].cut += offset
        }
        for i in r.runs.indices {
            r.runs[i].start += offset
            r.runs[i].end += offset
        }
        for i in r.flagged.indices {
            r.flagged[i].start += offset
            r.flagged[i].end += offset
        }
        for i in r.repairs.indices {
            r.repairs[i].start += offset
            r.repairs[i].end += offset
        }
        return r
    }

    /// 確かめた結果の時刻に offset (--from) を足す
    static func shifted(_ probe: MixedProbe.Result, by offset: Double) -> MixedProbe.Result {
        guard offset != 0 else { return probe }
        var p = probe
        for i in p.probes.indices {
            p.probes[i].start += offset
            p.probes[i].end += offset
        }
        return p
    }

    /// 言語の判定の窓の時刻に offset (--from) を足す
    static func shifted(_ analysis: LanguageAnalysis, by offset: Double) -> LanguageAnalysis {
        guard offset != 0 else { return analysis }
        var a = analysis
        for i in a.windows.indices {
            a.windows[i].start += offset
            a.windows[i].end += offset
        }
        return a
    }

    private static func printProbe(_ p: MixedProbe.Result, offset: Double) {
        for c in p.probes {
            let detected = c.detected.map { d in String(format: "%@ %.3f", d, c.confidence ?? 0) }
                ?? c.other.map { "not Japanese or English (\($0))" } ?? "not detected"
            log(String(format: "  probe %.2f-%.2f speech %.1f s: %@", c.start + offset, c.end + offset, c.speech, detected)
                + (c.trusted ? "" : " (untrusted)"))
        }
        // 初めの段で止まった時だけ、選んだ区切りの数を足す (止まらなかった時の行は前と同じ)
        let stage = p.stoppedEarly ? " (first stage only: \(p.probes.count) of \(p.selectedChunks ?? 0) selected)" : ""
        log("probe: \(p.decision.rawValue), \(p.probes.count) of \(p.probeableChunks) chunks checked\(stage),"
            + " majority \(p.majority ?? "-"), other language in \(p.evidence) of \(p.detectedCount),"
            + " trusted ja \(p.trusted["ja"] ?? 0) en \(p.trusted["en"] ?? 0), untrusted \(p.untrustedCount)"
            + (p.isMixed ? " -> \(p.candidates.joined(separator: "+"))" : ""))
    }

    private static func printReport(_ r: MixedReport, offset: Double) {
        func t(_ seconds: Double) -> String { String(format: "%.2f", seconds + offset) }
        log(String(format: "VAD: %@ in %.1f s, %.1f s of speech", r.usedVAD ? "on" : "off", r.vadSeconds, r.speechSeconds))
        log("chunks (\(r.chunks.count)):")
        for c in r.chunks {
            let detected = c.detected.map { d in String(format: "%@ %.3f", d, c.confidence ?? 0) } ?? "not detected"
            log("  \(t(c.start))-\(t(c.end)) speech \(String(format: "%.1f", c.speech)) s: \(detected)"
                + (c.trusted ? "" : " (untrusted)") + " -> \(c.language)")
        }
        for s in r.switches {
            if s.kind == "island" {
                log("  \(s.tail) inside \(s.head) in \(t(s.start))-\(t(s.end)): \(t(s.cut))-\(t(s.bracketEnd))")
            } else {
                log("  switch without a pause in \(t(s.start))-\(t(s.end)): \(s.head) -> \(s.tail) at \(t(s.cut))"
                    + " (searched \(t(s.bracketStart))-\(t(s.bracketEnd)))")
            }
        }
        log("runs (\(r.runs.count)):")
        for run in r.runs {
            log("  \(t(run.start))-\(t(run.end)) \(run.language): \(run.segments) segments, \(String(format: "%.1f", run.seconds)) s")
        }
        if !r.flagged.isEmpty {
            log("flagged (\(r.flagged.count)):")
            for f in r.flagged { log("  \(t(f.start))-\(t(f.end)) \(f.flags.joined(separator: ",")): \(f.text)") }
        }
        if !r.repairs.isEmpty {
            log("repairs (\(r.repairs.count)):")
            for p in r.repairs {
                let detected = p.detected.map { d in String(format: "%@ %.3f", d, p.confidence ?? 0) } ?? "-"
                log("  \(t(p.start))-\(t(p.end)) in a \(p.runLanguage) run: detected \(detected), "
                    + (p.decodedAs.isEmpty ? "kept" : "decoded as \(p.decodedAs.joined(separator: "+")), "
                       + (p.accepted ? "replaced" : "kept the original")))
                if p.accepted { log("    before: \(p.before)\n    after:  \(p.after)") }
            }
        }
        log("language detections: \(r.detections) chunks + \(r.refinementDetections) refinement + \(r.islandDetections) island search"
            + " + \(r.repairDetections) repair; decodes: \(r.decodes) runs + \(r.repairDecodes) repair"
            + (r.repairsSkipped > 0 ? "; \(r.repairsSkipped) flagged regions skipped (over the repair limit)" : ""))
    }

    private static func tag(_ language: String?) -> String {
        switch language {
        case "ja": return "日"
        case "en": return "英"
        case let l?: return l
        default: return "-"
        }
    }

    /// 音声ファイルを 16 kHz モノラルにする (アプリと同じ AVFoundation の読み込み)
    static func decode(_ url: URL, from: Double, to: Double?) throws -> [Float] {
        final class Result: @unchecked Sendable {
            var samples: [Float] = []
            var error: Error?
        }
        let result = Result()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do { result.samples = try await AudioDecoder.decode(url: url, from: from, to: to) } catch { result.error = error }
            done.signal()
        }
        // 読み込みが返ってこないとき (CI で何十分も待たないように)
        guard done.wait(timeout: .now() + 900) == .success else {
            throw AudioDecoder.DecodeError.cannotRead(url.lastPathComponent)
        }
        if let error = result.error { throw error }
        return result.samples
    }

    /// このプロセスが今使っているメモリ (MB。アクティビティモニタの「メモリ」と同じ phys_footprint)
    private static func footprintMB() -> Double? {
        #if canImport(Darwin)
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / 1_048_576
        #else
        return nil
        #endif
    }

    private static func log(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}
