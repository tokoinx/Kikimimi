// `--selftest-chat` の中の 1 段: 「〇〇で訳し直す」(AppModel.retranslate) を、本物の LLM で 1 回通す。
// 画面は出さない。本物の設定・ライブラリ・訳の記憶・台帳には書かない (一時のフォルダのライブラリだけ)。

import Foundation
import KikimimiCore
import KikimimiLLM

@MainActor
enum RetranslateRealCheck {
    /// 英語へ訳してある 4 行の結果を一時のライブラリに作り、フランス語で訳し直す。終わるまで (上限 limit 秒) 待ち、
    /// 自動の版 (beforeRetranslation) が 1 つ残る・4 行とも空でない新しい訳が入る・訳の言語が fr・訳が前の英語の訳と
    /// 違う、を見る。読み込んである本物のエンジンを、LLMService の差し替えの口 (selfTestGenerator) から渡す
    /// (モデルの読み込みのほかは、アプリと同じ道)。結果の 1 行と、通ったかを返す
    static func run(engine: LlamaEngine, limit: TimeInterval = 600) -> (line: String, ok: Bool) {
        let clock = Date()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-retranslate-real-\(UUID().uuidString)", isDirectory: true)
        let model = AppModel()
        model.useLibrary(at: folder)
        defer {
            model.llm.selfTestGenerator = nil
            model.flushLibrary()
            try? FileManager.default.removeItem(at: folder)
        }
        let sources = ["今日は、ゲームの作り方についてお話しします。", "まず、新しい場所を開いて、部品を 1 つ置きます。",
                       "次に、再生のボタンを押して試してみましょう。", "全部で 10 分ほどかかります。"]
        let english = ["Today I will talk about how to make games.", "First, open a new place and put one part in it.",
                       "Next, press the play button and try it.", "It takes about ten minutes in all."]
        let job = Job(name: "Retranslate (real LLM, self-test)", url: nil)
        job.transcript = Transcript(sourceName: job.name, segments: sources.enumerated().map {
            TranscriptSegment(start: Double($0.offset) * 3, end: Double($0.offset) * 3 + 3, text: $0.element,
                              translation: english[$0.offset])
        }, language: "ja", duration: 12, elapsed: 1, translationModel: "self-test", translationLanguage: "en")
        job.status = .done
        job.progress = 1
        model.adopt(job, at: 0)
        model.flushLibrary()
        // LLM が入っている事にし (今の LLM の ID を入れる)、本物のエンジンを渡す
        if let spec = model.currentLLM.spec {
            model.installedLLMIDs.insert(spec.id)
        } else {
            model.customLLMFiles.append(model.currentLLM.url.lastPathComponent)
        }
        model.llm.selfTestGenerator = engine
        model.retranslate(job, into: "fr")
        // 自動の版が残り、翻訳の仕事が終わるまで、メインの run loop を回して待つ
        let deadline = Date().addingTimeInterval(limit)
        var finished = false
        while Date() < deadline {
            if job.versions.contains(where: { $0.origin == .beforeRetranslation }), job.postQueue.isEmpty,
               job.postState == .idle, !job.versionBusy, job.transcript?.translationLanguage == "fr" {
                finished = true
                break
            }
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        let automatic = job.versions.filter { $0.origin == .beforeRetranslation }.count
        let translations = job.transcript?.segments.map { $0.translation?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" } ?? []
        let filled = translations.filter { !$0.isEmpty }.count
        let changed = zip(translations, english).filter { !$0.0.isEmpty && $0.0 != $0.1 }.count
        let language = job.transcript?.translationLanguage ?? "none"
        let ok = finished && automatic == 1 && filled == 4 && changed == 4 && language == "fr"
        let line = "RETRANSLATE (real LLM): ja result translated into en, then again into fr \(ok ? "ok" : "NG")"
            + " (finished \(finished), automatic versions \(automatic) (expected 1), new translations \(filled)/4,"
            + " different from the English \(changed)/4, translation language \(language),"
            + " notice \(job.postNote.map { "\"\($0)\"" } ?? "none"), \(String(format: "%.1f", Date().timeIntervalSince(clock))) s)"
        let sample = zip(sources, translations).map { "  \($0.0)\n    => \($0.1.isEmpty ? "(not translated)" : $0.1)" }
        return (([line] + sample).joined(separator: "\n"), ok)
    }
}
