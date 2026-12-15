import AppKit
import KikimimiCore
import SwiftUI

/// チャットの窓 (Window の id と、開いている窓を探す口)
enum ChatWindow {
    static let id = "chat"

    /// SwiftUI は、Window(id:) の窓に、id で始まる名前を付ける
    @MainActor
    static func all() -> [NSWindow] {
        NSApplication.shared.windows.filter { $0.identifier?.rawValue.hasPrefix(id) == true }
    }

    /// チャットの窓が、今、画面に出ているか
    @MainActor
    static var isOnScreen: Bool {
        NSApp.windows.contains { $0.identifier?.rawValue.hasPrefix(id) == true && $0.isVisible }
    }
}

/// LLM とのチャットの窓。上から: リサーチの帯・やり取り・入力・小さな説明
struct ChatView: View {
    @Environment(AppModel.self) private var model

    /// 知らせの窓が、チャットの窓か
    private static func isChatWindow(_ object: Any?) -> Bool {
        (object as? NSWindow)?.identifier?.rawValue.hasPrefix(ChatWindow.id) == true
    }

    var body: some View {
        let chat = model.chat
        VStack(spacing: 0) {
            ResearchBanner()
            Divider()
            if model.isChatLLMInstalled || chat.selfTestReply != nil {
                ChatTranscript()
            } else {
                ChatNoLLMNotice()
            }
            Divider()
            ChatVoiceBand()
            ChatInputBar()
        }
        .frame(minWidth: 380, minHeight: 360)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    chat.newChat()
                } label: {
                    Label(L("New chat"), systemImage: "square.and.pencil")
                }
                .help(L("New chat"))
                .disabled(chat.messages.isEmpty && !chat.isAnswering)
            }
        }
        // リサーチを入れるかの確認 (自分で作るシート。既定のボタンは「キャンセル」)
        .sheet(isPresented: Binding(
            get: { chat.showsResearchConfirm },
            set: { if !$0 { chat.cancelResearchOn() } }
        )) {
            ResearchConfirmSheet()
                .environment(model)
                .id(model.uiLanguage)
        }
        // 窓が出た時: 指示の文を先に LLM に読ませる (先読み。走らせてよい時だけ)
        .onAppear { chat.windowAppeared() }
        // 指示の文が変わる設定が変わった時・LLM のほかの仕事や録音・文字起こしが終わった時も、先読みし直す
        .onChange(of: model.chatLLM.url) { _, _ in chat.prewarm() }
        .onChange(of: model.isChatLLMInstalled) { _, _ in chat.prewarm() }
        .onChange(of: chat.researchOn) { _, _ in chat.prewarm() }
        .onChange(of: model.chatAutoApply) { _, _ in chat.prewarm() }
        // チャットのメモリ (利用者が書いた文) も指示の文を変えるが、打つたびに走らせないよう、
        // AppModel.chatInstructions の didSet から ChatController.memoryChanged() が、待ってから 1 回だけ先読みする
        .onChange(of: model.chatPrewarmOtherLLMWork || model.chatPrewarmRecordingOrTranscribing) { _, busy in
            if !busy { chat.prewarm() }
        }
        // 窓を閉じた時、先読みを止め、声でのやりとりを切にし、監査・翻訳の仕事が無ければ、LLM を手放す。
        // SwiftUI の Window は、閉じても中身を残すので、閉じた時に onDisappear は来ない (また開いた時の onAppear も来ない)。
        // 窓そのものの知らせで、閉じた・また見えた、を受け取る
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            // 先読み・声・探し物を止め、答えの途中なら止めて (止めた答えは札を作らない)、LLM を外す。
            // 閉じた事は、必ずここで片付ける (見えているかの覚えが食い違っていても、飛ばさない)
            if Self.isChatWindow(note.object) {
                chat.windowClosed()
                // また画面に出たのを、窓の isVisible で見張る (画面が消えている・隠れている時は、下の知らせが来ない)
                if let window = note.object as? NSWindow { chat.watchForReopen(of: window) }
            }
        }
        // 予備: 見えた・隠れたの知らせ (見えた時だけ来る)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { note in
            guard Self.isChatWindow(note.object), let window = note.object as? NSWindow,
                  window.isVisible, window.occlusionState.contains(.visible) else { return }
            chat.windowShownAgain()
        }
        // 中身が消えた時: 画面の言語を変えると、窓は開いたまま中身だけが作り直される (呼ぶ側の .id)。
        // 窓がまだ出ている間は、閉じた扱いにしない (声も LLM もそのまま)。窓がもう出ていない時だけ、予備として片付ける
        .onDisappear {
            if !ChatWindow.isOnScreen { chat.windowClosing() }
        }
    }
}

/// リサーチの帯 (いつも見える)。切は灰色、入は橙色
struct ResearchBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let chat = model.chat
        let on = chat.researchOn
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: on ? "exclamationmark.triangle.fill" : "network.slash")
                .font(.title3)
                .foregroundStyle(on ? Color.orange : Color.secondary)
            Text(on ? L("Research is on, at your own risk. You are responsible for any breakage or damage caused by Prompt Injection.")
                 : L("Research (reading web pages) is off. Turn it on only when you need it, at your own risk."))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if on {
                Button(L("Turn off")) { chat.turnResearchOff() }
            } else {
                Button(L("Turn on…")) { chat.requestResearchOn() }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(on ? Color.orange.opacity(0.18) : Color.secondary.opacity(0.08))
    }
}

/// リサーチを入れるかの確認のシート
struct ResearchConfirmSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let chat = model.chat
        VStack(alignment: .leading, spacing: 14) {
            Label(L("Turn on research at your own risk?"), systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(Color.orange)
            Text(L("With research on, the chat reads the web pages whose URLs you write. A web page can contain hidden instructions (Prompt Injection) that make the LLM give wrong answers or propose changes you did not ask for. You are responsible for any breakage or damage caused by Prompt Injection."))
                .fixedSize(horizontal: false, vertical: true)
            Text(L("Research turns off again every time you open the app."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                // Return で押されるのは「キャンセル」(入れるほうは、押した時だけ)
                Button(L("Cancel")) { chat.cancelResearchOn() }
                    .keyboardShortcut(.defaultAction)
                Button(L("Turn on at my own risk")) { chat.confirmResearchOn() }
            }
        }
        .padding(20)
        // esc でも閉じる (見えないボタン。「キャンセル」には Return を当てているので、esc はこちらで受ける)
        .background {
            Button(L("Close")) { chat.cancelResearchOn() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .frame(width: 420)
    }
}

/// LLM が無い時の案内 (やり取りの所に出す)
struct ChatNoLLMNotice: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // チャットの LLM (既定は監査・翻訳と同じ)
        let selection = model.chatLLM
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(L("The chat uses an LLM that runs on your Mac"))
                .font(.callout.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(L("%1$@ (about %2$@) is downloaded only once. Your transcriptions never leave your Mac.",
                   selection.name,
                   selection.spec.map { TimeFormat.bytes(Int64($0.approxMB) * 1_000_000) } ?? "—"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                LLMDownloadControls(selection: selection)
            }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// やり取りの一覧 (新しい発言で下へ送る)
struct ChatTranscript: View {
    @Environment(AppModel.self) private var model
    private let bottomID = "chat-bottom"

    var body: some View {
        let chat = model.chat
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if chat.messages.isEmpty && !chat.isAnswering {
                        ChatEmptyGuide()
                    }
                    ForEach(chat.messages) { message in
                        ChatMessageRow(message: message, extras: chat.extras[message.id])
                            .id(message.id)
                    }
                    if chat.isAnswering {
                        ChatStreamingRow()
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(bottomID)
                }
                .padding(12)
            }
            .onChange(of: chat.messages.count) {
                withAnimation { proxy.scrollTo(bottomID, anchor: .bottom) }
            }
            .onChange(of: chat.streamingText) {
                proxy.scrollTo(bottomID, anchor: .bottom)
            }
            .onChange(of: chat.isAnswering) {
                proxy.scrollTo(bottomID, anchor: .bottom)
            }
        }
    }
}

/// 空の時の案内と、押すと下書きに入る例
struct ChatEmptyGuide: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // 始めの例は、LLM を呼ばずに「出来る事」の札を出す。ほかは、押すと入力の欄に入る
        let abilities = L("What can I do from here?")
        let examples = [
            L("Which models are downloaded?"),
            L("Summarize the open recording"),
            L("Turn off silence skipping")
        ]
        VStack(alignment: .leading, spacing: 10) {
            // 頼んだ事をすぐ始める時は、そう書く (切の時は、押すまで始めないと書く)
            Text(model.chatAutoApply
                 ? L("Ask about Kikimimi, change settings, download models, or translate and summarize recordings. When you ask, it starts right away. You can undo settings with “Undo”.")
                 : L("Ask about Kikimimi, change settings, download models, or translate and summarize recordings. Nothing starts until you press a button."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                model.chat.showAbilities(asked: abilities)
            } label: {
                Label(abilities, systemImage: "sparkles")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            ForEach(examples, id: \.self) { example in
                Button {
                    model.chat.draft = example
                } label: {
                    Label(example, systemImage: "text.bubble")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 発言 1 つ (user は右、assistant は左) と、その下の札・ボタン・知らせ
struct ChatMessageRow: View {
    let message: ChatMessage
    let extras: ChatTurnExtras?

    var body: some View {
        let isUser = message.role == .user
        VStack(alignment: isUser ? .trailing : .leading, spacing: 6) {
            if !message.text.isEmpty {
                HStack {
                    if isUser { Spacer(minLength: 40) }
                    Text(message.text)
                        .textSelection(.enabled)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(isUser ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .fixedSize(horizontal: false, vertical: true)
                    if !isUser { Spacer(minLength: 40) }
                }
            }
            if let extras {
                ChatExtrasView(messageID: message.id, extras: extras)
                    .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }
}

/// 札・「設定を開く」・知らせ
struct ChatExtrasView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    let messageID: UUID
    let extras: ChatTurnExtras

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(extras.cards) { card in
                ChatProposalCardView(card: card, messageID: messageID)
            }
            ForEach(extras.actionCards) { card in
                ChatActionCardView(card: card, messageID: messageID)
            }
            ForEach(Array(extras.opens.enumerated()), id: \.offset) { _, open in
                Button(open.page.map { L("Open “%@” in Settings…", $0.label) } ?? L("Open settings…")) {
                    if let page = open.page { model.settingsTab = SettingsTab(page) }
                    openSettings()
                }
                .controlSize(.small)
            }
            ForEach(extras.notices) { notice in
                Label(notice.text, systemImage: Self.symbol(notice.kind))
                    .font(.caption)
                    .foregroundStyle(notice.kind == .error ? Color.red : (notice.kind == .warning ? Color.orange : Color.secondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
    }

    static func symbol(_ kind: ChatNotice.Kind) -> String {
        switch kind {
        case .info: return "info.circle"
        case .warning: return "exclamationmark.triangle"
        case .error: return "xmark.octagon.fill"
        }
    }
}

/// 設定を変える案の札 1 つ (「項目名: 今の値 → 新しい値」と「変える」「やめる」)
struct ChatProposalCardView: View {
    @Environment(AppModel.self) private var model
    let card: ChatProposalCard
    let messageID: UUID

    var body: some View {
        let item = card.proposal.item
        let before = card.before.map { item.displayValue($0) } ?? "—"
        let after = item.displayValue(card.proposal.value)
        // ラベルは設定の画面と同じ文 (訳す先の名前が入る物は、今の訳す先の言語で作る)
        let label = item.label(translationLanguage: model.translationLanguage)
        // 今、変えられるか (描く時に、その場で見る: 同じ答えの前の札を当てると、押せるようになる事が在る)
        let unavailable = SettingKey(rawValue: item.key).flatMap { model.unavailableReason(for: $0) }
        VStack(alignment: .leading, spacing: 6) {
            Text(card.state == .alreadySet ? L("%1$@: %2$@", label, after) : L("%1$@: %2$@ → %3$@", label, before, after))
                .font(.callout)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            switch card.state {
            case .pending:
                if let unavailable {
                    // 変えられない時は「変える」を出さず、理由を出す
                    Label(unavailable.message, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(L("Cancel")) { model.chat.decline(card: card.id, in: messageID) }
                        .controlSize(.small)
                } else {
                    HStack {
                        Button(L("Change")) { model.chat.apply(card: card.id, in: messageID) }
                            .buttonStyle(.borderedProminent)
                        Button(L("Cancel")) { model.chat.decline(card: card.id, in: messageID) }
                    }
                    .controlSize(.small)
                }
            case .alreadySet:
                Text(L("It is already this value."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .applied:
                // 当てた札 (押して当てた・頼んだのですぐ当てた): 「元に戻す」で前の値に戻せる
                HStack(spacing: 8) {
                    Label(L("Changed"), systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.green)
                    if card.before != nil {
                        Button(L("Undo")) { model.chat.undo(card: card.id, in: messageID) }
                            .controlSize(.small)
                    }
                }
            case .undone:
                Label(L("Undone"), systemImage: "arrow.uturn.backward.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .declined, .failed:
                Label(L("Not changed"), systemImage: "minus.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: 360, alignment: .leading)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)))
    }
}

/// 答えを出している途中 (途中の文と、段階)
struct ChatStreamingRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let chat = model.chat
        VStack(alignment: .leading, spacing: 6) {
            if !chat.streamingText.isEmpty {
                Text(chat.streamingText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(Self.phaseText(chat.phase))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // チャットの LLM が別のモデルで、監査・翻訳が走っている間: 待っている訳を 1 行 (待ち終わると消える)
            if chat.phase == .waitingForLLM, model.chatLLMDiffers, model.isAuditOrTranslationRunning {
                Text(L("Waiting for audit/translation to finish (the chat LLM is a different model)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func phaseText(_ phase: ChatPhase) -> String {
        switch phase {
        case .readingPages: return L("Reading web pages…")
        case .waitingForLLM: return L("Waiting for the LLM… (it is loading, or an audit or translation is using it)")
        case .answering, .idle: return L("Answering…")
        }
    }
}

/// 入力の欄 (Return で送る。日本語入力の変換を確定する Return では送らない: onSubmit は確定の後にだけ来る)
struct ChatInputBar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var chat = model.chat
        @Bindable var model = model
        let ready = model.isChatLLMInstalled || chat.selfTestReply != nil
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField(L("Message"), text: $chat.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit { chat.send() }
                    .disabled(!ready)
                ChatVoiceButton()
                if chat.isAnswering {
                    Button(L("Stop")) { chat.stop() }
                } else {
                    Button(L("Send")) { chat.send() }
                        .disabled(!chat.canSend)
                }
            }
            // チャットの LLM と、頼んだ事をすぐ行うかのスイッチ (どちらも設定の画面と同じ値)
            HStack(spacing: 8) {
                ChatLLMMenu()
                // LLM を呼ばずに「出来る事」の札を出す
                Button {
                    chat.showAbilities()
                } label: {
                    Label(L("What I can do"), systemImage: "sparkles")
                }
                .controlSize(.small)
                .font(.caption)
                .help(L("What I can do"))
                .disabled(!ready || chat.isAnswering)
                Spacer(minLength: 4)
                Toggle(L("Do what I ask right away"), isOn: $model.chatAutoApply)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.caption)
            }
            // 先読みの間は、同じ所に「準備しています」を重ねて出す (いつもの説明は透明にして残し、窓の高さを変えない)
            ZStack(alignment: .topLeading) {
                Text(model.chatAutoApply
                     ? L("The LLM runs on this Mac. When you ask, it starts right away. You can undo settings with “Undo”.")
                     : L("The LLM runs on this Mac. Nothing starts until you press a button."))
                    .opacity(chat.isPriming ? 0 : 1)
                if chat.isPriming {
                    Text(L("Getting the LLM ready…"))
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .onAppear { focused = ready }
    }
}

/// チャットの窓の、チャットの LLM のピッカー (「監査・翻訳と同じ」・手元に在る LLM・「LLM を追加…」)。
/// 名前は AppModel の 1 か所 (`chatLLMChoices`・`chatLLMName`) から。答えている間は押せない
struct ChatLLMMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    /// 選択。「LLM を追加…」を選んだ時は、値を変えずに設定の「モデル」を開く
    private var selection: Binding<String> {
        Binding(
            get: { model.chatLLMModelID },
            set: { value in
                if value == AppModel.addLLMTag {
                    // LLM の取得・手元のファイルの追加は「モデル」の項目に在る
                    model.settingsTab = .models
                    openSettings()
                } else {
                    model.chatLLMModelID = value
                }
            }
        )
    }

    var body: some View {
        let choices = model.chatLLMChoices(allModels: false)
        let name = model.chatLLMName
        Picker(ModelRole.chat.title, selection: selection) {
            ForEach(choices) { choice in
                Text(choice.listName).tag(choice.id)
            }
            Divider()
            Text(L("Add an LLM…")).tag(AppModel.addLLMTag)
        }
        .fixedSize()
        .controlSize(.small)
        .font(.caption)
        .help(L("Chat LLM"))
        .disabled(model.chat.isAnswering)
        .onAppear { UILoadHooks.chatLLMMenuShown(name) }
        .onChange(of: name) { _, new in UILoadHooks.chatLLMMenuShown(new) }
    }
}

/// 入力の欄の、声でのやりとりのボタン (押して入・押して切)。入れられない時は、訳を help に出す
struct ChatVoiceButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let voice = model.chat.voice
        let reason = voice.isOn ? nil : voice.unavailableReason
        Button {
            Task { await voice.toggle() }
        } label: {
            Label(L("Talk by voice"), systemImage: voice.isOn ? "mic.fill" : "mic")
                .foregroundStyle(voice.isOn ? Color.accentColor : Color.primary)
        }
        .labelStyle(.iconOnly)
        .help(reason ?? L("Talk by voice"))
        .disabled(reason != nil)
        .accessibilityValue(voice.isOn ? L("On") : L("Off"))
    }
}

/// 入力の欄の上の、声でのやりとりの帯 (入の時と、知らせが在る時だけ出す)
struct ChatVoiceBand: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let voice = model.chat.voice
        if voice.isOn || voice.notice != nil {
            VStack(alignment: .leading, spacing: 6) {
                switch voice.state {
                case .listening:
                    HStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .foregroundStyle(Color.accentColor)
                        ProgressView(value: Double(min(1, voice.level * 8)))
                            .progressViewStyle(.linear)
                            .frame(width: 80)
                        Text(L("Listening…"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(L("Send")) { voice.sendNow() }
                        Button(L("Stop talking")) { voice.cancel() }
                    }
                case .transcribing:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L("Turning your voice into text…"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(L("Stop talking")) { voice.cancel() }
                    }
                case .answering, .speaking:
                    HStack(spacing: 8) {
                        Image(systemName: "speaker.wave.2")
                            .foregroundStyle(Color.accentColor)
                        Text(L("Reading the answer aloud…"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(L("Stop reading")) { voice.stopSpeaking() }
                        Button(L("Stop talking")) { voice.cancel() }
                    }
                case .off:
                    EmptyView()
                }
                if let notice = voice.notice {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.accentColor.opacity(0.08))
        }
    }
}

extension SettingsTab {
    /// チャットの「設定を開く」の行き先
    init(_ page: ChatSettingsPage) {
        switch page {
        case .general: self = .general
        case .transcription: self = .transcription
        case .llm: self = .llm
        case .chat: self = .chat
        case .memory: self = .memory
        case .dictionary: self = .dictionary
        case .models: self = .models
        @unknown default: self = .general
        }
    }
}

/// メニューの「LLM とチャット」(⇧⌘L) と、メインの窓のツールバーの絵だけのボタン
struct ChatWindowButton: View {
    @Environment(\.openWindow) private var openWindow
    /// ツールバーの絵だけのボタンにする
    var iconOnly = false

    var body: some View {
        if iconOnly {
            Button {
                openWindow(id: ChatWindow.id)
            } label: {
                Label(L("Chat with the LLM"), systemImage: "bubble.left.and.bubble.right")
            }
            .labelStyle(.iconOnly)
            .help(L("Chat with the LLM"))
        } else {
            Button(L("Chat with the LLM")) { openWindow(id: ChatWindow.id) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
        }
    }
}
