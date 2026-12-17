// 訳す先の確認 (TARGET CHECK): 結果の画面の「訳す先」のメニューと「〇〇に翻訳」のボタンを、
// LLM の代わり (決まった訳を返す生成器。RetranslateStandIn) で、最後まで通す。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 日本語だけの結果 (設定の訳す先も日本語) で、「訳す先」が出ていて、「日本語に翻訳」が押せず理由が出る事、
    /// 英語を選ぶと、設定は変わらずに、その結果だけが英語へ訳せるようになる事、訳した後は英語の訳が残る事、
    /// 訳の在る結果で別の言語を選ぶと確かめの窓が出て、キャンセルで何も変わらず、進めると版が 1 つ残って訳が替わる事、
    /// 監査・翻訳の最中は「訳す先」を選べない事を見る。
    /// 本物の設定・ライブラリには書かない: 結果は確認用のライブラリ (一時のフォルダ) に入れ、終わりに消す。
    /// LLM が在る事にするのも、設定の訳す先・対訳を変えるのも、この確認の間だけ (終わりに元に戻す)。
    /// `screenshots` があれば、絵 48 (訳す所が無い) と 49 (英語を選んで訳した後) を残す。出力の行と、失敗したかを返す
    func translateTargetCheck(root: URL, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("translate target check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("TARGET: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        // 確認の間だけ変える物の、始める前の値
        let installedBefore = model.installedLLMIDs
        let customBefore = model.customLLMFiles
        let errorBefore = model.errorMessage
        let selectedBefore = model.selectedJob
        let settingBefore = model.translationLanguage
        let bilingualBefore = model.showBilingual
        let standIn = RetranslateStandIn()
        var made: [Job] = []
        defer {
            // 変えた物を、始める前と同じに戻す (途中で失敗して戻った時も)
            model.retranslateRequest = nil
            model.llm.selfTestGenerator = nil
            model.installedLLMIDs = installedBefore
            model.customLLMFiles = customBefore
            model.errorMessage = errorBefore
            model.translationLanguage = settingBefore
            model.showBilingual = bilingualBefore
            model.select(selectedBefore)
            for job in made { model.delete(job) }
            model.flushLibrary()
        }

        // LLM が在る事にして (今の LLM の ID を、確認の間だけ入れる)、LLM の代わりを入れる
        let current = model.currentLLM
        if let spec = current.spec {
            model.installedLLMIDs = installedBefore.union([spec.id])
        } else {
            model.customLLMFiles = customBefore + [current.url.lastPathComponent]
        }
        model.llm.selfTestGenerator = standIn
        // 設定の訳す先は日本語 (日本語の録音を日本語の画面で開いた時と同じ)。対訳は入にしておく (訳した後に対訳で見る)
        model.translationLanguage = "ja"
        model.showBilingual = true

        // 1. 日本語だけの、訳の無い結果を 2 つ作る (2 つ目は、1 つ目で選んだ訳す先が移らない事を見る)
        let sources = [
            "今日は訳す先の確認です。",
            "この録音は日本語だけです。",
            "英語を選ぶと、英語に訳せます。",
        ]
        let english = [
            "Today we check the language to translate into.",
            "This recording is only in Japanese.",
            "If you choose English, you can translate it into English.",
        ]
        let job = makeTranslatedJob("Translate target check (self-test)", sources: sources, translations: [nil, nil, nil],
                                    language: "ja", translationLanguage: nil)
        made.append(job)
        let other = makeTranslatedJob("Translate target other (self-test)", sources: sources, translations: [nil, nil, nil],
                                      language: "ja", translationLanguage: nil)
        made.append(other)
        model.flushLibrary()
        model.select(job)
        await settle()
        guard let window = SelfTestUI.mainWindow() else {
            step("a main window is shown", false, "no visible main window")
            return finishTarget(lines, failure: failure)
        }
        let ja = TranslationTarget.displayName(for: "ja"), en = TranslationTarget.displayName(for: "en")

        // 2. 訳す所が無い: 「訳す先: 日本語」のメニューが出ていて、「日本語に翻訳」は押せない。理由の文の条件が立つ。行の「訳」は無い
        // メニューと「〇〇に翻訳」のボタンは、字でなく印で探す (印だけの並べ方でも見つかる)。メニューの題は、別に見る
        let jaMenu = targetMenu(expect: "ja", job: job, in: window)
        // 「〇〇に翻訳」のボタン: 窓の中の本物のボタンと、画面が描いた字・押せるか・理由の 1 行 (UILoadHooks)
        let jaButton = SelfTestMark.button(SelfTestMark.translateButton, in: window)
        let jaSeen = UILoadHooks.translateControls
        let jaReason = L("This result is already in %@. Choose another language to translate it.", ja)
        let jaStats = job.transcript.map { model.translationStats(of: $0, in: job) } ?? Transcript.TranslationStats()
        let jaRows = rows(of: job).filter(\.canTranslate).count
        step("a Japanese result with the Japanese target: the menu is shown, the button is disabled with a reason",
             jaMenu.ok && jaButton?.isEnabled == false && jaSeen?.jobID == job.id
                && jaSeen?.title == L("Translate to %@", ja) && jaSeen?.enabled == false && jaSeen?.reason == jaReason
                && jaStats.nothingToTranslate && jaRows == 0,
             "\(jaMenu.detail), "
                + "button in the window \(jaButton.map { $0.isEnabled ? "enabled" : "disabled" } ?? "not found"), "
                + "drawn \(describe(jaSeen, job: job)), nothing to translate \(jaStats.nothingToTranslate), "
                + "rows with \"Translate line\" \(jaRows) (expected 0)"
                + (jaMenu.button == nil || jaButton == nil ? ", buttons \(SelfTestUI.buttonDetails(in: window))" : ""))
        if let screenshots {
            lines.append(shot("48-target-nothing-to-translate", in: window, to: screenshots))
        }

        // 3. その結果で英語を選ぶ: 設定は日本語のまま。ボタンは「英語に翻訳」で押せる。行の「訳」が出る。別の結果は設定のまま
        model.requestTranslationTarget("en", for: job)
        await settle()
        let enTarget = job.transcript.map { model.translationTarget(for: $0, in: job) }
        let enMenu = targetMenu(expect: "en", job: job, in: window)
        let enButton = SelfTestMark.button(SelfTestMark.translateButton, in: window)
        let enSeen = UILoadHooks.translateControls
        let enRows = rows(of: job).filter(\.canTranslate).count
        let otherTarget = other.transcript.map { model.translationTarget(for: $0, in: other) }
        step("choosing English changes only this result",
             model.translationLanguage == "ja" && enTarget == "en" && enButton?.isEnabled == true && enMenu.ok
                && enSeen?.jobID == job.id && enSeen?.title == L("Translate to %@", en) && enSeen?.enabled == true
                && enSeen?.reason == nil
                && enRows == sources.count && otherTarget == "ja" && model.retranslateRequest == nil
                && job.transcript?.translationLanguage == nil,
             "setting \(model.translationLanguage) (expected ja), target \(enTarget ?? "none") (expected en), "
                + "button in the window \(enButton.map { $0.isEnabled ? "enabled" : "disabled" } ?? "not found"), "
                + "drawn \(describe(enSeen, job: job)), \(enMenu.detail), "
                + "rows with \"Translate line\" \(enRows) (expected \(sources.count)), other result \(otherTarget ?? "none") (expected ja), "
                + "confirmation \(model.retranslateRequest == nil ? "none" : "asked")"
                + (enButton == nil ? ", buttons \(SelfTestUI.buttonDetails(in: window))" : ""))

        // 4. 「英語に翻訳」を押す (本物のボタン。見つからない時は、同じ関数を呼ぶ)
        standIn.configure(answers: Dictionary(uniqueKeysWithValues: zip(sources, english).map { ($0.0, $0.1) }))
        let callsBefore = standIn.calls
        // 押せるボタンだけを押す (人が押すのと同じ)
        let pressed = enButton.map { SelfTestUI.press($0) } ?? false
        if !pressed { model.translate(job) }
        let finished = await waitIdle(job)
        await settle()
        let translations = job.transcript?.segments.map(\.translation) ?? []
        let afterStats = job.transcript.map { model.translationStats(of: $0, in: job) } ?? Transcript.TranslationStats()
        let headerTarget = job.transcript.map { model.translationTarget(for: $0, in: job) }
        let bilingual = model.isBilingual(afterStats, in: job)
        step("translating writes English and shows it side by side",
             pressed && finished && standIn.calls > callsBefore && job.transcript?.translationLanguage == "en"
                && translations == english.map { Optional($0) } && bilingual && headerTarget == "en"
                && model.translationLanguage == "ja",
             "pressed the button \(pressed), finished \(finished), stand-in calls \(standIn.calls - callsBefore), "
                + "language \(job.transcript?.translationLanguage ?? "none") (expected en), "
                + "translations \(translations == english.map { Optional($0) } ? "as expected" : "\(translations)"), "
                + "bilingual \(bilingual), header \(headerTarget.map { L("%@ translation", TranslationTarget.displayName(for: $0)) } ?? "none"), "
                + "setting \(model.translationLanguage)")
        if let screenshots {
            lines.append(shot("49-target-chosen", in: window, to: screenshots))
        }

        // 5. 訳の在る結果で、フランス語を選ぶ: 確かめの窓が出る。キャンセルで何も変わらない
        let transcriptBefore = job.transcript
        let versionsBefore = job.versions.count
        model.requestTranslationTarget("fr", for: job)
        let asked = model.retranslateRequest == RetranslateRequest(jobID: job.id, target: "fr")
        let alertShown = await SelfTestUI.wait(seconds: 3) { window.attachedSheet != nil }
        let cancel = await SelfTestUI.sheetButton(in: { window }, find: { SelfTestUI.button(titled: L("Cancel"), in: $0) })
        let cancelPressed = cancel.map { SelfTestUI.press($0) } ?? false
        if !cancelPressed { model.retranslateRequest = nil }
        let closed = await SelfTestUI.wait(seconds: 3) { window.attachedSheet == nil }
        await settle()
        step("choosing another language on a translated result asks first, and cancel changes nothing",
             asked && alertShown && cancelPressed && closed && model.retranslateRequest == nil
                && job.transcript == transcriptBefore && job.versions.count == versionsBefore
                && job.transcript.map { model.translationTarget(for: $0, in: job) } == "en",
             "asked \(asked), alert shown \(alertShown), cancel pressed \(cancelPressed), closed \(closed), "
                + "transcript unchanged \(job.transcript == transcriptBefore), versions \(job.versions.count) (expected \(versionsBefore))"
                + (alertShown && !cancelPressed ? ", sheet buttons \(window.attachedSheet.map { SelfTestUI.buttonTitles(in: $0) } ?? [])" : ""))

        // 6. もう一度フランス語を選び、「訳し直す」を押す: 版が 1 つ残り、訳がフランス語に替わる
        let french = [
            "Aujourd'hui, nous verifions la langue de traduction.",
            "Cet enregistrement est seulement en japonais.",
            "Si vous choisissez l'anglais, vous pouvez le traduire.",
        ]
        standIn.configure(answers: Dictionary(uniqueKeysWithValues: zip(sources, french).map { ($0.0, $0.1) }))
        model.requestTranslationTarget("fr", for: job)
        let alertAgain = await SelfTestUI.wait(seconds: 3) { window.attachedSheet != nil }
        let proceed = await SelfTestUI.sheetButton(in: { window }, find: { SelfTestUI.button(titled: L("Translate again"), in: $0) })
        let proceedPressed = proceed.map { SelfTestUI.press($0) } ?? false
        if !proceedPressed {
            model.retranslateRequest = nil
            model.retranslate(job, into: "fr")
        }
        var retranslated = false
        for _ in 0..<400 {
            if job.versions.contains(where: { $0.origin == .beforeRetranslation }) && job.postQueue.isEmpty
                && job.postState == .idle && !job.versionBusy && job.transcript?.translationLanguage == "fr"
                && job.transcript?.hasTranslation == true {
                retranslated = true
                break
            }
            await UILoadSelfTest.sleep(0.05)
        }
        _ = await SelfTestUI.wait(seconds: 3) { window.attachedSheet == nil }
        let frTranslations = job.transcript?.segments.map(\.translation) ?? []
        // 報告だけに使う (この段の通る・落ちるには入れない。前と同じ)
        let frMenu = targetMenu(expect: "fr", job: job, in: window)
        let autoVersions = job.versions.filter { $0.origin == .beforeRetranslation }.count
        step("translating again into French keeps one version and replaces the translation",
             alertAgain && proceedPressed && retranslated && autoVersions == 1
                && frTranslations == french.map { Optional($0) } && model.translationLanguage == "ja",
             "alert shown \(alertAgain), \"\(L("Translate again"))\" pressed \(proceedPressed), finished \(retranslated), "
                + "versions before translating again \(autoVersions) (expected 1), "
                + "translations \(frTranslations == french.map { Optional($0) } ? "French as expected" : "\(frTranslations)"), "
                + "setting \(model.translationLanguage) (expected ja), \(frMenu.detail)")

        // 7. 監査・翻訳の最中は、「訳す先」を選べない (LLM の代わりが答えるのを遅らせ、最中に見る)
        model.select(other)
        model.requestTranslationTarget("en", for: other)
        await settle()
        let slow = SlowStandIn(inner: standIn, seconds: 2)
        model.llm.selfTestGenerator = slow
        standIn.configure(answers: Dictionary(uniqueKeysWithValues: zip(sources, english).map { ($0.0, $0.1) }))
        model.translate(other)
        let busy = other.isPostActive
        await settle()
        let busyMenu = targetMenu(expect: "en", job: other, in: window)
        let blocked = model.translationTargetBlockedReason(other)
        model.requestTranslationTarget("de", for: other)
        let keptChoice = other.chosenTranslationTarget == "en"
        step("the menu is disabled during audit or translation",
             busy && blocked != nil && busyMenu.ok && busyMenu.button?.isEnabled == false && keptChoice,
             "busy \(busy), reason \(blocked.map { "\"\($0)\"" } ?? "none"), "
                + "\(busyMenu.detail) \(busyMenu.button.map { $0.isEnabled ? "enabled" : "disabled" } ?? ""), choice kept \(keptChoice)")
        let otherFinished = await waitIdle(other)
        model.llm.selfTestGenerator = standIn
        step("the slow translation finishes", otherFinished && other.transcript?.translationLanguage == "en",
             "finished \(otherFinished), language \(other.transcript?.translationLanguage ?? "none") (expected en)")

        return finishTarget(lines, failure: failure)
    }

    /// その結果の今の行 (一覧と同じ作り方。行の「訳」が出るかを見る)
    private func rows(of job: Job) -> [TranscriptListItem] {
        guard let t = job.transcript else { return [] }
        return TranscriptRowCache().items(of: t, job: job.id, done: job.status == .done, bilingual: false, query: "",
                                          target: model.translationTarget(for: t, in: job))
    }

    /// 印で探した「訳す先」のメニューと、その題が合っているか。
    /// 字つきの並べ方 (メニューの NSButton に題が在る) では、その題を見る。印だけの並べ方 (題が空) では、
    /// 画面が描いた「訳す先」の題 (UILoadHooks.translateControls の menuTitle) を見る。どちらで見たかを報告に書く
    private func targetMenu(expect target: String, job: Job, in window: NSWindow) -> TargetMenuSeen {
        let expected = TranslationTargetMenu.title(target: target)
        guard let button = SelfTestMark.button(SelfTestMark.translationTargetMenu, in: window) else {
            return TargetMenuSeen(button: nil, ok: false, detail: "menu not found (expected \"\(expected)\")")
        }
        let read = SelfTestUI.title(of: button)
        if !read.isEmpty {
            let same = UITextMatch.same(read, expected)
            return TargetMenuSeen(button: button, ok: same,
                                  detail: "menu \"\(read)\" (labeled)" + (same ? "" : ", expected \"\(expected)\""))
        }
        let seen = UILoadHooks.translateControls
        let drawn = seen.flatMap { $0.jobID == job.id ? $0.menuTitle : nil }
        let same = drawn.map { UITextMatch.same($0, expected) } ?? false
        return TargetMenuSeen(button: button, ok: same,
                              detail: "menu \(drawn.map { "\"\($0)\"" } ?? "drawn for \(seen == nil ? "nothing" : "another result")") (icon only)"
                                + (same ? "" : ", expected \"\(expected)\""))
    }

    /// 画面が描いた「〇〇に翻訳」のボタンの様子 (報告の文)
    private func describe(_ seen: TranslateControlsSeen?, job: Job) -> String {
        guard let seen else { return "nothing" }
        return "\"\(seen.title)\" \(seen.enabled ? "enabled" : "disabled"), reason \(seen.reason.map { "\"\($0)\"" } ?? "none")"
            + (seen.jobID == job.id ? "" : " (another result)")
    }

    /// 監査・翻訳が終わるまで待つ (20 秒まで)
    private func waitIdle(_ job: Job) async -> Bool {
        for _ in 0..<400 {
            if job.postQueue.isEmpty && job.postState == .idle && !job.isPostActive { return true }
            await UILoadSelfTest.sleep(0.05)
        }
        return false
    }

    private func finishTarget(_ lines: [String], failure: String?) -> (lines: [String], failed: Bool) {
        (lines + [failure.map { "TARGET CHECK FAILED: \($0)" } ?? "TARGET CHECK OK"], failure != nil)
    }
}

/// 訳す先の確認の、答えを遅らせる LLM の代わり (最中の画面を見るため)。答えは中の RetranslateStandIn に任せる
final class SlowStandIn: TextGenerating, @unchecked Sendable {
    private let inner: RetranslateStandIn
    private let seconds: Double

    init(inner: RetranslateStandIn, seconds: Double) {
        self.inner = inner
        self.seconds = seconds
    }

    var contextLength: Int { inner.contextLength }

    func tokenCount(_ text: String) -> Int { inner.tokenCount(text) }

    func generate(_ prompt: LLMPrompt, shouldCancel: () -> Bool) throws -> String {
        Thread.sleep(forTimeInterval: seconds)
        return try inner.generate(prompt, shouldCancel: shouldCancel)
    }
}

/// 印で探した「訳す先」のメニュー (見つからなければ button は nil)。ok は、見つかって題も合っている時
private struct TargetMenuSeen {
    let button: NSButton?
    let ok: Bool
    let detail: String
}
