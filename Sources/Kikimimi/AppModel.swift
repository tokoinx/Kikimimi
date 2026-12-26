// アプリ全体の状態 (AppModel) の本体。保存するプロパティの全部と、init・設定の保存・小さな計算プロパティを置く。
// 確認用の起動が保存先を変える 2 つの関数 (useTranslationMemory・useLibrary) もここに置き、private(set) の値に入れる所をこのファイルに限る。
// 役目ごとの関数は、AppModel+〜.swift の拡張に在る。

import AppKit
import Foundation
import KikimimiCore
import KikimimiWhisper
import Observation

@MainActor
@Observable
final class AppModel {
    // MARK: 状態
    var jobs: [Job] = []
    var selectedJobID: Job.ID?
    var installedModelIDs: Set<String> = []
    /// 文字起こしのモデルを取っている時の進み (id → 0〜1)。取り始めた・終えた時に、チャットの取得の札を固める
    var downloads: [String: Double] = [:] {
        didSet { if Set(oldValue.keys) != Set(downloads.keys) { chatDownloadsChanged() } }
    }
    /// 知らせの窓の文。入れると、前の知らせに関わるファイル (`noticeFiles`) は空になる
    /// (ファイルと一緒に入れる時は `appendNotice(_:files:)` を使う)
    var errorMessage: String? {
        get { notice.message }
        set {
            notice.set(newValue)
            // 確認用の起動の時だけ、変わり方を小さい履歴に残す (ふつうの起動では、NoticeHistory が何もしない)
            NoticeHistory.shared.noteMessage(newValue)
        }
    }
    /// 知らせの窓の中身 (文と、関わるファイル。いつも一緒に変える)
    private(set) var notice = Notice()
    /// 今の知らせに関わるファイル (知らせの窓の「Finder で見せる」で見せる。空なら、そのボタンを出さない)
    var noticeFiles: [URL] { notice.files }
    /// 確認用の起動の時に、「Finder で見せる」が見せようとしたファイル (Finder は開かない。まだ押していなければ nil)
    @ObservationIgnored private(set) var selfTestRevealedFiles: [URL]?
    var showTimestamps = true
    var searchText = ""
    /// 色の印の在る行だけを出す (検索の欄の横のメニュー。保存しない。結果を選び直すと切に戻る。searchText と同じ)
    var showMarkedOnly = false
    /// 左の列の検索語 (ライブラリ全部の結果から探す。保存しない)。打つたびに、少し待ってから裏で探す (AppModel+LibrarySearch)
    var librarySearchText = "" {
        didSet {
            if librarySearchText != oldValue { scheduleLibrarySearch() }
        }
    }
    /// 横断検索の当たり (検索語が空なら空)。librarySearchQuery の語で探した物
    var librarySearchResults: [LibrarySearch.ResultHits] = []
    /// 今の当たりを探した検索語 (前後の空白を除いた物。探している間は、前の語のまま)
    var librarySearchQuery = ""
    /// 待っている・探している仕事 (打つたびに取り消して、新しくする)
    @ObservationIgnored var librarySearchTask: Task<Void, Never>?
    /// 左の一覧を、このタグの付いた結果だけにする (検索の欄の横のタグのメニュー。保存しない。
    /// どの結果もそのタグを持たなくなったら、nil に戻す: AppModel+Organize の clearTagFilterIfUnused)
    var libraryTagFilter: String?
    /// 左の一覧で閉じているフォルダ (保存しない。起動した時は、全部開いている)
    var collapsedLibraryFolders: Set<String> = []
    /// 名前を入れる画面 (名前を変える・新しいフォルダ・新しいタグ) で入れている物
    var nameRequest: NameRequest?
    /// 設定で開いている項目 (保存しない。LLM の案内の「設定で選ぶ…」で「監査・翻訳」に切り替える)
    var settingsTab: SettingsTab = .general
    /// 訳の在る結果で、「訳す先」から別の言語を選んだ時の、訳し直しの確かめ (保存しない)。
    /// 結果の画面の操作の列が、確かめの窓を出す (「訳し直す」で `retranslate`、「キャンセル」で何も変えない)
    var retranslateRequest: RetranslateRequest?
    let player: PlayerController
    /// 聞き取りの練習 (続けて流す・速さ・隠す・書き取り)。行の再生は、どこからでもこれを通す
    let practice: PracticeController

    // 録音
    var isRecording = false
    var recordingStartedAt: Date?
    var recordingLevel: Float = 0
    var livePreviewText = ""
    /// 録っている物 (録音中だけ。帯に出す)
    var recordingKind: RecordingKind?
    /// 録音中の帯に出す知らせ (Mac の音が途中で止まった時など。録音を止めると消える)
    var recordingNotice: String?
    /// 知らせ (errorMessage) に「システム設定を開く」のボタンを出す (Mac の音の許可が無い時。知らせを閉じると下ろす)
    var showsScreenCaptureSettingsButton = false

    // 設定 (UserDefaults に保存)
    /// 画面の言語 (キー uiLanguage)。変えると、文を今の言語で引き直し (画面は `.id(uiLanguage)` で作り直す)、
    /// macOS が出す決まりのメニュー (編集・ウインドウなど) の言語 (AppleLanguages) を、次の起動から変える
    var uiLanguage: UILanguage {
        didSet {
            guard uiLanguage != oldValue else { return }
            L10n.language = uiLanguage
            // 確認用の起動と、--ui-language で言語を決めた起動では、保存しない
            guard UILanguageSetting.startup.persists else { return }
            save(uiLanguage.rawValue, .uiLanguage)
            // macOS の鍵 (この app の設定ではないので、SettingKey には入れない)
            SettingsWriter.set([uiLanguage.localeIdentifier], forKey: "AppleLanguages")
            // 開き直しの案内を、作り直した設定の画面に出す (作り直しの後に出すので、少し後にする)。
            // 起動した時の言語に戻した時は出さない
            showsLanguageChangedAlert = false
            guard needsReopenForLanguage else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.showsLanguageChangedAlert = self.needsReopenForLanguage
            }
        }
    }
    /// 起動した時の画面の言語 (macOS が出す決まりのメニューは、この言語のまま。開き直すと今の言語になる)
    let launchUILanguage = UILanguageSetting.startup.language
    /// 画面の言語を変えた時の、開き直しの案内 (設定の画面のアラート) を出している
    var showsLanguageChangedAlert = false
    /// 画面の言語を変えてから、まだ開き直していない (設定の「一般」に、開き直しの案内を出す)。
    /// 設定を保存しない起動 (確認用の起動・--ui-language) では、出さない
    var needsReopenForLanguage: Bool {
        UILanguageSetting.startup.persists && uiLanguage != launchUILanguage
    }
    var languageCode: String { didSet { save(languageCode, .languageCode) } }
    var modelID: String { didSet { save(modelID, .modelID) } }
    var preferAccuracy: Bool { didSet { save(preferAccuracy, .preferAccuracy) } }
    var useVAD: Bool { didSet { save(useVAD, .useVAD) } }
    /// 無音を飛ばした (VAD) 結果が、音が続いているのに文字が少ない時は、自動で無音を飛ばさずにやり直す (歌・音楽のため)
    var autoVADOff: Bool { didSet { save(autoVADOff, .autoVADOff) } }
    var filterHallucinations: Bool { didSet { save(filterHallucinations, .filterHallucinations) } }
    /// 結果の画面と書き出しで、言いよどみ (フィラー) を隠す (`FillerFilter`。保存した区間の文は変えない)
    var hideFillers: Bool { didSet { save(hideFillers, .hideFillers) } }
    /// 「日本語」「英語」「自動判定」のとき、日本語と英語が混ざった録音は自動で「日本語＋英語」で文字にする
    var autoMixedLanguage: Bool { didSet { save(autoMixedLanguage, .autoMixedLanguage) } }
    var livePreview: Bool { didSet { save(livePreview, .livePreview) } }
    var initialPrompt: String { didSet { save(initialPrompt, .initialPrompt) } }
    // 監査・翻訳 (ローカル LLM)
    /// 一覧のモデルの ID か、`file:` + 取り込んだ GGUF のファイル名
    var llmModelID: String {
        didSet {
            save(llmModelID, .llmModelID)
            refreshAdapters()
        }
    }
    // チャット
    /// チャットだけに使う LLM。空の文は「監査・翻訳と同じ」(既定)。一覧のモデルの ID か、`file:` + 取り込んだ GGUF のファイル名
    var chatLLMModelID: String { didSet { save(chatLLMModelID, .chatLLMModelID) } }
    /// チャットで頼んだ設定を、押さずにすぐ変える (既定は入。チャットの答えからは決して変えない)
    var chatAutoApply: Bool { didSet { save(chatAutoApply, .chatAutoApply) } }
    // 役目ごとの利用者の指示 (設定の「メモリ」。システム・プロンプトに足す文)。チャットからは変えない。
    // 決まり (600 字・改行可) は欄が `.onChange` で使い、LLM に渡す前に `UserInstructions.cleaned` で整える
    var chatInstructions: String { didSet { save(chatInstructions, .chatInstructions); if chatInstructions != oldValue { chat.memoryChanged() } } }
    var auditInstructions: String { didSet { save(auditInstructions, .auditInstructions) } }
    var translationInstructions: String { didSet { save(translationInstructions, .translationInstructions) } }
    var autoAudit: Bool { didSet { save(autoAudit, .autoAudit) } }
    /// 監査で、録音の話題を聞き、同じ音の語を話の流れで見直す (`AuditOptions.contextCheck`。切なら前の作りの監査)
    var auditContextCheck: Bool { didSet { save(auditContextCheck, .auditContextCheck) } }
    var autoTranslate: Bool { didSet { save(autoTranslate, .autoTranslate) } }
    /// 利用者が選んだ訳す先の言語 (nil なら、まだ選んでいない)。確認用の起動 (--selftest-…) では、いつも "ja" で始め、保存しない
    private var chosenTranslationLanguage: String?
    /// 設定の、訳す先の言語 (13 言語のコード。UserDefaults の translationLanguage)。
    /// 選んでいなければ、今の画面の言語 (保存はしない。利用者が選んだ時に初めて保存する)。
    /// 確認用の起動では日本語 (絵と確認が、日本語へ訳す前提のため)。
    /// もう訳の在る結果は、これではなく、その結果の言語で訳す (`translationTarget(for:)`)
    var translationLanguage: String {
        get { TranslationTarget.normalized(chosenTranslationLanguage ?? uiLanguage.rawValue) }
        set {
            let code = TranslationTarget.normalized(newValue)
            guard code != chosenTranslationLanguage else { return }
            chosenTranslationLanguage = code
            // 確認用の起動では、SettingsWriter が書かない
            save(code, .translationLanguage)
        }
    }
    /// 原文と訳を左右に並べて表示する
    var showBilingual: Bool { didSet { save(showBilingual, .showBilingual) } }
    /// 結果の右にメモの欄を出す
    var showNotes: Bool { didSet { save(showNotes, .showNotes) } }
    /// 結果の右に要約の欄を出す (メモの欄と同じ場所。両方の時は、上に要約・下にメモ)
    var showOutline: Bool { didSet { save(showOutline, .showOutline) } }
    /// メモの欄の幅 (pt)。メモの欄の左の区切りをつかんで変える
    var notesWidth: Double {
        didSet {
            let fitted = min(max(notesWidth, Self.notesWidthRange.lowerBound), Self.notesWidthRange.upperBound)
            if fitted != notesWidth { notesWidth = fitted }
            save(notesWidth, .notesWidth)
        }
    }
    /// メモの欄の幅の範囲 (pt。設定の定義と同じ)
    static let notesWidthRange: ClosedRange<Double> = SettingDefinition.notesWidthRange
    /// 履歴の画面を開いているジョブ (nil なら閉じている)
    var historyJobID: Job.ID?
    /// ゴミ箱に入れるかを確かめているジョブ (nil なら確かめの画面は閉じている)
    var pendingDeleteJobID: Job.ID?
    /// 学習した直し (監査の一覧で利用者が決めた直し・設定で自分で書いた直し)。Mac の中だけに保存する
    var ledger = CorrectionLedger()
    /// 学習した直しを使う (監査の前に当てる・断った直しを出さない・正しい語を語彙のヒントに足す)
    var useLedger: Bool { didSet { save(useLedger, .useLedger) } }
    /// 学習した直しの台帳の保存先 (ledgerURL)。確認用の起動 (--selftest-…) では nil
    /// (利用者の本物の台帳を読まず・書かない。確認は useLedgerFile(at:) で一時のファイルにする。訳の記憶と同じ形)
    @ObservationIgnored private(set) var ledgerFileURL: URL?
    /// 訳の記憶 (利用者が直した訳。Mac の中だけに保存する)。次の翻訳で同じ文に出た時に、LLM を呼ばずに置く
    /// (`reuseTranslationMemory` が入の時)。設定の「覚えた訳」の一覧が見るので、見張る (結果の一覧は読まない)
    var translationMemory = TranslationMemory()
    /// 覚えた訳を、次の翻訳に使う (切の時も、直した訳は記憶にたまる)
    var reuseTranslationMemory: Bool { didSet { save(reuseTranslationMemory, .reuseTranslationMemory) } }
    /// 訳の記憶の保存先 (学習した直しの台帳と同じフォルダの translation-memory.json)。
    /// 確認用の起動 (--selftest-…) では nil (利用者の本物の記憶を読まず・書かない。確認は useTranslationMemory(at:) で一時のファイルにする)
    @ObservationIgnored private(set) var translationMemoryURL: URL?
    /// 訳を直す画面 (対訳の行の「訳を直す…」) を開いている行 (nil なら閉じている)
    var translationEdit: TranslationEditRequest?
    /// 行を直す画面 (行の右クリックの「この行を直す…」・原文の「直した」の印) を開いている行 (nil なら閉じている)
    var lineEdit: LineEditRequest?
    /// すべて置き換える画面 (検索の欄の横のメニューの「すべて置き換える…」) を開いている結果 (nil なら閉じている)
    var replaceRequest: ReplaceRequest?
    /// 結果ごとの、最後のすべて置き換えるを元に戻すための記録 (メモリの中だけ。結果を消す・アプリを終えると無くなる)
    var replaceUndo: [UUID: ReplaceUndo] = [:]
    /// 話者分離のシート (道具のメニューの「話者を分ける…」) を開いている結果 (nil なら閉じている)
    var speakersSheetJobID: UUID?
    /// 話者分離のモデルが入っている
    var isDiarizerInstalled = false
    /// 話者分離のモデルを取得している時の進み (0〜1。取得していない時は nil)
    var diarizerDownload: Double? {
        didSet { if (oldValue == nil) != (diarizerDownload == nil) { chatDownloadsChanged() } }
    }
    @ObservationIgnored var diarizerDownloadTask: Task<Void, Never>?
    /// 話者分離のモデルの置き場 (`Models/Diarizer`。確認の時だけ、一時のフォルダに向ける)
    @ObservationIgnored var diarizerStore = DiarizerModelStore(root: ModelStore().directory)
    /// 追加学習の差分 (LoRA) を使う (選んでいる LLM 用の差分が入っているときだけ効く)。
    /// 入・切は 1 つで、監査用・翻訳用の両方に効く
    var useAdapter: Bool { didSet { save(useAdapter, .useAdapter) } }
    /// 選んでいる LLM 用の、監査用の差分が入っている
    var hasAdapter = false
    /// 選んでいる LLM 用の、翻訳用の差分が入っている
    var hasTranslationAdapter = false
    /// 差分を取り込んでいる
    var importingAdapter = false
    var installedLLMIDs: Set<String> = []
    var customLLMFiles: [String] = []
    /// LLM を取っている時の進み (id → 0〜1)。取り始めた・終えた時に、チャットの取得の札を固める
    var llmDownloads: [String: Double] = [:] {
        didSet { if Set(oldValue.keys) != Set(llmDownloads.keys) { chatDownloadsChanged() } }
    }
    /// 結果の画面の、LLM の取得の案内を閉じた (この起動のあいだだけ。始めの画面の案内も出さなくなる)
    var llmBannerDismissed = false
    /// 始めの画面の、LLM の取得の案内を閉じた (この起動のあいだだけ。結果の画面の案内は、これとは別に出す)
    var llmSetupCardDismissed = false
    /// 手元の GGUF を取り込んでいる
    var importingLLM = false
    /// LLM とのチャット (会話は保存しない。アプリを閉じると消える)
    let chat = ChatController()
    /// 窓「育成」の持ち物 (モデルの状態の履歴・テストの結果。AppModel+Versions)
    let training = TrainingStore()
    /// 文字起こしへの質問の、答えている途中の様子 (見るのは質問の欄 AskPane だけ。結果の画面と一覧は見ない)
    let askState = AskState()
    /// 結果の右の欄の上の「要約 | 質問」の選び (保存しない。アプリを開くたびに「要約」)
    var sidePaneTab: SidePaneTab = .summary

    let store = ModelStore()
    let llmStore: LLMModelStore
    @ObservationIgnored let service = TranscriptionService()
    /// メモリの少ない Mac では、確かめの為の別の文脈 (使い回しの小さい文脈) を持たない
    @ObservationIgnored let llm = LLMService(baseOptions: LLMService.appOptions)
    @ObservationIgnored var llmDownloadTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored var worker: Task<Void, Never>?
    @ObservationIgnored var downloadTasks: [String: Task<Void, Error>] = [:]
    @ObservationIgnored var recorder: (any RecordingSession)?
    /// 録音を始めている途中 (マイク・画面収録の許可を待つ間)
    @ObservationIgnored var isStartingRecording = false
    /// マイクの係を作る (確認では、本物のマイクに触らない にせ物の音に差し替える)
    @ObservationIgnored var makeMicrophone: @MainActor () -> LiveRecorder = { LiveRecorder() }
    /// この Mac の音の係を作る (確認では、本物の取り込みを起こさない にせ物に差し替える)
    @ObservationIgnored var makeSystemAudio: @MainActor () -> any SystemAudioSource = { ScreenAudioCapture() }
    /// 「システム設定を開く」で呼ぶ (確認では、本当に開かず、呼ばれた事だけを数える物に差し替える)
    @ObservationIgnored var openScreenCaptureSettingsAction: @MainActor () -> Void = {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
    /// 録音を置くフォルダを、確認の時だけ一時のフォルダに向ける (nil = ふだんの置き場)
    @ObservationIgnored var recordingsDirectoryOverride: URL?
    /// 確認用: 録音を止めて結果を作った時に、仕事を始める前に呼ぶ (nil = 何もしない)
    @ObservationIgnored var recordedJobHook: ((Job) -> Void)?
    @ObservationIgnored var previewTask: Task<Void, Never>?
    @ObservationIgnored var vadTask: Task<String?, Never>?
    @ObservationIgnored var vadRetryAfter: Date?
    /// 結果の保存先 (nil なら保存しない: 確認用の起動 --selftest-…)
    @ObservationIgnored private(set) var library: LibraryWriter?
    /// 起動の時の、保存した結果の読み込みが終わり、一覧に入れ終えた (画面をでたらめに触る確認が、始める時を知るのに使う)
    @ObservationIgnored var libraryLoadFinished = false
    /// 前の起動が終わりまで行かなかった時の窓 (AppModel+SafeLaunch)。在る間は、保存した結果を読み込まない
    var safeLaunchPrompt: SafeLaunchPrompt?
    /// 起動の印 (保存先を使う起動の時だけ)
    @ObservationIgnored var launchGuard: LaunchGuard?
    /// 確認用の起動 (`--selftest-launch`) の報告に入れる、安全な起動の行
    @ObservationIgnored var safeLaunchReport: [String] = []
    /// 安全な起動の窓で「ききみみを終了」を押した (まだ選んでいない)。この時は、終了の時に印を消さない
    @ObservationIgnored var safeLaunchQuitUndecided = false
    /// 少し待ってから document.json を書く予定 (ジョブの id ごと)
    @ObservationIgnored var documentSaveTimers: [UUID: Task<Void, Never>] = [:]
    /// 少し待ってから notes.md を書く予定 (ジョブの id ごと)
    @ObservationIgnored var notesSaveTimers: [UUID: Task<Void, Never>] = [:]

    init() {
        let player = PlayerController()
        self.player = player
        practice = PracticeController(player: player)
        // 既定の値・確認用の起動で決まった値・読む時の直しは、SettingKey の定義から来る
        let settings = SettingsReader()
        // 確認用の起動の時だけ、知らせの変わり方とアプリの前後の入れ替わりを記録し始める
        NoticeHistory.shared.startIfSelfTest()
        uiLanguage = UILanguageSetting.startup.language
        L10n.language = UILanguageSetting.startup.language
        // 一覧に無い言語は "ja" に、一覧に無いモデルは既定のモデルに直る
        // (定義に既定の値が在るので、`??` の右には来ない)
        languageCode = settings.string(.languageCode) ?? "ja"
        modelID = settings.string(.modelID) ?? ModelCatalog.defaultModelID
        preferAccuracy = settings.bool(.preferAccuracy)
        useVAD = settings.bool(.useVAD)
        autoVADOff = settings.bool(.autoVADOff)
        filterHallucinations = settings.bool(.filterHallucinations)
        hideFillers = settings.bool(.hideFillers)
        autoMixedLanguage = settings.bool(.autoMixedLanguage)
        livePreview = settings.bool(.livePreview)
        initialPrompt = settings.string(.initialPrompt) ?? ""
        // LLM は、ここでは直さない (手元の GGUF が在るので、refreshLLMInstalled() が受け持つ)
        llmModelID = settings.string(.llmModelID) ?? LLMCatalog.defaultModelID
        // チャットの LLM も、ここでは直さない (消えた GGUF は refreshLLMInstalled() が「同じ」に戻す)
        chatLLMModelID = settings.string(.chatLLMModelID) ?? ""
        chatAutoApply = settings.bool(.chatAutoApply)
        chatInstructions = settings.string(.chatInstructions) ?? ""
        auditInstructions = settings.string(.auditInstructions) ?? ""
        translationInstructions = settings.string(.translationInstructions) ?? ""
        autoAudit = settings.bool(.autoAudit)
        auditContextCheck = settings.bool(.auditContextCheck)
        autoTranslate = settings.bool(.autoTranslate)
        // 保存が無い間は nil (画面の言語と同じ)。確認用の起動では、設定を読まず、日本語に決める
        chosenTranslationLanguage = settings.string(.translationLanguage)
        showBilingual = settings.bool(.showBilingual)
        showNotes = settings.bool(.showNotes)
        showOutline = settings.bool(.showOutline)
        notesWidth = settings.double(.notesWidth)
        useLedger = settings.bool(.useLedger)
        // 確認用の起動では、設定を読まず、入に決める (記憶は一時のファイルにするので、本物の記憶は使わない)
        reuseTranslationMemory = settings.bool(.reuseTranslationMemory)
        useAdapter = settings.bool(.useAdapter)
        llmStore = LLMModelStore(models: store)
        // 学習した直しの台帳と訳の記憶は、確認用の起動では読まず・書かない (利用者の本物のファイルを守る)
        if !LaunchMode.current.isSelfTest {
            ledgerFileURL = ledgerURL
            let loaded = CorrectionLedger.loadKeepingUnreadable(from: ledgerURL)
            ledger = loaded.ledger
            if let aside = loaded.setAside {
                errorMessage = L("Could not read the learned corrections file, so starting empty. The original file is kept in the same folder as “%@”.", aside.lastPathComponent)
            }
            let memoryURL = ledgerURL.deletingLastPathComponent().appendingPathComponent(TranslationMemory.fileName)
            translationMemoryURL = memoryURL
            let memory = TranslationMemory.loadKeepingUnreadable(from: memoryURL)
            translationMemory = memory.memory
            if let aside = memory.setAside {
                errorMessage = L("Could not read the translation memory file, so starting empty. The original file is kept in the same folder as “%@”.", aside.lastPathComponent)
            }
            // 育成の窓の置き場 (ModelVersions・ExamResults) も、台帳と同じ親に置く。確認用の起動では使わない
            training.use(root: ledgerURL.deletingLastPathComponent())
        }
        // 保存してあった話す言語が一覧に無かった時は、直した値を保存し直す (前と同じ動き)。
        // 初めの代入では didSet が動かないので、ここでもう一度代入する (didSet が保存する)
        if settings.savedStringIsFixed(.languageCode) { languageCode = settings.string(.languageCode) ?? "ja" }
        refreshInstalled()
        refreshLLMInstalled()
        // 確認用の起動 (--selftest-…) では保存しない (--selftest-ui-load は、確かめるときに一時フォルダを使う)
        if !LaunchMode.current.isSelfTest {
            library = LibraryWriter(store: LibraryStore(root: LibraryStore.defaultRoot()))
            // 前の起動が終わりまで行かなかった時は、読み込む前に、利用者に選ばせる (AppModel+SafeLaunch)
            startLibraryOnLaunch()
        } else if let path = LaunchMode.handCheckLibraryPath() {
            // 行の画面を、手で触って確かめる時だけ: 起動の確認 (--selftest-launch) に、一時フォルダのライブラリを
            // 環境変数で渡すと、そこを開いて、そこへ保存する (利用者の本物のライブラリは、この形では開かない)
            library = LibraryWriter(store: LibraryStore(root: URL(fileURLWithPath: path, isDirectory: true)))
            // 印も、この一時のフォルダの中に書く (確認用の起動は、窓で待たずに、環境変数の選びで進む)
            startLibraryOnLaunch()
        }
        chat.model = self
        // 仕事の在り無しを見張り始める (isBusy が読む物が、全部そろった後に)
        followWorkActivity()
    }

    private func save(_ value: Any, _ key: SettingKey) {
        // 確認用の起動 (--selftest-…) では、SettingsWriter が利用者の本物の設定に書かない
        SettingsWriter.set(value, for: key)
    }

    var selectedJob: Job? {
        jobs.first { $0.id == selectedJobID }
    }

    /// 語彙のヒント: 設定で書いたものに、学習した正しい語を足したもの (文字起こし・監査・翻訳で使う)
    var effectiveHint: String {
        AppTaskOptions.effectiveHint(initialPrompt, ledger: useLedger ? ledger : nil)
    }

    /// 作業中か (文字起こし・録音・監査・翻訳・モデルの取得や取り込み・チャットの答え・育成の窓の保存と戻す・テスト)。作業中は、ウインドウを閉じてもアプリを終了しない
    var isBusy: Bool {
        isRecording || importingLLM || importingAdapter || !downloads.isEmpty || !llmDownloads.isEmpty
            || chat.isAnswering || training.isWorking || training.isTesting
            || jobs.contains { $0.isActive || $0.isPostActive }
    }

    /// 仕事が在る間だけ、仕事中である事を macOS に知らせる (isBusy に従う)
    let workActivity = WorkActivity(host: SystemWorkActivityHost())
    /// 仕事が終わった後の、知らせを終える時刻を待つ番 (1 つだけ)
    @ObservationIgnored private var workActivityRecheck: Task<Void, Never>?

    /// isBusy を見張り、変わるたびに、知らせを合わせる。
    /// isBusy が読む値 (自分の変数・chat・training・jobs と、その 1 つ 1 つ) は、どれも @Observable なので、追える。
    /// onChange は、値が変わる前に 1 度だけ呼ばれる。次のメインの番で読み直し、見張りを掛け直す。
    private func followWorkActivity() {
        let busy = withObservationTracking {
            isBusy
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.followWorkActivity() }
        }
        applyWorkActivity(busy: busy)
    }

    /// 知らせを、仕事の在り無しに合わせる。仕事が終わった後は、少しの間 (WorkActivity.linger) 持ったままにして、
    /// その時刻に、もう一度だけ見直す。ここでは、見張りを掛け直さない (掛け直すと、見張りが 2 重になる)
    private func applyWorkActivity(busy: Bool) {
        workActivityRecheck?.cancel()
        workActivityRecheck = nil
        guard let wait = workActivity.update(busy: busy, now: ProcessInfo.processInfo.systemUptime) else { return }
        workActivityRecheck = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0.01, wait) * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.applyWorkActivity(busy: self.isBusy)
        }
    }

    /// 知らせを、今の仕事の在り無しで、もう一度合わせる (確認用: linger を変えた後に呼ぶ)
    func refreshWorkActivity() {
        applyWorkActivity(busy: isBusy)
    }

    var currentModel: WhisperModelSpec {
        ModelCatalog.spec(id: modelID) ?? ModelCatalog.all[0]
    }

    /// 訳の記憶を、このファイルで読み書きする (確認用の起動が、一時のファイルにするのに使う)。
    /// nil なら保存しない (記憶は空にする)
    func useTranslationMemory(at url: URL?) {
        translationMemoryURL = url
        translationMemory = url.map { TranslationMemory.load(from: $0) } ?? TranslationMemory()
    }

    /// 学習した直しの台帳を、このファイルで読み書きする (確認用の起動が、一時のファイルにするのに使う)。
    /// nil なら保存しない (台帳は空にする)
    func useLedgerFile(at url: URL?) {
        ledgerFileURL = url
        ledger = url.map { CorrectionLedger.load(from: $0) } ?? CorrectionLedger()
    }

    /// 確認用 (--selftest-ui-load): この場所に保存する (前の結果は読まない)
    func useLibrary(at root: URL) {
        library = LibraryWriter(store: LibraryStore(root: root))
    }

    // MARK: 知らせ

    /// 今の知らせの後ろに、段を分けて文を足し、その文に関わるファイルも、知らせと一緒に覚える
    func appendNotice(_ text: String, files: [URL]) {
        notice.append(text, files: files)
        NoticeHistory.shared.noteMessage(notice.message)
    }

    /// 知らせの窓の「Finder で見せる」: 知らせに関わるファイルを Finder で選んで見せ、知らせを閉じる。
    /// 確認用の起動の時は、Finder を開かずに、見せようとしたファイルを覚えるだけにする
    /// (人が手で確かめる時の `KIKIMIMI_SELFTEST_REAL_FINDER=1` が在る時だけ、確認用の起動でも、覚えた上で Finder を開く)
    func revealNoticeFiles() {
        let files = noticeFiles
        if LaunchMode.current.isSelfTest {
            selfTestRevealedFiles = files
            if SafeLaunchSelfTestHooks().realFinder, !files.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(files)
            }
        } else if !files.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(files)
        }
        errorMessage = nil
    }
}
