import Foundation
import KikimimiCore
import KikimimiWhisper

/// `Kikimimi --selftest-language <フォルダー> [--model <bin>] [--vad <bin>] [--report <json>] [--strict] [--short-speech <秒>]
///  [--probe-all]`
///
/// フォルダーの音声 (wav・aiff・m4a・mp3) を名前の順に 1 つずつ読み、文字起こしはせずに **言語の判定だけ** を行う。
/// 判定は、アプリの文字起こしと同じ関数 (`WhisperContext.analyzeLanguage` → `planLanguage`) を通る。
/// 1 つのファイルにつき、道を 4 つ測る (1 行ずつ):
/// - (a) 設定 auto・混ざりの自動判定あり (`setting=auto path=probe`。混ざりの確かめで判定した区切り、最大 24。
///   初めの段で止まれば、その数)
/// - (b) 設定 ja・混ざりの自動判定あり (`setting=ja path=probe`。固定の言語: 食い違いを見る)
/// - (c) 設定 auto・混ざりの自動判定なし (`setting=auto path=windows`。発話 3 秒以上の区切りから 3 つまで)
/// - (d) 設定 ko (固定)・混ざりの自動判定なし (`setting=ko path=windows`。段を踏む判定。expect とは比べない)
/// `--short-speech <秒>` は、短い録音で判定に時間を足さない長さ (`shortRecordingSpeech`) を上書きする (0 なら、いつも判定する)。
/// `--probe-all` は、混ざりの確かめで段を踏まず、選んだ区切りを全部判定する (段を踏む前の動きと比べる為)。
/// フォルダーに `expect.json` が在れば、(a) と (c) を比べて行の頭に `ok ` / `NG ` を付け、道ごとに集計を出す。
/// 既定のモデルと VAD は `--selftest-whisper` と同じ決め方。
/// 終了コード: 読めないファイル・モデルが無い時だけ 1。期待と合わない物が在っても 0 (測りなので)。
/// `--strict` を付けたら、合わない時 2
enum LanguageSelfTest {
    /// expect.json の 1 件
    struct Expect: Codable {
        struct Answer: Codable {
            var outcome: String
            var languages: [String]?
        }

        var outcome: String
        var languages: [String]?
        /// これでも ok とする答え
        var also: [Answer]?
        var note: String?

        /// analysis が期待と合うか (languages は順を見ない。書いていなければ outcome だけを比べる)
        func matches(_ analysis: LanguageAnalysis) -> Bool {
            let answers = [Answer(outcome: outcome, languages: languages)] + (also ?? [])
            return answers.contains { answer in
                guard answer.outcome == analysis.outcome.rawValue else { return false }
                guard let languages = answer.languages else { return true }
                return Set(languages) == Set(analysis.languages) && languages.count == analysis.languages.count
            }
        }
    }

    /// 測る道
    struct Path {
        var setting: String
        var name: String
        var autoMixed: Bool
        /// expect.json と比べる
        var compared: Bool
    }

    static let paths = [
        Path(setting: "auto", name: "probe", autoMixed: true, compared: true),
        Path(setting: "ja", name: "probe", autoMixed: true, compared: false),
        Path(setting: "auto", name: "windows", autoMixed: false, compared: true),
        // (d) 固定の言語 (日本語でも英語でもない) で、混ざりの自動判定なし: 段を踏む判定の道
        Path(setting: "ko", name: "windows", autoMixed: false, compared: false)
    ]

    /// --report の 1 行
    struct Row: Encodable {
        var file: String
        var setting: String
        var path: String
        var vadMs: Int
        var analysis: LanguageAnalysis?
        var probe: MixedProbe.Result?
        var expect: Expect?
        /// expect と合ったか (比べない道・期待が無いファイルは nil)
        var matchesExpect: Bool?
    }

    struct Report: Encodable {
        var model: String
        var vad: String?
        var rows: [Row]
        var unreadable: [String]
    }

    static let audioExtensions: Set<String> = ["wav", "aiff", "aif", "m4a", "mp3"]

    static func run(arguments args: [String]) -> Int32 {
        func value(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        var isDirectory: ObjCBool = false
        guard let folder = value("--selftest-language"),
              FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue else {
            log("usage: Kikimimi --selftest-language <folder> [--model <ggml.bin>] [--vad <silero.bin>] [--report out.json] [--strict]"
                + " [--short-speech s] [--probe-all]")
            return 1
        }
        let store = ModelStore()
        guard let modelPath = value("--model") ?? WhisperSelfTest.defaultModelPath(store),
              FileManager.default.fileExists(atPath: modelPath) else {
            log("SELFTEST FAILED: no speech model. Download one in the app, or pass --model <ggml.bin>")
            return 1
        }
        let vadPath: String? = value("--vad") ?? (store.isVADInstalled ? store.vadURL.path : nil)
        log("LANGUAGE MODEL: \((modelPath as NSString).lastPathComponent)"
            + " vad=\(vadPath.map { ($0 as NSString).lastPathComponent } ?? "-")")
        // --short-speech <秒>: これより短い録音では判定に時間を足さない、の長さを上書きする (0 なら、短い録音でも判定する)
        var rules = SpokenLanguageRules.standard
        if args.contains("--short-speech") {
            guard let text = value("--short-speech"), let seconds = Double(text), seconds.isFinite, seconds >= 0 else {
                log("usage: --short-speech takes seconds (0 or more)")
                return 1
            }
            rules.shortRecordingSpeech = seconds
        }
        log("LANGUAGE RULES: shortRecordingSpeech=\(rules.shortRecordingSpeech)")
        // --probe-all: 混ざりの確かめで、選んだ区切りを全部判定する (段を踏む前の動きと比べる為)
        let probeAll = args.contains("--probe-all")
        if probeAll { log("LANGUAGE PROBE: all selected chunks (--probe-all)") }

        let folderURL = URL(fileURLWithPath: folder, isDirectory: true)
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: folder)
                .filter { audioExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
                .sorted()
        } catch {
            log("SELFTEST FAILED: cannot list \(folder): \(error.localizedDescription)")
            return 1
        }
        var expectations: [String: Expect] = [:]
        let expectURL = folderURL.appendingPathComponent("expect.json")
        if FileManager.default.fileExists(atPath: expectURL.path) {
            do {
                expectations = try JSONDecoder().decode([String: Expect].self, from: Data(contentsOf: expectURL))
            } catch {
                log("SELFTEST FAILED: cannot read expect.json: \(error.localizedDescription)")
                return 1
            }
        }

        let context: WhisperContext
        do {
            context = try WhisperContext(modelPath: modelPath)
        } catch {
            log("SELFTEST FAILED: \(error.localizedDescription)")
            return 1
        }

        var rows: [Row] = []
        var unreadable: [String] = []
        for (n, name) in names.enumerated() {
            let samples: [Float]
            do {
                samples = try WhisperSelfTest.decode(folderURL.appendingPathComponent(name), from: 0, to: nil)
            } catch {
                log("LANGUAGE: \(name) unreadable: \(error.localizedDescription)")
                unreadable.append(name)
                continue
            }
            for (k, path) in paths.enumerated() {
                var options = WhisperOptions(language: path.setting, vadModelPath: vadPath, autoMixedLanguage: path.autoMixed)
                options.languageRules = rules
                if probeAll { options.mixedProbeStaging = .all }
                let check: LanguageCheck
                do {
                    check = try context.analyzeLanguage(samples: samples, options: options)
                } catch {
                    log("LANGUAGE: \(name) setting=\(path.setting) path=\(path.name) failed: \(error.localizedDescription)")
                    unreadable.append(name)
                    continue
                }
                // 来歴はアプリと同じ関数で、1 回の判定につき 1 度 (対象の札にファイルの名前は入れない)
                TranscriptionTrace.record(probe: check.probe, language: check.analysis, vadRetry: nil,
                                          target: "selftest-\(n + 1)\(["a", "b", "c", "d"][k])")
                let expect = expectations[name]
                let matches: Bool? = path.compared ? expect.flatMap { e in check.analysis.map { e.matches($0) } } : nil
                let mark = matches.map { $0 ? "ok " : "NG " } ?? ""
                let fields = check.analysis?.summaryFields ?? "outcome=- (not checked: not a multilingual model)"
                log("\(mark)LANGUAGE: \(name) setting=\(path.setting) path=\(path.name) \(fields) vad_ms=\(check.vadMs)")
                rows.append(Row(file: name, setting: path.setting, path: path.name, vadMs: check.vadMs,
                                analysis: check.analysis, probe: check.probe, expect: expect, matchesExpect: matches))
            }
        }

        var anyMismatch = false
        for path in paths where path.compared {
            let mine = rows.filter { $0.setting == path.setting && $0.path == path.name }
            let analyses = mine.compactMap(\.analysis)
            let decided = mine.filter { [.single, .mixed].contains($0.analysis?.outcome) }
            let correct = decided.filter { $0.matchesExpect == true }.count
            let uncertain = analyses.filter { $0.outcome == .uncertain }.count
            let noSpeech = analyses.filter { $0.outcome == .noSpeech }.count
            let notChecked = analyses.filter { $0.outcome == .notChecked }.count
            let wrong = mine.filter { $0.matchesExpect == false }.count
            if wrong > 0 { anyMismatch = true }
            log("LANGUAGE SUMMARY: path=\(path.name) files \(mine.count), decided \(decided.count) (correct \(correct)),"
                + " uncertain \(uncertain), noSpeech \(noSpeech), mismatched-with-expect \(wrong),"
                + " median \(median(analyses.map(\.elapsedMs))) ms"
                + (notChecked > 0 ? ", notChecked \(notChecked)" : ""))
        }
        for line in TranscriptionTrace.lines() { log(line) }

        if let path = value("--report") {
            let report = Report(model: modelPath, vad: vadPath, rows: rows, unreadable: unreadable)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            do {
                try encoder.encode(report).write(to: URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
                log("report: \(path)")
            } catch {
                log("SELFTEST FAILED: cannot write the report: \(error.localizedDescription)")
                return 1
            }
        }
        if !unreadable.isEmpty {
            log("SELFTEST FAILED: could not read or check \(Set(unreadable).count) file(s)")
            return 1
        }
        if anyMismatch, args.contains("--strict") {
            log("SELFTEST FAILED: some results differ from expect.json (--strict)")
            return 2
        }
        log("SELFTEST OK")
        return 0
    }

    /// 真ん中の値 (空なら 0。数が偶数なら、真ん中の 2 つの平均)
    static func median(_ values: [Int]) -> Int {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }

    private static func log(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}
