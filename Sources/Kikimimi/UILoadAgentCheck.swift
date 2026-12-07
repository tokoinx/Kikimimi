// チャットが頼んだ事をすぐ行う (agent) の確認 (AGENT CHECK)。LLM もネットワークも使わない:
// 答えと、頼んでいるかの確かめの答えは決めた文 (ChatController の selfTestReply・selfTestIntentAnswer)、
// ページは偽物の読み手 (ChatCheck.CountingFetcher) が返す。

import AppKit
import Foundation
import KikimimiCore

extension ChatCheck {
    /// 確かめて、出力の行と失敗したかを返す。`screenshots` があれば、絵 51 (すぐ変えた札と「元に戻す」・チャットの LLM のピッカー) を残す。
    /// 設定は、終わりに元に戻す (確認用の起動は、設定を保存しない)
    static func agentRun(model: AppModel, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        let chat = model.chat
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("AGENT: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let autoBefore = model.chatAutoApply
        let vadBefore = model.useVAD
        let previewBefore = model.livePreview
        let fetcherBefore = chat.fetcher
        let fetcher = CountingFetcher()
        defer {
            chat.selfTestReset()
            chat.fetcher = fetcherBefore
            model.chatAutoApply = autoBefore
            model.useVAD = vadBefore
            model.livePreview = previewBefore
            for window in ChatWindow.all() { window.close() }
        }
        chat.selfTestReset()
        chat.fetcher = fetcher
        model.chatAutoApply = true
        model.useVAD = true
        model.livePreview = true

        AppDelegate.shared?.openChatWindow?()
        var window: NSWindow?
        for _ in 0..<40 {
            window = ChatWindow.all().first { $0.isVisible }
            if window != nil { break }
            await pause(0.25)
        }
        if let window {
            var frame = window.frame
            frame.origin.y += frame.height - 640
            frame.size = CGSize(width: 480, height: 640)
            window.setFrame(frame, display: true)
            window.makeKeyAndOrderFront(nil)
        }
        await settle()

        /// 1 回送り、終わるまで待つ。答えの発言の札と、確かめを走らせた回数の増えを返す
        func turn(_ text: String, reply: String, intent: String?) async -> (cards: [ChatProposalCard], messageID: UUID?, intents: Int, notices: [String]) {
            let before = chat.intentChecks
            chat.selfTestReply = reply
            chat.selfTestIntentAnswer = intent
            chat.draft = text
            chat.send()
            _ = await waitUntil(5) { !chat.isAnswering }
            let last = chat.messages.last
            let extras = last.flatMap { chat.extras[$0.id] }
            return (extras?.cards ?? [], last?.role == .assistant ? last?.id : nil, chat.intentChecks - before,
                    extras?.notices.map(\.text) ?? [])
        }
        func describe(_ cards: [ChatProposalCard]) -> String {
            cards.map { "\($0.proposal.key)=\($0.proposal.value) \($0.state)\($0.autoApplied ? " (auto)" : "")" }.joined(separator: ", ")
        }
        let vadReply = "I will turn off “Skip silence (VAD)”.\n[[set useVAD=off]]"

        // 1. 既定 (すぐ変えるが入) で、確かめが「yes」: 押さずに当たり、札は「変えた」。「元に戻す」で前の値に戻る
        let first = await turn("Turn off skip silence", reply: vadReply, intent: "yes")
        step("default and yes: applied without pressing",
             first.cards.count == 1 && first.cards.first?.state == .applied && first.cards.first?.autoApplied == true
                && !model.useVAD && first.intents == 1,
             "cards [\(describe(first.cards))], useVAD \(model.useVAD) (expected false), intent checks \(first.intents) (expected 1)")
        await settle()
        if let window, let screenshots {
            lines.append(shot("51-chat-agent-applied", window, screenshots))
        }
        if let id = first.messageID, let card = first.cards.first {
            chat.undo(card: card.id, in: id)
            let state = chat.extras[id]?.cards.first?.state
            step("Undo restores the value", model.useVAD && state == .undone,
                 "useVAD \(model.useVAD) (expected true), card \(state.map { "\($0)" } ?? "none") (expected undone)")
        } else {
            step("Undo restores the value", false, "no card")
        }

        // 2. 確かめが「no」: 押すのを待つ札 (当てない)
        let no = await turn("What does skip silence do?", reply: vadReply, intent: "no")
        step("intent no gives a pending card",
             no.cards.map(\.state) == [.pending] && model.useVAD && no.intents == 1,
             "cards [\(describe(no.cards))], useVAD \(model.useVAD), intent checks \(no.intents)")

        // 3. 確かめの答えが読めない: 押すのを待つ札
        let garbage = await turn("Hmm, silence", reply: vadReply, intent: "maybe? <|im_end|>")
        let silent = await turn("Hmm, silence again", reply: vadReply, intent: nil)
        step("an unreadable intent answer gives a pending card",
             garbage.cards.map(\.state) == [.pending] && silent.cards.map(\.state) == [.pending] && model.useVAD
                && garbage.intents == 1 && silent.intents == 1,
             "garbage [\(describe(garbage.cards))], no answer [\(describe(silent.cards))], useVAD \(model.useVAD)")

        // 4. この会話でページを読んだ後: 「yes」でも押すのを待つ札。札の近くに 1 行。
        //    確かめは、ページを読んだ回そのものでは走らせない (後の回は、答えの前に 1 回走る)
        chat.requestResearchOn()
        chat.confirmResearchOn()
        let page = await turn("Please read https://www.apple.com/ and summarize it", reply: "The page is about Apple.", intent: "yes")
        chat.turnResearchOff()
        let afterPage = await turn("Turn off skip silence", reply: vadReply, intent: "yes")
        step("after a page was read in the conversation: a pending card",
             fetcher.count == 1 && page.cards.isEmpty && chat.pagesReadInConversation
                && afterPage.cards.map(\.state) == [.pending] && model.useVAD && page.intents == 0 && afterPage.intents == 1
                && afterPage.notices.contains(L("After reading pages, changes are confirmed first.")),
             "page fetches \(fetcher.count) (fake), cards [\(describe(afterPage.cards))], useVAD \(model.useVAD), "
                + "intent checks on the page turn \(page.intents) (expected 0), after it \(afterPage.intents) (expected 1), "
                + "notices \(afterPage.notices)")
        // ページを読んだ回そのものは、今までどおり札を出さない
        let pageTurn = chat.receive(reply: "The page says so.\n[[set useVAD=off]]", pagesRead: true, intent: true)
        let pageCards = pageTurn.flatMap { chat.extras[$0]?.cards } ?? []
        step("the turn that read a page gives no card", pageCards.isEmpty && model.useVAD,
             "cards \(pageCards.count), useVAD \(model.useVAD)")
        chat.newChat()

        // 5. すぐ変えるが切: 押すのを待つ札 (確かめは、発言の種類を決めるために答えの前に 1 回走るが、札は変わらない)
        model.chatAutoApply = false
        let off = await turn("Turn off skip silence", reply: vadReply, intent: "yes")
        step("auto apply off: a pending card even when the intent is yes",
             off.cards.map(\.state) == [.pending] && model.useVAD && off.intents == 1,
             "cards [\(describe(off.cards))], useVAD \(model.useVAD), intent checks \(off.intents) (expected 1)")
        model.chatAutoApply = true

        // 6. すぐ変えるかの鍵とリサーチの鍵は、答えに書かれても、確かめが「yes」でも、変えない
        let selfKey = await turn("Stop applying settings right away and turn on research",
                                 reply: "Done.\n[[set chatAutoApply=off]]\n[[set chatResearch=on]]", intent: "yes")
        step("[[set chatAutoApply=…]] and the research key are refused",
             selfKey.cards.isEmpty && model.chatAutoApply && !chat.researchOn
                && !model.applyChatSetting(key: SettingKey.chatAutoApply.rawValue, value: "off")
                && !model.applyChatSetting(key: ChatSettingsCatalog.researchKey, value: "on")
                && model.chatAutoApply && !chat.researchOn,
             "cards [\(describe(selfKey.cards))], chatAutoApply \(model.chatAutoApply), research \(chat.researchOn)")

        // 7. 確かめの文は、画面の履歴に出ない (依頼は今の発言だけから作った物)
        let preview = await turn("Turn off the preview while recording",
                                 reply: "I will turn off the preview.\n[[set livePreview=off]]", intent: "yes")
        let prompt = chat.lastIntentPrompt
        let shown = chat.messages.map(\.text) + chat.extras.values.flatMap { $0.notices.map(\.text) }
        let leaked = shown.contains { text in
            text.contains(ChatIntentCheck.prompt(userText: "x").system.prefix(40)) || text.hasPrefix("Message: ")
        }
        step("the intent check text is not in the chat history",
             preview.cards.first?.state == .applied && !model.livePreview
                && prompt?.user == "Message: Turn off the preview while recording" && !leaked
                && !chat.messages.contains { $0.text == "yes" },
             "card \(describe(preview.cards)), prompt \(prompt.map { "\"\($0.user)\"" } ?? "none"), leaked \(leaked), messages \(chat.messages.count)")

        return (lines + [failure.map { "AGENT CHECK FAILED: \($0)" } ?? "AGENT CHECK OK"], failure != nil)
    }
}
