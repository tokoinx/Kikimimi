// 議事録の確認 (MINUTES CHECK) と絵 39・40: アプリの議事録の道 (AppModel.makeMinutes → runPost(.minutes) → MinutesMaker.make) を、
// LLM の代わり (問いを見分けて、決まった答えを返す生成器) で、最後まで通す。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 行数の行の結果で会議の型を作る (まとまりごとの呼び出し・区切りごとの項目・12 を超えた区切りだけまとめ直し) →
    /// 作っても一覧の body が走らない → 保存と読み直し → 時刻を押すと行が見える → 型を変えて作り直すと置き換わる →
    /// 中止と失敗で前の議事録が残り、知らせが出る → 項目の無い区切りは「(なし)」→ 切り替え 3 つで、要約と質問の欄がそのまま →
    /// 書き出し (.md・.docx) とコピーの中身、を見る。本物の設定・ライブラリ・クリップボードには書かない
    /// (選び・欄・議事録は終わりに戻す。書き出しは一時の場所)。`screenshots` があれば、絵 40 (作る前の欄) と絵 39 (会議の型) を残す。
    /// 出力の行と、失敗したかを返す
    func minutesCheck(root: URL, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("minutes check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("MINUTES: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let standIn = MinutesStandIn()
        model.llm.selfTestGenerator = standIn
        let big = donePlain
        let showOutlineBefore = model.showOutline
        let showNotesBefore = model.showNotes
        let tabBefore = model.sidePaneTab
        let selectedBefore = model.selectedJob
        let minutesBefore = big.minutes
        let templateBefore = big.minutesTemplate
        let noteBefore = big.postNote
        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-ui-load-minutes-\(UUID().uuidString)", isDirectory: true)
        defer {
            model.cancelPost(big)
            standIn.release()
            model.llm.selfTestGenerator = nil
            UILoadHooks.minutesExportDirectory = nil
            UILoadHooks.lastCopiedMinutes = nil
            try? FileManager.default.removeItem(at: exportDirectory)
            big.minutes = minutesBefore
            big.minutesTemplate = templateBefore
            big.postNote = noteBefore
            if model.showOutline != showOutlineBefore { model.showOutline = showOutlineBefore }
            if model.showNotes != showNotesBefore { model.showNotes = showNotesBefore }
            if model.sidePaneTab != tabBefore { model.sidePaneTab = tabBefore }
            model.select(selectedBefore)
            model.flushLibrary()
        }
        guard let segments = big.transcript?.segments, segments.count >= 600 else {
            step("make minutes of the large result", false, "the large result has \(big.transcript?.segments.count ?? 0) rows")
            return finishMinutes(lines, failure: failure)
        }
        player.stopLine()
        if model.showNotes { model.showNotes = false }
        if !model.showOutline { model.showOutline = true }
        big.minutes = nil
        big.minutesTemplate = .meeting
        model.sidePaneTab = .minutes
        model.select(big)
        await settle()
        // まとまりの分け方は、MinutesMaker と同じ式 (TranscriptQA と同じ) で前もって求める
        let texts = segments.map { $0.text.trimmingCharacters(in: .whitespaces) }
        let chunks = LLMChunker.chunks(Array(texts.indices), cost: { standIn.tokenCount(texts[$0]) + 4 },
                                       maxLines: TranscriptQA.maxLinesPerChunk, maxCost: TranscriptQA.maxTokensPerChunk)

        // 絵 40: 作る前の欄 (型の選びと「議事録を作る」)
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 40: the minutes pane before making")
            _ = await scroll(to: segments.first?.id, .top, for: "40")
            await settle()
            lines.append(shot("40-minutes-empty", in: window, to: directory(minutesShots: screenshots)))
        }

        // 1. 会議の型を作る。代わりの LLM は、まとまりごとに C (話し合ったこと) を 1 つ、1 つ目のまとまりで A (決まったこと) を 1 つ、
        // 3 つ目までのまとまりで B (宿題) を 1 つずつ返し、D (決まらなかったこと) は返さない。
        // C はまとまりの数だけ集まるので、12 を超えた時だけ、まとめ直しを 1 度聞く (答えは 2 つ)。
        // 先に、比べる物として、進み具合の帯だけを出して消した時の、行の body の数を数える (要約の確認と同じ)
        let barRowsBefore = UILoadHooks.rowBodies
        let barListsBefore = UILoadHooks.listBodies
        // 帯は、待ち → 動いている (進みの棒なし) → 進みの棒つき → 消える、と高さが変わる。その順に出して消す
        big.postQueue = [.minutes]
        await settle()
        big.postQueue = []
        big.postState = .running(.minutes, message: L("Making minutes…"), progress: nil)
        await settle()
        big.postState = .running(.minutes, message: L("Making minutes %1$d/%2$d", 1, 2), progress: 0.5)
        await settle()
        big.postState = .idle
        await settle()
        let barRows = UILoadHooks.rowBodies - barRowsBefore
        let barLists = UILoadHooks.listBodies - barListsBefore
        let listBefore = UILoadHooks.listBodies
        let rowsBefore = UILoadHooks.rowBodies
        standIn.configure()
        model.makeMinutes(big, template: .meeting)
        let finished = await waitForMinutes(big)
        await settle()
        let made = big.minutes
        let over = chunks.count > Minutes.maxItemsPerSection
        let counts = made.map { m in m.template.sections.map { m.items(for: $0.key).count } } ?? []
        let expectedCounts = [1, min(3, chunks.count), over ? 2 : chunks.count, 0]
        step("make meeting minutes of the \(segments.count)-row result through the model",
             finished && made?.template == .meeting && counts == expectedCounts
                && standIn.chunkCalls == chunks.count && standIn.combineCalls == (over ? 1 : 0)
                && made?.items(for: "decisions").first?.sources.first?.id == segments[chunks[0][0]].id
                && big.postNote == nil,
             "finished \(finished), template \(made?.template.rawValue ?? "none"), items \(counts) (expected \(expectedCounts)), "
                + "chunk calls \(standIn.chunkCalls) (expected \(chunks.count)), combining calls \(standIn.combineCalls) "
                + "(expected \(over ? 1 : 0)), notice \(big.postNote ?? "none")")
        // 帯だけの数に、ゆとりを 2 つ足す (8000 行では、帯の数 4 に対して 6 だった)。まとまりごとに動けば、まとまりの数
        // (3000 行で 59、8000 行で 157) だけ増えるので、ゆとりがあっても見分けられる
        let listSlack = 2
        step("making minutes does not run the list body",
             UILoadHooks.listBodies - listBefore <= barLists + listSlack && UILoadHooks.rowBodies - rowsBefore <= barRows,
             "list bodies \(UILoadHooks.listBodies - listBefore), row bodies \(UILoadHooks.rowBodies - rowsBefore) "
                + "(at most \(barLists + listSlack) and \(barRows), as when only the progress bar goes through its states, "
                + "plus \(listSlack); not per chunk: \(chunks.count) chunks)")
        // 議事録の中身だけが変わった時: 一覧の body も、行の body も動かない
        if var changed = made, !changed.sections.isEmpty {
            let listBeforeChange = UILoadHooks.listBodies
            let rowsBeforeChange = UILoadHooks.rowBodies
            changed.sections[0].items.append(TranscriptAnswer.Point(text: "足した項目", sources: []))
            big.minutes = changed
            await settle()
            step("new minutes do not run the list body",
                 UILoadHooks.listBodies == listBeforeChange && UILoadHooks.rowBodies == rowsBeforeChange,
                 "list bodies \(UILoadHooks.listBodies - listBeforeChange), row bodies \(UILoadHooks.rowBodies - rowsBeforeChange) "
                    + "(expected 0, 0)")
            big.minutes = made
            await settle()
        }

        // 絵 39: 会議の型 (区切り 4 つ。決まらなかったことは「(なし)」)
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 39: meeting minutes")
            _ = await scroll(to: segments.first?.id, .top, for: "39")
            await settle()
            lines.append(shot("39-minutes-meeting", in: window, to: directory(minutesShots: screenshots)))
        }

        // 2. 保存: 結果と一緒に document.json に書かれ、読み直すと同じ。写し (別の ID) を、ふだんの読み込みの道で読むと、議事録が戻る
        model.flushLibrary()
        let saved = LibraryStore(root: root).load(id: big.id)?.minutes
        step("the minutes are saved with the result", saved != nil && saved == big.minutes,
             "read back \(saved.map { "\($0.itemCount) items" } ?? "none")")
        await minutesReloadStep(job: big, root: root, step: step)

        // 3. 時刻を押す (宿題の最後の項目 = 3 つ目のまとまりの始めの行): 一覧の始めから、その行が見える所まで跳ぶ
        if let source = made?.items(for: "actions").last?.sources.first, let target = segments.first(where: { $0.id == source.id }),
           target.id != segments.first?.id {
            _ = await scroll(to: segments.first?.id, .top, for: "minutes jump")
            let shownBefore = UILoadHooks.shownRows.contains(target.id)
            UILoadHooks.lastListJump = nil
            UILoadHooks.listJumpTries = 0
            UILoadHooks.listJumpTurns = 0
            UILoadHooks.listJumpHookSawAt = nil
            UILoadHooks.listJumpArrivalSawAt = nil
            model.jumpToMinutesSource(in: big, source: source)
            await settle()
            let arrival = await waitForJumpArrival(target.id, rows: segments)
            step("pressing a time shows its line",
                 !shownBefore && UILoadHooks.lastListJump == target.id && arrival.shown && model.selectedJob === big,
                 "line shown before \(shownBefore), jumped \(UILoadHooks.lastListJump == target.id), " + arrival.detail)
        } else {
            step("pressing a time shows its line", false, "no source past the first line")
        }

        // 4. 項目の無い区切りは「(なし)」(書き出しの文と、欄)
        let markdownNow = big.minutes?.markdown(title: big.name) ?? ""
        step("a section with no items shows (none)",
             big.minutes?.items(for: "open").isEmpty == true
                && markdownNow.contains("## " + L("Open questions") + "\n" + L("(none)")),
             "open questions \(big.minutes?.items(for: "open").count ?? -1) items, markdown has (none) "
                + "\(markdownNow.contains("## " + L("Open questions") + "\n" + L("(none)")))")

        // 5. 型を変えて作り直す (インタビュー): 前の議事録と置き換わる
        let meeting = big.minutes
        standIn.configure()
        model.makeMinutes(big, template: .interview)
        let remade = await waitForMinutes(big)
        step("making again with another type replaces the minutes",
             remade && big.minutes?.template == .interview && big.minutes != meeting
                && big.minutes?.sections.map(\.key) == MinutesTemplate.interview.sections.map(\.key)
                && big.minutesTemplate == .interview && big.postNote == nil,
             "finished \(remade), template \(big.minutes?.template.rawValue ?? "none"), "
                + "sections \(big.minutes?.sections.map(\.key) ?? [])")

        // 6. LLM が失敗する: 議事録は前のまま、知らせが出る
        let previous = big.minutes
        standIn.configure(fail: true)
        model.makeMinutes(big, template: .meeting)
        let failedFinished = await waitForMinutes(big)
        let failNote = L("Could not make minutes: %@", LLMError.decodeFailed(-1).localizedDescription)
        step("the LLM fails: the previous minutes are kept and a notice is shown",
             failedFinished && big.minutes == previous && big.postNote == failNote,
             "finished \(failedFinished), minutes kept \(big.minutes == previous), notice \"\(big.postNote ?? "none")\"")

        // 7. 中止: 答えの手前で待たせ、中止してから答えさせる。議事録は前のまま
        standIn.configure(hold: true)
        model.makeMinutes(big, template: .lecture)
        var running = false
        for _ in 0..<100 {
            if big.postState.task == .minutes { running = true; break }
            await UILoadSelfTest.sleep(0.05)
        }
        model.cancelPost(big)
        standIn.release()
        let cancelFinished = await waitForMinutes(big)
        let cancelNote = L("Making the minutes was canceled. The previous minutes are kept.")
        step("making minutes can be canceled",
             running && cancelFinished && big.minutes == previous && big.postNote == cancelNote,
             "was running \(running), finished \(cancelFinished), minutes kept \(big.minutes == previous), "
                + "notice \"\(big.postNote ?? "none")\"")
        standIn.configure()

        // 8. 「要約 | 質問 | 議事録」を切り替える: 要約・答え・議事録の中身は変わらず、一覧の body も動かない
        // 中止の知らせが出て帯が消えた後の描き直しが、切り替えの数に入らないよう、先に落ち着かせる (8000 行で入った)
        await settle()
        await settle()
        let outlineBefore = big.outline
        let answersBefore = big.answers
        let minutesNow = big.minutes
        let listBeforeTab = UILoadHooks.listBodies
        let rowsBeforeTab = UILoadHooks.rowBodies
        for tab in [SidePaneTab.summary, .questions, .minutes, .summary, .minutes] {
            model.sidePaneTab = tab
            await settle()
        }
        step("switching Summary | Questions | Minutes leaves the panes as they were",
             big.outline == outlineBefore && big.answers == answersBefore && big.minutes == minutesNow && model.showOutline
                && UILoadHooks.listBodies == listBeforeTab && UILoadHooks.rowBodies == rowsBeforeTab,
             "summary kept \(big.outline == outlineBefore), answers kept \(big.answers == answersBefore), "
                + "minutes kept \(big.minutes == minutesNow), list bodies \(UILoadHooks.listBodies - listBeforeTab), "
                + "row bodies \(UILoadHooks.rowBodies - rowsBeforeTab) (expected 0, 0)")

        // 9. 書き出し (.md・.docx) とコピー: 中身は議事録の Markdown・Word と同じ。コピーは確認用の口に残す (クリップボードは変わらない)
        try? FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)
        UILoadHooks.minutesExportDirectory = exportDirectory
        model.exportMinutes(as: .markdown)
        model.exportMinutes(as: .docx)
        let mdURL = exportDirectory.appendingPathComponent(AppModel.minutesFileName(for: big, format: .markdown))
        let docxURL = exportDirectory.appendingPathComponent(AppModel.minutesFileName(for: big, format: .docx))
        let written = (try? String(contentsOf: mdURL, encoding: .utf8)) ?? ""
        let writtenDocx = (try? Data(contentsOf: docxURL)) ?? Data()
        let expectedMarkdown = big.minutes?.markdown(title: big.name) ?? "-"
        let expectedDocx = big.minutes?.docx(title: big.name) ?? Data()
        let pasteboardCount = NSPasteboard.general.changeCount
        UILoadHooks.lastCopiedMinutes = nil
        model.copyMinutes(of: big)
        step("the exported minutes are right",
             written == expectedMarkdown && written.hasPrefix("# " + big.name)
                && written.contains("## " + L("Who and background")) && mdURL.lastPathComponent.hasSuffix("-議事録.md")
                && !writtenDocx.isEmpty && writtenDocx == expectedDocx
                && UILoadHooks.lastCopiedMinutes == expectedMarkdown && NSPasteboard.general.changeCount == pasteboardCount,
             "markdown \(written.count) characters (expected \(expectedMarkdown.count)), docx \(writtenDocx.count) bytes "
                + "(expected \(expectedDocx.count)), copied \(UILoadHooks.lastCopiedMinutes?.count ?? 0), "
                + "clipboard changed \(NSPasteboard.general.changeCount != pasteboardCount)")
        return finishMinutes(lines, failure: failure)
    }

    /// 議事録の写し (別の ID) を一時のライブラリに置き、ふだんの読み込みの道 (`loadLibrary` → `restore`) で読むと、議事録が戻る。
    /// 終わりに、読んだ写しを一覧から外し、保存先を元のライブラリに戻す
    private func minutesReloadStep(job: Job, root: URL, step: (String, Bool, String) -> Void) async {
        let fm = FileManager.default
        let other = root.deletingLastPathComponent()
            .appendingPathComponent("kikimimi-ui-load-minutes-library-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: other) }
        guard var copy = model.snapshot(of: job) else {
            step("saved minutes come back when the library is read again", false, "no snapshot")
            return
        }
        let copyID = UUID()
        copy.id = copyID
        copy.title = "議事録の読み直しの確認 (確認用)"
        let written = (try? LibraryStore(root: other).save(copy)) != nil
        model.useLibrary(at: other)
        model.loadLibrary()
        let end = Date().addingTimeInterval(10)
        while !model.jobs.contains(where: { $0.id == copyID }), Date() < end {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let restored = model.jobs.first { $0.id == copyID }
        step("saved minutes come back when the library is read again",
             written && restored?.minutes != nil && restored?.minutes == job.minutes
                && restored?.minutesTemplate == job.minutes?.template && restored?.hasMinutes == true,
             "written \(written), job \(restored == nil ? "missing" : "listed"), "
                + "minutes \(restored?.minutes.map { "\($0.itemCount) items" } ?? "none")")
        if let restored {
            restored.onChange = nil
            model.jobs.removeAll { $0 === restored }
            if model.selectedJobID == copyID { model.select(job) }
        }
        model.useLibrary(at: root)
    }

    /// 議事録の仕事が終わるまで待つ (20 秒まで)
    private func waitForMinutes(_ job: Job) async -> Bool {
        for _ in 0..<400 {
            if job.postQueue.isEmpty && job.postState == .idle { return true }
            await UILoadSelfTest.sleep(0.05)
        }
        return false
    }

    private func directory(minutesShots url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func finishMinutes(_ lines: [String], failure: String?) -> (lines: [String], failed: Bool) {
        (lines + [failure.map { "MINUTES CHECK FAILED: \($0)" } ?? "MINUTES CHECK OK"], failure != nil)
    }
}

/// 議事録の確認の、LLM の代わり。まとまりの問い (指示文が「You take the minutes of a」) には、configure の後の k 番目
/// (0 始まり) のまとまりに、C (2 つ目の区切り) を 1 つ、k が 0 なら A を 1 つ、k が 3 未満なら B を 1 つ返す (根拠は、まとまりの 1 行目)。
/// まとめ直しの問い (「Notes:」で始まる) には、メモ 1・2 をまとめた項目と、最後のメモの項目を返す。
/// fail の時は llama.cpp の失敗 (`LLMError.decodeFailed(-1)`) を投げる。hold の時は、答えの手前で release() まで待つ (10 秒まで)
final class MinutesStandIn: TextGenerating, @unchecked Sendable {
    private let lock = NSLock()
    private var fail = false
    private var gate: DispatchSemaphore?
    private var chunks = 0
    private var combines = 0

    /// configure の後に答えた、まとまりの問いの数と、まとめ直しの問いの数 (失敗を投げた回は数えない)
    var chunkCalls: Int { lock.lock(); defer { lock.unlock() }; return chunks }
    var combineCalls: Int { lock.lock(); defer { lock.unlock() }; return combines }

    func configure(fail: Bool = false, hold: Bool = false) {
        lock.lock()
        self.fail = fail
        gate = hold ? DispatchSemaphore(value: 0) : nil
        chunks = 0
        combines = 0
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
        defer { lock.unlock() }
        if fail { throw LLMError.decodeFailed(-1) }
        if prompt.user.hasPrefix("Notes:\n") {
            combines += 1
            let count = prompt.user.split(separator: "\n").filter { $0.hasPrefix("[") }.count
            return "- 話し合ったことのまとめ 1 [1, 2]\n- 話し合ったことのまとめ 2 [\(max(1, count))]\nEND\n"
        }
        guard prompt.system.hasPrefix("You take the minutes of a") else { return "END\n" }
        let k = chunks
        chunks += 1
        var out = ""
        if k == 0 { out += "A- 決まったこと \(k + 1) [1]\n" }
        if k < 3 { out += "B- 宿題 \(k + 1) [1]\n" }
        out += "C- 話し合ったこと \(k + 1) [1]\n"
        return out + "END\n"
    }
}
