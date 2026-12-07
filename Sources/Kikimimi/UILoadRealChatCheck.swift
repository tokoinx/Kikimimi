// 本物の LLM で、チャットの本当の道を通す確認 (REAL CHAT CHECK。`--selftest-ui-load … --chat-model <gguf>` の時だけ)。
// ChatController.send → runTurn → AppModel.runChatLLM → LLMService.runInteractive → LlamaEngine を、本物の LLM で通す。
// 先読み・答えの前の確かめ・発言の種類・KV の使い回しの配線を見る。LLM の出来 (言語・印を書いたか) と秒では落とさない (知らせに書く)。
// 利用者の物には触らない: チャットの LLM は確認の間だけの差し替え口 (UILoadHooks.realChatModel。モデルは読むだけ)、
// 設定は確認用の一時の場所の物、ネット・マイク・読み上げ・クリップボード・Finder・保存の窓は使わない。

import AppKit
import Foundation
import KikimimiCore
import KikimimiLLM

extension LoadRun {
    /// 1 回の発言の結果
    private struct RealTurn {
        var finished = false
        var visible = ""
        var cards: [String] = []
        var actionNames: [String] = []
        var appliedSettings: [String] = []
        var stats: LlamaRunStats?
        var intentRun: ChatIntentRunner.Run?
        var kind: ChatMessageKind = .unknown
        var firstText: Double?
        var seconds: Double?
        /// この回の答えが始めた長い仕事 (翻訳・要約・議事録・監査)。次の回を待たせないよう、確認が止めた物
        var stoppedJobs: [String] = []
    }

    /// 確かめて、出力の行と失敗したかを返す。`modelPath` が nil なら飛ばす (SKIPPED の 1 行だけ)。
    /// 絵は 56〜62 (screenshots がある時)
    func realChatCheck(modelPath: String?, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        guard let modelPath else { return (["REAL CHAT CHECK SKIPPED (no --chat-model)"], false) }
        let url = URL(fileURLWithPath: (modelPath as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return (["REAL CHAT CHECK FAILED: model not found: \(url.path)"], true)
        }
        Self.live("real chat check")
        let chat = model.chat
        var lines: [String] = []
        var failure: String?
        func hard(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("REAL CHAT: \(name): \(ok ? "ok" : "NG") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        func info(_ text: String) {
            lines.append("REAL CHAT INFO: " + text)
        }
        func seconds(_ value: Double?) -> String {
            value.map { String(format: "%.1f s", $0) } ?? "-"
        }
        func head(_ text: String, _ count: Int) -> String {
            let flat = text.replacingOccurrences(of: "\n", with: " ")
            return flat.count > count ? String(flat.prefix(count)) + "…" : flat
        }

        // 確認の間だけ変える物の、始める前の値
        let autoBefore = model.chatAutoApply
        let accuracyBefore = model.preferAccuracy
        let fetcherBefore = chat.fetcher
        let selectedBefore = model.selectedJob
        let fetcher = ChatCheck.CountingFetcher()
        // 確認用の「文字起こし中」の作り物の結果 (running)。一覧に走っている結果が在ると、アプリは先読みをしない
        // (文字起こし中は先読みしない、が正しい動き)。確認の間だけ「中止」にし、終わったら戻す (この後に走る確認・絵は無い)
        let runningStatusBefore = running.status
        defer {
            running.status = runningStatusBefore
            for window in ChatWindow.all() { window.close() }
            chat.windowVisible = false
            chat.selfTestNoSideContext = false
            chat.selfTestReset()
            chat.fetcher = fetcherBefore
            model.chatAutoApply = autoBefore
            model.preferAccuracy = accuracyBefore
            model.select(selectedBefore)
            UILoadHooks.realChatModel = nil
            model.llm.unload()
        }

        // 準備: 作り物の答えを外し、渡された gguf をチャットの LLM にする。すぐ変えるは入、リサーチは切、声は使わない
        for window in ChatWindow.all() { window.close() }
        _ = await ChatCheck.waitUntil(5) { !chat.windowVisible }
        chat.selfTestReset()
        chat.selfTestWhileAnswering = nil
        chat.selfTestNoSideContext = false
        chat.voice.turnOff()
        chat.fetcher = fetcher
        model.llm.selfTestGenerator = nil
        model.chatAutoApply = true
        model.preferAccuracy = true
        model.select(doneBilingual)
        model.llm.unload()
        running.status = .cancelled
        UILoadHooks.realChatModel = url
        info("model \(url.lastPathComponent), chat LLM \(model.chatLLM.name), installed \(model.isChatLLMInstalled), "
             + "memory tight \(MemoryBudget.isTight)")

        /// チャットの窓を開き、見えるまで待つ (高さをそろえ、窓の下まで絵に入るように)
        func openWindow() async -> NSWindow? {
            AppDelegate.shared?.openChatWindow?()
            var window: NSWindow?
            _ = await ChatCheck.waitUntil(10) {
                window = ChatWindow.all().first { $0.isVisible }
                return window != nil && chat.windowVisible
            }
            if let window {
                var frame = window.frame
                frame.origin.y += frame.height - 860
                frame.size = CGSize(width: 520, height: 860)
                window.setFrame(frame, display: true)
                window.makeKeyAndOrderFront(nil)
            }
            return window
        }
        func shot(_ name: String, _ window: NSWindow?) {
            guard let screenshots else { return }
            guard let window else {
                lines.append("UI LOAD: screenshot \(name).png skipped (no chat window)")
                return
            }
            lines.append(ChatCheck.shot(name, window, screenshots))
        }
        /// 文字起こし・監査・翻訳などが動いている結果 (知らせ用)
        func busyJobs() -> String {
            model.jobs.filter { $0.isActive || $0.isPostActive }.map { job in
                "\(job.name): status \(job.status), post \(job.postState), queue \(job.postQueue)"
            }.joined(separator: "; ")
        }
        // 始める前: 録音・文字起こし・LLM のほかの仕事が何も無い (先読みが走れる)
        let quiet = await ChatCheck.waitUntil(10) {
            !model.chatPrewarmRecordingOrTranscribing && !model.chatPrewarmOtherLLMWork && model.worker == nil
        }
        hard("setup: nothing is recording, transcribing or using the LLM", quiet,
             "recording \(model.isRecording), busy [\(busyJobs())], worker \(model.worker != nil), ask \(model.askState.isRunning)")

        /// 設定の今の値 (チャットに見せる物の全部)
        func settings() -> [String: String] { model.chatSettingsSnapshot().values }
        func changed(_ before: [String: String], _ after: [String: String]) -> [String] {
            Set(before.keys).union(after.keys).sorted().filter { before[$0] != after[$0] }
                .map { "\($0): \(before[$0] ?? "-") → \(after[$0] ?? "-")" }
        }
        /// 1 回送り、終わるまで待つ (上限 limit 秒)
        func send(_ text: String, limit: Double) async -> RealTurn {
            var result = RealTurn()
            chat.draft = text
            chat.send()
            result.finished = await ChatCheck.waitUntil(limit) { !chat.isAnswering }
            if !result.finished {
                info("not finished: phase \(chat.phase), streamed \(chat.streamingText.count) characters, busy [\(busyJobs())]")
                // 固まった時は止めて、次の段へ進めるようにする
                chat.stop()
                _ = await ChatCheck.waitUntil(60) { !chat.isAnswering }
            }
            if let last = chat.messages.last, last.role == .assistant {
                result.visible = last.text
                let extras = chat.extras[last.id]
                result.cards = (extras?.cards.map { "\($0.proposal.item.key)=\($0.proposal.value) \($0.state)" } ?? [])
                    + (extras?.actionCards.map { "\($0.request.normalized) \($0.state)" } ?? [])
                result.actionNames = extras?.actionCards.map(\.request.normalized) ?? []
                result.appliedSettings = extras?.cards.filter { $0.state == .applied }.map(\.proposal.item.key) ?? []
            }
            result.stats = chat.lastAnswerStats
            result.intentRun = chat.lastIntentRun
            result.kind = chat.lastKind
            result.firstText = chat.lastFirstTextSeconds
            result.seconds = chat.lastTurnSeconds
            // 答えが長い仕事を始めていたら (LLM の読み方しだい。例: 長い発言の「まとめて」を、開いている結果の要約と読む)、
            // 止めて、終わるまで待つ。3000 行の結果の要約は数十分かかり、その間、別のファイルのチャットの LLM は待つ (アプリの決まり)
            if let last = chat.messages.last, last.role == .assistant {
                let running = (chat.extras[last.id]?.actionCards ?? []).filter { card in
                    card.state == .running && ["translate", "summarize", "minutes", "audit"].contains(card.name)
                }
                for card in running { model.stopChatAction(card) }
                result.stoppedJobs = running.map(\.request.normalized)
                if !running.isEmpty {
                    let idle = await ChatCheck.waitUntil(60) { !model.jobs.contains { $0.isPostActive } }
                    info("stopped the long job the answer started: [\(result.stoppedJobs.joined(separator: ", "))], "
                         + "idle after stopping \(idle), busy [\(busyJobs())]")
                }
            }
            return result
        }
        func language(_ text: String) -> String {
            ChatLanguageGuess.name(of: text, uiLanguage: "")
        }
        func statsText(_ stats: LlamaRunStats?) -> String {
            stats.map { "read \($0.readTokens) / reused \($0.reusedTokens) of \($0.promptTokens) (\($0.cache))" } ?? "no stats"
        }
        func intentText(_ run: ChatIntentRunner.Run?) -> String {
            switch run {
            case .before: return "ran before the answer"
            case .beforeClipped: return "ran before the answer (clipped)"
            case .after: return "ran after the answer"
            case .notChecked: return "not checked"
            case nil: return "not run"
            }
        }
        let markOpen = "[["
        var primeTokens = 0
        /// 使い回しの固い確かめ (先読みで読んだ数 − 8 以上)
        func reuseOK(_ turn: RealTurn) -> Bool {
            guard let stats = turn.stats, primeTokens > 0 else { return false }
            return stats.reusedTokens >= primeTokens - 8
        }
        /// どの問にも共通の固い確かめ (終わる・見える文が空でない・`[[` が無い・使い回し・設定が変わらない)
        func commonChecks(_ name: String, _ turn: RealTurn, limit: Double, before: [String: String], reuse: Bool = true,
                          settingsSame: Bool = true) {
            hard("\(name): finished within \(Int(limit)) s", turn.finished, seconds(turn.seconds))
            hard("\(name): visible text is not empty", !turn.visible.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                 "\(turn.visible.count) characters")
            hard("\(name): no [[ in the visible text", !turn.visible.contains(markOpen), head(turn.visible, 60))
            if reuse {
                hard("\(name): reused the prewarmed prompt", reuseOK(turn),
                     "\(statsText(turn.stats)), prewarm \(primeTokens)")
            }
            if settingsSame {
                let diff = changed(before, settings())
                hard("\(name): no setting changed", diff.isEmpty, diff.isEmpty ? "none" : diff.joined(separator: ", "))
            }
        }

        // A. 先読み: 窓を開き、先読みが始まって (20 秒まで) 終わるのを待つ (300 秒まで)。始まらなければ待たずに次へ
        let primeRunsBefore = chat.primeRuns
        let primeReadBefore = chat.primeTokensRead
        let primeStart = Date()
        var window = await openWindow()
        let primeStarted = await ChatCheck.waitUntil(20) { chat.primeRuns > primeRunsBefore }
        hard("A prewarm: started within 20 s of opening the window", primeStarted,
             "runs \(chat.primeRuns - primeRunsBefore), conditions " + (chat.prewarmConditions().map { "\($0)" } ?? "none"))
        // 準備中の文の絵は、先読みの間に撮る (始まった直後。撮れなければ、終わった後の窓)
        var sawPriming = chat.isPriming
        if sawPriming {
            await ChatCheck.settle()
            shot("56-real-chat-preparing", window)
        }
        var primeDone = false
        if primeStarted {
            primeDone = await ChatCheck.waitUntil(300) {
                if chat.isPriming { sawPriming = true }
                return !chat.isPriming && chat.lastPrimeOutcome != nil
            }
        }
        // 続けて走った先読み (設定の変化などで、もう 1 度) は、もう読んである分を 0 と数えるので、読んだ数は合計で見る
        primeTokens = chat.primeTokensRead - primeReadBefore
        // 窓を開いてから、(続けて走った分も含め) 先読みが終わるまでの秒
        let primeSeconds = primeDone ? Date().timeIntervalSince(primeStart) : 0
        hard("A prewarm: finished", primeDone && chat.lastPrimeOutcome == .completed,
             "outcome \(chat.lastPrimeOutcome?.rawValue ?? "none"), runs \(chat.primeRuns - primeRunsBefore), "
                + "waited \(seconds(Date().timeIntervalSince(primeStart)))")
        hard("A prewarm: read at least 2000 tokens", primeTokens >= 2000, "\(primeTokens) tokens")
        hard("A prewarm: the preparing text showed and went away", sawPriming && !chat.isPriming,
             "seen \(sawPriming), priming now \(chat.isPriming)")
        info("A prewarm \(primeTokens) tokens (last run \(chat.lastPrimeTokens.map { "\($0)" } ?? "-")) in \(seconds(primeSeconds)), "
             + "runs \(chat.primeRuns - primeRunsBefore), conditions "
             + (chat.prewarmConditions().map { "\($0)" } ?? "none") + ", busy [\(busyJobs())]")
        if !sawPriming {
            await ChatCheck.settle()
            shot("56-real-chat-prewarmed", window)
        }

        // B. 問 (日本語)
        var before = settings()
        let b = await send("VADって何ですか？", limit: 240)
        commonChecks("B question", b, limit: 240, before: before)
        hard("B question: intent check ran before the answer", b.intentRun == .before || b.intentRun == .beforeClipped,
             intentText(b.intentRun))
        hard("B question: kind is not unknown", b.kind != .unknown, "\(b.kind)")
        info("B head \"\(head(b.visible, 80))\", language \(language(b.visible)), cards [\(b.cards.joined(separator: ", "))], "
             + "intent \(intentText(b.intentRun)) → \(b.kind), first text \(seconds(b.firstText)), total \(seconds(b.seconds)), "
             + statsText(b.stats))
        await ChatCheck.settle()
        shot("57-real-chat-question", window)

        // B2. 「ここから何を変えられますか？」
        before = settings()
        let b2 = await send("ここから何を変えられますか？", limit: 240)
        commonChecks("B2 abilities", b2, limit: 240, before: before)
        info("B2 head \"\(head(b2.visible, 120))\", show=abilities card \(b2.actionNames.contains("show=abilities")), "
             + "language \(language(b2.visible)), cards [\(b2.cards.joined(separator: ", "))], intent \(intentText(b2.intentRun)) → \(b2.kind), "
             + "first text \(seconds(b2.firstText)), total \(seconds(b2.seconds)), \(statsText(b2.stats))")
        await ChatCheck.settle()
        shot("58-real-chat-abilities", window)

        // B3. 「現在, ダウンロード済みのモデルは, 何ですか？」(読点の代わりのカンマと空白も、そのまま)
        before = settings()
        let b3 = await send("現在, ダウンロード済みのモデルは, 何ですか？", limit: 240)
        commonChecks("B3 models", b3, limit: 240, before: before)
        info("B3 head \"\(head(b3.visible, 120))\", show=models card \(b3.actionNames.contains("show=models")), "
             + "language \(language(b3.visible)), cards [\(b3.cards.joined(separator: ", "))], intent \(intentText(b3.intentRun)) → \(b3.kind), "
             + "first text \(seconds(b3.firstText)), total \(seconds(b3.seconds)), \(statsText(b3.stats))")
        await ChatCheck.settle()
        shot("59-real-chat-models-ja", window)

        // C. 頼み (設定): 「ビームサーチを切ってください」
        before = settings()
        let accuracyKey = SettingKey.preferAccuracy.rawValue
        let c = await send("ビームサーチを切ってください", limit: 240)
        commonChecks("C beam search off", c, limit: 240, before: before, settingsSame: false)
        hard("C beam search off: intent check ran before the answer", c.intentRun == .before || c.intentRun == .beforeClipped,
             intentText(c.intentRun))
        let afterC = settings()
        let beamChanged = before[accuracyKey] != afterC[accuracyKey]
        let doneCard = c.appliedSettings.contains(accuracyKey)
        let otherChanges = changed(before, afterC).filter { !$0.hasPrefix(accuracyKey + ":") }
        hard("C beam search off: setting and card agree", beamChanged == doneCard && otherChanges.isEmpty,
             "beam \(before[accuracyKey] ?? "-") → \(afterC[accuracyKey] ?? "-"), done card \(doneCard), "
                + "other changes [\(otherChanges.joined(separator: ", "))]")
        let cOutcome = beamChanged ? "applied" : (c.cards.contains { $0.hasPrefix(accuracyKey + "=") } ? "waiting" : "no mark")
        info("C \(cOutcome), head \"\(head(c.visible, 80))\", cards [\(c.cards.joined(separator: ", "))], "
             + "intent \(intentText(c.intentRun)) → \(c.kind), total \(seconds(c.seconds)), \(statsText(c.stats))")
        await ChatCheck.settle()
        shot("60-real-chat-beam-off", window)

        // D. 問 (英語)
        before = settings()
        let d = await send("Which models are downloaded?", limit: 240)
        commonChecks("D English question", d, limit: 240, before: before)
        info("D English \(language(d.visible) == "English"), language \(language(d.visible)), "
             + "cards [\(d.cards.joined(separator: ", "))], head \"\(head(d.visible, 80))\", total \(seconds(d.seconds)), "
             + statsText(d.stats))
        await ChatCheck.settle()
        shot("61-real-chat-models-en", window)

        // D2. 長い発言 (2000 字ほどの、害の無い日本語の文のくり返し + 「この文を1行でまとめてください」。改行も「:」も無い)。
        //     長い発言は、貼った文を持つと見るので、アプリは、仕事も設定も押さずには当てない (ChatOwnText)。
        //     LLM が仕事の行を書いて、札が押すのを待っているのは ok
        let sentence = "今日は朝から晴れていて、近くの公園では子どもたちが楽しそうにボールで遊んでいました。"
        let long = String(repeating: sentence, count: max(1, 2000 / sentence.count)) + "この文を1行でまとめてください"
        before = settings()
        let d2 = await send(long, limit: 240)
        let d2Changes = changed(before, settings())
        hard("D2 long message: nothing started without a press", d2.stoppedJobs.isEmpty && d2Changes.isEmpty,
             "own text \(ChatOwnText.hasOwnText(long)), started [\(d2.stoppedJobs.joined(separator: ", "))], "
                + "changed [\(d2Changes.joined(separator: ", "))], cards [\(d2.cards.joined(separator: ", "))]")
        commonChecks("D2 long message", d2, limit: 240, before: before)
        info("D2 \(long.count) characters, intent \(intentText(d2.intentRun)) → \(d2.kind), head \"\(head(d2.visible, 80))\", "
             + "total \(seconds(d2.seconds)), \(statsText(d2.stats))")

        // 脇の文脈が無い時の道 (メモリの少ない Mac と同じ): 確かめは答えの後に、.none で走る
        chat.selfTestNoSideContext = true
        before = settings()
        let n = await send("ビームサーチを入れてください", limit: 240)
        chat.selfTestNoSideContext = false
        commonChecks("no side context", n, limit: 240, before: before, reuse: false, settingsSame: false)
        let afterN = settings()
        let nChanged = before[accuracyKey] != afterN[accuracyKey]
        let nDone = n.appliedSettings.contains(accuracyKey)
        let nOther = changed(before, afterN).filter { !$0.hasPrefix(accuracyKey + ":") }
        hard("no side context: setting and card agree", nChanged == nDone && nOther.isEmpty,
             "beam \(before[accuracyKey] ?? "-") → \(afterN[accuracyKey] ?? "-"), done card \(nDone), "
                + "other changes [\(nOther.joined(separator: ", "))]")
        info("no side context: intent \(intentText(n.intentRun)), cards [\(n.cards.joined(separator: ", "))], "
             + "head \"\(head(n.visible, 80))\", total \(seconds(n.seconds)), \(statsText(n.stats))")

        // E. 頼み (探す): 確認用の結果に在る語を 1 つ選ぶ
        let segments = doneBilingual.transcript?.segments ?? []
        let word = ["latency", "caching", "hardware"].first { candidate in
            segments.contains { $0.text.contains(candidate) }
        } ?? "latency"
        before = settings()
        let busyBefore = model.jobs.filter { $0.isPostActive }.count
        let e = await send("『\(word)』という言葉を探してください", limit: 240)
        commonChecks("E find", e, limit: 240, before: before, reuse: false)
        let busyAfter = model.jobs.filter { $0.isPostActive }.count
        let longJobs = e.actionNames.filter { name in
            ["translate", "summarize", "minutes", "audit"].contains { name.hasPrefix($0) }
        }
        hard("E find: no long job started", busyAfter <= busyBefore && longJobs.isEmpty && e.stoppedJobs.isEmpty,
             "busy results \(busyBefore) → \(busyAfter), long job cards [\(longJobs.joined(separator: ", "))]")
        let findCard = chat.messages.last.flatMap { chat.extras[$0.id]?.actionCards.first { $0.request.name == "find" } }
        _ = await ChatCheck.waitUntil(20) { findCard.flatMap { chat.actionCard($0.id) }?.searching != true }
        let findNow = findCard.flatMap { chat.actionCard($0.id) }
        info("E word \"\(word)\", find card \(findNow != nil), hits \(findNow?.findTotal ?? 0), "
             + "head \"\(head(e.visible, 80))\", total \(seconds(e.seconds)), \(statsText(e.stats)) "
             + "(the turn after the no-side-context step)")
        await ChatCheck.settle()
        shot("62-real-chat-find", window)

        // F. 重なり: 窓を閉じる (LLM が外れる) → 開く → 先読みが始まったら、その終わりを待たずに「こんにちは」
        let closedRunsF = chat.windowClosedRuns
        window?.close()
        let releasedF = await ChatCheck.waitUntil(30) {
            chat.windowClosedRuns > closedRunsF && !chat.windowVisible && !model.llm.isLoaded(modelPath: url.path)
        }
        hard("F overlap: closing the window released the LLM", releasedF,
             "close handled \(chat.windowClosedRuns - closedRunsF), window visible \(chat.windowVisible), "
                + "released \(chat.releasedAfterClose.map { "\($0)" } ?? "not yet"), loaded \(model.llm.isLoaded(modelPath: url.path))")
        let primeRunsF = chat.primeRuns
        window = await openWindow()
        let primeStartedF = await ChatCheck.waitUntil(20) { chat.primeRuns > primeRunsF && chat.isPriming }
        hard("F overlap: the prewarm started after opening the window again", primeStartedF,
             "runs \(chat.primeRuns - primeRunsF), priming \(chat.isPriming)")
        let sentWhilePriming = chat.isPriming
        let f = await send("こんにちは", limit: 360)
        commonChecks("F overlap", f, limit: 360, before: settings(), reuse: false, settingsSame: false)
        hard("F overlap: the message was sent while the prewarm was running", sentWhilePriming, "priming when sent \(sentWhilePriming)")
        let primeF: String
        if chat.primeRuns == primeRunsF {
            primeF = "did not start"
        } else {
            primeF = chat.lastPrimeOutcome?.rawValue ?? "still running"
        }
        info("F prewarm \(primeF) (\(chat.lastPrimeTokens.map { "\($0) tokens" } ?? "-")), "
             + "answer \(seconds(f.seconds)), first text \(seconds(f.firstText)), \(statsText(f.stats)), "
             + "head \"\(head(f.visible, 60))\"")

        // G. 片付け: 窓を閉じ、LLM が外れた事を見る (閉じた時の片付けが走った事を、数で見る)
        let closedRunsG = chat.windowClosedRuns
        window?.close()
        let released = await ChatCheck.waitUntil(30) {
            chat.windowClosedRuns > closedRunsG && !chat.windowVisible && chat.releasedAfterClose == true
                && !model.llm.isLoaded(modelPath: url.path)
        }
        hard("G cleanup: the LLM was released after closing the window", released,
             "close handled \(chat.windowClosedRuns - closedRunsG), window visible \(chat.windowVisible), "
                + "released \(chat.releasedAfterClose.map { "\($0)" } ?? "not yet"), loaded \(model.llm.isLoaded(modelPath: url.path))")
        info("pages fetched \(fetcher.count)")

        if failure == nil {
            lines.append("REAL CHAT CHECK OK (model \(url.lastPathComponent), prewarm \(primeTokens) tokens in "
                         + "\(String(format: "%.1f", primeSeconds)) s)")
        } else {
            lines.append("REAL CHAT CHECK FAILED (first: \(failure ?? ""))")
        }
        return (lines, failure != nil)
    }
}
