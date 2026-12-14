// 画面の重さの確認 (--selftest-ui-load) の、「窓の中身が、窓の高さに収まっているか」の見張り (LAYOUT CHECK)。
//
// メインの窓は NavigationSplitView で、左の列と詳細の列が、それぞれ別の NSHostingView に入っている。
// macOS は列ごとに「いちばん小さい大きさ」を、とても狭い幅で尋ねる。その時、行の上限が無い Text に
// .fixedSize(horizontal: false, vertical: true) が付いていると、1 字ずつ折れた高さを答え、それが列のいちばん小さい高さになる。
// それが窓の高さを超えると、列は窓より高く並び、上と下が窓の外へ出る (題・再生・操作の列が見えなくなる)。
// 2026-12-14 に、ドイツ語・窓 1200x800 で、詳細の列が y −300…1048 (高さ 1348) に並んだのを測った。
//
// 見張りは 2 つ:
// 1. 落ち着いた場面ごと (LoadRun.settle() の終わりと、絵を残す直前) に、見えている窓の NSHostingView が
//    窓の外へ出ていないかを見る (look)。絵を残す直前だけは、部品が求める高さ (fittingSize) も見て、
//    「アプリが許す、その窓のいちばん低い高さ」と比べる (いまの窓の高さと比べると、確認の窓 800 pt には収まるが
//    いちばん小さい窓 612 pt には収まらない形を見逃す。2026-12-14、直す前の日本語で、詳細の列が 719 pt を求めていた)。
//    いちばん低い高さを使うのはメインの窓だけで、ほかの窓は、いまの高さと比べる (訳は smallestHeight(of:) の注釈)。
// 2. 確認の終わりに、いちばん小さい窓で、画面の言語を全部回して見る (LoadRun.layoutCheck の段 2)。

import AppKit
import Foundation
import KikimimiCore

/// 窓の中の、SwiftUI の中身を持つ部品 (NSHostingView) が、窓の高さに収まっているかを見て、破れた形を覚える。
/// 確認 (--selftest-ui-load) の時だけ働く。ふだんの起動では何もしない
@MainActor
enum LayoutWatch {
    /// これ以下のずれは数えない (pt)
    /// (変わらない値なので、どこから読んでもよい。中の struct の計算からも読む)
    nonisolated static let tolerance = 1.0

    /// 部品 1 つを見た結果
    struct HostSeen {
        /// 列の呼び名 (sidebar column など)
        let column: String
        /// 部品の高さ (pt)
        let height: Double
        /// 窓の上へ出た pt (出ていなければ 0)
        let outTop: Double
        /// 窓の下へ出た pt (出ていなければ 0)
        let outBottom: Double
        /// 部品が求める高さ (fittingSize。測らなかった時は nil)
        let asks: Double?

        /// 決まり 1 (位置) が破れているか
        var isOutside: Bool { outTop > LayoutWatch.tolerance || outBottom > LayoutWatch.tolerance }
    }

    /// 窓 1 つを見た結果
    struct WindowSeen {
        let window: NSWindow
        /// 窓の呼び名
        let name: String
        /// 窓の高さ (pt)
        let height: Double
        /// アプリが許す、この窓のいちばん低い高さ (pt)。メインの窓だけ 612 pt で、ほかの窓は、いまの高さ (smallestHeight(of:) の注釈)
        let smallestHeight: Double
        let hosts: [HostSeen]

        /// 決まり 2 (求める高さ) が破れている部品か。いまの高さでなく、いちばん低い高さと比べる
        /// (窓をいちばん小さくした時に、はじめて窓の外へ出る形も見つけるため)
        func asksTooMuch(_ host: HostSeen) -> Bool {
            guard let asks = host.asks else { return false }
            return asks > smallestHeight + LayoutWatch.tolerance
        }
    }

    /// 破れた形 1 つ (同じ形は 1 つに数え、見た回数を足す)
    struct Form {
        let key: String
        let window: String
        let column: String
        let height: Double
        let windowHeight: Double
        /// その窓のいちばん低い高さ
        let smallestHeight: Double
        let outTop: Double
        let outBottom: Double
        /// 決まり 2 だけで破れた形か
        let onlyAsks: Bool
        let firstScene: String
        /// 初めて見た時の、その窓の部品ごとの求める高さ (例: "sidebar column 806 pt, detail column 1349 pt")
        let asking: String
        var count: Int
    }

    /// いちばん新しい場面の名前 (LoadRun.live の文)
    static var scene = ""
    /// 見た回数
    private(set) static var looks = 0
    /// 窓ごとの、見た回数 (窓の呼び名 → 回数。出た順も覚える)
    private(set) static var looksByWindow: [(name: String, count: Int)] = []
    /// 求める高さも見た回数 (絵を残す直前の回)
    private(set) static var fittingLooks = 0
    /// 窓ごとの、いちばん低い高さ (初めに見た値。出た順)
    private(set) static var smallestByWindow: [(name: String, height: Double)] = []
    /// 破れた形 (初めて見た順)
    private(set) static var forms: [Form] = []
    /// 止めている間は、look が何も覚えない (段 2 で、窓を小さくしている間など)
    static var paused = false

    /// 見えている窓を 1 回見て、覚える。fitting が true なら、部品が求める高さも見る (並べ直しを起こしうるので、
    /// 絵を残す直前だけで使う)。scene を渡すと、その名前で覚える (渡さなければ、いちばん新しい LoadRun.live の文)
    static func look(fitting: Bool = false, scene override: String? = nil) {
        guard UILoadHooks.isActive, !paused else { return }
        // 場面の名前がまだ無い (初めの LoadRun.live より前の) 時は、そう書く
        let sceneName = override ?? (scene.isEmpty ? "before the first named scene" : scene)
        looks += 1
        if fitting { fittingLooks += 1 }
        for seen in inspect(fitting: fitting) {
            if let i = looksByWindow.firstIndex(where: { $0.name == seen.name }) {
                looksByWindow[i].count += 1
            } else {
                looksByWindow.append((name: seen.name, count: 1))
            }
            if fitting, !smallestByWindow.contains(where: { $0.name == seen.name }) {
                smallestByWindow.append((name: seen.name, height: seen.smallestHeight))
            }
            for host in seen.hosts {
                let outside = host.isOutside
                let asksTooMuch = seen.asksTooMuch(host)
                guard outside || asksTooMuch else { continue }
                let shownHeight = outside ? host.height : host.asks ?? host.height
                let key = [seen.name, host.column, outside ? "out" : "asks", String(Int(shownHeight.rounded())),
                           String(Int(seen.height.rounded())), String(Int(seen.smallestHeight.rounded())),
                           String(Int(host.outTop.rounded())),
                           String(Int(host.outBottom.rounded()))].joined(separator: "|")
                if let i = forms.firstIndex(where: { $0.key == key }) {
                    forms[i].count += 1
                    continue
                }
                // 初めて見た形: どの列が高さを求めているかを書けるよう、その窓の部品ごとの求める高さも取る
                let asking = askingText(of: seen.window)
                forms.append(Form(key: key, window: seen.name, column: host.column, height: shownHeight,
                                  windowHeight: seen.height, smallestHeight: seen.smallestHeight, outTop: host.outTop, outBottom: host.outBottom,
                                  onlyAsks: !outside, firstScene: sceneName, asking: asking, count: 1))
            }
        }
    }

    /// 見えている窓ごとに、SwiftUI の中身を持つ部品の位置 (と、fitting なら求める高さ) を読む。何も覚えない
    static func inspect(fitting: Bool) -> [WindowSeen] {
        var result: [WindowSeen] = []
        for window in NSApplication.shared.windows where window.isVisible {
            guard let content = window.contentView else { continue }
            let height = Double(window.frame.height)
            var hosts: [HostSeen] = []
            for view in hostViews(in: content) {
                // 窓の座標に直す (左下が原点。上へ行くほど大きい)
                let rect = view.convert(view.bounds, to: nil)
                hosts.append(HostSeen(column: columnName(of: view), height: Double(rect.height),
                                      outTop: max(0, Double(rect.maxY) - height), outBottom: max(0, -Double(rect.minY)),
                                      asks: fitting ? Double(view.fittingSize.height) : nil))
            }
            result.append(WindowSeen(window: window, name: windowName(of: window), height: height,
                                     smallestHeight: smallestHeight(of: window), hosts: hosts))
        }
        return result
    }

    /// アプリが許す、その窓のいちばん低い高さ (pt)。メインの窓だけ、中身のいちばん小さい大きさ (contentMinSize) を
    /// 窓の枠に直した高さ (612 pt) にする。いまの高さより低くはしない。ほかの窓 (シート・チャットの窓・設定・ポップオーバー) は、いまの高さ。
    /// 訳: メインの窓の分割の列では、fittingSize が「いちばん小さい大きさ」を答える事を、値で確かめてある
    /// (13 の言語 × 2 つの列で、求める高さと、窓の外へ出た pt が合った)。シートの fittingSize は「ちょうどよい大きさ」で、
    /// シートはその大きさに作られるので、contentMinSize と比べても意味が無い (2026-12-14 に、行を直すシートが 308 pt を求め、
    /// いちばん低い高さ 276 pt と比べて誤って落ちた。いまの高さも 308 pt だった)。ほかの窓は、確かめていないので比べない
    static func smallestHeight(of window: NSWindow) -> Double {
        let height = Double(window.frame.height)
        let isMain = window.identifier?.rawValue.hasPrefix(MainWindow.id + "-") == true
        guard isMain, window.styleMask.contains(.resizable), window.contentMinSize.height > 0 else { return height }
        let smallest = window.frameRect(forContentRect: NSRect(origin: .zero, size: window.contentMinSize)).height
        return min(Double(smallest), height)
    }

    /// 窓の中身の、SwiftUI の中身を持つ部品 (クラスか、その親のクラスの名前に NSHostingView を含む物)。
    /// 隠れている部品と、スクロールする入れ物の中は見ない (スクロールする中身は、窓より高くてよい)
    static func hostViews(in content: NSView) -> [NSView] {
        var found: [NSView] = []
        func walk(_ view: NSView) {
            if view.isHidden { return }
            if isHost(view) { found.append(view) }
            if view is NSScrollView { return }
            for child in view.subviews {
                walk(child)
            }
        }
        walk(content)
        return found
    }

    /// そのクラスか、親のクラスの名前に NSHostingView を含むか
    private static func isHost(_ view: NSView) -> Bool {
        var current: AnyClass? = type(of: view)
        while let cls = current {
            if String(describing: cls).contains("NSHostingView") { return true }
            current = class_getSuperclass(cls)
        }
        return false
    }

    /// 列の呼び名 (クラスの名前から)
    static func columnName(of view: NSView) -> String {
        let name = String(describing: type(of: view))
        if name.contains("SidebarStyleContext") { return "sidebar column" }
        if name.contains("ContainerStyleContext") { return "detail column" }
        if name.contains("SheetContent") { return "sheet" }
        if name.contains("RootModifier") { return "window root" }
        return String(name.prefix(60))
    }

    /// 窓の呼び名 (identifier が在ればそれ、無ければクラスの名前)
    static func windowName(of window: NSWindow) -> String {
        if let id = window.identifier?.rawValue, !id.isEmpty { return id }
        return String(describing: type(of: window))
    }

    /// その窓の部品ごとの求める高さの文 (例: "sidebar column 806 pt, detail column 1349 pt")
    private static func askingText(of window: NSWindow) -> String {
        guard let content = window.contentView else { return "no content" }
        let parts = hostViews(in: content).map { "\(columnName(of: $0)) \(Int(Double($0.fittingSize.height).rounded())) pt" }
        return parts.isEmpty ? "no SwiftUI host" : parts.joined(separator: ", ")
    }

    /// 段 1 の出力の行と、失敗したか
    static func settledScenesReport() -> (lines: [String], failed: Bool) {
        let windows = looksByWindow.map { "\($0.name) \($0.count)" }.joined(separator: ", ")
        if forms.isEmpty {
            // いちばん低い高さと比べるのは、メインの窓だけ。ほかの窓は、その時の高さと比べている (smallestHeight(of:) の注釈)。
            // 行には、そのとおりに書く (ほかの窓の値を「いちばん低い高さ」として並べない)
            let smallest = smallestByWindow.filter { $0.name.hasPrefix(MainWindow.id + "-") }
                .map { "\($0.name) \(Int($0.height.rounded())) pt" }.joined(separator: ", ")
            return (["LAYOUT: every settled scene: ok (looked \(looks) times at \(looksByWindow.count) windows:"
                     + " \(windows.isEmpty ? "none" : windows);"
                     + " no SwiftUI host was outside its window by more than \(Int(tolerance)) pt,"
                     + " and at the \(fittingLooks) looks before a picture none asked for more than the smallest height"
                     + " of the main window (\(smallest.isEmpty ? "not seen" : smallest);"
                     + " in the other windows, more than the height they had))"], false)
        }
        var lines = ["LAYOUT: every settled scene: FAILED (\(forms.count) forms; looked \(looks) times at"
                     + " \(looksByWindow.count) windows: \(windows))"]
        for form in forms.prefix(8) {
            let what: String
            if form.onlyAsks {
                what = "asks for \(Int(form.height.rounded())) pt, but its window can be as low as"
                    + " \(Int(form.smallestHeight.rounded())) pt (it is \(Int(form.windowHeight.rounded())) pt now)"
            } else {
                what = "is \(Int(form.height.rounded())) pt high in a window of \(Int(form.windowHeight.rounded())) pt"
                    + " (\(Int(form.outTop.rounded())) pt out at the top, \(Int(form.outBottom.rounded())) pt at the bottom)"
            }
            lines.append("LAYOUT:   \(form.window): the \(form.column) \(what) at \(form.count) looks,"
                         + " first at \"\(form.firstScene)\"; asking: \(form.asking)")
        }
        if forms.count > 8 {
            lines.append("LAYOUT:   … and \(forms.count - 8) more forms")
        }
        return (lines, true)
    }
}

extension LoadRun {
    /// 窓の中身が窓の高さに収まっているかの確認 (LAYOUT CHECK)。段 1: ここまでの落ち着いた場面の全部。
    /// 段 2: いちばん小さい窓で、画面の言語を全部回す (`--load-only` の時は飛ばす)。
    /// 出力の行と、失敗したかを返す (失敗の時の終了コードは、保存の確認と同じ UILoadExit.library)
    func layoutCheck(screenshots: URL?, loadOnly: Bool) async -> (lines: [String], failed: Bool) {
        var lines: [String] = []
        var failedSteps: [String] = []
        let settled = LayoutWatch.settledScenesReport()
        lines += settled.lines
        if settled.failed { failedSteps.append("every settled scene") }
        if loadOnly {
            lines.append("LAYOUT: every screen language at the smallest window: skipped (load only)")
        } else {
            let languages = await layoutLanguagesStep(screenshots: screenshots)
            lines += languages.lines
            if languages.failed { failedSteps.append("every screen language at the smallest window") }
        }
        lines.append(failedSteps.isEmpty ? "LAYOUT CHECK OK" : "LAYOUT CHECK FAILED: " + failedSteps.joined(separator: ", "))
        return (lines, !failedSteps.isEmpty)
    }

    /// 段 2: アプリが許すいちばん小さい窓にして、画面の言語を順に切り替え、言語ごとに 3 つの結果
    /// (対訳の結果 → 文字起こし中の結果 → 理由の 1 行が出る日本語だけの結果。訳す先も日本語) を選んで、どの列も窓の高さに
    /// 収まる事を見る (対訳の結果の操作の列や、文字起こし中の進み具合の所にも、後から同じ形の文が足されうるため)。
    /// 理由の 1 行が出ている事と、絵 66 は、日本語だけの結果の時だけ。
    /// 左の列の幅 3 つ (220・260・360 pt) ごとに同じ事を行い、横の見張り (W1〜W4。UILoadLayoutWidth.swift) も見る。
    /// 理由の 1 行と絵 66 は、始める前の左の列の幅にいちばん近い幅の時 (前と同じ絵にする。ふつうは 220 pt)。
    /// 絵 67 は 360 pt の対訳の結果、絵 68 は 220 pt で一時のタグを付けた時。
    /// 終わったら全部を元に戻す (左の列の幅・一時のタグも)
    private func layoutLanguagesStep(screenshots: URL?) async -> (lines: [String], failed: Bool) {
        let title = "LAYOUT: every screen language at the smallest window:"
        // この段に掛かった時間 (CI の時間を見るため。確認のほかの所と同じ時計)
        let started = UILoadSelfTest.now()
        guard let window = MainWindow.all().first(where: { $0.isVisible }) else {
            return (["\(title) FAILED (no visible main window)"], true)
        }
        if let screenshots {
            try? FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        }
        // この段の間は、段 1 の見張りに数えない (段 1 は、もう報告した)
        LayoutWatch.paused = true
        defer { LayoutWatch.paused = false }
        var lines: [String] = []
        var problems: [String] = []
        let languageBefore = model.uiLanguage
        let frameBefore = window.frame
        let selectedBefore = model.selectedJob
        Self.live("layout: select the finished plain job")
        player.stopLine()
        model.select(donePlain)
        await settle()
        // アプリが許す、いちばん小さい窓 (左上の位置はそのまま)
        let smallest = window.frameRect(forContentRect: NSRect(origin: .zero, size: window.contentMinSize)).size
        var frame = frameBefore
        frame.origin.y += frame.height - smallest.height
        frame.size = smallest
        Self.live("layout: the smallest window")
        window.setFrame(frame, display: true)
        await settle()
        let got = window.frame.size
        let windowText = "\(Int(got.width.rounded()))x\(Int(got.height.rounded()))"
        lines.append("LAYOUT:   window asked \(Int(smallest.width.rounded()))x\(Int(smallest.height.rounded())), got \(windowText)")
        if abs(got.width - smallest.width) > LayoutWatch.tolerance || abs(got.height - smallest.height) > LayoutWatch.tolerance {
            problems.append("the window is \(windowText), not \(Int(smallest.width.rounded()))x\(Int(smallest.height.rounded()))")
        }
        var reasonShown = 0
        var noReason: [String] = []
        // 列ごとの、いちばん大きい求める高さと、その言語・結果
        var most: [String: (asks: Double, language: String, result: String)] = [:]
        // 言語ごとに選ぶ結果 (日本語だけの結果を最後に。理由の 1 行と絵 66 は、その時だけ)
        let results: [(job: Job, name: String)] = [(doneBilingual, "finished bilingual result"),
                                                    (running, "running result"),
                                                    (donePlain, "finished plain result")]
        // 横の見張り (UILoadLayoutWidth.swift): 左の列の幅ごとに見る
        let sidebarWidths: [Double] = [220, 260, 360]
        let sidebarBefore = LayoutWidthWatch.sidebarWidth(in: window)
        // 理由の 1 行と絵 66 を見る幅: 始める前の幅にいちばん近い幅 (横の見張りを足す前の絵 66 と同じ幅にする)
        let pictureWidth = sidebarWidths.min { abs($0 - (sidebarBefore ?? 220)) < abs($1 - (sidebarBefore ?? 220)) } ?? 220
        var width = LayoutProblems()
        var tally = WidthTally()
        var widthLines: [String] = []
        var taggedScenes = 0
        // 時間の内わけ (CI の時間の上限に関わるので、どこに掛かっているかを 1 行で書く)。
        // charge(名前) は、前に charge してから今までの時間を、その名前に足す
        let timeNames = ["language switches", "sidebar widths", "selecting results", "looking", "pictures", "tags",
                         "limits and collapse", "putting back"]
        var spent: [String: UInt64] = [:]
        var lastCharge = UILoadSelfTest.now()
        func charge(_ name: String) {
            let now = UILoadSelfTest.now()
            spent[name, default: 0] += now > lastCharge ? now - lastCharge : 0
            lastCharge = now
        }
        // 縦の見張り (前からの物)。場面ごとに見る
        func lookVertical(_ scene: String, code: String, result: String) {
            for seen in LayoutWatch.inspect(fitting: true) {
                for host in seen.hosts {
                    if let asks = host.asks, asks > (most[host.column]?.asks ?? -1) {
                        most[host.column] = (asks, code, result)
                    }
                    let outside = host.isOutside
                    guard outside || seen.asksTooMuch(host) else { continue }
                    var text = "\(scene): \(seen.name): the \(host.column) asks for"
                        + " \(Int((host.asks ?? 0).rounded())) pt in a window of \(Int(seen.height.rounded())) pt"
                    if outside {
                        text += " (\(Int(host.outTop.rounded())) pt out at the top, \(Int(host.outBottom.rounded())) pt at the bottom)"
                    }
                    problems.append(text)
                }
            }
        }
        for (languageIndex, language) in UILanguage.allCases.enumerated() {
            let code = language.rawValue
            Self.live("layout: language \(code) at the smallest window")
            model.uiLanguage = language
            // 窓の中身が作り直されるのを待ってから、左の列の幅を頼む
            await settle()
            charge("language switches")
            for sidebar in sidebarWidths {
                let side = Int(sidebar)
                // W4: 頼んだ幅と、実際の左の列の幅 (画面の言語を変えると窓の中身が作り直されるので、分ける部品は毎回探す)
                Self.live("layout: language \(code), sidebar \(side)")
                let got = await setSidebarWidth(sidebar, in: window)
                charge("sidebar widths")
                if let got, LayoutWidth.aligned(got, sidebar, within: LayoutWidth.widthMatch) {
                    // 頼んだとおり
                } else {
                    width.add(key: "\(code)|\(side)|W4", amount: abs((got ?? 0) - sidebar),
                              text: "\(code) (sidebar \(side)): asked for a sidebar of \(side) pt, got"
                                + " \(got.map { "\(LayoutWidth.points($0)) pt" } ?? "no split view")")
                }
                // W4 (1 度だけ): いちばん狭い・いちばん広い幅の決まり (220…360)
                if languageIndex == 0, sidebar == sidebarWidths[0] {
                    let narrow = await setSidebarWidth(100, in: window)
                    let wide = await setSidebarWidth(600, in: window)
                    let back = await setSidebarWidth(sidebar, in: window)
                    let text = "asked 100 pt, got \(narrow.map { "\(LayoutWidth.points($0))" } ?? "none") pt;"
                        + " asked 600 pt, got \(wide.map { "\(LayoutWidth.points($0))" } ?? "none") pt"
                    widthLines.append("LAYOUT:   sidebar limits (\(code)): \(text) (expected 220 or 0, and 360;"
                                      + " AppKit collapses the sidebar when asked below its smallest width)")
                    // 100 pt を頼むと、AppKit は左の列をたたむ (0。人が仕切りを左端まで引いた時と同じ)。
                    // たたまずに 220 pt で止まるのも、決まりどおり。それより狭い幅で止まるのは、決まりが破れている
                    if !(narrow.map { $0 == 0 || LayoutWidth.aligned($0, 220, within: LayoutWidth.widthMatch) } ?? false)
                        || !(wide.map { LayoutWidth.aligned($0, 360, within: LayoutWidth.widthMatch) } ?? false)
                        || !(back.map { LayoutWidth.aligned($0, sidebar, within: LayoutWidth.widthMatch) } ?? false) {
                        width.add(key: "limits", amount: 1,
                                  text: "\(code): the sidebar limits are not 220…360 pt: \(text),"
                                    + " back to \(back.map { "\(LayoutWidth.points($0))" } ?? "none") pt")
                    }
                    charge("limits and collapse")
                }
                // 結果を選ぶ順: いま選んでいる結果を先にする (選び直して落ち着きを待つ 1 回を省く。見る場面は同じ 3 つ)。
                // 理由の 1 行と絵 66 を見る幅では、日本語だけの結果を最後にする (前と同じ場面で見る)
                let current = results.first { $0.job === model.selectedJob }
                var order = results
                if let current, !(sidebar == pictureWidth && current.job === donePlain) {
                    order = [current] + results.filter { $0.job !== current.job }
                    if sidebar == pictureWidth {
                        order = order.filter { $0.job !== donePlain } + order.filter { $0.job === donePlain }
                    }
                }
                for (index, result) in order.enumerated() {
                    let scene = "\(code) (sidebar \(side), \(result.name))"
                    Self.live("layout: language \(code), sidebar \(side), the \(result.name)")
                    // 幅を変えた後の落ち着き (setSidebarWidth の中) が済んでいて、もう選んである時は、選び直さない
                    if !(index == 0 && result.job === model.selectedJob) {
                        model.select(result.job)
                        await settle()
                    }
                    charge("selecting results")
                    lookVertical(scene, code: code, result: result.name)
                    LayoutWidthWatch.look(window: window, scene: scene, key: "\(code)|\(side)|\(result.name)",
                                          problems: &width, tally: &tally)
                    charge("looking")
                    // 絵 67: 左の列 360 (詳細の列がいちばん狭い)・対訳の結果
                    if let screenshots, side == 360, result.job === doneBilingual {
                        lines.append(shot("67-sidebar-360-bilingual-\(code)", in: window, to: screenshots))
                        charge("pictures")
                    }
                }
                if sidebar == pictureWidth {
                    // 理由の 1 行が出ているか (訳す先の確認と同じく、結果の画面が覚えた「〇〇に翻訳」の様子から読む)
                    if let seen = UILoadHooks.translateControls, seen.jobID == donePlain.id, seen.reason != nil {
                        reasonShown += 1
                    } else {
                        noReason.append(code)
                    }
                    if let screenshots {
                        // ほかの絵と同じく、撮れた時も撮れなかった時も、行を出す (行の数と絵の枚数を合わせる)
                        lines.append(shot("66-smallest-window-\(code)", in: window, to: screenshots))
                    }
                    charge("pictures")
                }
                if side == 220 {
                    // W3 の、左の検索の欄がいちばん狭い形: タグが 1 つでも在ると、横にタグのメニューが出る。
                    // 確認用の結果の 1 つに一時のタグを付けて見て、元のタグの並びに戻す (確認用の一時のライブラリだけに書く)
                    let tagsBefore = donePlain.tags
                    let libraryTagsBefore = model.libraryTags
                    model.setTags(tagsBefore + ["selftest-layout-tag"], for: donePlain)
                    await settle()
                    charge("tags")
                    let scene = "\(code) (sidebar \(side), with a tag, \(results[results.count - 1].name))"
                    LayoutWidthWatch.look(window: window, scene: scene, key: "\(code)|\(side)|tagged",
                                          problems: &width, tally: &tally)
                    taggedScenes += 1
                    charge("looking")
                    if let screenshots {
                        lines.append(shot("68-sidebar-220-tagged-\(code)", in: window, to: screenshots))
                    }
                    charge("pictures")
                    // 戻した後の落ち着きは、次の幅を頼む時 (setSidebarWidth の中) に待つ。220 の次は、いつも 260
                    model.setTags(tagsBefore, for: donePlain)
                    charge("tags")
                    if donePlain.tags != tagsBefore || model.libraryTags != libraryTagsBefore {
                        width.add(key: "\(code)|tags", amount: 1,
                                  text: "\(code): the tags did not go back (result \(donePlain.tags), expected \(tagsBefore);"
                                    + " library \(model.libraryTags), expected \(libraryTagsBefore))")
                    }
                }
            }
            // W4 (1 度だけ、始めの言語で): 左の列をたたむ → 詳細の列が窓の幅いっぱい・W1〜W3 が通る → 戻す → 前と同じ幅
            if languageIndex == 0 {
                let widthBefore = LayoutWidthWatch.sidebarWidth(in: window)
                Self.live("layout: language \(code), collapse the sidebar")
                if let reason = await setSidebarCollapsed(true, in: window) {
                    widthLines.append("LAYOUT:   collapsing the sidebar: not tried (\(reason))")
                } else {
                    let collapsedWidth = LayoutWidthWatch.sidebarWidth(in: window)
                    let detail = window.contentView.flatMap { content in
                        LayoutWatch.hostViews(in: content).first { LayoutWatch.columnName(of: $0) == "detail column" }
                    }
                    let detailWidth = detail.map { Double(SelfTestUI.screenFrame(of: $0).width) }
                    let windowWidth = Double(window.frame.width)
                    let full = detailWidth.map { LayoutWidth.aligned($0, windowWidth, within: LayoutWidth.widthMatch) } ?? false
                    let selectedName = results.first { $0.job === model.selectedJob }?.name ?? "selected result"
                    LayoutWidthWatch.look(window: window, scene: "\(code) (sidebar collapsed, \(selectedName))",
                                          key: "\(code)|collapsed", problems: &width, tally: &tally)
                    let restore = await setSidebarCollapsed(false, in: window)
                    let widthAfter = LayoutWidthWatch.sidebarWidth(in: window)
                    let same = widthBefore.flatMap { b in widthAfter.map { LayoutWidth.aligned($0, b, within: LayoutWidth.widthMatch) } } ?? false
                    let text = "sidebar \(widthBefore.map { "\(LayoutWidth.points($0))" } ?? "none") pt → collapsed"
                        + " \(collapsedWidth.map { "\(LayoutWidth.points($0))" } ?? "none") pt (detail column"
                        + " \(detailWidth.map { "\(LayoutWidth.points($0))" } ?? "not found") pt of \(LayoutWidth.points(windowWidth)) pt)"
                        + " → back \(widthAfter.map { "\(LayoutWidth.points($0))" } ?? "none") pt"
                        + (restore.map { " (could not show it again: \($0))" } ?? "")
                    widthLines.append("LAYOUT:   collapsing the sidebar (\(code)): \(text)")
                    if collapsedWidth != 0 || !full {
                        width.add(key: "collapse", amount: 1, text: "\(code): collapsing the sidebar: \(text)")
                    }
                    if restore != nil || !same {
                        width.add(key: "uncollapse", amount: 1,
                                  text: "\(code): showing the sidebar again did not give the same width: \(text)")
                    }
                }
                charge("limits and collapse")
            }
        }
        if !noReason.isEmpty {
            problems.append("the reason line was not shown in: " + noReason.joined(separator: ", "))
        }
        // 元に戻す (言語・窓の枠・左の列の幅・選んでいた結果)
        Self.live("layout: put the language, the window and the selection back")
        model.uiLanguage = languageBefore
        window.setFrame(frameBefore, display: true)
        await settle()
        if let sidebarBefore {
            let back = await setSidebarWidth(sidebarBefore, in: window)
            if !(back.map { LayoutWidth.aligned($0, sidebarBefore, within: LayoutWidth.widthMatch) } ?? false) {
                problems.append("the sidebar did not go back to \(LayoutWidth.points(sidebarBefore)) pt"
                                + " (it is \(back.map { "\(LayoutWidth.points($0))" } ?? "not found") pt)")
            }
        }
        model.select(selectedBefore)
        await settle()
        charge("putting back")
        if model.uiLanguage != languageBefore {
            problems.append("the screen language did not go back to \(languageBefore.rawValue)")
        }
        if abs(window.frame.width - frameBefore.width) > LayoutWatch.tolerance
            || abs(window.frame.height - frameBefore.height) > LayoutWatch.tolerance {
            problems.append("the window did not go back to \(Int(frameBefore.width))x\(Int(frameBefore.height))"
                            + " (it is \(Int(window.frame.width))x\(Int(window.frame.height)))")
        }
        // 横の見張りの、見た物の数と、いちばん余りが小さかった所 (通った時も書く。後で比べるため)
        widthLines.insert("LAYOUT:   widths: \(tally.scenes) scenes (\(UILanguage.allCases.count) languages x \(sidebarWidths.count)"
                          + " sidebar widths \(sidebarWidths.map { "\(Int($0))" }.joined(separator: "/")) x \(results.count) results,"
                          + " \(taggedScenes) with a tag, and the collapsed sidebar); \(tally.leaves) leaves, \(tally.buttons) buttons"
                          + " in the controls row (the row was not found in \(tally.controlsMissing) scenes), \(tally.placeholders) placeholders;"
                          + " sidebar started at \(sidebarBefore.map { "\(LayoutWidth.points($0))" } ?? "none") pt;"
                          + " \(width.count) width problems", at: 0)
        widthLines.insert("LAYOUT:   tightest leaf to the right edge of its column: \(tally.tightestLeaf?.text ?? "none");"
                          + " tightest placeholder: \(tally.tightestField?.text ?? "none")", at: 1)
        // W5: 見出しの葉の数・いちばん高い葉・高さごとの数・1 行を超えた場面の数 (言語ごと)
        let heights = tally.headerHeights.keys.sorted().map { "\(String(format: "%.1f", $0)) x\(tally.headerHeights[$0] ?? 0)" }
        let wrapped = tally.headerWrapped.map { "\($0.language) \($0.count)" }
        widthLines.insert("LAYOUT:   header: \(tally.headerLeaves) leaves (the header was not found in \(tally.headerMissing) scenes);"
                          + " one line is at most \(LayoutWidth.points(LayoutWidthWatch.headerOneLine)) pt;"
                          + " tallest leaf \(tally.tallestHeaderLeaf?.text ?? "none");"
                          + " heights \(heights.isEmpty ? "none" : heights.joined(separator: ", "));"
                          + " more than one line in \(tally.headerWrapped.reduce(0) { $0 + $1.count }) scenes"
                          + (wrapped.isEmpty ? "" : " (\(wrapped.joined(separator: ", ")))"), at: 2)
        let timeText = timeNames.map { "\($0) \(String(format: "%.1f", Double(spent[$0] ?? 0) / 1_000_000_000)) s" }
        widthLines.insert("LAYOUT:   time: " + timeText.joined(separator: ", "), at: 3)
        lines += widthLines
        problems += width.texts(limit: 40)
        let count = UILanguage.allCases.count
        func mostText(_ column: String, withResult: Bool) -> String {
            guard let value = most[column] else { return "\(column) not seen" }
            let result = value.result.replacingOccurrences(of: " result", with: "")
            return "\(column) \(Int(value.asks.rounded())) pt (\(value.language)\(withResult ? ", " + result : ""))"
        }
        let asking = "the columns ask for at most: \(mostText("sidebar column", withResult: false)),"
            + " \(mostText("detail column", withResult: true))"
        let seconds = Double(UILoadSelfTest.now() - started) / 1_000_000_000
        let summary = "window \(windowText); \(count) languages x \(sidebarWidths.count) sidebar widths x \(results.count) results"
            + " (finished bilingual, running, finished plain with the reason line at sidebar \(Int(pictureWidth)));"
            + " the reason line was shown in \(reasonShown); \(asking); took \(String(format: "%.1f", seconds)) s"
        if problems.isEmpty {
            lines.insert("\(title) ok (\(summary))", at: 0)
            return (lines, false)
        }
        lines.insert("\(title) FAILED (\(summary))", at: 0)
        lines += problems.map { "LAYOUT:   " + $0 }
        return (lines, true)
    }
}
