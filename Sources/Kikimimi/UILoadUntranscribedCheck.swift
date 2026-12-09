// 文字にならなかった所の確認 (UNTRANSCRIBED CHECK): 「話し声が在るのに、文字にならなかった所」の記録
// (UntranscribedSpeech.Record) を持つ確認用の結果を作って選び、結果の画面の知らせ (UntranscribedSpeechNotice) を見る。
// 文字起こしはしない (やり直すボタンは、出ているかだけを見て、押さない。押すと本物の文字起こしが始まるため)。
// LLM・whisper・マイクは使わない。結果は確認用のライブラリ (一時のフォルダ) に入れ、終わりに消す。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 見る事:
    /// 1. 日本語で文字にした、所が 3 つの記録を持つ終わった結果: 知らせの文・秒・勧めの文・メニューの 3 項目・やり直すボタン。
    ///    絵 64・65 (65 は、いちばん狭い窓 (880 pt) での知らせ)
    /// 2. 2 つ目の所を選ぶ (モデルの関数で): 一覧に、その時刻かそれより前に始まる行が見え、音声が開けていれば再生位置がその時刻へ動く
    /// 3. 「日本語＋英語」で文字にした結果: 知らせは出るが、やり直すボタンと勧めの文は出ない
    /// 4. 記録の無い結果: 知らせは出ない。残した所より数 (holeCount) が多い記録: メニューの終わりに「ほか N か所」
    /// 5. 知らせが出ている間は、「英語が多い」の案内 (MixedLanguageSuggestion) は出ない。閉じた後は、案内が出る
    ///    (案内が自分を知らせる口 (UILoadHooks.mixedSuggestionJobID) で見る)
    /// 6. 閉じると消え、保存した document.json に 2 つの項目が在り、読み直した結果でも閉じたままで記録も同じ。
    ///    2 つの項目の無い古い document.json を読むと、知らせは出ない
    /// 7. 作った結果を消し、選んでいた結果に戻す
    /// 出力の行と、失敗したかを返す
    func untranscribedCheck(root: URL, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("untranscribed check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("UNTRANSCRIBED CHECK: \(name): \(ok ? "ok" : "NG") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let selectedBefore = model.selectedJob
        let jobsBefore = model.jobs.count
        var made: [Job] = []
        func cleanUp() {
            model.select(selectedBefore)
            for job in made { model.delete(job) }
            model.flushLibrary()
        }
        guard let window = SelfTestUI.mainWindow() else {
            step("a main window is shown", false, "no visible main window")
            cleanUp()
            return finishUntranscribed(lines, failure: failure)
        }
        let audio = doneBilingual.url
        let record = Self.untranscribedRecord(holeCount: 3)

        // 1. 日本語で文字にした、所が 3 つの記録を持つ結果
        let job = makeUntranscribedJob("Untranscribed check ja (self-test)", languageCode: "ja", english: false,
                                       record: record, audio: audio)
        made.append(job)
        model.select(job)
        await settle()
        let seen = UILoadHooks.untranscribedNotice
        let expectedTitle = LPlural(3, one: "Speech was found in %d place, but no text was written there.",
                                    other: "Speech was found in %d places, but no text was written there.")
        let expectedDetail = L("About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.",
                               16)
        let expectedHint = L("If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.")
        let expectedItems = [L("%1$@ (about %2$d seconds)", "00:20", 4), L("%1$@ (about %2$d seconds)", "02:30", 7),
                             L("%1$@ (about %2$d seconds)", "02:50", 4)]
        step("a Japanese result with 3 places shows the notice",
             seen?.jobID == job.id && seen?.title == expectedTitle && seen?.detail == expectedDetail
                && seen?.hint == expectedHint && seen?.menuItems == expectedItems && seen?.showsRetry == true,
             "notice \(describe(seen, job: job)); expected items \(expectedItems)")
        if let screenshots {
            try? FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
            if let first = job.transcript?.segments.first?.id {
                lines += await scroll(to: first, .top, for: "64")
            }
            lines.append(shot("64-untranscribed-notice", in: window, to: screenshots))
            // 65. いちばん狭い窓での知らせ: 左上の位置はそのまま、横だけを狭くして撮り、元の大きさに戻す
            let wideFrame = window.frame
            var frame = wideFrame
            frame.size.width = Self.narrowWidth
            window.setFrame(frame, display: true)
            await settle()
            lines += narrowWidthLines(of: window, for: "65-untranscribed-notice-narrow")
            lines.append(shot("65-untranscribed-notice-narrow", in: window, to: screenshots))
            window.setFrame(wideFrame, display: true)
            await settle()
            if abs(window.frame.width - wideFrame.width) > 1 || abs(window.frame.height - wideFrame.height) > 1 {
                lines.append("UI LOAD: screenshot 65-untranscribed-notice-narrow.png: the window did not go back to"
                             + " \(Int(wideFrame.width))x\(Int(wideFrame.height)) pt"
                             + " (it is \(Int(window.frame.width))x\(Int(window.frame.height)) pt)")
            }
        }

        // 2. 2 つ目の所を選ぶ: 一覧の始めから、その時刻かそれより前に始まる、いちばん後ろの行が見える所まで跳ぶ
        let segments = job.transcript?.segments ?? []
        let hole = record.holes[1]
        if let target = segments.last(where: { $0.start <= hole.start }), let first = segments.first {
            _ = await scroll(to: first.id, .top, for: "untranscribed jump")
            let shownBefore = UILoadHooks.shownRows.contains(target.id)
            UILoadHooks.lastListJump = nil
            UILoadHooks.listJumpTries = 0
            UILoadHooks.listJumpTurns = 0
            UILoadHooks.listJumpHookSawAt = nil
            UILoadHooks.listJumpArrivalSawAt = nil
            model.jumpToUntranscribed(in: job, hole: hole)
            await settle()
            let arrival = await waitForJumpArrival(target.id, rows: segments)
            let player = model.player
            let canPlay = model.canPlayLines(of: job)
            // 確認の音声が、所の時刻より短い時は、再生の係が音声の終わりに止める
            let expectedTime = player.duration > 0 ? min(hole.start, player.duration) : hole.start
            let playerOK = !canPlay || abs(player.currentTime - expectedTime) < 0.5
            let playback = canPlay
                ? String(format: "%.1f s (expected %.1f, the place starts at %.1f s, the audio is %.1f s)",
                         player.currentTime, expectedTime, hole.start, player.duration)
                : "no audio loaded"
            step("choosing the second place shows the row at or before its time",
                 !shownBefore && UILoadHooks.lastListJump == target.id && arrival.shown && playerOK
                    && !player.isPlaying && model.selectedJob === job,
                 "target row starts at \(target.start) s, shown before \(shownBefore), "
                    + "jumped \(UILoadHooks.lastListJump == target.id), playback \(playback), playing \(player.isPlaying), "
                    + arrival.detail)
        } else {
            step("choosing the second place shows the row at or before its time", false, "no rows")
        }

        // 3. 「日本語＋英語」で文字にした結果: やり直すボタンと勧めの文は出ない
        let mixedJob = makeUntranscribedJob("Untranscribed check ja+en (self-test)",
                                            languageCode: Languages.japaneseEnglish.code, english: false,
                                            record: record, audio: audio)
        made.append(mixedJob)
        model.select(mixedJob)
        await settle()
        let mixedSeen = UILoadHooks.untranscribedNotice
        step("a result transcribed with Japanese + English offers no retry",
             mixedSeen?.jobID == mixedJob.id && mixedSeen?.title == expectedTitle && mixedSeen?.showsRetry == false
                && mixedSeen?.hint == nil && mixedSeen?.menuItems == expectedItems,
             "notice \(describe(mixedSeen, job: mixedJob))")

        // 4. 記録の無い結果: 知らせは出ない。そこへ数の多い記録 (5 か所、残したのは 3 つ) を入れると「ほか 2 か所」が出る
        let plainJob = makeUntranscribedJob("Untranscribed check no record (self-test)", languageCode: "ja", english: false,
                                            record: nil, audio: audio)
        made.append(plainJob)
        model.select(plainJob)
        await settle()
        let plainSeen = UILoadHooks.untranscribedNotice
        let noNotice = plainSeen?.jobID != plainJob.id
        plainJob.untranscribedSpeech = Self.untranscribedRecord(holeCount: 5)
        await settle()
        let moreSeen = UILoadHooks.untranscribedNotice
        let expectedMore = L("…and %d more", 2)
        let moreTitle = LPlural(5, one: "Speech was found in %d place, but no text was written there.",
                                other: "Speech was found in %d places, but no text was written there.")
        step("no record shows no notice; more places than kept adds the last item",
             noNotice && moreSeen?.jobID == plainJob.id && moreSeen?.title == moreTitle
                && moreSeen?.menuItems == expectedItems + [expectedMore],
             "without a record \(describe(plainSeen, job: plainJob)); with 5 places \(describe(moreSeen, job: plainJob))")

        // 5. 英語の多い、日本語で文字にした結果: 知らせが出ている間は「英語が多い」の案内は出ない。閉じると出る
        // (案内が自分を知らせる口 UILoadHooks.mixedSuggestionJobID で見る。閉じた後に案内が出なければ NG)
        let englishJob = makeUntranscribedJob("Untranscribed check English rows (self-test)", languageCode: "ja", english: true,
                                              record: record, audio: audio)
        made.append(englishJob)
        model.select(englishJob)
        await settle()
        let noticeShown = UILoadHooks.untranscribedNotice?.jobID == englishJob.id
        let suggestionWithNotice = UILoadHooks.mixedSuggestionJobID == englishJob.id
        englishJob.untranscribedNoticeDismissed = true
        await settle()
        let suggestionAfterClose = UILoadHooks.mixedSuggestionJobID == englishJob.id
        let noticeAfterClose = UILoadHooks.untranscribedNotice?.jobID == englishJob.id
        // 案内の条件が読む物 (NG の時に、どの条件が外れたかが分かるように)
        let conditions = "language \(englishJob.languageCode ?? "none"), audio \(englishJob.url != nil), "
            + "suggestion closed \(englishJob.mixedSuggestionDismissed), allows auto mixed \(englishJob.allowsAutoMixed), "
            + "mainly not Japanese \(englishJob.transcript?.isMainlyForeign(target: "ja") ?? false), "
            + "spoken languages \(englishJob.transcript?.spokenLanguages.count ?? 0), "
            + "language analysis \(englishJob.languageAnalysis == nil ? "none" : "present")"
        step("the English suggestion is not shown while the notice is shown",
             noticeShown && !suggestionWithNotice && suggestionAfterClose && !noticeAfterClose,
             "with the notice: notice \(noticeShown), suggestion \(suggestionWithNotice); "
                + "after closing the notice: suggestion \(suggestionAfterClose), notice \(noticeAfterClose); \(conditions)")

        // 6. 閉じる: 消え、保存され、読み直しても閉じたまま。古い document.json (2 つの項目が無い) は、知らせが出ない
        model.select(job)
        await settle()
        let shownBeforeClose = UILoadHooks.untranscribedNotice?.jobID == job.id
        job.untranscribedNoticeDismissed = true
        await settle()
        let hidden = UILoadHooks.untranscribedNotice?.jobID != job.id
        model.flushLibrary()
        let store = LibraryStore(root: root)
        let savedText = (try? String(contentsOf: store.documentURL(for: job.id), encoding: .utf8)) ?? ""
        let saved = store.load(id: job.id)
        let fieldsWritten = savedText.contains("\"untranscribedSpeech\"") && savedText.contains("\"untranscribedNoticeDismissed\" : true")
        let reload = await untranscribedReload(job: job, root: root)
        step("closing hides the notice and is kept when the library is read again",
             shownBeforeClose && hidden && fieldsWritten && saved?.untranscribedSpeech == record
                && saved?.untranscribedNoticeDismissed == true && reload.ok,
             "shown before \(shownBeforeClose), hidden \(hidden), fields in document.json \(fieldsWritten), "
                + "read by a new store: record same \(saved?.untranscribedSpeech == record), "
                + "closed \(saved?.untranscribedNoticeDismissed == true); \(reload.detail)")

        // 7. 片付け: 作った結果を消し、選んでいた結果に戻す
        cleanUp()
        await settle()
        let leftover = model.jobs.filter { job in made.contains { $0 === job } }.count
        step("the results the check added are removed",
             leftover == 0 && model.jobs.count == jobsBefore && model.selectedJob === selectedBefore,
             "left \(leftover), results \(model.jobs.count) (before \(jobsBefore)), selection restored \(model.selectedJob === selectedBefore)")
        return finishUntranscribed(lines, failure: failure)
    }

    /// 確認用の記録 (話し声 160 秒、所は 3 つ: 20.5 秒 (4 秒)・150.3 秒 (7.2 秒)・170.1 秒 (4.4 秒)。合計 15.6 秒)。
    /// holeCount が 3 より多い時は、残した所は 3 つのまま、数だけを増やす
    private static func untranscribedRecord(holeCount: Int) -> UntranscribedSpeech.Record {
        let holes = [UntranscribedSpeech.Hole(start: 20.5, end: 25, speech: 4),
                     UntranscribedSpeech.Hole(start: 150.3, end: 158, speech: 7.2),
                     UntranscribedSpeech.Hole(start: 170.1, end: 174.6, speech: 4.4)]
        return UntranscribedSpeech.Record(speechSeconds: 160, holeSeconds: 15.6, holeCount: holeCount, holes: holes)
    }

    /// 確認用の、終わった結果 (3 秒ずつの行。所に重なる行は入れない) を作って、モデルに入れる (確認用のライブラリに保存される)。
    /// english なら、行は英語の文 (「英語が多い」の案内の条件に合うように)
    private func makeUntranscribedJob(_ name: String, languageCode: String, english: Bool,
                                      record: UntranscribedSpeech.Record?, audio: URL?) -> Job {
        let job = Job(name: name, url: audio)
        let holes = Self.untranscribedRecord(holeCount: 3).holes
        let englishLines = ["Welcome to the training.", "Today we talk about the factory.", "Please ask if you have questions."]
        var segments: [TranscriptSegment] = []
        for (k, text) in Self.outlineLines.enumerated() {
            let start = Double(k) * 3
            let end = start + 3
            if holes.contains(where: { start < $0.end && end > $0.start }) { continue }
            segments.append(TranscriptSegment(start: start, end: end, text: english ? englishLines[k % englishLines.count] : text))
        }
        job.languageCode = languageCode
        job.transcript = Transcript(sourceName: name, segments: segments,
                                    language: languageCode == Languages.japaneseEnglish.code ? "ja" : (english ? "en" : "ja"),
                                    duration: 180, elapsed: 1)
        job.untranscribedSpeech = record
        job.status = .done
        job.progress = 1
        job.message = L("Done")
        model.adopt(job, at: model.jobs.count)
        return job
    }

    /// 結果の写し 2 つ (別の ID) を一時のライブラリに置き、ふだんの読み込みの道 (`loadLibrary` → `restore`) で読む:
    /// 閉じた写しは、閉じたままで記録も同じ。2 つの項目を消した写し (古いファイル) は、記録が無く、知らせが出ない。
    /// 終わりに、読んだ写しを一覧から外し、保存先を元のライブラリに戻す
    private func untranscribedReload(job: Job, root: URL) async -> (ok: Bool, detail: String) {
        let fm = FileManager.default
        let other = root.deletingLastPathComponent()
            .appendingPathComponent("kikimimi-ui-load-untranscribed-library-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: other) }
        guard var copy = model.snapshot(of: job) else { return (false, "no snapshot") }
        let copyID = UUID()
        copy.id = copyID
        copy.title = "Untranscribed reload (self-test)"
        var old = copy
        let oldID = UUID()
        old.id = oldID
        old.title = "Untranscribed old file (self-test)"
        old.untranscribedSpeech = nil
        old.untranscribedNoticeDismissed = false
        let otherStore = LibraryStore(root: other)
        let written = (try? otherStore.save(copy)) != nil && (try? otherStore.save(old)) != nil
        let oldText = (try? String(contentsOf: otherStore.documentURL(for: oldID), encoding: .utf8)) ?? ""
        let oldHasNoKeys = !oldText.isEmpty && !oldText.contains("untranscribed")
        model.useLibrary(at: other)
        model.loadLibrary()
        let end = Date().addingTimeInterval(10)
        while !(model.jobs.contains { $0.id == copyID } && model.jobs.contains { $0.id == oldID }), Date() < end {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let restored = model.jobs.first { $0.id == copyID }
        let restoredOld = model.jobs.first { $0.id == oldID }
        var oldNoticeShown = false
        if let restoredOld {
            model.select(restoredOld)
            await settle()
            oldNoticeShown = UILoadHooks.untranscribedNotice?.jobID == oldID
        }
        let ok = written && oldHasNoKeys && restored?.untranscribedNoticeDismissed == true
            && restored?.untranscribedSpeech == job.untranscribedSpeech && restoredOld != nil
            && restoredOld?.untranscribedSpeech == nil && restoredOld?.untranscribedNoticeDismissed == false && !oldNoticeShown
        let detail = "read again: written \(written), closed \(restored?.untranscribedNoticeDismissed == true), "
            + "record same \(restored != nil && restored?.untranscribedSpeech == job.untranscribedSpeech); "
            + "old file without the keys \(oldHasNoKeys), loaded \(restoredOld != nil), "
            + "record \(restoredOld?.untranscribedSpeech == nil ? "none" : "present"), notice shown \(oldNoticeShown)"
        for item in [restored, restoredOld].compactMap({ $0 }) {
            item.onChange = nil
            model.jobs.removeAll { $0 === item }
        }
        if model.selectedJobID == copyID || model.selectedJobID == oldID { model.select(job) }
        model.useLibrary(at: root)
        return (ok, detail)
    }

    /// 描いた知らせの様子 (報告の文)
    private func describe(_ seen: UntranscribedNoticeSeen?, job: Job) -> String {
        guard let seen else { return "not shown" }
        return "\"\(seen.title)\" / \"\(seen.detail)\" hint \(seen.hint.map { "\"\($0)\"" } ?? "none") "
            + "items \(seen.menuItems) retry \(seen.showsRetry)"
            + (seen.jobID == job.id ? "" : " (another result)")
    }

    private func finishUntranscribed(_ lines: [String], failure: String?) -> (lines: [String], failed: Bool) {
        (lines + [failure.map { "UNTRANSCRIBED CHECK FAILED: \($0)" } ?? "UNTRANSCRIBED CHECK OK"], failure != nil)
    }
}
