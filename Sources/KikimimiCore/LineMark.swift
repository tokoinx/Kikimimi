import Foundation

/// 行の色の印 (行の右クリックの「ハイライト」)。区間には項目を足さず、結果 (`Transcript.marks`) に置く。
/// 1 つの区間に印は 1 つまで。区間が無くなった印は、無い物と扱い、次に書く時に取り除く (`LineEdit` と同じ考え方)
public struct LineMark: Codable, Hashable, Sendable {
    /// 印の色 (`@frozen`: このパッケージはいつも全体を一緒に作り直すので、色を足した時は、使う側の switch がコンパイルで止まるほうがよい)
    @frozen public enum Color: String, Codable, CaseIterable, Identifiable, Sendable {
        case yellow
        case green
        case blue
        case pink

        public var id: String { rawValue }

        /// 知らない色 (新しい版で足した色など) は、黄色として読む (結果を読めなくしない)
        public init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Color(rawValue: raw) ?? .yellow
        }

        /// 画面と書き出しに出す色の名前 (今の画面の言語で)
        public var displayName: String {
            switch self {
            case .yellow: return L("Yellow")
            case .green: return L("Green")
            case .blue: return L("Blue")
            case .pink: return L("Pink")
            }
        }
    }

    /// 印を付けた区間の id
    public var segmentID: UUID
    public var color: Color
    /// 付けた時
    public var date: Date

    public init(segmentID: UUID, color: Color, date: Date = Date()) {
        self.segmentID = segmentID
        self.color = color
        self.date = date
    }
}

extension Transcript {
    /// 今も有効な印 (区間の id ごとの色)。区間が無い印は入れない。同じ区間に印が 2 つ在れば、後の物。
    /// 印が無ければ、区間を見ずに空を返す (結果の一覧の覚えておく所が使う)
    public var validMarks: [UUID: LineMark.Color] {
        guard let marks, !marks.isEmpty else { return [:] }
        var latest: [UUID: LineMark.Color] = [:]
        for mark in marks { latest[mark.segmentID] = mark.color }
        var out: [UUID: LineMark.Color] = [:]
        for segment in segments where out[segment.id] == nil {
            if let color = latest[segment.id] { out[segment.id] = color }
        }
        return out
    }

    /// 区間 id の印の色 (無ければ nil)
    public func mark(forSegment id: UUID) -> LineMark.Color? {
        guard let marks, !marks.isEmpty, segments.contains(where: { $0.id == id }) else { return nil }
        return marks.last(where: { $0.segmentID == id })?.color
    }

    /// 区間 ids に、色 color の印を付ける (nil なら印を外す)。何か変えたら true。
    /// 同じ色の印が付いている区間・印の無い区間から外す時は、変えない。在らない区間は飛ばす
    @discardableResult
    public mutating func setMark(_ color: LineMark.Color?, forSegments ids: [UUID], date: Date = Date()) -> Bool {
        let existing = Set(segments.map(\.id))
        var marks = self.marks ?? []
        var changed = false
        var done = Set<UUID>()
        for id in ids where existing.contains(id) && done.insert(id).inserted {
            let current = marks.last(where: { $0.segmentID == id })?.color
            guard current != color else { continue }
            marks.removeAll { $0.segmentID == id }
            if let color { marks.append(LineMark(segmentID: id, color: color, date: date)) }
            changed = true
        }
        guard changed else { return false }
        self.marks = marks
        pruneMarks()
        return true
    }

    /// 区間が無くなった印と、同じ区間の 2 つ目からの印 (前の物) を捨てる (印が空になったら nil にする。
    /// 空の配列を書かないため)
    public mutating func pruneMarks() {
        guard let marks else { return }
        let existing = Set(segments.map(\.id))
        var seen = Set<UUID>()
        var kept: [LineMark] = []
        // 後の物を残すので、後ろから見る
        for mark in marks.reversed() where existing.contains(mark.segmentID) && seen.insert(mark.segmentID).inserted {
            kept.append(mark)
        }
        kept.reverse()
        self.marks = kept.isEmpty ? nil : kept
    }
}
