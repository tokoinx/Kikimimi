import KikimimiCore
import SwiftUI

/// 部品を横に並べ、入りきらない部品を、まとまりごと次の行へ送る並べ方。
///
/// 使う所: 字つきのボタン・チェック・数の見出しのように、「1 つの部品の中では折らない・切らない」物を並べる行。
/// 中の部品には `.lineLimit(1).fixedSize()` を付けておく。行に入らない時は、部品ごと次の行へ送るので、
/// 語の途中で折れず、窓の右へも出ない (HStack は、入らない時に、字を折るか、行ごと外へはみ出す)。
///
/// - 余りの幅を使う部品 (検索の欄・題) には `.wrapFlexible(minWidth:maxWidth:)` を付ける。
///   行に入れるかどうかは minWidth で決め、入れた後は、行の余りを maxWidth まで使う。
///   部品のちょうどの幅が minWidth より狭い時は、ちょうどの幅で決める (短い題が、場所を取りすぎないように)。
///   検索の欄のように、いつも minWidth が要る部品は、部品のほうにも `.frame(minWidth:)` を付けておく。
/// - まとまりのまま送りたい物 (チェックの 4 つなど) は、中に `WrappingRow` をもう 1 つ入れる。
///   外の行に入らない時は、まとまりごと次の行へ送られ、その行にも入らない時にだけ、中で折り返す。
/// - `alignment: .trailing` の行は、与えられた幅を全部使い、中身を右に寄せる (右寄せのボタンの行)。
/// - 行の数は `maxLines` まで。上限の行には、入りきらなくても残りを全部並べる。
///   上限が無いと、macOS が列のいちばん小さい高さを (とても狭い幅で) 尋ねた時に、行が部品の数だけ増えた高さを答え、
///   詳細の列が窓より高くなる (2026-12-14 の、窓の上下が切れた不具合と同じ形)。
///
/// 行の分け方 (数だけの計算) は KikimimiCore の `RowWrap` に在り、`RowWrapTests` が試験する。
/// ViewThatFits と違い、候補をいくつも作って測り直す事はしない (部品を 1 度ずつ測るだけ)。
struct WrappingRow: Layout {
    /// 行の中での、横の寄せ方
    enum LineAlignment {
        case leading
        case trailing
    }

    /// 部品の間
    var spacing: CGFloat = 12
    /// 行の間
    var lineSpacing: CGFloat = 8
    /// 行の数の上限
    var maxLines: Int = 2
    /// 行の中での、横の寄せ方
    var alignment: LineAlignment = .leading
    /// true: 行の中の部品を、字の 1 行目の底でそろえる。false: 行の高さの中央にそろえる
    var baseline = false

    /// 並べた結果 (幅ごとに覚える)
    struct Arrangement {
        struct Item {
            var index: Int
            /// 行の始めからの位置
            var x: CGFloat
            var y: CGFloat
            /// 部品に渡す幅と高さ
            var width: CGFloat
            var height: CGFloat
        }

        struct Line {
            var items: [Item]
            var width: CGFloat
        }

        var lines: [Line] = []
        var size = CGSize.zero
        var firstBaseline: CGFloat = 0
        var lastBaseline: CGFloat = 0
    }

    struct Cache {
        /// 部品ごとの、ちょうどの大きさ
        var ideal: [CGSize] = []
        /// 使える幅ごとの、並べた結果
        var arrangements: [Double: Arrangement] = [:]
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        arrangement(width: proposal.width, subviews: subviews, cache: &cache).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let arranged = arrangement(width: bounds.width, subviews: subviews, cache: &cache)
        for line in arranged.lines {
            let offset = alignment == .trailing ? max(0, bounds.width - line.width) : 0
            for item in line.items {
                subviews[item.index].place(
                    at: CGPoint(x: bounds.minX + offset + item.x, y: bounds.minY + item.y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: item.width, height: item.height)
                )
            }
        }
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Subviews, cache: inout Cache) -> CGFloat? {
        // 字の底でそろえる行は、外の行にも、1 行目 (終わりの行) の字の底を教える (行を入れ子にした時に、外でもそろう)
        guard baseline, !subviews.isEmpty else { return nil }
        let arranged = arrangement(width: bounds.width, subviews: subviews, cache: &cache)
        if guide == .firstTextBaseline { return bounds.minY + arranged.firstBaseline }
        if guide == .lastTextBaseline { return bounds.minY + arranged.lastBaseline }
        return nil
    }

    /// 使える幅に並べる。width が nil (ちょうどの大きさを尋ねられた時) と無限大の時は、1 行に並べる
    private func arrangement(width proposed: CGFloat?, subviews: Subviews, cache: inout Cache) -> Arrangement {
        let available = Double(proposed ?? .infinity)
        if let found = cache.arrangements[available] { return found }
        if cache.ideal.count != subviews.count {
            cache.ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        }
        let flexible = subviews.map { $0[WrapFlexibleKey.self] }
        // 行に入れるかどうかを決める幅: ふつうの部品は、ちょうどの幅。余りを使う部品は、いちばん狭い幅
        let breaking: [Double] = subviews.indices.map { index in
            let ideal = Double(cache.ideal[index].width)
            guard let flex = flexible[index], let minWidth = flex.minWidth else { return ideal }
            return min(Double(minWidth), ideal)
        }
        let lines = RowWrap.lines(widths: breaking, available: available, spacing: Double(spacing), maxLines: maxLines)

        var arranged = Arrangement()
        var y: CGFloat = 0
        var widest: CGFloat = 0
        for (lineNumber, line) in lines.enumerated() {
            // 1. 部品ごとの幅: 余りを使う部品に、行の余りを前から順に渡す
            var widths = line.map { CGFloat(breaking[$0]) }
            if available.isFinite {
                var leftover = CGFloat(available) - widths.reduce(0, +) - spacing * CGFloat(line.count - 1)
                if leftover > 0 {
                    for (position, index) in line.enumerated() {
                        guard let flex = flexible[index], leftover > 0 else { continue }
                        let extra = min(leftover, max(0, flex.maxWidth - widths[position]))
                        widths[position] += extra
                        leftover -= extra
                    }
                } else if leftover < 0, line.count == 1 {
                    // 1 つだけで行より広い部品は、行の幅に収める (中の WrappingRow は折り返し、字は「…」で省かれる)
                    widths[0] = max(0, CGFloat(available))
                }
            }
            // 2. 部品ごとの大きさと、字の底の位置
            var heights: [CGFloat] = []
            var ascents: [CGFloat] = []
            for (position, index) in line.enumerated() {
                let dimensions = subviews[index].dimensions(in: ProposedViewSize(width: widths[position], height: nil))
                heights.append(dimensions.height)
                ascents.append(baseline ? dimensions[VerticalAlignment.firstTextBaseline] : dimensions.height / 2)
            }
            // 3. 行の高さと、縦の位置 (字の底、または中央でそろえる)
            let ascent = ascents.max() ?? 0
            let descent = zip(heights, ascents).map { $0 - $1 }.max() ?? 0
            var items: [Arrangement.Item] = []
            var x: CGFloat = 0
            for (position, index) in line.enumerated() {
                items.append(Arrangement.Item(index: index, x: x, y: y + ascent - ascents[position],
                                              width: widths[position], height: heights[position]))
                x += widths[position] + spacing
            }
            let lineWidth = x - spacing
            arranged.lines.append(Arrangement.Line(items: items, width: lineWidth))
            widest = max(widest, lineWidth)
            if lineNumber == 0 { arranged.firstBaseline = y + ascent }
            arranged.lastBaseline = y + ascent
            y += ascent + descent + lineSpacing
        }
        let height = lines.isEmpty ? 0 : y - lineSpacing
        // 右に寄せる行は、与えられた幅を全部使う (中身を右端に置くため)。左に寄せる行は、中身の幅だけ
        let width = alignment == .trailing && available.isFinite ? max(CGFloat(available), widest) : widest
        arranged.size = CGSize(width: width, height: height)
        // 窓の幅を引いて変えている間は、幅ごとの結果がたまるので、多くなったら捨てる
        if cache.arrangements.count >= 16 { cache.arrangements.removeAll(keepingCapacity: true) }
        cache.arrangements[available] = arranged
        return arranged
    }
}

/// WrappingRow の中で、行の余りの幅を使う部品の、幅の決まり
struct WrapFlexible: Equatable {
    /// 行に入れるかどうかを決める、いちばん狭い幅 (nil なら、部品のちょうどの幅)。部品のちょうどの幅のほうが狭ければ、そちらを使う
    var minWidth: CGFloat?
    /// 余りを使っても、これより広げない
    var maxWidth: CGFloat
}

private struct WrapFlexibleKey: LayoutValueKey {
    static let defaultValue: WrapFlexible? = nil
}

extension View {
    /// WrappingRow の中で、行の余りの幅を使う部品にする (検索の欄・題など)。
    /// minWidth まで縮めても行に入らない時に、次の行へ送られる。行に入った後は、余りを maxWidth まで使う。
    /// 右に寄せる WrappingRow (alignment: .trailing) に付けると、余りを使って、中身が行の右端に寄る
    func wrapFlexible(minWidth: CGFloat? = nil, maxWidth: CGFloat = .infinity) -> some View {
        layoutValue(key: WrapFlexibleKey.self, value: WrapFlexible(minWidth: minWidth, maxWidth: maxWidth))
    }
}
