import Foundation

/// 保存した結果 1 件 (ライブラリの 1 フォルダ)。
///
/// `document.json` に書く。メモ (`notes`) だけは `notes.md` に別に書くので、JSON には入れない。
public struct SavedDocument: Codable, Hashable, Identifiable, Sendable {
    /// いまの書き方の番号
    public static let currentFormatVersion = 1
    /// 読み込む時の、知らせ (`postNote`) の文字数の上限。これより長い分は、読み込みで切る
    /// (とても長い知らせを書いたファイルで、画面が止まらないように)
    public static let maxPostNoteLength = 2_000

    public var formatVersion: Int
    public var id: UUID
    public var title: String
    /// 音声ファイルの場所 (ファイルが動いても、消えても、覚えておく)
    public var sourcePath: String?
    /// マイクで録音したものか
    public var isRecording: Bool
    public var createdAt: Date
    public var updatedAt: Date
    /// 文字起こしのときに選んだ言語 (自動なら nil)
    public var languageCode: String?
    /// 「日本語＋英語」に自動で切り替えたとき、もとの言語
    public var autoMixedFrom: String?
    /// 音が続いているのに文字が少なかったので、自動で無音を飛ばさずに (VAD なしで) 文字起こしし直した結果。
    /// 古いファイル (この項目が無い) は false として読む。true の時だけ書く
    public var vadSkippedAutomatically: Bool
    public var transcript: Transcript
    /// 版の一覧 (新しい順)
    public var versions: [VersionInfo]
    /// メモ。`notes.md` に書く (JSON には入れない)
    public var notes: String
    /// 監査・翻訳の後の知らせ (例: 「N か所で読めなかった」「翻訳できませんでした」)。
    /// 出した時の画面の言語のまま。無い時は nil (項目ごと書かない。古いファイルも nil と読む)。版には入れない
    public var postNote: String?
    /// 要約とチャプター (`Outliner`)。無い時は nil (項目ごと書かない。古いファイルも nil と読む)。版には入れない。
    /// 読む時は、長さの上限で切る (`Outline.clipped()`)。読めない形の時は、無いのと同じにする (文書の全体は読む)
    public var outline: Outline?
    /// 左の一覧のフォルダ (`LibraryLabels.folder` で整えた物)。無い時は nil (項目ごと書かない。古いファイルも nil と読む)。
    /// 版には入れない。読む時に整え、読めない形の時は、無いのと同じにする (文書の全体は読む)
    public var folder: String?
    /// タグ (`LibraryLabels.tags` で整えた物)。無い時は nil (空の時も書かない)。版には入れない。
    /// 読む時に整え、読めない形の時は、無いのと同じにする
    public var tags: [String]?
    /// 文字起こしへの質問と答え (`TranscriptQA`。古い順)。無い時は nil (空の時も書かない。古いファイルも nil と読む)。版には入れない。
    /// 読む時は、読めない答えを 1 つずつ捨て、長さ・数の上限で切る (`TranscriptAnswer.clipped(_:)`)
    public var answers: [TranscriptAnswer]?
    /// 議事録 (`MinutesMaker`)。無い時は nil (項目ごと書かない。古いファイルも nil と読む)。版には入れない。
    /// 読む時は、長さ・数の上限で切る (`Minutes.clipped()`。型に無い区切りは捨てる)。読めない形 (知らない型など) の時は、無いのと同じにする
    public var minutes: Minutes?
    /// 話し声が在るのに文字にならなかった所 (`UntranscribedSpeech.Record`。知らせる時だけ在る)。
    /// 無い時は nil (項目ごと書かない。古いファイルも nil と読む)。版には入れない。読めない形の時は、無いのと同じにする (文書の全体は読む)
    public var untranscribedSpeech: UntranscribedSpeech.Record?
    /// 上の知らせを、利用者が閉じたか。true の時だけ書く。古いファイル (この項目が無い) は false として読む
    public var untranscribedNoticeDismissed: Bool

    public init(formatVersion: Int = SavedDocument.currentFormatVersion, id: UUID = UUID(), title: String,
                sourcePath: String? = nil, isRecording: Bool = false, createdAt: Date = Date(),
                updatedAt: Date? = nil, languageCode: String? = nil, autoMixedFrom: String? = nil,
                vadSkippedAutomatically: Bool = false,
                transcript: Transcript, versions: [VersionInfo] = [], notes: String = "",
                postNote: String? = nil, outline: Outline? = nil, folder: String? = nil, tags: [String]? = nil,
                answers: [TranscriptAnswer]? = nil, minutes: Minutes? = nil,
                untranscribedSpeech: UntranscribedSpeech.Record? = nil, untranscribedNoticeDismissed: Bool = false) {
        self.formatVersion = formatVersion
        self.id = id
        self.title = title
        self.sourcePath = sourcePath
        self.isRecording = isRecording
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.languageCode = languageCode
        self.autoMixedFrom = autoMixedFrom
        self.vadSkippedAutomatically = vadSkippedAutomatically
        self.transcript = transcript
        self.versions = versions
        self.notes = notes
        self.postNote = postNote
        self.outline = outline
        self.folder = folder
        self.tags = tags
        self.answers = answers
        self.minutes = minutes
        self.untranscribedSpeech = untranscribedSpeech
        self.untranscribedNoticeDismissed = untranscribedNoticeDismissed
    }

    private enum CodingKeys: String, CodingKey {
        case formatVersion, id, title, sourcePath, isRecording, createdAt, updatedAt
        case languageCode, autoMixedFrom, vadSkippedAutomatically, transcript, versions, postNote, outline
        case folder, tags, answers, minutes
        case untranscribedSpeech, untranscribedNoticeDismissed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // 無い項目は、ふつうの値にする (古い・新しい版のアプリが書いたファイルも読めるように)
        formatVersion = try c.decodeIfPresent(Int.self, forKey: .formatVersion) ?? SavedDocument.currentFormatVersion
        id = try c.decode(UUID.self, forKey: .id)
        transcript = try c.decode(Transcript.self, forKey: .transcript)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? transcript.sourceName
        sourcePath = try c.decodeIfPresent(String.self, forKey: .sourcePath)
        isRecording = try c.decodeIfPresent(Bool.self, forKey: .isRecording) ?? false
        let created = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        let updated = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        createdAt = created ?? updated ?? Date(timeIntervalSince1970: 0)
        updatedAt = updated ?? createdAt
        languageCode = try c.decodeIfPresent(String.self, forKey: .languageCode)
        autoMixedFrom = try c.decodeIfPresent(String.self, forKey: .autoMixedFrom)
        vadSkippedAutomatically = try c.decodeIfPresent(Bool.self, forKey: .vadSkippedAutomatically) ?? false
        versions = try c.decodeIfPresent([VersionInfo].self, forKey: .versions) ?? []
        notes = ""
        // 知らせは、上限の長さで切って読む。空の文は、無いのと同じにする
        let note = try c.decodeIfPresent(String.self, forKey: .postNote)
        postNote = note.flatMap { $0.isEmpty ? nil : String($0.prefix(SavedDocument.maxPostNoteLength)) }
        outline = ((try? c.decodeIfPresent(Outline.self, forKey: .outline)) ?? nil)?.clipped()
        folder = LibraryLabels.folder((try? c.decodeIfPresent(String.self, forKey: .folder)) ?? nil)
        let tagList = LibraryLabels.tags(((try? c.decodeIfPresent([String].self, forKey: .tags)) ?? nil) ?? [])
        tags = tagList.isEmpty ? nil : tagList
        // 答えは 1 つずつ読む (読めない答えだけを捨てる)。配列でない時は、無いのと同じにする
        let read = ((try? c.decodeIfPresent([LossyAnswer].self, forKey: .answers)) ?? nil)?.compactMap(\.value) ?? []
        let answerList = TranscriptAnswer.clipped(read)
        answers = answerList.isEmpty ? nil : answerList
        minutes = ((try? c.decodeIfPresent(Minutes.self, forKey: .minutes)) ?? nil)?.clipped()
        untranscribedSpeech = ((try? c.decodeIfPresent(UntranscribedSpeech.Record.self, forKey: .untranscribedSpeech)) ?? nil)?
            .clipped()
        untranscribedNoticeDismissed = ((try? c.decodeIfPresent(Bool.self, forKey: .untranscribedNoticeDismissed)) ?? nil)
            ?? false
    }

    /// 読めない答えを nil にして読む包み
    private struct LossyAnswer: Decodable {
        let value: TranscriptAnswer?
        init(from decoder: Decoder) throws {
            value = try? TranscriptAnswer(from: decoder)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(formatVersion, forKey: .formatVersion)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(sourcePath, forKey: .sourcePath)
        try c.encode(isRecording, forKey: .isRecording)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(languageCode, forKey: .languageCode)
        try c.encodeIfPresent(autoMixedFrom, forKey: .autoMixedFrom)
        if vadSkippedAutomatically { try c.encode(true, forKey: .vadSkippedAutomatically) }
        try c.encode(transcript, forKey: .transcript)
        try c.encode(versions, forKey: .versions)
        if let postNote, !postNote.isEmpty { try c.encode(postNote, forKey: .postNote) }
        try c.encodeIfPresent(outline, forKey: .outline)
        try c.encodeIfPresent(folder, forKey: .folder)
        if let tags, !tags.isEmpty { try c.encode(tags, forKey: .tags) }
        if let answers, !answers.isEmpty { try c.encode(answers, forKey: .answers) }
        try c.encodeIfPresent(minutes, forKey: .minutes)
        try c.encodeIfPresent(untranscribedSpeech, forKey: .untranscribedSpeech)
        if untranscribedNoticeDismissed { try c.encode(true, forKey: .untranscribedNoticeDismissed) }
    }

    /// いちばん新しい、自分で残した版 (「いちばん新しい版に上書き」で上書きするもの)
    public var latestManualVersion: VersionInfo? {
        versions.first { $0.origin == .manual }
    }

    /// 版の中身で置きかえたもの。transcript なら文字起こしと訳、notes ならメモを置きかえる。
    /// 版の一覧や日付は変えない
    public func restoring(_ version: DocumentVersion, transcript: Bool, notes: Bool) -> SavedDocument {
        var copy = self
        if transcript { copy.transcript = version.transcript }
        if notes { copy.notes = version.notes }
        return copy
    }
}

/// 版 1 つの見出し (document.json の版の一覧に入る)。
public struct VersionInfo: Codable, Hashable, Identifiable, Sendable {
    /// 版をどうやって残したか
    public enum Origin: String, Codable, Sendable {
        /// 利用者が「保存」で残した
        case manual
        /// 前の版に戻す前に、自動で残した
        case beforeRestore
        /// 「〇〇で訳し直す」の前に、自動で残した。
        /// 自動の版としての扱いは beforeRestore と同じ (違うのは、履歴の画面の印の文だけ)
        case beforeRetranslation

        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            // 知らない値 (新しい版のアプリが書いたもの) は、自分で残した版とみなす
            self = Origin(rawValue: raw) ?? .manual
        }
    }

    public var id: UUID
    public var savedAt: Date
    /// 版の名前 (なくてもよい)
    public var label: String
    public var origin: Origin
    /// 区間の数
    public var segmentCount: Int
    /// メモの文字数
    public var noteLength: Int

    public init(id: UUID = UUID(), savedAt: Date, label: String = "", origin: Origin = .manual,
                segmentCount: Int, noteLength: Int) {
        self.id = id
        self.savedAt = savedAt
        self.label = label
        self.origin = origin
        self.segmentCount = segmentCount
        self.noteLength = noteLength
    }

    private enum CodingKeys: String, CodingKey {
        case id, savedAt, label, origin, segmentCount, noteLength
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        savedAt = try c.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date(timeIntervalSince1970: 0)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        origin = try c.decodeIfPresent(Origin.self, forKey: .origin) ?? .manual
        segmentCount = try c.decodeIfPresent(Int.self, forKey: .segmentCount) ?? 0
        noteLength = try c.decodeIfPresent(Int.self, forKey: .noteLength) ?? 0
    }
}

/// 版 1 つの中身 (versions/<版の ID>.json)。その時点の文字起こし・訳とメモの写し。
public struct DocumentVersion: Codable, Hashable, Sendable {
    public var info: VersionInfo
    public var transcript: Transcript
    public var notes: String

    public init(info: VersionInfo, transcript: Transcript, notes: String) {
        self.info = info
        self.transcript = transcript
        self.notes = notes
    }

    private enum CodingKeys: String, CodingKey {
        case info, transcript, notes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        info = try c.decode(VersionInfo.self, forKey: .info)
        transcript = try c.decode(Transcript.self, forKey: .transcript)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
    }
}
