// LAYOUT CHECK の段 2 の、横の見張り (窓の中身が、窓の幅・列の幅に収まっているか)。
//
// 見る物は 4 つ (どれも、いちばん小さい窓で、画面の言語 × 左の列の幅 × 結果ごと):
// W1 横のはみ出し: 列の入れ物 (LayoutWatch.hostViews) が窓の左右へ出ていない・列が求める幅が列の幅を超えない・
//    列の中の葉の部品 (子の無い NSView) の左右が、その列の左右の中に在る。
//    SwiftUI の字 (Text) は、1 つずつ CGDrawingView という葉になる (2026-12-14 に測った)。字が窓の右へ出ると、この葉が列の右端を超える。
// W2 操作の列のボタン: 印 (SelfTestMark.transcriptControls) の枠の高さに在るボタンの、そろえる時の枠が、印の枠の左右の中に在り、
//    いちばん右のボタンの右端が、印の枠の右端にそろっている。
// W3 欄の薄い字 (placeholder): 薄い字の幅が、欄が字を描く幅を超えない。
// W4 左の列の幅を変える・たたむ動き (段 2 の本体 layoutLanguagesStep が行い、ここの助けを使う)。
// 数だけの比べ方は KikimimiCore の LayoutWidth・LayoutProblems に在る (試験つき)。

import AppKit
import Foundation
import KikimimiCore

/// 横の見張りの、見た物の数と、いちばん余りが小さかった所 (通った時も、後で比べるために書く)
struct WidthTally {
    var scenes = 0
    var leaves = 0
    var buttons = 0
    var placeholders = 0
    /// 操作の列の印が見つからなかった場面の数 (操作の列が無い場面。W2 は見ない)
    var controlsMissing = 0
    /// W1c: 列の右端までの余りがいちばん小さい葉
    var tightestLeaf: (margin: Double, text: String)?
    /// W3: 欄の余りがいちばん小さい所
    var tightestField: (margin: Double, text: String)?
    /// W5: 見た見出しの葉の数と、見出しの目印が見つからなかった場面の数
    var headerLeaves = 0
    var headerMissing = 0
    /// W5: 見出しの中で、いちばん高かった葉
    var tallestHeaderLeaf: (height: Double, text: String)?
    /// W5: 見出しの葉の高さごとの数 (0.5 pt に丸めた高さ → 数)。「1 行の上限」を測って決め直す時に使う
    var headerHeights: [Double: Int] = [:]
    /// W5: 見出しが 1 行を超えた場面の数 (言語ごと。出た順)
    var headerWrapped: [(language: String, count: Int)] = []
}

@MainActor
enum LayoutWidthWatch {
    /// 見えない助けの部品 (クラスの名前に含む字)。はみ出しには数えない。
    /// KeyViewProxy は、列の左へ 11〜32 pt 出た枠を持つ事を測ってある (見えないので、はみ出しではない)。
    /// SelfTestMarkNSView は、確認が置く見えない目印 (SelfTestMark.swift)。部品の後ろに同じ大きさで置くので、
    /// 見出しの目印を葉に数えると、見出し全体の高さを 1 つの字の高さと取り違える (2026-12-14 に、それで 38.5 pt と出た)
    static let helperClasses = ["KeyViewProxy", "_NSSplitViewCollapsedInteractionsView", "_PlatformDraggingDestinationView",
                                "SelfTestMarkNSView"]

    /// W5: 見出しの字の葉 1 つの、1 行の高さの上限 (pt)。これより高い葉は、語の途中で折れて 2 行以上になっている。
    /// 2026-12-14 に測った値の間に置く (直す前の画面、13 の言語 × 左の列 3 つの幅 × 3 つの結果):
    /// 折れていない葉の高さは 16.5・20.5・22.5 pt (いちばん高い 22.5 pt)、折れた葉は 33.5・37.5 pt (いちばん低い 33.5 pt)
    /// (ほかの頼みで測った値でも、1 行の字の葉は 16.5 pt、折れた葉は 33.5〜38 pt)
    static let headerOneLine = 30.0

    /// メインの窓の、左の列と詳細の列を分ける部品
    static func splitView(in window: NSWindow) -> NSSplitView? {
        guard let content = window.contentView else { return nil }
        return SelfTestUI.descendants(of: content).compactMap { $0 as? NSSplitView }.first
    }

    /// 左の列の幅 (たたんでいれば 0。分ける部品が無ければ nil)
    static func sidebarWidth(in window: NSWindow) -> Double? {
        guard let split = splitView(in: window), let first = split.subviews.first else { return nil }
        return split.isSubviewCollapsed(first) ? 0 : Double(first.frame.width)
    }

    /// 画面の上の枠の、窓の左からの左端と右端 (pt)
    static func xRange(_ frame: NSRect, in window: NSWindow) -> (min: Double, max: Double) {
        (Double(frame.minX - window.frame.minX), Double(frame.maxX - window.frame.minX))
    }

    /// クラスの名前の、短い形 (モジュールの名前と、<…> の中を除く)
    static func shortName(of view: NSView) -> String {
        var name = String(describing: type(of: view))
        if let open = name.firstIndex(of: "<") { name = String(name[..<open]) }
        if let dot = name.lastIndex(of: ".") { name = String(name[name.index(after: dot)...]) }
        return name
    }

    private static func isHelper(_ view: NSView) -> Bool {
        let name = String(describing: type(of: view))
        return helperClasses.contains { name.contains($0) }
    }

    /// 部品が入っている列の呼び名 (左の列・詳細の列。どちらでもなければ、いちばん内側の入れ物の名前)
    private static func column(of view: NSView, hosts: [NSView]) -> String {
        let containing = hosts.filter { view.isDescendant(of: $0) }
        let named = containing.map { LayoutWatch.columnName(of: $0) }
        if let known = named.last(where: { $0 == "sidebar column" || $0 == "detail column" }) { return known }
        return named.last ?? "window"
    }

    /// 1 つの場面で W1〜W3 を見て、問題を足し、数える。
    /// scene は出力の行の頭 (例: "de (sidebar 360, finished bilingual result)")、key は同じ場面をまとめる鍵
    static func look(window: NSWindow, scene: String, key: String, problems: inout LayoutProblems, tally: inout WidthTally) {
        guard let content = window.contentView else { return }
        let p = LayoutWidth.points
        tally.scenes += 1
        let hosts = LayoutWatch.hostViews(in: content)
        let hostIDs = Set(hosts.map(ObjectIdentifier.init))
        let windowWidth = Double(window.frame.width)

        // W5 のために、詳細の列の葉 (W1c と同じ歩き方で集めた物) を覚えておく
        var detailLeaves: [NSView] = []
        // W1: 列ごと
        for host in hosts {
            let column = LayoutWatch.columnName(of: host)
            let range = xRange(SelfTestUI.screenFrame(of: host), in: window)
            // (a) 入れ物が、窓の左右へ出ていない
            let outLeft = LayoutWidth.pastLeft(itemMinX: range.min, edge: 0)
            let outRight = LayoutWidth.pastRight(itemMaxX: range.max, edge: windowWidth)
            if outLeft > 0 || outRight > 0 {
                problems.add(key: "\(key)|W1a|\(column)", amount: max(outLeft, outRight),
                             text: "\(scene): the \(column) spans \(p(range.min))…\(p(range.max)) pt, outside the window"
                                + " (0…\(p(windowWidth)) pt): \(p(outLeft)) pt at the left, \(p(outRight)) pt at the right")
            }
            // (b) 列が求める幅が、列の幅を超えない
            let width = range.max - range.min
            let asks = Double(host.fittingSize.width)
            let over = LayoutWidth.excess(asks, over: width)
            if over > 0 {
                problems.add(key: "\(key)|W1b|\(column)", amount: over,
                             text: "\(scene): the \(column) asks for \(p(asks)) pt of width, \(p(over)) pt more than it has (\(p(width)) pt)")
            }
            // (c) 葉の部品の左右が、列の左右の中に在る
            var worstRight: (past: Double, text: String)?
            var worstLeft: (past: Double, text: String)?
            func walk(_ view: NSView) {
                if view.isHidden || view is NSScrollView || isHelper(view) { return }
                // 別の入れ物 (列) の中は、その列の回で見る
                if view !== host, hostIDs.contains(ObjectIdentifier(view)) { return }
                if view.subviews.isEmpty {
                    let frame = SelfTestUI.screenFrame(of: view)
                    guard frame.width > 0, frame.height > 0 else { return }
                    tally.leaves += 1
                    if column == "detail column" { detailLeaves.append(view) }
                    let leaf = xRange(frame, in: window)
                    let name = shortName(of: view)
                    let margin = range.max - leaf.max
                    if margin < (tally.tightestLeaf?.margin ?? .infinity) {
                        tally.tightestLeaf = (margin, "\(p(margin)) pt (\(scene): the \(column), a \(name) ends at \(p(leaf.max)) pt,"
                                                  + " the column at \(p(range.max)) pt)")
                    }
                    let right = LayoutWidth.pastRight(itemMaxX: leaf.max, edge: range.max)
                    if right > (worstRight?.past ?? 0) {
                        worstRight = (right, "\(scene): the \(column): a \(name) ends at \(p(leaf.max)) pt,"
                                      + " \(p(right)) pt past the right edge of the column (\(p(range.max)) pt)")
                    }
                    let left = LayoutWidth.pastLeft(itemMinX: leaf.min, edge: range.min)
                    if left > (worstLeft?.past ?? 0) {
                        worstLeft = (left, "\(scene): the \(column): a \(name) starts at \(p(leaf.min)) pt,"
                                     + " \(p(left)) pt past the left edge of the column (\(p(range.min)) pt)")
                    }
                    return
                }
                for child in view.subviews {
                    walk(child)
                }
            }
            walk(host)
            if let worstRight { problems.add(key: "\(key)|W1c|\(column)|right", amount: worstRight.past, text: worstRight.text) }
            if let worstLeft { problems.add(key: "\(key)|W1c|\(column)|left", amount: worstLeft.past, text: worstLeft.text) }
        }

        // W5: 見出しの字が 1 行のままか (葉ごとに見る。見出しが題の行と数の行に折り返すのはよい。葉が 2 行の高さになるのが問題)
        if let header = SelfTestMark.frame(of: SelfTestMark.transcriptHeader, in: window) {
            var tallest: (height: Double, name: String)?
            for leaf in detailLeaves {
                let frame = SelfTestUI.screenFrame(of: leaf)
                guard header.contains(NSPoint(x: frame.midX, y: frame.midY)) else { continue }
                let height = Double(frame.height)
                tally.headerLeaves += 1
                tally.headerHeights[(height * 2).rounded() / 2, default: 0] += 1
                if height > (tally.tallestHeaderLeaf?.height ?? -1) {
                    tally.tallestHeaderLeaf = (height, "\(String(format: "%.1f", height)) pt (\(scene): a \(shortName(of: leaf)))")
                }
                if height > (tallest?.height ?? -1) { tallest = (height, shortName(of: leaf)) }
            }
            if let tallest, LayoutWidth.excess(tallest.height, over: headerOneLine) > 0 {
                problems.add(key: "\(key)|W5", amount: tallest.height,
                             text: "\(scene): the header: a \(tallest.name) is \(p(tallest.height)) pt high, more than one line"
                                + " (at most \(p(headerOneLine)) pt)")
                let language = String(scene.prefix { $0 != " " })
                if let i = tally.headerWrapped.firstIndex(where: { $0.language == language }) {
                    tally.headerWrapped[i].count += 1
                } else {
                    tally.headerWrapped.append((language, 1))
                }
            }
        } else {
            tally.headerMissing += 1
        }

        // W2: 操作の列のボタンの左右
        if let mark = SelfTestMark.frame(of: SelfTestMark.transcriptControls, in: window) {
            let row = xRange(mark, in: window)
            let inRow = SelfTestUI.buttons(in: window).filter { button in
                let frame = SelfTestMark.alignmentFrame(of: button)
                return frame.midY >= mark.minY && frame.midY <= mark.maxY
                    && column(of: button, hosts: hosts) == "detail column"
            }
            tally.buttons += inRow.count
            var worst: (past: Double, text: String)?
            var rightmost: Double?
            for button in inRow {
                let frame = xRange(SelfTestMark.alignmentFrame(of: button), in: window)
                rightmost = max(rightmost ?? -.infinity, frame.max)
                let right = LayoutWidth.pastRight(itemMaxX: frame.max, edge: row.max)
                let left = LayoutWidth.pastLeft(itemMinX: frame.min, edge: row.min)
                let past = max(right, left)
                if past > (worst?.past ?? 0) {
                    let title = SelfTestUI.title(of: button)
                    let name = "a \(shortName(of: button))" + (title.isEmpty ? "" : " \"\(title)\"")
                    worst = (past, right >= left
                        ? "\(scene): the controls row: \(name) ends at \(p(frame.max)) pt, \(p(right)) pt past the right edge of the row (\(p(row.max)) pt)"
                        : "\(scene): the controls row: \(name) starts at \(p(frame.min)) pt, \(p(left)) pt past the left edge of the row (\(p(row.min)) pt)")
                }
            }
            if let worst { problems.add(key: "\(key)|W2|inside", amount: worst.past, text: worst.text) }
            if let rightmost, !LayoutWidth.aligned(rightmost, row.max) {
                let gap = rightmost - row.max
                problems.add(key: "\(key)|W2|aligned", amount: abs(gap),
                             text: "\(scene): the controls row: the rightmost button ends at \(p(rightmost)) pt,"
                                + " \(p(abs(gap))) pt \(gap > 0 ? "right" : "left") of the right edge of the row (\(p(row.max)) pt)")
            }
        } else {
            tally.controlsMissing += 1
        }

        // W3: 欄の薄い字
        for field in SelfTestUI.editableFields(in: window) {
            let placeholder = field.placeholderString ?? field.placeholderAttributedString?.string ?? ""
            guard !placeholder.isEmpty else { continue }
            let font = field.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
            let textWidth = Double(ceil((placeholder as NSString).size(withAttributes: [.font: font]).width))
            let drawing = Double(field.cell?.drawingRect(forBounds: field.bounds).width ?? field.bounds.width)
            tally.placeholders += 1
            let place = column(of: field, hosts: hosts)
            let margin = drawing - textWidth
            if margin < (tally.tightestField?.margin ?? .infinity) {
                tally.tightestField = (margin, "\(p(margin)) pt (\(scene): the \(place), \"\(placeholder)\" \(p(textWidth)) pt"
                                           + " in \(p(drawing)) pt)")
            }
            let over = LayoutWidth.excess(textWidth, over: drawing)
            if over > 0 {
                problems.add(key: "\(key)|W3|\(place)|\(placeholder)", amount: over,
                             text: "\(scene): the \(place): the placeholder \"\(placeholder)\" is \(p(textWidth)) pt wide,"
                                + " \(p(over)) pt more than the field draws (\(p(drawing)) pt)")
            }
        }
    }
}

extension LoadRun {
    /// 左の列の幅を頼み (分ける部品の setPosition)、落ち着かせて、実際の幅を返す (分ける部品が無ければ nil)。
    /// 画面の言語を変えた直後は、窓の中身が作り直される途中で、頼んだ幅が前の幅に戻される事がある
    /// (2026-12-14 に、360 → 220 を頼んで 360 のままだったのを見た)。そこで、頼んだ幅にならなければ、3 回まで頼み直す。
    /// いちばん狭い幅より狭く頼むと、AppKit は左の列をたたむ (0 になる) ので、その時は頼み直さない
    func setSidebarWidth(_ width: Double, in window: NSWindow) async -> Double? {
        var got: Double?
        for _ in 0..<3 {
            // 窓の中身が作り直されると、分ける部品も替わるので、毎回探す
            guard let split = LayoutWidthWatch.splitView(in: window) else { return nil }
            split.setPosition(CGFloat(width), ofDividerAt: 0)
            await settle()
            got = LayoutWidthWatch.sidebarWidth(in: window)
            if let got, got == 0 || LayoutWidth.aligned(got, width, within: LayoutWidth.widthMatch) { break }
        }
        return got
    }

    /// 左の列をたたむ・戻す (分ける部品の delegate が NSSplitViewController の時、その初めの項目の isCollapsed を変える)。
    /// 窓が前面でなくても動く形 (NSApp.sendAction の toggleSidebar は、窓がキーでないと届かないので使わない)。
    /// 出来なければ、その理由を返す
    func setSidebarCollapsed(_ collapsed: Bool, in window: NSWindow) async -> String? {
        guard let split = LayoutWidthWatch.splitView(in: window) else { return "no split view in the window" }
        guard let controller = split.delegate as? NSSplitViewController else {
            return "the split view's delegate is \(split.delegate.map { "\(type(of: $0))" } ?? "none"), not an NSSplitViewController"
        }
        guard let item = controller.splitViewItems.first else { return "the split view controller has no items" }
        item.isCollapsed = collapsed
        await settle()
        // たたむ動きが、少し遅れて終わる事があるので、1 秒まで待つ
        _ = await SelfTestUI.wait(seconds: 1) { item.isCollapsed == collapsed }
        await settle()
        return nil
    }
}
