// 話者分離の確認 (SPEAKERS CHECK) と絵 41・42・43: アプリの話者分離の道 (AppModel.separateSpeakers → runPost(.speakers) →
// DiarizeRunner が本物の子プロセス `Kikimimi --diarize-worker` を起こす) を、作業役の確認用の口 (モデルを使わない) で通す。
// モデルもネットワークも使わない。本物の設定・ライブラリ・モデルの置き場には書かない (モデルの置き場は一時のフォルダに向ける)。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// (i) モデルが無い・音声が無い時に始められない → (a) 子プロセスの決まった結果が行に付く (代入 1 回・行の body の数) →
    /// (b) 子プロセスが落ちても、アプリは落ちずに知らせが出て、前の話者が残る → (c) 中止 → (d) 名前・行の話者・新しい話者・まとめる →
    /// (e) speakers.json から分け直す (子プロセスを起こさない) → (f) 保存と読み直し・版 → (g) 書き出し → (h) 話者の無い結果の行は
    /// 前と同じ (行の項目の値) → (j) 確認が変えた物を全部戻す、を見る。出力の行と、失敗したかを返す
    func speakersCheck(root: URL, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("speakers check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("SPEAKERS: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let big = donePlain
        let other = doneBilingual
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("kikimimi-ui-load-speakers-\(UUID().uuidString)", isDirectory: true)
        let transcriptBefore = big.transcript
        let urlBefore = big.url
        let noteBefore = big.postNote
        let selectedBefore = model.selectedJob
        let storeBefore = model.diarizerStore
        let speakersFile = model.speakersFileURL(for: big)
        let speakersFileExisted = speakersFile.map { fm.fileExists(atPath: $0.path) } ?? false
        defer {
            model.cancelPost(big)
            DiarizeRunner.testMode = nil
            model.speakersSheetJobID = nil
            model.nameRequest = nil
            if big.transcript != transcriptBefore { big.transcript = transcriptBefore }
            big.url = urlBefore
            big.postNote = noteBefore
            model.diarizerStore = storeBefore
            model.refreshDiarizerInstalled()
            if let speakersFile, !speakersFileExisted { try? fm.removeItem(at: speakersFile) }
            try? fm.removeItem(at: scratch)
            model.select(selectedBefore)
            model.flushLibrary()
        }
        guard let transcript = big.transcript, transcript.segments.count >= 600, let otherTranscript = other.transcript else {
            step("separate speakers in the large result", false, "the large result has \(big.transcript?.segments.count ?? 0) rows")
            return finishSpeakers(lines, failure: failure)
        }
        let segments = transcript.segments
        let duration = max(transcript.duration, segments.map(\.end).max() ?? 0)
        // 行の項目 (話者を入れる前)。(h) で比べる
        let cache = TranscriptRowCache()
        let plainItemsBefore = cache.items(of: transcript, job: big.id, done: true, bilingual: false, query: "")
        let otherItemsBefore = TranscriptRowCache().items(of: otherTranscript, job: other.id, done: true, bilingual: true, query: "")
        // 一時のモデルの置き場: 空の物 (モデルが無い) と、要るファイルだけを置いた物 (入っている事にする。確認用の口はモデルを読まない)
        let emptyModels = DiarizerModelStore(root: scratch.appendingPathComponent("empty", isDirectory: true))
        let fakeModels = DiarizerModelStore(root: scratch.appendingPathComponent("models", isDirectory: true))
        for folder in [fakeModels.segmentationURL, fakeModels.embeddingURL] {
            for file in DiarizerModelStore.requiredFiles {
                let url = folder.appendingPathComponent(file)
                try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                fm.createFile(atPath: url.path, contents: Data("x".utf8))
            }
        }
        // 音声のファイル (確認用の口は読まない。在る事だけを見る)
        let audio = scratch.appendingPathComponent("audio.wav")
        try? fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        fm.createFile(atPath: audio.path, contents: Data(repeating: 0, count: 64))
        player.stopLine()
        model.select(big)
        await settle()

        // (i) モデルが無い・音声が無い時は始められない (待ちにも入らない)
        model.diarizerStore = emptyModels
        model.refreshDiarizerInstalled()
        big.url = audio
        let noModel = model.speakersBlockedReason(big)
        model.separateSpeakers(big, count: nil)
        let queuedWithoutModel = model.isSeparatingSpeakers(big)
        big.url = nil
        let noAudio = model.speakersBlockedReason(big)
        big.url = audio
        step("without the models or the audio, speakers cannot be separated",
             !model.isDiarizerInstalled && noModel == L("Download the speaker separation models first.") && !queuedWithoutModel
                && noAudio == L("The audio file of this result was not found, so speakers cannot be separated."),
             "installed \(model.isDiarizerInstalled), reason \"\(noModel ?? "none")\", queued \(queuedWithoutModel), "
                + "no-audio reason \"\(noAudio ?? "none")\"")
        // 絵 43: モデルが無い時のシート
        if let screenshots {
            await sheetShot("43-speakers-model", job: big, into: screenshots, lines: &lines)
        }
        model.diarizerStore = fakeModels
        model.refreshDiarizerInstalled()

        // (a) 本物の子プロセス (確認用の口) で分ける: 決まった結果どおりの話者が付き、結果への代入は 1 回、speakers.json が残る
        DiarizeRunner.testMode = .result(duration: duration)
        _ = await scroll(to: segments.first?.id, .top, for: "speakers")
        await settle()
        let launchesBefore = DiarizeRunner.launches
        let assignmentsBefore = UILoadHooks.transcriptAssignments
        let rowsBefore = UILoadHooks.rowBodies
        let listBefore = UILoadHooks.listBodies
        let started = Date()
        model.separateSpeakers(big, count: nil)
        let finished = await waitForSpeakers(big)
        let seconds = Date().timeIntervalSince(started)
        await settle()
        let after = big.transcript
        let expected = DiarizationOutput.selfCheck(duration: duration)
        let expectedAssignment = SpeakerAssign.assign(segments, spans: expected.spans)
        // 行は数秒ずつなので、短い 3 人目の区切りが、どの行でもいちばん長くない事も在る (話者の数は、付け方から求める)
        let expectedSpeakers = Set(expectedAssignment.values).count
        let saved = speakersFile.flatMap { try? Data(contentsOf: $0) }.flatMap(DiarizationOutput.decode)
        step("a real worker process puts speakers on the \(segments.count) rows",
             finished && after?.speakerCount == expectedSpeakers && after?.validSpeakers == expectedAssignment
                && UILoadHooks.transcriptAssignments - assignmentsBefore == 1 && DiarizeRunner.launches - launchesBefore == 1
                && saved == expected && big.postNote == nil,
             "finished \(finished) in \(String(format: "%.1f", seconds)) s, speakers \(after?.speakerCount ?? 0) (expected \(expectedSpeakers)), "
                + "lines with a speaker \(after?.validSpeakers.count ?? 0) (expected \(expectedAssignment.count)), "
                + "result assignments \(UILoadHooks.transcriptAssignments - assignmentsBefore) (expected 1), "
                + "worker launches \(DiarizeRunner.launches - launchesBefore), speakers.json \(saved == expected), "
                + "row bodies \(UILoadHooks.rowBodies - rowsBefore), list bodies \(UILoadHooks.listBodies - listBefore), "
                + "notice \(big.postNote ?? "none")")
        let rowItems = cache.items(of: big.transcript ?? transcript, job: big.id, done: true, bilingual: false, query: "")
        let tagged = rowItems.filter { $0.speaker != nil }.count
        // 話者の列: どの行 (話者の無い行も) が同じ名前の全部を持つ (行をまたいで文の頭が揃う)
        let columns = Set(rowItems.map(\.speakerColumn))
        let expectedColumn = (0..<expectedSpeakers).map { SpeakerMark.defaultName($0) }
        step("the rows carry the speaker names",
             tagged == expectedAssignment.count && rowItems.first?.speaker?.name == SpeakerMark.defaultName(0)
                && columns == [expectedColumn],
             "rows with a speaker \(tagged), first row \(rowItems.first?.speaker?.name ?? "none"), "
                + "speaker columns \(columns.count) kinds \(columns.first.flatMap { $0 } ?? []) (expected \(expectedColumn))")

        // (b) 子プロセスが落ちる (SIGKILL): アプリは落ちず、知らせが出て、前の話者が残る
        let speakersBefore = big.transcript?.speakers
        DiarizeRunner.testMode = .crash
        model.separateSpeakers(big, count: nil)
        let crashFinished = await waitForSpeakers(big)
        let crashNote = L("Speaker separation stopped partway. The previous speakers are kept.") + " "
            + L("On macOS 14, the speech models sometimes stop like this; trying again often works.")
        step("the worker process crashes: the app stays, a notice is shown, the previous speakers are kept",
             crashFinished && big.transcript?.speakers == speakersBefore && big.postNote == crashNote,
             "finished \(crashFinished), speakers kept \(big.transcript?.speakers == speakersBefore), "
                + "notice \"\(big.postNote ?? "none")\"")

        // (c) 中止: 進みを出しながら待つ作業役を、途中で止める。前の話者が残り、子プロセスは止まる
        DiarizeRunner.testMode = .hold(seconds: 8, duration: duration)
        model.separateSpeakers(big, count: 2)
        var progressSeen = false
        for _ in 0..<100 {
            if case .running(.speakers, _, let progress?) = big.postState, progress > 0 { progressSeen = true; break }
            await UILoadSelfTest.sleep(0.05)
        }
        let cancelStarted = Date()
        model.cancelPost(big)
        let cancelFinished = await waitForSpeakers(big)
        let cancelSeconds = Date().timeIntervalSince(cancelStarted)
        step("separating speakers can be canceled",
             progressSeen && cancelFinished && cancelSeconds < 4 && big.transcript?.speakers == speakersBefore
                && big.postNote == L("Speaker separation was canceled. The previous speakers are kept."),
             "progress shown \(progressSeen), stopped in \(String(format: "%.1f", cancelSeconds)) s, "
                + "speakers kept \(big.transcript?.speakers == speakersBefore), notice \"\(big.postNote ?? "none")\"")
        DiarizeRunner.testMode = .result(duration: duration)

        // (d) 手で直す: 名前を変える・行の話者を変える・新しい話者・まとめる
        let first = segments[0].id, second = segments[1].id
        let noteBeforeEdit = big.postNote
        let renamed = model.renameSpeaker(0, to: "  Ada\nLovelace  ", in: big)
        // 前の中止の知らせは、話者を直したら消える
        let noteCleared = noteBeforeEdit != nil && big.postNote == nil
        model.setSpeaker(2, segments: [first], in: big)
        let setOK = big.transcript?.speaker(forSegment: first) == 2
        model.setNewSpeaker(segments: [second], in: big)
        let newOK = big.transcript?.speaker(forSegment: second) == 3 && big.transcript?.speakerCount == 4
        model.mergeSpeaker(3, into: 1, in: big)
        let mergedOK = big.transcript?.speaker(forSegment: second) == 1 && big.transcript?.speakerCount == 3
        model.setSpeaker(nil, segments: [first], in: big)
        let removedOK = big.transcript?.speaker(forSegment: first) == nil
        step("rename, set, add, merge and remove speakers by hand",
             renamed && big.transcript?.speakerName(0) == "Ada Lovelace" && setOK && newOK && mergedOK && removedOK
                && noteCleared,
             "renamed \(renamed) to \"\(big.transcript?.speakerName(0) ?? "")\", set \(setOK), new \(newOK), "
                + "merged \(mergedOK), removed \(removedOK), old notice cleared \(noteCleared)")

        // (e) 話者の数を変える: speakers.json から分け直し、子プロセスは起こさない
        let launchesBeforeRecluster = DiarizeRunner.launches
        let assignmentsBeforeRecluster = UILoadHooks.transcriptAssignments
        model.changeSpeakerCount(big, count: 2)
        let two = big.transcript?.speakerCount
        model.changeSpeakerCount(big, count: 3)
        step("changing the number of speakers sorts again from speakers.json without the worker",
             two == 2 && big.transcript?.speakerCount == 3 && DiarizeRunner.launches == launchesBeforeRecluster
                && UILoadHooks.transcriptAssignments - assignmentsBeforeRecluster == 2 && big.transcript?.speakerNames == nil,
             "two \(two ?? 0), three \(big.transcript?.speakerCount ?? 0), worker launches "
                + "\(DiarizeRunner.launches - launchesBeforeRecluster) (expected 0), assignments "
                + "\(UILoadHooks.transcriptAssignments - assignmentsBeforeRecluster) (expected 2)")
        model.renameSpeaker(1, to: "Bo (guest)", in: big)

        // 絵 41: 行に話者の名前 (3 人。1 人は名前を変えた物)。絵 42: 話者の一覧つきのシート
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 41: speakers on the rows")
            try? fm.createDirectory(at: screenshots, withIntermediateDirectories: true)
            _ = await scroll(to: segments.first?.id, .top, for: "41")
            await settle()
            lines.append(shot("41-speakers-rows", in: window, to: screenshots))
            await sheetShot("42-speakers-sheet", job: big, into: screenshots, lines: &lines)
        }

        // (f) 保存と読み直し・版: 話者と名前が document.json に書かれ、版にも入る
        model.flushLibrary()
        let reread = LibraryStore(root: root).load(id: big.id)?.transcript
        let versionStore = LibraryStore(root: scratch.appendingPathComponent("library", isDirectory: true))
        var versionOK = false
        if var copy = model.snapshot(of: big) {
            copy.id = UUID()
            copy.versions = []
            if (try? versionStore.save(copy)) != nil,
               let withVersion = try? versionStore.addVersion(to: copy, label: "speakers", origin: .manual, date: Date()),
               let versionID = withVersion.versions.first?.id,
               let version = try? versionStore.loadVersion(documentID: copy.id, versionID: versionID) {
                versionOK = version.transcript.speakers == big.transcript?.speakers
                    && version.transcript.speakerNames == big.transcript?.speakerNames
            }
        }
        step("speakers are saved with the result and kept in versions",
             reread?.speakers == big.transcript?.speakers && reread?.speakerNames == ["", "Bo (guest)"] && versionOK,
             "read back \(reread?.speakers?.count ?? 0) marks, names \(reread?.speakerNames ?? []), version \(versionOK)")

        // (g) 書き出し: txt・md に名前、csv に speaker の列。srt には付けない
        if let current = big.transcript, let firstNamed = current.segments.first(where: { current.speaker(forSegment: $0.id) != nil }) {
            let name = current.speakerName(forSegment: firstNamed.id) ?? ""
            let txt = Exporter.render(current, as: .txt)
            let md = Exporter.render(current, as: .md)
            let csv = Exporter.render(current, as: .csv)
            let srt = Exporter.render(current, as: .srt)
            step("exports carry the speaker names",
                 txt.contains(L("%1$@: %2$@", name, firstNamed.text)) && md.contains(L("%1$@: %2$@", name, firstNamed.text))
                    && csv.hasPrefix("start,end,text,speaker\n") && csv.contains("Bo (guest)") && !srt.contains("Bo (guest)"),
                 "txt \(txt.contains(name + ": ")), md \(md.contains(name + ": ")), csv column \(csv.hasPrefix("start,end,text,speaker\n")), "
                    + "srt without names \(!srt.contains("Bo (guest)"))")
        } else {
            step("exports carry the speaker names", false, "no line with a speaker")
        }

        // 全部消す → (h) 話者の無い結果の行は、前と同じ (行の項目の値で見る)
        model.clearSpeakers(in: big)
        let plainItemsAfter = cache.items(of: big.transcript ?? transcript, job: big.id, done: true, bilingual: false, query: "")
        let otherItemsAfter = TranscriptRowCache().items(of: other.transcript ?? otherTranscript, job: other.id, done: true,
                                                         bilingual: true, query: "")
        step("rows without speakers are the same as before",
             big.transcript?.hasSpeakers == false && plainItemsAfter == plainItemsBefore && otherItemsAfter == otherItemsBefore
                && plainItemsAfter.allSatisfy { $0.speaker == nil && $0.speakerColumn == nil },
             "cleared \(big.transcript?.hasSpeakers == false), rows same \(plainItemsAfter == plainItemsBefore) "
                + "(\(plainItemsAfter.count)), other result same \(otherItemsAfter == otherItemsBefore)")
        return finishSpeakers(lines, failure: failure)
    }

    /// 話者分離のシートを出して撮り、閉じる
    private func sheetShot(_ name: String, job: Job, into screenshots: URL, lines: inout [String]) async {
        guard let window = MainWindow.all().first(where: { $0.isVisible }) else { return }
        Self.live("scene \(name)")
        try? FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        model.speakersSheetJobID = job.id
        await settle()
        await UILoadSelfTest.sleep(0.6)
        await settle()
        if let sheet = window.attachedSheet {
            lines.append(shot(name, in: sheet, to: screenshots))
        } else {
            lines.append("UI LOAD: screenshot failed \(name).png: the speakers sheet is not shown")
        }
        model.speakersSheetJobID = nil
        await settle()
        // 閉じきるまで待つ (次のシートを出せるように)
        await UILoadSelfTest.sleep(0.6)
        await settle()
    }

    /// 話者分離の仕事が終わるまで待つ (20 秒まで)
    private func waitForSpeakers(_ job: Job) async -> Bool {
        for _ in 0..<400 {
            if job.postQueue.isEmpty && job.postState == .idle { return true }
            await UILoadSelfTest.sleep(0.05)
        }
        return false
    }

    private func finishSpeakers(_ lines: [String], failure: String?) -> (lines: [String], failed: Bool) {
        (lines + [failure.map { "SPEAKERS CHECK FAILED: \($0)" } ?? "SPEAKERS CHECK OK"], failure != nil)
    }
}
