import Foundation
import KikimimiCore
import KikimimiLLM
import Observation

// チャットの窓の段階 (ChatPhase) は、KikimimiCore の ChatPause.swift に在る (進み具合の文の決めを試験するため)

/// 答えに付ける「設定を変える案」の札
struct ChatProposalCard: Identifiable, Equatable {
    enum State: Equatable {
        /// 押すのを待っている
        case pending
        /// 今の値と同じ (ボタンを出さない)
        case alreadySet
        /// 当てた (押して当てた・頼んだのですぐ当てた)
        case applied
        /// 当てた後に「元に戻す」で戻した
        case undone
        /// やめた
        case declined
        /// 当てられなかった
        case failed
    }

    let id: UUID
    let proposal: ChatSettingProposal
    /// 答えを受け取った時の値 (チャットの値の書き方。分からなければ nil)。「元に戻す」は、この値を当てる
    let before: String?
    var state: State
    /// 押さずに、すぐ当てた札 (頼んだ設定をすぐ変える)
    var autoApplied = false
}

/// 発言の下に出す知らせ
struct ChatNotice: Identifiable, Equatable {
    enum Kind: Equatable {
        case info
        case warning
        case error
    }

    let id = UUID()
    let kind: Kind
    /// 作った時の画面の言語の文
    let text: String
}

/// 発言 1 つに付く物 (札・「設定を開く」・知らせ)
struct ChatTurnExtras: Equatable {
    var cards: [ChatProposalCard] = []
    var opens: [ChatOpenSettings] = []
    var notices: [ChatNotice] = []
    /// 「止める」で止めた答え
    var stopped = false
}

/// チャットに見せる、今の設定の値の写し (LLM のスレッドから読むので、値だけを持つ)
struct ChatSettingsSnapshot: ChatSettingsAccess, Sendable {
    let values: [String: String]

    func currentValue(for key: String) -> String? { values[key] }
}

/// Web ページを読む口 (確認用に差し替えられる)
protocol ChatPageFetching: Sendable {
    func fetch(_ url: URL) async throws -> ChatWebPage
}

/// LLM とのチャットの状態と動き。会話も、リサーチの入り切りも保存しない (アプリを開くたびに空・切)
@MainActor
@Observable
final class ChatController {
    /// やり取り (答えは、印を取り除いた見える文)
    private(set) var messages: [ChatMessage] = []
    /// 発言ごとの札・ボタン・知らせ (発言の id ごと)
    private(set) var extras: [UUID: ChatTurnExtras] = [:]
    /// 出している途中の答え (印を隠した物)
    private(set) var streamingText = ""
    private(set) var phase: ChatPhase = .idle
    /// リサーチ (Web ページを読む)。保存しない。チャットの答えからは決して変えない。
    /// 入れるのは requestResearchOn → 確認のシート → confirmResearchOn の 2 段だけ
    private(set) var researchOn = false
    /// リサーチを入れるかの確認のシートを出している
    var showsResearchConfirm = false
    /// 入力の欄の文
    var draft = ""

    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored var fetcher: ChatPageFetching = ChatWebFetcher()
    /// Web ページを読みに行った回数 (確認用)
    @ObservationIgnored private(set) var fetchCount = 0
    /// 確認用: 入れると、LLM を呼ばずに、この文を答えにする (LLM の手前までの道を確かめる)
    @ObservationIgnored var selfTestReply: String?
    /// 確認用: 入れると、LLM を呼ぶ所でこの失敗を投げる (本物の失敗と同じ catch で受け止める。selfTestReply より先に見る)
    @ObservationIgnored var selfTestError: Error?
    /// 確認用: selfTestReply の答えを、この訳で出すのをやめた事にする (nil は、書き終えた扱い)
    @ObservationIgnored var selfTestFinish: LlamaEngine.Finish?
    @ObservationIgnored private var cancelFlag: CancelFlag?
    /// 今のやり取りを進めている Task (「止める」で cancel し、ページを受け取っている途中でも、すぐに止める)
    @ObservationIgnored private var turnTask: Task<Void, Never>?
    /// 何回目のやり取りか (「新しいチャット」の後に、前の答えが入らないように)
    @ObservationIgnored private var serial = 0
    /// 声でのやりとり (マイクで聞いて送り、答えを読み上げる。入・切は覚えない)
    let voice = ChatVoiceController()
    /// 声で送ったやり取りの番号 (この回の答えだけを読み上げる。手で打って送った回は読まない)
    @ObservationIgnored private var voiceTurn: Int?
    /// この会話で、Web ページを読んだ事が在る (それから後の回は、頼んだ設定もすぐには変えず、札で確かめる)。
    /// 「新しいチャット」で下ろす
    private(set) var pagesReadInConversation = false
    /// 頼んでいるかの確かめ (`ChatIntentCheck`) を走らせた回数 (確認用。本物の LLM でも、確認用の答えでも数える)
    @ObservationIgnored private(set) var intentChecks = 0
    /// 確認用: selfTestReply の回に、頼んでいるかの確かめの答えを、この文にする (nil なら、確かめは答えなし = 読めない扱い)
    @ObservationIgnored var selfTestIntentAnswer: String?
    /// 確認用: 頼んでいるかの確かめに渡した依頼 (画面にも履歴にも出ない事を見るため)
    @ObservationIgnored private(set) var lastIntentPrompt: LLMPrompt?

    init() {
        voice.chat = self
    }

    /// 答えを出している途中の、書き換えの間引き (1 秒に 20 回まで)
    static let streamInterval: TimeInterval = 0.05

    var isAnswering: Bool { phase != .idle }

    // MARK: リサーチ

    /// 「入れる…」: 確認のシートを出すだけ (まだ入れない)
    func requestResearchOn() {
        showsResearchConfirm = true
    }

    /// 確認のシートの「自己責任で入れる」
    func confirmResearchOn() {
        researchOn = true
        showsResearchConfirm = false
    }

    /// 確認のシートの「キャンセル」
    func cancelResearchOn() {
        showsResearchConfirm = false
    }

    /// 「切る」(確認なし)
    func turnResearchOff() {
        researchOn = false
    }

    // MARK: やり取り

    /// 「新しいチャット」: 会話を空にする (答えの途中なら止める)
    func newChat() {
        voice.turnOff()
        stop()
        turnTask = nil
        serial += 1
        messages = []
        extras = [:]
        streamingText = ""
        phase = .idle
        draft = ""
        pagesReadInConversation = false
    }

    /// 送れるか (LLM が入っていて、答えを待っていない)
    var canSend: Bool {
        guard let model, !isAnswering else { return false }
        guard selfTestReply != nil || model.isChatLLMInstalled else { return false }
        return !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 下書きを送る
    func send() {
        guard canSend else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        startTurn(text)
    }

    /// 声で聞き取った文を送る (打ちかけの下書きは消さない)。この回の答えは読み上げる。送れなければ false
    func send(voice text: String) -> Bool {
        guard let model, !isAnswering, selfTestReply != nil || model.isChatLLMInstalled else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        startTurn(trimmed)
        voiceTurn = serial
        return true
    }

    /// 声でのやりとりを切にした (送った回の答えは、もう読まない)
    func voiceTurnEnded() {
        voiceTurn = nil
    }

    private func startTurn(_ text: String) {
        // 前のやり取りまでの、変えられないまま残っている札を閉じる (会話が先へ進んだので)
        closeUnavailableCards()
        let history = messages
        let user = ChatMessage(role: .user, text: text)
        messages.append(user)
        let flag = CancelFlag()
        cancelFlag = flag
        serial += 1
        let turn = serial
        streamingText = ""
        phase = .waitingForLLM
        turnTask = Task { await runTurn(userID: user.id, text: text, history: history, flag: flag, turn: turn) }
    }

    /// 「止める」: そこまでの見える文を答えとして残す。
    /// 旗を立て (LLM が答えている間は、これを見て止まる)、Task も cancel する (ページの受け取りは、これで、すぐに終わる)
    func stop() {
        cancelFlag?.set()
        turnTask?.cancel()
    }

    private func runTurn(userID: UUID, text: String, history: [ChatMessage], flag: CancelFlag, turn: Int) async {
        let read = await readPages(in: text, flag: flag, turn: turn)
        guard turn == serial, let model else { return }
        var notices = read.notices
        if flag.isSet {
            finish(reply: "", pagesRead: !read.pages.isEmpty, notices: notices, stopped: true, userID: userID)
            return
        }
        phase = .waitingForLLM
        let snapshot = model.chatSettingsSnapshot()
        let catalog = model.chatCatalog
        let research = researchOn
        let pages = read.pages
        // 頼んだ設定をすぐ変えるか (この会話でページを読んでいれば、すぐには変えない。指示の文も「案を出す」にする)
        let autoApply = model.chatAutoApply
        let pagesBefore = pagesReadInConversation
        let promptAutoApply = autoApply && !pagesBefore && pages.isEmpty
        // 頼んでいるかの確かめの依頼 (今の発言だけから作る)
        let intentPrompt = ChatIntentCheck.prompt(userText: text)
        // 確かめの答え (頼んでいる = true。走らせなかった・答えが無い時は nil)
        let intent = LockedBox<Bool>()
        let intentRan = LockedBox<Bool>()
        // LLM のスレッドからも呼ぶので、値だけを持つ閉じた式にする
        let pagesThisTurn = !pages.isEmpty
        let needsIntent: @Sendable (String) -> Bool = { reply in
            ChatAutoApply.needsIntentCheck(autoApply: autoApply, pagesReadThisTurn: pagesThisTurn,
                                           pagesReadInConversation: pagesBefore,
                                           hasProposals: !ChatActionParser.parse(reply, catalog: catalog,
                                                                                 allowSettings: !pagesThisTurn).proposals.isEmpty)
        }
        let latest = LockedBox<String>()
        // 答えを出すのをやめた訳 (上限で切れたか)。答えの generate の直後に読む
        let ended = LockedBox<LlamaEngine.Finish>()
        let throttle = StreamThrottle(interval: Self.streamInterval)
        do {
            // 確認用: 本物の LLM を呼ぶ所の代わり (失敗は下の catch で、本物の失敗と同じに受け止める)
            if let error = selfTestError { throw error }
            let reply: String
            if let canned = selfTestReply {
                // やめた訳も、決めた物を使う (下の「切れた」の知らせを、本物と同じ道で付ける)
                reply = canned
                ended.value = selfTestFinish
                // 頼んでいるかの確かめも、本物と同じ決まりで走らせる (答えは、決めた文)
                if needsIntent(canned) {
                    intentRan.value = true
                    lastIntentPrompt = intentPrompt
                    intent.value = selfTestIntentAnswer.map { ChatIntentCheck.isRequested($0) }
                }
            } else {
                reply = try await model.runChatLLM(shouldCancel: { flag.isSet }) { [weak self] engine in
                    // ここから LLM の番 (読み込みと、先の監査・翻訳が終わった)
                    Task { @MainActor in self?.began(turn: turn) }
                    let prompt = try ChatPromptBuilder.build(history: history, newUserText: text, catalog: catalog,
                                                             access: snapshot, pages: pages, researchOn: research,
                                                             autoApply: promptAutoApply, engine: engine)
                    let answer = try engine.generate(prompt, shouldCancel: { flag.isSet }, onText: { full in
                        latest.value = full
                        if throttle.shouldSend() {
                            Task { @MainActor in self?.stream(full, turn: turn) }
                        }
                    })
                    // この中は LLM の番を持ったまま (ほかの generate は、この間に同じ engine で走らない)
                    ended.value = engine.lastFinish
                    // 答えに設定の印が在れば、同じ LLM に、頼んでいるかを短く聞く (失敗・止めた時は答えなし = 札で確かめる)
                    if needsIntent(answer), !flag.isSet {
                        intentRan.value = true
                        if let said = try? engine.generate(intentPrompt, shouldCancel: { flag.isSet }) {
                            intent.value = ChatIntentCheck.isRequested(said)
                        }
                    }
                    return answer
                }
            }
            if intentRan.value == true { intentChecks += 1 }
            guard turn == serial else { return }
            // 答えが、書き終える前に上限で切れた・次の字を選べずに止まった: 終わったように見せず、そう知らせる
            if let reason = ended.value, reason != .complete {
                notices.append(ChatNotice(kind: .warning, text: L("The answer was cut off before it finished.")))
            }
            finish(reply: reply, pagesRead: !pages.isEmpty, notices: notices, stopped: false, userID: userID,
                   intent: intent.value)
        } catch LLMError.cancelled {
            guard turn == serial else { return }
            finish(reply: latest.value ?? "", pagesRead: !pages.isEmpty, notices: notices, stopped: true, userID: userID)
        } catch {
            guard turn == serial else { return }
            // 利用者が止めた (Task の cancel で投げられた物も): 失敗の知らせを付けず、止めた答えにする
            if flag.isSet {
                finish(reply: latest.value ?? "", pagesRead: !pages.isEmpty, notices: notices, stopped: true, userID: userID)
                return
            }
            notices.append(ChatNotice(kind: .error, text: error.localizedDescription))
            finish(reply: "", pagesRead: !pages.isEmpty, notices: notices, stopped: false, userID: userID)
        }
    }

    private func began(turn: Int) {
        guard turn == serial, phase == .waitingForLLM else { return }
        phase = .answering
    }

    private func stream(_ full: String, turn: Int) {
        guard turn == serial, isAnswering else { return }
        phase = .answering
        streamingText = ChatActionParser.visiblePrefix(full)
        if voiceTurn == turn { voice.answer(streamingText, final: false) }
    }

    /// 発言の URL のページを読む。リサーチが切なら、読まずに知らせだけを返す
    private func readPages(in text: String, flag: CancelFlag, turn: Int) async -> (pages: [ChatWebPage], notices: [ChatNotice]) {
        let urls = ChatURLs.urls(in: text)
        guard !urls.isEmpty else { return ([], []) }
        guard researchOn else {
            return ([], [ChatNotice(kind: .info, text: L("Research is off, so no web pages were read."))])
        }
        phase = .readingPages
        var pages: [ChatWebPage] = []
        var notices: [ChatNotice] = []
        for url in urls {
            if flag.isSet || turn != serial { break }
            guard ChatURLs.isAllowed(url) else {
                notices.append(ChatNotice(kind: .warning, text: L("Could not read %1$@: %2$@", url.absoluteString,
                                                                  L("Only public https pages can be read."))))
                continue
            }
            fetchCount += 1
            do {
                let page = try await fetcher.fetch(url)
                pages.append(page)
                notices.append(ChatNotice(kind: .info, text: page.title.isEmpty
                                          ? L("Read %@", url.absoluteString)
                                          : L("Read “%1$@” (%2$@)", page.title, url.absoluteString)))
            } catch {
                // 利用者が止めた (Task の cancel で受け取りが終わった): 「読めなかった」とは知らせない
                if flag.isSet || turn != serial { break }
                notices.append(ChatNotice(kind: .warning, text: L("Could not read %1$@: %2$@", url.absoluteString,
                                                                  error.localizedDescription)))
            }
        }
        return (pages, notices)
    }

    /// 答えを受け取る (LLM の答えと、確認用に決めた答えの、共通の入り口)。
    /// 足した assistant の発言の id を返す (答えが空で、足さなかった時は nil)
    /// `intent` は、頼んでいるかの確かめの答え (頼んでいる = true。確かめていない・答えが無い時は nil = 札で確かめる)
    @discardableResult
    func receive(reply: String, pagesRead: Bool, notices: [ChatNotice] = [], stopped: Bool = false,
                 intent: Bool? = nil) -> UUID? {
        guard let model else { return nil }
        // この回より前に、この会話でページを読んだか (この回に読んだ事は、この回の後から効く)
        let pagesBefore = pagesReadInConversation
        if pagesRead { pagesReadInConversation = true }
        var extra = ChatTurnExtras(notices: notices, stopped: stopped)
        let visible: String
        if stopped {
            // 止めた答えは、見える所だけを残し、案は出さない
            visible = ChatActionParser.visiblePrefix(reply).trimmingCharacters(in: .whitespacesAndNewlines)
            extra.notices.append(ChatNotice(kind: .info, text: L("Stopped.")))
        } else {
            // ページを読んだ回は、外から来た文に動かされうるので、設定の案を当てない
            let parsed = ChatActionParser.parse(reply, catalog: model.chatCatalog, allowSettings: !pagesRead)
            visible = parsed.visibleText.trimmingCharacters(in: .whitespacesAndNewlines)
            extra.cards = parsed.proposals.map { proposal in
                let current = model.proposalBeforeValue(for: proposal.key, requested: proposal.value)
                let before = current.map { proposal.item.normalizedValue($0) ?? $0 }
                return ChatProposalCard(id: UUID(), proposal: proposal, before: before,
                                        state: before == proposal.value ? .alreadySet : .pending)
            }
            extra.opens = parsed.opens
            // 頼んだ設定をすぐ変えるか (決まりは ChatAutoApply の 1 か所)
            if !extra.cards.isEmpty {
                let decision = ChatAutoApply.decide(autoApply: model.chatAutoApply, pagesReadThisTurn: pagesRead,
                                                    pagesReadInConversation: pagesBefore, intentRequested: intent)
                if decision == .apply {
                    for index in extra.cards.indices where extra.cards[index].state == .pending {
                        // 当てられない時 (今は変えられない設定など) は、押すのを待つ札のまま
                        if applyCard(at: index, in: &extra) { extra.cards[index].autoApplied = true }
                    }
                } else if model.chatAutoApply, pagesBefore,
                          extra.cards.contains(where: { $0.state == .pending }) {
                    extra.notices.append(ChatNotice(kind: .info, text: L("After reading pages, changes are confirmed first.")))
                }
            }
            if pagesRead, parsed.rejected.contains(where: { $0.lowercased().hasPrefix("[[set") }) {
                extra.notices.append(ChatNotice(kind: .warning, text: L("Web pages were read for this answer, so its setting changes are not offered.")))
            }
            if !parsed.rejected.isEmpty {
                extra.notices.append(ChatNotice(kind: .warning, text: LPlural(parsed.rejected.count,
                    one: "%d action in the answer was not used.", other: "%d actions in the answer were not used.")))
            }
        }
        guard !visible.isEmpty || !extra.cards.isEmpty || !extra.opens.isEmpty else {
            // 答えが空: 発言に知らせだけを付ける (その回の user の発言は、対にならないので、次の依頼の履歴に入らない)
            if let last = messages.last, last.role == .user {
                // 止めてもいない・知らせも無いのに答えが空: 何も返らなかった訳を、発言に知らせる
                if !stopped && extra.notices.isEmpty {
                    extra.notices.append(ChatNotice(kind: .warning, text: L("The LLM returned an empty answer.")))
                }
                var userExtra = extras[last.id] ?? ChatTurnExtras()
                userExtra.notices += extra.notices
                userExtra.stopped = stopped
                extras[last.id] = userExtra
            } else if !extra.notices.isEmpty {
                let message = ChatMessage(role: .assistant, text: "")
                messages.append(message)
                extras[message.id] = extra
                return message.id
            }
            return nil
        }
        let message = ChatMessage(role: .assistant, text: visible)
        messages.append(message)
        extras[message.id] = extra
        return message.id
    }

    private func finish(reply: String, pagesRead: Bool, notices: [ChatNotice], stopped: Bool, userID: UUID,
                        intent: Bool? = nil) {
        streamingText = ""
        phase = .idle
        cancelFlag = nil
        turnTask = nil
        receive(reply: reply, pagesRead: pagesRead, notices: notices, stopped: stopped, intent: intent)
        // 声で送った回: 答えの残りを読む。止めた・失敗した時は、読むのも聞くのもやめる
        if voiceTurn == serial {
            voiceTurn = nil
            if stopped || notices.contains(where: { $0.kind == .error }) {
                voice.answerFailed()
            } else {
                voice.answer(ChatActionParser.visiblePrefix(reply), final: true)
            }
        }
    }

    // MARK: 札

    /// 札の「変える」。利用者が押した時だけ呼ぶ
    func apply(card id: UUID, in messageID: UUID) {
        guard var extra = extras[messageID],
              let index = extra.cards.firstIndex(where: { $0.id == id }), extra.cards[index].state == .pending else { return }
        if !applyCard(at: index, in: &extra) {
            extra.cards[index].state = .failed
            extra.notices.append(ChatNotice(kind: .error, text: L("This setting could not be changed.")))
        }
        extras[messageID] = extra
    }

    /// 札 1 つを当てる (押した時と、頼んだ設定をすぐ変える時の共通)。当てたら、札を「当てた」にし、要る知らせを足して true。
    /// 当てられなければ、札も知らせも変えずに false
    private func applyCard(at index: Int, in extra: inout ChatTurnExtras) -> Bool {
        guard let model else { return false }
        let proposal = extra.cards[index].proposal
        guard model.applyChatSetting(key: proposal.key, value: proposal.value) else { return false }
        extra.cards[index].state = .applied
        switch SettingKey(rawValue: proposal.key) {
        case .uiLanguage? where model.needsReopenForLanguage:
            extra.notices.append(ChatNotice(kind: .info, text: L("The text on screen has already changed. Standard menu bar items (Edit, Window, and so on) change when you reopen Kikimimi.")))
        case .modelID? where model.availability(of: model.currentModel) == .notInstalled,
             .llmModelID? where !model.isLLMInstalled,
             .chatLLMModelID? where !model.isChatLLMInstalled:
            extra.notices.append(ChatNotice(kind: .info, text: L("This model is not downloaded yet. Download it in Settings.")))
        default:
            break
        }
        return true
    }

    /// 札の「元に戻す」: 当てた札の、前の値を当て直す (押した時だけ呼ぶ)
    func undo(card id: UUID, in messageID: UUID) {
        guard let model, var extra = extras[messageID],
              let index = extra.cards.firstIndex(where: { $0.id == id }), extra.cards[index].state == .applied,
              let before = extra.cards[index].before else { return }
        if model.applyChatSetting(key: extra.cards[index].proposal.key, value: before) {
            extra.cards[index].state = .undone
        } else {
            extra.notices.append(ChatNotice(kind: .error, text: L("This setting could not be changed.")))
        }
        extras[messageID] = extra
    }

    /// 札の「やめる」
    func decline(card id: UUID, in messageID: UUID) {
        guard var extra = extras[messageID],
              let index = extra.cards.firstIndex(where: { $0.id == id }), extra.cards[index].state == .pending else { return }
        extra.cards[index].state = .declined
        extras[messageID] = extra
    }

    /// 次の発言を送る時に呼ぶ: まだ待っている札のうち、今は変えられない札を「変更なし」(`.declined`) にする。
    /// 変えられる札は残す。どれを閉じるかは ChatStaleCards が決める
    private func closeUnavailableCards() {
        guard let model else { return }
        for (messageID, extra) in extras where !extra.cards.isEmpty {
            let close = ChatStaleCards.idsToClose(
                extra.cards.map { ChatStaleCards.Card(id: $0.id, key: $0.proposal.key, isPending: $0.state == .pending) },
                isUnavailable: { key in SettingKey(rawValue: key).flatMap { model.unavailableReason(for: $0) } != nil })
            guard !close.isEmpty else { continue }
            var updated = extra
            for index in updated.cards.indices where close.contains(updated.cards[index].id) {
                updated.cards[index].state = .declined
            }
            extras[messageID] = updated
        }
    }

    /// 確認用: 窓の中身を空にし、リサーチを切に戻す
    func selfTestReset() {
        newChat()
        researchOn = false
        showsResearchConfirm = false
        selfTestReply = nil
        selfTestError = nil
        selfTestFinish = nil
        selfTestIntentAnswer = nil
        lastIntentPrompt = nil
    }

    /// 確認用: 段階だけを替える (絵を撮るため。LLM は呼ばない。撮った後は `.idle` に戻す)
    func selfTestSetPhase(_ newPhase: ChatPhase) {
        phase = newPhase
    }
}

/// 出している途中の文を、画面へ渡す回数を間引く (どのスレッドからでも呼べる)
final class StreamThrottle: @unchecked Sendable {
    private let lock = NSLock()
    private let interval: TimeInterval
    private var last: TimeInterval = 0

    init(interval: TimeInterval) {
        self.interval = interval
    }

    /// 前に渡してから interval 秒たっていれば true (その時刻を覚える)
    func shouldSend() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= interval else { return false }
        last = now
        return true
    }
}
