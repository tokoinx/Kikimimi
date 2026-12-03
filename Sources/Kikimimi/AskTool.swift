import Foundation
import KikimimiCore
import KikimimiLLM

/// `Kikimimi --ask-llm <model.gguf> --set <問題集.json> [--set …] --question <質問> [--question …]
///  [--scene <場面の id>] [--repeat <回数>] [--report <結果.json>] [--cpu]`
///
/// 文字起こしへの質問 (`TranscriptQA`) の出来ばえを見る道具。問題集は `--eval-llm` と同じ形 (`LLMEvalSet`) で、
/// 監査の各場面の正しい行 (`expected`。空の行は除く) を、3 秒ずつの区間として使う。
/// `--scene` で場面を選ぶ (無ければ全部)。`--repeat n` は、選んだ場面の行を n 回つないだ 1 つの文字起こしにする
/// (まとまりが 3 つ以上になる長さを作り、まとめの道を通すため)。無ければ、場面ごとに聞く。
/// 質問ごとに、答えの要点と根拠の行 (番号と文)、まとまりの数、LLM を呼んだ回数、掛かった秒を印刷する。点は付けない (人が読んで決める)
enum AskTool {
    /// 結果の JSON の質問 1 つ
    struct QuestionReport: Codable {
        struct Point: Codable {
            var text: String
            /// 根拠の行の番号 (文字起こしの中の 1 始まり) と文
            var lines: [Int]
            var sources: [String]
        }
        var transcript: String
        var question: String
        var lines: Int
        var chunks: Int
        var calls: Int
        var seconds: Double
        var unread: Int
        /// まとまりごとの秒 (読んだ順) と、最初の要点が出るまでの秒 (出なければ nil)
        var chunkSeconds: [Double]
        var firstPointSeconds: Double?
        /// 読んだ順の、まとまりの 1 行目の番号 (文字起こしの中の 1 始まり)
        var readingOrder: [Int]
        var partial: Bool
        var error: String?
        var notFound: Bool
        var points: [Point]
    }

    /// LLM を呼んだ回数を数える包み
    final class Counting: TextGenerating, @unchecked Sendable {
        let base: any TextGenerating
        var calls = 0
        /// まとまりの問いの 1 行目の文 (読んだ順)
        var firstLines: [String] = []
        init(_ base: any TextGenerating) { self.base = base }
        var contextLength: Int { base.contextLength }
        func tokenCount(_ text: String) -> Int { base.tokenCount(text) }
        func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String {
            calls += 1
            if prompt.user.hasPrefix("Lines:\n[1] ") {
                let rest = prompt.user.dropFirst("Lines:\n[1] ".count)
                firstLines.append(String(rest.prefix { $0 != "\n" }))
            }
            return try base.generate(prompt, shouldCancel: shouldCancel)
        }
    }

    static func run(arguments args: [String]) -> Int32 {
        let usage = "usage: Kikimimi --ask-llm <model.gguf> --set <set.json> [--set …] --question <text> [--question …] "
            + "[--scene <id>] [--repeat <n>] [--stop-after <chunks>] [--report <out.json>] [--cpu]"
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        func values(_ flag: String) -> [String] {
            args.indices.filter { args[$0] == flag && $0 + 1 < args.count }.map { args[$0 + 1] }
        }
        let modelPath = value("--ask-llm").map(expand) ?? ""
        let setPaths = values("--set").map(expand)
        let questions = values("--question")
        let sceneIDs = Set(values("--scene"))
        let repeats = Int(value("--repeat") ?? "") ?? 0
        let stopAfter = Int(value("--stop-after") ?? "")
        guard !modelPath.isEmpty, FileManager.default.fileExists(atPath: modelPath), !setPaths.isEmpty, !questions.isEmpty else {
            log(usage)
            return 2
        }
        var scenes: [AuditEvalCase] = []
        for path in setPaths {
            do {
                let set = try JSONDecoder().decode(LLMEvalSet.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
                scenes += set.audit.filter { sceneIDs.isEmpty || sceneIDs.contains($0.id) }
            } catch {
                log("ASK TOOL FAILED: could not read \(path): \(error.localizedDescription)")
                return 2
            }
        }
        guard !scenes.isEmpty else {
            log("ASK TOOL FAILED: no scenes")
            return 2
        }
        // 聞く文字起こし: 場面ごと、または、場面を repeats 回つないだ 1 つ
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
            log(String(format: "loaded %@ in %.1f s; %d transcripts, %d questions", engine.modelDescription,
                       Date().timeIntervalSince(clock), transcripts.count, questions.count))
        } catch {
            log("ASK TOOL FAILED: \(error.localizedDescription)")
            return 1
        }
        var reports: [QuestionReport] = []
        for transcript in transcripts {
            for question in questions {
                reports.append(ask(question, name: transcript.name, texts: transcript.texts, engine: engine, stopAfter: stopAfter))
            }
        }
        if let path = value("--report").map(expand) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            do {
                try encoder.encode(reports).write(to: URL(fileURLWithPath: path), options: .atomic)
                log("report: \(path)")
            } catch {
                log("ASK TOOL FAILED: could not write the report: \(error.localizedDescription)")
                return 1
            }
        }
        let failed = reports.filter { $0.error != nil }.count
        log("questions: \(reports.count), failed \(failed), total \(String(format: "%.1f", reports.map(\.seconds).reduce(0, +))) s")
        return 0
    }

    /// 質問 1 つに答え、印刷して、結果の形にして返す
    /// stopAfter: そのまとまりの数を読んだ所で「止める」(途中の答えを作る道を通す)
    private static func ask(_ question: String, name: String, texts: [String], engine: LlamaEngine,
                            stopAfter: Int?) -> QuestionReport {
        let segments = texts.enumerated().map {
            TranscriptSegment(start: Double($0.offset) * 3, end: Double($0.offset) * 3 + 3, text: $0.element)
        }
        let lineOf = Dictionary(segments.enumerated().map { ($0.element.id, $0.offset + 1) }, uniquingKeysWith: { a, _ in a })
        let counting = Counting(engine)
        var chunks = 0
        var first = true
        let clock = Date()
        var report = QuestionReport(transcript: name, question: question, lines: texts.count, chunks: 0, calls: 0, seconds: 0,
                                    unread: 0, chunkSeconds: [], firstPointSeconds: nil, readingOrder: [], partial: false,
                                    error: nil, notFound: false, points: [])
        var lastTick = Date()
        var chunkSeconds: [Double] = []
        var firstPoint: Double?
        var chunksDone = 0
        do {
            let answer = try TranscriptQA.ask(question: question, segments: segments, modelName: engine.modelDescription,
                                              generator: counting, shouldCancel: { false },
                                              shouldFinishEarly: { stopAfter.map { chunksDone >= $0 } ?? false },
                                              onProgress: { done, total in
                                                  if first { chunks = total; first = false; lastTick = Date(); return }
                                                  chunkSeconds.append(Date().timeIntervalSince(lastTick))
                                                  lastTick = Date()
                                                  chunksDone = done
                                              },
                                              onFound: { points in
                                                  if firstPoint == nil, !points.isEmpty { firstPoint = Date().timeIntervalSince(clock) }
                                              })
            report.partial = answer.partial
            report.unread = answer.unread
            report.notFound = answer.isNotFound
            report.points = answer.points.map { point in
                let lines = point.sources.compactMap { lineOf[$0.id] }
                return QuestionReport.Point(text: point.text, lines: lines, sources: lines.map { texts[$0 - 1] })
            }
        } catch {
            report.error = error.localizedDescription
        }
        report.chunks = chunks
        report.calls = counting.calls
        report.chunkSeconds = chunkSeconds
        report.firstPointSeconds = firstPoint
        // 読んだ順: TranscriptQA と同じ分け方と並べ方で求める (同じ文の行が何度も出る、つないだ文字起こしでも分かるように)
        let trimmed = texts.map { $0.trimmingCharacters(in: .whitespaces) }
        let chunkList = LLMChunker.chunks(Array(trimmed.indices), cost: { engine.tokenCount(trimmed[$0]) + 4 },
                                          maxLines: TranscriptQA.maxLinesPerChunk, maxCost: TranscriptQA.maxTokensPerChunk)
        let order = TranscriptQA.readingOrder(chunks: chunkList, lineTexts: texts.map { [$0] }, question: question)
        report.readingOrder = order.prefix(counting.firstLines.count).map { chunkList[$0][0] + 1 }
        report.seconds = Date().timeIntervalSince(clock)
        log("== \(name) (\(texts.count) lines, \(chunks) chunk\(chunks == 1 ? "" : "s"), \(counting.calls) call"
            + "\(counting.calls == 1 ? "" : "s"), " + String(format: "%.1f s", report.seconds) + ", unread \(report.unread))")
        log("Q: \(question)")
        log("reading order (first line of each chunk): \(report.readingOrder); seconds per call: "
            + chunkSeconds.map { String(format: "%.1f", $0) }.joined(separator: ", ")
            + "; first point after " + (firstPoint.map { String(format: "%.1f s", $0) } ?? "none")
            + (report.partial ? "; PARTIAL (stopped)" : ""))
        if let error = report.error {
            log("FAILED: \(error)")
        } else if report.notFound {
            log("A: (not found)")
        } else {
            for point in report.points {
                log("- \(point.text) \(point.lines)")
                for (line, text) in zip(point.lines, point.sources) { log("    [\(line)] \(text)") }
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
