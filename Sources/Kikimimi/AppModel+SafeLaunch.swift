// 安全な起動の所: 前の起動が、保存した結果の読み込みの途中で終わった時に、読み込む前に利用者に選ばせる。
// 印の読み書きは KikimimiCore の LaunchGuard。窓は Views/SafeLaunchSheet.swift。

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
        if LaunchMode.current.isSelfTest {
            let choice = prompt.resolve(SafeLaunchSelfTestHooks().choice)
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
                appendNotice(L("Saved results were not loaded this time. They will be loaded the next time you open Kikimimi."),
                             files: [root])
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
        if SafeLaunchSelfTestHooks().crashAfterLoad { fatalError("self-test: crash after loading the library") }
        scheduleLaunchGuardClear()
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

    /// ふつうに終了する時 (applicationWillTerminate): 印を消す。窓が出たまま (利用者がまだ選んでいない) の時は消さない
    func launchGuardOnQuit() {
        guard safeLaunchPrompt == nil, let mark = launchGuard else { return }
        // 裏の列で読み込みの途中なら、読み終えるまで待ってから消す (後から印が書かれて残らないように)
        library?.flush()
        mark.clear()
    }
}
