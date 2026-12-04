import Foundation

/// 結果の一覧の 1 行 (区間 1 つ、または訳 1 つ分の区間)
public struct TranscriptListItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let start: TimeInterval
    public let end: TimeInterval
    public let text: String
    /// 右の列 (訳) に出す文: 訳、またはもともと訳す先の言語の原文。対訳でない行・まだ訳がない行は nil
    public let translation: String?
    /// もともと訳す先の言語の行 (右の列には原文をそのまま出す)
    public let isOriginalInTarget: Bool
    /// この行に当たる監査の直し
    public let changes: [AuditChange]
    /// 原文の言語の印を付ける言語のコード (en・ja)。2 つの言語が混ざる文字起こしのときだけ。
    /// 画面に出す印 (英・日) は、`LanguageTag.short` で、読む時に今の画面の言語で作る
    public var languageTag: String?
    /// 行の「訳」を出す (訳す先の言語以外で、まだ訳がない)
    public var canTranslate: Bool
    /// 訳がある文の行 (右クリックで訳し直せる)
    public var isTranslated: Bool
    /// 原文の言語 (区間の言語。なければ文字起こしの言語)。練習で原文を隠すかを決めるのに使う
    public var language: String?
    /// この行の訳の覚え (利用者が直した訳など。今の原文・訳に合う物だけ)。対訳の行だけに入る。
    /// 画面は、この値を出すだけにする (行の中で結果を読み直さない)
    public var review: TranslationNote?
    /// 利用者が手で直した行の、聞き取った文 (今も有効な直しが在る時だけ。対訳の行で区間がいくつか在れば、
    /// 直していない区間は今の文のままつないだ物)。画面は、この値で「直した」の印を出す
    public var heard: String?
    /// 行が持つ区間の id (対訳の行で、訳のまとまりが 2 つ以上の区間から成る時だけ。区間が 1 つの行は nil にして、
    /// 数千行の行を重くしない)。行を直す画面は、ここに在る区間の全部を出す
    public var segmentIDs: [UUID]?
    /// 行の色の印 (行の区間のうち、印の在る初めの区間の色。無ければ nil)。行は、この値を出すだけにする
    public var mark: LineMark.Color?
    /// 行の話者 (行の区間のうち、話者の在る初めの区間の話者。無ければ nil)。行は、この値を出すだけにする
    public var speaker: SpeakerTag?
    /// 話者の列に出しうる名前の全部 (結果の有効な話者の、行に出す短い名前。重ねず、番号の順)。話者の在る結果では、
    /// どの行にも同じ物が入り、行はこの中で一番広い名前の幅を取る (行をまたいで文の頭が揃う)。話者の無い結果は nil
    public var speakerColumn: [String]?

    public init(id: UUID, start: TimeInterval, end: TimeInterval, text: String, translation: String?,
                isOriginalInTarget: Bool, changes: [AuditChange], languageTag: String? = nil,
                canTranslate: Bool = false, isTranslated: Bool = false, language: String? = nil,
                review: TranslationNote? = nil, heard: String? = nil, segmentIDs: [UUID]? = nil,
                mark: LineMark.Color? = nil, speaker: SpeakerTag? = nil, speakerColumn: [String]? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
        self.translation = translation
        self.isOriginalInTarget = isOriginalInTarget
        self.changes = changes
        self.languageTag = languageTag
        self.canTranslate = canTranslate
        self.isTranslated = isTranslated
        self.language = language
        self.review = review
        self.heard = heard
        self.segmentIDs = segmentIDs
        self.mark = mark
        self.speaker = speaker
        self.speakerColumn = speakerColumn
    }

    /// 利用者が手で直した、聞き取った文の行か
    public var isEditedLine: Bool { heard != nil }

    /// 行を直す画面に出す区間 (行の区間の全部。区間が 1 つの行は、その区間だけ)
    public var editSegmentIDs: [UUID] { segmentIDs ?? [id] }

    /// 利用者が直した訳の行か
    public var isEditedTranslation: Bool { review?.isEdited == true }

    /// 訳の記憶から置いた訳の行か
    public var isRememberedTranslation: Bool { review?.isRemembered == true }

    /// 「要確認」の行か (関門の印が付いた機械の訳が出ている)
    public var needsTranslationReview: Bool {
        translation != nil && !isOriginalInTarget && review?.isFlagged == true
    }

    /// 訳せなかった理由の覚えが在る、訳の無い行か (「未翻訳」に理由を添える)
    public var hasUntranslatedReason: Bool { translation == nil && review?.isFlagged == true }
}

/// 行に出す話者 (番号・表示の名前)。色は番号から決める (`SpeakerMark.colorIndex`)
public struct SpeakerTag: Hashable, Sendable {
    public let number: Int
    public let name: String

    public init(number: Int, name: String) {
        self.number = number
        self.name = name
    }

    public var colorIndex: Int { SpeakerMark.colorIndex(number) }
}

/// 行の言語の印
public enum LanguageTag {
    /// 印を付ける言語か (付けるなら、そのコードを返す)
    public static func code(_ code: String?) -> String? {
        code == "ja" || code == "en" ? code : nil
    }

    /// 画面に出す印 (今の画面の言語で。日本語なら 英・日)
    public static func short(_ code: String?) -> String? {
        switch code {
        case "ja": return L("JA")
        case "en": return L("EN")
        default: return nil
        }
    }
}

/// 結果の画面で、区間の数だけ手間がかかるもの (翻訳の状況・言語の名前・一覧の行) を覚えておく。
/// 文字起こし・ジョブ・表示の条件が同じなら、前に作ったものを返す
/// (文字起こしの比べは、区間の数が違えばすぐ終わり、同じ配列ならその場で同じとわかる)。
///
/// 文字起こし中は、区間が末尾に増えるたびに (数千行の録音では 1 秒に何度も) 呼ばれる。
/// 前の文字起こしに末尾の区間を足しただけ (同じジョブ・終わっていない・表示の条件も同じ・ほかは何も変わらない) なら、
/// 足した区間の分だけ行と数を足す (前の区間が変わっていないかは、区間をそのまま比べて確かめる。作り直すより軽い)。
/// 行の id は区間の id のままなので、一覧は足した行を差し込むだけになる。
/// それ以外 (やり直し・終わった・監査や訳が入った・検索語・対訳・訳す先を変えた・2 つめの言語が出て行の印が付く など) と、
/// 迷うときは、すべての区間から作り直す
public final class TranscriptRowCache {
    public struct Summary: Equatable {
        public var stats = Transcript.TranslationStats()
        public var spokenLanguages: [String] = []
        public var languageLabel: String?

        public init(stats: Transcript.TranslationStats = Transcript.TranslationStats(), spokenLanguages: [String] = [],
                    languageLabel: String? = nil) {
            self.stats = stats
            self.spokenLanguages = spokenLanguages
            self.languageLabel = languageLabel
        }
    }

    /// 前に作ったときの条件 (文字起こしのほか)
    private struct Condition: Equatable {
        let job: UUID
        let done: Bool
        var bilingual = false
        var query = ""
        /// 訳す先の言語 (変われば、翻訳の状況も行の「訳」の印も作り直す)
        var target = "ja"
        /// 言いよどみ (フィラー) を隠す (変われば、全部の行を作り直す)
        var hideFillers = false
        /// 色の印の在る行だけを出す (変われば、全部の行を作り直す)
        var markedOnly = false
        /// 画面の言語 (変われば、全部の行を作り直す。行の話者の既定の名前「話者 1」が、言語で変わるため)
        var language = L10n.language
    }

    private var summaryCondition: Condition?
    private var summaryBase: Transcript?
    private var summaryTally = LanguageTally()
    private var summaryValue = Summary()

    private var itemsCondition: Condition?
    private var itemsBase: Transcript?
    private var itemsTally = LanguageTally()
    /// 監査の直し (元の区間の id ごと)
    private var itemsChanges: [UUID: AuditChange] = [:]
    /// 今も合う訳の覚え (訳のまとまりの先頭の区間の id ごと)
    private var itemsNotes: [UUID: TranslationNote] = [:]
    /// 今も有効な、利用者が手で直した行の記録 (区間の id ごと)
    private var itemsLineEdits: [UUID: LineEdit] = [:]
    /// 今も有効な、行の色の印 (区間の id ごと)
    private var itemsMarks: [UUID: LineMark.Color] = [:]
    /// 今も有効な、行の話者 (区間の id ごと) と、話者の列に出しうる名前
    private var itemsSpeakers = RowSpeakers(tags: [:], column: nil)
    /// 行に言語の印を付けている
    private var itemsTags = false
    /// 検索で絞る前の、最後の行の id
    private var itemsLastID: UUID?
    private var itemsValue: [TranscriptListItem] = []
    /// 「要確認」の行の id (検索で絞る前の、一覧の順)。行を作る時に 1 度だけ数える (一覧の body が毎回数えないように)。
    /// 対訳でない時は空 (訳の覚えは、対訳の行にだけ出す)
    public private(set) var flaggedItemIDs: [UUID] = []

    /// 確かめる用: 前の summary / items で、足した区間の分だけを作ったか (作り直したら false、前のものを返したら変えない)
    public private(set) var lastSummaryWasAppend = false
    public private(set) var lastItemsWasAppend = false

    public init() {}

    /// 翻訳の状況 (訳す先 target の言語へ訳す時) と、話された言語・言語の名前。翻訳の状況は、文字起こしが終わってから数える
    /// (最中は区間が増えるたびに数え直すことになるため)
    public func summary(of transcript: Transcript, job: UUID, done: Bool, target: String = "ja") -> Summary {
        let condition = Condition(job: job, done: done, target: target)
        if condition == summaryCondition, let base = summaryBase {
            if base == transcript { return summaryValue }
            if !done, let added = Self.appended(transcript, to: base) {
                summaryTally.add(added)
                let spoken = summaryTally.ranked
                summaryValue = Summary(spokenLanguages: spoken,
                                       languageLabel: Transcript.languageLabel(spoken: spoken, language: transcript.language))
                summaryBase = transcript
                lastSummaryWasAppend = true
                return summaryValue
            }
        }
        var tally = LanguageTally()
        tally.add(transcript.segments)
        let spoken = tally.ranked
        let stats = done ? transcript.translationStats(target: target) : Transcript.TranslationStats()
        summaryValue = Summary(stats: stats, spokenLanguages: spoken,
                               languageLabel: Transcript.languageLabel(spoken: spoken, language: transcript.language))
        summaryTally = tally
        summaryBase = transcript
        summaryCondition = condition
        lastSummaryWasAppend = false
        return summaryValue
    }

    /// 一覧に出す行 (対訳表示なら訳ごと、そうでなければ区間ごと)。検索語で絞る。target は訳す先の言語。
    /// hideFillers なら、行の文と訳から言いよどみを除く (`FillerFilter`。保存した区間の文は変えない)。
    /// markedOnly なら、色の印の在る行だけにする (検索語と同じく、行を作った後で絞る)。
    /// 検索・行のコピー・メモへの引用・練習は、この行の文を使う
    public func items(of transcript: Transcript, job: UUID, done: Bool, bilingual: Bool, query: String,
                      target: String = "ja", hideFillers: Bool = false, markedOnly: Bool = false) -> [TranscriptListItem] {
        let condition = Condition(job: job, done: done, bilingual: bilingual, query: query, target: target,
                                  hideFillers: hideFillers, markedOnly: markedOnly)
        if condition == itemsCondition, let base = itemsBase {
            if base == transcript { return itemsValue }
            if !done, let added = Self.appended(transcript, to: base), appendItems(added, to: transcript, base: base,
                                                                                    condition: condition) {
                lastItemsWasAppend = true
                return itemsValue
            }
        }
        rebuildItems(transcript, condition: condition)
        lastItemsWasAppend = false
        return itemsValue
    }

    // MARK: 作り直す

    private func rebuildItems(_ transcript: Transcript, condition: Condition) {
        let q = condition.query.trimmingCharacters(in: .whitespaces)
        let changes = Dictionary((transcript.audit?.changes ?? []).map { ($0.original.id, $0) },
                                 uniquingKeysWith: { a, _ in a })
        var tally = LanguageTally()
        tally.add(transcript.segments)
        // 「日本語＋英語」で 2 つの言語が混ざるときだけ、行に言語の印 (英・日) を付ける
        let tags = tally.ranked.count >= 2
        // 行の「訳」は、文字起こしが終わってから (訳がある文 = ほかの区間の訳に含まれる区間も、訳がある行として扱う)
        let done = condition.done
        let covered = done ? transcript.coveredIDs : Set<UUID>()
        // 訳の覚えは、対訳の行にだけ出す (覚えが無ければ、区間を見ずに空)
        let notes = condition.bilingual ? transcript.validTranslationNotes : [:]
        // 手で直した行の記録 (記録が無ければ、区間を見ずに空)
        let lineEdits = transcript.validLineEdits
        // 行の色の印 (印が無ければ、区間を見ずに空)
        let marks = transcript.validMarks
        // 行の話者 (話者が無ければ、区間を見ずに空)
        let speakers = Self.speakerTags(transcript)
        var items: [TranscriptListItem]
        if condition.bilingual {
            items = transcript.bilingualUnits(target: condition.target).map {
                Self.item($0, changes: changes, notes: notes, lineEdits: lineEdits, marks: marks, speakers: speakers,
                          tags: tags, done: done, covered: covered, transcriptLanguage: transcript.language)
            }
        } else {
            items = transcript.segments.map {
                Self.item($0, in: transcript, changes: changes, lineEdits: lineEdits, marks: marks, speakers: speakers,
                          tags: tags, done: done, covered: covered, target: condition.target)
            }
        }
        if condition.hideFillers { items = items.map(Self.withoutFillers) }
        itemsLastID = items.last?.id
        flaggedItemIDs = notes.isEmpty ? [] : items.filter(\.needsTranslationReview).map(\.id)
        if condition.markedOnly { items = items.filter { $0.mark != nil } }
        if !q.isEmpty { items = items.filter { Self.matches($0, q) } }
        itemsValue = items
        itemsCondition = condition
        itemsBase = transcript
        itemsTally = tally
        itemsChanges = changes
        itemsNotes = notes
        itemsLineEdits = lineEdits
        itemsMarks = marks
        itemsSpeakers = speakers
        itemsTags = tags
    }

    // MARK: 末尾に足す

    /// 区間を足しただけなら、足した区間の分の行を足す。足せない (作り直す) なら false (何も変えない)
    private func appendItems(_ added: ArraySlice<TranscriptSegment>, to transcript: Transcript, base: Transcript,
                             condition: Condition) -> Bool {
        if condition.bilingual {
            // 対訳の行は、訳がいくつかの区間にまたがると 1 行にまとまる。足した区間がそれぞれ 1 行になるときだけ
            // (前の最後の区間がそれだけで 1 行で、続きを含む訳を持たない。足した区間も続きを含む訳を持たない)
            guard itemsLastID == base.segments.last?.id else { return false }
            if let last = base.segments.last, Self.joinsFollowing(last) { return false }
            if added.contains(where: Self.joinsFollowing) { return false }
        }
        var tally = itemsTally
        tally.add(added)
        // 2 つめの言語が出た (または消えた): すべての行の印が変わる
        guard (tally.ranked.count >= 2) == itemsTags else { return false }
        let q = condition.query.trimmingCharacters(in: .whitespaces)
        let covered = Set<UUID>()
        var items: [TranscriptListItem]
        if condition.bilingual {
            items = added.map {
                Self.item(transcript.bilingualUnit([$0], target: condition.target), changes: itemsChanges, notes: itemsNotes,
                          lineEdits: itemsLineEdits, marks: itemsMarks, speakers: itemsSpeakers, tags: itemsTags, done: false,
                          covered: covered, transcriptLanguage: transcript.language)
            }
        } else {
            items = added.map {
                Self.item($0, in: transcript, changes: itemsChanges, lineEdits: itemsLineEdits, marks: itemsMarks,
                          speakers: itemsSpeakers, tags: itemsTags, done: false, covered: covered, target: condition.target)
            }
        }
        if condition.hideFillers { items = items.map(Self.withoutFillers) }
        if let last = items.last { itemsLastID = last.id }
        if !itemsNotes.isEmpty { flaggedItemIDs += items.filter(\.needsTranslationReview).map(\.id) }
        if condition.markedOnly { items = items.filter { $0.mark != nil } }
        if !q.isEmpty { items = items.filter { Self.matches($0, q) } }
        itemsValue.append(contentsOf: items)
        itemsBase = transcript
        itemsTally = tally
        return true
    }

    /// 訳がこの区間の後ろの区間も含む (対訳では、後ろの区間と 1 行になる)
    private static func joinsFollowing(_ segment: TranscriptSegment) -> Bool {
        segment.translation != nil && !(segment.translationCovers ?? []).isEmpty
    }

    /// new が base の末尾に区間を足しただけなら、足した区間 (1 つ以上)。ほかが少しでも違えば nil
    static func appended(_ new: Transcript, to base: Transcript) -> ArraySlice<TranscriptSegment>? {
        let count = base.segments.count
        guard new.segments.count > count,
              new.sourceName == base.sourceName, new.language == base.language, new.model == base.model,
              new.duration == base.duration, new.elapsed == base.elapsed, new.audit == base.audit,
              new.translationModel == base.translationModel, new.translationLanguage == base.translationLanguage,
              new.translationReview == base.translationReview, new.lineEdits == base.lineEdits,
              new.marks == base.marks, new.speakers == base.speakers, new.speakerNames == base.speakerNames,
              new.segments[..<count].elementsEqual(base.segments) else { return nil }
        return new.segments[count...]
    }

    // MARK: 行を作る (作り直すときも、足すときも、ここで作る)

    private static func item(_ seg: TranscriptSegment, in transcript: Transcript, changes: [UUID: AuditChange],
                             lineEdits: [UUID: LineEdit], marks: [UUID: LineMark.Color], speakers: RowSpeakers,
                             tags: Bool, done: Bool, covered: Set<UUID>, target: String) -> TranscriptListItem {
        let translated = seg.translation != nil || covered.contains(seg.id)
        let edit = lineEdits.isEmpty ? nil : lineEdits[seg.id]
        return TranscriptListItem(id: seg.id, start: seg.start, end: seg.end, text: seg.text,
                                  translation: nil, isOriginalInTarget: false, changes: changes[seg.id].map { [$0] } ?? [],
                                  languageTag: tags ? LanguageTag.code(seg.language) : nil,
                                  canTranslate: done && !translated && transcript.needsTranslation(seg, target: target),
                                  isTranslated: done && translated, language: transcript.language(of: seg),
                                  heard: edit?.heard, mark: marks.isEmpty ? nil : marks[seg.id],
                                  speaker: speakers.tags.isEmpty ? nil : speakers.tags[seg.id],
                                  speakerColumn: speakers.column)
    }

    private static func item(_ unit: Transcript.BilingualUnit, changes: [UUID: AuditChange],
                             notes: [UUID: TranslationNote], lineEdits: [UUID: LineEdit], marks: [UUID: LineMark.Color],
                             speakers: RowSpeakers, tags: Bool, done: Bool, covered: Set<UUID>, transcriptLanguage: String?) -> TranscriptListItem {
        let translated = unit.segments[0].translation != nil
        // 手で直した区間が在れば、聞き取った文 (直していない区間は今の文) をつなぐ
        var heard: String?
        if !lineEdits.isEmpty, let first = unit.segments.first(where: { lineEdits[$0.id] != nil }) {
            heard = unit.segments.count == 1 ? lineEdits[first.id]?.heard
                : Transcript.join(unit.segments.map { lineEdits[$0.id]?.heard ?? $0.text })
        }
        return TranscriptListItem(id: unit.id, start: unit.start, end: unit.end, text: unit.text,
                                  translation: unit.translation, isOriginalInTarget: unit.isOriginalInTarget,
                                  changes: unit.segments.compactMap { changes[$0.id] },
                                  languageTag: tags ? LanguageTag.code(unit.language) : nil,
                                  canTranslate: done && unit.translation == nil && !covered.contains(unit.id),
                                  isTranslated: done && translated, language: unit.language ?? transcriptLanguage,
                                  review: notes[unit.id], heard: heard,
                                  segmentIDs: unit.segments.count > 1 ? unit.segments.map(\.id) : nil,
                                  mark: marks.isEmpty ? nil : unit.segments.lazy.compactMap { marks[$0.id] }.first,
                                  speaker: speakers.tags.isEmpty ? nil
                                      : unit.segments.lazy.compactMap { speakers.tags[$0.id] }.first,
                                  speakerColumn: speakers.column)
    }

    /// 行に出す話者 (区間の id ごと) と、話者の列に出しうる名前
    struct RowSpeakers: Equatable {
        var tags: [UUID: SpeakerTag]
        /// 有効な話者の、行に出す短い名前 (重ねず、番号の順)。有効な話者が居なければ nil (列を作らない)
        var column: [String]?
    }

    /// 結果の行の話者 (話者の無い結果は、区間を見ずに空)
    static func speakerTags(_ transcript: Transcript) -> RowSpeakers {
        guard transcript.hasSpeakers else { return RowSpeakers(tags: [:], column: nil) }
        let valid = transcript.validSpeakers
        var names: [Int: String] = [:]
        for number in Set(valid.values) { names[number] = transcript.speakerName(number) }
        var column: [String] = []
        for number in names.keys.sorted() {
            let short = SpeakerMark.shortName(names[number] ?? SpeakerMark.defaultName(number))
            if !column.contains(short) { column.append(short) }
        }
        return RowSpeakers(tags: valid.mapValues { SpeakerTag(number: $0, name: names[$0] ?? SpeakerMark.defaultName($0)) },
                           column: column.isEmpty ? nil : column)
    }

    /// 行の文と訳から言いよどみを除いた行 (ほかは同じ)
    private static func withoutFillers(_ item: TranscriptListItem) -> TranscriptListItem {
        TranscriptListItem(id: item.id, start: item.start, end: item.end, text: FillerFilter.strip(item.text),
                           translation: item.translation.map(FillerFilter.strip),
                           isOriginalInTarget: item.isOriginalInTarget, changes: item.changes,
                           languageTag: item.languageTag, canTranslate: item.canTranslate, isTranslated: item.isTranslated,
                           language: item.language, review: item.review, heard: item.heard, segmentIDs: item.segmentIDs,
                           mark: item.mark, speaker: item.speaker, speakerColumn: item.speakerColumn)
    }

    /// 検索語 (前後の空白を除いたもの) を含む行か
    private static func matches(_ item: TranscriptListItem, _ q: String) -> Bool {
        item.text.localizedCaseInsensitiveContains(q) || (item.translation?.localizedCaseInsensitiveContains(q) ?? false)
    }
}
