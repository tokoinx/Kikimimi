// すべて置き換えるの確認 (REPLACE CHECK) と絵 32、行の色の印の確認 (MARK CHECK) と絵 33。
// どちらも、ふだんと同じ AppModel の関数を、行数の行の結果 (対訳) で通す。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// すべて置き換える (REPLACE) と、行の色の印 (MARK) を確かめる。出力の行と、失敗したかを返す。
    /// 確かめる間に変えた結果・設定・選び・台帳は、終わりに始める前と同じに戻す
    func editToolsCheck(root: URL, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        let replace = await replaceCheck(screenshots: screenshots)
        let mark = await markCheck(root: root, screenshots: screenshots)
        return (replace.lines + mark.lines, replace.failed || mark.failed)
    }

    // MARK: すべて置き換える

    /// 探す語 (行数の行の結果の英語の行の語) と、置き換える語。
    /// 訳の付いた行の語を選ぶ (確認用の結果では、英語の行ごとに、訳が付くか付かないかが決まっている。
    /// 「caching」の行は、いつも訳つき。「chart」の行には訳が無く、訳が消える事を確かめられなかった)
    private static let replaceFind = "caching"
    private static let replaceWith = "buffering"

    /// (1) 見通しの数が、別の数え方と同じ (2) 置き換えると、思った行だけが変わり、結果への代入は 1 回、メインは目安の内に空く
    /// (3) 変わった行の訳は消え、ほかの訳は残る (4) 元に戻すと、前の結果と同じ (5) ほかの直しの後は、元に戻さない
    /// (6) 学習した直しの組は 1 回だけ覚え、元に戻すと取り消す (台帳は、確かめる間だけ一時のファイル)。
    /// `screenshots` があれば、絵 32 (見通しの出た画面) を撮る
    private func replaceCheck(screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("replace check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("REPLACE: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let job = doneBilingual
        let selectedBefore = model.selectedJob
        guard let before = job.transcript, before.segments.count > 10 else {
            step("the plan has the expected counts", false, "the large result has no rows")
            return finishEditTools("REPLACE", lines, failure)
        }
        defer {
            if job.transcript != before { job.transcript = before }
            model.replaceRequest = nil
            model.replaceUndo[job.id] = nil
            model.select(selectedBefore)
        }
        player.stopLine()
        model.select(job)
        await settle()
        let find = Self.replaceFind, replacement = Self.replaceWith

        // (1) 見通し: 別の数え方 (小文字にして、語の数を数える) と同じ行・数
        let expected = before.segments.compactMap { s -> (id: UUID, count: Int)? in
            let n = s.text.lowercased().components(separatedBy: find).count - 1
            return n > 0 ? (s.id, n) : nil
        }
        let plan = ReplaceAll.plan(segments: before.segments, find: find, replacement: replacement, matchCase: false)
        let exactCase = ReplaceAll.plan(segments: before.segments, find: find.uppercased(), replacement: replacement, matchCase: true)
        let expectedMatches = expected.map(\.count).reduce(0, +)
        step("the plan for a word in the large result has the expected counts",
             !expected.isEmpty && plan.lineCount == expected.count && plan.matchCount == expectedMatches
                && plan.lines.map(\.segmentID) == expected.map(\.id) && plan.skipped.isEmpty && exactCase.isEmpty,
             "\"\(find)\" → \"\(replacement)\" in \(before.segments.count) rows: \(plan.matchCount) places in \(plan.lineCount) lines "
                + "(expected \(expectedMatches) in \(expected.count)), skipped \(plan.skipped.count), "
                + "upper case with match case \(exactCase.lineCount) lines (expected 0)")

        // (2) 置き換える: 結果への代入は 1 回、思った行だけが変わる
        let assignmentsBefore = UILoadHooks.transcriptAssignments
        let rowsBefore = UILoadHooks.rowBodies
        let listsBefore = UILoadHooks.listBodies
        let started = UILoadSelfTest.now()
        let outcome = model.applyReplace(find: find, replacement: replacement, matchCase: false, remember: false, in: job)
        let took = await UILoadSelfTest.untilIdle(since: started)
        await settle()
        let assignments = UILoadHooks.transcriptAssignments - assignmentsBefore
        let replaced = job.transcript ?? before
        let afterByID = Dictionary(plan.lines.map { ($0.segmentID, $0.after) }, uniquingKeysWith: { a, _ in a })
        var changedIDs: [UUID] = []
        var textsOK = replaced.segments.count == before.segments.count
        for (old, new) in zip(before.segments, replaced.segments) {
            if old.text != new.text { changedIDs.append(new.id) }
            if let after = afterByID[old.id] {
                if new.text != after { textsOK = false }
            } else if new.text != old.text {
                textsOK = false
            }
        }
        step("applying changes exactly those lines with one transcript assignment",
             outcome == ReplaceOutcome(matches: expectedMatches, lines: expected.count) && changedIDs == expected.map(\.id)
                && textsOK && assignments == 1 && took <= UILoadSelfTest.Limits.selectMax,
             "replaced \(outcome.map { "\($0.matches) in \($0.lines)" } ?? "nothing"), changed lines \(changedIDs.count) "
                + "(expected \(expected.count)), texts as planned \(textsOK), transcript assignments \(assignments) (expected 1), "
                + "until idle \(String(format: "%.3f", took)) s (limit \(UILoadSelfTest.Limits.selectMax) s), "
                + "row bodies \(UILoadHooks.rowBodies - rowsBefore), list bodies \(UILoadHooks.listBodies - listsBefore)")

        // (3) 変わった行の訳は消え、ほかの行の訳は残る
        let changed = Set(changedIDs)
        var removed = 0, hadTranslation = 0, keptOthers = true
        for (old, new) in zip(before.segments, replaced.segments) {
            if changed.contains(old.id) {
                if old.translation != nil { hadTranslation += 1 }
                if old.translation != nil && new.translation == nil { removed += 1 }
            } else if old.translation != new.translation {
                keptOthers = false
            }
        }
        step("the translations of the changed lines are gone and the others stay",
             hadTranslation > 0 && removed == hadTranslation && keptOthers,
             "changed lines with a translation \(hadTranslation), removed \(removed), other translations kept \(keptOthers)")

        // (4) 元に戻す: 前の結果と同じ。記録は 1 度で無くなる
        let couldUndo = model.canUndoReplace(job)
        let undone = model.undoReplace(in: job)
        await settle()
        step("undo restores the transcript exactly",
             couldUndo && undone && job.transcript == before && !model.canUndoReplace(job),
             "could undo \(couldUndo), undone \(undone), same as before \(job.transcript == before), "
                + "undo still offered \(model.canUndoReplace(job))")

        // (5) 置き換えた後に、ほかの直し (行の色の印) が入ったら、元に戻さない
        _ = model.applyReplace(find: find, replacement: replacement, matchCase: false, remember: false, in: job)
        let marked = model.setMark(.yellow, segments: [before.segments[0].id], in: job)
        let edited = job.transcript
        let offered = model.canUndoReplace(job)
        let refused = !model.undoReplace(in: job)
        step("undo is refused after another edit",
             marked && !offered && refused && job.transcript == edited && model.replaceUndo[job.id] == nil,
             "marked \(marked), undo offered \(offered), refused \(refused), result unchanged \(job.transcript == edited)")
        job.transcript = before
        await settle()

        // (6) 学習した直しの組: 1 回だけ覚え、元に戻すと取り消す
        await replaceLedgerStep(job: job, before: before, step: step)

        step("the result is the same as before the replace steps", job.transcript == before,
             "same \(job.transcript == before)")

        // 絵 32: 見通しの出た「すべて置き換える」の画面
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 32: the replace sheet")
            try? FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
            model.replaceRequest = ReplaceRequest(jobID: job.id, find: find, replacement: replacement)
            await settle()
            await UILoadSelfTest.sleep(0.6)
            await settle()
            if let sheet = window.attachedSheet {
                lines.append(shot("32-replace-sheet", in: sheet, to: screenshots))
            } else {
                lines.append("UI LOAD: screenshot failed 32-replace-sheet.png: the replace sheet is not shown")
            }
            model.replaceRequest = nil
            await settle()
            // 閉じきるまで待つ (次のシートを出せるように)
            await UILoadSelfTest.sleep(0.6)
            await settle()
        }
        return finishEditTools("REPLACE", lines, failure)
    }

    /// 学習した直しの組を覚える置き換えと、その元に戻し。台帳は、確かめる間だけ一時のファイルにし、
    /// 終わりに、始める前と同じ (確認用の起動では、保存先の無い空の台帳) に戻す (本物の台帳のファイルには触らない)
    private func replaceLedgerStep(job: Job, before: Transcript, step: (String, Bool, String) -> Void) async {
        let ledgerBefore = model.ledger
        let wasUsingFile = model.ledgerFileURL
        guard wasUsingFile == nil, model.useLedger else {
            step("a learned pair is recorded once and taken back by undo", false,
                 "ledger file \(wasUsingFile?.path ?? "none") (expected none), use learned corrections \(model.useLedger)")
            return
        }
        let ledgerURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-ui-load-replace-ledger-\(UUID().uuidString).json")
        model.useLedgerFile(at: ledgerURL)
        defer {
            model.useLedgerFile(at: wasUsingFile)
            try? FileManager.default.removeItem(at: ledgerURL)
        }
        let find = Self.replaceFind, replacement = Self.replaceWith
        func accepted() -> (memory: Int, saved: Int) {
            let find = { (ledger: CorrectionLedger) in
                ledger.corrections.first { $0.wrong == Self.replaceFind && $0.right == Self.replaceWith }?.accepted ?? 0
            }
            return (find(model.ledger), find(CorrectionLedger.load(from: ledgerURL)))
        }
        let outcome = model.applyReplace(find: find, replacement: replacement, matchCase: false, remember: true, in: job)
        let once = accepted()
        let pair = AuditChange.Pair(wrong: find, right: replacement)
        let carriers = job.transcript?.lineEdits?.filter { $0.learned == pair }.count ?? 0
        let undone = model.undoReplace(in: job)
        let after = accepted()
        step("a learned pair is recorded once and taken back by undo",
             outcome != nil && once == (1, 1) && carriers == 1 && model.ledger.corrections.count == 1
                && undone && after == (0, 0) && job.transcript == before,
             "replaced \(outcome.map { "\($0.lines) lines" } ?? "nothing"), applied \(once.memory) (saved \(once.saved)), "
                + "lines carrying the pair \(carriers) (expected 1, 1, 1); after undo \(after.memory) (saved \(after.saved)) "
                + "(expected 0), result back \(job.transcript == before)")
        model.useLedgerFile(at: wasUsingFile)
        step("the ledger is the same as before the learning step",
             model.ledger == ledgerBefore && model.ledgerFileURL == wasUsingFile,
             "ledger same \(model.ledger == ledgerBefore)")
    }

    // MARK: 行の色の印

    /// (1) 行数の行の結果の 1 行に印を付けると、その行に印が出て、メインは目安の内に空く
    /// (2) 「ハイライトした行だけを出す」で、印の在る行だけが出て、切ると全部の行に戻る
    /// (3) 印は保存され、ライブラリを読み直すと戻る (4) ハイライトの書き出しに印の在る行が在る。
    /// `screenshots` があれば、絵 33 (3 つの行に違う色の印) を撮る
    private func markCheck(root: URL, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("mark check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("MARK: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let job = doneBilingual
        let selectedBefore = model.selectedJob
        guard let before = job.transcript, before.segments.count > 10 else {
            step("marking a row shows the mark", false, "the large result has no rows")
            return finishEditTools("MARK", lines, failure)
        }
        defer {
            model.showMarkedOnly = false
            if job.transcript != before { job.transcript = before }
            model.select(selectedBefore)
        }
        player.stopLine()
        model.select(job)
        await settle()
        let segments = before.segments
        _ = await scroll(to: segments.first?.id, .top, for: "mark check")
        func row(_ id: UUID, markedOnly: Bool = false) -> [TranscriptListItem] {
            guard let t = job.transcript else { return [] }
            return TranscriptRowCache().items(of: t, job: job.id, done: true, bilingual: true, query: "",
                                              target: model.translationTarget(for: t), markedOnly: markedOnly)
                .filter { markedOnly || $0.id == id }
        }

        // (1) 2 行目に印を付ける
        let first = segments[1]
        let rowsBefore = UILoadHooks.rowBodies
        let listsBefore = UILoadHooks.listBodies
        let started = UILoadSelfTest.now()
        let marked = model.setMark(.yellow, segments: [first.id], in: job)
        let took = await UILoadSelfTest.untilIdle(since: started)
        await settle()
        let item = row(first.id).first
        step("marking a row of the large result shows the mark",
             marked && item?.mark == .yellow && UILoadHooks.shownRows.contains(first.id)
                && took <= UILoadSelfTest.Limits.selectMax,
             "marked \(marked), row mark \(item?.mark?.rawValue ?? "none") (expected yellow), row shown "
                + "\(UILoadHooks.shownRows.contains(first.id)), until idle \(String(format: "%.3f", took)) s "
                + "(limit \(UILoadSelfTest.Limits.selectMax) s), row bodies \(UILoadHooks.rowBodies - rowsBefore), "
                + "list bodies \(UILoadHooks.listBodies - listsBefore)")

        // (2) 3 行に違う色 → 「ハイライトした行だけを出す」で 3 行だけ、切ると全部
        let second = segments[2], third = segments[4]
        model.setMark(.green, segments: [second.id], in: job)
        model.setMark(.blue, segments: [third.id], in: job)
        await settle()
        let markedIDs = [first.id, second.id, third.id]
        let onStarted = UILoadSelfTest.now()
        model.showMarkedOnly = true
        let onTook = await UILoadSelfTest.untilIdle(since: onStarted)
        await settle()
        let onlyItems = row(first.id, markedOnly: true).map(\.id)
        let shownOn = UILoadHooks.shownRows
        step("“Show only highlighted lines” shows exactly the marked rows",
             onlyItems == markedIDs && shownOn == Set(markedIDs) && onTook <= UILoadSelfTest.Limits.selectMax,
             "rows \(onlyItems.count) (expected 3, the marked ones \(onlyItems == markedIDs)), rows shown \(shownOn.count) "
                + "(the marked ones \(shownOn == Set(markedIDs))), until idle \(String(format: "%.3f", onTook)) s")
        model.showMarkedOnly = false
        await settle()
        let shownOff = UILoadHooks.shownRows
        let allItems = TranscriptRowCache().items(of: job.transcript ?? before, job: job.id, done: true, bilingual: true,
                                                  query: "", target: model.translationTarget(for: before)).count
        step("turning it off brings all rows back",
             shownOff.contains(segments[0].id) && shownOff.count > 3 && allItems == segments.count,
             "rows shown \(shownOff.count), first row shown \(shownOff.contains(segments[0].id)), rows \(allItems) "
                + "(expected \(segments.count))")

        // (3) 保存され、読み直すと戻る
        model.flushLibrary()
        let saved = LibraryStore(root: root).load(id: job.id)?.transcript.marks
        step("the marks are saved with the result", saved != nil && saved == job.transcript?.marks,
             "read back \(saved?.count ?? 0) marks (expected 3)")
        await markReloadStep(job: job, root: root, step: step)

        // (4) ハイライトの書き出し: 色が 3 つなので、色ごとの見出しの下に 1 行ずつ
        let markdown = model.highlightsMarkdown(of: job) ?? ""
        let listed = markdown.split(separator: "\n").filter { $0.hasPrefix("- [") }.count
        let headings = markdown.split(separator: "\n").filter { $0.hasPrefix("## ") }.count
        let hasTexts = [first, second, third].allSatisfy { markdown.contains($0.text) }
        step("the highlights Markdown has the marked lines",
             listed == 3 && headings == 3 && hasTexts && markdown.hasPrefix("# \(job.name)\n"),
             "lines \(listed) (expected 3), headings \(headings) (expected 3), texts \(hasTexts), \(markdown.count) characters")

        // 絵 33: 3 つの行に違う色の印 (ふつうの大きさのウインドウ)
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 33: three highlighted rows")
            try? FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
            _ = await scroll(to: segments.first?.id, .top, for: "33")
            await settle()
            lines.append(shot("33-highlights", in: window, to: screenshots))
        }

        // 印を外す (外す道も通す) → 結果は前と同じ
        let removed = model.setMark(nil, segments: markedIDs, in: job)
        await settle()
        step("removing the marks gives back the result", removed && job.transcript == before && job.transcript?.marks == nil,
             "removed \(removed), same as before \(job.transcript == before)")
        return finishEditTools("MARK", lines, failure)
    }

    /// 印の在る結果の写し (別の ID) を一時のライブラリに置き、ふだんの読み込みの道 (`loadLibrary`) で読むと、印が戻る。
    /// 終わりに、読んだ写しを一覧から外し、保存先を元のライブラリに戻す
    private func markReloadStep(job: Job, root: URL, step: (String, Bool, String) -> Void) async {
        let fm = FileManager.default
        let other = root.deletingLastPathComponent()
            .appendingPathComponent("kikimimi-ui-load-mark-library-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: other) }
        guard var copy = model.snapshot(of: job) else {
            step("the marks come back when the library is read again", false, "no snapshot")
            return
        }
        let copyID = UUID()
        copy.id = copyID
        copy.title = "印の読み直しの確認 (確認用)"
        let written = (try? LibraryStore(root: other).save(copy)) != nil
        model.useLibrary(at: other)
        model.loadLibrary()
        let end = Date().addingTimeInterval(10)
        while !model.jobs.contains(where: { $0.id == copyID }), Date() < end {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let restored = model.jobs.first { $0.id == copyID }
        let marks = restored?.transcript?.validMarks
        step("the marks come back when the library is read again",
             written && marks != nil && marks == job.transcript?.validMarks && marks?.count == 3,
             "written \(written), job \(restored == nil ? "missing" : "listed"), marks \(marks?.count ?? 0) (expected 3)")
        if let restored {
            restored.onChange = nil
            model.jobs.removeAll { $0 === restored }
            if model.selectedJobID == copyID { model.select(job) }
        }
        model.useLibrary(at: root)
    }

    private func finishEditTools(_ name: String, _ lines: [String], _ failure: String?) -> (lines: [String], failed: Bool) {
        (lines + [failure.map { "\(name) CHECK FAILED: \($0)" } ?? "\(name) CHECK OK"], failure != nil)
    }
}
