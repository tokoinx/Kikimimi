// 確認用の起動だけが使う、小さい助け: 本物の窓の、本物のボタンを機械に押させる・欄に文を入れる。
// ふつうの起動からは、呼ばない。見つからない時は、落ちずに nil・false を返す (確かめが、その事を NG として書く)。

import AppKit
import Foundation
import KikimimiCore

@MainActor
enum SelfTestUI {
    // MARK: 窓

    /// 見えているメインの窓 (無ければ nil)
    static func mainWindow() -> NSWindow? {
        MainWindow.all().first { $0.isVisible }
    }

    /// view と、その下の全部の view
    static func descendants(of view: NSView) -> [NSView] {
        var all: [NSView] = []
        var stack = [view]
        while let next = stack.popLast() {
            all.append(next)
            // 画面の上の順 (上から・左から) に近い順で返すため、逆に積む
            stack.append(contentsOf: next.subviews.reversed())
        }
        return all
    }

    // MARK: ボタン

    /// その窓の中 (シートは別の窓なので入らない) の、見えている NSButton
    static func buttons(in window: NSWindow) -> [NSButton] {
        guard let content = window.contentView else { return [] }
        return descendants(of: content).compactMap { $0 as? NSButton }.filter { !$0.isHiddenOrHasHiddenAncestor }
    }

    /// ボタンの題。SwiftUI のボタンは、NSButton の title が空で、字を別に描く事があるので、
    /// title → attributedTitle → accessibility の題・名前 の順で、初めの空でない物
    static func title(of button: NSButton) -> String {
        let candidates = [button.title, button.attributedTitle.string,
                          button.accessibilityTitle() ?? "", button.accessibilityLabel() ?? ""]
        return candidates.first { !$0.isEmpty } ?? ""
    }

    /// view の、画面の上の枠
    static func screenFrame(of view: NSView) -> NSRect {
        guard let window = view.window else { return .zero }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    /// ボタンの題が、その文と同じか。AppKit は、題の改行しない空白 (フランス語の訳に入る) を、
    /// ふつうの空白に変えて返す事があるので、両方をそろえてから比べる (UITextMatch)
    static func hasTitle(_ button: NSButton, _ text: String) -> Bool {
        UITextMatch.same(title(of: button), text)
    }

    /// 題で探したボタン (改行しない空白とふつうの空白の違いは見ない)
    static func button(titled title: String, in window: NSWindow) -> NSButton? {
        buttons(in: window).first { hasTitle($0, title) }
    }

    /// 既定のボタン (Return で押される物)
    static func defaultButton(in window: NSWindow) -> NSButton? {
        buttons(in: window).first { $0.keyEquivalent == "\r" }
    }

    /// ボタンの題の一覧 (見つからなかった時の報告に使う)
    static func buttonTitles(in window: NSWindow) -> [String] {
        buttons(in: window).map { Self.title(of: $0) }
    }

    /// ボタンの中身の詳しい一覧 (探せなかった時の報告に使う): 型・題・Return で押されるか・画面の上の枠
    static func buttonDetails(in window: NSWindow) -> [String] {
        buttons(in: window).map { b in
            "\(type(of: b)) \"\(title(of: b))\"\(b.keyEquivalent == "\r" ? " default" : "") \(screenFrame(of: b))"
        }
    }

    /// 見えているボタンを、読む順に: 上から下、同じ高さの中は左から右
    /// (横 1 段に並べば左から右、縦に並べば上から下。画面の上の座標は、上ほど大きい)
    static func buttonsInReadingOrder(in window: NSWindow) -> [NSButton] {
        buttons(in: window).sorted { a, b in
            let fa = screenFrame(of: a), fb = screenFrame(of: b)
            return abs(fa.midY - fb.midY) > 1 ? fa.midY > fb.midY : fa.minX < fb.minX
        }
    }

    /// ボタンを押す (人が押すのと同じに、押せないボタンは押さない)。押したら true
    @discardableResult
    static func press(_ button: NSButton) -> Bool {
        guard button.isEnabled else { return false }
        button.performClick(nil)
        return true
    }

    // MARK: キー

    /// アプリの中で作って送るキー
    enum Key {
        case returnKey
        case commandQ

        var name: String { self == .returnKey ? "Return" : "Command-Q" }
    }

    /// キーを押した事 (keyDown の出来事) を、アプリの中で作って、その窓へ送る。どの道で送ったかの文を返す。
    /// 利用者の本物のキー入力は作らない (CGEvent で外へ出さない。アクセシビリティの許しも要らない)。
    /// その窓が入力を受ける窓 (key window) の時は、人が押した時と同じ NSApp.sendEvent で送る。
    /// そうでない時 (アプリが前に出ていない時など。NSApp.sendEvent は、キーを入力を受ける窓へ送るので届かない) は、
    /// その窓の performKeyEquivalent (ボタンのキーの割り当てを探す道) へ、じかに渡し、受けなければ、その窓の sendEvent へ渡す
    static func send(_ key: Key, to window: NSWindow) -> String {
        let characters = key == .returnKey ? "\r" : "q"
        let flags: NSEvent.ModifierFlags = key == .returnKey ? [] : .command
        let keyCode: UInt16 = key == .returnKey ? 36 : 12
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                           timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil,
                                           characters: characters, charactersIgnoringModifiers: characters,
                                           isARepeat: false, keyCode: keyCode) else {
            return "not sent (the key event could not be made)"
        }
        let app = NSApplication.shared
        let state = "app active \(app.isActive ? "yes" : "no"), key window \(app.keyWindow === window ? "the sheet" : app.keyWindow == nil ? "none" : "another window")"
        // 確認が自分で送るキーなので、入力の見張り (SelfTestInput) に、人の入力と数えさせない
        return SelfTestInput.shared.bySelfTest {
            if app.keyWindow === window {
                app.sendEvent(event)
                return "NSApp.sendEvent (\(state))"
            }
            if window.performKeyEquivalent(with: event) {
                return "the sheet's performKeyEquivalent, taken (\(state))"
            }
            window.sendEvent(event)
            return "the sheet's sendEvent, after performKeyEquivalent did not take it (\(state))"
        }
    }

    // MARK: 入力の欄

    /// その窓の中の、文を入れられる欄 (編集できる NSTextField)。画面の上の順
    static func editableFields(in window: NSWindow) -> [NSTextField] {
        guard let content = window.contentView else { return [] }
        return descendants(of: content).compactMap { $0 as? NSTextField }
            .filter { $0.isEditable && !$0.isHiddenOrHasHiddenAncestor }
    }

    /// accessibility の名前 (SwiftUI の `.accessibilityLabel`) で探した欄。無ければ、初めの欄
    static func field(labeled label: String, in window: NSWindow) -> NSTextField? {
        let fields = editableFields(in: window)
        return fields.first { $0.accessibilityLabel() == label } ?? fields.first
    }

    /// 欄に入力の的を移す (人が欄を押すのと同じ)。移せたら true
    @discardableResult
    static func focus(_ field: NSView) -> Bool {
        guard let window = field.window else { return false }
        return window.makeFirstResponder(field)
    }

    /// いま入力を受けている欄 (欄の field editor。NSTextView)
    static func focusedEditor(in window: NSWindow) -> NSTextView? {
        window.firstResponder as? NSTextView
    }

    /// いま入力を受けている欄の文を全部選び、文を入れる (人が全部選んで、打つ・貼るのと同じ道。クリップボードは使わない)。
    /// 入れられたら true
    @discardableResult
    static func replaceFocusedText(with text: String, in window: NSWindow) -> Bool {
        guard let editor = focusedEditor(in: window) else { return false }
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
        return true
    }

    // 説明 (マウスを乗せると出る文。SwiftUI の `.help`) を読む手だては、置いていない。2026-11-29 に試した事:
    // (1) view の toolTip (「監査」のボタンを含む NSButton・窓の中の全部の view) は、どれも空。
    // (2) accessibility の木は、この起動の中からは、窓の SwiftUI の部品の下が作られない (名前で探して 0 個)。
    // (3) マウスが動いた事 (NSEvent.mouseEvent の mouseMoved) を作って窓の sendEvent へ送ると、説明の窓 (NSToolTipPanel) は
    //     出た (初めのボタンで visible 156x18)。ただ、中は NSVisualEffectView と NSCustomToolTipDrawView (字を自分で描く、
    //     公開されていない view) だけで、NSTextField・NSTextView・toolTip・accessibility の値と名前と題からは、文が読めなかった。
    //     2 つ目からのボタンでは、説明の窓は出なかった (送り方を変えずに続けて送った時)

    // MARK: 待つ

    /// 条件が満たされるまで、0.1 秒ごとに見る。満たされたら true、seconds を過ぎたら false
    static func wait(seconds: Double, until condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() >= end { return false }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return true
    }

    /// 窓に付いた紙 (確かめの窓・知らせの窓) の中のボタンが見つかるまで待つ。無いままなら、seconds の後に nil。
    /// 2026-12-17 の CI で、紙は付いているのに、中のボタンが見つからずに 2 か所が落ちた (同じ版が、もう 1 つの列では通った)。
    /// 紙が付いた直後に 1 度だけ見ていたので、ボタンが遅れて出たと見て、待つ形にした。遅れて見つかったら、下の 1 行に出る
    static func sheetButton(seconds: Double = 5, in window: () -> NSWindow?, find: (NSWindow) -> NSButton?) async -> NSButton? {
        if let button = window()?.attachedSheet.flatMap(find) { return button }
        let started = Date()
        var found: NSButton?
        _ = await wait(seconds: seconds) {
            found = window()?.attachedSheet.flatMap(find)
            return found != nil
        }
        if found != nil { lateSheetButtons.append(Date().timeIntervalSince(started)) }
        return found
    }

    /// 初めに見た時はまだ無く、待って見つかった紙のボタンの、待った秒
    private static var lateSheetButtons: [Double] = []

    /// 上の数の 1 行 (無ければ nil)。確認の終わりに出す (合否・終了コードは変えない)
    static var lateSheetButtonsLine: String? {
        guard !lateSheetButtons.isEmpty else { return nil }
        let waits = lateSheetButtons.map { String(format: "%.1f s", $0) }.joined(separator: ", ")
        return "UI LOAD: sheet buttons that were not there at the first look: \(lateSheetButtons.count) (found after \(waits))"
    }
}

// MARK: 安全な起動の窓のボタン

/// 確認用の起動 (`--selftest-launch`) で、安全な起動の本物の窓を出し、ボタンを機械に押させる (AppModel+SafeLaunch から)。
/// 押した後に知らせの窓が出れば、その「Finder で表示」も押す。見た事は、安全な起動の報告の行に足す
@MainActor
enum SafeLaunchPressDriver {
    /// quitAfter: 窓で待つ形 (wait) の時に、窓を出した 1 秒後に、ふつうの終了をする
    /// (ボタンを押す形では使わない。読み込んだ後の終了は、AppModel+SafeLaunch の launchLoadDelivered が行う)
    static func start(_ press: SafeLaunchPress, prompt: SafeLaunchPrompt, model: AppModel, quitAfter: Bool) {
        Task { @MainActor [weak model] in
            guard let model else { return }
            await run(press, prompt: prompt, model: model, quitAfter: quitAfter)
        }
    }

    private static func run(_ press: SafeLaunchPress, prompt: SafeLaunchPrompt, model: AppModel, quitAfter: Bool) async {
        func fail(_ text: String) { model.safeLaunchReport.append("SAFE LAUNCH FAILED: " + text) }
        // 1. メインの窓に、シートが出るのを待つ
        let shown = await SelfTestUI.wait(seconds: 6) {
            SelfTestUI.mainWindow()?.attachedSheet != nil
        }
        guard shown, let window = SelfTestUI.mainWindow(), let sheet = window.attachedSheet else {
            fail("the safe launch sheet did not appear")
            return
        }
        // 出きって、ボタンが並ぶまで待つ
        _ = await SelfTestUI.wait(seconds: 2) { SelfTestUI.buttons(in: sheet).count >= prompt.buttonCount }
        try? await Task.sleep(nanoseconds: 300_000_000)
        // SwiftUI のボタン (SwiftUIAppKitButton) は、NSButton の題が空で (字は中の SwiftUI の view が描く)、
        // accessibility の名前も、この起動の中からは読めない (2026-11-29 に試した)。
        // そこで、題で探せない時は、窓の並び (横なら左から右、縦なら上から下) が、「ききみみを終了」の後に prompt.choices の順
        // (SafeLaunchSheet の並び。SafeLaunchPrompt.buttonIndex) である事を使って、位置で探す
        let row = SelfTestUI.buttonsInReadingOrder(in: sheet)
        guard row.count == prompt.buttonCount else {
            fail("the safe launch sheet has \(row.count) button(s), expected \(prompt.buttonCount)"
                 + " (buttons \(SelfTestUI.buttonDetails(in: sheet)))")
            return
        }
        var byPosition = false
        // 位置に当たるボタンの題 (0 は「ききみみを終了」)
        func expectedTitle(at index: Int) -> String {
            prompt.choice(atButton: index).map { SafeLaunchSheet.title(of: $0) } ?? SafeLaunchSheet.quitTitle
        }
        // ボタンの題: 読めればその題、読めなければ、位置に当たる題
        func title(of button: NSButton) -> String {
            let read = SelfTestUI.title(of: button)
            guard read.isEmpty, let i = row.firstIndex(where: { $0 === button }) else { return read }
            byPosition = true
            return expectedTitle(at: i)
        }
        let defaultButton = SelfTestUI.defaultButton(in: sheet)
        let defaultTitle = defaultButton.map { title(of: $0) } ?? "none"
        // 並び方 (横 1 段か、縦か)。言語によって、横に入らない時は縦に並ぶ
        let heights = Set(row.map { Int(SelfTestUI.screenFrame(of: $0).midY.rounded()) })
        let layout = "buttons in \(heights.count == 1 ? "a row" : "a column")"
        // 窓で待つ形: 押さずに、出ている事だけを書く (終了を呼ぶのは quitAfter の時だけ。無ければ、人が選ぶのを待つ)
        if press == .wait {
            model.safeLaunchReport.append("SAFE LAUNCH: waiting on the sheet (default button \"\(defaultTitle)\";"
                                          + " buttons \(row.map { title(of: $0) }); \(layout))")
            if quitAfter { await quitNormally(model: model) }
            return
        }
        // 2a. キーを送る形 (Return・⌘Q)。ボタンは押さず、窓にキーを押した事を送る
        if press == .keyReturn || press == .keyQuit {
            let key: SelfTestUI.Key = press == .keyReturn ? .returnKey : .commandQ
            let route = SelfTestUI.send(key, to: sheet)
            model.safeLaunchReport.append("SAFE LAUNCH: sent the key \(key.name) through \(route)"
                                          + " (default button \"\(defaultTitle)\"; \(layout))")
            await afterPress(press, label: "the key \(key.name)", model: model, window: window, sheet: sheet)
            return
        }
        // 2b. ボタンを探して押す
        let target: NSButton?
        if press == .pressQuit {
            target = SelfTestUI.button(titled: SafeLaunchSheet.quitTitle, in: sheet) ?? row.first
        } else if let choice = press.choice {
            target = SelfTestUI.button(titled: SafeLaunchSheet.title(of: choice), in: sheet)
                ?? prompt.buttonIndex(of: choice).map { row[$0] }
        } else {
            target = defaultButton
        }
        guard let button = target else {
            let wanted = press == .pressQuit ? "\"\(SafeLaunchSheet.quitTitle)\""
                : press.choice.map { "\"\(SafeLaunchSheet.title(of: $0))\"" } ?? "default button"
            fail("no \(wanted) on the safe launch sheet (buttons \(SelfTestUI.buttonDetails(in: sheet)))")
            return
        }
        let pressedTitle = title(of: button)
        model.safeLaunchReport.append("SAFE LAUNCH: pressed \"\(pressedTitle)\" (default button \"\(defaultTitle)\")"
                                      + "; \(layout)"
                                      + (byPosition ? "; buttons found by their order (the SwiftUI buttons have no readable title)" : ""))
        guard SelfTestUI.press(button) else {
            fail("the button \"\(pressedTitle)\" could not be pressed (disabled)")
            return
        }
        await afterPress(press, label: "pressing \"\(pressedTitle)\"", model: model, window: window, sheet: sheet)
    }

    /// 押した (キーを送った) 後: 終了の形では、アプリが終わるのを待つ (終わらなければ、その事を書く)。
    /// ほかの形では、窓が閉じるのを待ち、知らせの窓が出れば「Finder で表示」を押す
    private static func afterPress(_ press: SafeLaunchPress, label: String, model: AppModel,
                                   window: NSWindow, sheet: NSWindow) async {
        if press == .pressQuit || press == .keyQuit {
            // ここで止まる見込み (ふつうの終了で、AppDelegate が結果を書いて終わる)。5 秒たっても動いていれば、届かなかった
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            let shown = model.safeLaunchPrompt != nil || window.attachedSheet === sheet
            model.safeLaunchReport.append("SAFE LAUNCH FAILED: the app did not quit after \(label)"
                                          + " (the sheet is \(shown ? "still shown" : "closed"))")
            return
        }
        // 押しても窓が閉じない (選びが届かない) 時は、その事を書く
        let closed = await SelfTestUI.wait(seconds: 3) { model.safeLaunchPrompt == nil && window.attachedSheet !== sheet }
        if !closed {
            model.safeLaunchReport.append("SAFE LAUNCH FAILED: the safe launch sheet is still shown after \(label)")
        }
        // 3. 知らせの窓 (読み込みの後の知らせ) が出れば、「Finder で表示」を押す
        await pressNoticeShowInFinder(model: model, window: window)
    }

    /// 知らせの窓が、メインの窓の上に出るのを待ち、出たら「Finder で表示」を押す。知らせの行を報告に足す
    private static func pressNoticeShowInFinder(model: AppModel, window: NSWindow) async {
        // 読み込み (裏の列) が終わって知らせが出るのを待つ。知らせの無い選び (知らせのファイルが無い) では、すぐ戻る
        let noticed = await SelfTestUI.wait(seconds: 4) {
            model.libraryLoadFinished && (model.errorMessage == nil || window.attachedSheet != nil)
        }
        guard noticed, model.errorMessage != nil else {
            model.safeLaunchReport.append("NOTICE: none")
            return
        }
        guard let alert = window.attachedSheet else {
            model.safeLaunchReport.append("NOTICE: text kept yes; shown over the main window no")
            return
        }
        _ = await SelfTestUI.wait(seconds: 2) { !SelfTestUI.buttons(in: alert).isEmpty }
        model.safeLaunchReport.append("NOTICE: text kept yes; shown over the main window yes (buttons \(SelfTestUI.buttonTitles(in: alert)))")
        let title = L("Show in Finder")
        guard let button = SelfTestUI.button(titled: title, in: alert) else {
            model.safeLaunchReport.append("NOTICE: no \"\(title)\" button")
            return
        }
        SelfTestUI.press(button)
        let closed = await SelfTestUI.wait(seconds: 3) { model.errorMessage == nil && window.attachedSheet == nil }
        let revealed = model.selfTestRevealedFiles ?? []
        // 見せようとしたファイルを、フォルダの名前の初めの 8 字と、ファイルの名前で書く
        let names = revealed.map { url in
            String(url.deletingLastPathComponent().lastPathComponent.prefix(8)) + "/" + url.lastPathComponent
        }
        model.safeLaunchReport.append("NOTICE: pressed \"\(SelfTestUI.title(of: button))\"; revealed \(revealed.count) file(s) \(names);"
                                      + " notice closed \(closed ? "yes" : "no")")
    }

    /// ふつうの終了 (メニューの「終了」と同じ道)。1 秒待ってから呼ぶ。
    /// 終わった時は、AppDelegate の applicationWillTerminate が、印を消して (窓が出たままなら消さずに)、結果を書く。
    /// macOS は、窓にシートが出ている間、終了を断る (NSApp.terminate が、applicationShouldTerminate を呼ばずに戻る。
    /// 2026-11-29 に、安全な起動の窓で見た)。その時は、その事を書き、終了の時に呼ぶ印の始末 (endLaunchGuard) だけを、じかに呼ぶ
    static func quitNormally(model: AppModel) async {
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        let sheet = SelfTestUI.mainWindow()?.attachedSheet != nil
        model.safeLaunchReport.append("SAFE LAUNCH: quitting normally (a sheet is shown: \(sheet ? "yes" : "no"))")
        NSApplication.shared.terminate(nil)
        // ここに来るのは、終了が断られた時だけ
        LaunchLog.note("self-test: the normal quit returned without ending the app")
        model.safeLaunchReport.append("SAFE LAUNCH: the normal quit returned without ending the app")
        AppDelegate.shared?.endLaunchGuard()
        let left = model.launchGuard.map { FileManager.default.fileExists(atPath: $0.url.path) }
        model.safeLaunchReport.append("SAFE LAUNCH: ran the quit hook (endLaunchGuard) directly; launch mark left"
                                      + " \(left.map { $0 ? "yes" : "no" } ?? "unknown")")
    }
}
