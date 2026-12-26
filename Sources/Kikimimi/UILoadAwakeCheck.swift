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
    /// 確かめて、出力の行と失敗したかを返す。変えた物 (結果の状態・チャットの相・linger) は、段 7 で元に戻す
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
            return "busy \(model.isBusy), held \(activity.isHeld), lingering \(activity.isLingering), begins \(activity.beginCount), ends \(activity.endCount), "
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

        /// 0.05 秒おきに、合うまで見る (settle() を使わない。長さを測る段の為)。合ったかと、かかった秒を返す
        func poll(upTo limit: Double, _ condition: () -> Bool) async -> (ok: Bool, seconds: Double) {
            let start = UILoadSelfTest.now()
            while true {
                await UILoadSelfTest.sleep(0.05)
                let took = UILoadSelfTest.seconds(from: start, to: UILoadSelfTest.now())
                if condition() { return (true, took) }
                if took >= limit { return (false, took) }
            }
        }
        func text(_ seconds: Double) -> String { String(format: "%.2f", seconds) + " s" }

        // 確認の間だけ変える物の、始める前の値
        let lingerBefore = activity.linger
        let busyBefore = model.isBusy
        let phaseBefore = chat.phase
        let postBefore = donePlain.postState
        // 確認用の「文字起こし中」の結果は、確認の間だけ「中止」にする
        // (「終わった」にすると、ライブラリに保存されるので、中止にする。TRAINING CHECK と同じ)
        let busyJobs = model.jobs.filter { $0.isActive }
        let busyStatus = busyJobs.map(\.status)

        // 段 1〜4 は、仕事が終わったらすぐ知らせを終える形 (linger 0) で見る。持ったままにする長さは、段 5・6 で見る
        activity.linger = 0
        model.refreshWorkActivity()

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

        // 5. 仕事が終わった後も、linger の間は、同じ知らせを持ったままで、その後に終わる
        let testLinger = 2.0
        activity.linger = testLinger
        // 仕事を終えた後の見直しが、これより遅れた回は、数えずにやり直す (maxTries 回まで)。
        // Mac が一時止まって見直しが遅れると、知らせが、決めた長さだけ残ってから終わったのか、すぐ終わっていたのかを、
        // 見分けられない (誤って落とさない・見ていないのに通さない為)
        let lateLimit = testLinger - 0.5
        let maxTries = 3
        /// 数えなかった回が在る時に、行の終わりに足す文
        func lateNote(_ late: Int) -> String {
            if late == 0 { return "" }
            if late >= maxTries {
                return "; could not tell: the look came \(text(lateLimit)) or more after the work ended in all \(maxTries) tries"
            }
            return "; \(late) earlier \(late == 1 ? "try was" : "tries were") not counted (the look came too late to tell)"
        }

        var stayOK = false
        var stayDetail = ""
        var stayLate = 0
        for _ in 1...maxTries {
            let endsBeforeStay = activity.endCount
            chat.selfTestSetPhase(.answering)
            let stayHeld = await poll(upTo: 2) { model.isBusy && activity.isHeld && listMatches(held: true) }
            chat.selfTestSetPhase(.idle)
            // 長さは、仕事を終えた時から測る。初めの見直しの様子と、それが何秒後だったかも控える
            let workEnded = UILoadSelfTest.now()
            var firstLook: (ok: Bool, state: String, after: Double)?
            let stay = await poll(upTo: testLinger + 5) {
                if firstLook == nil {
                    let after = UILoadSelfTest.seconds(from: workEnded, to: UILoadSelfTest.now())
                    firstLook = (!model.isBusy && activity.isHeld && activity.isLingering && listMatches(held: true), state(), after)
                }
                return !activity.isHeld
            }
            let stayGone = await poll(upTo: 2) { listMatches(held: false) }
            let lookedAfter = firstLook?.after ?? 0
            let late = lookedAfter >= lateLimit
            if late { stayLate += 1 }
            stayOK = !late && stayHeld.ok && firstLook?.ok == true && stay.ok && stay.seconds >= testLinger - 0.1
                && activity.endCount == endsBeforeStay + 1 && stayGone.ok
            stayDetail = "linger \(text(testLinger)), \(text(lookedAfter)) after the work ended: \(firstLook?.state ?? "not seen"); "
                + (stay.ok ? "held for \(text(stay.seconds))" : "still held after \(text(stay.seconds))")
                + ", then: \(state()), ends before \(endsBeforeStay)"
            if !late { break }
        }
        step("the hold stays for a while after the work ends", stayOK, stayDetail + lateNote(stayLate))

        // 6. その間に仕事が戻れば、同じ知らせのまま続ける (始め直さない・前の待ちで終わらない)
        var backAllOK = false
        var backDetail = ""
        var backLate = 0
        for _ in 1...maxTries {
            chat.selfTestSetPhase(.answering)
            let backHeld = await poll(upTo: 2) { model.isBusy && activity.isHeld && listMatches(held: true) }
            let beginsBack = activity.beginCount
            let endsBack = activity.endCount
            chat.selfTestSetPhase(.idle)
            let paused = UILoadSelfTest.now()
            await UILoadSelfTest.sleep(0.5)
            // 0.5 秒のつもりの待ちが、実際に何秒だったか (長すぎた回は、知らせが正しく終わった後かもしれないので、数えない)
            let pause = UILoadSelfTest.seconds(from: paused, to: UILoadSelfTest.now())
            let late = pause >= lateLimit
            let pauseOK = !model.isBusy && activity.isLingering && listMatches(held: true)
            let pauseState = state()
            chat.selfTestSetPhase(.answering)
            // linger より長く待っても、終わらない
            await UILoadSelfTest.sleep(testLinger + 1)
            let backOK = model.isBusy && activity.isHeld && !activity.isLingering && activity.beginCount == beginsBack
                && activity.endCount == endsBack && listMatches(held: true)
            let backState = state()
            chat.selfTestSetPhase(.idle)
            // 終わった回数は、待ちの条件に入れず、後で見る (遅れた回は、回数が合わないので、待ちきるまで回ってしまう)
            let backEnded = await poll(upTo: testLinger + 5) { !activity.isHeld && listMatches(held: false) }
            if late { backLate += 1 }
            backAllOK = !late && backHeld.ok && pauseOK && backOK && backEnded.ok && activity.endCount == endsBack + 1
            backDetail = "linger \(text(testLinger)), \(text(pause)) after the work ended: \(pauseState); "
                + "\(text(testLinger + 1)) after it came back: \(backState); "
                + "\(backEnded.ok ? "ended" : "NOT ended") \(text(backEnded.seconds)) after the last work: \(state()), "
                + "begins before \(beginsBack), ends before \(endsBack)"
            if !late { break }
        }
        step("work that comes back in that time keeps the same hold", backAllOK, backDetail + lateNote(backLate))

        // 7. 変えた物を、始める前と同じに戻す。在り無しがそろうのは、すぐ終える形で見て、その後に linger を戻す
        // (先に戻すと、始める前に仕事が無かった時は、知らせが 15 秒残るので)
        activity.linger = 0
        model.refreshWorkActivity()
        for (job, status) in zip(busyJobs, busyStatus) { job.status = status }
        chat.selfTestSetPhase(phaseBefore)
        donePlain.postState = postBefore
        let restored = await check {
            model.isBusy == busyBefore && activity.isHeld == model.isBusy && listMatches(held: model.isBusy)
                && busyJobs.map(\.status) == busyStatus && chat.phase == phaseBefore && donePlain.postState == postBefore
        }
        activity.linger = lingerBefore
        model.refreshWorkActivity()
        step("the state is the same as before the check",
             restored.ok && activity.linger == lingerBefore && activity.isHeld == model.isBusy,
             "\(state()), linger \(text(activity.linger)) (before \(text(lingerBefore))), busy before \(busyBefore), \(busyJobs.count) running self-test results put back, \(restored.waited)")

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
