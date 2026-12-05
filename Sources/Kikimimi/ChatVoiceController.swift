// チャットの「声でのやりとり」: マイクで聞き、黙ったら文字にして送り、答えを文ごとに読み上げ、読み終えたら、また聞く。
// 聞き取り = 今の Whisper、読み上げ = macOS の AVSpeechSynthesizer (どちらも、この Mac の中で動く)。入・切は覚えない。

import Foundation
import KikimimiCore
import KikimimiWhisper
import Observation

/// 声でのやりとりの状態
enum ChatVoiceState: Equatable {
    case off
    /// マイクで聞いている
    case listening
    /// 聞いた声を文字にしている
    case transcribing
    /// 送った発言の答えを待っている
    case answering
    /// 答えを読み上げている
    case speaking
}

/// 区切りの計算に鍵をかけた物 (マイクの音の糸から足す)
private final class LockedEndpoint: @unchecked Sendable {
    private let lock = NSLock()
    private var endpoint: VoiceEndpoint
    private var reported = false

    init(_ endpoint: VoiceEndpoint) {
        self.endpoint = endpoint
    }

    /// 音を足す。区切りが初めて付いた時だけ、その訳を返す
    func append(_ samples: [Float]) -> VoiceEndpoint.Reason? {
        lock.lock()
        defer { lock.unlock() }
        guard !reported, case .finished(let reason) = endpoint.append(samples) else { return nil }
        reported = true
        return reason
    }

    var heardVoice: Bool {
        lock.lock()
        defer { lock.unlock() }
        return endpoint.heardVoice
    }
}

@MainActor
@Observable
final class ChatVoiceController {
    private(set) var state: ChatVoiceState = .off
    /// マイクの音の強さ (帯のレベル)
    private(set) var level: Float = 0
    /// 帯に出す知らせ (聞き取れなかった・切にした訳)
    private(set) var notice: String?

    @ObservationIgnored weak var chat: ChatController?
    /// マイクの係を作る (確認では、本物のマイクに触らない にせ物の音に差し替える)
    @ObservationIgnored var makeMicrophone: @MainActor () -> LiveRecorder = { LiveRecorder() }
    /// 声を文字にする (nil = 本物の Whisper。確認では にせ物に差し替える)
    @ObservationIgnored var transcribe: (@MainActor ([Float]) async -> String?)?
    /// 読み上げの係 (初めて使う時に作る。確認では、音を出さない にせ物に差し替える)
    var speaker: any SpeechOutput {
        get {
            if let speakerStorage { return speakerStorage }
            let made = SystemSpeechOutput()
            made.onFinished = { [weak self] in self?.speakerFinished() }
            speakerStorage = made
            return made
        }
        set {
            speakerStorage?.stop()
            newValue.onFinished = { [weak self] in self?.speakerFinished() }
            speakerStorage = newValue
        }
    }
    @ObservationIgnored private var speakerStorage: (any SpeechOutput)?
    /// 何も話されないまま、聞くのをやめる秒 (確認の時だけ縮める)
    @ObservationIgnored var noSpeechLimit = VoiceEndpoint.noSpeechLimit

    @ObservationIgnored private var recorder: LiveRecorder?
    @ObservationIgnored private var endpoint: LockedEndpoint?
    /// 何回目の聞き取りか (やめた後に、前の聞き取りの知らせが入らないように)
    @ObservationIgnored private var session = 0
    /// 続けて聞き取れなかった回数 (2 回続いたら切)
    @ObservationIgnored private var emptyCount = 0
    /// 答えの文の切り方 (送るたびに新しくする)
    @ObservationIgnored private var chunker = ReadAloudChunker()
    /// 答えを全部受け取った
    @ObservationIgnored private var answerComplete = false
    /// 「読み上げを止める」を押した (この答えの残りは読まない)
    @ObservationIgnored private var muted = false

    /// 続けて聞き取れなかったら切にする回数
    static let emptyLimit = 2
    /// これより短い音は、文字にする前に 1 秒まで無音を足す (Whisper は、短すぎる音を受け付けない事が在る)
    static let minimumSamples = 16_000

    var isOn: Bool { state != .off }

    /// 入れられない訳 (入れられる時は nil)。マイクのボタンの help と、帯に出す
    var unavailableReason: String? {
        guard let chat, let model = chat.model else { return L("Talking by voice is not available now.") }
        if model.isRecording { return L("Talking by voice is not available while recording.") }
        // 本物の聞き取りの時だけ、文字起こしのモデルと、文字起こしの最中かを見る (待つ版の聞き取りが、長く待つため)
        if transcribe == nil {
            if model.jobs.contains(where: { $0.isActive }) {
                return L("Talking by voice is not available while a transcription is running.")
            }
            if !model.store.isInstalled(model.currentModel) {
                return L("To talk by voice, download a transcription model in Settings.")
            }
        }
        if chat.selfTestReply == nil, !model.isLLMInstalled { return L("To talk by voice, download an LLM in Settings.") }
        if state == .off, chat.isAnswering { return L("Talking by voice is not available while an answer is being written.") }
        return nil
    }

    // MARK: 入・切

    /// マイクのボタン: 切なら入れて聞き始める。入なら切にする
    func toggle() async {
        if isOn {
            turnOff()
        } else {
            await turnOn()
        }
    }

    func turnOn() async {
        guard state == .off, unavailableReason == nil else { return }
        notice = nil
        emptyCount = 0
        await listen()
    }

    /// 切にする (聞くのも読むのも止める。答えている途中のやり取りは止めない。その答えは読まない)
    func turnOff(notice: String? = nil) {
        session += 1
        _ = recorder?.stop()
        recorder = nil
        endpoint = nil
        speakerStorage?.stop()
        level = 0
        state = .off
        chat?.voiceTurnEnded()
        self.notice = notice
    }

    /// 「やめる」: 聞いた声を送らずに、切にする
    func cancel() {
        turnOff()
    }

    /// 「送る」: 黙るのを待たずに、今まで聞いた声を送る
    func sendNow() {
        guard state == .listening else { return }
        finishListening(.endOfSpeech, session: session, forced: true)
    }

    /// 「読み上げを止める」: 今の答えの残りは読まない。答えを全部受け取っていれば、また聞き始める
    func stopSpeaking() {
        guard state == .speaking || state == .answering else { return }
        muted = true
        speaker.stop()
        if answerComplete {
            Task { await self.listen() }
        }
    }

    // MARK: 聞く

    private func listen() async {
        session += 1
        let current = session
        speaker.stop()
        // マイクが拾うので、結果の再生と練習を止める (本物の録音の開始と同じ扱い)
        if let model = chat?.model {
            model.practice.stop()
            if model.player.isPlaying { model.player.togglePlay() }
        }
        let recorder = makeMicrophone()
        let endpoint = LockedEndpoint(VoiceEndpoint(noSpeechLimit: noSpeechLimit))
        recorder.onLevel = { [weak self] value in
            guard let self, self.session == current, self.state == .listening else { return }
            self.level = value
        }
        recorder.onTimedSamples = { @Sendable [weak self] samples, _ in
            guard let reason = endpoint.append(samples) else { return }
            Task { @MainActor in self?.finishListening(reason, session: current, forced: false) }
        }
        recorder.onInterrupted = { [weak self] error in
            guard let self, self.session == current else { return }
            self.turnOff(notice: error.localizedDescription)
        }
        self.recorder = recorder
        self.endpoint = endpoint
        state = .listening
        level = 0
        do {
            try await recorder.start()
        } catch {
            guard session == current else { return }
            turnOff(notice: error.localizedDescription)
        }
    }

    private func finishListening(_ reason: VoiceEndpoint.Reason, session current: Int, forced: Bool) {
        guard session == current, state == .listening, let recorder else { return }
        let heard = forced || (endpoint?.heardVoice ?? false)
        let samples = recorder.stop()
        self.recorder = nil
        endpoint = nil
        level = 0
        guard reason != .noSpeech, heard else {
            turnOff(notice: L("Nothing was said, so talking by voice was turned off."))
            return
        }
        state = .transcribing
        Task { await self.transcribeAndSend(samples, session: current) }
    }

    private func transcribeAndSend(_ samples: [Float], session current: Int) async {
        let text = await heardText(samples)
        guard session == current, state == .transcribing else { return }
        let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            emptyCount += 1
            if emptyCount >= Self.emptyLimit {
                turnOff(notice: L("What you said could not be caught, so talking by voice was turned off."))
            } else {
                notice = L("What you said could not be caught. Please say it again.")
                await listen()
            }
            return
        }
        emptyCount = 0
        notice = nil
        chunker = ReadAloudChunker()
        answerComplete = false
        muted = false
        state = .answering
        guard let chat, chat.send(voice: trimmed) else {
            turnOff()
            return
        }
    }

    /// 本物の聞き取り: 選んでいる文字起こしのモデルと、設定の「話されている言語」で、プレビューと同じ軽い設定
    private func heardText(_ samples: [Float]) async -> String? {
        if let transcribe { return await transcribe(samples) }
        guard let model = chat?.model else { return nil }
        let spec = model.currentModel
        guard model.store.isInstalled(spec) else { return nil }
        var padded = samples
        if padded.count < Self.minimumSamples {
            padded += [Float](repeating: 0, count: Self.minimumSamples - padded.count)
        }
        let candidates = Languages.candidates(for: model.languageCode) ?? []
        let options = WhisperOptions(
            language: candidates.first ?? model.languageCode,
            languageCandidates: candidates,
            useBeamSearch: false,
            singleSegment: true,
            noTimestamps: true,
            filterHallucinations: true
        )
        return try? await model.service.transcribeShort(samples: padded, modelPath: model.store.url(for: spec).path,
                                                        options: options)
    }

    // MARK: 読み上げ (ChatController が、声で送った回の答えを渡す)

    /// 答えの見える文 (少しずつ伸びる)。final は、答えを全部受け取った時
    func answer(_ visible: String, final: Bool) {
        guard state == .answering || state == .speaking else { return }
        if final { answerComplete = true }
        if !muted {
            let fallback = L10n.language.rawValue
            for sentence in chunker.take(visible, final: final) {
                speaker.speak(sentence, language: SpeechLanguage.pick(for: sentence, fallback: fallback))
            }
            if speaker.isSpeaking { state = .speaking }
        }
        // 読む文が無い (答えが空・全部コード・止めた) まま、答えが終わった: また聞く
        if answerComplete, !speaker.isSpeaking {
            Task { await self.listen() }
        }
    }

    /// 答えが止まった・失敗した: 読むのも聞くのもやめる
    func answerFailed() {
        guard state == .answering || state == .speaking else { return }
        turnOff()
    }

    private func speakerFinished() {
        guard state == .speaking || state == .answering, answerComplete else { return }
        Task { await self.listen() }
    }

    // MARK: 確認用

    /// 確認用: 差し替えた口を、本物に戻す
    func selfTestRestore() {
        turnOff()
        notice = nil
        makeMicrophone = { LiveRecorder() }
        transcribe = nil
        speakerStorage?.stop()
        speakerStorage = nil
        noSpeechLimit = VoiceEndpoint.noSpeechLimit
    }
}
