// 窓「育成」の確認 (TRAINING CHECK) のうち、項目「テスト」の段 (9〜15): 偽の LLM で短いテストを走らせる →
// 結果が出て置き場に 1 つ増え、「テストのために自動で保存」の版が出来る / 翻訳のメモリに印の語を書く → 偽の LLM が原文のまま返す →
// 翻訳が「悪くなった」・前と違った行 / 「テストの前の状態に戻す…」→ メモリが戻る → もう 1 度 → 1 回目と比べて「変わらない」/
// 「中止」で止まり、片方の役目だけの結果が残る / 文字起こし・監査や翻訳が始まると止まる / 読めない結果 / 履歴に無い状態。
// 判定の札・理由の文・ボタンは、画面に描かれた物を見る。絵 84〜87。LLM もネットも使わない

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// テストの段。step で結果を書き、note で行を足す。最後に、13 の言語の絵で出す結果 (悪くなった結果) を選んでおく
    func trainingTestSteps(step: (String, Bool, String) -> Void, note: (String) -> Void, screenshots: URL?) async {
        let standIn = TrainingExamStandIn()
        model.llm.selfTestGenerator = standIn
        let instructionsBefore = model.translationInstructions
        // 語彙のヒントを変えて、履歴に無い状態にする (同じ状態の版が在ると、テストの版は作られず使い回されるため)
        let hintBefore = model.initialPrompt
        model.initialPrompt = "Kikimimi" // l10n: keep (確認が入れる語)
        let runningBefore = running.status
        let postBefore = donePlain.postState
        defer {
            standIn.release()
            model.llm.selfTestGenerator = nil
            model.initialPrompt = hintBefore
            running.status = runningBefore
            donePlain.postState = postBefore
            model.training.isRestoring = false
        }
        guard let window = await openTraining(.test) else {
            step("the Test pane opens", false, "no Training window")
            return
        }
        model.training.examChoice = .short
        model.training.shownResultID = nil
        await settle()
        if let screenshots {
            await scrollForm(in: window, toBottom: false)
            note(shot("84-training-test-start", in: window, to: screenshots))
        }

        // 9. 短いテストを走らせる → 進み具合が動く → 結果が出て、置き場に 1 つ増える・「テストのために自動で保存」の版
        UILoadHooks.trainingProgressSeen = []
        let resultsBefore = model.training.results.count
        let first = await runTest(standIn: standIn)
        // 始める時の状態の版 (同じ状態の自動の版が在れば、作らずに使い回される。その時の出どころは前の物のまま)
        let examVersion = first.result?.versionID.flatMap { id in model.training.versions.first { $0.id == id } }
        let progress = UILoadHooks.trainingProgressSeen
        step("a short test runs and saves a result with its state",
             first.result != nil && model.training.results.count == resultsBefore + 1 && progress.contains { $0 > 0 }
                && examVersion?.origin == .exam && first.result?.roles == [.audit, .translation],
             "\(first.how); \(resultsBefore) → \(model.training.results.count) results, progress shown \(progress.count) times "
                + "(up to \(progress.max() ?? 0) questions), state of the result \(examVersion.map { "in History (origin \($0.origin.rawValue))" } ?? "not in History"), "
                + "roles \(first.result?.roles.map(\.rawValue).joined(separator: "+") ?? "-"), \(first.calls) LLM calls")

        // 10. 翻訳のメモリに印の語を書く → 偽の LLM が原文のまま返す → 翻訳が「悪くなった」(画面の札)・前と違った行 (矢印を押して開く)
        model.translationInstructions = TrainingExamStandIn.marker
        await settle()
        let second = await runTest(standIn: standIn)
        let secondBadges = await drawnVerdicts()
        if let screenshots { Self.dumpAccessibility(of: trainingWindow(), to: screenshots.appendingPathComponent("ax-dump-test.txt")) }
        let worse = L("Worse")
        let opened = await openChangedLines(role: "translation")
        step("a marker in the translation memory makes the translation worse, with the changed lines",
             second.result != nil && secondBadges.texts["translation"] == worse && opened.drawn,
             "\(second.how); badges on screen \(secondBadges.text), changed lines \(opened.how)")
        if let screenshots, let window = trainingWindow() {
            UILoadHooks.setTrainingLinesShown["translation"]?(false)
            await settle()
            note(shot("85-training-test-worse", in: window, to: screenshots))
            UILoadHooks.setTrainingLinesShown["translation"]?(true)
            await settle()
            await scrollForm(in: window, toBottom: true)
            note(shot("86-training-test-lines", in: window, to: screenshots))
            await scrollForm(in: window, toBottom: false)
        }

        // 11. 「テストの前の状態に戻す…」→ メモリが戻る → もう 1 度 → 1 回目と比べて「変わらない」(画面の札)。
        // 悪くない時は、「テストの前の状態に戻す…」が描かれない
        var restoreHow = "no button"
        trainingWindow()?.makeKeyAndOrderFront(nil)
        await settle()
        if let window = trainingWindow() {
            await scrollForm(in: window, toBottom: true)
            if let button = SelfTestMark.button("training.test.restore", in: window) {
                restoreHow = SelfTestUI.press(button) ? "pressed" : "not pressed (\(button.isEnabled ? "enabled" : "disabled"))"
            }
        }
        let sheet = await SelfTestUI.wait(seconds: 5) {
            trainingWindow()?.attachedSheet != nil && UILoadHooks.trainingConfirmSeen != nil
        }
        if sheet, let button = await SelfTestUI.sheetButton(in: { trainingWindow() }, find: { SelfTestUI.defaultButton(in: $0) }) {
            restoreHow += SelfTestUI.press(button) ? ", confirmed" : ", not confirmed"
        } else {
            restoreHow += sheet ? ", no default button" : ", no confirm sheet"
        }
        _ = await SelfTestUI.wait(seconds: 10) {
            !model.training.isRestoring && trainingWindow()?.attachedSheet == nil && model.translationInstructions == instructionsBefore
        }
        await settle()
        let memoryBack = model.translationInstructions == instructionsBefore
        let third = await runTest(standIn: standIn, compareWith: first.result?.id)
        let thirdBadges = await drawnVerdicts()
        let noChange = L("No change")
        let restoreDrawn = await markDrawn("training.test.restore", scrollToBottom: true)
        step("going back to the state before the test brings the memory back, and the same test shows no change",
             memoryBack && third.result != nil && thirdBadges.texts["audit"] == noChange && thirdBadges.texts["translation"] == noChange
                && !restoreDrawn,
             "\(restoreHow); memory \(memoryBack ? "restored" : "“\(model.translationInstructions)”"), \(third.how); "
                + "compared with the first result, badges on screen \(thirdBadges.text); "
                + "“Go back to the state before the test…” \(restoreDrawn ? "drawn (it should not be)" : "not drawn")")

        // 12. 「中止」で止まり、仕事中の印が消える。監査だけ終わった形の結果が残って読める。
        // テストの間は、履歴の「この状態に戻す…」が押せず、理由が描かれる。戻す間は「テストを始める」が押せない
        standIn.hold()
        let resultsBeforeStop = model.training.results.count
        var stopHow = "no start button"
        if let window = trainingWindow() {
            await scrollForm(in: window, toBottom: false)
            if let button = SelfTestMark.button("training.test.start", in: window), SelfTestUI.press(button) {
                stopHow = "started"
            }
        }
        _ = await SelfTestUI.wait(seconds: 20) { model.training.examProgress?.role == .translation && standIn.isHolding }
        let busyDuring = model.isBusy
        // テストの間の、履歴の「この状態に戻す…」(版を 1 つ選んで見る)
        let during = await restoreButtonDuringTest(versionID: first.result?.versionID)
        _ = await openTraining(.test)
        await settle()
        if let window = trainingWindow(), let button = SelfTestMark.button("training.test.stop", in: window) {
            stopHow += SelfTestUI.press(button) ? ", stop pressed" : ", stop not pressed"
        } else {
            stopHow += ", no stop button"
        }
        _ = await SelfTestUI.wait(seconds: 10) { !model.training.isTesting }
        standIn.release()
        _ = await SelfTestUI.wait(seconds: 5) { UILoadHooks.trainingResultSeen != nil && model.training.shownResultID != nil }
        await settle()
        let partial = model.training.shownResultID.flatMap { id in model.training.results.first { $0.id == id } }
        let missingShown = await markDrawn("training.test.missing.translation", scrollToBottom: false)
        // 戻す間: 本物の戻す処理を止めておく手が無いので、確認が「戻している」の印を入れて、画面を見る
        model.training.isRestoring = true
        await settle()
        let whileRestoring = await startButtonState()
        model.training.isRestoring = false
        await settle()
        let waitText = L("Wait until saving or going back finishes.")
        step("“Stop” stops the test and keeps the finished role",
             !model.training.isTesting && model.training.results.count == resultsBeforeStop + 1 && partial?.roles == [.audit]
                && missingShown && busyDuring && !model.isBusy
                && during.ok && !whileRestoring.enabled && whileRestoring.reason == waitText,
             "\(stopHow); \(resultsBeforeStop) → \(model.training.results.count) results, roles "
                + "\(partial?.roles.map(\.rawValue).joined(separator: "+") ?? "-"), translation note \(missingShown ? "drawn" : "not drawn"), "
                + "busy during \(busyDuring), after \(model.isBusy); during the test, History: \(during.how); "
                + "with the going-back mark set by the check: start button \(whileRestoring.enabled ? "enabled" : "disabled"), "
                + "reason \(whileRestoring.source) “\(whileRestoring.reason ?? "-")”")

        // 13. テストの最中の割り込み: (a) 文字起こしが動き出す (b) 監査・翻訳が動き出す → テストが止まり、理由の文が描かれる。
        // 終わった役目 (監査) の結果は残る (「中止」と同じ)
        let byTranscription = await interruptedTest(standIn: standIn, start: { running.status = .running },
                                                    end: { running.status = runningBefore })
        let transcriptionText = L("Transcription started, so the test was stopped.")
        let byPost = await interruptedTest(standIn: standIn, start: {
            donePlain.postState = .running(.translate, message: L("Translating…"), progress: 0.4)
        }, end: { donePlain.postState = postBefore })
        let postText = L("Audit or translation started, so the test was stopped.")
        step("a test stops when transcription, or audit or translation, starts",
             byTranscription.ok && byTranscription.notice == transcriptionText && byPost.ok && byPost.notice == postText,
             "transcription: \(byTranscription.how), notice “\(byTranscription.notice ?? "-")”; "
                + "audit or translation: \(byPost.how), notice “\(byPost.notice ?? "-")”")

        // 14. 読めない結果: 一時の置き場の結果のファイルを壊す → 「この結果を読めませんでした。」が描かれ、回る印は無い。
        // 「前の結果」の「削除…」で消せる
        let unreadable = await unreadableResultStep(id: byPost.resultID)
        step("a result that cannot be read says so, and can be deleted",
             unreadable.ok, unreadable.how)

        // 15. 履歴に無い状態: 悪くなった結果 (2 回目) を出し、比べる相手 (1 回目) の版を消す →
        // 「テストの前の状態に戻す…」が押せず、理由が描かれる
        let notInHistory = await notInHistoryStep(result: second.result?.id, versionID: first.result?.versionID)
        step("when the state before the test is not in History, going back is disabled and says why",
             notInHistory.ok, notInHistory.how)

        // 13 の言語の絵では、悪くなった結果 (2 回目) を出す
        model.training.shownResultID = second.result?.id
        model.training.compareResultID = nil
        model.translationInstructions = instructionsBefore
        await settle()
    }

    // MARK: 段の部品

    /// 結果の判定の札を、画面から読む (役目の名前 → 札の文)。読み上げの木で読めない時は、札が描いた文を使う
    func drawnVerdicts() async -> (texts: [String: String], text: String) {
        guard let window = trainingWindow() else { return ([:], "no window") }
        await scrollForm(in: window, toBottom: false)
        var texts: [String: String] = [:]
        var parts: [String] = []
        for role in ["audit", "translation"] {
            let id = "training.test.verdict." + role
            guard let frame = SelfTestMark.frame(of: id, in: window) else {
                parts.append("\(role): no badge")
                continue
            }
            if let read = Self.accessibleTexts(in: window, within: frame).first {
                texts[role] = read
                parts.append("\(role): \(read) (read from the screen)")
            } else if let drawn = UILoadHooks.trainingBadgeDrawn[role] {
                texts[role] = drawn
                parts.append("\(role): \(drawn) (from the badge view; in its frame the accessibility tree had "
                             + "\(Self.accessibleRoles(in: window, within: frame)))")
            } else {
                parts.append("\(role): badge with no text")
            }
        }
        return (texts, parts.joined(separator: ", "))
    }

    /// 調べる時だけ (環境変数 KIKIMIMI_AX_DUMP=1): 窓の読み上げの木を、役・名前・値・枠つきで全部書き出す。
    /// 札と矢印の目印の枠も、初めに書く (どの要素として入っているかを見るため)
    static func dumpAccessibility(of window: NSWindow?, to url: URL) {
        guard ProcessInfo.processInfo.environment["KIKIMIMI_AX_DUMP"] == "1", let window else { return }
        var out: [String] = []
        for id in ["training.test.verdict.audit", "training.test.verdict.translation", "training.test.lines.translation"] {
            out.append("mark \(id): \(SelfTestMark.frame(of: id, in: window).map { NSStringFromRect($0) } ?? "none")")
        }
        var stack: [(Any, Int)] = [(window, 0)]
        var visited = 0
        while let (next, depth) = stack.popLast(), visited < 20_000 {
            visited += 1
            guard let element = next as? NSAccessibilityProtocol else {
                out.append(String(repeating: " ", count: depth) + "(not an accessibility element: \(type(of: next)))")
                continue
            }
            let role = element.accessibilityRole()?.rawValue ?? "?"
            let label = element.accessibilityLabel() ?? ""
            let value = (element.accessibilityValue() as? String) ?? ""
            let title = element.accessibilityTitle() ?? ""
            out.append(String(repeating: " ", count: depth) + "\(role) label“\(label)” value“\(value)” title“\(title)” "
                       + NSStringFromRect(element.accessibilityFrame()) + " \(type(of: element))")
            if let children = element.accessibilityChildren() {
                stack.append(contentsOf: children.reversed().map { ($0, depth + 1) })
            }
        }
        try? out.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// 窓の読み上げの木から、枠の中の文 (静的な文の要素) を読む
    static func accessibleTexts(in window: NSWindow, within frame: NSRect) -> [String] {
        accessibleElements(in: window, within: frame).compactMap { element in
            guard element.accessibilityRole() == .staticText else { return nil }
            let text = (element.accessibilityValue() as? String) ?? element.accessibilityLabel() ?? ""
            return text.isEmpty ? nil : text
        }
    }

    /// 窓の読み上げの木 (窓から歩く) のうち、中心が枠の中に在る要素
    static func accessibleElements(in window: NSWindow, within frame: NSRect) -> [NSAccessibilityProtocol] {
        var out: [NSAccessibilityProtocol] = []
        var stack: [Any] = [window]
        var visited = 0
        let area = frame.insetBy(dx: -2, dy: -2)
        while let next = stack.popLast(), visited < 20_000 {
            visited += 1
            guard let element = next as? NSAccessibilityProtocol else { continue }
            let box = element.accessibilityFrame()
            if box.width > 0, box.height > 0, area.contains(NSPoint(x: box.midX, y: box.midY)) { out.append(element) }
            if let children = element.accessibilityChildren() { stack.append(contentsOf: children.reversed()) }
        }
        return out
    }

    /// 枠の中の要素の役 (読めなかった時に、出力に書くため)
    static func accessibleRoles(in window: NSWindow, within frame: NSRect) -> String {
        let roles = accessibleElements(in: window, within: frame).prefix(8).map { element in
            (element.accessibilityRole()?.rawValue ?? "?") + "“" + ((element.accessibilityValue() as? String) ?? element.accessibilityLabel() ?? "") + "”"
        }
        return roles.isEmpty ? "nothing" : roles.joined(separator: " ")
    }

    /// 枠の中の、開け閉めの矢印を、読み上げの木から押す。押せたら true
    static func pressDisclosure(in window: NSWindow, within frame: NSRect) -> Bool {
        accessibleElements(in: window, within: frame).contains { element in
            element.accessibilityRole() == .disclosureTriangle && element.accessibilityPerformPress()
        }
    }

    /// 「前と違った行」を、矢印を押して開く (押せない時は、開け閉めの口で開き、そう書く)。中の行が描かれたかも見る
    private func openChangedLines(role: String) async -> (drawn: Bool, how: String) {
        guard let window = trainingWindow() else { return (false, "no window") }
        _ = await SelfTestUI.wait(seconds: 5) { UILoadHooks.setTrainingLinesShown[role] != nil }
        var how: String
        let frame = SelfTestMark.frame(of: "training.test.lines." + role, in: window)
        if let frame, Self.pressDisclosure(in: window, within: frame) {
            how = "opened by pressing the arrow"
        } else {
            UILoadHooks.setTrainingLinesShown[role]?(true)
            how = "opened by the hook (no arrow to press in the accessibility tree; in the frame: "
                + "\(frame.map { Self.accessibleRoles(in: window, within: $0) } ?? "no frame"))"
        }
        _ = await SelfTestUI.wait(seconds: 5) { UILoadHooks.trainingLinesShown.contains(role) }
        await settle()
        let drawn = trainingWindow().map { SelfTestMark.frame(of: "training.test.changedLine", in: $0) != nil } ?? false
        how += drawn ? ", a line drawn inside" : ", no line drawn inside"
        return (drawn, how)
    }

    /// 目印の部品が、今の項目に描かれているか (下まで動かして探す時は、終わりに上へ戻す)
    private func markDrawn(_ id: String, scrollToBottom: Bool) async -> Bool {
        guard let window = trainingWindow() else { return false }
        if SelfTestMark.frame(of: id, in: window) != nil { return true }
        await scrollForm(in: window, toBottom: scrollToBottom)
        let drawn = SelfTestMark.frame(of: id, in: window) != nil
        // 上へ戻し終えてから返す (戻る前に返すと、次の段の初めの読み取りと重なるため)
        await scrollForm(in: window, toBottom: false)
        return drawn
    }

    /// 「テストを始める」の様子 (押せるか・下に描かれた理由の文)
    private func startButtonState() async -> (enabled: Bool, reason: String?, source: String) {
        guard let window = trainingWindow() else { return (false, nil, "no window") }
        await scrollForm(in: window, toBottom: false)
        let button = SelfTestMark.button("training.test.start", in: window)
        guard let frame = SelfTestMark.frame(of: "training.test.blocked", in: window) else {
            return (button?.isEnabled ?? false, nil, "not drawn")
        }
        if let read = Self.accessibleTexts(in: window, within: frame).first {
            return (button?.isEnabled ?? false, read, "drawn, read from the screen")
        }
        return (button?.isEnabled ?? false, model.trainingTestBlockedReason, "drawn, text from the model")
    }

    /// テストの間に、履歴で版を 1 つ選び、「この状態に戻す…」が押せず、理由が描かれる事を見る
    private func restoreButtonDuringTest(versionID: String?) async -> (ok: Bool, how: String) {
        guard await openTraining(.history) != nil else { return (false, "no History pane") }
        if let versionID { UILoadHooks.setTrainingSelection?(versionID) }
        let expected = L("You cannot go back during a test.")
        _ = await SelfTestUI.wait(seconds: 5) { UILoadHooks.trainingBlockedSeen == expected }
        await settle()
        guard let window = trainingWindow() else { return (false, "no window") }
        let button = SelfTestMark.button("training.history.restore", in: window)
        let reasonFrame = SelfTestMark.frame(of: "training.history.blocked", in: window)
        let read = reasonFrame.flatMap { Self.accessibleTexts(in: window, within: $0).first }
        let ok = button?.isEnabled == false && reasonFrame != nil && UILoadHooks.trainingBlockedSeen == expected
        return (ok, "go-back button \(button.map { $0.isEnabled ? "enabled" : "disabled" } ?? "not found"), "
                + "reason \(reasonFrame == nil ? "not drawn" : "drawn") “\(read ?? UILoadHooks.trainingBlockedSeen ?? "-")”")
    }

    /// テストを始め、翻訳で待たせている間に start() で仕事を動かす → テストが止まるのを待つ。end() で仕事を元に戻す。
    /// 結果が 1 つ増え (監査だけ)、仕事中の印が下り、理由の知らせが描かれたら ok
    private func interruptedTest(standIn: TrainingExamStandIn, start: () -> Void, end: () -> Void)
        async -> (ok: Bool, how: String, notice: String?, resultID: String?) {
        standIn.hold()
        defer { standIn.release() }
        let before = model.training.results.count
        _ = await openTraining(.test)
        guard let window = trainingWindow() else { return (false, "no window", nil, nil) }
        await scrollForm(in: window, toBottom: false)
        guard let button = SelfTestMark.button("training.test.start", in: window), SelfTestUI.press(button) else {
            return (false, "not started (\(model.trainingTestBlockedReason ?? "-"))", nil, nil)
        }
        _ = await SelfTestUI.wait(seconds: 20) { model.training.examProgress?.role == .translation && standIn.isHolding }
        start()
        let stopped = await SelfTestUI.wait(seconds: 10) { !model.training.isTesting }
        end()
        standIn.release()
        _ = await SelfTestUI.wait(seconds: 5) { model.training.results.count == before + 1 }
        await settle()
        await scrollForm(in: window, toBottom: false)
        let noticeFrame = SelfTestMark.frame(of: "training.notice", in: window)
        // 知らせの文は、枠の中を読み上げの木から読む。読めない時は、状態 (examNotice) から読み、そう書く
        let readNotice = noticeFrame.flatMap { Self.accessibleTexts(in: window, within: $0).first }
        let notice = readNotice ?? model.training.examNotice
        let noticeSource = noticeFrame == nil ? "not drawn"
            : (readNotice != nil ? "drawn, read from the screen" : "drawn, text from the model state")
        let shown = model.training.shownResultID.flatMap { id in model.training.results.first { $0.id == id } }
        let ok = stopped && model.training.results.count == before + 1 && shown?.roles == [.audit] && noticeFrame != nil
            && !model.training.isTesting
        return (ok, "started, \(stopped ? "stopped" : "not stopped"), \(before) → \(model.training.results.count) results, "
                + "roles \(shown?.roles.map(\.rawValue).joined(separator: "+") ?? "-"), notice \(noticeSource)",
                notice, shown?.id)
    }

    /// 結果のファイルを壊して出す → 「読めませんでした」が描かれ、回る印が無い → 「削除…」で消す
    private func unreadableResultStep(id: String?) async -> (ok: Bool, how: String) {
        guard let id, let store = model.training.resultStore else { return (false, "no result to break") }
        let url = store.directory.appendingPathComponent(id + ".json")
        do {
            try Data("{ broken".utf8).write(to: url)
        } catch {
            return (false, "could not break the file: \(error.localizedDescription)")
        }
        model.training.shownResultID = nil
        await settle()
        model.training.compareResultID = nil
        model.training.shownResultID = id
        _ = await openTraining(.test)
        _ = await SelfTestUI.wait(seconds: 5) {
            trainingWindow().map { SelfTestMark.frame(of: "training.test.unreadable", in: $0) != nil } ?? false
        }
        await settle()
        guard let window = trainingWindow() else { return (false, "no window") }
        let said = SelfTestMark.frame(of: "training.test.unreadable", in: window) != nil
        let spinning = SelfTestMark.frame(of: "training.test.loading", in: window) != nil
        // 「前の結果」の、その行の「削除…」
        let before = model.training.results.count
        var deleteHow = "no delete button"
        await scrollForm(in: window, toBottom: true)
        if let button = SelfTestMark.button("training.test.delete." + id, in: window), SelfTestUI.press(button) {
            let alert = await SelfTestUI.wait(seconds: 5) { trainingWindow()?.attachedSheet != nil }
            if alert, let confirm = await SelfTestUI.sheetButton(in: { trainingWindow() },
                                                                 find: { SelfTestUI.button(titled: L("Delete"), in: $0) }) {
                deleteHow = SelfTestUI.press(confirm) ? "deleted from the list" : "not confirmed"
            } else {
                deleteHow = alert ? "no delete button on the alert" : "no alert"
            }
        }
        _ = await SelfTestUI.wait(seconds: 5) { model.training.results.count == before - 1 }
        await scrollForm(in: window, toBottom: false)
        let gone = model.training.results.count == before - 1 && !FileManager.default.fileExists(atPath: url.path)
        return (said && !spinning && gone,
                "“\(L("Could not read this result."))” \(said ? "drawn" : "not drawn"), spinner \(spinning ? "drawn" : "not drawn"), "
                + "\(deleteHow), \(before) → \(model.training.results.count) results, file \(gone ? "gone" : "still there")")
    }

    /// 悪くなった結果を出し、比べる相手の版を消す → 戻すボタンが押せず、理由が描かれる
    private func notInHistoryStep(result: String?, versionID: String?) async -> (ok: Bool, how: String) {
        guard let result, let versionID else { return (false, "no result or no state") }
        let deleted = model.deleteTrainingVersion(versionID)
        model.training.shownResultID = nil
        await settle()
        model.training.compareResultID = nil
        model.training.shownResultID = result
        UILoadHooks.trainingResultSeen = nil
        _ = await openTraining(.test)
        _ = await SelfTestUI.wait(seconds: 10) { UILoadHooks.trainingResultSeen != nil }
        await settle()
        guard let window = trainingWindow() else { return (false, "no window") }
        await scrollForm(in: window, toBottom: true)
        let button = SelfTestMark.button("training.test.restore", in: window)
        let reasonFrame = SelfTestMark.frame(of: "training.test.notInHistory", in: window)
        let read = reasonFrame.flatMap { Self.accessibleTexts(in: window, within: $0).first }
        await scrollForm(in: window, toBottom: false)
        return (deleted && button?.isEnabled == false && reasonFrame != nil,
                "state \(deleted ? "deleted" : "not deleted"), go-back button \(button.map { $0.isEnabled ? "enabled" : "disabled" } ?? "not found"), "
                + "reason \(reasonFrame == nil ? "not drawn" : "drawn")\(read.map { " “\($0)”" } ?? "")")
    }

    /// 「テストを始める」を押し、終わるのを待つ。結果 (出した物)・押し方・偽の LLM の呼ばれた数を返す
    private func runTest(standIn: TrainingExamStandIn, compareWith: String? = nil) async -> (result: ExamResult?, how: String, calls: Int) {
        let callsBefore = standIn.calls
        let countBefore = model.training.results.count
        UILoadHooks.trainingResultSeen = nil
        var how = "no start button"
        if let window = trainingWindow() {
            window.makeKeyAndOrderFront(nil)
            await scrollForm(in: window, toBottom: false)
            if let button = SelfTestMark.button("training.test.start", in: window) {
                how = SelfTestUI.press(button) ? "started" : "not started (\(button.isEnabled ? "enabled" : "disabled"): "
                    + "\(model.trainingTestBlockedReason ?? "-"))"
            }
        }
        let finished = await SelfTestUI.wait(seconds: 60) {
            !model.training.isTesting && model.training.results.count == countBefore + 1
        }
        how += finished ? ", finished" : ", not finished"
        if let compareWith {
            UILoadHooks.trainingResultSeen = nil
            model.training.compareResultID = compareWith
        }
        _ = await SelfTestUI.wait(seconds: 10) { UILoadHooks.trainingResultSeen != nil }
        await settle()
        let result = model.training.shownResultID.flatMap { try? model.training.resultStore?.load($0) }
        return (finished ? result : nil, how, standIn.calls - callsBefore)
    }
}

/// テストの確認の、LLM の代わり。翻訳の問い (「Lines to translate」の行 [番号] 原文) には、決まった訳の文で答える。
/// 依頼に印の語 (`marker`) が在る時は、原文のまま返す (悪い訳)。監査の見直しは「指摘なし」、評価役は 1、ほかは空。
/// hold() の後は、翻訳の始めの問いで、release() か止める印まで待つ (「中止」を見るため)。
/// 進み具合が画面に出るように、1 回ごとに少し待つ
final class TrainingExamStandIn: TextGenerating, @unchecked Sendable {
    /// 翻訳のメモリに書く印の語
    static let marker = "SELFTEST-COPY-THE-SOURCE" // l10n: keep (確認が入れる印)

    private let lock = NSLock()
    private var count = 0
    private var holding = false
    private var waiting = false

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    /// 翻訳の始めの問いで待っている
    var isHolding: Bool {
        lock.lock()
        defer { lock.unlock() }
        return waiting
    }

    func hold() {
        lock.lock()
        holding = true
        lock.unlock()
    }

    func release() {
        lock.lock()
        holding = false
        lock.unlock()
    }

    var contextLength: Int { 8192 }

    func tokenCount(_ text: String) -> Int { text.utf8.count / 3 + 1 }

    func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String {
        lock.lock()
        count += 1
        lock.unlock()
        Thread.sleep(forTimeInterval: 0.02)
        if prompt.user.contains("Lines to check:\n") { return "END\n" }
        if prompt.grammar == GBNF.choice { return "1" }
        guard let lines = StandInRequest.linesToTranslate(in: prompt.user) else { return "" }
        // 止める確認: 止める印か release() まで待つ
        while true {
            lock.lock()
            let hold = holding
            waiting = hold
            lock.unlock()
            guard hold else { break }
            if shouldCancel() {
                lock.lock()
                waiting = false
                lock.unlock()
                throw LLMError.cancelled
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        let copy = prompt.system.contains(Self.marker) || prompt.user.contains(Self.marker)
        var out: [String] = []
        for line in lines.split(separator: "\n") {
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { continue }
            let number = line[line.index(after: line.startIndex)..<close]
            let source = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
            out.append("[\(number)] " + (copy ? source : "Self-test translation number \(number)."))
        }
        return out.map { $0 + "\n" }.joined()
    }
}
