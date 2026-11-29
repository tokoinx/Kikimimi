import AppKit
import Foundation
import KikimimiCore

/// `Kikimimi --selftest-launch [秒] [--reopen | --reopen-menu | --reopen-external] [--restore-windows] [--report <ファイル>]`
///
/// ふつうに起動して (画面も出す)、数秒後にメインのウインドウが見えているかを確かめて終わる。
/// 「起動しない」ときの診断 (`make doctor`) と、CI での起動の確認に使う。
/// 文字起こしや LLM の確認 (`--selftest-whisper` / `--selftest-llm`) は画面を出さないので、起動そのものはここで確かめる。
///
/// `--reopen` を付けると、続けてウインドウを全部閉じ、Dock や `open` から呼ばれたときと同じ合図を自分に送って、
/// ウインドウが戻るかも確かめる (`--reopen-external` は合図を送らず、外からの `open` を待つ)。
///
/// 終了コード: 0 = 成功、1 = 見えているウインドウが無い、3 = 画面の準備が終わらない (メインスレッドが止まっている)、
/// 4 = 呼ばれてもウインドウが戻らない、5 = 安全な起動の窓のボタンを押させる形 (`KIKIMIMI_SAFE_LAUNCH_CHOICE=press-…`) で、
/// 窓が出ない・ボタンが無い・押しても窓が閉じない
///
/// 確認の途中で、ふつうの終了 (`KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD=1`、安全な起動の窓の「ききみみを終了」・⌘Q、
/// 窓で待つ形 `KIKIMIMI_SAFE_LAUNCH_CHOICE=wait` で人が終える) をした時は、終わる前 (applicationWillTerminate の
/// 印を消した後) に、その時までの行と、印が残っているかを書く (終了コードは、ふつうの終了の 0)。
/// 秒の上限は 600 (人が手で確かめる時の長さ)。既定は 5
///
/// whisper.cpp / llama.cpp の情報は、別のスレッドで取る。取るのに Metal の準備で 15〜46 秒かかる事があり、
/// メインスレッドで待つと、止まった時の見張りも仕掛けられず、結果も書かれないため。
enum LaunchSelfTest {
    /// 起動の前に呼ぶ。数秒後の確認を予約するだけで、すぐに戻る
    static func arm(arguments: [String]) {
        let seconds: Double = {
            guard let i = arguments.firstIndex(of: "--selftest-launch"), i + 1 < arguments.count,
                  let value = Double(arguments[i + 1]), value > 0 else { return 5 }
            // 上限 600 秒 (人が手で確かめる時に、窓を触る間。tools/monkey/manual_check.sh)
            return min(value, 600)
        }()
        let reportPath: String? = {
            guard let i = arguments.firstIndex(of: "--report"), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }()
        let external = arguments.contains("--reopen-external")
        let viaMenu = arguments.contains("--reopen-menu")
        let reopen = external || viaMenu || arguments.contains("--reopen")
        let header = [
            LaunchLog.versionLine + " launch self-test",
            LaunchLog.environmentLine,
            "other instances: \(LaunchLog.otherInstances())",
        ]
        // whisper.cpp / llama.cpp の情報は別のスレッドで取る。結果を書く時に、取れている分だけを入れる
        let engines = EngineInfo()
        DispatchQueue.global(qos: .userInitiated).async {
            engines.setWhisper(LaunchLog.whisperInfo)
            engines.setLlama(LaunchLog.llamaInfo)
        }
        // 結果を書く。見出しの次に、その時点で取れている whisper.cpp / llama.cpp の情報を入れる
        let report: ([String], Int32) -> Never = { lines, code in
            finish(header + engines.lines() + lines, code: code, reportPath: reportPath)
        }
        // 確かめが、ふつうの終了をした時 (KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD=1・安全な起動の窓の「ききみみを終了」を押す・⌘Q を送る・
        // 窓で待つ形で人が終える。AppDelegate の applicationWillTerminate から): 終わる前に結果を書く。
        // 外から終わらせた時は書かない (確かめの途中で終わったのに、合格の行が出ないように)
        if SafeLaunchSelfTestHooks().reportsOnQuit {
            MainActor.assumeIsolated {
                reportOnQuit = {
                    var lines: [String] = []
                    _ = describeWindows(into: &lines)
                    lines += safeLaunchLines()
                    let left = AppDelegate.shared?.model?.launchGuard.map { FileManager.default.fileExists(atPath: $0.url.path) }
                    lines.append("SAFE LAUNCH: quit normally; launch mark left \(left.map { $0 ? "yes" : "no" } ?? "unknown")")
                    lines.append("LAUNCH SELFTEST OK")
                    write(header + engines.lines() + lines, code: 0, reportPath: reportPath)
                }
            }
        }
        let hangLimit = seconds + (reopen ? 45 : 20)
        // メインスレッドが止まったまま (画面の準備が終わらない) なら、別のスレッドから知らせて終わる
        DispatchQueue.global().asyncAfter(deadline: .now() + hangLimit) {
            report(["LAUNCH SELFTEST FAILED: the main thread did not respond for \(Int(hangLimit)) s"], 3)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            var first: [String] = []
            let visible = MainActor.assumeIsolated { describeWindows(into: &first) }
            // 安全な起動の行 (前の起動の印が残っていたか・どれを選んだ事にしたか・読み込んだ数ととっておいた数)
            first += MainActor.assumeIsolated { safeLaunchLines() }
            // 安全な起動の窓のボタンを押させる形で、押せなかった (SelfTestUI.swift の SafeLaunchPressDriver)
            if first.contains(where: { $0.hasPrefix("SAFE LAUNCH FAILED") }) {
                report(first + ["LAUNCH SELFTEST FAILED: the safe launch sheet could not be used as asked"], 5)
            }
            guard visible > 0 else {
                report(first + ["LAUNCH SELFTEST FAILED: the app is running but shows no main window"], 1)
            }
            guard reopen else {
                report(first + ["LAUNCH SELFTEST OK"], 0)
            }
            // ウインドウを全部閉じても動き続ける状態 (作業中と同じ) にしてから、呼び戻せるかを確かめる
            MainActor.assumeIsolated {
                AppDelegate.shared?.keepRunningWithoutWindows = true
                // --reopen-menu: ウインドウの開き方を忘れさせて、メニューの動作で開く道を確かめる
                if viaMenu { AppDelegate.shared?.openMainWindow = nil }
                for window in MainWindow.all() { window.close() }
            }
            let afterFirst = first
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let left = MainActor.assumeIsolated { MainWindow.all().filter { $0.isVisible }.count }
                let afterClose = afterFirst + ["after closing: \(left) visible main window(s)"]
                if !external { sendReopenToSelf() }
                DispatchQueue.main.asyncAfter(deadline: .now() + (external ? 15 : 4)) {
                    var last = afterClose
                    let back = MainActor.assumeIsolated { describeWindows(into: &last) }
                    let helped = MainActor.assumeIsolated { AppDelegate.shared?.windowsReopened ?? -1 }
                    last.append("reopen (\(external ? "external open" : "sent to self")): \(back) visible main window(s),"
                                + " opened by the app's own fallback \(helped) time(s)")
                    guard back > 0 else {
                        report(last + ["LAUNCH SELFTEST FAILED: no window came back after the reopen request"], 4)
                    }
                    report(last + ["LAUNCH SELFTEST OK"], 0)
                }
            }
        }
    }

    /// ウインドウの一覧を書き足し、見えているメインのウインドウの数を返す
    @MainActor
    private static func describeWindows(into lines: inout [String]) -> Int {
        let windows = NSApplication.shared.windows
        lines.append("windows: \(windows.count), app active: \(NSApplication.shared.isActive)")
        for window in windows {
            let frame = window.frame
            lines.append("  \(window.identifier?.rawValue ?? "(no id)") \"\(window.title)\""
                         + " \(Int(frame.width))x\(Int(frame.height))"
                         + (window.isVisible ? " visible" : " hidden")
                         + (window.isMiniaturized ? " miniaturized" : ""))
        }
        return MainWindow.all().filter { $0.isVisible && !$0.isMiniaturized }.count
    }

    /// 安全な起動の行 (AppModel+SafeLaunch)。保存先を開かない起動 (一時のライブラリを渡さない時) では、使っていない事を書く
    @MainActor
    private static func safeLaunchLines() -> [String] {
        guard let model = AppDelegate.shared?.model else { return ["SAFE LAUNCH: unknown (the window has not handed over its model)"] }
        guard model.launchGuard != nil else { return ["SAFE LAUNCH: not used (no library folder in this launch)"] }
        var lines = model.safeLaunchReport
        // 人が手で確かめる形 (窓で待ち、終了を呼ばない): 人が知らせの窓の「Finder で表示」を押したかと、見せたファイル
        let hooks = SafeLaunchSelfTestHooks()
        if hooks.press == .wait, !hooks.quitAfterLoad {
            if let revealed = model.selfTestRevealedFiles {
                let names = revealed.map { url in
                    String(url.deletingLastPathComponent().lastPathComponent.prefix(8)) + "/" + url.lastPathComponent
                }
                lines.append("NOTICE: Show in Finder was pressed; revealed \(revealed.count) file(s) \(names);"
                             + " the real Finder was \(hooks.realFinder ? "asked to open" : "not opened")")
            } else {
                lines.append("NOTICE: Show in Finder was not pressed")
            }
        }
        return lines
    }

    /// Dock のアイコンを押したとき・動いているアプリを `open` したときに届く合図 (reopen) を、自分に送る
    private static func sendReopenToSelf() {
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass),
                                           eventID: AEEventID(kAEReopenApplication),
                                           targetDescriptor: NSAppleEventDescriptor.currentProcess(),
                                           returnID: AEReturnID(kAutoGenerateReturnID),
                                           transactionID: AETransactionID(kAnyTransactionID))
        _ = try? event.sendEvent(options: [.noReply], timeout: 5)
    }

    /// 確かめが、ふつうの終了をする時に、結果を書く (arm が、KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD=1 の時だけ入れる。ほかは nil)
    @MainActor static var reportOnQuit: (@MainActor () -> Void)?

    private static func finish(_ lines: [String], code: Int32, reportPath: String?) -> Never {
        write(lines, code: code, reportPath: reportPath)
        exit(code)
    }

    /// 結果を書く (終わらない)
    private static func write(_ lines: [String], code: Int32, reportPath: String?) {
        // macOS が確認のあいだに本物の設定へ書いた物を元に戻し、戻した鍵を合格の行の前に出す (合否・終了コードは変えない)
        let restored = SettingsWriter.putBackAfterSelfTest().map { SettingsSnapshot.reportLines(restored: $0) } ?? []
        let lines = SettingsSnapshot.insert(restored, into: lines, before: "LAUNCH SELFTEST OK")
        let text = lines.joined(separator: "\n") + "\n"
        FileHandle.standardError.write(Data(text.utf8))
        LaunchLog.note("launch self-test finished with code \(code)")
        if let reportPath {
            try? text.write(toFile: (reportPath as NSString).expandingTildeInPath, atomically: true, encoding: .utf8)
        }
    }
}

/// whisper.cpp / llama.cpp の情報の入れ物。別のスレッドが書き、結果を書く時に読む (ロックで守る)
private final class EngineInfo: @unchecked Sendable {
    private let lock = NSLock()
    private let started = Date()
    private var whisper: String?
    private var llama: String?

    func setWhisper(_ value: String) {
        lock.lock(); defer { lock.unlock() }
        whisper = value
    }

    func setLlama(_ value: String) {
        lock.lock(); defer { lock.unlock() }
        llama = value
    }

    /// 取れている物は値を、まだの物は取り始めてからの秒数を書いた 2 行
    func lines() -> [String] {
        lock.lock(); defer { lock.unlock() }
        let waiting = "(not ready after \(Int(Date().timeIntervalSince(started))) s)"
        return ["whisper.cpp: " + (whisper ?? waiting),
                "llama.cpp:   " + (llama ?? waiting)]
    }
}
