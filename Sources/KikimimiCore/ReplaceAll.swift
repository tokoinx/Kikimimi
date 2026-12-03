import Foundation

/// 1 つの結果の、聞き取った文の「すべて置き換える」(検索の欄の横のメニューの「すべて置き換える…」)。
/// 区間の文 (`segment.text`) だけを、そのままの字で探す (訳は探さない。正規表現は使わない)。
/// 画面に依らない中身だけを置く。置き換えるのは、アプリの側が行を直す道 (`AppModel.setLineTexts`) で、1 回にまとめて行う
public enum ReplaceAll {
    /// 置き換える 1 行
    public struct Line: Identifiable, Hashable, Sendable {
        public var segmentID: UUID
        public var start: TimeInterval
        /// 今の文
        public var before: String
        /// 置き換えた後の文 (整えた後の物。`LineEdit.normalized`)
        public var after: String
        /// この行で当たった数
        public var matches: Int

        public var id: UUID { segmentID }

        public init(segmentID: UUID, start: TimeInterval, before: String, after: String, matches: Int) {
            self.segmentID = segmentID
            self.start = start
            self.before = before
            self.after = after
            self.matches = matches
        }
    }

    /// 置き換えずに残す行の理由
    public enum SkipReason: String, Hashable, Sendable {
        /// 置き換えると、整えた後に空になる
        case empty
        /// 置き換えると、区間の文の上限 (`SegmentTextLimit.maxLength`) を超える
        case tooLong
    }

    /// 置き換えずに残す行
    public struct Skipped: Hashable, Sendable {
        public var segmentID: UUID
        public var reason: SkipReason

        public init(segmentID: UUID, reason: SkipReason) {
            self.segmentID = segmentID
            self.reason = reason
        }
    }

    /// 置き換えの見通し: 変わる行 (結果の順)、当たりの数、残す行
    public struct Plan: Hashable, Sendable {
        public var lines: [Line]
        public var skipped: [Skipped]

        public init(lines: [Line] = [], skipped: [Skipped] = []) {
            self.lines = lines
            self.skipped = skipped
        }

        /// 変わる行の当たりの数の合計
        public var matchCount: Int { lines.reduce(0) { $0 + $1.matches } }
        /// 変わる行の数
        public var lineCount: Int { lines.count }
        public var isEmpty: Bool { lines.isEmpty }
        /// 区間の id ごとの、置き換えた後の文 (`AppModel.setLineTexts` に渡す形)
        public var texts: [UUID: String] {
            Dictionary(lines.map { ($0.segmentID, $0.after) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// 探す語が使えるか (空・空白だけの語では探さない)
    public static func isUsable(_ find: String) -> Bool {
        !find.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// segments の文の中の find を replacement に置き換えた時の見通し。
    /// matchCase が false なら、大文字と小文字を区別しない。当たりは左から順に、重ならないように数える
    /// (置き換えた後の文を探し直さないので、置き換える語が探す語を含んでいても、繰り返さない)。
    /// 置き換えた後の文は、行を直す時と同じく整える (`LineEdit.normalized`)。整えた後が今の文と同じ行は、変わる行に入れない
    public static func plan(segments: [TranscriptSegment], find: String, replacement: String, matchCase: Bool) -> Plan {
        guard isUsable(find) else { return Plan() }
        var lines: [Line] = []
        var skipped: [Skipped] = []
        var seen = Set<UUID>()
        for segment in segments {
            // 同じ id の区間が在っても、初めの物だけを見る (読み込みで別の id にしてあるが、二重の守り)
            guard seen.insert(segment.id).inserted else { continue }
            let ranges = matchRanges(in: segment.text, find: find, matchCase: matchCase)
            guard !ranges.isEmpty else { continue }
            // 作る前に、上限を大きく超える行は、作らずに残す (長い行で当たりが多く、置き換える語も長いと、
            // 何千万字もの文を作って整えることになり、数秒かかった。2026-12-03 の試験で見た)。
            // 置き換える語の、整えても消えない字 (空白・制御文字だけでない字) の数で数えて上限の 2 倍を超える、
            // または、作る文が上限の 8 倍を超える時 (どちらも、整えた後に上限の内に収まる事は、まず無い。
            // 結合文字だけの語を何千も足す、空白だけの長い語を何千も足す、のような形だけが、この見積もりと食い違う)
            let kept = replacement.filter { ch in
                ch.unicodeScalars.contains {
                    !CharacterSet.whitespacesAndNewlines.contains($0) && $0.properties.generalCategory != .control
                }
            }.count
            let rawLength = segment.text.unicodeScalars.count + ranges.count * replacement.unicodeScalars.count
            if ranges.count * kept > SegmentTextLimit.maxLength * 2 || rawLength > SegmentTextLimit.maxLength * 8 {
                skipped.append(Skipped(segmentID: segment.id, reason: .tooLong))
                continue
            }
            let replaced = replacing(segment.text, ranges: ranges, with: replacement)
            let spaced = LineEdit.spacesNormalized(replaced)
            if spaced.isEmpty {
                skipped.append(Skipped(segmentID: segment.id, reason: .empty))
                continue
            }
            if !SegmentTextLimit.fits(spaced) {
                skipped.append(Skipped(segmentID: segment.id, reason: .tooLong))
                continue
            }
            let after = LineEdit.normalized(replaced)
            // 整えた後が今の文と同じなら、変わらない (行を直す道も、同じ時は何もしない)
            guard after != LineEdit.normalized(segment.text) else { continue }
            lines.append(Line(segmentID: segment.id, start: segment.start, before: segment.text, after: after,
                              matches: ranges.count))
        }
        return Plan(lines: lines, skipped: skipped)
    }

    /// text の中の find の場所 (左から順に、重ならない物。見通しの文に色を付けるのにも使う)。
    /// 字の切れ目 (書記素) の途中から始まる・途中で終わる当たりは数えない (結合文字の一部だけを置き換えないため)
    public static func matchRanges(in text: String, find: String, matchCase: Bool) -> [Range<String.Index>] {
        guard isUsable(find), !text.isEmpty else { return [] }
        let options: NSString.CompareOptions = matchCase ? [] : [.caseInsensitive]
        // NSString で 1 度だけ写して探す (String のまま探し直すと、長い行で当たりが多い時に、探すたびに頭から数え直して遅い)
        let ns = NSString(string: text)
        let length = ns.length
        var out: [Range<String.Index>] = []
        var location = 0
        while location < length {
            let r = ns.range(of: find, options: options, range: NSRange(location: location, length: length - location))
            guard r.location != NSNotFound, r.length > 0 else { break }
            if let range = Range(r, in: text),
               String.Index(range.lowerBound, within: text) != nil, String.Index(range.upperBound, within: text) != nil {
                out.append(range)
                location = r.location + r.length
            } else {
                // 字の途中に当たった: 1 つ先から探し直す (必ず前へ進む)
                location = r.location + 1
            }
        }
        return out
    }

    /// ranges (左から順で重ならない) を replacement に置き換えた文
    static func replacing(_ text: String, ranges: [Range<String.Index>], with replacement: String) -> String {
        var out = ""
        var cursor = text.startIndex
        for r in ranges {
            out += text[cursor..<r.lowerBound]
            out += replacement
            cursor = r.upperBound
        }
        out += text[cursor...]
        return out
    }
}
