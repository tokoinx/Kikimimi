// 画面をでたらめな順に触る確認 (--selftest-monkey) の入口と、操作の表。
// 使い方と読み方は tools/monkey/README.md の「層 4: 開いた後の画面を触る」。

import AppKit
import Foundation
import KikimimiCore

/// `KIKIMIMI_LIBRARY_DIR=<一時のライブラリ> Kikimimi --selftest-monkey [--seed <種>] [--steps <回数>] [--report <ファイル>]`
///
/// 一時のライブラリ (環境変数) だけを開き、窓を出して、読み終えるのを待ち、`--steps` 回 (既定 300)、
/// 下の表の操作を 1 つずつ行う。行う前に、何をするかを 1 行で出す (標準出力と `--report` のファイル。1 行ごとに書き出す)。
/// 落ちた時は、その最後の行が、落ちた操作。1 つ行うたびに、画面が描き終わるのを待ち、いつも成り立つ事を見る。
///
/// 終了コード: 0 = 終わりまで行った (`MONKEY OK`)、2 = 引数か環境変数が使えない (始めない)、
/// 3 = メインスレッドが 20 秒進まない・1 つの操作が 60 秒終わらない (`MONKEY FAILED: stuck …`)、
/// 10 = いつも成り立つ事が破れた (`MONKEY FAILED: <訳> at step N: …`)。
///
/// 結果を消す操作は、ゴミ箱が断る形だけを行う (始めに `LibraryWriter.setTrashFailsForSelfTest(true)` を入れるので、
/// macOS のゴミ箱には何も入らない。結果は消えずに一覧へ戻る)。版を消す操作は、一時のライブラリの版のファイルを消す。
/// 行わない事: ゴミ箱に入る消し方・文字起こし・監査・翻訳・チャット (LLM を呼ばない)・ネットワーク・
/// ファイルを選ぶ画面と、利用者の答えを待つ窓。知らせの窓 (errorMessage) が出たら、文を足あとに書いてから消して進む。
/// 確認用の起動なので、設定は書かない (SettingsWriter が書かない。macOS が書いた物は、終わりに元に戻す)
@MainActor
enum MonkeyRun {
    /// 操作 1 つ。prepare は、今の状態で行えなければ nil を返す
    struct Action {
        let name: String
        /// 選ばれやすさ (表の中での重み)
        var weight: Int = 1
        /// 何をするかを決める (乱数は、ここでだけ使う。状態は変えない)。足あとに書く文と、行う中身を返す
        let prepare: @MainActor (AppModel, inout SeededRandom) -> (trail: String, perform: @MainActor () async -> Void)?
    }

    /// その操作だけで見る事が破れた時の訳 (操作の中で入れる。行った後に、いつも成り立つ事と一緒に見て、空に戻す)
    static var actionProblem: String?

    /// 書き出しの文を書く、一時のフォルダ (終わりに消す)
    nonisolated static let exportFolder = FileManager.default.temporaryDirectory
        .appendingPathComponent("kikimimi-monkey-export-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)

    static let actions: [Action] = [
        // 1. 結果を選ぶ・選ぶのをやめる (横の一覧の選択が呼ぶ AppModel.select)
        Action(name: "select", weight: 4) { model, rng in
            let jobs = ordered(model.jobs)
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            return ("select \(show(job.name))", { model.select(job) })
        },
        Action(name: "deselect") { model, _ in
            guard model.selectedJob != nil else { return nil }
            return ("deselect", { model.select(nil) })
        },
        // 2. 表示を切り替える (結果の画面の「対訳」「時刻」、メモの欄、検索の欄)
        Action(name: "bilingual") { model, _ in
            guard let job = model.selectedJob else { return nil }
            let on = !model.showsBilingual(job)
            return ("bilingual \(on ? "on" : "off")", { model.setShowsBilingual(on, for: job) })
        },
        Action(name: "timestamps") { model, _ in
            let on = !model.showTimestamps
            return ("timestamps \(on ? "on" : "off")", { model.showTimestamps = on })
        },
        Action(name: "notes pane") { model, _ in
            let on = !model.showNotes
            return ("notes pane \(on ? "on" : "off")", { model.showNotes = on })
        },
        Action(name: "search") { model, rng in
            guard model.selectedJob != nil else { return nil }
            let text = rng.text(from: HostileValues.textFragments, pieces: 1...3)
            return ("search \(show(text))", { model.searchText = text })
        },
        Action(name: "clear search") { model, _ in
            guard !model.searchText.isEmpty else { return nil }
            return ("clear search", { model.searchText = "" })
        },
        // 3. 履歴のシート (メニューの「履歴…」と同じ決まりで出す)。版を残す・版を読む (「戻す」。壊れた版のファイルも在る)
        Action(name: "open history", weight: 2) { model, _ in
            guard model.historyJobID == nil, let job = model.selectedJob, job.inLibrary, job.status == .done else { return nil }
            return ("open history of \(show(job.name))", { model.historyJobID = job.id })
        },
        Action(name: "close history") { model, _ in
            guard model.historyJobID != nil else { return nil }
            return ("close history", { model.historyJobID = nil })
        },
        // 履歴の画面の「版を削除」(確かめの窓で「版を削除」を押した後と同じ AppModel.deleteVersion)。
        // 版の数が 1 つ減り、ほかの版は同じ並びで残る
        Action(name: "delete version") { model, rng in
            guard let job = historyJob(model), model.canEditVersions(job), !job.versions.isEmpty else { return nil }
            let version = rng.pick(job.versions)
            return ("delete version \(show(version.label)) (\(job.versions.count) version(s))", {
                let others = job.versions.map(\.id).filter { $0 != version.id }
                let deleted = await model.deleteVersion(job, versionID: version.id)
                let after = job.versions.map(\.id)
                if !deleted {
                    actionProblem = "deleting a version failed (\(show(model.errorMessage ?? "no notice")))"
                } else if after != others {
                    actionProblem = "after deleting a version, \(after.count) version(s) are left (expected \(others.count),"
                        + " the others in the same order)"
                }
            })
        },
        Action(name: "save version") { model, rng in
            guard let job = historyJob(model), model.canEditVersions(job) else { return nil }
            let label = rng.text(from: HostileValues.textFragments, pieces: 0...2)
            let mode: VersionSaveMode = job.versions.contains { $0.origin == .manual } && rng.int(0...1) == 0 ? .overwriteLatest : .new
            return ("save version \(show(label)) \(mode == .new ? "new" : "overwrite")", {
                await model.saveVersion(job, label: label, mode: mode)
            })
        },
        Action(name: "restore version", weight: 2) { model, rng in
            guard let job = historyJob(model), model.canEditVersions(job), !job.versions.isEmpty else { return nil }
            let version = rng.pick(job.versions)
            let part = rng.int(0...2)
            let transcript = part != 1, notes = part != 0
            return ("restore version \(show(version.label)) transcript \(transcript) notes \(notes)", {
                await model.restoreVersion(job, versionID: version.id, transcript: transcript, notes: notes)
            })
        },
        // 4. 行を直すシート (行の右クリックの「この行を直す…」)。変な文で保存する・やめる。直しを戻す
        Action(name: "open line edit", weight: 2) { model, rng in
            guard model.lineEdit == nil, let job = model.selectedJob, job.status == .done,
                  let segments = job.transcript?.segments, !segments.isEmpty else { return nil }
            let first = rng.int(0...(segments.count - 1))
            let ids = segments[first...min(first + rng.int(0...1), segments.count - 1)].map(\.id)
            return ("open line edit of row \(first) (\(ids.count) segment(s))", { model.requestLineEdit(ids, in: job) })
        },
        Action(name: "save line edit") { model, rng in
            guard let request = model.lineEdit, let job = model.jobs.first(where: { $0.id == request.jobID }) else { return nil }
            var texts: [UUID: String] = [:]
            for id in request.segmentIDs { texts[id] = rng.text(from: HostileValues.textFragments, pieces: 0...3) }
            // 画面の「保存」と同じ決まり: 空の入力欄が在る時は、保存しない (シートは出たまま)
            let empty = texts.values.contains { LineEdit.normalized($0).isEmpty }
            let shown = request.segmentIDs.map { show(texts[$0] ?? "") }.joined(separator: ", ")
            return ("save line edit \(shown)\(empty ? " (not saved: an empty field)" : "")", {
                guard !empty else { return }
                model.setLineTexts(texts, in: job)
                model.lineEdit = nil
            })
        },
        Action(name: "cancel line edit") { model, _ in
            guard model.lineEdit != nil else { return nil }
            return ("cancel line edit", { model.lineEdit = nil })
        },
        Action(name: "revert line edits") { model, rng in
            guard let job = model.selectedJob, job.status == .done, let edits = job.transcript?.lineEdits, !edits.isEmpty else { return nil }
            let edit = rng.pick(edits)
            return ("revert line edit of segment \(edit.segmentID.uuidString.prefix(8))", {
                model.revertLineEdits([edit.segmentID], in: job)
            })
        },
        // 5. 行をメモに引用する (行の右クリックの「メモに引用」)。メモに変な文を入れる
        Action(name: "quote to notes") { model, rng in
            guard let job = model.selectedJob, let segments = job.transcript?.segments, !segments.isEmpty else { return nil }
            let i = rng.int(0...(segments.count - 1))
            let segment = segments[i]
            return ("quote row \(i) to notes", { model.quoteToNotes(text: segment.text, time: segment.start, in: job) })
        },
        Action(name: "type notes") { model, rng in
            guard let job = model.selectedJob, job.transcript != nil else { return nil }
            let text = rng.text(from: HostileValues.textFragments, pieces: 0...4)
            let append = rng.int(0...1) == 0
            return ("\(append ? "append" : "replace") notes \(show(text))", {
                job.notes = append ? job.notes + text : text
            })
        },
        // 6. 書き出し: 文を作り、一時のフォルダへ書くだけ (ファイルを選ぶ画面は出さない)
        Action(name: "export") { model, rng in
            guard let job = model.selectedJob, job.status == .done, let transcript = job.transcript else { return nil }
            let format = rng.pick(ExportFormat.allCases)
            let content = rng.pick(ExportContent.available(for: format))
            return ("export \(format.rawValue) \(content.rawValue)", {
                // 全部の形式 (docx も) を、ファイルに書くのと同じバイト列で作る。フィラーを隠す設定も、今の値で通す
                let data = Exporter.renderData(transcript, as: format, content: content,
                                               target: model.translationTarget(for: transcript), hideFillers: model.hideFillers)
                try? data.write(to: exportFolder.appendingPathComponent("monkey.\(format.fileExtension)"), options: .atomic)
            })
        },
        // 7. 再生 (下の再生ボタン・つまみ・行のクリック)。元の音声が /dev/zero・フォルダ・音声でない・無い結果も在る
        Action(name: "play or pause", weight: 2) { model, _ in
            guard model.player.url != nil else { return nil }
            return ("play or pause", { model.practice.togglePlay() })
        },
        Action(name: "seek") { model, rng in
            guard model.player.url != nil else { return nil }
            let seconds = rng.int(0...1) == 0 ? rng.pick(HostileValues.doubles)
                : Double(rng.int(0...1000)) / 1000 * max(model.player.duration, 1)
            return ("seek to \(seconds)", { model.player.seek(to: seconds) })
        },
        Action(name: "play line", weight: 2) { model, rng in
            guard let job = model.selectedJob, model.canPlayLines(of: job),
                  let segments = job.transcript?.segments, !segments.isEmpty else { return nil }
            let i = rng.int(0...(segments.count - 1))
            let id = segments[i].id
            return ("play line of row \(i)", { model.practice.toggleLine(id) })
        },
        Action(name: "stop") { model, _ in
            guard model.player.url != nil else { return nil }
            return ("stop", { model.practice.stop() })
        },
        // 8. 練習: 原文を隠す・書き取りの欄・前へ・次へ・もう一度 (メニューの「再生」と同じ決まり)
        Action(name: "hide") { model, rng in
            guard model.selectedJob != nil else { return nil }
            let hide = rng.pick(PracticeSettings.Hide.allCases)
            return ("hide \(hide.rawValue)", { model.practice.settings.hide = hide })
        },
        Action(name: "dictation pane") { model, _ in
            let on = !model.practice.showsDictation
            return ("dictation pane \(on ? "on" : "off")", { model.practice.showsDictation = on })
        },
        Action(name: "dictation") { model, rng in
            guard model.practice.showsDictation, model.selectedJob != nil else { return nil }
            let text = rng.text(from: HostileValues.textFragments, pieces: 0...3)
            return ("dictation \(show(text))", {
                model.practice.dictation.typed = text
                if model.practice.currentLineID != nil { model.practice.submitDictation() }
            })
        },
        Action(name: "next or previous line", weight: 2) { model, rng in
            guard let job = model.selectedJob, model.canPlayLines(of: job) else { return nil }
            let which = rng.int(0...2)
            return (["next line", "previous line", "replay line"][which], {
                switch which {
                case 0: model.practice.next()
                case 1: model.practice.previous()
                default: model.practice.replay()
                }
            })
        },
        // 9. 訳を直すシート (対訳の行の「訳を直す…」。訳の在る行だけ)
        Action(name: "open translation edit") { model, rng in
            guard model.translationEdit == nil, let job = model.selectedJob, job.status == .done,
                  let translated = job.transcript?.segments.filter({ $0.translation != nil }), !translated.isEmpty else { return nil }
            let segment = rng.pick(translated)
            return ("open translation edit of segment \(segment.id.uuidString.prefix(8))", {
                model.requestTranslationEdit(segment.id, in: job)
            })
        },
        Action(name: "save translation edit") { model, rng in
            guard let request = model.translationEdit, let job = model.jobs.first(where: { $0.id == request.jobID }) else { return nil }
            let text = rng.text(from: HostileValues.textFragments, pieces: 0...3)
            return ("save translation edit \(show(text))", {
                // 画面の「保存」と同じ: 空白だけの時は、置かずに閉じる
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    model.setTranslation(text, head: request.segmentID, in: job)
                }
                model.translationEdit = nil
            })
        },
        Action(name: "close translation edit") { model, _ in
            guard model.translationEdit != nil else { return nil }
            return ("close translation edit", { model.translationEdit = nil })
        },
        // 10. 結果を消す (確かめの画面で「ゴミ箱に入れる」を押した後と同じ AppModel.delete)。この確認では、ゴミ箱が
        // いつも断るので、結果は一覧の同じ所に戻り、保存のフォルダは残り、そのフォルダを「Finder で表示」で開ける知らせが出る。
        // シートが出ている間は、消す画面を出せないので行わない
        Action(name: "delete (Trash refuses)") { model, rng in
            guard model.historyJobID == nil, model.lineEdit == nil, model.translationEdit == nil,
                  let store = model.library?.store else { return nil }
            let fm = FileManager.default
            let saved = ordered(model.jobs).filter { job in
                job.inLibrary && !job.isActive && !job.isPostActive
                    && fm.fileExists(atPath: store.folder(for: job.id).appendingPathComponent("document.json").path)
            }
            guard !saved.isEmpty else { return nil }
            let job = rng.pick(saved)
            return ("delete \(show(job.name)) (the Trash refuses)", {
                let id = job.id
                let folder = store.folder(for: id)
                let index = model.jobs.firstIndex { $0.id == id }
                model.delete(job)
                // 保存の列 (ゴミ箱に入れるのも同じ列) が片付くのを待ち、結果が一覧に戻るのを待つ (5 秒まで)
                model.flushLibrary()
                let end = Date().addingTimeInterval(5)
                while !model.jobs.contains(where: { $0.id == id }), Date() < end {
                    try? await Task.sleep(nanoseconds: 50_000_000)
                }
                model.flushLibrary()
                let copies = model.jobs.filter { $0.id == id }.count
                let indexAfter = model.jobs.firstIndex { $0.id == id }
                let documentKept = fm.fileExists(atPath: folder.appendingPathComponent("document.json").path)
                let revealed = model.noticeFiles.map(\.standardizedFileURL).contains(folder.standardizedFileURL)
                if copies != 1 || indexAfter != index || !job.inLibrary || !documentKept || !revealed {
                    actionProblem = "after a delete the Trash refused: in the list \(copies) time(s) at"
                        + " \(indexAfter.map(String.init) ?? "none") (was \(index.map(String.init) ?? "none")),"
                        + " saved \(job.inLibrary), document.json kept \(documentKept), Show in Finder has the folder \(revealed)"
                }
            })
        },
        // 11. すべて置き換える (画面の「置き換える」と同じ AppModel.applyReplace)。探す語は、行の文の一部か変な文。
        // 置き換えた後に、上限を超える行・空の行が無い事を見る。元に戻す
        Action(name: "replace all", weight: 2) { model, rng in
            guard let job = model.selectedJob, model.canReplace(job),
                  let segments = job.transcript?.segments, !segments.isEmpty else { return nil }
            let find: String
            if rng.int(0...1) == 0 {
                // 行の文の一部 (当たる語)
                let text = Array(rng.pick(segments).text)
                let from = text.isEmpty ? 0 : rng.int(0...(text.count - 1))
                find = String(text[from..<min(text.count, from + rng.int(1...6))])
            } else {
                find = rng.text(from: HostileValues.textFragments, pieces: 0...2)
            }
            let replacement = rng.text(from: HostileValues.textFragments, pieces: 0...3)
            let matchCase = rng.int(0...1) == 0
            let remember = rng.int(0...1) == 0
            return ("replace all \(show(find)) with \(show(replacement)) match case \(matchCase) remember \(remember)", {
                let before = Dictionary((job.transcript?.segments ?? []).map { ($0.id, $0.text) }, uniquingKeysWith: { a, _ in a })
                model.applyReplace(find: find, replacement: replacement, matchCase: matchCase, remember: remember, in: job)
                // 置き換えで変わった行だけを見る (読み込んだ変な結果に、もともと空の行が在っても数えない)
                let changed = (job.transcript?.segments ?? []).filter { before[$0.id] != $0.text }
                if let bad = changed.first(where: { !SegmentTextLimit.fits($0.text) || $0.text.isEmpty }) {
                    actionProblem = "after replace all, a line has \(bad.text.count) characters (limit \(SegmentTextLimit.maxLength), empty not allowed)"
                }
            })
        },
        Action(name: "undo replace") { model, _ in
            guard let job = model.selectedJob, model.replaceUndo[job.id] != nil else { return nil }
            return ("undo replace (offered \(model.canUndoReplace(job)))", {
                let offered = model.canUndoReplace(job)
                let before = model.replaceUndo[job.id]?.before
                let undone = model.undoReplace(in: job)
                if offered != undone || (undone && job.transcript != before) || model.replaceUndo[job.id] != nil {
                    actionProblem = "undo replace: offered \(offered), undone \(undone), the result is the one before the replace"
                        + " \(job.transcript == before), record kept \(model.replaceUndo[job.id] != nil)"
                }
            })
        },
        // 12. 行の色の印 (行の右クリックの「ハイライト」)。外す。ハイライトした行だけを出す
        Action(name: "mark", weight: 2) { model, rng in
            guard let job = model.selectedJob, job.status == .done,
                  let segments = job.transcript?.segments, !segments.isEmpty else { return nil }
            let first = rng.int(0...(segments.count - 1))
            let ids = segments[first...min(first + rng.int(0...2), segments.count - 1)].map(\.id)
            let color = rng.pick(LineMark.Color.allCases)
            return ("mark rows from \(first) (\(ids.count) segment(s)) \(color.rawValue)", {
                model.setMark(color, segments: ids, in: job)
                if let t = job.transcript, ids.contains(where: { t.mark(forSegment: $0) != color }) {
                    actionProblem = "after marking, a segment does not have the mark \(color.rawValue)"
                }
            })
        },
        Action(name: "unmark") { model, rng in
            guard let job = model.selectedJob, job.status == .done, let marks = job.transcript?.marks, !marks.isEmpty else { return nil }
            let mark = rng.pick(marks)
            return ("unmark segment \(mark.segmentID.uuidString.prefix(8))", {
                model.setMark(nil, segments: [mark.segmentID], in: job)
                if job.transcript?.mark(forSegment: mark.segmentID) != nil {
                    actionProblem = "after removing a mark, the segment still has one"
                }
            })
        },
        Action(name: "highlighted only") { model, _ in
            guard model.selectedJob != nil else { return nil }
            let on = !model.showMarkedOnly
            return ("highlighted only \(on ? "on" : "off")", { model.showMarkedOnly = on })
        },
        // 13. 保存した結果の整理 (右クリックの「名前を変える…」「フォルダに入れる」「タグ」、検索の欄の横のタグのメニュー)。
        // 入れる文は、ふつうの名前か変な文。行った後に、整えた通りに入った事を見る
        Action(name: "rename") { model, rng in
            let jobs = ordered(model.jobs).filter { model.canOrganize($0) }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            let text = rng.int(0...1) == 0 ? rng.pick(organizeNames) : rng.text(from: HostileValues.textFragments, pieces: 0...3)
            return ("rename \(show(job.name)) to \(show(text))", {
                let before = job.name
                let renamed = model.rename(job, to: text)
                let expected = LibraryLabels.title(text)
                if renamed != (expected != nil) || job.name != (expected ?? before) {
                    actionProblem = "rename: answered \(renamed), name \(show(job.name)), expected \(show(expected ?? before))"
                }
            })
        },
        Action(name: "move to folder") { model, rng in
            let jobs = ordered(model.jobs).filter { model.canOrganize($0) }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            let folders = model.libraryFolders
            let text: String
            switch rng.int(0...2) {
            case 0 where !folders.isEmpty: text = rng.pick(folders)
            case 1: text = rng.text(from: HostileValues.textFragments, pieces: 0...2)
            default: text = rng.pick(organizeNames)
            }
            return ("move \(show(job.name)) to the folder \(show(text))", {
                model.setFolder(text, for: job)
                let expected = LibraryLabels.folder(text)
                if job.folder.map(LibraryLabels.key) != expected.map(LibraryLabels.key) {
                    actionProblem = "move to folder: the folder is \(show(job.folder ?? "none")), expected \(show(expected ?? "none"))"
                }
            })
        },
        Action(name: "remove from folder") { model, rng in
            let jobs = ordered(model.jobs).filter { $0.folder != nil }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            return ("remove \(show(job.name)) from its folder", {
                model.setFolder(nil, for: job)
                if job.folder != nil { actionProblem = "remove from folder: the folder is still \(show(job.folder ?? ""))" }
            })
        },
        Action(name: "toggle tag", weight: 2) { model, rng in
            let jobs = ordered(model.jobs).filter { model.canOrganize($0) }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            let tags = model.libraryTags
            let text: String
            switch rng.int(0...2) {
            case 0 where !tags.isEmpty: text = rng.pick(tags)
            case 1: text = rng.text(from: HostileValues.textFragments + ["#"], pieces: 0...2)
            default: text = rng.pick(organizeNames)
            }
            return ("toggle the tag \(show(text)) on \(show(job.name))", {
                let tag = LibraryLabels.tag(text)
                let had = tag.map { t in job.tags.contains { LibraryLabels.key($0) == LibraryLabels.key(t) } } ?? false
                let count = job.tags.count
                model.toggleTag(text, for: job)
                let has = tag.map { t in job.tags.contains { LibraryLabels.key($0) == LibraryLabels.key(t) } } ?? false
                // 付ける時は、上限の数に届いていなければ付く。外す時は外れる。使えない文では変わらない
                let expected = tag == nil ? had : (had ? false : count < LibraryLabels.maxTags)
                if has != expected || job.tags != LibraryLabels.tags(job.tags) {
                    actionProblem = "toggle tag: has the tag \(has) (expected \(expected)), tags \(job.tags.map(show))"
                }
            })
        },
        Action(name: "tag filter") { model, rng in
            let tags = model.libraryTags
            guard !tags.isEmpty || model.libraryTagFilter != nil else { return nil }
            let tag: String? = rng.int(0...2) == 0 || tags.isEmpty ? nil : rng.pick(tags)
            return ("tag filter \(tag.map { show("#" + $0) } ?? "off")", {
                model.setLibraryTagFilter(tag)
                let shown = model.libraryGroups.flatMap(\.ids)
                let carrying = model.jobs.filter { job in
                    tag.map { t in job.tags.contains { LibraryLabels.key($0) == LibraryLabels.key(t) } } ?? true
                }
                if Set(shown) != Set(carrying.map(\.id)) || shown.count != carrying.count {
                    actionProblem = "tag filter: the list shows \(shown.count) results, expected \(carrying.count)"
                }
            })
        },
        // 14. 文字起こしへの質問の答え (LLM は使わない。作った答えを、アプリの足す口で足す) と、答えの削除。
        // 答えの文・質問は、ふつうの文か変な文。根拠は、結果の区間か、無い区間
        Action(name: "add answer", weight: 2) { model, rng in
            let jobs = ordered(model.jobs).filter { model.canAsk($0) }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            let segments = job.transcript?.segments ?? []
            let question = rng.int(0...1) == 0 ? rng.pick(organizeNames) + "?" : rng.text(from: HostileValues.textFragments, pieces: 0...4)
            let points = (0..<rng.int(0...8)).map { _ in
                TranscriptAnswer.Point(text: rng.text(from: HostileValues.textFragments, pieces: 1...3),
                                       sources: (0..<rng.int(0...6)).map { _ in
                                           if rng.int(0...4) == 0 || segments.isEmpty { return TranscriptAnswer.Source(id: UUID(), time: 1) }
                                           let s = rng.pick(segments)
                                           return TranscriptAnswer.Source(id: s.id, time: s.start)
                                       })
            }
            let answer = TranscriptAnswer(question: question, points: points, model: "monkey", date: Date(timeIntervalSince1970: 1_800_000_000))
            return ("add an answer to \(show(question)) with \(points.count) points to \(show(job.name))", {
                let count = job.answers.count
                model.appendAnswer(answer, to: job)
                if job.answers.last != answer.clipped() || job.answers.count != min(count + 1, TranscriptAnswer.maxAnswers) {
                    actionProblem = "add answer: \(job.answers.count) answers (had \(count)), the last is \(job.answers.last?.id == answer.id ? "it" : "another")"
                }
            })
        },
        Action(name: "delete answer") { model, rng in
            let jobs = ordered(model.jobs).filter { !$0.answers.isEmpty }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            let answer = rng.pick(job.answers)
            return ("delete the answer to \(show(answer.question)) in \(show(job.name))", {
                let count = job.answers.count
                model.deleteAnswer(answer.id, in: job)
                if job.answers.contains(where: { $0.id == answer.id }) || job.answers.count != count - 1 {
                    actionProblem = "delete answer: \(job.answers.count) answers (had \(count))"
                }
            })
        },
        // 14b. 議事録 (LLM は使わない。作った議事録を、アプリの入れる口で入れる) と、議事録を外す。
        // 型は 3 つのどれか、区切りは型の物か知らない鍵、項目の数は 0〜16、文はふつうの文か変な文。根拠は、結果の区間か、無い区間
        Action(name: "set minutes", weight: 2) { model, rng in
            let jobs = ordered(model.jobs).filter { model.canAsk($0) }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            let segments = job.transcript?.segments ?? []
            let template = rng.pick(MinutesTemplate.allCases)
            let keys = template.sections.map(\.key) + ["unknown"]
            let sections = keys.filter { _ in rng.int(0...3) > 0 }.map { key in
                Minutes.Section(key: key, items: (0..<rng.int(0...16)).map { _ in
                    TranscriptAnswer.Point(text: rng.text(from: HostileValues.textFragments, pieces: 1...3),
                                           sources: (0..<rng.int(0...6)).map { _ in
                                               if rng.int(0...4) == 0 || segments.isEmpty { return TranscriptAnswer.Source(id: UUID(), time: 1) }
                                               let s = rng.pick(segments)
                                               return TranscriptAnswer.Source(id: s.id, time: s.start)
                                           })
                })
            }
            let minutes = Minutes(template: template, language: "ja", model: "monkey", date: Date(timeIntervalSince1970: 1_800_000_000),
                                  sections: sections, unread: rng.int(-2...40))
            return ("set \(template.rawValue) minutes with \(minutes.itemCount) items to \(show(job.name))", {
                model.setMinutes(minutes, in: job)
                if job.minutes != minutes.clipped() || !job.hasMinutes {
                    actionProblem = "set minutes: the result has \(job.minutes.map { "\($0.itemCount) items" } ?? "none"), "
                        + "expected \(minutes.clipped().itemCount) items"
                }
            })
        },
        Action(name: "remove minutes") { model, rng in
            let jobs = ordered(model.jobs).filter { $0.minutes != nil }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            return ("remove the minutes of \(show(job.name))", {
                model.setMinutes(nil, in: job)
                if job.minutes != nil || job.hasMinutes {
                    actionProblem = "remove minutes: the minutes are still there (hasMinutes \(job.hasMinutes))"
                }
            })
        },
        // 14c. 話者 (作業役は起こさない。作業役の結果に当たる物を作り、アプリの入れる口で入れる)。
        // 区切りは 0〜40 個で、時刻・番号・特徴の長さに変な値も混ぜる (読む所と同じく cleaned() で整えてから入れる)。話者の数は自動か 1〜8
        Action(name: "set speakers", weight: 2) { model, rng in
            let jobs = ordered(model.jobs).filter { model.canEditSpeakers($0) && !($0.transcript?.segments.isEmpty ?? true) }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            let end = max(1, job.transcript?.segments.map(\.end).max() ?? 1)
            let spans = (0..<rng.int(0...40)).map { _ -> DiarizationOutput.Span in
                let start = rng.int(0...9) == 0 ? -Double(rng.int(1...5)) : end * Double(rng.int(0...1000)) / 1000
                let length = rng.int(0...9) == 0 ? -1 : Double(rng.int(1...300)) / 10
                let speaker = rng.int(0...9) == 0 ? rng.int(-3...400) : rng.int(0...4)
                let dimension = rng.pick([0, 3, 3, 3, 4, 2000])
                return DiarizationOutput.Span(start: start, end: start + length, speaker: speaker,
                                              embedding: (0..<dimension).map { _ in Float(rng.int(-100...100)) / 100 })
            }
            let output = DiarizationOutput(duration: end, spans: spans).cleaned()
            let count: Int? = rng.int(0...2) == 0 ? nil : rng.int(1...8)
            return ("set speakers from \(output.spans.count) spans (count \(count.map(String.init) ?? "auto")) to \(show(job.name))", {
                model.applySpeakers(output, count: count, to: job)
                if let count, let t = job.transcript, t.speakerCount > max(count, 0) {
                    actionProblem = "set speakers: \(t.speakerCount) speakers, asked for \(count)"
                }
            })
        },
        Action(name: "line speaker", weight: 2) { model, rng in
            let jobs = ordered(model.jobs).filter { model.canEditSpeakers($0) && !($0.transcript?.segments.isEmpty ?? true) }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            let segments = job.transcript?.segments ?? []
            var ids = (0..<rng.int(1...3)).map { _ in rng.pick(segments).id }
            if rng.int(0...5) == 0 { ids.append(UUID()) }
            let choice = rng.int(0...5)
            let speaker = rng.int(-2...(SpeakerMark.maxSpeakers + 1))
            switch choice {
            case 0:
                return ("new speaker for \(ids.count) lines of \(show(job.name))", { model.setNewSpeaker(segments: ids, in: job) })
            case 1:
                return ("no speaker for \(ids.count) lines of \(show(job.name))", {
                    model.setSpeaker(nil, segments: ids, in: job)
                    if let t = job.transcript, ids.contains(where: { t.speaker(forSegment: $0) != nil }) {
                        actionProblem = "no speaker: a line still has a speaker"
                    }
                })
            default:
                return ("speaker \(speaker) for \(ids.count) lines of \(show(job.name))", { model.setSpeaker(speaker, segments: ids, in: job) })
            }
        },
        Action(name: "rename speaker") { model, rng in
            let jobs = ordered(model.jobs).filter { model.canEditSpeakers($0) && ($0.transcript?.hasSpeakers ?? false) }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            let number = rng.int(-1...(job.transcript?.speakerCount ?? 1))
            let name = rng.int(0...4) == 0 ? String(repeating: "長", count: rng.int(30...90)) // l10n: keep (試す値。画面の文ではない)
                : rng.text(from: HostileValues.textFragments, pieces: 0...3)
            return ("rename speaker \(number) of \(show(job.name)) to \(show(name))", { model.renameSpeaker(number, to: name, in: job) })
        },
        Action(name: "merge speakers") { model, rng in
            let jobs = ordered(model.jobs).filter { model.canEditSpeakers($0) && ($0.transcript?.speakerCount ?? 0) >= 2 }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            let count = job.transcript?.speakerCount ?? 2
            let from = rng.int(0...(count - 1)), into = rng.int(0...(count - 1))
            return ("merge speaker \(from) into \(into) in \(show(job.name))", {
                model.mergeSpeaker(from, into: into, in: job)
                if from != into, let t = job.transcript, t.speakerCount > count - 1 {
                    actionProblem = "merge speakers: \(t.speakerCount) speakers after merging (had \(count))"
                }
            })
        },
        Action(name: "clear speakers") { model, rng in
            let jobs = ordered(model.jobs).filter { model.canEditSpeakers($0) && ($0.transcript?.hasSpeakers ?? false) }
            guard !jobs.isEmpty else { return nil }
            let job = rng.pick(jobs)
            return ("clear the speakers of \(show(job.name))", {
                model.clearSpeakers(in: job)
                if job.transcript?.speakers != nil || job.transcript?.speakerNames != nil {
                    actionProblem = "clear speakers: speakers are still there"
                }
            })
        },
        // 16. 会議の録音・この Mac の音だけの録音を、にせ物の音で始めて止める (本物のマイク・画面収録は起こさない。
        // 許可が無い形も在る)。出来た結果は文字起こしせずに一覧から外し、録音のファイルは一時のフォルダごと消す
        Action(name: "record a meeting") { model, rng in
            guard !model.isRecording else { return nil }
            let kind: RecordingKind = rng.int(0...1) == 0 ? .meeting : .systemOnly
            let denies = rng.int(0...3) == 0
            let seconds = Double(rng.int(6...12)) / 10
            return ("record \(kind.rawValue) for \(seconds) s\(denies ? " without permission" : "")", {
                await recordMeeting(model, kind: kind, denies: denies, seconds: seconds)
            })
        },
        // 15. 画面の言語を、別の言語に替える (確認用の起動は、設定を書かない)
        Action(name: "ui language") { model, rng in
            let language = rng.pick(UILanguage.allCases.filter { $0 != model.uiLanguage })
            return ("ui language \(language.rawValue)", { model.uiLanguage = language })
        }
        // 操作を足す時は、ここに 1 つ足すだけ
    ]

    // MARK: 選ぶ時の決まった並び

    /// 名前・フォルダ・タグに入れる、ふつうの名前 (同じ名前が何度も出るように、少なくしておく)
    static let organizeNames = ["Work", "work", "授業", "English", "a 10", "a 9", "😀 notes"] // l10n: keep (試す値。画面の文ではない)

    /// 結果を選ぶ時の並び: 題名の順 (同じ題名は、区間の数・作った日時の順)。読み込みの順や UUID に頼らない
    static func ordered(_ jobs: [Job]) -> [Job] {
        jobs.sorted { a, b in
            if a.name != b.name { return a.name < b.name }
            let ac = a.transcript?.segments.count ?? 0, bc = b.transcript?.segments.count ?? 0
            if ac != bc { return ac < bc }
            return a.createdAt < b.createdAt
        }
    }

    /// 履歴のシートを出している結果 (選んでいる結果と同じ時だけ。シートの中のボタンは、その結果に効く)
    static func historyJob(_ model: AppModel) -> Job? {
        guard let id = model.historyJobID, let job = model.jobs.first(where: { $0.id == id }) else { return nil }
        return job
    }

    /// 足あとに書く文: 40 文字までにし、改行・制御文字・向きを変える印などは `\u{…}` にする (足あとの 1 行を壊さない)
    static func show(_ text: String) -> String {
        let cut = text.count > 40 ? String(text.prefix(40)) : text
        var out = "\""
        for scalar in cut.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .unassigned, .privateUse:
                out += "\\u{\(String(scalar.value, radix: 16))}"
            default:
                if scalar == "\"" || scalar == "\\" { out += "\\" }
                out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
        return text.count > 40 ? out + "…(\(text.count) characters)" : out
    }

    // MARK: 起動

    /// 起動の前に呼ぶ。引数か環境変数が使えなければ、訳を出して終了コード 2 で終わる。使えれば、確認を予約して戻る
    nonisolated static func arm(arguments: [String]) {
        func value(after flag: String) -> String? {
            guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        func refuse(_ reason: String) -> Never {
            FileHandle.standardError.write(Data("MONKEY: not started: \(reason)\n".utf8))
            exit(2)
        }
        guard LaunchMode.handCheckLibraryPath(arguments: arguments) != nil else {
            refuse("set KIKIMIMI_LIBRARY_DIR to a temporary library folder (not the real library), and give no other --selftest- argument")
        }
        var seed: UInt64 = 1
        if let text = value(after: "--seed") {
            guard let parsed = UInt64(text) else { refuse("--seed needs a whole number from 0, not \"\(text)\"") }
            seed = parsed
        }
        var steps = 300
        if let text = value(after: "--steps") {
            guard let parsed = Int(text), parsed > 0, parsed <= 100_000 else { refuse("--steps needs a whole number from 1 to 100000, not \"\(text)\"") }
            steps = parsed
        }
        let log = MonkeyLog(reportPath: value(after: "--report"))
        // 止まった時に、メインの糸が何をしていたかを残す用意 (合図の受け手。ここはメインの糸)
        MonkeyStuckCapture.prepare()
        let watch = MonkeyWatch()
        watch.start(log: log, reportPath: value(after: "--report"))
        Task { @MainActor in
            await run(seed: seed, steps: steps, log: log, watch: watch)
        }
    }

    private static func run(seed: UInt64, steps: Int, log: MonkeyLog, watch: MonkeyWatch) async {
        log.line("MONKEY: \(LaunchLog.versionLine), seed \(seed), steps \(steps)")
        watch.beginStep(0, "wait for the window and the library")
        // 1. メインの窓と、その中のモデルと、ライブラリの読み込みを待つ (60 秒まで)
        var found: AppModel?
        for _ in 0..<240 {
            if let model = AppDelegate.shared?.model, MainWindow.all().contains(where: { $0.isVisible }), model.libraryLoadFinished {
                found = model
                break
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        guard let model = found else {
            finish(log, "MONKEY FAILED: no main window or the library did not load in 60 s at step 0: wait", code: 10)
        }
        AppDelegate.shared?.keepRunningWithoutWindows = true
        // 結果を消す操作は、ゴミ箱が断る形だけにする (本物のゴミ箱に物を入れない)
        LibraryWriter.setTrashFailsForSelfTest(true)
        try? FileManager.default.createDirectory(at: exportFolder, withIntermediateDirectories: true)
        await MainRunLoopTurn.afterRedraw()
        noteNotice(model, log: log, step: 0)
        let count = model.jobs.count
        log.line("MONKEY: library loaded: \(count) result(s)")
        // 決まった測りの場面 (乱数を使わないので、乱数の歩の並びは変わらない)
        if let wrong = await MonkeyProbe.run(model, log: log, watch: watch) {
            finish(log, "MONKEY FAILED: \(wrong) in the probe", code: 10)
        }
        noteNotice(model, log: log, step: 0)
        if let broken = invariantProblem(model, count: count) {
            finish(log, "MONKEY FAILED: \(broken) after the probe", code: 10)
        }
        // 確認の確認用: 環境変数で決めた歩で、メインの糸を 25 秒止める (止まった時の記録が出るかを見る)
        let stallStep = ProcessInfo.processInfo.environment["KIKIMIMI_MONKEY_STALL_STEP"].flatMap(Int.init)
        // いちばん遅かった歩
        var slowest: (step: Int, trail: String, seconds: Double)?

        // 2. 操作を 1 つずつ。行う前に足あとを書き、行ったら描き終わるのを待って、いつも成り立つ事を見る
        var rng = SeededRandom(seed: seed)
        var done: [String: Int] = [:]
        let totalWeight = actions.reduce(0) { $0 + $1.weight }
        for step in 1...steps {
            var chosen: (action: Action, trail: String, perform: @MainActor () async -> Void)?
            for _ in 0..<60 {
                var pick = rng.int(0...(totalWeight - 1))
                var action = actions[0]
                for candidate in actions {
                    if pick < candidate.weight { action = candidate; break }
                    pick -= candidate.weight
                }
                if let prepared = action.prepare(model, &rng) {
                    chosen = (action, prepared.trail, prepared.perform)
                    break
                }
            }
            // 「時刻」の切り替えは、いつでも行える (60 回とも行えない操作を引いた時の代わり)
            let item = chosen ?? (actions[3], "timestamps \(model.showTimestamps ? "off" : "on")", { model.showTimestamps.toggle() })
            let trail = "step \(step) (seed \(seed)): \(item.trail)"
            log.line("MONKEY: " + trail)
            watch.beginStep(step, item.trail)
            await item.perform()
            if step == stallStep { stallMainThread() }
            await MainRunLoopTurn.afterRedraw()
            let seconds = watch.endStep()
            if seconds > 1 { log.line("MONKEY: slow step \(step) (seed \(seed)): \(item.trail) took \(String(format: "%.1f", seconds)) s") }
            if seconds > (slowest?.seconds ?? -1) { slowest = (step, item.trail, seconds) }
            done[item.action.name, default: 0] += 1
            noteNotice(model, log: log, step: step)
            let problem = actionProblem
            actionProblem = nil
            if let broken = problem ?? invariantProblem(model, count: count) {
                finish(log, "MONKEY FAILED: \(broken) at \(trail)", code: 10)
            }
        }
        let counts = actions.compactMap { action in done[action.name].map { "\(action.name) \($0)" } }.joined(separator: ", ")
        model.flushLibrary()
        let slow = slowest.map { "; slowest: step \($0.step) \($0.trail) \(String(format: "%.1f", $0.seconds)) s" } ?? ""
        finish(log, "MONKEY OK (seed \(seed), steps \(steps), \(counts)\(slow))", code: 0)
    }

    /// にせ物の音で録音を始め、seconds 秒で止める。出来た結果を一覧から外し、録音のファイルを消し、選んでいた結果に戻す
    private static func recordMeeting(_ model: AppModel, kind: RecordingKind, denies: Bool, seconds: Double) async {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-monkey-recordings-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        let selected = model.selectedJob
        let before = Set(model.jobs.map(\.id))
        let makeMicrophone = model.makeMicrophone
        let makeSystemAudio = model.makeSystemAudio
        var made: [Job] = []
        let tone = LoadRun.tone(660, seconds: seconds)
        model.makeMicrophone = { LiveRecorder(testFeed: tone) }
        model.makeSystemAudio = { FakeSystemAudioSource(samples: tone, startsAt: 0.1, denies: denies) }
        model.recordingsDirectoryOverride = folder
        model.recordedJobHook = { job in
            job.status = .cancelled
            made.append(job)
        }
        defer {
            model.makeMicrophone = makeMicrophone
            model.makeSystemAudio = makeSystemAudio
            model.recordingsDirectoryOverride = nil
            model.recordedJobHook = nil
            model.showsScreenCaptureSettingsButton = false
            model.jobs.removeAll { !before.contains($0.id) }
            try? FileManager.default.removeItem(at: folder)
            model.select(selected)
        }
        await model.toggleRecording(kind)
        if denies {
            if model.isRecording { actionProblem = "recording started without permission for this Mac’s sound" }
            return
        }
        guard model.isRecording, model.recordingKind == kind else {
            actionProblem = "the \(kind.rawValue) recording did not start (\(show(model.errorMessage ?? "no notice")))"
            return
        }
        try? await Task.sleep(for: .seconds(seconds + 0.25))
        await model.toggleRecording()
        let length = Double(made.first?.samples?.count ?? 0) / LiveRecorder.sampleRate
        if model.isRecording || made.count != 1 || abs(length - (seconds + 0.1)) > 0.15 {
            actionProblem = "after stopping the \(kind.rawValue) recording: recording \(model.isRecording), results \(made.count), "
                + String(format: "length %.2f s (expected about %.2f)", length, seconds + 0.1)
        }
    }

    /// 知らせの窓が出ていたら、文を足あとに書いてから消す (閉じる人が居ないので)
    private static func noteNotice(_ model: AppModel, log: MonkeyLog, step: Int) {
        guard let message = model.errorMessage else { return }
        log.line("MONKEY: step \(step) notice: \(show(message))")
        model.errorMessage = nil
    }

    /// いつも成り立つ事 (破れていれば、その訳)
    static func invariantProblem(_ model: AppModel, count: Int) -> String? {
        if !MainWindow.all().contains(where: { $0.isVisible }) { return "no visible main window" }
        if let id = model.selectedJobID, !model.jobs.contains(where: { $0.id == id }) {
            return "the selected result is not in the list"
        }
        if model.jobs.count != count { return "the list has \(model.jobs.count) results, not \(count)" }
        if Set(model.jobs.map(\.id)).count != model.jobs.count { return "the list has the same result twice" }
        // 選んだ結果の音声を、再生の係が開いている (選んでいなければ、何も開いていない)
        if model.player.url != model.selectedJob?.url {
            return "the player has \(model.player.url?.path ?? "nothing") open, not the selected result's audio"
        }
        if !(model.player.currentTime.isFinite && model.player.currentTime >= 0) {
            return "the playback position is \(model.player.currentTime)"
        }
        // 文字起こし・監査・翻訳・チャットは行わないので、作業中にならない
        if model.isBusy { return "the app is busy although no work was started" }
        // 左の一覧: 絞っていなければ、どの結果も 1 度だけ出る。絞り込みのタグは、使われているタグ
        let shown = model.libraryGroups.flatMap(\.ids)
        if let filter = model.libraryTagFilter {
            if !model.libraryTags.contains(where: { LibraryLabels.key($0) == LibraryLabels.key(filter) }) {
                return "the list is filtered by the tag \(show(filter)), which no result has"
            }
        } else if shown.count != model.jobs.count || Set(shown) != Set(model.jobs.map(\.id)) {
            return "the left list shows \(shown.count) results, not the \(model.jobs.count) in the list"
        }
        // シートの相手は、一覧に在る結果
        for (name, id) in [("history", model.historyJobID), ("line edit", model.lineEdit?.jobID),
                           ("translation edit", model.translationEdit?.jobID), ("name", model.nameRequest?.jobID),
                           ("speakers", model.speakersSheetJobID)] {
            if let id, !model.jobs.contains(where: { $0.id == id }) { return "the \(name) sheet is for a result not in the list" }
        }
        // どの結果の時刻も、使える範囲の中で、終わりは始まりより前にならない (読み込む所で直し、直した後も崩れない)
        for job in model.jobs {
            guard let t = job.transcript else { continue }
            func bad(_ x: Double) -> Bool { !(x >= 0 && x <= TimeRange.maxSeconds) }
            if bad(t.duration) || bad(t.elapsed) { return "\(show(job.name)) has duration \(t.duration), elapsed \(t.elapsed)" }
            if let s = t.segments.first(where: { bad($0.start) || bad($0.end) || $0.end < $0.start }) {
                return "\(show(job.name)) has a segment \(s.start)-\(s.end)"
            }
            // 区間の文と訳は、上限の内 (読む所で断り、行を直す・訳を直す所で止める。上限を超えると、次の読み込みで断られる)
            if SegmentTextLimit.refuses(t) { return "\(show(job.name)) has a text over \(SegmentTextLimit.maxLength) characters" }
        }
        // 質問の答えは 30 まで・上限の内で、「答えが在る」の印と合う
        for job in model.jobs {
            if job.answers.count > TranscriptAnswer.maxAnswers { return "\(show(job.name)) has \(job.answers.count) answers" }
            if job.hasAnswers != !job.answers.isEmpty { return "\(show(job.name)) has answers \(job.answers.count), hasAnswers \(job.hasAnswers)" }
            if job.answers != TranscriptAnswer.clipped(job.answers) { return "\(show(job.name)) has an answer over the limits" }
        }
        // 話者の印は、在る区間だけに 1 つずつ、番号は範囲の中。名前は上限の内。空の配列は持たない
        for job in model.jobs {
            guard let t = job.transcript else { continue }
            let ids = Set(t.segments.map(\.id))
            if let marks = t.speakers {
                if marks.isEmpty { return "\(show(job.name)) has an empty speaker list" }
                if let mark = marks.first(where: { !ids.contains($0.segmentID) }) { return "\(show(job.name)) has a speaker mark on a missing line \(mark.segmentID)" }
                if let mark = marks.first(where: { $0.speaker < 0 || $0.speaker >= SpeakerMark.maxSpeakers }) {
                    return "\(show(job.name)) has speaker number \(mark.speaker)"
                }
                if Set(marks.map(\.segmentID)).count != marks.count { return "\(show(job.name)) has two speakers on one line" }
            }
            if let names = t.speakerNames {
                if names.isEmpty || names.count > SpeakerMark.maxSpeakers { return "\(show(job.name)) has \(names.count) speaker names" }
                if let name = names.first(where: { $0.count > SpeakerMark.maxNameLength || $0.contains("\n") }) {
                    return "\(show(job.name)) has a speaker name over the limits: \(show(name))"
                }
            }
        }
        // 議事録は上限の内 (区切り 1 つに 12 まで・型の区切りだけ) で、「議事録が在る」の印と合う
        for job in model.jobs {
            if job.hasMinutes != (job.minutes != nil) { return "\(show(job.name)) has minutes \(job.minutes != nil), hasMinutes \(job.hasMinutes)" }
            if let minutes = job.minutes {
                if minutes != minutes.clipped() { return "\(show(job.name)) has minutes over the limits" }
                if minutes.sections.contains(where: { $0.items.count > Minutes.maxItemsPerSection }) {
                    return "\(show(job.name)) has a minutes section with more than \(Minutes.maxItemsPerSection) items"
                }
            }
        }
        return nil
    }

    /// 確認の確認用: メインの糸を 25 秒止める (KIKIMIMI_MONKEY_STALL_STEP の歩でだけ呼ぶ)
    private static func stallMainThread() {
        Thread.sleep(forTimeInterval: 25)
    }

    /// 結果を書いて終わる (メインスレッドでも、見張りのスレッドからも呼ぶ)
    nonisolated static func finish(_ log: MonkeyLog, _ last: String, code: Int32) -> Never {
        // macOS が確認のあいだに本物の設定へ書いた物を元に戻す (合否・終了コードは変えない)。
        // 戻した鍵の行を先に書き、結果の行を最後にする (道具は、最後の MONKEY の行を読む)
        if let restored = SettingsWriter.putBackAfterSelfTest() {
            for line in SettingsSnapshot.reportLines(restored: restored) { log.line(line) }
        }
        log.line(last)
        try? FileManager.default.removeItem(at: exportFolder)
        LaunchLog.note("monkey self-test finished with code \(code)")
        exit(code)
    }
}

/// 足あとの書き手: 標準出力と、`--report` のファイルに、1 行ごとに書き出す (落ちても、そこまでの行が残る)。
/// メインスレッドと見張りのスレッドの両方から書くので、ロックで守る
final class MonkeyLog: @unchecked Sendable {
    private let lock = NSLock()
    private let file: FileHandle?

    init(reportPath: String?) {
        if let reportPath {
            let path = (reportPath as NSString).expandingTildeInPath
            FileManager.default.createFile(atPath: path, contents: nil)
            file = FileHandle(forWritingAtPath: path)
        } else {
            file = nil
        }
    }

    func line(_ text: String) {
        let data = Data((text + "\n").utf8)
        lock.lock()
        defer { lock.unlock() }
        FileHandle.standardOutput.write(data)
        file?.write(data)
        try? file?.synchronize()
    }
}

/// 止まった時の見張り: メインのキューで 0.25 秒ごとに時刻を置き、別のスレッドが 1 秒ごとに見る。
/// メインスレッドが 20 秒進まない、または 1 つの操作が 60 秒終わらない時は、別のスレッドから知らせて終わる (終了コード 3)
final class MonkeyWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var lastBeat = DispatchTime.now().uptimeNanoseconds
    private var stepStarted: UInt64?
    private var step = 0
    private var trail = ""
    private var beat: DispatchSourceTimer?
    private var check: DispatchSourceTimer?

    static let mainLimit: UInt64 = 20_000_000_000
    static let stepLimit: UInt64 = 60_000_000_000

    /// `--report` の場所 (止まった時の採った物を、その隣に書く)
    private var reportPath: String?

    func start(log: MonkeyLog, reportPath: String?) {
        self.reportPath = reportPath
        let beat = DispatchSource.makeTimerSource(queue: .main)
        beat.schedule(deadline: .now(), repeating: 0.25)
        beat.setEventHandler { [weak self] in self?.touch() }
        beat.resume()
        self.beat = beat
        let check = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
        check.schedule(deadline: .now() + 1, repeating: 1)
        check.setEventHandler { [weak self] in self?.look(log: log) }
        check.resume()
        self.check = check
    }

    private func touch() {
        lock.lock(); defer { lock.unlock() }
        lastBeat = DispatchTime.now().uptimeNanoseconds
    }

    func beginStep(_ number: Int, _ text: String) {
        lock.lock(); defer { lock.unlock() }
        step = number
        trail = text
        stepStarted = DispatchTime.now().uptimeNanoseconds
    }

    /// 歩を終える。歩にかかった秒 (始めから、描き直しが済むまで) を返す
    @discardableResult
    func endStep() -> Double {
        lock.lock(); defer { lock.unlock() }
        let seconds = stepStarted.map { Double(DispatchTime.now().uptimeNanoseconds - $0) / 1e9 } ?? 0
        stepStarted = nil
        return seconds
    }

    private func look(log: MonkeyLog) {
        let now = DispatchTime.now().uptimeNanoseconds
        lock.lock()
        let mainQuiet = now > lastBeat ? now - lastBeat : 0
        let stepTime = stepStarted.map { now > $0 ? now - $0 : 0 } ?? 0
        let where_ = "step \(step): \(trail)"
        lock.unlock()
        if mainQuiet > Self.mainLimit {
            // 終わる前に、メインの糸が何をしていたかを残す (見張りの糸は 1 本なので、ここに 2 度は来ない)
            MonkeyStuckCapture.capture(log: log, reportPath: reportPath)
            MonkeyRun.finish(log, "MONKEY FAILED: stuck at \(where_) (the main thread did not move for \(mainQuiet / 1_000_000_000) s)", code: 3)
        }
        if stepTime > Self.stepLimit {
            MonkeyStuckCapture.capture(log: log, reportPath: reportPath)
            MonkeyRun.finish(log, "MONKEY FAILED: stuck at \(where_) (the step did not finish in \(stepTime / 1_000_000_000) s)", code: 3)
        }
    }
}
