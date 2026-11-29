// 画面の重さの確認の、参考の行 (目安と比べず、合否にも終了コードにも入れない): 一覧の終わりへ小刻みに追いつく
// (TailCatchUp。macOS 15 以降) 仕組みが入っていない 2 つの道の重さを測る。
// (ア)「末尾へ」のボタンで、一覧の頭から終わりへ跳ぶ。(イ) 追いかけている時に、600 行より多い行がいっぺんに増える
// (700 行と 2000 行。どちらも、小刻みにせず 1 回で終わりへ跳ぶ)。動き (追いつき方) は変えない。

import Foundation
import KikimimiCore

extension LoadRun {
    /// 参考の行の頭 (この形の行を、この段だけが出す)
    static let tailJumpPrefix = "UI LOAD: reference (not compared with any limit): "

    /// 参考の段: 文字起こし中の結果で (ア)(イ) を 1 回ずつ行い、それぞれ、メインが空くまでの時間・見張りのいちばん長い待ち
    /// (描き終わるまでに、メインがいちばん長く止まった長さ)・作った行の body の数を出す。
    /// ほかの測り・絵・確認がすべて終わったあと (いちばん後ろ) に呼ぶ。文字起こし中の結果の行が 2700 増える
    func tailJumpReference() async -> [String] {
        let stageStarted = UILoadSelfTest.now()
        var lines = [Self.tailJumpPrefix + "legend: paths without the tail catch-up (TailCatchUp, macOS 15 or later)."
                     + " To the end from the top = scroll the running job's list to its first row and stop following,"
                     + " then do what the To the end button does (follow again and scroll to the last row);"
                     + " burst of N = N rows added at once (one AppModel.applyLive) while following the end."
                     + " idle after = until the main thread is idle (gives up after 2 s);"
                     + " longest wait = the longest watchdog wait from the start until 1 s after it was idle;"
                     + " row bodies = PlayableRow bodies during the action"]
        Self.live("reference: tail jumps")
        player.stopLine()
        player.selfTestSetTime(0, playing: false)
        model.select(running)
        await settle()
        guard let setFollowing = UILoadHooks.setFollowing, let scrollList = UILoadHooks.scrollList,
              let isFollowing = UILoadHooks.isFollowing,
              let first = running.transcript?.segments.first?.id else {
            lines.append(Self.tailJumpPrefix + "skipped (the list did not register its hooks, or the running job has no rows)")
            return lines
        }
        probe.setPhase(Self.referencePhase)
        probe.start()

        // (ア) 一覧の頭まで戻し、追いかけるのをやめる (画面を上へ動かした時と同じ)。そのあと「末尾へ」と同じ道で終わりへ
        scrollList(first, .top)
        setFollowing(false)
        await settle()
        if let last = running.transcript?.segments.last?.id {
            let rows = running.transcript?.segments.count ?? 0
            let result = await timedTailAction {
                setFollowing(true)
                scrollList(last, .bottom)
            }
            lines.append(Self.tailJumpPrefix + "To the end from the top: rows \(rows), \(result.text)"
                         + (isFollowing() ? "" : ", NOT following afterwards"))
        }

        // (イ) 追いかけたまま、700 行・2000 行をいっぺんに足す
        if let last = running.transcript?.segments.last?.id {
            setFollowing(true)
            scrollList(last, .bottom)
            await settle()
        }
        for count in [700, 2000] {
            let before = running.transcript?.segments.count ?? 0
            let catchUpsBefore = UILoadHooks.catchUpsStarted
            let segments = UILoadSelfTest.makeSegments(nextSegment..<(nextSegment + count))
            nextSegment += count
            let result = await timedTailAction {
                AppModel.applyLive(LiveSegmentBuffer.Batch(segments: segments), to: running)
            }
            let after = running.transcript?.segments.count ?? 0
            let steps = UILoadHooks.catchUpsStarted > catchUpsBefore ? ", caught up in steps (not expected)" : ""
            lines.append(Self.tailJumpPrefix + "burst of \(count) while following: rows \(before) -> \(after),"
                         + " \(result.text)\(steps)" + (isFollowing() ? "" : ", NOT following afterwards"))
            await settle()
        }
        probe.stop()
        let stageSeconds = UILoadSelfTest.seconds(from: stageStarted, to: UILoadSelfTest.now())
        lines.append(Self.tailJumpPrefix + "tail jumps took \(String(format: "%.1f", stageSeconds)) s"
                     + " (tail catch-up \(TailFollowSwitch.enabled ? "on" : "off") on this Mac)")
        Self.live("reference: tail jumps done")
        return lines
    }

    /// 1 つの操作を行い、メインが空くまでと、見張りのいちばん長い待ちと、作った行の数を測る (小刻みに追いついたら、終わるまで待つ)
    private func timedTailAction(_ action: () -> Void) async -> (text: String, longest: Double?) {
        func f(_ seconds: Double) -> String { String(format: "%.1f", UILoadSelfTest.ms(seconds)) }
        let mark = detailMark()
        let started = UILoadSelfTest.now()
        action()
        let idle = await UILoadSelfTest.untilIdleDetail(since: started)
        let giveUp = UILoadSelfTest.now() + 10_000_000_000
        while UILoadHooks.isCatchingUp?() == true, UILoadSelfTest.now() < giveUp {
            await MainRunLoopTurn.afterRedraw(timeout: 0.1)
        }
        // 空いたあとに重い仕事が始まることがあるので、1 秒待ってから、このあいだの見張りの待ちを取る
        await UILoadSelfTest.sleep(1.0)
        let end = UILoadSelfTest.now()
        let longest = probe.samples().filter { $0.posted >= started && $0.posted < end }.map(\.wait).max()
        let wait = longest.map { "\(f($0)) ms" } ?? "unknown (no watchdog samples)"
        let text = "idle after \(f(idle.seconds)) ms (turns \(idle.rounds), longest \(f(idle.longestRound)) ms),"
            + " longest wait \(wait), row inits \(UILoadHooks.rowsBuilt - mark.inits),"
            + " row bodies \(UILoadHooks.rowBodies - mark.bodies)"
        return (text, longest)
    }
}
