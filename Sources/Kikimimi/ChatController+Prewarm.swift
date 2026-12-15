// チャットの先読み: 窓が見えている間に、指示の文 (system) だけを先に LLM に読ませ、頭の覚えを作っておく。
// 初めの発言の答えが、指示の文を読む時間 (4B で約 26 秒・9B で約 87 秒) を待たずに始まるようにする。

import AppKit
import Foundation
import KikimimiCore

extension ChatController {
    /// 今の様子 (走らせるか・止めるかの決まりに渡す値)
    func prewarmConditions() -> ChatPrewarmConditions? {
        guard let model else { return nil }
        return ChatPrewarmConditions(
            windowVisible: windowVisible,
            llmInstalled: model.isChatLLMInstalled,
            isAnswering: isAnswering,
            isPriming: isPriming,
            otherLLMWork: model.chatPrewarmOtherLLMWork,
            recordingOrTranscribing: model.chatPrewarmRecordingOrTranscribing,
            memoryTight: MemoryBudget.isTight,
            // 本物の LLM で通す確認 (UILoadRealChatCheck) の間だけは、ふだんと同じに先読みする
            selfTest: UILoadHooks.realChatModel == nil
                && (UILoadHooks.isActive || LaunchMode.current.isSelfTest || selfTestReply != nil
                    || selfTestError != nil || model.llm.selfTestGenerator != nil))
    }

    /// 窓が出た時
    func windowAppeared() {
        windowVisible = true
        prewarm()
    }

    /// 閉じた窓が、また見えた時 (窓の知らせから)。見えている間に来た知らせ (隠れていた窓が出た等) では何もしない
    /// 窓がもう出ていない時も何もしない (true → false と続けて来た後の、遅れた呼び出しで、出ていない窓を「見えている」にしない為)
    func windowShownAgain() {
        guard !windowVisible, ChatWindow.isOnScreen else { return }
        windowAppeared()
    }

    /// 閉じた窓が、また画面に出たら `windowShownAgain` を呼ぶように見張る (窓の isVisible。
    /// 画面が消えている・ほかの窓に隠れている時は「見えた」の知らせが来ないので、こちらで受ける)
    func watchForReopen(of window: NSWindow) {
        windowWatch?.invalidate()
        windowWatch = window.observe(\.isVisible, options: [.new]) { [weak self] _, change in
            guard change.newValue == true else { return }
            Task { @MainActor in self?.windowShownAgain() }
        }
    }

    /// 窓がもう出ていないのに、中身が消えた時の予備 (onDisappear から)。
    /// 窓の知らせ (`windowClosed`) が先に片付けていれば、何もしない
    func windowClosing() {
        guard windowVisible else { return }
        windowClosed()
    }

    /// 窓を閉じた時: 先読みを止める (この後、呼ぶ側が今までどおり LLM を手放す)
    func windowDisappeared() {
        windowVisible = false
        primeAgain = false
        primeFlag?.set()
    }

    /// チャットのメモリの欄が変わってから、先読みを頼むまで待つ秒数。打っている間 (この秒数より短い間をおいて変わり続ける間) は走らせない
    static let memoryPrewarmDelay: Double = 2

    /// チャットのメモリの欄が変わった (AppModel.chatInstructions の didSet から。値が変わった時だけ来るので、窓を開いた時には来ない)。
    /// 1 字ごとに先読みを走らせると、打ちかけの文で読んだ分がむだになるので、最後の変化から memoryPrewarmDelay 秒、
    /// 次の変化が無かった時に 1 回だけ prewarm() を呼ぶ。本番の回は、送る時の値を読むので、待ちの間に送っても指示は入る
    func memoryChanged() {
        memoryPrewarmTask?.cancel()
        memoryPrewarmTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.memoryPrewarmDelay * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.memoryPrewarmTask = nil
            self.memoryPrewarmCalls += 1
            self.prewarm()
        }
    }

    /// 指示の文が変わる設定 (チャットの LLM・リサーチ・すぐ変える) が変わった時と、LLM のほかの仕事・録音・
    /// 文字起こしが終わった時に呼ぶ。画面の言語を変えた時は、窓の中身が作り直されて onAppear から来る
    /// (指示の文の、設定の項目の名前が、画面の言語で変わる為)。走らせてよい時だけ、先読みを始める
    func prewarm() {
        prewarmRequests += 1
        guard let model, let conditions = prewarmConditions() else { return }
        if conditions.isPriming {
            // 走っている先読みは、古い指示の文かもしれない。終わった後に、もう 1 度
            primeAgain = true
            return
        }
        guard ChatPrewarm.shouldRun(conditions) else { return }
        // 初めの回と同じ指示の文になる依頼 (履歴なし・発言なし・ページなし)。`runTurn` と同じ決め方
        let snapshot = model.chatSettingsSnapshot()
        let state = model.chatAppState(lastActions: [])
        let catalog = model.chatCatalog
        let research = researchOn
        let autoApply = model.chatAutoApply && !pagesReadInConversation
        // 利用者がチャットに書いた指示 (本番の回と同じ所から読む)
        let instructions = model.chatPromptInstructions
        let flag = CancelFlag()
        primeFlag = flag
        primeAgain = false
        isPriming = true
        primeRuns += 1
        // 見張り: 窓を閉じた・録音や文字起こし・LLM のほかの仕事が始まったら、旗を立てる (束の合間に止まる)
        let watcher = Task { @MainActor [weak self] in
            while !Task.isCancelled, !flag.isSet {
                if let self, let now = self.prewarmConditions(), ChatPrewarm.shouldStop(now) { flag.set() }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        lastPrimeTokens = nil
        lastPrimeSeconds = nil
        lastPrimeOutcome = nil
        let started = Date()
        Task { @MainActor [weak self] in
            let outcome: PrimeOutcome
            var tokens: Int?
            do {
                tokens = try await model.runChatLLM(shouldCancel: { flag.isSet }) { engine -> Int in
                    let prompt = try ChatPromptBuilder.build(history: [], newUserText: "", catalog: catalog, access: snapshot,
                                                             pages: [], researchOn: research, autoApply: autoApply,
                                                             state: state, instructions: instructions, engine: engine)
                    return try engine.prime(prompt, shouldCancel: { flag.isSet })
                }
                outcome = .completed
            } catch {
                outcome = flag.isSet ? .cancelled : .failed
            }
            watcher.cancel()
            guard let self, self.primeFlag === flag else { return }
            // 確認・知らせ用に覚える (この先読みが、今の先読みの時だけ)
            self.lastPrimeTokens = tokens
            self.primeTokensRead += tokens ?? 0
            self.lastPrimeSeconds = Date().timeIntervalSince(started)
            self.lastPrimeOutcome = outcome
            self.primeFlag = nil
            self.isPriming = false
            if self.primeAgain {
                self.primeAgain = false
                self.prewarm()
            }
        }
    }
}
