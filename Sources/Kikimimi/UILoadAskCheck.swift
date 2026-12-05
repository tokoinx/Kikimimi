// 文字起こしへの質問の確認 (ASK CHECK) と絵 36・37: アプリの質問の道 (AppModel.ask → LLMService.runInteractiveText →
// TranscriptQA.ask) を、LLM の代わり (問いを見分けて、決まった答えを返す生成器) で、最後まで通す。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 行数の行の結果に質問する (まとまりが複数で、まとめを 1 度聞く) → 保存され、読み直すと戻る → 時刻を押すと、その行が一覧に見える →
    /// 答えの無い質問は「書かれていない」→ 途中で止めると前の答えのまま → 失敗すると欄に知らせ → 答えを消せる →
    /// 31 個目で古い物が消える → 「要約 | 質問」を切り替えても要約の欄はそのまま → 書き出しの Markdown、を見る。
    /// 本物の設定・ライブラリ・クリップボードには書かない (選び・欄・答えは終わりに戻す。書き出しは一時の場所)。
    /// `screenshots` があれば、絵 36 (答え 2 つ) と絵 37 (見つからなかった答え) を残す。出力の行と、失敗したかを返す
    func askCheck(root: URL, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("ask check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("ASK: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let standIn = AskStandIn()
        model.llm.selfTestGenerator = standIn
        let big = donePlain
        let showOutlineBefore = model.showOutline
        let showNotesBefore = model.showNotes
        let tabBefore = model.sidePaneTab
        let selectedBefore = model.selectedJob
        let answersBefore = big.answers
        let exportURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-ui-load-answers-\(UUID().uuidString).md")
        defer {
            model.cancelAsk()
            model.llm.selfTestGenerator = nil
            UILoadHooks.answersExportURL = nil
            UILoadHooks.lastCopiedAnswer = nil
            try? FileManager.default.removeItem(at: exportURL)
            big.answers = answersBefore
            model.askState.draft = ""
            if model.showOutline != showOutlineBefore { model.showOutline = showOutlineBefore }
            if model.showNotes != showNotesBefore { model.showNotes = showNotesBefore }
            if model.sidePaneTab != tabBefore { model.sidePaneTab = tabBefore }
            model.select(selectedBefore)
            model.flushLibrary()
        }
        guard let segments = big.transcript?.segments, segments.count >= 600 else {
            step("ask about the large result", false, "the large result has \(big.transcript?.segments.count ?? 0) rows")
            return finishAsk(lines, failure: failure)
        }
        player.stopLine()
        if model.showNotes { model.showNotes = false }
        if !model.showOutline { model.showOutline = true }
        model.sidePaneTab = .questions
        model.select(big)
        await settle()
        // まとまりの分け方は、TranscriptQA と同じ式で前もって求める (行の文は 1 行で、どの行にも字が在る)
        let texts = segments.map { $0.text.trimmingCharacters(in: .whitespaces) }
        let chunks = LLMChunker.chunks(Array(texts.indices), cost: { standIn.tokenCount(texts[$0]) + 4 },
                                       maxLines: TranscriptQA.maxLinesPerChunk, maxCost: TranscriptQA.maxTokensPerChunk)

        // 1. 行数の行の結果に質問する: まとまりごとに 1 つずつメモ → 7 つ以上なので、まとめを 1 度聞く。
        // 答えの要点の根拠は、メモ 1・2 (1・2 つ目のまとまりの始めの行) と、メモ 3 (3 つ目のまとまりの始めの行)。
        // 質問している間、一覧の body は動かない (答え・進み具合を見るのは質問の欄だけ)
        let listBefore = UILoadHooks.listBodies
        let rowsBefore = UILoadHooks.rowBodies
        let first = await askAndWait("この録音では、何について話していますか?", in: big)
        let made = big.answers.last
        let expected: [[UUID]] = chunks.count >= 3 ? [[segments[chunks[0][0]].id, segments[chunks[1][0]].id], [segments[chunks[2][0]].id]] : []
        step("ask about the \(segments.count)-row result through the model",
             first && big.answers.count == answersBefore.count + 1 && made?.points.count == 2
                && made?.points.map { $0.sources.map(\.id) } == expected
                && standIn.chunkCalls == chunks.count && standIn.combineCalls == 1 && model.askState.error(for: big) == nil
                && !model.askState.isRunning,
             "finished \(first), answers \(big.answers.count), points \(made?.points.count ?? 0) (expected 2), "
                + "chunk calls \(standIn.chunkCalls) (expected \(chunks.count)), combining calls \(standIn.combineCalls) (expected 1), "
                + "error \(model.askState.error(for: big) ?? "none")")
        step("asking does not run the list body",
             UILoadHooks.listBodies == listBefore && UILoadHooks.rowBodies == rowsBefore,
             "list bodies \(UILoadHooks.listBodies - listBefore), row bodies \(UILoadHooks.rowBodies - rowsBefore) (expected 0, 0)")

        // 2. 保存: 結果の写し (別の ID) を一時のライブラリに置き、ふだんの読み込みの道で読むと、答えが戻っている
        await askReloadStep(job: big, root: root, step: step)

        // 3. 時刻を押す (2 つ目の要点 = 3 つ目のまとまりの始めの行): 一覧の始めから、その行が見える所まで跳ぶ
        if let source = made?.points.last?.sources.first, let target = segments.first(where: { $0.id == source.id }) {
            _ = await scroll(to: segments.first?.id, .top, for: "ask jump")
            let shownBefore = UILoadHooks.shownRows.contains(target.id)
            UILoadHooks.lastListJump = nil
            UILoadHooks.listJumpTries = 0
            UILoadHooks.listJumpTurns = 0
            UILoadHooks.listJumpHookSawAt = nil
            UILoadHooks.listJumpArrivalSawAt = nil
            model.jumpToAnswerSource(in: big, source: source)
            await settle()
            let arrival = await waitForJumpArrival(target.id, rows: segments)
            step("pressing a time shows its line",
                 !shownBefore && UILoadHooks.lastListJump == target.id && arrival.shown && model.selectedJob === big,
                 "line shown before \(shownBefore), jumped \(UILoadHooks.lastListJump == target.id), " + arrival.detail)
        } else {
            step("pressing a time shows its line", false, "no source")
        }

        // 絵 36: 答え 2 つ (もう 1 つ聞く)
        _ = await askAndWait("工場の見学について、何と言っていますか?", in: big)
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 36: two answers")
            _ = await scroll(to: segments.first?.id, .top, for: "36")
            await settle()
            lines.append(shot("36-ask-answer", in: window, to: directory(askShots: screenshots)))
        }

        // 4. 答えの無い質問 (どのまとまりも NONE): まとめを聞かずに「書かれていない」の答え
        let combineBefore = standIn.combineCalls
        let countBefore = big.answers.count
        let none = await askAndWait("社長の名前は何ですか? (\(AskStandIn.noneMarker))", in: big)
        step("a question with no answer says the transcript does not say",
             none && big.answers.count == countBefore + 1 && big.answers.last?.isNotFound == true
                && standIn.combineCalls == combineBefore,
             "finished \(none), answers \(big.answers.count) (had \(countBefore)), not found \(big.answers.last?.isNotFound ?? false), "
                + "combining calls \(standIn.combineCalls - combineBefore) (expected 0)")
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 37: not found")
            await settle()
            lines.append(shot("37-ask-not-found", in: window, to: directory(askShots: screenshots)))
        }

        // 5. 要点が 1 つも見つからないうちに「止める」(1 つ目のまとまりの答えの手前で待たせる): 何も残さず、知らせも出ない
        let kept = big.answers
        standIn.configure(holdAtCall: 1)
        model.ask("止める質問", in: big)
        var running = false
        for _ in 0..<100 {
            if model.askState.isRunning && standIn.isHolding { running = true; break }
            await UILoadSelfTest.sleep(0.05)
        }
        model.stopAsk()
        standIn.release()
        await model.waitForAsk()
        await settle()
        step("stopping before any point is found keeps the previous answers",
             running && big.answers == kept && !model.askState.isRunning && model.askState.error(for: big) == nil,
             "was running \(running), answers kept \(big.answers == kept), still running \(model.askState.isRunning), "
                + "error \(model.askState.error(for: big) ?? "none")")
        standIn.configure()

        // 5b. 長い録音の待ち時間の手当て (確認用の 360 行の結果。質問の言葉は 301 行目だけに在る):
        // 質問の言葉の在るまとまりを先に読む → 途中の要点が欄の状態に届き、その時も一覧の body は動かない (絵 38) →
        // 要点が見つかった後の「止める」で、途中の答え (partial・読まなかった行の数) が残り、読み直しても同じ
        UILoadHooks.askShotLine = nil
        await earlyAnswerSteps(standIn: standIn, root: root, screenshots: screenshots, step: step)
        if let line = UILoadHooks.askShotLine { lines.append(line) }
        UILoadHooks.askShotLine = nil
        model.select(big)
        await settle()

        // 6. LLM が失敗する: 答えは前のまま、欄に知らせが出る (次の質問で消える)
        standIn.configure(fail: true)
        let failed = await askAndWait("失敗する質問", in: big)
        let failNote = L("Could not answer: %@", LLMError.decodeFailed(-1).localizedDescription)
        step("a failure shows a notice in the pane",
             failed && big.answers == kept && model.askState.error(for: big) == failNote,
             "finished \(failed), answers kept \(big.answers == kept), notice \"\(model.askState.error(for: big) ?? "none")\"")
        standIn.configure()
        _ = await askAndWait("知らせが消える質問 (\(AskStandIn.noneMarker))", in: big)
        let cleared = model.askState.error(for: big) == nil
        if !cleared { step("the next question clears the notice", false, "notice still shown") }

        // 7. 答えを消す
        if let oldest = big.answers.first {
            let count = big.answers.count
            model.deleteAnswer(oldest.id, in: big)
            await settle()
            step("an answer can be deleted",
                 big.answers.count == count - 1 && !big.answers.contains { $0.id == oldest.id },
                 "answers \(big.answers.count) (had \(count))")
        } else {
            step("an answer can be deleted", false, "no answers")
        }

        // 8. 31 個目: 30 まで埋めてから、もう 1 つ聞く → いちばん古い物が消え、新しい物が終わりに入る
        while big.answers.count < TranscriptAnswer.maxAnswers {
            model.appendAnswer(TranscriptAnswer(question: "埋める質問 \(big.answers.count + 1)", points: [], model: "確認用",
                                                date: Date()), to: big)
        }
        let oldestID = big.answers.first?.id
        let full = await askAndWait("31 個目の質問 (\(AskStandIn.noneMarker))", in: big)
        step("the 31st answer drops the oldest",
             full && big.answers.count == TranscriptAnswer.maxAnswers && !big.answers.contains { $0.id == oldestID }
                && big.answers.last?.question.hasPrefix("31 個目の質問") == true,
             "finished \(full), answers \(big.answers.count), oldest gone \(!big.answers.contains { $0.id == oldestID })")

        // 9. 「要約 | 質問」を切り替える: 要約の中身・欄の出し入れは変わらず、一覧の body も動かない
        let outlineBefore = big.outline
        let listBeforeTab = UILoadHooks.listBodies
        let rowsBeforeTab = UILoadHooks.rowBodies
        // 落ちた時の訳を見るため: 一覧の欄の大きさが変わった回数と、行にマウスが載った・出た回数
        let resizesBeforeTab = UILoadHooks.listColumnResizes
        let sizeBeforeTab = (UILoadHooks.listColumnWidth, UILoadHooks.listColumnHeight)
        let hoversBeforeTab = UILoadHooks.rowHoverChanges
        let controlsBeforeTab = (UILoadHooks.controlsResizes, UILoadHooks.controlsHeight)
        model.sidePaneTab = .summary
        await settle()
        model.sidePaneTab = .questions
        await settle()
        model.sidePaneTab = .summary
        await settle()
        step("switching Summary | Questions leaves the summary pane as it was",
             big.outline == outlineBefore && model.showOutline && model.sidePaneTab == .summary
                && UILoadHooks.listBodies == listBeforeTab && UILoadHooks.rowBodies == rowsBeforeTab,
             "summary kept \(big.outline == outlineBefore), list bodies \(UILoadHooks.listBodies - listBeforeTab), "
                + "row bodies \(UILoadHooks.rowBodies - rowsBeforeTab) (expected 0, 0); list column resized "
                + "\(UILoadHooks.listColumnResizes - resizesBeforeTab) times (\(Int(sizeBeforeTab.0))x\(Int(sizeBeforeTab.1)) -> "
                + "\(Int(UILoadHooks.listColumnWidth))x\(Int(UILoadHooks.listColumnHeight))), "
                + "row hover changes \(UILoadHooks.rowHoverChanges - hoversBeforeTab), controls resized "
                + "\(UILoadHooks.controlsResizes - controlsBeforeTab.0) times (height \(Int(controlsBeforeTab.1)) -> \(Int(UILoadHooks.controlsHeight)))")
        model.sidePaneTab = .questions

        // 10. 書き出し (.md): 題と、質問ごとの見出し・要点・時刻。コピーは確認用の口に残す (クリップボードは変わらない)
        UILoadHooks.answersExportURL = exportURL
        model.exportAnswers()
        let written = (try? String(contentsOf: exportURL, encoding: .utf8)) ?? ""
        let markdown = TranscriptAnswer.markdown(title: big.name, answers: big.answers)
        let pasteboardCount = NSPasteboard.general.changeCount
        UILoadHooks.lastCopiedAnswer = nil
        if let last = big.answers.last { model.copyAnswer(last) }
        step("the exported Markdown is right",
             !written.isEmpty && written == markdown && written.hasPrefix("# " + big.name)
                && written.contains("## 31 個目の質問") && written.contains(L("The transcript does not seem to say."))
                && UILoadHooks.lastCopiedAnswer?.hasPrefix("## 31 個目の質問") == true
                && NSPasteboard.general.changeCount == pasteboardCount,
             "written \(written.count) characters (expected \(markdown.count)), copied \(UILoadHooks.lastCopiedAnswer?.count ?? 0), "
                + "clipboard changed \(NSPasteboard.general.changeCount != pasteboardCount)")
        return finishAsk(lines, failure: failure)
    }

    /// 読む順・途中の要点・途中で止めた答えの確かめ (確認用の結果を作って選び、終わりに消す)
    private func earlyAnswerSteps(standIn: AskStandIn, root: URL, screenshots: URL?,
                                  step: (String, Bool, String) -> Void) async {
        let job = makeEarlyAskJob()
        defer {
            model.cancelAsk()
            standIn.release()
            standIn.configure()
            model.delete(job)
        }
        guard let segments = job.transcript?.segments, segments.count == Self.earlyAskLineCount else {
            step("the chunk with the question's words is read first", false, "no segments")
            return
        }
        model.select(job)
        await settle()
        let texts = segments.map { $0.text.trimmingCharacters(in: .whitespaces) }
        let chunks = LLMChunker.chunks(Array(texts.indices), cost: { standIn.tokenCount(texts[$0]) + 4 },
                                       maxLines: TranscriptQA.maxLinesPerChunk, maxCost: TranscriptQA.maxTokensPerChunk)
        guard let keyChunk = chunks.firstIndex(where: { $0.contains(Self.earlyAskKeyLine) }), chunks.count >= 3 else {
            step("the chunk with the question's words is read first", false, "\(chunks.count) chunks")
            return
        }
        // 2 つ目のまとまりの答えの手前で待たせる (1 つ目を読み終え、要点が 1 つ届いた所)
        standIn.configure(holdAtCall: 2)
        let listBefore = UILoadHooks.listBodies
        let rowsBefore = UILoadHooks.rowBodies
        model.ask("工場の見学は何時からですか?", in: job)
        var held = false
        for _ in 0..<200 {
            if standIn.isHolding && !model.askState.found.isEmpty { held = true; break }
            await UILoadSelfTest.sleep(0.05)
        }
        await settle()
        let firstRead = standIn.firstLines.first
        step("the chunk with the question's words is read first",
             held && firstRead == texts[chunks[keyChunk][0]] && keyChunk != 0,
             "held \(held), first chunk read is chunk \(chunks.firstIndex { texts[$0[0]] == firstRead }.map { $0 + 1 } ?? 0) "
                + "of \(chunks.count) (expected \(keyChunk + 1), where line \(Self.earlyAskKeyLine + 1) is)")
        let found = model.askState.found
        step("points found so far reach the pane without running the list body",
             found.count == 1 && found.first?.sources.first?.id == segments[chunks[keyChunk][0]].id
                && UILoadHooks.listBodies == listBefore && UILoadHooks.rowBodies == rowsBefore,
             "found \(found.count) (expected 1), list bodies \(UILoadHooks.listBodies - listBefore), "
                + "row bodies \(UILoadHooks.rowBodies - rowsBefore) (expected 0, 0)")
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 38: reading with a point found")
            UILoadHooks.askShotLine = shot("38-ask-reading", in: window, to: directory(askShots: screenshots))
        }
        // 「止める」: 読み終えた 1 つ目のまとまりまでで、途中の答えを残す
        model.stopAsk()
        standIn.release()
        await model.waitForAsk()
        await settle()
        let answer = job.answers.last
        let unreadExpected = segments.count - chunks[keyChunk].count
        step("stopping after a point is found keeps a partial answer",
             job.answers.count == 1 && answer?.partial == true && answer?.points.count == 1 && answer?.unread == unreadExpected
                && model.askState.error(for: job) == nil && !model.askState.isRunning,
             "answers \(job.answers.count), partial \(answer?.partial ?? false), points \(answer?.points.count ?? 0), "
                + "unread \(answer?.unread ?? -1) (expected \(unreadExpected))")
        // 読み直しても同じ (一時の場所に書いて読む)
        let other = root.deletingLastPathComponent()
            .appendingPathComponent("kikimimi-ui-load-ask-partial-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: other) }
        var reread: [TranscriptAnswer]?
        if var copy = model.snapshot(of: job) {
            copy.id = UUID()
            if (try? LibraryStore(root: other).save(copy)) != nil {
                reread = LibraryStore(root: other).load(id: copy.id)?.answers
            }
        }
        step("a partial answer is the same when read again",
             reread != nil && reread == job.answers && reread?.last?.partial == true,
             "read back \(reread?.count ?? 0) answers, partial \(reread?.last?.partial ?? false)")
    }

    /// 確認用の結果の行の数と、質問の言葉が在る行 (0 始まり)
    static let earlyAskLineCount = 360
    static let earlyAskKeyLine = 300

    /// 確認用の、終わった結果 (日本語の 360 行。質問の言葉「工場の見学」は 301 行目だけ) を作って、モデルに入れる
    private func makeEarlyAskJob() -> Job {
        let name = "質問の読む順の確認 (確認用)"
        let job = Job(name: name, url: nil)
        let filler = ["研修の説明を続けます。", "今日の予定を確かめましょう。", "資料は机の上にあります。", "休憩は十分間とります。"]
        let segments = (0..<Self.earlyAskLineCount).map { i -> TranscriptSegment in
            let text = i == Self.earlyAskKeyLine ? "工場の見学は、明日の午前九時からです。" : "\(filler[i % filler.count])(\(i + 1))"
            return TranscriptSegment(start: Double(i) * 3, end: Double(i) * 3 + 3, text: text)
        }
        job.transcript = Transcript(sourceName: name, segments: segments, language: "ja",
                                    duration: Double(segments.count) * 3, elapsed: 1)
        job.status = .done
        job.progress = 1
        job.message = "完了"
        model.adopt(job, at: model.jobs.count)
        return job
    }

    /// 質問して、答え終わるまで待つ (20 秒まで)。終わったかを返す
    private func askAndWait(_ question: String, in job: Job) async -> Bool {
        model.ask(question, in: job)
        for _ in 0..<400 {
            if !model.askState.isRunning {
                await settle()
                return true
            }
            await UILoadSelfTest.sleep(0.05)
        }
        return false
    }

    /// 答えの写し (別の ID) を一時のライブラリに置き、ふだんの読み込みの道 (`loadLibrary` → `restore`) で読むと、答えが戻る。
    /// 終わりに、読んだ写しを一覧から外し、保存先を元のライブラリに戻す
    private func askReloadStep(job: Job, root: URL, step: (String, Bool, String) -> Void) async {
        let fm = FileManager.default
        let other = root.deletingLastPathComponent()
            .appendingPathComponent("kikimimi-ui-load-ask-library-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: other) }
        guard var copy = model.snapshot(of: job) else {
            step("the answer is saved and comes back when the library is read again", false, "no snapshot")
            return
        }
        let copyID = UUID()
        copy.id = copyID
        copy.title = "質問の読み直しの確認 (確認用)"
        let written = (try? LibraryStore(root: other).save(copy)) != nil
        let onDisk = LibraryStore(root: other).load(id: copyID)?.answers
        model.useLibrary(at: other)
        model.loadLibrary()
        let end = Date().addingTimeInterval(10)
        while !model.jobs.contains(where: { $0.id == copyID }), Date() < end {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let restored = model.jobs.first { $0.id == copyID }
        step("the answer is saved and comes back when the library is read again",
             written && onDisk == job.answers && restored != nil && restored?.answers == job.answers && restored?.hasAnswers == true,
             "written \(written), on disk \(onDisk?.count ?? 0) answers, job \(restored == nil ? "missing" : "listed"), "
                + "answers \(restored?.answers.count ?? 0) (expected \(job.answers.count))")
        if let restored {
            restored.onChange = nil
            model.jobs.removeAll { $0 === restored }
            if model.selectedJobID == copyID { model.select(job) }
        }
        model.useLibrary(at: root)
    }

    /// 絵の置き場 (無ければ作る)
    private func directory(askShots url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func finishAsk(_ lines: [String], failure: String?) -> (lines: [String], failed: Bool) {
        (lines + [failure.map { "ASK CHECK FAILED: \($0)" } ?? "ASK CHECK OK"], failure != nil)
    }
}

/// 質問の確認の、LLM の代わり。まとまりの問い (指示文が「You answer a question about a transcript」) には、
/// 質問に noneMarker が在れば NONE を、無ければ、そのまとまりの 1 行目を根拠にしたメモ 1 つを返す。
/// まとめの問い (「… from numbered notes」) には、メモ 1・2 をまとめた要点と、メモ 3 の要点を返す。
/// fail の時は llama.cpp の失敗 (`LLMError.decodeFailed(-1)`) を投げる。hold の時は、答えの手前で release() まで待つ (10 秒まで)
final class AskStandIn: TextGenerating, @unchecked Sendable {
    /// この印が質問に在ると、どのまとまりも NONE と答える
    static let noneMarker = "NONE"
    private let lock = NSLock()
    private var fail = false
    private var gate: DispatchSemaphore?
    private var holding = false
    /// 待たせる呼び出しの番号 (configure の後の 1 始まり) と、configure の後の呼び出しの数
    private var holdAt: Int?
    private var callsSinceConfigure = 0
    private var firsts: [String] = []
    private var chunks = 0
    private var combines = 0

    /// これまでに答えた、まとまりの問いの数と、まとめの問いの数 (失敗を投げた回は数えない)
    var chunkCalls: Int { lock.lock(); defer { lock.unlock() }; return chunks }
    var combineCalls: Int { lock.lock(); defer { lock.unlock() }; return combines }
    /// 答えの手前で待っている
    var isHolding: Bool { lock.lock(); defer { lock.unlock() }; return holding }

    /// まとまりの問いの 1 行目の文 (読んだ順。configure で空にする)
    var firstLines: [String] { lock.lock(); defer { lock.unlock() }; return firsts }

    /// fail: 失敗を投げる。holdAtCall: その番号の呼び出し (configure の後の 1 始まり) の答えの手前で、release() まで待つ
    func configure(fail: Bool = false, holdAtCall: Int? = nil) {
        lock.lock()
        self.fail = fail
        holdAt = holdAtCall
        callsSinceConfigure = 0
        firsts = []
        gate = holdAtCall != nil ? DispatchSemaphore(value: 0) : nil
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
        callsSinceConfigure += 1
        let waiting = callsSinceConfigure == holdAt ? gate : nil
        if waiting != nil { holding = true }
        lock.unlock()
        if let waiting { _ = waiting.wait(timeout: .now() + 10) }
        lock.lock()
        holding = false
        if fail {
            lock.unlock()
            throw LLMError.decodeFailed(-1)
        }
        let isCombine = prompt.user.hasPrefix("Notes:\n")
        if isCombine { combines += 1 } else { chunks += 1 }
        let number = chunks
        lock.unlock()
        let numbered = prompt.user.split(separator: "\n").compactMap { line -> String? in
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { return nil }
            return line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        }
        if isCombine {
            guard numbered.count >= 3 else { return "- \(numbered.first ?? "まとめ") [1]\nEND\n" }
            return "- \(numbered[0]) ほか [1, 2]\n- \(numbered[2]) [3]\nEND\n"
        }
        lock.lock()
        firsts.append(numbered.first ?? "")
        lock.unlock()
        if prompt.user.contains(Self.noneMarker) { return "NONE\nEND\n" }
        return "- \(number) つ目のまとまり: \(String((numbered.first ?? "").prefix(30))) [1]\nEND\n"
    }
}
