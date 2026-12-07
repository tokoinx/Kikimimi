// 文字起こしへの質問の所: 質問を LLM に渡す・止める・答えを消す・根拠の行へ跳ぶ・書き出す・コピーする。
// 答えを作るのは KikimimiCore の TranscriptQA。LLM はチャットと同じ割り込みの口 (LLMService.runInteractiveText) を通す。

import AppKit
import Foundation
import KikimimiCore
import UniformTypeIdentifiers

/// 結果の右の欄の上で選ぶ物 (保存しない)
enum SidePaneTab: String, CaseIterable, Identifiable {
    case summary
    case questions
    case minutes

    var id: String { rawValue }
}

/// 質問に答えている途中の様子。1 度に 1 つだけ答える。
/// これを見るのは質問の欄 (AskPane) だけにする (結果の画面や一覧が見ると、進み具合が変わるたびに、数千行の一覧まで作り直すことになる)
@MainActor
@Observable
final class AskState {
    /// 答えている質問の結果の id (答えていない時は nil)
    private(set) var jobID: UUID?
    /// 答えている質問 (整えた物)
    private(set) var question = ""
    /// 済んだ呼び出しと、呼び出しの数
    private(set) var done = 0
    private(set) var total = 0
    /// LLM の番を待っている (読み込み中か、監査・翻訳が使っている)
    private(set) var waiting = false
    /// ここまでに見つかった要点 (文字起こしの順。まとまりを 1 つ読むたびに入れ替わる)
    private(set) var found: [TranscriptAnswer.Point] = []
    /// 「止める」を押した (読み終えた所までで答えを作っている)
    private(set) var stopping = false
    /// 前の質問の失敗の知らせ (結果の id と文)。次の質問で消える
    private(set) var errorJobID: UUID?
    private(set) var errorText: String?
    /// 入力欄の文 (欄を切り替えても残す。保存しない)
    var draft = ""

    @ObservationIgnored fileprivate var flag: CancelFlag?
    /// 「止める」の旗 (取り消しの旗 flag とは別。立つと、読み終えた所までで答えを作る)
    @ObservationIgnored fileprivate var finishFlag: CancelFlag?
    @ObservationIgnored fileprivate var task: Task<Void, Never>?
    @ObservationIgnored fileprivate var serial = 0

    /// 答えている途中か
    var isRunning: Bool { jobID != nil }

    /// 答えている質問の印 (答えていない時は nil)。チャットの札が、自分の質問かを見分ける
    var runningSerial: Int? { isRunning ? serial : nil }

    /// その結果の失敗の知らせ (無ければ nil)
    func error(for job: Job) -> String? {
        errorJobID == job.id ? errorText : nil
    }

    fileprivate func start(jobID: UUID, question: String, flag: CancelFlag, finishFlag: CancelFlag) -> Int {
        serial += 1
        self.jobID = jobID
        self.question = question
        self.flag = flag
        self.finishFlag = finishFlag
        found = []
        stopping = false
        done = 0
        total = 0
        waiting = true
        errorJobID = nil
        errorText = nil
        return serial
    }

    fileprivate func began(_ serial: Int) {
        guard serial == self.serial, waiting else { return }
        waiting = false
    }

    fileprivate func progress(_ serial: Int, done: Int, total: Int) {
        guard serial == self.serial, isRunning else { return }
        if waiting { waiting = false }
        if self.done != done { self.done = done }
        if self.total != total { self.total = total }
    }

    fileprivate func found(_ serial: Int, _ points: [TranscriptAnswer.Point]) {
        guard serial == self.serial, isRunning, found != points else { return }
        found = points
    }

    fileprivate func fail(jobID: UUID, _ text: String) {
        errorJobID = jobID
        errorText = text
    }

    fileprivate func finish(_ serial: Int) {
        guard serial == self.serial else { return }
        jobID = nil
        question = ""
        flag = nil
        finishFlag = nil
        task = nil
        waiting = false
        found = []
        stopping = false
        done = 0
        total = 0
    }

    /// 取り消す (答えは捨てる)。片付けは、答えの Task が終わる時に行う
    fileprivate func cancel() {
        flag?.set()
    }

    /// 「止める」: 読み終えた所までで答えを作る (要点が 1 つも無ければ、何も残さない)
    fileprivate func finishEarly() {
        guard isRunning, !stopping else { return }
        finishFlag?.set()
        stopping = true
    }
}

extension AppModel {
    /// 質問できるか (要約と同じ: 終わった結果で、文が在る)
    func canAsk(_ job: Job) -> Bool {
        job.status == .done && !(job.transcript?.segments.isEmpty ?? true)
    }

    /// 質問に答えられる LLM が在るか (確認用の代わりの生成器も含む)
    var canUseLLMForQuestions: Bool {
        isLLMInstalled || llm.selfTestGenerator != nil
    }

    /// LLM が無いので質問できない時の知らせ
    var llmNeededForQuestions: String {
        L("Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.", currentLLM.name)
    }

    /// 質問を LLM に渡す (1 度に 1 つ)。答えは、出来上がった時だけ結果の答えの終わりに足す (31 個目からは、古い物を捨てる)。
    /// 失敗した時は、質問の欄に 1 文の知らせを出す (次の質問で消える)。
    /// answerLanguage は、答えの言語の英語の名前 (チャットの札から。利用者の発言の言語)。nil なら質問の字から見立てる。
    /// 始めた質問の印を返す (始めなかった時は nil)
    @discardableResult
    func ask(_ question: String, in job: Job, answerLanguage: String? = nil) -> Int? {
        let text = TranscriptQA.tidyQuestion(question)
        guard !text.isEmpty, canAsk(job), !askState.isRunning else { return nil }
        guard canUseLLMForQuestions else {
            askState.fail(jobID: job.id, llmNeededForQuestions)
            return nil
        }
        let segments = job.transcript?.segments ?? []
        let selection = currentLLM
        let flag = CancelFlag()
        let finishFlag = CancelFlag()
        let state = askState
        let serial = state.start(jobID: job.id, question: text, flag: flag, finishFlag: finishFlag)
        state.task = Task { [weak self] in
            do {
                let answer = try await self?.llm.runInteractiveText(modelPath: selection.url.path, shouldCancel: { flag.isSet }) { generator in
                    // ここから LLM の番 (読み込みと、先の監査・翻訳が終わった)
                    Task { @MainActor in state.began(serial) }
                    return try TranscriptQA.ask(question: text, segments: segments, modelName: selection.name,
                                                generator: generator, shouldCancel: { flag.isSet },
                                                shouldFinishEarly: { finishFlag.isSet },
                                                onProgress: { done, total in
                                                    Task { @MainActor in state.progress(serial, done: done, total: total) }
                                                },
                                                onFound: { points in
                                                    Task { @MainActor in state.found(serial, points) }
                                                },
                                                answerLanguage: answerLanguage)
                }
                // 取り消した (結果を消した・アプリを閉じる) 時は、答えを捨てる。「止める」の時は、途中の答え (partial) を残す
                if let answer, !flag.isSet, let self, self.jobs.contains(where: { $0 === job }) {
                    self.appendAnswer(answer, to: job)
                }
            } catch {
                let cancelled = flag.isSet || (error as? LLMError) == .cancelled
                if !cancelled {
                    state.fail(jobID: job.id, L("Could not answer: %@", error.localizedDescription))
                }
            }
            state.finish(serial)
            // チャットの札の質問なら、その札を固める (答えた・止めた・失敗した)
            self?.chatAskEnded(serial: serial, jobID: job.id)
        }
        return serial
    }

    /// 答えを結果の答えの終わりに足す (上限で切る。31 個目からは、古い物を捨てる)
    func appendAnswer(_ answer: TranscriptAnswer, to job: Job) {
        job.answers = TranscriptAnswer.clipped(job.answers + [answer])
    }

    /// 答えている質問を取り消す (答えは捨て、前の答えはそのまま。結果を消す時・アプリを閉じる時)
    func cancelAsk() {
        askState.cancel()
    }

    /// 欄の「止める」: 読み終えた所までで答えを作って残す (途中の答え。要点が 1 つも無ければ、何も残さない)
    func stopAsk() {
        askState.finishEarly()
    }

    /// 答えている質問が、その結果の物なら止める (結果を消す時)
    func cancelAsk(for job: Job) {
        if askState.jobID == job.id { askState.cancel() }
    }

    /// 答えている途中の Task が終わるまで待つ (確認用)
    func waitForAsk() async {
        await askState.task?.value
    }

    /// 答えを 1 つ消す
    func deleteAnswer(_ id: UUID, in job: Job) {
        job.answers.removeAll { $0.id == id }
    }

    /// 答えの根拠の時刻を押した: 要約の要点と同じく、その結果を選び、その行が一覧の中ほどに来るように頼む
    func jumpToAnswerSource(in job: Job, source: TranscriptAnswer.Source) {
        jumpToOutlineLine(in: job, segmentID: source.id, time: source.time)
    }

    /// 選んでいる結果の質問と答えを書き出す (.md)。確認用の起動では、保存の窓を出さずに、決めた場所に書く
    func exportAnswers() {
        guard let job = selectedJob, !job.answers.isEmpty else { return }
        let text = TranscriptAnswer.markdown(title: job.name, answers: job.answers)
        let url: URL
        if let hook = UILoadHooks.answersExportURL, UILoadHooks.isActive || LaunchMode.current.isSelfTest {
            url = hook
        } else {
            let panel = NSSavePanel()
            let base = (job.name as NSString).deletingPathExtension
            panel.nameFieldStringValue = "\(base.isEmpty ? "questions" : base)-質問.md" // l10n: keep (保存するファイルの名前)
            panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            url = chosen
        }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errorMessage = L("Could not save: %@", error.localizedDescription)
        }
    }

    /// 答え 1 つを Markdown の文でコピーする。確認用の起動では、利用者のクリップボードに書かず、確認用の口に残す
    func copyAnswer(_ answer: TranscriptAnswer) {
        let text = answer.markdownLines().joined(separator: "\n") + "\n"
        if UILoadHooks.isActive || LaunchMode.current.isSelfTest {
            UILoadHooks.lastCopiedAnswer = text
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
