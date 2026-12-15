import AppKit
import Foundation
import KikimimiCore
import SwiftUI

/// 起動の入り口。`--selftest-llm <GGUF>` / `--selftest-whisper <音声>` のときは画面を出さずに、
/// LLM / 文字起こしの動作確認だけをして終わる (診断・CI 用)。
/// `--selftest-launch` は、ふつうに起動して、数秒後にウインドウができたかを確かめて終わる (起動しないときの診断用)。
/// `--selftest-ui-load` は、ふつうに起動して、数千行の結果を出したまま再生や文字起こしと同じ変化を起こし、画面が固まらないかを測る。
/// `--eval-llm` は、決まった場面で監査役・翻訳役を動かして成績を数える (評価ハーネス)。
/// `--exam` は、アプリに入れた標準のテストを、`--eval-llm` と同じ条件で走らせる (ExamTool.swift)。
/// `--improve` は、直した訳から自己改善の案を作り、テストで測って印刷する (出来ばえを見る道具。ImproveTool.swift)。
/// `--outline-llm` は、決まった場面で要約とチャプターを作って印刷する (出来ばえを見る道具)。
/// `--ask-llm` は、決まった場面で文字起こしへの質問に答えて印刷する (出来ばえを見る道具)。
/// `--minutes-llm` は、決まった場面で議事録を作って印刷する (出来ばえを見る道具)。
/// `--diarize-worker` は、話者分離の作業役 (アプリが別のプロセスとして起こす。DiarizeWorker.swift)。
/// `--system-audio-probe` は、この Mac の音を本物の ScreenCaptureKit で取って確かめる道具 (SystemAudioProbe.swift)。
/// `--voice-probe` は、チャットの声でのやりとりの本物の部品 (読み上げ・区切り・Whisper) を確かめる道具 (VoiceProbe.swift)。
/// `--export-translation-eval` は、訳の記憶の取り分けた直しを、評価の問題に書き出す。
/// `--export-translation-training` は、訳の記憶の取り分けでない直しを、翻訳の追加学習のデータに書き出す
@main
enum KikimimiMain {
    static func main() {
        let args = CommandLine.arguments
        // 知らない確認の名前 (書き間違い) は、窓を出す前に断る (どの確認も始まらず、アプリが残り続けるので)
        if let unknown = LaunchMode.unknownSelfTests(in: args).first {
            let known = LaunchMode.selfTestArguments.joined(separator: ", ")
            FileHandle.standardError.write(Data("unknown self-test \"\(unknown)\"; known self-tests: \(known)\n".utf8))
            exit(2)
        }
        if let i = args.firstIndex(of: "--selftest-llm") {
            let path = i + 1 < args.count ? args[i + 1] : ""
            // --translate-to <コード>: 翻訳の例を、その言語へ訳す (無ければ、これまでどおり日本語へ)
            let translateTo = args.firstIndex(of: "--translate-to").map { $0 + 1 < args.count ? args[$0 + 1] : "" }
            exit(LLMSelfTest.run(modelPath: path, useGPU: !args.contains("--cpu"), strict: args.contains("--strict"),
                                 translateTo: translateTo))
        }
        // チャットの答えを、本物の LLM で確かめる (画面を出さない。設定は読まず・書かない)
        if args.contains("--selftest-chat") {
            exit(ChatSelfTest.run(arguments: args))
        }
        // 監査・翻訳の最中にチャットが割り込めるかを、本物の LLM と本物の LLMService で確かめる (画面を出さない。設定は読まず・書かない)
        if args.contains("--selftest-llm-queue") {
            exit(LLMQueueSelfTest.run(arguments: args))
        }
        if args.contains("--selftest-whisper") {
            exit(WhisperSelfTest.run(arguments: args))
        }
        // 音から話している言語を判定するだけ (文字にしない。画面は出さない。設定は読むだけ)
        if args.contains("--selftest-language") {
            exit(LanguageSelfTest.run(arguments: args))
        }
        if args.contains("--eval-llm") {
            exit(LLMEvalRunner.run(arguments: args))
        }
        // 標準のテスト (アプリに入れた問題集) を、--eval-llm と同じ条件で走らせる (画面は出さない。設定・台帳・記憶は読まない)
        if args.contains("--exam") {
            exit(ExamTool.run(arguments: args))
        }
        // 直した訳から自己改善の案を作り、仮の状態でテストして印刷する (出来ばえを人が見る道具。画面は出さない。
        // 利用者の設定・記憶・版には書かない)
        if args.contains("--improve") {
            exit(ImproveTool.run(arguments: args))
        }
        // 要約とチャプターを、本物の LLM で場面ごとに作って印刷する (出来ばえを人が見る道具。画面は出さない)
        if args.contains("--outline-llm") {
            exit(OutlineTool.run(arguments: args))
        }
        // 文字起こしへの質問に、本物の LLM で答えて印刷する (出来ばえを人が見る道具。画面は出さない)
        if args.contains("--ask-llm") {
            exit(AskTool.run(arguments: args))
        }
        // 話者分離の作業役 (アプリが別のプロセスとして起こす。画面は出さない。設定は読まず・書かない)
        if args.contains("--diarize-worker") {
            exit(DiarizeWorker.run(arguments: args))
        }
        // この Mac の音を、本物の ScreenCaptureKit で取って確かめる (画面は出さない。許可が無ければ確認を出さずに終わる)
        if args.contains("--system-audio-probe") {
            SystemAudioProbe.run(arguments: args)
        }
        // 声でのやりとりの本物の部品 (読み上げ・区切り・Whisper) を確かめる (音は鳴らさない。マイクは使わない。画面は出さない)
        if args.contains("--voice-probe") {
            VoiceProbe.run(arguments: args)
        }
        // 議事録を、本物の LLM で作って印刷する (出来ばえを人が見る道具。画面は出さない)
        if args.contains("--minutes-llm") {
            exit(MinutesTool.run(arguments: args))
        }
        // 訳の記憶の取り分けた直しを、翻訳の評価の問題に書き出す (LLM は使わない)
        if args.contains("--export-translation-eval") {
            exit(LLMEvalRunner.exportEval(arguments: args))
        }
        // 訳の記憶から、翻訳の追加学習のデータを書き出す (LLM は使わない)
        if args.contains("--export-translation-training") {
            exit(TrainingExport.runTranslation(arguments: args))
        }
        if args.contains("--export-training") {
            exit(TrainingExport.run(arguments: args))
        }
        // 版と、同梱した whisper.cpp / llama.cpp を読み込めるかだけを表示して終わる (組み立ての最後に、この Mac で動くかを確かめる)
        if args.contains("--version") {
            print(LaunchLog.versionLine)
            print("whisper.cpp: " + LaunchLog.whisperInfo)
            print("llama.cpp:   " + LaunchLog.llamaInfo)
            exit(0)
        }
        // 画面の言語を、画面や文を作る前に決める (保存した言語・macOS の言語・--ui-language・確認用の起動)
        L10n.language = UILanguageSetting.startup.language
        // 確認用の起動は、ウインドウを作る前に、本物の設定の写しを取る。終わる時 (UILoadSelfTest・LaunchSelfTest の finish) に、
        // macOS が書いた物 (ウインドウの位置・大きさ、左の一覧の幅など) を元に戻す。ふつうの起動では何もしない
        SettingsWriter.takeSnapshotForSelfTest()
        if args.contains("--selftest-launch") {
            LaunchSelfTest.arm(arguments: args)
        }
        if args.contains("--selftest-ui-load") {
            UILoadSelfTest.arm(arguments: args)
        }
        // 画面をでたらめな順に触る確認 (一時のライブラリが無ければ、窓を出す前に断って終わる)
        if args.contains("--selftest-monkey") {
            MonkeyRun.arm(arguments: args)
        }
        LaunchLog.note("launch: \(LaunchLog.versionLine); \(LaunchLog.environmentLine); other instances: \(LaunchLog.otherInstances())")
        // 前回のウインドウの状態を復元しない。強制終了の後 (make run は前のアプリを終了させてから起動する) の起動では、
        // macOS が復元しようとして、ウインドウが 1 つも無いまま動いていることがあった (CI で、3 回目の起動で再現)。
        // ウインドウの状態は復元しなくてよい (文字起こしの結果・メモ・履歴はライブラリに保存してあり、
        // 次の起動で一覧に戻る) ので、いつも新しいウインドウで始める
        // 確認用の起動 (--selftest-…) は、利用者の本物の設定に書かず、この起動のあいだだけ効く値で同じ事をする
        if !args.contains("--restore-windows") {
            if LaunchMode.current.isSelfTest {
                SettingsWriter.setForThisLaunch(["ApplePersistenceIgnoreState": true, "NSQuitAlwaysKeepsWindows": false])
            } else {
                SettingsWriter.set(true, forKey: "ApplePersistenceIgnoreState")
                SettingsWriter.set(false, forKey: "NSQuitAlwaysKeepsWindows")
            }
            // 前の版が残した状態も消す (残っていると、無視する設定にしても、最初の起動でウインドウが出ないことがあった)
            if let id = Bundle.main.bundleIdentifier,
               let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first {
                try? FileManager.default.removeItem(
                    at: library.appendingPathComponent("Saved Application State/\(id).savedState"))
            }
        } else {
            // 確認用: これまでの動き (復元する) に戻す。ふつうの起動では、前の起動が保存した 2 つを消す
            SettingsWriter.remove(forKey: "ApplePersistenceIgnoreState")
            SettingsWriter.remove(forKey: "NSQuitAlwaysKeepsWindows")
            // 確認用の起動は消せない (本物の設定に書かない) ので、この起動のあいだだけ、消した時と同じ値を上に置く:
            // 復元を無視しない。終了の時に窓を残すかは、macOS 全体の設定に従う (無ければ、保存してある値のまま)
            if LaunchMode.current.isSelfTest {
                var values: [String: Any] = ["ApplePersistenceIgnoreState": false]
                if let keep = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["NSQuitAlwaysKeepsWindows"] {
                    values["NSQuitAlwaysKeepsWindows"] = keep
                }
                SettingsWriter.setForThisLaunch(values)
            }
        }
        KikimimiApp.main()
    }
}

/// アプリ全体の出来事: ウインドウを全部閉じたとき、Dock や `open` から呼ばれたとき。
/// ウインドウの無いまま動き続けると、`open` しても何も起きないように見える (メニューから開き直す手段も要る)。
/// そこで、作業中でなければ最後のウインドウを閉じたときに終了し、呼ばれたときは必ずウインドウを出す
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) static weak var shared: AppDelegate?
    /// 作業中か (文字起こし・録音・監査・翻訳・モデルの取得)。作業中は、ウインドウを閉じても終了しない
    var isBusy: @MainActor () -> Bool = { false }
    /// 待っている保存を書き終える (終了の前に)
    var flushLibrary: @MainActor () -> Void = {}
    /// ふつうに終了する時に、起動の印を消す (AppModel+SafeLaunch。前の起動が終わりまで行かなかった時の窓が出たままなら消さない)
    var endLaunchGuard: @MainActor () -> Void = {}
    /// メインのウインドウを新しく開く (SwiftUI の openWindow)
    var openMainWindow: (@MainActor () -> Void)?
    /// チャットの窓を開く (SwiftUI の openWindow。確認用の起動が使う)
    var openChatWindow: (@MainActor () -> Void)?
    /// 設定の窓を開く (SwiftUI の openSettings。確認用の起動が使う)
    var openSettingsWindow: (@MainActor () -> Void)?
    /// 窓「育成」を開く (SwiftUI の openWindow。確認用の起動が使う)
    var openTrainingWindow: (@MainActor () -> Void)?
    /// 起動の確認 (`--selftest-launch --reopen`) のあいだは、ウインドウを閉じても終了しない
    var keepRunningWithoutWindows = false
    /// ウインドウの中のモデル (画面の重さの確認 `--selftest-ui-load` が、結果を入れるのに使う)
    weak var model: AppModel?
    /// 呼ばれたときに、こちらでウインドウを開き直した回数 (確認用)
    private(set) var windowsReopened = 0

    /// メニューの「メインウインドウを表示」の名前 (ウインドウが 1 つも無いときは、このメニューの動作で開く)
    static var showMainWindowTitle: String { L("Show main window") }
    /// メニューの「メインウインドウを表示」のショートカット (⌘0)。メニューの項目は、名前ではなくこれで探す
    /// (名前は画面の言語で変わるため)
    static let showMainWindowKey = "0"

    func applicationWillFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 起動したのにウインドウが出ていなければ、開く (復元の失敗など、理由を問わない)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !self.keepRunningWithoutWindows else { return }
            if MainWindow.all().isEmpty {
                LaunchLog.note("no main window 1.5 s after launch")
                self.showMainWindow(openIfMissing: true)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !keepRunningWithoutWindows && !isBusy()
    }

    /// 終了の前に: 待っている保存を書き終え、途中の作業があれば確かめる
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        flushLibrary()
        // 開き直す時は、作業の途中でない事を確かめてあるので、確認を出さずに終える
        guard !reopening, !keepRunningWithoutWindows, isBusy() else { return .terminateNow }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Work is in progress")
        alert.informativeText = L("Finished transcriptions, translations, and notes are saved and will be in the list next time. Work in progress (transcription, audit, translation, downloads) will stop, and partial transcription results will not be kept.")
        alert.addButton(withTitle: L("Quit"))
        alert.addButton(withTitle: L("Cancel"))
        NSApplication.shared.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        // 確かめているあいだに監査・翻訳が進んで変わった分も、書き終えてから終わる
        flushLibrary()
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        // 答えている途中の質問を止める (答えは捨てる。前の答えは保存済み)
        model?.cancelAsk()
        // チャットの声でのやりとりの、聞くのも読むのも止める
        model?.chat.voice.turnOff()
        // 話者分離の作業役が動いていれば止める (アプリが閉じた後に残さない)
        DiarizeRunner.terminateAll()
        endLaunchGuard()
        // 起動の確認 (`--selftest-launch`) の途中で、ふつうの終了をした時だけ: 終わる前に結果を書く
        LaunchSelfTest.reportOnQuit?()
    }

    /// 開き直している (終了の前の確認を出さない)
    private var reopening = false

    /// 開き直せるか: .app のバンドルから起動した時だけ (バンドルでない起動 (swift run など) で開くと、Finder でフォルダが開く)
    static var canReopen: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    /// アプリを開き直す (画面の言語を変えた後、macOS が出す決まりのメニューも今の言語にするため)。
    /// 順: 作業の途中でない事を確かめる → 待っている保存を書き終える → 「このアプリが終わってから開く」小さな命令を外に出す → 終える。
    /// 新しいアプリは、今のアプリが終わってから開くので、ライブラリを読むのは、保存を全部書き終えた後になる
    func reopenApp() {
        guard Self.canReopen else {
            LaunchLog.note("reopen: not running from an .app bundle")
            return
        }
        guard !reopening, !isBusy() else { return }
        flushLibrary()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // 今のアプリが終わるまで待ち (長くて 60 秒)、少し置いてから、新しいアプリとして開く。
        // 待っても終わらない時は開かない (open が、終わりかけの今のアプリを前に出すだけになり、そのまま閉じてしまうため)
        process.arguments = [
            "-c",
            "i=0; while kill -0 \"$1\" 2>/dev/null && [ $i -lt 600 ]; do sleep 0.1; i=$((i+1)); done; "
                + "kill -0 \"$1\" 2>/dev/null && exit 0; sleep 0.3; /usr/bin/open -n \"$2\"",
            "sh",
            String(ProcessInfo.processInfo.processIdentifier),
            Bundle.main.bundleURL.path
        ]
        do {
            try process.run()
        } catch {
            LaunchLog.note("reopen: could not start /bin/sh: \(error.localizedDescription)")
            return
        }
        LaunchLog.note("reopen: quitting to reopen")
        reopening = true
        NSApplication.shared.terminate(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            // SwiftUI が自分で開き直すのを少し待ち、それでも無ければこちらで開く
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                self?.showMainWindow(openIfMissing: true)
            }
        }
        return true
    }

    /// メインのウインドウを前に出す。しまってあれば戻し、無ければ開く
    func showMainWindow(openIfMissing: Bool) {
        let windows = MainWindow.all()
        if let window = windows.first(where: { $0.isVisible }) ?? windows.first(where: { $0.isMiniaturized }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else if openIfMissing {
            windowsReopened += 1
            if let openMainWindow {
                LaunchLog.note("no main window: opening one")
                openMainWindow()
            } else if performShowMainWindowMenuItem() {
                // まだ 1 度もウインドウが出ていない (開き方を受け取っていない) ときは、メニューの動作を使う
                LaunchLog.note("no main window: opened one through the menu command")
            } else {
                LaunchLog.note("no main window, and no way to open one was found")
            }
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    /// メニューの「メインウインドウを表示」を実行する (SwiftUI の openWindow は画面の部品の中でしか使えないため)
    private func performShowMainWindowMenuItem() -> Bool {
        guard let main = NSApplication.shared.mainMenu else { return false }
        for top in main.items {
            guard let menu = top.submenu else { continue }
            menu.update()
            let index = menu.items.firstIndex {
                $0.keyEquivalent == Self.showMainWindowKey
                    && $0.keyEquivalentModifierMask.intersection(.deviceIndependentFlagsMask) == .command
            } ?? -1
            if index >= 0 {
                menuOpening = true
                defer { menuOpening = false }
                menu.performActionForItem(at: index)
                return true
            }
        }
        return false
    }

    /// メニューの動作をこちらから実行しているあいだ (メニューの側で、もう一度ここへ戻ってこないように)
    private(set) var menuOpening = false
}

/// メインのウインドウ (設定のウインドウなどを除く)
enum MainWindow {
    static let id = "main"

    /// SwiftUI は、WindowGroup(id:) のウインドウに「<id>-AppWindow-<番号>」という名前を付ける
    @MainActor
    static func all() -> [NSWindow] {
        NSApplication.shared.windows.filter { $0.identifier?.rawValue.hasPrefix(id + "-") == true }
    }
}

/// ウインドウの中から、アプリ全体の出来事の受け口 (AppDelegate) に、作業中かどうかとウインドウの開き方を教える
private struct AppLifecycleHook: View {
    let delegate: AppDelegate
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear {
                let model = model
                let openWindow = openWindow
                delegate.isBusy = { model.isBusy }
                delegate.flushLibrary = { model.flushLibrary() }
                delegate.endLaunchGuard = { model.launchGuardOnQuit() }
                delegate.openMainWindow = { openWindow(id: MainWindow.id) }
                delegate.openChatWindow = { openWindow(id: ChatWindow.id) }
                delegate.openTrainingWindow = { openWindow(id: TrainingWindow.id) }
                let openSettings = openSettings
                delegate.openSettingsWindow = { openSettings() }
                delegate.model = model
                PlaybackKeys.install(model: model)
                LaunchLog.note("window appeared")
            }
    }
}

/// PlaybackKeys が見るキー
enum PlaybackKey {
    case space
    case down
    case up
    case left
}

/// スペースキーで再生 / 一時停止 (1 行だけの再生と、練習で続けて流しているのも止まる)。
/// 下の矢印で次の行、上の矢印で前の行、左の矢印でいまの行をもう一度 (練習: 繰り返し・間・自動で次へ が効く)。
/// メニューの key equivalent にすると、検索欄で空白や矢印を使えなくなるので、メインのウインドウに届くキーを見て決める。
/// 文字を入力している欄や、フォーカスのあるボタンでは、ふつうにキーを渡す。使ったキーだけを止める
@MainActor
enum PlaybackKeys {
    private static var monitor: Any?

    static func install(model: AppModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: handler(model: model))
    }

    nonisolated private static func handler(model: AppModel) -> (NSEvent) -> NSEvent? {
        return { event in
            guard !event.isARepeat, let window = event.window else { return event }
            if isDeleteKey(event) {
                let used = MainActor.assumeIsolated { handleDelete(in: window, model: model) }
                return used ? nil : event
            }
            guard let key = playbackKey(of: event) else { return event }
            let used = MainActor.assumeIsolated { handle(key, in: window, model: model) }
            return used ? nil : event
        }
    }

    /// 修飾キーなしで押した、delete (⌫ 51)・前へ消す delete (⌦ 117)。
    /// ⌦ には、押しただけで function の印が付くので、それは除いて見る
    nonisolated private static func isDeleteKey(_ event: NSEvent) -> Bool {
        guard event.keyCode == 51 || event.keyCode == 117 else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        return flags.subtracting([.numericPad, .function]).isEmpty
    }

    /// 左の結果の一覧を触っているあいだの delete キー: 選んでいる結果を、ゴミ箱に入れるかの確かめの画面に出す。
    /// (一覧に付けた onDeleteCommand・onKeyPress は、実機で効かなかったので、ここで受ける。)
    /// 文字を入力している欄では、ふつうにキーを渡す
    private static func handleDelete(in window: NSWindow, model: AppModel) -> Bool {
        guard window.attachedSheet == nil,
              MainWindow.all().contains(where: { $0 === window }),
              window.firstResponder is NSTableView,
              let job = model.selectedJob, !model.isRecording else { return false }
        model.requestDelete(job)
        return true
    }

    /// 修飾キーなしで押した、スペース (49)・下 (125)・上 (126)・左 (123) の矢印。
    /// 矢印のキーには、押しただけで numericPad と function の印が付くので、それは除いて見る
    nonisolated private static func playbackKey(of event: NSEvent) -> PlaybackKey? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        switch event.keyCode {
        case 49:
            return flags.isEmpty ? .space : nil
        case 123, 125, 126:
            guard flags.subtracting([.numericPad, .function]).isEmpty else { return nil }
            return event.keyCode == 125 ? .down : (event.keyCode == 126 ? .up : .left)
        default:
            return nil
        }
    }

    private static func handle(_ key: PlaybackKey, in window: NSWindow, model: AppModel) -> Bool {
        guard window.attachedSheet == nil,
              MainWindow.all().contains(where: { $0 === window }),
              model.player.url != nil else { return false }
        if let responder = window.firstResponder {
            if responder is NSText { return false }
            if responder is NSControl, !(responder is NSTableView) { return false }
        }
        if key == .space {
            model.practice.togglePlay()
            return true
        }
        // 矢印は、選んでいる結果の音声を開いているときだけ。左の結果の一覧を触っているあいだは、一覧の上下に使う
        // (行を押すと、一覧から手が離れる: PlayableRow)
        if window.firstResponder is NSTableView { return false }
        guard let job = model.selectedJob, model.canPlayLines(of: job) else { return false }
        switch key {
        case .down: model.practice.next()
        case .up: model.practice.previous()
        case .left: model.practice.replay()
        case .space: break
        }
        return true
    }
}

/// メニューの「メインウインドウを表示」(ウインドウを閉じたまま作業が続いているときに、開き直す)
private struct ShowMainWindowButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(AppDelegate.showMainWindowTitle) {
            guard let delegate = AppDelegate.shared, !delegate.menuOpening else {
                openWindow(id: MainWindow.id)
                return
            }
            if delegate.openMainWindow == nil {
                let openWindow = openWindow
                delegate.openMainWindow = { openWindow(id: MainWindow.id) }
            }
            delegate.showMainWindow(openIfMissing: true)
        }
        .keyboardShortcut(KeyEquivalent(Character(AppDelegate.showMainWindowKey)))
    }
}

struct KikimimiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    /// 選んでいる結果の訳す先の言語 (メニューの「〇〇語に翻訳」と書き出しの名前)。
    /// 文字起こしの最中は、結果を見ずに設定の言語にする (区間が増えるたびに、全部の区間から訳の有無を探さないように)
    private var selectedTranslationTarget: String {
        guard let job = model.selectedJob, job.status == .done, let transcript = job.transcript else {
            return model.translationLanguage
        }
        return model.translationTarget(for: transcript, in: job)
    }

    var body: some Scene {
        WindowGroup(L("Kikimimi"), id: MainWindow.id) {
            ContentView()
                // 画面の言語を変えたら、ウインドウの中身を作り直す (文を今の言語で引き直す)
                .id(model.uiLanguage)
                .background(AppLifecycleHook(delegate: appDelegate))
                .environment(model)
                .frame(minWidth: 880, minHeight: 560)
                // Finder の「このアプリケーションで開く」/ Dock アイコンへのドロップ
                .onOpenURL { url in
                    guard url.isFileURL else { return }
                    model.enqueue([url])
                }
                // 開くたびに新しいウインドウを作らず、今のウインドウで受け取る
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                // アプリに戻ったら LLM のフォルダを見直す (Finder で GGUF を置いた・消したときに、
                // 置いた LLM に「ダウンロード」を出して数 GB を取り直させたり、消えた LLM を取得済みと出したりしない)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    model.refreshLLMInstalled()
                }
        }
        .defaultSize(width: 1120, height: 740)
        .commands {
            // 画面の言語を読んでおく (変えたら、メニューも今の言語で作り直す)
            let _ = model.uiLanguage
            CommandGroup(replacing: .newItem) {
                Button(L("Open…")) { model.presentOpenPanel() }
                    .keyboardShortcut("o")
                Button(model.isRecording ? L("Stop recording and transcribe") : L("Record with microphone")) {
                    Task { await model.toggleRecording() }
                }
                .keyboardShortcut("r")
                // 会議 (マイク + この Mac の音) と、この Mac の音だけ。録音中は、上の「止める」1 つだけにする
                if !model.isRecording {
                    Button(L("Record a meeting (microphone and this Mac’s sound)")) {
                        Task { await model.toggleRecording(.meeting) }
                    }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    Button(L("Record this Mac’s sound only")) {
                        Task { await model.toggleRecording(.systemOnly) }
                    }
                }
                Button(L("Cancel selected task")) {
                    if let job = model.selectedJob { model.cancel(job) }
                }
                .keyboardShortcut(".")
                .disabled(!(model.selectedJob.map { $0.isActive || $0.isPostActive } ?? false))
                // ⌘⌫ は付けない (メニューのショートカットは、文字の欄より先に受けるので、メモの欄などで
                // 「行の初めまで消す」が使えなくなる)。一覧では delete キーで同じ画面が出る
                Button(L("Move to Trash…")) { model.requestDelete(model.selectedJob) }
                    .disabled(model.selectedJob == nil || model.isRecording)
                Divider()
                ShowMainWindowButton()
                ChatWindowButton()
                TrainingWindowButton()
            }
            CommandGroup(after: .saveItem) {
                Menu(L("Export")) {
                    // 文字起こしの最中は数えない (区間が増えるたびにメニューを作り直すので、区間を全部見ることになる)
                    ExportMenuItems(hasTranslation: model.selectedJob.map {
                        $0.status == .done && ($0.transcript?.hasTranslation ?? false)
                    } ?? false, target: selectedTranslationTarget, hasNotes: model.selectedJob?.hasNotes ?? false,
                                    hasOutline: model.selectedJob?.hasOutline ?? false,
                                    hasAnswers: model.selectedJob?.hasAnswers ?? false,
                                    hasMinutes: model.selectedJob?.hasMinutes ?? false,
                                    hasMarks: model.selectedJob?.transcript?.marks?.isEmpty == false)
                        .environment(model)
                }
                .disabled(model.selectedJob?.status != .done)
                Button(L("Copy text")) { model.copySelectedText() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .disabled(model.selectedJob?.transcript == nil)
                Divider()
                // どちらも、選んでいる結果の履歴の画面を開く (保存した、終わった結果のときだけ)
                Button(L("Save as a version…")) {
                    if let job = model.selectedJob { model.historyJobID = job.id }
                }
                .keyboardShortcut("s")
                .disabled(!(model.selectedJob.map { $0.inLibrary && $0.status == .done } ?? false))
                Button(L("History…")) {
                    if let job = model.selectedJob { model.historyJobID = job.id }
                }
                .disabled(!(model.selectedJob.map { $0.inLibrary && $0.status == .done } ?? false))
                Divider()
                // 結果の画面の「やり直す」と同じ中身 (選んでいる結果の音声を、もう一度文字起こしする。元の結果は残る)
                Menu(L("Transcribe again")) {
                    if let job = model.selectedJob {
                        RedoMenuItems(job: job)
                            .environment(model)
                    }
                }
                .disabled(!model.canRedo(model.selectedJob))
                Button(L("Audit (repetitions and mishearings)")) {
                    if let job = model.selectedJob { model.audit(job) }
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(model.selectedJob?.status != .done || model.selectedJob?.isPostActive == true)
                // 選んでいる結果の訳す先の言語へ訳す (文字起こしの最中は数えない: 区間が増えるたびにメニューを作り直すため)
                Button(L("Translate to %@", TranslationTarget.displayName(for: selectedTranslationTarget))) {
                    if let job = model.selectedJob { model.translate(job) }
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(model.selectedJob?.status != .done || model.selectedJob?.isPostActive == true
                          || (model.selectedJob.flatMap { job in
                              job.status == .done ? job.transcript.map { model.translationStats(of: $0, in: job).untranslated } : nil
                          } ?? 0) == 0)
                // 選んでいる結果だけの訳す先 (結果の画面の「訳す先」と同じ中身。設定の言語は変えない)
                Menu(L("Translate into")) {
                    if let job = model.selectedJob {
                        TranslationTargetMenuItems(job: job)
                            .environment(model)
                    }
                }
                .disabled(!(model.selectedJob.map { job in
                    job.status == .done && !(job.transcript?.segments.isEmpty ?? true)
                        && model.translationTargetBlockedReason(job) == nil
                } ?? false))
            }
            CommandMenu(L("Playback")) {
                // ショートカットはスペースキーと矢印 (PlaybackKeys。メニューに付けると、検索欄で空白や矢印を使えなくなる)
                Button(model.player.isPlaying || model.practice.isWaiting ? L("Pause (Space)") : L("Play (Space)")) {
                    model.practice.togglePlay()
                }
                .disabled(model.player.url == nil)
                Divider()
                let canPlayLines = model.selectedJob.map { model.canPlayLines(of: $0) } ?? false
                Button(L("Play next line (↓)")) { model.practice.next() }
                    .disabled(!canPlayLines)
                Button(L("Play previous line (↑)")) { model.practice.previous() }
                    .disabled(!canPlayLines)
                Button(L("Replay this line (←)")) { model.practice.replay() }
                    .disabled(!canPlayLines)
            }
        }
        // LLM とのチャットの窓 (1 つだけ)
        Window(L("Chat"), id: ChatWindow.id) {
            ChatView()
                // 画面の言語を変えたら、中身を作り直す (会話は AppModel.chat が持つので消えない)
                .id(model.uiLanguage)
                .environment(model)
                .frame(minWidth: 380)
        }
        .defaultSize(width: 480, height: 640)
        // 窓「育成」(1 つだけ。設定の窓と同じ大きさで、大きさは変えられない)
        Window(L("Training"), id: TrainingWindow.id) {
            TrainingView()
                // 画面の言語を変えたら、中身を作り直す (版と結果は AppModel.training が持つので消えない)
                .id(model.uiLanguage)
                .environment(model)
        }
        .windowResizability(.contentSize)
        Settings {
            SettingsView()
                // 画面の言語を変えたら、設定の画面も作り直す
                .id(model.uiLanguage)
                .environment(model)
                // メインのウインドウを閉じて設定だけを開いているときも、アプリに戻ったら見直す
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    model.refreshLLMInstalled()
                }
        }
    }
}
