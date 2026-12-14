import KikimimiCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var dropTargeted = false
    /// 窓の幅の段 (ツールバーのモデルのピッカーの幅を決める。段が変わった時だけ書き換わる)
    @State private var barWidth = ModelBar.Width.wide

    var body: some View {
        NavigationSplitView {
            JobListView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
        } detail: {
            if model.isRecording {
                RecordingView()
            } else if let job = model.selectedJob {
                TranscriptDetailView(job: job)
                    // 訳を直す画面 (対訳の行の右クリックの「訳を直す…」・「直した」の印)。一覧の外に置く
                    // (翻訳の途中は行が作り直されるので、行の中に置くと書きかけが消える)
                    .sheet(isPresented: Binding(
                        get: { model.translationEdit != nil },
                        set: { if !$0 { model.translationEdit = nil } }
                    )) {
                        if let request = model.translationEdit,
                           let edited = model.jobs.first(where: { $0.id == request.jobID }) {
                            TranslationEditSheet(job: edited, segmentID: request.segmentID)
                                .environment(model)
                                // 画面の言語を変えたら作り直す
                                .id(model.uiLanguage)
                        }
                    }
                    // 行を直す画面 (行の右クリックの「この行を直す…」・原文の「直した」の印)。訳を直す画面と同じく、一覧の外に置く
                    .sheet(isPresented: Binding(
                        get: { model.lineEdit != nil },
                        set: { if !$0 { model.lineEdit = nil } }
                    )) {
                        if let request = model.lineEdit,
                           let edited = model.jobs.first(where: { $0.id == request.jobID }) {
                            LineEditSheet(job: edited, segmentIDs: request.segmentIDs)
                                .environment(model)
                                // 画面の言語を変えたら作り直す
                                .id(model.uiLanguage)
                        }
                    }
                    // すべて置き換える画面 (検索の欄の横のメニューの「すべて置き換える…」)。行を直す画面と同じく、一覧の外に置く
                    .sheet(isPresented: Binding(
                        get: { model.replaceRequest != nil },
                        set: { if !$0 { model.replaceRequest = nil } }
                    )) {
                        if let request = model.replaceRequest,
                           let edited = model.jobs.first(where: { $0.id == request.jobID }) {
                            ReplaceSheet(job: edited, request: request)
                                .environment(model)
                                // 画面の言語を変えたら作り直す
                                .id(model.uiLanguage)
                        }
                    }
                    // 話者分離の画面 (道具のメニューの「話者を分ける…」)。ほかのシートと同じく、一覧の外に置く
                    .sheet(isPresented: Binding(
                        get: { model.speakersSheetJobID != nil },
                        set: { if !$0 { model.speakersSheetJobID = nil } }
                    )) {
                        if let id = model.speakersSheetJobID,
                           let edited = model.jobs.first(where: { $0.id == id }) {
                            SpeakersSheet(job: edited)
                                .environment(model)
                                // 画面の言語を変えたら作り直す
                                .id(model.uiLanguage)
                        }
                    }
            } else {
                EmptyStateView()
            }
        }
        .toolbar { toolbarContent }
        // 窓の幅から、ツールバーのモデルのピッカーの幅の段を決める (狭い窓で、ピッカーが「>>」に入らないように)
        .onGeometryChange(for: ModelBar.Width.self) { proxy in
            ModelBar.Width(windowWidth: proxy.size.width)
        } action: { newWidth in
            barWidth = newWidth
            // 窓が一度に狭くなった時 (最大化を戻した・並べた) は、段が変わる前の広いピッカーのまま、ツールバーが
            // この項目を「>>」にしまい、縮んだ後も出し直さない。段を変えた後に、ツールバーを並べ直させる
            ToolbarRelayout.soon()
        }
        .dropDestination(for: URL.self) { urls, _ in
            // 音声・動画だけを読み込む。録音中は読み込まない
            model.importDropped(urls)
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                // 録音中は、受けない事が分かる印・文・灰色の枠にする
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(model.isRecording ? Color.secondary : Color.accentColor,
                                  style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .padding(8)
                    .overlay {
                        Label(model.isRecording ? L("You can’t add files while recording. Stop recording, then drop them.") : L("Drop here to transcribe"),
                              systemImage: model.isRecording ? "nosign" : "waveform.badge.plus")
                            .font(.title2.weight(.semibold))
                            .padding(20)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .allowsHitTesting(false)
            }
        }
        .alert(L("Notice"), isPresented: Binding(
            get: { model.errorMessage != nil },
            set: {
                if !$0 {
                    model.errorMessage = nil
                    model.showsScreenCaptureSettingsButton = false
                }
            }
        )) {
            Button("OK") {
                model.errorMessage = nil
                model.showsScreenCaptureSettingsButton = false
            }
            // Mac の音の許可が無い時だけ、許可を出す所 (システム設定) を開くボタンを出す
            if model.showsScreenCaptureSettingsButton {
                Button(L("Open System Settings")) {
                    model.openScreenCaptureSettings()
                    model.errorMessage = nil
                    model.showsScreenCaptureSettingsButton = false
                }
            }
            // 知らせに関わるファイル (読めずにとっておいた保存ファイルなど) が在る時だけ、Finder で見せるボタンを出す
            if !model.noticeFiles.isEmpty {
                Button(L("Show in Finder")) { model.revealNoticeFiles() }
            }
        } message: {
            Text(model.errorMessage ?? "")
        }
        // 前の起動が、保存した結果の読み込みの途中で終わった時の窓 (AppModel+SafeLaunch)。選ぶまで閉じない
        .sheet(isPresented: Binding(
            get: { model.safeLaunchPrompt != nil },
            set: { _ in }
        )) {
            if let prompt = model.safeLaunchPrompt {
                SafeLaunchSheet(prompt: prompt)
                    .environment(model)
                    // 画面の言語を変えたら作り直す
                    .id(model.uiLanguage)
            }
        }
        // 履歴の画面 (操作列の「履歴」、メニューの「版として保存…」「履歴…」)
        .sheet(isPresented: Binding(
            get: { model.historyJobID != nil },
            set: { if !$0 { model.historyJobID = nil } }
        )) {
            if let job = model.jobs.first(where: { $0.id == model.historyJobID }) {
                HistorySheet(job: job)
                    .environment(model)
                    // 画面の言語を変えたら作り直す
                    .id(model.uiLanguage)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                model.presentOpenPanel()
            } label: {
                Label(L("Open"), systemImage: "folder.badge.plus")
            }
            .help(L("Open audio or video files (⌘O). You can also drop files on the window."))
            .disabled(model.isRecording)
        }
        ToolbarItem(placement: .navigation) {
            Button {
                model.requestDelete(model.selectedJob)
            } label: {
                Label(L("Move to Trash"), systemImage: "trash")
            }
            .help(L("Move the selected result to the Trash (or press Delete in the list)"))
            .disabled(model.selectedJob == nil || model.isRecording)
        }
        ToolbarItem(placement: .principal) {
            ModelBar(width: barWidth)
        }
        ToolbarItem(placement: .primaryAction) {
            ChatWindowButton(iconOnly: true)
        }
        ToolbarItem(placement: .primaryAction) {
            RecordButton()
        }
    }
}

/// 言語とモデルの選択、モデルの状態。並びは: 話す言語・文字起こしのモデル (Whisper)・取得の状態・監査と翻訳の LLM。
/// モデルの名前と一覧は AppModel の 1 か所 (`transcriptionChoices`・`auditLLMMenuChoices` など) から。
/// 窓が狭い時は、役目の名前を出さず (説明に入れる)、ピッカーを細くする (話す言語の欄は、細くしない)
struct ModelBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    /// 窓の幅の段
    let width: Width
    /// 入れていないモデルを、この Picker で選んだ時に、案内 (ポップオーバー) を出す印
    @State private var showDownloadHint = false

    /// 窓の幅の段 (ピッカーの幅と、役目の名前を出すか)
    enum Width: Equatable {
        case wide
        case medium
        case narrow

        init(windowWidth: CGFloat) {
            if windowWidth >= 1190 {
                self = .wide
            } else if windowWidth >= 980 {
                self = .medium
            } else {
                self = .narrow
            }
        }

        /// 役目の名前 (「文字起こし」「監査・翻訳」) を、ピッカーの前に出すか
        var showsRoles: Bool { self == .wide }
        /// 文字起こしのピッカーの幅
        var transcription: CGFloat {
            switch self {
            case .wide: return 190
            case .medium: return 150
            case .narrow: return 125
            }
        }
        /// 監査・翻訳の LLM のピッカーの幅
        var llm: CGFloat {
            switch self {
            case .wide: return 130
            case .medium: return 105
            case .narrow: return 95
            }
        }
    }

    /// モデルの Picker の選択。利用者がここで選んだ時だけ、入れていないモデルなら案内を出す。
    /// (設定の画面で変えた時や、起動した時には出さないため、onChange ではなく、ここで見る)
    private var modelSelection: Binding<String> {
        Binding(
            get: { model.modelID },
            set: { newID in
                model.modelID = newID
                showDownloadHint = model.availability(of: model.currentModel) == .notInstalled
            }
        )
    }

    private var isCurrentModelNotInstalled: Bool {
        model.availability(of: model.currentModel) == .notInstalled
    }

    private var currentModelSize: String {
        TimeFormat.bytes(Int64(model.currentModel.approxMB) * 1_000_000)
    }

    /// 監査・翻訳の LLM のピッカーの選択。「LLM を追加…」を選んだ時は、値を変えずに設定の「モデル」を開く。
    /// 手元に LLM が無い時は「LLM なし」
    private var llmSelection: Binding<String> {
        Binding(
            get: { model.auditLLMMenuChoices.isEmpty ? AppModel.noLLMTag : model.llmModelID },
            set: { value in
                if value == AppModel.addLLMTag {
                    // LLM の取得・手元のファイルの追加は「モデル」の項目に在る
                    model.settingsTab = .models
                    openSettings()
                } else if value != AppModel.noLLMTag {
                    model.llmModelID = value
                }
            }
        )
    }

    /// 役目の名前 (広い窓だけ。狭い窓では、説明に入れる)
    @ViewBuilder
    private func roleText(_ role: ModelRole) -> some View {
        if width.showsRoles {
            Text(role.title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }
    }

    var body: some View {
        @Bindable var model = model
        let transcriptionName = model.transcriptionModelName
        let llmName = model.auditLLMMenuName
        let llmChoices = model.auditLLMMenuChoices
        let llmBlocked = model.auditLLMMenuBlockedReason
        HStack(spacing: width.showsRoles ? 8 : 6) {
            Picker(L("Spoken language"), selection: $model.languageCode) {
                ForEach(Languages.all) { language in
                    Text(language.name).tag(language.code)
                }
            }
            .labelsHidden()
            .frame(width: 120)
            .help(L("The spoken language. Choosing it, if you know it, makes the result more accurate. For recordings that switch between Japanese and English, choose “Japanese + English”."))

            roleText(.transcription)
            Menu {
                Picker(L("Transcription model"), selection: modelSelection) {
                    ForEach(model.transcriptionChoices) { choice in
                        Text(choice.listName).tag(choice.id)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Text(transcriptionName)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: width.transcription)
            .help(L("%1$@: %2$@", ModelRole.transcription.title, transcriptionName))
            .disabled(model.isRecording)

            switch model.availability(of: model.currentModel) {
            case .installed:
                Label(L("Ready"), systemImage: "checkmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.green)
                    .help(L("The model is downloaded. Audio never leaves your Mac."))
            case .notInstalled:
                Button {
                    model.download(model.currentModel)
                } label: {
                    // ツールバーでは、青い印だけにする (文字は、説明と、下の案内に出す)。
                    // ツールバーの中では、ボタンの形と色の指定 (borderedProminent・tint) が効かず、灰色になる
                    // (実機で見た) ので、印の色をここで付ける
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.blue)
                        .contentShape(Circle())
                        .accessibilityLabel(L("Download model"))
                }
                .buttonStyle(.plain)
                .help(L("Download the model (about %@, first time only). It is downloaded from Hugging Face.", currentModelSize))
                .popover(isPresented: $showDownloadHint, arrowEdge: .bottom) {
                    downloadHint
                }
            case .downloading(let fraction):
                ProgressView(value: fraction)
                    .frame(width: 80)
                Text("\(Int(fraction * 100))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            roleText(.auditTranslation)
            // ピッカー (選んだ物の名前を出す)。終わりの「LLM を追加…」は値でなく、設定の LLM のタブを開く
            Picker(L("Audit & translation LLM"), selection: llmSelection) {
                if llmChoices.isEmpty {
                    Text(L("No LLM")).tag(AppModel.noLLMTag)
                } else {
                    ForEach(llmChoices) { choice in
                        Text(choice.listName).tag(choice.id)
                    }
                }
                Divider()
                Text(L("Add an LLM…")).tag(AppModel.addLLMTag)
            }
            .labelsHidden()
            .frame(width: width.llm)
            .help(llmBlocked ?? L("%1$@: %2$@", ModelRole.auditTranslation.title, llmName))
            .disabled(llmBlocked != nil)
        }
        // 入れていない状態でなくなったら (ダウンロードが始まった・入れてあるモデルに変えた)、印を下ろす。
        // ボタンごと消えるので、印が残ると、次に関係の無い時に案内が出てしまう
        .onChange(of: isCurrentModelNotInstalled) { _, notInstalled in
            if !notInstalled { showDownloadHint = false }
        }
        // 確認用: 描いた字を残す (SwiftUI のメニューの字は、窓の部品からは読みにくいため)
        .onAppear { recordSeen(transcriptionName, llmName, llmBlocked == nil) }
        .onChange(of: ModelBarSeen(transcription: transcriptionName, llm: llmName, showsRoles: width.showsRoles,
                                   llmEnabled: llmBlocked == nil)) { _, seen in UILoadHooks.modelBarShown(seen) }
    }

    private func recordSeen(_ transcription: String, _ llm: String, _ enabled: Bool) {
        UILoadHooks.modelBarShown(ModelBarSeen(transcription: transcription, llm: llm, showsRoles: width.showsRoles,
                                               llmEnabled: enabled))
    }

    /// 入れていないモデルを選んだ時の案内
    private var downloadHint: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Please download the model"))
                .font(.headline)
            Text(L("“%1$@” is not downloaded yet (about %2$@). Once it is downloaded, you can use it for transcription.", model.currentModel.displayName, currentModelSize))
                .fixedSize(horizontal: false, vertical: true)
            Text(L("If you open a file without downloading it, it is downloaded automatically when transcription starts."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(L("Later")) {
                    showDownloadHint = false
                }
                Button {
                    model.download(model.currentModel)
                    showDownloadHint = false
                } label: {
                    Label(L("Download"), systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
            }
        }
        .padding(16)
        .frame(width: 320)
    }

}

struct RecordButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isRecording {
            Button {
                Task { await model.toggleRecording() }
            } label: {
                Label(L("Stop and transcribe"), systemImage: "stop.circle.fill")
                    .foregroundStyle(.red)
                    .symbolEffect(.pulse)
            }
            .help(L("Stop recording and transcribe all of it (⌘R)"))
        } else {
            // 押すとマイクで録る (前と同じ)。横の矢印で、会議・この Mac の音だけを選ぶ
            Menu {
                RecordKindButtons()
            } label: {
                Label(L("Record"), systemImage: "mic.circle")
            } primaryAction: {
                Task { await model.toggleRecording() }
            }
            .help(L("Record with the microphone and transcribe (⌘R)"))
        }
    }
}

/// 録る物を選ぶボタン (ツールバーの録音のメニューと、アプリのメニュー)。マイクは前からの物
struct RecordKindButtons: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            Task { await model.toggleRecording(.microphone) }
        } label: {
            Label(L("Record with microphone"), systemImage: "mic")
        }
        Button {
            Task { await model.toggleRecording(.meeting) }
        } label: {
            Label(L("Record a meeting (microphone and this Mac’s sound)"), systemImage: "person.2.wave.2")
        }
        Button {
            Task { await model.toggleRecording(.systemOnly) }
        } label: {
            Label(L("Record this Mac’s sound only"), systemImage: "speaker.wave.2")
        }
    }
}

/// 録音中の画面
struct RecordingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 20)
            HStack(spacing: 10) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 12, height: 12)
                Text(title)
                    .font(.title3.weight(.semibold))
            }
            // 会議・この Mac の音を録る時は、相手の同意を求める 1 行と、途中で止まった時の知らせ
            if model.recordingKind?.usesSystemAudio == true {
                VStack(spacing: 6) {
                    Text(L("Get the consent of the other people before you record them."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let notice = model.recordingNotice {
                        Label(notice, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.center)
                            // 行の上限は要る。上限が無いと、macOS が詳細の列のいちばん小さい高さを (とても狭い幅で) 尋ねた時に、
                            // この知らせが 1 字ずつ折れた高さを答え、列が窓より高くなって、上と下が窓の外へ出る
                            // (2026-12-14 に見張りが示した値: 日本語・窓 800 pt で、詳細の列が 1042 pt を求め、上へ 95 pt・下へ 147 pt 出た)。
                            // 3 行にした訳: 13 の言語で、幅 300 pt まで 2 行に収まる。それに 1 行のゆとりを足した
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: 560)
            }
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let elapsed = model.recordingStartedAt.map { context.date.timeIntervalSince($0) } ?? 0
                Text(TimeFormat.short(elapsed))
                    .font(.system(size: 52, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            LevelMeter(level: model.recordingLevel)
                .frame(width: 300, height: 8)

            GroupBox {
                ScrollView {
                    Text(previewText)
                        .font(.title3)
                        .foregroundStyle(model.livePreviewText.isEmpty ? Color.secondary : Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(6)
                }
                .frame(height: 120)
            } label: {
                Text(L("Latest speech (preview)"))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 640)

            Button {
                Task { await model.toggleRecording() }
            } label: {
                Label(L("Stop and transcribe"), systemImage: "stop.circle.fill")
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)

            Text(L("When you stop, the whole recording is transcribed again carefully. The recording is saved automatically."))
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 20)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 録っている物
    private var title: String {
        if model.recordingKind == .meeting { return L("Recording the microphone and this Mac’s sound") }
        if model.recordingKind == .systemOnly { return L("Recording this Mac’s sound") }
        return L("Recording")
    }

    private var previewText: String {
        if !model.livePreviewText.isEmpty { return model.livePreviewText }
        if !model.livePreview { return L("Preview is off (you can turn it on in Settings)") }
        if model.availability(of: model.currentModel) != .installed {
            return L("The model is not downloaded, so there is no preview. After you stop, the model is downloaded and then the recording is transcribed.")
        }
        return L("When you start speaking, the latest speech appears here every few seconds.")
    }
}

struct LevelMeter: View {
    let level: Float

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule()
                    .fill(level > 0.3 ? Color.orange : Color.green)
                    .frame(width: geo.size.width * CGFloat(min(1, Double(level) * 5)))
                    .animation(.linear(duration: 0.08), value: level)
            }
        }
    }
}

struct EmptyStateView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // 狭いウインドウでは、文を切らずにスクロールできるようにする (収まるときは、これまでどおり真ん中に置く)
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "waveform.and.mic")
                        .font(.system(size: 60, weight: .light))
                        .foregroundStyle(Color.accentColor)
                    Text(L("Kikimimi"))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text(L("Drop audio or video here to transcribe it, entirely on your Mac.\nYou can also record with the microphone and transcribe it."))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)

                    // モデルが 1 つも入っていない時 (初めて使う時) だけ出す。
                    // 1 つでも入っていれば、入れていないモデルを選んだ時の案内は、ツールバーの印と、その下の案内に任せる
                    if model.installedModelIDs.isEmpty, model.availability(of: model.currentModel) == .notInstalled {
                        VStack(spacing: 8) {
                            Text(L("Please download the model"))
                                .font(.headline)
                            Text(L("First, download the speech recognition model “%1$@” (about %2$@) once.", model.currentModel.displayName, TimeFormat.bytes(Int64(model.currentModel.approxMB) * 1_000_000)))
                                .font(.callout)
                            Button {
                                model.download(model.currentModel)
                            } label: {
                                Label(L("Download model"), systemImage: "arrow.down.circle")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.blue)
                        }
                        .padding(14)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    } else if case .downloading(let fraction) = model.availability(of: model.currentModel) {
                        VStack(spacing: 6) {
                            ProgressView(value: fraction)
                                .frame(width: 280)
                            Text(L("Downloading the model %d%%", Int(fraction * 100)))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 12) {
                        Button {
                            model.presentOpenPanel()
                        } label: {
                            Label(L("Open a file…"), systemImage: "folder")
                        }
                        Button {
                            Task { await model.toggleRecording() }
                        } label: {
                            Label(L("Record with microphone"), systemImage: "mic")
                        }
                    }
                    .controlSize(.large)
                    .padding(.top, 4)
                    // 会議を録る小さい入口 (マイクとこの Mac の音)
                    Button {
                        Task { await model.toggleRecording(.meeting) }
                    } label: {
                        Label(L("Record a meeting"), systemImage: "person.2.wave.2")
                            .font(.callout)
                    }
                    .buttonStyle(.link)
                    .help(L("Record a meeting (microphone and this Mac’s sound)"))

                    // 監査・翻訳の LLM (任意)。結果の画面を待たずに、ここでも取得できるようにする。
                    // 任意なので、文字起こしの操作より後に置く (収まらないときにスクロールの先に回るのは、こちら)
                    if !model.isLLMInstalled && (model.autoAudit || model.autoTranslate)
                        && !model.llmSetupCardDismissed && !model.llmBannerDismissed {
                        LLMSetupCard()
                    } else if model.isLLMInstalled {
                        Label(L("Audit & translation: %@", model.currentLLM.name), systemImage: "checkmark.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(40)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// 始めの画面の、監査・翻訳の LLM の案内 (取得は任意なので、音声認識モデルの取得より控えめに出す)
struct LLMSetupCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let selection = model.currentLLM
        let detail = selection.spec.map {
            L("Both use the LLM “%1$@” (about %2$@), which runs on your Mac, and the translation is shown side by side with the original. You can transcribe without it, so you can download it later. The transcription never leaves your Mac.",
              selection.name, TimeFormat.bytes(Int64($0.approxMB) * 1_000_000))
        } ?? L("Both use the LLM “%@”, which runs on your Mac, and the translation is shown side by side with the original. You can transcribe without it, so you can download it later. The transcription never leaves your Mac.", selection.name)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "character.bubble")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 6) {
                Text(L("You can also audit for mishearings and translate from other languages into %@",
                       TranslationTarget.displayName(for: model.translationLanguage)))
                    .font(.callout.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    LLMDownloadControls(prominent: false)
                }
                .padding(.top, 2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                // 閉じるのは始めの画面の案内だけ (「あとから」の案内として、結果の画面の案内は出す)
                model.llmSetupCardDismissed = true
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help(L("Close (you can download it any time in the “Audit & translation” tab of Settings)"))
        }
        .padding(12)
        .frame(maxWidth: 560)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// ツールバーを並べ直させる (中の項目の幅が変わった後に、「>>」にしまった項目を出し直させるため)
@MainActor
enum ToolbarRelayout {
    static func soon() {
        Task { @MainActor in
            // SwiftUI が新しい幅で描き終わるのを、少し待つ
            try? await Task.sleep(for: .milliseconds(50))
            for window in NSApp.windows where window.isVisible && window.toolbar != nil {
                guard let frameView = window.contentView?.superview, let toolbar = window.toolbar else { continue }
                // 「>>」にしまった項目は、しまった時の (広い) 大きさのままになり、ツールバーはその大きさで場所を見る。
                // 今の中身の大きさに合わせてから、並べ直させる
                var resized = false
                for item in toolbar.items {
                    guard let view = item.view else { continue }
                    let fitting = view.fittingSize
                    if fitting.width > 0, abs(view.frame.width - fitting.width) > 1 {
                        view.setFrameSize(NSSize(width: fitting.width, height: view.frame.height))
                        resized = true
                    }
                }
                guard resized else { continue }
                for view in toolbarViews(in: frameView) {
                    view.needsLayout = true
                    view.layoutSubtreeIfNeeded()
                }
            }
        }
    }

    /// 窓の枠の中の、ツールバーの面 (AppKit の部品の名前で探す。見つからなければ何もしない)
    private static func toolbarViews(in view: NSView) -> [NSView] {
        var found: [NSView] = []
        for child in view.subviews {
            if String(describing: type(of: child)).contains("ToolbarView") {
                found.append(child)
            } else {
                found += toolbarViews(in: child)
            }
        }
        return found
    }
}
