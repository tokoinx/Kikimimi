// 窓「育成」の確認 (TRAINING CHECK) のうち、項目「テスト」の段 (9〜13): 偽の LLM で短いテストを走らせる →
// 結果が出て置き場に 1 つ増え、「テストの時に自動で保存」の版が出来る / 翻訳のメモリに印の語を書く → 偽の LLM が原文のまま返す →
// 翻訳が「悪くなった」・前と違った行 / 「テストの前の状態に戻す…」→ メモリが戻る → もう 1 度 → 1 回目と比べて「変わらない」/
// 「止める」で止まり、片方の役目だけの結果が残る。絵 84〜87。LLM もネットも使わない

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
        defer {
            standIn.release()
            model.llm.selfTestGenerator = nil
            model.initialPrompt = hintBefore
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

        // 9. 短いテストを走らせる → 進み具合が動く → 結果が出て、置き場に 1 つ増える・「テストの時に自動で保存」の版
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

        // 10. 翻訳のメモリに印の語を書く → 偽の LLM が原文のまま返す → 翻訳が「悪くなった」・前と違った行
        model.translationInstructions = TrainingExamStandIn.marker
        await settle()
        let second = await runTest(standIn: standIn)
        let seen = UILoadHooks.trainingResultSeen ?? []
        let worse = "translation: " + L("Worse")
        _ = await SelfTestUI.wait(seconds: 5) { UILoadHooks.setTrainingLinesShown["translation"] != nil }
        UILoadHooks.setTrainingLinesShown["translation"]?(true)
        _ = await SelfTestUI.wait(seconds: 5) { UILoadHooks.trainingLinesShown.contains("translation") }
        await settle()
        let linesShown = UILoadHooks.trainingLinesShown.contains("translation")
        step("a marker in the translation memory makes the translation worse, with the changed lines",
             second.result != nil && seen.contains(worse) && linesShown,
             "\(second.how); verdicts \(seen.isEmpty ? "none" : seen.joined(separator: ", ")), "
                + "changed lines \(linesShown ? "opened" : "not opened")")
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

        // 11. 「テストの前の状態に戻す…」→ メモリが戻る → もう 1 度 → 1 回目と比べて「変わらない」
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
        if sheet, let window = trainingWindow(), let attached = window.attachedSheet,
           let button = SelfTestUI.defaultButton(in: attached) {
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
        let thirdSeen = UILoadHooks.trainingResultSeen ?? []
        let same = ["audit: " + L("No change"), "translation: " + L("No change")]
        step("going back to the state before the test brings the memory back, and the same test shows no change",
             memoryBack && third.result != nil && thirdSeen == same,
             "\(restoreHow); memory \(memoryBack ? "restored" : "“\(model.translationInstructions)”"), \(third.how); "
                + "compared with the first result: \(thirdSeen.isEmpty ? "none" : thirdSeen.joined(separator: ", "))")

        // 12. 「止める」で止まり、仕事中の印が消える。監査だけ終わった形の結果が残って読める。
        // テストの間は戻せない。戻す間は、テストを始められない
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
        let blockedDuring = model.trainingBlockedReason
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
        let missingShown = trainingWindow().map { SelfTestMark.frame(of: "training.test.missing.translation", in: $0) != nil } ?? false
        model.training.isRestoring = true
        let startWhileRestoring = model.trainingTestBlockedReason
        model.training.isRestoring = false
        step("“Stop” stops the test and keeps the finished role",
             !model.training.isTesting && model.training.results.count == resultsBeforeStop + 1 && partial?.roles == [.audit]
                && missingShown && busyDuring && !model.isBusy
                && blockedDuring == L("You cannot go back during a test.")
                && startWhileRestoring == L("Wait until saving or going back finishes."),
             "\(stopHow); \(resultsBeforeStop) → \(model.training.results.count) results, roles "
                + "\(partial?.roles.map(\.rawValue).joined(separator: "+") ?? "-"), translation note \(missingShown ? "shown" : "not shown"), "
                + "busy during \(busyDuring), after \(model.isBusy); go back during the test: “\(blockedDuring ?? "-")”; "
                + "start while going back: “\(startWhileRestoring ?? "-")”")

        // 13 の言語の絵では、悪くなった結果 (2 回目) を出す
        model.training.shownResultID = second.result?.id
        model.training.compareResultID = nil
        model.translationInstructions = instructionsBefore
        await settle()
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
/// hold() の後は、翻訳の始めの問いで、release() か止める印まで待つ (「止める」を見るため)。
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
        guard let range = prompt.user.range(of: "Lines to translate:\n") else { return "" }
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
        for line in prompt.user[range.upperBound...].split(separator: "\n") {
            guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { continue }
            let number = line[line.index(after: line.startIndex)..<close]
            let source = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
            out.append("[\(number)] " + (copy ? source : "Self-test translation number \(number)."))
        }
        return out.map { $0 + "\n" }.joined()
    }
}
