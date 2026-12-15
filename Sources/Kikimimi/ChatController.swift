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
    /// 押さずに、すぐ当てた札 (頼んだ事をすぐ行う)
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
    /// 答えの動作 `[[do …]]` の札 (書いた順)。案内の札 (「出来る事」のボタン) もここ
    var actionCards: [ChatActionCard] = []
    /// 答えを作った回の、状況の文の番号 (1〜8) の順の結果の ID (`open=<番号>` を ID に直す為)
    var resultNumbers: [UUID] = []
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
    /// 閉じた窓が、また画面に出るのを見張る物
    @ObservationIgnored var windowWatch: NSKeyValueObservation?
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
    /// 直近の回の、頼んでいるかの確かめの走らせ方 (確かめなかった回は nil。確認・知らせ用)
    @ObservationIgnored private(set) var lastIntentRun: ChatIntentRunner.Run?
    /// 直近の回で、答えに渡した発言の種類 (確かめの答えから。確認用)
    @ObservationIgnored private(set) var lastKind: ChatMessageKind = .unknown
    /// 確認用: selfTestReply の回に、頼んでいるかの確かめの答えを、この文にする (nil なら、確かめは答えなし = 読めない扱い)
    @ObservationIgnored var selfTestIntentAnswer: String?
    /// 確認用: 頼んでいるかの確かめに渡した依頼 (画面にも履歴にも出ない事を見るため)
    @ObservationIgnored private(set) var lastIntentPrompt: LLMPrompt?

    /// 先読み (指示の文だけを先に LLM に読ませる) をしている途中 (窓の下の小さい字に「準備しています」を出す)
    var isPriming = false
    /// チャットの窓が見えている (窓が出た・閉じた時に、ChatView が入れる)
    @ObservationIgnored var windowVisible = false
    /// 先読みを止める旗 (窓を閉じた・録音や監査が始まった時に立てる)
    @ObservationIgnored var primeFlag: CancelFlag?
    /// 先読みの途中に、指示の文が変わる設定が変わった: 終わった後に、もう 1 度先読みする
    @ObservationIgnored var primeAgain = false
    /// 先読みを走らせた回数 (確認用。確認用の起動では 0 のままのはず)
    @ObservationIgnored var primeRuns = 0
    /// 先読みで読んだトークンの数の合計 (確認用。続けて走った先読みは、もう読んである分を 0 と数えるので、合計で見る)
    @ObservationIgnored var primeTokensRead = 0
    /// チャットのメモリの欄が変わった後の、待ってから先読みする仕事 (次の変化で取り消す)
    @ObservationIgnored var memoryPrewarmTask: Task<Void, Never>?
    /// prewarm() が呼ばれた回数 (確認用。走らせない時も数える。画面の言語を変えた時に、指示の文の項目の名前が変わるので、
    /// 先読みが頼み直される事を ACTIONS の確認が数える)
    @ObservationIgnored var prewarmRequests = 0
    /// メモリの欄の変化で、待った後に先読みを頼んだ回数 (確認用。SETTINGS CHECK が数える)
    @ObservationIgnored var memoryPrewarmCalls = 0
    /// 探す札の、裏の探し物 (新しい find・新しい会話・窓を閉じる、で止める)
    @ObservationIgnored private var findTask: Task<Void, Never>?
    /// 窓を閉じた時に答えの途中だった: 答えが止まった所で LLM を外す
    @ObservationIgnored private var releaseWhenStopped = false
    /// 窓を閉じた後に、LLM を外せたか (確認用。外す所まで来ていない時は nil)
    @ObservationIgnored private(set) var releasedAfterClose: Bool?
    /// 窓を閉じた時の片付け (`windowClosed`) を走らせた回数 (確認用。窓を閉じた事が本当に届いたかを数で見る)
    @ObservationIgnored private(set) var windowClosedRuns = 0
    /// 確認用: selfTestReply の回で、頼んだ時の状態を取った後・答えを受け取る前に呼ぶ (答えを待つ間の操作の代わり)
    @ObservationIgnored var selfTestWhileAnswering: (() -> Void)?
    /// 確認用: 脇の文脈が無い (メモリの少ない Mac) 時と同じ道にする: 頼んでいるかの確かめを、答えの前でなく後に行う。
    /// selfTestReply の回と、本物の LLM の回の両方で効く
    @ObservationIgnored var selfTestNoSideContext = false
    /// 直近の先読みの、読んだトークンの数・かかった秒・終わり方 (確認・知らせ用。走らせていなければ nil)
    @ObservationIgnored var lastPrimeTokens: Int?
    @ObservationIgnored var lastPrimeSeconds: Double?
    @ObservationIgnored var lastPrimeOutcome: PrimeOutcome?
    /// 直近の本物の LLM の回の、答えの生成の数 (engine.lastStats。答えの generate の直後に読む)・
    /// 送ってから最初の字が出るまでの秒・送ってから答えが終わるまでの秒 (確認・知らせ用)
    @ObservationIgnored private(set) var lastAnswerStats: LlamaRunStats?
    @ObservationIgnored private(set) var lastFirstTextSeconds: Double?
    @ObservationIgnored private(set) var lastTurnSeconds: Double?

    /// 先読みの終わり方
    enum PrimeOutcome: String {
        case completed
        case cancelled
        case failed
    }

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
        stopFind()
        turnTask = nil
        serial += 1
        // 走っていた回は finish を通らずに戻るので、窓を閉じた時の「止まったら外す」の旗も、ここで戻す
        releaseWhenStopped = false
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

    /// チャットの窓を閉じた: 先読み・声・探し物を止める。答えの途中なら止め (止めた答えは、札を作らない)、
    /// 答えが止まった所で LLM を外す。答えていなければ、すぐ外す
    func windowClosed() {
        windowClosedRuns += 1
        windowDisappeared()
        voice.turnOff()
        stopFind()
        releasedAfterClose = nil
        if isAnswering {
            releaseWhenStopped = true
            stop()
        } else {
            releasedAfterClose = model?.releaseLLMAfterChat()
        }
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
        // アプリの今の状態 (設定の今の値と同じ時に取る) と、この回の「番号 → 結果の ID」の表
        let state = model.chatAppState(lastActions: lastTurnLines(before: userID))
        let numbers = model.chatResultNumbers()
        // 仕事を結び付ける結果は、頼んだ時に開いていた結果 (答えを待つ間に別の結果を選んでも、そちらで走らせない)
        let openJobID = model.selectedJob?.id
        // 質問の答えの言語は、利用者の発言の言語 (LLM が質問を別の言語に直して書いても)
        let userLanguage = ChatLanguageGuess.name(of: text, uiLanguage: snapshot.currentValue(for: SettingKey.uiLanguage.rawValue) ?? "")
        let catalog = model.chatCatalog
        let research = researchOn
        let pages = read.pages
        // 頼んだ事をすぐ行うか (この会話でページを読んでいれば、すぐには変えない。指示の文も「案を出す」にする)
        let autoApply = model.chatAutoApply
        let pagesBefore = pagesReadInConversation
        let promptAutoApply = autoApply && !pagesBefore && pages.isEmpty
        // 利用者がチャットに書いた指示 (先読みと同じ所から読む。違うと system の文が変わり、先読みが無駄になる)
        let instructions = model.chatPromptInstructions
        // 頼んでいるかの確かめの依頼 (今の発言だけから作る)
        let intentPrompt = ChatIntentCheck.prompt(userText: text)
        // 確かめの答え (頼んでいる = true。走らせなかった・答えが無い時は nil)
        let intent = LockedBox<Bool>()
        let intentRan = LockedBox<Bool>()
        // LLM のスレッドからも呼ぶので、値だけを持つ閉じた式にする
        let pagesThisTurn = !pages.isEmpty
        // 発言が自分の文 (貼り付けた文など) を持つ時は、設定も「安全」の段の仕事も、押さずには当てない (札で待つ)。
        // その時、答えの後の確かめは使わないので走らせない (主の覚えを消さずに済む)
        let ownText = ChatOwnText.hasOwnText(text)
        let needsIntent: @Sendable (String) -> Bool = { reply in
            if ownText { return false }
            // 設定の印か、「安全」の段の動作が在る時だけ
            let parsed = ChatActionParser.parse(reply, catalog: catalog, allowSettings: !pagesThisTurn)
            return ChatAutoApply.needsIntentCheck(autoApply: autoApply, pagesReadThisTurn: pagesThisTurn,
                                                  pagesReadInConversation: pagesBefore,
                                                  hasProposals: !parsed.proposals.isEmpty
                                                      || parsed.actions.contains { $0.risk == .safe })
        }
        let noSideContext = selfTestNoSideContext
        // 確かめを、どう走らせたか (確認・知らせ用)
        let intentRun = LockedBox<ChatIntentRunner.Run>()
        let latest = LockedBox<String>()
        // 答えを出すのをやめた訳 (上限で切れたか)。答えの generate の直後に読む
        let ended = LockedBox<LlamaEngine.Finish>()
        let throttle = StreamThrottle(interval: Self.streamInterval)
        // 確認・知らせ用の数 (答えの生成の数・最初の字の時刻)
        let turnStart = Date()
        let answerStats = LockedBox<LlamaRunStats>()
        let firstText = LockedBox<Date>()
        lastAnswerStats = nil
        lastFirstTextSeconds = nil
        lastTurnSeconds = nil
        defer {
            if turn == serial {
                lastAnswerStats = answerStats.value
                lastFirstTextSeconds = firstText.value.map { $0.timeIntervalSince(turnStart) }
                lastTurnSeconds = Date().timeIntervalSince(turnStart)
            }
        }
        do {
            // 確認用: 本物の LLM を呼ぶ所の代わり (失敗は下の catch で、本物の失敗と同じに受け止める)
            if let error = selfTestError { throw error }
            let reply: String
            if let canned = selfTestReply {
                // やめた訳も、決めた物を使う (下の「切れた」の知らせを、本物と同じ道で付ける)
                reply = canned
                ended.value = selfTestFinish
                // 答えを待つ間の操作の代わり (頼んだ時の状態は、もう取ってある)
                selfTestWhileAnswering?()
                // 頼んでいるかの確かめも、本物と同じ順にそろえる: ページを読んでいない回は、答えの前に確かめた事にする
                // (答えは、決めた文)。ページを読んだ回は確かめない。
                // 脇の文脈が無い時と同じ道 (selfTestNoSideContext) では、答えに設定の印か安全の段の動作が在る時だけ、後で確かめる
                let checks = selfTestNoSideContext ? needsIntent(canned) : !pagesThisTurn
                if checks {
                    intentRan.value = true
                    intentRun.value = selfTestNoSideContext ? .after : .before
                    lastIntentPrompt = intentPrompt
                    intent.value = selfTestIntentAnswer.map { ChatIntentCheck.isRequested($0) }
                }
            } else {
                reply = try await model.runChatLLM(shouldCancel: { flag.isSet }) { [weak self] engine in
                    // ここから LLM の番 (読み込みと、先の監査・翻訳が終わった)
                    Task { @MainActor in self?.began(turn: turn) }
                    // 1. ページを読んでいない回で、別の文脈が在る時: 答えの前に、頼んでいるかを確かめる。
                    //    答えで、発言の種類を指示の文の見出しに書く (yes = 頼み、ほか = 頼みでない)。
                    //    走らせられなかった・止めた・失敗した時は「確かめていない」(答えは nil)
                    //    別の文脈が「使えるか」で決める (まだ作っていなくても使える。読み込んだ直後の初めの回でも確かめる)。
                    //    長い発言は、入る長さに切る。入らない・読めない時は「確かめていない」(主の文脈の覚えには触らない)
                    var kind = ChatMessageKind.unknown
                    let sideUsable = engine.canUseSideContext && !noSideContext
                    if !pagesThisTurn, sideUsable, !flag.isSet {
                        let result = ChatIntentRunner.before(engine: engine, userText: text, shouldCancel: { flag.isSet })
                        if result.attempted { intentRan.value = true }
                        intentRun.value = result.run
                        if let requested = result.requested {
                            intent.value = requested
                            kind = requested ? .request : .notRequest
                        }
                    }
                    // 2. 発言の種類を渡して、答えを作る
                    let prompt = try ChatPromptBuilder.build(history: history, newUserText: text, catalog: catalog,
                                                             access: snapshot, pages: pages, researchOn: research,
                                                             autoApply: promptAutoApply, state: state, kind: kind,
                                                             instructions: instructions, engine: engine)
                    let answer = try engine.generate(prompt, shouldCancel: { flag.isSet }, onText: { full in
                        if firstText.value == nil, !full.isEmpty { firstText.value = Date() }
                        latest.value = full
                        if throttle.shouldSend() {
                            Task { @MainActor in self?.stream(full, turn: turn) }
                        }
                    })
                    // この中は LLM の番を持ったまま (ほかの generate は、この間に同じ engine で走らない)
                    ended.value = engine.lastFinish
                    answerStats.value = engine.lastStats
                    // 3. 別の文脈が無い時だけ、答えに設定の印か安全の段の動作が在れば、同じ LLM に、頼んでいるかを短く聞く。
                    //    主の文脈で .none で読む (主の覚えは消え、次の回は遅くなる。分かっている制限)。
                    //    失敗・止めた時は答えなし = 札で確かめる
                    if !sideUsable, needsIntent(answer), !flag.isSet {
                        let result = ChatIntentRunner.after(engine: engine, userText: text, shouldCancel: { flag.isSet })
                        intentRan.value = true
                        intentRun.value = result.run
                        intent.value = result.requested
                    }
                    return answer
                }
            }
            if intentRan.value == true { intentChecks += 1 }
            lastIntentRun = intentRun.value
            // 答えに渡した種類は、答えの前に確かめた時だけ (答えの後の確かめは、種類に効かない)
            let checkedBefore = intentRun.value == .before || intentRun.value == .beforeClipped
            lastKind = checkedBefore ? (intent.value.map { $0 ? .request : .notRequest } ?? .unknown) : .unknown
            guard turn == serial else { return }
            // 答えを受け取る前に止めた (窓を閉じた・「止める」): 止めた答えにする (札を作らない)
            if flag.isSet {
                finish(reply: reply, pagesRead: !pages.isEmpty, notices: notices, stopped: true, userID: userID)
                return
            }
            // 答えが、書き終える前に上限で切れた・次の字を選べずに止まった: 終わったように見せず、そう知らせる
            if let reason = ended.value, reason != .complete {
                notices.append(ChatNotice(kind: .warning, text: L("The answer was cut off before it finished.")))
            }
            finish(reply: reply, pagesRead: !pages.isEmpty, notices: notices, stopped: false, userID: userID,
                   intent: ownText ? nil : intent.value, resultNumbers: numbers, openJobID: openJobID, userLanguage: userLanguage)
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
    /// `openJobID` は、頼んだ時に開いていた結果 (渡さない時は、今開いている結果)。`userLanguage` は、利用者の発言の言語の名前
    @discardableResult
    func receive(reply: String, pagesRead: Bool, notices: [ChatNotice] = [], stopped: Bool = false,
                 intent: Bool? = nil, resultNumbers: [UUID] = [], openJobID: UUID?? = .none,
                 userLanguage: String? = nil) -> UUID? {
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
            // 手元に無いモデルを「使う」案は、設定の札の代わりに、そのモデルのダウンロードの札にする
            let split = ChatMissingModel.split(proposals: parsed.proposals, actions: parsed.actions,
                                               isInstalled: { model.chatModelInstalled(id: $0) })
            extra.cards = split.proposals.map { proposal in
                let current = model.proposalBeforeValue(for: proposal.key, requested: proposal.value)
                let before = current.map { proposal.item.normalizedValue($0) ?? $0 }
                return ChatProposalCard(id: UUID(), proposal: proposal, before: before,
                                        state: before == proposal.value ? .alreadySet : .pending)
            }
            extra.opens = parsed.opens
            extra.resultNumbers = resultNumbers
            // 動作の札 (書いた順。結果に働く動作は、ここで結果の ID に結び付ける)
            extra.actionCards = makeActionCards(split.actions, numbers: resultNumbers,
                                                openJobID: openJobID ?? model.selectedJob?.id, userLanguage: userLanguage)
            // 設定 → 動作 の順に、決まり (ChatAutoApply の 1 か所) と順の決まり (ChatActionSequence) で走らせる
            runSteps(in: &extra, pagesRead: pagesRead, pagesBefore: pagesBefore, intent: intent)
            // ページを読んだ回は、設定の印も動作の印も通さない (今までの知らせの文を 1 つ)
            var rejected = parsed.rejected
            // `do` の抜けた形・取り違えた形も読むので、設定の画面を開く印のほかは、みな変える印として扱う
            let isChange: (String) -> Bool = { !$0.lowercased().hasPrefix("[[open settings") }
            if pagesRead, rejected.contains(where: isChange) {
                extra.notices.append(ChatNotice(kind: .warning, text: L("Web pages were read for this answer, so its setting changes are not offered.")))
                rejected.removeAll(where: isChange)
            }
            // ほかの使えなかった印は、どの印かを出す (外から来た字は、無害にして短く)
            for marker in rejected {
                let shown = ChatAppState.clean(Self.markerBody(marker), limit: 60)
                extra.notices.append(ChatNotice(kind: .warning, text: L("The action “%@” in the answer could not be used.", shown)))
            }
        }
        guard !visible.isEmpty || !extra.cards.isEmpty || !extra.opens.isEmpty || !extra.actionCards.isEmpty else {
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
                        intent: Bool? = nil, resultNumbers: [UUID] = [], openJobID: UUID? = nil,
                        userLanguage: String? = nil) {
        streamingText = ""
        phase = .idle
        cancelFlag = nil
        turnTask = nil
        receive(reply: reply, pagesRead: pagesRead, notices: notices, stopped: stopped, intent: intent,
                resultNumbers: resultNumbers, openJobID: .some(openJobID), userLanguage: userLanguage)
        // 答えの途中で窓を閉じた: 答えが止まったので、LLM を外す (窓をまた開いていれば外さない)
        if releaseWhenStopped {
            releaseWhenStopped = false
            if !windowVisible { releasedAfterClose = model?.releaseLLMAfterChat() }
        }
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

    /// 札 1 つを当てる (押した時と、頼んだ事をすぐ行う時の共通)。当てたら、札を「当てた」にし、要る知らせを足して true。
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
    /// 変えられる札は残す。どれを閉じるかは ChatStaleCards が決める。
    /// 動作の札も同じ: 押すのを待っていて、今は始められず、待っても始められない札 (`chatActionBlock` の passes が false) だけを閉じる
    private func closeUnavailableCards() {
        guard let model else { return }
        for (messageID, extra) in extras where !extra.cards.isEmpty || !extra.actionCards.isEmpty {
            let close = ChatStaleCards.idsToClose(
                extra.cards.map { ChatStaleCards.Card(id: $0.id, key: $0.proposal.key, isPending: $0.state == .pending) },
                isUnavailable: { key in SettingKey(rawValue: key).flatMap { model.unavailableReason(for: $0) } != nil })
            // 待てば押せる理由 (結果が忙しいだけ) の札は閉じない (例: 要約の後に待たせた議事録の札)
            let closeActions = extra.actionCards.filter { card in
                card.state == .pending && model.chatActionBlock(card).map { !$0.passes } == true
            }.map(\.id)
            guard !close.isEmpty || !closeActions.isEmpty else { continue }
            var updated = extra
            for index in updated.cards.indices where close.contains(updated.cards[index].id) {
                updated.cards[index].state = .declined
            }
            for index in updated.actionCards.indices where closeActions.contains(updated.actionCards[index].id) {
                updated.actionCards[index].state = .declined
            }
            extras[messageID] = updated
        }
    }

    // MARK: 動作の札

    /// 答えの動作から札を作る (書いた順)。結果に働く動作は、この答えの中で前に `open` が在ればその結果、
    /// 無ければ、頼んだ時に開いていた結果 (`openJobID`) に結び付ける (その結果がもう無ければ、どの結果にも結び付けない)。
    /// `open=<番号>` は、この回の表 (`numbers`) で結果の ID に直す
    private func makeActionCards(_ actions: [ChatActionRequest], numbers: [UUID], openJobID: UUID?,
                                 userLanguage: String?) -> [ChatActionCard] {
        guard let model else { return [] }
        var current = openJobID.flatMap { id in model.jobs.contains { $0.id == id } ? id : nil }
        return actions.map { request in
            var card = ChatActionCard(id: UUID(), request: request, jobID: nil, risk: request.risk, state: .pending)
            if request.name == "ask" { card.answerLanguage = userLanguage }
            switch request.name {
            case "open":
                // 番号が表に無い時は、後ろの行を、どの結果にも結び付けない (別の結果に働かないように)
                let number = Int(request.value ?? "") ?? 0
                card.jobID = number >= 1 && number <= numbers.count ? numbers[number - 1] : nil
                current = card.jobID
            case "download":
                // もう手元に在る: 「もう取ってあります」と使うボタン。取っている途中: 進み具合だけ
                let id = request.value ?? ""
                if model.chatModelInstalled(id: id) {
                    card.state = .done
                    card.alreadyDownloaded = true
                } else if model.chatModelDownloadFraction(id: id) != nil {
                    card.state = .running
                    card.startedAt = Date()
                }
            default:
                if request.spec.actsOnResult { card.jobID = current }
            }
            // 作り直し・訳し直し・答えの上限の決まりは Core (ChatRedoRisk) の 1 か所。いつも押すのを待つ
            if let id = card.jobID, let job = model.jobs.first(where: { $0.id == id }) {
                model.applyRedoRisk(to: &card, job: job)
            }
            return card
        }
    }

    /// 設定の札 → 動作の札 の順に、決まりで走らせる。前の物が止まったら、後ろの物 (見せる段を除く) は押すのを待つ
    private func runSteps(in extra: inout ChatTurnExtras, pagesRead: Bool, pagesBefore: Bool, intent: Bool?) {
        guard let model else { return }
        enum Ref {
            case setting(Int)
            case action(Int)
        }
        var steps: [ChatActionSequence.Step] = []
        var refs: [Ref] = []
        func decide(_ risk: ChatActionRisk) -> ChatCardDecision {
            ChatAutoApply.decide(risk: risk, autoApply: model.chatAutoApply, pagesReadThisTurn: pagesRead,
                                 pagesReadInConversation: pagesBefore, intentRequested: intent)
        }
        for index in extra.cards.indices where extra.cards[index].state == .pending {
            steps.append(ChatActionSequence.Step(risk: .safe, decision: decide(.safe)))
            refs.append(.setting(index))
        }
        for index in extra.actionCards.indices where extra.actionCards[index].state == .pending {
            steps.append(ChatActionSequence.Step(risk: extra.actionCards[index].risk, decision: decide(extra.actionCards[index].risk)))
            refs.append(.action(index))
        }
        guard !steps.isEmpty else { return }
        // 押さずに始める「安全」の仕事は 1 つだけ。仕事が在る時、いっしょに書かれた設定は待つ (Core の 1 か所)。
        // `open` は結果を選ぶだけで、後ろの行の結果を決める印なので、仕事に数えない (open=2 + summarize は両方走る)
        steps = ChatSafeLimit.limit(steps, kinds: refs.map { ref in
            if case .action(let index) = ref { return ChatSafeLimit.kind(of: extra.actionCards[index].request) }
            return .setting
        })
        var updated = extra
        let outcomes = ChatActionSequence.plan(steps) { step in
            switch refs[step] {
            case .setting(let index):
                // 当てられない時 (今は変えられない設定など) は、押すのを待つ札のまま
                guard applyCard(at: index, in: &updated) else { return .blocked }
                updated.cards[index].autoApplied = true
                return .ran
            case .action(let index):
                let outcome = model.runChatAction(&updated.actionCards[index], pressed: false)
                if outcome == .ran { updated.actionCards[index].autoRun = true }
                if outcome == .blocked { updated.actionCards[index].startBlocked = true }
                return outcome
            }
        }
        extra = updated
        // ページを読んだ後の会話で、押すのを待つ札が在る: その訳を 1 行
        let waiting = zip(steps, outcomes).contains { step, outcome in step.risk != .show && outcome == .waiting }
        if model.chatAutoApply, pagesBefore, waiting {
            extra.notices.append(ChatNotice(kind: .info, text: L("After reading pages, changes are confirmed first.")))
        }
    }

    /// 印から `[[` と `]]` を除いた中身 (知らせに出す)
    static func markerBody(_ marker: String) -> String {
        var body = marker.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("[[") { body.removeFirst(2) }
        if body.hasSuffix("]]") { body.removeLast(2) }
        return body.trimmingCharacters(in: .whitespaces)
    }

    /// 前の答え (この発言の 1 つ前の assistant の発言) の札の結果を、LLM への短い英語にする (3 つまで)
    private func lastTurnLines(before userID: UUID) -> [String] {
        guard let userIndex = messages.firstIndex(where: { $0.id == userID }),
              let previous = messages[..<userIndex].last(where: { $0.role == .assistant }),
              let extra = extras[previous.id] else { return [] }
        let settings = extra.cards.map { card -> String in
            let outcome: String
            switch card.state {
            case .applied: outcome = "applied"
            case .pending: outcome = "waits for the user to press the button"
            case .alreadySet: outcome = "was already set"
            case .undone: outcome = "undone by the user"
            case .declined: outcome = "canceled by the user"
            case .failed: outcome = "could not be applied"
            }
            return "set \(card.proposal.key)=\(card.proposal.value) " + outcome
        }
        return Array((settings + extra.actionCards.map(\.lastTurnText)).prefix(3))
    }

    /// 動作の札の「実行」「ダウンロード」「訳し直す」(利用者が押した時だけ呼ぶ)
    func runAction(card id: UUID, in messageID: UUID) {
        guard let model, var extra = extras[messageID],
              let index = extra.actionCards.firstIndex(where: { $0.id == id }), extra.actionCards[index].state == .pending else { return }
        // 押した時に、作り直し・訳し直し・答えの上限を、今の状態で決め直す。段が「確認」に上がったら走らせず、
        // 札を確認の形に描き直す (利用者が、分かった上で、もう 1 度押す)
        if let jobID = extra.actionCards[index].jobID, let job = model.jobs.first(where: { $0.id == jobID }),
           model.applyRedoRisk(to: &extra.actionCards[index], job: job) {
            extras[messageID] = extra
            return
        }
        let outcome = model.runChatAction(&extra.actionCards[index], pressed: true)
        if outcome == .blocked, let reason = model.chatActionBlockedReason(extra.actionCards[index]) {
            extra.notices.append(ChatNotice(kind: .warning, text: reason))
        }
        extras[messageID] = extra
    }

    /// 動作の札の「やめる」
    func declineAction(card id: UUID, in messageID: UUID) {
        updateActionCard(id) { card in
            if card.state == .pending { card.state = .declined }
        }
    }

    /// 名前を変えた札の「元に戻す」: 前の名前に戻す
    func undoRename(card id: UUID, in messageID: UUID) {
        guard let model, let card = actionCard(id), card.state == .done, let before = card.previousName,
              let jobID = card.jobID, let job = model.jobs.first(where: { $0.id == jobID }),
              canUndoRename(card, job: job) else { return }
        if model.rename(job, to: before) {
            updateActionCard(id) { $0.state = .undone }
        }
    }

    /// 名前の「元に戻す」を出せるか: 今の名前が、その札で付けた名前のままの時だけ (後で手で付けた名前を上書きしない)
    func canUndoRename(_ card: ChatActionCard, job: Job) -> Bool {
        card.previousName != nil && card.appliedName != nil && job.name == card.appliedName
    }

    /// 走っている札の状態を固める (モデルが、仕事・質問・取得の終わりに呼ぶ)。decide が nil を返す札は、そのまま
    func settleRunningCards(_ decide: (ChatActionCard) -> ChatActionCard.State?) {
        for (messageID, extra) in extras where extra.actionCards.contains(where: { $0.state == .running }) {
            var updated = extra
            var changed = false
            for index in updated.actionCards.indices where updated.actionCards[index].state == .running {
                guard let state = decide(updated.actionCards[index]) else { continue }
                updated.actionCards[index].state = state
                changed = true
            }
            if changed { extras[messageID] = updated }
        }
    }

    /// 探す札: メインの窓の検索と同じ仕組みで、裏で探す。前の探し物は止める。終わったら、札に当たりを入れる
    func startFind(cardID: UUID, query: String, sources: [LibrarySearch.Source], limit: Int) {
        findTask?.cancel()
        findTask = Task { @MainActor [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                LibrarySearch.search(sources, query: query, shouldStop: { Task.isCancelled })
            }
            let results = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let self else { return }
            let stopped = Task.isCancelled
            self.updateActionCard(cardID) { card in
                guard card.state == .running else { return }
                card.searching = false
                if stopped {
                    card.state = .failed(L("Stopped."))
                    return
                }
                card.findTotal = results.reduce(0) { $0 + $1.total }
                card.findHits = Array(results.flatMap { result in
                    result.hits.map { ChatFindHit(jobID: result.id, name: result.name, hit: $0) }
                }.prefix(limit))
                card.state = .shown
            }
        }
    }

    /// 裏の探し物を止める (新しい会話・窓を閉じる時・札の「止める」)
    func stopFind() {
        findTask?.cancel()
        findTask = nil
    }

    /// 札を 1 つ探す (どの発言の札でも)
    func actionCard(_ id: UUID) -> ChatActionCard? {
        for extra in extras.values {
            if let card = extra.actionCards.first(where: { $0.id == id }) { return card }
        }
        return nil
    }

    /// 札を 1 つ書き換える (どの発言の札でも。書き出しが終わった時など、後から呼ぶ)
    func updateActionCard(_ id: UUID, _ change: (inout ChatActionCard) -> Void) {
        for (messageID, extra) in extras {
            guard let index = extra.actionCards.firstIndex(where: { $0.id == id }) else { continue }
            var updated = extra
            change(&updated.actionCards[index])
            extras[messageID] = updated
            return
        }
    }

    /// 「出来る事」: LLM を呼ばずに、出来る事の札を会話に足す。`asked` が在れば、その文を利用者の発言として先に足す
    func showAbilities(asked: String? = nil) {
        guard !isAnswering, let request = ChatActions.request(name: "show", value: "abilities") else { return }
        if let asked {
            messages.append(ChatMessage(role: .user, text: asked))
        }
        let message = ChatMessage(role: .assistant, text: "")
        messages.append(message)
        let card = ChatActionCard(id: UUID(), request: request, jobID: nil, risk: .show, state: .shown)
        extras[message.id] = ChatTurnExtras(actionCards: [card])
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
