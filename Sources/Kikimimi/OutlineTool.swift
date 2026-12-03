import Foundation
import KikimimiCore
import KikimimiLLM

/// `Kikimimi --outline-llm <model.gguf> --set <問題集.json> [--set …] [--output-language <コード>] [--report <結果.json>] [--cpu]`
///
/// 要約とチャプター (`Outliner`) の出来ばえを見る道具。問題集は `--eval-llm` と同じ形 (`LLMEvalSet`) で、
/// 監査の各場面の正しい行 (`expected`。空の行は除く) を、3 秒ずつの区間として使う。
/// 場面ごとに、出来た要約を、行の番号 (場面の中の 1 始まり) つきで印刷する。点は付けない (人が読んで決める)。
/// `--report` には、同じ中身を JSON で書く (行の番号と文)
enum OutlineTool {
    /// 結果の JSON の場面 1 つ
    struct SceneReport: Codable {
        struct Point: Codable {
            var text: String
            /// 元の行の番号 (場面の中の 1 始まり)
            var line: Int
        }
        struct Chapter: Codable {
            var title: String
            var line: Int
            var points: [Point]
        }
        struct SummaryPoint: Codable {
            var text: String
            /// 元になった話題の番号 (1 始まり) と、その元の行
            var chapter: Int?
            var line: Int
        }
        var id: String
        var lines: [String]
        var chunks: Int
        var seconds: Double
        var unread: Int
        var error: String?
        var summary: [SummaryPoint]
        var chapters: [Chapter]
    }

    static func run(arguments args: [String]) -> Int32 {
        let usage = "usage: Kikimimi --outline-llm <model.gguf> --set <set.json> [--set …] [--output-language <code>] [--report <out.json>] [--cpu]"
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let modelPath = value("--outline-llm").map(expand) ?? ""
        let setPaths = args.indices.filter { args[$0] == "--set" && $0 + 1 < args.count }.map { expand(args[$0 + 1]) }
        guard !modelPath.isEmpty, FileManager.default.fileExists(atPath: modelPath), !setPaths.isEmpty else {
            log(usage)
            return 2
        }
        let language = value("--output-language")?.lowercased() ?? "ja"
        guard TranslationTarget.all.contains(language) else {
            log("unknown language for --output-language: \"\(language)\" (one of: \(TranslationTarget.all.joined(separator: " ")))")
            log(usage)
            return 2
        }
        var scenes: [AuditEvalCase] = []
        for path in setPaths {
            do {
                let set = try JSONDecoder().decode(LLMEvalSet.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
                scenes += set.audit
            } catch {
                log("OUTLINE TOOL FAILED: could not read \(path): \(error.localizedDescription)")
                return 2
            }
        }
        let engine: LlamaEngine
        do {
            let clock = Date()
            engine = try LlamaEngine(modelPath: modelPath, options: LlamaOptions(gpuLayers: args.contains("--cpu") ? 0 : -1))
            log(String(format: "loaded %@ in %.1f s; output language %@; %d scenes", engine.modelDescription,
                       Date().timeIntervalSince(clock), language, scenes.count))
        } catch {
            log("OUTLINE TOOL FAILED: \(error.localizedDescription)")
            return 1
        }
        var reports: [SceneReport] = []
        for scene in scenes {
            reports.append(outline(scene, language: language, engine: engine))
        }
        if let path = value("--report").map(expand) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            do {
                try encoder.encode(reports).write(to: URL(fileURLWithPath: path), options: .atomic)
                log("report: \(path)")
            } catch {
                log("OUTLINE TOOL FAILED: could not write the report: \(error.localizedDescription)")
                return 1
            }
        }
        let failed = reports.filter { $0.error != nil }.count
        log("scenes: \(reports.count), failed \(failed), total \(String(format: "%.1f", reports.map(\.seconds).reduce(0, +))) s")
        return 0
    }

    /// 場面 1 つの要約を作り、印刷して、結果の形にして返す
    private static func outline(_ scene: AuditEvalCase, language: String, engine: LlamaEngine) -> SceneReport {
        let texts = scene.expected.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let segments = texts.enumerated().map {
            TranscriptSegment(start: Double($0.offset) * 3, end: Double($0.offset) * 3 + 3, text: $0.element, language: scene.language)
        }
        let lineOf = Dictionary(segments.enumerated().map { ($0.element.id, $0.offset + 1) }, uniquingKeysWith: { a, _ in a })
        var chunks = 0
        var unread = 0
        let clock = Date()
        var report = SceneReport(id: scene.id, lines: texts, chunks: 0, seconds: 0, unread: 0, error: nil, summary: [], chapters: [])
        do {
            let result = try Outliner.outline(segments: segments, outputLanguage: language, modelName: engine.modelDescription,
                                              generator: engine, shouldCancel: { false },
                                              onProgress: { _, total in chunks = total },
                                              onUnread: { unread = $0 })
            report.chapters = result.chapters.map { chapter in
                SceneReport.Chapter(title: chapter.title, line: lineOf[chapter.start] ?? 0,
                                    points: chapter.points.map { SceneReport.Point(text: $0.text, line: lineOf[$0.source] ?? 0) })
            }
            report.summary = result.summary.map { point in
                // 元になった話題: 全体の要点の区間は、そのチャプターの始まり
                let chapter = result.chapters.firstIndex { $0.start == point.source }
                return SceneReport.SummaryPoint(text: point.text, chapter: chapter.map { $0 + 1 }, line: lineOf[point.source] ?? 0)
            }
        } catch {
            report.error = error.localizedDescription
        }
        report.chunks = chunks
        report.unread = unread
        report.seconds = Date().timeIntervalSince(clock)
        log("== \(scene.id) (\(texts.count) lines, \(chunks) chunk\(chunks == 1 ? "" : "s"), "
            + String(format: "%.1f s", report.seconds) + ", unread \(unread))")
        if let error = report.error {
            log("FAILED: \(error)")
            return report
        }
        log("summary:")
        for point in report.summary {
            log("- \(point.text) [" + (point.chapter.map { "chapter \($0) → " } ?? "") + "line \(point.line)]")
        }
        log("chapters:")
        for chapter in report.chapters {
            log("[\(chapter.line)] \(chapter.title)")
            for point in chapter.points {
                log("  - \(point.text) [\(point.line)]")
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
