/// 部品を横に並べ、入りきらない部品を、まとまりごと次の行へ送る時の、行の分け方。
/// 画面の並べ方 (Sources/Kikimimi/Views/WrappingRow.swift) が使う。数だけの計算なので、ここに置いて試験する。
public enum RowWrap {
    /// 幅を比べる時の、数えないずれ (pt)。小数の丸めで、ちょうど入る部品が次の行へ送られないようにする
    public static let tolerance = 0.5

    /// 部品を、前から順に行へ入れる。行に入りきらない部品は、次の行の始めに送る。
    /// - Parameters:
    ///   - widths: 部品ごとの、行に入れる時の幅 (伸び縮みする部品は、いちばん狭い幅)
    ///   - available: 行に使える幅
    ///   - spacing: 部品の間
    ///   - maxLines: 行の数の上限 (1 より小さい値は 1 とみなす)。上限の行では、入りきらない部品も、その行に並べる
    ///     (とても狭い幅で高さを尋ねられた時に、行が際限なく増えないように)
    /// - Returns: 行ごとの、部品の番号 (widths の添え字)。部品が無ければ、空
    public static func lines(widths: [Double], available: Double, spacing: Double, maxLines: Int) -> [[Int]] {
        guard !widths.isEmpty else { return [] }
        let limit = max(1, maxLines)
        var lines: [[Int]] = []
        var current: [Int] = []
        var used = 0.0
        for (index, width) in widths.enumerated() {
            if current.isEmpty {
                // 行の始めの部品は、使える幅より広くても、その行に置く (置く行がほかに無い)
                current = [index]
                used = width
                continue
            }
            let next = used + spacing + width
            if next <= available + tolerance || lines.count >= limit - 1 {
                current.append(index)
                used = next
            } else {
                lines.append(current)
                current = [index]
                used = width
            }
        }
        lines.append(current)
        return lines
    }
}
