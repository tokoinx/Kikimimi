// 安全な起動の所: 前の起動が、保存した結果の読み込みの途中で終わった時に、読み込む前に利用者に選ばせる。
// 印の読み書きは KikimimiCore の LaunchGuard。窓は Views/SafeLaunchSheet.swift。

import AppKit
import Foundation
import KikimimiCore

extension AppModel {
    /// 一覧に入れてから、印を消すまでの長さ (この間に落ちたら、次の起動で窓を出す)
    static let launchGuardClearDelay: UInt64 = 3_000_000_000

    /// 起動で保存先を使い始める時に呼ぶ。前の印が残っていなければ、印を書きながら読み込む。
    /// 残っていれば、読み込まずに窓を出す (確認用の起動では、窓で待たずに、環境変数の選びで進む)。
    /// 利用者が選ばない限り、どのファイルも名前を変えない・読み飛ばさない
    func startLibraryOnLaunch() {
        guard let writer = library else { return }
        let store = writer.store
        let mark = LaunchGuard(root: store.root, appVersion: LaunchLog.versionLine)
        launchGuard = mark
        guard let unfinished = mark.leftover() else {
            safeLaunchReport = ["SAFE LAUNCH: no leftover state"]
            loadLibrary(launchGuard: mark)
            return
        }
        let prompt = SafeLaunchPrompt(unfinished) { id in
            FileManager.default.fileExists(atPath: store.documentURL(for: id).path)
        }
        LaunchLog.note("safe launch: the last launch did not finish (stage \(unfinished.stage?.rawValue ?? "unknown"),"
                       + " result \(unfinished.resultID?.uuidString ?? "unknown"))")
        let hooks = SafeLaunchSelfTestHooks()
        if LaunchMode.current.isSelfTest, let press = hooks.press {
            // 確認用の起動で、押す形の時: ふつうの起動と同じに本物の窓を出し、機械にボタンを押させる (SelfTestUI.swift)
            safeLaunchReport = []
            safeLaunchPrompt = prompt
            SafeLaunchPressDriver.start(press, prompt: prompt, model: self, quitAfter: hooks.quitAfterLoad)
        } else if LaunchMode.current.isSelfTest {
            let choice = prompt.resolve(hooks.choice)
            safeLaunchReport = [prompt.reportLine(choice: choice)]
            apply(choice, for: prompt)
        } else {
            safeLaunchPrompt = prompt
        }
    }

    /// 窓のボタン (SafeLaunchSheet) から: 選んだ事を行い、窓を閉じる
    func chooseSafeLaunch(_ choice: SafeLaunchChoice) {
        guard let prompt = safeLaunchPrompt else { return }
        safeLaunchPrompt = nil
        let resolved = prompt.resolve(choice)
        LaunchLog.note("safe launch: chose \(resolved.rawValue)")
        // 確認用の起動 (本物の窓のボタンを機械に押させた時) の報告に、選んだ事の行を足す
        if LaunchMode.current.isSelfTest { safeLaunchReport.append(prompt.reportLine(choice: resolved)) }
        apply(resolved, for: prompt)
    }

    private func apply(_ choice: SafeLaunchChoice, for prompt: SafeLaunchPrompt) {
        switch choice {
        case .load:
            loadLibrary(launchGuard: launchGuard)
        case .setAside:
            loadLibrary(launchGuard: launchGuard, setAsideID: prompt.setAsideID)
        case .skip:
            // この回は読み込まない。新しい文字起こしと、その保存は、ふつうに動く。
            // 印は、読み込んだ時と同じ決まりで書き直して、3 秒後に消す (次の起動では、ふつうに読み込む)
            launchGuard?.showing()
            libraryLoadFinished = true
            if let root = library?.store.root {
                // 前の起動が、知らせを出す前に終わった時に、とっておいたファイルも「Finder で表示」に入れる (文は足さない)
                let earlier = launchGuard?.setAsideFiles() ?? []
                appendNotice(L("Saved results were not loaded this time. They will be loaded the next time you open Kikimimi."),
                             files: [root] + earlier)
            }
            safeLaunchReport.append("SAFE LAUNCH: loaded 0 result(s), set aside 0 (0 by the choice)")
            safeLaunchReport.append("SAFE LAUNCH: notice: not loaded this time; files for Show in Finder \(noticeFiles.count)")
            scheduleLaunchGuardClear()
        }
    }

    /// 起動の時の読み込みで、一覧に入れ終えた (AppModel+Library の loadLibrary から)。
    /// 段階を showing にして、3 秒後 (メインスレッドの上で) に印を消す
    /// unreadable・newer は、知らせの段の数を報告に書くため (読めなかったファイル・新しい版のファイル)
    func launchLoadDelivered(loaded: Int, setAside: Int, byChoice: Int, unreadable: Int, newer: Int) {
        launchGuard?.showing()
        safeLaunchReport.append("SAFE LAUNCH: loaded \(loaded) result(s), set aside \(setAside) (\(byChoice) by the choice)")
        // 知らせの段 (確認が読めるように): 自分でとっておいた段・読めなかった段・新しい版の段と、「Finder で表示」のファイルの数
        let chosenParagraph = byChoice > 0
            && (notice.message?.contains(L("The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.")) ?? false)
        safeLaunchReport.append("SAFE LAUNCH: notice: set aside by the choice \(chosenParagraph ? "yes" : "no"), unreadable \(unreadable),"
                                + " newer \(newer); files for Show in Finder \(noticeFiles.count)")
        // 確認用の起動の時だけ: わざと、一覧に入れた直後 (印を消す前) に落ちる (安全な起動の確かめ)
        let hooks = SafeLaunchSelfTestHooks()
        if hooks.crashAfterLoad { fatalError("self-test: crash after loading the library") }
        scheduleLaunchGuardClear()
        // 確認用の起動の時だけ: 一覧に入れた 1 秒後 (印を消す 3 秒より前) に、ふつうの終了をする (印が消える事の確かめ)
        if hooks.quitAfterLoad {
            Task { @MainActor [weak self] in
                guard let self else { return }
                await SafeLaunchPressDriver.quitNormally(model: self)
            }
        }
    }

    private func scheduleLaunchGuardClear() {
        guard let mark = launchGuard else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: AppModel.launchGuardClearDelay)
            // 窓がまた出ている (選ぶ前) 時は消さない
            guard self?.safeLaunchPrompt == nil else { return }
            mark.clear()
        }
    }

    /// 窓の「ききみみを終了」(SafeLaunchSheet。⌘Q もこのボタンに届く): まだ選んでいないので、印は残す (次の起動で、また窓が出る)。
    /// シートが出たままでは、macOS が終了を断るので、窓を閉じてから、閉じきった後に、ふつうの終了を呼ぶ
    func quitFromSafeLaunch() {
        guard let prompt = safeLaunchPrompt else { return }
        safeLaunchQuitUndecided = true
        safeLaunchPrompt = nil
        LaunchLog.note("safe launch: quit without choosing")
        if LaunchMode.current.isSelfTest { safeLaunchReport.append(prompt.quitReportLine()) }
        Task { @MainActor in
            // 次の回りまで待ち、シートが閉じきるのを待つ (長くて 3 秒)
            await Task.yield()
            let end = Date().addingTimeInterval(3)
            while MainWindow.all().contains(where: { $0.attachedSheet != nil }), Date() < end {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            NSApplication.shared.terminate(nil)
            // ここに来るのは、終了が断られた時だけ
            LaunchLog.note("safe launch: the quit returned without ending the app")
            if LaunchMode.current.isSelfTest {
                safeLaunchReport.append("SAFE LAUNCH: the quit from the sheet returned without ending the app")
            }
        }
    }

    /// ふつうに終了する時 (applicationWillTerminate): 印を消す。窓が出たまま (利用者がまだ選んでいない) の時と、
    /// 窓の「ききみみを終了」で終わる時は消さない
    func launchGuardOnQuit() {
        guard safeLaunchPrompt == nil, !safeLaunchQuitUndecided, let mark = launchGuard else { return }
        // 裏の列で読み込みの途中なら、読み終えるまで待ってから消す (後から印が書かれて残らないように)
        library?.flush()
        mark.clear()
    }
}
