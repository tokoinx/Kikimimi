// 横断検索の確認 (LIBRARY SEARCH CHECK) と絵 30、フィラーを隠す確認 (FILLER CHECK)。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 左の列の横断検索を、ふだんと同じ AppModel の関数で確かめる:
    /// (a) 検索語を入れると、思った数の当たりが、思った結果に出る。
    /// (b) 当たりを押すと、その結果が選ばれ、その区間の行が一覧に見えている (3000 行の結果でも、目安の時間の内)。
    /// (c) 検索語を消すと、結果の一覧に戻る (選んでいた結果は、選ばれたまま)。
    /// 絵を残す時は、30 (左の列に、検索の欄と当たりの一覧) を撮る
    func librarySearchCheck(screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("library search check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("LIBRARY SEARCH: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        // 確認用の小さい結果 (音声なし)。検索語は、文に 1 つ・訳に 1 つ在る
        let token = "kikimimi-search-token"
        let small = Job(name: "横断検索の確認 (確認用)", url: nil)
        let smallSegments = [
            TranscriptSegment(start: 0, end: 3, text: "The Kikimimi-Search-Token appears here."),
            TranscriptSegment(start: 3, end: 6, text: "Nothing to see in this line."),
            TranscriptSegment(start: 6, end: 9, text: "Another plain line."),
            TranscriptSegment(start: 9, end: 12, text: "Only the translation has it.", translation: "訳にだけ KIKIMIMI-SEARCH-TOKEN が在る。")
        ]
        small.transcript = Transcript(sourceName: small.name, segments: smallSegments, language: "en", duration: 12, elapsed: 1,
                                      translationLanguage: "ja")
        small.status = .done
        small.progress = 1
        small.message = "完了"
        model.adopt(small, at: model.jobs.count)
        defer {
            model.librarySearchText = ""
            model.delete(small)
            model.flushLibrary()
        }

        // (a) 検索語 (大文字小文字を変えた物) を入れる: 確認用の結果だけに、文の当たり 1 つと訳の当たり 1 つ
        let typed = "  KIKIMIMI-search-TOKEN "
        model.librarySearchText = typed
        let foundSmall = await waitForLibrarySearch()
        let mine = model.librarySearchResults.first { $0.id == small.id }
        step("typing a word finds its matches in the expected result",
             foundSmall && model.librarySearchResults.count == 1 && mine?.total == 2
                && mine?.hits.map(\.field) == [.text, .translation]
                && mine?.hits.map(\.segmentID) == [smallSegments[0].id, smallSegments[3].id],
             "searched \(foundSmall), results \(model.librarySearchResults.count), matches \(mine?.total ?? -1), "
                + "fields \(mine?.hits.map { "\($0.field)" } ?? []); expected 1 result with 2 matches (text, translation)")

        // (a2) 大きいライブラリ: 行数の行の結果の文で探し、結果ごとの数を、別の数え方 (localizedStandardContains) と比べる
        let bigSegments = doneBilingual.transcript?.segments ?? []
        if bigSegments.count > 10 {
            let query = bigSegments[bigSegments.count * 6 / 10].text
            let started = UILoadSelfTest.now()
            model.librarySearchText = query
            let found = await waitForLibrarySearch()
            let seconds = Double(UILoadSelfTest.now() - started) / 1e9
            var expected: [UUID: Int] = [:]
            for job in model.jobs {
                let count = (job.transcript?.segments ?? []).filter {
                    $0.text.localizedStandardContains(query) || ($0.translation?.localizedStandardContains(query) ?? false)
                }.count
                if count > 0 { expected[job.id] = count }
            }
            let got = Dictionary(model.librarySearchResults.map { ($0.id, $0.total) }, uniquingKeysWith: { a, _ in a })
            let shown = model.librarySearchResults.map(\.hits.count).reduce(0, +)
            step("a line of the large results is counted in every result that has it",
                 found && got == expected && shown <= LibrarySearch.totalLimit
                    && model.librarySearchResults.allSatisfy { $0.hits.count <= LibrarySearch.perResultLimit },
                 "searched \(found) in \(String(format: "%.2f", seconds)) s (with the \(AppModel.librarySearchDelay) s wait), "
                    + "results \(got.count), matches \(got.values.reduce(0, +)), shown \(shown); expected results \(expected.count), "
                    + "matches \(expected.values.reduce(0, +))")
        } else {
            step("a line of the large results is counted in every result that has it", false, "the large result has no rows")
        }

        // (b) 当たりを押す: 別の結果を選んでいる所から、行数の行の結果の 7 割ほど下の行へ跳ぶ
        let player = model.player
        if bigSegments.count > 10 {
            model.select(donePlain)
            await settle()
            let far = bigSegments[bigSegments.count * 7 / 10]
            let near = bigSegments[bigSegments.count * 3 / 10]
            UILoadHooks.shownRows.removeAll()
            UILoadHooks.lastListJump = nil
            UILoadHooks.listJumpTries = 0
            UILoadHooks.listJumpTurns = 0
            UILoadHooks.listJumpHookSawAt = nil
            UILoadHooks.listJumpArrivalSawAt = nil
            let farHit = hit(for: far, in: doneBilingual)
            let started = UILoadSelfTest.now()
            if let farHit { model.openLibrarySearchHit(jobID: doneBilingual.id, hit: farHit) }
            let took = await UILoadSelfTest.untilIdle(since: started)
            await settle()
            let farArrival = await waitForJumpArrival(far.id, rows: bigSegments)
            let canPlay = model.canPlayLines(of: doneBilingual)
            // 確認の音声は、行数の行の時刻より短い: 音声の終わりより後の行では、再生の係が音声の終わりに止める
            let expectedTime = player.duration > 0 ? min(far.start, player.duration) : far.start
            let playerOK = !canPlay || abs(player.currentTime - expectedTime) < 0.5
            let selectedOK = farHit != nil && model.selectedJobID == doneBilingual.id && model.searchText.isEmpty
            let rowOK = UILoadHooks.lastListJump == far.id && farArrival.shown
                && !UILoadHooks.shownRows.contains(bigSegments[0].id)
            let restOK = playerOK && !player.isPlaying && model.isShowingLibrarySearch
                && took <= UILoadSelfTest.Limits.selectMax
            let playback: String
            if canPlay {
                playback = String(format: "%.1f s (expected %.1f, the row starts at %.1f s, the audio is %.1f s)",
                                  player.currentTime, expectedTime, far.start, player.duration)
            } else {
                playback = "no audio"
            }
            step("a match selects its result and shows its row (from another result)",
                 selectedOK && rowOK && restOK,
                 "row \(bigSegments.count * 7 / 10 + 1) of \(bigSegments.count), selected \(model.selectedJobID == doneBilingual.id), "
                    + "jumped \(UILoadHooks.lastListJump == far.id), shown \(UILoadHooks.shownRows.contains(far.id)), "
                    + "first row shown \(UILoadHooks.shownRows.contains(bigSegments[0].id)), rows around \(UILoadHooks.shownRows.count), "
                    + "playback \(playback), "
                    + "playing \(player.isPlaying), search list kept \(model.isShowingLibrarySearch), "
                    + "until idle \(String(format: "%.2f", took)) s (limit \(UILoadSelfTest.Limits.selectMax) s), "
                    + farArrival.detail)

            // 同じ結果の別の当たり (一覧は作り直されない。onChange で受ける)
            let nearHit = hit(for: near, in: doneBilingual)
            UILoadHooks.listJumpTries = 0
            UILoadHooks.listJumpTurns = 0
            UILoadHooks.listJumpHookSawAt = nil
            UILoadHooks.listJumpArrivalSawAt = nil
            let startedNear = UILoadSelfTest.now()
            if let nearHit { model.openLibrarySearchHit(jobID: doneBilingual.id, hit: nearHit) }
            let tookNear = await UILoadSelfTest.untilIdle(since: startedNear)
            await settle()
            let nearArrival = await waitForJumpArrival(near.id, rows: bigSegments)
            step("a match in the result already shown moves its list",
                 nearHit != nil && UILoadHooks.lastListJump == near.id && nearArrival.shown
                    && !UILoadHooks.shownRows.contains(far.id) && tookNear <= UILoadSelfTest.Limits.selectMax,
                 "row \(bigSegments.count * 3 / 10 + 1), jumped \(UILoadHooks.lastListJump == near.id), "
                    + "shown \(nearArrival.shown), far row still shown \(UILoadHooks.shownRows.contains(far.id)), "
                    + "until idle \(String(format: "%.2f", tookNear)) s, " + nearArrival.detail)
        }

        // 音声の無い結果でも、行は見える所まで動く (4 行目。訳に当たった行)
        model.librarySearchText = typed
        _ = await waitForLibrarySearch()
        if let translationHit = model.librarySearchResults.first(where: { $0.id == small.id })?.hits.last {
            UILoadHooks.lastListJump = nil
            UILoadHooks.listJumpTries = 0
            UILoadHooks.listJumpTurns = 0
            UILoadHooks.listJumpHookSawAt = nil
            UILoadHooks.listJumpArrivalSawAt = nil
            model.openLibrarySearchHit(jobID: small.id, hit: translationHit)
            _ = await UILoadSelfTest.untilIdle(since: UILoadSelfTest.now())
            await settle()
            let arrival = await waitForJumpArrival(smallSegments[3].id, rows: smallSegments)
            step("a match in a result without audio shows its row",
                 model.selectedJobID == small.id && UILoadHooks.lastListJump == smallSegments[3].id
                    && arrival.shown && player.url == nil,
                 "selected \(model.selectedJobID == small.id), jumped \(UILoadHooks.lastListJump == smallSegments[3].id), "
                    + "shown \(arrival.shown), audio \(player.url != nil), " + arrival.detail)
        } else {
            step("a match in a result without audio shows its row", false, "no match for the token")
        }

        // 絵 30: 日本語の語で探し、左の列に検索の欄と当たりの一覧が出たところ (いくつかの結果に当たる語)
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 30: the library search")
            model.select(doneBilingual)
            model.librarySearchText = "グラフ"
            let found = await waitForLibrarySearch()
            await settle()
            if found && model.librarySearchResults.count >= 2 {
                lines.append(shot("30-library-search", in: window, to: screenshots))
            } else {
                lines.append("UI LOAD: screenshot failed 30-library-search.png: the search found \(model.librarySearchResults.count) results")
            }
        }

        // (c) 検索語を消す: 結果の一覧に戻り、選んでいた結果は選ばれたまま
        let selectedBefore = model.selectedJobID
        model.librarySearchText = ""
        await settle()
        step("clearing the word shows the result list again and keeps the selection",
             !model.isShowingLibrarySearch && model.librarySearchResults.isEmpty && model.selectedJobID == selectedBefore
                && selectedBefore != nil,
             "search list shown \(model.isShowingLibrarySearch), results \(model.librarySearchResults.count), "
                + "selection kept \(model.selectedJobID == selectedBefore)")
        lines.append(failure.map { "LIBRARY SEARCH CHECK FAILED: \($0)" } ?? "LIBRARY SEARCH CHECK OK")
        return (lines, failure != nil)
    }

    /// 跳んだ先の行が一覧に出るまで待つ (描き直しごとに見る。2 秒まで)。出たかと、記録の文 (出るまで待った時間・
    /// 跳ぶ先へ動かした回数・いま一覧に出ている行の範囲 (rows の中の何行目〜何行目)) を返す。
    /// 範囲は、出なかった時も書く (一覧が、近くに着いたか・遠くか・どこにも着いていないかが分かる)
    func waitForJumpArrival(_ id: UUID, rows: [TranscriptSegment]) async -> (shown: Bool, detail: String) {
        let started = UILoadSelfTest.now()
        var shown = UILoadHooks.shownRows.contains(id)
        while !shown, Double(UILoadSelfTest.now() - started) / 1e9 < 2 {
            await MainRunLoopTurn.afterRedraw(timeout: 0.1)
            shown = UILoadHooks.shownRows.contains(id)
        }
        let waited = Double(UILoadSelfTest.now() - started) / 1e9
        var number: [UUID: Int] = [:]
        for (offset, row) in rows.enumerated() { number[row.id] = offset + 1 }
        let shownNumbers = UILoadHooks.shownRows.compactMap { number[$0] }
        let target = number[id].map(String.init) ?? "?"
        let range = shownNumbers.min().map { "\($0)…\(shownNumbers.max() ?? $0) (\(shownNumbers.count) rows)" } ?? "none"
        return (shown, "target row \(target) shown \(shown) after \(String(format: "%.2f", waited)) s more, "
                    + "tries \(UILoadHooks.listJumpTries) (redraws waited \(UILoadHooks.listJumpTurns), row seen at redraw "
                    + "\(UILoadHooks.listJumpHookSawAt.map(String.init) ?? "-") by the check, "
                    + "\(UILoadHooks.listJumpArrivalSawAt.map(String.init) ?? "-") by the list), rows shown \(range)")
    }

    /// 横断検索が、今の検索語で探し終えるのを待つ (5 秒まで)。探し終えたら true
    private func waitForLibrarySearch() async -> Bool {
        for _ in 0..<100 {
            let query = model.librarySearchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty, model.librarySearchQuery == query { return true }
            await UILoadSelfTest.sleep(0.05)
        }
        return false
    }

    /// その区間だけを探して、本物の当たりを作る (行数の行の結果では、見せる当たりは始めの 20 件までなので、遠くの行の当たりは、
    /// その区間だけを渡して作る)
    private func hit(for segment: TranscriptSegment, in job: Job) -> LibrarySearch.Hit? {
        LibrarySearch.search([LibrarySearch.Source(id: job.id, name: job.name, segments: [segment])], query: segment.text)
            .first?.hits.first
    }

    /// 設定「フィラーを隠す」を確かめる: 入にすると、行の文 (一覧が練習に知らせる行) からフィラーが消え、書き出しの文からも消え、
    /// 保存した文は変わらない。切に戻すと、元の文に戻る。設定は確かめる間だけ変える
    /// (確認用の起動では、SettingsWriter が本物の設定に書かない。終わりに元に戻す)
    func fillerCheck() async -> (lines: [String], failed: Bool) {
        Self.live("filler check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("FILLER: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let texts = ["えー、本日は…", "あのお、最初に、えっと、今日の予定を確認します。", "Um, thank you all for coming today.",
                     "あの人が担当なので、あの資料を見てください。"]
        let hidden = ["本日は…", "最初に、今日の予定を確認します。", "Thank you all for coming today.",
                      "あの人が担当なので、あの資料を見てください。"]
        let job = Job(name: "フィラーの確認 (確認用)", url: nil)
        let segments = texts.enumerated().map {
            TranscriptSegment(start: Double($0.offset) * 3, end: Double($0.offset) * 3 + 3, text: $0.element)
        }
        job.transcript = Transcript(sourceName: job.name, segments: segments, language: "ja", duration: 12, elapsed: 1)
        job.status = .done
        job.progress = 1
        job.message = "完了"
        model.adopt(job, at: model.jobs.count)
        let settingBefore = model.hideFillers
        let selectedBefore = model.selectedJob
        defer {
            model.hideFillers = settingBefore
            model.select(selectedBefore)
            model.delete(job)
            model.flushLibrary()
        }
        // (b) 結果を選ぶのと、設定を入にするのを、同じ回に行う (チャットの札の「変える」と、結果の選び直しが重なった時)。
        // 前の結果の一覧が消える途中に、行の知らせを練習へ送っても、練習の行は、選んだ結果の行のままである事
        model.select(doneBilingual)
        await settle()
        model.select(job)
        model.hideFillers = true
        await settle()
        let shownSameTurn = segments.map { model.practice.text(of: $0.id) ?? "(none)" }
        step("on in the same turn as selecting the result: the rows lose their fillers",
             model.selectedJobID == job.id && shownSameTurn == hidden,
             "selected \(model.selectedJobID == job.id), rows \(shownSameTurn == hidden ? "as expected" : "\(shownSameTurn)")")
        model.hideFillers = false
        await settle()

        // (a) 結果を出している所で、設定を入にする (設定の画面で切り替える時と同じ順)
        model.select(job)
        await settle()
        model.hideFillers = true
        await settle()
        let shownOn = segments.map { model.practice.text(of: $0.id) ?? "(none)" }
        let exported = Exporter.render(job.transcript!, as: .txt, hideFillers: model.hideFillers)
        let saved = job.transcript?.segments.map(\.text) ?? []
        step("on: the rows lose their fillers, the export too, and the saved text stays",
             shownOn == hidden && exported == hidden.joined(separator: "\n") + "\n" && saved == texts,
             "selected \(model.selectedJobID == job.id), rows \(shownOn == hidden ? "as expected" : "\(shownOn)"), export \(exported == hidden.joined(separator: "\n") + "\n"), "
                + "saved text unchanged \(saved == texts)")
        model.hideFillers = false
        await settle()
        let shownOff = segments.map { model.practice.text(of: $0.id) ?? "(none)" }
        step("off: the rows show the saved text again", shownOff == texts,
             "rows \(shownOff == texts ? "as saved" : "\(shownOff)")")
        await bilingualSameTurnStep(step: step)
        lines.append(failure.map { "FILLER CHECK FAILED: \($0)" } ?? "FILLER CHECK OK")
        return (lines, failure != nil)
    }

    /// 対訳の切り替えを、結果の選び直しと同じ回に行う段。2 つの確認用の結果 (訳が 2 つの区間にまたがる、対訳にすると行がまとまる結果) で、
    /// 対訳を切にして A を出し、B を選ぶのと同じ回に対訳を入にする。消える途中の A の一覧が、行の知らせを練習へ送っても、
    /// 練習の行は B の対訳の行 (まとめた行) である事。対訳の設定は、確かめる間だけ変える (終わりに元に戻す)
    private func bilingualSameTurnStep(step: (String, Bool, String) -> Void) async {
        func makePair(_ name: String) -> Job {
            let job = Job(name: name, url: nil)
            let second = TranscriptSegment(start: 3, end: 6, text: "and the second half.")
            let first = TranscriptSegment(start: 0, end: 3, text: "This is the first half", translation: "これは前半と後半です。",
                                          translationCovers: [second.id])
            let third = TranscriptSegment(start: 6, end: 9, text: "Another line.", translation: "別の行。")
            job.transcript = Transcript(sourceName: name, segments: [first, second, third], language: "en", duration: 9,
                                        elapsed: 1, translationLanguage: "ja")
            job.status = .done
            job.progress = 1
            job.message = "完了"
            model.adopt(job, at: model.jobs.count)
            return job
        }
        let a = makePair("対訳の切り替えの確認 A (確認用)")
        let b = makePair("対訳の切り替えの確認 B (確認用)")
        let bilingualBefore = model.showBilingual
        defer {
            model.showBilingual = bilingualBefore
            model.delete(a)
            model.delete(b)
            model.flushLibrary()
        }
        model.setShowsBilingual(false, for: a)
        model.select(a)
        await settle()
        model.select(b)
        model.setShowsBilingual(true, for: b)
        await settle()
        let head = b.transcript?.segments.first?.id ?? UUID()
        let expected = b.transcript?.bilingualUnits(target: "ja").first?.text
        let shown = model.practice.text(of: head)
        step("bilingual on in the same turn as selecting the result: the rows are the bilingual rows of that result",
             model.selectedJobID == b.id && expected != nil && shown == expected,
             "selected \(model.selectedJobID == b.id), first row \(shown.map { "\"\($0)\"" } ?? "(none)"), "
                + "expected \"\(expected ?? "none")\"")
    }
}
