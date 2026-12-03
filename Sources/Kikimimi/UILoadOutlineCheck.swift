// 要約の確認 (OUTLINE CHECK) と絵 31: アプリの要約の道 (AppModel.summarize → runPost(.summarize)) を、
// LLM の代わり (要約の問いを見分けて、決まった答えを返す生成器) で、最後まで通す。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 要約を作る → 思った数の話題と要点 → 保存され、読み直すと戻る → 見出しを押すと、その行が一覧に見える →
    /// 区間が無くなっていても近い行へ跳ぶ → LLM が失敗すると前の要約のまま知らせが出る → 中止できる →
    /// 要約が出来ても一覧の行は作り直されない → メモと要約を両方出しても、一覧に 360 pt が残る → 「コピー」の文、を見る。
    /// 本物の設定・ライブラリ・クリップボードには書かない (設定は終わりに戻し、結果は確認用のライブラリに入れて終わりに消す。
    /// 「コピー」は、確認用の起動では確認用の口に残す)。`screenshots` があれば、絵 31 (日本語の画面。右の欄に要点とチャプター) を残す。
    /// 出力の行と、失敗したかを返す
    func outlineCheck(root: URL, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("outline check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("OUTLINE: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let standIn = OutlineStandIn()
        model.llm.selfTestGenerator = standIn
        let showOutlineBefore = model.showOutline
        let showNotesBefore = model.showNotes
        let widthBefore = model.notesWidth
        let selectedBefore = model.selectedJob
        let job = makeOutlineJob()
        defer {
            model.llm.selfTestGenerator = nil
            if model.showOutline != showOutlineBefore { model.showOutline = showOutlineBefore }
            if model.showNotes != showNotesBefore { model.showNotes = showNotesBefore }
            if model.notesWidth != widthBefore { model.notesWidth = widthBefore }
            model.select(selectedBefore)
            model.delete(job)
            model.flushLibrary()
        }
        guard let segments = job.transcript?.segments, segments.count == Self.outlineLines.count else {
            step("make the result", false, "no segments")
            return finishOutline(lines, failure: failure)
        }
        player.stopLine()
        if model.showNotes { model.showNotes = false }
        if !model.showOutline { model.showOutline = true }
        model.select(job)
        await settle()

        // 1. 要約を作る (20 行ずつ 3 つのまとまり → 6 つの話題・9 つの要点、全体の要点 3 つ)。
        // 先に、比べる物として、要約を作らずに進み具合の帯だけを出して消した時の、行の body の数を数える
        // (帯が出ると一覧が低くなり、消えると高くなって、下に現れた行の body が動く。これは監査・翻訳でも同じ)
        let barRowsBefore = UILoadHooks.rowBodies
        job.postState = .running(.summarize, message: L("Summarizing…"), progress: nil)
        await settle()
        job.postState = .idle
        await settle()
        let barRows = UILoadHooks.rowBodies - barRowsBefore
        let rowsBefore = UILoadHooks.rowBodies
        model.summarize(job)
        let finished = await waitForPostTasks(job)
        await settle()
        let rowsAfter = UILoadHooks.rowBodies
        let made = job.outline
        let points = made?.chapters.map(\.points.count) ?? []
        step("make a summary through the model",
             finished && made?.chapters.count == 6 && points == [1, 2, 1, 2, 1, 2] && made?.summary.count == 3
                && made?.chapters.map(\.start) == [0, 10, 20, 30, 40, 50].map { segments[$0].id }
                && made?.summary.map(\.source) == made.map { Array($0.chapters.prefix(3).map(\.start)) }
                && standIn.calls == 4 && job.postNote == nil,
             "finished \(finished), chapters \(made?.chapters.count ?? 0) (expected 6), points \(points) (expected [1, 2, 1, 2, 1, 2]), "
                + "summary \(made?.summary.count ?? 0) (expected 3, each at its chapter's start), "
                + "stand-in calls \(standIn.calls) (expected 4), notice \(job.postNote ?? "none")")
        // 要約を作る間の行の body は、進み具合の帯を出して消しただけの時より多くない (要約そのものは、行を作り直さない)
        step("making the summary rebuilds no rows beyond the progress bar",
             rowsAfter - rowsBefore <= barRows,
             "row bodies \(rowsAfter - rowsBefore) while summarizing, \(barRows) when only the progress bar is shown and hidden")
        // 要約の中身だけが変わった時: 一覧の body も、行の body も動かない
        if var changed = made {
            let listBefore = UILoadHooks.listBodies
            let rowsBeforeChange = UILoadHooks.rowBodies
            changed.chapters[0].title += " (変えた)"
            job.outline = changed
            await settle()
            step("a new summary does not run the list body", UILoadHooks.listBodies == listBefore
                    && UILoadHooks.rowBodies == rowsBeforeChange,
                 "list bodies \(UILoadHooks.listBodies - listBefore), row bodies \(UILoadHooks.rowBodies - rowsBeforeChange) (expected 0, 0)")
            job.outline = made
            await settle()
        }

        // 2. 保存: 結果と一緒に document.json に書かれ、新しい LibraryStore で読み直すと同じ。
        // その写し (別の ID) を、ふだんの読み込みの道 (loadLibrary) で読むと、要約が戻っている
        model.flushLibrary()
        let saved = LibraryStore(root: root).load(id: job.id)?.outline
        step("the summary is saved with the result", saved != nil && saved == job.outline,
             "read back \(saved.map { "\($0.chapters.count) chapters" } ?? "none")")
        await outlineReloadStep(job: job, root: root, step: step)

        // 3. 見出しを押す (4 つ目の話題、51 行目): 一覧の始めから、その行が見える所まで跳ぶ
        if let chapter = job.outline?.chapters.last {
            _ = await scroll(to: segments.first?.id, .top, for: "outline jump")
            let target = segments[50]
            let shownBefore = UILoadHooks.shownRows.contains(target.id)
            UILoadHooks.lastListJump = nil
            UILoadHooks.listJumpTries = 0
            UILoadHooks.listJumpTurns = 0
            UILoadHooks.listJumpHookSawAt = nil
            UILoadHooks.listJumpArrivalSawAt = nil
            model.jumpToOutlineLine(in: job, segmentID: chapter.start, time: chapter.time)
            await settle()
            let arrival = await waitForJumpArrival(target.id, rows: segments)
            step("clicking a chapter title shows its line",
                 !shownBefore && UILoadHooks.lastListJump == target.id && arrival.shown
                    && !UILoadHooks.shownRows.contains(segments[0].id) && model.selectedJob === job,
                 "line 51 shown before \(shownBefore), jumped \(UILoadHooks.lastListJump == target.id), "
                    + "first line shown \(UILoadHooks.shownRows.contains(segments[0].id)), " + arrival.detail)

            // 4. 区間が無くなった (後から消した): 覚えておいた時刻で、いちばん近い行 (50 行目) へ跳ぶ
            if var transcript = job.transcript {
                let original = transcript
                transcript.segments.removeAll { $0.id == target.id }
                job.transcript = transcript
                await settle()
                _ = await scroll(to: segments.first?.id, .top, for: "outline jump to a removed line")
                UILoadHooks.lastListJump = nil
                UILoadHooks.listJumpTries = 0
                UILoadHooks.listJumpTurns = 0
                UILoadHooks.listJumpHookSawAt = nil
                UILoadHooks.listJumpArrivalSawAt = nil
                model.jumpToOutlineLine(in: job, segmentID: chapter.start, time: chapter.time)
                await settle()
                let near = segments[49]
                let nearArrival = await waitForJumpArrival(near.id, rows: segments)
                step("a chapter whose line was removed jumps to the nearest line",
                     UILoadHooks.lastListJump == near.id && nearArrival.shown,
                     "jumped to line 50 \(UILoadHooks.lastListJump == near.id), " + nearArrival.detail)
                job.transcript = original
                await settle()
            }
        } else {
            step("clicking a chapter title shows its line", false, "no summary")
        }

        // 5. LLM が失敗する: 要約は前のまま、知らせが出る
        let previous = job.outline
        standIn.configure(fail: true)
        model.summarize(job)
        let failedFinished = await waitForPostTasks(job)
        let failNote = L("Could not summarize: %@", LLMError.decodeFailed(-1).localizedDescription)
        step("the LLM fails: the previous summary is kept and a notice is shown",
             failedFinished && job.outline == previous && job.postNote == failNote,
             "finished \(failedFinished), summary kept \(job.outline == previous), notice \"\(job.postNote ?? "none")\"")

        // 6. 中止: 答えの手前で待たせ、中止してから答えさせる。要約は前のまま
        standIn.configure(hold: true)
        model.summarize(job)
        var running = false
        for _ in 0..<100 {
            if job.postState.task == .summarize { running = true; break }
            await UILoadSelfTest.sleep(0.05)
        }
        model.cancelPost(job)
        standIn.release()
        let cancelFinished = await waitForPostTasks(job)
        let cancelNote = L("Making the summary was canceled. The previous summary is kept.")
        step("making the summary can be canceled",
             running && cancelFinished && job.outline == previous && job.postNote == cancelNote,
             "was running \(running), finished \(cancelFinished), summary kept \(job.outline == previous), "
                + "notice \"\(job.postNote ?? "none")\"")
        standIn.configure()

        // 7. 「コピー」: Markdown の文を、確認用の口に残す (利用者のクリップボードは変わらない)
        let pasteboardCount = NSPasteboard.general.changeCount
        UILoadHooks.lastCopiedOutline = nil
        model.copyOutline(of: job)
        let expectedCopy = job.outline?.markdown(title: job.name)
        step("copy makes the Markdown text and leaves the clipboard alone",
             expectedCopy != nil && UILoadHooks.lastCopiedOutline == expectedCopy
                && NSPasteboard.general.changeCount == pasteboardCount
                && (expectedCopy?.contains("## " + L("Chapters")) ?? false),
             "copied \(UILoadHooks.lastCopiedOutline?.count ?? 0) characters, clipboard changed "
                + "\(NSPasteboard.general.changeCount != pasteboardCount)")

        // 8. 絵 31 (ふつうの大きさのウインドウ。右の欄に要約だけ)
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 31: the summary pane")
            job.postNote = nil
            _ = await scroll(to: segments.first?.id, .top, for: "31")
            await settle()
            lines.append(shot("31-outline-pane", in: window, to: directory(screenshots)))
        }

        // 9. 大きい要約 (300 のチャプター、それぞれ要点 2 つ) を、行数の行の結果に入れても、メインが目安の内に空く
        // (要約の欄は LazyVStack で、見える所のあたりだけを作る)
        await bigOutlineStep(step: step)

        // 10. メモと要約を両方出し、ウインドウをいちばん狭く (横 880 pt)、欄をいちばん広く (520 pt) しても、一覧に 360 pt が残る
        if let window = MainWindow.all().first(where: { $0.isVisible }) {
            let wideFrame = window.frame
            model.showNotes = true
            model.showOutline = true
            model.notesWidth = AppModel.notesWidthRange.upperBound
            var frame = wideFrame
            frame.size.width = Self.narrowWidth
            window.setFrame(frame, display: true)
            await settle()
            let list = UILoadHooks.listColumnWidth
            let side = UILoadHooks.sidePaneWidth
            step("both panes in the narrowest window leave the list its width",
                 list >= NotesSidebar.listMinWidth - 0.5 && side > 0 && window.frame.width <= Self.narrowWidth + 1,
                 "list \(Int(list.rounded())) pt (at least \(Int(NotesSidebar.listMinWidth))), right pane \(Int(side.rounded())) pt, "
                    + "window \(Int(window.frame.width.rounded())) pt (asked \(Int(Self.narrowWidth)))")
            window.setFrame(wideFrame, display: true)
            await settle()
        } else {
            step("both panes in the narrowest window leave the list its width", false, "no visible main window")
        }
        return finishOutline(lines, failure: failure)
    }

    /// 300 のチャプター × 要点 2 つの要約を、行数の行の結果 (要約の欄を出して選んだ所) に入れ、メインが空くまでの時間を測る
    /// (目安は、結果を選ぶ 1 回と同じ selectMax)。終わりに要約を外す
    private func bigOutlineStep(step: (String, Bool, String) -> Void) async {
        let big = donePlain
        guard let rows = big.transcript?.segments, rows.count >= 600 else {
            step("a summary of 300 chapters stays light", false, "the large result has \(big.transcript?.segments.count ?? 0) rows")
            return
        }
        model.showNotes = false
        model.showOutline = true
        model.select(big)
        await settle()
        let per = rows.count / 300
        let chapters = (0..<300).map { k -> Outline.Chapter in
            let first = rows[k * per]
            let points = (1...2).map { n -> Outline.Point in
                let row = rows[min(rows.count - 1, k * per + n)]
                return Outline.Point(text: "要点 \(k + 1)-\(n): \(row.text.prefix(60))", source: row.id, time: row.start)
            }
            return Outline.Chapter(title: "チャプター \(k + 1)", start: first.id, time: first.start, points: points)
        }
        let outline = Outline(language: "ja", model: "確認用", date: Date(), summary: [], chapters: chapters)
        let listBefore = UILoadHooks.listBodies
        let rowsBefore = UILoadHooks.rowBodies
        let started = UILoadSelfTest.now()
        big.outline = outline
        let took = await UILoadSelfTest.untilIdle(since: started)
        await settle()
        let limit = UILoadSelfTest.Limits.selectMax
        step("a summary of 300 chapters stays light",
             took <= limit && UILoadHooks.listBodies == listBefore,
             "\(rows.count) rows, 300 chapters x 2 points, until idle \(String(format: "%.3f", took)) s (limit \(limit) s), "
                + "list bodies \(UILoadHooks.listBodies - listBefore), row bodies \(UILoadHooks.rowBodies - rowsBefore)")
        big.outline = nil
        await settle()
    }

    /// 絵の置き場 (無ければ作る。作れなくても、撮る時に失敗の行が出る)
    private func directory(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// 要約の写し (別の ID) を一時のライブラリに置き、ふだんの読み込みの道 (`loadLibrary` → `restore`) で読むと、要約が戻る。
    /// 終わりに、読んだ写しを一覧から外し、保存先を元のライブラリに戻す
    private func outlineReloadStep(job: Job, root: URL, step: (String, Bool, String) -> Void) async {
        let fm = FileManager.default
        let other = root.deletingLastPathComponent()
            .appendingPathComponent("kikimimi-ui-load-outline-library-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: other) }
        guard var copy = model.snapshot(of: job) else {
            step("a saved summary comes back when the library is read again", false, "no snapshot")
            return
        }
        let copyID = UUID()
        copy.id = copyID
        copy.title = "要約の読み直しの確認 (確認用)"
        let written = (try? LibraryStore(root: other).save(copy)) != nil
        model.useLibrary(at: other)
        model.loadLibrary()
        let end = Date().addingTimeInterval(10)
        while !model.jobs.contains(where: { $0.id == copyID }), Date() < end {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let restored = model.jobs.first { $0.id == copyID }
        step("a saved summary comes back when the library is read again",
             written && restored?.outline != nil && restored?.outline == job.outline,
             "written \(written), job \(restored == nil ? "missing" : "listed"), "
                + "summary \(restored?.outline.map { "\($0.chapters.count) chapters" } ?? "none")")
        if let restored {
            restored.onChange = nil
            model.jobs.removeAll { $0 === restored }
            if model.selectedJobID == copyID { model.select(job) }
        }
        model.useLibrary(at: root)
    }

    private func finishOutline(_ lines: [String], failure: String?) -> (lines: [String], failed: Bool) {
        (lines + [failure.map { "OUTLINE CHECK FAILED: \($0)" } ?? "OUTLINE CHECK OK"], failure != nil)
    }

    /// 監査・翻訳・要約の仕事が終わるまで待つ (20 秒まで)
    private func waitForPostTasks(_ job: Job) async -> Bool {
        for _ in 0..<400 {
            if job.postQueue.isEmpty && job.postState == .idle { return true }
            await UILoadSelfTest.sleep(0.05)
        }
        return false
    }

    /// 確認用の結果の行 (60 行。研修の説明。3 秒ずつ)
    static let outlineLines: [String] = {
        let topics = [
            ["皆さん、入社おめでとうございます。", "今日から二週間、新入社員の研修を行います。", "はじめに、研修の流れを説明します。",
             "午前は講義、午後は実習です。", "毎朝九時に、この部屋に集まってください。"],
            ["次に、会社の概要です。", "当社は、一九七五年に大阪で生まれました。", "社員は、およそ八百人です。",
             "病院で使う医療用の機械を作っています。", "主な製品は、血圧計と心電計です。"],
            ["続いて、工場の見学です。", "見学は、明日の午前九時からです。", "工場に入る前に、白衣と帽子を身に着けます。",
             "工場の中では、走らないでください。", "写真の撮影は、禁止されています。"],
            ["最後に、勤務のルールです。", "勤務時間は、午前九時から午後六時までです。", "休みは、三日前までに申し出てください。",
             "必要な書類は、今週中に提出してください。", "分からないことは、遠慮なく先輩に聞いてください。"]
        ]
        // 話題ごとの行の数: 20・20・10・10 (まとまりは 20 行ずつ 3 つ。LLM の代わりは、まとまりを半分ずつの 2 つの話題にする)
        var lines: [String] = []
        for (sentences, count) in zip(topics, [20, 20, 10, 10]) {
            for i in 0..<count { lines.append(sentences[i % sentences.count]) }
        }
        return lines
    }()

    /// 確認用の、終わった結果 (日本語の 60 行) を作って、モデルに入れる (確認用のライブラリに保存される)
    private func makeOutlineJob() -> Job {
        let name = "要約の確認 (確認用)"
        let job = Job(name: name, url: nil)
        let segments = Self.outlineLines.enumerated().map {
            TranscriptSegment(start: Double($0.offset) * 3, end: Double($0.offset) * 3 + 3, text: $0.element)
        }
        job.transcript = Transcript(sourceName: name, segments: segments, language: "ja",
                                    duration: Double(segments.count) * 3, elapsed: 1)
        job.status = .done
        job.progress = 1
        job.message = "完了"
        model.adopt(job, at: model.jobs.count)
        return job
    }
}

/// 要約の確認の、LLM の代わり。話題の問い (指示文が「You make an outline」) には、行の数 n から決まった答え
/// (1 行目と n/2+1 行目で始まる 2 つの話題。要点は、その行の文) を、全体の要点の問いには、話題 1・2・3 から 1 文ずつを返す。
/// fail の時は llama.cpp の失敗 (`LLMError.decodeFailed(-1)`) を投げる。hold の時は、答えの手前で release() まで待つ (10 秒まで)
final class OutlineStandIn: TextGenerating, @unchecked Sendable {
    private let lock = NSLock()
    private var fail = false
    private var gate: DispatchSemaphore?
    private var count = 0
    private var topicCount = 0
    private static let titles = ["研修の流れ", "会社の概要", "工場の見学", "勤務のルール", "まとめ", "そのほか"]

    /// これまでに答えた回数 (失敗を投げた回は数えない)
    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func configure(fail: Bool = false, hold: Bool = false) {
        lock.lock()
        self.fail = fail
        gate = hold ? DispatchSemaphore(value: 0) : nil
        lock.unlock()
    }

    func release() {
        lock.lock()
        let waiting = gate
        gate = nil
        lock.unlock()
        waiting?.signal()
    }

    var contextLength: Int { 8192 }

    func tokenCount(_ text: String) -> Int { text.utf8.count / 3 + 1 }

    func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String {
        lock.lock()
        let waiting = gate
        lock.unlock()
        if let waiting { _ = waiting.wait(timeout: .now() + 10) }
        lock.lock()
        if fail {
            lock.unlock()
            throw LLMError.decodeFailed(-1)
        }
        count += 1
        let isTopic = prompt.system.hasPrefix("You make an outline")
        let first = topicCount
        if isTopic { topicCount += 2 }
        lock.unlock()
        if isTopic, let range = prompt.user.range(of: "Lines:\n") {
            let lines = prompt.user[range.upperBound...].split(separator: "\n").compactMap { line -> String? in
                guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { return nil }
                return line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
            }
            let n = lines.count
            guard n >= 4 else { return "[1] \(Self.titles[first % Self.titles.count])\n- \(lines.first ?? "要点です") [1]\nEND\n" }
            let second = n / 2 + 1
            func point(_ k: Int) -> String { "- \(String(lines[k - 1].prefix(40)).replacingOccurrences(of: "[", with: "(")) [\(k)]\n" }
            return "[1] \(Self.titles[first % Self.titles.count])\n" + point(2)
                + "[\(second)] \(Self.titles[(first + 1) % Self.titles.count])\n" + point(second + 1) + point(n)
                + "END\n"
        }
        if prompt.system.hasPrefix("You write the main points") {
            let topics = prompt.user.split(separator: "\n").filter { $0.hasPrefix("[") }.count
            return (1...max(1, min(3, topics))).map { "- \(Self.titles[($0 - 1) % Self.titles.count])について説明しました [\($0)]\n" }
                .joined() + "END\n"
        }
        return "END\n"
    }
}
