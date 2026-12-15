// 画面の重さの確認から、結果の一覧を動かすための口。

import Foundation
import KikimimiCore

/// 画面の重さの確認から、結果の一覧を動かすための口。確認のあいだだけ、一覧 (TranscriptListView) が現れたときに入れる
/// (ScrollViewProxy と ListFollow は一覧の中にしか無い)。ふだんの起動では、どれも nil のまま。
/// 一覧はジョブごとに作り直すので、ジョブを選ぶと、新しい一覧の register と古い一覧の unregister が、どちらが先にも来る:
/// register はいつも入れ替え (あとから現れた一覧のものになる)、unregister は、入れた一覧のものが残っているときだけ外す
@MainActor
enum UILoadHooks {
    /// 行のどちらの端に合わせて動かすか
    enum Edge {
        case top
        case bottom
    }

    /// 確認の最中か (一覧は、このときだけ下の口を入れる)
    static var isActive = false
    /// 本物の LLM で通す確認 (UILoadRealChatCheck) の間だけ、チャットの LLM にする gguf (読むだけ。設定には書かない)。
    /// 入っている間は、チャットの先読みも、ふだんと同じに走る
    static var realChatModel: URL?
    /// 一覧を、その行 (行の id) が上の端か下の端に来るように動かす
    static var scrollList: (@MainActor (UUID, Edge) -> Void)?
    /// 一覧の終わりを追いかけるか (ListFollow.isOn) を変える
    static var setFollowing: (@MainActor (Bool) -> Void)?
    /// 一覧の終わりを追いかけているか
    static var isFollowing: (@MainActor () -> Bool)?
    /// 一覧が、終わりへ小刻みに追いついている最中か (ListFollow.isCatchingUp)
    static var isCatchingUp: (@MainActor () -> Bool)?
    /// 小刻みに追いつくのを始めた回数と、そのために動かした (proxy.scrollTo) 回数 (確認の最中だけ数える。
    /// 小刻みの 1 回ずつも scrollToCalls に入る)
    static var catchUpsStarted = 0
    static var catchUpSteps = 0

    /// ListFollow が呼ぶ: 小刻みに追いつくのを始めた
    static func catchUpStarted() {
        if isActive { catchUpsStarted += 1 }
    }

    /// ListFollow が呼ぶ: 小刻みに 1 回動かした
    static func catchUpStepped() {
        if isActive { catchUpSteps += 1 }
    }
    /// 一覧が作った行の数 (PlayableRow を作った回数。確認の最中だけ数える)。一覧が終わりへ飛ぶと、
    /// LazyVStack はすべての行を作る (1 つ 0.1 ms ほど) ので、数千にもなる。重さは次の rowBodies で見る
    static var rowsBuilt = 0
    /// 一覧が body を動かした行の数 (PlayableRow.body の回数。確認の最中だけ数える)。本当に並べた行で、手間はこちら
    static var rowBodies = 0
    /// 一覧そのもの (TranscriptListView) の body が動いた回数 (確認の最中だけ数える)。一覧の body が再生位置・メモ・
    /// 練習を見ていると、それが変わるたびに増える (行は作り直されないので、上の 2 つでは分からない)
    static var listBodies = 0

    /// 行を直す画面・訳を直す画面の、入力を断った時の 1 行 (欄の下) が、いま出ている数 (確認の最中だけ数える。
    /// 1 行が現れた時に 1 つ増え、消えた時に 1 つ減る)
    static var fieldRefusalNotices = 0

    /// 入力を断った時の 1 行が呼ぶ: 現れた (shown が true)・消えた
    static func fieldRefusalNotice(shown: Bool) {
        if isActive { fieldRefusalNotices += shown ? 1 : -1 }
    }

    /// 一覧の body が呼ぶ: 確認の最中なら listBodies を 1 つ増やす (ふだんは Bool を 1 つ見るだけ)
    static func listBodyRan() {
        if isActive { listBodies += 1 }
    }
    /// マウスが一覧の行に載った・行から出た回数 (PlayableRow.onHover の回数。確認の最中だけ数える)。
    /// 行は、マウスが載ると色を変え、body がまた動く。本物のマウスが一覧の上に在ると、一覧が動くたびに増える
    static var rowHoverChanges = 0
    /// CurrentLineTracker が、行が増えた時に一覧の終わりへ動かした (proxy.scrollTo) 回数と、呼び出しが戻るまでの
    /// 時間の合計・いちばん長い 1 回 (uptime のナノ秒。確認の最中だけ数える)
    static var scrollToCalls = 0
    static var scrollToNanos: UInt64 = 0
    static var scrollToLongestNanos: UInt64 = 0
    /// AppModel.applyLive (まとめた区間を足して job.transcript に書き戻す) の回数と、時間の合計・最後の 1 回
    /// (uptime のナノ秒。確認の最中だけ数える)
    static var applyCalls = 0
    static var applyNanos: UInt64 = 0
    static var lastApplyNanos: UInt64 = 0
    /// 一覧に出ている行の id (PlayableRow の onAppear で足し、onDisappear で除く。確認の最中だけ数える)。
    /// LazyVStack は、見える行と、その前後の少しを作るので、「見えている所のあたりの行」になる
    static var shownRows: Set<UUID> = []
    /// 横断検索の当たりで、一覧が最後に跳んだ行の id (確認の最中だけ入れる)
    static var lastListJump: UUID?
    /// 一覧が跳ぶ先へ動かした (scrollTo) 回数 (確認の最中だけ数える。跳ぶ前に 0 にして、着くまでの回数を見る)
    static var listJumpTries = 0
    /// そのあいだに待った描き直しの回数 (確認の最中だけ数える)
    static var listJumpTurns = 0

    /// 跳ぶ先の行を、確認の口 (shownRows) と、一覧の ListJumpArrival が、はじめて見た描き直しの番号 (確認の最中だけ入れる。
    /// 2 つが食い違えば、着いたかの知らせ方がおかしい)
    static var listJumpHookSawAt: Int?
    static var listJumpArrivalSawAt: Int?

    /// 一覧が、跳ぶ先へ動かしたあと、描き直しを 1 回待った (CurrentLineTracker から)
    static func listJumpWaited(arrived: Bool, target: UUID) {
        guard isActive else { return }
        listJumpTurns += 1
        if listJumpHookSawAt == nil, shownRows.contains(target) { listJumpHookSawAt = listJumpTurns }
        if listJumpArrivalSawAt == nil, arrived { listJumpArrivalSawAt = listJumpTurns }
    }

    /// 一覧が、跳ぶ先へ 1 回動かした (CurrentLineTracker から)
    static func listJumpTried() {
        if isActive { listJumpTries += 1 }
    }

    /// 結果の画面の、一覧の欄の幅と、右の欄 (メモ・要約) の幅 (pt。確認の最中だけ入れる。右の欄が無い時は 0)
    static var listColumnWidth = 0.0
    /// 一覧の欄の高さ (pt) と、一覧の欄の大きさ (幅か高さ) が変わった回数 (確認の最中だけ。行の body が動いた訳を見る)
    static var listColumnHeight = 0.0
    static var listColumnResizes = 0
    /// 結果の画面の操作の列 (検索・チェック・ボタン・理由の 1 行) の高さ (pt) と、高さが変わった回数 (確認の最中だけ)
    static var controlsHeight = 0.0
    static var controlsResizes = 0
    /// 結果の画面の「〇〇に翻訳」のボタンと、その下の理由の 1 行を、最後に描いた時の様子 (確認の最中だけ入れる)。
    /// SwiftUI のボタンは、NSButton の題が空なので、字と押せるかは、ここで見る
    static var translateControls: TranslateControlsSeen?
    /// ツールバーのモデルのピッカーを、最後に描いた時の字 (確認の最中だけ入れる。MODELS CHECK が見る)
    static var modelBar: ModelBarSeen?
    /// チャットの窓の、チャットの LLM のピッカーの、最後に描いた時の字 (確認の最中だけ入れる)
    static var chatLLMMenuName: String?
    /// 「話している言語が設定と違うようです」の知らせを、最後に描いた時の字 (確認の最中だけ入れる。消えたら nil。
    /// LANGUAGE CHECK が見る。SwiftUI の字は窓から読めないので、ここで見る)
    static var spokenLanguageNotice: SpokenLanguageNoticeSeen?
    /// 「話し声が在るのに、文字にならなかった所」の知らせを、最後に描いた時の字 (確認の最中だけ入れる。消えたら nil。
    /// UNTRANSCRIBED CHECK が見る)
    static var untranscribedNotice: UntranscribedNoticeSeen?
    /// 「英語が多い」の案内 (MixedLanguageSuggestion) を、最後に描いた結果の ID (確認の最中だけ入れる。消えたら nil。
    /// UNTRANSCRIBED CHECK が見る)
    static var mixedSuggestionJobID: UUID?
    /// 言語の詳しい表示 (ポップオーバー) を、最後に描いた時の中身 (確認の最中だけ入れる。LANGUAGE CHECK が見る)
    static var languageDetails: LanguageDetailsSeen?
    /// 結果の画面の (i) のボタンが入れる口: ポップオーバーを出す (true)・閉じる (false)。
    /// 本物のボタンを押せなかった時に、LANGUAGE CHECK が使う
    static var setLanguageDetailsShown: (@MainActor (Bool) -> Void)?

    // MARK: 設定の窓 (SETTINGS CHECK が見る。どれも確認の最中だけ入れる)

    /// 解説の「?」(ExplainButton) が入れる口: 題 → 小さな窓を出す (true)・閉じる (false)
    static var setExplainShown: [String: @MainActor (Bool) -> Void] = [:]
    /// 解説の小さな窓を描いた時の文 (題 → 文)
    static var explainSeen: [String: String] = [:]
    /// 「メモリ」の解説の箱を開け閉めする口 (MemorySettingsForm から)
    static var setMemoryGuideShown: (@MainActor (Bool) -> Void)?
    /// 「メモリ」の解説の箱が出ているか
    static var memoryGuideShown = false
    /// 「アプリのシステム・プロンプト (読むだけ)」を開け閉めする口 (役目の名前 → 口)
    static var setBuiltInShown: [String: @MainActor (Bool) -> Void] = [:]
    /// 「アプリのシステム・プロンプト (読むだけ)」に描いた文 (役目の名前 → 文)
    static var builtInSeen: [String: String] = [:]
    /// 「メモリ」の欄で、上限を超える入力を断った知らせが出ている役目 (役目の名前)
    static var memoryRefusals: Set<String> = []
    /// アプリのシステム・プロンプトの文を作った回数 (役目ごと。閉じている間に作らない事を見る)
    static var builtInBuilds: [String: Int] = [:]
    /// 設定の左の列で、2 行に入り切らずに切れた項目の名前
    static var settingsSidebarClipped: Set<String> = []
    /// 設定の左の列で、測った名前 (測られていない時に「切れていない」と取り違えないため)
    static var settingsSidebarMeasured: Set<String> = []

    // MARK: 窓「育成」(TRAINING CHECK が見る。どれも確認の最中だけ入れる)

    /// 「概要」の解説の箱を開け閉めする口 (TrainingOverviewPane から)
    static var setTrainingGuideShown: (@MainActor (Bool) -> Void)?
    /// 「概要」の解説の箱が出ているか
    static var trainingGuideShown = false
    /// 「概要」の部品の行に出した値 (行の名前 → 値の行)
    static var trainingPartsSeen: [String: [String]] = [:]
    /// 「履歴」の一覧で選ぶ口 (版の id)
    static var setTrainingSelection: (@MainActor (String?) -> Void)?
    /// 「履歴」の「今との違い」に出した行
    static var trainingDiffSeen: [String]?
    /// 「履歴」の、戻せない理由の 1 行 (出していなければ nil)
    static var trainingBlockedSeen: String?
    /// 戻す確かめの紙に出した行 (変わる所と、当てられない物。紙が無ければ nil)
    static var trainingConfirmSeen: [String]?
    /// 窓の中の知らせに出した文
    static var trainingNoticeSeen: String?
    /// 「育成」の窓で出ている紙の名前 (save・restore・rename。紙の中身が出た時に入れ、消えた時に nil)
    static var trainingSheetShown: String?
    /// 「テスト」の進み具合に出した、済んだ問題の数 (出るたびに足す)
    static var trainingProgressSeen: [Int] = []
    /// 「テスト」の結果に出した、役目ごとの判定 ("audit: 悪くなった" の形。結果を読み終えた時に入れる)
    static var trainingResultSeen: [String]?
    /// 「テスト」の「前と違った行」を開いている役目
    static var trainingLinesShown: Set<String> = []
    /// 「テスト」の「前と違った行」を開け閉めする口 (役目の名前 → 口)
    static var setTrainingLinesShown: [String: @MainActor (Bool) -> Void] = [:]
    /// 「テスト」の結果の判定の札が描いた文 (役目の名前 → 札の文。札の部品が、描く時に入れる)。
    /// 確認は、まず読み上げの木から札の枠の中の文を読み、読めない時だけ、これを使う (どちらで読んだかを出力に書く)
    static var trainingBadgeDrawn: [String: String] = [:]

    /// 左の列の項目の名前を測った (SettingsSidebarName から)
    static func settingsSidebarName(_ name: String, clipped: Bool) {
        guard isActive else { return }
        settingsSidebarMeasured.insert(name)
        if clipped { settingsSidebarClipped.insert(name) } else { settingsSidebarClipped.remove(name) }
    }

    /// ツールバーのモデルのピッカーを描いた (ModelBar から)
    static func modelBarShown(_ seen: ModelBarSeen) {
        if isActive { modelBar = seen }
    }

    /// チャットの LLM のピッカーを描いた (ChatLLMMenu から)
    static func chatLLMMenuShown(_ name: String) {
        if isActive { chatLLMMenuName = name }
    }
    static var sidePaneWidth = 0.0

    /// 結果 (Job.transcript) に代入した回数 (どの結果でも。確認の最中だけ数える。すべて置き換えるが 1 回で済むかを見る)
    static var transcriptAssignments = 0

    /// 要約の「コピー」で、確認用の起動の時にクリップボードの代わりに残した文 (利用者のクリップボードには書かない)
    static var lastCopiedOutline: String?

    /// 質問の答えの「コピー」で、確認用の起動の時にクリップボードの代わりに残した文 (利用者のクリップボードには書かない)
    static var lastCopiedAnswer: String?

    /// 質問の答えの書き出しで、確認用の起動の時に保存の窓を出さずに書く先 (nil なら、ふつうに保存の窓を出す)
    static var answersExportURL: URL?

    /// チャットの動作の書き出しで、確認用の起動の時に保存の窓を出さずに呼ぶ口 (結果の id・形・中身。書いた事にするなら true)
    static var chatExport: ((UUID, ExportFormat, ExportContent) -> Bool)?

    /// モデルを取る共通の入口 (`downloadModel(id:)`) で、確認用の起動の時に本物の通信の代わりに呼ぶ口 (モデルの id)
    static var chatFakeDownload: ((String) -> Void)?

    /// モデルの置き場の空き (バイト) を、確認用の起動の時に決めた数にする口
    static var chatFreeDiskBytes: (() -> Int64)?

    /// 質問の確認の絵 38 の出力の行 (撮った所から、確認の出力へ渡す)
    static var askShotLine: String?

    /// 議事録の「コピー」で、確認用の起動の時にクリップボードの代わりに残した文 (利用者のクリップボードには書かない)
    static var lastCopiedMinutes: String?

    /// 議事録の書き出し (.md・.docx) で、確認用の起動の時に保存の窓を出さずに書く先の置き場 (nil なら、ふつうに保存の窓を出す)
    static var minutesExportDirectory: URL?

    /// 行が現れた・消えた (PlayableRow から)
    static func rowShown(_ id: UUID, _ shown: Bool) {
        guard isActive else { return }
        if shown { shownRows.insert(id) } else { shownRows.remove(id) }
    }

    /// 一覧が、横断検索の当たりの行へ跳んだ (CurrentLineTracker から)
    static func listJumped(to id: UUID) {
        if isActive { lastListJump = id }
    }

    /// いまの口を入れた一覧 (その一覧の ListFollow)
    private static var owner: ObjectIdentifier?

    /// 現れた一覧が、口を入れる (前の一覧のものは入れ替える)
    static func register(owner: ObjectIdentifier,
                         scrollList: @escaping @MainActor (UUID, Edge) -> Void,
                         setFollowing: @escaping @MainActor (Bool) -> Void,
                         isFollowing: @escaping @MainActor () -> Bool,
                         isCatchingUp: @escaping @MainActor () -> Bool) {
        self.owner = owner
        self.scrollList = scrollList
        self.setFollowing = setFollowing
        self.isFollowing = isFollowing
        self.isCatchingUp = isCatchingUp
    }

    /// 測る口の始め: 確認の最中なら、いまの時刻 (uptime のナノ秒)。ふだんの起動では 0 (時刻を取らない)
    static func timingStart() -> UInt64 {
        isActive ? DispatchTime.now().uptimeNanoseconds : 0
    }

    /// CurrentLineTracker の scrollTo が戻った。started は timingStart() の値 (0 なら何もしない)
    static func scrollToEnded(_ started: UInt64) {
        guard started > 0 else { return }
        let took = DispatchTime.now().uptimeNanoseconds &- started
        scrollToCalls += 1
        scrollToNanos &+= took
        scrollToLongestNanos = max(scrollToLongestNanos, took)
    }

    /// AppModel.applyLive が、足して書き戻し終えた。started は timingStart() の値 (0 なら何もしない)
    static func applyEnded(_ started: UInt64) {
        guard started > 0 else { return }
        let took = DispatchTime.now().uptimeNanoseconds &- started
        applyCalls += 1
        applyNanos &+= took
        lastApplyNanos = took
    }

    /// 消えた一覧が、口を外す。ほかの一覧 (あとから現れた、新しいジョブの一覧) が入れたものは外さない
    static func unregister(owner: ObjectIdentifier) {
        guard self.owner == owner else { return }
        self.owner = nil
        scrollList = nil
        setFollowing = nil
        isFollowing = nil
        isCatchingUp = nil
    }
}

/// 結果の画面の「〇〇に翻訳」のボタンの、描いた時の様子 (確認用)
struct TranslateControlsSeen: Equatable {
    /// どの結果か
    let jobID: UUID
    /// ボタンの字
    let title: String
    /// 押せるか
    let enabled: Bool
    /// ボタンの列の下の、訳す所が無い理由の 1 行 (出していなければ nil)
    let reason: String?
    /// 「訳す先」のメニューの題 (印だけの並べ方では、ボタンに字が出ないので、確認は、この値で題を見る)
    let menuTitle: String
}

/// 「話している言語が設定と違うようです」の知らせの、描いた時の様子 (確認用)
struct SpokenLanguageNoticeSeen: Equatable {
    /// どの結果か
    let jobID: UUID
    /// 上の太い文
    let title: String
    /// 下の小さい文
    let detail: String
    /// ボタンの字 (出していなければ nil)
    let button: String?
}

/// 「話し声が在るのに、文字にならなかった所」の知らせの、描いた時の様子 (確認用)
struct UntranscribedNoticeSeen: Equatable {
    /// どの結果か
    let jobID: UUID
    /// 上の太い文
    let title: String
    /// 下の小さい文
    let detail: String
    /// 「日本語＋英語」でやり直す勧めの文 (出していなければ nil)
    let hint: String?
    /// 「その時刻へ」のメニューの項目の字 (時刻の順。「ほか N か所」の項目も入れる)
    let menuItems: [String]
    /// 「日本語＋英語でやり直す」のボタンを出したか
    let showsRetry: Bool
}

/// 言語の詳しい表示の、描いた時の中身 (確認用)
struct LanguageDetailsSeen: Equatable {
    /// 1 行目 (決め方)
    let headline: String
    /// 設定の行
    let setting: String
    /// 点の表の行の数
    let scoreRows: Int
    /// 窓の表の行の数 (出した分)
    let windowRows: Int
    /// 「ほか N 個」の行 (出していなければ nil)
    let more: String?
    /// 終わりの 1 行 (モデルの名前と時間。出していなければ nil)
    let footer: String?
}

/// ツールバーのモデルのピッカーを描いた時の様子 (確認用)
struct ModelBarSeen: Equatable {
    /// 文字起こしのピッカーの字
    let transcription: String
    /// 監査・翻訳の LLM のピッカーの字
    let llm: String
    /// 役目の名前を出したか (狭い時は出さない)
    let showsRoles: Bool
    /// LLM のピッカーを押せるか
    let llmEnabled: Bool
}
