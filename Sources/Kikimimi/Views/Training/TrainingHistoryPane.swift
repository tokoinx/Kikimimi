import KikimimiCore
import SwiftUI

/// 項目「履歴」: 今の状態を保存する・保存した状態の一覧 (新しい順)・選んだ状態と今との違い・戻す・名前を変える・消す
struct TrainingHistoryPane: View {
    @Environment(AppModel.self) private var model
    /// 選んでいる版の id
    @State private var selection: String?
    /// 消すか確かめている版
    @State private var deleteTarget: ModelVersionInfo?

    /// 一覧の高さ (下に「今との違い」を出す)
    static let listHeight: CGFloat = 220

    var body: some View {
        let versions = model.training.versions
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(L("History"))
                    .font(.title3.weight(.semibold))
                Spacer(minLength: 8)
                Button(L("Save the current state…")) { model.training.sheet = .save }
                    .fixedSize()
                    .disabled(model.training.isWorking || model.training.versionStore == nil)
                    .selfTestMark("training.history.save")
            }
            if let notice = model.training.notice {
                TrainingNotice(text: notice) { model.training.notice = nil }
            }
            if versions.isEmpty {
                Text(L("No saved states yet. With “Save the current state…”, you can keep the current model."))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(4)
                    .selfTestMark("training.history.empty")
                Spacer(minLength: 0)
            } else {
                List(selection: $selection) {
                    ForEach(versions) { info in
                        TrainingVersionRow(info: info)
                            .tag(info.id)
                    }
                }
                .listStyle(.inset)
                .frame(height: Self.listHeight)
                .selfTestMark("training.history.list")
                Divider()
                if let id = selection, let info = versions.first(where: { $0.id == id }) {
                    TrainingVersionDetail(info: info, restore: { prepareRestore(info) }, rename: { model.training.sheet = .rename(info) },
                                          delete: { deleteTarget = info })
                } else {
                    Text(L("Choose a state to see how it differs from now."))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(3)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            if selection == nil { selection = versions.first?.id }
            if UILoadHooks.isActive {
                let binding = $selection
                UILoadHooks.setTrainingSelection = { binding.wrappedValue = $0 }
            }
        }
        .onDisappear {
            if UILoadHooks.isActive { UILoadHooks.setTrainingSelection = nil }
        }
        // 版が増えた・消えた時は、選びを、まだ在る物に直す (新しく保存した時は、その版を選ぶ)
        .onChange(of: versions.map(\.id)) { old, new in
            if let first = new.first, !old.contains(first) {
                selection = first
            } else if let id = selection, !new.contains(id) {
                selection = new.first
            }
        }
        .alert(L("Delete this saved state?"), isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        ), presenting: deleteTarget) { info in
            // 「削除…」のボタンと同じ語 (設定の窓の「削除」と同じ鍵)
            Button(L("Delete"), role: .destructive) {
                deleteTarget = nil
                model.deleteTrainingVersion(info.id)
            }
            Button(L("Cancel"), role: .cancel) {
                deleteTarget = nil
            }
        } message: { info in
            Text(L("“%@” will be deleted. This cannot be undone.", model.trainingTitle(of: info)))
        }
    }

    /// 「この状態に戻す…」: 案を作って、確かめの紙を出す
    private func prepareRestore(_ info: ModelVersionInfo) {
        Task {
            if let proposal = await model.prepareTrainingRestore(info) { model.training.sheet = .restore(proposal) }
        }
    }
}

/// 窓「育成」で出す紙の種類
enum TrainingSheet: Identifiable {
    case save
    case restore(TrainingRestoreProposal)
    case rename(ModelVersionInfo)

    var id: String {
        switch self {
        case .save: return "save"
        case .restore(let proposal): return "restore." + proposal.id
        case .rename(let info): return "rename." + info.id
        }
    }
}

/// 窓の中の知らせ (閉じるボタンつき)
struct TrainingNotice: View {
    let text: String
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .lineLimit(8)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            Button {
                close()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help(L("Close"))
            .accessibilityLabel(Text(L("Close")))
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.07)))
        .selfTestMark("training.notice")
        .task(id: text) { if UILoadHooks.isActive { UILoadHooks.trainingNoticeSeen = text } }
    }
}

/// 一覧の 1 行: 名前 (札。無ければ出どころの名前)・出どころの印・日付と数の要約
struct TrainingVersionRow: View {
    @Environment(AppModel.self) private var model
    let info: ModelVersionInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(model.trainingTitle(of: info))
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !info.label.isEmpty {
                    TrainingBadge(text: TrainingText.originName(info.origin))
                }
            }
            Text(L("%1$@ · %2$@", HistorySheet.dateText(info.saved), TrainingText.summaryLine(info.summary)))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if info.isUnreadable {
                Text(L("Cannot be read"))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }
}

/// 選んだ版と今との違い・ボタン (戻す・名前を変える・消す)・戻せない理由
struct TrainingVersionDetail: View {
    @Environment(AppModel.self) private var model
    let info: ModelVersionInfo
    let restore: () -> Void
    let rename: () -> Void
    let delete: () -> Void
    /// 読んだ版の状態 (版の id と状態)
    @State private var loaded: (id: String, state: ModelState)?

    var body: some View {
        let blocked = model.trainingBlockedReason
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Differences from now (now → this state)"))
                        .font(.callout.weight(.semibold))
                    differences
                }
                // 字の描く枠は、字の形によって、左へ少しはみ出す (pt・vi・th の見出しで 2 pt。2026-12-15 の確認)。
                // スクロールの縁で切れないように、左右に少し余白を取る
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            WrappingRow(spacing: 10, lineSpacing: 6) {
                if !info.isUnreadable {
                    Button(L("Go back to this state…")) { restore() }
                        .fixedSize()
                        // 案を作っている間は、重ねて押せない
                        .disabled(blocked != nil || model.training.isPreparingRestore)
                        .selfTestMark("training.history.restore")
                    if model.training.isPreparingRestore {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                Button(L("Rename…")) { rename() }
                    .fixedSize()
                    .disabled(model.training.isWorking)
                    .selfTestMark("training.history.rename")
                Button(L("Delete…")) { delete() }
                    .fixedSize()
                    .disabled(model.training.isWorking)
                    .selfTestMark("training.history.delete")
            }
            if let blocked, !info.isUnreadable {
                Text(blocked)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(3)
                    .selfTestMark("training.history.blocked")
            }
        }
        .task(id: "\(info.id)|\(model.training.revision)") {
            // 版を読むのは裏で (state.json は大きい事が在る。画面を固めない)
            guard let store = model.training.versionStore else {
                loaded = nil
                return
            }
            let id = info.id
            let state = await Task.detached(priority: .userInitiated) { try? store.load(id) }.value
            guard !Task.isCancelled else { return }
            loaded = state.map { (id, $0) }
        }
        .task(id: blocked) { if UILoadHooks.isActive { UILoadHooks.trainingBlockedSeen = blocked } }
    }

    @ViewBuilder
    private var differences: some View {
        if info.isUnreadable {
            Text(L("Cannot be read"))
                .foregroundStyle(.secondary)
        } else if let loaded, loaded.id == info.id, let current = model.readyModelState() {
            let lines = model.trainingDiffLines(ModelState.diff(from: current, to: loaded.state),
                                                adaptersNotCompared: TrainingAdapterRule.notCompared(current, loaded.state))
            TrainingDiffList(lines: lines)
                .task(id: lines) { if UILoadHooks.isActive { UILoadHooks.trainingDiffSeen = lines } }
        } else {
            ProgressView()
                .controlSize(.small)
        }
    }
}

/// 違いの行の並び (無ければ「今の状態と同じです。」)
struct TrainingDiffList: View {
    let lines: [String]

    var body: some View {
        if lines.isEmpty {
            Text(L("Same as the current state."))
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: "•")
                        .foregroundStyle(.secondary)
                    Text(line)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(4)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

/// 「この状態に戻す…」の確かめの紙: 変わる所・当てられない物・今の状態は自動で保存される事。「戻す」「キャンセル」
struct TrainingRestoreConfirm: View {
    @Environment(AppModel.self) private var model
    let proposal: TrainingRestoreProposal
    let close: () -> Void

    var body: some View {
        let lines = model.trainingDiffLines(proposal.plan.diff, adaptersNotCompared: proposal.adaptersNotCompared)
        let reason = model.trainingBlockedReason
        let blocked = proposal.plan.blocked.map(model.trainingBlockedText)
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Go back to this state?"))
                .font(.headline)
            Text(L("%1$@ · %2$@", HistorySheet.dateText(proposal.info.saved), model.trainingTitle(of: proposal.info)))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .lineLimit(2)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    TrainingDiffList(lines: lines)
                    ForEach(Array(blocked.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                            Text(line)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                                .lineLimit(4)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 260)
            Text(L("The current state is saved automatically before going back."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .lineLimit(3)
            // 「戻す」を押せない時は、紙の中に理由を出す
            if let reason {
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(3)
                    .selfTestMark("training.confirm.blocked")
            }
            HStack {
                Spacer()
                Button(L("Cancel")) { close() }
                    .keyboardShortcut(.cancelAction)
                Button(L("Go back")) { restore() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(reason != nil)
            }
        }
        .padding(20)
        .frame(width: 460)
        .task { if UILoadHooks.isActive { UILoadHooks.trainingConfirmSeen = lines + blocked } }
        .onDisappear { if UILoadHooks.isActive { UILoadHooks.trainingConfirmSeen = nil } }
    }

    /// 「戻す」: 閉じてから戻す (Return で押すボタンなので、body で作った値を掴まない)
    private func restore() {
        let chosen = proposal
        close()
        Task { await model.restoreTrainingVersion(chosen) }
    }
}

/// 「名前を変える…」の紙
struct TrainingRenameSheet: View {
    @Environment(AppModel.self) private var model
    let info: ModelVersionInfo
    let close: () -> Void
    @State private var label: String

    init(info: ModelVersionInfo, close: @escaping () -> Void) {
        self.info = info
        self.close = close
        _label = State(initialValue: info.label)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Rename"))
                .font(.headline)
            TextField(L("Name (optional)"), text: $label)
                .textFieldStyle(.roundedBorder)
                .onChange(of: label) { _, new in
                    if new.count > ModelVersionInfo.labelLimit { label = String(new.prefix(ModelVersionInfo.labelLimit)) }
                }
            HStack {
                Spacer()
                Button(L("Cancel")) { close() }
                    .keyboardShortcut(.cancelAction)
                Button(L("Save")) { save() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    /// 「保存」: 押した時の札を読んでから閉じ、名前を変える
    private func save() {
        let text = label
        let id = info.id
        close()
        model.renameTrainingVersion(id, label: text)
    }
}
