// モデルの名前と役目の確認 (MODELS CHECK): ツールバーの 2 つのピッカー (文字起こし・監査と翻訳の LLM)、
// チャットの窓のチャットの LLM のピッカー、設定の画面の 3 つのピッカーが、同じ名前を出し、それぞれの設定だけを変える事を見る。
// 手元のモデルは、確認の間だけ「在る事にする」(AppModel の一覧の印だけを変え、ファイルは読まない・書かない)。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 確かめて、出力の行と失敗したかを返す。`screenshots` があれば、絵 50 (ツールバー) と 52 (設定の LLM のタブ) を残す。
    /// 本物の設定には書かない (確認用の起動は、設定を保存しない)。変えた値は、終わりに元に戻す
    func modelsCheck(screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("models check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("MODELS: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        // 確認の間だけ変える物の、始める前の値
        let installedBefore = model.installedLLMIDs
        let customBefore = model.customLLMFiles
        let llmBefore = model.llmModelID
        let chatLLMBefore = model.chatLLMModelID
        let tabBefore = model.settingsTab
        let frameBefore = SelfTestUI.mainWindow()?.frame
        defer {
            for window in ChatWindow.all() { window.close() }
            for window in settingsWindows() { window.close() }
            model.llmModelID = llmBefore
            model.chatLLMModelID = chatLLMBefore
            model.installedLLMIDs = installedBefore
            model.customLLMFiles = customBefore
            model.settingsTab = tabBefore
            if let frameBefore, let window = SelfTestUI.mainWindow() { window.setFrame(frameBefore, display: true) }
        }

        // 1. 手元に 4B と 2B と、取り込んだ GGUF が 1 つ在る事にする。監査・翻訳は 4B、チャットは「同じ」
        let fourB = "qwen3.5-4b", twoB = "qwen3.5-2b"
        let file = "selftest-models-check.gguf"
        model.installedLLMIDs = [fourB, twoB]
        model.customLLMFiles = [file]
        model.llmModelID = fourB
        model.chatLLMModelID = ""
        guard let window = SelfTestUI.mainWindow() else {
            step("a main window is shown", false, "no visible main window")
            return finishModels(lines, failure: failure)
        }
        // ふつうの幅 (絵と同じ 1200 pt)
        var frame = window.frame
        frame.origin.y += frame.height - 800
        frame.size = CGSize(width: 1200, height: 800)
        window.setFrame(frame, display: true)
        await settle()

        // 2. ツールバーに 2 つのピッカー: 文字起こしは「Whisper …」、LLM は今の LLM の名前。役目の名前も出ている
        let whisperName = model.transcriptionModelName
        // ピッカーは選んだ項目の字を出す (一覧の名前と同じ。おすすめの印つき)
        let fourBName = model.llmListName(id: fourB)
        let seen = UILoadHooks.modelBar
        let whisperMenu = toolbarButton(in: window) { SelfTestUI.hasTitle($0, whisperName) }
        let llmMenu = toolbarButton(in: window) { SelfTestUI.hasTitle($0, fourBName) }
        step("two model pickers in the toolbar",
             whisperMenu != nil && llmMenu != nil && whisperName.hasPrefix("Whisper ")
                && seen?.transcription == whisperName && seen?.llm == fourBName && seen?.showsRoles == true
                && seen?.llmEnabled == true,
             "Whisper picker \(whisperMenu.map { "\"\(SelfTestUI.title(of: $0))\"" } ?? "not found"), "
                + "LLM picker \(llmMenu.map { "\"\(SelfTestUI.title(of: $0))\"" } ?? "not found"), "
                + "drawn \(seen.map { "\"\($0.transcription)\" / \"\($0.llm)\", roles \($0.showsRoles), LLM enabled \($0.llmEnabled)" } ?? "nothing"), "
                + "toolbar buttons \(toolbarTitles(in: window))")
        if let screenshots {
            lines.append(shot("50-toolbar-model-pickers", in: window, to: screenshots))
        }

        // 3. ツールバーの LLM のピッカーで 2B を選ぶ (本物のメニューの項目を押す): 監査・翻訳の LLM だけが変わる
        let twoBList = model.llmListName(id: twoB)
        let pickedInToolbar = llmMenu.map { choose(twoBList, in: $0) } ?? "the LLM picker was not found"
        await settle()
        let twoBName = model.llmListName(id: twoB)
        step("choosing in the toolbar LLM picker changes only the audit & translation LLM",
             model.llmModelID == twoB && model.chatLLMModelID == "" && UILoadHooks.modelBar?.llm == twoBName,
             "\(pickedInToolbar), llmModelID \(model.llmModelID) (expected \(twoB)), "
                + "chatLLMModelID \"\(model.chatLLMModelID)\" (expected empty), drawn \"\(UILoadHooks.modelBar?.llm ?? "nothing")\"")
        // 監査・翻訳の最中は押せない (理由は説明に出る)。選んでいる結果に、後の仕事が在る事にして見る
        if let job = model.selectedJob, job.postState == .idle {
            job.postState = .running(.translate, message: L("Translating…"), progress: 0.4)
            await settle()
            // 部品の「押せない」は、描いた後に少し遅れて付く事があるので、2 秒まで待つ
            _ = await ChatCheck.waitUntil(2) {
                toolbarButtons(in: window).contains { SelfTestUI.hasTitle($0, twoBName) && !$0.isEnabled }
            }
            let matching = toolbarButtons(in: window).filter { SelfTestUI.hasTitle($0, twoBName) }
            // 押せるかは、元に戻す前の今、読んでおく (戻した後に読むと、押せる側を読んでしまう)
            let blockedEnabled = matching.first?.isEnabled
            let blockedSeen = UILoadHooks.modelBar
            let blockedDetail = matching.map { button in
                let items = (button as? NSPopUpButton)?.itemArray.map { $0.isEnabled ? "on" : "off" } ?? []
                return "\(type(of: button)) enabled \(button.isEnabled), cell \(button.cell?.isEnabled ?? false), items \(items)"
            }
            job.postState = .idle
            await settle()
            step("the LLM picker is disabled during audit or translation",
                 blockedSeen?.llmEnabled == false && blockedEnabled == false && model.auditLLMMenuBlockedReason == nil,
                 "drawn enabled \(blockedSeen.map { "\($0.llmEnabled)" } ?? "nothing"), "
                    + "button \(blockedEnabled.map { $0 ? "enabled" : "disabled" } ?? "not found"), found \(blockedDetail), "
                    + "enabled again after \(model.auditLLMMenuBlockedReason == nil ? "idle" : "still blocked")")
        } else {
            lines.append("MODELS: the LLM picker is disabled during audit or translation: skipped (no idle selected result)")
        }

        // 4. 狭い窓 (880 pt): ピッカーが「>>」に入らず、名前が読める (役目の名前は出さない)
        frame = window.frame
        frame.size.width = 880
        window.setFrame(frame, display: true)
        await settle()
        let narrowSeen = UILoadHooks.modelBar
        let narrowWhisper = toolbarButton(in: window) { SelfTestUI.hasTitle($0, whisperName) }
        let narrowLLM = toolbarButton(in: window) { SelfTestUI.hasTitle($0, twoBName) }
        step("at 880 pt both pickers stay in the toolbar",
             narrowWhisper != nil && narrowLLM != nil && narrowSeen?.showsRoles == false,
             "Whisper picker \(narrowWhisper.map { "\(Int(SelfTestUI.screenFrame(of: $0).width)) pt" } ?? "not found"), "
                + "LLM picker \(narrowLLM.map { "\(Int(SelfTestUI.screenFrame(of: $0).width)) pt" } ?? "not found"), "
                + "roles \(narrowSeen.map { "\($0.showsRoles)" } ?? "nothing"), toolbar buttons \(toolbarTitles(in: window)), "
                + "toolbar items \(toolbarItems(in: window))")
        frame.size.width = 1200
        window.setFrame(frame, display: true)
        await settle()

        // 5. チャットの窓のピッカー: チャットの LLM だけを変え、「同じ」に戻せる
        AppDelegate.shared?.openChatWindow?()
        var chatWindow: NSWindow?
        for _ in 0..<40 {
            chatWindow = ChatWindow.all().first { $0.isVisible }
            if chatWindow != nil { break }
            await UILoadSelfTest.sleep(0.25)
        }
        await settle()
        if let chatWindow {
            let sameName = model.sameAsAuditLLMName
            let chatMenu = SelfTestUI.buttons(in: chatWindow).first { SelfTestUI.hasTitle($0, sameName) }
            step("the chat window shows the chat LLM picker",
                 chatMenu != nil && UILoadHooks.chatLLMMenuName == sameName && sameName.contains(model.llmName(id: twoB)),
                 "picker \(chatMenu.map { "\"\(SelfTestUI.title(of: $0))\"" } ?? "not found"), drawn \"\(UILoadHooks.chatLLMMenuName ?? "nothing")\", "
                    + "buttons \(SelfTestUI.buttonTitles(in: chatWindow).filter { !$0.isEmpty })")
            let pickedFourB = chatMenu.map { choose(model.llmListName(id: fourB), in: $0) } ?? "the chat picker was not found"
            await settle()
            step("the chat picker changes only the chat LLM",
                 model.chatLLMModelID == fourB && model.llmModelID == twoB && model.chatLLM.id == fourB
                    && model.currentLLM.id == twoB && UILoadHooks.chatLLMMenuName == fourBName,
                 "\(pickedFourB), chatLLMModelID \"\(model.chatLLMModelID)\" (expected \(fourB)), llmModelID \(model.llmModelID) (expected \(twoB)), "
                    + "drawn \"\(UILoadHooks.chatLLMMenuName ?? "nothing")\"")
            let chatMenuAfter = SelfTestUI.buttons(in: chatWindow).first { SelfTestUI.hasTitle($0, fourBName) }
            let pickedSame = chatMenuAfter.map { choose(sameName, in: $0) } ?? "the chat picker was not found after choosing"
            await settle()
            step("the chat picker returns to the same LLM as audit & translation",
                 model.chatLLMModelID == "" && model.llmModelID == twoB && UILoadHooks.chatLLMMenuName == sameName,
                 "\(pickedSame), chatLLMModelID \"\(model.chatLLMModelID)\" (expected empty)")
            chatWindow.close()
            await settle()
        } else {
            step("the chat window shows the chat LLM picker", false, "the chat window did not open")
        }

        // 6. 設定の画面の 3 つのピッカー: どれも同じ所 (AppModel の名前の関数) の名前を出す。
        // 監査・翻訳の LLM は「監査・翻訳」、チャットの LLM は「チャット」、Whisper は「文字起こし」の項目に在る
        model.chatLLMModelID = "file:" + file
        model.settingsTab = .llm
        AppDelegate.shared?.openSettingsWindow?()
        var settings: NSWindow?
        for _ in 0..<40 {
            settings = settingsWindows().first
            if settings != nil { break }
            await UILoadSelfTest.sleep(0.25)
        }
        await settle()
        if let settings {
            let auditTitle = model.llmListName(id: twoB)
            let chatTitle = model.llmListName(id: "file:" + file)
            let titles = SelfTestUI.buttons(in: settings).map { SelfTestUI.title(of: $0) }
            // AppKit は、ピッカーの題の改行しない空白を、ふつうの空白に変えて返すので、そろえて比べる
            let auditShown = titles.contains { UITextMatch.same($0, auditTitle) }
            if let screenshots {
                lines.append(shot("52-settings-llm-tab", in: settings, to: screenshots))
            }
            model.settingsTab = .chat
            await settle()
            let chatTitles = SelfTestUI.buttons(in: settings).map { SelfTestUI.title(of: $0) }
            let chatShown = chatTitles.contains { UITextMatch.same($0, chatTitle) }
            let toolbarChatName = model.chatLLMName
            step("Settings: the LLM tab shows the same names",
                 auditShown && chatShown && UITextMatch.same(toolbarChatName, chatTitle),
                 "audit & translation \"\(auditTitle)\" \(auditShown ? "shown" : "not shown") in “Audit & translation”, "
                    + "chat \"\(chatTitle)\" \(chatShown ? "shown" : "not shown") in “Chat”, "
                    + "pickers \(titles.filter { !$0.isEmpty }) and \(chatTitles.filter { !$0.isEmpty })")
            model.settingsTab = .transcription
            await settle()
            let whisperTitle = model.transcriptionChoices.first { $0.id == model.modelID }?.listName ?? ""
            let transcriptionTitles = SelfTestUI.buttons(in: settings).map { SelfTestUI.title(of: $0) }
            step("Settings: the transcription tab shows the same Whisper name",
                 whisperTitle.hasPrefix("Whisper ") && whisperTitle.contains(model.transcriptionModelName)
                    && transcriptionTitles.contains { UITextMatch.same($0, whisperTitle) },
                 "\"\(whisperTitle)\" \(transcriptionTitles.contains { UITextMatch.same($0, whisperTitle) } ? "shown" : "not shown"), "
                    + "pickers \(transcriptionTitles.filter { !$0.isEmpty })")
            settings.close()
            await settle()
        } else {
            step("Settings: the LLM tab shows the same names", false, "the Settings window did not open")
        }
        return finishModels(lines, failure: failure)
    }

    /// 設定の窓 (メインの窓・チャットの窓でない、見えている、閉じられる窓。SETTINGS CHECK も使う)
    func settingsWindows() -> [NSWindow] {
        let main = Set(MainWindow.all().map(ObjectIdentifier.init))
        let chat = Set(ChatWindow.all().map(ObjectIdentifier.init))
        return NSApplication.shared.windows.filter { window in
            window.isVisible && !main.contains(ObjectIdentifier(window)) && !chat.contains(ObjectIdentifier(window))
                && window.styleMask.contains(.titled) && window.attachedSheet == nil && window.sheetParent == nil
                && window.identifier?.rawValue.contains("Settings") == true
        }
    }

    /// ツールバー (窓の枠の中の、内容の外) の、見えているボタンのうち、条件に合う物
    private func toolbarButton(in window: NSWindow, where match: (NSButton) -> Bool) -> NSButton? {
        toolbarButtons(in: window).first(where: match)
    }

    private func toolbarButtons(in window: NSWindow) -> [NSButton] {
        guard let frameView = window.contentView?.superview else { return [] }
        let content = window.contentView.map { Set(SelfTestUI.descendants(of: $0).map(ObjectIdentifier.init)) } ?? []
        return SelfTestUI.descendants(of: frameView)
            .compactMap { $0 as? NSButton }
            .filter { !$0.isHiddenOrHasHiddenAncestor && !content.contains(ObjectIdentifier($0)) }
    }

    /// ツールバーの項目の、名前・見えているか・幅 (狭い窓で「>>」に入った物を調べる)
    private func toolbarItems(in window: NSWindow) -> [String] {
        guard let toolbar = window.toolbar else { return ["no toolbar"] }
        let visible = Set((toolbar.visibleItems ?? []).map(\.itemIdentifier.rawValue))
        return toolbar.items.map { item in
            let id = item.itemIdentifier.rawValue
            let view = item.view.map { view in
                "\(Int(view.frame.width))/\(Int(view.fittingSize.width)) pt"
                    + (view.window == nil ? "" : " at x \(Int(view.convert(view.bounds, to: nil).minX))")
            } ?? "no view"
            return "\(id.suffix(24)) \(visible.contains(id) ? "shown" : "hidden") \(view)"
        }
    }

    private func toolbarTitles(in window: NSWindow) -> [String] {
        toolbarButtons(in: window).map { SelfTestUI.title(of: $0) }.filter { !$0.isEmpty }
    }

    /// メニューのボタンの、その題の項目を押す (人が選ぶのと同じに、メニューの項目の動きを呼ぶ)。何をしたかの文を返す
    private func choose(_ title: String, in button: NSButton) -> String {
        // ピッカー (NSPopUpButton): 項目を選び、その項目の動きを送る (人が一覧から選んだ時と同じ道)
        if let popup = button as? NSPopUpButton, !popup.pullsDown, let menu = popup.menu {
            // AppKit は、項目の題の改行しない空白を、ふつうの空白に変えて返すので、そろえて比べる
            let index = popup.itemTitles.firstIndex { UITextMatch.same($0, title) } ?? -1
            guard index >= 0, let item = popup.item(at: index), item.isEnabled else {
                return "no item \"\(title)\" in the picker (items \(popup.itemTitles))"
            }
            popup.selectItem(at: index)
            menu.performActionForItem(at: index)
            return "chose \"\(title)\" in the picker (item action \(item.action.map { NSStringFromSelector($0) } ?? "none"), "
                + "popup action \(popup.action.map { NSStringFromSelector($0) } ?? "none"))"
        }
        guard let menu = (button as? NSPopUpButton)?.menu ?? button.menu else {
            return "the picker has no menu (\(type(of: button)))"
        }
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
        guard let (owner, index) = Self.item(titled: title, in: menu) else {
            return "no menu item \"\(title)\" (items \(Self.titles(in: menu)))"
        }
        owner.performActionForItem(at: index)
        return "chose \"\(title)\" in the menu"
    }

    /// メニューの中 (下の段のメニューも) から、題の合う項目を探す
    private static func item(titled title: String, in menu: NSMenu) -> (NSMenu, Int)? {
        for (index, item) in menu.items.enumerated() {
            if UITextMatch.same(item.title, title), item.isEnabled { return (menu, index) }
            if let sub = item.submenu, let found = Self.item(titled: title, in: sub) { return found }
        }
        return nil
    }

    private static func titles(in menu: NSMenu) -> [String] {
        menu.items.flatMap { item in [item.title] + (item.submenu.map { titles(in: $0) } ?? []) }
    }

    private func finishModels(_ lines: [String], failure: String?) -> (lines: [String], failed: Bool) {
        (lines + [failure.map { "MODELS CHECK FAILED: \($0)" } ?? "MODELS CHECK OK"], failure != nil)
    }
}
