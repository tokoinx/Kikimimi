// 話している言語の確認 (LANGUAGE CHECK): 音から決めた言語の記録 (LanguageAnalysis) を持つ確認用の結果を作って選び、
// 設定の言語と違うようだという知らせ (SpokenLanguageNotice) と、言語の詳しい表示 ((i) のボタンとポップオーバー) を見る。
// 文字起こしはしない (ボタンの字は見るが、文字にし直すボタンは押さない。押すと本物の文字起こしが始まるため)。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 見る事:
    /// 1. 設定 ja・音 ko の食い違いの在る終わった結果: 知らせが出て、文に韓国語と日本語の名前 (今の画面の言語) が入り、
    ///    ボタンが「%@で文字にし直す」の形
    /// 2. (i) を押す: ポップオーバーが出て、点の表 (5 行) と窓の表 (12 行 + ほか 2 個) が出る。絵 63 (知らせとポップオーバー)
    /// 3. × を押す: 知らせが消える
    /// 4. メニューに無い言語 (nl): ボタンが「自動判定で文字にし直す」
    /// 5. 判定していない短い録音 (notChecked・TOO_SHORT): 知らせは出ず、ポップオーバーの 1 行目が「短い録音」の文で、点の表が無い
    /// 6. 文字起こしの最中の結果: 文が「今は…として文字にしています」で、ボタンが「止めて、%@で文字にし直す」
    /// 本物の設定・ライブラリには書かない: 結果は確認用のライブラリ (一時のフォルダ) に入れ、終わりに消す。出力の行と、失敗したかを返す
    func languageCheck(screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("language check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("LANGUAGE CHECK: \(name): \(ok ? "ok" : "NG") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let selectedBefore = model.selectedJob
        var made: [Job] = []
        defer {
            // 開いたポップオーバーを閉じ、選んでいた結果に戻し、作った結果を消す (途中で失敗して戻った時も)
            UILoadHooks.setLanguageDetailsShown?(false)
            model.select(selectedBefore)
            for job in made {
                if job.status == .running { job.status = .cancelled }
                model.delete(job)
            }
            model.flushLibrary()
        }
        guard let window = SelfTestUI.mainWindow() else {
            step("a main window is shown", false, "no visible main window")
            return finishLanguage(lines, failure: failure)
        }
        let audio = doneBilingual.url
        let koName = SpokenLanguageName.name(for: "ko")
        let jaName = SpokenLanguageName.name(for: "ja")
        let nlName = SpokenLanguageName.name(for: "nl")

        // 1. 設定 ja・音 ko の食い違い (点と窓つき。窓は 14 個で、表には 12 個 + ほか 2 個)
        let mismatch = Self.koreanAnalysis(mismatch: "ko")
        let job = makeLanguageJob("Language check ko (self-test)", analysis: mismatch, audio: audio, status: .done)
        made.append(job)
        model.select(job)
        await settle()
        let seen = UILoadHooks.spokenLanguageNotice
        let expectedTitle = L("This recording sounds like %1$@. It was transcribed as “%2$@”.", koName, jaName)
        let expectedButton = L("Transcribe again in %@", koName)
        step("a mismatch (setting ja, audio ko) shows the notice with both names",
             seen?.jobID == job.id && seen?.title == expectedTitle && koName != "ko" && jaName != "ja"
                && (seen?.title.contains(koName) ?? false) && (seen?.title.contains(jaName) ?? false)
                && seen?.button == expectedButton,
             "notice \(describe(seen, job: job)), names \"\(koName)\" and \"\(jaName)\"")

        // 2. (i) を押して、ポップオーバーの中身を見る
        UILoadHooks.languageDetails = nil
        let opened = await openDetails(in: window)
        let details = UILoadHooks.languageDetails
        let popover = popoverWindow(besides: window)
        let expectedMore = LPlural(2, one: "and %d more", other: "and %d more")
        step("the (i) button shows the scores and the windows",
             opened.shown && popover != nil && details?.headline == L("Decided from the audio: %@", koName)
                && details?.setting == L("Setting: %@", jaName) && details?.scoreRows == 5 && details?.windowRows == 12
                && details?.more == expectedMore && details?.footer == "ggml-large-v3-turbo · " + L("%d ms", 2012),
             "opened by \(opened.how), popover window \(popover != nil ? "found" : "not found"), \(describe(details))")
        if let screenshots {
            lines.append(compositeShot("63-language-analysis", main: window, overlay: popover, to: screenshots))
        }
        UILoadHooks.setLanguageDetailsShown?(false)
        await settle()

        // 3. × を押すと、知らせが消える
        let closedBy: String
        if pressAccessible(label: L("Close"), in: window) {
            closedBy = "the real button"
        } else {
            job.languageMismatchNoticeDismissed = true
            closedBy = "the same action (the button was not found)"
        }
        await settle()
        step("the close button hides the notice",
             job.languageMismatchNoticeDismissed && UILoadHooks.spokenLanguageNotice?.jobID != job.id,
             "closed by \(closedBy), dismissed \(job.languageMismatchNoticeDismissed), "
                + "notice \(describe(UILoadHooks.spokenLanguageNotice, job: job))")

        // 4. メニューに無い言語 (nl): ボタンは自動判定
        var dutch = Self.koreanAnalysis(mismatch: "nl")
        dutch.languages = ["nl"]
        dutch.scores = [LanguageScore(code: "nl", probability: 0.96), LanguageScore(code: "de", probability: 0.02)]
        let nlJob = makeLanguageJob("Language check nl (self-test)", analysis: dutch, audio: audio, status: .done)
        made.append(nlJob)
        model.select(nlJob)
        await settle()
        let nlSeen = UILoadHooks.spokenLanguageNotice
        step("a language that is not in the menu offers Auto-detect",
             nlSeen?.jobID == nlJob.id && nlName != "nl" && (nlSeen?.title.contains(nlName) ?? false)
                && nlSeen?.button == L("Transcribe again with Auto-detect"),
             "notice \(describe(nlSeen, job: nlJob)), name \"\(nlName)\"")

        // 5. 判定していない短い録音: 知らせは出ず、ポップオーバーの 1 行目は「短い録音」、点の表は無い
        let short = LanguageAnalysis.notChecked(setting: "ja", reason: "TOO_SHORT", provider: "whisper-lid:ggml-large-v3-turbo")
        let shortJob = makeLanguageJob("Language check short (self-test)", analysis: short, audio: audio, status: .done)
        made.append(shortJob)
        model.select(shortJob)
        await settle()
        let shortNotice = UILoadHooks.spokenLanguageNotice
        UILoadHooks.languageDetails = nil
        let shortOpened = await openDetails(in: window)
        let shortDetails = UILoadHooks.languageDetails
        step("a short recording that was not checked says so and has no scores",
             shortNotice?.jobID != shortJob.id && shortOpened.shown
                && shortDetails?.headline == L("Not checked (the recording is short)") && shortDetails?.scoreRows == 0
                && shortDetails?.windowRows == 0 && shortDetails?.footer == "ggml-large-v3-turbo",
             "notice \(describe(shortNotice, job: shortJob)), opened by \(shortOpened.how), \(describe(shortDetails))")
        UILoadHooks.setLanguageDetailsShown?(false)
        await settle()

        // 6. 文字起こしの最中 (仕事の係には渡さない、最中の印だけの結果): 文とボタンが「最中」の形
        let runningJob = makeLanguageJob("Language check running (self-test)", analysis: mismatch, audio: audio,
                                         status: .running)
        made.append(runningJob)
        model.select(runningJob)
        await settle()
        let runningSeen = UILoadHooks.spokenLanguageNotice
        step("while transcribing, the notice offers to stop and transcribe again",
             runningSeen?.jobID == runningJob.id
                && runningSeen?.title == L("This recording sounds like %1$@. It is being transcribed as “%2$@”.", koName, jaName)
                && runningSeen?.button == L("Stop and transcribe again in %@", koName),
             "notice \(describe(runningSeen, job: runningJob))")

        return finishLanguage(lines, failure: failure)
    }

    /// 設定 ja・音 ko の判定の記録 (点 5 つ・窓 14 個)。mismatch に、食い違った言語を入れる
    private static func koreanAnalysis(mismatch: String) -> LanguageAnalysis {
        let windows = (0..<14).map { i in
            LanguageWindow(start: Double(i) * 20, end: Double(i) * 20 + 15, speech: 12,
                           top: [LanguageScore(code: "ko", probability: 0.97 - Double(i % 3) * 0.01),
                                 LanguageScore(code: "ja", probability: 0.01)])
        }
        return LanguageAnalysis(policy: .fixed, setting: "ja", outcome: .single, languages: ["ko"],
                                scores: [LanguageScore(code: "ko", probability: 0.96),
                                         LanguageScore(code: "ja", probability: 0.012),
                                         LanguageScore(code: "zh", probability: 0.008),
                                         LanguageScore(code: "en", probability: 0.005),
                                         LanguageScore(code: "jw", probability: 0.002)],
                                windows: windows, reasons: ["MULTI_WINDOW_AGREEMENT"], used: "ja", mismatch: mismatch,
                                provider: "whisper-lid:ggml-large-v3-turbo", elapsedMs: 2012, speechSeconds: 168)
    }

    /// 確認用の、言語の判定の記録を持つ結果を作って、モデルに入れる (確認用のライブラリに保存される)。
    /// 最中 (running) の結果は、仕事の係には渡らない (待ちの印ではないので、係は拾わない)
    private func makeLanguageJob(_ name: String, analysis: LanguageAnalysis, audio: URL?, status: Job.Status) -> Job {
        let job = Job(name: name, url: audio)
        let texts = ["안녕하세요.", "오늘은 언어 확인입니다.", "감사합니다."]
        let segments = texts.enumerated().map {
            TranscriptSegment(start: Double($0.offset) * 3, end: Double($0.offset) * 3 + 3, text: $0.element)
        }
        job.languageCode = analysis.setting
        job.transcript = Transcript(sourceName: name, segments: segments, language: analysis.used ?? analysis.setting,
                                    duration: 280, elapsed: status == .done ? 1 : 0, languageAnalysis: analysis)
        job.languageAnalysis = analysis
        job.status = status
        job.progress = status == .done ? 1 : 0.4
        job.message = status == .done ? L("Done") : L("Waiting")
        model.adopt(job, at: model.jobs.count)
        return job
    }

    /// (i) を押して、ポップオーバーの中身が描かれるまで待つ。本物のボタン (読み上げの名前で探す) を押せなければ、
    /// ボタンが入れた口で出す。出たか・どちらで出したか
    private func openDetails(in window: NSWindow) async -> (shown: Bool, how: String) {
        var how = "the real button"
        if !pressAccessible(label: L("Language details"), in: window) {
            guard let open = UILoadHooks.setLanguageDetailsShown else { return (false, "nothing (no button and no hook)") }
            open(true)
            how = "the button's hook (the button was not found)"
        }
        let shown = await SelfTestUI.wait(seconds: 3) { UILoadHooks.languageDetails != nil }
        await settle()
        return (shown, how)
    }

    /// その窓の中で、読み上げの名前が label のボタンを探して押す (SwiftUI のボタンは NSButton の題では探せないので、
    /// 読み上げの木をたどる)。押せたら true
    private func pressAccessible(label: String, in window: NSWindow) -> Bool {
        guard let root = window.contentView else { return false }
        var stack: [Any] = [root]
        var visited = 0
        while let next = stack.popLast(), visited < 20_000 {
            visited += 1
            guard let element = next as? NSAccessibilityProtocol else { continue }
            if element.accessibilityRole() == .button, element.accessibilityLabel() == label,
               element.accessibilityPerformPress() {
                return true
            }
            if let children = element.accessibilityChildren() {
                stack.append(contentsOf: children.reversed())
            }
        }
        return false
    }

    /// メインの窓のほかに見えている、ポップオーバーの窓 (無ければ nil)
    private func popoverWindow(besides window: NSWindow) -> NSWindow? {
        NSApp.windows.first { $0 !== window && $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
    }

    /// メインの窓の絵に、ポップオーバーの窓を、画面の上と同じ位置に重ねて PNG で残す (ポップオーバーは別の窓なので、
    /// メインの窓だけを撮ると写らない)。重ねられない時は、メインの窓だけ。出力の行を返す
    private func compositeShot(_ name: String, main: NSWindow, overlay: NSWindow?, to directory: URL) -> String {
        // 描く直前に、窓の中身が窓の高さに収まっているかを見る (UILoadLayoutWatch.swift。重ねられずに shot へ回る時は、そこでも見る)
        LayoutWatch.look(fitting: true, scene: "draw \(name).png")
        guard let overlay, let mainView = main.contentView?.superview ?? main.contentView,
              let overView = overlay.contentView?.superview ?? overlay.contentView,
              let mainRep = Self.bitmap(of: mainView), let overRep = Self.bitmap(of: overView) else {
            return shot(name, in: main, to: directory) + (overlay == nil ? " (no popover window to add)" : "")
        }
        // ポップオーバーは窓の外へはみ出す事があるので、両方の窓を包む大きさにする (画面の上の位置。どちらも左下が原点)
        let union = main.frame.union(overlay.frame)
        let size = union.size
        let scale = mainView.bounds.width > 0 ? Double(mainRep.pixelsWide) / mainView.bounds.width : 2
        guard let canvas = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int((size.width * scale).rounded()),
                                            pixelsHigh: Int((size.height * scale).rounded()), bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0) else {
            return shot(name, in: main, to: directory) + " (could not add the popover)"
        }
        // 大きさ (pt) は、描く場所を作る前に入れる (後で入れると、描く場所が画素の数で測り、絵が左下の 1/4 に縮む)
        canvas.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: canvas) else {
            return shot(name, in: main, to: directory) + " (could not add the popover)"
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        mainRep.draw(in: NSRect(x: main.frame.minX - union.minX, y: main.frame.minY - union.minY,
                                width: mainView.bounds.width, height: mainView.bounds.height))
        let rect = NSRect(x: overlay.frame.minX - union.minX, y: overlay.frame.minY - union.minY,
                          width: overView.bounds.width, height: overView.bounds.height)
        overRep.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        let file = name + ".png"
        guard let data = canvas.representation(using: .png, properties: [:]) else {
            return "UI LOAD: screenshot failed \(file): the picture could not be made into a PNG"
        }
        do {
            try data.write(to: directory.appendingPathComponent(file))
        } catch {
            return "UI LOAD: screenshot failed \(file): \(error.localizedDescription)"
        }
        return "UI LOAD: screenshot \(file) \(canvas.pixelsWide)x\(canvas.pixelsHigh) (window frame with the popover)"
    }

    /// view を描いた絵 (描けなければ nil)
    private static func bitmap(of view: NSView) -> NSBitmapImageRep? {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0, let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else {
            return nil
        }
        view.cacheDisplay(in: bounds, to: rep)
        return rep
    }

    /// 描いた知らせの様子 (報告の文)
    private func describe(_ seen: SpokenLanguageNoticeSeen?, job: Job) -> String {
        guard let seen else { return "not shown" }
        return "\"\(seen.title)\" button \(seen.button.map { "\"\($0)\"" } ?? "none")"
            + (seen.jobID == job.id ? "" : " (another result)")
    }

    /// 描いたポップオーバーの中身 (報告の文)
    private func describe(_ details: LanguageDetailsSeen?) -> String {
        guard let details else { return "details not drawn" }
        return "headline \"\(details.headline)\", \"\(details.setting)\", score rows \(details.scoreRows), "
            + "window rows \(details.windowRows), more \(details.more.map { "\"\($0)\"" } ?? "none"), "
            + "footer \(details.footer.map { "\"\($0)\"" } ?? "none")"
    }

    private func finishLanguage(_ lines: [String], failure: String?) -> (lines: [String], failed: Bool) {
        (lines + [failure.map { "LANGUAGE CHECK FAILED: \($0)" } ?? "LANGUAGE CHECK OK"], failure != nil)
    }
}
