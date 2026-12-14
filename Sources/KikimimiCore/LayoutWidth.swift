/// 確認 (--selftest-ui-load) の LAYOUT CHECK の、横の見張りの数だけの計算。
/// 画面の部品を読む側は Sources/Kikimimi/UILoadLayoutWidth.swift。ここは、数を比べるだけなので、ここに置いて試験する。
public enum LayoutWidth {
    /// 部品の左右が、入れ物の左右から出ていると数えない幅 (pt。小数の丸めのずれ)
    public static let slack = 0.5
    /// 右の端が「そろっている」とみなす差 (pt)
    public static let alignment = 1.0
    /// 左の列の幅が、頼んだ幅と同じとみなす差 (pt)
    public static let widthMatch = 1.0

    /// 部品の右端が、入れ物の右端を越えた pt (ゆるみの中なら 0)
    public static func pastRight(itemMaxX: Double, edge: Double, slack: Double = LayoutWidth.slack) -> Double {
        let past = itemMaxX - edge
        return past > slack ? past : 0
    }

    /// 部品の左端が、入れ物の左端を越えた (左へ出た) pt (ゆるみの中なら 0)
    public static func pastLeft(itemMinX: Double, edge: Double, slack: Double = LayoutWidth.slack) -> Double {
        let past = edge - itemMinX
        return past > slack ? past : 0
    }

    /// 求める幅が、使える幅を超えた pt (ゆるみの中なら 0)。列が求める幅・薄い字の幅に使う
    public static func excess(_ asks: Double, over available: Double, slack: Double = LayoutWidth.slack) -> Double {
        let over = asks - available
        return over > slack ? over : 0
    }

    /// 2 つの位置がそろっているか (差が within 以内)
    public static func aligned(_ a: Double, _ b: Double, within: Double = LayoutWidth.alignment) -> Bool {
        abs(a - b) <= within
    }

    /// 窓の座標の pt を、出力の行に書く整数にする (四捨五入)
    public static func points(_ value: Double) -> Int {
        Int(value.rounded())
    }
}

/// 横の見張りが見つけた問題の集め方: 同じ場面の同じ種類 (key) は、いちばん大きい 1 つにまとめる。
/// 初めて見た順に並べ、多い時は初めの limit 個と、残りの数を書く
public struct LayoutProblems {
    public struct Entry: Equatable {
        public let key: String
        public let amount: Double
        public let text: String
    }

    public private(set) var entries: [Entry] = []
    private var index: [String: Int] = [:]

    public init() {}

    /// 問題を 1 つ足す。同じ key が在れば、amount が大きい時だけ置き換える (並びの場所は、初めて見た時のまま)
    public mutating func add(key: String, amount: Double, text: String) {
        if let i = index[key] {
            if amount > entries[i].amount { entries[i] = Entry(key: key, amount: amount, text: text) }
            return
        }
        index[key] = entries.count
        entries.append(Entry(key: key, amount: amount, text: text))
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var count: Int { entries.count }

    /// 出力の文: 初めの limit 個と、残りが在れば「… and N more」
    public func texts(limit: Int) -> [String] {
        let shown = entries.prefix(max(0, limit)).map(\.text)
        let rest = entries.count - shown.count
        return rest > 0 ? shown + ["… and \(rest) more width problems"] : shown
    }
}
