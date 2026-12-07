// チャットの答えの動作 `[[do …]]` の札と、案内の札 (出来る事・モデル・結果)。
// どれもチャットの窓の中だけで描く (結果の一覧の body は、これを読まない)。札は保存せず、
// 進み具合・出来た物・モデルの有無は、描く時に AppModel の今の状態をその場で読む。

import KikimimiCore
import SwiftUI

/// 動作の札 1 つ (名前ごとに、形を分ける)
struct ChatActionCardView: View {
    let card: ChatActionCard
    let messageID: UUID

    var body: some View {
        switch card.name {
        case "show":
            switch card.request.value {
            case "models": ChatModelsCard()
            case "results": ChatResultsCard()
            default: ChatAbilitiesCard()
            }
        case "find":
            ChatFindCard(card: card)
        case "download":
            ChatDownloadCard(card: card, messageID: messageID)
        default:
            ChatResultActionCard(card: card, messageID: messageID)
        }
    }
}

/// 札の枠 (設定の札と同じ見た目)
private struct ChatCardFrame<Content: View>: View {
    var width: CGFloat = 360
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            content
        }
        .padding(10)
        .frame(maxWidth: width, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
    }
}

/// 小さな知らせの 1 行 (印と文)
private struct ChatCardNote: View {
    let text: String
    var symbol = "info.circle"
    var color: Color = .secondary

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 押すのを待つ札の下の段: 押せない時は理由と「やめる」、押せる時は実行のボタンと「やめる」
private struct ChatPendingButtons: View {
    @Environment(AppModel.self) private var model
    let card: ChatActionCard
    let messageID: UUID
    let runTitle: String
    /// 今在る物を見るボタンも出す (作り直しの札)
    var showsExisting = false

    var body: some View {
        if let reason = model.chatActionBlockedReason(card) {
            ChatCardNote(text: reason)
            Button(L("Cancel")) { model.chat.declineAction(card: card.id, in: messageID) }
                .controlSize(.small)
        } else {
            HStack {
                Button(runTitle) { model.chat.runAction(card: card.id, in: messageID) }
                    .buttonStyle(.borderedProminent)
                Button(L("Cancel")) { model.chat.declineAction(card: card.id, in: messageID) }
                if showsExisting {
                    Button(L("See the result")) { model.showChatActionResult(card) }
                }
            }
            .controlSize(.small)
        }
    }
}

/// 進んでいる様子の 1 行 (進みが分かれば棒) と「止める」
private struct ChatProgressRow: View {
    let text: String
    let fraction: Double?
    let stop: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            if let fraction {
                ProgressView(value: min(1, max(0, fraction)))
                    .frame(width: 80)
            } else {
                ProgressView().controlSize(.small)
            }
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let stop {
                Button(L("Stop"), action: stop)
                    .controlSize(.small)
            }
        }
    }
}

// MARK: - 結果に働く動作 (開く・翻訳・要約・議事録・監査・質問・書き出し・名前)

private struct ChatResultActionCard: View {
    @Environment(AppModel.self) private var model
    let card: ChatActionCard
    let messageID: UUID

    var body: some View {
        let job = card.jobID.flatMap { id in model.jobs.first { $0.id == id } }
        ChatCardFrame {
            Text(title(job: job))
                .font(.callout)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            if card.isRetranslate, card.state == .pending, let from = card.retranslateFrom {
                Text(L("The current translation (%@) is kept as a version, then the result is translated again.",
                       TranslationTarget.displayName(for: from)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if card.dropsOldestAnswer, card.state == .pending {
                Text(L("The oldest saved answer of this result will be removed to make room."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            switch card.state {
            case .pending:
                ChatPendingButtons(card: card, messageID: messageID,
                                   runTitle: card.isRetranslate ? L("Translate again") : card.redoes ? L("Redo") : L("Run"),
                                   showsExisting: card.redoes)
            case .running:
                running(job: job)
            case .done:
                done(job: job)
            case .shown:
                EmptyView()
            case .declined:
                ChatCardNote(text: L("Not done"), symbol: "minus.circle")
            case .failed(let reason):
                ChatCardNote(text: reason, symbol: "exclamationmark.triangle", color: .orange)
            case .undone:
                ChatCardNote(text: L("Undone"), symbol: "arrow.uturn.backward.circle")
            }
        }
    }

    /// 札の題 (結果の名前を入れる)
    private func title(job: Job?) -> String {
        let name = job?.name ?? (card.name == "open" ? "#" + (card.request.value ?? "") : "—")
        let value = card.request.value ?? ""
        switch card.name {
        case "open":
            return card.state == .done ? L("Opened “%@”", name) : L("Open “%@”", name)
        case "translate":
            let language = TranslationTarget.displayName(for: value)
            return card.isRetranslate ? L("Translate “%1$@” again into %2$@", name, language)
                : L("Translate “%1$@” into %2$@", name, language)
        case "summarize":
            return card.redoes ? L("Redo the summary of “%@”", name) : L("Summarize “%@”", name)
        case "minutes":
            return card.redoes ? L("Redo the minutes of “%@”", name)
                : L("Make minutes of “%1$@” (%2$@)", name, (card.request.minutesTemplate ?? .meeting).displayName)
        case "audit":
            return L("Audit “%@”", name)
        case "ask":
            return L("Question about “%1$@”: %2$@", name, card.askQuestion ?? value)
        case "export":
            let format = card.request.exportChoice.map { choice -> String in
                guard choice.content != .original, let transcript = job?.transcript, let job else { return choice.format.displayName }
                return choice.format.displayName + " · "
                    + choice.content.displayName(target: model.translationTarget(for: transcript, in: job))
            } ?? value
            return L("Export “%1$@” as %2$@", name, format)
        case "rename":
            if card.state == .done, let before = card.previousName { return L("Renamed: %1$@ → %2$@", before, value) }
            return L("Rename “%1$@” to “%2$@”", card.previousName ?? name, value)
        default:
            return card.request.normalized
        }
    }

    @ViewBuilder
    private func running(job: Job?) -> some View {
        switch model.chatActionProgress(card) {
        case .working(let text, let fraction):
            ChatProgressRow(text: text, fraction: fraction,
                            stop: card.name == "export" ? nil : { model.stopChatAction(card) })
        case .finished:
            finished(job: job)
        case .stopped(let reason):
            ChatCardNote(text: reason, symbol: "exclamationmark.triangle", color: .orange)
        }
    }

    /// 出来た: 「済み」と「結果を見る」、出来た物の頭
    @ViewBuilder
    private func finished(job: Job?) -> some View {
        HStack(spacing: 8) {
            Label(L("Done"), systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Color.green)
            if card.jobID != nil {
                // 要約・議事録・質問で、同じ言い方にそろえる
                Button(L("See the result")) {
                    model.showChatActionResult(card)
                }
                .controlSize(.small)
            }
        }
        if let excerpt = excerpt(job: job) {
            Text(excerpt)
                .font(.caption)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func done(job: Job?) -> some View {
        switch card.name {
        case "rename":
            HStack(spacing: 8) {
                Label(L("Done"), systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.green)
                // 今の名前が、この札で付けた名前のままの時だけ (後で付けた名前を上書きしない)
                if let job, model.chat.canUndoRename(card, job: job) {
                    Button(L("Undo")) { model.chat.undoRename(card: card.id, in: messageID) }
                        .controlSize(.small)
                }
            }
        case "export":
            if card.exportSaved == true {
                Label(L("Exported"), systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.green)
            } else {
                ChatCardNote(text: L("Not exported"), symbol: "minus.circle")
            }
        case "translate", "summarize", "minutes", "audit", "ask":
            // 仕事が終わって固まった札: 結果の今の仕事は読まない
            finished(job: job)
        default:
            Label(L("Done"), systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Color.green)
        }
    }

    /// 出来た物の頭 (要約は 300 字、質問の答えは 600 字まで)
    private func excerpt(job: Job?) -> String? {
        guard let job else { return nil }
        switch card.name {
        case "summarize":
            guard let outline = job.outline, !outline.summary.isEmpty else { return nil }
            return Self.clip(outline.summary.map { "• " + $0.text }.joined(separator: "\n"), 300)
        case "ask":
            guard let answer = model.chatAnswer(for: card, in: job) else { return nil }
            if answer.points.isEmpty { return L("The transcript does not seem to say.") }
            return Self.clip(answer.points.map { "• " + $0.text }.joined(separator: "\n"), 600)
        default:
            return nil
        }
    }

    static func clip(_ text: String, _ limit: Int) -> String {
        text.count > limit ? String(text.prefix(limit)) + "…" : text
    }
}

// MARK: - ダウンロード (確認の札)

private struct ChatDownloadCard: View {
    @Environment(AppModel.self) private var model
    let card: ChatActionCard
    let messageID: UUID

    var body: some View {
        let id = card.request.value ?? ""
        ChatCardFrame {
            Text(L("Download %@", model.chatModelName(id: id)))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            if card.state == .pending {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Size: about %@", TimeFormat.bytes(Int64(model.chatModelMegabytes(id: id) ?? 0) * 1_000_000)))
                    Text(L("Saved in: %@", model.chatModelFolder(id: id)))
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let spec = LLMCatalog.spec(id: id), spec.recommendedMemoryGB > MemoryBudget.physicalGB {
                    Text(L("May be too heavy for this Mac (%d GB of memory)", MemoryBudget.physicalGB))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            switch card.state {
            case .pending:
                ChatPendingButtons(card: card, messageID: messageID, runTitle: L("Download"))
            case .running:
                switch model.chatActionProgress(card) {
                case .working(let text, let fraction):
                    ChatProgressRow(text: text, fraction: fraction,
                                    stop: model.canCancelModelDownload(id: id) ? { model.stopChatAction(card) } : nil)
                case .finished:
                    Label(L("Downloaded"), systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.green)
                    ChatUseButtons(id: id)
                case .stopped(let reason):
                    ChatCardNote(text: reason, symbol: "exclamationmark.triangle", color: .orange)
                }
            case .done:
                Label(card.alreadyDownloaded ? L("Already downloaded") : L("Downloaded"), systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color.green)
                ChatUseButtons(id: id)
            case .declined:
                ChatCardNote(text: L("Not done"), symbol: "minus.circle")
            case .failed(let reason):
                ChatCardNote(text: reason, symbol: "exclamationmark.triangle", color: .orange)
            case .shown, .undone:
                EmptyView()
            }
        }
    }
}

/// 手元に在るモデルを「〇〇に使う」ボタン (もう使っている役目は出さない)
private struct ChatUseButtons: View {
    @Environment(AppModel.self) private var model
    let id: String

    var body: some View {
        let roles = model.chatUnusedRoles(id: id)
        if !roles.isEmpty {
            HStack(spacing: 6) {
                ForEach(roles, id: \.self) { role in
                    Button(Self.title(role)) { model.useChatModel(id: id, for: role) }
                }
            }
            .controlSize(.small)
        }
    }

    static func title(_ role: ModelRole) -> String {
        switch role {
        case .transcription: return L("Use for transcription")
        case .auditTranslation: return L("Use for audit & translation")
        case .chat: return L("Use for chat")
        }
    }
}

// MARK: - 探す

private struct ChatFindCard: View {
    @Environment(AppModel.self) private var model
    let card: ChatActionCard

    var body: some View {
        let query = card.request.value ?? ""
        ChatCardFrame(width: 420) {
            Text(L("Search all results for “%@”", query))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            if card.state == .running {
                // 裏で探している (当たりは、探し終えた所で入る)
                ChatProgressRow(text: "", fraction: nil, stop: { model.stopChatAction(card) })
            } else if case .failed(let reason) = card.state {
                ChatCardNote(text: reason, symbol: "exclamationmark.triangle", color: .orange)
            } else if card.findHits.isEmpty {
                ChatCardNote(text: L("No results match “%@”", query))
            }
            ForEach(card.findHits) { found in
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(found.name)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Text(TimeFormat.short(found.hit.start) + "  " + found.hit.snippet)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(L("Open")) { model.openLibrarySearchHit(jobID: found.jobID, hit: found.hit) }
                        .controlSize(.small)
                }
            }
            if card.findTotal > card.findHits.count {
                // 全部は、メインの窓の検索で見る (この時だけ、検索の欄に語を入れる)
                Button(L("See all in the main window")) {
                    model.librarySearchText = query
                    MainWindow.all().first?.makeKeyAndOrderFront(nil)
                }
                .controlSize(.small)
            }
        }
    }
}

// MARK: - 案内の札

/// 出来る事 (設定・モデル・結果と、チャットから出来ない事とその場所)
struct ChatAbilitiesCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let catalog = model.chatCatalog
        ChatCardFrame(width: 420) {
            Label(L("What I can do"), systemImage: "sparkles")
                .font(.callout.weight(.semibold))
            Text(L("Change settings:"))
                .font(.caption.weight(.semibold))
            ForEach(ChatSettingsPage.allCases, id: \.self) { page in
                let labels = catalog.filter { ($0.page ?? .general) == page }
                    .map { $0.label(translationLanguage: model.translationLanguage) }
                if !labels.isEmpty {
                    Text(page.label + ": " + labels.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            Text(L("Models: download one, or choose which one to use."))
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            ChatExampleButton(text: L("Which models are downloaded?"))
            Text(L("Results: open, find, translate, summarize, make minutes, audit, ask about what was said, export, rename."))
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            ChatExampleButton(text: L("Summarize the open recording"))
            Divider()
            Text(L("Not from the chat:"))
                .font(.caption.weight(.semibold))
            ForEach(Self.elsewhere, id: \.self) { line in
                Text("• " + line)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// チャットから出来ない事と、する場所
    static var elsewhere: [String] {
        [
            L("Start or stop a recording: the record button in the main window"),
            L("Delete a result: right-click it in the list"),
            L("Delete a model: Settings"),
            L("Read a file: drop it on the main window"),
            L("Turn research on or off: the bar at the top of this window")
        ]
    }
}

/// 押すと、入力の欄に入る例の文
private struct ChatExampleButton: View {
    @Environment(AppModel.self) private var model
    let text: String

    var body: some View {
        Button {
            model.chat.draft = text
        } label: {
            Label(text, systemImage: "text.bubble")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

/// モデル (文字起こし・LLM・話者分離) の今の様子と、行ごとの「ダウンロード」「〇〇に使う」。消すボタンは置かない (設定の画面で)
struct ChatModelsCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ChatCardFrame(width: 420) {
            Label(L("Models"), systemImage: "shippingbox")
                .font(.callout.weight(.semibold))
            Text(L("Transcription model"))
                .font(.caption.weight(.semibold))
            ForEach(ModelCatalog.all.map(\.id), id: \.self) { id in
                ChatModelRow(id: id)
            }
            Text(L("LLM"))
                .font(.caption.weight(.semibold))
            ForEach(LLMCatalog.all.map(\.id), id: \.self) { id in
                ChatModelRow(id: id)
            }
            Text(L("Speaker separation"))
                .font(.caption.weight(.semibold))
            ChatModelRow(id: ChatActions.speakersID)
        }
    }
}

/// モデルの札の 1 行
private struct ChatModelRow: View {
    @Environment(AppModel.self) private var model
    let id: String

    var body: some View {
        let installed = model.chatModelInstalled(id: id)
        let fraction = model.chatModelDownloadFraction(id: id)
        let used = model.chatUsedRoles(id: id)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(model.chatModelName(id: id))
                    .font(.caption)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let fraction {
                    Text(L("Downloading the model %d%%", Int((fraction * 100).rounded())))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if installed {
                    Text(used.isEmpty ? L("Downloaded") : L("In use: %@", used.map(\.title).joined(separator: ", ")))
                        .font(.caption2)
                        .foregroundStyle(used.isEmpty ? Color.secondary : Color.green)
                } else {
                    let reason = model.chatDownloadBlockedReason(id: id)
                    Text(L("Not downloaded (%@)", TimeFormat.bytes(Int64(model.chatModelMegabytes(id: id) ?? 0) * 1_000_000)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button(L("Download")) { model.downloadModel(id: id) }
                        .controlSize(.mini)
                        .disabled(reason != nil)
                        .help(reason ?? L("Download"))
                }
            }
            if installed, fraction == nil {
                ChatUseButtons(id: id)
            }
        }
    }
}

/// 新しい結果 (8 つまで) と「開く」
struct ChatResultsCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let ids = model.chatResultNumbers()
        ChatCardFrame(width: 420) {
            Label(L("Newest results"), systemImage: "list.bullet")
                .font(.callout.weight(.semibold))
            if ids.isEmpty {
                ChatCardNote(text: L("There are no results yet."))
            }
            ForEach(Array(ids.enumerated()), id: \.element) { number, id in
                if let job = model.jobs.first(where: { $0.id == id }) {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(number + 1). " + job.name)
                                .font(.caption.weight(id == model.selectedJobID ? .semibold : .regular))
                                .lineLimit(1)
                            Text(details(job))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Button(L("Open")) { model.select(job) }
                            .controlSize(.small)
                    }
                }
            }
        }
    }

    /// 日付・長さ・訳と要約と議事録の印
    private func details(_ job: Job) -> String {
        var parts = [job.createdAt.formatted(date: .abbreviated, time: .omitted)]
        if let duration = job.transcript?.duration { parts.append(TimeFormat.short(duration)) }
        if let language = job.transcript?.translationLanguage, job.transcript?.hasTranslation == true {
            parts.append(L("%@ translation", TranslationTarget.displayName(for: language)))
        }
        if job.hasOutline { parts.append(L("Summary")) }
        if job.hasMinutes { parts.append(L("Minutes")) }
        return parts.joined(separator: " · ")
    }
}
