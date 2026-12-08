import Foundation

/// 文字起こしの 1 区間。
public struct TranscriptSegment: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var start: TimeInterval
    public var end: TimeInterval
    public var text: String
    /// 訳 (訳した言語は `Transcript.translationLanguage`。まだ訳していなければ nil)
    public var translation: String?
    /// 1 つの文が何区間かに分かれているとき、この区間の訳に一緒に含めた後ろの区間の ID。
    /// 文の途中で区間を区切って訳すと、日本語の語順のせいで訳が隣の区間にずれるので、文ごとに訳す
    public var translationCovers: [UUID]?
    /// この区間で話されている言語 (「日本語＋英語」で文字にしたときだけ入る。ほかは文字起こし全体の言語を使う)
    public var language: String?

    public init(id: UUID = UUID(), start: TimeInterval, end: TimeInterval, text: String, translation: String? = nil,
                translationCovers: [UUID]? = nil, language: String? = nil) {
        self.id = id
        self.start = start
        self.end = max(start, end)
        self.text = text
        self.translation = translation
        self.translationCovers = translationCovers
        self.language = language
    }

    public var duration: TimeInterval { end - start }
}

/// 1 ファイル (または 1 録音) の文字起こし結果。
public struct Transcript: Codable, Hashable, Sendable {
    public var sourceName: String
    public var segments: [TranscriptSegment]
    /// 言語コード (ja, en など)。自動判定の結果が入る。「日本語＋英語」では、いちばん長く話されていた言語
    public var language: String?
    public var model: String?
    public var duration: TimeInterval
    public var elapsed: TimeInterval
    /// 監査 (聞き取りミス・繰り返しの見直し) の結果
    public var audit: AuditReport?
    /// 翻訳に使った LLM の名前
    public var translationModel: String?
    /// 訳した言語のコード (ja・en など)。訳す先を選べるようになる前の結果は nil (その訳は日本語)。
    /// 読み書きは `translationTarget(default:)` を通す
    public var translationLanguage: String?
    /// 訳の覚え (利用者が直した訳など。訳のまとまりの先頭の区間ごと)。今の原文・訳と合わない覚えは、無い物と扱う。
    /// 中身と読み書きは `TranslationReview.swift`。この項目の無い古い document.json も読める
    public var translationReview: [TranslationNote]?
    /// 利用者が手で直した、聞き取った文の記録 (区間ごと)。今の文と合わない記録は、無い物と扱う。
    /// 中身と読み書きは `LineEdit.swift`。この項目の無い古い document.json も読める
    public var lineEdits: [LineEdit]?
    /// 行の色の印 (区間ごとに 1 つまで)。区間が無くなった印は、無い物と扱う。空の時は nil (書かない)。
    /// 中身と読み書きは `LineMark.swift`。この項目の無い古い document.json も読める
    public var marks: [LineMark]?
    /// 行の話者 (区間ごとに 1 人まで)。区間が無くなった印・範囲の外の番号は、無い物と扱う。空の時は nil (書かない)。
    /// 中身と読み書きは `Speakers/SpeakerMark.swift`。この項目の無い古い document.json も読める
    public var speakers: [SpeakerMark]?
    /// 話者の名前 (番号の場所。空の文字は既定の名前「話者 1」…)。空の時は nil (書かない)
    public var speakerNames: [String]?
    /// 音から決めた、話している言語の記録 (`Decision/SpokenLanguageDecision.swift`)。判定しなかった結果は nil。
    /// この項目の無い古い document.json も読める
    public var languageAnalysis: LanguageAnalysis?

    public init(sourceName: String, segments: [TranscriptSegment] = [], language: String? = nil,
                model: String? = nil, duration: TimeInterval = 0, elapsed: TimeInterval = 0,
                audit: AuditReport? = nil, translationModel: String? = nil, translationLanguage: String? = nil,
                translationReview: [TranslationNote]? = nil, lineEdits: [LineEdit]? = nil, marks: [LineMark]? = nil,
                speakers: [SpeakerMark]? = nil, speakerNames: [String]? = nil,
                languageAnalysis: LanguageAnalysis? = nil) {
        self.sourceName = sourceName
        self.segments = segments
        self.language = language
        self.model = model
        self.duration = duration
        self.elapsed = elapsed
        self.audit = audit
        self.translationModel = translationModel
        self.translationLanguage = translationLanguage
        self.translationReview = translationReview
        self.lineEdits = lineEdits
        self.marks = marks
        self.speakers = speakers
        self.speakerNames = speakerNames
        self.languageAnalysis = languageAnalysis
    }

    /// 読む時の決まり: 前から在る項目は、自動で作られる読み方と同じ。話者の 2 つの項目だけは、壊れていても
    /// 結果を読めなくせず、読めない時は無い物とし、読めた時は整える (`pruneSpeakers`)。書き方は自動のまま
    /// (話者の無い結果は、前と同じバイト)
    /// 項目を足したら、ここにも足す (`SpeakerMarkTests.testTranscriptFieldCountMatchesDecoder` が項目の数で見張る)
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sourceName = try c.decode(String.self, forKey: .sourceName)
        segments = try c.decode([TranscriptSegment].self, forKey: .segments)
        language = try c.decodeIfPresent(String.self, forKey: .language)
        model = try c.decodeIfPresent(String.self, forKey: .model)
        duration = try c.decode(TimeInterval.self, forKey: .duration)
        elapsed = try c.decode(TimeInterval.self, forKey: .elapsed)
        audit = try c.decodeIfPresent(AuditReport.self, forKey: .audit)
        translationModel = try c.decodeIfPresent(String.self, forKey: .translationModel)
        translationLanguage = try c.decodeIfPresent(String.self, forKey: .translationLanguage)
        translationReview = try c.decodeIfPresent([TranslationNote].self, forKey: .translationReview)
        lineEdits = try c.decodeIfPresent([LineEdit].self, forKey: .lineEdits)
        marks = try c.decodeIfPresent([LineMark].self, forKey: .marks)
        speakers = (try? c.decodeIfPresent([SpeakerMark].self, forKey: .speakers)) ?? nil
        speakerNames = (try? c.decodeIfPresent([String].self, forKey: .speakerNames)) ?? nil
        if speakers != nil || speakerNames != nil { pruneSpeakers() }
        // 言語の判定の記録は診断の記録なので、壊れていても結果を読めなくしない (読めない時は無い物とする)
        languageAnalysis = (try? c.decodeIfPresent(LanguageAnalysis.self, forKey: .languageAnalysis)) ?? nil
    }

    /// 本文 (1 区間 1 行)
    public var text: String {
        segments.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// `[mm:ss] 本文` 形式
    public func text(withTimestamps: Bool) -> String {
        guard withTimestamps else { return text }
        return segments.map { "[\(TimeFormat.short($0.start))] \($0.text.trimmingCharacters(in: .whitespacesAndNewlines))" }
            .joined(separator: "\n")
    }

    /// 実時間比 (処理秒 / 音声秒)。小さいほど速い。
    public var realTimeFactor: Double? {
        duration > 0 && elapsed > 0 ? elapsed / duration : nil
    }

    /// 区間ごとの言語 (「日本語＋英語」で文字にしたもの) を、話された時間の長い順に並べたもの。区間に言語が無ければ空
    public var spokenLanguages: [String] {
        var tally = LanguageTally()
        tally.add(segments)
        return tally.ranked
    }

    /// 画面や書き出しに出す言語の名前。2 つ以上の言語なら「英語＋日本語」のようにつなぐ
    public var languageLabel: String? {
        Self.languageLabel(spoken: spokenLanguages, language: language)
    }

    /// languageLabel の中身 (spoken は spokenLanguages。結果の一覧の覚えておく所 TranscriptRowCache も使う)
    static func languageLabel(spoken: [String], language: String?) -> String? {
        if spoken.count >= 2 {
            let names = spoken.map { Languages.name(for: $0) }
            return names.dropFirst().reduce(names[0]) { L("%1$@ + %2$@", $0, $1) }
        }
        guard let code = language ?? spoken.first, !code.isEmpty else { return nil }
        return Languages.name(for: code)
    }

    /// 区間の言語 (区間に無ければ文字起こし全体の言語)
    public func language(of segment: TranscriptSegment) -> String? {
        segment.language ?? language
    }

    /// 訳す先 target (既定は日本語) に訳す必要がある区間か。決め方は `Script.needsTranslation(_:segmentLanguage:transcriptLanguage:target:)`
    public func needsTranslation(_ segment: TranscriptSegment, target: String = "ja") -> Bool {
        Translator.needsTranslation(segment, transcriptLanguage: language, target: target)
    }

    /// この結果の訳す先の言語。訳が 1 つでも在れば、訳した言語 (記録の無い古い結果の訳は日本語)。
    /// 訳が 1 つも無ければ fallback (設定の言語)
    public func translationTarget(default fallback: String) -> String {
        hasTranslation ? (translationLanguage ?? "ja") : fallback
    }

    /// この結果の訳す先の言語を、決まった順で見る (どれも言語のコード。返す前にそろえる):
    /// 1. 訳が在れば、訳した言語 (1 つの結果の訳は 1 つの言語)
    /// 2. 訳が無く、訳す先の記録が在れば、その言語 (「〇〇語で訳し直す」の途中)
    /// 3. 結果の画面の「訳す先」で、この結果だけに選んだ言語 (chosen。保存しない)
    /// 4. 設定の「訳す先の言語」(setting)
    public func translationTarget(chosen: String?, setting: String) -> String {
        if hasTranslation { return TranslationTarget.normalized(translationLanguage ?? "ja") }
        if let pending = translationLanguage { return TranslationTarget.normalized(pending) }
        if let chosen { return TranslationTarget.normalized(chosen) }
        return TranslationTarget.normalized(setting)
    }

    /// 行の「訳」で待っている文を訳す言語。queued は、文を頼んだ時に決めた言語 (待ちに文が在る間だけ。無ければ nil)。
    /// 訳が在る結果は、その訳の言語 (1 つの結果の訳は 1 つの言語にそろえる。今までと同じ)。
    /// 訳が無い結果は、頼んだ時の言語 (頼んでから訳し始めるまでに設定の言語が変わっても、文を選んだ時と同じ言語で訳す)。
    /// どちらも無ければ fallback (呼ぶ側が決めた、今の訳す先の言語)
    public func lineTranslationTarget(queued: String?, default fallback: String) -> String {
        translationTarget(default: queued ?? fallback)
    }

    /// 訳を全部外す (訳す先を変えて訳し直す時に使う)。訳したモデルと言語の記録も消す。
    /// 監査の直しが覚えている直す前の区間の訳も外す (直しを元に戻した時に、前の言語の訳が戻らないように)。
    /// 訳の覚え (利用者が直した訳) も捨てる (利用者が自分で「〇〇語で訳し直す」を選んだので)
    public mutating func removeAllTranslations() {
        for i in segments.indices {
            segments[i].translation = nil
            segments[i].translationCovers = nil
        }
        if var report = audit {
            for i in report.changes.indices {
                report.changes[i].original.translation = nil
                report.changes[i].original.translationCovers = nil
            }
            audit = report
        }
        translationModel = nil
        translationLanguage = nil
        translationReview = nil
    }

    /// 訳が 1 つも無いのに残っている、訳す先の記録を外す (「〇〇語で訳し直す」を中止した・失敗した時。
    /// 訳の無い結果は、設定の言語で訳す)。外したら true
    @discardableResult
    public mutating func clearTranslationLanguageIfUntranslated() -> Bool {
        guard translationLanguage != nil, !hasTranslation else { return false }
        translationLanguage = nil
        translationModel = nil
        return true
    }

    /// 翻訳の状況 (画面の表示に使う。区間を 1 回だけ見て数える)
    public struct TranslationStats: Equatable, Sendable {
        /// 訳が 1 つでもある
        public var hasTranslation = false
        /// 訳す先の言語に訳す必要がある区間の数 (訳す先の言語の区間や、数字・記号だけの区間は数えない)
        public var translatable = 0
        /// 訳す必要があるのに、まだ訳がない区間の数
        public var untranslated = 0
        /// 訳す先の言語以外が主な文字起こしか (自動翻訳と対訳表示の対象)。文字を含む区間の 2 割以上が訳す先の言語以外なら true。
        /// 日本語の講演に英語の相づちが数行まじる程度では false (対訳にしても右の列がほぼ原文の繰り返しになるため)
        public var isMainlyForeign = false

        /// まだ数えていない状態 (すべて 0)
        public init() {}

        /// 訳す所が 1 つも無く、訳も無い (結果の全部が訳す先の言語の時など)。
        /// 結果の画面は「翻訳」のボタンを隠さず、押せなくして、訳す先を変えると訳せる事を知らせる
        public var nothingToTranslate: Bool { translatable == 0 && !hasTranslation }
    }

    /// 日本語へ訳す時の翻訳の状況 (`translationStats(target: "ja")`)
    public var translationStats: TranslationStats { translationStats(target: "ja") }

    /// 訳す先 target の言語へ訳す時の翻訳の状況
    public func translationStats(target: String) -> TranslationStats {
        var stats = TranslationStats()
        let covered = coveredIDs
        var lettered = 0
        for s in segments {
            if s.translation != nil { stats.hasTranslation = true }
            guard Script.hasLetters(s.text) else { continue }
            lettered += 1
            guard needsTranslation(s, target: target) else { continue }
            stats.translatable += 1
            if s.translation == nil && !covered.contains(s.id) { stats.untranslated += 1 }
        }
        stats.isMainlyForeign = lettered > 0 && Double(stats.translatable) >= Double(lettered) * 0.2
        return stats
    }

    public var hasTranslation: Bool { segments.contains { $0.translation != nil } }
    public var translatableCount: Int { translationStats.translatable }
    public var untranslatedCount: Int { translationStats.untranslated }
    public var isMainlyForeign: Bool { translationStats.isMainlyForeign }
    /// 訳す先 target の言語以外が主な文字起こしか
    public func isMainlyForeign(target: String) -> Bool { translationStats(target: target).isMainlyForeign }

    /// ほかの区間の訳に含まれている区間 (文の続き)
    public var coveredIDs: Set<UUID> {
        var ids = Set<UUID>()
        for s in segments where s.translation != nil {
            for id in s.translationCovers ?? [] { ids.insert(id) }
        }
        return ids
    }

    /// 右の列 (訳) に出す文: 訳があれば訳、訳す必要のない区間 (もともと訳す先の言語) は原文のまま (文の続きの区間は nil)
    public func translationText(of segment: TranscriptSegment, target: String = "ja") -> String? {
        if let t = segment.translation { return t }
        return needsTranslation(segment, target: target) ? nil : segment.text
    }

    /// 対訳の 1 行 (1 つの訳と、それに当たる区間)。ふつうは 1 区間、文が分かれていれば数区間
    public struct BilingualUnit: Identifiable, Hashable, Sendable {
        public var segments: [TranscriptSegment]
        /// 訳。もともと訳す先の言語の区間は原文。まだ訳がなければ nil
        public var translation: String?
        /// もともと訳す先の言語の区間 (右の列には原文をそのまま出す)
        public var isOriginalInTarget: Bool

        public var id: UUID { segments[0].id }
        /// 原文の言語 (「日本語＋英語」で文字にしたときだけ入る。先頭の区間の言語)
        public var language: String? { segments[0].language }
        public var start: TimeInterval { segments[0].start }
        public var end: TimeInterval { segments[segments.count - 1].end }
        /// 原文 (区間をつないだもの)
        public var text: String { Transcript.join(segments.map(\.text)) }
    }

    /// 対訳の行に分ける (訳がいくつかの区間にまたがるものは 1 行にまとめる)
    public func bilingualUnits(target: String = "ja") -> [BilingualUnit] {
        var units: [BilingualUnit] = []
        var i = 0
        while i < segments.count {
            let head = segments[i]
            var members = [head]
            i += 1
            if head.translation != nil, let covers = head.translationCovers, !covers.isEmpty {
                let set = Set(covers)
                while i < segments.count, set.contains(segments[i].id) {
                    members.append(segments[i])
                    i += 1
                }
            }
            units.append(bilingualUnit(members, target: target))
        }
        return units
    }

    /// 区間 (先頭が訳を持つ区間、続きはその訳に含まれる区間) から、対訳の 1 行を作る
    func bilingualUnit(_ members: [TranscriptSegment], target: String = "ja") -> BilingualUnit {
        let head = members[0]
        let needs = needsTranslation(head, target: target)
        return BilingualUnit(segments: members,
                             translation: head.translation ?? (needs ? nil : head.text),
                             isOriginalInTarget: head.translation == nil && !needs)
    }

    /// 区間の文をつなぐ。語を空白で区切らない文字 (漢字・かな・全角の記号) の境目以外には空白を入れる
    /// (英語だけでなく、ロシア語・韓国語・フランス語なども語がくっつかないように)
    public static func join(_ texts: [String]) -> String {
        var out = ""
        for raw in texts {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            if let last = out.unicodeScalars.last, let first = t.unicodeScalars.first,
               !Script.isUnspacedCJK(last) && !Script.isUnspacedCJK(first) {
                out += " "
            }
            out += t
        }
        return out
    }

    /// 区間の訳を消す。文の続きとしてほかの区間の訳に含まれていれば、その訳も消す (文が変わったら訳し直す)
    public mutating func invalidateTranslation(of id: UUID) {
        for i in segments.indices where segments[i].id == id || (segments[i].translationCovers?.contains(id) ?? false) {
            segments[i].translation = nil
            segments[i].translationCovers = nil
        }
    }

    /// 文ごとの訳のまとまりを点検する: まとめた区間が訳の区間のすぐ後ろに順に並んでいない (削除・元に戻す で
    /// あいだに区間が入った、まとめた区間が無くなった、ほかの訳を持っている) ものは、訳を消して訳し直しにする
    public mutating func normalizeTranslationUnits() {
        for i in segments.indices {
            guard let covers = segments[i].translationCovers, !covers.isEmpty else {
                segments[i].translationCovers = nil
                continue
            }
            let following = segments.dropFirst(i + 1).prefix(covers.count)
            let intact = segments[i].translation != nil && following.count == covers.count
                && zip(following, covers).allSatisfy { $0.id == $1 && $0.translation == nil }
            if !intact {
                segments[i].translation = nil
                segments[i].translationCovers = nil
            }
        }
    }
}

/// 区間ごとの言語を、話された時間とともに数える (Transcript.spokenLanguages と、結果の一覧の覚えておく所が使う。
/// 区間を足していけるので、文字起こし中に区間が増えたときは、増えた分だけを数える)
struct LanguageTally: Equatable {
    private var seconds: [String: TimeInterval] = [:]
    /// 出てきた順
    private var order: [String] = []

    mutating func add<S: Sequence>(_ segments: S) where S.Element == TranscriptSegment {
        for s in segments {
            guard let code = s.language else { continue }
            if seconds[code] == nil { order.append(code) }
            seconds[code, default: 0] += s.duration
        }
    }

    /// 話された時間の長い順。同じ長さなら先に出てきた言語を前に (並びを毎回同じにする)
    var ranked: [String] {
        order.enumerated()
            .sorted { a, b in
                let ta = seconds[a.element] ?? 0, tb = seconds[b.element] ?? 0
                return ta != tb ? ta > tb : a.offset < b.offset
            }
            .map(\.element)
    }
}

/// 秒数として使える範囲。保存ファイルには、どんな数でも書けてしまう (1e300・負の値など) ので、
/// 読み込む所と、時刻を文字にする所で、この範囲に直してから使う
public enum TimeRange {
    /// いちばん大きい秒数 (99999 時間 59 分 59 秒)。ミリ秒にしても Int に十分に入る
    public static let maxSeconds: TimeInterval = 99_999 * 3600 + 59 * 60 + 59

    /// 数でない値・負の値は 0、上限より大きい値 (無限大も) は上限にする
    public static func clamped(_ seconds: TimeInterval) -> TimeInterval {
        guard !seconds.isNaN else { return 0 }
        return min(max(seconds, 0), maxSeconds)
    }
}

extension TranscriptSegment {
    /// 始まり・終わりを使える範囲に直した区間 (終わりは始まりより前にしない)
    public func timesClamped() -> TranscriptSegment {
        var copy = self
        copy.start = TimeRange.clamped(start)
        copy.end = max(copy.start, TimeRange.clamped(end))
        return copy
    }
}

extension Transcript {
    /// 区間の ID を、どれも違う ID にした結果。同じ ID の 2 つめから後の区間だけに、新しい ID を付ける
    /// (初めの区間の ID は変えないので、訳のまとまり・直しの記録は、初めの区間を指したまま)。
    /// 新しい ID は、元の ID と何番目かから決める (同じファイルなら、何度読んでも同じ ID)。
    /// 保存ファイルから読んだ直後に 1 度だけ使う (画面は、区間の ID が 1 つずつ違う事を前に置いている)
    public func idsMadeUnique() -> Transcript {
        var seen = Set<UUID>()
        guard segments.contains(where: { !seen.insert($0.id).inserted }) else { return self }
        var copy = self
        var used = Set(segments.map(\.id))
        seen = []
        for i in copy.segments.indices where !seen.insert(copy.segments[i].id).inserted {
            var bytes = copy.segments[i].id.uuid
            var salt = UInt32(truncatingIfNeeded: i)
            var fresh: UUID
            repeat {
                salt &+= 0x9E37_79B9
                bytes.12 ^= UInt8(truncatingIfNeeded: salt)
                bytes.13 ^= UInt8(truncatingIfNeeded: salt >> 8)
                bytes.14 ^= UInt8(truncatingIfNeeded: salt >> 16)
                bytes.15 ^= UInt8(truncatingIfNeeded: salt >> 24)
                fresh = UUID(uuid: bytes)
            } while used.contains(fresh)
            used.insert(fresh)
            copy.segments[i].id = fresh
        }
        return copy
    }

    /// 区間の始まり・終わり、長さ (duration)、かかった時間 (elapsed) を、使える範囲に直した結果。
    /// 監査の記録が覚えている直す前の区間も直す。保存ファイルから読んだ直後に 1 度だけ使う
    public func timesClamped() -> Transcript {
        var copy = self
        copy.segments = segments.map { $0.timesClamped() }
        copy.duration = TimeRange.clamped(duration)
        copy.elapsed = TimeRange.clamped(elapsed)
        if var audit = copy.audit {
            for i in audit.changes.indices {
                audit.changes[i].original = audit.changes[i].original.timesClamped()
            }
            copy.audit = audit
        }
        return copy
    }
}

public enum TimeFormat {
    private static func split(_ seconds: TimeInterval) -> (h: Int, m: Int, s: Int, ms: Int) {
        // 範囲の外の値 (無限大・NaN・とても大きい値・負の値) は、端の値にしてから整数にする
        let total = Int((TimeRange.clamped(seconds) * 1000).rounded())
        return (total / 3_600_000, total % 3_600_000 / 60_000, total % 60_000 / 1000, total % 1000)
    }

    /// `HH:MM:SS,mmm` (SRT)
    public static func srt(_ seconds: TimeInterval) -> String {
        let t = split(seconds)
        return String(format: "%02d:%02d:%02d,%03d", t.h, t.m, t.s, t.ms)
    }

    /// `HH:MM:SS.mmm` (WebVTT)
    public static func vtt(_ seconds: TimeInterval) -> String {
        let t = split(seconds)
        return String(format: "%02d:%02d:%02d.%03d", t.h, t.m, t.s, t.ms)
    }

    /// `mm:ss` または `h:mm:ss`
    public static func short(_ seconds: TimeInterval) -> String {
        let total = Int(TimeRange.clamped(seconds))
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    /// `1.2 GB` のような表記
    public static func bytes(_ count: Int64) -> String {
        let mb = Double(count) / 1_000_000
        return mb >= 1000 ? String(format: "%.1f GB", mb / 1000) : String(format: "%.0f MB", mb)
    }
}
