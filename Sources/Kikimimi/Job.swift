// 1 件の文字起こしジョブ (Job) と、その仕事・状態を表す小さな型。
// AppModel と画面の両方が使う。

import Foundation
import KikimimiCore
import Observation

/// 1 件の文字起こしジョブ (ファイル or 録音)
@MainActor
@Observable
final class Job: Identifiable {
    enum Status { case queued, running, done, failed, cancelled }

    /// 保存に関わる変化 (AppModel が onChange で受け取り、少し待ってから保存する)
    enum Change {
        /// 状態が変わった (文字起こしが終わったら、はじめて保存する)
        case status
        /// 文字起こし・言語・版の一覧・音声の場所・監査や翻訳の知らせが変わった (document.json)
        case document
        /// メモが変わった (notes.md)
        case notes
    }

    let id: UUID
    /// 結果の名前 (左の一覧・結果の画面の題・書き出しのファイル名)。右クリックの「名前を変える…」で変わる。変わったら保存する
    var name: String {
        didSet { if name != oldValue { onChange?(self, .document) } }
    }
    /// 左の一覧のフォルダ (無ければ nil)。変わったら保存する (版には入れない)
    var folder: String? {
        didSet { if folder != oldValue { onChange?(self, .document) } }
    }
    /// タグ (`LibraryLabels.tags` で整えた物)。変わったら保存する (版には入れない)
    var tags: [String] = [] {
        didSet { if tags != oldValue { onChange?(self, .document) } }
    }
    var url: URL?
    /// 音声ファイルの場所 (ファイルが見つからなくなっても覚えておく。保存する)
    var sourcePath: String? {
        didSet { if sourcePath != oldValue { onChange?(self, .document) } }
    }
    let createdAt: Date
    var status: Status = .queued {
        didSet { if status != oldValue { onChange?(self, .status) } }
    }
    var progress: Double = 0
    var message: String = L("Waiting")
    /// 文字起こしの結果。中身が変わったら (続きが出た・監査や翻訳が入った・直しを反映した)、保存する
    var transcript: Transcript? {
        didSet {
            // 確認用の起動が、結果への代入の回数を数える (すべて置き換えるが 1 回で済むか。ふだんは Bool を 1 つ見るだけ)
            if UILoadHooks.isActive { UILoadHooks.transcriptAssignments += 1 }
            if transcript != oldValue { onChange?(self, .document) }
            // 結果が言語の判定の記録を持っていれば、それに合わせる (終わった時・ライブラリから読んだ時)
            if let analysis = transcript?.languageAnalysis, analysis != languageAnalysis { languageAnalysis = analysis }
        }
    }
    /// 音から決めた、話している言語の記録。文字起こしの最中は、判定の段 (`.analyzedLanguage`) で入る。
    /// 終わったら `transcript.languageAnalysis` と同じ (保存は transcript の側。これは保存しない)
    var languageAnalysis: LanguageAnalysis?
    /// 「設定の言語と違う言語のようです」の知らせを閉じた (この起動のあいだだけ。保存しない)
    var languageMismatchNoticeDismissed = false
    var error: String?
    let isRecording: Bool
    let cancelFlag = CancelFlag()
    /// 録音した音声 (ファイルから読み直さずに使う)
    @ObservationIgnored var samples: [Float]?
    /// 文字起こしの言語 (nil なら、始めるときの設定)。始めたら、使った言語が入る
    var languageCode: String? {
        didSet { if languageCode != oldValue { onChange?(self, .document) } }
    }
    /// 「日本語＋英語でやり直す」の案内を閉じた
    var mixedSuggestionDismissed = false
    /// 日本語と英語が混ざっていたので、自動で「日本語＋英語」に切り替えた。切り替える前の言語 (設定の言語) が入る
    var autoMixedFrom: String? {
        didSet { if autoMixedFrom != oldValue { onChange?(self, .document) } }
    }
    /// 「自動で日本語＋英語にしました」の案内を閉じた
    var autoMixedNoticeDismissed = false
    /// 自動で「日本語＋英語」に切り替えない (案内の「〜だけでやり直す」で作ったジョブ)
    var allowsAutoMixed = true
    /// このジョブだけの、無音を飛ばす (VAD) の指定 (「やり直す」で作ったジョブ。保存しない)。
    /// nil = 設定に従う。true = VAD を使う (自動で VAD なしでやり直さない)。false = VAD を使わない
    var vadOverride: Bool?
    /// 音が続いているのに文字が少なかったので、自動で無音を飛ばさずに (VAD なしで) 文字起こしし直した結果を使っている
    var vadSkippedAutomatically = false {
        didSet { if vadSkippedAutomatically != oldValue { onChange?(self, .document) } }
    }
    /// 「無音を飛ばさずに文字起こししました」の案内を閉じた
    var vadSkippedNoticeDismissed = false
    /// 話し声が在るのに文字にならなかった所 (知らせる時だけ在る。文字起こしが終わった時に入る)。変わったら保存する (版には入れない)
    var untranscribedSpeech: UntranscribedSpeech.Record? {
        didSet { if untranscribedSpeech != oldValue { onChange?(self, .document) } }
    }
    /// 上の知らせを閉じた。保存する (ライブラリから読んだ時も、閉じたままにする)
    var untranscribedNoticeDismissed = false {
        didSet { if untranscribedNoticeDismissed != oldValue { onChange?(self, .document) } }
    }
    /// 「設定の訳す先と違う言語に訳してあります」の案内を閉じた (この起動のあいだだけ。保存しない)
    var translationLanguageNoticeDismissed = false

    // 文字起こしのあとの監査・翻訳
    /// これから行う監査・翻訳
    var postQueue: [PostTask] = []
    /// いま行っている監査・翻訳
    var postState: PostState = .idle
    /// 監査・翻訳のお知らせ (失敗・一部だけ訳せなかった など)。変わったら、結果と一緒に保存する
    /// (「一時停止しています」の知らせは保存しない。AppModel.snapshot を見る)
    var postNote: String? {
        didSet {
            postNoteIsPause = false
            if postNote != oldValue { onChange?(self, .document) }
        }
    }
    /// postNote が「録音のあいだ一時停止しています」の知らせ (文ではなく、この印で見分ける)
    @ObservationIgnored var postNoteIsPause = false
    /// 要約とチャプター (LLM で作る。保存する。版には入れない)。変わったら、結果と一緒に保存する。
    /// これを見るのは要約の欄 (OutlinePane) と、書き出し・コピーだけにする (結果の画面や一覧が見ると、
    /// 要約が出来るたびに、数千行の一覧まで作り直すことになる)
    var outline: Outline? {
        didSet {
            if outline != oldValue { onChange?(self, .document) }
            let has = outline != nil
            if hasOutline != has { hasOutline = has }
        }
    }
    /// 要約が在る (在るかどうかが変わったときだけ変わる。書き出しのメニューが見る)
    private(set) var hasOutline = false
    /// 文字起こしへの質問と答え (古い順。30 まで。保存する。版には入れない)。変わったら、結果と一緒に保存する。
    /// これを見るのは質問の欄 (AskPane) と、書き出し・コピーだけにする (要約と同じ訳)
    var answers: [TranscriptAnswer] = [] {
        didSet {
            if answers != oldValue { onChange?(self, .document) }
            let has = !answers.isEmpty
            if hasAnswers != has { hasAnswers = has }
        }
    }
    /// 答えが在る (在るかどうかが変わったときだけ変わる。書き出しのメニューが見る)
    private(set) var hasAnswers = false
    /// 議事録 (LLM で作る。保存する。版には入れない)。変わったら、結果と一緒に保存する。
    /// これを見るのは議事録の欄 (MinutesPane) と、書き出し・コピーだけにする (要約と同じ訳)
    var minutes: Minutes? {
        didSet {
            if minutes != oldValue { onChange?(self, .document) }
            let has = minutes != nil
            if hasMinutes != has { hasMinutes = has }
        }
    }
    /// 議事録が在る (在るかどうかが変わったときだけ変わる。書き出しのメニューが見る)
    private(set) var hasMinutes = false
    /// 次に作る議事録の型 (議事録の欄の型の選び。保存しない。仕事を始める時に読む)
    var minutesTemplate: MinutesTemplate = .meeting
    /// 次に話者を分ける時の話者の数 (nil = 自動。保存しない。仕事を始める時に読む)
    @ObservationIgnored var speakerCountRequest: Int?
    /// 行の「訳」で頼まれた文の区間 (頼まれた順。訳し終えるまで残る。行ではこの区間に待ちの印を出す)
    var lineQueue: [UUID] = []
    /// 行の「訳」で頼まれた区間のうち、訳のある文を訳し直すもの (右クリックの「この文を訳し直す」)
    var lineRedo: Set<UUID> = []
    /// 結果の画面の「訳す先」で、この結果だけに選んだ訳す先の言語 (保存しない。nil なら設定の言語)。
    /// 訳が無い間だけ効く (訳が出来ると、訳した言語が Transcript.translationLanguage に残り、そちらを見る)。
    /// 見る順は `AppModel.translationTarget(for:in:)`。画面が、選び直した時に描き直すよう、見張る項目にしてある
    var chosenTranslationTarget: String?
    /// 行の「訳」で待っている文を訳す言語 (最初の文を頼んだ時に決める。待ちに文が在る間は 1 つ。待ちが空になると nil)
    @ObservationIgnored var lineTarget: String?
    /// 「この文を訳し直す」を押した時に写した、その文の直した訳の覚え (訳し直した訳が届いた時だけ捨てる)
    @ObservationIgnored var lineRedoEdited: [TranslationNote] = []
    /// 行の「訳」を押したので、対訳の設定がオフでもこのジョブは対訳で表示する (設定には残さない。「対訳」を外すと消える)
    var showsLineTranslations = false
    @ObservationIgnored var postCancel = CancelFlag()
    /// 録音のために一時停止した (メモリの少ない Mac)。録音を止めると再開する
    @ObservationIgnored var pausedForRecording = false

    // 保存 (ライブラリ)
    /// メモ (notes.md に保存する)。これを見るのはメモの欄だけにする (一覧の行は見ない)
    var notes: String = "" {
        didSet {
            guard notes != oldValue else { return }
            notesRevision += 1
            let has = !notes.isEmpty
            if hasNotes != has { hasNotes = has }
            if notesSaved { notesSaved = false }
            onChange?(self, .notes)
        }
    }
    /// メモが空でない (空かどうかが変わったときだけ変わる。サイドバーの行と書き出しのメニューが見る)
    private(set) var hasNotes = false
    /// いまのメモを書き終えた (メモの欄の「保存しました」)
    var notesSaved = false
    /// メモを変えた回数 (書き終えたメモが、いまのメモと同じかを見分ける)
    @ObservationIgnored private(set) var notesRevision = 0
    /// 版の一覧 (新しい順)
    var versions: [VersionInfo] = [] {
        didSet { if versions != oldValue { onChange?(self, .document) } }
    }
    /// ライブラリに入れた (保存した・保存を頼んだ)。版と履歴は、このときだけ使える
    var inLibrary = false
    /// 版の保存・戻す・消すの最中
    var versionBusy = false
    /// 訳し直しを頼んで、まだ翻訳の仕事を並べていない (版を残している) 間。保存しない。
    /// チャットの札の「中止」は、これを下ろすだけ (訳し直しは、版を残した後にこれを見て、下りていれば何も変えずに終わる)
    var pendingRetranslate = false
    /// 保存できなかったことを、もう知らせた (書き直すたびには知らせない)
    @ObservationIgnored var saveErrorReported = false
    /// document.json を書き終えた (まだなら、メモだけでなく全体を書く。はじめの保存が失敗したときも、メモの保存で書き直す)
    @ObservationIgnored var documentOnDisk = false
    /// 保存に関わる変化の受け口 (AppModel.adopt が入れる。一覧から外すと外す)
    @ObservationIgnored var onChange: (@MainActor (Job, Change) -> Void)?

    init(id: UUID = UUID(), name: String, url: URL?, isRecording: Bool = false, samples: [Float]? = nil,
         createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.url = url
        self.sourcePath = url?.path
        self.createdAt = createdAt
        self.isRecording = isRecording
        self.samples = samples
    }

    var isActive: Bool { status == .queued || status == .running }
    /// 監査・翻訳が待っている / 動いている
    var isPostActive: Bool { !postQueue.isEmpty || postState != .idle }
}

/// 訳を直す画面で直している行 (結果のジョブと、その行の区間。区間は、行のどの区間でもよい)
struct TranslationEditRequest: Equatable {
    let jobID: UUID
    let segmentID: UUID
}

/// 行を直す画面で直している行 (結果のジョブと、行が持つ区間の全部。開いた時の並びの順)
struct LineEditRequest: Equatable {
    let jobID: UUID
    let segmentIDs: [UUID]
}

/// 文字起こしのあとに行う仕事
enum PostTask: Equatable {
    case audit
    case translate
    /// 行の「訳」で頼まれた文だけを訳す (頼まれた文は Job.lineQueue。1 つの仕事で、待っている文をまとめて順に訳す)
    case translateLines
    /// 要約とチャプターを作る (手で押した時だけ)
    case summarize
    /// 議事録を作る (型は Job.minutesTemplate)
    case minutes
    /// 話者を分ける (LLM は使わない。別のプロセスの作業役。話者の数は Job.speakerCountRequest)
    case speakers

    /// この仕事に渡す追加学習の差分の種類 (監査は監査用、翻訳は翻訳用)。要約には差分を使わない (nil)
    var adapterKind: AdapterKind? {
        switch self {
        case .audit: return .audit
        case .translate, .translateLines: return .translation
        case .summarize, .minutes, .speakers: return nil
        }
    }
}

enum PostState: Equatable {
    case idle
    case running(PostTask, message: String, progress: Double?)
}

enum ModelAvailability: Equatable {
    case installed
    case notInstalled
    case downloading(Double)
}

/// 設定のウインドウの項目 (左の列の並び)。`llm` は「監査・翻訳」(チャットの `[[open settings=llm]]` の行き先)、
/// `memory` は役目ごとのメモリ (システム・プロンプトに足す文) の欄、`dictionary` は学習した直し・覚えた訳・訳語
enum SettingsTab: Hashable, CaseIterable {
    case general
    case transcription
    case llm
    case chat
    case memory
    case dictionary
    case models
}

/// スレッドをまたいで最新の値を受け渡す入れ物
final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value?

    var value: Value? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

extension PostState {
    /// 動いている仕事 (なければ nil)
    var task: PostTask? {
        if case .running(let task, _, _) = self { return task }
        return nil
    }
}
