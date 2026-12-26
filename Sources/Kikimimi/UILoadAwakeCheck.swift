// 仕事の間、Mac 本体が自動で眠らないようにする仕組みの確認 (AWAKE CHECK)。
// 仕事の在り無しを切り替えて、アプリ自身の状態 (AppModel.workActivity) と、macOS の一覧 (眠りを止める印) の両方を見る。
// 音を出さない・窓を足さない・絵を撮らない・設定に書かない。

import Foundation
import IOKit.pwr_mgt
import KikimimiCore

/// macOS の一覧から、このプロセスの「眠りを止める印」を読む (読めなかった時は nil)
func ownSleepAssertions() -> [(type: String, name: String)]? {
    var unmanaged: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess else { return nil }
    // 印が 1 つも無い時は、辞書そのものが無い事が在る
    guard let all = unmanaged?.takeRetainedValue() as? [NSNumber: Any] else { return [] }
    let own = (all[NSNumber(value: ProcessInfo.processInfo.processIdentifier)] as? [[String: Any]]) ?? []
    return own.map { item in
        (type: item[kIOPMAssertionTypeKey] as? String ?? "?", name: item[kIOPMAssertionNameKey] as? String ?? "?")
    }
}

extension LoadRun {
    /// 確かめて、出力の行と失敗したかを返す。変えた物 (結果の状態・チャットの相) は、段 5 で元に戻す
    /// (途中の段が落ちても、終わりまで進むので、必ず戻る)
    func awakeCheck() async -> (lines: [String], failed: Bool) {
        Self.live("awake check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("AWAKE: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }

        // 物差し: 1 つの知らせが、この Mac の一覧にどう見えるか。使えない時は nil で、アプリ自身の状態だけを見る
        let yardstick: [String]?
        switch await measureOneActivity() {
        case .shape(let types):
            yardstick = types
            lines.append("AWAKE: the system's list shows one activity as: \(Self.describeAssertions(types))")
        case .unusable(let why):
            yardstick = nil
            lines.append("AWAKE: note: the system's list is not usable here (\(why)); only the app's own state was checked")
        }

        let activity = model.workActivity
        let chat = model.chat
        // 一覧が、求める形か (物差しが無い時は、一覧を見ない)
        func listMatches(held: Bool) -> Bool {
            guard let yardstick else { return true }
            return Self.assertionTypes(named: WorkActivity.reason) == (held ? yardstick : [])
        }
        func state() -> String {
            let list = yardstick == nil ? "not checked"
                : Self.assertionTypes(named: WorkActivity.reason).map(Self.describeAssertions) ?? "could not be read"
            return "busy \(model.isBusy), held \(activity.isHeld), begins \(activity.beginCount), ends \(activity.endCount), "
                + "system's list: \(list)"
        }
        /// 落ち着くのを待ってから見る。まだ求める形でなければ、2 秒まで見直す。合ったかと、待った長さの文を返す
        func check(_ condition: () -> Bool) async -> (ok: Bool, waited: String) {
            let start = UILoadSelfTest.now()
            await settle()
            let settled = UILoadSelfTest.now()
            var ok = condition()
            while !ok, UILoadSelfTest.seconds(from: settled, to: UILoadSelfTest.now()) < 2 {
                await UILoadSelfTest.sleep(0.05)
                ok = condition()
            }
            let waited = UILoadSelfTest.seconds(from: start, to: UILoadSelfTest.now())
            return (ok, "waited " + String(format: "%.2f", waited) + " s")
        }

        // 確認の間だけ変える物の、始める前の値
        let busyBefore = model.isBusy
        let phaseBefore = chat.phase
        let postBefore = donePlain.postState
        // 確認用の「文字起こし中」の結果は、確認の間だけ「中止」にする
        // (「終わった」にすると、ライブラリに保存されるので、中止にする。TRAINING CHECK と同じ)
        let busyJobs = model.jobs.filter { $0.isActive }
        let busyStatus = busyJobs.map(\.status)

        // 1. 仕事を無しにする
        for job in busyJobs { job.status = .cancelled }
        chat.selfTestSetPhase(.idle)
        donePlain.postState = .idle
        let none = await check { !model.isBusy && !activity.isHeld && listMatches(held: false) }
        step("nothing is held when no work is left", none.ok, "\(state()), \(none.waited)")

        // 2. 仕事を 1 つ (チャットの答え) 在る事にする
        let beginsBefore = activity.beginCount
        chat.selfTestSetPhase(.answering)
        let one = await check {
            model.isBusy && activity.isHeld && activity.beginCount == beginsBefore + 1 && listMatches(held: true)
        }
        step("work starts one hold", one.ok, "\(state()), begins before \(beginsBefore), \(one.waited)")

        // 3. もう 1 つ (結果の翻訳) を足し、それから、先の 1 つ (チャット) を終える。どちらでも、知らせは 1 つのまま
        let beginsHeld = activity.beginCount
        let endsHeld = activity.endCount
        func stillOneHold() -> Bool {
            model.isBusy && activity.isHeld && activity.beginCount == beginsHeld && activity.endCount == endsHeld
                && listMatches(held: true)
        }
        donePlain.postState = .running(.translate, message: L("Translating…"), progress: 0.4)
        let two = await check(stillOneHold)
        let twoState = state()
        chat.selfTestSetPhase(.idle)
        let left = await check(stillOneHold)
        step("more work does not start a second hold", two.ok && left.ok,
             "with two: \(twoState), \(two.waited); after the first ended: \(state()), \(left.waited)")

        // 4. 残りの仕事も終える
        donePlain.postState = .idle
        let ended = await check {
            !model.isBusy && !activity.isHeld && activity.endCount == endsHeld + 1 && listMatches(held: false)
        }
        step("the hold ends with the work", ended.ok, "\(state()), ends before \(endsHeld), \(ended.waited)")

        // 5. 変えた物を、始める前と同じに戻す
        for (job, status) in zip(busyJobs, busyStatus) { job.status = status }
        chat.selfTestSetPhase(phaseBefore)
        donePlain.postState = postBefore
        let restored = await check {
            model.isBusy == busyBefore && activity.isHeld == model.isBusy && listMatches(held: model.isBusy)
                && busyJobs.map(\.status) == busyStatus && chat.phase == phaseBefore && donePlain.postState == postBefore
        }
        step("the state is the same as before the check", restored.ok,
             "\(state()), busy before \(busyBefore), \(busyJobs.count) running self-test results put back, \(restored.waited)")

        lines.append(failure.map { "AWAKE CHECK FAILED: \($0)" } ?? "AWAKE CHECK OK")
        return (lines, failure != nil)
    }

    /// 物差しを測った結果
    private enum ActivityMeasure {
        /// 一覧に出た印の種類 (並べ替えた物。1 つ以上)
        case shape([String])
        /// この環境では、一覧を使えない (その訳)
        case unusable(String)
    }

    /// WorkActivity を通さずに、知らせを直に 1 つ始めて終え、macOS の一覧にどう出るかを測る。
    /// 種類の名前や数を決め打ちにしないのは、macOS の版や仮想の機械で、見え方が違うかもしれないため
    private func measureOneActivity() async -> ActivityMeasure {
        let name = "Kikimimi self-test: awake probe"
        guard ownSleepAssertions() != nil else { return .unusable("it could not be read") }
        let token = ProcessInfo.processInfo.beginActivity(options: [.userInitiated], reason: name)
        let shown = await Self.assertionTypes(named: name, until: { !$0.isEmpty })
        ProcessInfo.processInfo.endActivity(token)
        let after = await Self.assertionTypes(named: name, until: { $0.isEmpty })
        guard let shown, let after else { return .unusable("it could not be read") }
        guard !shown.isEmpty else { return .unusable("a test activity did not appear in it") }
        guard after.isEmpty else {
            return .unusable("a test activity stayed in it after it ended: \(Self.describeAssertions(after))")
        }
        return .shape(shown)
    }

    /// 求める形になるまで、2 秒まで、一覧を読み直す (ふつうは 1 回目で合う)。終わりに読んだ物を返す
    private static func assertionTypes(named name: String, until matches: ([String]) -> Bool) async -> [String]? {
        let start = UILoadSelfTest.now()
        var types = assertionTypes(named: name)
        while !(types.map(matches) ?? false), UILoadSelfTest.seconds(from: start, to: UILoadSelfTest.now()) < 2 {
            await UILoadSelfTest.sleep(0.05)
            types = assertionTypes(named: name)
        }
        return types
    }

    /// この名前の印だけの、種類の並び (並べ替えた物)。ほかの名前の印は数えない。一覧を読めなければ nil
    private static func assertionTypes(named name: String) -> [String]? {
        ownSleepAssertions()?.filter { $0.name == name }.map(\.type).sorted()
    }

    /// 種類ごとの数の文 (例: `1 x PreventUserIdleSystemSleep`)。無ければ `none`
    private static func describeAssertions(_ types: [String]) -> String {
        if types.isEmpty { return "none" }
        return Dictionary(grouping: types, by: { $0 }).sorted { $0.key < $1.key }
            .map { "\($0.value.count) x \($0.key)" }.joined(separator: ", ")
    }
}
