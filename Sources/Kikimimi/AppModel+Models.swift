// モデルの所: 音声認識のモデルと VAD の取得・有無、監査・翻訳の LLM、追加学習の差分 (LoRA)。

import AppKit
import Foundation
import KikimimiCore
import KikimimiWhisper
import UniformTypeIdentifiers

extension AppModel {
    // MARK: モデル
    func refreshInstalled() {
        installedModelIDs = Set(ModelCatalog.all.filter { store.isInstalled($0) }.map(\.id))
        refreshDiarizerInstalled()
    }

    func availability(of spec: WhisperModelSpec) -> ModelAvailability {
        if let fraction = downloads[spec.id] { return .downloading(fraction) }
        return installedModelIDs.contains(spec.id) ? .installed : .notInstalled
    }

    /// 同じモデルの取得は 1 本にまとめる。待っているジョブが中止されても、取得は最後まで続ける。
    private func startDownload(_ spec: WhisperModelSpec) -> Task<Void, Error> {
        if let running = downloadTasks[spec.id] { return running }
        let task = Task { try await self.performDownload(spec) }
        downloadTasks[spec.id] = task
        Task {
            _ = try? await task.value
            if downloadTasks[spec.id] == task { downloadTasks[spec.id] = nil }
        }
        return task
    }

    /// モデルが無ければダウンロードして、ファイルの場所を返す。
    /// cancelFlag を渡すと、取得の途中でも中止にすぐ反応する (取得そのものは裏で続く)。
    @discardableResult
    func ensureModel(_ spec: WhisperModelSpec, cancelFlag: CancelFlag? = nil) async throws -> URL {
        let url = store.url(for: spec)
        if store.isInstalled(spec) {
            if !installedModelIDs.contains(spec.id) { refreshInstalled() }
            return url
        }
        let task = startDownload(spec)
        if let cancelFlag {
            while downloadTasks[spec.id] == task {
                if cancelFlag.isSet { throw WhisperError.cancelled }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        try await task.value // 取得に失敗していればここで投げる
        return url
    }

    func download(_ spec: WhisperModelSpec) {
        Task {
            do {
                try await ensureModel(spec)
            } catch is CancellationError {
            } catch {
                errorMessage = L("Could not download %1$@: %2$@\n\nIf you cannot connect to Hugging Face (huggingface.co), you can add a .bin file with “Add a local file…” in “Models” in Settings.", spec.displayName, error.localizedDescription)
            }
        }
    }

    private func performDownload(_ spec: WhisperModelSpec) async throws {
        downloads[spec.id] = 0
        defer { downloads[spec.id] = nil }
        try store.ensureDirectory()
        try await ModelDownloader.download(
            from: spec.downloadURL,
            to: store.url(for: spec),
            onProgress: { [weak self] fraction, _, _ in
                Task { @MainActor in
                    guard let self, self.downloads[spec.id] != nil else { return }
                    self.downloads[spec.id] = fraction
                }
            }
        )
        // 待っていたジョブが全部中止されていても「取得済み」に切り替える
        refreshInstalled()
        // オンラインのうちに、無音検出 (VAD) モデル (約 0.9 MB) も取っておく
        if useVAD {
            Task { _ = await self.vadModelPath() }
        }
    }

    func deleteModel(_ spec: WhisperModelSpec) {
        do {
            try store.delete(spec)
        } catch {
            errorMessage = L("Could not delete: %@", error.localizedDescription)
        }
        refreshInstalled()
    }

    func importModelFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "bin") ?? .data]
        panel.message = L("Choose a whisper.cpp model (such as ggml-large-v3-turbo-q5_0.bin)")
        panel.prompt = L("Add")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            switch try store.importFile(from: url) {
            case .model(let spec):
                refreshInstalled()
                modelID = spec.id
            case .vad:
                vadRetryAfter = nil
                errorMessage = L("Added the silence detection (VAD) model.")
            @unknown default:
                // KikimimiWhisper は library evolution でビルドしているため、将来の値にも備える
                refreshInstalled()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func revealModelsFolder() {
        try? store.ensureDirectory()
        NSWorkspace.shared.open(store.directory)
    }

    /// 無音スキップ用の VAD モデル (約 0.9 MB) の場所。無ければ取得する。
    /// 取れなければ VAD なしで続け、失敗したら 10 分は取り直さない (繋がらないネットワークで毎回待たせない)。
    /// - Parameter enabled: VAD を使うか (nil なら設定に従う。ジョブだけの指定は Job.vadOverride)
    func vadModelPath(enabled: Bool? = nil) async -> String? {
        guard enabled ?? useVAD else { return nil }
        if store.isVADInstalled { return store.vadURL.path }
        if let retry = vadRetryAfter, Date() < retry { return nil }
        if let running = vadTask { return await running.value }

        let destination = store.vadURL
        let directory = store
        let task = Task<String?, Never> {
            do {
                try directory.ensureDirectory()
                // 0.9 MB なので 20 秒で見切る (子タスクを止めるとダウンロードも止まる)
                try await withThrowingTaskGroup(of: Void.self) { group in
                    group.addTask {
                        try await ModelDownloader.download(
                            from: ModelCatalog.vadURL,
                            to: destination,
                            validate: { ModelFile.isValidModel(at: $0, minimumBytes: 100_000) }
                        )
                    }
                    group.addTask {
                        try await Task.sleep(for: .seconds(20))
                        throw URLError(.timedOut)
                    }
                    _ = try await group.next()
                    group.cancelAll()
                }
                return destination.path
            } catch {
                return nil
            }
        }
        vadTask = task
        let path = await task.value
        vadTask = nil
        vadRetryAfter = path == nil ? Date().addingTimeInterval(10 * 60) : nil
        return path
    }

    // MARK: 監査・翻訳のモデル (ローカル LLM)
    struct LLMSelection: Equatable {
        let id: String
        let name: String
        let url: URL
        let spec: LLMModelSpec?
    }

    /// 選んでいる LLM (監査・翻訳・要約・議事録・結果への質問。チャットの LLM が「同じ」なら、チャットも)
    var currentLLM: LLMSelection {
        // 本物の LLM でテストの道を通す確認 (UILoadRealExamCheck) の間だけ、渡された gguf を使う (設定には書かない)。
        // ファイルの名前が一覧の LLM と合えば、その LLM として出す。合わなければ、選んでいる LLM の名前のまま
        // (確認は、そう 1 行書く)
        if UILoadHooks.isActive, let url = UILoadHooks.realExamModel {
            let selected = llmSelection(id: llmModelID)
            let spec = LLMCatalog.spec(id: url.deletingPathExtension().lastPathComponent)
            return LLMSelection(id: spec?.id ?? selected.id, name: spec?.displayName ?? selected.name, url: url,
                                spec: spec ?? selected.spec)
        }
        return llmSelection(id: llmModelID)
    }

    /// チャットの LLM。設定が空 (「監査・翻訳と同じ」) なら、監査・翻訳の LLM
    var chatLLM: LLMSelection {
        // 本物の LLM で通す確認 (UILoadRealChatCheck) の間だけ、渡された gguf を使う (設定には書かない)
        if UILoadHooks.isActive, let url = UILoadHooks.realChatModel {
            let stem = url.deletingPathExtension().lastPathComponent
            let spec = LLMCatalog.spec(id: stem)
            return LLMSelection(id: spec?.id ?? "file:" + url.lastPathComponent, name: spec?.displayName ?? stem,
                                url: url, spec: spec)
        }
        return chatLLMModelID.isEmpty ? currentLLM : llmSelection(id: chatLLMModelID)
    }

    /// チャットの LLM が、監査・翻訳の LLM と違うファイルか (違うと、監査・翻訳の最中は待ち、切り替えるたびに読み直す)
    var chatLLMDiffers: Bool { chatLLM.url != currentLLM.url }

    /// 設定の値 (一覧の ID か `file:` + ファイル名) から、LLM を決める。一覧に無い ID は、一覧の始めの物
    func llmSelection(id: String) -> LLMSelection {
        if id.hasPrefix("file:") {
            let name = String(id.dropFirst(5))
            return LLMSelection(id: id, name: (name as NSString).deletingPathExtension,
                                url: llmStore.url(forFile: name), spec: nil)
        }
        let spec = LLMCatalog.spec(id: id) ?? LLMCatalog.all[0]
        return LLMSelection(id: spec.id, name: spec.displayName, url: llmStore.url(for: spec), spec: spec)
    }

    /// その LLM が手元に在るか
    func isInstalled(_ selection: LLMSelection) -> Bool {
        if let spec = selection.spec { return installedLLMIDs.contains(spec.id) }
        return customLLMFiles.contains(selection.url.lastPathComponent)
    }

    var isLLMInstalled: Bool {
        // 本物の LLM でテストの道を通す確認の間は、渡された gguf が在るか
        if UILoadHooks.isActive, let url = UILoadHooks.realExamModel {
            return FileManager.default.fileExists(atPath: url.path)
        }
        return isInstalled(currentLLM)
    }

    /// チャットの LLM が手元に在るか (チャットの窓は、こちらを見る)
    var isChatLLMInstalled: Bool {
        // 本物の LLM で通す確認の間は、渡された gguf が在るか
        if UILoadHooks.isActive, let url = UILoadHooks.realChatModel {
            return FileManager.default.fileExists(atPath: url.path)
        }
        return isInstalled(chatLLM)
    }

    func refreshLLMInstalled() {
        installedLLMIDs = Set(LLMCatalog.all.filter { llmStore.isInstalled($0) }.map(\.id))
        customLLMFiles = llmStore.customFiles()
        // 選んでいた取り込みのモデルが消えていたら、一覧のおすすめに戻す
        if llmModelID.hasPrefix("file:"), !customLLMFiles.contains(String(llmModelID.dropFirst(5))) {
            llmModelID = LLMCatalog.defaultModelID
        }
        // 一覧に無い ID (前の版の設定など) も、おすすめに戻す (設定の選択肢に当てはまるものが無くなる)
        if !llmModelID.hasPrefix("file:"), LLMCatalog.spec(id: llmModelID) == nil {
            llmModelID = LLMCatalog.defaultModelID
        }
        // チャットの LLM も同じ: 選んでいた取り込みのモデルが消えた・一覧に無い ID なら、「監査・翻訳と同じ」に戻す
        if chatLLMModelID.hasPrefix("file:"), !customLLMFiles.contains(String(chatLLMModelID.dropFirst(5))) {
            chatLLMModelID = ""
        }
        if !chatLLMModelID.isEmpty, !chatLLMModelID.hasPrefix("file:"), LLMCatalog.spec(id: chatLLMModelID) == nil {
            chatLLMModelID = ""
        }
        refreshAdapters()
    }

    // MARK: 追加学習の差分 (LoRA)

    /// 監査用・翻訳用の差分が入っているかを、置き場から読み直す
    func refreshAdapters() {
        hasAdapter = llmStore.hasAdapter(forModelKey: adapterKey, kind: .audit)
        hasTranslationAdapter = llmStore.hasAdapter(forModelKey: adapterKey, kind: .translation)
    }

    /// 選んでいる LLM の、差分の名前 (一覧のモデルは ID、取り込んだ GGUF はファイル名から拡張子を除いたもの)。
    /// `tools/finetune/finetune.py --install` が置く名前と同じ
    var adapterKey: String {
        let current = currentLLM
        return current.spec?.id ?? current.url.deletingPathExtension().lastPathComponent
    }

    /// 仕事に渡す差分 (使う設定で、選んでいる LLM 用のその種類の差分が入っているときだけ)。
    /// 監査には監査用、翻訳には翻訳用だけを渡す。翻訳用が無い時、翻訳は差分なしで動く
    /// (前は、監査用の差分を翻訳にも渡していた。監査を学習した差分が、訳の固有名詞を崩した例が在ったので、やめた)
    func activeAdapterPath(for kind: AdapterKind) -> String? {
        var installed = Set<AdapterKind>()
        if hasAdapter { installed.insert(.audit) }
        if hasTranslationAdapter { installed.insert(.translation) }
        let store = llmStore
        let key = adapterKey
        return AdapterFiles.activePath(for: kind, enabled: useAdapter, installed: installed) {
            store.adapterURL(forModelKey: key, kind: $0)
        }
    }

    /// 差分を取り込む (kind は、監査用か翻訳用か)
    func importAdapter(kind: AdapterKind) {
        guard isLLMInstalled else {
            errorMessage = L("Download an LLM first (the adapter is checked against the selected LLM).")
            return
        }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "gguf") ?? .data]
        panel.message = L("Choose a fine-tuning adapter (….lora.gguf). It will be added for the selected LLM (%@)", currentLLM.name)
        panel.prompt = L("Add")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let store = llmStore
        let key = adapterKey
        let modelURL = currentLLM.url
        importingAdapter = true
        Task {
            defer { importingAdapter = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try store.importAdapter(from: url, forModelKey: key, kind: kind, modelURL: modelURL)
                }.value
                llm.adapterChanged()
                refreshLLMInstalled()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// その種類の差分だけを外す
    func removeAdapter(kind: AdapterKind) {
        do {
            try llmStore.deleteAdapter(forModelKey: adapterKey, kind: kind)
        } catch {
            errorMessage = L("Could not delete: %@", error.localizedDescription)
        }
        llm.adapterChanged()
        refreshLLMInstalled()
    }

    /// 学習用のデータに入れる「直す必要のなかった行」: 監査を終えた文字起こしの中で、監査が何も指摘しなかった行。
    /// 多すぎると書き出しが大きくなるだけなので、まんべんなく limit 行まで
    func cleanLinesForTraining(limit: Int = 600) -> [FineTuneData.CleanLine] {
        var lines: [FineTuneData.CleanLine] = []
        var seen = Set<String>()
        for job in jobs {
            guard let transcript = job.transcript, let audit = transcript.audit else { continue }
            let touched = Set(audit.changes.map(\.original.id))
            for segment in transcript.segments where !touched.contains(segment.id) {
                let text = segment.text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                guard text.count >= 4, seen.insert(text).inserted else { continue }
                lines.append(FineTuneData.CleanLine(text: text, language: segment.language ?? transcript.language))
            }
        }
        guard lines.count > limit else { return lines }
        return (0..<limit).map { lines[$0 * lines.count / limit] }
    }

    /// 学習した直しから、追加学習 (LoRA) 用のデータを書き出す (`tools/finetune/finetune.py --data` に渡す)
    func exportTrainingData() {
        let clean = cleanLinesForTraining()
        let records = FineTuneData.records(ledger: ledger, cleanLines: clean)
        guard !records.isEmpty else {
            errorMessage = L("There is no training data to export yet. Learned corrections build up when you apply or undo corrections in the audit list.")
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "kikimimi-training.jsonl"
        panel.allowedContentTypes = [UTType(filenameExtension: "jsonl") ?? .plainText]
        panel.canCreateDirectories = true
        panel.message = LPlural(records.count, one: "Exports %d training record (used only on this Mac)", other: "Exports %d training records (used only on this Mac)")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try FineTuneData.jsonl(records).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errorMessage = L("Could not save: %@", error.localizedDescription)
        }
    }

    func llmAvailability(of spec: LLMModelSpec) -> ModelAvailability {
        if let fraction = llmDownloads[spec.id] { return .downloading(fraction) }
        return installedLLMIDs.contains(spec.id) ? .installed : .notInstalled
    }

    func downloadLLM(_ spec: LLMModelSpec) {
        guard llmDownloadTasks[spec.id] == nil else { return }
        llmDownloads[spec.id] = 0
        llmDownloadTasks[spec.id] = Task {
            defer {
                llmDownloads[spec.id] = nil
                llmDownloadTasks[spec.id] = nil
                // どう終わっても置き場所を見直す (中止がちょうど置き終えた直後に届いても、取得済みと表示できるように)
                refreshLLMInstalled()
            }
            do {
                try llmStore.ensureDirectory()
                let resolved = try await HuggingFaceResolver.resolve(spec)
                try Task.checkCancellation()
                let size = resolved.expectedSize
                let sha = resolved.sha256
                try await ModelDownloader.download(
                    from: resolved.url,
                    to: llmStore.url(for: spec),
                    validate: { FileHash.validateDownload(at: $0, expectedSize: size, sha256: sha) },
                    onProgress: { [weak self] fraction, _, _ in
                        Task { @MainActor in
                            guard let self, self.llmDownloads[spec.id] != nil else { return }
                            self.llmDownloads[spec.id] = fraction
                        }
                    }
                )
                refreshLLMInstalled()
                // 中止されていたら、見直し・翻訳は始めない
                try Task.checkCancellation()
                // 取得のきっかけになった結果 (いま開いているもの) を、そのまま LLM で見直し・翻訳する
                if currentLLM.spec?.id == spec.id, let job = selectedJob, job.status == .done, let t = job.transcript {
                    var tasks: [PostTask] = []
                    if autoAudit, t.audit?.model == nil { tasks.append(.audit) }
                    let stats = translationStats(of: t, in: job)
                    if autoTranslate, stats.isMainlyForeign, stats.untranslated > 0 { tasks.append(.translate) }
                    if !tasks.isEmpty { schedulePostTasks(for: job, automatic: false, tasks: tasks) }
                }
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                errorMessage = L("Could not download %1$@: %2$@\n\nIf you cannot connect to Hugging Face (huggingface.co), you can add it with “Add a local GGUF…” in “Models” in Settings.", spec.displayName, error.localizedDescription)
            }
        }
    }

    func cancelLLMDownload(_ spec: LLMModelSpec) {
        llmDownloadTasks[spec.id]?.cancel()
    }

    func deleteLLM(_ spec: LLMModelSpec) {
        deleteLLMFile(spec.fileName)
    }

    func deleteLLMFile(_ name: String) {
        llm.unload()
        do {
            try llmStore.delete(fileNamed: name)
        } catch {
            errorMessage = L("Could not delete: %@", error.localizedDescription)
        }
        refreshLLMInstalled()
    }

    func importLLMFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "gguf") ?? .data]
        panel.message = L("Choose an LLM (.gguf) that runs on llama.cpp")
        panel.prompt = L("Add")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let store = llmStore
        importingLLM = true
        Task {
            defer { importingLLM = false }
            do {
                // 数 GB を写すので、画面を止めないよう裏で行う
                let name = try await Task.detached(priority: .userInitiated) { try store.importFile(from: url) }.value
                refreshLLMInstalled()
                if let spec = LLMCatalog.all.first(where: { $0.fileName == name }) {
                    llmModelID = spec.id
                } else {
                    llmModelID = "file:" + name
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func revealLLMFolder() {
        try? llmStore.ensureDirectory()
        NSWorkspace.shared.open(llmStore.directory)
    }

    /// LLM の置き場所 (画面に出す用。ホームは ~ で表す)
    /// 文字起こしのモデル (と話者分離のモデル) の置き場 (設定に出す。家のフォルダは ~ で)
    var modelsFolderPath: String {
        (store.directory.path as NSString).abbreviatingWithTildeInPath
    }

    var llmFolderPath: String {
        (llmStore.directory.path as NSString).abbreviatingWithTildeInPath
    }
}

// MARK: - 役目ごとのモデルの名前 (ツールバー・設定の画面・チャットの窓は、どれもここを呼ぶ)

/// モデルの役目 (文字起こし・監査と翻訳・チャット)。名前は、どの画面でも同じ文
enum ModelRole: CaseIterable {
    case transcription
    case auditTranslation
    case chat

    /// 役目の名前 (今の画面の言語)
    var title: String {
        switch self {
        case .transcription: return L("Transcription")
        case .auditTranslation: return L("Audit & translation")
        case .chat: return L("Chat")
        }
    }
}

/// 選べるモデル 1 つ (ピッカーの 1 行)
struct ModelChoice: Identifiable, Equatable {
    /// 設定に入れる値 (ピッカーの tag)
    let id: String
    /// 開いた一覧に出す名前 (おすすめ・未取得の印つき)
    let listName: String
}

extension AppModel {
    /// ツールバーの LLM のピッカーで、手元に LLM が 1 つも無い時の印 (設定の値には決して入れない)
    static let noLLMTag = "\u{0}none"
    /// LLM のピッカーの終わりの「LLM を追加…」の印 (設定の値には決して入れない。選ぶと設定の「モデル」の項目を開く)
    static let addLLMTag = "\u{0}add"

    // MARK: 文字起こし (Whisper)

    /// 文字起こしのモデルの一覧 (ツールバー・設定のピッカー)。名前は「Whisper …」、おすすめには印
    var transcriptionChoices: [ModelChoice] {
        ModelCatalog.all.map { spec in
            ModelChoice(id: spec.id, listName: spec.recommended ? L("%@ (recommended)", spec.productName) : spec.productName)
        }
    }

    /// 選んでいる文字起こしのモデルの名前 (閉じたピッカーに出す。おすすめの印は付けない)
    var transcriptionModelName: String { currentModel.productName }

    // MARK: 監査・翻訳の LLM

    /// LLM 1 つの、一覧での名前 (一覧のモデルはおすすめの印つき、取り込んだ GGUF は「あなたのファイル: …」)
    func llmListName(id: String) -> String {
        if id.hasPrefix("file:") { return L("Your file: %@", String(id.dropFirst(5))) }
        guard let spec = LLMCatalog.spec(id: id) else { return llmSelection(id: id).name }
        return spec.recommended ? L("%@ (recommended)", spec.displayName) : spec.displayName
    }

    /// 閉じたピッカーに出す LLM の名前 (おすすめの印は付けない。取り込んだ GGUF は「あなたのファイル: …」)
    func llmName(id: String) -> String {
        if id.hasPrefix("file:") { return L("Your file: %@", String(id.dropFirst(5))) }
        return llmSelection(id: id).name
    }

    /// 手元に在る LLM の設定の値 (一覧の順。そのあと取り込んだ GGUF)
    var installedLLMValues: [String] {
        LLMCatalog.all.filter { installedLLMIDs.contains($0.id) }.map(\.id) + customLLMFiles.map { "file:" + $0 }
    }

    /// 設定の画面の「監査・翻訳の LLM」の一覧 (一覧の全部のモデルと、取り込んだ GGUF)
    var auditLLMSettingsChoices: [ModelChoice] {
        (LLMCatalog.all.map(\.id) + customLLMFiles.map { "file:" + $0 }).map { ModelChoice(id: $0, listName: llmListName(id: $0)) }
    }

    /// ツールバーの「監査・翻訳の LLM」の一覧 (手元に在る物。選んでいる物が手元に無ければ「未取得」の印で足す)。
    /// 手元に 1 つも無ければ空
    var auditLLMMenuChoices: [ModelChoice] {
        let installed = installedLLMValues
        guard !installed.isEmpty else { return [] }
        var choices = installed.map { ModelChoice(id: $0, listName: llmListName(id: $0)) }
        if !installed.contains(currentLLM.id) {
            choices.append(ModelChoice(id: currentLLM.id, listName: L("%@ (not downloaded)", llmName(id: currentLLM.id))))
        }
        return choices
    }

    /// ツールバーの閉じたピッカーに出す、監査・翻訳の LLM の名前 (手元に 1 つも無ければ「LLM なし」)
    /// (ピッカーは選んだ項目の字を出すので、一覧の名前と同じ。手元に無い物は「未取得」の印つき)
    var auditLLMMenuName: String {
        if installedLLMValues.isEmpty { return L("No LLM") }
        return auditLLMMenuChoices.first { $0.id == llmModelID }?.listName ?? llmListName(id: llmModelID)
    }

    // MARK: チャットの LLM

    /// 「監査・翻訳と同じ (Qwen3.5 4B)」
    var sameAsAuditLLMName: String { L("Same as audit & translation (%@)", llmName(id: currentLLM.id)) }

    /// チャットの LLM の一覧 (窓のピッカー・設定のピッカー): 「同じ」と、手元に在る LLM。
    /// `allModels` が true なら、一覧の全部のモデル (設定の画面)。選んでいる物が一覧に無ければ「未取得」の印で足す
    func chatLLMChoices(allModels: Bool) -> [ModelChoice] {
        let values = allModels ? auditLLMSettingsChoices.map(\.id) : installedLLMValues
        var choices = [ModelChoice(id: "", listName: sameAsAuditLLMName)]
            + values.map { ModelChoice(id: $0, listName: llmListName(id: $0)) }
        if !chatLLMModelID.isEmpty, !values.contains(chatLLMModelID) {
            choices.append(ModelChoice(id: chatLLMModelID, listName: L("%@ (not downloaded)", llmName(id: chatLLMModelID))))
        }
        return choices
    }

    /// 閉じたピッカーに出す、チャットの LLM の名前
    /// (ピッカーは選んだ項目の字を出すので、一覧の名前と同じ)
    var chatLLMName: String {
        chatLLMChoices(allModels: false).first { $0.id == chatLLMModelID }?.listName ?? sameAsAuditLLMName
    }

    /// 監査・翻訳の最中か (その間は、監査・翻訳の LLM を替えられない)
    var isAuditOrTranslationRunning: Bool { jobs.contains { $0.isPostActive } }

    /// ツールバーの LLM のピッカーを押せない理由 (押せる時は nil)
    var auditLLMMenuBlockedReason: String? {
        isAuditOrTranslationRunning ? L("You can change the LLM after the audit or translation finishes.") : nil
    }
}
