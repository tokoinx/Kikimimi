// 保存した結果の整理の確認 (ORGANIZE CHECK) と、絵 34 (フォルダとタグの在る左の一覧)・絵 35 (名前を変える画面)。
// ふだんと同じ AppModel の関数 (rename・setFolder・setTags・toggleTag・setLibraryTagFilter) を、確認用の結果で通す。
// 終わりに、名前・フォルダ・タグ・絞り込み・閉じたフォルダ・選びを、始める前と同じに戻す (後の確認が、同じ一覧を見るように)

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 一覧の結果 1 つの、整理に関わる所 (始める前と比べる)
    private struct OrganizeState: Equatable {
        let id: UUID
        let name: String
        let folder: String?
        let tags: [String]
    }

    /// 名前を変える・フォルダ・タグ・タグで絞るを確かめる。出力の行と、失敗したかを返す
    func organizeCheck(root: URL, screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("organize check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("ORGANIZE: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        func state() -> [OrganizeState] {
            model.jobs.map { OrganizeState(id: $0.id, name: $0.name, folder: $0.folder, tags: $0.tags) }
        }
        let before = state()
        let selectedBefore = model.selectedJob
        let filterBefore = model.libraryTagFilter
        let collapsedBefore = model.collapsedLibraryFolders
        let plain = donePlain, bilingual = doneBilingual
        let plainName = plain.name
        // 終わりに、必ず元に戻す (途中で失敗しても)
        defer {
            model.nameRequest = nil
            model.setLibraryTagFilter(nil)
            for saved in before {
                guard let job = model.jobs.first(where: { $0.id == saved.id }) else { continue }
                if job.name != saved.name { job.name = saved.name }
                if job.folder != saved.folder { job.folder = saved.folder }
                if job.tags != saved.tags { job.tags = saved.tags }
            }
            model.libraryTagFilter = filterBefore
            model.collapsedLibraryFolders = collapsedBefore
            model.select(selectedBefore)
        }
        guard before.allSatisfy({ $0.folder == nil && $0.tags.isEmpty }), plain.inLibrary, bilingual.inLibrary,
              let window = MainWindow.all().first(where: { $0.isVisible }) else {
            step("the results start without folders and tags", false,
                 "folders or tags before the check \(before.filter { $0.folder != nil || !$0.tags.isEmpty }.count), "
                    + "saved \(plain.inLibrary) \(bilingual.inLibrary), window \(MainWindow.all().contains { $0.isVisible })")
            return finishOrganize(lines, failure)
        }
        player.stopLine()
        model.select(plain)
        await settle()

        // (1) 名前を変える: 行・結果の画面の題 (窓の題) が変わり、保存される (ファイルから読み直す)
        let newName = "  Renamed\nresult\t(check) "
        let expectedName = "Renamed result (check)"
        let renamed = model.rename(plain, to: newName)
        await settle()
        model.flushLibrary()
        let onDisk = LibraryStore(root: root).load(id: plain.id)?.title
        step("rename changes the row and the title and is saved",
             renamed && plain.name == expectedName && window.title == expectedName && onDisk == expectedName,
             "renamed \(renamed), name \"\(plain.name)\", window title \"\(window.title)\", saved \"\(onDisk ?? "nothing")\"")

        // (2) 空になる名前は断り、長すぎる名前は上限で切る
        let refused = !model.rename(plain, to: " \n\u{200B}\u{202E} ")
        let unchanged = plain.name == expectedName
        let long = String(repeating: "長", count: 300)
        let cut = model.rename(plain, to: long)
        step("an empty name is refused and a long name is cut",
             refused && unchanged && cut && plain.name == String(repeating: "長", count: LibraryLabels.maxTitleLength),
             "refused \(refused), unchanged \(unchanged), long name \(cut ? "taken" : "refused") with \(plain.name.count) characters "
                + "(limit \(LibraryLabels.maxTitleLength))")
        model.rename(plain, to: plainName)

        // (3) 2 つの結果を 2 つのフォルダに入れる: まとまりの順 (フォルダの無い結果が先、フォルダは名前の順)、結果の数は同じ
        let countBefore = model.jobs.count
        let rowsBefore = Self.sidebarTable(in: window)?.numberOfRows
        model.setFolder("授業", for: bilingual)
        model.setFolder(" 会議 ", for: plain)
        await settle()
        let groups = model.libraryGroups
        let loose = model.jobs.map(\.id).filter { $0 != bilingual.id && $0 != plain.id }
        var expected: [LibraryLabels.Group] = loose.isEmpty ? [] : [LibraryLabels.Group(folder: nil, ids: loose)]
        expected += [LibraryLabels.Group(folder: "会議", ids: [plain.id]), LibraryLabels.Group(folder: "授業", ids: [bilingual.id])]
            .sorted { LibraryLabels.ordered($0.folder ?? "", $1.folder ?? "") }
        let rowsWithFolders = Self.sidebarTable(in: window)?.numberOfRows
        step("two results in two folders give the expected groups",
             groups == expected && model.jobs.count == countBefore && groups.flatMap(\.ids).count == countBefore,
             "groups \(groups.map { "\($0.folder ?? "(none)") \($0.ids.count)" }.joined(separator: ", ")), "
                + "results \(model.jobs.count) (before \(countBefore)), sidebar rows \(rowsBefore.map(String.init) ?? "?") → "
                + "\(rowsWithFolders.map(String.init) ?? "?")")

        // (4) フォルダの中の結果を選ぶ: 結果の画面がその結果を出し、メインは目安の内に空く
        model.select(bilingual)
        await settle()
        let started = UILoadSelfTest.now()
        model.select(plain)
        let took = await UILoadSelfTest.untilIdle(since: started)
        await settle()
        let firstRow = plain.transcript?.segments.first?.id
        let table = Self.sidebarTable(in: window)
        let tableSelected = table?.selectedRowIndexes.count ?? 0
        step("selecting a result inside a folder shows it",
             model.selectedJobID == plain.id && firstRow.map { UILoadHooks.shownRows.contains($0) } == true
                && window.title == plain.name && took <= UILoadSelfTest.Limits.selectMax && tableSelected == 1,
             "selected \(model.selectedJobID == plain.id), its first row shown "
                + "\(firstRow.map { UILoadHooks.shownRows.contains($0) } ?? false), window title \"\(window.title)\", "
                + "until idle \(String(format: "%.3f", took)) s (limit \(UILoadSelfTest.Limits.selectMax) s), "
                + "sidebar \(table.map { String(describing: type(of: $0)) } ?? "no table") with \(tableSelected) selected row(s)")

        // (5) フォルダを閉じて開く (閉じた段の行は一覧から消え、開くと戻る。選びは、そのまま)
        model.collapsedLibraryFolders.insert("授業")
        await settle()
        let rowsClosed = Self.sidebarTable(in: window)?.numberOfRows
        model.collapsedLibraryFolders.remove("授業")
        await settle()
        let rowsOpened = Self.sidebarTable(in: window)?.numberOfRows
        step("closing and opening a folder", rowsClosed != nil && rowsClosed == (rowsOpened ?? 0) - 1
                && model.selectedJobID == plain.id,
             "sidebar rows closed \(rowsClosed.map(String.init) ?? "?"), opened \(rowsOpened.map(String.init) ?? "?"), "
                + "selection kept \(model.selectedJobID == plain.id)")

        // (6) タグ: 整えて、重なりを除き、並べて保存する (ファイルから読み直す)
        model.setTags(["#English", "復習", "english", "  "], for: bilingual)
        model.toggleTag("#会議", for: plain)
        await settle()
        model.flushLibrary()
        let store = LibraryStore(root: root)
        let savedBilingual = store.load(id: bilingual.id)
        let savedPlain = store.load(id: plain.id)
        step("tags are saved and read back sorted without duplicates",
             bilingual.tags == ["English", "復習"] && plain.tags == ["会議"] && savedBilingual?.tags == ["English", "復習"]
                && savedPlain?.tags == ["会議"] && savedBilingual?.folder == "授業" && savedPlain?.folder == "会議",
             "tags \(bilingual.tags) and \(plain.tags), saved \(savedBilingual?.tags ?? []) and \(savedPlain?.tags ?? []), "
                + "saved folders \(savedBilingual?.folder ?? "none") and \(savedPlain?.folder ?? "none")")

        // (7) タグで絞る: そのタグの結果だけ。選んでいる結果が隠れても、選びはそのまま。外すと全部に戻る
        let filterStarted = UILoadSelfTest.now()
        model.setLibraryTagFilter("english")
        let filterTook = await UILoadSelfTest.untilIdle(since: filterStarted)
        await settle()
        let filtered = model.libraryGroups
        let rowsFiltered = Self.sidebarTable(in: window)?.numberOfRows
        let keptSelection = model.selectedJobID == plain.id
        model.setLibraryTagFilter(nil)
        await settle()
        let all = model.libraryGroups.flatMap(\.ids)
        step("the tag filter shows exactly the tagged results and clearing it brings all back",
             model.libraryTags == ["English", "会議", "復習"].sorted(by: LibraryLabels.ordered)
                && filtered == [LibraryLabels.Group(folder: "授業", ids: [bilingual.id])] && keptSelection
                && Set(all) == Set(model.jobs.map(\.id)) && all.count == model.jobs.count,
             "filter #English: groups \(filtered.map { "\($0.folder ?? "(none)") \($0.ids.count)" }.joined(separator: ", ")), "
                + "sidebar rows \(rowsFiltered.map(String.init) ?? "?"), until idle \(String(format: "%.3f", filterTook)) s, "
                + "selection kept \(keptSelection); cleared: \(all.count) results (expected \(model.jobs.count))")

        // (8) 絞っているタグを、最後の結果から外すと、絞るのをやめる
        model.setLibraryTagFilter("会議")
        model.toggleTag("会議", for: plain)
        let cleared = model.libraryTagFilter == nil
        model.toggleTag("会議", for: plain)
        step("removing the filtered tag from its last result stops the filter", cleared && plain.tags == ["会議"],
             "filter cleared \(cleared), tag back \(plain.tags == ["会議"])")

        // (9) フォルダの最後の結果を出すと、そのまとまりが無くなる
        model.setFolder(nil, for: plain)
        let withoutMeeting = model.libraryGroups
        step("removing the last result from a folder removes the group",
             !withoutMeeting.contains { $0.folder == "会議" } && withoutMeeting.first?.ids.contains(plain.id) == true
                && withoutMeeting.flatMap(\.ids).count == model.jobs.count,
             "groups \(withoutMeeting.map { "\($0.folder ?? "(none)") \($0.ids.count)" }.joined(separator: ", "))")
        model.setFolder("会議", for: plain)
        await settle()

        // (10) ライブラリを読み直しても、名前・フォルダ・タグが残る
        await organizeReloadStep(job: bilingual, root: root, step: step)

        // 絵 34: 2 つのフォルダの段・タグの付いた行・タグで絞るボタン
        if let screenshots {
            Self.live("scene 34: folders and tags")
            try? FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
            model.select(bilingual)
            await settle()
            _ = await scroll(to: bilingual.transcript?.segments.first?.id, .top, for: "34")
            await settle()
            lines.append(shot("34-folders-tags", in: window, to: screenshots))
            // 絵 35: 名前を変える画面
            Self.live("scene 35: the rename sheet")
            model.nameRequest = NameRequest(kind: .rename, jobID: plain.id)
            await settle()
            await UILoadSelfTest.sleep(0.6)
            await settle()
            if let sheet = window.attachedSheet {
                lines.append(shot("35-rename-sheet", in: sheet, to: screenshots))
            } else {
                lines.append("UI LOAD: screenshot failed 35-rename-sheet.png: the name sheet is not shown")
            }
            model.nameRequest = nil
            await settle()
            await UILoadSelfTest.sleep(0.6)
            await settle()
        }

        // 元に戻す (defer と同じ。ここで戻して、戻った事を見る)
        model.setLibraryTagFilter(nil)
        for saved in before {
            guard let job = model.jobs.first(where: { $0.id == saved.id }) else { continue }
            model.rename(job, to: saved.name)
            if job.name != saved.name { job.name = saved.name }
            model.setFolder(saved.folder, for: job)
            model.setTags(saved.tags, for: job)
        }
        model.collapsedLibraryFolders = collapsedBefore
        model.select(selectedBefore)
        await settle()
        model.flushLibrary()
        let after = state()
        let savedBack = [plain, bilingual].allSatisfy { job in
            let saved = LibraryStore(root: root).load(id: job.id)
            return saved?.title == job.name && saved?.folder == nil && saved?.tags == nil
        }
        let rowsAfter = Self.sidebarTable(in: window)?.numberOfRows
        step("everything the check changed is put back",
             after == before && model.libraryGroups == [LibraryLabels.Group(folder: nil, ids: before.map(\.id))]
                && model.libraryTagFilter == filterBefore && savedBack && rowsAfter == rowsBefore,
             "names, folders, tags and order the same \(after == before), saved files back \(savedBack), "
                + "sidebar rows \(rowsAfter.map(String.init) ?? "?") (before \(rowsBefore.map(String.init) ?? "?"))")
        return finishOrganize(lines, failure)
    }

    /// 名前・フォルダ・タグの在る結果の写し (別の ID) を一時のライブラリに置き、ふだんの読み込みの道 (`loadLibrary`) で読むと、
    /// 名前・フォルダ・タグが戻る。終わりに、読んだ写しを一覧から外し、保存先を元のライブラリに戻す
    private func organizeReloadStep(job: Job, root: URL, step: (String, Bool, String) -> Void) async {
        let fm = FileManager.default
        let other = root.deletingLastPathComponent()
            .appendingPathComponent("kikimimi-ui-load-organize-library-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: other) }
        guard var copy = model.snapshot(of: job) else {
            step("names, folders and tags come back when the library is read again", false, "no snapshot")
            return
        }
        let copyID = UUID()
        copy.id = copyID
        copy.title = "整理の読み直しの確認 (確認用)"
        let written = (try? LibraryStore(root: other).save(copy)) != nil
        model.useLibrary(at: other)
        model.loadLibrary()
        let end = Date().addingTimeInterval(10)
        while !model.jobs.contains(where: { $0.id == copyID }), Date() < end {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let restored = model.jobs.first { $0.id == copyID }
        step("names, folders and tags come back when the library is read again",
             written && restored?.name == copy.title && restored?.folder == job.folder && restored?.tags == job.tags
                && restored?.folder != nil && restored?.tags.isEmpty == false,
             "written \(written), job \(restored == nil ? "missing" : "listed"), name \(restored?.name == copy.title), "
                + "folder \(restored?.folder ?? "none"), tags \(restored?.tags ?? [])")
        if let restored {
            restored.onChange = nil
            model.jobs.removeAll { $0 === restored }
            if model.selectedJobID == copyID { model.select(job) }
        }
        model.useLibrary(at: root)
    }

    /// 左の結果の一覧の表 (SwiftUI の List が作る NSTableView。窓の中の初めの物)
    static func sidebarTable(in window: NSWindow) -> NSTableView? {
        guard let content = window.contentView else { return nil }
        return SelfTestUI.descendants(of: content).lazy.compactMap { $0 as? NSTableView }.first
    }

    private func finishOrganize(_ lines: [String], _ failure: String?) -> (lines: [String], failed: Bool) {
        (lines + [failure.map { "ORGANIZE CHECK FAILED: \($0)" } ?? "ORGANIZE CHECK OK"], failure != nil)
    }
}
