import Foundation

/// ライブラリ全部の結果から、言葉を探す (左の列の検索の欄)。純粋な関数で、画面の状態を持たない。
///
/// 比べ方: 前後の空白を除いた検索語が空なら、当たり無し。大文字小文字・全角半角・発音記号を区別しない部分一致。
/// 区間の文と訳の両方を見る (両方に当たる区間は、文の当たり 1 つ)。結果の名前にだけ当たる結果も、行の当たり 0 件の組として返す。
/// 見せる当たりは、1 つの結果で `perResultLimit` 件まで、全体で `totalLimit` 件まで (超えた分は、数だけ持つ)。
/// 並びは、渡した結果の順 → 区間の順
public enum LibrarySearch {
    /// 1 つの結果で見せる当たりの上限
    public static let perResultLimit = 20
    /// 全体で見せる当たりの上限
    public static let totalLimit = 300
    /// 切り出す文の、当たった所の前後の字数
    public static let contextLength = 30

    /// 探す元: 結果の写し (id・名前・区間の並び)。メインで作り、裏で探す
    public struct Source: Sendable {
        public var id: UUID
        public var name: String
        public var segments: [TranscriptSegment]

        public init(id: UUID, name: String, segments: [TranscriptSegment]) {
            self.id = id
            self.name = name
            self.segments = segments
        }
    }

    /// 当たった文 (区間の文か、訳か)
    public enum Field: Sendable, Equatable {
        case text
        case translation
    }

    /// 当たり 1 つ
    public struct Hit: Identifiable, Hashable, Sendable {
        /// 区間の id
        public var segmentID: UUID
        /// 区間の始まりの時刻 (秒)
        public var start: TimeInterval
        public var field: Field
        /// 当たった所の前後を切り出した短い文 (改行は空白にする。切った側に「…」)
        public var snippet: String
        /// 切り出した文の中の、当たった所 (字の数で数えた始まりと長さ)
        public var matchOffset: Int
        public var matchLength: Int

        public var id: UUID { segmentID }

        public init(segmentID: UUID, start: TimeInterval, field: Field, snippet: String, matchOffset: Int, matchLength: Int) {
            self.segmentID = segmentID
            self.start = start
            self.field = field
            self.snippet = snippet
            self.matchOffset = matchOffset
            self.matchLength = matchLength
        }
    }

    /// 結果ごとの組
    public struct ResultHits: Identifiable, Hashable, Sendable {
        /// 結果 (ジョブ) の id
        public var id: UUID
        public var name: String
        /// この結果の当たりの総数 (見せない分も数える)
        public var total: Int
        /// 見せる当たり
        public var hits: [Hit]

        /// 見せない当たりの数 (「ほか N 件」)
        public var hidden: Int { max(0, total - hits.count) }

        public init(id: UUID, name: String, total: Int, hits: [Hit]) {
            self.id = id
            self.name = name
            self.total = total
            self.hits = hits
        }
    }

    /// 比べ方 (大文字小文字・全角半角・発音記号を区別しない)
    public static let compareOptions: String.CompareOptions = [.caseInsensitive, .widthInsensitive, .diacriticInsensitive]

    /// 探す。shouldStop が true を返したら、途中でやめて、それまでの分を返す (呼ぶ側は、古い探しの答えを捨てる)
    public static func search(_ sources: [Source], query: String,
                              shouldStop: () -> Bool = { false }) -> [ResultHits] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var results: [ResultHits] = []
        var shown = 0
        for source in sources {
            if shouldStop() { break }
            var total = 0
            var hits: [Hit] = []
            for segment in source.segments {
                let field: Field
                let text: String
                let found: NSRange
                // NSString で比べる (String の range(of:options:) より 5 倍ほど速い。2026-12-03 に 15 万行で測った)
                if let r = find(q, in: segment.text) {
                    field = .text
                    text = segment.text
                    found = r
                } else if let translation = segment.translation, let r = find(q, in: translation) {
                    field = .translation
                    text = translation
                    found = r
                } else {
                    continue
                }
                total += 1
                guard hits.count < perResultLimit, shown < totalLimit, let range = Range(found, in: text) else { continue }
                let cut = snippet(text, around: range)
                hits.append(Hit(segmentID: segment.id, start: segment.start, field: field, snippet: cut.text,
                                matchOffset: cut.offset, matchLength: cut.length))
                shown += 1
            }
            if total > 0 || find(q, in: source.name) != nil {
                results.append(ResultHits(id: source.id, name: source.name, total: total, hits: hits))
            }
        }
        return results
    }

    /// text の中の q の位置 (無ければ nil)
    private static func find(_ q: String, in text: String) -> NSRange? {
        let r = (text as NSString).range(of: q, options: compareOptions)
        return r.location == NSNotFound ? nil : r
    }

    /// 当たった所 (range) の前後 contextLength 字を切り出す。切った側に「…」を付け、改行は空白にする。
    /// 返す offset・length は、切り出した文の中の当たった所 (字の数)
    static func snippet(_ text: String, around range: Range<String.Index>) -> (text: String, offset: Int, length: Int) {
        let from = text.index(range.lowerBound, offsetBy: -contextLength, limitedBy: text.startIndex) ?? text.startIndex
        let to = text.index(range.upperBound, offsetBy: contextLength, limitedBy: text.endIndex) ?? text.endIndex
        let head = from > text.startIndex ? "…" : ""
        let tail = to < text.endIndex ? "…" : ""
        let body = String(text[from..<to].map { $0.isNewline ? " " : $0 })
        let offset = head.count + text.distance(from: from, to: range.lowerBound)
        let length = text.distance(from: range.lowerBound, to: range.upperBound)
        return (head + body + tail, offset, length)
    }
}
