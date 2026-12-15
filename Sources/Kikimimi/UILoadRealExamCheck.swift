// 本物の LLM で、窓「育成」のテストの道を通す確認 (REAL EXAM CHECK。`--selftest-ui-load … --exam-model <gguf>` の時だけ)。
// 「テストを始める」→ runTrainingExam → LLMService.run → 本物の LlamaEngine → ExamRunner → 結果の保存 → 比べ、を通す。
// 落とすのは配線の事だけ (始まらない・時間までに終わらない・役目や行の数が違う・結果が残らない・中止が効かない・
// 本物の置き場に触った)。LLM の出来と速さでは落とさない (知らせの行に書く)。
// 利用者の物には触らない: LLM は確認の間だけの差し替え口 (UILoadHooks.realExamModel。モデルは読むだけ)、
// 版と結果は一時の置き場、設定は確認用の一時の場所の物

import AppKit
import Foundation
import KikimimiCore

extension UILoadHooks {
    /// 本物の LLM でテストの道を通す確認 (UILoadRealExamCheck) の間だけ、監査・翻訳の LLM にする gguf (読むだけ。設定には書かない)
    static var realExamModel: URL?
}

extension LoadRun {
    /// 確かめて、出力の行と失敗したかを返す。`modelPath` が nil なら飛ばす (SKIPPED の 1 行だけ)。絵は 88・89
    func realExamCheck(modelPath: String?, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        guard let modelPath else { return (["REAL EXAM CHECK SKIPPED (no --exam-model)"], false) }
        let url = URL(fileURLWithPath: (modelPath as NSString).expandingTildeInPath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return (["REAL EXAM CHECK FAILED: model not found: \(url.path)"], true)
        }
        Self.live("real exam check")
        let started = UILoadSelfTest.now()
        var lines: [String] = []
        var failure: String?
        func hard(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("REAL EXAM: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        func info(_ text: String) { lines.append("REAL EXAM INFO: " + text) }
        if let screenshots {
            try? FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        }

        // 本物の置き場の、始める前の中身 (TRAINING と同じ見方)
        let realRoot = Self.watchProbe ?? model.ledgerURL.deletingLastPathComponent()
        let realBefore = Self.trainingSnapshot(realRoot)
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-real-exam-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        // 確認の間だけ変える物の、始める前の値。確認用の「文字起こし中」の結果は、テストを止めるので「中止」にしておく
        let busyJobs = model.jobs.filter { $0.isActive }
        let busyStatus = busyJobs.map(\.status)
        let sectionBefore = model.training.section
        let rootBefore = model.training.root
        let generatorBefore = model.llm.selfTestGenerator
        // 窓の中身の見張りは、この間は止める (TRAINING と同じ。テストの長い間、見張りが窓を見続けないため)
        let examChoiceBefore = model.training.examChoice
        LayoutWatch.paused = true
        // 後始末。段が時間切れで落ちた時は、テストがまだ走っているので、先に止めて、下りるのを待つ
        // (走っている間に置き場を戻して消すと、テストが一時の置き場に書きに行き、isTesting も上がったまま後の確認へ進むため)
        func cleanUp() async {
            if model.training.isTesting {
                model.stopTrainingExam()
                let down = await SelfTestUI.wait(seconds: 60) { !model.training.isTesting }
                lines.append(down ? "REAL EXAM: a test was still running at the end, so the check stopped it"
                                  : "REAL EXAM: a test was still running at the end and did not stop within 60 s")
                if !down, failure == nil { failure = "the test did not stop at the end" }
            }
            LayoutWatch.paused = false
            for (job, status) in zip(busyJobs, busyStatus) { job.status = status }
            for window in TrainingWindow.all() { window.close() }
            model.training.section = sectionBefore
            model.training.shownResultID = nil
            model.training.compareResultID = nil
            model.training.examNotice = nil
            model.training.missingRoles = [:]
            model.training.verdicts = [:]
            model.training.measuredSecondsPerLine = [:]
            model.training.measuredDates = [:]
            model.training.use(root: rootBefore)
            model.llm.selfTestGenerator = generatorBefore
            UILoadHooks.realExamModel = nil
            model.training.examChoice = examChoiceBefore
            model.llm.unload()
            try? FileManager.default.removeItem(at: temp)
        }
        for job in busyJobs { job.status = .cancelled }
        model.llm.selfTestGenerator = nil
        model.training.use(root: temp)
        model.training.measuredSecondsPerLine = [:]
        model.training.measuredDates = [:]

        // 渡したファイルを、監査・翻訳の LLM にする (一覧の LLM と名前が合えば、その LLM として出す)
        let selectedName = model.currentLLM.name
        UILoadHooks.realExamModel = url
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) } ?? 0
        let matched = LLMCatalog.spec(id: url.deletingPathExtension().lastPathComponent) != nil
        lines.append(String(format: "REAL EXAM: model file %@ (%.2f GB), shown as “%@”", url.lastPathComponent,
                            Double(bytes) / 1_000_000_000, model.currentLLM.name))
        if !matched {
            lines.append("REAL EXAM NOTE: the model name shown is the selected one (\(selectedName)), the file is \(url.lastPathComponent)")
        }
        let exam = BuiltInExams.standardShort
        model.training.examChoice = .short
        model.training.shownResultID = nil
        await model.refreshTrainingLLMBytes()
        let estimateBefore = model.trainingEstimateSeconds(exam)

        // 窓「育成」を開く (育成の確認は、終わりに窓を閉じている)
        if trainingWindow() == nil {
            AppDelegate.shared?.openTrainingWindow?()
            _ = await SelfTestUI.wait(seconds: 10) { trainingWindow() != nil }
            await settle()
        }
        guard let window = await openTraining(.test) else {
            hard("the Test pane opens", false, "no Training window")
            await cleanUp()
            return finishRealExam(lines, failure: failure, started: started, realRoot: realRoot, realBefore: realBefore)
        }
        await settle()

        // 1. 「標準・短い」を始める → 進み具合が出て、問題が 1 つ以上終わる (モデルの読み込みを含めて 300 秒まで)
        let startPressed = pressStart(in: window)
        let firstQuestion = await SelfTestUI.wait(seconds: 300) { (model.training.examProgress?.casesDone ?? 0) >= 1 }
        hard("“Start the test” runs the real LLM and finishes a question", startPressed && firstQuestion,
             "\(startPressed ? "pressed" : "not pressed (\(model.trainingTestBlockedReason ?? "-"))"), "
                + "progress \(model.training.examProgress.map { "\(model.trainingRoleName($0.role)) \($0.casesDone)/\($0.casesTotal)" } ?? "none")")

        // 2. すぐ「中止」を押す → 60 秒以内に終わる。結果は増えない。「終わった役目が無い」の文が描かれる
        let resultsBeforeStop = model.training.results.count
        var stopHow = "no stop button"
        let stopAt = UILoadSelfTest.now()
        if let window = trainingWindow(), let button = SelfTestMark.button("training.test.stop", in: window) {
            stopHow = SelfTestUI.press(button) ? "pressed" : "not pressed"
        }
        let stopped = await SelfTestUI.wait(seconds: 60) { !model.training.isTesting }
        let stopSeconds = UILoadSelfTest.seconds(from: stopAt, to: UILoadSelfTest.now())
        await settle()
        let noRole = L("No role finished, so no result was saved.")
        let noticeDrawn = trainingWindow().map { SelfTestMark.frame(of: "training.notice", in: $0) != nil } ?? false
        hard("“Stop” stops the real test", stopped && model.training.results.count == resultsBeforeStop
                && model.training.examNotice == noRole && noticeDrawn,
             String(format: "%@, stopped after %.1f s, %d → %d results, notice %@ “%@”", stopHow, stopSeconds,
                    resultsBeforeStop, model.training.results.count, noticeDrawn ? "drawn" : "not drawn",
                    model.training.examNotice ?? "-"))

        // 3. もう 1 度始めて、終わるまで待つ (900 秒まで)
        let full = await runRealExam(limit: 900)
        let result = full.result
        let auditLines = result?.audit?.lineCount ?? 0
        let translationLines = result?.translation?.lineCount ?? 0
        let translated = result?.translation?.score.translated ?? 0
        let version = result?.versionID.flatMap { id in model.training.versions.first { $0.id == id } }
        hard("a full real test saves a result with both roles and every line",
             result != nil && result?.roles == [.audit, .translation] && auditLines == exam.lines(for: .audit)
                && translationLines == exam.lines(for: .translation) && translated >= 1 && version?.origin == .exam,
             String(format: "%@ in %.0f s; roles %@, audit lines %d (questions %d), translation lines %d (questions %d), "
                    + "translated %d, state %@", full.how, full.seconds,
                    result?.roles.map(\.rawValue).joined(separator: "+") ?? "-", auditLines, exam.lines(for: .audit),
                    translationLines, exam.lines(for: .translation), translated,
                    version.map { "in History (origin \($0.origin.rawValue))" } ?? "not in History"))
        if let result { info(Self.realExamSummary(result)) }

        // 5. 走らせた後の見積もり (実測の秒/行に変わる)
        let estimateAfter = model.trainingEstimateSeconds(exam)
        hard("the estimate uses the measured seconds after the test", estimateAfter != estimateBefore,
             String(format: "“%@”: before %.0f s (%d min, from the file size), after %.0f s (%d min)",
                    TrainingText.examName(exam.id), estimateBefore, ExamEstimate.minutes(estimateBefore), estimateAfter,
                    ExamEstimate.minutes(estimateAfter)))
        if let screenshots, let window = trainingWindow() {
            await scrollForm(in: window, toBottom: false)
            lines.append(shot("88-training-test-real", in: window, to: screenshots))
        }

        // 4. 同じ状態のまま、もう 1 度走らせる → 3 の結果と比べる (落とす条件にしない。札は画面から読む)
        let again = await runRealExam(limit: 900)
        hard("the same test runs again", again.result != nil, String(format: "%@ in %.0f s", again.how, again.seconds))
        if let first = result, let second = again.result {
            info(Self.realExamSummary(second))
            let comparisons = ExamComparison.compare(before: first, after: second)
            let changed = comparisons.reduce(0) { $0 + $1.lines.count }
            let badges = await drawnVerdicts()
            func verdict(_ role: KikimimiCore.ModelRole) -> String {
                let drawn = badges.texts[role.rawValue] ?? "-"
                let name = comparisons.first { $0.role == role }.map { "\($0.verdict)" } ?? "-"
                return "\(drawn) (\(name))"
            }
            lines.append("REAL EXAM NOTE: same state twice: audit \(verdict(.audit)), translation \(verdict(.translation)), "
                         + "\(changed) changed lines (badges: \(badges.text))")
            if changed > 0, let screenshots {
                for role in ["audit", "translation"] where comparisons.contains(where: { $0.role.rawValue == role && !$0.lines.isEmpty }) {
                    UILoadHooks.setTrainingLinesShown[role]?(true)
                }
                await settle()
                if let window = trainingWindow() {
                    await scrollForm(in: window, toBottom: true)
                    lines.append(shot("89-training-test-real-lines", in: window, to: screenshots))
                    await scrollForm(in: window, toBottom: false)
                }
            }
        }
        await cleanUp()
        return finishRealExam(lines, failure: failure, started: started, realRoot: realRoot, realBefore: realBefore)
    }

    /// 「テストを始める」を押す
    private func pressStart(in window: NSWindow) -> Bool {
        guard let button = SelfTestMark.button("training.test.start", in: window) else { return false }
        return SelfTestUI.press(button)
    }

    /// 始めて、終わるのを待つ (limit 秒まで)。出した結果・押し方・秒を返す
    private func runRealExam(limit: Double) async -> (result: ExamResult?, how: String, seconds: Double) {
        let before = model.training.results.count
        UILoadHooks.trainingResultSeen = nil
        var how = "no window"
        let started = UILoadSelfTest.now()
        if let window = trainingWindow() {
            window.makeKeyAndOrderFront(nil)
            await scrollForm(in: window, toBottom: false)
            how = pressStart(in: window) ? "started" : "not started (\(model.trainingTestBlockedReason ?? "-"))"
        }
        let finished = await SelfTestUI.wait(seconds: limit) {
            !model.training.isTesting && model.training.results.count == before + 1
        }
        let seconds = UILoadSelfTest.seconds(from: started, to: UILoadSelfTest.now())
        if !finished, model.training.isTesting {
            model.stopTrainingExam()
            _ = await SelfTestUI.wait(seconds: 60) { !model.training.isTesting }
        }
        how += finished ? ", finished" : ", not finished"
        _ = await SelfTestUI.wait(seconds: 10) { UILoadHooks.trainingResultSeen != nil }
        await settle()
        let result = finished ? model.training.shownResultID.flatMap { try? model.training.resultStore?.load($0) } : nil
        return (result, how, seconds)
    }

    /// 結果の見出しの数と、役目ごとの秒/行 (知らせの行)
    static func realExamSummary(_ result: ExamResult) -> String {
        var parts: [String] = []
        if let audit = result.audit {
            let s = audit.score
            parts.append(String(format: "audit: found %d of %d (automatic %d, suggested %d), broke %d, wrong fixes %d, %.2f s/line",
                                s.fixedAutomatically + s.fixedBySuggestion, s.errorLines, s.fixedAutomatically, s.fixedBySuggestion,
                                s.harmed, s.wrongFixes, audit.lineCount > 0 ? audit.seconds / Double(audit.lineCount) : 0))
        }
        if let translation = result.translation {
            let h = result.headline
            parts.append(String(format: "translation: %d of %d passed, chrF %@, %.2f s/line", h.translationPassed ?? 0,
                                h.translationLines ?? 0, h.translationChrF.map { String(format: "%.2f", $0) } ?? "-",
                                translation.lineCount > 0 ? translation.seconds / Double(translation.lineCount) : 0))
        }
        return "result \(result.model): " + parts.joined(separator: "; ")
    }

    private func finishRealExam(_ lines: [String], failure: String?, started: UInt64, realRoot: URL,
                                realBefore: [String: String]) -> (lines: [String], failed: Bool) {
        var failure = failure
        let realAfter = Self.trainingSnapshot(realRoot)
        let unchanged = realAfter == realBefore
        if !unchanged, failure == nil { failure = "the real ModelVersions and ExamResults changed" }
        let seconds = UILoadSelfTest.seconds(from: started, to: UILoadSelfTest.now())
        return (lines + [Self.realStoreLine("REAL EXAM", root: realRoot, before: realBefore, after: realAfter),
                         String(format: "REAL EXAM:   the real exam check took %.1f s", seconds),
                         failure.map { "REAL EXAM CHECK FAILED: \($0)" } ?? "REAL EXAM CHECK OK"], failure != nil)
    }
}
