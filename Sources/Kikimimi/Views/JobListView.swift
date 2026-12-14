import AppKit
import KikimimiCore
import SwiftUI

struct JobListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            // 検索語が在る間は、結果の一覧の代わりに、横断検索の当たりの一覧を出す (消すと戻る。選んでいた結果は、選ばれたまま)
            if model.isShowingLibrarySearch {
                LibrarySearchList()
            } else {
                jobList
            }
        }
        // 上に、ライブラリ全部の結果を探す欄
        .safeAreaInset(edge: .top) {
            LibrarySearchField()
        }
        // 結果が在る時も、落として読み込める事が分かるように、一覧の下に案内を出す
        .safeAreaInset(edge: .bottom) {
            Label(L("You can also drop audio or video files here"), systemImage: "arrow.down.doc")
                .font(.caption)
                .foregroundStyle(.secondary)
                // 行の上限は要る。上限が無いと、macOS が左の列のいちばん小さい高さを (とても狭い幅で) 尋ねた時に、
                // この案内が 1 字ずつ折れた高さを答え、左の列が窓より高くなる
                // (2026-12-14 に測った値: 左の列が求める高さが、日本語 506 pt・ドイツ語 806 pt。窓 1200x800 で、下へ 6 pt 出た)。
                // 3 行にした訳: 13 の言語で、幅 174 pt ほどで 2 行。それに 1 行のゆとりを足した (140 pt まで狭めても 3 行で収まる)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
        .navigationTitle(L("Kikimimi"))
        // ゴミ箱に入れるかを確かめる画面 (右クリック・ツールバー・メニュー・Delete キー)
        .sheet(isPresented: Binding(
            get: { model.pendingDeleteJobID != nil },
            set: { if !$0 { model.pendingDeleteJobID = nil } }
        )) {
            if let job = model.jobs.first(where: { $0.id == model.pendingDeleteJobID }) {
                DeleteConfirmSheet(job: job)
                    .environment(model)
                    // 画面の言語を変えたら作り直す
                    .id(model.uiLanguage)
            }
        }
        // 名前を入れる画面 (右クリックの「名前を変える…」「新しいフォルダ…」「新しいタグ…」)
        .sheet(isPresented: Binding(
            get: { model.nameRequest != nil },
            set: { if !$0 { model.nameRequest = nil } }
        )) {
            if let request = model.nameRequest, let job = model.jobs.first(where: { $0.id == request.jobID }) {
                NameSheet(job: job, request: request)
                    .environment(model)
                    .id(model.uiLanguage)
            }
        }
    }

    /// 結果の一覧。フォルダに入っていない結果を先に (見出しなし)、次にフォルダごとの開け閉めできる段。
    /// どの結果もフォルダに入っていなければ、段は無く、前と同じ見た目になる。タグで絞っていれば、その結果だけ
    private var jobList: some View {
        let groups = model.libraryGroups
        let byID = Dictionary(model.jobs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let loose = groups.first { $0.folder == nil }
        let folders = groups.filter { $0.folder != nil }
        return List(selection: Binding(
            get: { model.selectedJobID },
            set: { id in model.select(model.jobs.first { $0.id == id }) }
        )) {
            if let loose {
                rows(loose.ids, byID)
            }
            ForEach(folders) { group in
                let folder = group.folder ?? ""
                Section(isExpanded: expanded(folder)) {
                    rows(group.ids, byID)
                } header: {
                    Text(folder)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        // 一覧での delete キーは、PlaybackKeys (KikimimiApp.swift) が受ける
        .listStyle(.sidebar)
        // 空の時の文は、一覧の行にしない。行にすると、最後の 1 つを消した後、
        // 一覧がその行を「選んだ行」として青く塗る (2026-11-26 に画面で見た)。
        // 上の検索の欄と重ならないように、safeAreaInset の内側 (この一覧の重ね) に置く (重ねは、狭めた安全な範囲の中に出る)
        .overlay(alignment: .topLeading) {
            if model.jobs.isEmpty {
                Text(L("Nothing here yet"))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .allowsHitTesting(false)
            }
        }
    }

    /// まとまりの行 (一覧の順)。選ぶ印 (tag) は、行ごとに結果の id
    private func rows(_ ids: [UUID], _ byID: [UUID: Job]) -> some View {
        ForEach(ids, id: \.self) { id in
            if let job = byID[id] {
                JobListRow(job: job)
                    .tag(job.id)
            }
        }
    }

    /// フォルダの段が開いているか (閉じた段だけを覚える。保存しない)
    private func expanded(_ folder: String) -> Binding<Bool> {
        Binding(
            get: { !model.collapsedLibraryFolders.contains(folder) },
            set: { open in
                if open {
                    model.collapsedLibraryFolders.remove(folder)
                } else {
                    model.collapsedLibraryFolders.insert(folder)
                }
            }
        )
    }
}

/// 一覧の 1 行と、その右クリックのメニュー
private struct JobListRow: View {
    @Environment(AppModel.self) private var model
    let job: Job

    var body: some View {
        JobRow(job: job)
            .contextMenu {
                if job.isActive || job.isPostActive {
                    Button(L("Cancel task")) { model.cancel(job) }
                }
                if let url = job.url {
                    Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                if model.canOrganize(job) {
                    Divider()
                    OrganizeMenuItems(job: job)
                    Divider()
                }
                // どの結果も (保存していない・作業中の結果も)、確かめの画面を通す
                Button(L("Move to Trash…"), role: .destructive) {
                    model.requestDelete(job)
                }
                .disabled(model.isRecording)
            }
    }
}

/// 右クリックの「名前を変える…」「フォルダに入れる ▸」「タグ ▸」
private struct OrganizeMenuItems: View {
    @Environment(AppModel.self) private var model
    let job: Job

    var body: some View {
        Button(L("Rename…")) {
            model.nameRequest = NameRequest(kind: .rename, jobID: job.id)
        }
        Menu(L("Move to Folder")) {
            let folders = model.libraryFolders
            ForEach(folders, id: \.self) { folder in
                Toggle(folder, isOn: Binding(
                    get: { job.folder == folder },
                    set: { _ in model.setFolder(folder, for: job) }
                ))
            }
            if !folders.isEmpty { Divider() }
            Button(L("New Folder…")) {
                model.nameRequest = NameRequest(kind: .newFolder, jobID: job.id)
            }
            if job.folder != nil {
                Button(L("Remove from Folder")) { model.setFolder(nil, for: job) }
            }
        }
        Menu(L("Tags")) {
            let tags = model.libraryTags
            ForEach(tags, id: \.self) { tag in
                Toggle("#" + tag, isOn: Binding(
                    get: { job.tags.contains { LibraryLabels.key($0) == LibraryLabels.key(tag) } },
                    set: { _ in model.toggleTag(tag, for: job) }
                ))
            }
            if !tags.isEmpty { Divider() }
            Button(L("New Tag…")) {
                model.nameRequest = NameRequest(kind: .newTag, jobID: job.id)
            }
            .disabled(job.tags.count >= LibraryLabels.maxTags)
        }
    }
}

/// 検索の欄の横の、タグで一覧を絞るメニュー (タグが 1 つでも在る時だけ出す)。絞っている時は、印を塗りつぶす
private struct TagFilterMenu: View {
    @Environment(AppModel.self) private var model
    let tags: [String]

    var body: some View {
        let filter = model.libraryTagFilter
        Menu {
            Toggle(L("All results"), isOn: Binding(
                get: { filter == nil },
                set: { _ in model.setLibraryTagFilter(nil) }
            ))
            Divider()
            ForEach(tags, id: \.self) { tag in
                Toggle("#" + tag, isOn: Binding(
                    get: { filter.map(LibraryLabels.key) == LibraryLabels.key(tag) },
                    set: { _ in model.setLibraryTagFilter(tag) }
                ))
            }
        } label: {
            Image(systemName: filter == nil ? "tag" : "tag.fill")
                .foregroundStyle(filter == nil ? Color.secondary : Color.accentColor)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(filter.map { L("Showing only results tagged #%@", $0) } ?? L("Show only the results with a tag"))
        .accessibilityLabel(L("Filter by tag"))
    }
}

/// 左の列の上の、ライブラリ全部の結果を探す欄 (虫めがねの印・消すボタン)
private struct LibrarySearchField: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let tags = model.libraryTags
        HStack(spacing: 6) {
            field
            if !tags.isEmpty {
                TagFilterMenu(tags: tags)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 4)
    }

    /// 探す欄 (虫めがねの印・字の欄・消すボタン)
    private var field: some View {
        @Bindable var model = model
        return HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(L("Search all results"), text: $model.librarySearchText)
                .textFieldStyle(.plain)
            if !model.librarySearchText.isEmpty {
                Button {
                    model.librarySearchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L("Clear the search"))
                .accessibilityLabel(L("Clear the search"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
    }
}

/// 横断検索の当たりの一覧: 結果ごとの見出し (結果の名前と、当たりの数) と、当たりの行 (時刻と、切り出した文)。
/// 見出しを押すと、その結果を選ぶ。当たりの行を押すと、その結果を選び、その行へ跳ぶ (一覧は出したまま)
private struct LibrarySearchList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let results = model.librarySearchResults
        let query = model.librarySearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        // 探し終えた語の答えか (打っている途中は、前の語の当たりを出したままにする)
        let searched = model.librarySearchQuery == query
        List {
            if searched && results.isEmpty {
                Text(L("No results match “%@”", query))
                    .foregroundStyle(.secondary)
            }
            ForEach(results) { result in
                Section {
                    ForEach(result.hits) { hit in
                        Button {
                            model.openLibrarySearchHit(jobID: result.id, hit: hit)
                        } label: {
                            LibrarySearchHitRow(hit: hit)
                        }
                        .buttonStyle(.plain)
                    }
                    if result.hidden > 0 {
                        Text(LPlural(result.hidden, one: "and %d more", other: "and %d more"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Button {
                        model.openLibrarySearchResult(jobID: result.id)
                    } label: {
                        HStack(spacing: 6) {
                            Text(result.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            Text(LPlural(result.total, one: "%d match", other: "%d matches"))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.sidebar)
    }
}

/// 当たりの行: 時刻 (mm:ss) と、切り出した文 (当たった所に、結果の中の検索と同じ色)
private struct LibrarySearchHitRow: View {
    let hit: LibrarySearch.Hit

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(TimeFormat.short(hit.start))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(marked)
                .font(.callout)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    /// 当たった所に色を付けた文
    private var marked: AttributedString {
        var text = AttributedString(hit.snippet)
        let characters = text.characters
        guard hit.matchOffset >= 0, hit.matchLength > 0, hit.matchOffset + hit.matchLength <= characters.count else {
            return text
        }
        let from = characters.index(characters.startIndex, offsetBy: hit.matchOffset)
        let to = characters.index(from, offsetBy: hit.matchLength)
        text[from..<to].backgroundColor = SearchHighlight.color
        return text
    }
}

struct JobRow: View {
    @Environment(AppModel.self) private var model
    let job: Job

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(iconColor)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(job.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        // 短い語 (一時停止) の時だけ、マウスを乗せると長い文を出す (行の下は、進み具合の棒と並んで狭いため)
                        .modifier(StatusHelp(text: pausedForChat ? L("Paused while the chat answers") : nil))
                    // 狭い時は、状態の文とタグを、どちらも終わりを切って並べる (どちらかを先に全部切ると、
                    // 対訳とメモの在る結果で、タグが「…」だけになった。2026-12-03 に絵 34 で見た)
                    // タグ (在る時だけ。同じ 1 行の中に、終わりを切って出す。無い結果の行の高さは変わらない)
                    if !job.tags.isEmpty {
                        Text(job.tags.map { "#" + $0 }.joined(separator: " "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if job.status == .running {
                        ProgressView(value: job.progress)
                            .controlSize(.mini)
                    } else if case .running(_, _, let progress?) = job.postState {
                        ProgressView(value: progress)
                            .controlSize(.mini)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var icon: String {
        switch job.status {
        case .queued: return "clock"
        case .running: return "waveform"
        case .done:
            if let task = job.postState.task { return PostProcessBar.symbol(for: task) }
            return job.isRecording ? "mic.fill" : "doc.text"
        case .failed: return "exclamationmark.triangle.fill"
        case .cancelled: return "xmark.circle"
        }
    }

    private var iconColor: Color {
        switch job.status {
        case .queued, .cancelled: return .secondary
        case .running: return .accentColor
        case .done: return .green
        case .failed: return .orange
        }
    }

    /// 後の仕事が、チャットが LLM で答えている間、止まっている (チャットの段階は、後の仕事が進んでいる行だけが読む)
    private var pausedForChat: Bool {
        guard job.status == .done, case .running = job.postState else { return false }
        return ChatPause.replacesProgress(chatPhase: model.chat.phase, postTaskRunning: true)
    }

    private var statusText: String {
        switch job.status {
        case .queued: return L("Waiting")
        case .running: return job.message
        case .done:
            if case .running(_, let message, _) = job.postState {
                // チャットが答えている間は、後の仕事が待っている事を、短い語で言う (長い文は、マウスを乗せると出る: StatusHelp)。
                // 行の下は、進み具合の棒と並ぶので、全角で 7 字ほどしか入らない
                return pausedForChat ? L("Paused") : message
            }
            if let t = job.transcript {
                var parts = ["\(TimeFormat.short(t.duration))", LPlural(t.segments.count, one: "%d segment", other: "%d segments")]
                if t.hasTranslation { parts.append(L("Bilingual")) }
                if t.audit != nil { parts.append(L("Audited")) }
                if job.hasNotes { parts.append(L("Notes")) }
                return parts.joined(separator: " · ")
            }
            return L("Done")
        case .failed: return L("Error")
        case .cancelled: return L("Stopped")
        }
    }
}

/// マウスを乗せると出る説明。文が在る時だけ付ける (無い時は、説明を出さない)
private struct StatusHelp: ViewModifier {
    let text: String?

    func body(content: Content) -> some View {
        if let text {
            content.help(text)
        } else {
            content
        }
    }
}
