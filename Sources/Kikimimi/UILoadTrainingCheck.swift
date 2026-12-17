// 窓「育成」の確認 (TRAINING CHECK): 窓を開き、3 つの項目 (概要・テスト・履歴) を選び、部品が在る事、
// 概要の部品の値が今の設定と合う事・解説の箱・設定の窓へ跳ぶ行、履歴の保存・今との違い・戻す (確かめの紙 → 戻す →
// 値と設定の窓の欄が戻り、「戻す前」の版が出来る)・仕事中は戻せない事・名前を変える・消す、13 の画面の言語での
// はみ出し・切れを見る。絵 79〜83。
// LLM もネットも使わない。版とテストの結果は、一時のフォルダに置く (本物の ModelVersions・ExamResults には書かない。
// 始める前と後の中身を比べて、変わっていない事を出す)。失敗した時の終了コードは、設定の確認と同じ (UILoadExit.library)

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 確かめて、出力の行と失敗したかを返す。`screenshots` があれば、絵 79〜83 を残す
    func trainingCheck(screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("training check")
        let started = UILoadSelfTest.now()
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("TRAINING: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        if let screenshots {
            try? FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        }
        // 本物の置き場 (台帳と同じ親の下) の、始める前の中身。見張りを確かめる時は、一時のフォルダを見る (下の watchProbe)
        let realRoot = Self.watchProbe ?? model.ledgerURL.deletingLastPathComponent()
        let realBefore = Self.trainingSnapshot(realRoot)
        // 版と結果は、一時のフォルダに置く
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-training-check-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        // 確認の間だけ変える物の、始める前の値
        let languageBefore = model.uiLanguage
        let tabBefore = model.settingsTab
        let translationBefore = model.translationInstructions
        let sectionBefore = model.training.section
        let importingBefore = model.importingAdapter
        let noticeBefore = model.training.notice
        // 確認用の「文字起こし中」の結果は、戻すのを止める (それは正しい)。戻す段の間だけ「中止」にし、終わりに戻す
        // (「終わった」にすると、ライブラリに保存されるので、中止にする)
        let busyJobs = model.jobs.filter { $0.isActive }
        let busyStatus = busyJobs.map(\.status)
        LayoutWatch.paused = true
        defer {
            for (job, status) in zip(busyJobs, busyStatus) { job.status = status }
            LayoutWatch.paused = false
            for window in TrainingWindow.all() { window.close() }
            for window in settingsWindows() { window.close() }
            model.uiLanguage = languageBefore
            model.settingsTab = tabBefore
            model.translationInstructions = translationBefore
            model.training.section = sectionBefore
            model.importingAdapter = importingBefore
            model.training.notice = noticeBefore
            model.training.sheet = nil
            model.training.shownResultID = nil
            model.training.compareResultID = nil
            model.training.examNotice = nil
            model.training.missingRoles = [:]
            model.training.verdicts = [:]
            model.training.ownExam = nil
            model.training.use(root: nil)
            try? FileManager.default.removeItem(at: temp)
        }
        model.training.use(root: temp)
        model.training.notice = nil

        // 1. 日本語の画面で、窓を開き、3 つの項目を順に選ぶ
        model.uiLanguage = .ja
        model.training.section = .overview
        model.translationInstructions = "敬語で訳してください。" // l10n: keep (確認が入れる文)
        await settle()
        AppDelegate.shared?.openTrainingWindow?()
        _ = await SelfTestUI.wait(seconds: 10) { trainingWindow() != nil }
        await settle()
        guard let opened = trainingWindow() else {
            step("the Training window opens", false, "no Training window")
            return finishTraining(lines, failure: failure, started: started, realRoot: realRoot, realBefore: realBefore)
        }
        // 題の帯が中身と重ならない形か (中身が題の帯の下まで伸びると、スクロールした字が題の字と重なる)
        step("the title bar does not overlap the content", !opened.styleMask.contains(.fullSizeContentView),
             "fullSizeContentView \(opened.styleMask.contains(.fullSizeContentView) ? "on" : "off"), "
                + "titlebarAppearsTransparent \(opened.titlebarAppearsTransparent)")
        let content = opened.contentLayoutRect.size
        step("the Training window opens at its fixed size",
             abs(content.width - SettingsView.windowSize.width) <= 1 && abs(content.height - SettingsView.windowSize.height) <= 1,
             "content \(Int(content.width))x\(Int(content.height)) pt")
        var problems = LayoutProblems()
        var tally = WidthTally()
        var leaves = 0
        var how: [String] = []
        var missingParts: [String] = []
        for (index, section) in TrainingSection.allCases.enumerated() {
            Self.live("training: ja, select \(section.markName)")
            guard let window = trainingWindow() else { break }
            how.append(await selectTraining(section, index: index, in: window))
            guard let window = trainingWindow() else { break }
            missingParts += await missingTraining(section, in: window, language: "ja")
            look(window, scene: "training ja \(section.markName)", problems: &problems, tally: &tally, leaves: &leaves)
            if section == .overview, let screenshots {
                await scrollForm(in: window, toBottom: false)
                lines.append(shot("79-training-overview", in: window, to: screenshots))
            }
        }
        step("the sidebar selects the 3 panes in Japanese",
             how.count == TrainingSection.allCases.count && how.allSatisfy { $0.hasPrefix("sidebar") }, how.joined(separator: ", "))
        step("each pane shows its main parts in Japanese", missingParts.isEmpty,
             missingParts.isEmpty ? "all found" : "missing: " + missingParts.joined(separator: ", "))

        // 2. 概要: 部品の値・解説の箱・跳ぶ行
        await overviewSteps(step: step, note: { lines.append($0) }, screenshots: screenshots)
        // 状態に入る設定は、どれも値を読めて、同じ値を書ける。入らない設定は、読めず・書けない
        stateKeysStep(step: step)

        // 3〜6. 履歴
        await historySteps(step: step, note: { lines.append($0) }, screenshots: screenshots, busyJobs: busyJobs,
                           problems: &problems, tally: &tally, leaves: &leaves)

        // 9〜12. テスト (偽の LLM で 4 回。UILoadTrainingTestCheck.swift)
        let testStarted = UILoadSelfTest.now()
        await trainingTestSteps(step: step, note: { lines.append($0) }, screenshots: screenshots)
        lines.append(String(format: "TRAINING:   the test steps took %.1f s",
                            UILoadSelfTest.seconds(from: testStarted, to: UILoadSelfTest.now())))

        // 7. 13 の画面の言語で、3 つの項目を見る。絵 83 は言語ごとの「概要」、絵 87 は言語ごとの「テスト」(悪くなった結果)
        let languagesStarted = UILoadSelfTest.now()
        var missingInLanguages: [String] = []
        var unmeasured: [String] = []
        var clipped: [String] = []
        // 窓の題 (画面の言語に合わせて変わるか。言語ごとに、題と、その言語の「育成」の文)
        var wrongTitles: [String] = []
        for language in UILanguage.allCases {
            let code = language.rawValue
            Self.live("training: language \(code)")
            UILoadHooks.settingsSidebarClipped = []
            UILoadHooks.settingsSidebarMeasured = []
            model.uiLanguage = language
            await settle()
            if let window = trainingWindow(), window.title != L("Training") {
                wrongTitles.append("\(code): “\(window.title)” (expected “\(L("Training"))”)")
            }
            for (index, section) in TrainingSection.allCases.enumerated() {
                guard let window = trainingWindow() else { break }
                _ = await selectTraining(section, index: index, in: window)
                guard let window = trainingWindow() else { break }
                missingInLanguages += await missingTraining(section, in: window, language: code)
                look(window, scene: "training \(code) \(section.markName)", problems: &problems, tally: &tally, leaves: &leaves)
                if section == .overview, let screenshots {
                    await scrollForm(in: window, toBottom: false)
                    lines.append(shot("83-training-overview-\(code)", in: window, to: screenshots))
                }
                if section == .test, let screenshots {
                    await scrollForm(in: window, toBottom: true)
                    lines.append(shot("87-training-test-\(code)", in: window, to: screenshots))
                    await scrollForm(in: window, toBottom: false)
                }
            }
            let titles = TrainingSection.allCases.map(\.title)
            let notMeasured = titles.filter { !UILoadHooks.settingsSidebarMeasured.contains($0) }
            if !notMeasured.isEmpty { unmeasured.append("\(code): " + notMeasured.joined(separator: ", ")) }
            let cut = titles.filter { UILoadHooks.settingsSidebarClipped.contains($0) }
            if !cut.isEmpty { clipped.append("\(code): " + cut.joined(separator: ", ")) }
        }
        let languagesSeconds = UILoadSelfTest.seconds(from: languagesStarted, to: UILoadSelfTest.now())
        step("each pane shows its main parts in every screen language", missingInLanguages.isEmpty,
             missingInLanguages.isEmpty ? "\(UILanguage.allCases.count) languages"
                : "missing: " + missingInLanguages.prefix(12).joined(separator: ", "))
        step("the window title follows the screen language", wrongTitles.isEmpty,
             wrongTitles.isEmpty ? "\(UILanguage.allCases.count) languages" : wrongTitles.prefix(6).joined(separator: ", "))
        step("the sidebar names fit in two lines in every screen language", unmeasured.isEmpty && clipped.isEmpty,
             (clipped.isEmpty ? "none cut" : "cut: " + clipped.joined(separator: "; "))
                + (unmeasured.isEmpty ? "" : ", not measured: " + unmeasured.joined(separator: "; ")))
        step("no layout problems in the Training window (every pane, every screen language, the Japanese confirm sheet)",
             problems.isEmpty,
             "\(tally.scenes) scenes, \(tally.leaves) leaves outside scroll views, \(leaves) leaves in scroll views"
                + (problems.isEmpty ? "" : "; " + problems.texts(limit: 8).joined(separator: "; ")))
        lines.append(String(format: "TRAINING:   the 13 screen languages took %.1f s", languagesSeconds))
        return finishTraining(lines, failure: failure, started: started, realRoot: realRoot, realBefore: realBefore)
    }

    // MARK: 概要

    private func overviewSteps(step: (String, Bool, String) -> Void, note: (String) -> Void, screenshots: URL?) async {
        guard await openTraining(.overview) != nil else {
            step("the Overview pane opens", false, "no Training window")
            return
        }
        // (a) 部品の値: 前の値を消し、項目を開き直して、行を作り直させる (前の段の値を読まないため)。
        // 上から下まで動かして、全部の行を作らせ、行の文を丸ごと比べる
        UILoadHooks.trainingPartsSeen = [:]
        _ = await openTraining(.history)
        guard let window = await openTraining(.overview) else {
            step("the Overview pane opens again", false, "no Training window")
            return
        }
        await scrollForm(in: window, toBottom: true)
        await scrollForm(in: window, toBottom: false)
        _ = await SelfTestUI.wait(seconds: 5) { UILoadHooks.trainingPartsSeen.count == 6 }
        let seen = UILoadHooks.trainingPartsSeen
        let memory = seen["memory"] ?? []
        let dictionary = seen["dictionary"] ?? []
        let translationLine = memory.first { $0.hasPrefix(MemoryRole.translation.title) } ?? ""
        let expectedTranslation = L("%1$@: %2$@", MemoryRole.translation.title,
                                    LPlural(model.translationInstructions.count, one: "%d character", other: "%d characters"))
        let expectedCorrections = LPlural(model.ledger.corrections.count, one: "%d learned correction", other: "%d learned corrections")
        let memoryOK = translationLine == expectedTranslation
        let dictionaryOK = dictionary.first == expectedCorrections
        let switchesOK = (seen["switches"] ?? []).count == 3
        step("the parts show the current values", memoryOK && dictionaryOK && switchesOK && seen.count == 6,
             "\(seen.count) rows seen; translation memory “\(translationLine)” (expected “\(expectedTranslation)”), "
                + "corrections “\(dictionary.first ?? "-")” (expected “\(expectedCorrections)”), \((seen["switches"] ?? []).count) switches")

        // (b) 解説の箱を開け閉めする
        let openHow = await pressOrHook(mark: "training.overview.guide", in: window) {
            UILoadHooks.setTrainingGuideShown?(true)
        }
        let shown = UILoadHooks.trainingGuideShown
        if let screenshots, shown, let window = trainingWindow() {
            note(shot("80-training-overview-guide", in: window, to: screenshots))
        }
        let closeHow = await pressOrHook(mark: "training.overview.guide", in: window) {
            UILoadHooks.setTrainingGuideShown?(false)
        }
        step("the guide box opens and closes", shown && !UILoadHooks.trainingGuideShown,
             "opened by \(openHow) (\(shown ? "shown" : "not shown")), closed by \(closeHow) "
                + "(\(UILoadHooks.trainingGuideShown ? "still shown" : "hidden"))")

        // (c) 跳ぶ行: 設定の窓の、その項目が開く
        var jumps: [String] = []
        var jumpsOK = true
        for (mark, tab) in [("memory", SettingsTab.memory), ("dictionary", SettingsTab.dictionary)] {
            for window in settingsWindows() { window.close() }
            model.settingsTab = .general
            await settle()
            guard let window = trainingWindow() else { break }
            var button = SelfTestMark.button("training.jump." + mark, in: window)
            if button == nil {
                await scrollForm(in: window, toBottom: true)
                button = SelfTestMark.button("training.jump." + mark, in: window)
            }
            var pressed = false
            if let button { pressed = SelfTestUI.press(button) }
            _ = await SelfTestUI.wait(seconds: 5) { !settingsWindows().isEmpty }
            // 設定の窓が、その項目を本当に出している (項目の目印が窓に在る)。AppModel の値だけでは見ない
            let paneMark = "settings.pane." + tab.markName
            _ = await SelfTestUI.wait(seconds: 5) {
                settingsWindows().contains { SelfTestMark.frame(of: paneMark, in: $0) != nil }
            }
            await settle()
            let shown = settingsWindows().contains { SelfTestMark.frame(of: paneMark, in: $0) != nil }
            let ok = pressed && shown
            if !ok { jumpsOK = false }
            jumps.append("\(mark): \(button == nil ? "no button" : pressed ? "pressed" : "not pressed"), "
                         + "Settings \(settingsWindows().isEmpty ? "not open" : "open"), \(paneMark) \(shown ? "shown" : "not shown")")
            await scrollForm(in: window, toBottom: false)
        }
        for window in settingsWindows() { window.close() }
        await settle()
        step("the jump links open the right Settings pane", jumpsOK, jumps.joined(separator: "; "))
    }

    /// 状態に入る設定 (`SettingKey.modelStateKeys`) の読み書きが揃っている事
    private func stateKeysStep(step: (String, Bool, String) -> Void) {
        var broken: [String] = []
        for key in SettingKey.allCases {
            let value = model.modelStateValue(key)
            if SettingKey.modelStateKeys.contains(key) {
                guard let value else { broken.append("\(key.rawValue): no value"); continue }
                if !model.applyModelStateValue(key, value) { broken.append("\(key.rawValue): not written") }
                if model.modelStateValue(key) != value { broken.append("\(key.rawValue): changed by writing the same value") }
            } else {
                if value != nil { broken.append("\(key.rawValue): has a value") }
                if model.applyModelStateValue(key, .bool(true)) { broken.append("\(key.rawValue): written") }
            }
        }
        step("the settings in the model state can be read and written back", broken.isEmpty,
             "\(SettingKey.modelStateKeys.count) state keys of \(SettingKey.allCases.count)"
                + (broken.isEmpty ? "" : "; " + broken.prefix(6).joined(separator: ", ")))
    }

    // MARK: 履歴

    private func historySteps(step: (String, Bool, String) -> Void, note: (String) -> Void, screenshots: URL?, busyJobs: [Job],
                              problems: inout LayoutProblems, tally: inout WidthTally, leaves: inout Int) async {
        guard let window = await openTraining(.history) else {
            step("the History pane opens", false, "no Training window")
            return
        }
        // 3. 今の状態を保存 → 一覧に 1 つ増える
        let saveLabel = "確認の保存" // l10n: keep (確認が入れる札)
        let firstText = model.translationInstructions
        let countBefore = model.training.versions.count
        let saved = await typeIntoTrainingSheet(mark: "training.history.save", text: saveLabel, in: window)
        _ = await SelfTestUI.wait(seconds: 10) { model.training.versions.count == countBefore + 1 && !model.training.isWorking }
        await settle()
        let savedInfo = model.training.versions.first
        step("“Save the current state…” adds one saved state",
             saved == nil && model.training.versions.count == countBefore + 1 && savedInfo?.label == saveLabel
                && savedInfo?.origin == .manual,
             "\(saved ?? "typed and saved"); \(countBefore) → \(model.training.versions.count) states, "
                + "label “\(savedInfo?.label ?? "-")”, origin \(savedInfo?.origin.rawValue ?? "-")")
        // 翻訳のメモリを書き換える → 今との違いに出る
        let changedText = "くだけた文体で訳してください。" // l10n: keep (確認が入れる文)
        model.translationInstructions = changedText
        if let id = savedInfo?.id { UILoadHooks.setTrainingSelection?(id) }
        UILoadHooks.trainingDiffSeen = nil
        let name = model.trainingSettingName(SettingKey.translationInstructions.rawValue)
        _ = await SelfTestUI.wait(seconds: 5) { UILoadHooks.trainingDiffSeen?.contains { $0.hasPrefix(name) } == true }
        await settle()
        let diff = UILoadHooks.trainingDiffSeen ?? []
        step("the differences from now show the changed memory", diff.contains { $0.hasPrefix(name) },
             diff.isEmpty ? "no lines" : "\(diff.count) lines: " + diff.prefix(3).joined(separator: " / "))
        if let screenshots, let window = trainingWindow() {
            note(shot("81-training-history", in: window, to: screenshots))
        }

        // 4. 戻す: 確かめの紙 → 「戻す」→ 値が戻る・「戻す前」の版が 1 つ出来る・設定の窓の欄も戻る
        // 確認用の「文字起こし中」の結果が在る間は戻せない事を先に見て、その結果を「中止」にしてから戻す
        let blockedByJob = model.trainingBlockedReason
        let transcribing = L("You cannot go back during transcription.")
        if !busyJobs.isEmpty {
            _ = await SelfTestUI.wait(seconds: 5) { UILoadHooks.trainingBlockedSeen == transcribing }
            await settle()
            let button = trainingWindow().flatMap { SelfTestMark.button("training.history.restore", in: $0) }
            let reasonShown = trainingWindow().map { SelfTestMark.frame(of: "training.history.blocked", in: $0) != nil } ?? false
            step("during transcription, the go-back button is disabled and says why",
                 button?.isEnabled == false && reasonShown && UILoadHooks.trainingBlockedSeen == transcribing,
                 "button \(button.map { $0.isEnabled ? "enabled" : "disabled" } ?? "not found"), "
                    + "reason \(reasonShown ? "shown" : "not shown"): “\(UILoadHooks.trainingBlockedSeen ?? "-")”")
        }
        for job in busyJobs { job.status = .cancelled }
        await settle()
        note("TRAINING:   before going back: \(busyJobs.count) running self-test jobs blocked it (“\(blockedByJob ?? "-")”), "
             + "now \(model.trainingBlockedReason.map { "still blocked: “\($0)”" } ?? "not blocked")")
        let versionsBefore = model.training.versions.count
        var restoreHow = "no button"
        trainingWindow()?.makeKeyAndOrderFront(nil)
        await settle()
        if let window = trainingWindow(), let button = SelfTestMark.button("training.history.restore", in: window) {
            restoreHow = SelfTestUI.press(button) ? "pressed" : "not pressed"
        }
        var sheetShown = await SelfTestUI.wait(seconds: 5) {
            trainingWindow()?.attachedSheet != nil && UILoadHooks.trainingConfirmSeen != nil
        }
        if !sheetShown {
            // 紙が付かない時は、アプリを前に出して、もう少し待つ
            NSApp.activate(ignoringOtherApps: true)
            trainingWindow()?.makeKeyAndOrderFront(nil)
            restoreHow += ", then activated the app"
            sheetShown = await SelfTestUI.wait(seconds: 5) {
                trainingWindow()?.attachedSheet != nil && UILoadHooks.trainingConfirmSeen != nil
            }
        }
        await settle()
        let confirm = UILoadHooks.trainingConfirmSeen ?? []
        step("“Go back to this state…” shows the confirm sheet with the change",
             sheetShown && confirm.contains { $0.hasPrefix(name) },
             "\(restoreHow); sheet \(sheetShown ? "shown" : "not shown"), \(confirm.count) lines"
                + (confirm.isEmpty ? "" : ": " + confirm.prefix(2).joined(separator: " / ")))
        if let window = trainingWindow(), let sheet = window.attachedSheet {
            look(sheet, scene: "training ja restore confirm", problems: &problems, tally: &tally, leaves: &leaves)
            if let screenshots { note(compositeShot("82-training-restore-confirm", main: window, overlay: sheet, to: screenshots)) }
            var goHow = "no default button"
            if let button = await SelfTestUI.sheetButton(in: { trainingWindow() }, find: { SelfTestUI.defaultButton(in: $0) }) {
                goHow = SelfTestUI.press(button) ? "pressed" : "not pressed"
            }
            _ = await SelfTestUI.wait(seconds: 10) {
                !model.training.isRestoring && model.training.versions.count == versionsBefore + 1
            }
            await settle()
            let made = model.training.versions.first
            let valueBack = model.translationInstructions == firstText
            // 設定の窓の「メモリ」の欄も戻っている
            var fieldText = "-"
            AppDelegate.shared?.openSettingsWindow?()
            _ = await SelfTestUI.wait(seconds: 5) { !settingsWindows().isEmpty }
            await settle()
            if let settings = await open(.memory), let editor = await findEditor(for: .translation, in: settings) {
                fieldText = editor.string
            }
            for window in settingsWindows() { window.close() }
            await settle()
            step("“Go back” restores the memory and keeps the state before going back",
                 valueBack && made?.origin == .beforeRestore && versionsBefore + 1 == model.training.versions.count
                    && fieldText == firstText,
                 "\(goHow); memory \(valueBack ? "restored" : "not restored"), \(versionsBefore) → \(model.training.versions.count) states, "
                    + "newest origin \(made?.origin.rawValue ?? "-"), Settings field \(fieldText == firstText ? "restored" : "“\(fieldText)”")")
            // 戻した後: 戻した版を選ぶと「今の状態と同じです。」、知らせに「まだ違う所」が無い
            let notice = model.training.notice ?? ""
            let expectedNotice = savedInfo.map { L("Went back to “%@”.", model.trainingTitle(of: $0)) } ?? "-"
            let stillDifferent = savedInfo.map { L("Went back to “%@”, but some parts are still different:", model.trainingTitle(of: $0)) } ?? "-"
            UILoadHooks.trainingDiffSeen = nil
            if let id = savedInfo?.id { UILoadHooks.setTrainingSelection?(id) }
            _ = await SelfTestUI.wait(seconds: 5) { UILoadHooks.trainingDiffSeen != nil }
            await settle()
            let after = UILoadHooks.trainingDiffSeen
            step("after going back, the restored state is the same as now",
                 after == [] && notice.hasPrefix(expectedNotice) && !notice.contains(stillDifferent),
                 "differences \(after.map { $0.isEmpty ? "none" : "\($0.count) lines: " + $0.prefix(2).joined(separator: " / ") } ?? "not shown"), "
                    + "notice “\(notice.replacingOccurrences(of: "\n", with: " / "))”")
        } else {
            step("“Go back” restores the memory and keeps the state before going back", false, "no confirm sheet")
        }

        // 5. 仕事中の印を立てると、戻すボタンが押せず、理由が出る
        model.importingAdapter = true
        _ = await SelfTestUI.wait(seconds: 5) {
            UILoadHooks.trainingBlockedSeen != nil && UILoadHooks.trainingBlockedSeen == model.trainingBlockedReason
        }
        await settle()
        let blockedButton = trainingWindow().flatMap { SelfTestMark.button("training.history.restore", in: $0) }
        let reason = UILoadHooks.trainingBlockedSeen
        step("while busy, the go-back button is disabled with a reason",
             blockedButton?.isEnabled == false && reason != nil,
             "button \(blockedButton.map { $0.isEnabled ? "enabled" : "disabled" } ?? "not found"), reason “\(reason ?? "-")”")
        model.importingAdapter = false
        await settle()

        // 6. 名前を変える・消す (選んでいるのは、いちばん新しい「戻す前」の版)
        let renameLabel = "名前を変えた版" // l10n: keep (確認が入れる札)
        let target = model.training.versions.first
        if let id = target?.id { UILoadHooks.setTrainingSelection?(id) }
        await settle()
        var renamed = "no window"
        if let window = trainingWindow() {
            renamed = await typeIntoTrainingSheet(mark: "training.history.rename", text: renameLabel, in: window) ?? "typed and saved"
        }
        _ = await SelfTestUI.wait(seconds: 5) { model.training.versions.first { $0.id == target?.id }?.label == renameLabel }
        let newLabel = model.training.versions.first { $0.id == target?.id }?.label
        let countBeforeDelete = model.training.versions.count
        var deleteHow = "no button"
        if let window = trainingWindow(), let button = SelfTestMark.button("training.history.delete", in: window),
           SelfTestUI.press(button) {
            let alert = await SelfTestUI.wait(seconds: 5) { trainingWindow()?.attachedSheet != nil }
            if alert, let confirmButton = await SelfTestUI.sheetButton(in: { trainingWindow() },
                                                                       find: { SelfTestUI.button(titled: L("Delete"), in: $0) }) {
                deleteHow = SelfTestUI.press(confirmButton) ? "confirmed" : "not confirmed"
            } else {
                deleteHow = alert ? "no delete button on the alert" : "no alert"
            }
        }
        _ = await SelfTestUI.wait(seconds: 5) { model.training.versions.count == countBeforeDelete - 1 }
        await settle()
        note("TRAINING:   sheets: " + (trainingSheetHow.isEmpty ? "none shown" : trainingSheetHow.joined(separator: "; ")))
        step("rename and delete a saved state",
             newLabel == renameLabel && model.training.versions.count == countBeforeDelete - 1
                && !model.training.versions.contains { $0.id == target?.id },
             "rename: \(renamed), label “\(newLabel ?? "-")”; delete: \(deleteHow), \(countBeforeDelete) → \(model.training.versions.count) states")
    }

    // MARK: 部品

    /// 窓「育成」(画面に出ている物)
    func trainingWindow() -> NSWindow? {
        TrainingWindow.all().first { $0.isVisible }
    }

    /// 項目を開いて、その窓を返す
    func openTraining(_ section: TrainingSection) async -> NSWindow? {
        guard let window = trainingWindow() else { return nil }
        _ = await selectTraining(section, index: TrainingSection.allCases.firstIndex(of: section) ?? 0, in: window)
        return trainingWindow()
    }

    /// 左の列の表の行を選ぶ。選べなければ、AppModel の値で開く。どちらで行ったかの文を返す
    func selectTraining(_ section: TrainingSection, index: Int, in window: NSWindow) async -> String {
        if model.training.section == section {
            await settle()
            return "sidebar (already \(section.markName))"
        }
        if let content = window.contentView, let mark = SelfTestMark.frame(of: "training.sidebar", in: window),
           let table = SelfTestUI.descendants(of: content).compactMap({ $0 as? NSTableView }).first(where: { table in
               let frame = SelfTestUI.screenFrame(of: table.enclosingScrollView ?? table)
               return mark.insetBy(dx: -2, dy: -2).contains(NSPoint(x: frame.midX, y: frame.midY))
           }), index < table.numberOfRows {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            await settle()
            if model.training.section == section { return "sidebar row \(index)" }
        }
        model.training.section = section
        await settle()
        return "model value (\(section.markName))"
    }

    /// 項目の主な部品のうち、見つからない物 (概要は、下の部品を見るために、下へ動かしてから見て、上へ戻す)
    private func missingTraining(_ section: TrainingSection, in window: NSWindow, language: String) async -> [String] {
        func absent(_ marks: [String]) -> [String] {
            marks.filter { SelfTestMark.frame(of: $0, in: window) == nil }.map { "\(language) \(section.markName): \($0)" }
        }
        var out = absent(["training.sidebar", "training.pane." + section.markName])
        switch section {
        case .overview:
            out += absent(["training.part.base", "training.part.adapters", "training.overview.guide"])
            await scrollForm(in: window, toBottom: true)
            out += absent(["training.part.switches", "training.overview.save"])
            await scrollForm(in: window, toBottom: false)
        case .test:
            out += absent(["training.test.intro", "training.test.choice.short"])
        case .history:
            out += absent(["training.history.save"])
            out += absent([model.training.versions.isEmpty ? "training.history.empty" : "training.history.list"])
        }
        return out
    }

    /// 目印のボタンで紙を出し、欄に文を入れて、紙の既定のボタンを押す。出来なければ、その訳の文 (出来たら nil)
    private func typeIntoTrainingSheet(mark: String, text: String, in window: NSWindow) async -> String? {
        // 紙は、前に出ている窓にしか付かない事が在るので、先に前へ出す
        window.makeKeyAndOrderFront(nil)
        await settle()
        guard let button = SelfTestMark.button(mark, in: window), SelfTestUI.press(button) else { return "the \(mark) button was not pressed" }
        var shownAfter = "the press"
        if !(await SelfTestUI.wait(seconds: 3, until: { window.attachedSheet != nil })) {
            // 紙が付かない時は、アプリを前に出して、もう少し待つ (どちらで出たかを、出力に書く)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            shownAfter = "activating the app"
            _ = await SelfTestUI.wait(seconds: 3) { window.attachedSheet != nil }
        }
        guard let sheet = window.attachedSheet else {
            let others = NSApplication.shared.windows.filter { $0.isVisible && $0 !== window }
                .map { "\(type(of: $0))\($0.sheetParent != nil ? " (sheet)" : "")" }
            return "the sheet is not shown (app active \(NSApp.isActive), window key \(window.isKeyWindow), "
                + "sheet content \(UILoadHooks.trainingSheetShown ?? "none"), other windows: " + others.joined(separator: ", ") + ")"
        }
        trainingSheetHow.append("\(mark): shown after \(shownAfter)")
        await settle()
        guard let field = SelfTestUI.field(labeled: L("Name (optional)"), in: sheet) ?? SelfTestUI.editableFields(in: sheet).first,
              SelfTestUI.focus(field), SelfTestUI.replaceFocusedText(with: text, in: sheet) else {
            sheet.sheetParent?.endSheet(sheet)
            return "could not type into the sheet"
        }
        await settle()
        guard let save = SelfTestUI.defaultButton(in: sheet), SelfTestUI.press(save) else { return "the save button was not pressed" }
        _ = await SelfTestUI.wait(seconds: 5) { window.attachedSheet == nil }
        await settle()
        return nil
    }

    /// 紙がどの道で出たか (出力に書く)
    @MainActor static var trainingSheetHowStore: [String] = []
    var trainingSheetHow: [String] {
        get { Self.trainingSheetHowStore }
        set { Self.trainingSheetHowStore = newValue }
    }

    /// 置き場の中身 (道 → 大きさと日付)。ModelVersions と ExamResults の下だけ
    /// 見張りを確かめる時 (環境変数 KIKIMIMI_TRAINING_WATCH_PROBE=1) だけ、本物の置き場の代わりに見る一時のフォルダ。
    /// 確認の終わりに、その下に空のファイルを 1 つ作る (touchProbe) ので、見張りが働けば「CHANGED」になり、確認は落ちる。
    /// 本物の置き場には何も作らない
    static let watchProbe: URL? = {
        guard ProcessInfo.processInfo.environment["KIKIMIMI_TRAINING_WATCH_PROBE"] == "1" else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-watch-probe-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// 見張りの確かめ: 見ている (一時の) 根の下の ModelVersions に、空のファイルを 1 つ作る
    static func touchProbe(_ root: URL) {
        let folder = root.appendingPathComponent(TrainingStore.versionsFolder, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("probe-\(UUID().uuidString)").path, contents: Data())
    }

    /// 本物の置き場の行: 見た根の絶対パス・それが本物の置き場 (~/Library/Application Support/Kikimimi) か・
    /// フォルダーが在ったか・前と後で同じか
    static func realStoreLine(_ prefix: String, root: URL, before: [String: String], after: [String: String]) -> String {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Kikimimi", isDirectory: true)
        let isReal = support.map { $0.standardizedFileURL.path == root.standardizedFileURL.path } ?? false
        let place = watchProbe != nil ? "a temporary folder for the watch probe, not the real place"
            : (isReal ? "the real place" : "NOT the real place (\(support?.path ?? "-"))")
        let folders = [TrainingStore.versionsFolder, TrainingStore.resultsFolder].filter {
            fm.fileExists(atPath: root.appendingPathComponent($0, isDirectory: true).path)
        }
        let state: String
        if before == after {
            state = folders.isEmpty ? "unchanged (none exist: no \(TrainingStore.versionsFolder) or \(TrainingStore.resultsFolder) folder)"
                : "unchanged (\(before.count) files in \(folders.joined(separator: ", ")))"
        } else {
            state = "CHANGED (\(before.count) → \(after.count) files)"
        }
        return "\(prefix): real ModelVersions and ExamResults under \(root.path) (\(place)): \(state)"
    }

    static func trainingSnapshot(_ root: URL) -> [String: String] {
        var out: [String: String] = [:]
        for folder in [TrainingStore.versionsFolder, TrainingStore.resultsFolder] {
            let base = root.appendingPathComponent(folder, isDirectory: true)
            guard let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
            else { continue }
            for case let url as URL in walker {
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                out[folder + "/" + url.path.replacingOccurrences(of: base.path, with: "")] =
                    "\(values?.fileSize ?? -1)|\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
            }
        }
        return out
    }

    private func finishTraining(_ lines: [String], failure: String?, started: UInt64, realRoot: URL,
                                realBefore: [String: String]) -> (lines: [String], failed: Bool) {
        var failure = failure
        if Self.watchProbe != nil { Self.touchProbe(realRoot) }
        let realAfter = Self.trainingSnapshot(realRoot)
        let unchanged = realAfter == realBefore
        if !unchanged, failure == nil { failure = "the real ModelVersions and ExamResults changed" }
        let seconds = UILoadSelfTest.seconds(from: started, to: UILoadSelfTest.now())
        return (lines + [Self.realStoreLine("TRAINING", root: realRoot, before: realBefore, after: realAfter),
                         String(format: "TRAINING:   the training check took %.1f s", seconds),
                         failure.map { "TRAINING CHECK FAILED: \($0)" } ?? "TRAINING CHECK OK"], failure != nil)
    }
}
