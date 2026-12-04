// 画面をでたらめな順に触る確認 (--selftest-monkey) の、原因を調べる道具:
// 止まった時にメインの糸が何をしていたかを残す (MonkeyStuckCapture)、決まった測りの場面 (MonkeyProbe)。
// CI の記録だけで、何をしていて止まったか・どの操作が遅いかが分かるようにする。

import Darwin
import Foundation
import KikimimiCore

/// 止まった時の記録: メインの糸に合図を送って、その場の呼び出しの並びを書かせ (権限の要らない道)、
/// 続けて `/usr/bin/sample` で自分のプロセスを採る (採れない Mac も在る)。どちらも記録に出し、`--report` の隣のファイルにも全部書く。
/// 採るのに失敗しても、呼んだ側は今までどおり終了コード 3 で終わる
enum MonkeyStuckCapture {
    /// メインの糸 (起動の初めに覚える)
    nonisolated(unsafe) private static var mainThread: pthread_t?
    /// 合図を受けた時に呼び出しの並びを書く先 (合図の受け手の中では、メモリを取らない)
    nonisolated(unsafe) private static var backtraceFD: Int32 = -1
    nonisolated(unsafe) private static var backtraceDone: sig_atomic_t = 0
    nonisolated(unsafe) private static var frames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 256)

    /// メインの糸で、起動の初めに呼ぶ (合図の受け手を入れる)
    static func prepare() {
        mainThread = pthread_self()
        _ = frames
        signal(SIGUSR2) { _ in
            let fd = MonkeyStuckCapture.backtraceFD
            guard fd >= 0 else { return }
            let count = backtrace(MonkeyStuckCapture.frames, 256)
            backtrace_symbols_fd(MonkeyStuckCapture.frames, count, fd)
            MonkeyStuckCapture.backtraceDone = 1
        }
    }

    /// 記録のファイルの隣の場所 (`--report` が無ければ、一時のフォルダ)
    static func sidePath(reportPath: String?, suffix: String) -> String {
        if let reportPath { return (reportPath as NSString).expandingTildeInPath + suffix }
        return (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("kikimimi-monkey-\(ProcessInfo.processInfo.processIdentifier)\(suffix)")
    }

    /// 見張りの糸から呼ぶ。メインの糸の呼び出しの並びと、sample の採った物のメインの糸の所を、記録に出す
    static func capture(log: MonkeyLog, reportPath: String?) {
        // 1. メインの糸に合図を送り、その場の並びを書かせる (3 秒まで待つ)
        let backtracePath = sidePath(reportPath: reportPath, suffix: ".backtrace.txt")
        FileManager.default.createFile(atPath: backtracePath, contents: nil)
        let fd = open(backtracePath, O_WRONLY | O_TRUNC)
        if fd >= 0, let mainThread {
            backtraceDone = 0
            backtraceFD = fd
            pthread_kill(mainThread, SIGUSR2)
            for _ in 0..<30 where backtraceDone == 0 { usleep(100_000) }
            backtraceFD = -1
            close(fd)
        }
        let backtraceText = (try? String(contentsOfFile: backtracePath, encoding: .utf8)) ?? ""
        if backtraceText.isEmpty {
            log.line("  main thread backtrace: none (the main thread did not answer the signal in 3 s)")
        } else {
            log.line("  main thread backtrace (also in \(backtracePath)):")
            for line in backtraceText.split(separator: "\n").prefix(60) { log.line("  bt: " + line) }
        }
        // 2. sample で 1 秒採る (20 秒まで)。メインの糸の所の上から 60 行を出す
        let samplePath = sidePath(reportPath: reportPath, suffix: ".sample.txt")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
        process.arguments = [String(ProcessInfo.processInfo.processIdentifier), "1", "-mayDie", "-file", samplePath]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let deadline = Date().addingTimeInterval(20)
            while process.isRunning && Date() < deadline { usleep(100_000) }
            if process.isRunning { process.terminate() }
        } catch {
            log.line("  sample: could not start /usr/bin/sample: \(error.localizedDescription)")
            return
        }
        guard let text = try? String(contentsOfFile: samplePath, encoding: .utf8), !text.isEmpty else {
            log.line("  sample: no output (exit \(process.isRunning ? -1 : process.terminationStatus))")
            return
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let start = lines.firstIndex { $0.contains("com.apple.main-thread") } ?? lines.firstIndex { $0.contains("Call graph:") }
        log.line("  sample of the main thread (all threads in \(samplePath)):")
        for line in lines[(start ?? 0)...].prefix(60) { log.line("  sample: " + line) }
    }
}

/// 決まった測りの場面 (乱数を使わない。乱数の歩の前に 1 回): いちばん大きい結果を選び、話者なし・話者ありで、
/// 画面の言語を変えて戻す時間を測る。話者は、確認用にじかに付けて、終わりに元の結果へ戻す
@MainActor
enum MonkeyProbe {
    /// 描き直しが落ち着くまで待つ (眠る直前を 3 回)
    static func settle() async {
        for _ in 0..<3 { await MainRunLoopTurn.afterRedraw() }
    }

    static func measure(_ work: () -> Void) async -> Double {
        let started = Date()
        work()
        await settle()
        return Date().timeIntervalSince(started)
    }

    /// 測りの場面を走らせる。メモの欄の道が違った時は、その文を返す (呼んだ側が落とす)
    static func run(_ model: AppModel, log: MonkeyLog, watch: MonkeyWatch) async -> String? {
        guard let job = model.jobs.max(by: { ($0.transcript?.segments.count ?? 0) < ($1.transcript?.segments.count ?? 0) }),
              let original = job.transcript, original.segments.count >= 1_000 else {
            log.line("MONKEY: probe language switch: skipped (no result with 1000 rows or more)")
            return await runNotes(model, log: log, watch: watch)
        }
        let rows = original.segments.count
        let selected = model.selectedJob
        let language = model.uiLanguage
        let other: UILanguage = language == .ru ? .de : .ru
        func f(_ seconds: Double) -> String { String(format: "%.2f s", seconds) }
        watch.beginStep(0, "probe: select the result with \(rows) rows")
        let select = await measure { model.select(job) }
        watch.beginStep(0, "probe: language switch on \(rows) rows without speakers")
        let plainThere = await measure { model.uiLanguage = other }
        let plainBack = await measure { model.uiLanguage = language }
        watch.beginStep(0, "probe: put speakers on \(rows) rows")
        var withSpeakers = original
        var assignment: [UUID: Int] = [:]
        for (index, segment) in original.segments.enumerated() { assignment[segment.id] = (index / 7) % 3 }
        withSpeakers.setSpeakers(assignment)
        let attach = await measure { job.transcript = withSpeakers }
        watch.beginStep(0, "probe: language switch on \(rows) rows with speakers")
        let speakersThere = await measure { model.uiLanguage = other }
        // 行の話者の既定の名前が、新しい言語になっているか (画面が使うのと同じ、行の表の作り方で見る)
        let shownThere = TranscriptRowCache().items(of: withSpeakers, job: job.id, done: true, bilingual: false, query: "")
            .first?.speaker?.name ?? ""
        let expectedThere = SpeakerMark.defaultName(0)
        let speakersBack = await measure { model.uiLanguage = language }
        watch.beginStep(0, "probe: take the speakers off \(rows) rows")
        let detach = await measure { job.transcript = original }
        model.select(selected)
        await settle()
        watch.endStep()
        log.line("MONKEY: probe language switch on \(rows) rows (\(language.rawValue) → \(other.rawValue) → back): "
                 + "without speakers \(f(plainThere)) / \(f(plainBack)), with speakers \(f(speakersThere)) / \(f(speakersBack)); "
                 + "select \(f(select)), put speakers \(f(attach)), take off \(f(detach)); "
                 + "default speaker name in \(other.rawValue) \(MonkeyRun.show(shownThere)) (expected \(MonkeyRun.show(expectedThere)))")
        return await runNotes(model, log: log, watch: watch)
    }

    /// メモの欄の 2 つの道を見る: メモがいちばん長い結果 (境を超えれば軽い入力欄) と、
    /// 小さい結果に、境ちょうどの長さ (改行なし) のメモを一時に入れた物 (TextEditor の道のいちばん重い所)。
    /// どちらも、メモの欄を開いて選び、画面の言語を変えて戻す時間を測り、選んだ道 (NotesEditorChoice.lastShown) を見る。
    /// 終わりに、メモ・メモの欄の開け閉め・選んでいた結果を元に戻す。道が違えば、その文を返す
    static func runNotes(_ model: AppModel, log: MonkeyLog, watch: MonkeyWatch) async -> String? {
        let limit = NotesEditorChoice.lightEditorAbove
        let selected = model.selectedJob
        let showNotes = model.showNotes
        let language = model.uiLanguage
        let other: UILanguage = language == .ru ? .de : .ru
        func f(_ seconds: Double) -> String { String(format: "%.2f s", seconds) }
        var problem: String?
        var parts: [String] = []

        /// 選んで、言語を変えて戻す。道は、選んだ直後と、言語を戻した後 (窓を作り直した後) の 2 回見る
        func probe(_ job: Job, expected: Bool) async {
            let size = job.notes.utf16.count
            watch.beginStep(0, "probe: select \(MonkeyRun.show(job.name)) with the notes pane on (\(size) characters of notes)")
            let select = await measure {
                model.showNotes = true
                model.select(job)
            }
            let first = NotesEditorChoice.lastShown
            watch.beginStep(0, "probe: language switch with the notes pane on (\(size) characters of notes)")
            let there = await measure { model.uiLanguage = other }
            let back = await measure { model.uiLanguage = language }
            let second = NotesEditorChoice.lastShown
            func path(_ shown: (job: UUID, light: Bool)?) -> String {
                guard let shown, shown.job == job.id else { return "none" }
                return shown.light ? "light" : "TextEditor"
            }
            let want = expected ? "light" : "TextEditor"
            if problem == nil, path(first) != want || path(second) != want {
                problem = "the notes of \(MonkeyRun.show(job.name)) (\(size) characters) used \(path(first)) / \(path(second)), expected \(want)"
            }
            parts.append("\(MonkeyRun.show(job.name)) \(size) characters: \(path(first)) (expected \(want)), "
                         + "switch \(f(there)) / \(f(back)), select \(f(select))")
        }

        // 1. 大きいメモ (変なファイルの「odd notes」など)
        if let large = model.jobs.max(by: { $0.notes.utf16.count < $1.notes.utf16.count }), !large.notes.isEmpty {
            await probe(large, expected: NotesEditorChoice.usesLightEditor(large.notes))
        }
        // 2. 境ちょうどの長さのメモ (TextEditor の道)。行がいちばん少ない、ほかの結果に一時に入れる
        let largeID = model.jobs.max(by: { $0.notes.utf16.count < $1.notes.utf16.count })?.id
        if let small = model.jobs.filter({ $0.id != largeID && $0.transcript != nil })
            .min(by: { ($0.transcript?.segments.count ?? 0) < ($1.transcript?.segments.count ?? 0) }) {
            let notes = small.notes
            small.notes = String(repeating: "n", count: limit)
            await probe(small, expected: false)
            small.notes = notes
        }
        model.showNotes = showNotes
        model.select(selected)
        await settle()
        watch.endStep()
        log.line("MONKEY: probe notes pane (light editor above \(limit) characters; \(language.rawValue) → \(other.rawValue) → back): "
                 + (parts.isEmpty ? "skipped (no result)" : parts.joined(separator: "; ")))
        return problem
    }
}
