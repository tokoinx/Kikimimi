// チャットの答えの動作 `[[do 名前=値]]` の所: 札の形・押せない理由 (1 か所)・走らせる所・進み具合の読み方・
// モデルを取る共通の入口 (設定の画面の行とチャットの札の両方から呼ぶ)・ディスクの空きの確かめ。
// どの動作も、画面のボタンと同じ関数を、同じ条件で呼ぶ。消す・録音する・リサーチを入れる、などはここに無い。

import AppKit
import Foundation
import KikimimiCore

/// 答えの動作 `[[do …]]` の札 1 つ (保存しない。描く時は、AppModel の今の状態をその場で読む)
struct ChatActionCard: Identifiable, Equatable {
    enum State: Equatable {
        /// 押すのを待っている (今押せない時は、描く時に理由を出す)
        case pending
        /// 始めた (進み具合は、その結果の仕事・質問・取得の今の状態を読む)
        case running
        /// その場で済んだ (開いた・名前を変えた・書き出した・もう取ってあった)
        case done
        /// 見せる札 (案内・探した当たり)
        case shown
        /// 「やめる」を押した・次の発言で閉じた
        case declined
        /// 走らせたが、出来なかった (理由の文)
        case failed(String)
        /// 名前の変更を「元に戻す」で戻した
        case undone
    }

    let id: UUID
    let request: ChatActionRequest
    /// 結び付けた結果 (結果に働く動作と open)。番号が表に無い open・開いている結果が無い時は nil
    var jobID: UUID?
    /// 走らせ方を決める段 (訳の在る結果を別の言語へ訳す時は「確認」)
    var risk: ChatActionRisk
    var state: State
    /// 押さずに走らせた
    var autoRun = false
    /// 答えを受け取った時に、押せない理由が在って始められなかった
    var startBlocked = false
    /// 訳し直しの札: 今の訳の言語 (訳し直しでない時は nil)
    var retranslateFrom: String?
    /// 作り直しの札: 要約・議事録がもう在る結果に、また作る (「確認」の段。押すまで走らせない)
    var redoes = false
    /// 始めた時刻 (出来上がった物が、この後に作られたかを見る)
    var startedAt: Date?
    /// 名前を変える前の名前 (「元に戻す」で使う)
    var previousName: String?
    /// 探した当たり (5 つまで) と、当たりの全部の数
    var findHits: [ChatFindHit] = []
    var findTotal = 0
    /// 質問の札: 整えた質問
    var askQuestion: String?
    /// 書き出しの札: 保存した (true)・やめた (false)。まだなら nil
    var exportSaved: Bool?
    /// ダウンロードの札: 答えを受け取った時に、もう手元に在った
    var alreadyDownloaded = false
    /// 質問の札: 答えが上限まで在る結果で、一番古い答えが消える (「確認」の段)
    var dropsOldestAnswer = false
    /// 質問の札: 答えの言語 (利用者の発言の言語の名前。英語で。分からなければ nil)
    var answerLanguage: String?
    /// 質問の札: 始めた質問の印 (後の別の質問と見分ける)
    var askSerial: Int?
    /// 名前の札: この札で付けた名前 (今の名前がこれと同じ時だけ「元に戻す」を出す)
    var appliedName: String?
    /// 探す札: 裏で探している
    var searching = false
    /// 始めた時の、その結果の知らせ (失敗の時に、前の別の仕事の古い知らせを出さない為)
    var noteAtStart: String?

    var name: String { request.name }
    var isRetranslate: Bool { retranslateFrom != nil }

    /// 前の回の動作の結果の、LLM への短い英語 (状況の文の「Last turn」)
    var lastTurnText: String {
        let outcome: String
        switch state {
        case .pending: outcome = startBlocked ? "could not start" : "waits for the user to press the button"
        case .running: outcome = "started"
        case .done, .shown: outcome = "done"
        case .declined: outcome = "canceled by the user"
        case .failed: outcome = startedAt == nil ? "could not start" : "did not finish"
        case .undone: outcome = "undone by the user"
        }
        return request.normalized + " " + outcome
    }
}

/// 探す札の当たり 1 つ (結果の id と、その行)
struct ChatFindHit: Identifiable, Equatable {
    let jobID: UUID
    let name: String
    let hit: LibrarySearch.Hit

    var id: String { jobID.uuidString + hit.segmentID.uuidString }
}

/// 始めた動作の、今の様子 (札が描く)
enum ChatActionProgress: Equatable {
    /// 進んでいる (文と、分かれば 0〜1)
    case working(String, Double?)
    /// 出来た
    case finished
    /// 止まった・出来なかった (理由の文)
    case stopped(String)
}

extension AppModel {
    /// 探す札に出す当たりの数
    static let chatFindLimit = 5
    /// ディスクの空きに残しておく分 (バイト)。モデルの大きさ + これ が無いと取らない
    static let chatDiskMargin: Int64 = 1_000_000_000

    // MARK: 作り直し・訳し直し・答えの上限 (段を「確認」に上げる)

    /// 札の段を、その結果の今の状態で決め直す (決まりは Core の ChatRedoRisk)。
    /// 答えを受け取った時と、待っていた札を押した時に呼ぶ。段が「確認」に上がった時は true
    @discardableResult
    func applyRedoRisk(to card: inout ChatActionCard, job: Job) -> Bool {
        let before = card.risk
        var language: String?
        if let transcript = job.transcript, transcript.hasTranslation {
            language = translationTarget(for: transcript, in: job)
        }
        let request = card.request
        let risk = ChatRedoRisk.risk(of: request, hasSummary: job.hasOutline, hasMinutes: job.hasMinutes,
                                     translationLanguage: language, answerCount: job.answers.count,
                                     maxAnswers: TranscriptAnswer.maxAnswers)
        if ChatRedoRisk.isRetranslation(request, translationLanguage: language) {
            card.retranslateFrom = language
        } else {
            card.retranslateFrom = nil
        }
        card.redoes = (request.name == "summarize" || request.name == "minutes")
            && ChatRedoRisk.isRedo(request, hasSummary: job.hasOutline, hasMinutes: job.hasMinutes)
        card.dropsOldestAnswer = ChatRedoRisk.dropsOldestAnswer(request, answerCount: job.answers.count,
                                                                maxAnswers: TranscriptAnswer.maxAnswers)
        // 段は下げない (初めから確認の札は、確認のまま)
        if risk == .confirm { card.risk = .confirm }
        return before != .confirm && card.risk == .confirm
    }

    // MARK: 押せない理由 (札・走らせる所・次の発言で閉じる所の、共通の 1 か所)

    /// その動作を今は始められない理由 (始められる時は nil)。画面のボタンと同じ条件で決める
    func chatActionBlockedReason(_ card: ChatActionCard) -> String? {
        chatActionBlock(card)?.text
    }

    /// 札を今押せない理由と、それが待てば消える物か (`passes`。結果が忙しいだけ = 監査・翻訳・訳の書き出し・質問・
    /// 文字起こしが進んでいる最中)。待てば消える理由の札は、次の発言でも閉じない (`closeUnavailableCards`)
    func chatActionBlock(_ card: ChatActionCard) -> (text: String, passes: Bool)? {
        func lasting(_ text: String?) -> (text: String, passes: Bool)? { text.map { ($0, false) } }
        func passing(_ text: String) -> (text: String, passes: Bool)? { (text, true) }
        let value = card.request.value ?? ""
        switch card.name {
        case "show", "find":
            return nil
        case "download":
            return lasting(chatDownloadBlockedReason(id: value))
        case "open":
            guard let id = card.jobID else { return lasting(L("There is no result with this number.")) }
            return jobs.contains { $0.id == id } ? nil : lasting(L("This result is no longer in the library."))
        default:
            break
        }
        // ここからは結果に働く動作
        guard let id = card.jobID else { return lasting(L("No result is open. Open one in the list first.")) }
        guard let job = jobs.first(where: { $0.id == id }) else { return lasting(L("This result is no longer in the library.")) }
        // 文字起こしが並んでいる・走っている最中は、待てば終わる
        let transcribing = job.status == .queued || job.status == .running
        switch card.name {
        case "rename":
            // 右クリックの「名前を変える」と同じ: 保存した結果だけ
            guard canOrganize(job) else { return lasting(L("Only saved results can be renamed.")) }
            return LibraryLabels.title(value) == nil ? lasting(L("This name cannot be used.")) : nil
        case "export":
            // 書き出しのメニューと同じ: 終わった結果だけ。訳・対訳は、訳が在る時だけ
            guard job.status == .done, let transcript = job.transcript else {
                return (L("The transcription has not finished yet."), transcribing)
            }
            if let choice = card.request.exportChoice, choice.content != .original {
                if !transcript.hasTranslation { return lasting(L("This result has no translation yet.")) }
                // 訳の仕事が走っている・並んでいる間は、訳しかけの物を書き出さない
                if Self.isTranslating(job) { return passing(L("Wait until the audit or translation finishes.")) }
            }
            return nil
        default:
            break
        }
        // 監査・翻訳・要約・議事録・質問は、終わって文の在る結果だけ (画面のボタンと同じ)
        guard job.status == .done, let transcript = job.transcript, !transcript.segments.isEmpty else {
            return (L("The transcription has not finished yet."), transcribing)
        }
        switch card.name {
        case "translate":
            if job.isPostActive { return passing(L("Wait until the audit or translation finishes.")) }
            let code = TranslationTarget.normalized(value)
            guard isLLMInstalled else { return lasting(llmNeededForTranslation(code)) }
            let name = TranslationTarget.displayName(for: code)
            let stats = transcript.translationStats(target: code)
            if stats.nothingToTranslate {
                return lasting(L("This result is already in %@. Choose another language to translate it.", name))
            }
            // 別の言語の訳が在る: 訳し直し (版を残せる時だけ。結果の画面の「訳す先」と同じ)
            if transcript.hasTranslation, translationTarget(for: transcript, in: job) != code {
                // 版を残している最中は、待てば終わる
                return versionBlockedReason(job).map { ($0, job.versionBusy) }
            }
            if stats.untranslated == 0 { return lasting(L("Everything is already translated into %@.", name)) }
            return nil
        case "summarize":
            if job.isPostActive { return passing(L("Wait until the audit or translation finishes.")) }
            return isLLMInstalled || llm.selfTestGenerator != nil ? nil : lasting(llmNeededForSummary)
        case "minutes":
            if job.isPostActive { return passing(L("Wait until the audit or translation finishes.")) }
            return isLLMInstalled || llm.selfTestGenerator != nil ? nil : lasting(llmNeededForMinutes)
        case "audit":
            if job.isPostActive { return passing(L("Wait until the audit or translation finishes.")) }
            // 結果の画面は、監査の記録が在ると「監査する」を出さない (結果を見るボタンになる)
            return transcript.audit == nil ? nil : lasting(L("This result is already audited. See “Audit” on the result screen."))
        case "ask":
            guard canUseLLMForQuestions else { return lasting(llmNeededForQuestions) }
            return askState.isRunning ? passing(L("Another question is being answered. Wait until it finishes.")) : nil
        default:
            return nil
        }
    }

    /// その結果で、訳の仕事 (全体・行・訳し直しの版) が走っている・並んでいる
    static func isTranslating(_ job: Job) -> Bool {
        let translating: Set<PostTask> = [.translate, .translateLines]
        if case .running(let task, _, _) = job.postState, translating.contains(task) { return true }
        return job.postQueue.contains { translating.contains($0) } || job.versionBusy
    }

    /// モデルを取れない理由 (取れる時・もう在る時・取っている途中は nil)。ディスクの空きが、大きさ + 1 GB に足りない時
    func chatDownloadBlockedReason(id: String) -> String? {
        guard let megabytes = chatModelMegabytes(id: id) else { return L("This model is not in the list.") }
        if chatModelInstalled(id: id) || chatModelDownloadFraction(id: id) != nil { return nil }
        let needed = Int64(megabytes) * 1_000_000 + Self.chatDiskMargin
        if let free = freeDiskBytes(forModel: id), free < needed {
            return L("Not enough free disk space: %1$@ is needed and %2$@ is free.", TimeFormat.bytes(needed), TimeFormat.bytes(free))
        }
        return nil
    }

    // MARK: 走らせる

    /// 札の動作を走らせる (メインで)。`pressed` は、利用者が札のボタンを押した時に true。
    /// 確認の段 (ダウンロード・訳し直し) は、押した時だけ走る (決まりが押さずに走らせる事は無いが、ここでも断る)。
    /// 押せない時は `.blocked` (札は押すのを待つまま)、走らせて出来なかった時は `.failed`
    func runChatAction(_ card: inout ChatActionCard, pressed: Bool) -> ChatActionSequence.Outcome {
        guard chatActionBlockedReason(card) == nil else { return .blocked }
        let job = card.jobID.flatMap { id in jobs.first { $0.id == id } }
        let value = card.request.value ?? ""
        switch card.name {
        case "show":
            card.state = .shown
            return .ran
        case "find":
            // メインの窓の検索と同じ仕組みで、裏で探す (検索の欄は変えない)。札はすぐ「走っている」で出し、当たりは後で入れる
            let sources = jobs.compactMap { job in
                job.transcript.map { LibrarySearch.Source(id: job.id, name: job.name, segments: $0.segments) }
            }
            card.searching = true
            chat.startFind(cardID: card.id, query: value, sources: sources, limit: Self.chatFindLimit)
        case "open":
            guard let job else { return .blocked }
            select(job)
            card.state = .done
            return .ran
        case "translate":
            guard let job else { return .blocked }
            if card.isRetranslate {
                // 訳し直しは、札の「訳し直す」を押した時だけ (今の訳は、版に残してから外す)
                guard pressed else { return .waiting }
                retranslate(job, into: value)
            } else {
                guard chooseTranslationTarget(value, for: job) else {
                    card.state = .failed(L("This result could not be translated."))
                    return .failed
                }
                translate(job)
            }
        case "summarize":
            guard let job else { return .blocked }
            summarize(job)
        case "minutes":
            guard let job else { return .blocked }
            makeMinutes(job, template: card.request.minutesTemplate ?? .meeting)
        case "audit":
            guard let job else { return .blocked }
            audit(job)
        case "ask":
            guard let job else { return .blocked }
            let question = TranscriptQA.tidyQuestion(value)
            // 答えの言語は、利用者の発言の言語 (札に持たせてある。LLM が書いた質問の言語ではない)
            guard let serial = ask(question, in: job, answerLanguage: card.answerLanguage),
                  askState.isRunning, askState.jobID == job.id else {
                card.state = .failed(askState.error(for: job) ?? L("This question could not be asked."))
                return .failed
            }
            card.askSerial = serial
            card.askQuestion = question
        case "export":
            guard let job, let choice = card.request.exportChoice else { return .blocked }
            // 保存の窓は、この答えを画面に出した後に開く (答えを受け取る途中で、窓を止めない)
            let cardID = card.id
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.selectedJobID != job.id { self.select(job) }
                let saved = self.export(as: choice.format, content: choice.content)
                self.chat.updateActionCard(cardID) { card in
                    card.exportSaved = saved
                    card.state = .done
                }
            }
        case "rename":
            guard let job else { return .blocked }
            let before = job.name
            guard rename(job, to: value) else {
                card.state = .failed(L("This name cannot be used."))
                return .failed
            }
            card.previousName = before
            card.appliedName = job.name
            card.state = .done
            return .ran
        case "download":
            // 取るのは、札の「ダウンロード」を押した時だけ
            guard pressed else { return .waiting }
            downloadModel(id: value)
            // 取り始められずに終わると、取得の様子が変わらず、札が「走っている」のまま残る。
            // 4 秒後 (取り始めるまでの 3 秒の待ちの後) に 1 度だけ見直す
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                self?.chatDownloadsChanged()
            }
        default:
            return .blocked
        }
        card.state = .running
        card.startedAt = Date()
        card.noteAtStart = job?.postNote
        return .ran
    }

    /// 始めた動作の今の様子 (札が描く時に読む)
    func chatActionProgress(_ card: ChatActionCard) -> ChatActionProgress {
        let started = card.startedAt ?? .distantPast
        // 始めてすぐは、仕事がまだ並んでいない事が在る (訳し直しは、版を残してから始める)
        let justStarted = Date().timeIntervalSince(started) < 3
        switch card.name {
        case "download":
            let id = card.request.value ?? ""
            if let fraction = chatModelDownloadFraction(id: id) {
                return .working(L("Downloading the model %d%%", Int((fraction * 100).rounded())), fraction)
            }
            if chatModelInstalled(id: id) { return .finished }
            return justStarted ? .working(L("Waiting"), nil) : .stopped(L("It did not finish."))
        case "ask":
            guard let id = card.jobID, let job = jobs.first(where: { $0.id == id }) else {
                return .stopped(L("This result is no longer in the library."))
            }
            if let serial = card.askSerial, askState.runningSerial == serial {
                return .working(askState.total > 0 ? L("Reading %1$d/%2$d", askState.done, askState.total) : L("Answering…"), nil)
            }
            if chatAnswer(for: card, in: job) != nil { return .finished }
            return .stopped(askState.error(for: job) ?? L("It did not finish."))
        case "export":
            return card.exportSaved == nil ? .working(L("Waiting"), nil) : .finished
        default:
            break
        }
        guard let id = card.jobID, let job = jobs.first(where: { $0.id == id }) else {
            return .stopped(L("This result is no longer in the library."))
        }
        let tasks = Self.chatPostTasks(card.name)
        if case .running(let task, let message, let progress) = job.postState, tasks.contains(task) {
            return .working(message, progress)
        }
        if job.postQueue.contains(where: { tasks.contains($0) }) || (card.isRetranslate && job.pendingRetranslate) {
            return .working(L("Waiting"), nil)
        }
        if chatActionSucceeded(card, job: job, started: started) { return .finished }
        if justStarted { return .working(L("Waiting"), nil) }
        return .stopped(job.postNote ?? L("It did not finish."))
    }

    /// 動作が使う、結果の仕事の種類 (手で翻訳を頼むと、LLM の監査がまだの結果は、先に監査する)
    static func chatPostTasks(_ name: String) -> [PostTask] {
        switch name {
        case "translate": return [.translate, .audit]
        case "summarize": return [.summarize]
        case "minutes": return [.minutes]
        case "audit": return [.audit]
        default: return []
        }
    }

    /// 仕事が、出来上がった物を残して終わったか
    private func chatActionSucceeded(_ card: ChatActionCard, job: Job, started: Date) -> Bool {
        // 出来上がった時刻は、始めた時刻の少し前まで許す (時計の丸め)
        let since = started.addingTimeInterval(-2)
        switch card.name {
        case "translate":
            guard let transcript = job.transcript else { return false }
            let code = TranslationTarget.normalized(card.request.value ?? "")
            return transcript.translationLanguage == code && transcript.translationStats(target: code).untranslated == 0
        case "summarize":
            return (job.outline?.date).map { $0 >= since } ?? false
        case "minutes":
            return (job.minutes?.date).map { $0 >= since } ?? false
        case "audit":
            // 初めての監査は、規則の結果を先に入れる (LLM の段が失敗・中止でも記録は在る)。
            // 済みは: 始めた後の記録で、途中まで (isPartial) でなく、LLM が使える時は LLM の段まで終わった (model が在る) 物。
            // LLM が無い Mac では、規則だけの監査が出来上がり
            guard let audit = job.transcript?.audit, audit.date >= since, audit.isPartial != true else { return false }
            let llmUsable = isLLMInstalled || llm.selfTestGenerator != nil
            return !llmUsable || audit.model != nil
        default:
            return false
        }
    }

    /// 質問の札の答え (始めた後に足された、同じ質問の答え。無ければ nil)
    func chatAnswer(for card: ChatActionCard, in job: Job) -> TranscriptAnswer? {
        guard let question = card.askQuestion else { return nil }
        let since = (card.startedAt ?? .distantPast).addingTimeInterval(-2)
        return job.answers.last { $0.question == question && $0.date >= since }
    }

    /// 札の「結果を見る」 (作り直しの札では、今在る物を見る): その結果を選び、要約・議事録・質問は、右の欄のそのタブを出す
    func showChatActionResult(_ card: ChatActionCard) {
        guard let id = card.jobID, let job = jobs.first(where: { $0.id == id }) else { return }
        if selectedJobID != id { select(job) }
        let tab: SidePaneTab?
        switch card.name {
        case "summarize": tab = .summary
        case "minutes": tab = .minutes
        case "ask": tab = .questions
        default: tab = nil
        }
        if let tab {
            sidePaneTab = tab
            showOutline = true
        }
        MainWindow.all().first?.makeKeyAndOrderFront(nil)
    }

    /// 札の「止める」: その札の仕事だけを止める (走っている札だけ)。
    /// 結果の仕事は、その結果の、札と同じ種類の物だけ (走っていれば止め、並んでいれば列から外す)。ほかの種類は残す。
    /// 質問は、札が始めた質問が、まだ答えている時だけ
    func stopChatAction(_ card: ChatActionCard) {
        guard card.state == .running else { return }
        switch card.name {
        case "ask":
            if let serial = card.askSerial, askState.runningSerial == serial { stopAsk() }
        case "download":
            cancelModelDownload(id: card.request.value ?? "")
        case "find":
            chat.stopFind()
        case "export":
            return
        default:
            guard let id = card.jobID, let job = jobs.first(where: { $0.id == id }) else { return }
            let tasks = Self.chatPostTasks(card.name)
            guard !tasks.isEmpty else { return }
            // 訳し直しで、まだ版を残している間: 印を下ろすだけ (札は、訳し直しがそれを見た所で「止めました」に固まる)
            if card.isRetranslate && job.pendingRetranslate {
                job.pendingRetranslate = false
                return
            }
            // 走っている物を止めた時は、その仕事が終わった所で固まる。並んでいただけなら、ここで固める
            if !cancelPostTasks(tasks, of: job) {
                chat.settleRunningCards { other in
                    other.id == card.id ? .failed(L("Stopped.")) : nil
                }
            }
        }
    }

    // MARK: 札を固める (仕事の終わりに、モデルの側から。チャットの窓が閉じていても固まる)

    /// 結果の仕事が 1 つ終わった・列から外れた時に呼ぶ (`runPost` の終わりと `cancelPost`)。
    /// その結果の、走っている札のうち、札の種類の仕事が、もう走っても並んでもいない物を、済み・失敗に固める
    func chatPostEnded(_ job: Job) {
        chat.settleRunningCards { card in
            guard card.jobID == job.id else { return nil }
            let tasks = Self.chatPostTasks(card.name)
            guard !tasks.isEmpty else { return nil }
            if case .running(let task, _, _) = job.postState, tasks.contains(task) { return nil }
            if job.postQueue.contains(where: { tasks.contains($0) }) { return nil }
            // 訳し直しは、版を残している間は、まだ仕事を並べていない
            if card.isRetranslate && job.pendingRetranslate { return nil }
            if chatActionSucceeded(card, job: job, started: card.startedAt ?? .distantPast) { return .done }
            return .failed(chatFailureNote(card, job: job))
        }
    }

    /// 結果を一覧から外した (消した)。その結果に結び付いた、走っている札を「失敗」に固める
    func chatJobRemoved(_ id: UUID) {
        chat.settleRunningCards { card in
            card.jobID == id ? .failed(L("This result is no longer in the library.")) : nil
        }
    }

    /// 訳し直しが、仕事を並べる前に終わった (版を残せなかった・その間に結果が変わった)
    func chatRetranslateEnded(_ job: Job, failure: String) {
        chat.settleRunningCards { card in
            guard card.jobID == job.id, card.name == "translate", card.isRetranslate,
                  !job.postQueue.contains(where: { Self.chatPostTasks("translate").contains($0) }) else { return nil }
            return .failed(failure)
        }
    }

    /// 質問が終わった (答えた・止めた・失敗した)。その質問を始めた札だけを固める
    func chatAskEnded(serial: Int, jobID: UUID) {
        chat.settleRunningCards { card in
            guard card.name == "ask", card.askSerial == serial else { return nil }
            guard let job = jobs.first(where: { $0.id == jobID }) else {
                return .failed(L("This result is no longer in the library."))
            }
            if chatAnswer(for: card, in: job) != nil { return .done }
            return .failed(askState.error(for: job) ?? L("It did not finish."))
        }
    }

    /// 取得の様子が変わった (取り始めた・取り終えた・止めた・失敗した)。取り終えた札・止まった札を固める。
    /// 取得の印を外した直後に、手元に在るかを見直す所が在るので、少し後 (今の処理の後) に見る
    func chatDownloadsChanged() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.chat.settleRunningCards { card in
                guard card.name == "download" else { return nil }
                let id = card.request.value ?? ""
                if self.chatModelDownloadFraction(id: id) != nil { return nil }
                if self.chatModelInstalled(id: id) { return .done }
                // 文字起こしのモデルは、取り始めるまでに少し間が在る
                if Date().timeIntervalSince(card.startedAt ?? .distantPast) < 3 { return nil }
                return .failed(L("It did not finish."))
            }
        }
    }

    /// 失敗の一言: 始めた後に変わった、その結果の知らせ。無ければ「終わりませんでした」
    private func chatFailureNote(_ card: ChatActionCard, job: Job) -> String {
        if let note = job.postNote, note != card.noteAtStart { return note }
        return L("It did not finish.")
    }

    // MARK: モデル (文字起こし・LLM・話者分離) を id で扱う

    /// モデルを取る共通の入口 (設定の画面の行と、チャットの札の両方から呼ぶ)。
    /// LLM は、使える LLM をまだ選んでいなければ、取る物を選ぶ (設定の画面の行と同じ)
    func downloadModel(id: String) {
        // 確認用: 本物の通信の代わりに、にせ物の取り込み口へ渡す
        if let fake = UILoadHooks.chatFakeDownload, UILoadHooks.isActive || LaunchMode.current.isSelfTest {
            fake(id)
            return
        }
        if id == ChatActions.speakersID {
            downloadDiarizer()
        } else if let spec = ModelCatalog.spec(id: id) {
            download(spec)
        } else if let spec = LLMCatalog.spec(id: id) {
            if !isLLMInstalled { llmModelID = spec.id }
            downloadLLM(spec)
        }
    }

    /// 取っている途中の取得を止める (LLM と話者分離だけ。文字起こしのモデルは止められない)
    func cancelModelDownload(id: String) {
        if id == ChatActions.speakersID {
            cancelDiarizerDownload()
        } else if let spec = LLMCatalog.spec(id: id) {
            cancelLLMDownload(spec)
        }
    }

    /// 取得を止められるか (LLM と話者分離)
    func canCancelModelDownload(id: String) -> Bool {
        id == ChatActions.speakersID || LLMCatalog.spec(id: id) != nil
    }

    /// 手元に在るか
    func chatModelInstalled(id: String) -> Bool {
        if id == ChatActions.speakersID { return isDiarizerInstalled }
        if let spec = ModelCatalog.spec(id: id) { return availability(of: spec) == .installed }
        if let spec = LLMCatalog.spec(id: id) { return llmAvailability(of: spec) == .installed }
        return false
    }

    /// 取っている途中なら、進み (0〜1)
    func chatModelDownloadFraction(id: String) -> Double? {
        if id == ChatActions.speakersID { return diarizerDownload }
        if let spec = ModelCatalog.spec(id: id), case .downloading(let fraction) = availability(of: spec) { return fraction }
        if let spec = LLMCatalog.spec(id: id), case .downloading(let fraction) = llmAvailability(of: spec) { return fraction }
        return nil
    }

    /// 大きさ (MB)。一覧に無い id は nil
    func chatModelMegabytes(id: String) -> Int? {
        if id == ChatActions.speakersID { return DiarizerModelSpec.approximateMegabytes }
        return ModelCatalog.spec(id: id)?.approxMB ?? LLMCatalog.spec(id: id)?.approxMB
    }

    /// 画面に出す名前 (今の画面の言語)
    func chatModelName(id: String) -> String {
        if id == ChatActions.speakersID { return L("Speaker separation") }
        if let spec = ModelCatalog.spec(id: id) { return spec.productName }
        if let spec = LLMCatalog.spec(id: id) { return spec.displayName }
        return id
    }

    /// 保存先のフォルダ (画面に出す。家のフォルダは ~ で)
    func chatModelFolder(id: String) -> String {
        LLMCatalog.spec(id: id) != nil ? llmFolderPath : modelsFolderPath
    }

    /// そのモデルの置き場の、空きの大きさ (バイト。分からなければ nil)。確認用の口で差し替えられる
    func freeDiskBytes(forModel id: String) -> Int64? {
        if let hook = UILoadHooks.chatFreeDiskBytes, UILoadHooks.isActive || LaunchMode.current.isSelfTest { return hook() }
        var url = LLMCatalog.spec(id: id) != nil ? llmStore.directory : store.directory
        // まだ無いフォルダは、在る親で見る (同じディスク)
        while !FileManager.default.fileExists(atPath: url.path), url.pathComponents.count > 1 {
            url.deleteLastPathComponent()
        }
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// そのモデルを、まだ使っていない役目 (札の「〇〇に使う」のボタン)
    func chatUnusedRoles(id: String) -> [ModelRole] {
        if ModelCatalog.spec(id: id) != nil { return modelID == id ? [] : [.transcription] }
        guard LLMCatalog.spec(id: id) != nil else { return [] }
        var roles: [ModelRole] = []
        if llmModelID != id { roles.append(.auditTranslation) }
        if chatLLM.id != id { roles.append(.chat) }
        return roles
    }

    /// そのモデルを使っている役目 (モデルの札の「使用中」)
    func chatUsedRoles(id: String) -> [ModelRole] {
        if ModelCatalog.spec(id: id) != nil { return modelID == id ? [.transcription] : [] }
        guard LLMCatalog.spec(id: id) != nil else { return [] }
        var roles: [ModelRole] = []
        if llmModelID == id { roles.append(.auditTranslation) }
        if chatLLM.id == id { roles.append(.chat) }
        return roles
    }

    /// 札の「〇〇に使う」: 設定を変える (チャットの設定の札と同じ道。今は変えられない時は false)
    @discardableResult
    func useChatModel(id: String, for role: ModelRole) -> Bool {
        switch role {
        case .transcription: return applyChatSetting(key: SettingKey.modelID.rawValue, value: id)
        case .auditTranslation: return applyChatSetting(key: SettingKey.llmModelID.rawValue, value: id)
        case .chat: return applyChatSetting(key: SettingKey.chatLLMModelID.rawValue, value: id)
        }
    }

    // MARK: 先読みの決まりに渡す様子

    /// LLM のほかの仕事 (監査・翻訳・要約・議事録・話者分け) が動いている・待っている、か質問に答えている
    var chatPrewarmOtherLLMWork: Bool {
        askState.isRunning || jobs.contains { $0.isPostActive }
    }

    /// 録音中・文字起こし中
    var chatPrewarmRecordingOrTranscribing: Bool {
        isRecording || jobs.contains { $0.isActive }
    }
}
