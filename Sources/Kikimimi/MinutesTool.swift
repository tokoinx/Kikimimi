import Foundation
import KikimimiCore
import KikimimiLLM

/// `Kikimimi --minutes-llm <model.gguf> --set <問題集.json> [--set …] --template <meeting|interview|lecture>
///  [--scene <場面の id>] [--output-language <コード>] [--repeat <回数>] [--report <結果.json>] [--cpu]`
///
/// 議事録 (`MinutesMaker`) の出来ばえを見る道具。問題集は `--ask-llm` と同じ形 (`LLMEvalSet`) で、
/// 各場面の正しい行 (`expected`。空の行は除く) を、3 秒ずつの区間として使う。`--scene` で場面を選ぶ (無ければ全部)。
/// `--repeat n` は、選んだ場面の行を n 回つないだ 1 つの文字起こしにする (まとまりが 3 つ以上になる長さを作り、
/// 同じ項目のまとめと、まとめ直しの道を通すため)。無ければ、場面ごとに作る。
/// 区切りごとの項目と、根拠の行 (番号と文)、まとまりの数、LLM を呼んだ回数、掛かった秒を印刷する。点は付けない (人が読んで決める)
enum MinutesTool {
    /// 結果の JSON の議事録 1 つ
    struct MinutesReport: Codable {
        struct Item: Codable {
            var text: String
            /// 根拠の行の番号 (文字起こしの中の 1 始まり) と文
            var lines: [Int]
            var sources: [String]
        }
        struct Section: Codable {
            var key: String
            var items: [Item]
        }
        var transcript: String
        var template: String
        var language: String
        var lines: Int
        var chunks: Int
        var calls: Int
        var combineCalls: Int
        var seconds: Double
        var chunkSeconds: [Double]
        var unread: Int
        var error: String?
        var sections: [Section]
    }

    /// LLM を呼んだ回数を数える包み (まとめ直しの問いも数える)
    final class Counting: TextGenerating, @unchecked Sendable {
        let base: any TextGenerating
        var calls = 0
        var combines = 0
        var seconds: [Double] = []
        init(_ base: any TextGenerating) { self.base = base }
        var contextLength: Int { base.contextLength }
        func tokenCount(_ text: String) -> Int { base.tokenCount(text) }
        func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String {
            calls += 1
            if prompt.user.hasPrefix("Notes:\n") { combines += 1 }
            let clock = Date()
            defer { seconds.append(Date().timeIntervalSince(clock)) }
            return try base.generate(prompt, shouldCancel: shouldCancel)
        }
    }

    static func run(arguments args: [String]) -> Int32 {
        let usage = "usage: Kikimimi --minutes-llm <model.gguf> --set <set.json> [--set …] --template <meeting|interview|lecture> "
            + "[--scene <id>] [--output-language <code>] [--repeat <n>] [--report <out.json>] [--cpu]"
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        func values(_ flag: String) -> [String] {
            args.indices.filter { args[$0] == flag && $0 + 1 < args.count }.map { args[$0 + 1] }
        }
        let modelPath = value("--minutes-llm").map(expand) ?? ""
        let setPaths = values("--set").map(expand)
        let sceneIDs = Set(values("--scene"))
        let repeats = Int(value("--repeat") ?? "") ?? 0
        let language = TranslationTarget.normalized(value("--output-language") ?? "ja")
        guard !modelPath.isEmpty, FileManager.default.fileExists(atPath: modelPath), !setPaths.isEmpty,
              let template = value("--template").flatMap(MinutesTemplate.init(rawValue:)) else {
            log(usage)
            return 2
        }
        var scenes: [AuditEvalCase] = []
        for path in setPaths {
            do {
                let set = try JSONDecoder().decode(LLMEvalSet.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
                scenes += set.audit.filter { sceneIDs.isEmpty || sceneIDs.contains($0.id) }
            } catch {
                log("MINUTES TOOL FAILED: could not read \(path): \(error.localizedDescription)")
                return 2
            }
        }
        guard !scenes.isEmpty else {
            log("MINUTES TOOL FAILED: no scenes")
            return 2
        }
        var transcripts: [(name: String, texts: [String])] = scenes.map { scene in
            (scene.id, scene.expected.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        }
        if repeats > 0 {
            let all = transcripts.flatMap(\.texts)
            transcripts = [("\(transcripts.map(\.name).joined(separator: "+")) x\(repeats)",
                            Array(repeating: all, count: repeats).flatMap { $0 })]
        }
        let engine: LlamaEngine
        do {
            let clock = Date()
            engine = try LlamaEngine(modelPath: modelPath, options: LlamaOptions(gpuLayers: args.contains("--cpu") ? 0 : -1))
            log(String(format: "loaded %@ in %.1f s; %d transcripts, template %@, output %@", engine.modelDescription,
                       Date().timeIntervalSince(clock), transcripts.count, template.rawValue, language))
        } catch {
            log("MINUTES TOOL FAILED: \(error.localizedDescription)")
            return 1
        }
        let reports = transcripts.map { make(template, language: language, name: $0.name, texts: $0.texts, engine: engine) }
        if let path = value("--report").map(expand) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            do {
                try encoder.encode(reports).write(to: URL(fileURLWithPath: path), options: .atomic)
                log("report: \(path)")
            } catch {
                log("MINUTES TOOL FAILED: could not write the report: \(error.localizedDescription)")
                return 1
            }
        }
        let failed = reports.filter { $0.error != nil }.count
        log("minutes: \(reports.count), failed \(failed), total \(String(format: "%.1f", reports.map(\.seconds).reduce(0, +))) s")
        return 0
    }

    /// 議事録を 1 つ作り、印刷して、結果の形にして返す
    private static func make(_ template: MinutesTemplate, language: String, name: String, texts: [String],
                             engine: LlamaEngine) -> MinutesReport {
        let segments = texts.enumerated().map {
            TranscriptSegment(start: Double($0.offset) * 3, end: Double($0.offset) * 3 + 3, text: $0.element)
        }
        let lineOf = Dictionary(segments.enumerated().map { ($0.element.id, $0.offset + 1) }, uniquingKeysWith: { a, _ in a })
        let counting = Counting(engine)
        var chunks = 0
        let clock = Date()
        var report = MinutesReport(transcript: name, template: template.rawValue, language: language, lines: texts.count,
                                   chunks: 0, calls: 0, combineCalls: 0, seconds: 0, chunkSeconds: [], unread: 0,
                                   error: nil, sections: [])
        do {
            let minutes = try MinutesMaker.make(template: template, segments: segments, outputLanguage: language,
                                                modelName: engine.modelDescription, generator: counting, shouldCancel: { false },
                                                onProgress: { _, total in if chunks == 0 { chunks = total } })
            report.unread = minutes.unread
            report.sections = minutes.sections.map { section in
                MinutesReport.Section(key: section.key, items: section.items.map { item in
                    let lines = item.sources.compactMap { lineOf[$0.id] }
                    return MinutesReport.Item(text: item.text, lines: lines, sources: lines.map { texts[$0 - 1] })
                })
            }
        } catch {
            report.error = error.localizedDescription
        }
        report.chunks = chunks
        report.calls = counting.calls
        report.combineCalls = counting.combines
        report.chunkSeconds = counting.seconds
        report.seconds = Date().timeIntervalSince(clock)
        log("== \(name) (\(texts.count) lines, \(chunks) chunk\(chunks == 1 ? "" : "s"), \(counting.calls) call"
            + "\(counting.calls == 1 ? "" : "s") incl. \(counting.combines) combining, " + String(format: "%.1f s", report.seconds)
            + ", unread \(report.unread)) template \(template.rawValue), output \(language)")
        log("seconds per call: " + counting.seconds.map { String(format: "%.1f", $0) }.joined(separator: ", "))
        if let error = report.error {
            log("FAILED: \(error)")
            return report
        }
        for section in report.sections {
            let name = template.sections.first { $0.key == section.key }?.name ?? section.key
            log("## \(name) (\(section.items.count))")
            if section.items.isEmpty { log("  (none)") }
            for item in section.items {
                log("- \(item.text) \(item.lines)")
                for (line, text) in zip(item.lines, item.sources) { log("    [\(line)] \(text)") }
            }
        }
        return report
    }

    private static func expand(_ path: String) -> String {
        (path as NSString).expandingTildeInPath
    }

    private static func log(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}
