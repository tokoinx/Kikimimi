// 設定の窓の確認 (SETTINGS CHECK): 左の項目の列で 7 つの項目を順に選び、項目ごとに主な部品が在る事と、
// 窓の中身が窓・列に収まっている事 (横のはみ出し・上下の外・左の列の名前の切れ・欄の薄い字) を、13 の画面の言語で見る。
// 「メモリ」の項目では、3 つの欄に本物の入力の道 (NSTextView の insertText) で文を入れ、AppModel の値・字数の上限・
// 「消す」・解説の箱・「?」の小さな窓・アプリのシステム・プロンプト (読むだけ。開いた時だけ作る) と、入れた文が監査・翻訳・チャットの依頼に入る事、
// 上限を超える貼り付けで欄が変わらず知らせが出る事を見る。
// LLM もネットも使わない。本物の設定・ライブラリ・モデルの置き場には書かない (確認用の起動は、設定を保存しない)。
// 失敗した時の終了コードは、保存の確認と同じ (UILoadExit.library)

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 確かめて、出力の行と失敗したかを返す。`screenshots` があれば、絵 69〜78 を残す
    func settingsCheck(screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("settings check")
        let started = UILoadSelfTest.now()
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("SETTINGS: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        // 絵の行も、同じ並びに足す (step と note の 2 つの口で lines を書く。inout で lines を渡すと、step と同時に書く形になる)
        func note(_ line: String) { lines.append(line) }
        if let screenshots {
            try? FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        }
        // 確認の間だけ変える物の、始める前の値
        let languageBefore = model.uiLanguage
        let tabBefore = model.settingsTab
        let chatBefore = model.chatInstructions
        let translationBefore = model.translationInstructions
        let auditBefore = model.auditInstructions
        // この段の間は、落ち着いた場面の見張り (LAYOUT CHECK の段 1。もう報告した) に数えない
        LayoutWatch.paused = true
        defer {
            LayoutWatch.paused = false
            for window in settingsWindows() { window.close() }
            model.uiLanguage = languageBefore
            model.settingsTab = tabBefore
            model.chatInstructions = chatBefore
            model.translationInstructions = translationBefore
            model.auditInstructions = auditBefore
        }

        // 1. 日本語の画面で、設定の窓を開く (「一般」から)
        model.uiLanguage = .ja
        model.settingsTab = .general
        await settle()
        AppDelegate.shared?.openSettingsWindow?()
        var opened: NSWindow?
        for _ in 0..<40 {
            opened = settingsWindows().first
            if opened != nil { break }
            await UILoadSelfTest.sleep(0.25)
        }
        await settle()
        guard opened != nil else {
            step("the Settings window opens", false, "no Settings window")
            return finishSettings(lines, failure: failure, started: started)
        }
        // 中身の大きさ (題の帯の下。設定の窓は、中身が題の帯の下まで広がる形なので、contentView の枠ではなく contentLayoutRect)
        let content = settingsWindows().first?.contentLayoutRect.size ?? .zero
        step("the Settings window opens at its fixed size",
             abs(content.width - SettingsView.windowSize.width) <= 1 && abs(content.height - SettingsView.windowSize.height) <= 1,
             "content \(Int(content.width))x\(Int(content.height)) pt, expected \(Int(SettingsView.windowSize.width))x\(Int(SettingsView.windowSize.height))")

        // 2. 日本語で、左の列から 7 つの項目を順に選ぶ (左の列の表の行を選ぶ。選べなければ、AppModel の値で開く)
        var problems = LayoutProblems()
        var tally = WidthTally()
        var scrollLeaves = 0
        var how: [String] = []
        var missingParts: [String] = []
        for (index, tab) in SettingsTab.allCases.enumerated() {
            Self.live("settings: ja, select \(tab.markName)")
            guard let window = settingsWindows().first else { break }
            how.append(await select(tab, index: index, in: window))
            guard let window = settingsWindows().first else { break }
            missingParts += missing(parts(for: tab), in: window, tab: tab, language: "ja")
            look(window, scene: "ja \(tab.markName)", problems: &problems, tally: &tally, leaves: &scrollLeaves)
            if let screenshots, let name = Self.pictureName(for: tab) {
                lines.append(shot(name, in: window, to: screenshots))
            }
        }
        step("the sidebar selects the 7 panes in Japanese",
             how.allSatisfy { $0.hasPrefix("sidebar") } && how.count == SettingsTab.allCases.count,
             how.joined(separator: ", "))
        step("each pane shows its main parts in Japanese", missingParts.isEmpty,
             missingParts.isEmpty ? "all found" : "missing: " + missingParts.joined(separator: ", "))

        // 3. 「メモリ」の項目
        await memorySteps(step: step, note: note, screenshots: screenshots,
                                problems: &problems, tally: &tally, leaves: &scrollLeaves)

        // 4. 13 の画面の言語で、7 つの項目 (と、解説の箱を開いた「メモリ」) を見る。絵 78 は言語ごとの「メモリ」
        let languagesStarted = UILoadSelfTest.now()
        var missingInLanguages: [String] = []
        var unmeasured: [String] = []
        var clipped: [String] = []
        for language in UILanguage.allCases {
            let code = language.rawValue
            Self.live("settings: language \(code)")
            // 左の列の名前は、言語を変えて中身が作り直される時に測られるので、変える前に空にする
            UILoadHooks.settingsSidebarClipped = []
            UILoadHooks.settingsSidebarMeasured = []
            model.uiLanguage = language
            // 設定の窓は、言語を変えると中身が作り直される
            await settle()
            for (index, tab) in SettingsTab.allCases.enumerated() {
                guard let window = settingsWindows().first else { break }
                _ = await select(tab, index: index, in: window)
                guard let window = settingsWindows().first else { break }
                missingInLanguages += missing(parts(for: tab), in: window, tab: tab, language: code)
                look(window, scene: "\(code) \(tab.markName)", problems: &problems, tally: &tally, leaves: &scrollLeaves)
                if tab == .memory {
                    if let screenshots {
                        lines.append(shot("78-settings-memory-\(code)", in: window, to: screenshots))
                    }
                    UILoadHooks.setMemoryGuideShown?(true)
                    await settle()
                    if !UILoadHooks.memoryGuideShown { missingInLanguages.append("\(code) memory: the guide box") }
                    look(window, scene: "\(code) memory with the guide", problems: &problems, tally: &tally, leaves: &scrollLeaves)
                    UILoadHooks.setMemoryGuideShown?(false)
                    await settle()
                }
            }
            // 左の列の名前: 7 つとも測られ、どれも 2 行に入っている
            let titles = SettingsTab.allCases.map(\.title)
            let notMeasured = titles.filter { !UILoadHooks.settingsSidebarMeasured.contains($0) }
            if !notMeasured.isEmpty { unmeasured.append("\(code): " + notMeasured.joined(separator: ", ")) }
            let cut = titles.filter { UILoadHooks.settingsSidebarClipped.contains($0) }
            if !cut.isEmpty { clipped.append("\(code): " + cut.joined(separator: ", ")) }
        }
        let languagesSeconds = UILoadSelfTest.seconds(from: languagesStarted, to: UILoadSelfTest.now())
        step("each pane shows its main parts in every screen language", missingInLanguages.isEmpty,
             missingInLanguages.isEmpty ? "\(UILanguage.allCases.count) languages" : "missing: " + missingInLanguages.prefix(12).joined(separator: ", "))
        step("the sidebar names fit in two lines in every screen language", unmeasured.isEmpty && clipped.isEmpty,
             (clipped.isEmpty ? "none cut" : "cut: " + clipped.joined(separator: "; "))
                + (unmeasured.isEmpty ? "" : ", not measured: " + unmeasured.joined(separator: "; ")))
        step("no layout problems in the Settings window (every pane, every screen language)", problems.isEmpty,
             "\(tally.scenes) scenes, \(tally.leaves) leaves outside scroll views, \(scrollLeaves) leaves in scroll views, "
                + "\(tally.placeholders) placeholders"
                + (problems.isEmpty ? "" : "; " + problems.texts(limit: 8).joined(separator: "; "))
                + (tally.tightestField.map { "; tightest placeholder \($0.text)" } ?? ""))
        lines.append(String(format: "SETTINGS:   the 13 screen languages took %.1f s", languagesSeconds))
        return finishSettings(lines, failure: failure, started: started)
    }

    // MARK: 「メモリ」の項目

    /// 「メモリ」の項目の手順 (日本語の画面で)
    private func memorySteps(step: (String, Bool, String) -> Void, note: (String) -> Void, screenshots: URL?,
                                   problems: inout LayoutProblems, tally: inout WidthTally, leaves: inout Int) async {
        guard let window = await open(.memory) else {
            step("the Memory pane opens", false, "no Settings window")
            return
        }
        // (a) 3 つの欄に、本物の入力の道で短い文を入れる → AppModel の値が変わる
        let samples: [(role: MemoryRole, text: String)] = [
            (.chat, "短く答えてください。"), // l10n: keep (確認が入れる文)
            (.translation, "ていねいな文体にしてください。"), // l10n: keep (確認が入れる文)
            (.audit, "方言は、そのまま残してください。") // l10n: keep (確認が入れる文)
        ]
        var typed: [String] = []
        var typedOK = true
        // アプリのシステム・プロンプトは、開き口が閉じている間は作らない (欄に打っても、作った回数が増えない)
        let buildsBeforeTyping = UILoadHooks.builtInBuilds.values.reduce(0, +)
        for sample in samples {
            let result = await typeText(sample.text, into: sample.role, in: window)
            let value = model.memoryText(for: sample.role)
            let ok = result == nil && value == sample.text
            if !ok { typedOK = false }
            typed.append("\(sample.role.rawValue) \(ok ? "set" : "not set") (\(result ?? "typed"), value \(value.count) chars)")
        }
        step("typing into the 3 fields changes the settings", typedOK, typed.joined(separator: ", "))
        let buildsWhileTyping = UILoadHooks.builtInBuilds.values.reduce(0, +) - buildsBeforeTyping
        await scrollForm(in: window, toBottom: false)
        look(window, scene: "ja memory with text", problems: &problems, tally: &tally, leaves: &leaves)
        if let screenshots { note(shot("73-settings-memory", in: window, to: screenshots)) }

        // (b) 入れた文が、アプリが作る監査・翻訳の設定と、チャットの system の文に入る
        let auditOptions = model.makeAuditOptions(glossary: "", ledger: nil, decisions: [:], contextCheck: false)
        let translationOptions = model.makeTranslationOptions(glossary: "")
        let chatSystem = BuiltInInstructions.chat(catalog: model.chatCatalog, researchOn: model.chat.researchOn,
                                                  autoApply: model.chatAutoApply && !model.chat.pagesReadInConversation,
                                                  instructions: model.chatPromptInstructions)
        step("the memory reaches audit, translation and chat",
             auditOptions.instructions == samples[2].text && translationOptions.instructions == samples[1].text
                && chatSystem.contains(samples[0].text) && chatSystem.contains("<user_instructions>"),
             "audit \(auditOptions.instructions == samples[2].text ? "has it" : "does not"), "
                + "translation \(translationOptions.instructions == samples[1].text ? "has it" : "does not"), "
                + "chat system text \(chatSystem.contains(samples[0].text) ? "has it" : "does not")")

        // (c) 解説の箱を開け閉めする (本物のボタン。押せなければ、画面の口で)
        await scrollForm(in: window, toBottom: false)
        let guideOpen = await pressOrHook(mark: "settings.memory.guide", in: window) {
            UILoadHooks.setMemoryGuideShown?(true)
        }
        let shownAfterOpen = UILoadHooks.memoryGuideShown
        look(window, scene: "ja memory with the guide", problems: &problems, tally: &tally, leaves: &leaves)
        if let screenshots { note(shot("74-settings-memory-guide", in: window, to: screenshots)) }
        let guideClose = await pressOrHook(mark: "settings.memory.guide", in: window) {
            UILoadHooks.setMemoryGuideShown?(false)
        }
        let shownAfterClose = UILoadHooks.memoryGuideShown
        step("the guide box opens and closes", shownAfterOpen && !shownAfterClose,
             "opened by \(guideOpen), \(shownAfterOpen ? "shown" : "not shown"); closed by \(guideClose), "
                + "\(shownAfterClose ? "still shown" : "hidden")")

        // (d) 「?」の小さな窓 (チャットの役目): 出て、文が空でない
        let chatTitle = MemoryRole.chat.title
        UILoadHooks.explainSeen[chatTitle] = nil
        let explainOpen = await pressOrHook(mark: ExplainButton.mark(chatTitle), in: window) {
            UILoadHooks.setExplainShown[chatTitle]?(true)
        }
        let popover = popoverWindow(besides: window)
        let seenText = UILoadHooks.explainSeen[chatTitle] ?? ""
        if let popover {
            look(popover, scene: "ja explain popover", problems: &problems, tally: &tally, leaves: &leaves)
        }
        step("the “?” button shows its explanation",
             popover != nil && !seenText.isEmpty && seenText == MemoryRole.chat.explanation,
             "opened by \(explainOpen), popover window \(popover != nil ? "found" : "not found"), text \(seenText.count) chars")
        if let screenshots { note(compositeShot("77-settings-explain-popover", main: window, overlay: popover, to: screenshots)) }
        UILoadHooks.setExplainShown[chatTitle]?(false)
        await settle()

        // (e) アプリのシステム・プロンプト (読むだけ): 開くと、コアの関数の文と同じ
        var builtIn: [String] = []
        var builtInOK = true
        var builtWhenOpened: [String] = []
        let cores: [MemoryRole: String] = [
            .chat: BuiltInInstructions.chat(catalog: model.chatCatalog, researchOn: model.chat.researchOn,
                                            autoApply: model.chatAutoApply && !model.chat.pagesReadInConversation),
            .translation: BuiltInInstructions.translation(language: model.languageCode, target: model.translationLanguage),
            .audit: BuiltInInstructions.audit(language: model.languageCode)
        ]
        for role in MemoryRole.allCases {
            UILoadHooks.builtInSeen[role.rawValue] = nil
            if role == .audit { await scrollForm(in: window, toBottom: true) }
            let buildsBeforeOpen = UILoadHooks.builtInBuilds[role.rawValue] ?? 0
            UILoadHooks.setBuiltInShown[role.rawValue]?(true)
            await settle()
            builtWhenOpened.append("\(role.rawValue) \((UILoadHooks.builtInBuilds[role.rawValue] ?? 0) - buildsBeforeOpen)")
            let seen = UILoadHooks.builtInSeen[role.rawValue] ?? ""
            let core = cores[role] ?? ""
            let ok = !seen.isEmpty && seen == core
            if !ok { builtInOK = false }
            builtIn.append("\(role.rawValue) \(ok ? "same" : "different") (\(seen.count) / \(core.count) chars)")
            look(window, scene: "ja memory, app's system prompt of \(role.rawValue)", problems: &problems, tally: &tally, leaves: &leaves)
            UILoadHooks.setBuiltInShown[role.rawValue]?(false)
            await settle()
        }
        step("the app's system prompts open and match the prompts", builtInOK, builtIn.joined(separator: ", "))
        step("the app's system prompts are made only when opened",
             buildsWhileTyping == 0 && !builtWhenOpened.contains { $0.hasSuffix(" 0") },
             "made \(buildsWhileTyping) times while typing with all closed; made when opened: " + builtWhenOpened.joined(separator: ", "))

        // (f) 600 字まで。601 字目は入らない (チャットの欄で)
        await scrollForm(in: window, toBottom: false)
        let full = String(repeating: "a", count: UserInstructions.maxLength)
        let fill = await typeText(full, into: .chat, in: window)
        let atLimit = model.chatInstructions.count
        let more = await append("b", to: .chat, in: window)
        let afterMore = model.chatInstructions.count
        let shownCount = editor(for: .chat, in: window)?.string.count ?? -1
        step("the 601st character is not accepted",
             fill == nil && more == nil && atLimit == UserInstructions.maxLength && afterMore == UserInstructions.maxLength
                && shownCount == UserInstructions.maxLength,
             "\(fill ?? "filled") \(atLimit) chars, \(more ?? "typed one more"), setting \(afterMore) chars, field \(shownCount) chars")

        // (f2) 上限を超える貼り付け (空の欄に 700 字): 欄は変わらず、欄の下に知らせが出る。次に通った入力で消える
        model.translationInstructions = ""
        await settle()
        let long = String(repeating: "c", count: UserInstructions.maxLength + 100)
        let paste = await typeText(long, into: .translation, in: window)
        let valueAfterPaste = model.translationInstructions.count
        let fieldAfterPaste = editor(for: .translation, in: window)?.string.count ?? -1
        let noticeShown = UILoadHooks.memoryRefusals.contains(MemoryRole.translation.rawValue)
        look(window, scene: "ja memory, refused paste", problems: &problems, tally: &tally, leaves: &leaves)
        let next = await typeText("ok", into: .translation, in: window)
        let noticeAfterNext = UILoadHooks.memoryRefusals.contains(MemoryRole.translation.rawValue)
        step("a paste over the limit leaves the field as it was and shows a notice",
             paste == nil && valueAfterPaste == 0 && fieldAfterPaste == 0 && noticeShown
                && next == nil && model.translationInstructions == "ok" && !noticeAfterNext,
             "\(paste ?? "pasted") \(long.count) chars, setting \(valueAfterPaste) chars, field \(fieldAfterPaste) chars, "
                + "notice \(noticeShown ? "shown" : "not shown"); \(next ?? "typed") 2 chars, setting \(model.translationInstructions.count) chars, "
                + "notice \(noticeAfterNext ? "still shown" : "gone")")

        // (g) 「消す」で空になる (3 つとも。翻訳と監査は (a) の文のまま)
        var cleared: [String] = []
        var clearedOK = true
        for role in MemoryRole.allCases {
            if role == .audit { await scrollForm(in: window, toBottom: true) }
            await settle()
            let pressed: String
            if let button = SelfTestMark.button("settings.memory.clear." + role.rawValue, in: window) {
                pressed = SelfTestUI.press(button) ? "pressed" : "not enabled"
            } else {
                pressed = "no button"
            }
            await settle()
            let empty = model.memoryText(for: role).isEmpty
            if !(pressed == "pressed" && empty) { clearedOK = false }
            cleared.append("\(role.rawValue) \(pressed), \(empty ? "empty" : "not empty")")
        }
        step("“Clear” empties each field", clearedOK, cleared.joined(separator: ", "))

        // (h) 空にした後は、依頼に入らない
        let auditEmpty = model.makeAuditOptions(glossary: "", ledger: nil, decisions: [:], contextCheck: false)
        let translationEmpty = model.makeTranslationOptions(glossary: "")
        let chatEmpty = BuiltInInstructions.chat(catalog: model.chatCatalog, researchOn: model.chat.researchOn,
                                                 autoApply: model.chatAutoApply && !model.chat.pagesReadInConversation,
                                                 instructions: model.chatPromptInstructions)
        step("cleared memory is not sent",
             UserInstructions.cleaned(auditEmpty.instructions) == nil && UserInstructions.cleaned(translationEmpty.instructions) == nil
                && !chatEmpty.contains("<user_instructions>"),
             "audit \(auditEmpty.instructions?.count ?? 0) chars, translation \(translationEmpty.instructions?.count ?? 0) chars, "
                + "chat system text \(chatEmpty.contains("<user_instructions>") ? "still has the block" : "without the block")")
        await scrollForm(in: window, toBottom: false)

        // (i) チャットのメモリを 10 回続けて変えても、先読みは、最後の変化から待った後の 1 回だけ
        let chat = model.chat
        // ここまでの変化の、待っている先読みを終わらせてから数える
        _ = await SelfTestUI.wait(seconds: ChatController.memoryPrewarmDelay + 2) { chat.memoryPrewarmTask == nil }
        let callsBefore = chat.memoryPrewarmCalls
        for n in 1...10 {
            model.chatInstructions = "memory check \(n)"
            await UILoadSelfTest.sleep(0.1)
        }
        let callsWhileTyping = chat.memoryPrewarmCalls - callsBefore
        _ = await SelfTestUI.wait(seconds: ChatController.memoryPrewarmDelay + 2) { chat.memoryPrewarmTask == nil }
        let callsAfter = chat.memoryPrewarmCalls - callsBefore
        step("10 quick changes to the chat memory ask for one prewarm after the wait",
             callsWhileTyping == 0 && callsAfter == 1,
             "\(callsWhileTyping) while changing, \(callsAfter) after waiting \(ChatController.memoryPrewarmDelay) s")
        model.chatInstructions = ""
        await settle()
    }

    // MARK: 助け

    /// 絵の名前 (日本語の画面。「メモリ」は 73・74 で別に撮る)
    private static func pictureName(for tab: SettingsTab) -> String? {
        switch tab {
        case .general: return "69-settings-general"
        case .transcription: return "70-settings-transcription"
        case .llm: return "71-settings-audit-translation"
        case .chat: return "72-settings-chat"
        case .memory: return nil
        case .dictionary: return "75-settings-dictionary"
        case .models: return "76-settings-models"
        }
    }

    /// 項目ごとに在るはずの部品の目印
    private func parts(for tab: SettingsTab) -> [String] {
        var marks = ["settings.sidebar", "settings.pane." + tab.markName]
        switch tab {
        case .general:
            marks += ["settings.general.language"]
        case .transcription:
            marks += ["settings.transcription.model", "settings.transcription.hints", SettingsJumpButton.mark(to: .models)]
        case .llm:
            marks += ["settings.llm.target", "settings.llm.auditLLM", SettingsJumpButton.mark(to: .models),
                      SettingsJumpButton.mark(to: .memory)]
        case .chat:
            marks += ["settings.chat.chatLLM", "settings.chat.autoApply", SettingsJumpButton.mark(to: .models),
                      SettingsJumpButton.mark(to: .memory)]
        case .memory:
            marks += ["settings.memory.guide"] + [MemoryRole.chat, .translation].map { "settings.memory.editor." + $0.rawValue }
                + MemoryRole.allCases.map { ExplainButton.mark($0.title) }
        case .dictionary:
            marks += ["settings.dictionary.ledger", "settings.dictionary.reuse"]
        case .models:
            marks += ["settings.models.whisper"]
        }
        return marks
    }

    /// 見つからない目印 ("言語 項目: 目印")
    private func missing(_ marks: [String], in window: NSWindow, tab: SettingsTab, language: String) -> [String] {
        marks.filter { SelfTestMark.frame(of: $0, in: window) == nil }.map { "\(language) \(tab.markName): \($0)" }
    }

    /// 項目を選ぶ。左の列の表の行を選び、AppModel の値が変わればそれでよい。変わらなければ、AppModel の値で開く。
    /// どちらで開いたかの文を返す
    private func select(_ tab: SettingsTab, index: Int, in window: NSWindow) async -> String {
        if model.settingsTab == tab {
            await settle()
            return "sidebar (already \(tab.markName))"
        }
        if let table = sidebarTable(in: window), index < table.numberOfRows {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            await settle()
            if model.settingsTab == tab { return "sidebar row \(index)" }
        }
        model.settingsTab = tab
        await settle()
        return "model value (\(tab.markName))"
    }

    /// 左の列の表 (目印の枠の中に在る NSTableView)
    private func sidebarTable(in window: NSWindow) -> NSTableView? {
        guard let content = window.contentView, let mark = SelfTestMark.frame(of: "settings.sidebar", in: window) else { return nil }
        return SelfTestUI.descendants(of: content).compactMap { $0 as? NSTableView }.first { table in
            let frame = SelfTestUI.screenFrame(of: table.enclosingScrollView ?? table)
            return mark.insetBy(dx: -2, dy: -2).contains(NSPoint(x: frame.midX, y: frame.midY))
        }
    }

    /// 項目を開いて、その窓を返す
    func open(_ tab: SettingsTab) async -> NSWindow? {
        guard let window = settingsWindows().first else { return nil }
        _ = await select(tab, index: SettingsTab.allCases.firstIndex(of: tab) ?? 0, in: window)
        return settingsWindows().first
    }

    /// 右の中身 (Form) のスクロール (左の列のスクロールでない、いちばん大きい物)
    private func formScroll(in window: NSWindow) -> NSScrollView? {
        guard let content = window.contentView else { return nil }
        let left = window.frame.minX + SettingsView.sidebarWidth
        return SelfTestUI.descendants(of: content).compactMap { $0 as? NSScrollView }
            .filter { !$0.isHiddenOrHasHiddenAncestor && SelfTestUI.screenFrame(of: $0).minX >= left - 1 }
            .max { SelfTestUI.screenFrame(of: $0).height < SelfTestUI.screenFrame(of: $1).height }
    }

    /// 右の中身を、いちばん上か、いちばん下へ動かす
    func scrollForm(in window: NSWindow, toBottom: Bool) async {
        guard let scroll = formScroll(in: window), let document = scroll.documentView else { return }
        let visible = scroll.contentView.bounds.height
        let y: CGFloat
        if document.isFlipped {
            // いちばん上は、窓の題の帯の下の余白 (contentInsets.top) の分だけ上。0 へ動かすと、頭の箱の上の縁が帯に隠れる
            y = toBottom ? max(0, document.frame.height - visible) : -scroll.contentInsets.top
        } else {
            y = toBottom ? 0 : max(0, document.frame.height - visible)
        }
        scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
        await settle()
    }

    /// 役目の欄 (目印の枠の中に在る、編集できる NSTextView)。見えていなければ、右の中身を下へ動かしてから探す
    private func editor(for role: MemoryRole, in window: NSWindow) -> NSTextView? {
        guard let content = window.contentView,
              let mark = SelfTestMark.frame(of: "settings.memory.editor." + role.rawValue, in: window) else { return nil }
        return SelfTestUI.descendants(of: content).compactMap { $0 as? NSTextView }
            .filter { $0.isEditable && !$0.isHiddenOrHasHiddenAncestor }
            .first { view in
                let frame = SelfTestUI.screenFrame(of: view.enclosingScrollView ?? view)
                return mark.insetBy(dx: -2, dy: -2).contains(NSPoint(x: frame.midX, y: frame.midY))
            }
    }

    /// 欄を探す (見えていなければ、右の中身を下へ動かす)
    func findEditor(for role: MemoryRole, in window: NSWindow) async -> NSTextView? {
        if let found = editor(for: role, in: window) { return found }
        await scrollForm(in: window, toBottom: true)
        return editor(for: role, in: window)
    }

    /// 欄の文を全部選び、文を入れる (人が全部選んで打つのと同じ道)。入れられなければ、その訳の文
    private func typeText(_ text: String, into role: MemoryRole, in window: NSWindow) async -> String? {
        guard let view = await findEditor(for: role, in: window) else { return "the \(role.rawValue) field was not found" }
        guard window.makeFirstResponder(view) else { return "the \(role.rawValue) field did not take the focus" }
        SelfTestInput.shared.bySelfTest {
            view.selectAll(nil)
            view.insertText(text, replacementRange: view.selectedRange())
        }
        await settle()
        return nil
    }

    /// 欄の終わりに、文を足す (人が終わりに打つのと同じ道)
    private func append(_ text: String, to role: MemoryRole, in window: NSWindow) async -> String? {
        guard let view = await findEditor(for: role, in: window) else { return "the \(role.rawValue) field was not found" }
        guard window.makeFirstResponder(view) else { return "the \(role.rawValue) field did not take the focus" }
        SelfTestInput.shared.bySelfTest {
            let end = NSRange(location: (view.string as NSString).length, length: 0)
            view.setSelectedRange(end)
            view.insertText(text, replacementRange: end)
        }
        await settle()
        return nil
    }

    /// 目印のボタンを押す。押せなければ、画面の口を使う。どちらで行ったかの文を返す
    func pressOrHook(mark: String, in window: NSWindow, hook: () -> Void) async -> String {
        if let button = SelfTestMark.button(mark, in: window), SelfTestUI.press(button) {
            await settle()
            return "the button"
        }
        hook()
        await settle()
        return "the hook (no NSButton behind the mark)"
    }

    /// 1 つの場面で、窓の中身を見る: 横の見張り (W1・W3。UILoadLayoutWidth.swift)、上下の外 (LayoutWatch.inspect)、
    /// スクロールの中の葉の左右 (横の見張りは、スクロールの中を見ないので、ここで見る)
    func look(_ window: NSWindow, scene: String, problems: inout LayoutProblems, tally: inout WidthTally, leaves: inout Int) {
        LayoutWidthWatch.look(window: window, scene: scene, key: "settings|" + scene, problems: &problems, tally: &tally)
        for seen in LayoutWatch.inspect(fitting: false) where seen.window === window {
            for host in seen.hosts where host.isOutside {
                problems.add(key: "settings|\(scene)|out|\(host.column)", amount: max(host.outTop, host.outBottom),
                             text: "\(scene): the \(host.column) is outside the window (\(LayoutWidth.points(host.outTop)) pt at the top,"
                                + " \(LayoutWidth.points(host.outBottom)) pt at the bottom)")
            }
        }
        guard let content = window.contentView else { return }
        let p = LayoutWidth.points
        for scroll in SelfTestUI.descendants(of: content).compactMap({ $0 as? NSScrollView }) where !scroll.isHiddenOrHasHiddenAncestor {
            guard let document = scroll.documentView else { continue }
            let clip = LayoutWidthWatch.xRange(SelfTestUI.screenFrame(of: scroll.contentView), in: window)
            var worst: (past: Double, text: String)?
            func walk(_ view: NSView) {
                if view.isHidden || (view !== document && view is NSScrollView) { return }
                let name = String(describing: type(of: view))
                if LayoutWidthWatch.helperClasses.contains(where: { name.contains($0) }) { return }
                if view.subviews.isEmpty {
                    let frame = SelfTestUI.screenFrame(of: view)
                    guard frame.width > 0, frame.height > 0 else { return }
                    leaves += 1
                    let leaf = LayoutWidthWatch.xRange(frame, in: window)
                    let past = max(LayoutWidth.pastRight(itemMaxX: leaf.max, edge: clip.max),
                                   LayoutWidth.pastLeft(itemMinX: leaf.min, edge: clip.min))
                    if past > (worst?.past ?? 0) {
                        worst = (past, "\(scene): in a scroll view (\(p(clip.min))…\(p(clip.max)) pt), a \(LayoutWidthWatch.shortName(of: view))"
                                    + " spans \(p(leaf.min))…\(p(leaf.max)) pt, \(p(past)) pt outside")
                    }
                    return
                }
                for child in view.subviews {
                    walk(child)
                }
            }
            walk(document)
            if let worst {
                problems.add(key: "settings|\(scene)|scroll|\(Int(clip.min))", amount: worst.past, text: worst.text)
            }
        }
    }

    private func finishSettings(_ lines: [String], failure: String?, started: UInt64) -> (lines: [String], failed: Bool) {
        let seconds = UILoadSelfTest.seconds(from: started, to: UILoadSelfTest.now())
        return (lines + [String(format: "SETTINGS:   the settings check took %.1f s", seconds),
                         failure.map { "SETTINGS CHECK FAILED: \($0)" } ?? "SETTINGS CHECK OK"], failure != nil)
    }
}
